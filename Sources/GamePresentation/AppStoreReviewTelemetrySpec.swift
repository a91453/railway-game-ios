import Foundation

// MARK: - Decision 1526: APPSTORE-REVIEW-TELEMETRY-PRIVACY-SPEC

/// Decision 1526: the integer contract for two things the 1.0 build may
/// later do and does not do yet: ask for an App Store rating with the
/// system's review request, and send coarse, anonymous usage counts after
/// the player has said yes.
///
/// - The review request has two layers of limits (the system's three
///   requests a rolling year, and this game's one request per major version
///   and 45 days between requests), five silent guards (tutorial, crash,
///   deadlock, debt) that never ask a player who is having a bad moment,
///   and asks only after a clear good moment.
/// - Telemetry starts `undecided`, sends nothing before an explicit opt-in
///   after the privacy notice, and empties its queue the moment consent is
///   withdrawn.
/// - Every packet passes a firewall: only whitelisted events and fields,
///   no identifier keys, no value that looks like an e-mail address, IPv4
///   address, UUID, coordinate or long number; one bad field drops the
///   whole packet. Daily event and byte caps bound what can leave.
///
/// Pure values, no StoreKit and no network: ``AppStoreReviewTelemetryEngine``
/// computes every verdict from these numbers, and
/// `tools/release/review_telemetry_privacy_audit.py` recomputes the 16
/// reference cases from this file's text. Every number says where it comes
/// from (``AppStoreReviewTelemetrySourceLevel``); the `gameDefault` ones are
/// not yet calibrated and are the decision's pending list.

/// Where a number comes from.
enum AppStoreReviewTelemetrySourceLevel: String, Sendable, Equatable, Codable, CaseIterable {
    /// Arithmetic or a fixed frequency rule of the contract (the system's
    /// yearly quota, one request per version, the cooldown).
    case exactMath
    /// The game's own threshold, not yet calibrated against real play.
    case gameDefault
}

/// One named number of the decision, with its source.
struct AppStoreReviewTelemetryConstant: Sendable, Equatable, Codable {
    let id: String
    let value: Int
    let source: AppStoreReviewTelemetrySourceLevel
    let note: String
}

// MARK: - Review request

/// Where the player is with the tutorial.
enum AppStoreReviewTutorialState: String, Sendable, Equatable, Codable, CaseIterable {
    case inProgress
    case completed
    case skipped
}

/// A clear good moment the game reports at the instant it happens.
enum AppStoreReviewPositiveMomentKind: String, Sendable, Equatable, Codable, CaseIterable {
    /// The network's on-time share first passes the threshold (permille).
    case onTimeBreakthrough
    /// A whole region's lines reach a milestone (tier).
    case regionMilestone
    /// The network has run without a deadlock for this many simulated seconds.
    case stableNoDeadlock
}

struct AppStoreReviewPositiveMoment: Sendable, Equatable, Codable {
    let kind: AppStoreReviewPositiveMomentKind
    /// Permille, tier or simulated seconds, by ``kind``.
    let value: Int
}

/// One earlier review request: when (seconds) and under which major version.
struct AppStoreReviewPromptRecord: Sendable, Equatable, Codable {
    let atSeconds: Int
    let appMajorVersion: Int
}

/// Everything the review-request judge reads; integers and flags only.
struct AppStoreReviewPromptContext: Sendable, Equatable, Codable {
    let nowSeconds: Int
    let appMajorVersion: Int
    let history: [AppStoreReviewPromptRecord]
    let tutorial: AppStoreReviewTutorialState
    /// Complete train arrivals since the tutorial was skipped.
    let arrivalsSinceTutorialSkip: Int
    /// The last crash or save rescue, if any.
    let lastCrashOrRescueAtSeconds: Int?
    let activeDeadlockCount: Int
    let balanceBelowZero: Bool
    let playedMinutes: Int
    let moment: AppStoreReviewPositiveMoment?
}

