package io.github.a91453.railwaygame

/*
 * Decision 1732, a port of iOS `BusOperatingAdvisor.swift` (decision 1409):
 * a read-only advisor for a bus body's running cost per bus-kilometre and
 * what it is made of, how long it stands at a stop, and whether it fits
 * under a region's height limit and a bridge or tunnel. Integers only
 * (centimetres, milliseconds, metres, cents, parts per thousand), nothing
 * saved and nothing that changes the simulation. Money is `Long` cents
 * (iOS `Money.amount`). The three double-deckers are planning references,
 * not vehicles a route can run.
 */

/**
 * GameCore's `BusVehicleKind` (decision 400 and on): the values the advisor
 * reads, copied from GameCore and pinned by its tests.
 */
enum class BusVehicleKind(
    /** iOS raw value. */
    val raw: String,
    /** Riders one bus carries one way. */
    val capacity: Long,
    /** Seated places inside [capacity]. */
    val seats: Long,
    /** Average speed with stops, metres per hour. */
    val metresPerHour: Long,
    /** Purchase price per bus, cents. */
    val priceCents: Long,
    /** Operating cost per bus-kilometre (driver, energy and upkeep), cents. */
    val costPerKilometreCents: Long,
) {
    MINIBUS("minibus", 32, 20, 20_000, 9_000_000, 3_600),
    STANDARD("standard", 70, 26, 18_000, 15_000_000, 6_000),
    ELECTRIC("electric", 76, 28, 19_000, 24_000_000, 4_500),
    ARTICULATED("articulated", 150, 46, 17_000, 32_000_000, 9_600),
    COACH("coach", 50, 50, 26_000, 26_000_000, 7_200),
}

/** Double-deckers the advisor plans for; not GameCore vehicles (decision 1409). */
enum class PlannedDoubleDeckerKind(val raw: String) {
    /** A Hong Kong style 12 m three-axle diesel double-decker. */
    DOUBLE_DECKER("doubleDecker"),

    /** The same body with a battery. */
    DOUBLE_DECKER_ELECTRIC("doubleDeckerElectric"),

    /** A single-door sightseeing double-decker with an open upper deck. */
    OPEN_TOP_SIGHTSEEING("openTopSightseeing"),
}

/** A bus body the advisor knows: one of GameCore's kinds, or a planned double-decker. */
sealed interface BusOperatingVehicle {
    data class Existing(val kind: BusVehicleKind) : BusOperatingVehicle
    data class Planned(val kind: PlannedDoubleDeckerKind) : BusOperatingVehicle

    companion object {
        /** Every existing kind, then every planned one. */
        val allCases: List<BusOperatingVehicle>
            get() = BusVehicleKind.entries.map { Existing(it) } + PlannedDoubleDeckerKind.entries.map { Planned(it) }
    }
}

/** What a bus burns for each kilometre it runs. */
sealed interface BusEnergyUse {
    /** Millilitres of diesel or watt-hours a kilometre. */
    val perKilometre: Long
    val isElectric: Boolean

    data class DieselMillilitresPerKilometre(override val perKilometre: Long) : BusEnergyUse {
        override val isElectric: Boolean get() = false
    }

    data class ElectricWattHoursPerKilometre(override val perKilometre: Long) : BusEnergyUse {
        override val isElectric: Boolean get() = true
    }
}

/** A bus-kilometre's running cost split into its parts, cents. */
data class BusCostPerKilometre(
    val energy: Long,
    val maintenance: Long,
    val driver: Long,
    val depreciation: Long,
) {
    /** The parts' sum, exactly. */
    val total: Long get() = energy + maintenance + driver + depreciation
}

