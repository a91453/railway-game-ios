// Decision 1560 (docs/decisions/1560.md): the App Store 1.0 offline
// purchase retry queue, local notification quiet hours and budget, and the
// zero-interruption permission gate. Pure values only: the four transaction
// contexts, the retry phases, the notification kinds and outcomes, the
// permission verdicts, the exactMath and gameDefault values still waiting
// for the owner, twelve App Store scenarios and sixteen standard cases whose
// verbatim output `AppStoreIAPRetryNotificationEngine` and
// `tools/ui-checks/appstore_iap_retry_notification_audit.py` both recompute.
//
// Nothing here talks to StoreKit or the notification centre, and nothing
// reads it yet. Every quantity is an integer: seconds, hours, minutes,
// counts and powers of two. No wall clock is read: every time is passed in.

import Foundation

/// Why a purchase's receipt could not be verified yet.
public enum IAPRetryNotificationContext: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// No network (airplane mode, a tunnel): keep the cached receipt, retry with backoff.
    case offlineCachedReceipt
    /// Family Sharing Ask to Buy: waiting for a parent. Not a failure; kept for the grace period.
    case pendingParentApproval
    /// The store answered with a temporary error: retry with backoff.
    case transientStoreError
    /// The signature or receipt will never verify: stop retrying until the player restores.
    case permanentVerificationFailure
}

/// Where one queued purchase stands.
public enum IAPRetryNotificationRetryPhase: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The next automatic attempt is scheduled at `nextAttemptAtSec`.
    case scheduled
    /// Ask to Buy: no automatic attempts, kept until `approvalDeadlineSec`.
    case awaitingApproval
    /// The day's retries are used up: no timer, only a manual restore sends it again.
    case dormantManualRestore
    /// A permanent verification failure: no timer, only a manual restore sends it again.
    case abandonedPermanentFailure
    /// Verified: finished.
    case resolved
    /// The Ask to Buy grace ran out: the waiting hint is gone (a late approval is still honoured).
    case expired

    /// The queue never stands between the player and offline play, in any phase.
    public var blocksOfflinePlay: Bool { false }
}

/// What a local notification is about.
public enum IAPRetryNotificationKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A map pack the player chose to download in the background has finished.
    case mapDownloadComplete
    /// The daily challenge reminder the player turned on.
    case dailyChallengeReminder
    /// An advertisement or a nudge to buy: never sent, in any state.
    case purchasePromotion
}

/// What the notification gate does with one notification.
public enum IAPRetryNotificationDeliveryOutcome: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case deliverNow
    case deferredUntilQuietEnd
    /// The player is playing: a soft in-app status hint instead, no system notification, no quota used.
    case inAppBannerOnly
    /// The quiet hours would hold it past its expiry: dropped.
    case discardedExpired
    case rejectedRollingCap
    case rejectedNotOptedIn
    case rejectedNotAuthorized
    case rejectedPromotional
    case invalidInput
}

/// The system's notification permission.
public enum IAPRetryNotificationSystemStatus: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case notDetermined
    case denied
    case authorized
}

/// What the permission gate allows.
public enum IAPRetryNotificationPermissionVerdict: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// The in-app pre-prompt may show; the system dialog follows only if the player accepts it.
    case allowPrePrompt
    case alreadyAuthorized
    /// The system said no: only a hint to Settings when the player turns a toggle on.
    case systemDeniedSettingsHintOnly
    /// No background download and no reminder turned on: nothing to ask for.
    case noOptInYet
    /// The player said "later" to the pre-prompt less than the cooldown ago.
    case prePromptCooldown
    case invalidInput
}

/// Why an operation was refused. Every refusal leaves the queue as it was.
public enum IAPRetryNotificationError: String, Error, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case invalidTransactionKey
    case negativeTime
    case timeWentBackwards
    case duplicateEntry
    case unknownEntry
    case invalidTransition
    case invalidAttempt
    case invalidHour
    case invalidQueue
}

