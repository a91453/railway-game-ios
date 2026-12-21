package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.FreightTonnageRegistry as R

/**
 * Decision 1728: the tonnage-rating and siding-gate contract of decision
 * 1562, a port of iOS
 * `Sources/GamePresentation/RailFreightTonnageShuntingSpec.swift` (the
 * registry: constants, locomotives, wagons, corridors, sidings, the 12
 * situations and 16 reference cases) and
 * `RailFreightTonnageShuntingEngine.swift` (the judgement). Whole numbers
 * only, in `Long` as Swift's 64-bit `Int`; where Swift would trap on
 * overflow this port throws [ArithmeticException] instead of wrapping.
 * Pure Kotlin: no Android, no GameCore call.
 */

// MARK: - Value types (decision 1562)

/** Where a number comes from. */
enum class FreightTonnageSourceLevel(val raw: String) {
    /** Physics or arithmetic: unit conversions, the standard gravity, sums. */
    EXACT_MATH("exactMath"),

    /** The game's own simulated value, not yet calibrated against real operating documents. */
    GAME_DEFAULT("gameDefault"),
}

/** One named number of the decision, with its source. */
data class FreightTonnageConstant(val id: String, val value: Long, val source: FreightTonnageSourceLevel, val note: String)

/** The four regions of the contract. */
enum class FreightTonnageRegion(val raw: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    JAPAN("japan"),
    FINLAND("finland"),
}

/** Track gauge; it picks the curve-resistance factor. */
enum class FreightTonnageGauge(val raw: String) {
    NARROW_762("narrow762"),
    CAPE_1067("cape1067"),
    STANDARD_1435("standard1435"),
    BROAD_1524("broad1524"),
}

/** Rail condition; it picks the adhesion permille. */
enum class FreightTonnageWeather(val raw: String) {
    DRY("dry"),
    TYPHOON_RAIN("typhoonRain"),
    ARCTIC_SNOW_ICE("arcticSnowIce"),
}

/** What the wagons carry; it picks the buffer-stop margin in a siding. */
enum class FreightTonnageCargoClass(val raw: String) {
    CEMENT_BULK("cementBulk"),
    AGGREGATE("aggregate"),
    TIMBER("timber"),
    ORE("ore"),
    CONTAINER("container"),
    HAZARDOUS("hazardous"),
}

/** A simulated locomotive class; `tractiveEffortKN` is the continuous effort at the ruling-grade speed. */
data class FreightTonnageLocomotive(
    val id: String,
    val region: FreightTonnageRegion,
    val gauge: FreightTonnageGauge,
    val nameZh: String,
    val massTons: Long,
    val axles: Long,
    val tractiveEffortKN: Long,
    val lengthM: Long,
    val source: FreightTonnageSourceLevel,
)

/** A simulated wagon type. */
data class FreightTonnageWagon(
    val id: String,
    val region: FreightTonnageRegion,
    val gauge: FreightTonnageGauge,
    val nameZh: String,
    val cargo: FreightTonnageCargoClass,
    val axles: Long,
    val tareTons: Long,
    val payloadCapacityTons: Long,
    val lengthM: Long,
    val source: FreightTonnageSourceLevel,
)

/** A freight corridor with its ruling grade, sharpest curve and the helper stationed on it (if any). */
data class FreightTonnageCorridor(
    val id: String,
    val region: FreightTonnageRegion,
    val gauge: FreightTonnageGauge,
    val nameZh: String,
    /** Steepest sustained grade, permille (rounded up to a whole permille). */
    val maxGradePermille: Long,
    /** Sharpest curve on the ruling grade, metres. */
    val minCurveRadiusM: Long,
    /** Speed the rating is computed at, km/h. */
    val rulingSpeedKmh: Long,
    /** Heaviest axle the line takes, kilograms. */
    val axleLoadLimitKg: Long,
    /** The helper (banker or second locomotive) stationed here, or null. */
    val helperLocomotiveId: String?,
    /** Whether the corridor has a yard where a train may be divided. */
    val splitAllowed: Boolean,
    val source: FreightTonnageSourceLevel,
)

/** A private siding at a port, quarry, cement silo or timber yard; crossing width 0 when there is none. */
data class RailFreightShuntingSiding(
    val id: String,
    val region: FreightTonnageRegion,
    val gauge: FreightTonnageGauge,
    val nameZh: String,
    val effectiveLengthM: Long,
    val axleLoadLimitKg: Long,
    val levelCrossingWidthM: Long,
    val source: FreightTonnageSourceLevel,
)

/** The tables the engine looks ids up in. */
data class FreightTonnageCatalog(
    val locomotives: List<FreightTonnageLocomotive>,
    val wagons: List<FreightTonnageWagon>,
    val corridors: List<FreightTonnageCorridor>,
    val sidings: List<RailFreightShuntingSiding>,
) {
    companion object {
        val standard: FreightTonnageCatalog by lazy {
            FreightTonnageCatalog(R.locomotives, R.wagons, R.corridors, R.sidings)
        }
    }
}

/** One train to judge: a homogeneous rake behind one lead locomotive, run over a corridor and propelled into a siding. */
data class FreightTonnageRequest(
    val corridorId: String,
    val leadLocomotiveId: String,
    val wagonId: String,
    val wagonCount: Long,
    val payloadTonsPerWagon: Long,
    val weather: FreightTonnageWeather,
    val sidingId: String,
    val pushSpeedKmh: Long,
    val yardEntrySpeedKmh: Long,
)

/** The traction verdict, in the order it is decided. */
enum class FreightTonnageVerdict(val raw: String) {
    AXLE_LOAD_EXCEEDED("axleLoadExceeded"),
    SINGLE_LOCO_WITHIN_RATING("singleLocoWithinRating"),
    REQUIRE_BANKING_HELPER("requireBankingHelper"),
    SPLIT_CONSIST_REQUIRED("splitConsistRequired"),
    OVER_RATING_REJECTED("overRatingRejected"),
}

/** Which vehicle breaks the corridor's axle-load limit (first one wins). */
enum class FreightTonnageAxleCheck(val raw: String) {
    OK("ok"),
    LEAD("lead"),
    HELPER("helper"),
    WAGON("wagon"),
}

/** The siding gate's verdict, in the order it is decided. */
enum class RailFreightShuntingVerdict(val raw: String) {
    CLEAR("clear"),

    /** The train never runs (axle load or rating), so it never reaches the siding. */
    NOT_REACHED("notReached"),
    SIDING_AXLE_LOAD_EXCEEDED("sidingAxleLoadExceeded"),
    CONSIST_TOO_LONG_FOR_SIDING("consistTooLongForSiding"),
    BUFFER_STOP_MARGIN_SHORT("bufferStopMarginShort"),
    PUSH_SPEED_TOO_HIGH("pushSpeedTooHigh"),
    YARD_ENTRY_SPEED_TOO_HIGH("yardEntrySpeedTooHigh"),

    /** The level crossing would stay closed too long: propel in cuts. */
    CROSSING_CUT_REQUIRED("crossingCutRequired"),
}

