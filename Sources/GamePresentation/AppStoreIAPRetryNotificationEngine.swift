// Decision 1560 (docs/decisions/1560.md): the pure integer engine of the
// offline purchase retry queue, the notification quiet hours and budget, and
// the permission gate. Every function takes the time it needs as an integer
// and reads no clock; every refusal leaves its input as it was.

import Foundation

/// The purchases waiting for their receipts to verify, ordered by transaction key.
public struct IAPRetryNotificationQueue: Sendable, Equatable, Hashable, Codable {
    public private(set) var entries: [IAPRetryNotificationQueueEntry]

    public init() {
        entries = []
    }

    public init(entries: [IAPRetryNotificationQueueEntry]) throws {
        guard Self.isValid(entries) else { throw IAPRetryNotificationError.invalidQueue }
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try container.decode([IAPRetryNotificationQueueEntry].self, forKey: .entries)
        guard Self.isValid(decoded) else {
            throw DecodingError.dataCorruptedError(forKey: .entries, in: container, debugDescription: "invalid retry queue")
        }
        entries = decoded
    }

    private static func isValid(_ entries: [IAPRetryNotificationQueueEntry]) -> Bool {
        var previousKey = 0
        for entry in entries {
            guard entry.transactionKey > previousKey,
                  entry.attemptsInWindow >= 0,
                  entry.attemptsInWindow <= AppStoreIAPRetryNotificationSpec.maxRetriesPerDay,
                  entry.windowStartSec >= 0,
                  entry.lastEventSec >= entry.windowStartSec,
                  (entry.phase == .scheduled) == (entry.nextAttemptAtSec != nil)
            else { return false }
            if entry.phase == .awaitingApproval, entry.approvalDeadlineSec == nil { return false }
            previousKey = entry.transactionKey
        }
        return true
    }

    public func entry(for transactionKey: Int) -> IAPRetryNotificationQueueEntry? {
        entries.first { entry in entry.transactionKey == transactionKey }
    }

    @discardableResult
    public mutating func enqueue(
        transactionKey: Int,
        context: IAPRetryNotificationContext,
        nowSec: Int
    ) throws -> IAPRetryNotificationQueueEntry {
        guard transactionKey > 0 else { throw IAPRetryNotificationError.invalidTransactionKey }
        guard nowSec >= 0 else { throw IAPRetryNotificationError.negativeTime }
        guard entry(for: transactionKey) == nil else { throw IAPRetryNotificationError.duplicateEntry }
        let created = try AppStoreIAPRetryNotificationEngine.enqueue(
            transactionKey: transactionKey, context: context, nowSec: nowSec
        )
        let index = entries.firstIndex { entry in entry.transactionKey > transactionKey } ?? entries.count
        entries.insert(created, at: index)
        return created
    }

    @discardableResult
    public mutating func recordFailure(
        transactionKey: Int,
        context: IAPRetryNotificationContext,
        nowSec: Int
    ) throws -> IAPRetryNotificationQueueEntry {
        try apply(transactionKey) { entry in
            try AppStoreIAPRetryNotificationEngine.recordFailure(entry, context: context, nowSec: nowSec)
        }
    }

    @discardableResult
    public mutating func recordSuccess(transactionKey: Int, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        try apply(transactionKey) { entry in
            try AppStoreIAPRetryNotificationEngine.recordSuccess(entry, nowSec: nowSec)
        }
    }

    @discardableResult
    public mutating func tick(transactionKey: Int, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        try apply(transactionKey) { entry in
            try AppStoreIAPRetryNotificationEngine.tick(entry, nowSec: nowSec)
        }
    }

    @discardableResult
    public mutating func manualRestore(transactionKey: Int, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        try apply(transactionKey) { entry in
            try AppStoreIAPRetryNotificationEngine.manualRestore(entry, nowSec: nowSec)
        }
    }

    private mutating func apply(
        _ transactionKey: Int,
        _ change: (IAPRetryNotificationQueueEntry) throws -> IAPRetryNotificationQueueEntry
    ) throws -> IAPRetryNotificationQueueEntry {
        guard let index = entries.firstIndex(where: { entry in entry.transactionKey == transactionKey }) else {
            throw IAPRetryNotificationError.unknownEntry
        }
        let changed = try change(entries[index])
        entries[index] = changed
        return changed
    }
}