/** A bus body's size, height, running cost and stop time (decision 1409). */
data class BusOperatingProfile(
    val vehicle: BusOperatingVehicle,
    /** Its overall height, centimetres. */
    val heightCentimetres: Long,
    val seats: Long,
    val standing: Long,
    /**
     * What it costs to run a kilometre; for an existing kind its sum is
     * GameCore's [BusVehicleKind.costPerKilometreCents].
     */
    val costPerKilometre: BusCostPerKilometre,
    /**
     * Whether [costPerKilometre] carries the bus's purchase written off over
     * its kilometres. GameCore's electric bus does not: its 0.75 of a
     * standard bus is the cheaper power and upkeep alone, the dearer bus
     * being paid in its [BusVehicleKind.priceCents] when bought.
     */
    val depreciationInRunningCost: Boolean,
    val energy: BusEnergyUse,
    /**
     * What each rider's boarding or alighting time is multiplied by,
     * thousandths: 1000 for a standard two-door low-floor bus.
     */
    val dwellFactorPerMille: Long,
) {
    /** Seated and standing places together. */
    val capacity: Long get() = seats + standing

    /** Its cost per kilometre against a standard bus's, thousandths, rounded half up. */
    val costCoefficientPerMille: Long
        get() {
            val standard = BusVehicleKind.STANDARD.costPerKilometreCents
            return (costPerKilometre.total * 1_000 + standard / 2) / standard
        }

    companion object {
        /** The profile of a vehicle. */
        fun profile(vehicle: BusOperatingVehicle): BusOperatingProfile = when (vehicle) {
            is BusOperatingVehicle.Existing -> existing(vehicle.kind)
            is BusOperatingVehicle.Planned -> planned(vehicle.kind)
        }

        /** Every vehicle's profile, in [BusOperatingVehicle.allCases]'s order. */
        val all: List<BusOperatingProfile>
            get() = BusOperatingVehicle.allCases.map(::profile)

        // GameCore's own kinds: seats and capacity from GameCore; heights from
        // the buses each stands for (Taipei's 12 m electric low-floor bus 3.279 m,
        // Japan's 10.5 m electric 3.33 m, Taiwan's 3.5 m limit for a new
        // two-axle coach; minibus and articulated not measured); cost split
        // about 55 driver, 20 energy, 25 upkeep and write-off for a standard bus.
        private fun existing(kind: BusVehicleKind): BusOperatingProfile {
            val height: Long
            val cost: BusCostPerKilometre
            val energy: BusEnergyUse
            val dwell: Long
            var depreciation = true
            when (kind) {
                BusVehicleKind.MINIBUS -> {
                    height = 290
                    cost = BusCostPerKilometre(energy = 700, maintenance = 400, driver = 2_200, depreciation = 300)
                    energy = BusEnergyUse.DieselMillilitresPerKilometre(250)
                    dwell = 1_200
                }
                BusVehicleKind.STANDARD -> {
                    height = 328
                    cost = BusCostPerKilometre(energy = 1_200, maintenance = 800, driver = 3_300, depreciation = 700)
                    energy = BusEnergyUse.DieselMillilitresPerKilometre(450)
                    dwell = 1_000
                }
                BusVehicleKind.ELECTRIC -> {
                    height = 333
                    cost = BusCostPerKilometre(energy = 800, maintenance = 400, driver = 3_300, depreciation = 0)
                    energy = BusEnergyUse.ElectricWattHoursPerKilometre(1_100)
                    dwell = 1_000
                    depreciation = false
                }
                BusVehicleKind.ARTICULATED -> {
                    height = 320
                    cost = BusCostPerKilometre(energy = 2_400, maintenance = 2_100, driver = 3_300, depreciation = 1_800)
                    energy = BusEnergyUse.DieselMillilitresPerKilometre(650)
                    dwell = 875
                }
                BusVehicleKind.COACH -> {
                    height = 350
                    cost = BusCostPerKilometre(energy = 1_600, maintenance = 1_100, driver = 3_600, depreciation = 900)
                    energy = BusEnergyUse.DieselMillilitresPerKilometre(300)
                    dwell = 1_500
                }
            }
            return BusOperatingProfile(
                vehicle = BusOperatingVehicle.Existing(kind), heightCentimetres = height, seats = kind.seats,
                standing = kind.capacity - kind.seats, costPerKilometre = cost,
                depreciationInRunningCost = depreciation, energy = energy, dwellFactorPerMille = dwell,
            )
        }

        // The planned double-deckers: Hong Kong's 12 m buses (4.4 m, 130 riders
        // of whom 85 seated; the electric one 4.3 m, 120 and 82), Taipei's
        // open-top sightseeing bus (about 4.0 m, 56 seats, nobody standing).
        // A double-decker keeps one driver, burns about 1.5 times the fuel and
        // costs about 1.8 times the upkeep and write-off: 1.30 of a standard bus.
        private fun planned(kind: PlannedDoubleDeckerKind): BusOperatingProfile = when (kind) {
            PlannedDoubleDeckerKind.DOUBLE_DECKER -> BusOperatingProfile(
                vehicle = BusOperatingVehicle.Planned(kind), heightCentimetres = 440, seats = 85, standing = 45,
                costPerKilometre = BusCostPerKilometre(energy = 1_800, maintenance = 1_400, driver = 3_300, depreciation = 1_300),
                depreciationInRunningCost = true, energy = BusEnergyUse.DieselMillilitresPerKilometre(651),
                dwellFactorPerMille = 1_100,
            )
            PlannedDoubleDeckerKind.DOUBLE_DECKER_ELECTRIC -> BusOperatingProfile(
                vehicle = BusOperatingVehicle.Planned(kind), heightCentimetres = 430, seats = 82, standing = 38,
                costPerKilometre = BusCostPerKilometre(energy = 1_000, maintenance = 600, driver = 3_300, depreciation = 1_250),
                depreciationInRunningCost = true, energy = BusEnergyUse.ElectricWattHoursPerKilometre(1_350),
                dwellFactorPerMille = 1_100,
            )
            PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING -> BusOperatingProfile(
                vehicle = BusOperatingVehicle.Planned(kind), heightCentimetres = 400, seats = 56, standing = 0,
                costPerKilometre = BusCostPerKilometre(energy = 1_800, maintenance = 1_400, driver = 3_300, depreciation = 1_300),
                depreciationInRunningCost = true, energy = BusEnergyUse.DieselMillilitresPerKilometre(651),
                dwellFactorPerMille = 1_800,
            )
        }
    }
}

