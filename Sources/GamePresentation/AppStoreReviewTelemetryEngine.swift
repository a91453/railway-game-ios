import Foundation

// MARK: - Decision 1526: the engine

/// Decision 1526: the review-request judge, the consent state machine and
/// its send queue, the personal-data firewall, and the 16 reference lines.
/// Integers, flags and ASCII bytes only; every number is read from
/// ``AppStoreReviewTelemetryRegistry``.
enum AppStoreReviewTelemetryError: Error, Sendable, Equatable, Codable {
    case invalidContext(String)
    case invalidScript(String)
}

/// The consent state and the queue of events waiting to be sent. Nothing
/// enters the queue unless consent is `optedIn`, and withdrawing consent
/// empties it at once (`purged`).
struct AppStoreReviewTelemetryQueue: Sendable, Equatable, Codable {
    private typealias Registry = AppStoreReviewTelemetryRegistry

    struct QueuedEvent: Sendable, Equatable, Codable {
        let event: AppStoreReviewTelemetryEvent
        let bytes: Int
    }

    private(set) var consent: AppStoreReviewTelemetryConsentState = .undecided
    private(set) var noticeShown = false
    private(set) var pending: [QueuedEvent] = []
    private(set) var transmitted = 0
    private(set) var transmittedBytes = 0
    private(set) var batches = 0
    private(set) var droppedNoConsent = 0
    private(set) var rejectedPII = 0
    private(set) var rejectedUnlisted = 0
    private(set) var rejectedInvalid = 0
    private(set) var droppedCap = 0
    private(set) var purged = 0
    private(set) var dayIndex: Int?
    private(set) var dailyEvents = 0
    private(set) var dailyBytes = 0
    private(set) var lastOutcome: AppStoreReviewTelemetryOutcome?

    init() {}

    /// Applies a consent action; false when it does not apply (accepting
    /// before the notice was shown, withdrawing what was never given).
    @discardableResult
    mutating func apply(_ action: AppStoreReviewTelemetryConsentAction) -> Bool {
        switch action {
        case .presentNotice:
            noticeShown = true
            return true
        case .accept:
            guard noticeShown else { return false }
            consent = .optedIn
            return true
        case .decline:
            if consent == .optedIn {
                withdraw()
            } else {
                consent = .declined
                noticeShown = false
            }
            return true
        case .revoke:
            guard consent == .optedIn else { return false }
            withdraw()
            return true
        }
    }

    private mutating func withdraw() {
        purged += pending.count
        pending.removeAll()
        consent = .revoked
        noticeShown = false
    }

    /// Offers one event at `atSeconds` (never negative). Without consent it
    /// is dropped before it is even read.
    @discardableResult
    mutating func submit(_ event: AppStoreReviewTelemetryEvent, atSeconds: Int) -> AppStoreReviewTelemetryOutcome {
        let outcome = admit(event, atSeconds: max(0, atSeconds))
        lastOutcome = outcome
        return outcome
    }

    private mutating func admit(_ event: AppStoreReviewTelemetryEvent, atSeconds: Int) -> AppStoreReviewTelemetryOutcome {
        guard consent == .optedIn else {
            droppedNoConsent += 1
            return .droppedNoConsent
        }
        if let refusal = AppStoreReviewTelemetryEngine.inspect(event) {
            switch refusal {
            case .rejectedPII: rejectedPII += 1
            case .rejectedUnlistedEvent, .rejectedUnlistedField: rejectedUnlisted += 1
            default: rejectedInvalid += 1
            }
            return refusal
        }
        let bytes = AppStoreReviewTelemetryEngine.encodedBytes(event)
        let day = atSeconds / Registry.secondsPerDay
        if dayIndex != day {
            dayIndex = day
            dailyEvents = 0
            dailyBytes = 0
        }
        if dailyEvents + 1 > Registry.maxEventsPerDay {
            droppedCap += 1
            return .droppedDailyEventCap
        }
        if dailyBytes + bytes > Registry.maxBytesPerDay {
            droppedCap += 1
            return .droppedDailyByteCap
        }
        dailyEvents += 1
        dailyBytes += bytes
        pending.append(QueuedEvent(event: event, bytes: bytes))
        return .queued
    }