enum AppStoreReviewPromptVerdict: String, Sendable, Equatable, Codable, CaseIterable {
    /// Ask now.
    case prompt
    /// A silent guard: the player is having a bad moment.
    case suppressed
    /// A frequency limit.
    case blocked
    /// No guard and no limit, but not a good enough moment yet.
    case notYet
}

/// Why, in the order the judge asks: guards, then limits, then the moment.
enum AppStoreReviewPromptReason: String, Sendable, Equatable, Codable, CaseIterable {
    case none
    case tutorialIncomplete
    case tutorialSkipWarmup
    case recentCrash
    case activeDeadlock
    case negativeBalance
    case rollingYearQuota
    case appVersionLimit
    case cooldown
    case playTimeBelowMinimum
    case noPositiveMoment
    case momentBelowThreshold
}

struct AppStoreReviewPromptDecision: Sendable, Equatable, Codable {
    let verdict: AppStoreReviewPromptVerdict
    let reason: AppStoreReviewPromptReason
    let yearPrompts: Int
    let versionPrompts: Int
    let daysSinceLast: Int?
    let hoursSinceCrash: Int?
}

// MARK: - Telemetry consent

/// Consent. The start is always `undecided`; nothing is ever on by default.
enum AppStoreReviewTelemetryConsentState: String, Sendable, Equatable, Codable, CaseIterable {
    case undecided
    case declined
    case optedIn
    case revoked
}

enum AppStoreReviewTelemetryConsentAction: String, Sendable, Equatable, Codable, CaseIterable {
    /// The privacy notice was shown in full.
    case presentNotice
    /// The player said yes after the notice.
    case accept
    /// The player said no (from `optedIn` this is a withdrawal).
    case decline
    /// The player withdrew consent.
    case revoke
}

// MARK: - Telemetry whitelist and firewall

/// How a whitelisted field's value must look.
enum AppStoreReviewTelemetryValueRule: Sendable, Equatable, Codable {
    /// Lower-case ASCII letters, digits and hyphens, starting with a letter.
    case slug
    /// A plain decimal integer in the closed range.
    case integerRange(Int, Int)
    /// One of a fixed list.
    case oneOf([String])
    /// One to three dot-separated numbers of one to three digits.
    case version
}

struct AppStoreReviewTelemetryFieldRule: Sendable, Equatable, Codable {
    let key: String
    let rule: AppStoreReviewTelemetryValueRule
}

/// A whitelisted event and the only fields it may carry.
struct AppStoreReviewTelemetryEventRule: Sendable, Equatable, Codable {
    let name: String
    let fields: [String]
}

struct AppStoreReviewTelemetryField: Sendable, Equatable, Codable {
    let key: String
    let value: String
}

struct AppStoreReviewTelemetryEvent: Sendable, Equatable, Codable {
    let name: String
    let fields: [AppStoreReviewTelemetryField]
}

/// Why the firewall called a field personal data. Checked in this order.
enum AppStoreReviewPIIRule: String, Sendable, Equatable, Codable, CaseIterable {
    case forbiddenKey
    case emailLike
    case ipv4Like
    case uuidLike
    case coordinateLike
    case longDigitRun
}

/// What happened to one submitted event. A key is shown only when it is a
/// plain lower-case key; anything else shows as `redacted`, so the log
/// never repeats what it refused.
enum AppStoreReviewTelemetryOutcome: Sendable, Equatable, Codable {
    case queued
    case droppedNoConsent
    case rejectedPII(key: String, rule: AppStoreReviewPIIRule)
    case rejectedUnlistedEvent
    case rejectedUnlistedField(key: String)
    case rejectedInvalid(key: String)
    case rejectedOversized
    case droppedDailyEventCap
    case droppedDailyByteCap