/// One purchase waiting for its receipt to verify.
public struct IAPRetryNotificationQueueEntry: Sendable, Equatable, Hashable, Codable {
    public var transactionKey: Int
    public var context: IAPRetryNotificationContext
    public var phase: IAPRetryNotificationRetryPhase
    /// Automatic attempts that failed in the current 24-hour window.
    public var attemptsInWindow: Int
    public var windowStartSec: Int
    /// Set only in `scheduled`; nil means no timer at all.
    public var nextAttemptAtSec: Int?
    /// Set only for an Ask to Buy purchase.
    public var approvalDeadlineSec: Int?
    public var lastEventSec: Int

    public init(
        transactionKey: Int,
        context: IAPRetryNotificationContext,
        phase: IAPRetryNotificationRetryPhase,
        attemptsInWindow: Int,
        windowStartSec: Int,
        nextAttemptAtSec: Int?,
        approvalDeadlineSec: Int?,
        lastEventSec: Int
    ) {
        self.transactionKey = transactionKey
        self.context = context
        self.phase = phase
        self.attemptsInWindow = attemptsInWindow
        self.windowStartSec = windowStartSec
        self.nextAttemptAtSec = nextAttemptAtSec
        self.approvalDeadlineSec = approvalDeadlineSec
        self.lastEventSec = lastEventSec
    }
}

/// Quiet hours as whole local hours, `startHour` inclusive, `endHour` exclusive.
/// `startHour > endHour` crosses midnight; `startHour == endHour` means none.
public struct IAPRetryNotificationQuietHours: Sendable, Equatable, Hashable, Codable {
    public var startHour: Int
    public var endHour: Int

    public init(startHour: Int, endHour: Int) {
        self.startHour = startHour
        self.endHour = endHour
    }

    public static let standard = IAPRetryNotificationQuietHours(
        startHour: AppStoreIAPRetryNotificationSpec.quietStartHour,
        endHour: AppStoreIAPRetryNotificationSpec.quietEndHour
    )
}

/// Everything the notification gate needs; the caller reads the clock and the calendar.
public struct IAPRetryNotificationDeliveryContext: Sendable, Equatable, Hashable, Codable {
    public var kind: IAPRetryNotificationKind
    public var nowSec: Int
    /// Local time of day in seconds, 0 ..< 86400.
    public var localSecondOfDay: Int
    public var isForeground: Bool
    /// The player started this background download or turned this reminder on.
    public var playerOptedIn: Bool
    public var systemAuthorized: Bool
    /// When earlier system notifications were delivered (each ≤ `nowSec`).
    public var previousDeliveriesSec: [Int]
    public var quietHours: IAPRetryNotificationQuietHours

    public init(
        kind: IAPRetryNotificationKind,
        nowSec: Int,
        localSecondOfDay: Int,
        isForeground: Bool,
        playerOptedIn: Bool,
        systemAuthorized: Bool,
        previousDeliveriesSec: [Int],
        quietHours: IAPRetryNotificationQuietHours = .standard
    ) {
        self.kind = kind
        self.nowSec = nowSec
        self.localSecondOfDay = localSecondOfDay
        self.isForeground = isForeground
        self.playerOptedIn = playerOptedIn
        self.systemAuthorized = systemAuthorized
        self.previousDeliveriesSec = previousDeliveriesSec
        self.quietHours = quietHours
    }
}

/// The gate's answer: what happens and, when it is shown, when.
public struct IAPRetryNotificationDeliveryDecision: Sendable, Equatable, Hashable, Codable {
    public var outcome: IAPRetryNotificationDeliveryOutcome
    public var deliverAtSec: Int?

    public init(outcome: IAPRetryNotificationDeliveryOutcome, deliverAtSec: Int?) {
        self.outcome = outcome
        self.deliverAtSec = deliverAtSec
    }
}

/// Everything the permission gate needs.
public struct IAPRetryNotificationPermissionContext: Sendable, Equatable, Hashable, Codable {
    public var systemStatus: IAPRetryNotificationSystemStatus
    public var activeBackgroundMapDownloads: Int
    public var reminderToggleOn: Bool
    public var lastPrePromptDeclinedAtSec: Int?
    public var nowSec: Int