    /// Takes the next batch to send; empty unless consent is `optedIn`.
    mutating func flush() -> [AppStoreReviewTelemetryEvent] {
        guard consent == .optedIn, !pending.isEmpty else { return [] }
        let batch = Array(pending.prefix(Registry.telemetryBatchSize))
        pending.removeFirst(batch.count)
        transmitted += batch.count
        transmittedBytes += batch.reduce(0) { $0 + $1.bytes }
        batches += 1
        return batch.map(\.event)
    }
}

enum AppStoreReviewTelemetryEngine {
    private typealias Registry = AppStoreReviewTelemetryRegistry

    // MARK: - The review-request judge

    /// Guards first (never ask a player in a bad moment), then the
    /// frequency limits, then the good moment.
    static func evaluatePrompt(_ context: AppStoreReviewPromptContext) throws -> AppStoreReviewPromptDecision {
        try validate(context)
        let now = context.nowSeconds
        let yearWindow = Registry.rollingYearDays * Registry.secondsPerDay
        let yearPrompts = context.history.filter { now - $0.atSeconds < yearWindow }.count
        let versionPrompts = context.history.filter { $0.appMajorVersion == context.appMajorVersion }.count
        let lastPrompt = context.history.map(\.atSeconds).max()
        let daysSinceLast = lastPrompt.map { (now - $0) / Registry.secondsPerDay }
        let hoursSinceCrash = context.lastCrashOrRescueAtSeconds.map { (now - $0) / Registry.secondsPerHour }

        let (verdict, reason) = judge(context, yearPrompts: yearPrompts, versionPrompts: versionPrompts, lastPrompt: lastPrompt)
        return AppStoreReviewPromptDecision(
            verdict: verdict, reason: reason, yearPrompts: yearPrompts, versionPrompts: versionPrompts,
            daysSinceLast: daysSinceLast, hoursSinceCrash: hoursSinceCrash
        )
    }

    private static func judge(
        _ context: AppStoreReviewPromptContext, yearPrompts: Int, versionPrompts: Int, lastPrompt: Int?
    ) -> (AppStoreReviewPromptVerdict, AppStoreReviewPromptReason) {
        let now = context.nowSeconds
        switch context.tutorial {
        case .inProgress:
            return (.suppressed, .tutorialIncomplete)
        case .skipped where context.arrivalsSinceTutorialSkip < Registry.tutorialSkipWarmupArrivals:
            return (.suppressed, .tutorialSkipWarmup)
        default:
            break
        }
        if let crash = context.lastCrashOrRescueAtSeconds, now - crash < Registry.recentCrashWithinHours * Registry.secondsPerHour {
            return (.suppressed, .recentCrash)
        }
        if context.activeDeadlockCount > 0 {
            return (.suppressed, .activeDeadlock)
        }
        if context.balanceBelowZero {
            return (.suppressed, .negativeBalance)
        }
        if yearPrompts >= Registry.maxPromptsPerRollingYear {
            return (.blocked, .rollingYearQuota)
        }
        if versionPrompts >= Registry.maxPromptsPerAppVersion {
            return (.blocked, .appVersionLimit)
        }
        if let last = lastPrompt, now - last < Registry.minCooldownDaysBetweenPrompts * Registry.secondsPerDay {
            return (.blocked, .cooldown)
        }
        if context.playedMinutes < Registry.minPlayMinutesBeforePrompt {
            return (.notYet, .playTimeBelowMinimum)
        }
        guard let moment = context.moment else {
            return (.notYet, .noPositiveMoment)
        }
        guard momentMeetsThreshold(moment) else {
            return (.notYet, .momentBelowThreshold)
        }
        return (.prompt, .none)
    }

    static func momentMeetsThreshold(_ moment: AppStoreReviewPositiveMoment) -> Bool {
        switch moment.kind {
        case .onTimeBreakthrough: moment.value >= Registry.onTimeBreakthroughPermille
        case .regionMilestone: moment.value >= Registry.regionMilestoneMinimumTier
        case .stableNoDeadlock: moment.value >= Registry.stableNoDeadlockSeconds
        }
    }