    var text: String {
        switch self {
        case .queued: "queued"
        case .droppedNoConsent: "droppedNoConsent"
        case let .rejectedPII(key, rule): "rejectedPII:\(key):\(rule.rawValue)"
        case .rejectedUnlistedEvent: "rejectedUnlistedEvent"
        case let .rejectedUnlistedField(key): "rejectedUnlisted:\(key)"
        case let .rejectedInvalid(key): "rejectedInvalid:\(key)"
        case .rejectedOversized: "rejectedOversized"
        case .droppedDailyEventCap: "droppedDailyEventCap"
        case .droppedDailyByteCap: "droppedDailyByteCap"
        }
    }
}

// MARK: - Scenarios and reference cases

/// One App Store review or player situation and the reference cases that
/// pin it.
struct AppStoreReviewTelemetryScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    /// The App Review Guideline it answers (5.6.1 reviews, 5.1.1 consent
    /// and collection, 5.1.2 use and sharing).
    let guideline: String
    let caseIDs: [String]
}

struct AppStoreReviewPromptReferenceCase: Sendable, Equatable, Codable {
    let id: String
    let context: AppStoreReviewPromptContext
    let expected: String
}

/// A telemetry case is a script of steps separated by `;`: `notice`,
/// `accept`, `decline`, `revoke`, `clock <seconds>`, `flush`, and
/// `send <event> key=value ...` (`send*N` repeats it N times).
struct AppStoreReviewTelemetryReferenceCase: Sendable, Equatable, Codable {
    let id: String
    let script: String
    let expected: String
}

// MARK: - The registry

enum AppStoreReviewTelemetryRegistry {
    // Units.
    static let secondsPerHour = 3600
    static let secondsPerDay = 86400
    // The review request's frequency limits.
    static let rollingYearDays = 365
    static let maxPromptsPerRollingYear = 3
    static let maxPromptsPerAppVersion = 1
    static let minCooldownDaysBetweenPrompts = 45
    // The silent guards.
    static let recentCrashWithinHours = 72
    static let tutorialSkipWarmupArrivals = 3
    // The good moment.
    static let minPlayMinutesBeforePrompt = 25
    static let onTimeBreakthroughPermille = 900
    static let regionMilestoneMinimumTier = 1
    static let stableNoDeadlockSeconds = 600
    // Telemetry size limits.
    static let telemetryBatchSize = 20
    static let maxEventsPerDay = 40
    static let maxBytesPerDay = 3072
    static let maxFieldsPerEvent = 6
    static let maxValueBytes = 32
    static let maxPlainKeyBytes = 32
    static let fieldSeparatorBytes = 2
    static let versionMaxParts = 3
    static let versionPartMaxDigits = 3
    // The firewall's patterns.
    static let ipv4Octets = 4
    static let ipv4OctetMaximum = 255
    static let ipv4OctetMaxDigits = 3
    static let uuidLength = 36
    static let coordinateFractionDigits = 4
    static let longDigitRunMinimum = 9

    /// The hyphenated UUID's hex group lengths (8-4-4-4-12).
    static let uuidGroupLengths = [8, 4, 4, 4, 12]

