package io.github.a91453.railwaygame

/*
 * Decision 2064: the Android mirror of iOS's pure-presentation passenger
 * window-seat picker and car-body coordinate contract
 * (Sources/GamePresentation/Map3DPassengerWindowSeatSpec.swift), value by
 * value the same: 57 integer constants, exact fixed-point sin/tan tables,
 * twelve real-world situations of Taiwan, Japan and Hong Kong, and sixteen
 * worked cases with their exact output lines. The arithmetic lives in
 * Map3DPassengerWindowSeatEngine.kt.
 *
 * Every core quantity is a 64-bit integer (`Long` / `ULong` matching Swift
 * `Int` / `UInt64`): lengths and coordinates in millimetres (`Mm`), bearings
 * and headings in tenths of a degree (`Decideg`), ratios in thousandths
 * (`Permille`), and unit vectors scaled by 1,000,000.
 *
 * Map3DPassengerWindowSeatEngineTest reads the two Swift files as text and
 * locks every constant, enum, data class, table row, function hash, and
 * 60,000+ cross-platform parity answers to Swift.
 */

/** The three passenger car interior seating layouts. */
internal enum class Map3DPassengerSeatLayout(val rawValue: String) {
    /** Commuter, metro and light-rail longitudinal wall benches. */
    COMMUTER_LONGITUDINAL("commuterLongitudinal"),

    /** Regional transverse box or flip-back 2+2 seating. */
    REGIONAL_TRANSVERSE("regionalTransverse"),

    /** Intercity express (2+2) and wide-body high-speed (3+2) rotating cross-seats. */
    EXPRESS_RESERVED("expressReserved"),
}

/** Which lateral wall of a car or window view is chosen. */
internal enum class Map3DWindowSide(val rawValue: String) {
    LEFT("left"),
    RIGHT("right"),
    ;

    val opposite: Map3DWindowSide
        get() = if (this == LEFT) RIGHT else LEFT
}

/** Concrete row-and-column numbering format derived from layout and car width. */
internal enum class Map3DSeatRowFormat(val rawValue: String) {
    /** Longitudinal window bays numbered `L1...Ln` / `R1...Rn`. */
    LONGITUDINAL_BENCH("longitudinalBench"),

    /** Regional 2+2 window columns `A` (left) and `D` (right). */
    TRANSVERSE2X2("transverse2x2"),

    /** Standard-body express 2+2 window columns `A` (left) and `D` (right). */
    RESERVED2X2("reserved2x2"),

    /** Wide-body high-speed 3+2 window columns `A` (left) and `E` (right). */
    RESERVED3X2("reserved3x2"),
}

/** Passenger seat orientation relative to current train travel direction. */
internal enum class Map3DSeatFacing(val rawValue: String) {
    FORWARD_FACING("forwardFacing"),
    BACKWARD_FACING("backwardFacing"),
    SIDE_FACING("sideFacing"),
}

/** Scenic highlight computed for a window side along the upcoming run. */
internal enum class Map3DScenicWindowHint(val rawValue: String) {
    NONE("none"),
    OCEAN("ocean"),
    SUNSET("sunset"),
    OCEAN_AND_SUNSET("oceanAndSunset"),
}

/** Whether world coordinates came from a curved per-car segment or fallback spine. */
internal enum class Map3DSeatPoseSource(val rawValue: String) {
    CAR_SEGMENT("carSegment"),
    TRAIN_MIDDLE_FALLBACK("trainMiddleFallback"),
}

/** Where a registry constant comes from. */
internal enum class Map3DSeatContractProvenance(val rawValue: String) {
    /** Derived from geometry or arithmetic definitions; not to be tuned. */
    EXACT_MATH("exactMath"),

    /** Project default to be calibrated against on-device visuals. */
    GAME_DEFAULT("gameDefault"),
}

/** Unit of a named registry constant. */
internal enum class Map3DSeatContractUnit(val rawValue: String) {
    MM("mm"),
    DECIDEG("decideg"),
    PERMILLE("permille"),
    COUNT("count"),
    SCORE("score"),
}

/** Which rule family a scenario or worked case exercises. */
internal enum class Map3DSeatCaseFocus(val rawValue: String) {
    SEAT_LAYOUT("seatLayout"),
    OCCUPANCY("occupancy"),
    SCENIC_HINT("scenicHint"),
    SEAT_POSE("seatPose"),
}

/** Region represented by a real-world scenario. */
internal enum class Map3DSeatScenarioRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
}

/** Supported locales for pure-function accessibility and hint summaries. */
internal enum class Map3DSeatTextLocale(val rawValue: String) {
    ZH_HANT("zhHant"),
    EN("en"),
    JA("ja"),
}

/** One named integer constant of the contract; [name] matches Swift. */
internal data class Map3DSeatContractConstant(
    val name: String,
    val value: Long,
    val unit: Map3DSeatContractUnit,
    val provenance: Map3DSeatContractProvenance,
)

/** One real-world railway situation and the worked cases that pin it. */
internal data class Map3DSeatScenario(
    val id: String,
    val region: Map3DSeatScenarioRegion,
    val titleZh: String,
    val titleEn: String,
    val layout: Map3DPassengerSeatLayout,
    val focus: Map3DSeatCaseFocus,
    val caseIDs: List<String>,
)

/** A 3D scene point in millimetres (east `+x`, up `+y`, south `+z`, north `-z`). */
internal data class Map3DPointMm(
    val xMm: Long,
    val yMm: Long,
    val zMm: Long,
)

/** A point in a car's physical local frame in millimetres. */
internal data class Map3DCarLocalPointMm(
    val longitudinalMm: Long,
    val lateralMm: Long,
    val verticalMm: Long,
)

/** One car's 3D rail segment in millimetres, mirroring `Map3DTrains.Head.Segment`. */
internal data class Map3DCarSegmentMm(
    val frontXMm: Long,
    val frontYMm: Long,
    val frontZMm: Long,
    val backXMm: Long,
    val backYMm: Long,
    val backZMm: Long,
    val inTunnel: Boolean,
)

/** A player's chosen window seat in physical car coordinates. */
internal data class Map3DPassengerWindowSeatSelection(
    val carIndex: Long,
    val bayIndex: Long,
    val side: Map3DWindowSide,
)