/// The pure functions of decision 1560.
public enum AppStoreIAPRetryNotificationEngine {
    private typealias Spec = AppStoreIAPRetryNotificationSpec

    // MARK: Backoff and the retry queue

    /// min(baseBackoffSec * 2^min(attempt, maxBackoffExponent), maxBackoffSec):
    /// 15, 30, 60, 120, 240, 480, 960, then 1800 for every later attempt.
    public static func nextRetryDelaySec(attempt: Int) throws -> Int {
        guard attempt >= 0 else { throw IAPRetryNotificationError.invalidAttempt }
        let exponent = min(attempt, Spec.maxBackoffExponent)
        return min(Spec.baseBackoffSec * (1 << exponent), Spec.maxBackoffSec)
    }

    public static var askToBuyGraceSec: Int { Spec.askToBuyGraceHours * Spec.secondsPerHour }

    public static func enqueue(
        transactionKey: Int,
        context: IAPRetryNotificationContext,
        nowSec: Int
    ) throws -> IAPRetryNotificationQueueEntry {
        guard transactionKey > 0 else { throw IAPRetryNotificationError.invalidTransactionKey }
        guard nowSec >= 0 else { throw IAPRetryNotificationError.negativeTime }
        var entry = IAPRetryNotificationQueueEntry(
            transactionKey: transactionKey, context: context, phase: .scheduled,
            attemptsInWindow: 0, windowStartSec: nowSec, nextAttemptAtSec: nil,
            approvalDeadlineSec: nil, lastEventSec: nowSec
        )
        switch context {
        case .offlineCachedReceipt, .transientStoreError:
            entry.nextAttemptAtSec = nowSec + (try nextRetryDelaySec(attempt: 0))
        case .pendingParentApproval:
            entry.phase = .awaitingApproval
            entry.approvalDeadlineSec = nowSec + askToBuyGraceSec
        case .permanentVerificationFailure:
            entry.phase = .abandonedPermanentFailure
        }
        return entry
    }

    /// An automatic attempt failed. Offline and temporary errors back off;
    /// Ask to Buy waits and is never counted as a failure; a permanent failure
    /// stops. The eighth failure in a 24-hour window leaves no timer.
    public static func recordFailure(
        _ entry: IAPRetryNotificationQueueEntry,
        context: IAPRetryNotificationContext,
        nowSec: Int
    ) throws -> IAPRetryNotificationQueueEntry {
        try checkTime(entry, nowSec)
        var next = entry
        next.lastEventSec = nowSec
        switch entry.phase {
        case .scheduled:
            switch context {
            case .pendingParentApproval:
                next.context = context
                next.phase = .awaitingApproval
                next.nextAttemptAtSec = nil
                next.approvalDeadlineSec = nowSec + askToBuyGraceSec
            case .permanentVerificationFailure:
                next.context = context
                next.phase = .abandonedPermanentFailure
                next.nextAttemptAtSec = nil
            case .offlineCachedReceipt, .transientStoreError:
                next.context = context
                if nowSec - next.windowStartSec >= Spec.secondsPerDay {
                    next.windowStartSec = nowSec
                    next.attemptsInWindow = 0
                }
                next.attemptsInWindow += 1
                if next.attemptsInWindow >= Spec.maxRetriesPerDay {
                    next.phase = .dormantManualRestore
                    next.nextAttemptAtSec = nil
                } else {
                    next.nextAttemptAtSec = nowSec + (try nextRetryDelaySec(attempt: next.attemptsInWindow))
                }
            }
        case .awaitingApproval:
            // No network or a store hiccup cannot answer a parent's decision: keep waiting.
            if context == .permanentVerificationFailure {
                next.context = context
                next.phase = .abandonedPermanentFailure
            }
        case .dormantManualRestore, .abandonedPermanentFailure, .resolved, .expired:
            throw IAPRetryNotificationError.invalidTransition
        }
        return next
    }

    /// The store verified the purchase. A late Ask to Buy approval after the
    /// grace still counts: the grace only bounds the waiting hint.
    public static func recordSuccess(_ entry: IAPRetryNotificationQueueEntry, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        try checkTime(entry, nowSec)
        guard entry.phase != .resolved else { throw IAPRetryNotificationError.invalidTransition }
        var next = entry
        next.lastEventSec = nowSec
        next.phase = .resolved
        next.nextAttemptAtSec = nil
        return next
    }

