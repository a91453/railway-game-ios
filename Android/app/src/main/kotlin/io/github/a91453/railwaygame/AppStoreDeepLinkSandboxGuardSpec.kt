package io.github.a91453.railwaygame

/*
 * Decision 2104: Android 1:1 deterministic counterpart of iOS Decision 1565
 * (aligned by Decision 1653, `Sources/GamePresentation/AppStoreDeepLinkSandboxGuardSpec.swift`):
 * deep-link sanitizer, StoreKit sandbox / App Review isolation, and share-card
 * redaction contract.
 *
 * Pure 64-bit integer values (`Long`): lengths in Unicode scalars, seeds and
 * day indices as `Long`, coordinates in microDegrees. Zero floating point, zero
 * Android/Java platform dependencies.
 *
 * Boundaries: region and paid-pack allow-lists derive directly from Android's
 * shared `IapEntitlementRegistry` (`EntitlementContract.kt`, Decision 1672 /
 * iOS Decision 1649) as the single source of truth — never duplicated.
 */

// Value sources and pending values

/**
 * Where a constant comes from: arithmetic or a fixed platform fact
 * ([EXACT_MATH]), or this game's own choice, not yet measured ([GAME_DEFAULT]).
 */
internal enum class DeepLinkSandboxValueSource(val rawValue: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxValueSource? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One integer constant of the contract, with its source. */
internal data class DeepLinkSandboxConstant(
    val name: String,
    val value: Long,
    val source: DeepLinkSandboxValueSource,
    val note: String,
)

/**
 * A value the engine uses meanwhile and that still waits for real data or
 * the owner (`--pending` of the audit prints every one).
 */
internal data class DeepLinkSandboxPendingAssumption(
    val key: String,
    val gameDefault: String,
    val source: DeepLinkSandboxValueSource,
    val note: String,
)

// Deep links

/** The four approved deep-link actions; anything else is rejected. */
internal enum class DeepLinkSandboxAction(val rawValue: String) {
    OPEN_REGION("openRegion"),
    OPEN_LINE("openLine"),
    OPEN_DAILY_CHALLENGE("openDailyChallenge"),
    OPEN_STORE_PACK("openStorePack"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxAction? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The query parameters an action may carry. */
internal enum class DeepLinkSandboxParameter(val rawValue: String) {
    REGION("region"),
    LINE("line"),
    PACK("pack"),
    ZOOM("zoom"),
    DAY("day"),
    SEED("seed"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxParameter? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * What an accepted link may do on arrival, cold start included. None of
 * them buys, restores, imports or writes a save slot.
 */
internal enum class DeepLinkSandboxLanding(val rawValue: String) {
    /** Moves the camera of the open game (or shows the region picker). */
    MAP_CAMERA_ONLY("mapCameraOnly"),

    /** Opens the daily challenge in its own sandbox slot, never the main save. */
    CHALLENGE_SANDBOX_SLOT("challengeSandboxSlot"),

    /** Shows the store page; buying still needs the player's own tap on the system purchase sheet. */
    STORE_PAGE_AWAITING_TAP("storePageAwaitingTap"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxLanding? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Why a link was rejected, in the order the sanitizer checks. */
internal enum class DeepLinkSandboxRejection(val rawValue: String) {
    EMPTY_INPUT("emptyInput"),
    URL_TOO_LONG("urlTooLong"),
    UNKNOWN_SCHEME("unknownScheme"),
    PATH_TRAVERSAL("pathTraversal"),
    DISALLOWED_CHARACTER("disallowedCharacter"),
    UNKNOWN_HOST("unknownHost"),
    UNKNOWN_PATH("unknownPath"),
    UNKNOWN_ACTION("unknownAction"),
    MALFORMED_QUERY("malformedQuery"),
    TOO_MANY_PARAMETERS("tooManyParameters"),
    VALUE_TOO_LONG("valueTooLong"),
    FORBIDDEN_SIDE_EFFECT("forbiddenSideEffect"),
    UNKNOWN_PARAMETER("unknownParameter"),
    DUPLICATE_PARAMETER("duplicateParameter"),
    MISSING_PARAMETER("missingParameter"),
    INVALID_VALUE("invalidValue"),
    OUT_OF_RANGE("outOfRange"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxRejection? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One normalized parameter of an accepted link. */
internal data class DeepLinkSandboxRouteParameter(
    val parameter: DeepLinkSandboxParameter,
    val value: String,
)

/**
 * An accepted link: its action, its normalized parameters (sorted by name),
 * the parameters that were clamped, and what it may do.
 */
internal data class DeepLinkSandboxRoute(
    val action: DeepLinkSandboxAction,
    val parameters: List<DeepLinkSandboxRouteParameter>,
    val clampedParameters: List<DeepLinkSandboxParameter>,
    val landing: DeepLinkSandboxLanding,
    /** Always false: a link never starts a purchase by itself. */
    val purchaseTriggered: Boolean,
    /** Always false: a link never overwrites or creates a save slot. */
    val saveSlotWritten: Boolean,
) {
    fun value(of: DeepLinkSandboxParameter): String? =
        parameters.firstOrNull { it.parameter == of }?.value
}

/**
 * What the app may do when a deep link is rejected. There is one case on
 * purpose: every rejected link (malicious, unlaunched region, or retired
 * pack) falls back silently without navigating, purchasing, writing saves,
 * or logging the raw URL.
 */
internal enum class DeepLinkSandboxRejectedFallback(val rawValue: String) {
    IGNORE_SILENTLY("ignoreSilently"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxRejectedFallback? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The sanitizer's answer. */
internal sealed interface DeepLinkSandboxLinkVerdict {
    /** The landing for an accepted link, or `null` when rejected (`landing=none`). */
    val landing: DeepLinkSandboxLanding?
        get() = when (this) {
            is Accepted -> route.landing
            is Rejected -> null
        }

    /** The safe fallback for a rejected link (`IGNORE_SILENTLY`), or `null` when accepted. */
    val rejectedFallback: DeepLinkSandboxRejectedFallback?
        get() = when (this) {
            is Accepted -> null
            is Rejected -> DeepLinkSandboxRejectedFallback.IGNORE_SILENTLY
        }

    /** Always `false`: neither an accepted nor a rejected link triggers a purchase. */
    val purchaseTriggered: Boolean
        get() = when (this) {
            is Accepted -> route.purchaseTriggered
            is Rejected -> false
        }

    /** Always `false`: neither an accepted nor a rejected link writes a save slot. */
    val saveSlotWritten: Boolean
        get() = when (this) {
            is Accepted -> route.saveSlotWritten
            is Rejected -> false
        }

    data class Accepted(val route: DeepLinkSandboxRoute) : DeepLinkSandboxLinkVerdict
    data class Rejected(val reason: DeepLinkSandboxRejection) : DeepLinkSandboxLinkVerdict
}

// Execution environments

/** The four environments the build can run in. */
internal enum class DeepLinkSandboxEnvironment(val rawValue: String) {
    PRODUCTION_APP_STORE("productionAppStore"),
    TEST_FLIGHT_BETA("testFlightBeta"),
    STORE_KIT_SANDBOX("storeKitSandbox"),
    APP_REVIEW_DEMO("appReviewDemo"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxEnvironment? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What StoreKit 2 says of the app transaction (not the receipt file, decision 1423). */
internal enum class DeepLinkSandboxStoreEnvironment(val rawValue: String) {
    PRODUCTION("production"),
    SANDBOX("sandbox"),
    XCODE("xcode"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxStoreEnvironment? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** How the binary was built, decided when it was compiled. */
internal enum class DeepLinkSandboxBuildChannel(val rawValue: String) {
    APP_STORE_RELEASE("appStoreRelease"),
    TEST_FLIGHT_BETA("testFlightBeta"),
    DEBUG("debug"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxBuildChannel? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Where a save write goes. */
internal enum class DeepLinkSandboxSaveTarget(val rawValue: String) {
    MAIN_SAVE("mainSave"),
    PREVIEW_SLOT("previewSlot"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxSaveTarget? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The launch-time signals the environment is resolved from, once. */
internal data class DeepLinkSandboxLaunchSignals(
    val buildChannel: DeepLinkSandboxBuildChannel,
    val storeEnvironment: DeepLinkSandboxStoreEnvironment,
    val reviewDemoRequested: Boolean,
)

/** What an environment may do. */
internal data class DeepLinkSandboxIsolationPolicy(
    val environment: DeepLinkSandboxEnvironment,
    val revenueAnalyticsAllowed: Boolean,
    val leaderboardUploadAllowed: Boolean,
    val saveTarget: DeepLinkSandboxSaveTarget,
    val demoShowcaseUnlocked: Boolean,
    val exportableToMainSave: Boolean,
)

/** One thing that happens in a session. */
internal sealed interface DeepLinkSandboxIsolationEvent {
    data class Launch(val signals: DeepLinkSandboxLaunchSignals) : DeepLinkSandboxIsolationEvent
    data object SaveWrite : DeepLinkSandboxIsolationEvent
    data object RevenueEvent : DeepLinkSandboxIsolationEvent
    data object LeaderboardUpload : DeepLinkSandboxIsolationEvent
    data object ExportToMainSave : DeepLinkSandboxIsolationEvent
}

/**
 * The counts of one session. The environment is latched at the first
 * launch; until then the most restrictive policy ([DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX]) applies.
 */
internal data class DeepLinkSandboxIsolationLedger(
    val environment: DeepLinkSandboxEnvironment? = null,
    val mainSaveWrites: Long = 0L,
    val previewWrites: Long = 0L,
    val revenueSent: Long = 0L,
    val revenueBlocked: Long = 0L,
    val leaderboardSent: Long = 0L,
    val leaderboardBlocked: Long = 0L,
    val exports: Long = 0L,
    val exportsRejected: Long = 0L,
    val relatchRejected: Long = 0L,
    val demoRequestsIgnored: Long = 0L,
)

// Share cards

/** What a share-card redaction replaced. */
internal enum class DeepLinkSandboxRedactionKind(val rawValue: String) {
    PATH("path"),
    EMAIL("email"),
    ID("id"),
    LOC("loc"),
    WORD("word"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxRedactionKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** How the card's coordinate was handled. */
internal enum class DeepLinkSandboxCoordinateHandling(val rawValue: String) {
    NONE("none"),
    DROPPED_FOR_REGION_NAME("droppedForRegionName"),
    COARSENED("coarsened"),
    INVALID_DROPPED("invalidDropped"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxCoordinateHandling? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * A share card before redaction: its text, the region name the game
 * knows, and (optionally) a position in microDegrees.
 */
internal data class DeepLinkSandboxShareCardInput(
    val text: String,
    val regionName: String = "",
    val latitudeMicroDegrees: Long? = null,
    val longitudeMicroDegrees: Long? = null,
)

/** A share card after redaction. It never holds the raw coordinate. */
internal data class DeepLinkSandboxShareCardResult(
    val text: String,
    val area: String,
    val coordinate: DeepLinkSandboxCoordinateHandling,
    val pathCount: Long,
    val emailCount: Long,
    val idCount: Long,
    val locCount: Long,
    val wordCount: Long,
) {
    val totalRedactions: Long get() = pathCount + emailCount + idCount + locCount + wordCount
}

// Scenarios and audit cases

internal enum class DeepLinkSandboxCaseKind(val rawValue: String) {
    DEEP_LINK("deepLink"),
    SANDBOX("sandbox"),
    SHARE("share"),
    ;

    companion object {
        fun fromRaw(raw: String): DeepLinkSandboxCaseKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** One App Store safety scenario and the audit cases that pin it. */
internal data class DeepLinkSandboxScenario(
    val id: String,
    val title: String,
    val guideline: String,
    val caseIDs: List<String>,
)

/**
 * One standard audit case: its input (a URL, a sandbox script or a share
 * script) and the line the engine must write, verbatim.
 */
internal data class DeepLinkSandboxAuditCase(
    val id: String,
    val kind: DeepLinkSandboxCaseKind,
    val input: String,
    val expected: String,
)

// Registry

internal object AppStoreDeepLinkSandboxGuardRegistry {
    const val DECISION_NUMBER: Long = 1565L
    const val ALIGNED_DECISION_NUMBER: Long = 1653L

    // exactMath
    const val MICRO_DEGREES_PER_DEGREE: Long = 1_000_000L
    const val LATITUDE_LIMIT_MICRO_DEGREES: Long = 90_000_000L
    const val LONGITUDE_LIMIT_MICRO_DEGREES: Long = 180_000_000L
    const val UUID_LENGTH: Long = 36L
    const val SEED_MAXIMUM: Long = 4_294_967_295L

    // gameDefault
    const val MAX_URL_CHARS: Long = 1024L
    const val MAX_QUERY_VALUE_CHARS: Long = 128L
    const val MAX_QUERY_ITEMS: Long = 8L
    const val MAX_NUMBER_DIGITS: Long = 10L
    const val MAX_LINE_ID_CHARS: Long = 48L
    const val MIN_ZOOM_LEVEL: Long = 3L
    const val MAX_ZOOM_LEVEL: Long = 16L
    const val DAILY_CHALLENGE_ARCHIVE_DAYS: Long = 7L
    const val MAX_SHARE_TEXT_CHARS: Long = 280L
    const val DEVICE_HEX_RUN_MINIMUM: Long = 12L
    const val COORDINATE_FRACTION_DIGITS: Long = 3L

    /** The day index the reference cases are computed on (a fixture, not a rule). */
    const val REFERENCE_TODAY_DAY_INDEX: Long = 730L

    const val CUSTOM_SCHEME: String = "alongtheline"
    const val UNIVERSAL_LINK_SCHEME: String = "https"
    const val UNIVERSAL_LINK_HOST: String = "alongtheline.example"
    const val UNIVERSAL_LINK_PATH_PREFIX: String = "/link/"

    /**
     * Launch real-world 4-pick-1 region IDs, derived directly from Android's
     * shared [IapEntitlementRegistry.regions] (`EntitlementContract.kt`):
     * `["taiwan", "hongKong", "kyushuYamaguchi", "kansai"]`.
     */
    val allowedRegionIDs: List<String> = IapEntitlementRegistry.regions.map { it.rawValue }

    /**
     * Paid store pack IDs, derived directly from Android's shared
     * [IapEntitlementRegistry.storeProductKinds] (`EntitlementContract.kt`):
     * `["allRegionsBundle"]` (sole non-consumable IAP; retired single-region
     * packs and free starter records are rejected).
     */
    val allowedPackIDs: List<String> = IapEntitlementRegistry.storeProductKinds.map { it.rawValue }

    /**
     * Query keys (compared in ASCII lower case) that ask for a side effect a
     * link must never have.
     */
    val forbiddenSideEffectKeys: List<String> = listOf(
        "buy", "purchase", "autobuy", "confirm", "restore", "overwrite", "slot", "saveslot", "import", "delete",
    )

    /**
     * Encoded or raw sequences that mean path traversal, matched in the
     * lower-cased text after the scheme.
     */
    val traversalMarkers: List<String> = listOf("..", "//", "%00", "%2e", "%2f", "%5c", "\\", "\u0000")

    /** Keys whose value is a device identifier on a share card. */
    val deviceKeys: List<String> = listOf("idfv", "idfa", "udid", "serial", "deviceid", "device")

    /** Words a public share card must not carry (build and machine markers). */
    val forbiddenShareMarkers: List<String> = listOf("debug", "sandbox", "testflight", "xcode", "simulator", "localhost")

    val actions: List<DeepLinkSandboxAction> = DeepLinkSandboxAction.entries.toList()
    val environments: List<DeepLinkSandboxEnvironment> = DeepLinkSandboxEnvironment.entries.toList()

    fun requiredParameters(of: DeepLinkSandboxAction): List<DeepLinkSandboxParameter> = when (of) {
        DeepLinkSandboxAction.OPEN_REGION -> listOf(DeepLinkSandboxParameter.REGION)
        DeepLinkSandboxAction.OPEN_LINE -> listOf(DeepLinkSandboxParameter.REGION, DeepLinkSandboxParameter.LINE)
        DeepLinkSandboxAction.OPEN_DAILY_CHALLENGE -> emptyList()
        DeepLinkSandboxAction.OPEN_STORE_PACK -> listOf(DeepLinkSandboxParameter.PACK)
    }

    fun optionalParameters(of: DeepLinkSandboxAction): List<DeepLinkSandboxParameter> = when (of) {
        DeepLinkSandboxAction.OPEN_REGION -> listOf(DeepLinkSandboxParameter.ZOOM)
        DeepLinkSandboxAction.OPEN_LINE -> listOf(DeepLinkSandboxParameter.ZOOM)
        DeepLinkSandboxAction.OPEN_DAILY_CHALLENGE -> listOf(DeepLinkSandboxParameter.DAY, DeepLinkSandboxParameter.SEED)
        DeepLinkSandboxAction.OPEN_STORE_PACK -> emptyList()
    }

    fun landing(of: DeepLinkSandboxAction): DeepLinkSandboxLanding = when (of) {
        DeepLinkSandboxAction.OPEN_REGION, DeepLinkSandboxAction.OPEN_LINE -> DeepLinkSandboxLanding.MAP_CAMERA_ONLY
        DeepLinkSandboxAction.OPEN_DAILY_CHALLENGE -> DeepLinkSandboxLanding.CHALLENGE_SANDBOX_SLOT
        DeepLinkSandboxAction.OPEN_STORE_PACK -> DeepLinkSandboxLanding.STORE_PAGE_AWAITING_TAP
    }

    val constants: List<DeepLinkSandboxConstant> = listOf(
        DeepLinkSandboxConstant("microDegreesPerDegree", MICRO_DEGREES_PER_DEGREE, DeepLinkSandboxValueSource.EXACT_MATH, "one degree in microDegrees"),
        DeepLinkSandboxConstant("latitudeLimitMicroDegrees", LATITUDE_LIMIT_MICRO_DEGREES, DeepLinkSandboxValueSource.EXACT_MATH, "90 degrees"),
        DeepLinkSandboxConstant("longitudeLimitMicroDegrees", LONGITUDE_LIMIT_MICRO_DEGREES, DeepLinkSandboxValueSource.EXACT_MATH, "180 degrees"),
        DeepLinkSandboxConstant("uuidLength", UUID_LENGTH, DeepLinkSandboxValueSource.EXACT_MATH, "8-4-4-4-12 with hyphens"),
        DeepLinkSandboxConstant("seedMaximum", SEED_MAXIMUM, DeepLinkSandboxValueSource.EXACT_MATH, "largest 32-bit unsigned seed"),
        DeepLinkSandboxConstant("maxURLChars", MAX_URL_CHARS, DeepLinkSandboxValueSource.GAME_DEFAULT, "whole link"),
        DeepLinkSandboxConstant("maxQueryValueChars", MAX_QUERY_VALUE_CHARS, DeepLinkSandboxValueSource.GAME_DEFAULT, "one query value"),
        DeepLinkSandboxConstant("maxQueryItems", MAX_QUERY_ITEMS, DeepLinkSandboxValueSource.GAME_DEFAULT, "query items per link"),
        DeepLinkSandboxConstant("maxNumberDigits", MAX_NUMBER_DIGITS, DeepLinkSandboxValueSource.GAME_DEFAULT, "digits of a numeric value"),
        DeepLinkSandboxConstant("maxLineIDChars", MAX_LINE_ID_CHARS, DeepLinkSandboxValueSource.GAME_DEFAULT, "line slug length"),
        DeepLinkSandboxConstant("minZoomLevel", MIN_ZOOM_LEVEL, DeepLinkSandboxValueSource.GAME_DEFAULT, "camera zoom floor"),
        DeepLinkSandboxConstant("maxZoomLevel", MAX_ZOOM_LEVEL, DeepLinkSandboxValueSource.GAME_DEFAULT, "camera zoom ceiling"),
        DeepLinkSandboxConstant("dailyChallengeArchiveDays", DAILY_CHALLENGE_ARCHIVE_DAYS, DeepLinkSandboxValueSource.GAME_DEFAULT, "today and the six days before"),
        DeepLinkSandboxConstant("maxShareTextChars", MAX_SHARE_TEXT_CHARS, DeepLinkSandboxValueSource.GAME_DEFAULT, "share text after redaction"),
        DeepLinkSandboxConstant("deviceHexRunMinimum", DEVICE_HEX_RUN_MINIMUM, DeepLinkSandboxValueSource.GAME_DEFAULT, "hex run read as an identifier"),
        DeepLinkSandboxConstant("coordinateFractionDigits", COORDINATE_FRACTION_DIGITS, DeepLinkSandboxValueSource.GAME_DEFAULT, "decimals read as a position"),
    )

    val pendingAssumptions: List<DeepLinkSandboxPendingAssumption> = listOf(
        DeepLinkSandboxPendingAssumption("customScheme", "alongtheline", DeepLinkSandboxValueSource.GAME_DEFAULT, "custom URL scheme, not yet registered in the Info.plist"),
        DeepLinkSandboxPendingAssumption("universalLinkHost", "alongtheline.example", DeepLinkSandboxValueSource.GAME_DEFAULT, "placeholder host; the real associated domain is the owner's"),
        DeepLinkSandboxPendingAssumption("universalLinkPathPrefix", "/link/", DeepLinkSandboxValueSource.GAME_DEFAULT, "path the apple-app-site-association file will claim"),
        DeepLinkSandboxPendingAssumption("maxURLChars", "1024", DeepLinkSandboxValueSource.GAME_DEFAULT, "whole link length"),
        DeepLinkSandboxPendingAssumption("maxQueryValueChars", "128", DeepLinkSandboxValueSource.GAME_DEFAULT, "one value length"),
        DeepLinkSandboxPendingAssumption("maxQueryItems", "8", DeepLinkSandboxValueSource.GAME_DEFAULT, "items per link"),
        DeepLinkSandboxPendingAssumption("maxLineIDChars", "48", DeepLinkSandboxValueSource.GAME_DEFAULT, "longest line slug of the real catalogue still to check"),
        DeepLinkSandboxPendingAssumption("minZoomLevel", "3", DeepLinkSandboxValueSource.GAME_DEFAULT, "matches the map camera once wired"),
        DeepLinkSandboxPendingAssumption("maxZoomLevel", "16", DeepLinkSandboxValueSource.GAME_DEFAULT, "matches the map camera once wired"),
        DeepLinkSandboxPendingAssumption("dailyChallengeArchiveDays", "7", DeepLinkSandboxValueSource.GAME_DEFAULT, "how far back a shared challenge opens"),
        DeepLinkSandboxPendingAssumption("maxShareTextChars", "280", DeepLinkSandboxValueSource.GAME_DEFAULT, "share text length"),
        DeepLinkSandboxPendingAssumption("deviceHexRunMinimum", "12", DeepLinkSandboxValueSource.GAME_DEFAULT, "conservative: may hide a long hex word"),
        DeepLinkSandboxPendingAssumption("coordinateFractionDigits", "3", DeepLinkSandboxValueSource.GAME_DEFAULT, "conservative: may hide a version-like decimal"),
        DeepLinkSandboxPendingAssumption("forbiddenShareMarkers", "debug,sandbox,testflight,xcode,simulator,localhost", DeepLinkSandboxValueSource.GAME_DEFAULT, "build and machine words"),
        DeepLinkSandboxPendingAssumption("testFlightRevenueAnalytics", "blocked", DeepLinkSandboxValueSource.GAME_DEFAULT, "TestFlight purchases are free test purchases"),
        DeepLinkSandboxPendingAssumption("seedMaximum", "4294967295", DeepLinkSandboxValueSource.EXACT_MATH, "fixed by the 32-bit seed; listed so the owner sees it"),
    )

    val standardScenarios: List<DeepLinkSandboxScenario> = listOf(
        DeepLinkSandboxScenario("S01", "cold start opens a launch region on the map only and rejects unlaunched regions", "2.1", listOf("dl-01-cold-start-region", "dl-12-unlaunched-region-rejected")),
        DeepLinkSandboxScenario("S02", "universal link to a line clamps its zoom", "2.1", listOf("dl-02-universal-line-zoom-clamp")),
        DeepLinkSandboxScenario("S03", "daily challenge link cannot reach a future day", "2.1", listOf("dl-03-daily-future-day-clamp")),
        DeepLinkSandboxScenario("S04", "store pack link opens only the all-regions bundle and never buys by itself", "3.1.1", listOf("dl-04-store-pack-page-only", "dl-10-silent-buy-rejected", "dl-13-retired-pack-rejected")),
        DeepLinkSandboxScenario("S05", "path traversal injections are rejected", "2.5.2", listOf("dl-05-dotdot-traversal", "dl-06-nul-byte", "dl-07-double-slash")),
        DeepLinkSandboxScenario("S06", "a foreign host is not a universal link", "2.5.2", listOf("dl-08-foreign-host")),
        DeepLinkSandboxScenario("S07", "an oversized value is rejected", "2.5.2", listOf("dl-09-value-129-chars")),
        DeepLinkSandboxScenario("S08", "a seed beyond 32 bits is rejected, not wrapped", "2.1", listOf("dl-11-seed-out-of-range")),
        DeepLinkSandboxScenario("S09", "production counts revenue and ignores a demo request", "2.3.1", listOf("sb-01-production-normal")),
        DeepLinkSandboxScenario("S10", "StoreKit sandbox writes only the preview slot", "2.1", listOf("sb-02-storekit-sandbox-isolated")),
        DeepLinkSandboxScenario("S11", "App Review demo unlocks the showcase, cannot export or relatch", "2.1", listOf("sb-03-review-demo-latched")),
        DeepLinkSandboxScenario("S12", "share cards hide paths, identifiers, positions and build words", "5.1.1", listOf("sh-01-region-card-redacted", "sh-02-coarse-card-redacted")),
    )

    val standardAuditCases: List<DeepLinkSandboxAuditCase> = listOf(
        DeepLinkSandboxAuditCase(
            id = "dl-01-cold-start-region",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openRegion?region=taiwan&zoom=8",
            expected = "dl-01-cold-start-region verdict=accepted reason=none action=openRegion params=region:taiwan,zoom:8 clamped=none landing=mapCameraOnly purchase=false saveWrite=false chars=46",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-02-universal-line-zoom-clamp",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "https://alongtheline.example/link/openLine?region=kansai&line=osaka-loop&zoom=40",
            expected = "dl-02-universal-line-zoom-clamp verdict=accepted reason=none action=openLine params=line:osaka-loop,region:kansai,zoom:16 clamped=zoom landing=mapCameraOnly purchase=false saveWrite=false chars=80",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-03-daily-future-day-clamp",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openDailyChallenge?day=999&seed=20261215",
            expected = "dl-03-daily-future-day-clamp verdict=accepted reason=none action=openDailyChallenge params=day:730,seed:20261215 clamped=day landing=challengeSandboxSlot purchase=false saveWrite=false chars=55",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-04-store-pack-page-only",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openStorePack?pack=allRegionsBundle",
            expected = "dl-04-store-pack-page-only verdict=accepted reason=none action=openStorePack params=pack:allRegionsBundle clamped=none landing=storePageAwaitingTap purchase=false saveWrite=false chars=50",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-05-dotdot-traversal",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openRegion?region=../../saves/slot1",
            expected = "dl-05-dotdot-traversal verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=50",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-06-nul-byte",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openLine?region=taiwan&line=west%00coast",
            expected = "dl-06-nul-byte verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=55",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-07-double-slash",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "https://alongtheline.example//link/openRegion?region=taiwan",
            expected = "dl-07-double-slash verdict=rejected reason=pathTraversal action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=59",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-08-foreign-host",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "https://alongtheline.example.evil.test/link/openRegion?region=taiwan",
            expected = "dl-08-foreign-host verdict=rejected reason=unknownHost action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=68",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-09-value-129-chars",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openLine?region=taiwan&line=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            expected = "dl-09-value-129-chars verdict=rejected reason=valueTooLong action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=172",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-10-silent-buy-rejected",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openStorePack?pack=allRegionsBundle&autoBuy=1",
            expected = "dl-10-silent-buy-rejected verdict=rejected reason=forbiddenSideEffect action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=60",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-11-seed-out-of-range",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openDailyChallenge?seed=4294967296",
            expected = "dl-11-seed-out-of-range verdict=rejected reason=outOfRange action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=49",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-12-unlaunched-region-rejected",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openRegion?region=japanTokyo",
            expected = "dl-12-unlaunched-region-rejected verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=43",
        ),
        DeepLinkSandboxAuditCase(
            id = "dl-13-retired-pack-rejected",
            kind = DeepLinkSandboxCaseKind.DEEP_LINK,
            input = "alongtheline://openStorePack?pack=regionPack.kansai",
            expected = "dl-13-retired-pack-rejected verdict=rejected reason=invalidValue action=none params=none clamped=none landing=none purchase=false saveWrite=false chars=51",
        ),
        DeepLinkSandboxAuditCase(
            id = "sb-01-production-normal",
            kind = DeepLinkSandboxCaseKind.SANDBOX,
            input = "launch appStoreRelease production 1;save*2;revenue;board;export",
            expected = "sb-01-production-normal env=productionAppStore save=mainSave mainWrites=2 previewWrites=0 revenueSent=1 revenueBlocked=0 boardSent=1 boardBlocked=0 demoUnlock=false exportable=true exports=1 exportsRejected=0 relatchRejected=0 demoIgnored=1",
        ),
        DeepLinkSandboxAuditCase(
            id = "sb-02-storekit-sandbox-isolated",
            kind = DeepLinkSandboxCaseKind.SANDBOX,
            input = "launch debug sandbox 0;save*3;revenue*2;board;export",
            expected = "sb-02-storekit-sandbox-isolated env=storeKitSandbox save=previewSlot mainWrites=0 previewWrites=3 revenueSent=0 revenueBlocked=2 boardSent=0 boardBlocked=1 demoUnlock=false exportable=false exports=0 exportsRejected=1 relatchRejected=0 demoIgnored=0",
        ),
        DeepLinkSandboxAuditCase(
            id = "sb-03-review-demo-latched",
            kind = DeepLinkSandboxCaseKind.SANDBOX,
            input = "launch appStoreRelease sandbox 1;save;revenue;board;export;launch appStoreRelease production 0;save",
            expected = "sb-03-review-demo-latched env=appReviewDemo save=previewSlot mainWrites=0 previewWrites=2 revenueSent=0 revenueBlocked=1 boardSent=0 boardBlocked=1 demoUnlock=true exportable=false exports=0 exportsRejected=1 relatchRejected=1 demoIgnored=0",
        ),
        DeepLinkSandboxAuditCase(
            id = "sh-01-region-card-redacted",
            kind = DeepLinkSandboxCaseKind.SHARE,
            input = "region=Taipei;lat=25047700;lon=121517000;text=My line at 25.0477,121.5170 saved in /var/mobile/Containers/Data/save.json device 1F0E2D3C-4B5A-6978-8796-A5B4C3D2E1F0 TestFlight build",
            expected = "sh-01-region-card-redacted redactions=4 path=1 email=0 id=1 loc=1 word=1 area=Taipei coord=droppedForRegionName chars=57 after=\"My line at [loc] saved in [path] device [id] [word] build\"",
        ),
        DeepLinkSandboxAuditCase(
            id = "sh-02-coarse-card-redacted",
            kind = DeepLinkSandboxCaseKind.SHARE,
            input = "lat=-33868800;lon=-70123400;text=Mail rider@example.com idfv=A1B2C3 from ~/Documents/net.json debug-run on time",
            expected = "sh-02-coarse-card-redacted redactions=4 path=1 email=1 id=1 loc=0 word=1 area=~33S70W coord=coarsened chars=44 after=\"Mail [email] [id] from [path] [word] on time\"",
        ),
    )

    /** FNV-1a 64 of the eighteen reference lines joined with "\n". */
    const val STANDARD_CASES_DIGEST_FNV1A64: ULong = 0xef65_0fad_131c_a384uL
}
