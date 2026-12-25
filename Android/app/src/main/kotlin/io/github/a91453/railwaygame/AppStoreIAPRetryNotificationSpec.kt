package io.github.a91453.railwaygame

/*
 * Decision 2106: the Android 1:1 counterpart of iOS decision 1560
 * (`Sources/GamePresentation/AppStoreIAPRetryNotificationSpec.swift`).
 *
 * Pure values only for the offline purchase retry queue, local notification
 * quiet hours and rolling 24-hour budget, and the zero-interruption permission
 * gate: the four transaction contexts, six retry phases, notification kinds
 * and outcomes, permission verdicts, exactMath and gameDefault constants,
 * twelve store scenarios, and sixteen standard audit cases pinned by an
 * FNV-1a 64 digest.
 *
 * Nothing here talks to Play Billing or Android notification APIs, and nothing
 * reads a wall clock: every timestamp is passed in as a 64-bit `Long` to match
 * Swift's 64-bit `Int`. Type names are prefixed with `IAPRetryNotification` /
 * `AppStoreIAPRetryNotification` to avoid any collision with `EntitlementContract.kt`.
 */

/** Why a purchase's receipt could not be verified yet. */
enum class IAPRetryNotificationContext(val rawValue: String) {
    /** No network (airplane mode, a tunnel): keep the cached receipt, retry with backoff. */
    OFFLINE_CACHED_RECEIPT("offlineCachedReceipt"),

    /** Family Sharing Ask to Buy: waiting for a parent. Not a failure; kept for the grace period. */
    PENDING_PARENT_APPROVAL("pendingParentApproval"),

    /** The store answered with a temporary error: retry with backoff. */
    TRANSIENT_STORE_ERROR("transientStoreError"),

