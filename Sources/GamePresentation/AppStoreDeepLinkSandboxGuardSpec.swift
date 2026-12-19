import Foundation

// Decision 1565, aligned by Decision 1653 (docs/decisions/1653.md): App Store
// 1.0 deep-link sanitizer, StoreKit sandbox / App Review isolation and
// share-card redaction contract (APPSTORE-DEEPLINK-SANDBOX-GUARD-SPEC).
//
// Pure integer values: lengths in chars (Unicode scalars), seeds and day
// indices as Int64, coordinates in microDegrees. No floating point. Nothing
// in the app reads this yet; the wiring ticket checks itself against the
// eighteen reference lines (`AppStoreDeepLinkSandboxGuardEngine.referenceLines()`),
// which `tools/ui-checks/appstore_deeplink_sandbox_guard_audit.py` recomputes
// on its own.
//
// Boundaries: receipt and entitlement rules stay in decision 1522 / 1649
// (`AppStoreIAPEntitlement*`), whose `regions` and `storeKitProductKinds`
// serve as the single source of truth for `allowedRegionIDs` and
// `allowedPackIDs`; the telemetry allow-list stays in decision 1526
// (`AppStoreReviewTelemetry*`). Nothing here redefines either.

// MARK: - Value sources and pending values

/// Where a constant comes from: arithmetic or a fixed platform fact
/// (`exactMath`), or this game's own choice, not yet measured (`gameDefault`).
public enum DeepLinkSandboxValueSource: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case exactMath
    case gameDefault
}

/// One integer constant of the contract, with its source.
public struct DeepLinkSandboxConstant: Sendable, Equatable, Hashable, Codable {
    public let name: String
    public let value: Int64
    public let source: DeepLinkSandboxValueSource
    public let note: String

    public init(name: String, value: Int64, source: DeepLinkSandboxValueSource, note: String) {
        self.name = name
        self.value = value
        self.source = source
        self.note = note
    }
}

/// A value the engine uses meanwhile and that still waits for real data or
/// the owner (`--pending` of the audit prints every one).
public struct DeepLinkSandboxPendingAssumption: Sendable, Equatable, Hashable, Codable {
    public let key: String
    public let gameDefault: String
    public let source: DeepLinkSandboxValueSource
    public let note: String

    public init(key: String, gameDefault: String, source: DeepLinkSandboxValueSource, note: String) {
        self.key = key
        self.gameDefault = gameDefault
        self.source = source
        self.note = note
    }
}

// MARK: - Deep links

/// The four approved deep-link actions; anything else is rejected.
public enum DeepLinkSandboxAction: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case openRegion
    case openLine
    case openDailyChallenge
    case openStorePack
}

/// The query parameters an action may carry.
public enum DeepLinkSandboxParameter: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case region
    case line
    case pack
    case zoom
    case day
    case seed
}

/// What an accepted link may do on arrival, cold start included. None of
/// them buys, restores, imports or writes a save slot.
public enum DeepLinkSandboxLanding: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Moves the camera of the open game (or shows the region picker).
    case mapCameraOnly
    /// Opens the daily challenge in its own sandbox slot, never the main save.
    case challengeSandboxSlot
    /// Shows the store page; buying still needs the player's own tap on
    /// the system purchase sheet.
    case storePageAwaitingTap
}

/// Why a link was rejected, in the order the sanitizer checks.
public enum DeepLinkSandboxRejection: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case emptyInput
    case urlTooLong
    case unknownScheme
    case pathTraversal
    case disallowedCharacter
    case unknownHost
    case unknownPath
    case unknownAction
    case malformedQuery
    case tooManyParameters
    case valueTooLong
    case forbiddenSideEffect
    case unknownParameter
    case duplicateParameter
    case missingParameter
    case invalidValue
    case outOfRange
}

/// One normalized parameter of an accepted link.
public struct DeepLinkSandboxRouteParameter: Sendable, Equatable, Hashable, Codable {
    public let parameter: DeepLinkSandboxParameter
    public let value: String

    public init(_ parameter: DeepLinkSandboxParameter, _ value: String) {
        self.parameter = parameter
        self.value = value
    }
}

