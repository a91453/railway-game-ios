package io.github.a91453.railwaygame

// Decision 2128: the Android copy of iOS decision 1520,
// `Sources/GamePresentation/AppStoreThermalFrameGuardSpec.swift`. What a local
// diagnostics export may carry (a fixed list of numbers and words, nothing that
// could identify a player or their device), how a window of frame times is
// graded for 60 Hz and 120 Hz screens, and the quality-protection ladder that
// heat, memory and hitches push the 3D map down, with a 45 s cooldown before
// each step back up.
//
// Values and tables only, all whole numbers: microseconds (`us`), seconds, MiB,
// frames a second and thousandths (permille). Swift's 64-bit `Int` is a `Long`
// wherever a quantity is measured or multiplied. Names, order and texts are
// iOS's; each enum keeps the iOS case name in `rawValue`.
// AppStoreThermalFrameGuardEngineTest reads the Swift file and fails when the
// two differ. Nothing in the app calls this yet: RuntimeMemoryThermalGuard and
// Map3DFramePacer still decide what the running map does.

/** Where a number comes from. */
enum class ThermalFrameValueSource(val rawValue: String) {
    /** Arithmetic: a unit conversion or a rounding of another value. */
    EXACT_MATH("exactMath"),

    /** A published platform fact (a display refresh rate, Apple's hang). */
    PUBLIC_STANDARD("publicStandard"),

    /** The game's own choice, not yet measured on a device. */
    GAME_DEFAULT("gameDefault"),
}