    /** The signature or receipt will never verify: stop retrying until the player restores. */
    PERMANENT_VERIFICATION_FAILURE("permanentVerificationFailure"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationContext? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Where one queued purchase stands. */
enum class IAPRetryNotificationRetryPhase(val rawValue: String) {
    /** The next automatic attempt is scheduled at `nextAttemptAtSec`. */
    SCHEDULED("scheduled"),

    /** Ask to Buy: no automatic attempts, kept until `approvalDeadlineSec`. */
    AWAITING_APPROVAL("awaitingApproval"),

    /** The day's retries are used up: no timer, only a manual restore sends it again. */
    DORMANT_MANUAL_RESTORE("dormantManualRestore"),

    /** A permanent verification failure: no timer, only a manual restore sends it again. */
    ABANDONED_PERMANENT_FAILURE("abandonedPermanentFailure"),

    /** Verified: finished. */
    RESOLVED("resolved"),

    /** The Ask to Buy grace ran out: the waiting hint is gone (a late approval is still honoured). */
    EXPIRED("expired"),
    ;

    /** The queue never stands between the player and offline play, in any phase. */
    val blocksOfflinePlay: Boolean get() = false

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationRetryPhase? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What a local notification is about. */
enum class IAPRetryNotificationKind(val rawValue: String) {
    /** A map pack the player chose to download in the background has finished. */
    MAP_DOWNLOAD_COMPLETE("mapDownloadComplete"),

    /** The daily challenge reminder the player turned on. */
    DAILY_CHALLENGE_REMINDER("dailyChallengeReminder"),

    /** An advertisement or a nudge to buy: never sent, in any state. */
    PURCHASE_PROMOTION("purchasePromotion"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What the notification gate does with one notification. */
enum class IAPRetryNotificationDeliveryOutcome(val rawValue: String) {
    DELIVER_NOW("deliverNow"),
    DEFERRED_UNTIL_QUIET_END("deferredUntilQuietEnd"),

    /** The player is playing: a soft in-app status hint instead, no system notification, no quota used. */
    IN_APP_BANNER_ONLY("inAppBannerOnly"),

    /** The quiet hours would hold it past its expiry: dropped. */
    DISCARDED_EXPIRED("discardedExpired"),
    REJECTED_ROLLING_CAP("rejectedRollingCap"),
    REJECTED_NOT_OPTED_IN("rejectedNotOptedIn"),
    REJECTED_NOT_AUTHORIZED("rejectedNotAuthorized"),
    REJECTED_PROMOTIONAL("rejectedPromotional"),
    INVALID_INPUT("invalidInput"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationDeliveryOutcome? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The system's notification permission. */
enum class IAPRetryNotificationSystemStatus(val rawValue: String) {
    NOT_DETERMINED("notDetermined"),
    DENIED("denied"),
    AUTHORIZED("authorized"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationSystemStatus? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What the permission gate allows. */
enum class IAPRetryNotificationPermissionVerdict(val rawValue: String) {
    /** The in-app pre-prompt may show; the system dialog follows only if the player accepts it. */
    ALLOW_PRE_PROMPT("allowPrePrompt"),
    ALREADY_AUTHORIZED("alreadyAuthorized"),

    /** The system said no: only a hint to Settings when the player turns a toggle on. */
    SYSTEM_DENIED_SETTINGS_HINT_ONLY("systemDeniedSettingsHintOnly"),

    /** No background download and no reminder turned on: nothing to ask for. */
    NO_OPT_IN_YET("noOptInYet"),

    /** The player said "later" to the pre-prompt less than the cooldown ago. */
    PRE_PROMPT_COOLDOWN("prePromptCooldown"),
    INVALID_INPUT("invalidInput"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationPermissionVerdict? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Why an operation was refused. Every refusal leaves the queue as it was. */
enum class IAPRetryNotificationError(val rawValue: String) {
    INVALID_TRANSACTION_KEY("invalidTransactionKey"),
    NEGATIVE_TIME("negativeTime"),
    TIME_WENT_BACKWARDS("timeWentBackwards"),
    DUPLICATE_ENTRY("duplicateEntry"),
    UNKNOWN_ENTRY("unknownEntry"),
    INVALID_TRANSITION("invalidTransition"),
    INVALID_ATTEMPT("invalidAttempt"),
    INVALID_HOUR("invalidHour"),
    INVALID_QUEUE("invalidQueue"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationError? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Throwable wrapper carrying an [IAPRetryNotificationError]. */
class IAPRetryNotificationException(val error: IAPRetryNotificationError) :
    IllegalArgumentException(error.rawValue)

/** One purchase waiting for its receipt to verify. */
data class IAPRetryNotificationQueueEntry(
    val transactionKey: Long,
    val context: IAPRetryNotificationContext,
    val phase: IAPRetryNotificationRetryPhase,
    /** Automatic attempts that failed in the current 24-hour window. */
    val attemptsInWindow: Long,
    val windowStartSec: Long,
    /** Set only in `scheduled`; null means no timer at all. */
    val nextAttemptAtSec: Long?,
    /** Set only for an Ask to Buy purchase. */
    val approvalDeadlineSec: Long?,
    val lastEventSec: Long,
)

/**
 * Quiet hours as whole local hours, `startHour` inclusive, `endHour` exclusive.
 * `startHour > endHour` crosses midnight; `startHour == endHour` means none.
 */
data class IAPRetryNotificationQuietHours(
    val startHour: Long,
    val endHour: Long,
) {
    companion object {
        val standard = IAPRetryNotificationQuietHours(
            startHour = AppStoreIAPRetryNotificationSpec.QUIET_START_HOUR,
            endHour = AppStoreIAPRetryNotificationSpec.QUIET_END_HOUR,
        )
    }
}

/** Everything the notification gate needs; the caller reads the clock and the calendar. */
data class IAPRetryNotificationDeliveryContext(
    val kind: IAPRetryNotificationKind,
    val nowSec: Long,
    /** Local time of day in seconds, 0 ..< 86400. */
    val localSecondOfDay: Long,
    val isForeground: Boolean,
    /** The player started this background download or turned this reminder on. */
    val playerOptedIn: Boolean,
    val systemAuthorized: Boolean,
    /** When earlier system notifications were delivered (each <= `nowSec`). */
    val previousDeliveriesSec: List<Long>,
    val quietHours: IAPRetryNotificationQuietHours = IAPRetryNotificationQuietHours.standard,
)

/** The gate's answer: what happens and, when it is shown, when. */
data class IAPRetryNotificationDeliveryDecision(
    val outcome: IAPRetryNotificationDeliveryOutcome,
    val deliverAtSec: Long?,
)

/** Everything the permission gate needs. */
data class IAPRetryNotificationPermissionContext(
    val systemStatus: IAPRetryNotificationSystemStatus,
    val activeBackgroundMapDownloads: Long,
    val reminderToggleOn: Boolean,
    val lastPrePromptDeclinedAtSec: Long?,
    val nowSec: Long,
)

/** Where a value comes from. */
enum class IAPRetryNotificationValueBasis(val rawValue: String) {
    /** Follows from arithmetic or the calendar; not a choice. */
    EXACT_MATH("exactMath"),

    /** The game's own default, waiting for the owner. */
    GAME_DEFAULT("gameDefault"),
    ;

    companion object {
        fun fromRaw(raw: String): IAPRetryNotificationValueBasis? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One value the owner may still change. */
data class IAPRetryNotificationPendingAssumption(
    val key: String,
    val basis: IAPRetryNotificationValueBasis,
    val value: String,
    val note: String,
)

/** One store situation and the cases that check it. */
data class IAPRetryNotificationScenario(
    val id: String,
    val title: String,
    val caseIDs: List<String>,
)

/** One standard case: a script and its verbatim expected line. */
data class IAPRetryNotificationAuditCase(
    val id: String,
    val script: String,
    val expected: String,
)

/** The contract's constants, pending values, scenarios and cases. */
object AppStoreIAPRetryNotificationSpec {
    // exactMath
    const val SECONDS_PER_MINUTE = 60L
    const val SECONDS_PER_HOUR = 3600L
    const val SECONDS_PER_DAY = 86400L

    /** The smallest exponent with baseBackoffSec * 2^e >= maxBackoffSec (15 * 128 = 1920 >= 1800). */
    const val MAX_BACKOFF_EXPONENT = 7L

    // gameDefault
    const val BASE_BACKOFF_SEC = 15L
    const val MAX_BACKOFF_SEC = 1800L
    const val MAX_RETRIES_PER_DAY = 8L
    const val ASK_TO_BUY_GRACE_HOURS = 72L
    const val QUIET_START_HOUR = 22L
    const val QUIET_END_HOUR = 8L
    const val QUIET_DELIVERY_DELAY_MINUTES = 5L
    const val MAX_NOTIFICATIONS_PER_ROLLING_24H = 1L
    const val MAP_DOWNLOAD_EXPIRY_HOURS = 4L
    const val DAILY_CHALLENGE_EXPIRY_HOURS = 12L
    const val PERMISSION_PRE_PROMPT_COOLDOWN_DAYS = 14L

    val pendingAssumptions: List<IAPRetryNotificationPendingAssumption> = listOf(
        IAPRetryNotificationPendingAssumption(
            key = "backoffFormula",
            basis = IAPRetryNotificationValueBasis.EXACT_MATH,
            value = "min(baseBackoffSec * 2^min(attempt, maxBackoffExponent), maxBackoffSec)",
            note = "Integer shift; the exponent cap keeps it from overflowing.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "maxBackoffExponent",
            basis = IAPRetryNotificationValueBasis.EXACT_MATH,
            value = "7",
            note = "Smallest e with 15 * 2^e >= 1800.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "rollingWindow",
            basis = IAPRetryNotificationValueBasis.EXACT_MATH,
            value = "count(p: deliverAt - p < 86400) < maxNotificationsPerRolling24h",
            note = "Counted at the delivery time, not at the request time.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "quietCrossMidnight",
            basis = IAPRetryNotificationValueBasis.EXACT_MATH,
            value = "startHour > endHour: hour >= startHour || hour < endHour",
            note = "startHour < endHour: startHour <= hour < endHour; equal: no quiet hours.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "quietDeferDelay",
            basis = IAPRetryNotificationValueBasis.EXACT_MATH,
            value = "(endHour * 3600 + quietDeliveryDelayMinutes * 60 - secondOfDay + 86400) mod 86400",
            note = "Seconds until 08:05 local.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "baseBackoffSec",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "15",
            note = "First retry after an offline purchase.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "maxBackoffSec",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "1800",
            note = "Backoff ceiling.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "maxRetriesPerDay",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "8",
            note = "Then dormant until a manual restore.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "askToBuyGraceHours",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "72",
            note = "How long the waiting hint stays.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "quietStartHour",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "22",
            note = "Quiet hours start, local.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "quietEndHour",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "8",
            note = "Quiet hours end, local.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "quietDeliveryDelayMinutes",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "5",
            note = "A deferred notification shows at 08:05.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "maxNotificationsPerRolling24h",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "1",
            note = "At most one system notification in any 24 hours.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "mapDownloadExpiryHours",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "4",
            note = "A finished download held longer than this is dropped.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "dailyChallengeExpiryHours",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "12",
            note = "A reminder held longer than this is dropped.",
        ),
        IAPRetryNotificationPendingAssumption(
            key = "permissionPrePromptCooldownDays",
            basis = IAPRetryNotificationValueBasis.GAME_DEFAULT,
            value = "14",
            note = "After the player says later to the pre-prompt.",
        ),
    )

    val standardScenarios: List<IAPRetryNotificationScenario> = listOf(
        IAPRetryNotificationScenario(id = "S01", title = "Airplane mode purchase queues its first retry after 15 seconds", caseIDs = listOf("C01", "C02")),
        IAPRetryNotificationScenario(id = "S02", title = "Eight retries in a row, then dormant with no timer", caseIDs = listOf("C03")),
        IAPRetryNotificationScenario(id = "S03", title = "Restore Purchases wakes a dormant purchase", caseIDs = listOf("C04")),
        IAPRetryNotificationScenario(id = "S04", title = "Ask to Buy still waiting after 48 hours", caseIDs = listOf("C05", "C10")),
        IAPRetryNotificationScenario(id = "S05", title = "Ask to Buy grace ends at 72 hours, a late approval still counts", caseIDs = listOf("C06")),
        IAPRetryNotificationScenario(id = "S06", title = "A parent approves within the grace", caseIDs = listOf("C07")),
        IAPRetryNotificationScenario(id = "S07", title = "A temporary store error, then success", caseIDs = listOf("C08")),
        IAPRetryNotificationScenario(id = "S08", title = "A receipt that will never verify stops retrying", caseIDs = listOf("C09")),
        IAPRetryNotificationScenario(id = "S09", title = "A map pack finishes at 23:30 or at 06:00", caseIDs = listOf("C11", "C12")),
        IAPRetryNotificationScenario(id = "S10", title = "Playing in the foreground: a soft in-app hint instead", caseIDs = listOf("C13")),
        IAPRetryNotificationScenario(id = "S11", title = "One notification in 24 hours, never a purchase nudge", caseIDs = listOf("C14", "C15")),
        IAPRetryNotificationScenario(id = "S12", title = "First launch asks for no permission", caseIDs = listOf("C16")),
    )

    val standardAuditCases: List<IAPRetryNotificationAuditCase> = listOf(
        IAPRetryNotificationAuditCase(
            id = "C01",
            script = "backoff a=0;backoff a=1;backoff a=2;backoff a=3;backoff a=4;backoff a=5;backoff a=6;backoff a=7;backoff a=8;backoff a=62",
            expected = "C01|backoff a=0 delay=15|backoff a=1 delay=30|backoff a=2 delay=60|backoff a=3 delay=120|backoff a=4 delay=240|backoff a=5 delay=480|backoff a=6 delay=960|backoff a=7 delay=1800|backoff a=8 delay=1800|backoff a=62 delay=1800",
        ),
        IAPRetryNotificationAuditCase(
            id = "C02",
            script = "enq k=101 ctx=offlineCachedReceipt t=1000;tick k=101 t=1014;fail k=101 ctx=offlineCachedReceipt t=1015",
            expected = "C02|enq k=101 phase=scheduled ctx=offlineCachedReceipt tries=0 next=1015 deadline=- play=1|tick k=101 phase=scheduled ctx=offlineCachedReceipt tries=0 next=1015 deadline=- play=1|fail k=101 phase=scheduled ctx=offlineCachedReceipt tries=1 next=1045 deadline=- play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C03",
            script = "enq k=102 ctx=offlineCachedReceipt t=0;failN k=102 n=8 ctx=offlineCachedReceipt;tick k=102 t=90000",
            expected = "C03|enq k=102 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|failN at=15,45,105,225,465,945,1905,3705 k=102 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1|tick k=102 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C04",
            script = "enq k=103 ctx=offlineCachedReceipt t=0;failN k=103 n=8 ctx=offlineCachedReceipt;restore k=103 t=5000;fail k=103 ctx=transientStoreError t=5000;ok k=103 t=5030",
            expected = "C04|enq k=103 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|failN at=15,45,105,225,465,945,1905,3705 k=103 phase=dormantManualRestore ctx=offlineCachedReceipt tries=8 next=- deadline=- play=1|restore k=103 phase=scheduled ctx=offlineCachedReceipt tries=0 next=5000 deadline=- play=1|fail k=103 phase=scheduled ctx=transientStoreError tries=1 next=5030 deadline=- play=1|ok k=103 phase=resolved ctx=transientStoreError tries=1 next=- deadline=- play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C05",
            script = "enq k=201 ctx=pendingParentApproval t=0;fail k=201 ctx=offlineCachedReceipt t=3600;tick k=201 t=172800;restore k=201 t=172800",
            expected = "C05|enq k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|fail k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|restore k=201 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C06",
            script = "enq k=202 ctx=pendingParentApproval t=0;tick k=202 t=259199;tick k=202 t=259200;ok k=202 t=300000",
            expected = "C06|enq k=202 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=202 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|tick k=202 phase=expired ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|ok k=202 phase=resolved ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C07",
            script = "enq k=203 ctx=pendingParentApproval t=0;ok k=203 t=255600",
            expected = "C07|enq k=203 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1|ok k=203 phase=resolved ctx=pendingParentApproval tries=0 next=- deadline=259200 play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C08",
            script = "enq k=301 ctx=transientStoreError t=0;fail k=301 ctx=transientStoreError t=15;ok k=301 t=45",
            expected = "C08|enq k=301 phase=scheduled ctx=transientStoreError tries=0 next=15 deadline=- play=1|fail k=301 phase=scheduled ctx=transientStoreError tries=1 next=45 deadline=- play=1|ok k=301 phase=resolved ctx=transientStoreError tries=1 next=- deadline=- play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C09",
            script = "enq k=302 ctx=offlineCachedReceipt t=0;fail k=302 ctx=permanentVerificationFailure t=15;fail k=302 ctx=offlineCachedReceipt t=20;tick k=302 t=90000;restore k=302 t=90000",
            expected = "C09|enq k=302 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|fail k=302 phase=abandonedPermanentFailure ctx=permanentVerificationFailure tries=0 next=- deadline=- play=1|fail err=invalidTransition|tick k=302 phase=abandonedPermanentFailure ctx=permanentVerificationFailure tries=0 next=- deadline=- play=1|restore k=302 phase=scheduled ctx=permanentVerificationFailure tries=0 next=90000 deadline=- play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C10",
            script = "enq k=303 ctx=offlineCachedReceipt t=0;fail k=303 ctx=pendingParentApproval t=15;tick k=303 t=259214;tick k=303 t=259215",
            expected = "C10|enq k=303 phase=scheduled ctx=offlineCachedReceipt tries=0 next=15 deadline=- play=1|fail k=303 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1|tick k=303 phase=awaitingApproval ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1|tick k=303 phase=expired ctx=pendingParentApproval tries=0 next=- deadline=259215 play=1",
        ),
        IAPRetryNotificationAuditCase(
            id = "C11",
            script = "notify kind=mapDownloadComplete sod=84600 t=84600 fg=0 opt=1 auth=1 sent=-;notify kind=dailyChallengeReminder sod=84600 t=84600 fg=0 opt=1 auth=1 sent=-",
            expected = "C11|notify kind=mapDownloadComplete outcome=discardedExpired at=-|notify kind=dailyChallengeReminder outcome=deferredUntilQuietEnd at=115500",
        ),
        IAPRetryNotificationAuditCase(
            id = "C12",
            script = "notify kind=mapDownloadComplete sod=21600 t=21600 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=79199 t=79199 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=28799 t=28799 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=28800 t=28800 fg=0 opt=1 auth=1 sent=-;quiet h=21;quiet h=22;quiet h=7;quiet h=8;quiet h=14 qs=13 qe=15;quiet h=23 qs=13 qe=15;quiet h=3 qs=0 qe=0",
            expected = "C12|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=29100|notify kind=mapDownloadComplete outcome=deliverNow at=79199|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=29100|notify kind=mapDownloadComplete outcome=deliverNow at=28800|quiet h=21 q=0|quiet h=22 q=1|quiet h=7 q=1|quiet h=8 q=0|quiet h=14 q=1|quiet h=23 q=0|quiet h=3 q=0",
        ),
        IAPRetryNotificationAuditCase(
            id = "C13",
            script = "notify kind=mapDownloadComplete sod=50400 t=50400 fg=1 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=84600 t=84600 fg=1 opt=1 auth=0 sent=50000;notify kind=dailyChallengeReminder sod=50460 t=50460 fg=0 opt=1 auth=1 sent=-",
            expected = "C13|notify kind=mapDownloadComplete outcome=inAppBannerOnly at=50400|notify kind=mapDownloadComplete outcome=inAppBannerOnly at=84600|notify kind=dailyChallengeReminder outcome=deliverNow at=50460",
        ),
        IAPRetryNotificationAuditCase(
            id = "C14",
            script = "notify kind=dailyChallengeReminder sod=36000 t=90000 fg=0 opt=1 auth=1 sent=86400;notify kind=dailyChallengeReminder sod=36000 t=172800 fg=0 opt=1 auth=1 sent=86400;notify kind=mapDownloadComplete sod=21600 t=167300 fg=0 opt=1 auth=1 sent=86400",
            expected = "C14|notify kind=dailyChallengeReminder outcome=rejectedRollingCap at=-|notify kind=dailyChallengeReminder outcome=deliverNow at=172800|notify kind=mapDownloadComplete outcome=deferredUntilQuietEnd at=174800",
        ),
        IAPRetryNotificationAuditCase(
            id = "C15",
            script = "notify kind=purchasePromotion sod=36000 t=36000 fg=0 opt=1 auth=1 sent=-;notify kind=mapDownloadComplete sod=36000 t=36000 fg=0 opt=0 auth=1 sent=-;notify kind=dailyChallengeReminder sod=36000 t=36000 fg=0 opt=1 auth=0 sent=-;notify kind=dailyChallengeReminder sod=86400 t=36000 fg=0 opt=1 auth=1 sent=-;notify kind=dailyChallengeReminder sod=36000 t=36000 fg=0 opt=1 auth=1 sent=36001",
            expected = "C15|notify kind=purchasePromotion outcome=rejectedPromotional at=-|notify kind=mapDownloadComplete outcome=rejectedNotOptedIn at=-|notify kind=dailyChallengeReminder outcome=rejectedNotAuthorized at=-|notify kind=dailyChallengeReminder outcome=invalidInput at=-|notify kind=dailyChallengeReminder outcome=invalidInput at=-",
        ),
        IAPRetryNotificationAuditCase(
            id = "C16",
            script = "perm sys=notDetermined dl=0 rem=0 declined=- t=0;perm sys=notDetermined dl=1 rem=0 declined=- t=600;perm sys=notDetermined dl=0 rem=1 declined=0 t=1209599;perm sys=notDetermined dl=0 rem=1 declined=0 t=1209600;perm sys=denied dl=1 rem=1 declined=- t=1209600;perm sys=authorized dl=1 rem=0 declined=- t=1209600;perm sys=notDetermined dl=-1 rem=0 declined=- t=0",
            expected = "C16|perm noOptInYet|perm allowPrePrompt|perm prePromptCooldown|perm allowPrePrompt|perm systemDeniedSettingsHintOnly|perm alreadyAuthorized|perm invalidInput",
        ),
    )

    /** FNV-1a 64 of the sixteen expected lines joined with "\n". */
    const val EXPECTED_LINES_FNV1A64: ULong = 0xEF6C_1B9A_C52C_5F46uL
}