/// An accepted link: its action, its normalized parameters (sorted by name),
/// the parameters that were clamped, and what it may do.
public struct DeepLinkSandboxRoute: Sendable, Equatable, Hashable, Codable {
    public let action: DeepLinkSandboxAction
    public let parameters: [DeepLinkSandboxRouteParameter]
    public let clampedParameters: [DeepLinkSandboxParameter]
    public let landing: DeepLinkSandboxLanding
    /// Always false: a link never starts a purchase by itself.
    public let purchaseTriggered: Bool
    /// Always false: a link never overwrites or creates a save slot.
    public let saveSlotWritten: Bool

    public init(
        action: DeepLinkSandboxAction,
        parameters: [DeepLinkSandboxRouteParameter],
        clampedParameters: [DeepLinkSandboxParameter],
        landing: DeepLinkSandboxLanding,
        purchaseTriggered: Bool,
        saveSlotWritten: Bool
    ) {
        self.action = action
        self.parameters = parameters
        self.clampedParameters = clampedParameters
        self.landing = landing
        self.purchaseTriggered = purchaseTriggered
        self.saveSlotWritten = saveSlotWritten
    }

    public func value(of parameter: DeepLinkSandboxParameter) -> String? {
        parameters.first(where: { item in item.parameter == parameter })?.value
    }
}

/// What the app may do when a deep link is rejected. There is one case on
/// purpose: every rejected link (malicious, unlaunched region, or retired
/// pack) falls back silently without navigating, purchasing, writing saves,
/// or logging the raw URL.
public enum DeepLinkSandboxRejectedFallback: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case ignoreSilently
}

/// The sanitizer's answer.
public enum DeepLinkSandboxLinkVerdict: Sendable, Equatable, Hashable {
    case accepted(DeepLinkSandboxRoute)
    case rejected(DeepLinkSandboxRejection)

    /// The landing for an accepted link, or `nil` when rejected (`landing=none`).
    public var landing: DeepLinkSandboxLanding? {
        switch self {
        case .accepted(let route): return route.landing
        case .rejected: return nil
        }
    }

    /// The safe fallback for a rejected link (`ignoreSilently`), or `nil` when accepted.
    public var rejectedFallback: DeepLinkSandboxRejectedFallback? {
        switch self {
        case .accepted: return nil
        case .rejected: return .ignoreSilently
        }
    }

    /// Always `false`: neither an accepted nor a rejected link triggers a purchase.
    public var purchaseTriggered: Bool {
        switch self {
        case .accepted(let route): return route.purchaseTriggered
        case .rejected: return false
        }
    }

    /// Always `false`: neither an accepted nor a rejected link writes a save slot.
    public var saveSlotWritten: Bool {
        switch self {
        case .accepted(let route): return route.saveSlotWritten
        case .rejected: return false
        }
    }
}

// MARK: - Execution environments

/// The four environments the build can run in.
public enum DeepLinkSandboxEnvironment: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case productionAppStore
    case testFlightBeta
    case storeKitSandbox
    case appReviewDemo
}

/// What StoreKit 2 says of the app transaction (not the receipt file,
/// decision 1423).
public enum DeepLinkSandboxStoreEnvironment: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case production
    case sandbox
    case xcode
}

/// How the binary was built, decided when it was compiled.
public enum DeepLinkSandboxBuildChannel: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case appStoreRelease
    case testFlightBeta
    case debug
}

/// Where a save write goes.
public enum DeepLinkSandboxSaveTarget: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case mainSave
    case previewSlot
}

/// The launch-time signals the environment is resolved from, once.
public struct DeepLinkSandboxLaunchSignals: Sendable, Equatable, Hashable, Codable {
    public let buildChannel: DeepLinkSandboxBuildChannel
    public let storeEnvironment: DeepLinkSandboxStoreEnvironment
    public let reviewDemoRequested: Bool

    public init(
        buildChannel: DeepLinkSandboxBuildChannel,
        storeEnvironment: DeepLinkSandboxStoreEnvironment,
        reviewDemoRequested: Bool
    ) {
        self.buildChannel = buildChannel
        self.storeEnvironment = storeEnvironment
        self.reviewDemoRequested = reviewDemoRequested
    }
}