/** Which rule a worked case runs, with its exact input. */
internal sealed interface Map3DPassengerWindowSeatCaseInput {
    val focus: Map3DSeatCaseFocus
        get() = when (this) {
            is Map3DSeatLayoutInput -> Map3DSeatCaseFocus.SEAT_LAYOUT
            is Map3DSeatOccupancyInput -> Map3DSeatCaseFocus.OCCUPANCY
            is Map3DScenicHintInput -> Map3DSeatCaseFocus.SCENIC_HINT
            is Map3DPassengerWindowSeatInput -> Map3DSeatCaseFocus.SEAT_POSE
        }
}

/** Rule 1 input: derive legal window-seat layout geometry from a train consist. */
internal data class Map3DSeatLayoutInput(
    val layout: Map3DPassengerSeatLayout,
    val carCount: Long,
    val carLengthMm: Long,
    val carWidthMm: Long,
    val carGapMm: Long,
    val isReversed: Boolean,
    val seatsAlignedToTravel: Boolean,
) : Map3DPassengerWindowSeatCaseInput

/** Rule 2 input: deterministic per-car window-seat occupancy at a stop sequence. */
internal data class Map3DSeatOccupancyInput(
    val trainSeed: ULong,
    val stopSequenceIndex: Long,
    val layout: Map3DPassengerSeatLayout,
    val carCount: Long,
    val carIndex: Long,
    val carLengthMm: Long,
    val carWidthMm: Long,
    val loadPermille: Long,
    val isReversed: Boolean,
    val seatsAlignedToTravel: Boolean,
) : Map3DPassengerWindowSeatCaseInput

/** Rule 3 input: ocean and sunset scenic window hint evaluation. */
internal data class Map3DScenicHintInput(
    val leftWaterSharePermille: Long,
    val rightWaterSharePermille: Long,
    val sunElevationDecideg: Long?,
    val sunRelativeBearingDecideg: Long?,
    val isReversed: Boolean,
) : Map3DPassengerWindowSeatCaseInput

/** Rule 4 input: full end-to-end seat resolution, occupancy, scenic hints and 3D world pose. */
internal data class Map3DPassengerWindowSeatInput(
    val trainSeed: ULong,
    val stopSequenceIndex: Long,
    val carCount: Long,
    val layout: Map3DPassengerSeatLayout,
    val carLengthMm: Long,
    val carWidthMm: Long,
    val carGapMm: Long,
    val loadPermille: Long,
    val isReversed: Boolean,
    val seatsAlignedToTravel: Boolean,
    val leftWaterSharePermille: Long,
    val rightWaterSharePermille: Long,
    val sunElevationDecideg: Long?,
    val sunRelativeBearingDecideg: Long?,
    val selection: Map3DPassengerWindowSeatSelection,
    val carSegments: List<Map3DCarSegmentMm>,
    val fallbackTrainMiddleMm: Map3DPointMm,
    val fallbackHeadingDecideg: Long,
    val fallbackInTunnel: Boolean,
) : Map3DPassengerWindowSeatCaseInput

/** One worked case and its exact canonical output line. */
internal data class Map3DPassengerWindowSeatCase(
    val id: String,
    val scenarioID: String,
    val input: Map3DPassengerWindowSeatCaseInput,
    val expectedLine: String,
)

/** Decision 2064's registry: the constants, trig tables, twelve situations and sixteen worked cases. */
internal object Map3DPassengerWindowSeatRegistry {
    // Consist & car body bounds (aligned with Map3DTrains & Map3DFollow)

    const val MIN_CAR_COUNT = 1L
    const val MAX_CAR_COUNT = 16L
    const val DEFAULT_CAR_LENGTH_MM = 20_000L
    const val HIGH_SPEED_CAR_LENGTH_MM = 25_000L
    const val MIN_CAR_LENGTH_MM = 8_000L
    const val MAX_CAR_LENGTH_MM = 30_000L
    const val DEFAULT_CAR_WIDTH_MM = 2_900L
    const val WIDE_BODY_WIDTH_THRESHOLD_MM = 3_200L
    const val MIN_CAR_WIDTH_MM = 2_200L
    const val MAX_CAR_WIDTH_MM = 3_600L
    const val DEFAULT_CAR_GAP_MM = 600L
    const val MIN_CAR_GAP_MM = 0L
    const val MAX_CAR_GAP_MM = 2_000L

    // Window eye & interior geometry

    const val WINDOW_BODY_CLEARANCE_MM = 140L
    const val DEFAULT_WINDOW_EYE_ACROSS_MM = 1_590L
    const val DEFAULT_WINDOW_EYE_HEIGHT_MM = 2_000L
    const val DEFAULT_WINDOW_LOOK_DOWN_DECIDEG = 20L
    const val SEAT_INTERIOR_HEIGHT_MM = 1_550L
    const val SEAT_WALL_INSET_MM = 420L
    const val END_CLEARANCE_GUARD_MM = 1_500L

    // Three car seat layouts

    const val COMMUTER_END_VESTIBULE_MM = 2_000L
    const val COMMUTER_BAY_PITCH_MM = 4_000L
    const val COMMUTER_MIN_BAYS_PER_SIDE = 2L
    const val COMMUTER_MAX_BAYS_PER_SIDE = 6L

    const val REGIONAL_END_VESTIBULE_MM = 2_500L
    const val REGIONAL_BAY_PITCH_MM = 1_500L
    const val REGIONAL_MIN_BAYS_PER_SIDE = 4L
    const val REGIONAL_MAX_BAYS_PER_SIDE = 14L

    const val EXPRESS_END_VESTIBULE_MM = 2_600L
    const val EXPRESS_BAY_PITCH_MM = 1_050L
    const val EXPRESS_MIN_BAYS_PER_SIDE = 6L
    const val EXPRESS_MAX_BAYS_PER_SIDE = 16L

    // Occupancy cap & guaranteed vacancy floor

    const val MAX_OCCUPANCY_PERMILLE = 900L
    const val MIN_VACANT_SEATS_PER_SIDE = 1L

    // Scenic window hints

