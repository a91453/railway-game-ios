package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of Phase 7 groundwork and decisions 153, 168,
 * 169, 224, 225, 227, 252, 286, 515, 951, 961, 970, 986, 1138, 1805 and 1855):
 * the train type handle, traction classification, capacity / load-limit /
 * fare-class / door-exchange helpers of
 * `Sources/GameCore/Railway/TrainType.swift`, rule for rule.
 *
 * Reuses `TrainTypeCatalog`, `TrainTypeSpec`, `TrainFamily`, `TrainTypeOffer`,
 * `RollingStockPricing`, `TrainPerformance`, `RollingStockTrackSystem`,
 * `RollingStockType`, `TrainGauge`, `ServiceDwellEngine`, `DoorCrowdingEngine`
 * and `MultiRegionJson`. Pure values, exact 64-bit integers; GameCore stays
 * the sole authority for a running game. Change iOS first: the tests lock the
 * Swift source.
 */

/** What moves a train and determines its acoustic class (`TrainTraction`, decision 1805). */
internal enum class TrainTraction(val rawValue: Int) {
    RUBBER_TYRE(0),
    ELECTRIC_MULTIPLE(1),
    ELECTRIC_LOCO_HAULED(2),
    DIESEL_MULTIPLE(3),
    DIESEL_LOCO_HAULED(4),
    STEAM(5),
    HIGH_SPEED(6),
    ;

    /** Whether this traction burns fuel on the train (`TrainTraction.isDieselOrSteam`). */
    val isDieselOrSteam: Boolean
        get() = when (this) {
            DIESEL_MULTIPLE, DIESEL_LOCO_HAULED, STEAM -> true
            RUBBER_TYRE, ELECTRIC_MULTIPLE, ELECTRIC_LOCO_HAULED, HIGH_SPEED -> false
        }
}

/**
 * A built-in type of train car, backed by its row in [TrainTypeCatalog.builtIn]
 * (`TrainType`, decision 225).
 */