    static let constants: [AppStoreReviewTelemetryConstant] = [
        constant("secondsPerHour", 3600, .exactMath, "seconds in an hour"),
        constant("secondsPerDay", 86400, .exactMath, "seconds in a day"),
        constant("rollingYearDays", 365, .exactMath, "the system's rolling window for review requests"),
        constant("maxPromptsPerRollingYear", 3, .exactMath, "the system shows its review request at most three times in 365 days"),
        constant("maxPromptsPerAppVersion", 1, .exactMath, "one request per major version"),
        constant("minCooldownDaysBetweenPrompts", 45, .exactMath, "whole days between two requests"),
        constant("recentCrashWithinHours", 72, .gameDefault, "no request within this many hours of a crash or save rescue"),
        constant("tutorialSkipWarmupArrivals", 3, .gameDefault, "complete arrivals after skipping the tutorial"),
        constant("minPlayMinutesBeforePrompt", 25, .gameDefault, "minutes played before the first request"),
        constant("onTimeBreakthroughPermille", 900, .gameDefault, "on-time share that counts as a breakthrough"),
        constant("regionMilestoneMinimumTier", 1, .gameDefault, "lowest region milestone tier that counts"),
        constant("stableNoDeadlockSeconds", 600, .gameDefault, "simulated seconds without a deadlock that count"),
        constant("telemetryBatchSize", 20, .gameDefault, "events in one send"),
        constant("maxEventsPerDay", 40, .gameDefault, "events queued in one day"),
        constant("maxBytesPerDay", 3072, .gameDefault, "bytes queued in one day"),
        constant("maxFieldsPerEvent", 6, .gameDefault, "fields in one event"),
        constant("maxValueBytes", 32, .gameDefault, "bytes in one value"),
        constant("maxPlainKeyBytes", 32, .gameDefault, "longest key the log may repeat"),
        constant("fieldSeparatorBytes", 2, .exactMath, "the = and ; of each field in the size formula"),
        constant("versionMaxParts", 3, .exactMath, "major.minor.patch"),
        constant("versionPartMaxDigits", 3, .gameDefault, "digits of one version part"),
        constant("ipv4Octets", 4, .exactMath, "groups of an IPv4 address"),
        constant("ipv4OctetMaximum", 255, .exactMath, "largest IPv4 group"),
        constant("ipv4OctetMaxDigits", 3, .exactMath, "digits of an IPv4 group"),
        constant("uuidLength", 36, .exactMath, "characters of a hyphenated UUID"),
        constant("coordinateFractionDigits", 4, .gameDefault, "fraction digits that make a number look like a coordinate"),
        constant("longDigitRunMinimum", 9, .gameDefault, "digits in a row that look like an identifier"),
    ]

    // MARK: Whitelist

    static let fieldRules: [AppStoreReviewTelemetryFieldRule] = [
        field("region_id", .slug),
        field("milestone_tier", .integerRange(0, 9)),
        field("frame_bucket_ms", .oneOf(["8", "16", "33", "50", "100"])),
        field("device_tier", .oneOf(["low", "mid", "high"])),
        field("app_version", .version),
        field("language_code", .oneOf(["zh-Hant", "ja", "en"])),
    ]

    static let eventRules: [AppStoreReviewTelemetryEventRule] = [
        event("session_started", fields: ["app_version", "language_code", "device_tier"]),
        event("tutorial_finished", fields: ["app_version", "device_tier"]),
        event("region_milestone_reached", fields: ["region_id", "milestone_tier"]),
        event("frame_bucket_sample", fields: ["frame_bucket_ms", "device_tier"]),
        event("review_prompt_shown", fields: ["app_version"]),
    ]

    /// Keys that are refused whatever the event, compared after lower-casing
    /// and dropping `_`, `-`, `.` and spaces.
    static let forbiddenKeys: [String] = [
        "user_id", "apple_id", "email", "ip_address", "idfa", "idfv", "device_name",
        "latitude", "longitude", "save_raw_payload", "serial", "udid", "phone_number",
        "advertising_id",
    ]

    /// Parts of a key (split at anything not a letter or digit) that are
    /// refused on their own, so `contact_email` or `gps_lat` are caught too.
    static let forbiddenKeySegments: [String] = [
        "email", "idfa", "idfv", "udid", "serial", "latitude", "longitude", "lat", "lng", "lon",
        "gps", "ip", "phone",
    ]

    // MARK: 12 situations

