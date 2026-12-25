package io.github.a91453.railwaygame

/*
 * Decision 2106: the Android 1:1 counterpart of iOS decision 1526
 * (`Sources/GamePresentation/AppStoreReviewTelemetrySpec.swift`).
 *
 * Pure integer contract for two things the 1.0 build may later do and does not
 * do yet: ask for a store rating through the system review flow, and send
 * coarse, anonymous usage counts after the player has explicitly opted in.
 *
 * - Review requests have two layers of limits (three per rolling year, one per
 *   major version, and 45 whole days between requests), five silent guards
 *   (tutorial in progress, tutorial skip warmup, recent crash or save rescue,
 *   active deadlock, negative balance), and require a clear positive moment.
 * - Telemetry starts `undecided`, sends nothing before an explicit opt-in
 *   after the privacy notice, and purges its queue immediately on withdrawal.
 * - Every packet passes a strict PII firewall and whitelist before queueing,
 *   bounded by daily event and byte caps.
 *
 * Pure values only: no billing, no Play Core, no network, no wall clock, no
 * floating-point arithmetic. Every numeric quantity is 64-bit `Long` to match
 * Swift's 64-bit `Int`.
 */

/** Where a number comes from. */
enum class AppStoreReviewTelemetrySourceLevel(val rawValue: String) {
    /** Arithmetic or a fixed frequency rule of the contract (rolling-year quota, version limit, cooldown). */
    EXACT_MATH("exactMath"),