/// What an environment may do.
public struct DeepLinkSandboxIsolationPolicy: Sendable, Equatable, Hashable, Codable {
    public let environment: DeepLinkSandboxEnvironment
    public let revenueAnalyticsAllowed: Bool
    public let leaderboardUploadAllowed: Bool
    public let saveTarget: DeepLinkSandboxSaveTarget
    public let demoShowcaseUnlocked: Bool
    public let exportableToMainSave: Bool

    public init(
        environment: DeepLinkSandboxEnvironment,
        revenueAnalyticsAllowed: Bool,
        leaderboardUploadAllowed: Bool,
        saveTarget: DeepLinkSandboxSaveTarget,
        demoShowcaseUnlocked: Bool,
        exportableToMainSave: Bool
    ) {
        self.environment = environment
        self.revenueAnalyticsAllowed = revenueAnalyticsAllowed
        self.leaderboardUploadAllowed = leaderboardUploadAllowed
        self.saveTarget = saveTarget
        self.demoShowcaseUnlocked = demoShowcaseUnlocked
        self.exportableToMainSave = exportableToMainSave
    }
}

/// One thing that happens in a session.
public enum DeepLinkSandboxIsolationEvent: Sendable, Equatable, Hashable {
    case launch(DeepLinkSandboxLaunchSignals)
    case saveWrite
    case revenueEvent
    case leaderboardUpload
    case exportToMainSave
}

/// The counts of one session. The environment is latched at the first
/// launch; until then the most restrictive policy (`storeKitSandbox`) applies.
public struct DeepLinkSandboxIsolationLedger: Sendable, Equatable, Hashable, Codable {
    public var environment: DeepLinkSandboxEnvironment?
    public var mainSaveWrites: Int64 = 0
    public var previewWrites: Int64 = 0
    public var revenueSent: Int64 = 0
    public var revenueBlocked: Int64 = 0
    public var leaderboardSent: Int64 = 0
    public var leaderboardBlocked: Int64 = 0
    public var exports: Int64 = 0
    public var exportsRejected: Int64 = 0
    public var relatchRejected: Int64 = 0
    public var demoRequestsIgnored: Int64 = 0

    public init(environment: DeepLinkSandboxEnvironment? = nil) {
        self.environment = environment
    }
}

// MARK: - Share cards

/// What a share-card redaction replaced.
public enum DeepLinkSandboxRedactionKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case path
    case email
    case id
    case loc
    case word
}

/// How the card's coordinate was handled.
public enum DeepLinkSandboxCoordinateHandling: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case none
    case droppedForRegionName
    case coarsened
    case invalidDropped
}

/// A share card before redaction: its text, the region name the game
/// knows, and (optionally) a position in microDegrees.
public struct DeepLinkSandboxShareCardInput: Sendable, Equatable, Hashable, Codable {
    public let text: String
    public let regionName: String
    public let latitudeMicroDegrees: Int64?
    public let longitudeMicroDegrees: Int64?

    public init(text: String, regionName: String = "", latitudeMicroDegrees: Int64? = nil, longitudeMicroDegrees: Int64? = nil) {
        self.text = text
        self.regionName = regionName
        self.latitudeMicroDegrees = latitudeMicroDegrees
        self.longitudeMicroDegrees = longitudeMicroDegrees
    }
}

/// A share card after redaction. It never holds the raw coordinate.
public struct DeepLinkSandboxShareCardResult: Sendable, Equatable, Hashable, Codable {
    public let text: String
    public let area: String
    public let coordinate: DeepLinkSandboxCoordinateHandling
    public let pathCount: Int64
    public let emailCount: Int64
    public let idCount: Int64
    public let locCount: Int64
    public let wordCount: Int64