    /// Time passes: only an Ask to Buy entry changes, when its grace ends.
    public static func tick(_ entry: IAPRetryNotificationQueueEntry, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        try checkTime(entry, nowSec)
        var next = entry
        next.lastEventSec = nowSec
        if entry.phase == .awaitingApproval, let deadline = entry.approvalDeadlineSec, nowSec >= deadline {
            next.phase = .expired
        }
        return next
    }

    /// The player tapped Restore Purchases: a dormant, abandoned or scheduled
    /// entry starts a new window and tries at once. Ask to Buy keeps waiting.
    public static func manualRestore(_ entry: IAPRetryNotificationQueueEntry, nowSec: Int) throws -> IAPRetryNotificationQueueEntry {
        let waited = try tick(entry, nowSec: nowSec)
        var next = waited
        switch waited.phase {
        case .scheduled, .dormantManualRestore, .abandonedPermanentFailure:
            next.phase = .scheduled
            next.attemptsInWindow = 0
            next.windowStartSec = nowSec
            next.nextAttemptAtSec = nowSec
        case .awaitingApproval, .resolved, .expired:
            break
        }
        return next
    }

    private static func checkTime(_ entry: IAPRetryNotificationQueueEntry, _ nowSec: Int) throws {
        guard nowSec >= 0 else { throw IAPRetryNotificationError.negativeTime }
        guard nowSec >= entry.lastEventSec else { throw IAPRetryNotificationError.timeWentBackwards }
    }

    // MARK: Quiet hours and the notification budget

    /// Whole-hour quiet window; `startHour > endHour` crosses midnight.
    public static func isQuietHour(_ hour: Int, quietHours: IAPRetryNotificationQuietHours = .standard) throws -> Bool {
        guard (0...23).contains(hour), (0...23).contains(quietHours.startHour), (0...23).contains(quietHours.endHour) else {
            throw IAPRetryNotificationError.invalidHour
        }
        if quietHours.startHour == quietHours.endHour { return false }
        if quietHours.startHour < quietHours.endHour {
            return hour >= quietHours.startHour && hour < quietHours.endHour
        }
        return hour >= quietHours.startHour || hour < quietHours.endHour
    }

    /// Seconds from `localSecondOfDay` to endHour:05 local, wrapping past midnight.
    public static func secondsUntilQuietDelivery(localSecondOfDay: Int, quietHours: IAPRetryNotificationQuietHours = .standard) -> Int {
        let target = quietHours.endHour * Spec.secondsPerHour + Spec.quietDeliveryDelayMinutes * Spec.secondsPerMinute
        return (target - localSecondOfDay + Spec.secondsPerDay) % Spec.secondsPerDay
    }

    public static func expirySec(of kind: IAPRetryNotificationKind) -> Int {
        switch kind {
        case .mapDownloadComplete: return Spec.mapDownloadExpiryHours * Spec.secondsPerHour
        case .dailyChallengeReminder: return Spec.dailyChallengeExpiryHours * Spec.secondsPerHour
        case .purchasePromotion: return 0
        }
    }

