package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of decisions 153, 168, 169, 180, 224, 225, 227,
 * 252, 286, 515, 951, 961, 970, 986, 1138 and 1855): the 33-row built-in train
 * type catalog of `Sources/GameCore/Railway/TrainTypeCatalog.swift`, rule for
 * rule.
 *
 * Reuses `TrainPerformance` (decision 2178), `WorldCoordinate.UNITS_PER_METRE`
 * (decision 2148), `Money` (decision 2119), `RollingStockTrackSystem`,
 * `RollingStockFamily`, `RollingStockOffer` (decision 2126), and `TrainGauge`.
 * Pure values, exact 64-bit integers; GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** A family of train types: the catalogue's tabs (`TrainFamily`, decision 224). */
internal enum class TrainFamily {
    METRO,
    RAILWAY,
    HIGH_SPEED,
    SPECIAL,
    ;

    fun toRollingStock(): RollingStockFamily = when (this) {
        METRO -> RollingStockFamily.METRO
        RAILWAY -> RollingStockFamily.RAILWAY
        HIGH_SPEED -> RollingStockFamily.HIGH_SPEED
        SPECIAL -> RollingStockFamily.SPECIAL
    }

    companion object {
        fun fromRollingStock(family: RollingStockFamily): TrainFamily = when (family) {
            RollingStockFamily.METRO -> METRO
            RollingStockFamily.RAILWAY -> RAILWAY
            RollingStockFamily.HIGH_SPEED -> HIGH_SPEED
            RollingStockFamily.SPECIAL -> SPECIAL
        }
    }
}

/** Where a train type is offered (`TrainTypeOffer`, decisions 153, 168, 169 & 1855). */
internal enum class TrainTypeOffer {
    REFERENCE_MAIN,
    REFERENCE_EXTRA,
    ADDED,
    ERA_ONLY,
    ;

    fun toRollingStock(): RollingStockOffer = when (this) {
        REFERENCE_MAIN -> RollingStockOffer.REFERENCE_MAIN
        REFERENCE_EXTRA -> RollingStockOffer.REFERENCE_EXTRA
        ADDED -> RollingStockOffer.ADDED
        ERA_ONLY -> RollingStockOffer.ERA_ONLY
    }

    companion object {
        fun fromRollingStock(offer: RollingStockOffer): TrainTypeOffer = when (offer) {
            RollingStockOffer.REFERENCE_MAIN -> REFERENCE_MAIN
            RollingStockOffer.REFERENCE_EXTRA -> REFERENCE_EXTRA
            RollingStockOffer.ADDED -> ADDED
            RollingStockOffer.ERA_ONLY -> ERA_ONLY
        }
    }
}

/** What one type of train costs to buy and run (`RollingStockPricing`, decision 180 / 499). */
internal data class RollingStockPricing(
    /** First car price in cents of NT$. */
    val firstCar: Money,
    /** Each additional car price in cents of NT$. */
    val eachCar: Money,
    /** Operating cost weight relative to standard 1,000, in thousandths. */
    val operatingPermille: Long,
) {
    companion object {
        fun fromDollars(firstDollars: Long, carDollars: Long, operatingPermille: Long): RollingStockPricing =
            RollingStockPricing(
                firstCar = Money(Math.multiplyExact(firstDollars, 100L)),
                eachCar = Money(Math.multiplyExact(carDollars, 100L)),
                operatingPermille = operatingPermille,
            )
    }
}