    /** The game's own threshold, not yet calibrated against real play. */
    GAME_DEFAULT("gameDefault"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewTelemetrySourceLevel? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One named number of the decision, with its source. */
data class AppStoreReviewTelemetryConstant(
    val id: String,
    val value: Long,
    val source: AppStoreReviewTelemetrySourceLevel,
    val note: String,
)

// Review request

/** Where the player is with the tutorial. */
enum class AppStoreReviewTutorialState(val rawValue: String) {
    IN_PROGRESS("inProgress"),
    COMPLETED("completed"),
    SKIPPED("skipped"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewTutorialState? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** A clear good moment the game reports at the instant it happens. */
enum class AppStoreReviewPositiveMomentKind(val rawValue: String) {
    /** The network's on-time share first passes the threshold (permille). */
    ON_TIME_BREAKTHROUGH("onTimeBreakthrough"),

    /** A whole region's lines reach a milestone (tier). */
    REGION_MILESTONE("regionMilestone"),

    /** The network has run without a deadlock for this many simulated seconds. */
    STABLE_NO_DEADLOCK("stableNoDeadlock"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewPositiveMomentKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

data class AppStoreReviewPositiveMoment(
    val kind: AppStoreReviewPositiveMomentKind,
    /** Permille, tier or simulated seconds, by [kind]. */
    val value: Long,
)

/** One earlier review request: when (seconds) and under which major version. */
data class AppStoreReviewPromptRecord(
    val atSeconds: Long,
    val appMajorVersion: Long,
)

/** Everything the review-request judge reads; integers and flags only. */
data class AppStoreReviewPromptContext(
    val nowSeconds: Long,
    val appMajorVersion: Long,
    val history: List<AppStoreReviewPromptRecord>,
    val tutorial: AppStoreReviewTutorialState,
    /** Complete train arrivals since the tutorial was skipped. */
    val arrivalsSinceTutorialSkip: Long,
    /** The last crash or save rescue, if any. */
    val lastCrashOrRescueAtSeconds: Long?,
    val activeDeadlockCount: Long,
    val balanceBelowZero: Boolean,
    val playedMinutes: Long,
    val moment: AppStoreReviewPositiveMoment?,
)

enum class AppStoreReviewPromptVerdict(val rawValue: String) {
    /** Ask now. */
    PROMPT("prompt"),

    /** A silent guard: the player is having a bad moment. */
    SUPPRESSED("suppressed"),

    /** A frequency limit. */
    BLOCKED("blocked"),

    /** No guard and no limit, but not a good enough moment yet. */
    NOT_YET("notYet"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewPromptVerdict? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Why, in the order the judge asks: guards, then limits, then the moment. */
enum class AppStoreReviewPromptReason(val rawValue: String) {
    NONE("none"),
    TUTORIAL_INCOMPLETE("tutorialIncomplete"),
    TUTORIAL_SKIP_WARMUP("tutorialSkipWarmup"),
    RECENT_CRASH("recentCrash"),
    ACTIVE_DEADLOCK("activeDeadlock"),
    NEGATIVE_BALANCE("negativeBalance"),
    ROLLING_YEAR_QUOTA("rollingYearQuota"),
    APP_VERSION_LIMIT("appVersionLimit"),
    COOLDOWN("cooldown"),
    PLAY_TIME_BELOW_MINIMUM("playTimeBelowMinimum"),
    NO_POSITIVE_MOMENT("noPositiveMoment"),
    MOMENT_BELOW_THRESHOLD("momentBelowThreshold"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewPromptReason? = entries.firstOrNull { it.rawValue == raw }
    }
}

data class AppStoreReviewPromptDecision(
    val verdict: AppStoreReviewPromptVerdict,
    val reason: AppStoreReviewPromptReason,
    val yearPrompts: Long,
    val versionPrompts: Long,
    val daysSinceLast: Long?,
    val hoursSinceCrash: Long?,
)

// Telemetry consent

/** Consent. The start is always `undecided`; nothing is ever on by default. */
enum class AppStoreReviewTelemetryConsentState(val rawValue: String) {
    UNDECIDED("undecided"),
    DECLINED("declined"),
    OPTED_IN("optedIn"),
    REVOKED("revoked"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewTelemetryConsentState? = entries.firstOrNull { it.rawValue == raw }
    }
}

enum class AppStoreReviewTelemetryConsentAction(val rawValue: String) {
    /** The privacy notice was shown in full. */
    PRESENT_NOTICE("presentNotice"),

    /** The player said yes after the notice. */
    ACCEPT("accept"),

    /** The player said no (from `optedIn` this is a withdrawal). */
    DECLINE("decline"),

    /** The player withdrew consent. */
    REVOKE("revoke"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewTelemetryConsentAction? = entries.firstOrNull { it.rawValue == raw }
    }
}

// Telemetry whitelist and firewall

/** How a whitelisted field's value must look. */
sealed interface AppStoreReviewTelemetryValueRule {
    /** Lower-case ASCII letters, digits and hyphens, starting with a letter. */
    data object Slug : AppStoreReviewTelemetryValueRule

    /** A plain decimal integer in the closed range. */
    data class IntegerRange(val low: Long, val high: Long) : AppStoreReviewTelemetryValueRule

    /** One of a fixed list. */
    data class OneOf(val choices: List<String>) : AppStoreReviewTelemetryValueRule

    /** One to three dot-separated numbers of one to three digits. */
    data object Version : AppStoreReviewTelemetryValueRule
}

data class AppStoreReviewTelemetryFieldRule(
    val key: String,
    val rule: AppStoreReviewTelemetryValueRule,
)

/** A whitelisted event and the only fields it may carry. */
data class AppStoreReviewTelemetryEventRule(
    val name: String,
    val fields: List<String>,
)

data class AppStoreReviewTelemetryField(
    val key: String,
    val value: String,
)

data class AppStoreReviewTelemetryEvent(
    val name: String,
    val fields: List<AppStoreReviewTelemetryField>,
)

/** Why the firewall called a field personal data. Checked in this order. */
enum class AppStoreReviewPIIRule(val rawValue: String) {
    FORBIDDEN_KEY("forbiddenKey"),
    EMAIL_LIKE("emailLike"),
    IPV4_LIKE("ipv4Like"),
    UUID_LIKE("uuidLike"),
    COORDINATE_LIKE("coordinateLike"),
    LONG_DIGIT_RUN("longDigitRun"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreReviewPIIRule? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * What happened to one submitted event. A key is shown only when it is a plain
 * lower-case key; anything else shows as `redacted`, so the log never repeats
 * what it refused.
 */
sealed interface AppStoreReviewTelemetryOutcome {
    val text: String

    data object Queued : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "queued"
    }

    data object DroppedNoConsent : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "droppedNoConsent"
    }

    data class RejectedPII(val key: String, val rule: AppStoreReviewPIIRule) : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "rejectedPII:$key:${rule.rawValue}"
    }

    data object RejectedUnlistedEvent : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "rejectedUnlistedEvent"
    }

    data class RejectedUnlistedField(val key: String) : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "rejectedUnlisted:$key"
    }

    data class RejectedInvalid(val key: String) : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "rejectedInvalid:$key"
    }

    data object RejectedOversized : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "rejectedOversized"
    }

    data object DroppedDailyEventCap : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "droppedDailyEventCap"
    }

    data object DroppedDailyByteCap : AppStoreReviewTelemetryOutcome {
        override val text: String get() = "droppedDailyByteCap"
    }
}

// Scenarios and reference cases

/** One store-review or player situation and the reference cases that pin it. */
data class AppStoreReviewTelemetryScenario(
    val id: String,
    val title: String,
    /** The App Review Guideline it answers (5.6.1 reviews, 5.1.1 consent and collection, 5.1.2 use and sharing). */
    val guideline: String,
    val caseIDs: List<String>,
)

data class AppStoreReviewPromptReferenceCase(
    val id: String,
    val context: AppStoreReviewPromptContext,
    val expected: String,
)

/**
 * A telemetry case is a script of steps separated by `;`: `notice`, `accept`,
 * `decline`, `revoke`, `clock <seconds>`, `flush`, and `send <event> key=value ...`
 * (`send*N` repeats it N times).
 */
data class AppStoreReviewTelemetryReferenceCase(
    val id: String,
    val script: String,
    val expected: String,
)

// The registry

object AppStoreReviewTelemetryRegistry {
    // Units.
    const val SECONDS_PER_HOUR = 3600L
    const val SECONDS_PER_DAY = 86400L

    // The review request's frequency limits.
    const val ROLLING_YEAR_DAYS = 365L
    const val MAX_PROMPTS_PER_ROLLING_YEAR = 3L
    const val MAX_PROMPTS_PER_APP_VERSION = 1L
    const val MIN_COOLDOWN_DAYS_BETWEEN_PROMPTS = 45L

    // The silent guards.
    const val RECENT_CRASH_WITHIN_HOURS = 72L
    const val TUTORIAL_SKIP_WARMUP_ARRIVALS = 3L

    // The good moment.
    const val MIN_PLAY_MINUTES_BEFORE_PROMPT = 25L
    const val ON_TIME_BREAKTHROUGH_PERMILLE = 900L
    const val REGION_MILESTONE_MINIMUM_TIER = 1L
    const val STABLE_NO_DEADLOCK_SECONDS = 600L

    // Telemetry size limits.
    const val TELEMETRY_BATCH_SIZE = 20L
    const val MAX_EVENTS_PER_DAY = 40L
    const val MAX_BYTES_PER_DAY = 3072L
    const val MAX_FIELDS_PER_EVENT = 6L
    const val MAX_VALUE_BYTES = 32L
    const val MAX_PLAIN_KEY_BYTES = 32L
    const val FIELD_SEPARATOR_BYTES = 2L
    const val VERSION_MAX_PARTS = 3L
    const val VERSION_PART_MAX_DIGITS = 3L

    // The firewall's patterns.
    const val IPV4_OCTETS = 4L
    const val IPV4_OCTET_MAXIMUM = 255L
    const val IPV4_OCTET_MAX_DIGITS = 3L
    const val UUID_LENGTH = 36L
    const val COORDINATE_FRACTION_DIGITS = 4L
    const val LONG_DIGIT_RUN_MINIMUM = 9L

    /** The hyphenated UUID's hex group lengths (8-4-4-4-12). */
    val uuidGroupLengths: List<Int> = listOf(8, 4, 4, 4, 12)

    val constants: List<AppStoreReviewTelemetryConstant> = listOf(
        constant("secondsPerHour", 3600, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "seconds in an hour"),
        constant("secondsPerDay", 86400, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "seconds in a day"),
        constant("rollingYearDays", 365, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "the system's rolling window for review requests"),
        constant("maxPromptsPerRollingYear", 3, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "the system shows its review request at most three times in 365 days"),
        constant("maxPromptsPerAppVersion", 1, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "one request per major version"),
        constant("minCooldownDaysBetweenPrompts", 45, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "whole days between two requests"),
        constant("recentCrashWithinHours", 72, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "no request within this many hours of a crash or save rescue"),
        constant("tutorialSkipWarmupArrivals", 3, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "complete arrivals after skipping the tutorial"),
        constant("minPlayMinutesBeforePrompt", 25, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "minutes played before the first request"),
        constant("onTimeBreakthroughPermille", 900, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "on-time share that counts as a breakthrough"),
        constant("regionMilestoneMinimumTier", 1, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "lowest region milestone tier that counts"),
        constant("stableNoDeadlockSeconds", 600, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "simulated seconds without a deadlock that count"),
        constant("telemetryBatchSize", 20, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "events in one send"),
        constant("maxEventsPerDay", 40, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "events queued in one day"),
        constant("maxBytesPerDay", 3072, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "bytes queued in one day"),
        constant("maxFieldsPerEvent", 6, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "fields in one event"),
        constant("maxValueBytes", 32, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "bytes in one value"),
        constant("maxPlainKeyBytes", 32, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "longest key the log may repeat"),
        constant("fieldSeparatorBytes", 2, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "the = and ; of each field in the size formula"),
        constant("versionMaxParts", 3, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "major.minor.patch"),
        constant("versionPartMaxDigits", 3, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "digits of one version part"),
        constant("ipv4Octets", 4, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "groups of an IPv4 address"),
        constant("ipv4OctetMaximum", 255, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "largest IPv4 group"),
        constant("ipv4OctetMaxDigits", 3, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "digits of an IPv4 group"),
        constant("uuidLength", 36, AppStoreReviewTelemetrySourceLevel.EXACT_MATH, "characters of a hyphenated UUID"),
        constant("coordinateFractionDigits", 4, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "fraction digits that make a number look like a coordinate"),
        constant("longDigitRunMinimum", 9, AppStoreReviewTelemetrySourceLevel.GAME_DEFAULT, "digits in a row that look like an identifier"),
    )

    // Whitelist

    val fieldRules: List<AppStoreReviewTelemetryFieldRule> = listOf(
        field("region_id", AppStoreReviewTelemetryValueRule.Slug),
        field("milestone_tier", AppStoreReviewTelemetryValueRule.IntegerRange(0, 9)),
        field("frame_bucket_ms", AppStoreReviewTelemetryValueRule.OneOf(listOf("8", "16", "33", "50", "100"))),
        field("device_tier", AppStoreReviewTelemetryValueRule.OneOf(listOf("low", "mid", "high"))),
        field("app_version", AppStoreReviewTelemetryValueRule.Version),
        field("language_code", AppStoreReviewTelemetryValueRule.OneOf(listOf("zh-Hant", "ja", "en"))),
    )

    val eventRules: List<AppStoreReviewTelemetryEventRule> = listOf(
        event("session_started", fields = listOf("app_version", "language_code", "device_tier")),
        event("tutorial_finished", fields = listOf("app_version", "device_tier")),
        event("region_milestone_reached", fields = listOf("region_id", "milestone_tier")),
        event("frame_bucket_sample", fields = listOf("frame_bucket_ms", "device_tier")),
        event("review_prompt_shown", fields = listOf("app_version")),
    )

    /** Keys that are refused whatever the event, compared after lower-casing and dropping `_`, `-`, `.` and spaces. */
    val forbiddenKeys: List<String> = listOf(
        "user_id", "apple_id", "email", "ip_address", "idfa", "idfv", "device_name",
        "latitude", "longitude", "save_raw_payload", "serial", "udid", "phone_number",
        "advertising_id",
    )

    /** Parts of a key (split at anything not a letter or digit) that are refused on their own. */
    val forbiddenKeySegments: List<String> = listOf(
        "email", "idfa", "idfv", "udid", "serial", "latitude", "longitude", "lat", "lng", "lon",
        "gps", "ip", "phone",
    )

    // 12 situations

    val scenarios: List<AppStoreReviewTelemetryScenario> = listOf(
        scenario("s01-perfect-first-prompt", "完美正向時刻首次彈評", guideline = "5.6.1", cases = listOf("rv-01-perfect-first-prompt")),
        scenario("s02-rolling-year-fourth", "365 天內第 4 次遭系統配額攔截", guideline = "5.6.1", cases = listOf("rv-02-rolling-year-fourth")),
        scenario("s03-same-version-second", "同一主版本第 2 次遭版本上限攔截", guideline = "5.6.1", cases = listOf("rv-03-same-version-second")),
        scenario("s04-cooldown-44-vs-45", "間隔 44 天遭冷卻攔截、45 天放行", guideline = "5.6.1", cases = listOf("rv-04-cooldown-44-days", "rv-05-cooldown-45-days")),
        scenario("s05-crash-within-72h", "72 小時內剛遇閃退或存檔搶修遭靜音", guideline = "5.6.1", cases = listOf("rv-06-crash-71-hours")),
        scenario("s06-active-deadlock", "線網當下有死結遭靜音", guideline = "5.6.1", cases = listOf("rv-07-active-deadlock")),
        scenario("s07-negative-balance", "剛破產負債遭靜音", guideline = "5.6.1", cases = listOf("rv-08-negative-balance")),
        scenario("s08-tutorial-skip-warmup", "跳過教學未滿 3 趟到達遭靜音", guideline = "5.6.1", cases = listOf("rv-09-tutorial-skip-warmup")),
        scenario("s09-undecided-zero-transmit", "未決定同意時零封包外送", guideline = "5.1.1", cases = listOf("tm-01-undecided-zero-transmit")),
        scenario("s10-opted-in-coarse-metrics", "同意後只送白名單粗粒度指標並受每日封頂", guideline = "5.1.2", cases = listOf("tm-02-opted-in-coarse-metrics", "tm-07-daily-event-cap")),
        scenario("s11-revoke-purges-queue", "撤回同意立即清空待送佇列", guideline = "5.1.1", cases = listOf("tm-03-revoke-purges-queue")),
        scenario("s12-pii-firewall", "夾帶識別符或位置的封包整包攔截並計數", guideline = "5.1.2", cases = listOf("tm-04-idfv-key-rejected", "tm-05-email-value-rejected", "tm-06-location-uuid-ip-rejected")),
    )

    // 16 reference cases

    val promptCases: List<AppStoreReviewPromptReferenceCase> = listOf(
        promptCase(
            "rv-01-perfect-first-prompt", now = 100_000_000, version = 1, history = emptyList(),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 0,
            negative = false, minutes = 40, moment = AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH, momentValue = 912,
            expected = "verdict=prompt reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=40 moment=onTimeBreakthrough:912",
        ),
        promptCase(
            "rv-02-rolling-year-fourth", now = 100_000_000, version = 4,
            history = listOf(record(at = 74_080_000, version = 1), record(at = 82_720_000, version = 2), record(at = 91_360_000, version = 3)),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = 97_408_000, deadlocks = 0,
            negative = false, minutes = 300, moment = AppStoreReviewPositiveMomentKind.REGION_MILESTONE, momentValue = 2,
            expected = "verdict=blocked reason=rollingYearQuota tutorial=completed arrivals=0 crashHours=720 deadlocks=0 negative=false yearPrompts=3 versionPrompts=0 daysSinceLast=100 minutes=300 moment=regionMilestone:2",
        ),
        promptCase(
            "rv-03-same-version-second", now = 100_000_000, version = 2,
            history = listOf(record(at = 89_632_000, version = 2)),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 0,
            negative = false, minutes = 90, moment = AppStoreReviewPositiveMomentKind.STABLE_NO_DEADLOCK, momentValue = 900,
            expected = "verdict=blocked reason=appVersionLimit tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=1 daysSinceLast=120 minutes=90 moment=stableNoDeadlock:900",
        ),
        promptCase(
            "rv-04-cooldown-44-days", now = 100_000_000, version = 2,
            history = listOf(record(at = 96_198_400, version = 1)),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 0,
            negative = false, minutes = 60, moment = AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH, momentValue = 905,
            expected = "verdict=blocked reason=cooldown tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=0 daysSinceLast=44 minutes=60 moment=onTimeBreakthrough:905",
        ),
        promptCase(
            "rv-05-cooldown-45-days", now = 100_000_000, version = 2,
            history = listOf(record(at = 96_112_000, version = 1)),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 0,
            negative = false, minutes = 60, moment = AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH, momentValue = 905,
            expected = "verdict=prompt reason=none tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=false yearPrompts=1 versionPrompts=0 daysSinceLast=45 minutes=60 moment=onTimeBreakthrough:905",
        ),
        promptCase(
            "rv-06-crash-71-hours", now = 100_000_000, version = 1, history = emptyList(),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = 99_744_400, deadlocks = 0,
            negative = false, minutes = 120, moment = AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH, momentValue = 950,
            expected = "verdict=suppressed reason=recentCrash tutorial=completed arrivals=0 crashHours=71 deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=120 moment=onTimeBreakthrough:950",
        ),
        promptCase(
            "rv-07-active-deadlock", now = 100_000_000, version = 1, history = emptyList(),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 2,
            negative = false, minutes = 200, moment = AppStoreReviewPositiveMomentKind.REGION_MILESTONE, momentValue = 3,
            expected = "verdict=suppressed reason=activeDeadlock tutorial=completed arrivals=0 crashHours=none deadlocks=2 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=200 moment=regionMilestone:3",
        ),
        promptCase(
            "rv-08-negative-balance", now = 100_000_000, version = 1, history = emptyList(),
            tutorial = AppStoreReviewTutorialState.COMPLETED, arrivals = 0, crashAt = null, deadlocks = 0,
            negative = true, minutes = 80, moment = AppStoreReviewPositiveMomentKind.REGION_MILESTONE, momentValue = 1,
            expected = "verdict=suppressed reason=negativeBalance tutorial=completed arrivals=0 crashHours=none deadlocks=0 negative=true yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=80 moment=regionMilestone:1",
        ),
        promptCase(
            "rv-09-tutorial-skip-warmup", now = 100_000_000, version = 1, history = emptyList(),
            tutorial = AppStoreReviewTutorialState.SKIPPED, arrivals = 2, crashAt = null, deadlocks = 0,
            negative = false, minutes = 30, moment = AppStoreReviewPositiveMomentKind.STABLE_NO_DEADLOCK, momentValue = 640,
            expected = "verdict=suppressed reason=tutorialSkipWarmup tutorial=skipped arrivals=2 crashHours=none deadlocks=0 negative=false yearPrompts=0 versionPrompts=0 daysSinceLast=none minutes=30 moment=stableNoDeadlock:640",
        ),
    )

    val telemetryCases: List<AppStoreReviewTelemetryReferenceCase> = listOf(
        telemetryCase(
            "tm-01-undecided-zero-transmit",
            script = "send session_started app_version=1.0.0 language_code=zh-Hant device_tier=mid;send region_milestone_reached region_id=taipei milestone_tier=1;send frame_bucket_sample frame_bucket_ms=16 idfv=6F9619FF-8B86-D011-B42D-00C04FC964FF;flush",
            expected = "consent=undecided notice=false queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=3 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=droppedNoConsent",
        ),
        telemetryCase(
            "tm-02-opted-in-coarse-metrics",
            script = "notice;accept;send session_started app_version=1.0.0 language_code=zh-Hant device_tier=mid;send region_milestone_reached region_id=taipei-basin milestone_tier=2;send frame_bucket_sample frame_bucket_ms=16 device_tier=mid;flush",
            expected = "consent=optedIn notice=true queued=0 transmitted=3 transmittedBytes=189 batches=1 droppedNoConsent=0 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=queued",
        ),
        telemetryCase(
            "tm-03-revoke-purges-queue",
            script = "notice;accept;send*3 frame_bucket_sample frame_bucket_ms=33 device_tier=low;revoke;send frame_bucket_sample frame_bucket_ms=16 device_tier=low;flush",
            expected = "consent=revoked notice=false queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=1 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=3 last=droppedNoConsent",
        ),
        telemetryCase(
            "tm-04-idfv-key-rejected",
            script = "notice;accept;send frame_bucket_sample frame_bucket_ms=16 idfv=6F9619FF-8B86-D011-B42D-00C04FC964FF;flush",
            expected = "consent=optedIn notice=true queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=0 rejectedPII=1 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedPII:idfv:forbiddenKey",
        ),
        telemetryCase(
            "tm-05-email-value-rejected",
            script = "notice;accept;send region_milestone_reached region_id=taipei milestone_tier=1;send region_milestone_reached region_id=player@example.com milestone_tier=1;flush",
            expected = "consent=optedIn notice=true queued=0 transmitted=1 transmittedBytes=58 batches=1 droppedNoConsent=0 rejectedPII=1 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedPII:region_id:emailLike",
        ),
        telemetryCase(
            "tm-06-location-uuid-ip-rejected",
            script = "notice;accept;send session_started app_version=1.0.0 latitude=25.047800;send region_milestone_reached region_id=6f9619ff-8b86-d011-b42d-00c04fc964ff;send frame_bucket_sample frame_bucket_ms=16 device_tier=10.0.0.1;send session_started app_version=1.0.0 player_label=north;flush",
            expected = "consent=optedIn notice=true queued=0 transmitted=0 transmittedBytes=0 batches=0 droppedNoConsent=0 rejectedPII=3 rejectedUnlisted=1 rejectedInvalid=0 droppedCap=0 purged=0 last=rejectedUnlisted:player_label",
        ),
        telemetryCase(
            "tm-07-daily-event-cap",
            script = "notice;accept;clock 86400;send*41 frame_bucket_sample frame_bucket_ms=16 device_tier=mid;flush;flush;flush",
            expected = "consent=optedIn notice=true queued=0 transmitted=40 transmittedBytes=2160 batches=2 droppedNoConsent=0 rejectedPII=0 rejectedUnlisted=0 rejectedInvalid=0 droppedCap=1 purged=0 last=droppedDailyEventCap",
        ),
    )

    // Builders

    private fun constant(id: String, value: Long, source: AppStoreReviewTelemetrySourceLevel, note: String) =
        AppStoreReviewTelemetryConstant(id, value, source, note)

    private fun field(key: String, rule: AppStoreReviewTelemetryValueRule) =
        AppStoreReviewTelemetryFieldRule(key, rule)

    private fun event(name: String, fields: List<String>) =
        AppStoreReviewTelemetryEventRule(name, fields)

    private fun scenario(id: String, title: String, guideline: String, cases: List<String>) =
        AppStoreReviewTelemetryScenario(id, title, guideline, cases)

    private fun record(at: Long, version: Long) =
        AppStoreReviewPromptRecord(at, version)

    private fun promptCase(
        id: String,
        now: Long,
        version: Long,
        history: List<AppStoreReviewPromptRecord>,
        tutorial: AppStoreReviewTutorialState,
        arrivals: Long,
        crashAt: Long?,
        deadlocks: Long,
        negative: Boolean,
        minutes: Long,
        moment: AppStoreReviewPositiveMomentKind?,
        momentValue: Long,
        expected: String,
    ): AppStoreReviewPromptReferenceCase {
        val context = AppStoreReviewPromptContext(
            nowSeconds = now,
            appMajorVersion = version,
            history = history,
            tutorial = tutorial,
            arrivalsSinceTutorialSkip = arrivals,
            lastCrashOrRescueAtSeconds = crashAt,
            activeDeadlockCount = deadlocks,
            balanceBelowZero = negative,
            playedMinutes = minutes,
            moment = moment?.let { AppStoreReviewPositiveMoment(it, momentValue) },
        )
        return AppStoreReviewPromptReferenceCase(id, context, expected)
    }

    private fun telemetryCase(id: String, script: String, expected: String) =
        AppStoreReviewTelemetryReferenceCase(id, script, expected)

    // Lookups

    fun constant(id: String): AppStoreReviewTelemetryConstant? = constants.firstOrNull { it.id == id }

    fun fieldRule(key: String): AppStoreReviewTelemetryFieldRule? = fieldRules.firstOrNull { it.key == key }

    fun eventRule(name: String): AppStoreReviewTelemetryEventRule? = eventRules.firstOrNull { it.name == name }

    /** Every reference case id, prompt cases first, in order. */
    val referenceCaseIDs: List<String> get() = promptCases.map { it.id } + telemetryCases.map { it.id }
}