    public init(
        text: String, area: String, coordinate: DeepLinkSandboxCoordinateHandling,
        pathCount: Int64, emailCount: Int64, idCount: Int64, locCount: Int64, wordCount: Int64
    ) {
        self.text = text
        self.area = area
        self.coordinate = coordinate
        self.pathCount = pathCount
        self.emailCount = emailCount
        self.idCount = idCount
        self.locCount = locCount
        self.wordCount = wordCount
    }

    public var totalRedactions: Int64 { pathCount + emailCount + idCount + locCount + wordCount }
}

// MARK: - Scenarios and audit cases

public enum DeepLinkSandboxCaseKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case deepLink
    case sandbox
    case share
}

/// One App Store safety scenario and the audit cases that pin it.
public struct DeepLinkSandboxScenario: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let title: String
    public let guideline: String
    public let caseIDs: [String]

    public init(id: String, title: String, guideline: String, caseIDs: [String]) {
        self.id = id
        self.title = title
        self.guideline = guideline
        self.caseIDs = caseIDs
    }
}

/// One standard audit case: its input (a URL, a sandbox script or a share
/// script) and the line the engine must write, verbatim.
public struct DeepLinkSandboxAuditCase: Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let kind: DeepLinkSandboxCaseKind
    public let input: String
    public let expected: String

    public init(id: String, kind: DeepLinkSandboxCaseKind, input: String, expected: String) {
        self.id = id
        self.kind = kind
        self.input = input
        self.expected = expected
    }
}

// MARK: - Registry

public enum AppStoreDeepLinkSandboxGuardRegistry {
    public static let decisionNumber: Int64 = 1565
    public static let alignedDecisionNumber: Int64 = 1653

    // exactMath
    public static let microDegreesPerDegree: Int64 = 1_000_000
    public static let latitudeLimitMicroDegrees: Int64 = 90_000_000
    public static let longitudeLimitMicroDegrees: Int64 = 180_000_000
    public static let uuidLength: Int64 = 36
    public static let seedMaximum: Int64 = 4_294_967_295

    // gameDefault
    public static let maxURLChars: Int64 = 1024
    public static let maxQueryValueChars: Int64 = 128
    public static let maxQueryItems: Int64 = 8
    public static let maxNumberDigits: Int64 = 10
    public static let maxLineIDChars: Int64 = 48
    public static let minZoomLevel: Int64 = 3
    public static let maxZoomLevel: Int64 = 16
    public static let dailyChallengeArchiveDays: Int64 = 7
    public static let maxShareTextChars: Int64 = 280
    public static let deviceHexRunMinimum: Int64 = 12
    public static let coordinateFractionDigits: Int64 = 3

    /// The day index the reference cases are computed on (a fixture, not a rule).
    public static let referenceTodayDayIndex: Int64 = 730

    public static let customScheme: String = "alongtheline"
    public static let universalLinkScheme: String = "https"
    public static let universalLinkHost: String = "alongtheline.example"
    public static let universalLinkPathPrefix: String = "/link/"

    /// Launch real-world 4-pick-1 region IDs, derived directly from
    /// `AppStoreIAPEntitlementRegistry.regions` (Decision 1649 / IAP-0):
    /// `["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]`.
    public static let allowedRegionIDs: [String] = AppStoreIAPEntitlementRegistry.regions.map(\.rawValue)

    /// Paid StoreKit pack IDs, derived directly from
    /// `AppStoreIAPEntitlementRegistry.storeKitProductKinds` (Decision 1649 / IAP-0 1A):
    /// `["allRegionsBundle"]` (sole non-consumable IAP; retired single-region
    /// packs and free starter records are rejected).
    public static let allowedPackIDs: [String] = AppStoreIAPEntitlementRegistry.storeKitProductKinds.map(\.rawValue)
    /// Query keys (compared in ASCII lower case) that ask for a side effect a
    /// link must never have.
    public static let forbiddenSideEffectKeys: [String] = [
        "buy", "purchase", "autobuy", "confirm", "restore", "overwrite", "slot", "saveslot", "import", "delete",
    ]
    /// Encoded or raw sequences that mean path traversal, matched in the
    /// lower-cased text after the scheme.
    public static let traversalMarkers: [String] = ["..", "//", "%00", "%2e", "%2f", "%5c", "\\", "\u{0}"]
    /// Keys whose value is a device identifier on a share card.
    public static let deviceKeys: [String] = ["idfv", "idfa", "udid", "serial", "deviceid", "device"]
    /// Words a public share card must not carry (build and machine markers).
    public static let forbiddenShareMarkers: [String] = ["debug", "sandbox", "testflight", "xcode", "simulator", "localhost"]