/** Everything the engine works out for one request. */
data class FreightTonnageResult(
    val region: FreightTonnageRegion,
    val corridorId: String,
    val leadLocomotiveId: String,
    val weather: FreightTonnageWeather,
    val equivalentGradePermille: Long,
    val ratedSingleTons: Long,
    val adhesionPermille: Long,
    val effectiveSingleTons: Long,
    val combinedTons: Long,
    val trailingTons: Long,
    val axleCheck: FreightTonnageAxleCheck,
    val verdict: FreightTonnageVerdict,
    /** The helper used, or null. */
    val helperLocomotiveId: String?,
    /** Parts the train runs in; 0 when it does not run. */
    val parts: Long,
    val sidingId: String,
    /** Lead locomotive and the longest part's wagons; 0 when not reached. */
    val consistLengthM: Long,
    val shunting: RailFreightShuntingVerdict,
    val crossingOccupancySeconds: Long,
    val crossingCuts: Long,
    val shuntingWorkSeconds: Long,
)

/** One of the 12 situations. */
data class FreightTonnageScenario(val id: String, val region: FreightTonnageRegion, val titleZh: String, val caseIds: List<String>)

/** One of the 16 reference cases, with its canonical line. */
data class FreightTonnageAuditCase(val id: String, val scenarioId: String, val request: FreightTonnageRequest, val expectedLine: String)

/** One assumption of the contract: `exactMath` ones are invariants, `gameDefault` ones wait for calibration. */
data class FreightTonnagePendingAssumption(val id: String, val source: FreightTonnageSourceLevel, val summary: String)

/** Why a request or a table entry is refused (iOS `RailFreightShuntingError`); [toString] is Swift's description. */
sealed class RailFreightShuntingError(private val case: String) {
    abstract val detail: String

    override fun toString(): String = "$case(\"$detail\")"

    data class UnknownLocomotive(override val detail: String) : RailFreightShuntingError("unknownLocomotive") {
        override fun toString(): String = super.toString()
    }

    data class UnknownWagon(override val detail: String) : RailFreightShuntingError("unknownWagon") {
        override fun toString(): String = super.toString()
    }

    data class UnknownCorridor(override val detail: String) : RailFreightShuntingError("unknownCorridor") {
        override fun toString(): String = super.toString()
    }

    data class UnknownSiding(override val detail: String) : RailFreightShuntingError("unknownSiding") {
        override fun toString(): String = super.toString()
    }

    data class GaugeMismatch(override val detail: String) : RailFreightShuntingError("gaugeMismatch") {
        override fun toString(): String = super.toString()
    }

    data class RegionMismatch(override val detail: String) : RailFreightShuntingError("regionMismatch") {
        override fun toString(): String = super.toString()
    }

    data class InvalidLocomotive(override val detail: String) : RailFreightShuntingError("invalidLocomotive") {
        override fun toString(): String = super.toString()
    }

    data class InvalidWagon(override val detail: String) : RailFreightShuntingError("invalidWagon") {
        override fun toString(): String = super.toString()
    }

    data class InvalidCorridor(override val detail: String) : RailFreightShuntingError("invalidCorridor") {
        override fun toString(): String = super.toString()
    }

    data class InvalidSiding(override val detail: String) : RailFreightShuntingError("invalidSiding") {
        override fun toString(): String = super.toString()
    }

    data class InvalidRequest(override val detail: String) : RailFreightShuntingError("invalidRequest") {
        override fun toString(): String = super.toString()
    }
}

/** What the engine throws where Swift `throws` a [RailFreightShuntingError]. */
class RailFreightShuntingException(val error: RailFreightShuntingError) : Exception(error.toString())

// MARK: - The registry (decision 1562)

object FreightTonnageRegistry {
    // Exact arithmetic.
    const val GRAVITY_MICRO_NEWTON_PER_TONNE_PER_PERMILLE = 9_806_650L
    const val MICRO_NEWTON_PER_KILO_NEWTON = 1_000_000_000L
    const val MICRO_NEWTON_PER_MILLI_NEWTON = 1000L
    const val KILOGRAMS_PER_TONNE = 1000L
    const val PERMILLE_WHOLE = 1000L
    const val METRES_PER_KILOMETRE = 1000L
    const val SECONDS_PER_HOUR = 3600L
    const val ADHESION_DRY_PERMILLE = 1000L

    // Game defaults.
    const val DAVIS_A_MILLI_NEWTON_PER_TONNE = 12_000L
    const val DAVIS_B_MILLI_NEWTON_PER_TONNE_PER_KMH = 100L
    const val DAVIS_C_MILLI_NEWTON_PER_TONNE_PER_KMH_SQUARED = 2L
    const val CURVE_FACTOR_NARROW_762 = 600L
    const val CURVE_FACTOR_CAPE_1067 = 800L
    const val CURVE_FACTOR_STANDARD_1435 = 700L
    const val CURVE_FACTOR_BROAD_1524 = 700L
    const val ADHESION_TYPHOON_RAIN_PERMILLE = 850L
    const val ADHESION_ARCTIC_SNOW_ICE_PERMILLE = 800L
    const val MAX_PUSH_SHUNT_SPEED_KMH = 25L
    const val MAX_YARD_ENTRY_SPEED_KMH = 15L
    const val CROSSING_OCCUPANCY_LIMIT_SECONDS = 120L
    const val BUFFER_MARGIN_HAZARDOUS_M = 20L
    const val BUFFER_MARGIN_BULK_M = 10L
    const val BUFFER_MARGIN_CONTAINER_M = 0L
    const val HELPER_ATTACH_SECONDS = 420L
    const val HELPER_DETACH_SECONDS = 300L
    const val SPLIT_PART_EXTRA_SECONDS = 1800L
    const val SIDING_SPOT_SECONDS = 900L
    const val CROSSING_CUT_EXTRA_SECONDS = 300L
    const val GRADE_CEILING_PERMILLE = 100L
    const val CURVE_RADIUS_FLOOR_M = 30L
    const val TRACTIVE_EFFORT_CEILING_KN = 2000L
    const val WAGON_COUNT_CEILING = 120L
    const val SPEED_CEILING_KMH = 160L

    private val E = FreightTonnageSourceLevel.EXACT_MATH
    private val G = FreightTonnageSourceLevel.GAME_DEFAULT