    public init(
        systemStatus: IAPRetryNotificationSystemStatus,
        activeBackgroundMapDownloads: Int,
        reminderToggleOn: Bool,
        lastPrePromptDeclinedAtSec: Int?,
        nowSec: Int
    ) {
        self.systemStatus = systemStatus
        self.activeBackgroundMapDownloads = activeBackgroundMapDownloads
        self.reminderToggleOn = reminderToggleOn
        self.lastPrePromptDeclinedAtSec = lastPrePromptDeclinedAtSec
        self.nowSec = nowSec
    }
}

/// Where a value comes from.
public enum IAPRetryNotificationValueBasis: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Follows from arithmetic or the calendar; not a choice.
    case exactMath
    /// The game's own default, waiting for the owner.
    case gameDefault
}

/// One value the owner may still change.
public struct IAPRetryNotificationPendingAssumption: Sendable, Equatable, Hashable, Codable {
    public var key: String
    public var basis: IAPRetryNotificationValueBasis
    public var value: String
    public var note: String

    public init(key: String, basis: IAPRetryNotificationValueBasis, value: String, note: String) {
        self.key = key
        self.basis = basis
        self.value = value
        self.note = note
    }
}

/// One App Store situation and the cases that check it.
public struct IAPRetryNotificationScenario: Sendable, Equatable, Hashable, Codable {
    public var id: String
    public var title: String
    public var caseIDs: [String]

    public init(id: String, title: String, caseIDs: [String]) {
        self.id = id
        self.title = title
        self.caseIDs = caseIDs
    }
}

/// One standard case: a script and its verbatim expected line.
public struct IAPRetryNotificationAuditCase: Sendable, Equatable, Hashable, Codable {
    public var id: String
    public var script: String
    public var expected: String

    public init(id: String, script: String, expected: String) {
        self.id = id
        self.script = script
        self.expected = expected
    }
}

/// The contract's constants, pending values, scenarios and cases.
public enum AppStoreIAPRetryNotificationSpec {
    // exactMath
    public static let secondsPerMinute = 60
    public static let secondsPerHour = 3600
    public static let secondsPerDay = 86400
    /// The smallest exponent with baseBackoffSec * 2^e ≥ maxBackoffSec (15 * 128 = 1920 ≥ 1800).
    public static let maxBackoffExponent = 7

    // gameDefault
    public static let baseBackoffSec = 15
    public static let maxBackoffSec = 1800
    public static let maxRetriesPerDay = 8
    public static let askToBuyGraceHours = 72
    public static let quietStartHour = 22
    public static let quietEndHour = 8
    public static let quietDeliveryDelayMinutes = 5
    public static let maxNotificationsPerRolling24h = 1
    public static let mapDownloadExpiryHours = 4
    public static let dailyChallengeExpiryHours = 12
    public static let permissionPrePromptCooldownDays = 14

