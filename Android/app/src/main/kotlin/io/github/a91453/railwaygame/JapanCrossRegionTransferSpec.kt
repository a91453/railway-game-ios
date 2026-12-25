package io.github.a91453.railwaygame

/*
 * Decision 2100: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/JapanCrossRegionTransferSpec.swift (decision 1511,
 * JAPAN-CROSS-REGION-TRANSFER-TIMETABLE-SPEC).
 *
 * The transfer side of Japan's three big metropolitan areas (Tokyo, Nagoya,
 * Kansai), as data: nine interchange hubs and the walk between each pair of
 * lines there (with a peak crowding penalty and a step-free extra), which
 * trains may be held for a late connection and for how long, the transfer
 * discounts and through-running deductions between operators, twelve
 * real-world transfer scenarios and sixteen standard cases whose expected
 * results are pinned character for character.
 *
 * Whole numbers only (64-bit `Long`, matching Swift's 64-bit `Int`, for yen,
 * seconds, metres and per-mille): zero floating-point numbers, zero
 * Android/Filament dependencies, nothing touches GameCore or saves. The engine
 * is in JapanCrossRegionTransferEngine.kt.
 */

// MARK: - Areas, hubs and transfer types

/** The three metropolitan areas the hubs belong to. */
enum class JapanCrossRegionMetroArea(val rawValue: String) {
    TOKYO("tokyo"),
    NAGOYA("nagoya"),
    KANSAI("kansai"),
}

/** How a passenger gets from one line to the other at a hub. */
enum class JapanCrossRegionTransferType(val rawValue: String) {
    /**
     * Inside one paid area, across a platform or to a neighbouring one
     * (no ticket gate on the way).
     */
    SAME_OPERATOR_CROSS_PLATFORM("sameOperatorCrossPlatform"),

    /**
     * From the Shinkansen through its transfer gate to a conventional line
     * of the same station.
     */
    SHINKANSEN_TO_CONVENTIONAL_GATE("shinkansenToConventionalGate"),

    /**
     * Out of one operator's gates and into another's, mostly at street or
     * concourse level.
     */
    DIFFERENT_OPERATOR_WALK("differentOperatorWalk"),

    /** A long walk through an underground complex (stairs, passages). */
    UNDERGROUND_COMPLEX_WALK("undergroundComplexWalk"),
}

/** The range a link of a transfer type must keep, in seconds. */
data class JapanCrossRegionTransferTypeBounds(
    val type: JapanCrossRegionTransferType,
    val minTransferFloorSec: Long,
    val minTransferCeilingSec: Long,
    val maxPeakPenaltySec: Long,
    val minAccessibleExtraSec: Long,
    val maxAccessibleExtraSec: Long,
)

/** An interchange hub. */
data class JapanCrossRegionHub(
    val id: String,
    val metroArea: JapanCrossRegionMetroArea,
    val nameJa: String,
    /** Whether the Tokaido or Sanyo Shinkansen stops here. */
    val shinkansenHub: Boolean,
)

/** The walk between two lines at a hub; the same seconds both ways. */
data class JapanCrossRegionTransferLink(
    val id: String,
    val hubID: String,
    val fromLine: String,
    val fromOperator: String,
    val toLine: String,
    val toOperator: String,
    val type: JapanCrossRegionTransferType,
    val minTransferSec: Long,
    val peakPenaltySec: Long,
    val accessibleExtraSec: Long,
)

// MARK: - Holding a train for a connection

/**
 * The kind of train a late passenger wants to catch, which decides
 * whether it may wait.
 */
enum class JapanCrossRegionHoldClass(val rawValue: String) {
    /** Tokaido and Sanyo Nozomi and Hikari: a dense timetable, never held. */
    HIGH_DENSITY_SHINKANSEN("highDensityShinkansen"),

    /** Yamanote, Osaka Loop and other high-frequency city loops: never held. */
    METROPOLITAN_LOOP("metropolitanLoop"),

    /** A private railway's or subway's ordinary commuter train: never held. */
    URBAN_COMMUTER("urbanCommuter"),

    /** A conventional-line limited express across regions. */
    CROSS_REGION_LIMITED_EXPRESS("crossRegionLimitedExpress"),

    /** A regional trunk line's local with a sparse timetable. */
    REGIONAL_TRUNK("regionalTrunk"),

    /** The last train of the night. */
    LAST_TRAIN("lastTrain"),
}

/** How long a train of a class may be held; 0 means never. */
data class JapanCrossRegionHoldRule(
    val holdClass: JapanCrossRegionHoldClass,
    val maxHoldSec: Long,
)

// MARK: - Fares between operators

/** How a cross-region journey is fared. */
enum class JapanCrossRegionFareKind(val rawValue: String) {
    /**
     * One JR ticket over the through kilometres (any JR companies), with
     * the Shinkansen and limited express charges, and any connecting
     * non-JR leg added at its own fare.
     */
    JR_THROUGH_TICKET("jrThroughTicket"),

    /**
     * An IC card over several operators: each operator's own fare, less
     * the transfer discounts between them.
     */
    IC_MULTI_OPERATOR("icMultiOperator"),

    /**
     * A train that runs through from one operator's line onto another's:
     * each operator's own fare, less the duplicated starting fare.
     */
    PHYSICAL_THROUGH_RUNNING("physicalThroughRunning"),
}

