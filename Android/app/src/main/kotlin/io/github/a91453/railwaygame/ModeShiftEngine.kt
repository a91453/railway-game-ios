package io.github.a91453.railwaygame

/*
 * Decision 2151 (iOS decisions 332, 400, 1236 and 1250): how many riders take
 * a scooter or a car instead when the train is slower door to door. A 1:1 port
 * of GameCore's `Passenger/ModeShift.swift`.
 *
 * Pure values: GameCore stays the one authority for a world, and nothing in
 * the app reads this yet. What Swift asks its `GameWorld` (distances, feeders,
 * each pair's demand) the caller gives here. Whole numbers only; where Swift
 * traps on overflow this throws an [ArithmeticException]. Change iOS first:
 * the tests read the Swift source.
 */

/** How strongly riders switch. */
internal enum class ModeShiftRule(override val rawValue: String) : MultiRegionRawValue {
    /** Half the slowdown, at most [ModeShift.SIMPLE_CAP]. */
    SIMPLE("simple"),

    /** Three quarters of the slowdown, at most the area's share of trips by scooter and car. */
    REALISTIC("realistic"),
}

/** Whether and how riders take a scooter or a car instead. */
internal data class ModeShift(
    val rule: ModeShiftRule,
    /** The most of a pair's trips that switch, in thousandths, 0 to 1000. */
    val cap: Long,
) : MultiRegionEncodable {
    val isValid: Boolean get() = cap in 0L..1_000L

    /**
     * The share of a pair's trips that switch, in thousandths, when rail takes
     * [railMinutes] door to door and the road [roadMinutes]: none while rail is
     * no slower.
     */
    fun share(railMinutes: Long, roadMinutes: Long): Long {
        val slowdown = Math.multiplyExact(railMinutes, 1_000L) / maxOf(1L, roadMinutes)
        if (slowdown <= 1_000L) return 0L
        val over = slowdown - 1_000L
        return minOf(cap, if (rule == ModeShiftRule.SIMPLE) over / 2L else Math.multiplyExact(over, 3L) / 4L)
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj("rule" to rule.toJson(), "cap" to MultiRegionJson.number(cap))

    companion object {
        /** The simple rule's cap, 20%. */
        const val SIMPLE_CAP: Long = 200L

        /** Taiwan's private motor vehicles' share of daily trips in 2024: 72.0%. */
        const val NATIONAL_SHARE: Long = 720L

        val SIMPLE = ModeShift(ModeShiftRule.SIMPLE, SIMPLE_CAP)

        /** The realistic rule with the area's share; `null` outside 0 to 1000. */
        fun realistic(cap: Long = NATIONAL_SHARE): ModeShift? = ModeShift(ModeShiftRule.REALISTIC, cap).takeIf { it.isValid }

        /** Reads a rule, refusing a cap outside 0 to 1000. */
        fun fromJson(json: JsonValue): ModeShift {
            val members = MultiRegionJsonObject(json)
            val shift = ModeShift(members.enum("rule"), members.long("cap"))
            if (!shift.isValid) throw MultiRegionDecodingException("A mode shift's cap is 0 to 1000.")
            return shift
        }
    }
}

/** What choosing a rule does (iOS `setModeShift(_:)`). */
internal sealed interface ModeShiftChange {
    /** A cap outside 0 to 1000 (iOS `GameError.invalidModeShift`): nothing changes. */
    data object Invalid : ModeShiftChange

    /** The rule there is already. */
    data object Unchanged : ModeShiftChange

    /** The new rule; the passenger plan has to be made again. */
    data class Changed(val shift: ModeShift?) : ModeShiftChange
}

/** The minutes by road, by each vehicle. */
internal data class ModeShiftRoad(val scooter: Long, val car: Long)

/** What brings part of a station's trips to it by bus, cableway or ferry. */
internal data class ModeShiftFeeder(
    /** The trips a day it brings. */
    val trips: Long,
    /** Their minutes door to door. */
    val minutes: Long,
)

/** The fastest route of a pair, as far as the losses read it. */
internal data class ModeShiftRoute(
    val rideMinutes: Long,
    val waitMinutes: Long,
    val transferMinutes: Long,
    /** The lines of its legs, in order. */
    val lines: List<Long>,
)

/** One pair's demand of a day (iOS `GameWorld.DemandDetail`). */
internal data class ModeShiftPair(
    val destination: Long,
    /** All the pair's trips by rail. */
    val trips: Long,
    val tooExpensive: Long,
    val switched: Long,
    /** The straight line between the stations, squared, in world units; `null` when one of them is gone. */
    val squaredDistance: Long?,
    /** `null` in a game without network routing. */
    val route: ModeShiftRoute?,
)

/** What kept one pair's riders off the trains. */
internal data class ModeShiftLoss(
    val destination: Long,
    /** The trips a day that took a scooter or a car instead. */
    val switched: Long,
    /** The trips a day the fare kept away (iOS decision 36). */
    val tooExpensive: Long,
    /** Whether waiting and changing trains take at least as long as riding. */
    val waitsLongest: Boolean,
    /** Whether a car is faster than a scooter between them. */
    val byCar: Boolean,
    /** Whether they stand too near each other for anybody to switch. */
    val isNear: Boolean,
    /** The lines of the fastest route's legs, in order. */
    val lines: List<Long>,
)

/** A station's switched trips and its trips by rail, a day. */
internal data class ModeShiftTotals(val switched: Long, val riding: Long)

/** The rules of `ModeShift` and its `GameWorld` queries. */
internal object ModeShiftEngine {
    /** Minutes walking to and from the stations at both ends. */
    const val ACCESS_MINUTES: Long = 6L

    /** The road's length per straight-line length, in tenths. */
    const val DETOUR_TENTHS: Long = 13L

    /** Metres an hour and minutes to fetch and park, by scooter and by car. */
    const val SCOOTER_METRES_PER_HOUR: Long = 30_000L
    const val SCOOTER_EXTRA_MINUTES: Long = 4L
    const val CAR_METRES_PER_HOUR: Long = 40_000L
    const val CAR_EXTRA_MINUTES: Long = 8L

    /** Nearer than this (2 km, in world units) nobody switches (iOS `DistanceDemand.fullDistance`). */
    const val FULL_DISTANCE: Long = 128_000L

    private const val UNITS_PER_METRE = 64L

    /** Chooses [shift], or `null` for none, where [current] is the rule. */
    fun set(current: ModeShift?, shift: ModeShift?): ModeShiftChange = when {
        shift?.isValid == false -> ModeShiftChange.Invalid
        shift == current -> ModeShiftChange.Unchanged
        else -> ModeShiftChange.Changed(shift)
    }

    /** The faster of a scooter and a car over [metres] in a straight line, in whole minutes. */
    fun roadMinutes(metres: Long): Long = vehicleMinutes(metres).let { minOf(it.scooter, it.car) }

    /** The minutes by scooter and by car: the road rounded to the metre, each ride half up to the minute. */
    fun vehicleMinutes(metres: Long): ModeShiftRoad {
        val road = Math.addExact(Math.multiplyExact(metres, DETOUR_TENTHS), 5L) / 10L
        fun ride(metresPerHour: Long): Long = Math.addExact(Math.multiplyExact(road, 60L), metresPerHour / 2L) / metresPerHour
        return ModeShiftRoad(
            scooter = ride(SCOOTER_METRES_PER_HOUR) + SCOOTER_EXTRA_MINUTES,
            car = ride(CAR_METRES_PER_HOUR) + CAR_EXTRA_MINUTES,
        )
    }

    /** How many of [trips] switch at [share] thousandths, rounded half up. */
    fun lost(trips: Long, share: Long): Long =
        if (trips > 0L) Math.addExact(Math.multiplyExact(trips, share), 500L) / 1_000L else 0L

    /** The straight line in whole metres, rounded, or `null` nearer than [FULL_DISTANCE] or without one. */
    fun metres(squaredDistance: Long?): Long? {
        if (squaredDistance == null || squaredDistance < FULL_DISTANCE * FULL_DISTANCE) return null
        return (TrackClearanceFixedPoint.roundedSquareRoot(squaredDistance) + UNITS_PER_METRE / 2L) / UNITS_PER_METRE
    }

    /**
     * The share of a pair's trips that switch when the fastest route takes
     * [minutes], in thousandths. [access] is the minutes to and from the trains.
     */
    fun share(shift: ModeShift?, squaredDistance: Long?, minutes: Long, access: Long = ACCESS_MINUTES): Long {
        val metres = metres(squaredDistance)
        if (shift == null || metres == null) return 0L
        return shift.share(railMinutes = Math.addExact(minutes, access), roadMinutes = roadMinutes(metres))
    }

    /**
     * [trips] less those that take a scooter or a car instead. The part each of
     * the origin's [feeders] brings of its [dailyTrips] comes by it, half the
     * walk replaced by its minutes; the rest walks at both ends.
     */
    fun kept(
        shift: ModeShift?,
        trips: Long,
        squaredDistance: Long?,
        minutes: Long,
        feeders: List<ModeShiftFeeder> = emptyList(),
        dailyTrips: Long? = null,
    ): Long {
        if (shift == null || trips <= 0L) return trips
        var walking = trips
        var kept = 0L
        if (dailyTrips != null && dailyTrips > 0L) {
            for (feeder in feeders) {
                val part = minOf(walking, Math.multiplyExact(trips, minOf(dailyTrips, feeder.trips)) / dailyTrips)
                walking -= part
                val access = Math.addExact(ACCESS_MINUTES / 2L, feeder.minutes)
                kept += part - lost(part, share(shift, squaredDistance, minutes, access))
            }
        }
        return kept + walking - lost(walking, share(shift, squaredDistance, minutes))
    }

    /**
     * What kept riders off the trains, a pair at a time in the order of
     * [pairs]. Empty without a mode shift, without asking for the pairs.
     * `null` when [shouldContinue] turns `false` or [pairs] gives none for it.
     */
    fun losses(
        shift: ModeShift?,
        shouldContinue: () -> Boolean = { true },
        pairs: (shouldContinue: () -> Boolean) -> List<ModeShiftPair>?,
    ): List<ModeShiftLoss>? {
        if (!shouldContinue()) return null
        if (shift == null) return emptyList()
        return pairs(shouldContinue)?.map(::loss)
    }

    private fun loss(pair: ModeShiftPair): ModeShiftLoss {
        val road = metres(pair.squaredDistance)?.let(::vehicleMinutes)
        val waiting = pair.route?.let { Math.addExact(it.waitMinutes, it.transferMinutes) } ?: 0L
        return ModeShiftLoss(
            destination = pair.destination,
            switched = pair.switched,
            tooExpensive = pair.tooExpensive,
            waitsLongest = waiting >= (pair.route?.rideMinutes ?: 0L),
            byCar = road != null && road.car < road.scooter,
            isNear = road == null,
            lines = pair.route?.lines ?: emptyList(),
        )
    }

    /** A station's switched trips and its trips by rail; both 0 without a mode shift. */
    fun totals(shift: ModeShift?, pairs: List<ModeShiftPair>): ModeShiftTotals {
        if (shift == null) return ModeShiftTotals(0L, 0L)
        return ModeShiftTotals(
            switched = pairs.fold(0L) { sum, pair -> Math.addExact(sum, pair.switched) },
            riding = pairs.fold(0L) { sum, pair -> if (pair.trips > 0L) Math.addExact(sum, pair.trips) else sum },
        )
    }
}