    val constants: List<FreightTonnageConstant> = listOf(
        FreightTonnageConstant("gravityMicroNewtonPerTonnePerPermille", 9_806_650, E, "standard gravity 9.80665 m/s2: one tonne on one permille pulls back 9.80665 N"),
        FreightTonnageConstant("microNewtonPerKiloNewton", 1_000_000_000, E, "kN to micronewton"),
        FreightTonnageConstant("microNewtonPerMilliNewton", 1000, E, "mN to micronewton"),
        FreightTonnageConstant("kilogramsPerTonne", 1000, E, "metric ton to kilogram"),
        FreightTonnageConstant("permilleWhole", 1000, E, "permille scale"),
        FreightTonnageConstant("metresPerKilometre", 1000, E, "km to m"),
        FreightTonnageConstant("secondsPerHour", 3600, E, "hour to second"),
        FreightTonnageConstant("adhesionDryPermille", 1000, E, "dry rail is the baseline: no reduction"),
        FreightTonnageConstant("davisAMilliNewtonPerTonne", 12_000, G, "Davis-style constant term of freight basic resistance"),
        FreightTonnageConstant("davisBMilliNewtonPerTonnePerKmh", 100, G, "Davis-style speed term"),
        FreightTonnageConstant("davisCMilliNewtonPerTonnePerKmhSquared", 2, G, "Davis-style speed-squared term"),
        FreightTonnageConstant("curveFactorNarrow762", 600, G, "curve resistance factor, 762 mm"),
        FreightTonnageConstant("curveFactorCape1067", 800, G, "curve resistance factor, 1067 mm"),
        FreightTonnageConstant("curveFactorStandard1435", 700, G, "curve resistance factor, 1435 mm"),
        FreightTonnageConstant("curveFactorBroad1524", 700, G, "curve resistance factor, 1524 mm"),
        FreightTonnageConstant("adhesionTyphoonRainPermille", 850, G, "typhoon and heavy rain"),
        FreightTonnageConstant("adhesionArcticSnowIcePermille", 800, G, "arctic snow and ice"),
        FreightTonnageConstant("maxPushShuntSpeedKmh", 25, G, "propelling movement cap"),
        FreightTonnageConstant("maxYardEntrySpeedKmh", 15, G, "entering the private yard"),
        FreightTonnageConstant("crossingOccupancyLimitSeconds", 120, G, "longest a level crossing stays closed for one cut"),
        FreightTonnageConstant("bufferMarginHazardousM", 20, G, "clear metres before the buffer stop, dangerous goods"),
        FreightTonnageConstant("bufferMarginBulkM", 10, G, "cement, aggregate, timber, ore"),
        FreightTonnageConstant("bufferMarginContainerM", 0, G, "containers"),
        FreightTonnageConstant("helperAttachSeconds", 420, G, "attach the helper"),
        FreightTonnageConstant("helperDetachSeconds", 300, G, "cut the helper off at the summit or yard throat"),
        FreightTonnageConstant("splitPartExtraSeconds", 1800, G, "each part beyond the first"),
        FreightTonnageConstant("sidingSpotSeconds", 900, G, "propel and spot the wagons in the siding"),
        FreightTonnageConstant("crossingCutExtraSeconds", 300, G, "each crossing cut beyond the first"),
        FreightTonnageConstant("gradeCeilingPermille", 100, G, "steepest grade the engine accepts"),
        FreightTonnageConstant("curveRadiusFloorM", 30, G, "sharpest curve the engine accepts"),
        FreightTonnageConstant("tractiveEffortCeilingKN", 2000, G, "input ceiling"),
        FreightTonnageConstant("wagonCountCeiling", 120, G, "input ceiling"),
        FreightTonnageConstant("speedCeilingKmh", 160, G, "input ceiling"),
    )

    private val TW = FreightTonnageRegion.TAIWAN
    private val HK = FreightTonnageRegion.HONG_KONG
    private val JP = FreightTonnageRegion.JAPAN
    private val FI = FreightTonnageRegion.FINLAND
    private val N762 = FreightTonnageGauge.NARROW_762
    private val C1067 = FreightTonnageGauge.CAPE_1067
    private val S1435 = FreightTonnageGauge.STANDARD_1435
    private val B1524 = FreightTonnageGauge.BROAD_1524

    val locomotives: List<FreightTonnageLocomotive> = listOf(
        FreightTonnageLocomotive("traR100", TW, C1067, "台鐵 R100 柴電機車（模擬）", 60, 4, 150, 14, G),
        FreightTonnageLocomotive("traR200", TW, C1067, "台鐵 R200 柴電機車（模擬）", 96, 6, 280, 20, G),
        FreightTonnageLocomotive("traE200", TW, C1067, "台鐵 E200 電力機車（模擬）", 96, 6, 240, 17, G),
        FreightTonnageLocomotive("traE500", TW, C1067, "台鐵 E500 電力機車（模擬）", 96, 6, 300, 19, G),
        FreightTonnageLocomotive("afrDiesel", TW, N762, "阿里山林業鐵路柴油機車（模擬）", 28, 4, 70, 10, G),
        FreightTonnageLocomotive("vrSr2", FI, B1524, "芬蘭 Sr2 電力機車（模擬）", 84, 4, 250, 19, G),
        FreightTonnageLocomotive("vrSr3", FI, B1524, "芬蘭 Sr3 電力機車（模擬）", 90, 4, 300, 19, G),
        FreightTonnageLocomotive("jrfEF210", JP, C1067, "日本 EF210 電力機車（模擬）", 100, 6, 230, 18, G),
        FreightTonnageLocomotive("jrfEH500", JP, C1067, "日本 EH500 電力機車（模擬）", 134, 8, 320, 25, G),
        FreightTonnageLocomotive("hkSandboxDiesel", HK, S1435, "港區沙盒柴電機車（模擬）", 100, 6, 250, 18, G),
    )

    val wagons: List<FreightTonnageWagon> = listOf(
        FreightTonnageWagon("twCementHopper", TW, C1067, "台鐵散裝水泥車（模擬）", FreightTonnageCargoClass.CEMENT_BULK, 4, 22, 40, 12, G),
        FreightTonnageWagon("twAggregateHopper", TW, N762, "阿里山建材料車（模擬）", FreightTonnageCargoClass.AGGREGATE, 4, 5, 8, 9, G),
        FreightTonnageWagon("jpKoki", JP, C1067, "コキ形貨櫃車（模擬）", FreightTonnageCargoClass.CONTAINER, 4, 19, 21, 20, G),
        FreightTonnageWagon("fiTimberWagon", FI, B1524, "芬蘭木材車（模擬）", FreightTonnageCargoClass.TIMBER, 4, 24, 66, 20, G),
        FreightTonnageWagon("fiOreHopper", FI, B1524, "芬蘭礦砂車（模擬）", FreightTonnageCargoClass.ORE, 4, 25, 75, 14, G),
        FreightTonnageWagon("hkTankWagon", HK, S1435, "港區油罐車（模擬）", FreightTonnageCargoClass.HAZARDOUS, 4, 25, 45, 15, G),
    )

    val corridors: List<FreightTonnageCorridor> = listOf(
        FreightTonnageCorridor("twNorthLinkHeping", TW, C1067, "北迴線和平—蘇澳新", 10, 400, 40, 18_000, "traE500", true, G),
        FreightTonnageCorridor("twSuaoPortBranch", TW, C1067, "蘇澳—蘇澳港支線", 12, 300, 30, 18_000, null, false, G),
        FreightTonnageCorridor("twAlishanMaterials", TW, N762, "阿里山建材線（嘉義—奮起湖）", 62, 40, 15, 7000, "afrDiesel", true, G),
        FreightTonnageCorridor("twWestFlat", TW, C1067, "西部幹線平原段", 5, 800, 60, 18_000, null, false, G),
        FreightTonnageCorridor("twLegacyBranch", TW, C1067, "老舊支線（沙盒）", 15, 200, 30, 15_000, null, false, G),
        FreightTonnageCorridor("jpTokaidoFreight", JP, C1067, "東海道本線貨物", 10, 400, 50, 16_800, null, false, G),
        FreightTonnageCorridor("jpSanyoSenohachi", JP, C1067, "山陽本線瀬野—八本松", 23, 300, 40, 16_800, "jrfEF210", false, G),
        FreightTonnageCorridor("fiRovaniemiTimber", FI, B1524, "羅瓦涅米—凱米耶爾維木材線", 10, 500, 50, 22_500, "vrSr3", true, G),
        FreightTonnageCorridor("fiRovaniemiOre", FI, B1524, "羅瓦涅米礦砂線（沙盒）", 8, 600, 40, 25_000, "vrSr3", true, G),
        FreightTonnageCorridor("hkEastRailFreight", HK, S1435, "東鐵線紅磡—羅湖貨運（沙盒）", 8, 400, 45, 20_000, null, false, G),
    )