    const val OCEAN_MIN_WATER_SHARE_PERMILLE = 600L
    const val OCEAN_MAX_OPPOSITE_WATER_SHARE_PERMILLE = 399L
    const val OCEAN_MIN_LEAD_PERMILLE = 200L
    const val SUNSET_MIN_ELEVATION_DECIDEG = 0L
    const val SUNSET_MAX_ELEVATION_DECIDEG = 180L
    const val SUNSET_MIN_ABS_BEARING_DECIDEG = 450L
    const val SUNSET_MAX_ABS_BEARING_DECIDEG = 1_350L

    // Vacant seat recommendation score weights

    const val OCEAN_BONUS_SCORE = 400L
    const val SUNSET_BONUS_SCORE = 300L
    const val FORWARD_FACING_BONUS_SCORE = 200L
    const val SIDE_FACING_BONUS_SCORE = 100L
    const val BACKWARD_FACING_BONUS_SCORE = 0L
    const val MID_CAR_MAX_BONUS_SCORE = 50L
    const val MID_CAR_DECAY_STEP_SCORE = 5L

    // Units & integer geometry bounds

    const val PERMILLE_SCALE = 1_000L
    const val MM_PER_METRE = 1_000L
    const val FIXED_UNIT_SCALE = 1_000_000L
    const val FULL_CIRCLE_DECIDEG = 3_600L
    const val HALF_CIRCLE_DECIDEG = 1_800L
    const val QUARTER_CIRCLE_DECIDEG = 900L
    const val MIN_VALID_SEGMENT_LENGTH_MM = 1_000L
    const val MAX_VALID_SEGMENT_LENGTH_MM = 100_000L
    const val MAX_WORLD_COORD_MM = 10_000_000_000L

    /** `round(sin(deg * pi / 180) * 1_000_000)` for `deg` in `0..90`. */
    val SIN_MILLIONTHS: List<Long> = listOf(
        0L, 17_452L, 34_899L, 52_336L, 69_756L, 87_156L, 104_528L, 121_869L, 139_173L, 156_434L,
        173_648L, 190_809L, 207_912L, 224_951L, 241_922L, 258_819L, 275_637L, 292_372L, 309_017L, 325_568L,
        342_020L, 358_368L, 374_607L, 390_731L, 406_737L, 422_618L, 438_371L, 453_990L, 469_472L, 484_810L,
        500_000L, 515_038L, 529_919L, 544_639L, 559_193L, 573_576L, 587_785L, 601_815L, 615_661L, 629_320L,
        642_788L, 656_059L, 669_131L, 681_998L, 694_658L, 707_107L, 719_340L, 731_354L, 743_145L, 754_710L,
        766_044L, 777_146L, 788_011L, 798_636L, 809_017L, 819_152L, 829_038L, 838_671L, 848_048L, 857_167L,
        866_025L, 874_620L, 882_948L, 891_007L, 898_794L, 906_308L, 913_545L, 920_505L, 927_184L, 933_580L,
        939_693L, 945_519L, 951_057L, 956_305L, 961_262L, 965_926L, 970_296L, 974_370L, 978_148L, 981_627L,
        984_808L, 987_688L, 990_268L, 992_546L, 994_522L, 996_195L, 997_564L, 998_630L, 999_391L, 999_848L,
        1_000_000L,
    )

    /** `round(tan(deg * pi / 180) * 1_000_000)` for `deg` in `0..45`. */
    val TAN_MILLIONTHS: List<Long> = listOf(
        0L, 17_455L, 34_921L, 52_408L, 69_927L, 87_489L, 105_104L, 122_785L, 140_541L, 158_384L,
        176_327L, 194_380L, 212_557L, 230_868L, 249_328L, 267_949L, 286_745L, 305_731L, 324_920L, 344_328L,
        363_970L, 383_864L, 404_026L, 424_475L, 445_229L, 466_308L, 487_733L, 509_525L, 531_709L, 554_309L,
        577_350L, 600_861L, 624_869L, 649_408L, 674_509L, 700_208L, 726_543L, 753_554L, 781_286L, 809_784L,
        839_100L, 869_287L, 900_404L, 932_515L, 965_689L, 1_000_000L,
    )