@JvmInline
internal value class TrainType private constructor(internal val row: Int) : MultiRegionEncodable {
    /** Its save / golden / replay code (`TrainType.rawValue`). */
    val rawValue: String get() = TrainTypeCatalog.builtIn[row].code

    /** Its catalog row (`TrainType.spec`). */
    val spec: TrainTypeSpec get() = TrainTypeCatalog.builtIn[row]

    val ratedCapacityPerCar: Long get() = spec.ratedCapacityPerCar
    val overloads: Boolean get() = spec.overloads
    val fareClass: Long get() = spec.fareClass
    val loadLimit: Long get() = spec.loadLimit
    val doorsPerCar: Long get() = spec.doorsPerCar
    val performance: TrainPerformance? get() = spec.performance
    val carLength: Long get() = spec.carLength
    val family: TrainFamily get() = spec.family
    val isHighSpeed: Boolean get() = spec.family == TrainFamily.HIGH_SPEED
    val isSightseeing: Boolean get() = spec.isSightseeing
    val sightseeingStars: Int get() = spec.sightseeingStars
    val climbsMountains: Boolean get() = spec.climbsMountains
    val trackSystem: RollingStockTrackSystem get() = spec.trackSystem
    val gauge: TrainGauge? get() = spec.gauge
    val pricing: RollingStockPricing get() = spec.pricing

    /** What moves a train of this type (`TrainType.traction`, decision 1805). */
    val traction: TrainTraction
        get() = when (this) {
            APM, MONORAIL, SKY_RAIL -> TrainTraction.RUBBER_TYRE
            E200_CHU_KUANG, E500_CHU_KUANG, MING_RI, FORMOSA_STAR, PUSH_PULL -> TrainTraction.ELECTRIC_LOCO_HAULED
            DR1000, DR3100 -> TrainTraction.DIESEL_MULTIPLE
            R100_CHU_KUANG, R200_CHU_KUANG, BLUE_TRAIN, ALISHAN -> TrainTraction.DIESEL_LOCO_HAULED
            STEAM, MIDSUMMER_FORMOSA -> TrainTraction.STEAM
            HIGH_SPEED -> TrainTraction.HIGH_SPEED
            else -> TrainTraction.ELECTRIC_MULTIPLE
        }

    /** Encodes its raw string code (`TrainType.encode(to:)`). */
    override fun toJson(): JsonValue = MultiRegionJson.text(rawValue)

    /** Converts to decision 2126's [RollingStockType]. */
    fun toRollingStockType(): RollingStockType =
        checkNotNull(RollingStockType.ofCode(rawValue)) { "Missing RollingStockType for $rawValue" }

    companion object {
        /** The type with code [rawValue], or `null` (`TrainType.init?(rawValue:)`). */
        fun fromRawValue(rawValue: String): TrainType? =
            TrainTypeCatalog.rowByCode[rawValue]?.let(::TrainType)

        private fun listed(code: String): TrainType =
            checkNotNull(fromRawValue(code)) { "No train type has the code $code." }

        /** Every type in catalog order (`TrainType.allCases`). */
        val allCases: List<TrainType> = TrainTypeCatalog.builtIn.indices.map(::TrainType)

        val A: TrainType = listed("A")
        val B: TrainType = listed("B")
        val C: TrainType = listed("C")
        val L: TrainType = listed("L")
        val D: TrainType = listed("D")
        val APM: TrainType = listed("APM")
        val MAGLEV: TrainType = listed("MAGLEV")
        val SKY_RAIL: TrainType = listed("SKYRAIL")
        val MONORAIL: TrainType = listed("MONORAIL")
        val STEAM: TrainType = listed("STEAM")
        val HIGH_SPEED: TrainType = listed("HSR")
        val EMU3000: TrainType = listed("EMU3000")
        val EMU100: TrainType = listed("EMU100")
        val E200_CHU_KUANG: TrainType = listed("E200CK")
        val E500_CHU_KUANG: TrainType = listed("E500CK")
        val R100_CHU_KUANG: TrainType = listed("R100CK")
        val R200_CHU_KUANG: TrainType = listed("R200CK")
        val HAI_FENG: TrainType = listed("HAIFENG")
        val BLUE_TRAIN: TrainType = listed("BLUE")
        val SHAN_LAN: TrainType = listed("SHANLAN")
        val MING_RI: TrainType = listed("MINGRI")
        val FORMOSA_STAR: TrainType = listed("STAR")
        val MIDSUMMER_FORMOSA: TrainType = listed("SUMMER")
        val ALISHAN: TrainType = listed("ALISHAN")
        val TAROKO: TrainType = listed("TAROKO")
        val PUYUMA: TrainType = listed("PUYUMA")
        val EMU800: TrainType = listed("EMU800")
        val PUSH_PULL: TrainType = listed("PUSHPULL")
        val DR3100: TrainType = listed("DR3100")
        val DR1000: TrainType = listed("DR1000")
        val C381: TrainType = listed("C381")
        val KEIKYU_NEW1000: TrainType = listed("KEIKYU1000")
        val JR_EAST_COMMUTER: TrainType = listed("JREAST20")

        /** Reference main types (`TrainType.main`). */
        val main: List<TrainType> = allCases.filter { it.spec.offer == TrainTypeOffer.REFERENCE_MAIN }

        /** Reference main and extra types (`TrainType.reference`). */
        val reference: List<TrainType> = allCases.filter {
            it.spec.offer == TrainTypeOffer.REFERENCE_MAIN || it.spec.offer == TrainTypeOffer.REFERENCE_EXTRA
        }

        /** Types offered in a world without an era (`TrainType.offered`). */
        val offered: List<TrainType> = allCases.filter { it.spec.offer != TrainTypeOffer.ERA_ONLY }

        /** Default type for a new reference line (`TrainType.referenceDefault`). */
        val REFERENCE_DEFAULT: TrainType = B

        fun fromRollingStockType(type: RollingStockType): TrainType = listed(type.code)

        /** Decodes a single-value string code (`TrainType.init(from:)`). */
        fun fromJson(json: JsonValue): TrainType {
            val code = MultiRegionJson.asText(json)
            return fromRawValue(code)
                ?: throw MultiRegionDecodingException("Cannot initialize TrainType from invalid String value $code")
        }

        fun fromJson(text: String): TrainType = fromJson(MultiRegionJson.parse(text))
    }
}