/** What a leg is in a fare. */
enum class JapanCrossRegionLegRole(val rawValue: String) {
    JR_CONVENTIONAL("jrConventional"),
    JR_LIMITED_EXPRESS("jrLimitedExpress"),
    JR_SHINKANSEN("jrShinkansen"),
    OTHER_OPERATOR("otherOperator"),
}

/**
 * One leg of a journey. `fareJPY` is the operator's own fare for the leg
 * (0 for a JR leg of a JR through ticket, which is fared as a whole).
 */
data class JapanCrossRegionFareLeg(
    val operatorID: String,
    val lineID: String,
    val role: JapanCrossRegionLegRole,
    val distanceM: Long,
    val fareJPY: Long,
)

/** The transfer discount between two operators on an IC card (either way round). */
data class JapanCrossRegionTransferDiscountRule(
    val operatorA: String,
    val operatorB: String,
    val discountJPY: Long,
)

/**
 * Two lines a train runs through between, and the duplicated starting
 * fare taken off a through journey (either way round).
 */
data class JapanCrossRegionThroughRunningRule(
    val id: String,
    val lineA: String,
    val operatorA: String,
    val lineB: String,
    val operatorB: String,
    val duplicateBaseDeductionJPY: Long,
)

// MARK: - Requests

/**
 * A connection at a hub: the arriving train's times, the train the
 * passenger wants and the one after it.
 */
data class JapanCrossRegionConnectionRequest(
    val hubID: String,
    val linkID: String,
    val scheduledArrivalSec: Long,
    val actualArrivalSec: Long,
    val scheduledDepartureSec: Long,
    /** The next departure of the same service; `null` after the last train. */
    val nextDepartureSec: Long?,
    val outboundClass: JapanCrossRegionHoldClass,
    val peak: Boolean,
    val accessible: Boolean,
)

/** A journey to fare and settle between operators. */
data class JapanCrossRegionFareRequest(
    val hubID: String,
    val kind: JapanCrossRegionFareKind,
    val legs: List<JapanCrossRegionFareLeg>,
    /** The JR base fare over the through kilometres (JR through ticket only). */
    val baseFareJPY: Long,
    val shinkansenExpressJPY: Long,
    val conventionalExpressJPY: Long,
    /**
     * The passenger changes from the Shinkansen to the limited express on
     * the same day (the connection discount's condition).
     */
    val sameDayTransfer: Boolean,
)

/** One standard case's input. */
sealed class JapanCrossRegionCaseInput {
    data class Connection(val request: JapanCrossRegionConnectionRequest) : JapanCrossRegionCaseInput()
    data class Fare(val request: JapanCrossRegionFareRequest) : JapanCrossRegionCaseInput()
}

/**
 * A standard case: its input and its expected result's signature
 * ([JapanCrossRegionTransferEngine.signature]), character for character.
 */
data class JapanCrossRegionStandardCase(
    val id: String,
    val scenarioID: String,
    val input: JapanCrossRegionCaseInput,
    val expected: String,
)

/** A real-world transfer scenario and the cases that play it. */
data class JapanCrossRegionScenario(
    val id: String,
    val titleJa: String,
    val hubIDs: List<String>,
    val caseIDs: List<String>,
)

// MARK: - Provenance

/** Where a value comes from. */
enum class JapanCrossRegionProvenance(val rawValue: String) {
    /** A published rule or fact of Japan's railways. */
    PUBLIC_RAILWAY_FACT("publicRailwayFact"),

    /** Exact integer arithmetic. */
    EXACT_MATH("exactMath"),

    /** The game's own simplification, still to be checked against a source. */
    GAME_DEFAULT("gameDefault"),
}

data class JapanCrossRegionProvenanceItem(
    val key: String,
    val provenance: JapanCrossRegionProvenance,
    val note: String,
)

// MARK: - Constants

object JapanCrossRegionTransferConstants {
    /** A connection with at least this margin is comfortable. */
    const val COMFORTABLE_MARGIN_SEC: Long = 180L

    /** The longest a train may be held, whatever its class. */
    const val MAX_HOLD_CAP_SEC: Long = 300L

    /** Times are seconds after the operating day's midnight, up to 48 hours. */
    const val MAX_TIME_SEC: Long = 172_800L

    /** JR ticket fares and charges are in units of 10 yen. */
    const val YEN_ROUNDING_UNIT: Long = 10L

    /** The limited express charge's connection discount, per mille. */
    const val CONNECTION_DISCOUNT_PERMILLE: Long = 500L

    const val PERMILLE_DENOMINATOR: Long = 1_000L

    /** No transfer discount between two operators exceeds this. */
    const val MAX_TRANSFER_DISCOUNT_JPY: Long = 100L

    /** Any single amount of a request. */
    const val MAX_AMOUNT_JPY: Long = 1_000_000L

    /** Any single leg. */
    const val MAX_LEG_DISTANCE_M: Long = 2_000_000L

    const val MAX_LEGS: Int = 8
}

// MARK: - Registry