/** A device's memory class, by its installed RAM. */
enum class ThermalFrameDeviceClass(val rawValue: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
    ;

    companion object {
        fun fromRaw(raw: String): ThermalFrameDeviceClass? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The four heat steps, by iOS's names, coolest first: comparing two compares their [level]. */
enum class ThermalFrameHeat(val rawValue: String, val level: Int) {
    NOMINAL("nominal", 0),
    FAIR("fair", 1),
    SERIOUS("serious", 2),
    CRITICAL("critical", 3),
    ;

    companion object {
        fun fromRaw(raw: String): ThermalFrameHeat? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The screen refresh a window of frames is graded against; [rawValue] is in Hz. */
enum class ThermalFrameRefreshTarget(val rawValue: Int) {
    HZ60(60),
    HZ120(120),
    ;

    companion object {
        fun fromRaw(raw: Long): ThermalFrameRefreshTarget? = entries.firstOrNull { it.rawValue.toLong() == raw }
    }
}

/** How smooth a window of frames was. */
enum class ThermalFrameSmoothness(val rawValue: String) {
    SMOOTH("smooth"),
    MINOR_JANK("minorJank"),
    HITCH_DETECTED("hitchDetected"),
    HANG_ALERT("hangAlert"),
}

/** The quality-protection ladder, from full quality to the emergency mode: comparing two compares their [level]. */
enum class QualityProtectionTier(val rawValue: String, val level: Int) {
    TIER0_FULL("tier0Full", 0),
    TIER1_CAP_60HZ_TRIM_PARTICLES("tier1Cap60HzTrimParticles", 1),
    TIER2_REDUCE_LOD_AND_SHADOWS("tier2ReduceLodAndShadows", 2),
    TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE("tier3EmergencyLowMemoryBoxMode", 3),
    ;

    companion object {
        fun fromLevel(level: Int): QualityProtectionTier? = entries.firstOrNull { it.level == level }

        fun fromRaw(raw: String): QualityProtectionTier? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Why a diagnostics entry was refused. */
enum class ThermalFramePrivacyReason(val rawValue: String) {
    EMAIL("email"),
    IP_ADDRESS("ipAddress"),
    DEVICE_IDENTIFIER("deviceIdentifier"),
    ABSOLUTE_PATH("absolutePath"),
    PRECISE_COORDINATE("preciseCoordinate"),
    UNLISTED_KEY("unlistedKey"),
    INVALID_VALUE("invalidValue"),
    DUPLICATE_KEY("duplicateKey"),
}

/** One named threshold, with its unit and where it comes from. */
data class ThermalFrameThreshold(
    val id: String,
    val value: Long,
    val unit: String,
    val source: ThermalFrameValueSource,
)

/** The memory footprint at which a device class is at its red line. */
data class ThermalFrameMemoryRedLine(
    val device: ThermalFrameDeviceClass,
    val redLineMiB: Long,
    val source: ThermalFrameValueSource,
)

/** The lowest protection tier a heat state asks for. */
data class ThermalFrameHeatRule(
    val heat: ThermalFrameHeat,
    val requiredTier: QualityProtectionTier,
    val source: ThermalFrameValueSource,
)

/**
 * What a tier asks of the map. The budgets that own LOD, particles, weather and
 * pedestrians read these as requests; this table does not set their own numbers.
 */
data class ThermalFrameTierSpec(
    val tier: QualityProtectionTier,
    val level: Int,
    /** The highest frame rate the map aims for. */
    val frameCapFps: Int,
    /** The share of particles kept, in thousandths. */
    val particleKeepPermille: Int,
    /** How many LOD steps coarser than the device's own. */
    val lodStepDown: Int,
    val shadows: Boolean,
    /** Buildings drawn as plain boxes. */
    val boxModeBuildings: Boolean,
)

/**
 * One key a local diagnostics export may carry. A field with [allowedWords]
 * takes exactly one of them; one without takes a whole number from [minimum] to
 * [maximum].
 */
data class ThermalFrameDiagnosticField(
    val key: String,
    val allowedWords: List<String>,
    val minimum: Long,
    val maximum: Long,
) {
    val isInteger: Boolean get() = allowedWords.isEmpty()
}

/** One key and value of a diagnostics export, as text. */
data class ThermalFrameDiagnosticEntry(val key: String, val value: String)

/** One reading the protection ladder takes. */
data class ThermalFrameGuardTick(
    /** Seconds since the ladder started, never going back. */
    val sec: Long,
    val heat: ThermalFrameHeat,
    val memoryMiB: Long,
    /** Frames of at least [AppStoreThermalFrameGuardRegistry.HITCH_FRAME_US] in the current window. */
    val hitches: Int,
)

/** The input of one standard case. */
sealed interface ThermalFrameCaseInput {
    data class Frame(val refresh: ThermalFrameRefreshTarget, val samplesUs: List<Long>) : ThermalFrameCaseInput

    data class GuardRun(val device: ThermalFrameDeviceClass, val ticks: List<ThermalFrameGuardTick>) : ThermalFrameCaseInput

    data class Privacy(val entries: List<ThermalFrameDiagnosticEntry>) : ThermalFrameCaseInput
}

/** One standard case and the exact line the engine prints for it. */
data class ThermalFrameStandardCase(val id: String, val input: ThermalFrameCaseInput, val expectedLine: String)

/** One device or privacy-review scenario, and the standard cases that answer it. */
data class ThermalFrameScenario(val id: String, val title: String, val caseIDs: List<String>)

/** Every table of iOS decision 1520. */
object AppStoreThermalFrameGuardRegistry {
    /** The iOS decision these tables come from. */
    const val DECISION = 1520
    const val SPEC_ID = "APPSTORE-ZERO-PII-THERMAL-FRAME-GUARD-SPEC"

    // region Units and frame budgets

    const val MICROSECONDS_PER_SECOND = 1_000_000L
    const val PERMILLE_WHOLE = 1_000L

    /** 1_000_000 / 60 rounded half up. */
    const val BUDGET_60HZ_US = 16_667L

    /** 1_000_000 / 120 rounded half up. */
    const val BUDGET_120HZ_US = 8_333L

    // endregion
    // region Frame grading

    const val SMOOTH_P95_PERMILLE = 1_050L
    const val SMOOTH_MAX_US = 50_000L
    const val MINOR_JANK_P95_PERMILLE = 1_350L
    const val HITCH_FRAME_US = 100_000L
    const val HANG_FRAME_US = 250_000L
    const val WINDOW_CAPACITY = 240
    const val MAX_SAMPLE_US = 10_000_000L

    // endregion
    // region Protection ladder

    const val MEMORY_TIER1_PERMILLE = 800L
    const val MEMORY_TIER2_PERMILLE = 900L
    const val MEMORY_TIER3_PERMILLE = 1_000L
    const val HITCH_TIER1_COUNT = 1
    const val HITCH_TIER2_COUNT = 3
    const val ESCALATION_DELAY_SEC = 0L
    const val RECOVERY_COOLDOWN_SEC = 45L

    val thresholds: List<ThermalFrameThreshold> = listOf(
        ThermalFrameThreshold("microsecondsPerSecond", MICROSECONDS_PER_SECOND, "us", ThermalFrameValueSource.EXACT_MATH),
        ThermalFrameThreshold("permilleWhole", PERMILLE_WHOLE, "permille", ThermalFrameValueSource.EXACT_MATH),
        ThermalFrameThreshold("budget60HzUs", BUDGET_60HZ_US, "us", ThermalFrameValueSource.PUBLIC_STANDARD),
        ThermalFrameThreshold("budget120HzUs", BUDGET_120HZ_US, "us", ThermalFrameValueSource.PUBLIC_STANDARD),
        ThermalFrameThreshold("smoothP95Permille", SMOOTH_P95_PERMILLE, "permille", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("smoothMaxUs", SMOOTH_MAX_US, "us", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("minorJankP95Permille", MINOR_JANK_P95_PERMILLE, "permille", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("hitchFrameUs", HITCH_FRAME_US, "us", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("hangFrameUs", HANG_FRAME_US, "us", ThermalFrameValueSource.PUBLIC_STANDARD),
        ThermalFrameThreshold("windowCapacity", WINDOW_CAPACITY.toLong(), "frames", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("maxSampleUs", MAX_SAMPLE_US, "us", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("memoryTier1Permille", MEMORY_TIER1_PERMILLE, "permille", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("memoryTier2Permille", MEMORY_TIER2_PERMILLE, "permille", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("memoryTier3Permille", MEMORY_TIER3_PERMILLE, "permille", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("hitchTier1Count", HITCH_TIER1_COUNT.toLong(), "frames", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("hitchTier2Count", HITCH_TIER2_COUNT.toLong(), "frames", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("escalationDelaySec", ESCALATION_DELAY_SEC, "s", ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameThreshold("recoveryCooldownSec", RECOVERY_COOLDOWN_SEC, "s", ThermalFrameValueSource.GAME_DEFAULT),
    )

    val memoryRedLines: List<ThermalFrameMemoryRedLine> = listOf(
        ThermalFrameMemoryRedLine(ThermalFrameDeviceClass.GB4, 1_400L, ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameMemoryRedLine(ThermalFrameDeviceClass.GB6, 2_200L, ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameMemoryRedLine(ThermalFrameDeviceClass.GB8, 3_200L, ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameMemoryRedLine(ThermalFrameDeviceClass.GB12_PLUS, 4_800L, ThermalFrameValueSource.GAME_DEFAULT),
    )

    val heatRules: List<ThermalFrameHeatRule> = listOf(
        ThermalFrameHeatRule(ThermalFrameHeat.NOMINAL, QualityProtectionTier.TIER0_FULL, ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameHeatRule(ThermalFrameHeat.FAIR, QualityProtectionTier.TIER0_FULL, ThermalFrameValueSource.GAME_DEFAULT),
        ThermalFrameHeatRule(
            ThermalFrameHeat.SERIOUS,
            QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS,
            ThermalFrameValueSource.GAME_DEFAULT,
        ),
        ThermalFrameHeatRule(
            ThermalFrameHeat.CRITICAL,
            QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE,
            ThermalFrameValueSource.GAME_DEFAULT,
        ),
    )

    val tiers: List<ThermalFrameTierSpec> = listOf(
        ThermalFrameTierSpec(
            tier = QualityProtectionTier.TIER0_FULL,
            level = 0,
            frameCapFps = 120,
            particleKeepPermille = 1_000,
            lodStepDown = 0,
            shadows = true,
            boxModeBuildings = false,
        ),
        ThermalFrameTierSpec(
            tier = QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES,
            level = 1,
            frameCapFps = 60,
            particleKeepPermille = 500,
            lodStepDown = 0,
            shadows = true,
            boxModeBuildings = false,
        ),
        ThermalFrameTierSpec(
            tier = QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS,
            level = 2,
            frameCapFps = 60,
            particleKeepPermille = 250,
            lodStepDown = 1,
            shadows = false,
            boxModeBuildings = false,
        ),
        ThermalFrameTierSpec(
            tier = QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE,
            level = 3,
            frameCapFps = 30,
            particleKeepPermille = 0,
            lodStepDown = 2,
            shadows = false,
            boxModeBuildings = true,
        ),
    )

    // endregion
    // region Zero-PII diagnostics

    val diagnosticFields: List<ThermalFrameDiagnosticField> = listOf(
        ThermalFrameDiagnosticField("deviceClass", listOf("gb4", "gb6", "gb8", "gb12Plus"), 0L, 0L),
        ThermalFrameDiagnosticField("osMajorVersion", emptyList(), 15L, 99L),
        ThermalFrameDiagnosticField(
            "regionCode",
            listOf("taiwan", "japan", "korea", "hongKong", "singapore", "europe", "northAmerica", "other"),
            0L,
            0L,
        ),
        ThermalFrameDiagnosticField("currentFps", emptyList(), 0L, 240L),
        ThermalFrameDiagnosticField("p95FrameTimeUs", emptyList(), 0L, 10_000_000L),
        ThermalFrameDiagnosticField("memoryFootprintMiB", emptyList(), 0L, 65_536L),
        ThermalFrameDiagnosticField("thermalState", listOf("nominal", "fair", "serious", "critical"), 0L, 0L),
        ThermalFrameDiagnosticField(
            "qualityTier",
            listOf("tier0Full", "tier1Cap60HzTrimParticles", "tier2ReduceLodAndShadows", "tier3EmergencyLowMemoryBoxMode"),
            0L,
            0L,
        ),
        ThermalFrameDiagnosticField("activeTrainCount", emptyList(), 0L, 100_000L),
        ThermalFrameDiagnosticField("hitchCountInWindow", emptyList(), 0L, 240L),
    )

    /** The order the sensitive patterns are tried in; the first that matches an entry's key or value is its reason. */
    val sensitivePatternOrder: List<ThermalFramePrivacyReason> = listOf(
        ThermalFramePrivacyReason.EMAIL,
        ThermalFramePrivacyReason.IP_ADDRESS,
        ThermalFramePrivacyReason.DEVICE_IDENTIFIER,
        ThermalFramePrivacyReason.ABSOLUTE_PATH,
        ThermalFramePrivacyReason.PRECISE_COORDINATE,
    )

    /**
     * What splits a key or value into the tokens the patterns look at. All are
     * ASCII, so splitting UTF-16 units here is splitting Unicode scalars in Swift.
     */
    val tokenSeparators: List<Char> =
        listOf(' ', '\t', '\n', '\r', ',', ';', '=', '&', '"', '\'', '(', ')', '[', ']', '<', '>', '|')

    /** Fewest digits after the point that make a number a precise coordinate (three decimals of a degree is about 110 m). */
    const val COORDINATE_FRACTION_DIGITS = 3

    /** Fewest hex digits in a row that make a token a device identifier. */
    const val IDENTIFIER_HEX_DIGITS = 32

    // endregion
    // region Scenarios and standard cases

    val scenarios: List<ThermalFrameScenario> = listOf(
        ThermalFrameScenario("S01", "iPhone ProMotion 120 Hz full frame rate", listOf("C01")),
        ThermalFrameScenario("S02", "60 Hz light jitter and the 99_999 us edge", listOf("C02", "C03")),
        ThermalFrameScenario("S03", "100 ms single-frame hitch and the 249_999 us edge", listOf("C04", "C05")),
        ThermalFrameScenario("S04", "250 ms Apple hang alert", listOf("C06")),
        ThermalFrameScenario("S05", "120 Hz P95 over 1_350 permille with no long frame", listOf("C07")),
        ThermalFrameScenario("S06", "serious heat drops to tier2 at once", listOf("C08")),
        ThermalFrameScenario("S07", "critical heat drops to tier3 at once", listOf("C09")),
        ThermalFrameScenario("S08", "cooled only 30 s keeps protection", listOf("C10")),
        ThermalFrameScenario("S09", "cooled 44 s still keeps protection", listOf("C11")),
        ThermalFrameScenario("S10", "45 s cool and memory under 80 percent climbs one tier at a time", listOf("C12")),
        ThermalFrameScenario("S11", "4 GB phone at 1_400 MiB goes to tier3", listOf("C13")),
        ThermalFrameScenario("S12", "privacy review: whitelist passes, email, free text and identifiers are refused", listOf("C14", "C15", "C16")),
    )

    val standardCases: List<ThermalFrameStandardCase> = listOf(
        ThermalFrameStandardCase(
            id = "C01",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ120,
                samplesUs = listOf(
                    8_100L, 8_200L, 8_250L, 8_300L, 8_333L, 8_333L, 8_310L, 8_290L, 8_280L, 8_333L,
                ),
            ),
            expectedLine = "C01 frame hz=120 budgetUs=8333 n=10 p50Us=8290 p95Us=8333 maxUs=8333 p95Permille=1000 hitches=0 " +
                "hangs=0 class=smooth",
        ),
        ThermalFrameStandardCase(
            id = "C02",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ60,
                samplesUs = listOf(
                    16_600L, 16_667L, 16_700L, 16_650L, 16_680L, 16_690L, 17_000L, 16_640L, 16_667L, 16_670L,
                    16_660L, 17_200L, 16_667L, 16_655L, 16_700L, 16_668L, 18_900L, 16_667L, 19_400L, 40_000L,
                ),
            ),
            expectedLine = "C02 frame hz=60 budgetUs=16667 n=20 p50Us=16668 p95Us=19400 maxUs=40000 p95Permille=1163 " +
                "hitches=0 hangs=0 class=minorJank",
        ),
        ThermalFrameStandardCase(
            id = "C03",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ60,
                samplesUs = listOf(
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L,
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 99_999L,
                ),
            ),
            expectedLine = "C03 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=99999 p95Permille=1000 " +
                "hitches=0 hangs=0 class=minorJank",
        ),
        ThermalFrameStandardCase(
            id = "C04",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ60,
                samplesUs = listOf(
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L,
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 100_000L,
                ),
            ),
            expectedLine = "C04 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=100000 p95Permille=1000 " +
                "hitches=1 hangs=0 class=hitchDetected",
        ),
        ThermalFrameStandardCase(
            id = "C05",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ60,
                samplesUs = listOf(
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L,
                    16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 16_667L, 249_999L,
                ),
            ),
            expectedLine = "C05 frame hz=60 budgetUs=16667 n=20 p50Us=16667 p95Us=16667 maxUs=249999 p95Permille=1000 " +
                "hitches=1 hangs=0 class=hitchDetected",
        ),
        ThermalFrameStandardCase(
            id = "C06",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ120,
                samplesUs = listOf(
                    8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L,
                    8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 8_333L, 250_000L,
                ),
            ),
            expectedLine = "C06 frame hz=120 budgetUs=8333 n=20 p50Us=8333 p95Us=8333 maxUs=250000 p95Permille=1000 " +
                "hitches=1 hangs=1 class=hangAlert",
        ),
        ThermalFrameStandardCase(
            id = "C07",
            input = ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.HZ120,
                samplesUs = listOf(
                    8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L,
                    8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 8_300L, 11_000L, 11_250L, 11_300L, 12_000L,
                ),
            ),
            expectedLine = "C07 frame hz=120 budgetUs=8333 n=20 p50Us=8300 p95Us=11300 maxUs=12000 p95Permille=1356 " +
                "hitches=0 hangs=0 class=hitchDetected",
        ),
        ThermalFrameStandardCase(
            id = "C08",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB6,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 10L, heat = ThermalFrameHeat.SERIOUS, memoryMiB = 900L, hitches = 0),
                ),
            ),
            expectedLine = "C08 guard device=gb6 redLineMiB=2200 trace=0,2 final=tier2ReduceLodAndShadows action=escalated " +
                "delaySec=0",
        ),
        ThermalFrameStandardCase(
            id = "C09",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB6,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 5L, heat = ThermalFrameHeat.CRITICAL, memoryMiB = 900L, hitches = 0),
                ),
            ),
            expectedLine = "C09 guard device=gb6 redLineMiB=2200 trace=0,3 final=tier3EmergencyLowMemoryBoxMode " +
                "action=escalated delaySec=0",
        ),
        ThermalFrameStandardCase(
            id = "C10",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB6,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 10L, heat = ThermalFrameHeat.SERIOUS, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 20L, heat = ThermalFrameHeat.FAIR, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 50L, heat = ThermalFrameHeat.FAIR, memoryMiB = 900L, hitches = 0),
                ),
            ),
            expectedLine = "C10 guard device=gb6 redLineMiB=2200 trace=0,2,2,2 final=tier2ReduceLodAndShadows " +
                "action=cooling remainingSec=15",
        ),
        ThermalFrameStandardCase(
            id = "C11",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB6,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 10L, heat = ThermalFrameHeat.SERIOUS, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 20L, heat = ThermalFrameHeat.FAIR, memoryMiB = 900L, hitches = 0),
                    ThermalFrameGuardTick(sec = 64L, heat = ThermalFrameHeat.FAIR, memoryMiB = 900L, hitches = 0),
                ),
            ),
            expectedLine = "C11 guard device=gb6 redLineMiB=2200 trace=0,2,2,2 final=tier2ReduceLodAndShadows " +
                "action=cooling remainingSec=1",
        ),
        ThermalFrameStandardCase(
            id = "C12",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB6,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 1_700L, hitches = 0),
                    ThermalFrameGuardTick(sec = 10L, heat = ThermalFrameHeat.SERIOUS, memoryMiB = 1_700L, hitches = 0),
                    ThermalFrameGuardTick(sec = 20L, heat = ThermalFrameHeat.FAIR, memoryMiB = 1_700L, hitches = 0),
                    ThermalFrameGuardTick(sec = 65L, heat = ThermalFrameHeat.FAIR, memoryMiB = 1_700L, hitches = 0),
                    ThermalFrameGuardTick(sec = 110L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 1_700L, hitches = 0),
                ),
            ),
            expectedLine = "C12 guard device=gb6 redLineMiB=2200 trace=0,2,2,1,0 final=tier0Full action=recovered",
        ),
        ThermalFrameStandardCase(
            id = "C13",
            input = ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.GB4,
                ticks = listOf(
                    ThermalFrameGuardTick(sec = 0L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 1_000L, hitches = 0),
                    ThermalFrameGuardTick(sec = 1L, heat = ThermalFrameHeat.NOMINAL, memoryMiB = 1_400L, hitches = 0),
                ),
            ),
            expectedLine = "C13 guard device=gb4 redLineMiB=1400 trace=0,3 final=tier3EmergencyLowMemoryBoxMode " +
                "action=escalated delaySec=0",
        ),
        ThermalFrameStandardCase(
            id = "C14",
            input = ThermalFrameCaseInput.Privacy(
                entries = listOf(
                    ThermalFrameDiagnosticEntry("deviceClass", "gb6"),
                    ThermalFrameDiagnosticEntry("osMajorVersion", "18"),
                    ThermalFrameDiagnosticEntry("regionCode", "taiwan"),
                    ThermalFrameDiagnosticEntry("currentFps", "60"),
                    ThermalFrameDiagnosticEntry("p95FrameTimeUs", "17250"),
                    ThermalFrameDiagnosticEntry("memoryFootprintMiB", "1650"),
                    ThermalFrameDiagnosticEntry("thermalState", "fair"),
                    ThermalFrameDiagnosticEntry("qualityTier", "tier1Cap60HzTrimParticles"),
                    ThermalFrameDiagnosticEntry("activeTrainCount", "42"),
                    ThermalFrameDiagnosticEntry("hitchCountInWindow", "0"),
                ),
            ),
            expectedLine = "C14 privacy fields=10 result=accepted",
        ),
        ThermalFrameStandardCase(
            id = "C15",
            input = ThermalFrameCaseInput.Privacy(
                entries = listOf(
                    ThermalFrameDiagnosticEntry("deviceClass", "gb8"),
                    ThermalFrameDiagnosticEntry("contactEmail", "player@example.com"),
                    ThermalFrameDiagnosticEntry("note", "the bridge near my house stutters"),
                    ThermalFrameDiagnosticEntry("currentFps", "60"),
                ),
            ),
            expectedLine = "C15 privacy fields=4 result=rejectedPrivacyViolation keys=contactEmail,note " +
                "reasons=contactEmail:email,note:unlistedKey",
        ),
        ThermalFrameStandardCase(
            id = "C16",
            input = ThermalFrameCaseInput.Privacy(
                entries = listOf(
                    ThermalFrameDiagnosticEntry("deviceClass", "gb6"),
                    ThermalFrameDiagnosticEntry("lastServerIp", "192.168.1.20"),
                    ThermalFrameDiagnosticEntry("installId", "3F2504E0-4F89-11D3-9A0C-0305E82C3301"),
                    ThermalFrameDiagnosticEntry("saveFolder", "/var/mobile/Containers/Data/Application/A1"),
                    ThermalFrameDiagnosticEntry("homeSpot", "25.0330,121.5654"),
                    ThermalFrameDiagnosticEntry("currentFps", "sixty"),
                    ThermalFrameDiagnosticEntry("deviceClass", "gb6"),
                ),
            ),
            expectedLine = "C16 privacy fields=7 result=rejectedPrivacyViolation " +
                "keys=lastServerIp,installId,saveFolder,homeSpot,currentFps,deviceClass " +
                "reasons=lastServerIp:ipAddress,installId:deviceIdentifier,saveFolder:absolutePath,homeSpot:preciseCoordinate,currentFps:invalidValue,deviceClass:duplicateKey",
        ),
    )

    // endregion
    // region Lookups

    fun threshold(id: String): ThermalFrameThreshold? = thresholds.firstOrNull { it.id == id }

    fun redLineMiB(device: ThermalFrameDeviceClass): Long =
        memoryRedLines.firstOrNull { it.device == device }?.redLineMiB ?: 0L

    fun requiredTier(heat: ThermalFrameHeat): QualityProtectionTier =
        heatRules.firstOrNull { it.heat == heat }?.requiredTier ?: QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE

    fun budgetUs(refresh: ThermalFrameRefreshTarget): Long = when (refresh) {
        ThermalFrameRefreshTarget.HZ60 -> BUDGET_60HZ_US
        ThermalFrameRefreshTarget.HZ120 -> BUDGET_120HZ_US
    }

    /** Kotlin compares strings unit by unit, so no differently encoded look-alike of a listed key passes as it. */
    fun field(key: String): ThermalFrameDiagnosticField? = diagnosticFields.firstOrNull { it.key == key }

    fun tierSpec(tier: QualityProtectionTier): ThermalFrameTierSpec? = tiers.firstOrNull { it.tier == tier }

    /** Every `gameDefault` value, by id: the thresholds, the red lines, the heat rules and the tier table. */
    val pendingIDs: List<String>
        get() = thresholds.filter { it.source == ThermalFrameValueSource.GAME_DEFAULT }.map { it.id } +
            memoryRedLines.filter { it.source == ThermalFrameValueSource.GAME_DEFAULT }.map { "redLine.${it.device.rawValue}" } +
            heatRules.filter { it.source == ThermalFrameValueSource.GAME_DEFAULT }.map { "heat.${it.heat.rawValue}" } +
            tiers.map { "tier.${it.tier.rawValue}" }

    // endregion
}