    public static let actions: [DeepLinkSandboxAction] = DeepLinkSandboxAction.allCases
    public static let environments: [DeepLinkSandboxEnvironment] = DeepLinkSandboxEnvironment.allCases

    public static func requiredParameters(of action: DeepLinkSandboxAction) -> [DeepLinkSandboxParameter] {
        switch action {
        case .openRegion: return [.region]
        case .openLine: return [.region, .line]
        case .openDailyChallenge: return []
        case .openStorePack: return [.pack]
        }
    }

    public static func optionalParameters(of action: DeepLinkSandboxAction) -> [DeepLinkSandboxParameter] {
        switch action {
        case .openRegion: return [.zoom]
        case .openLine: return [.zoom]
        case .openDailyChallenge: return [.day, .seed]
        case .openStorePack: return []
        }
    }

    public static func landing(of action: DeepLinkSandboxAction) -> DeepLinkSandboxLanding {
        switch action {
        case .openRegion, .openLine: return .mapCameraOnly
        case .openDailyChallenge: return .challengeSandboxSlot
        case .openStorePack: return .storePageAwaitingTap
        }
    }

    public static let constants: [DeepLinkSandboxConstant] = [
        DeepLinkSandboxConstant(name: "microDegreesPerDegree", value: microDegreesPerDegree, source: .exactMath, note: "one degree in microDegrees"),
        DeepLinkSandboxConstant(name: "latitudeLimitMicroDegrees", value: latitudeLimitMicroDegrees, source: .exactMath, note: "90 degrees"),
        DeepLinkSandboxConstant(name: "longitudeLimitMicroDegrees", value: longitudeLimitMicroDegrees, source: .exactMath, note: "180 degrees"),
        DeepLinkSandboxConstant(name: "uuidLength", value: uuidLength, source: .exactMath, note: "8-4-4-4-12 with hyphens"),
        DeepLinkSandboxConstant(name: "seedMaximum", value: seedMaximum, source: .exactMath, note: "largest 32-bit unsigned seed"),
        DeepLinkSandboxConstant(name: "maxURLChars", value: maxURLChars, source: .gameDefault, note: "whole link"),
        DeepLinkSandboxConstant(name: "maxQueryValueChars", value: maxQueryValueChars, source: .gameDefault, note: "one query value"),
        DeepLinkSandboxConstant(name: "maxQueryItems", value: maxQueryItems, source: .gameDefault, note: "query items per link"),
        DeepLinkSandboxConstant(name: "maxNumberDigits", value: maxNumberDigits, source: .gameDefault, note: "digits of a numeric value"),
        DeepLinkSandboxConstant(name: "maxLineIDChars", value: maxLineIDChars, source: .gameDefault, note: "line slug length"),
        DeepLinkSandboxConstant(name: "minZoomLevel", value: minZoomLevel, source: .gameDefault, note: "camera zoom floor"),
        DeepLinkSandboxConstant(name: "maxZoomLevel", value: maxZoomLevel, source: .gameDefault, note: "camera zoom ceiling"),
        DeepLinkSandboxConstant(name: "dailyChallengeArchiveDays", value: dailyChallengeArchiveDays, source: .gameDefault, note: "today and the six days before"),
        DeepLinkSandboxConstant(name: "maxShareTextChars", value: maxShareTextChars, source: .gameDefault, note: "share text after redaction"),
        DeepLinkSandboxConstant(name: "deviceHexRunMinimum", value: deviceHexRunMinimum, source: .gameDefault, note: "hex run read as an identifier"),
        DeepLinkSandboxConstant(name: "coordinateFractionDigits", value: coordinateFractionDigits, source: .gameDefault, note: "decimals read as a position"),
    ]