    private static func validate(_ context: AppStoreReviewPromptContext) throws {
        let now = context.nowSeconds
        guard now >= 0 else { throw AppStoreReviewTelemetryError.invalidContext("negativeNow") }
        guard context.appMajorVersion >= 1 else { throw AppStoreReviewTelemetryError.invalidContext("appMajorVersion") }
        for record in context.history {
            guard record.atSeconds >= 0, record.atSeconds <= now else { throw AppStoreReviewTelemetryError.invalidContext("historyOutsideClock") }
            guard record.appMajorVersion >= 1 else { throw AppStoreReviewTelemetryError.invalidContext("appMajorVersion") }
        }
        if let crash = context.lastCrashOrRescueAtSeconds, crash < 0 || crash > now {
            throw AppStoreReviewTelemetryError.invalidContext("crashOutsideClock")
        }
        guard context.arrivalsSinceTutorialSkip >= 0, context.activeDeadlockCount >= 0, context.playedMinutes >= 0 else {
            throw AppStoreReviewTelemetryError.invalidContext("negativeCount")
        }
        if let moment = context.moment, moment.value < 0 {
            throw AppStoreReviewTelemetryError.invalidContext("negativeMoment")
        }
    }

    // MARK: - The firewall

    /// Nil when the event may be queued; otherwise why the whole packet is
    /// dropped. Personal data is looked for first, in every key and value,
    /// so it is counted as such even when the field is also unlisted.
    static func inspect(_ event: AppStoreReviewTelemetryEvent) -> AppStoreReviewTelemetryOutcome? {
        for field in event.fields {
            if let rule = piiRule(key: field.key, value: field.value) {
                return .rejectedPII(key: displayKey(field.key), rule: rule)
            }
        }
        if event.fields.count > Registry.maxFieldsPerEvent {
            return .rejectedOversized
        }
        guard let eventRule = Registry.eventRule(event.name) else {
            return .rejectedUnlistedEvent
        }
        var seen: Set<String> = []
        for field in event.fields {
            guard eventRule.fields.contains(field.key), let fieldRule = Registry.fieldRule(field.key) else {
                return .rejectedUnlistedField(key: displayKey(field.key))
            }
            guard seen.insert(field.key).inserted, isValid(field.value, fieldRule.rule) else {
                return .rejectedInvalid(key: field.key)
            }
        }
        return nil
    }

    /// The first personal-data rule a field breaks, in
    /// ``AppStoreReviewPIIRule`` order: the key, then patterns in the key,
    /// then patterns in the value.
    static func piiRule(key: String, value: String) -> AppStoreReviewPIIRule? {
        let lowered = key.utf8.map(lowerASCII)
        let compact = lowered.filter { !keySeparators.contains($0) }
        if forbiddenCompactKeys.contains(compact) {
            return .forbiddenKey
        }
        let segments = lowered.split(whereSeparator: { !isLowerAlphanumeric($0) }).map(Array.init)
        if segments.contains(where: { forbiddenSegments.contains($0) }) {
            return .forbiddenKey
        }
        return patternRule(Array(key.utf8)) ?? patternRule(Array(value.utf8))
    }

    static func patternRule(_ bytes: [UInt8]) -> AppStoreReviewPIIRule? {
        if bytes.contains(at) { return .emailLike }
        if looksLikeIPv4(bytes) { return .ipv4Like }
        if looksLikeUUID(bytes) { return .uuidLike }
        if looksLikeCoordinate(bytes) { return .coordinateLike }
        if longestDigitRun(bytes) >= Registry.longDigitRunMinimum { return .longDigitRun }
        return nil
    }

    static func looksLikeIPv4(_ bytes: [UInt8]) -> Bool {
        let tokens = bytes.split(whereSeparator: { !isDigit($0) && $0 != dot })
        for token in tokens {
            let parts = token.split(separator: dot, omittingEmptySubsequences: false)
            guard parts.count >= Registry.ipv4Octets else { continue }
            for start in 0...(parts.count - Registry.ipv4Octets) {
                let window = parts[start..<(start + Registry.ipv4Octets)]
                if window.allSatisfy(isOctet) { return true }
            }
        }
        return false
    }

    private static func isOctet(_ part: ArraySlice<UInt8>) -> Bool {
        guard !part.isEmpty, part.count <= Registry.ipv4OctetMaxDigits, part.allSatisfy(isDigit) else { return false }
        return decimal(part) <= Registry.ipv4OctetMaximum
    }