/** One row of [TrainTypeCatalog.builtIn] (`TrainTypeSpec`, decision 225). */
internal data class TrainTypeSpec(
    val code: String,
    val family: TrainFamily,
    val offer: TrainTypeOffer,
    val ratedCapacityPerCar: Long,
    val doorsPerCar: Long,
    val overloads: Boolean,
    val performance: TrainPerformance?,
    val fareClass: Long,
    val loadLimit: Long,
    val pricing: RollingStockPricing,
    val carLength: Long,
    val sightseeingStars: Int,
    val climbsMountains: Boolean,
    val trackSystem: RollingStockTrackSystem,
    val gauge: TrainGauge?,
) {
    /** Whether it is a sightseeing train (`TrainTypeSpec.isSightseeing`, decision 286). */
    val isSightseeing: Boolean get() = sightseeingStars > 0

    companion object {
        /** `metres.tenths` metres in world units (64 per metre), rounded to nearest (`TrainTypeSpec.worldUnits`). */
        fun worldUnits(metres: Long, tenths: Long): Long =
            Math.addExact(
                Math.multiplyExact(
                    Math.addExact(Math.multiplyExact(metres, 10L), tenths),
                    WorldCoordinate.UNITS_PER_METRE,
                ),
                5L,
            ) / 10L

        internal fun row(
            code: String,
            family: TrainFamily,
            offer: TrainTypeOffer,
            capacity: Long,
            doors: Long,
            overloads: Boolean,
            performance: TrainPerformance?,
            firstDollars: Long,
            carDollars: Long,
            operatingPermille: Long,
            carMetres: Long,
            carTenths: Long,
            sightseeingStars: Int = 0,
            climbsMountains: Boolean = false,
            trackSystem: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
            gauge: TrainGauge? = null,
            fareClass: Long = TrainTypeEngine.STANDARD_FARE_CLASS,
            loadLimit: Long? = null,
        ): TrainTypeSpec = TrainTypeSpec(
            code = code,
            family = family,
            offer = offer,
            ratedCapacityPerCar = capacity,
            doorsPerCar = doors,
            overloads = overloads,
            performance = performance,
            fareClass = fareClass,
            loadLimit = loadLimit ?: TrainTypeEngine.legacyLoadLimit(overloads = overloads),
            pricing = RollingStockPricing.fromDollars(firstDollars, carDollars, operatingPermille),
            carLength = worldUnits(carMetres, carTenths),
            sightseeingStars = sightseeingStars,
            climbsMountains = climbsMountains,
            trackSystem = trackSystem,
            gauge = gauge,
        )
    }
}

/** The 33 built-in train types in exact iOS menu order (`TrainTypeCatalog`, decision 225). */
internal object TrainTypeCatalog {
    /** Sightseeing train star bonuses in hundredths of a star (`Tourism.starsPer*`, decision 286). */
    const val STARS_PER_SIGHTSEEING_TRAIN: Int = 50
    const val STARS_PER_LUXURY_TRAIN: Int = 100
    const val STARS_PER_ROUND_ISLAND_TRAIN: Int = 75
    const val STARS_PER_STEAM_TRAIN: Int = 125