    fun endVestibuleMm(layout: Map3DPassengerSeatLayout): Long = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> COMMUTER_END_VESTIBULE_MM
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> REGIONAL_END_VESTIBULE_MM
        Map3DPassengerSeatLayout.EXPRESS_RESERVED -> EXPRESS_END_VESTIBULE_MM
    }

    fun bayPitchMm(layout: Map3DPassengerSeatLayout): Long = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> COMMUTER_BAY_PITCH_MM
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> REGIONAL_BAY_PITCH_MM
        Map3DPassengerSeatLayout.EXPRESS_RESERVED -> EXPRESS_BAY_PITCH_MM
    }

    fun minBaysPerSide(layout: Map3DPassengerSeatLayout): Long = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> COMMUTER_MIN_BAYS_PER_SIDE
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> REGIONAL_MIN_BAYS_PER_SIDE
        Map3DPassengerSeatLayout.EXPRESS_RESERVED -> EXPRESS_MIN_BAYS_PER_SIDE
    }

    fun maxBaysPerSide(layout: Map3DPassengerSeatLayout): Long = when (layout) {
        Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL -> COMMUTER_MAX_BAYS_PER_SIDE
        Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE -> REGIONAL_MAX_BAYS_PER_SIDE
        Map3DPassengerSeatLayout.EXPRESS_RESERVED -> EXPRESS_MAX_BAYS_PER_SIDE
    }

    private fun exact(name: String, value: Long, unit: Map3DSeatContractUnit) =
        Map3DSeatContractConstant(name, value, unit, Map3DSeatContractProvenance.EXACT_MATH)

    private fun tuned(name: String, value: Long, unit: Map3DSeatContractUnit) =
        Map3DSeatContractConstant(name, value, unit, Map3DSeatContractProvenance.GAME_DEFAULT)

    /** Every named constant, its unit and provenance. */
    val CONSTANTS: List<Map3DSeatContractConstant> = listOf(
        exact("minCarCount", MIN_CAR_COUNT, Map3DSeatContractUnit.COUNT),
        tuned("maxCarCount", MAX_CAR_COUNT, Map3DSeatContractUnit.COUNT),
        tuned("defaultCarLengthMm", DEFAULT_CAR_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("highSpeedCarLengthMm", HIGH_SPEED_CAR_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("minCarLengthMm", MIN_CAR_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("maxCarLengthMm", MAX_CAR_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("defaultCarWidthMm", DEFAULT_CAR_WIDTH_MM, Map3DSeatContractUnit.MM),
        tuned("wideBodyWidthThresholdMm", WIDE_BODY_WIDTH_THRESHOLD_MM, Map3DSeatContractUnit.MM),
        tuned("minCarWidthMm", MIN_CAR_WIDTH_MM, Map3DSeatContractUnit.MM),
        tuned("maxCarWidthMm", MAX_CAR_WIDTH_MM, Map3DSeatContractUnit.MM),
        tuned("defaultCarGapMm", DEFAULT_CAR_GAP_MM, Map3DSeatContractUnit.MM),
        exact("minCarGapMm", MIN_CAR_GAP_MM, Map3DSeatContractUnit.MM),
        tuned("maxCarGapMm", MAX_CAR_GAP_MM, Map3DSeatContractUnit.MM),
        tuned("windowBodyClearanceMm", WINDOW_BODY_CLEARANCE_MM, Map3DSeatContractUnit.MM),
        exact("defaultWindowEyeAcrossMm", DEFAULT_WINDOW_EYE_ACROSS_MM, Map3DSeatContractUnit.MM),
        tuned("defaultWindowEyeHeightMm", DEFAULT_WINDOW_EYE_HEIGHT_MM, Map3DSeatContractUnit.MM),
        tuned("defaultWindowLookDownDecideg", DEFAULT_WINDOW_LOOK_DOWN_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("seatInteriorHeightMm", SEAT_INTERIOR_HEIGHT_MM, Map3DSeatContractUnit.MM),
        tuned("seatWallInsetMm", SEAT_WALL_INSET_MM, Map3DSeatContractUnit.MM),
        tuned("endClearanceGuardMm", END_CLEARANCE_GUARD_MM, Map3DSeatContractUnit.MM),
        tuned("commuterEndVestibuleMm", COMMUTER_END_VESTIBULE_MM, Map3DSeatContractUnit.MM),
        tuned("commuterBayPitchMm", COMMUTER_BAY_PITCH_MM, Map3DSeatContractUnit.MM),
        tuned("commuterMinBaysPerSide", COMMUTER_MIN_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("commuterMaxBaysPerSide", COMMUTER_MAX_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("regionalEndVestibuleMm", REGIONAL_END_VESTIBULE_MM, Map3DSeatContractUnit.MM),
        tuned("regionalBayPitchMm", REGIONAL_BAY_PITCH_MM, Map3DSeatContractUnit.MM),
        tuned("regionalMinBaysPerSide", REGIONAL_MIN_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("regionalMaxBaysPerSide", REGIONAL_MAX_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("expressEndVestibuleMm", EXPRESS_END_VESTIBULE_MM, Map3DSeatContractUnit.MM),
        tuned("expressBayPitchMm", EXPRESS_BAY_PITCH_MM, Map3DSeatContractUnit.MM),
        tuned("expressMinBaysPerSide", EXPRESS_MIN_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("expressMaxBaysPerSide", EXPRESS_MAX_BAYS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("maxOccupancyPermille", MAX_OCCUPANCY_PERMILLE, Map3DSeatContractUnit.PERMILLE),
        exact("minVacantSeatsPerSide", MIN_VACANT_SEATS_PER_SIDE, Map3DSeatContractUnit.COUNT),
        tuned("oceanMinWaterSharePermille", OCEAN_MIN_WATER_SHARE_PERMILLE, Map3DSeatContractUnit.PERMILLE),
        tuned("oceanMaxOppositeWaterSharePermille", OCEAN_MAX_OPPOSITE_WATER_SHARE_PERMILLE, Map3DSeatContractUnit.PERMILLE),
        tuned("oceanMinLeadPermille", OCEAN_MIN_LEAD_PERMILLE, Map3DSeatContractUnit.PERMILLE),
        exact("sunsetMinElevationDecideg", SUNSET_MIN_ELEVATION_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("sunsetMaxElevationDecideg", SUNSET_MAX_ELEVATION_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("sunsetMinAbsBearingDecideg", SUNSET_MIN_ABS_BEARING_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("sunsetMaxAbsBearingDecideg", SUNSET_MAX_ABS_BEARING_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("oceanBonusScore", OCEAN_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        tuned("sunsetBonusScore", SUNSET_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        tuned("forwardFacingBonusScore", FORWARD_FACING_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        tuned("sideFacingBonusScore", SIDE_FACING_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        exact("backwardFacingBonusScore", BACKWARD_FACING_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        tuned("midCarMaxBonusScore", MID_CAR_MAX_BONUS_SCORE, Map3DSeatContractUnit.SCORE),
        tuned("midCarDecayStepScore", MID_CAR_DECAY_STEP_SCORE, Map3DSeatContractUnit.SCORE),
        exact("permilleScale", PERMILLE_SCALE, Map3DSeatContractUnit.PERMILLE),
        exact("mmPerMetre", MM_PER_METRE, Map3DSeatContractUnit.MM),
        exact("fixedUnitScale", FIXED_UNIT_SCALE, Map3DSeatContractUnit.COUNT),
        exact("fullCircleDecideg", FULL_CIRCLE_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        exact("halfCircleDecideg", HALF_CIRCLE_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        exact("quarterCircleDecideg", QUARTER_CIRCLE_DECIDEG, Map3DSeatContractUnit.DECIDEG),
        tuned("minValidSegmentLengthMm", MIN_VALID_SEGMENT_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("maxValidSegmentLengthMm", MAX_VALID_SEGMENT_LENGTH_MM, Map3DSeatContractUnit.MM),
        tuned("maxWorldCoordMm", MAX_WORLD_COORD_MM, Map3DSeatContractUnit.MM),
    )

    /** The constants still to be verified visually on a device. */
    val pendingConstants: List<Map3DSeatContractConstant>
        get() = CONSTANTS.filter { it.provenance == Map3DSeatContractProvenance.GAME_DEFAULT }

    // The twelve situations

    val SCENARIOS: List<Map3DSeatScenario> = listOf(
        Map3DSeatScenario(
            id = "S01", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "台北都會區通勤電聯車縱向長條窗位",
            titleEn = "Taipei metro 20 m longitudinal bench window bays",
            layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
            focus = Map3DSeatCaseFocus.SEAT_LAYOUT, caseIDs = listOf("V01"),
        ),
        Map3DSeatScenario(
            id = "S02", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "城際特急 2+2 與高速鐵路寬體 3+2 座椅推導",
            titleEn = "Intercity express 2+2 and wide-body high-speed 3+2 seat derivation",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.SEAT_LAYOUT, caseIDs = listOf("V02", "V03"),
        ),
        Map3DSeatScenario(
            id = "S03", region = Map3DSeatScenarioRegion.JAPAN,
            titleZh = "區域對坐車廂與無效編組邊界防禦",
            titleEn = "Regional transverse car and invalid consist boundary clamping",
            layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            focus = Map3DSeatCaseFocus.SEAT_LAYOUT, caseIDs = listOf("V04"),
        ),
        Map3DSeatScenario(
            id = "S04", region = Map3DSeatScenarioRegion.HONG_KONG,
            titleZh = "香港都會線尖峰滿載 90% 封頂與保底空位",
            titleEn = "Hong Kong metro peak crush-load 90% cap and guaranteed vacant seat",
            layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
            focus = Map3DSeatCaseFocus.OCCUPANCY, caseIDs = listOf("V05", "V06"),
        ),
        Map3DSeatScenario(
            id = "S05", region = Map3DSeatScenarioRegion.JAPAN,
            titleZh = "日本 16 節高速列車跨站確定性占位",
            titleEn = "Japanese 16-car high-speed deterministic occupancy across stops",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.OCCUPANCY, caseIDs = listOf("V07"),
        ),
        Map3DSeatScenario(
            id = "S06", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "區域對坐車廂折返順逆向推薦換位",
            titleEn = "Regional box-seat turnaround forward-facing recommendation",
            layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            focus = Map3DSeatCaseFocus.OCCUPANCY, caseIDs = listOf("V08"),
        ),
        Map3DSeatScenario(
            id = "S07", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "南迴線太平洋靠海側與跨河橋雙側排除",
            titleEn = "South-Link Pacific ocean hint and dual-water bridge exclusion",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.SCENIC_HINT, caseIDs = listOf("V09", "V10"),
        ),
        Map3DSeatScenario(
            id = "S08", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "西海岸傍晚靠海夕陽與折返車側映射",
            titleEn = "West-coast evening ocean-and-sunset side mapping on reversal",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.SCENIC_HINT, caseIDs = listOf("V11"),
        ),
        Map3DSeatScenario(
            id = "S09", region = Map3DSeatScenarioRegion.JAPAN,
            titleZh = "急彎逐節車廂姿態貼窗與終點折返翻轉",
            titleEn = "Curved per-car segment window tracking and terminus reversal",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.SEAT_POSE, caseIDs = listOf("V12", "V13"),
        ),
        Map3DSeatScenario(
            id = "S10", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "非四軌直線退回與越界車廂座號夾緊",
            titleEn = "Straight-line fallback with out-of-range car and seat clamping",
            layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
            focus = Map3DSeatCaseFocus.SEAT_POSE, caseIDs = listOf("V14"),
        ),
        Map3DSeatScenario(
            id = "S11", region = Map3DSeatScenarioRegion.TAIWAN,
            titleZh = "隧道洞內保持與退化零長車廂段防禦",
            titleEn = "Tunnel bore retention and degenerate zero-length segment fallback",
            layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
            focus = Map3DSeatCaseFocus.SEAT_POSE, caseIDs = listOf("V15"),
        ),
        Map3DSeatScenario(
            id = "S12", region = Map3DSeatScenarioRegion.HONG_KONG,
            titleZh = "都會高架坡道長條椅三維世界座標投影",
            titleEn = "Elevated-grade urban commuter bench 3D world projection",
            layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
            focus = Map3DSeatCaseFocus.SEAT_POSE, caseIDs = listOf("V16"),
        ),
    )

    // The sixteen worked cases

    val CASES: List<Map3DPassengerWindowSeatCase> = listOf(
        Map3DPassengerWindowSeatCase(
            id = "V01", scenarioID = "S01",
            input = Map3DSeatLayoutInput(
                layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL, carCount = 6L, carLengthMm = 20_000L,
                carWidthMm = 2_900L, carGapMm = 600L, isReversed = false, seatsAlignedToTravel = false,
            ),
            expectedLine = "V01 layout kind=commuterLongitudinal fmt=longitudinalBench cars=6 len=20000 wid=2900 gap=600 bays=4 seats=8 total=48 cols=L/R trainLen=123000 across=1590 seatLat=1030 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V02", scenarioID = "S02",
            input = Map3DSeatLayoutInput(
                layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED, carCount = 12L, carLengthMm = 20_000L,
                carWidthMm = 2_900L, carGapMm = 600L, isReversed = false, seatsAlignedToTravel = true,
            ),
            expectedLine = "V02 layout kind=expressReserved fmt=reserved2x2 cars=12 len=20000 wid=2900 gap=600 bays=14 seats=28 total=336 cols=A/D trainLen=246600 across=1590 seatLat=1030 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V03", scenarioID = "S02",
            input = Map3DSeatLayoutInput(
                layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED, carCount = 12L, carLengthMm = 25_000L,
                carWidthMm = 3_380L, carGapMm = 600L, isReversed = false, seatsAlignedToTravel = true,
            ),
            expectedLine = "V03 layout kind=expressReserved fmt=reserved3x2 cars=12 len=25000 wid=3380 gap=600 bays=16 seats=32 total=384 cols=A/E trainLen=306600 across=1830 seatLat=1270 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V04", scenarioID = "S03",
            input = Map3DSeatLayoutInput(
                layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE, carCount = 0L, carLengthMm = 3_000L,
                carWidthMm = 1_500L, carGapMm = -400L, isReversed = false, seatsAlignedToTravel = false,
            ),
            expectedLine = "V04 layout kind=regionalTransverse fmt=transverse2x2 cars=1 len=8000 wid=2200 gap=0 bays=4 seats=8 total=8 cols=A/D trainLen=8000 across=1240 seatLat=680 clamped=true",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V05", scenarioID = "S04",
            input = Map3DSeatOccupancyInput(
                trainSeed = 2_064uL, stopSequenceIndex = 3L, layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
                carCount = 8L, carIndex = 2L, carLengthMm = 20_000L, carWidthMm = 2_900L,
                loadPermille = 1_000L, isReversed = false, seatsAlignedToTravel = false,
            ),
            expectedLine = "V05 occupancy car=2 travelCar=2 bays=4 effLoad=900 occ=3,3 vac=1,1 mask=e,e rec=L1",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V06", scenarioID = "S04",
            input = Map3DSeatOccupancyInput(
                trainSeed = 2_064uL, stopSequenceIndex = 3L, layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
                carCount = 8L, carIndex = 2L, carLengthMm = 20_000L, carWidthMm = 2_900L,
                loadPermille = 0L, isReversed = false, seatsAlignedToTravel = false,
            ),
            expectedLine = "V06 occupancy car=2 travelCar=2 bays=4 effLoad=0 occ=0,0 vac=4,4 mask=0,0 rec=L2",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V07", scenarioID = "S05",
            input = Map3DSeatOccupancyInput(
                trainSeed = 700_016uL, stopSequenceIndex = 5L, layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                carCount = 16L, carIndex = 15L, carLengthMm = 25_000L, carWidthMm = 3_380L,
                loadPermille = 950L, isReversed = false, seatsAlignedToTravel = true,
            ),
            expectedLine = "V07 occupancy car=15 travelCar=15 bays=16 effLoad=900 occ=14,14 vac=2,2 mask=b7ff,fff3 rec=12A",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V08", scenarioID = "S06",
            input = Map3DSeatOccupancyInput(
                trainSeed = 80_223uL, stopSequenceIndex = 2L, layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
                carCount = 4L, carIndex = 1L, carLengthMm = 20_000L, carWidthMm = 2_900L,
                loadPermille = 650L, isReversed = true, seatsAlignedToTravel = false,
            ),
            expectedLine = "V08 occupancy car=1 travelCar=2 bays=10 effLoad=650 occ=6,6 vac=4,4 mask=bd,3d1 rec=6D",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V09", scenarioID = "S07",
            input = Map3DScenicHintInput(
                leftWaterSharePermille = 820L, rightWaterSharePermille = 120L,
                sunElevationDecideg = null, sunRelativeBearingDecideg = null, isReversed = false,
            ),
            expectedLine = "V09 scenic travel=ocean,none car=ocean,none rev=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V10", scenarioID = "S07",
            input = Map3DScenicHintInput(
                leftWaterSharePermille = 750L, rightWaterSharePermille = 650L,
                sunElevationDecideg = 250L, sunRelativeBearingDecideg = 900L, isReversed = false,
            ),
            expectedLine = "V10 scenic travel=none,none car=none,none rev=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V11", scenarioID = "S08",
            input = Map3DScenicHintInput(
                leftWaterSharePermille = 100L, rightWaterSharePermille = 800L,
                sunElevationDecideg = 90L, sunRelativeBearingDecideg = 850L, isReversed = true,
            ),
            expectedLine = "V11 scenic travel=none,oceanAndSunset car=oceanAndSunset,none rev=true",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V12", scenarioID = "S09",
            input = Map3DPassengerWindowSeatInput(
                trainSeed = 30_001uL, stopSequenceIndex = 1L, carCount = 4L, layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                carLengthMm = 20_000L, carWidthMm = 2_900L, carGapMm = 600L, loadPermille = 500L,
                isReversed = false, seatsAlignedToTravel = true,
                leftWaterSharePermille = 760L, rightWaterSharePermille = 120L,
                sunElevationDecideg = 120L, sunRelativeBearingDecideg = -900L,
                selection = Map3DPassengerWindowSeatSelection(carIndex = 3L, bayIndex = 0L, side = Map3DWindowSide.LEFT),
                carSegments = listOf(
                    Map3DCarSegmentMm(frontXMm = 0L, frontYMm = 0L, frontZMm = -10_000L, backXMm = 0L, backYMm = 0L, backZMm = 10_000L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = 0L, frontYMm = 0L, frontZMm = 10_600L, backXMm = -10_000L, backYMm = 0L, backZMm = 27_920L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = -10_300L, frontYMm = 0L, frontZMm = 28_440L, backXMm = -27_620L, backYMm = 0L, backZMm = 38_440L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = -28_220L, frontYMm = 0L, frontZMm = 38_440L, backXMm = -48_220L, backYMm = 0L, backZMm = 38_440L, inTunnel = false),
                ),
                fallbackTrainMiddleMm = Map3DPointMm(xMm = 0L, yMm = 0L, zMm = 0L),
                fallbackHeadingDecideg = 0L, fallbackInTunnel = false,
            ),
            expectedLine = "V12 pose sel=3:0:left travelCar=3 winSide=left code=1A face=forwardFacing hint=oceanAndSunset occ=true fb=1:left rec=8A src=carSegment tun=false aheadTrain=-24075 aheadCar=6825 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=0 locSeat=6825,1030,1550 wSeat=-31395,1550,37410 wEye=-31395,2000,36850 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V13", scenarioID = "S09",
            input = Map3DPassengerWindowSeatInput(
                trainSeed = 30_001uL, stopSequenceIndex = 2L, carCount = 4L, layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                carLengthMm = 20_000L, carWidthMm = 2_900L, carGapMm = 600L, loadPermille = 500L,
                isReversed = true, seatsAlignedToTravel = false,
                leftWaterSharePermille = 120L, rightWaterSharePermille = 760L,
                sunElevationDecideg = 120L, sunRelativeBearingDecideg = 900L,
                selection = Map3DPassengerWindowSeatSelection(carIndex = 0L, bayIndex = 0L, side = Map3DWindowSide.LEFT),
                carSegments = listOf(
                    Map3DCarSegmentMm(frontXMm = 0L, frontYMm = 0L, frontZMm = -10_000L, backXMm = 0L, backYMm = 0L, backZMm = 10_000L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = 0L, frontYMm = 0L, frontZMm = 10_600L, backXMm = -10_000L, backYMm = 0L, backZMm = 27_920L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = -10_300L, frontYMm = 0L, frontZMm = 28_440L, backXMm = -27_620L, backYMm = 0L, backZMm = 38_440L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = -28_220L, frontYMm = 0L, frontZMm = 38_440L, backXMm = -48_220L, backYMm = 0L, backZMm = 38_440L, inTunnel = false),
                ),
                fallbackTrainMiddleMm = Map3DPointMm(xMm = 0L, yMm = 0L, zMm = 0L),
                fallbackHeadingDecideg = 0L, fallbackInTunnel = false,
            ),
            expectedLine = "V13 pose sel=0:0:left travelCar=3 winSide=right code=1A face=backwardFacing hint=oceanAndSunset occ=true fb=1:left rec=7A src=carSegment tun=false aheadTrain=-37725 aheadCar=-6825 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=1800 locSeat=6825,1030,1550 wSeat=-45045,1550,39470 wEye=-45045,2000,40030 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V14", scenarioID = "S10",
            input = Map3DPassengerWindowSeatInput(
                trainSeed = 5_008uL, stopSequenceIndex = 0L, carCount = 4L, layout = Map3DPassengerSeatLayout.REGIONAL_TRANSVERSE,
                carLengthMm = 20_000L, carWidthMm = 2_900L, carGapMm = 600L, loadPermille = 400L,
                isReversed = false, seatsAlignedToTravel = false,
                leftWaterSharePermille = 0L, rightWaterSharePermille = 0L,
                sunElevationDecideg = null, sunRelativeBearingDecideg = null,
                selection = Map3DPassengerWindowSeatSelection(carIndex = 99L, bayIndex = -5L, side = Map3DWindowSide.RIGHT),
                carSegments = emptyList(),
                fallbackTrainMiddleMm = Map3DPointMm(xMm = 100_000L, yMm = 5_000L, zMm = -200_000L),
                fallbackHeadingDecideg = 1_350L, fallbackInTunnel = false,
            ),
            expectedLine = "V14 pose sel=3:0:right travelCar=3 winSide=right code=1D face=forwardFacing hint=none occ=true fb=1:right rec=5A src=trainMiddleFallback tun=false aheadTrain=-24150 aheadCar=6750 across=1590 eyeH=2000 lookDown=20 carHdg=1350 lookHdg=2250 locSeat=6750,-1030,1550 wSeat=82196,6550,-216348 wEye=81800,7000,-215952 clamped=true",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V15", scenarioID = "S11",
            input = Map3DPassengerWindowSeatInput(
                trainSeed = 9_999uL, stopSequenceIndex = 4L, carCount = 2L, layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                carLengthMm = 20_000L, carWidthMm = 2_900L, carGapMm = 600L, loadPermille = 1_000L,
                isReversed = false, seatsAlignedToTravel = true,
                leftWaterSharePermille = 0L, rightWaterSharePermille = 0L,
                sunElevationDecideg = null, sunRelativeBearingDecideg = null,
                selection = Map3DPassengerWindowSeatSelection(carIndex = 0L, bayIndex = 6L, side = Map3DWindowSide.LEFT),
                carSegments = listOf(
                    Map3DCarSegmentMm(frontXMm = 50_000L, frontYMm = 0L, frontZMm = 50_000L, backXMm = 50_000L, backYMm = 0L, backZMm = 50_000L, inTunnel = false),
                    Map3DCarSegmentMm(frontXMm = 50_000L, frontYMm = 0L, frontZMm = 50_600L, backXMm = 50_000L, backYMm = 0L, backZMm = 70_600L, inTunnel = true),
                ),
                fallbackTrainMiddleMm = Map3DPointMm(xMm = 50_000L, yMm = 0L, zMm = 60_000L),
                fallbackHeadingDecideg = 0L, fallbackInTunnel = true,
            ),
            expectedLine = "V15 pose sel=0:6:left travelCar=0 winSide=left code=7A face=forwardFacing hint=none occ=true fb=10:left rec=11A src=trainMiddleFallback tun=true aheadTrain=10825 aheadCar=525 across=1590 eyeH=2000 lookDown=20 carHdg=0 lookHdg=2700 locSeat=525,1030,1550 wSeat=48970,1550,49175 wEye=48410,2000,49175 clamped=false",
        ),
        Map3DPassengerWindowSeatCase(
            id = "V16", scenarioID = "S12",
            input = Map3DPassengerWindowSeatInput(
                trainSeed = 852_001uL, stopSequenceIndex = 7L, carCount = 1L, layout = Map3DPassengerSeatLayout.COMMUTER_LONGITUDINAL,
                carLengthMm = 20_000L, carWidthMm = 2_900L, carGapMm = 600L, loadPermille = 750L,
                isReversed = false, seatsAlignedToTravel = false,
                leftWaterSharePermille = 700L, rightWaterSharePermille = 200L,
                sunElevationDecideg = 150L, sunRelativeBearingDecideg = -1_050L,
                selection = Map3DPassengerWindowSeatSelection(carIndex = 0L, bayIndex = 1L, side = Map3DWindowSide.LEFT),
                carSegments = listOf(
                    Map3DCarSegmentMm(frontXMm = 20_000L, frontYMm = 12_600L, frontZMm = 0L, backXMm = 0L, backYMm = 12_000L, backZMm = 0L, inTunnel = false),
                ),
                fallbackTrainMiddleMm = Map3DPointMm(xMm = 0L, yMm = 0L, zMm = 0L),
                fallbackHeadingDecideg = 0L, fallbackInTunnel = false,
            ),
            expectedLine = "V16 pose sel=0:1:left travelCar=0 winSide=left code=L2 face=sideFacing hint=oceanAndSunset occ=false fb=1:left rec=L2 src=carSegment tun=false aheadTrain=2000 aheadCar=2000 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=0 locSeat=2000,1030,1550 wSeat=11999,13909,-1030 wEye=11999,14359,-1590 clamped=false",
        ),
    )

    /**
     * What is wrong with the registry; empty when every invariant holds.
     * Tables are arguments only so that unit tests can hand over broken ones.
     */
    fun problems(
        constants: List<Map3DSeatContractConstant> = CONSTANTS,
        scenarios: List<Map3DSeatScenario> = SCENARIOS,
        cases: List<Map3DPassengerWindowSeatCase> = CASES,
        sinTable: List<Long> = SIN_MILLIONTHS,
        tanTable: List<Long> = TAN_MILLIONTHS,
    ): List<String> {
        val found = mutableListOf<String>()
        if (DEFAULT_WINDOW_EYE_ACROSS_MM != DEFAULT_CAR_WIDTH_MM / 2 + WINDOW_BODY_CLEARANCE_MM) {
            found += "defaultWindowEyeAcrossMm is not defaultCarWidthMm / 2 + windowBodyClearanceMm"
        }
        if (HALF_CIRCLE_DECIDEG * 2 != FULL_CIRCLE_DECIDEG || QUARTER_CIRCLE_DECIDEG * 4 != FULL_CIRCLE_DECIDEG) {
            found += "the circle constants do not agree"
        }
        if (!(MIN_CAR_COUNT == 1L && MIN_CAR_COUNT < MAX_CAR_COUNT)) {
            found += "car count bounds are not 1 ..< maxCarCount"
        }
        if (!(MIN_CAR_LENGTH_MM < DEFAULT_CAR_LENGTH_MM && DEFAULT_CAR_LENGTH_MM < HIGH_SPEED_CAR_LENGTH_MM && HIGH_SPEED_CAR_LENGTH_MM <= MAX_CAR_LENGTH_MM)) {
            found += "car length bounds out of order"
        }
        if (!(MIN_CAR_WIDTH_MM < DEFAULT_CAR_WIDTH_MM && DEFAULT_CAR_WIDTH_MM < WIDE_BODY_WIDTH_THRESHOLD_MM && WIDE_BODY_WIDTH_THRESHOLD_MM < MAX_CAR_WIDTH_MM)) {
            found += "car width bounds out of order"
        }
        if (!(MIN_CAR_GAP_MM == 0L && MIN_CAR_GAP_MM <= DEFAULT_CAR_GAP_MM && DEFAULT_CAR_GAP_MM <= MAX_CAR_GAP_MM)) {
            found += "car gap bounds out of order"
        }
        if (!(MAX_OCCUPANCY_PERMILLE > 0L && MAX_OCCUPANCY_PERMILLE < PERMILLE_SCALE && MIN_VACANT_SEATS_PER_SIDE >= 1L)) {
            found += "occupancy cap or vacancy floor invalid"
        }
        if (OCEAN_MIN_WATER_SHARE_PERMILLE - OCEAN_MAX_OPPOSITE_WATER_SHARE_PERMILLE < OCEAN_MIN_LEAD_PERMILLE) {
            found += "ocean water share thresholds do not enforce lead margin"
        }
        if (!(SUNSET_MIN_ELEVATION_DECIDEG < SUNSET_MAX_ELEVATION_DECIDEG &&
                SUNSET_MIN_ABS_BEARING_DECIDEG < SUNSET_MAX_ABS_BEARING_DECIDEG &&
                SUNSET_MAX_ABS_BEARING_DECIDEG < HALF_CIRCLE_DECIDEG)
        ) {
            found += "sunset angle bounds out of order"
        }
        if (!(MIN_VALID_SEGMENT_LENGTH_MM > 0L && MIN_VALID_SEGMENT_LENGTH_MM < MAX_VALID_SEGMENT_LENGTH_MM && MAX_VALID_SEGMENT_LENGTH_MM < MAX_WORLD_COORD_MM)) {
            found += "segment length bounds out of order"
        }
        if (sinTable.size != 91 || sinTable.firstOrNull() != 0L || sinTable.lastOrNull() != FIXED_UNIT_SCALE) {
            found += "sinMillionths table malformed"
        }
        if (tanTable.size != 46 || tanTable.firstOrNull() != 0L || tanTable.lastOrNull() != FIXED_UNIT_SCALE) {
            found += "tanMillionths table malformed"
        }
        for (layout in Map3DPassengerSeatLayout.entries) {
            if (!(minBaysPerSide(layout) >= 2L && minBaysPerSide(layout) <= maxBaysPerSide(layout))) {
                found += "${layout.rawValue} bay bounds invalid"
            }
            if (bayPitchMm(layout) <= 0L || endVestibuleMm(layout) <= 0L) {
                found += "${layout.rawValue} pitch or vestibule non-positive"
            }
        }
        val names = mutableSetOf<String>()
        for (constant in constants) {
            if (!names.add(constant.name)) found += "constant ${constant.name} listed twice"
        }
        if (scenarios.size != 12) found += "${scenarios.size} scenarios, not 12"
        if (cases.size != 16) found += "${cases.size} cases, not 16"
        if (scenarios.map { it.id }.toSet().size != scenarios.size) found += "duplicate scenario id"
        if (cases.map { it.id }.toSet().size != cases.size) found += "duplicate case id"
        if (scenarios.map { it.region }.toSet() != Map3DSeatScenarioRegion.entries.toSet()) found += "a region has no scenario"
        if (scenarios.map { it.focus }.toSet() != Map3DSeatCaseFocus.entries.toSet()) found += "a focus has no scenario"
        if (scenarios.map { it.layout }.toSet() != Map3DPassengerSeatLayout.entries.toSet()) found += "a layout has no scenario"
        for ((index, item) in cases.withIndex()) {
            val id = "V" + "${index + 1}".padStart(2, '0')
            if (item.id != id) found += "case ${index + 1} is ${item.id}, not $id"
            if (!item.expectedLine.startsWith(item.id + " ")) found += "${item.id} line does not start with its id"
            val scenario = scenarios.firstOrNull { it.id == item.scenarioID }
            if (scenario == null) {
                found += "${item.id} names unknown scenario ${item.scenarioID}"
                continue
            }
            if (item.id !in scenario.caseIDs) found += "${scenario.id} does not list ${item.id}"
            if (scenario.focus != item.input.focus) found += "${item.id} runs another rule than ${scenario.id}"
        }
        for (scenario in scenarios) {
            if (scenario.caseIDs.isEmpty()) found += "${scenario.id} has no case"
            for (caseID in scenario.caseIDs) {
                if (cases.none { it.id == caseID && it.scenarioID == scenario.id }) {
                    found += "${scenario.id} lists $caseID, which is not its case"
                }
            }
        }
        return found
    }
}