    public static let pendingAssumptions: [DeepLinkSandboxPendingAssumption] = [
        DeepLinkSandboxPendingAssumption(key: "customScheme", gameDefault: "alongtheline", source: .gameDefault, note: "custom URL scheme, not yet registered in the Info.plist"),
        DeepLinkSandboxPendingAssumption(key: "universalLinkHost", gameDefault: "alongtheline.example", source: .gameDefault, note: "placeholder host; the real associated domain is the owner's"),
        DeepLinkSandboxPendingAssumption(key: "universalLinkPathPrefix", gameDefault: "/link/", source: .gameDefault, note: "path the apple-app-site-association file will claim"),
        DeepLinkSandboxPendingAssumption(key: "maxURLChars", gameDefault: "1024", source: .gameDefault, note: "whole link length"),
        DeepLinkSandboxPendingAssumption(key: "maxQueryValueChars", gameDefault: "128", source: .gameDefault, note: "one value length"),
        DeepLinkSandboxPendingAssumption(key: "maxQueryItems", gameDefault: "8", source: .gameDefault, note: "items per link"),
        DeepLinkSandboxPendingAssumption(key: "maxLineIDChars", gameDefault: "48", source: .gameDefault, note: "longest line slug of the real catalogue still to check"),
        DeepLinkSandboxPendingAssumption(key: "minZoomLevel", gameDefault: "3", source: .gameDefault, note: "matches the map camera once wired"),
        DeepLinkSandboxPendingAssumption(key: "maxZoomLevel", gameDefault: "16", source: .gameDefault, note: "matches the map camera once wired"),
        DeepLinkSandboxPendingAssumption(key: "dailyChallengeArchiveDays", gameDefault: "7", source: .gameDefault, note: "how far back a shared challenge opens"),
        DeepLinkSandboxPendingAssumption(key: "maxShareTextChars", gameDefault: "280", source: .gameDefault, note: "share text length"),
        DeepLinkSandboxPendingAssumption(key: "deviceHexRunMinimum", gameDefault: "12", source: .gameDefault, note: "conservative: may hide a long hex word"),
        DeepLinkSandboxPendingAssumption(key: "coordinateFractionDigits", gameDefault: "3", source: .gameDefault, note: "conservative: may hide a version-like decimal"),
        DeepLinkSandboxPendingAssumption(key: "forbiddenShareMarkers", gameDefault: "debug,sandbox,testflight,xcode,simulator,localhost", source: .gameDefault, note: "build and machine words"),
        DeepLinkSandboxPendingAssumption(key: "testFlightRevenueAnalytics", gameDefault: "blocked", source: .gameDefault, note: "TestFlight purchases are free test purchases"),
        DeepLinkSandboxPendingAssumption(key: "seedMaximum", gameDefault: "4294967295", source: .exactMath, note: "fixed by the 32-bit seed; listed so the owner sees it"),
    ]