/** Pure train-type and capacity helpers from `TrainType.swift`. */
internal object TrainTypeEngine {
    /** Standard car rated capacity when a train has no type (`Train.ratedCapacityPerCar`). */
    const val STANDARD_RATED_CAPACITY_PER_CAR: Long = 320L

    /** Default fare class in thousandths of the trip's fare (`Train.standardFareClass`, decision 1138). */
    const val STANDARD_FARE_CLASS: Long = 1_000L

    /** Allowed fare class range (`Train.fareClasses`, decision 1138). */
    val FARE_CLASSES: LongRange = 100L..10_000L

    /** Allowed load limit range (`Train.loadLimits`, decision 1138). */
    val LOAD_LIMITS: LongRange = 1_000L..2_000L

    /** `rated` passengers at `loadLimit` thousandths, rounded half up (`Train.capacity(rated:loadLimit:)`). */
    fun capacity(rated: Long, loadLimit: Long): Long =
        Math.addExact(Math.multiplyExact(rated, loadLimit), 500L) / 1_000L

    /** Pre-decision-1138 load limit (`Train.legacyLoadLimit(overloads:)`). */
    fun legacyLoadLimit(overloads: Boolean): Long = if (overloads) 1_100L else 1_000L

    /** Pre-decision-1138 load limit for [of] (`Train.legacyLoadLimit(of:)`). */
    fun legacyLoadLimit(of: TrainType?): Long = legacyLoadLimit(overloads = of?.overloads ?: true)

    /** Purchase fare class for [of] (`Train.fareClass(of:)`). */
    fun fareClass(of: TrainType?): Long = of?.fareClass ?: STANDARD_FARE_CLASS

    /** Purchase load limit for [of] (`Train.loadLimit(of:)`). */
    fun loadLimit(of: TrainType?): Long = of?.loadLimit ?: legacyLoadLimit(of = null)

    /** Traction for a train of [of] (`Train.traction`). */
    fun traction(of: TrainType?): TrainTraction = of?.traction ?: TrainTraction.ELECTRIC_MULTIPLE

    /** Rated capacity per car for [of] (`Train.ratedCapacityPerCar`). */
    fun ratedCapacityPerCar(of: TrainType?): Long = of?.ratedCapacityPerCar ?: STANDARD_RATED_CAPACITY_PER_CAR

    /** Doors per car for [of] (`Train.doorsPerCar`). */
    fun doorsPerCar(of: TrainType?): Long = of?.doorsPerCar ?: ServiceDwellEngine.DOORS_PER_CAR

    /** Boarding / alighting rate in passengers per second (`Train.passengersPerSecond`). */
    fun passengersPerSecond(of: TrainType?, cars: Int): Long =
        Math.multiplyExact(
            Math.multiplyExact(ServiceDwellEngine.PASSENGERS_PER_DOOR_PER_SECOND, doorsPerCar(of)),
            cars.toLong(),
        )

    /** Whole seconds [count] passengers take to exchange in [crowd] thousandths (`Train.exchangeSeconds`). */
    fun exchangeSeconds(count: Long, of: TrainType?, cars: Int, crowd: Long = 0L): Long =
        DoorCrowdingEngine.exchangeSeconds(count = count, rate = passengersPerSecond(of, cars), crowd = crowd)
}