    public static let pendingAssumptions: [IAPRetryNotificationPendingAssumption] = [
        IAPRetryNotificationPendingAssumption(key: "backoffFormula", basis: .exactMath, value: "min(baseBackoffSec * 2^min(attempt, maxBackoffExponent), maxBackoffSec)", note: "Integer shift; the exponent cap keeps it from overflowing."),
        IAPRetryNotificationPendingAssumption(key: "maxBackoffExponent", basis: .exactMath, value: "7", note: "Smallest e with 15 * 2^e >= 1800."),
        IAPRetryNotificationPendingAssumption(key: "rollingWindow", basis: .exactMath, value: "count(p: deliverAt - p < 86400) < maxNotificationsPerRolling24h", note: "Counted at the delivery time, not at the request time."),
        IAPRetryNotificationPendingAssumption(key: "quietCrossMidnight", basis: .exactMath, value: "startHour > endHour: hour >= startHour || hour < endHour", note: "startHour < endHour: startHour <= hour < endHour; equal: no quiet hours."),
        IAPRetryNotificationPendingAssumption(key: "quietDeferDelay", basis: .exactMath, value: "(endHour * 3600 + quietDeliveryDelayMinutes * 60 - secondOfDay + 86400) mod 86400", note: "Seconds until 08:05 local."),
        IAPRetryNotificationPendingAssumption(key: "baseBackoffSec", basis: .gameDefault, value: "15", note: "First retry after an offline purchase."),
        IAPRetryNotificationPendingAssumption(key: "maxBackoffSec", basis: .gameDefault, value: "1800", note: "Backoff ceiling."),
        IAPRetryNotificationPendingAssumption(key: "maxRetriesPerDay", basis: .gameDefault, value: "8", note: "Then dormant until a manual restore."),
        IAPRetryNotificationPendingAssumption(key: "askToBuyGraceHours", basis: .gameDefault, value: "72", note: "How long the waiting hint stays."),
        IAPRetryNotificationPendingAssumption(key: "quietStartHour", basis: .gameDefault, value: "22", note: "Quiet hours start, local."),
        IAPRetryNotificationPendingAssumption(key: "quietEndHour", basis: .gameDefault, value: "8", note: "Quiet hours end, local."),
        IAPRetryNotificationPendingAssumption(key: "quietDeliveryDelayMinutes", basis: .gameDefault, value: "5", note: "A deferred notification shows at 08:05."),
        IAPRetryNotificationPendingAssumption(key: "maxNotificationsPerRolling24h", basis: .gameDefault, value: "1", note: "At most one system notification in any 24 hours."),
        IAPRetryNotificationPendingAssumption(key: "mapDownloadExpiryHours", basis: .gameDefault, value: "4", note: "A finished download held longer than this is dropped."),
        IAPRetryNotificationPendingAssumption(key: "dailyChallengeExpiryHours", basis: .gameDefault, value: "12", note: "A reminder held longer than this is dropped."),
        IAPRetryNotificationPendingAssumption(key: "permissionPrePromptCooldownDays", basis: .gameDefault, value: "14", note: "After the player says later to the pre-prompt."),
    ]

    public static let standardScenarios: [IAPRetryNotificationScenario] = [
        IAPRetryNotificationScenario(id: "S01", title: "Airplane mode purchase queues its first retry after 15 seconds", caseIDs: ["C01", "C02"]),
        IAPRetryNotificationScenario(id: "S02", title: "Eight retries in a row, then dormant with no timer", caseIDs: ["C03"]),
        IAPRetryNotificationScenario(id: "S03", title: "Restore Purchases wakes a dormant purchase", caseIDs: ["C04"]),
        IAPRetryNotificationScenario(id: "S04", title: "Ask to Buy still waiting after 48 hours", caseIDs: ["C05", "C10"]),
        IAPRetryNotificationScenario(id: "S05", title: "Ask to Buy grace ends at 72 hours, a late approval still counts", caseIDs: ["C06"]),
        IAPRetryNotificationScenario(id: "S06", title: "A parent approves within the grace", caseIDs: ["C07"]),
        IAPRetryNotificationScenario(id: "S07", title: "A temporary store error, then success", caseIDs: ["C08"]),
        IAPRetryNotificationScenario(id: "S08", title: "A receipt that will never verify stops retrying", caseIDs: ["C09"]),
        IAPRetryNotificationScenario(id: "S09", title: "A map pack finishes at 23:30 or at 06:00", caseIDs: ["C11", "C12"]),
        IAPRetryNotificationScenario(id: "S10", title: "Playing in the foreground: a soft in-app hint instead", caseIDs: ["C13"]),
        IAPRetryNotificationScenario(id: "S11", title: "One notification in 24 hours, never a purchase nudge", caseIDs: ["C14", "C15"]),
        IAPRetryNotificationScenario(id: "S12", title: "First launch asks for no permission", caseIDs: ["C16"]),
    ]