    val sidings: List<RailFreightShuntingSiding> = listOf(
        RailFreightShuntingSiding("twHepingCementSilo", TW, C1067, "和平水泥廠專用側線", 540, 18_000, 0, G),
        RailFreightShuntingSiding("twSuaoPortQuay", TW, C1067, "蘇澳港碼頭側線", 360, 18_000, 12, G),
        RailFreightShuntingSiding("twFenqihuMaterialsYard", TW, N762, "奮起湖建材料場", 100, 7000, 6, G),
        RailFreightShuntingSiding("twLegacyBranchYard", TW, C1067, "老舊支線貨場（沙盒）", 300, 15_000, 0, G),
        RailFreightShuntingSiding("twWestFlatYard", TW, C1067, "西部幹線貨場", 600, 18_000, 0, G),
        RailFreightShuntingSiding("jpNagoyaFreightTerminal", JP, C1067, "名古屋貨物ターミナル著發線", 540, 16_800, 0, G),
        RailFreightShuntingSiding("jpHiroshimaFreightTerminal", JP, C1067, "広島貨物ターミナル著發線", 560, 16_800, 0, G),
        RailFreightShuntingSiding("fiRovaniemiTimberYard", FI, B1524, "羅瓦涅米木材裝車場", 700, 22_500, 10, G),
        RailFreightShuntingSiding("fiOreLoadingSiding", FI, B1524, "礦砂裝車側線（沙盒）", 300, 25_000, 0, G),
        RailFreightShuntingSiding("hkHungHomFreightYard", HK, S1435, "紅磡貨場（沙盒）", 450, 20_000, 8, G),
    )

    val pendingAssumptions: List<FreightTonnagePendingAssumption> = listOf(
        FreightTonnagePendingAssumption("X1-total-mass", E, "train mass = locomotive mass + wagon gross mass; the rating is the heaviest whole train minus the locomotive"),
        FreightTonnagePendingAssumption("X2-grade-resistance", E, "one permille costs 9.80665 N per tonne, held as 9806650 micronewton; floors only at the final division"),
        FreightTonnagePendingAssumption("X3-helper-sum", E, "a helper adds its own adhesion-reduced rating; two of a class make exactly twice one"),
        FreightTonnagePendingAssumption("X4-adhesion-floor", E, "reduced rating = rating * adhesion / 1000, floored, never above the dry rating"),
        FreightTonnagePendingAssumption("X5-siding-invariants", E, "consist length plus buffer margin within effective length; gross per axle within the axle limit"),
        FreightTonnagePendingAssumption("P1-davis-coefficients", G, "basic resistance 12000 + 100 v + 2 v2 mN per tonne, not fitted to measured freight runs"),
        FreightTonnagePendingAssumption("P2-curve-factors", G, "curve factor 600, 800, 700, 700 for 762, 1067, 1435, 1524 mm, rounded up per curve"),
        FreightTonnagePendingAssumption("P3-locomotive-table", G, "mass, axles, tractive effort and length of the ten simulated classes"),
        FreightTonnagePendingAssumption("P4-wagon-table", G, "tare, payload and length of the six simulated wagon types"),
        FreightTonnagePendingAssumption("P5-corridor-table", G, "grades, curves, ruling speeds, axle limits, helper stationing and split yards of the ten corridors"),
        FreightTonnagePendingAssumption("P6-siding-table", G, "effective lengths, axle limits and crossing widths of the ten sidings"),
        FreightTonnagePendingAssumption("P7-adhesion-factors", G, "typhoon rain 850 and arctic snow and ice 800 permille"),
        FreightTonnagePendingAssumption("P8-shunting-caps", G, "25 km/h propelling, 15 km/h yard entry, 120 s crossing closure"),
        FreightTonnagePendingAssumption("P9-buffer-margins", G, "20 m dangerous goods, 10 m bulk, 0 m containers"),
        FreightTonnagePendingAssumption("P10-work-durations", G, "helper 420 + 300 s, 1800 s a further part, 900 s spotting, 300 s a further crossing cut"),
        FreightTonnagePendingAssumption("P11-input-ceilings", G, "grade 100 permille, radius 30 m, effort 2000 kN, 120 wagons, 160 km/h"),
    )

    val standardScenarios: List<FreightTonnageScenario> = listOf(
        FreightTonnageScenario("s01-heping-r200-single", TW, "台鐵東部和平水泥 R200 單機達標", listOf("ft-01-heping-r200-single")),
        FreightTonnageScenario("s02-northlink-e500-heavy", TW, "E500 重載水泥列過北迴坡道：雙機與超出雙機定數分段", listOf("ft-02-northlink-e500-helper", "ft-03-northlink-e500-split")),
        FreightTonnageScenario("s03-typhoon-adhesion-helper", TW, "颱風豪雨黏著折減觸發補機", listOf("ft-04-typhoon-rain-helper")),
        FreightTonnageScenario("s04-suao-port-quay", TW, "蘇澳港碼頭側線：平交道切分與推進超速", listOf("ft-05-suao-quay-crossing-cut", "ft-06-suao-quay-push-overspeed")),
        FreightTonnageScenario("s05-alishan-materials", TW, "阿里山建材線 62 千分比推挽補機", listOf("ft-07-alishan-62-permille-helper")),
        FreightTonnageScenario("s06-legacy-branch-axle", TW, "軸重超標進入老舊支線拒絕", listOf("ft-08-legacy-branch-axle-reject")),
        FreightTonnageScenario("s07-west-flat-single-reject", TW, "平地單機超限且無補機無分段：拒絕發車", listOf("ft-09-west-flat-over-rating-reject")),
        FreightTonnageScenario("s08-rovaniemi-sr3-timber", FI, "芬蘭 Sr3 雙機北極木材：乾軌補機、冰雪分段", listOf("ft-10-rovaniemi-sr3-double-timber", "ft-11-rovaniemi-ice-split")),
        FreightTonnageScenario("s09-ore-buffer-margin", FI, "礦砂長編組：車擋餘裕不足", listOf("ft-12-ore-buffer-margin-short")),
        FreightTonnageScenario("s10-tokaido-siding-boundary", JP, "東海道貨物 EF210 26 車剛好、EH500 26 車超出著發線", listOf("ft-13-tokaido-ef210-26-fits", "ft-14-tokaido-eh500-26-too-long")),
        FreightTonnageScenario("s11-senohachi-banker", JP, "瀬野八 EF210 後補機", listOf("ft-15-senohachi-ef210-banker")),
        FreightTonnageScenario("s12-hk-east-rail-sandbox", HK, "港區東鐵貨運沙盒：危險品進貨場超速", listOf("ft-16-hk-sandbox-yard-overspeed")),
    )

    private val DRY = FreightTonnageWeather.DRY