    static let scenarios: [AppStoreReviewTelemetryScenario] = [
        scenario("s01-perfect-first-prompt", "完美正向時刻首次彈評", guideline: "5.6.1", cases: ["rv-01-perfect-first-prompt"]),
        scenario("s02-rolling-year-fourth", "365 天內第 4 次遭系統配額攔截", guideline: "5.6.1", cases: ["rv-02-rolling-year-fourth"]),
        scenario("s03-same-version-second", "同一主版本第 2 次遭版本上限攔截", guideline: "5.6.1", cases: ["rv-03-same-version-second"]),
        scenario("s04-cooldown-44-vs-45", "間隔 44 天遭冷卻攔截、45 天放行", guideline: "5.6.1", cases: ["rv-04-cooldown-44-days", "rv-05-cooldown-45-days"]),
        scenario("s05-crash-within-72h", "72 小時內剛遇閃退或存檔搶修遭靜音", guideline: "5.6.1", cases: ["rv-06-crash-71-hours"]),
        scenario("s06-active-deadlock", "線網當下有死結遭靜音", guideline: "5.6.1", cases: ["rv-07-active-deadlock"]),
        scenario("s07-negative-balance", "剛破產負債遭靜音", guideline: "5.6.1", cases: ["rv-08-negative-balance"]),
        scenario("s08-tutorial-skip-warmup", "跳過教學未滿 3 趟到達遭靜音", guideline: "5.6.1", cases: ["rv-09-tutorial-skip-warmup"]),
        scenario("s09-undecided-zero-transmit", "未決定同意時零封包外送", guideline: "5.1.1", cases: ["tm-01-undecided-zero-transmit"]),
        scenario("s10-opted-in-coarse-metrics", "同意後只送白名單粗粒度指標並受每日封頂", guideline: "5.1.2", cases: ["tm-02-opted-in-coarse-metrics", "tm-07-daily-event-cap"]),
        scenario("s11-revoke-purges-queue", "撤回同意立即清空待送佇列", guideline: "5.1.1", cases: ["tm-03-revoke-purges-queue"]),
        scenario("s12-pii-firewall", "夾帶識別符或位置的封包整包攔截並計數", guideline: "5.1.2", cases: ["tm-04-idfv-key-rejected", "tm-05-email-value-rejected", "tm-06-location-uuid-ip-rejected"]),
    ]

    // MARK: 16 reference cases

    static let promptCases: [AppStoreReviewPromptReferenceCase] = [
        promptCase("rv-01-perfect-first-prompt", now: 100_000_000, version: 1, history: [], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 0, negative: false, minutes: 40, moment: .onTimeBreakthrough, momentValue: 912, expected: "verdict=prompt reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=40 moment=onTimeBreakthrough:912"),
        promptCase("rv-02-rolling-year-fourth", now: 100_000_000, version: 4, history: [record(at: 74_080_000, version: 1), record(at: 82_720_000, version: 2), record(at: 91_360_000, version: 3)], tutorial: .completed, arrivals: 0, crashAt: 97_408_000, deadlocks: 0, negative: false, minutes: 300, moment: .regionMilestone, momentValue: 2, expected: "verdict=blocked reason=rollingYearQuota tutorial=completed arrivals=0 crashHours=720 deadlocks=0 negative=false yearPrompts=3 versionPrompts=0 daysSinceLast=100 minutes=300 moment=regionMilestone:2"),
        promptCase("rv-03-same-version-second", now: 100_000_000, version: 2, history: [record(at: 89_632_000, version: 2)], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 0, negative: false, minutes: 90, moment: .stableNoDeadlock, momentValue: 900, expected: "verdict=blocked reason=appVersionLimit tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=1 daysSinceLast=120 minutes=90 moment=stableNoDeadlock:900"),
        promptCase("rv-04-cooldown-44-days", now: 100_000_000, version: 2, history: [record(at: 96_198_400, version: 1)], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 0, negative: false, minutes: 60, moment: .onTimeBreakthrough, momentValue: 905, expected: "verdict=blocked reason=cooldown tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=0 daysSinceLast=44 minutes=60 moment=onTimeBreakthrough:905"),
        promptCase("rv-05-cooldown-45-days", now: 100_000_000, version: 2, history: [record(at: 96_112_000, version: 1)], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 0, negative: false, minutes: 60, moment: .onTimeBreakthrough, momentValue: 905, expected: "verdict=prompt reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=0 daysSinceLast=45 minutes=60 moment=onTimeBreakthrough:905"),
        promptCase("rv-06-crash-71-hours", now: 100_000_000, version: 1, history: [], tutorial: .completed, arrivals: 0, crashAt: 99_744_400, deadlocks: 0, negative: false, minutes: 120, moment: .onTimeBreakthrough, momentValue: 950, expected: "verdict=suppressed reason=recentCrash tutorial=completed arrivals=0 crashHours=71 deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=120 moment=onTimeBreakthrough:950"),
        promptCase("rv-07-active-deadlock", now: 100_000_000, version: 1, history: [], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 2, negative: false, minutes: 200, moment: .regionMilestone, momentValue: 3, expected: "verdict=suppressed reason=activeDeadlock tutorial=completed arrivals=0 crashHours=none deadlocks=2 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=200 moment=regionMilestone:3"),
        promptCase("rv-08-negative-balance", now: 100_000_000, version: 1, history: [], tutorial: .completed, arrivals: 0, crashAt: nil, deadlocks: 0, negative: true, minutes: 80, moment: .regionMilestone, momentValue: 1, expected: "verdict=suppressed reason=negativeBalance tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=true yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=80 moment=regionMilestone:1"),
        promptCase("rv-09-tutorial-skip-warmup", now: 100_000_000, version: 1, history: [], tutorial: .skipped, arrivals: 2, crashAt: nil, deadlocks: 0, negative: false, minutes: 30, moment: .stableNoDeadlock, momentValue: 640, expected: "verdict=suppressed reason=tutorialSkipWarmup tutorial=skipped arrivals=2 crashHours=none deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=30 moment=stableNoDeadlock:640"),
    ]