    static func looksLikeUUID(_ bytes: [UInt8]) -> Bool {
        guard bytes.count >= Registry.uuidLength else { return false }
        var hyphens: Set<Int> = []
        var offset = 0
        for length in Registry.uuidGroupLengths.dropLast() {
            offset += length
            hyphens.insert(offset)
            offset += 1
        }
        for start in 0...(bytes.count - Registry.uuidLength) {
            var matches = true
            for position in 0..<Registry.uuidLength {
                let byte = bytes[start + position]
                if hyphens.contains(position) ? byte != hyphen : !isHex(byte) {
                    matches = false
                    break
                }
            }
            if matches { return true }
        }
        return false
    }

    static func looksLikeCoordinate(_ bytes: [UInt8]) -> Bool {
        for index in bytes.indices where bytes[index] == dot {
            let before = index > 0 && isDigit(bytes[index - 1])
            var after = 0
            var cursor = index + 1
            while cursor < bytes.count, isDigit(bytes[cursor]) {
                after += 1
                cursor += 1
            }
            if before, after >= Registry.coordinateFractionDigits { return true }
        }
        return false
    }

    static func longestDigitRun(_ bytes: [UInt8]) -> Int {
        var longest = 0
        var run = 0
        for byte in bytes {
            run = isDigit(byte) ? run + 1 : 0
            longest = max(longest, run)
        }
        return longest
    }

    static func isValid(_ value: String, _ rule: AppStoreReviewTelemetryValueRule) -> Bool {
        let bytes = Array(value.utf8)
        guard !bytes.isEmpty, bytes.count <= Registry.maxValueBytes else { return false }
        switch rule {
        case .slug:
            return isLowerLetter(bytes[0]) && bytes.allSatisfy { isLowerAlphanumeric($0) || $0 == hyphen }
        case let .integerRange(low, high):
            guard bytes.allSatisfy(isDigit), bytes.count < Registry.longDigitRunMinimum else { return false }
            guard bytes.count == 1 || bytes[0] != zero else { return false }
            let number = decimal(bytes[...])
            return number >= low && number <= high
        case let .oneOf(choices):
            return choices.contains(value)
        case .version:
            let parts = bytes.split(separator: dot, omittingEmptySubsequences: false)
            guard parts.count <= Registry.versionMaxParts else { return false }
            return parts.allSatisfy { !$0.isEmpty && $0.count <= Registry.versionPartMaxDigits && $0.allSatisfy(isDigit) }
        }
    }

    /// The key as the log may repeat it: plain lower-case keys only.
    static func displayKey(_ key: String) -> String {
        let bytes = Array(key.utf8)
        let plain = !bytes.isEmpty && bytes.count <= Registry.maxPlainKeyBytes
            && bytes.allSatisfy { isLowerAlphanumeric($0) || $0 == underscore }
        return plain ? key : "redacted"
    }

    /// The size an event counts against the daily byte cap: its name, and
    /// for each field the key, the value and two separator bytes.
    static func encodedBytes(_ event: AppStoreReviewTelemetryEvent) -> Int {
        event.name.utf8.count + event.fields.reduce(0) {
            $0 + $1.key.utf8.count + $1.value.utf8.count + Registry.fieldSeparatorBytes
        }
    }

    // MARK: ASCII

    private static let at = UInt8(ascii: "@")
    private static let dot = UInt8(ascii: ".")
    private static let hyphen = UInt8(ascii: "-")
    private static let underscore = UInt8(ascii: "_")
    private static let space = UInt8(ascii: " ")
    private static let zero = UInt8(ascii: "0")
    private static let keySeparators: Set<UInt8> = [underscore, hyphen, dot, space]

    private static let forbiddenCompactKeys: Set<[UInt8]> = Set(
        Registry.forbiddenKeys.map { $0.utf8.map(lowerASCII).filter { !keySeparators.contains($0) } }
    )
    private static let forbiddenSegments: Set<[UInt8]> = Set(Registry.forbiddenKeySegments.map { Array($0.utf8) })

    private static func lowerASCII(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte - UInt8(ascii: "A") + UInt8(ascii: "a") : byte
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    private static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
    }