    val standardAuditCases: List<FreightTonnageAuditCase> = listOf(
        FreightTonnageAuditCase("ft-01-heping-r200-single", "s01-heping-r200-single", FreightTonnageRequest("twNorthLinkHeping", "traR200", "twCementHopper", 30, 40, DRY, "twHepingCementSilo", 20, 12), "ft-01-heping-r200-single region=taiwan corridor=twNorthLinkHeping lead=traR200 weather=dry equivGrade=12 ratedSingle=1949 adhesion=1000 effectiveSingle=1949 combined=4044 trailing=1860 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twHepingCementSilo lengthM=380 shunt=clear crossingSec=0 cuts=1 workSec=900"),
        FreightTonnageAuditCase("ft-02-northlink-e500-helper", "s02-northlink-e500-heavy", FreightTonnageRequest("twNorthLinkHeping", "traE500", "twCementHopper", 40, 40, DRY, "twHepingCementSilo", 20, 12), "ft-02-northlink-e500-helper region=taiwan corridor=twNorthLinkHeping lead=traE500 weather=dry equivGrade=12 ratedSingle=2095 adhesion=1000 effectiveSingle=2095 combined=4190 trailing=2480 axle=ok verdict=requireBankingHelper helper=traE500 parts=1 siding=twHepingCementSilo lengthM=499 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase("ft-03-northlink-e500-split", "s02-northlink-e500-heavy", FreightTonnageRequest("twNorthLinkHeping", "traE500", "twCementHopper", 70, 40, DRY, "twHepingCementSilo", 20, 12), "ft-03-northlink-e500-split region=taiwan corridor=twNorthLinkHeping lead=traE500 weather=dry equivGrade=12 ratedSingle=2095 adhesion=1000 effectiveSingle=2095 combined=4190 trailing=4340 axle=ok verdict=splitConsistRequired helper=traE500 parts=2 siding=twHepingCementSilo lengthM=439 shunt=clear crossingSec=0 cuts=1 workSec=3420"),
        FreightTonnageAuditCase("ft-04-typhoon-rain-helper", "s03-typhoon-adhesion-helper", FreightTonnageRequest("twNorthLinkHeping", "traR200", "twCementHopper", 30, 40, FreightTonnageWeather.TYPHOON_RAIN, "twHepingCementSilo", 20, 12), "ft-04-typhoon-rain-helper region=taiwan corridor=twNorthLinkHeping lead=traR200 weather=typhoonRain equivGrade=12 ratedSingle=1949 adhesion=850 effectiveSingle=1656 combined=3436 trailing=1860 axle=ok verdict=requireBankingHelper helper=traE500 parts=1 siding=twHepingCementSilo lengthM=380 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase("ft-05-suao-quay-crossing-cut", "s04-suao-port-quay", FreightTonnageRequest("twSuaoPortBranch", "traR200", "twCementHopper", 24, 40, DRY, "twSuaoPortQuay", 8, 8), "ft-05-suao-quay-crossing-cut region=taiwan corridor=twSuaoPortBranch lead=traR200 weather=dry equivGrade=15 ratedSingle=1612 adhesion=1000 effectiveSingle=1612 combined=1612 trailing=1488 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twSuaoPortQuay lengthM=308 shunt=crossingCutRequired crossingSec=144 cuts=2 workSec=1200"),
        FreightTonnageAuditCase("ft-06-suao-quay-push-overspeed", "s04-suao-port-quay", FreightTonnageRequest("twSuaoPortBranch", "traR200", "twCementHopper", 24, 40, DRY, "twSuaoPortQuay", 30, 12), "ft-06-suao-quay-push-overspeed region=taiwan corridor=twSuaoPortBranch lead=traR200 weather=dry equivGrade=15 ratedSingle=1612 adhesion=1000 effectiveSingle=1612 combined=1612 trailing=1488 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=twSuaoPortQuay lengthM=308 shunt=pushSpeedTooHigh crossingSec=39 cuts=1 workSec=0"),
        FreightTonnageAuditCase("ft-07-alishan-62-permille-helper", "s05-alishan-materials", FreightTonnageRequest("twAlishanMaterials", "afrDiesel", "twAggregateHopper", 8, 8, DRY, "twFenqihuMaterialsYard", 10, 10), "ft-07-alishan-62-permille-helper region=taiwan corridor=twAlishanMaterials lead=afrDiesel weather=dry equivGrade=77 ratedSingle=63 adhesion=1000 effectiveSingle=63 combined=126 trailing=104 axle=ok verdict=requireBankingHelper helper=afrDiesel parts=1 siding=twFenqihuMaterialsYard lengthM=82 shunt=clear crossingSec=32 cuts=1 workSec=1620"),
        FreightTonnageAuditCase("ft-08-legacy-branch-axle-reject", "s06-legacy-branch-axle", FreightTonnageRequest("twLegacyBranch", "traR100", "twCementHopper", 10, 40, DRY, "twLegacyBranchYard", 15, 10), "ft-08-legacy-branch-axle-reject region=taiwan corridor=twLegacyBranch lead=traR100 weather=dry equivGrade=19 ratedSingle=678 adhesion=1000 effectiveSingle=678 combined=678 trailing=620 axle=wagon verdict=axleLoadExceeded helper=none parts=0 siding=twLegacyBranchYard lengthM=0 shunt=notReached crossingSec=0 cuts=0 workSec=0"),
        FreightTonnageAuditCase("ft-09-west-flat-over-rating-reject", "s07-west-flat-single-reject", FreightTonnageRequest("twWestFlat", "traR100", "twCementHopper", 30, 40, DRY, "twWestFlatYard", 15, 10), "ft-09-west-flat-over-rating-reject region=taiwan corridor=twWestFlat lead=traR100 weather=dry equivGrade=6 ratedSingle=1724 adhesion=1000 effectiveSingle=1724 combined=1724 trailing=1860 axle=ok verdict=overRatingRejected helper=none parts=0 siding=twWestFlatYard lengthM=0 shunt=notReached crossingSec=0 cuts=0 workSec=0"),
        FreightTonnageAuditCase("ft-10-rovaniemi-sr3-double-timber", "s08-rovaniemi-sr3-timber", FreightTonnageRequest("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", 30, 66, DRY, "fiRovaniemiTimberYard", 20, 12), "ft-10-rovaniemi-sr3-double-timber region=finland corridor=fiRovaniemiTimber lead=vrSr3 weather=dry equivGrade=12 ratedSingle=2057 adhesion=1000 effectiveSingle=2057 combined=4114 trailing=2700 axle=ok verdict=requireBankingHelper helper=vrSr3 parts=1 siding=fiRovaniemiTimberYard lengthM=619 shunt=clear crossingSec=114 cuts=1 workSec=1620"),
        FreightTonnageAuditCase("ft-11-rovaniemi-ice-split", "s08-rovaniemi-sr3-timber", FreightTonnageRequest("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", 40, 66, FreightTonnageWeather.ARCTIC_SNOW_ICE, "fiRovaniemiTimberYard", 20, 12), "ft-11-rovaniemi-ice-split region=finland corridor=fiRovaniemiTimber lead=vrSr3 weather=arcticSnowIce equivGrade=12 ratedSingle=2057 adhesion=800 effectiveSingle=1645 combined=3290 trailing=3600 axle=ok verdict=splitConsistRequired helper=vrSr3 parts=2 siding=fiRovaniemiTimberYard lengthM=419 shunt=clear crossingSec=78 cuts=1 workSec=3420"),
        FreightTonnageAuditCase("ft-12-ore-buffer-margin-short", "s09-ore-buffer-margin", FreightTonnageRequest("fiRovaniemiOre", "vrSr2", "fiOreHopper", 20, 75, DRY, "fiOreLoadingSiding", 15, 10), "ft-12-ore-buffer-margin-short region=finland corridor=fiRovaniemiOre lead=vrSr2 weather=dry equivGrade=10 ratedSingle=2047 adhesion=1000 effectiveSingle=2047 combined=4515 trailing=2000 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=fiOreLoadingSiding lengthM=299 shunt=bufferStopMarginShort crossingSec=0 cuts=1 workSec=0"),
        FreightTonnageAuditCase("ft-13-tokaido-ef210-26-fits", "s10-tokaido-siding-boundary", FreightTonnageRequest("jpTokaidoFreight", "jrfEF210", "jpKoki", 26, 21, DRY, "jpNagoyaFreightTerminal", 15, 10), "ft-13-tokaido-ef210-26-fits region=japan corridor=jpTokaidoFreight lead=jrfEF210 weather=dry equivGrade=12 ratedSingle=1546 adhesion=1000 effectiveSingle=1546 combined=1546 trailing=1040 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=jpNagoyaFreightTerminal lengthM=538 shunt=clear crossingSec=0 cuts=1 workSec=900"),
        FreightTonnageAuditCase("ft-14-tokaido-eh500-26-too-long", "s10-tokaido-siding-boundary", FreightTonnageRequest("jpTokaidoFreight", "jrfEH500", "jpKoki", 26, 21, DRY, "jpNagoyaFreightTerminal", 15, 10), "ft-14-tokaido-eh500-26-too-long region=japan corridor=jpTokaidoFreight lead=jrfEH500 weather=dry equivGrade=12 ratedSingle=2156 adhesion=1000 effectiveSingle=2156 combined=2156 trailing=1040 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=jpNagoyaFreightTerminal lengthM=545 shunt=consistTooLongForSiding crossingSec=0 cuts=1 workSec=0"),
        FreightTonnageAuditCase("ft-15-senohachi-ef210-banker", "s11-senohachi-banker", FreightTonnageRequest("jpSanyoSenohachi", "jrfEF210", "jpKoki", 26, 21, DRY, "jpHiroshimaFreightTerminal", 15, 10), "ft-15-senohachi-ef210-banker region=japan corridor=jpSanyoSenohachi lead=jrfEF210 weather=dry equivGrade=26 ratedSingle=738 adhesion=1000 effectiveSingle=738 combined=1476 trailing=1040 axle=ok verdict=requireBankingHelper helper=jrfEF210 parts=1 siding=jpHiroshimaFreightTerminal lengthM=538 shunt=clear crossingSec=0 cuts=1 workSec=1620"),
        FreightTonnageAuditCase("ft-16-hk-sandbox-yard-overspeed", "s12-hk-east-rail-sandbox", FreightTonnageRequest("hkEastRailFreight", "hkSandboxDiesel", "hkTankWagon", 25, 45, DRY, "hkHungHomFreightYard", 20, 20), "ft-16-hk-sandbox-yard-overspeed region=hongKong corridor=hkEastRailFreight lead=hkSandboxDiesel weather=dry equivGrade=10 ratedSingle=2007 adhesion=1000 effectiveSingle=2007 combined=2007 trailing=1750 axle=ok verdict=singleLocoWithinRating helper=none parts=1 siding=hkHungHomFreightYard lengthM=393 shunt=yardEntrySpeedTooHigh crossingSec=73 cuts=1 workSec=0"),
    )
}

// MARK: - The engine (decision 1562)

/**
 * Pure integer arithmetic over [FreightTonnageRegistry]. Order of a
 * judgement ([evaluate]): validate ids, gauges and regions; equivalent
 * ruling grade = steepest grade + curve factor / radius (rounded up);
 * rated trailing tons = floor(effort / resistance of one tonne) minus the
 * locomotive's own mass; adhesion floor; axle load, then single, helper,
 * split or refuse; then the siding gate.
 */
object RailFreightShuntingEngine {
    // Swift traps on overflow: so do these.
    private fun add(a: Long, b: Long): Long = Math.addExact(a, b)
    private fun sub(a: Long, b: Long): Long = Math.subtractExact(a, b)
    private fun mul(a: Long, b: Long): Long = Math.multiplyExact(a, b)

    private fun refuse(error: RailFreightShuntingError): Nothing = throw RailFreightShuntingException(error)

    // MARK: Physics

    /** Curve factor of a gauge (game default). */
    fun curveFactor(gauge: FreightTonnageGauge): Long = when (gauge) {
        FreightTonnageGauge.NARROW_762 -> R.CURVE_FACTOR_NARROW_762
        FreightTonnageGauge.CAPE_1067 -> R.CURVE_FACTOR_CAPE_1067
        FreightTonnageGauge.STANDARD_1435 -> R.CURVE_FACTOR_STANDARD_1435
        FreightTonnageGauge.BROAD_1524 -> R.CURVE_FACTOR_BROAD_1524
    }

    /** Equivalent grade of the sharpest curve, permille, rounded up. */
    fun curveEquivalentPermille(gauge: FreightTonnageGauge, radiusM: Long): Long {
        if (radiusM < R.CURVE_RADIUS_FLOOR_M) refuse(RailFreightShuntingError.InvalidCorridor("radius $radiusM below floor"))
        return sub(add(curveFactor(gauge), radiusM), 1) / radiusM
    }

    /** Steepest grade plus the equivalent grade of the sharpest curve. */
    fun equivalentGradePermille(corridor: FreightTonnageCorridor): Long {
        if (corridor.maxGradePermille < 0 || corridor.maxGradePermille > R.GRADE_CEILING_PERMILLE) {
            refuse(RailFreightShuntingError.InvalidCorridor(corridor.id))
        }
        return add(corridor.maxGradePermille, curveEquivalentPermille(corridor.gauge, corridor.minCurveRadiusM))
    }

    /** Davis-style basic resistance of one tonne at a speed, millinewton. */
    fun basicResistanceMilliNewtonPerTonne(speedKmh: Long): Long = add(
        add(R.DAVIS_A_MILLI_NEWTON_PER_TONNE, mul(R.DAVIS_B_MILLI_NEWTON_PER_TONNE_PER_KMH, speedKmh)),
        mul(mul(R.DAVIS_C_MILLI_NEWTON_PER_TONNE_PER_KMH_SQUARED, speedKmh), speedKmh),
    )

    /** Resistance of one tonne on the equivalent grade at a speed, micronewton. */
    fun resistanceMicroNewtonPerTonne(equivalentGradePermille: Long, speedKmh: Long): Long = add(
        mul(basicResistanceMilliNewtonPerTonne(speedKmh), R.MICRO_NEWTON_PER_MILLI_NEWTON),
        mul(equivalentGradePermille, R.GRAVITY_MICRO_NEWTON_PER_TONNE_PER_PERMILLE),
    )

    /** Heaviest whole train (locomotive + wagons) the effort can hold, tons. */
    fun maxTrainTons(tractiveEffortKN: Long, equivalentGradePermille: Long, speedKmh: Long): Long {
        val effort = mul(tractiveEffortKN, R.MICRO_NEWTON_PER_KILO_NEWTON)
        return effort / resistanceMicroNewtonPerTonne(equivalentGradePermille, speedKmh)
    }

    /** Trailing tons one locomotive may take on dry rail: train minus itself. */
    fun ratedTrailingTons(locomotive: FreightTonnageLocomotive, equivalentGradePermille: Long, speedKmh: Long): Long {
        val train = maxTrainTons(locomotive.tractiveEffortKN, equivalentGradePermille, speedKmh)
        return maxOf(0L, sub(train, locomotive.massTons))
    }

    /** The rating on a reduced-adhesion rail, floored. */
    fun adhesionAdjusted(tons: Long, adhesionPermille: Long): Long = mul(tons, adhesionPermille) / R.PERMILLE_WHOLE

    fun adhesionPermille(weather: FreightTonnageWeather): Long = when (weather) {
        FreightTonnageWeather.DRY -> R.ADHESION_DRY_PERMILLE
        FreightTonnageWeather.TYPHOON_RAIN -> R.ADHESION_TYPHOON_RAIN_PERMILLE
        FreightTonnageWeather.ARCTIC_SNOW_ICE -> R.ADHESION_ARCTIC_SNOW_ICE_PERMILLE
    }

    fun bufferMarginM(cargo: FreightTonnageCargoClass): Long = when (cargo) {
        FreightTonnageCargoClass.HAZARDOUS -> R.BUFFER_MARGIN_HAZARDOUS_M
        FreightTonnageCargoClass.CEMENT_BULK, FreightTonnageCargoClass.AGGREGATE,
        FreightTonnageCargoClass.TIMBER, FreightTonnageCargoClass.ORE,
        -> R.BUFFER_MARGIN_BULK_M
        FreightTonnageCargoClass.CONTAINER -> R.BUFFER_MARGIN_CONTAINER_M
    }

    /** Gross tons spread over the axles stay within the limit (kilograms). */
    fun axleWithinLimit(grossTons: Long, axles: Long, limitKg: Long): Boolean =
        mul(grossTons, R.KILOGRAMS_PER_TONNE) <= mul(axles, limitKg)

    /** Seconds a movement of `lengthM` at `speedKmh` keeps a crossing of `widthM` closed, rounded up; 0 when there is no crossing. */
    fun crossingOccupancySeconds(lengthM: Long, widthM: Long, speedKmh: Long): Long {
        if (widthM <= 0) return 0
        val numerator = mul(add(lengthM, widthM), R.SECONDS_PER_HOUR)
        val denominator = mul(speedKmh, R.METRES_PER_KILOMETRE)
        return sub(add(numerator, denominator), 1) / denominator
    }

    // MARK: Validation

    private fun validate(locomotive: FreightTonnageLocomotive) {
        if (!(locomotive.massTons > 0 && locomotive.axles > 0 && locomotive.lengthM > 0 &&
                locomotive.tractiveEffortKN > 0 && locomotive.tractiveEffortKN <= R.TRACTIVE_EFFORT_CEILING_KN)
        ) {
            refuse(RailFreightShuntingError.InvalidLocomotive(locomotive.id))
        }
    }

    private fun validate(wagon: FreightTonnageWagon) {
        if (!(wagon.axles > 0 && wagon.tareTons > 0 && wagon.payloadCapacityTons >= 0 && wagon.lengthM > 0)) {
            refuse(RailFreightShuntingError.InvalidWagon(wagon.id))
        }
    }

    private fun validate(corridor: FreightTonnageCorridor) {
        if (!(corridor.rulingSpeedKmh > 0 && corridor.rulingSpeedKmh <= R.SPEED_CEILING_KMH && corridor.axleLoadLimitKg > 0)) {
            refuse(RailFreightShuntingError.InvalidCorridor(corridor.id))
        }
    }

    private fun validate(siding: RailFreightShuntingSiding) {
        if (!(siding.effectiveLengthM > 0 && siding.axleLoadLimitKg > 0 && siding.levelCrossingWidthM >= 0)) {
            refuse(RailFreightShuntingError.InvalidSiding(siding.id))
        }
    }

    private fun validate(request: FreightTonnageRequest, wagon: FreightTonnageWagon) {
        if (request.wagonCount <= 0 || request.wagonCount > R.WAGON_COUNT_CEILING) {
            refuse(RailFreightShuntingError.InvalidRequest("wagonCount ${request.wagonCount}"))
        }
        if (request.payloadTonsPerWagon < 0 || request.payloadTonsPerWagon > wagon.payloadCapacityTons) {
            refuse(RailFreightShuntingError.InvalidRequest("payload ${request.payloadTonsPerWagon}"))
        }
        if (!(request.pushSpeedKmh > 0 && request.pushSpeedKmh <= R.SPEED_CEILING_KMH &&
                request.yardEntrySpeedKmh > 0 && request.yardEntrySpeedKmh <= R.SPEED_CEILING_KMH)
        ) {
            refuse(RailFreightShuntingError.InvalidRequest("speed"))
        }
    }

    // MARK: Judgement

    /** The whole judgement of one request; throws [RailFreightShuntingException] when it is refused. */
    fun evaluate(request: FreightTonnageRequest, catalog: FreightTonnageCatalog = FreightTonnageCatalog.standard): FreightTonnageResult {
        val corridor = catalog.corridors.firstOrNull { it.id == request.corridorId }
            ?: refuse(RailFreightShuntingError.UnknownCorridor(request.corridorId))
        val lead = catalog.locomotives.firstOrNull { it.id == request.leadLocomotiveId }
            ?: refuse(RailFreightShuntingError.UnknownLocomotive(request.leadLocomotiveId))
        val wagon = catalog.wagons.firstOrNull { it.id == request.wagonId }
            ?: refuse(RailFreightShuntingError.UnknownWagon(request.wagonId))
        val siding = catalog.sidings.firstOrNull { it.id == request.sidingId }
            ?: refuse(RailFreightShuntingError.UnknownSiding(request.sidingId))
        val helper: FreightTonnageLocomotive? = corridor.helperLocomotiveId?.let { helperId ->
            catalog.locomotives.firstOrNull { it.id == helperId } ?: refuse(RailFreightShuntingError.UnknownLocomotive(helperId))
        }
        validate(corridor)
        validate(lead)
        if (helper != null) validate(helper)
        validate(wagon)
        validate(siding)
        validate(request, wagon)
        for (gauge in listOf(lead.gauge, wagon.gauge, siding.gauge, helper?.gauge ?: corridor.gauge)) {
            if (gauge != corridor.gauge) refuse(RailFreightShuntingError.GaugeMismatch(corridor.id))
        }
        if (siding.region != corridor.region) refuse(RailFreightShuntingError.RegionMismatch(siding.id))

        val grade = equivalentGradePermille(corridor)
        val speed = corridor.rulingSpeedKmh
        val adhesion = adhesionPermille(request.weather)
        val ratedSingle = ratedTrailingTons(lead, grade, speed)
        val effectiveSingle = adhesionAdjusted(ratedSingle, adhesion)
        var combined = effectiveSingle
        if (helper != null) {
            combined = add(combined, adhesionAdjusted(ratedTrailingTons(helper, grade, speed), adhesion))
        }
        val wagonGross = add(wagon.tareTons, request.payloadTonsPerWagon)
        val trailing = mul(wagonGross, request.wagonCount)

        val limit = corridor.axleLoadLimitKg
        var axle = FreightTonnageAxleCheck.OK
        if (!axleWithinLimit(lead.massTons, lead.axles, limit)) {
            axle = FreightTonnageAxleCheck.LEAD
        } else if (helper != null && !axleWithinLimit(helper.massTons, helper.axles, limit)) {
            axle = FreightTonnageAxleCheck.HELPER
        } else if (!axleWithinLimit(wagonGross, wagon.axles, limit)) {
            axle = FreightTonnageAxleCheck.WAGON
        }

        val verdict: FreightTonnageVerdict
        var usedHelper: String? = null
        var parts = 1L
        if (axle != FreightTonnageAxleCheck.OK) {
            verdict = FreightTonnageVerdict.AXLE_LOAD_EXCEEDED
            parts = 0
        } else if (trailing <= effectiveSingle) {
            verdict = FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING
        } else if (helper != null && trailing <= combined) {
            verdict = FreightTonnageVerdict.REQUIRE_BANKING_HELPER
            usedHelper = helper.id
        } else if (corridor.splitAllowed) {
            val partRating = if (helper == null) effectiveSingle else combined
            val wagonsPerPart = partRating / wagonGross
            if (wagonsPerPart == 0L) {
                verdict = FreightTonnageVerdict.OVER_RATING_REJECTED
                parts = 0
            } else {
                verdict = FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED
                usedHelper = helper?.id
                parts = sub(add(request.wagonCount, wagonsPerPart), 1) / wagonsPerPart
            }
        } else {
            verdict = FreightTonnageVerdict.OVER_RATING_REJECTED
            parts = 0
        }

        var lengthM = 0L
        var shunting = RailFreightShuntingVerdict.NOT_REACHED
        var crossingSeconds = 0L
        var cuts = 0L
        var work = 0L
        if (parts > 0) {
            val partWagons = sub(add(request.wagonCount, parts), 1) / parts
            lengthM = add(lead.lengthM, mul(partWagons, wagon.lengthM))
            crossingSeconds = crossingOccupancySeconds(lengthM, siding.levelCrossingWidthM, request.pushSpeedKmh)
            cuts = 1
            if (usedHelper != null) {
                work = add(work, R.HELPER_ATTACH_SECONDS + R.HELPER_DETACH_SECONDS)
            }
            work = add(work, mul(parts - 1, R.SPLIT_PART_EXTRA_SECONDS))
            if (!axleWithinLimit(lead.massTons, lead.axles, siding.axleLoadLimitKg) ||
                !axleWithinLimit(wagonGross, wagon.axles, siding.axleLoadLimitKg)
            ) {
                shunting = RailFreightShuntingVerdict.SIDING_AXLE_LOAD_EXCEEDED
            } else if (lengthM > siding.effectiveLengthM) {
                shunting = RailFreightShuntingVerdict.CONSIST_TOO_LONG_FOR_SIDING
            } else if (add(lengthM, bufferMarginM(wagon.cargo)) > siding.effectiveLengthM) {
                shunting = RailFreightShuntingVerdict.BUFFER_STOP_MARGIN_SHORT
            } else if (request.pushSpeedKmh > R.MAX_PUSH_SHUNT_SPEED_KMH) {
                shunting = RailFreightShuntingVerdict.PUSH_SPEED_TOO_HIGH
            } else if (request.yardEntrySpeedKmh > R.MAX_YARD_ENTRY_SPEED_KMH) {
                shunting = RailFreightShuntingVerdict.YARD_ENTRY_SPEED_TOO_HIGH
            } else if (crossingSeconds > R.CROSSING_OCCUPANCY_LIMIT_SECONDS) {
                shunting = RailFreightShuntingVerdict.CROSSING_CUT_REQUIRED
                cuts = sub(add(crossingSeconds, R.CROSSING_OCCUPANCY_LIMIT_SECONDS), 1) / R.CROSSING_OCCUPANCY_LIMIT_SECONDS
            } else {
                shunting = RailFreightShuntingVerdict.CLEAR
            }
            if (shunting == RailFreightShuntingVerdict.CLEAR || shunting == RailFreightShuntingVerdict.CROSSING_CUT_REQUIRED) {
                work = add(work, add(R.SIDING_SPOT_SECONDS, mul(cuts - 1, R.CROSSING_CUT_EXTRA_SECONDS)))
            }
        }

        return FreightTonnageResult(
            region = corridor.region, corridorId = corridor.id, leadLocomotiveId = lead.id, weather = request.weather,
            equivalentGradePermille = grade, ratedSingleTons = ratedSingle, adhesionPermille = adhesion,
            effectiveSingleTons = effectiveSingle, combinedTons = combined, trailingTons = trailing, axleCheck = axle,
            verdict = verdict, helperLocomotiveId = usedHelper, parts = parts, sidingId = siding.id, consistLengthM = lengthM,
            shunting = shunting, crossingOccupancySeconds = crossingSeconds, crossingCuts = cuts, shuntingWorkSeconds = work,
        )
    }

    // MARK: Reference lines

    /** The canonical one-line form of a result. */
    fun canonicalLine(id: String, result: FreightTonnageResult): String = listOf(
        id,
        "region=${result.region.raw}",
        "corridor=${result.corridorId}",
        "lead=${result.leadLocomotiveId}",
        "weather=${result.weather.raw}",
        "equivGrade=${result.equivalentGradePermille}",
        "ratedSingle=${result.ratedSingleTons}",
        "adhesion=${result.adhesionPermille}",
        "effectiveSingle=${result.effectiveSingleTons}",
        "combined=${result.combinedTons}",
        "trailing=${result.trailingTons}",
        "axle=${result.axleCheck.raw}",
        "verdict=${result.verdict.raw}",
        "helper=${result.helperLocomotiveId ?: "none"}",
        "parts=${result.parts}",
        "siding=${result.sidingId}",
        "lengthM=${result.consistLengthM}",
        "shunt=${result.shunting.raw}",
        "crossingSec=${result.crossingOccupancySeconds}",
        "cuts=${result.crossingCuts}",
        "workSec=${result.shuntingWorkSeconds}",
    ).joinToString(" ")

    /** The 16 reference cases computed now, in registry order. */
    fun referenceLines(): List<String> = R.standardAuditCases.map { canonicalLine(it.id, evaluate(it.request)) }

    /** The 16 lines the registry pins. */
    fun expectedReferenceLines(): List<String> = R.standardAuditCases.map { it.expectedLine }

    /** One audited case: what the registry pins and what the engine computes. */
    data class AuditOutcome(val id: String, val expected: String, val actual: String) {
        val passed: Boolean get() = expected == actual
    }

    /** Every reference case recomputed; an evaluation error becomes the actual line `error <description>`. */
    fun auditStandardCases(): List<AuditOutcome> = R.standardAuditCases.map { item ->
        val actual = try {
            canonicalLine(item.id, evaluate(item.request))
        } catch (refused: RailFreightShuntingException) {
            "error ${refused.error}"
        }
        AuditOutcome(item.id, item.expectedLine, actual)
    }
}