    /// The gate, in a fixed order: invalid input, purchase nudges, opt-in,
    /// foreground, permission, quiet hours (defer or drop), then the
    /// rolling 24-hour budget counted at the delivery time.
    public static func decideDelivery(_ context: IAPRetryNotificationDeliveryContext) -> IAPRetryNotificationDeliveryDecision {
        let quiet = context.quietHours
        let hoursValid = (0...23).contains(quiet.startHour) && (0...23).contains(quiet.endHour)
        guard context.nowSec >= 0,
              (0..<Spec.secondsPerDay).contains(context.localSecondOfDay),
              hoursValid,
              context.previousDeliveriesSec.allSatisfy({ sent in sent >= 0 && sent <= context.nowSec })
        else { return IAPRetryNotificationDeliveryDecision(outcome: .invalidInput, deliverAtSec: nil) }

        if context.kind == .purchasePromotion {
            return IAPRetryNotificationDeliveryDecision(outcome: .rejectedPromotional, deliverAtSec: nil)
        }
        if !context.playerOptedIn {
            return IAPRetryNotificationDeliveryDecision(outcome: .rejectedNotOptedIn, deliverAtSec: nil)
        }
        if context.isForeground {
            return IAPRetryNotificationDeliveryDecision(outcome: .inAppBannerOnly, deliverAtSec: context.nowSec)
        }
        if !context.systemAuthorized {
            return IAPRetryNotificationDeliveryDecision(outcome: .rejectedNotAuthorized, deliverAtSec: nil)
        }

        var deliverAt = context.nowSec
        var outcome = IAPRetryNotificationDeliveryOutcome.deliverNow
        let hour = context.localSecondOfDay / Spec.secondsPerHour
        if (try? isQuietHour(hour, quietHours: quiet)) == true {
            let delay = secondsUntilQuietDelivery(localSecondOfDay: context.localSecondOfDay, quietHours: quiet)
            if delay > expirySec(of: context.kind) {
                return IAPRetryNotificationDeliveryDecision(outcome: .discardedExpired, deliverAtSec: nil)
            }
            deliverAt = context.nowSec + delay
            outcome = .deferredUntilQuietEnd
        }

        let recent = context.previousDeliveriesSec.filter { sent in deliverAt - sent < Spec.secondsPerDay }.count
        if recent >= Spec.maxNotificationsPerRolling24h {
            return IAPRetryNotificationDeliveryDecision(outcome: .rejectedRollingCap, deliverAtSec: nil)
        }
        return IAPRetryNotificationDeliveryDecision(outcome: outcome, deliverAtSec: deliverAt)
    }

    // MARK: Permission gate

    /// Never at launch: only after the player turned something on that needs
    /// a notification, and not again within the cooldown after a "later".
    public static func evaluatePermission(_ context: IAPRetryNotificationPermissionContext) -> IAPRetryNotificationPermissionVerdict {
        guard context.nowSec >= 0, context.activeBackgroundMapDownloads >= 0 else { return .invalidInput }
        if let declined = context.lastPrePromptDeclinedAtSec, declined < 0 || declined > context.nowSec {
            return .invalidInput
        }
        switch context.systemStatus {
        case .authorized:
            return .alreadyAuthorized
        case .denied:
            return .systemDeniedSettingsHintOnly
        case .notDetermined:
            break
        }
        guard context.activeBackgroundMapDownloads >= 1 || context.reminderToggleOn else { return .noOptInYet }
        if let declined = context.lastPrePromptDeclinedAtSec,
           context.nowSec - declined < Spec.permissionPrePromptCooldownDays * Spec.secondsPerDay {
            return .prePromptCooldown
        }
        return .allowPrePrompt
    }

    // MARK: Standard cases

    /// Runs one case script and returns its verbatim line.
    public static func run(caseID: String, script: String) -> String {
        var queue = IAPRetryNotificationQueue()
        var parts = [caseID]
        for op in script.split(separator: ";") {
            parts.append(runOp(String(op), queue: &queue))
        }
        return parts.joined(separator: "|")
    }

    /// The mismatches of the sixteen standard cases, the scenario links and the pin; empty when all hold.
    public static func auditStandardCases() -> [String] {
        var problems: [String] = []
        let cases = Spec.standardAuditCases
        if cases.count != 16 { problems.append("case count \(cases.count)") }
        if Spec.standardScenarios.count != 12 { problems.append("scenario count \(Spec.standardScenarios.count)") }
        for auditCase in cases {
            let line = run(caseID: auditCase.id, script: auditCase.script)
            if line != auditCase.expected { problems.append("\(auditCase.id): \(line)") }
        }
        let linked = Set(Spec.standardScenarios.flatMap { scenario in scenario.caseIDs })
        for auditCase in cases where !linked.contains(auditCase.id) {
            problems.append("\(auditCase.id) has no scenario")
        }
        let joined = cases.map { auditCase in auditCase.expected }.joined(separator: "\n")
        if fnv1a64(joined) != Spec.expectedLinesFNV1a64 { problems.append("pin \(String(fnv1a64(joined), radix: 16))") }
        return problems
    }