    static let telemetryCases: [AppStoreReviewTelemetryReferenceCase] = [
        telemetryCase("tm-01-undecided-zero-transmit", script: "send session_started app_version=1.0.0 language_code=zh-Hant device_tier=mid;send region_milestone_reached region_id=taipei milestone_tier=1;send frame_bucket_sample frame_bucket_ms=16 idfv=6F9619FF-8B86-D011-B42D-00C04FC964FF;flush", expected: "consent=undecided notice=false queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=3 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=droppedNoConsent"),
        telemetryCase("tm-02-opted-in-coarse-metrics", script: "notice;accept;send session_started app_version=1.0.0 language_code=zh-Hant device_tier=mid;send region_milestone_reached region_id=taipei-basin milestone_tier=2;send frame_bucket_sample frame_bucket_ms=16 device_tier=mid;flush", expected: "consent=optedIn notice=true queued=0 transmitted=3 transmittedBytes=189 batches=1 droppedNoConsent=0 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=queued"),
        telemetryCase("tm-03-revoke-purges-queue", script: "notice;accept;send*3 frame_bucket_sample frame_bucket_ms=33 device_tier=low;revoke;send frame_bucket_sample frame_bucket_ms=16 device_tier=low;flush", expected: "consent=revoked notice=false queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=1 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=3 last=droppedNoConsent"),
        telemetryCase("tm-04-idfv-key-rejected", script: "notice;accept;send frame_bucket_sample frame_bucket_ms=16 idfv=6F9619FF-8B86-D011-B42D-00C04FC964FF;flush", expected: "consent=optedIn notice=true queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=0 rejectedPII=1 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedPII:idfv:forbiddenKey"),
        telemetryCase("tm-05-email-value-rejected", script: "notice;accept;send region_milestone_reached region_id=taipei milestone_tier=1;send region_milestone_reached region_id=player@example.com milestone_tier=1;flush", expected: "consent=optedIn notice=true queued=0 transmitted=1 transmittedBytes=58 batches=1 droppedNoConsent=0 rejectedPII=1 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedPII:region_id:emailLike"),
        telemetryCase("tm-06-location-uuid-ip-rejected", script: "notice;accept;send session_started app_version=1.0.0 latitude=25.047800;send region_milestone_reached region_id=6f9619ff-8b86-d011-b42d-00c04fc964ff;send frame_bucket_sample frame_bucket_ms=16 device_tier=10.0.0.1;send session_started app_version=1.0.0 player_label=north;flush", expected: "consent=optedIn notice=true queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=0 rejectedPII=3 rejectedUnlisted=1 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedUnlisted:player_label"),
        telemetryCase("tm-07-daily-event-cap", script: "notice;accept;clock 86400;send*41 frame_bucket_sample frame_bucket_ms=16 device_tier=mid;flush;flush;flush", expected: "consent=optedIn notice=true queued=0 transmitted=40 transmittedBytes=2160 batches=2 droppedNoConsent=0 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=1 purged=0 last=droppedDailyEventCap"),
    ]