    public static let standardScenarios: [DeepLinkSandboxScenario] = [
        DeepLinkSandboxScenario(id: "S01", title: "cold start opens a launch region on the map only and rejects unlaunched regions", guideline: "2.1", caseIDs: ["dl-01-cold-start-region", "dl-12-unlaunched-region-rejected"]),
        DeepLinkSandboxScenario(id: "S02", title: "universal link to a line clamps its zoom", guideline: "2.1", caseIDs: ["dl-02-universal-line-zoom-clamp"]),
        DeepLinkSandboxScenario(id: "S03", title: "daily challenge link cannot reach a future day", guideline: "2.1", caseIDs: ["dl-03-daily-future-day-clamp"]),
        DeepLinkSandboxScenario(id: "S04", title: "store pack link opens only the all-regions bundle and never buys by itself", guideline: "3.1.1", caseIDs: ["dl-04-store-pack-page-only", "dl-10-silent-buy-rejected", "dl-13-retired-pack-rejected"]),
        DeepLinkSandboxScenario(id: "S05", title: "path traversal injections are rejected", guideline: "2.5.2", caseIDs: ["dl-05-dotdot-traversal", "dl-06-nul-byte", "dl-07-double-slash"]),
        DeepLinkSandboxScenario(id: "S06", title: "a foreign host is not a universal link", guideline: "2.5.2", caseIDs: ["dl-08-foreign-host"]),
        DeepLinkSandboxScenario(id: "S07", title: "an oversized value is rejected", guideline: "2.5.2", caseIDs: ["dl-09-value-129-chars"]),
        DeepLinkSandboxScenario(id: "S08", title: "a seed beyond 32 bits is rejected, not wrapped", guideline: "2.1", caseIDs: ["dl-11-seed-out-of-range"]),
        DeepLinkSandboxScenario(id: "S09", title: "production counts revenue and ignores a demo request", guideline: "2.3.1", caseIDs: ["sb-01-production-normal"]),
        DeepLinkSandboxScenario(id: "S10", title: "StoreKit sandbox writes only the preview slot", guideline: "2.1", caseIDs: ["sb-02-storekit-sandbox-isolated"]),
        DeepLinkSandboxScenario(id: "S11", title: "App Review demo unlocks the showcase, cannot export or relatch", guideline: "2.1", caseIDs: ["sb-03-review-demo-latched"]),
        DeepLinkSandboxScenario(id: "S12", title: "share cards hide paths, identifiers, positions and build words", guideline: "5.1.1", caseIDs: ["sh-01-region-card-redacted", "sh-02-coarse-card-redacted"]),
    ]