/** A region's legal height limit for a bus, centimetres (decision 1409). */
enum class BusClearanceRegion(val raw: String, val statutoryLimitCentimetres: Long) {
    /** Hong Kong, a double-decker: 4.6 m. */
    HONG_KONG("hongKong", 460),

    /** Taiwan, a double-decker: 4.4 m. */
    TAIWAN_DOUBLE_DECKER("taiwanDoubleDecker", 440),

    /** Taiwan, an open-top double-decker or one cleared for expressways: 4.0 m. */
    TAIWAN_OPEN_TOP_OR_EXPRESSWAY("taiwanOpenTopOrExpressway", 400),

    /** Japan, a road's general limit: 3.8 m. */
    JAPAN_GENERAL_ROAD("japanGeneralRoad", 380),

    /** Japan, a road designated for taller vehicles: 4.1 m. */
    JAPAN_DESIGNATED_ROAD("japanDesignatedRoad", 410),
}

/**
 * Whether a bus may pass: under the region's legal limit, and under a
 * bridge's or tunnel's clearance when there is one (decision 1409).
 */
data class ClearanceCheck(
    val vehicleHeightCentimetres: Long,
    val region: BusClearanceRegion,
    val structureClearanceCentimetres: Long? = null,
) {
    constructor(
        profile: BusOperatingProfile,
        region: BusClearanceRegion,
        structureClearanceCentimetres: Long? = null,
    ) : this(profile.heightCentimetres, region, structureClearanceCentimetres)

    enum class Outcome {
        CLEAR,

        /** Under the structure, but by less than [TIGHT_MARGIN_CENTIMETRES]. */
        TIGHT_MARGIN,
        EXCEEDS_STATUTORY_LIMIT,
        EXCEEDS_STRUCTURE_CLEARANCE,
    }

    /** The legal limit less the bus's height; below 0 when it is over. */
    val statutoryMarginCentimetres: Long
        get() = region.statutoryLimitCentimetres - vehicleHeightCentimetres

    /** The structure's clearance less the bus's height, `null` with no structure. */
    val structureMarginCentimetres: Long?
        get() = structureClearanceCentimetres?.let { it - vehicleHeightCentimetres }

    /** The smaller of the two margins. */
    val marginCentimetres: Long
        get() = minOf(statutoryMarginCentimetres, structureMarginCentimetres ?: statutoryMarginCentimetres)

    /**
     * The first thing wrong, the legal limit before the structure; a bus
     * standing exactly at the legal limit is legal and clear of it.
     */
    val outcome: Outcome
        get() {
            if (statutoryMarginCentimetres < 0) return Outcome.EXCEEDS_STATUTORY_LIMIT
            val structure = structureMarginCentimetres ?: return Outcome.CLEAR
            if (structure < 0) return Outcome.EXCEEDS_STRUCTURE_CLEARANCE
            if (structure < TIGHT_MARGIN_CENTIMETRES) return Outcome.TIGHT_MARGIN
            return Outcome.CLEAR
        }

    /** Whether the bus may pass, tight or not. */
    val isPermitted: Boolean
        get() = outcome == Outcome.CLEAR || outcome == Outcome.TIGHT_MARGIN

    companion object {
        /** A structure's clearance left above the bus below which it is tight: 20 cm. */
        const val TIGHT_MARGIN_CENTIMETRES: Long = 20
    }
}