object JapanCrossRegionTransferRegistry {
    val typeBounds: List<JapanCrossRegionTransferTypeBounds> = listOf(
        JapanCrossRegionTransferTypeBounds(
            type = JapanCrossRegionTransferType.SAME_OPERATOR_CROSS_PLATFORM,
            minTransferFloorSec = 60L,
            minTransferCeilingSec = 240L,
            maxPeakPenaltySec = 120L,
            minAccessibleExtraSec = 60L,
            maxAccessibleExtraSec = 240L,
        ),
        JapanCrossRegionTransferTypeBounds(
            type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE,
            minTransferFloorSec = 240L,
            minTransferCeilingSec = 600L,
            maxPeakPenaltySec = 180L,
            minAccessibleExtraSec = 120L,
            maxAccessibleExtraSec = 360L,
        ),
        JapanCrossRegionTransferTypeBounds(
            type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK,
            minTransferFloorSec = 180L,
            minTransferCeilingSec = 600L,
            maxPeakPenaltySec = 240L,
            minAccessibleExtraSec = 120L,
            maxAccessibleExtraSec = 360L,
        ),
        JapanCrossRegionTransferTypeBounds(
            type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK,
            minTransferFloorSec = 300L,
            minTransferCeilingSec = 900L,
            maxPeakPenaltySec = 240L,
            minAccessibleExtraSec = 180L,
            maxAccessibleExtraSec = 480L,
        ),
    )

    val hubs: List<JapanCrossRegionHub> = listOf(
        JapanCrossRegionHub(id = "tokyo", metroArea = JapanCrossRegionMetroArea.TOKYO, nameJa = "東京", shinkansenHub = true),
        JapanCrossRegionHub(id = "shinagawa", metroArea = JapanCrossRegionMetroArea.TOKYO, nameJa = "品川", shinkansenHub = true),
        JapanCrossRegionHub(id = "shin-yokohama", metroArea = JapanCrossRegionMetroArea.TOKYO, nameJa = "新横浜", shinkansenHub = true),
        JapanCrossRegionHub(id = "nagoya", metroArea = JapanCrossRegionMetroArea.NAGOYA, nameJa = "名古屋", shinkansenHub = true),
        JapanCrossRegionHub(id = "kyoto", metroArea = JapanCrossRegionMetroArea.KANSAI, nameJa = "京都", shinkansenHub = true),
        JapanCrossRegionHub(id = "shin-osaka", metroArea = JapanCrossRegionMetroArea.KANSAI, nameJa = "新大阪", shinkansenHub = true),
        JapanCrossRegionHub(id = "osaka-umeda", metroArea = JapanCrossRegionMetroArea.KANSAI, nameJa = "大阪・梅田", shinkansenHub = false),
        JapanCrossRegionHub(id = "osaka-namba", metroArea = JapanCrossRegionMetroArea.KANSAI, nameJa = "大阪難波", shinkansenHub = false),
        JapanCrossRegionHub(id = "tennoji", metroArea = JapanCrossRegionMetroArea.KANSAI, nameJa = "天王寺", shinkansenHub = false),
    )