    val builtIn: List<TrainTypeSpec> = listOf(
        TrainTypeSpec.row(
            code = "A", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_MAIN,
            capacity = 310L, doors = 5L, overloads = true, performance = null,
            firstDollars = 450_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 22L, carTenths = 0L,
        ),
        TrainTypeSpec.row(
            code = "B", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_MAIN,
            capacity = 260L, doors = 4L, overloads = true, performance = null,
            firstDollars = 450_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 19L, carTenths = 5L,
        ),
        TrainTypeSpec.row(
            code = "C", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_MAIN,
            capacity = 200L, doors = 4L, overloads = true, performance = null,
            firstDollars = 450_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 19L, carTenths = 0L,
        ),
        TrainTypeSpec.row(
            code = "L", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 243L, doors = 3L, overloads = true, performance = null,
            firstDollars = 270_000L, carDollars = 75_000L, operatingPermille = 700L,
            carMetres = 16L, carTenths = 5L,
        ),
        TrainTypeSpec.row(
            code = "D", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 230L, doors = 5L, overloads = true, performance = null,
            firstDollars = 360_000L, carDollars = 105_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 0L,
        ),
        TrainTypeSpec.row(
            code = "APM", family = TrainFamily.METRO, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 138L, doors = 2L, overloads = true, performance = null,
            firstDollars = 330_000L, carDollars = 90_000L, operatingPermille = 800L,
            carMetres = 12L, carTenths = 5L,
        ),
        TrainTypeSpec.row(
            code = "MAGLEV", family = TrainFamily.SPECIAL, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 240L, doors = 3L, overloads = true, performance = null,
            firstDollars = 1_800_000L, carDollars = 450_000L, operatingPermille = 1_800L,
            carMetres = 15L, carTenths = 0L, trackSystem = RollingStockTrackSystem.MAGLEV,
        ),
        TrainTypeSpec.row(
            code = "SKYRAIL", family = TrainFamily.SPECIAL, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 140L, doors = 2L, overloads = true, performance = null,
            firstDollars = 510_000L, carDollars = 150_000L, operatingPermille = 1_000L,
            carMetres = 12L, carTenths = 0L, trackSystem = RollingStockTrackSystem.SUSPENDED,
        ),
        TrainTypeSpec.row(
            code = "MONORAIL", family = TrainFamily.SPECIAL, offer = TrainTypeOffer.REFERENCE_EXTRA,
            capacity = 224L, doors = 2L, overloads = true, performance = null,
            firstDollars = 480_000L, carDollars = 135_000L, operatingPermille = 1_000L,
            carMetres = 15L, carTenths = 0L, trackSystem = RollingStockTrackSystem.STRADDLE,
        ),
        TrainTypeSpec.row(
            code = "STEAM", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ERA_ONLY,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.STEAM,
            firstDollars = 240_000L, carDollars = 60_000L, operatingPermille = 1_400L,
            carMetres = 8L, carTenths = 0L, gauge = TrainGauge.CAPE,
        ),
        TrainTypeSpec.row(
            code = "HSR", family = TrainFamily.HIGH_SPEED, offer = TrainTypeOffer.ADDED,
            capacity = 80L, doors = 2L, overloads = false, performance = TrainPerformance.HIGH_SPEED,
            firstDollars = 2_700_000L, carDollars = 360_000L, operatingPermille = 2_000L,
            carMetres = 25L, carTenths = 0L, gauge = TrainGauge.SHINKANSEN,
        ),
        TrainTypeSpec.row(
            code = "EMU3000", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 45L, doors = 2L, overloads = true, performance = TrainPerformance.EMU3000,
            firstDollars = 780_000L, carDollars = 165_000L, operatingPermille = 1_200L,
            carMetres = 20L, carTenths = 3L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "EMU100", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 45L, doors = 1L, overloads = true, performance = TrainPerformance.EMU100,
            firstDollars = 600_000L, carDollars = 135_000L, operatingPermille = 1_100L,
            carMetres = 20L, carTenths = 1L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L,
        ),
        TrainTypeSpec.row(
            code = "E200CK", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.E200_CHU_KUANG,
            firstDollars = 660_000L, carDollars = 105_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_200L,
        ),
        TrainTypeSpec.row(
            code = "E500CK", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.E500_CHU_KUANG,
            firstDollars = 900_000L, carDollars = 105_000L, operatingPermille = 1_200L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_200L,
        ),
        TrainTypeSpec.row(
            code = "R100CK", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.R100_CHU_KUANG,
            firstDollars = 480_000L, carDollars = 105_000L, operatingPermille = 1_500L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_200L,
        ),
        TrainTypeSpec.row(
            code = "R200CK", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.R200_CHU_KUANG,
            firstDollars = 840_000L, carDollars = 105_000L, operatingPermille = 1_400L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_200L,
        ),
        TrainTypeSpec.row(
            code = "HAIFENG", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 44L, doors = 3L, overloads = true, performance = TrainPerformance.HAI_FENG,
            firstDollars = 720_000L, carDollars = 150_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 3L, sightseeingStars = STARS_PER_SIGHTSEEING_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 1_800L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "BLUE", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.R100_CHU_KUANG,
            firstDollars = 780_000L, carDollars = 135_000L, operatingPermille = 1_500L,
            carMetres = 20L, carTenths = 0L, sightseeingStars = STARS_PER_SIGHTSEEING_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 1_800L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "SHANLAN", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 44L, doors = 3L, overloads = true, performance = TrainPerformance.HAI_FENG,
            firstDollars = 720_000L, carDollars = 150_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 3L, sightseeingStars = STARS_PER_SIGHTSEEING_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 1_800L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "MINGRI", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 26L, doors = 2L, overloads = true, performance = TrainPerformance.MING_RI,
            firstDollars = 1_200_000L, carDollars = 165_000L, operatingPermille = 1_400L,
            carMetres = 20L, carTenths = 0L, sightseeingStars = STARS_PER_LUXURY_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 2_500L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "STAR", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 29L, doors = 2L, overloads = true, performance = TrainPerformance.FORMOSA_STAR,
            firstDollars = 1_125_000L, carDollars = 135_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 0L, sightseeingStars = STARS_PER_ROUND_ISLAND_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 2_000L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "SUMMER", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 50L, doors = 2L, overloads = true, performance = TrainPerformance.MIDSUMMER_FORMOSA,
            firstDollars = 1_050_000L, carDollars = 105_000L, operatingPermille = 1_650L,
            carMetres = 20L, carTenths = 0L, sightseeingStars = STARS_PER_STEAM_TRAIN,
            gauge = TrainGauge.CAPE, fareClass = 2_000L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "ALISHAN", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 40L, doors = 2L, overloads = true, performance = TrainPerformance.FOREST_RAILWAY,
            firstDollars = 540_000L, carDollars = 90_000L, operatingPermille = 1_500L,
            carMetres = 13L, carTenths = 0L, climbsMountains = true,
            gauge = TrainGauge.FOREST, fareClass = 2_000L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "TAROKO", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 47L, doors = 1L, overloads = true, performance = TrainPerformance.TILTING_TAROKO,
            firstDollars = 840_000L, carDollars = 180_000L, operatingPermille = 1_300L,
            carMetres = 21L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "PUYUMA", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 47L, doors = 1L, overloads = true, performance = TrainPerformance.TILTING_PUYUMA,
            firstDollars = 840_000L, carDollars = 180_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 7L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L, loadLimit = 1_000L,
        ),
        TrainTypeSpec.row(
            code = "EMU800", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 150L, doors = 3L, overloads = true, performance = TrainPerformance.EMU800,
            firstDollars = 540_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 20L, carTenths = 3L, gauge = TrainGauge.CAPE,
            loadLimit = 1_500L,
        ),
        TrainTypeSpec.row(
            code = "PUSHPULL", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 52L, doors = 2L, overloads = true, performance = TrainPerformance.PUSH_PULL,
            firstDollars = 1_050_000L, carDollars = 120_000L, operatingPermille = 1_300L,
            carMetres = 20L, carTenths = 3L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L,
        ),
        TrainTypeSpec.row(
            code = "DR3100", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 52L, doors = 2L, overloads = true, performance = TrainPerformance.DIESEL_EXPRESS,
            firstDollars = 600_000L, carDollars = 135_000L, operatingPermille = 1_500L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            fareClass = 1_550L,
        ),
        TrainTypeSpec.row(
            code = "DR1000", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 120L, doors = 2L, overloads = true, performance = TrainPerformance.DIESEL_RAILCAR,
            firstDollars = 300_000L, carDollars = 120_000L, operatingPermille = 1_400L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            loadLimit = 1_500L,
        ),
        TrainTypeSpec.row(
            code = "C381", family = TrainFamily.METRO, offer = TrainTypeOffer.ADDED,
            capacity = 310L, doors = 4L, overloads = true, performance = TrainPerformance.METRO_C381,
            firstDollars = 450_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 22L, carTenths = 0L, gauge = TrainGauge.STANDARD,
        ),
        TrainTypeSpec.row(
            code = "KEIKYU1000", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ADDED,
            capacity = 128L, doors = 3L, overloads = true, performance = TrainPerformance.KEIKYU_NEW1000,
            firstDollars = 540_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 18L, carTenths = 0L, gauge = TrainGauge.STANDARD,
            loadLimit = 1_500L,
        ),
        TrainTypeSpec.row(
            code = "JREAST20", family = TrainFamily.RAILWAY, offer = TrainTypeOffer.ERA_ONLY,
            capacity = 157L, doors = 4L, overloads = true, performance = null,
            firstDollars = 540_000L, carDollars = 120_000L, operatingPermille = 1_000L,
            carMetres = 20L, carTenths = 0L, gauge = TrainGauge.CAPE,
            loadLimit = 1_500L,
        ),
    )

    /** Each code's row index (`TrainTypeCatalog.rowByCode`); fails on duplicates. */
    val rowByCode: Map<String, Int> = buildMap {
        for ((index, spec) in builtIn.withIndex()) {
            val previous = put(spec.code, index)
            check(previous == null) { "Duplicate train type code: ${spec.code}" }
        }
    }
}