    public static let standardAuditCases: [DeepLinkSandboxAuditCase] = [
        DeepLinkSandboxAuditCase(id: "dl-01-cold-start-region", kind: .deepLink, input: "alongtheline://openRegion?region=taiwan&zoom=8", expected: "dl-01-cold-start-region verdict=accepted reason=none action=openRegion params=region:taiwan,zoom:8 clamped=none landing=mapCameraOnly purchase=false saveWrite=false chars=46"),
        DeepLinkSandboxAuditCase(id: "dl-02-universal-line-zoom-clamp", kind: .deepLink, input: "https://alongtheline.example/link/openLine?region=kansai&line=osaka-loop&zoom=40", expected: "dl-02-universal-line-zoom-clamp verdict=accepted reason=none action=openLine params=line:osaka-loop,region:kansai,zoom:16 clamped=zoom landing=mapCameraOnly purchase=false saveWrite=false chars=80"),
        DeepLinkSandboxAuditCase(id: "dl-03-daily-future-day-clamp", kind: .deepLink, input: "alongtheline://openDailyChallenge?day=999&seed=20261215", expected: "dl-03-daily-future-day-clamp verdict=accepted reason=none action=openDailyChallenge params=day:730,seed:20261215 clamped=day landing=challengeSandboxSlot purchase=false saveWrite=false chars=55"),
        DeepLinkSandboxAuditCase(id: "dl-04-store-pack-page-only", kind: .deepLink, input: "alongtheline://openStorePack?pack=allRegionsBundle", expected: "dl-04-store-pack-page-only verdict=accepted reason=none action=openStorePack params=pack:allRegionsBundle clamped=none landing=storePageAwaitingTap purchase=false saveWrite=false chars=50"),
        DeepLinkSandboxAuditCase(id: "dl-05-dotdot-traversal", kind: .deepLink, input: "alongtheline://openRegion?region=../../saves/slot1", expected: "dl-05-dotdot-traversal verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=50"),
        DeepLinkSandboxAuditCase(id: "dl-06-nul-byte", kind: .deepLink, input: "alongtheline://openLine?region=taiwan&line=west%00coast", expected: "dl-06-nul-byte verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=55"),
        DeepLinkSandboxAuditCase(id: "dl-07-double-slash", kind: .deepLink, input: "https://alongtheline.example//link/openRegion?region=taiwan", expected: "dl-07-double-slash verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=59"),
        DeepLinkSandboxAuditCase(id: "dl-08-foreign-host", kind: .deepLink, input: "https://alongtheline.example.evil.test/link/openRegion?region=taiwan", expected: "dl-08-foreign-host verdict=rejected reason=unknownHost action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=68"),
        DeepLinkSandboxAuditCase(id: "dl-09-value-129-chars", kind: .deepLink, input: "alongtheline://openLine?region=taiwan&line=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", expected: "dl-09-value-129-chars verdict=rejected reason=valueTooLong action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=172"),
        DeepLinkSandboxAuditCase(id: "dl-10-silent-buy-rejected", kind: .deepLink, input: "alongtheline://openStorePack?pack=allRegionsBundle&autoBuy=1", expected: "dl-10-silent-buy-rejected verdict=rejected reason=forbiddenSideEffect action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=60"),
        DeepLinkSandboxAuditCase(id: "dl-11-seed-out-of-range", kind: .deepLink, input: "alongtheline://openDailyChallenge?seed=4294967296", expected: "dl-11-seed-out-of-range verdict=rejected reason=outOfRange action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=49"),
        DeepLinkSandboxAuditCase(id: "dl-12-unlaunched-region-rejected", kind: .deepLink, input: "alongtheline://openRegion?region=japanTokyo", expected: "dl-12-unlaunched-region-rejected verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=43"),
        DeepLinkSandboxAuditCase(id: "dl-13-retired-pack-rejected", kind: .deepLink, input: "alongtheline://openStorePack?pack=regionPack.kansai", expected: "dl-13-retired-pack-rejected verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=51"),
        DeepLinkSandboxAuditCase(id: "sb-01-production-normal", kind: .sandbox, input: "launch appStoreRelease production 1;save*2;revenue;board;export", expected: "sb-01-production-normal env=productionAppStore save=mainSave mainWrites=2 previewWrites=0 revenueSent=1 revenueBlocked=0 boardSent=1 boardBlocked=0 demoUnlock=false exportable=true exports=1 exportsRejected=0 relatchRejected=0 demoIgnored=1"),
        DeepLinkSandboxAuditCase(id: "sb-02-storekit-sandbox-isolated", kind: .sandbox, input: "launch debug sandbox 0;save*3;revenue*2;board;export", expected: "sb-02-storekit-sandbox-isolated env=storeKitSandbox save=previewSlot mainWrites=0 previewWrites=3 revenueSent=0 revenueBlocked=2 boardSent=0 boardBlocked=1 demoUnlock=false exportable=false exports=0 exportsRejected=1 relatchRejected=0 demoIgnored=0"),
        DeepLinkSandboxAuditCase(id: "sb-03-review-demo-latched", kind: .sandbox, input: "launch appStoreRelease sandbox 1;save;revenue;board;export;launch appStoreRelease production 0;save", expected: "sb-03-review-demo-latched env=appReviewDemo save=previewSlot mainWrites=0 previewWrites=2 revenueSent=0 revenueBlocked=1 boardSent=0 boardBlocked=1 demoUnlock=true exportable=false exports=0 exportsRejected=1 relatchRejected=1 demoIgnored=0"),
        DeepLinkSandboxAuditCase(id: "sh-01-region-card-redacted", kind: .share, input: "region=Taipei;lat=25047700;lon=121517000;text=My line at 25.0477,121.5170 saved in /var/mobile/Containers/Data/save.json device 1F0E2D3C-4B5A-6978-8796-A5B4C3D2E1F0 TestFlight build", expected: "sh-01-region-card-redacted redactions=4 path=1 email=0 id=1 loc=1 word=1 area=Taipei coord=droppedForRegionName chars=57 after=\"My line at [loc] saved in [path] device [id] [word] build\""),
        DeepLinkSandboxAuditCase(id: "sh-02-coarse-card-redacted", kind: .share, input: "lat=-33868800;lon=-70123400;text=Mail rider@example.com idfv=A1B2C3 from ~/Documents/net.json debug-run on time", expected: "sh-02-coarse-card-redacted redactions=4 path=1 email=1 id=1 loc=0 word=1 area=~33S70W coord=coarsened chars=44 after=\"Mail [email] [id] from [path] [word] on time\""),
    ]

    /// FNV-1a 64 of the eighteen reference lines joined with "\n".
    public static let standardCasesDigestFNV1a64: UInt64 = 0xef65_0fad_131c_a384
}
