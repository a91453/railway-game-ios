import Foundation

// Decision 1565, aligned by Decision 1653 (docs/decisions/1653.md): the
// deterministic engine of the deep-link sanitizer, the environment isolation
// state machine and the share-card redactor. Integer and ASCII rules only, so
// the Python audit (`tools/ui-checks/appstore_deeplink_sandbox_guard_audit.py`)
// can recompute every reference line on its own.

/// A malformed audit script (a contract error, not a player's input).
public enum DeepLinkSandboxScriptError: Error, Sendable, Equatable, Hashable {
    case badCommand(String)
    case badInput(String)
}

public enum AppStoreDeepLinkSandboxGuardEngine {
    typealias Registry = AppStoreDeepLinkSandboxGuardRegistry

    // MARK: - ASCII helpers

    static func lower(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        if scalar.value >= 65, scalar.value <= 90, let lowered = Unicode.Scalar(scalar.value + 32) {
            return lowered
        }
        return scalar
    }

    static func asciiLowercased(_ text: String) -> String {
        var view = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            view.append(lower(scalar))
        }
        return String(view)
    }

    static func isDigit(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 48 && scalar.value <= 57 }
    static func isLowerLetter(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 97 && scalar.value <= 122 }
    static func isUpperLetter(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 65 && scalar.value <= 90 }
    static func isHex(_ scalar: Unicode.Scalar) -> Bool {
        isDigit(scalar) || (scalar.value >= 97 && scalar.value <= 102) || (scalar.value >= 65 && scalar.value <= 70)
    }

    /// The characters a link may hold after its scheme: unreserved ASCII,
    /// `/`, `?`, `=` and `&`.
    static func isLinkCharacter(_ scalar: Unicode.Scalar) -> Bool {
        if isDigit(scalar) || isLowerLetter(scalar) || isUpperLetter(scalar) { return true }
        return "-._~/?=&".unicodeScalars.contains(scalar)
    }

    static func charCount(_ text: String) -> Int64 { Int64(text.unicodeScalars.count) }

    // MARK: - Deep links

    static func scalars(_ text: String) -> [Unicode.Scalar] { Array(text.unicodeScalars) }

    static func string(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        String(String.UnicodeScalarView(slice))
    }

    /// The first index of `needle` in `haystack`, compared scalar by scalar
    /// (never by canonical equivalence, so Python finds the same).
    static func find(_ needle: [Unicode.Scalar], in haystack: [Unicode.Scalar]) -> Int? {
        guard !needle.isEmpty, haystack.count >= needle.count else { return nil }
        for start in 0...(haystack.count - needle.count) where Array(haystack[start..<(start + needle.count)]) == needle {
            return start
        }
        return nil
    }

    static func hasPrefix(_ haystack: [Unicode.Scalar], _ prefix: String) -> Bool {
        let needle = scalars(prefix)
        return haystack.count >= needle.count && Array(haystack[0..<needle.count]) == needle
    }

    static func same(_ left: [Unicode.Scalar], _ right: String) -> Bool { left == scalars(right) }

    /// Sanitizes a raw deep link. Checks run in the fixed order of
    /// `DeepLinkSandboxRejection`; the first failure is the answer.
    public static func sanitize(_ raw: String, todayDayIndex: Int64) -> DeepLinkSandboxLinkVerdict {
        let all = scalars(raw)
        if all.isEmpty { return .rejected(.emptyInput) }
        if Int64(all.count) > Registry.maxURLChars { return .rejected(.urlTooLong) }

        guard let separator = find(scalars("://"), in: all) else { return .rejected(.unknownScheme) }
        let scheme = all[0..<separator].map(lower)
        let isCustom = same(scheme, Registry.customScheme)
        guard isCustom || same(scheme, Registry.universalLinkScheme) else { return .rejected(.unknownScheme) }
        let tail = Array(all[(separator + 3)...])

        let lowered = tail.map(lower)
        for marker in Registry.traversalMarkers where find(scalars(marker), in: lowered) != nil {
            return .rejected(.pathTraversal)
        }
        for scalar in tail where !isLinkCharacter(scalar) {
            return .rejected(.disallowedCharacter)
        }
        // From here on the text is printable ASCII.
        let remainder = string(tail[...])

        let pathPart: String
        let queryPart: String?
        if let question = remainder.firstIndex(of: "?") {
            pathPart = String(remainder[remainder.startIndex..<question])
            queryPart = String(remainder[remainder.index(after: question)...])
        } else {
            pathPart = remainder
            queryPart = nil
        }
        let authority: String
        let path: String
        if let slash = pathPart.firstIndex(of: "/") {
            authority = String(pathPart[pathPart.startIndex..<slash])
            path = String(pathPart[slash...])
        } else {
            authority = pathPart
            path = ""
        }

        let actionName: String
        if isCustom {
            actionName = authority
            guard path.isEmpty || path == "/" else { return .rejected(.unknownPath) }
        } else {
            guard asciiLowercased(authority) == Registry.universalLinkHost else { return .rejected(.unknownHost) }
            guard path.hasPrefix(Registry.universalLinkPathPrefix) else { return .rejected(.unknownPath) }
            let rest = String(path.dropFirst(Registry.universalLinkPathPrefix.count))
            guard !rest.isEmpty, !rest.contains("/") else { return .rejected(.unknownPath) }
            actionName = rest
        }
        guard let action = DeepLinkSandboxAction(rawValue: actionName) else { return .rejected(.unknownAction) }

        // Query items.
        var items: [(DeepLinkSandboxParameter, String)] = []
        if let query = queryPart, !query.isEmpty {
            if query.contains("?") { return .rejected(.malformedQuery) }
            let pieces = query.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
            if Int64(pieces.count) > Registry.maxQueryItems { return .rejected(.tooManyParameters) }
            let allowed = Registry.requiredParameters(of: action) + Registry.optionalParameters(of: action)
            for piece in pieces {
                let parts = piece.split(separator: "=", omittingEmptySubsequences: false).map(String.init)
                guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return .rejected(.malformedQuery) }
                let key = parts[0]
                let value = parts[1]
                if charCount(value) > Registry.maxQueryValueChars { return .rejected(.valueTooLong) }
                if Registry.forbiddenSideEffectKeys.contains(asciiLowercased(key)) { return .rejected(.forbiddenSideEffect) }
                guard let parameter = DeepLinkSandboxParameter(rawValue: key), allowed.contains(parameter) else {
                    return .rejected(.unknownParameter)
                }
                if items.contains(where: { item in item.0 == parameter }) { return .rejected(.duplicateParameter) }
                items.append((parameter, value))
            }
        }
        for required in Registry.requiredParameters(of: action) where !items.contains(where: { item in item.0 == required }) {
            return .rejected(.missingParameter)
        }

        // Values, in the parameters' declared order.
        var normalized: [DeepLinkSandboxRouteParameter] = []
        var clamped: [DeepLinkSandboxParameter] = []
        for parameter in DeepLinkSandboxParameter.allCases {
            guard let value = items.first(where: { item in item.0 == parameter })?.1 else { continue }
            switch parameter {
            case .region:
                guard Registry.allowedRegionIDs.contains(value) else { return .rejected(.invalidValue) }
                normalized.append(DeepLinkSandboxRouteParameter(.region, value))
            case .line:
                guard isLineSlug(value) else { return .rejected(.invalidValue) }
                normalized.append(DeepLinkSandboxRouteParameter(.line, value))
            case .pack:
                guard Registry.allowedPackIDs.contains(value) else { return .rejected(.invalidValue) }
                normalized.append(DeepLinkSandboxRouteParameter(.pack, value))
            case .zoom:
                guard let number = parseNumber(value) else { return .rejected(.invalidValue) }
                let kept = min(max(number, Registry.minZoomLevel), Registry.maxZoomLevel)
                if kept != number { clamped.append(.zoom) }
                normalized.append(DeepLinkSandboxRouteParameter(.zoom, String(kept)))
            case .day:
                guard let number = parseNumber(value) else { return .rejected(.invalidValue) }
                let earliest = todayDayIndex - (Registry.dailyChallengeArchiveDays - 1)
                let kept = min(max(number, earliest), todayDayIndex)
                if kept != number { clamped.append(.day) }
                normalized.append(DeepLinkSandboxRouteParameter(.day, String(kept)))
            case .seed:
                guard let number = parseNumber(value) else { return .rejected(.invalidValue) }
                guard number <= Registry.seedMaximum else { return .rejected(.outOfRange) }
                normalized.append(DeepLinkSandboxRouteParameter(.seed, String(number)))
            }
        }
        if action == .openDailyChallenge, !normalized.contains(where: { item in item.parameter == .day }) {
            normalized.append(DeepLinkSandboxRouteParameter(.day, String(todayDayIndex)))
        }
        normalized.sort { left, right in left.parameter.rawValue < right.parameter.rawValue }
        clamped.sort { left, right in left.rawValue < right.rawValue }
        return .accepted(DeepLinkSandboxRoute(
            action: action,
            parameters: normalized,
            clampedParameters: clamped,
            landing: Registry.landing(of: action),
            purchaseTriggered: false,
            saveSlotWritten: false
        ))
    }

    /// A line slug: a lower-case letter, then lower-case letters, digits or
    /// `-`, at most `maxLineIDChars` long.
    static func isLineSlug(_ value: String) -> Bool {
        let scalars = Array(value.unicodeScalars)
        guard let first = scalars.first, isLowerLetter(first), Int64(scalars.count) <= Registry.maxLineIDChars else { return false }
        return scalars.allSatisfy { scalar in isLowerLetter(scalar) || isDigit(scalar) || scalar == "-" }
    }

    /// A non-negative decimal of 1 to `maxNumberDigits` digits, no leading zero.
    static func parseNumber(_ value: String) -> Int64? {
        let scalars = Array(value.unicodeScalars)
        guard !scalars.isEmpty, Int64(scalars.count) <= Registry.maxNumberDigits, scalars.allSatisfy(isDigit) else { return nil }
        if scalars.count > 1, scalars[0] == "0" { return nil }
        var number: Int64 = 0
        for scalar in scalars {
            number = number * 10 + Int64(scalar.value - 48)
        }
        return number
    }

    // MARK: - Environments

    /// Resolves the environment from the launch signals. A demo request is
    /// honoured only in a Release build outside production.
    public static func resolveEnvironment(_ signals: DeepLinkSandboxLaunchSignals) -> DeepLinkSandboxEnvironment {
        if signals.storeEnvironment == .production { return .productionAppStore }
        if signals.reviewDemoRequested, signals.buildChannel == .appStoreRelease { return .appReviewDemo }
        if signals.buildChannel == .testFlightBeta { return .testFlightBeta }
        return .storeKitSandbox
    }

    /// The policy of an environment; before launch (`nil`) the most
    /// restrictive one, the sandbox's.
    public static func policy(for environment: DeepLinkSandboxEnvironment?) -> DeepLinkSandboxIsolationPolicy {
        switch environment ?? .storeKitSandbox {
        case .productionAppStore:
            return DeepLinkSandboxIsolationPolicy(
                environment: .productionAppStore, revenueAnalyticsAllowed: true, leaderboardUploadAllowed: true,
                saveTarget: .mainSave, demoShowcaseUnlocked: false, exportableToMainSave: true)
        case .testFlightBeta:
            return DeepLinkSandboxIsolationPolicy(
                environment: .testFlightBeta, revenueAnalyticsAllowed: false, leaderboardUploadAllowed: false,
                saveTarget: .mainSave, demoShowcaseUnlocked: false, exportableToMainSave: true)
        case .storeKitSandbox:
            return DeepLinkSandboxIsolationPolicy(
                environment: .storeKitSandbox, revenueAnalyticsAllowed: false, leaderboardUploadAllowed: false,
                saveTarget: .previewSlot, demoShowcaseUnlocked: false, exportableToMainSave: false)
        case .appReviewDemo:
            return DeepLinkSandboxIsolationPolicy(
                environment: .appReviewDemo, revenueAnalyticsAllowed: false, leaderboardUploadAllowed: false,
                saveTarget: .previewSlot, demoShowcaseUnlocked: true, exportableToMainSave: false)
        }
    }

    /// Applies one event. The environment latches at the first launch; a
    /// later launch never changes it.
    public static func apply(_ event: DeepLinkSandboxIsolationEvent, to ledger: DeepLinkSandboxIsolationLedger) -> DeepLinkSandboxIsolationLedger {
        var next = ledger
        let current = policy(for: ledger.environment)
        switch event {
        case .launch(let signals):
            if ledger.environment != nil {
                next.relatchRejected += 1
            } else {
                next.environment = resolveEnvironment(signals)
                if signals.reviewDemoRequested, next.environment != .appReviewDemo {
                    next.demoRequestsIgnored += 1
                }
            }
        case .saveWrite:
            if current.saveTarget == .mainSave { next.mainSaveWrites += 1 } else { next.previewWrites += 1 }
        case .revenueEvent:
            if current.revenueAnalyticsAllowed { next.revenueSent += 1 } else { next.revenueBlocked += 1 }
        case .leaderboardUpload:
            if current.leaderboardUploadAllowed { next.leaderboardSent += 1 } else { next.leaderboardBlocked += 1 }
        case .exportToMainSave:
            if current.exportableToMainSave { next.exports += 1 } else { next.exportsRejected += 1 }
        }
        return next
    }

    // MARK: - Share cards

    /// Redacts a share card: each space-separated token is checked for a
    /// local path, an e-mail, a device identifier, a position and a build
    /// word, in that order; the coordinate becomes the region name or a
    /// whole-degree area, never the raw value.
    public static func redact(_ card: DeepLinkSandboxShareCardInput) -> DeepLinkSandboxShareCardResult {
        var counts: [DeepLinkSandboxRedactionKind: Int64] = [:]
        var out: [String] = []
        for token in card.text.unicodeScalars.split(separator: " ", omittingEmptySubsequences: false) {
            let text = String(String.UnicodeScalarView(token))
            if let kind = redactionKind(of: text) {
                counts[kind, default: 0] += 1
                out.append("[" + kind.rawValue + "]")
            } else {
                out.append(text)
            }
        }
        var joined = out.joined(separator: " ")
        if charCount(joined) > Registry.maxShareTextChars {
            joined = String(String.UnicodeScalarView(joined.unicodeScalars.prefix(Int(Registry.maxShareTextChars))))
        }

        let area: String
        let handling: DeepLinkSandboxCoordinateHandling
        let hasCoordinate = card.latitudeMicroDegrees != nil || card.longitudeMicroDegrees != nil
        if !card.regionName.isEmpty {
            area = card.regionName
            handling = hasCoordinate ? .droppedForRegionName : .none
        } else if let lat = card.latitudeMicroDegrees, let lon = card.longitudeMicroDegrees,
                  lat >= -Registry.latitudeLimitMicroDegrees, lat <= Registry.latitudeLimitMicroDegrees,
                  lon >= -Registry.longitudeLimitMicroDegrees, lon <= Registry.longitudeLimitMicroDegrees {
            let latDegrees = abs(lat) / Registry.microDegreesPerDegree
            let lonDegrees = abs(lon) / Registry.microDegreesPerDegree
            area = "~" + String(latDegrees) + (lat < 0 ? "S" : "N") + String(lonDegrees) + (lon < 0 ? "W" : "E")
            handling = .coarsened
        } else {
            area = "none"
            handling = hasCoordinate ? .invalidDropped : .none
        }
        return DeepLinkSandboxShareCardResult(
            text: joined, area: area, coordinate: handling,
            pathCount: counts[.path, default: 0], emailCount: counts[.email, default: 0],
            idCount: counts[.id, default: 0], locCount: counts[.loc, default: 0], wordCount: counts[.word, default: 0])
    }

    static func redactionKind(of token: String) -> DeepLinkSandboxRedactionKind? {
        let lowered = scalars(token).map(lower)
        let slashes = lowered.filter { scalar in scalar == "/" }.count
        if hasPrefix(lowered, "~/") || hasPrefix(lowered, "file:") || (hasPrefix(lowered, "/") && slashes >= 2) {
            return .path
        }
        if lowered.contains("@") { return .email }
        if let equals = lowered.firstIndex(of: "="),
           Registry.deviceKeys.contains(where: { key in same(Array(lowered[0..<equals]), key) }) {
            return .id
        }
        if containsUUID(lowered) || containsHexRun(lowered) { return .id }
        if containsCoordinateDecimal(lowered) { return .loc }
        if Registry.forbiddenShareMarkers.contains(where: { marker in find(scalars(marker), in: lowered) != nil }) {
            return .word
        }
        return nil
    }

    static func containsUUID(_ scalars: [Unicode.Scalar]) -> Bool {
        let length = Int(Registry.uuidLength)
        guard scalars.count >= length else { return false }
        for start in 0...(scalars.count - length) {
            var ok = true
            for offset in 0..<length {
                let scalar = scalars[start + offset]
                let hyphen = offset == 8 || offset == 13 || offset == 18 || offset == 23
                if hyphen ? scalar != "-" : !isHex(scalar) {
                    ok = false
                    break
                }
            }
            if ok { return true }
        }
        return false
    }

    /// A run of at least `deviceHexRunMinimum` hex digits with a digit in it.
    static func containsHexRun(_ scalars: [Unicode.Scalar]) -> Bool {
        var run: Int64 = 0
        var hasDigit = false
        for scalar in scalars {
            if isHex(scalar) {
                run += 1
                if isDigit(scalar) { hasDigit = true }
                if run >= Registry.deviceHexRunMinimum, hasDigit { return true }
            } else {
                run = 0
                hasDigit = false
            }
        }
        return false
    }

    /// A digit, a `.`, then at least `coordinateFractionDigits` digits.
    static func containsCoordinateDecimal(_ scalars: [Unicode.Scalar]) -> Bool {
        let need = Int(Registry.coordinateFractionDigits)
        for index in scalars.indices where scalars[index] == "." && index > 0 && isDigit(scalars[index - 1]) {
            var digits = 0
            var cursor = index + 1
            while cursor < scalars.count, isDigit(scalars[cursor]) {
                digits += 1
                cursor += 1
            }
            if digits >= need { return true }
        }
        return false
    }

    // MARK: - Reference lines

    public static func format(_ verdict: DeepLinkSandboxLinkVerdict, id: String, raw: String) -> String {
        let chars = "chars=" + String(charCount(raw))
        switch verdict {
        case .rejected(let reason):
            return [id, "verdict=rejected", "reason=" + reason.rawValue, "action=none", "params=none", "clamped=none",
                    "landing=none", "purchase=false", "saveWrite=false", chars].joined(separator: " ")
        case .accepted(let route):
            let params = route.parameters.map { item in item.parameter.rawValue + ":" + item.value }.joined(separator: ",")
            let clamped = route.clampedParameters.isEmpty ? "none" : route.clampedParameters.map(\.rawValue).joined(separator: ",")
            return [id, "verdict=accepted", "reason=none", "action=" + route.action.rawValue,
                    "params=" + (params.isEmpty ? "none" : params), "clamped=" + clamped,
                    "landing=" + route.landing.rawValue, "purchase=" + String(route.purchaseTriggered),
                    "saveWrite=" + String(route.saveSlotWritten), chars].joined(separator: " ")
        }
    }

    public static func format(_ ledger: DeepLinkSandboxIsolationLedger, id: String) -> String {
        let current = policy(for: ledger.environment)
        return [
            id, "env=" + (ledger.environment?.rawValue ?? "unresolved"), "save=" + current.saveTarget.rawValue,
            "mainWrites=" + String(ledger.mainSaveWrites), "previewWrites=" + String(ledger.previewWrites),
            "revenueSent=" + String(ledger.revenueSent), "revenueBlocked=" + String(ledger.revenueBlocked),
            "boardSent=" + String(ledger.leaderboardSent), "boardBlocked=" + String(ledger.leaderboardBlocked),
            "demoUnlock=" + String(current.demoShowcaseUnlocked), "exportable=" + String(current.exportableToMainSave),
            "exports=" + String(ledger.exports), "exportsRejected=" + String(ledger.exportsRejected),
            "relatchRejected=" + String(ledger.relatchRejected), "demoIgnored=" + String(ledger.demoRequestsIgnored),
        ].joined(separator: " ")
    }

    public static func format(_ result: DeepLinkSandboxShareCardResult, id: String) -> String {
        [
            id, "redactions=" + String(result.totalRedactions), "path=" + String(result.pathCount),
            "email=" + String(result.emailCount), "id=" + String(result.idCount), "loc=" + String(result.locCount),
            "word=" + String(result.wordCount), "area=" + result.area, "coord=" + result.coordinate.rawValue,
            "chars=" + String(charCount(result.text)), "after=\"" + result.text + "\"",
        ].joined(separator: " ")
    }

    /// Runs a sandbox script: `launch <channel> <store> <0|1>`, `save`,
    /// `revenue`, `board`, `export`, each verb optionally `*N`, split by `;`.
    public static func runSandboxScript(_ script: String) throws -> DeepLinkSandboxIsolationLedger {
        var ledger = DeepLinkSandboxIsolationLedger()
        for step in script.split(separator: ";").map(String.init) {
            let words = step.split(separator: " ").map(String.init)
            guard let head = words.first else { throw DeepLinkSandboxScriptError.badCommand(step) }
            let verbParts = head.split(separator: "*").map(String.init)
            var repeats: Int64 = 1
            if verbParts.count == 2 {
                guard let count = parseNumber(verbParts[1]), count > 0 else { throw DeepLinkSandboxScriptError.badCommand(step) }
                repeats = count
            } else if verbParts.count != 1 {
                throw DeepLinkSandboxScriptError.badCommand(step)
            }
            let event: DeepLinkSandboxIsolationEvent
            switch verbParts[0] {
            case "launch":
                guard words.count == 4,
                      let channel = DeepLinkSandboxBuildChannel(rawValue: words[1]),
                      let store = DeepLinkSandboxStoreEnvironment(rawValue: words[2]),
                      words[3] == "0" || words[3] == "1" else { throw DeepLinkSandboxScriptError.badCommand(step) }
                event = .launch(DeepLinkSandboxLaunchSignals(buildChannel: channel, storeEnvironment: store, reviewDemoRequested: words[3] == "1"))
            case "save": event = .saveWrite
            case "revenue": event = .revenueEvent
            case "board": event = .leaderboardUpload
            case "export": event = .exportToMainSave
            default: throw DeepLinkSandboxScriptError.badCommand(step)
            }
            if verbParts[0] != "launch", words.count != 1 { throw DeepLinkSandboxScriptError.badCommand(step) }
            for _ in 0..<repeats {
                ledger = apply(event, to: ledger)
            }
        }
        return ledger
    }

    /// Reads a share script: `region=…;lat=…;lon=…;text=…`, `text=` last
    /// (the text runs to the end and may hold `;`).
    public static func parseShareScript(_ script: String) throws -> DeepLinkSandboxShareCardInput {
        var region = ""
        var lat: Int64?
        var lon: Int64?
        var rest = Substring(script)
        while !rest.isEmpty {
            if rest.hasPrefix("text=") {
                return DeepLinkSandboxShareCardInput(text: String(rest.dropFirst(5)), regionName: region,
                                                     latitudeMicroDegrees: lat, longitudeMicroDegrees: lon)
            }
            guard let semicolon = rest.firstIndex(of: ";") else { throw DeepLinkSandboxScriptError.badInput(script) }
            let field = String(rest[rest.startIndex..<semicolon])
            rest = rest[rest.index(after: semicolon)...]
            if field.hasPrefix("region=") {
                region = String(field.dropFirst(7))
            } else if field.hasPrefix("lat=") {
                lat = try signedNumber(String(field.dropFirst(4)))
            } else if field.hasPrefix("lon=") {
                lon = try signedNumber(String(field.dropFirst(4)))
            } else {
                throw DeepLinkSandboxScriptError.badInput(field)
            }
        }
        throw DeepLinkSandboxScriptError.badInput(script)
    }

    static func signedNumber(_ text: String) throws -> Int64 {
        if text.hasPrefix("-"), let value = parseNumber(String(text.dropFirst())) { return -value }
        if let value = parseNumber(text) { return value }
        throw DeepLinkSandboxScriptError.badInput(text)
    }

    public static func runCase(_ item: DeepLinkSandboxAuditCase) throws -> String {
        switch item.kind {
        case .deepLink:
            return format(sanitize(item.input, todayDayIndex: Registry.referenceTodayDayIndex), id: item.id, raw: item.input)
        case .sandbox:
            return format(try runSandboxScript(item.input), id: item.id)
        case .share:
            return format(redact(try parseShareScript(item.input)), id: item.id)
        }
    }

    public static func referenceLines() throws -> [String] {
        try Registry.standardAuditCases.map(runCase)
    }

    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    /// Every contract property the engine can check on itself; empty when sound.
    public static func selfCheck() -> [String] {
        var problems: [String] = []
        if Registry.standardScenarios.count != 12 { problems.append("scenarios") }
        if Registry.standardAuditCases.count != 18 { problems.append("cases") }
        if Registry.allowedRegionIDs != AppStoreIAPEntitlementRegistry.regions.map(\.rawValue) {
            problems.append("allowedRegionIDs drift")
        }
        if Registry.allowedPackIDs != AppStoreIAPEntitlementRegistry.storeKitProductKinds.map(\.rawValue) {
            problems.append("allowedPackIDs drift")
        }
        for packID in Registry.allowedPackIDs {
            guard let product = IAPProduct(key: packID), product.isWellFormed, product.isStoreKitProduct else {
                problems.append("non-storekit pack " + packID)
                continue
            }
        }
        let ids = Registry.standardAuditCases.map(\.id)
        if Set(ids).count != ids.count { problems.append("duplicate case id") }
        for scenario in Registry.standardScenarios {
            for caseID in scenario.caseIDs where !ids.contains(caseID) {
                problems.append("scenario " + scenario.id + " names " + caseID)
            }
        }
        let covered = Set(Registry.standardScenarios.flatMap(\.caseIDs))
        for id in ids where !covered.contains(id) {
            problems.append("case " + id + " in no scenario")
        }
        do {
            let lines = try referenceLines()
            for (line, item) in zip(lines, Registry.standardAuditCases) where line != item.expected {
                problems.append("line " + item.id)
            }
            if fnv1a64(lines.joined(separator: "\n")) != Registry.standardCasesDigestFNV1a64 {
                problems.append("digest")
            }
        } catch {
            problems.append("script error")
        }
        for item in Registry.standardAuditCases where item.kind == .deepLink {
            let verdict = sanitize(item.input, todayDayIndex: Registry.referenceTodayDayIndex)
            if verdict.purchaseTriggered || verdict.saveSlotWritten {
                problems.append("side effect " + item.id)
            }
            if case .rejected = verdict {
                if verdict.landing != nil || verdict.rejectedFallback != .ignoreSilently {
                    problems.append("fallback " + item.id)
                }
            }
        }
        for environment in DeepLinkSandboxEnvironment.allCases {
            let rule = policy(for: environment)
            let isolated = environment == .storeKitSandbox || environment == .appReviewDemo
            if isolated, rule.revenueAnalyticsAllowed || rule.leaderboardUploadAllowed || rule.saveTarget != .previewSlot || rule.exportableToMainSave {
                problems.append("isolation " + environment.rawValue)
            }
            if rule.demoShowcaseUnlocked != (environment == .appReviewDemo) {
                problems.append("demo unlock " + environment.rawValue)
            }
        }
        return problems
    }
}