    private static func isLowerAlphanumeric(_ byte: UInt8) -> Bool {
        isDigit(byte) || isLowerLetter(byte)
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        isDigit(byte) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "F")).contains(byte)
    }

    private static func decimal(_ digits: ArraySlice<UInt8>) -> Int {
        digits.reduce(0) { $0 * 10 + Int($1 - UInt8(ascii: "0")) }
    }

    // MARK: - Scripts

    /// Runs a reference script (see ``AppStoreReviewTelemetryReferenceCase``).
    static func runScript(_ script: String) throws -> AppStoreReviewTelemetryQueue {
        var queue = AppStoreReviewTelemetryQueue()
        var clock = 0
        for step in script.split(separator: ";", omittingEmptySubsequences: false) {
            let tokens = step.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            let op = tokens[0]
            switch op {
            case "notice", "accept", "decline", "revoke":
                guard tokens.count == 1, let action = consentActions[op] else { throw AppStoreReviewTelemetryError.invalidScript(String(step)) }
                queue.apply(action)
            case "flush":
                guard tokens.count == 1 else { throw AppStoreReviewTelemetryError.invalidScript(String(step)) }
                _ = queue.flush()
            case "clock":
                guard tokens.count == 2, let seconds = Int(tokens[1]), seconds >= 0 else { throw AppStoreReviewTelemetryError.invalidScript(String(step)) }
                clock = seconds
            default:
                let (repeats, event) = try parseSend(tokens, step: String(step))
                for _ in 0..<repeats {
                    queue.submit(event, atSeconds: clock)
                }
            }
        }
        return queue
    }

    private static let consentActions: [String: AppStoreReviewTelemetryConsentAction] = [
        "notice": .presentNotice, "accept": .accept, "decline": .decline, "revoke": .revoke,
    ]

    private static func parseSend(_ tokens: [String], step: String) throws -> (Int, AppStoreReviewTelemetryEvent) {
        let op = tokens[0]
        let repeats: Int
        if op == "send" {
            repeats = 1
        } else if op.hasPrefix("send*"), let count = Int(op.dropFirst("send*".count)), count >= 1 {
            repeats = count
        } else {
            throw AppStoreReviewTelemetryError.invalidScript(step)
        }
        guard tokens.count >= 2, !tokens[1].isEmpty else { throw AppStoreReviewTelemetryError.invalidScript(step) }
        var fields: [AppStoreReviewTelemetryField] = []
        for token in tokens.dropFirst(2) {
            guard let equals = token.firstIndex(of: "="), equals != token.startIndex else { throw AppStoreReviewTelemetryError.invalidScript(step) }
            fields.append(AppStoreReviewTelemetryField(key: String(token[..<equals]), value: String(token[token.index(after: equals)...])))
        }
        return (repeats, AppStoreReviewTelemetryEvent(name: tokens[1], fields: fields))
    }

    // MARK: - The 16 reference lines

    static func promptLine(_ reference: AppStoreReviewPromptReferenceCase) throws -> String {
        let context = reference.context
        let decision = try evaluatePrompt(context)
        let moment = context.moment.map { "\($0.kind.rawValue):\($0.value)" } ?? "none"
        return [
            reference.id,
            "verdict=\(decision.verdict.rawValue)",
            "reason=\(decision.reason.rawValue)",
            "tutorial=\(context.tutorial.rawValue)",
            "arrivals=\(context.arrivalsSinceTutorialSkip)",
            "crashHours=\(decision.hoursSinceCrash.map(String.init) ?? "none")",
            "deadlocks=\(context.activeDeadlockCount)",
            "negative=\(context.balanceBelowZero)",
            "yearPrompts=\(decision.yearPrompts)",
            "versionPrompts=\(decision.versionPrompts)",
            "daysSinceLast=\(decision.daysSinceLast.map(String.init) ?? "none")",
            "minutes=\(context.playedMinutes)",
            "moment=\(moment)",
        ].joined(separator: " ")
    }

    static func telemetryLine(_ reference: AppStoreReviewTelemetryReferenceCase) throws -> String {
        let queue = try runScript(reference.script)
        return [
            reference.id,
            "consent=\(queue.consent.rawValue)",
            "notice=\(queue.noticeShown)",
            "queued=\(queue.pending.count)",
            "transmitted=\(queue.transmitted)",
            "transmittedBytes=\(queue.transmittedBytes)",
            "batches=\(queue.batches)",
            "droppedNoConsent=\(queue.droppedNoConsent)",
            "rejectedPII=\(queue.rejectedPII)",
            "rejectedUnlisted=\(queue.rejectedUnlisted)",
            "rejectedInvalid=\(queue.rejectedInvalid)",
            "droppedCap=\(queue.droppedCap)",
            "purged=\(queue.purged)",
            "last=\(queue.lastOutcome?.text ?? "none")",
        ].joined(separator: " ")
    }

    /// The 16 lines, prompt cases first, recomputed.
    static func referenceLines() throws -> [String] {
        try Registry.promptCases.map(promptLine) + Registry.telemetryCases.map(telemetryLine)
    }

    /// The 16 lines as the registry writes them.
    static func expectedReferenceLines() -> [String] {
        Registry.promptCases.map { "\($0.id) \($0.expected)" } + Registry.telemetryCases.map { "\($0.id) \($0.expected)" }
    }

    /// Everything the registry must agree with: each constant's table value
    /// against its static let, the whitelist against the forbidden keys,
    /// the scenarios against the cases, and the 16 recomputed lines.
    static func selfCheckProblems() -> [String] {
        var problems: [String] = []
        for constant in Registry.constants {
            guard let live = liveValues[constant.id] else {
                problems.append("constant \(constant.id) has no static let")
                continue
            }
            if live != constant.value { problems.append("constant \(constant.id): table \(constant.value), static let \(live)") }
        }
        if Set(Registry.constants.map(\.id)).count != Registry.constants.count { problems.append("duplicate constant") }
        if Set(liveValues.keys) != Set(Registry.constants.map(\.id)) { problems.append("constants table and static lets differ") }
        for rule in Registry.fieldRules where piiRule(key: rule.key, value: "") != nil {
            problems.append("whitelisted field \(rule.key) is a forbidden key")
        }
        for rule in Registry.eventRules {
            for key in rule.fields where Registry.fieldRule(key) == nil {
                problems.append("event \(rule.name) lists unknown field \(key)")
            }
        }
        let caseIDs = Registry.referenceCaseIDs
        if Set(caseIDs).count != caseIDs.count { problems.append("duplicate reference case") }
        let covered = Set(Registry.scenarios.flatMap(\.caseIDs))
        for id in caseIDs where !covered.contains(id) { problems.append("case \(id) belongs to no scenario") }
        for id in covered where !caseIDs.contains(id) { problems.append("scenario cites unknown case \(id)") }
        do {
            let lines = try referenceLines()
            for (line, expected) in zip(lines, expectedReferenceLines()) where line != expected {
                problems.append("expected \(expected) got \(line)")
            }
        } catch {
            problems.append("reference cases failed: \(error)")
        }
        return problems
    }

    private static let liveValues: [String: Int] = [
        "secondsPerHour": Registry.secondsPerHour,
        "secondsPerDay": Registry.secondsPerDay,
        "rollingYearDays": Registry.rollingYearDays,
        "maxPromptsPerRollingYear": Registry.maxPromptsPerRollingYear,
        "maxPromptsPerAppVersion": Registry.maxPromptsPerAppVersion,
        "minCooldownDaysBetweenPrompts": Registry.minCooldownDaysBetweenPrompts,
        "recentCrashWithinHours": Registry.recentCrashWithinHours,
        "tutorialSkipWarmupArrivals": Registry.tutorialSkipWarmupArrivals,
        "minPlayMinutesBeforePrompt": Registry.minPlayMinutesBeforePrompt,
        "onTimeBreakthroughPermille": Registry.onTimeBreakthroughPermille,
        "regionMilestoneMinimumTier": Registry.regionMilestoneMinimumTier,
        "stableNoDeadlockSeconds": Registry.stableNoDeadlockSeconds,
        "telemetryBatchSize": Registry.telemetryBatchSize,
        "maxEventsPerDay": Registry.maxEventsPerDay,
        "maxBytesPerDay": Registry.maxBytesPerDay,
        "maxFieldsPerEvent": Registry.maxFieldsPerEvent,
        "maxValueBytes": Registry.maxValueBytes,
        "maxPlainKeyBytes": Registry.maxPlainKeyBytes,
        "fieldSeparatorBytes": Registry.fieldSeparatorBytes,
        "versionMaxParts": Registry.versionMaxParts,
        "versionPartMaxDigits": Registry.versionPartMaxDigits,
        "ipv4Octets": Registry.ipv4Octets,
        "ipv4OctetMaximum": Registry.ipv4OctetMaximum,
        "ipv4OctetMaxDigits": Registry.ipv4OctetMaxDigits,
        "uuidLength": Registry.uuidLength,
        "coordinateFractionDigits": Registry.coordinateFractionDigits,
        "longDigitRunMinimum": Registry.longDigitRunMinimum,
    ]
}