    val links: List<JapanCrossRegionTransferLink> = listOf(
        JapanCrossRegionTransferLink(id = "tokyo:sk-jy", hubID = "tokyo", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "yamanote", toOperator = "jreast", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 120L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "tokyo:sk-jc", hubID = "tokyo", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "chuo-rapid", toOperator = "jreast", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 360L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "tokyo:sk-je", hubID = "tokyo", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "keiyo", toOperator = "jreast", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 540L, peakPenaltySec = 120L, accessibleExtraSec = 300L),
        JapanCrossRegionTransferLink(id = "tokyo:jy-jk", hubID = "tokyo", fromLine = "yamanote", fromOperator = "jreast", toLine = "keihin-tohoku", toOperator = "jreast", type = JapanCrossRegionTransferType.SAME_OPERATOR_CROSS_PLATFORM, minTransferSec = 60L, peakPenaltySec = 30L, accessibleExtraSec = 120L),
        JapanCrossRegionTransferLink(id = "shinagawa:sk-jy", hubID = "shinagawa", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "yamanote", toOperator = "jreast", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 90L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "shinagawa:sk-kk", hubID = "shinagawa", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "keikyu-main", toOperator = "keikyu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 360L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "shin-yokohama:sk-jh", hubID = "shin-yokohama", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "yokohama", toOperator = "jreast", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 90L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "shin-yokohama:sk-st", hubID = "shin-yokohama", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "sotetsu-tokyu-shin-yokohama", toOperator = "sotetsu-tokyu", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "nagoya:sk-cj", hubID = "nagoya", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "jr-central-conventional", toOperator = "jrcentral", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 90L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "nagoya:sk-mt", hubID = "nagoya", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "meitetsu-nagoya-main", toOperator = "meitetsu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 480L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "nagoya:sk-kt", hubID = "nagoya", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "kintetsu-nagoya", toOperator = "kintetsu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 480L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "nagoya:sk-hs", hubID = "nagoya", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "higashiyama-sakura-dori", toOperator = "nagoya-subway", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "nagoya:sk-an", hubID = "nagoya", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "aonami", toOperator = "nagoya-rinkai", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "kyoto:sk-jw", hubID = "kyoto", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "jr-west-biwako-nara", toOperator = "jrwest", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 90L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "kyoto:sk-kt", hubID = "kyoto", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "kintetsu-kyoto", toOperator = "kintetsu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 360L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "kyoto:sk-ks", hubID = "kyoto", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "karasuma", toOperator = "kyoto-subway", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "shin-osaka:sk-sk", hubID = "shin-osaka", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "sanyo-shinkansen", toOperator = "jrwest", type = JapanCrossRegionTransferType.SAME_OPERATOR_CROSS_PLATFORM, minTransferSec = 240L, peakPenaltySec = 60L, accessibleExtraSec = 120L),
        JapanCrossRegionTransferLink(id = "shin-osaka:sk-ja", hubID = "shin-osaka", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "jr-kyoto-line", toOperator = "jrwest", type = JapanCrossRegionTransferType.SHINKANSEN_TO_CONVENTIONAL_GATE, minTransferSec = 300L, peakPenaltySec = 90L, accessibleExtraSec = 180L),
        JapanCrossRegionTransferLink(id = "shin-osaka:sk-m", hubID = "shin-osaka", fromLine = "tokaido-shinkansen", fromOperator = "jrcentral", toLine = "midosuji", toOperator = "osakametro", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "osaka-umeda:jr-hk", hubID = "osaka-umeda", fromLine = "jr-osaka", fromOperator = "jrwest", toLine = "hankyu-umeda", toOperator = "hankyu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 540L, peakPenaltySec = 180L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "osaka-umeda:jr-hs", hubID = "osaka-umeda", fromLine = "jr-osaka", fromOperator = "jrwest", toLine = "hanshin-main", toOperator = "hanshin", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 180L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "osaka-umeda:jr-m", hubID = "osaka-umeda", fromLine = "jr-osaka", fromOperator = "jrwest", toLine = "midosuji", toOperator = "osakametro", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 480L, peakPenaltySec = 180L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "osaka-namba:kt-hs", hubID = "osaka-namba", fromLine = "kintetsu-nara-namba", fromOperator = "kintetsu", toLine = "hanshin-namba", toOperator = "hanshin", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 180L, peakPenaltySec = 60L, accessibleExtraSec = 120L),
        JapanCrossRegionTransferLink(id = "osaka-namba:kt-m", hubID = "osaka-namba", fromLine = "kintetsu-nara-namba", fromOperator = "kintetsu", toLine = "midosuji", toOperator = "osakametro", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 180L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "tennoji:jr-m", hubID = "tennoji", fromLine = "osaka-loop", fromOperator = "jrwest", toLine = "midosuji", toOperator = "osakametro", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 360L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "tennoji:jr-t", hubID = "tennoji", fromLine = "osaka-loop", fromOperator = "jrwest", toLine = "tanimachi", toOperator = "osakametro", type = JapanCrossRegionTransferType.UNDERGROUND_COMPLEX_WALK, minTransferSec = 420L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "tennoji:jr-kt", hubID = "tennoji", fromLine = "osaka-loop", fromOperator = "jrwest", toLine = "kintetsu-minami-osaka", toOperator = "kintetsu", type = JapanCrossRegionTransferType.DIFFERENT_OPERATOR_WALK, minTransferSec = 300L, peakPenaltySec = 120L, accessibleExtraSec = 240L),
        JapanCrossRegionTransferLink(id = "tennoji:loop-hanwa", hubID = "tennoji", fromLine = "osaka-loop", fromOperator = "jrwest", toLine = "hanwa", toOperator = "jrwest", type = JapanCrossRegionTransferType.SAME_OPERATOR_CROSS_PLATFORM, minTransferSec = 180L, peakPenaltySec = 60L, accessibleExtraSec = 120L),
    )

    val holdRules: List<JapanCrossRegionHoldRule> = listOf(
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.HIGH_DENSITY_SHINKANSEN, maxHoldSec = 0L),
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.METROPOLITAN_LOOP, maxHoldSec = 0L),
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.URBAN_COMMUTER, maxHoldSec = 0L),
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS, maxHoldSec = 180L),
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.REGIONAL_TRUNK, maxHoldSec = 120L),
        JapanCrossRegionHoldRule(holdClass = JapanCrossRegionHoldClass.LAST_TRAIN, maxHoldSec = 300L),
    )

    val transferDiscountRules: List<JapanCrossRegionTransferDiscountRule> = listOf(
        JapanCrossRegionTransferDiscountRule(operatorA = "jrcentral", operatorB = "keikyu", discountJPY = 20L),
        JapanCrossRegionTransferDiscountRule(operatorA = "jrcentral", operatorB = "meitetsu", discountJPY = 20L),
        JapanCrossRegionTransferDiscountRule(operatorA = "jrcentral", operatorB = "nagoya-rinkai", discountJPY = 30L),
        JapanCrossRegionTransferDiscountRule(operatorA = "jrwest", operatorB = "hankyu", discountJPY = 50L),
        JapanCrossRegionTransferDiscountRule(operatorA = "jrwest", operatorB = "hanshin", discountJPY = 50L),
        JapanCrossRegionTransferDiscountRule(operatorA = "kintetsu", operatorB = "osakametro", discountJPY = 40L),
    )

    val throughRunningRules: List<JapanCrossRegionThroughRunningRule> = listOf(
        JapanCrossRegionThroughRunningRule(id = "kintetsu-hanshin-namba", lineA = "kintetsu-nara-namba", operatorA = "kintetsu", lineB = "hanshin-namba", operatorB = "hanshin", duplicateBaseDeductionJPY = 80L),
        JapanCrossRegionThroughRunningRule(id = "midosuji-kitakyu", lineA = "midosuji", operatorA = "osakametro", lineB = "kitakyu-namboku", operatorB = "kitakyu", duplicateBaseDeductionJPY = 60L),
        JapanCrossRegionThroughRunningRule(id = "karasuma-kintetsu-kyoto", lineA = "karasuma", operatorA = "kyoto-subway", lineB = "kintetsu-kyoto", operatorB = "kintetsu", duplicateBaseDeductionJPY = 60L),
        JapanCrossRegionThroughRunningRule(id = "yamanote-keihin-tohoku", lineA = "yamanote", operatorA = "jreast", lineB = "keihin-tohoku", operatorB = "jreast", duplicateBaseDeductionJPY = 150L),
    )

    val scenarios: List<JapanCrossRegionScenario> = listOf(
        JapanCrossRegionScenario(id = "S01-tokyo-shinkansen-yamanote", titleJa = "東京：新幹線轉山手線（平常與尖峰）", hubIDs = listOf("tokyo"), caseIDs = listOf("K01", "K02")),
        JapanCrossRegionScenario(id = "S02-tokyo-shinkansen-keiyo", titleJa = "東京：新幹線轉京葉線長步行誤接改班", hubIDs = listOf("tokyo"), caseIDs = listOf("K03")),
        JapanCrossRegionScenario(id = "S03-ic-cross-operator", titleJa = "品川新幹線轉京急、大阪 JR 轉阪急的 IC 連乘", hubIDs = listOf("shinagawa", "osaka-umeda"), caseIDs = listOf("K04", "K14")),
        JapanCrossRegionScenario(id = "S04-nagoya-shinkansen-meitetsu", titleJa = "名古屋：新幹線轉名鐵", hubIDs = listOf("nagoya"), caseIDs = listOf("K05")),
        JapanCrossRegionScenario(id = "S05-nagoya-shinkansen-aonami", titleJa = "名古屋：新幹線轉あおなみ線（尖峰）", hubIDs = listOf("nagoya"), caseIDs = listOf("K06")),
        JapanCrossRegionScenario(id = "S06-shin-osaka-hold", titleJa = "新大阪：新幹線延誤 120 秒，在來線特急保底等候", hubIDs = listOf("shin-osaka"), caseIDs = listOf("K07")),
        JapanCrossRegionScenario(id = "S07-shin-osaka-nozomi-rebook", titleJa = "新大阪：新幹線延誤 240 秒，のぞみ不等改搭下一班", hubIDs = listOf("shin-osaka"), caseIDs = listOf("K08")),
        JapanCrossRegionScenario(id = "S08-kyoto-connection-discount", titleJa = "京都：新幹線＋在來線特急乘繼折扣", hubIDs = listOf("kyoto"), caseIDs = listOf("K09")),
        JapanCrossRegionScenario(id = "S09-namba-kintetsu-hanshin", titleJa = "大阪難波：近鐵＋阪神直通零重複起跳分帳", hubIDs = listOf("osaka-namba"), caseIDs = listOf("K10")),
        JapanCrossRegionScenario(id = "S10-three-way-through", titleJa = "山手線→東海道新幹線→御堂筋線三方分帳", hubIDs = listOf("tokyo", "shin-osaka"), caseIDs = listOf("K11")),
        JapanCrossRegionScenario(id = "S11-accessible-mode", titleJa = "無障礙模式加時：天王寺終電、新橫濱尖峰", hubIDs = listOf("tennoji", "shin-yokohama"), caseIDs = listOf("K12", "K13")),
        JapanCrossRegionScenario(id = "S12-invalid-input", titleJa = "非法負數票價與無效樞紐拒絕", hubIDs = listOf("shin-osaka"), caseIDs = listOf("K15", "K16")),
    )

    val cases: List<JapanCrossRegionStandardCase> = listOf(
        JapanCrossRegionStandardCase(
            id = "K01",
            scenarioID = "S01-tokyo-shinkansen-yamanote",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "tokyo",
                    linkID = "tokyo:sk-jy",
                    scheduledArrivalSec = 36_000L,
                    actualArrivalSec = 36_000L,
                    scheduledDepartureSec = 36_600L,
                    nextDepartureSec = 36_900L,
                    outboundClass = JapanCrossRegionHoldClass.METROPOLITAN_LOOP,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "comfortableConnection|available=600|required=300|margin=300|hold=0|departure=36600|wait=600|delay=0",
        ),
        JapanCrossRegionStandardCase(
            id = "K02",
            scenarioID = "S01-tokyo-shinkansen-yamanote",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "tokyo",
                    linkID = "tokyo:sk-jy",
                    scheduledArrivalSec = 28_800L,
                    actualArrivalSec = 28_800L,
                    scheduledDepartureSec = 29_280L,
                    nextDepartureSec = 29_430L,
                    outboundClass = JapanCrossRegionHoldClass.METROPOLITAN_LOOP,
                    peak = true,
                    accessible = false,
                ),
            ),
            expected = "tightConnection|available=480|required=420|margin=60|hold=0|departure=29280|wait=480|delay=0",
        ),
        JapanCrossRegionStandardCase(
            id = "K03",
            scenarioID = "S02-tokyo-shinkansen-keiyo",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "tokyo",
                    linkID = "tokyo:sk-je",
                    scheduledArrivalSec = 39_600L,
                    actualArrivalSec = 39_780L,
                    scheduledDepartureSec = 40_200L,
                    nextDepartureSec = 40_800L,
                    outboundClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "missedRebookNext|available=420|required=540|margin=-120|hold=0|departure=40800|wait=1020|delay=600",
        ),
        JapanCrossRegionStandardCase(
            id = "K04",
            scenarioID = "S03-ic-cross-operator",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "shinagawa",
                    kind = JapanCrossRegionFareKind.IC_MULTI_OPERATOR,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "jrcentral", lineID = "tokaido-shinkansen", role = JapanCrossRegionLegRole.JR_SHINKANSEN, distanceM = 77_100L, fareJPY = 3_280L),
                        JapanCrossRegionFareLeg(operatorID = "keikyu", lineID = "keikyu-main", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 14_500L, fareJPY = 330L),
                    ),
                    baseFareJPY = 0L,
                    shinkansenExpressJPY = 0L,
                    conventionalExpressJPY = 0L,
                    sameDayTransfer = false,
                ),
            ),
            expected = "fare|net=3590|discount=20|jrcentral=3262|keikyu=328",
        ),
        JapanCrossRegionStandardCase(
            id = "K05",
            scenarioID = "S04-nagoya-shinkansen-meitetsu",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "nagoya",
                    linkID = "nagoya:sk-mt",
                    scheduledArrivalSec = 43_200L,
                    actualArrivalSec = 43_200L,
                    scheduledDepartureSec = 43_920L,
                    nextDepartureSec = 44_520L,
                    outboundClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "comfortableConnection|available=720|required=480|margin=240|hold=0|departure=43920|wait=720|delay=0",
        ),
        JapanCrossRegionStandardCase(
            id = "K06",
            scenarioID = "S05-nagoya-shinkansen-aonami",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "nagoya",
                    linkID = "nagoya:sk-an",
                    scheduledArrivalSec = 27_000L,
                    actualArrivalSec = 27_060L,
                    scheduledDepartureSec = 27_660L,
                    nextDepartureSec = 28_260L,
                    outboundClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                    peak = true,
                    accessible = false,
                ),
            ),
            expected = "tightConnection|available=600|required=540|margin=60|hold=0|departure=27660|wait=600|delay=0",
        ),
        JapanCrossRegionStandardCase(
            id = "K07",
            scenarioID = "S06-shin-osaka-hold",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "shin-osaka",
                    linkID = "shin-osaka:sk-ja",
                    scheduledArrivalSec = 50_400L,
                    actualArrivalSec = 50_520L,
                    scheduledDepartureSec = 50_760L,
                    nextDepartureSec = 52_560L,
                    outboundClass = JapanCrossRegionHoldClass.CROSS_REGION_LIMITED_EXPRESS,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "holdTriggered|available=240|required=300|margin=-60|hold=60|departure=50820|wait=300|delay=60",
        ),
        JapanCrossRegionStandardCase(
            id = "K08",
            scenarioID = "S07-shin-osaka-nozomi-rebook",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "shin-osaka",
                    linkID = "shin-osaka:sk-sk",
                    scheduledArrivalSec = 54_000L,
                    actualArrivalSec = 54_240L,
                    scheduledDepartureSec = 54_420L,
                    nextDepartureSec = 55_020L,
                    outboundClass = JapanCrossRegionHoldClass.HIGH_DENSITY_SHINKANSEN,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "missedRebookNext|available=180|required=240|margin=-60|hold=0|departure=55020|wait=780|delay=600",
        ),
        JapanCrossRegionStandardCase(
            id = "K09",
            scenarioID = "S08-kyoto-connection-discount",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "kyoto",
                    kind = JapanCrossRegionFareKind.JR_THROUGH_TICKET,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "jrcentral", lineID = "tokaido-shinkansen", role = JapanCrossRegionLegRole.JR_SHINKANSEN, distanceM = 134_700L, fareJPY = 0L),
                        JapanCrossRegionFareLeg(operatorID = "jrwest", lineID = "sanin", role = JapanCrossRegionLegRole.JR_LIMITED_EXPRESS, distanceM = 88_000L, fareJPY = 0L),
                    ),
                    baseFareJPY = 4_070L,
                    shinkansenExpressJPY = 2_900L,
                    conventionalExpressJPY = 1_730L,
                    sameDayTransfer = true,
                ),
            ),
            expected = "fare|net=7830|discount=870|jrcentral=5362|jrwest=2468",
        ),
        JapanCrossRegionStandardCase(
            id = "K10",
            scenarioID = "S09-namba-kintetsu-hanshin",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "osaka-namba",
                    kind = JapanCrossRegionFareKind.PHYSICAL_THROUGH_RUNNING,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "kintetsu", lineID = "kintetsu-nara-namba", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 32_800L, fareJPY = 680L),
                        JapanCrossRegionFareLeg(operatorID = "hanshin", lineID = "hanshin-namba", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 32_100L, fareJPY = 450L),
                    ),
                    baseFareJPY = 0L,
                    shinkansenExpressJPY = 0L,
                    conventionalExpressJPY = 0L,
                    sameDayTransfer = false,
                ),
            ),
            expected = "fare|net=1050|discount=80|kintetsu=632|hanshin=418",
        ),
        JapanCrossRegionStandardCase(
            id = "K11",
            scenarioID = "S10-three-way-through",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "shin-osaka",
                    kind = JapanCrossRegionFareKind.JR_THROUGH_TICKET,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "jreast", lineID = "yamanote", role = JapanCrossRegionLegRole.JR_CONVENTIONAL, distanceM = 1_300L, fareJPY = 0L),
                        JapanCrossRegionFareLeg(operatorID = "jrcentral", lineID = "tokaido-shinkansen", role = JapanCrossRegionLegRole.JR_SHINKANSEN, distanceM = 552_600L, fareJPY = 0L),
                        JapanCrossRegionFareLeg(operatorID = "osakametro", lineID = "midosuji", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 8_800L, fareJPY = 290L),
                    ),
                    baseFareJPY = 8_910L,
                    shinkansenExpressJPY = 5_810L,
                    conventionalExpressJPY = 0L,
                    sameDayTransfer = true,
                ),
            ),
            expected = "fare|net=15010|discount=0|jreast=20|jrcentral=14700|osakametro=290",
        ),
        JapanCrossRegionStandardCase(
            id = "K12",
            scenarioID = "S11-accessible-mode",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "tennoji",
                    linkID = "tennoji:jr-kt",
                    scheduledArrivalSec = 84_600L,
                    actualArrivalSec = 84_780L,
                    scheduledDepartureSec = 85_200L,
                    nextDepartureSec = null,
                    outboundClass = JapanCrossRegionHoldClass.LAST_TRAIN,
                    peak = false,
                    accessible = true,
                ),
            ),
            expected = "holdTriggered|available=420|required=540|margin=-120|hold=120|departure=85320|wait=540|delay=120",
        ),
        JapanCrossRegionStandardCase(
            id = "K13",
            scenarioID = "S11-accessible-mode",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "shin-yokohama",
                    linkID = "shin-yokohama:sk-st",
                    scheduledArrivalSec = 64_800L,
                    actualArrivalSec = 64_860L,
                    scheduledDepartureSec = 65_400L,
                    nextDepartureSec = 65_700L,
                    outboundClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                    peak = true,
                    accessible = true,
                ),
            ),
            expected = "missedRebookNext|available=540|required=780|margin=-240|hold=0|departure=65700|wait=840|delay=300",
        ),
        JapanCrossRegionStandardCase(
            id = "K14",
            scenarioID = "S03-ic-cross-operator",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "osaka-umeda",
                    kind = JapanCrossRegionFareKind.IC_MULTI_OPERATOR,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "jrwest", lineID = "jr-kobe-line", role = JapanCrossRegionLegRole.JR_CONVENTIONAL, distanceM = 30_600L, fareJPY = 420L),
                        JapanCrossRegionFareLeg(operatorID = "hankyu", lineID = "hankyu-kyoto", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 47_700L, fareJPY = 410L),
                    ),
                    baseFareJPY = 0L,
                    shinkansenExpressJPY = 0L,
                    conventionalExpressJPY = 0L,
                    sameDayTransfer = false,
                ),
            ),
            expected = "fare|net=780|discount=50|jrwest=394|hankyu=386",
        ),
        JapanCrossRegionStandardCase(
            id = "K15",
            scenarioID = "S12-invalid-input",
            input = JapanCrossRegionCaseInput.Fare(
                JapanCrossRegionFareRequest(
                    hubID = "shin-osaka",
                    kind = JapanCrossRegionFareKind.PHYSICAL_THROUGH_RUNNING,
                    legs = listOf(
                        JapanCrossRegionFareLeg(operatorID = "osakametro", lineID = "midosuji", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 8_800L, fareJPY = 290L),
                        JapanCrossRegionFareLeg(operatorID = "kitakyu", lineID = "kitakyu-namboku", role = JapanCrossRegionLegRole.OTHER_OPERATOR, distanceM = 5_900L, fareJPY = -10L),
                    ),
                    baseFareJPY = 0L,
                    shinkansenExpressJPY = 0L,
                    conventionalExpressJPY = 0L,
                    sameDayTransfer = false,
                ),
            ),
            expected = "reject|negativeAmount",
        ),
        JapanCrossRegionStandardCase(
            id = "K16",
            scenarioID = "S12-invalid-input",
            input = JapanCrossRegionCaseInput.Connection(
                JapanCrossRegionConnectionRequest(
                    hubID = "osaka-kitashinchi",
                    linkID = "osaka-umeda:jr-hk",
                    scheduledArrivalSec = 36_000L,
                    actualArrivalSec = 36_000L,
                    scheduledDepartureSec = 36_600L,
                    nextDepartureSec = 37_200L,
                    outboundClass = JapanCrossRegionHoldClass.URBAN_COMMUTER,
                    peak = false,
                    accessible = false,
                ),
            ),
            expected = "reject|unknownHub",
        ),
    )

    val provenance: List<JapanCrossRegionProvenanceItem> = listOf(
        JapanCrossRegionProvenanceItem(key = "fact.shinkansenTransferGate", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "同站新幹線與在來線之間轉乘經新幹線乗換改札"),
        JapanCrossRegionProvenanceItem(key = "fact.jrTicketTenYenUnit", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "JR 紙本車票的運賃與料金以 10 日圓為單位"),
        JapanCrossRegionProvenanceItem(key = "fact.icOneYenUnit", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "首都圈部分社局的 IC 運賃以 1 日圓為單位"),
        JapanCrossRegionProvenanceItem(key = "fact.jrThroughKilometres", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "跨 JR 各社的一張車票以通算營業キロ計一次基本運賃，新幹線與並行在來線視為同一線"),
        JapanCrossRegionProvenanceItem(key = "fact.jrCompanyBoundary", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "東海道新幹線東京至新大阪屬 JR 東海；東京站在來線屬 JR 東日本；新大阪、京都在來線與山陽新幹線屬 JR 西日本"),
        JapanCrossRegionProvenanceItem(key = "fact.separateOperatorFares", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "JR 與私鐵、地下鐵各自收取自己的運賃"),
        JapanCrossRegionProvenanceItem(key = "fact.kintetsuHanshinThrough", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "2009 年阪神なんば線通車後近鐵與阪神經大阪難波直通運轉"),
        JapanCrossRegionProvenanceItem(key = "fact.midosujiKitakyuThrough", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "大阪 Metro 御堂筋線與北大阪急行直通運轉"),
        JapanCrossRegionProvenanceItem(key = "fact.karasumaKintetsuThrough", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "京都市營地下鐵烏丸線與近鐵京都線直通運轉"),
        JapanCrossRegionProvenanceItem(key = "fact.yamanoteKeihinTohokuPlatform", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "田町至田端間山手線與京濱東北線並行、多站同月台轉乘"),
        JapanCrossRegionProvenanceItem(key = "fact.sotetsuTokyuShinYokohama", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "2023 年 3 月相鐵・東急新橫濱線開業，新橫濱站在地下"),
        JapanCrossRegionProvenanceItem(key = "fact.shinOsakaTokaidoSanyo", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "新大阪是東海道與山陽新幹線的分界，兩者在同一新幹線付費區內"),
        JapanCrossRegionProvenanceItem(key = "fact.connectionDiscountHistory", provenance = JapanCrossRegionProvenance.PUBLIC_RAILWAY_FACT, note = "JR 曾有新幹線與在來線特急同日乘繼時特急料金半價的乗継割引，2024 年 3 月起大幅廢止"),
        JapanCrossRegionProvenanceItem(key = "math.availableSec", provenance = JapanCrossRegionProvenance.EXACT_MATH, note = "availableSec = scheduledDepartureSec - actualArrivalSec"),
        JapanCrossRegionProvenanceItem(key = "math.requiredSec", provenance = JapanCrossRegionProvenance.EXACT_MATH, note = "requiredSec = minTransferSec + 尖峰 peakPenaltySec + 無障礙 accessibleExtraSec"),
        JapanCrossRegionProvenanceItem(key = "math.roundDown10", provenance = JapanCrossRegionProvenance.EXACT_MATH, note = "roundDown10JPY(x) = x - x % 10（x >= 0）"),
        JapanCrossRegionProvenanceItem(key = "math.zeroLeakSplit", provenance = JapanCrossRegionProvenance.EXACT_MATH, note = "share = total * weight / sum（整數除法），餘數全數給主運程社局，sum(shares) == total"),
        JapanCrossRegionProvenanceItem(key = "default.comfortableMarginSec", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "餘裕 180 秒以上為從容轉乘"),
        JapanCrossRegionProvenanceItem(key = "default.typeBounds", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "四種轉乘型態的秒數上下限"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.tokyo", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "東京站各組轉乘秒數（京葉線 540 秒）"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.shinagawa", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "品川站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.shin-yokohama", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "新橫濱站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.nagoya", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "名古屋站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.kyoto", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "京都站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.shin-osaka", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "新大阪站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.osaka-umeda", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "大阪・梅田各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.osaka-namba", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "大阪難波各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.linkSeconds.tennoji", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "天王寺各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key = "default.holdRules", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "六種列車的最長保底等候秒數（高密新幹線、都會環狀、通勤 0 秒）"),
        JapanCrossRegionProvenanceItem(key = "default.maxHoldCapSec", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "任何列車最多等 300 秒"),
        JapanCrossRegionProvenanceItem(key = "default.connectionDiscountPermille", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "遊戲沿用乘繼折扣：在來線特急料金 500‰ 折扣"),
        JapanCrossRegionProvenanceItem(key = "default.roundDownDirection", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "折扣後的料金 10 日圓以下捨去"),
        JapanCrossRegionProvenanceItem(key = "default.transferDiscountRules", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "IC 連乘社局間轉乘優惠 20 至 100 日圓"),
        JapanCrossRegionProvenanceItem(key = "default.throughDeductionRules", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "直通運轉扣除的重複起跳費"),
        JapanCrossRegionProvenanceItem(key = "default.discountBorneByConnectingOperator", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "JR 通票接非 JR 段時轉乘優惠由非 JR 段負擔"),
        JapanCrossRegionProvenanceItem(key = "default.primaryOperatorRule", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "主運程社局＝距離最長的段，同長取先出現者"),
        JapanCrossRegionProvenanceItem(key = "default.sampleFaresAndDistances", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "16 個案的票價、距離、時刻是遊戲樣本值，不是官方運賃表"),
        JapanCrossRegionProvenanceItem(key = "default.inputLimits", provenance = JapanCrossRegionProvenance.GAME_DEFAULT, note = "時間 0 至 172800 秒、單筆金額 1000000 日圓、單段 2000000 公尺、最多 8 段"),
    )

    /** The provenance items still to be checked against a source. */
    val pending: List<JapanCrossRegionProvenanceItem>
        get() = provenance.filter { it.provenance == JapanCrossRegionProvenance.GAME_DEFAULT }

    fun hub(id: String): JapanCrossRegionHub? = hubs.firstOrNull { it.id == id }

    fun link(id: String): JapanCrossRegionTransferLink? = links.firstOrNull { it.id == id }

    fun bounds(type: JapanCrossRegionTransferType): JapanCrossRegionTransferTypeBounds? =
        typeBounds.firstOrNull { it.type == type }

    fun maxHoldSec(holdClass: JapanCrossRegionHoldClass): Long =
        holdRules.firstOrNull { it.holdClass == holdClass }?.maxHoldSec ?: 0L
}