/** How long a bus stands at a stop, milliseconds (decision 1409). */
data class BusDwellEstimate(
    /** Opening and closing the doors. */
    val doorMilliseconds: Long,
    /** The riders getting on and off, the body's factor applied. */
    val passengerMilliseconds: Long,
    /** Whether the riders on board passed the crowding threshold. */
    val crowded: Boolean,
) {
    val totalMilliseconds: Long get() = doorMilliseconds + passengerMilliseconds

    /** Whole seconds, rounded up. */
    val totalSeconds: Long get() = (totalMilliseconds + 999) / 1_000
}

/**
 * One day of a route's running for a bus body: its kilometres, energy and
 * cost split into parts whose sum is the cost (decision 1409). Money in cents.
 */
data class BusDailyOperatingEstimate(
    /**
     * Every bus's metres together: departures × 2 × the route's metres, as
     * GameCore's `BusRoute.dailyCost` counts them.
     */
    val fleetMetres: Long,
    /** The fleet's metres shared by its buses, rounded down; 0 with no bus. */
    val metresPerBus: Long,
    /** Millilitres of diesel or watt-hours, rounded half up. */
    val energyUse: Long,
    val energy: Long,
    val maintenance: Long,
    val driver: Long,
    val depreciation: Long,
    /** The day's cost, rounded half up exactly as GameCore's `BusRoute.dailyCost`. */
    val total: Long,
)

/** The advisor's sums (decision 1409). */
object BusOperatingAdvisor {
    /** Opening and closing the doors at a stop: 4 s. */
    const val DOOR_BASE_MILLISECONDS: Long = 4_000

    /** A rider boarding or alighting with a smart card: 2.75 s. */
    const val PER_PASSENGER_MILLISECONDS: Long = 2_750

    /** Each rider's extra time when the bus is crowded: 0.5 s. */
    const val CROWDING_EXTRA_MILLISECONDS: Long = 500

    /** Crowded when riders on board pass this share of the seats, thousandths: 140%. */
    const val CROWDING_THRESHOLD_PER_MILLE: Long = 1_400

    /**
     * A stop's time for [boarding] and [alighting] riders with [onBoard]
     * riders aboard. Each count is held between 0 and the bus's capacity, so
     * the sum never overflows.
     */
    fun dwell(profile: BusOperatingProfile, boarding: Long, alighting: Long, onBoard: Long): BusDwellEstimate {
        val capacity = profile.capacity
        val boardingHeld = boarding.coerceIn(0, capacity)
        val alightingHeld = alighting.coerceIn(0, capacity)
        val onBoardHeld = onBoard.coerceIn(0, capacity)
        val crowded = onBoardHeld * 1_000 > profile.seats * CROWDING_THRESHOLD_PER_MILLE
        val each = PER_PASSENGER_MILLISECONDS + if (crowded) CROWDING_EXTRA_MILLISECONDS else 0
        val passengers = ((boardingHeld + alightingHeld) * each * profile.dwellFactorPerMille + 500) / 1_000
        return BusDwellEstimate(DOOR_BASE_MILLISECONDS, passengers, crowded)
    }

    /**
     * A route's day for [buses] buses of a body making [dailyDepartures] over
     * [routeMetres]. Energy, upkeep and write-off are rounded down and the
     * driver takes what is left, so the four parts add up to the total.
     */
    fun dailyEstimate(
        profile: BusOperatingProfile,
        routeMetres: Long,
        dailyDepartures: Long,
        buses: Long,
    ): BusDailyOperatingEstimate {
        val fleet = maxOf(dailyDepartures, 0) * 2 * maxOf(routeMetres, 0)
        val cost = profile.costPerKilometre
        val total = (fleet * cost.total + 500) / 1_000
        val energy = fleet * cost.energy / 1_000
        val maintenance = fleet * cost.maintenance / 1_000
        val depreciation = fleet * cost.depreciation / 1_000
        return BusDailyOperatingEstimate(
            fleetMetres = fleet,
            metresPerBus = if (buses > 0) fleet / buses else 0,
            energyUse = (fleet * profile.energy.perKilometre + 500) / 1_000,
            energy = energy,
            maintenance = maintenance,
            driver = total - energy - maintenance - depreciation,
            depreciation = depreciation,
            total = total,
        )
    }
}