    public static func fnv1a64(_ text: String) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x0000_0100_0000_01B3
        }
        return value
    }

    private static func runOp(_ op: String, queue: inout IAPRetryNotificationQueue) -> String {
        let words = op.split(separator: " ").map(String.init)
        guard let name = words.first else { return "err=invalidScript" }
        var args: [String: String] = [:]
        for word in words.dropFirst() {
            let pair = word.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { args[pair[0]] = pair[1] }
        }
        func int(_ key: String) -> Int { Int(args[key] ?? "") ?? -1 }
        func ctx() -> IAPRetryNotificationContext { IAPRetryNotificationContext(rawValue: args["ctx"] ?? "") ?? .offlineCachedReceipt }
        do {
            switch name {
            case "backoff":
                return "backoff a=\(int("a")) delay=\(try nextRetryDelaySec(attempt: int("a")))"
            case "enq":
                return "enq " + format(try queue.enqueue(transactionKey: int("k"), context: ctx(), nowSec: int("t")))
            case "fail":
                return "fail " + format(try queue.recordFailure(transactionKey: int("k"), context: ctx(), nowSec: int("t")))
            case "failN":
                var times: [String] = []
                var last: IAPRetryNotificationQueueEntry?
                for _ in 0..<max(int("n"), 0) {
                    guard let at = queue.entry(for: int("k"))?.nextAttemptAtSec else {
                        throw IAPRetryNotificationError.invalidTransition
                    }
                    times.append(String(at))
                    last = try queue.recordFailure(transactionKey: int("k"), context: ctx(), nowSec: at)
                }
                guard let final = last else { throw IAPRetryNotificationError.invalidAttempt }
                return "failN at=" + times.joined(separator: ",") + " " + format(final)
            case "ok":
                return "ok " + format(try queue.recordSuccess(transactionKey: int("k"), nowSec: int("t")))
            case "tick":
                return "tick " + format(try queue.tick(transactionKey: int("k"), nowSec: int("t")))
            case "restore":
                return "restore " + format(try queue.manualRestore(transactionKey: int("k"), nowSec: int("t")))
            case "quiet":
                let hours = args["qs"] == nil
                    ? IAPRetryNotificationQuietHours.standard
                    : IAPRetryNotificationQuietHours(startHour: int("qs"), endHour: int("qe"))
                return "quiet h=\(int("h")) q=\(try isQuietHour(int("h"), quietHours: hours) ? 1 : 0)"
            case "notify":
                let kind = IAPRetryNotificationKind(rawValue: args["kind"] ?? "") ?? .purchasePromotion
                let sent = args["sent"] == "-" ? [] : (args["sent"] ?? "").split(separator: ",").map { text in Int(text) ?? -1 }
                let decision = decideDelivery(IAPRetryNotificationDeliveryContext(
                    kind: kind, nowSec: int("t"), localSecondOfDay: int("sod"),
                    isForeground: int("fg") == 1, playerOptedIn: int("opt") == 1,
                    systemAuthorized: int("auth") == 1, previousDeliveriesSec: sent
                ))
                return "notify kind=\(kind.rawValue) outcome=\(decision.outcome.rawValue) at=\(optional(decision.deliverAtSec))"
            case "perm":
                let status = IAPRetryNotificationSystemStatus(rawValue: args["sys"] ?? "") ?? .notDetermined
                let declined = args["declined"] == "-" ? nil : Int(args["declined"] ?? "")
                let verdict = evaluatePermission(IAPRetryNotificationPermissionContext(
                    systemStatus: status, activeBackgroundMapDownloads: int("dl"),
                    reminderToggleOn: int("rem") == 1, lastPrePromptDeclinedAtSec: declined, nowSec: int("t")
                ))
                return "perm \(verdict.rawValue)"
            default:
                return "err=invalidScript"
            }
        } catch let error as IAPRetryNotificationError {
            return "\(name) err=\(error.rawValue)"
        } catch {
            return "\(name) err=unknown"
        }
    }

    private static func format(_ entry: IAPRetryNotificationQueueEntry) -> String {
        "k=\(entry.transactionKey) phase=\(entry.phase.rawValue) ctx=\(entry.context.rawValue) "
            + "tries=\(entry.attemptsInWindow) next=\(optional(entry.nextAttemptAtSec)) "
            + "deadline=\(optional(entry.approvalDeadlineSec)) play=\(entry.phase.blocksOfflinePlay ? 0 : 1)"
    }

    private static func optional(_ value: Int?) -> String {
        value.map { number in String(number) } ?? "-"
    }
}