    public static let standardAuditCases: [IAPRetryNotificationAuditCase] = [
        IAPRetryNotificationAuditCase(
            id: "C01",
            script: "backoff a=0;backoff a=1;backoff a=2;backoff a=3;backoff a=4;backoff a=5;backoff a=6;backoff a=7;backoff a=8;backoff a=62",
            expected: "C01|backoff a=0 delay=15|backoff a=1 delay=30|backoff a=2 delay=60|backoff a=3 delay=120|backoff a=4 delay=240|backoff a=5 delay=480|backoff a=6 delay=960|backoff a=7 delay=1800|backoff a=8 delay=1800|backoff a=62 delay=1800"
        ),
        IAPRetryNotificationAuditCase(
            id: "C02",
            script: "enq k=101 ctx=offlineCachedReceipt t=1000;tick k=101 t=1014;fail k=101 ctx=offlineCachedReceipt t=1015",
            expected: "C02|enq k=101 phase=scheduled ctx=offlineCachedReceipt tries=0 next=1015 deadline=- play=1|tick k=101 phase=scheduled ctx=offlineCachedReceipt tries=0 next=1015 deadline=- play=1|fail k=101 phase=scheduled ctx=offlineCachedReceipt tries=1 next=1045 deadline=- play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C03",
            script: "enq k=102 ctx=offlineCachedReceipt t=0;failN k=102 n=8 ctx=offlineCachedReceipt;tick k=102 t=90000",
            expected: "C03|enq k=102 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|failN at=15,45,105,225,465,945,1905,3705 k=102 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1|tick k=102 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C04",
            script: "enq k=103 ctx=offlineCachedReceipt t=0;failN k=103 n=8 ctx=offlineCachedReceipt;restore k=103 t=5000;fail k=103 ctx=transientStoreError t=5000;ok k=103 t=5030",
            expected: "C04|enq k=103 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|failN at=15,45,105,225,465,945,1905,3705 k=103 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1|restore k=103 phase=scheduled ctx=offlineCachedReceipt tries=0 next=5000 deadline=- play=1|fail k=103 phase=scheduled ctx=transientStoreError tries=1 next=5030 deadline=- play=1|ok k=103 phase=resolved ctx=transientStoreError tries=1 next=- deadline=- play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C05",
            script: "enq k=201 ctx=pendingParentApproval t=0;fail k=201 ctx=offlineCachedReceipt t=3600;tick k=201 t=172800;restore k=201 t=172800",
            expected: "C05|enq k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|fail k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|restore k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C06",
            script: "enq k=202 ctx=pendingParentApproval t=0;tick k=202 t=259199;tick k=202 t=259200;ok k=202 t=300000",
            expected: "C06|enq k=202 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=202 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=202 phase=expired ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|ok k=202 phase=resolved ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C07",
            script: "enq k=203 ctx=pendingParentApproval t=0;ok k=203 t=255600",
            expected: "C07|enq k=203 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|ok k=203 phase=resolved ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C08",
            script: "enq k=301 ctx=transientStoreError t=0;fail k=301 ctx=transientStoreError t=15;ok k=301 t=45",
            expected: "C08|enq k=301 phase=scheduled ctx=transientStoreError tries=0 next=15 deadline=- play=1|fail k=301 phase=scheduled ctx=transientStoreError tries=1 next=45 deadline=- play=1|ok k=301 phase=resolved ctx=transientStoreError tries=1 next=- deadline=- play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C09",
            script: "enq k=302 ctx=offlineCachedReceipt t=0;fail k=302 ctx=permanentVerificationFailure t=15;fail k=302 ctx=offlineCachedReceipt t=20;tick k=302 t=90000;restore k=302 t=90000",
            expected: "C09|enq k=302 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|fail k=302 phase=abandonedPermanentFailure ctx=permanentVerificationFailure tries=0 next=- deadline=- play=1|fail err=invalidTransition|tick k=302 phase=abandonedPermanentFailure ctx=permanentVerificationFailure tries=0 next=- deadline=- play=1|restore k=302 phase=scheduled ctx=permanentVerificationFailure tries=0 next=90000 deadline=- play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C10",
            script: "enq k=303 ctx=offlineCachedReceipt t=0;fail k=303 ctx=pendingParentApproval t=15;tick k=303 t=259214;tick k=303 t=259215",
            expected: "C10|enq k=303 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|fail k=303 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1|tick k=303 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1|tick k=303 phase=expired ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1"
        ),
        IAPRetryNotificationAuditCase(
            id: "C11",
            script: "notify kind=mapDownloadComplete sod=84600 t=84600 fg=0 opt=1 auth=1 sent=-;notify kind=dailyChallengeReminder sod=84600 t=84600 fg=0 opt=1 auth=1 sent=-",
            expected: "C11|notify kind=mapDownloadComplete outcome=discardedExpired at=-|notify kind=dailyChallengeReminder outcome=deferredUntilQuietEnd at=115500"
        ),
        IAPRetryNotificationAuditCase(
            id: "C12",
            script: "notify kind=mapDownloadComplete sod=21600 t=21600 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=79199 t=79199 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=28799 t=28799 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=28800 t=28800 fg=0 opt=1 auth=1 sent=-;quiet h=21;quiet h=22;quiet h=7;quiet h=8;quiet h=14 qs=13 qe=15;quiet h=23 qs=13 qe=15;quiet h=3 qs=0 qe=0",
            expected: "C12|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=29100|notify kind=mapDownloadComplete outcome=deliverNow at=79199|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=29100|notify kind=mapDownloadComplete outcome=deliverNow at=28800|quiet h=21 q=0|quiet h=22 q=1|quiet h=7 q=1|quiet h=8 q=0|quiet h=14 q=1|quiet h=23 q=0|quiet h=3 q=0"
        ),
        IAPRetryNotificationAuditCase(
            id: "C13",
            script: "notify kind=mapDownloadComplete sod=50400 t=50400 fg=1 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=84600 t=84600 fg=1 opt=1 auth=0 sent=50000;notify kind=dailyChallengeReminder sod=50460 t=50460 fg=0 opt=1 auth=1 sent=-",
            expected: "C13|notify kind=mapDownloadComplete outcome=inAppBannerOnly at=50400|notify kind=mapDownloadComplete outcome=inAppBannerOnly at=84600|notify kind=dailyChallengeReminder outcome=deliverNow at=50460"
        ),
        IAPRetryNotificationAuditCase(
            id: "C14",
            script: "notify kind=dailyChallengeReminder sod=36000 t=90000 fg=0 opt=1 auth=1 sent=86400;notify kind=dailyChallengeReminder sod=36000 t=172800 fg=0 opt=1 auth=1 sent=86400;notify kind=mapDownloadComplete sod=21600 t=167300 fg=0 opt=1 auth=1 sent=86400",
            expected: "C14|notify kind=dailyChallengeReminder outcome=rejectedRollingCap at=-|notify kind=dailyChallengeReminder outcome=deliverNow at=172800|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=174800"
        ),
        IAPRetryNotificationAuditCase(
            id: "C15",
            script: "notify kind=purchasePromotion sod=36000 t=36000 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=36000 t=36000 fg=0 opt=0 auth=1 sent=-;notify kind=dailyChallengeReminder sod=36000 t=36000 fg=0 opt=1 auth=0 sent=-;notify kind=dailyChallengeReminder sod=86400 t=36000 fg=0 opt=1 auth=1 sent=-;notify kind=dailyChallengeReminder sod=36000 t=36000 fg=0 opt=1 auth=1 sent=36001",
            expected: "C15|notify kind=purchasePromotion outcome=rejectedPromotional at=-|notify kind=mapDownloadComplete outcome=rejectedNotOptedIn at=-|notify kind=dailyChallengeReminder outcome=rejectedNotAuthorized at=-|notify kind=dailyChallengeReminder outcome=invalidInput at=-|notify kind=dailyChallengeReminder outcome=invalidInput at=-"
        ),
        IAPRetryNotificationAuditCase(
            id: "C16",
            script: "perm sys=notDetermined dl=0 rem=0 declined=- t=0;perm sys=notDetermined dl=1 rem=0 declined=- t=600;perm sys=notDetermined dl=0 rem=1 declined=0 t=1209599;perm sys=notDetermined dl=0 rem=1 declined=0 t=1209600;perm sys=denied dl=1 rem=1 declined=- t=1209600;perm sys=authorized dl=1 rem=0 declined=- t=1209600;perm sys=notDetermined dl=-1 rem=0 declined=- t=0",
            expected: "C16|perm noOptInYet|perm allowPrePrompt|perm prePromptCooldown|perm allowPrePrompt|perm systemDeniedSettingsHintOnly|perm alreadyAuthorized|perm invalidInput"
        ),
    ]

    /// FNV-1a 64 of the sixteen expected lines joined with "\n".
    public static let expectedLinesFNV1a64: UInt64 = 0xEF6C_1B9A_C52C_5F46
}