    // MARK: Builders

    private static func constant(_ id: String, _ value: Int, _ source: AppStoreReviewTelemetrySourceLevel, _ note: String) -> AppStoreReviewTelemetryConstant {
        AppStoreReviewTelemetryConstant(id: id, value: value, source: source, note: note)
    }

    private static func field(_ key: String, _ rule: AppStoreReviewTelemetryValueRule) -> AppStoreReviewTelemetryFieldRule {
        AppStoreReviewTelemetryFieldRule(key: key, rule: rule)
    }

    private static func event(_ name: String, fields: [String]) -> AppStoreReviewTelemetryEventRule {
        AppStoreReviewTelemetryEventRule(name: name, fields: fields)
    }

    private static func scenario(_ id: String, _ title: String, guideline: String, cases: [String]) -> AppStoreReviewTelemetryScenario {
        AppStoreReviewTelemetryScenario(id: id, title: title, guideline: guideline, caseIDs: cases)
    }

    private static func record(at seconds: Int, version: Int) -> AppStoreReviewPromptRecord {
        AppStoreReviewPromptRecord(atSeconds: seconds, appMajorVersion: version)
    }

    private static func promptCase(
        _ id: String, now: Int, version: Int, history: [AppStoreReviewPromptRecord],
        tutorial: AppStoreReviewTutorialState, arrivals: Int, crashAt: Int?, deadlocks: Int,
        negative: Bool, minutes: Int, moment: AppStoreReviewPositiveMomentKind?, momentValue: Int,
        expected: String
    ) -> AppStoreReviewPromptReferenceCase {
        let context = AppStoreReviewPromptContext(
            nowSeconds: now, appMajorVersion: version, history: history, tutorial: tutorial,
            arrivalsSinceTutorialSkip: arrivals, lastCrashOrRescueAtSeconds: crashAt,
            activeDeadlockCount: deadlocks, balanceBelowZero: negative, playedMinutes: minutes,
            moment: moment.map { AppStoreReviewPositiveMoment(kind: $0, value: momentValue) }
        )
        return AppStoreReviewPromptReferenceCase(id: id, context: context, expected: expected)
    }

    private static func telemetryCase(_ id: String, script: String, expected: String) -> AppStoreReviewTelemetryReferenceCase {
        AppStoreReviewTelemetryReferenceCase(id: id, script: script, expected: expected)
    }

    // MARK: Lookups

    static func constant(_ id: String) -> AppStoreReviewTelemetryConstant? {
        constants.first { $0.id == id }
    }

    static func fieldRule(_ key: String) -> AppStoreReviewTelemetryFieldRule? {
        fieldRules.first { $0.key == key }
    }

    static func eventRule(_ name: String) -> AppStoreReviewTelemetryEventRule? {
        eventRules.first { $0.name == name }
    }

    /// Every reference case id, prompt cases first, in order.
    static var referenceCaseIDs: [String] {
        promptCases.map(\.id) + telemetryCases.map(\.id)
    }
}
