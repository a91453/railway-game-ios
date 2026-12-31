package io.github.a91453.railwaygame

/*
 * Decision 2151 (iOS decisions 168, 325 and 828): what a high-speed line is
 * paid and how many intercity trips it draws. A 1:1 port of GameCore's
 * `Passenger/HighSpeed.swift`.
 *
 * Pure values: GameCore stays the one authority for a world, and nothing in
 * the app reads this yet. What Swift asks its `GameWorld` the caller gives
 * here. Lines and stations are their IDs' raw values, distances world units
 * (1/64 m). Where Swift traps on overflow this throws an
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** What the rules read of a line. */
internal data class HighSpeedLine(
    val id: Long,
    /** Whether it is planned at high-speed performance and carries no freight. */
    val isHighSpeed: Boolean,
    /** The stations it calls at, in order. */
    val stops: List<Long>,
)

/** What a group of passengers rides: the line it waits for, or its journey's. */
internal data class HighSpeedRide(
    val line: Long,
    /** The lines of the journey's legs, in order; `null` for a direct trip. */
    val journeyLines: List<Long>? = null,
)

/** One of the company's purchases of a real line (decision 828). */
internal data class HighSpeedPurchase(
    /** The line it runs; `null` for one that is not a line. */
    val line: Long?,
    /** Whether it was bought on the state's track. */
    val stateTrack: Boolean,
)

/** What today does to a pair's intercity trips. */
internal data class HighSpeedDemandDay(
    /** The game day while demand follows the week; `null` while it does not. */
    val weeklyDay: Long? = null,
    /** The events' multiplier at the station the trips set out from, in thousandths. */
    val localMultiplier: Long = 1_000L,
    /** The holiday's and the weather's multiplier there, in thousandths. */
    val networkMultiplier: Long = 1_000L,
    /** What a typhoon leaves of the trips of each station it blows over, in thousandths. */
    val typhoons: Map<Long, Long> = emptyMap(),
)

/** A pair of stations' fare in a real high-speed fare table (decision 325), the same either way. */
internal data class HighSpeedFare(
    /** The pair's stations, the lower ID first (as [between] puts them). */
    val from: Long,
    val to: Long,
    val fare: Money,
) : MultiRegionEncodable {
    /** A pair of stations, the lower ID first, ordered by the lower then the higher. */
    data class Key(val from: Long, val to: Long) : Comparable<Key> {
        override fun compareTo(other: Key): Int = compareValuesBy(this, other, Key::from, Key::to)

        companion object {
            fun of(a: Long, b: Long): Key = Key(minOf(a, b), maxOf(a, b))
        }
    }

    val key: Key get() = Key.of(from, to)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "from" to MultiRegionJson.number(from),
        "to" to MultiRegionJson.number(to),
        "fare" to fare.toJson(),
    )

    companion object {
        /** The highest fare a table may hold (iOS `FareRules.maximumFare`). */
        val MAXIMUM_FARE = Money(3_000_000_000L)

        /** The fare between [a] and [b], whichever is named first. */
        fun between(a: Long, b: Long, fare: Money): HighSpeedFare = HighSpeedFare(minOf(a, b), maxOf(a, b), fare)

        /**
         * Whether [fares] is a table a world keeps: each between two different
         * stations, the lower first, from 0.01 to [MAXIMUM_FARE], in ascending
         * pairs without a pair twice.
         */
        fun isTable(fares: List<HighSpeedFare>): Boolean =
            fares.all { it.from < it.to && it.fare in Money(1L)..MAXIMUM_FARE } &&
                fares.zipWithNext().all { (earlier, later) -> earlier.key < later.key }

        /** As written, the pair in either order; [isTable] says whether a table holds together. */
        fun fromJson(json: JsonValue): HighSpeedFare {
            val members = MultiRegionJsonObject(json)
            return HighSpeedFare(members.long("from"), members.long("to"), Money.fromJson(members.value("fare")))
        }
    }
}

/** The rules of high-speed rail (iOS `HighSpeed` and its `GameWorld` queries). */
internal object HighSpeedEngine {
    private const val UNITS_PER_METRE = 64L

    /** The fare of a kilometre, in cents: NT$1.35. */
    const val CENTS_PER_KILOMETRE: Long = 135L

    /** How far from a high-speed station its hinterland reaches: 8 km. */
    const val HINTERLAND_RADIUS: Long = 8_000L * UNITS_PER_METRE

    /** Up to this straight-line distance (10 km) a pair has no intercity trips. */
    const val NEAR_DISTANCE: Long = 10_000L * UNITS_PER_METRE

    /** From this distance (80 km) a pair has all of them. */
    const val FULL_DISTANCE: Long = 80_000L * UNITS_PER_METRE

    /** The trips a day, one way, between two hinterlands of a million people at full distance. */
    const val TRIPS_PER_MILLION_SQUARED: Long = 2_400L

    /** The most people a hinterland can have (iOS `StationDemand.maximumHinterland`). */
    const val MAXIMUM_HINTERLAND: Long = 100_000_000L

    /** Each weekday's share of a week's trips, in thousandths, Sunday first (iOS `StationDemand.weekdayFactors`). */
    val WEEKDAY_FACTORS: List<Long> = listOf(840L, 1_040L, 1_020L, 1_020L, 1_040L, 1_120L, 920L)

    // region Fare and trips

    /**
     * The fare of a trip √[squaredDistance] units long: `round(km × 1.35)` New
     * Taiwan dollars, halves up. A trip pays this or the network's fare,
     * whichever is more.
     */
    fun fare(squaredDistance: Long): Money {
        val units = TrackClearanceFixedPoint.squareRoot(maxOf(0L, squaredDistance))
        // units / 64,000 kilometres × 135 / 100 dollars.
        val dollars = (units * CENTS_PER_KILOMETRE + 3_200_000L) / 6_400_000L
        return Money(dollars * 100L)
    }

    /**
     * The share of its intercity trips a pair this far apart keeps, in
     * thousandths: none up to [NEAR_DISTANCE], all from [FULL_DISTANCE], and
     * in a straight line between them.
     */
    fun share(squaredDistance: Long): Long {
        val distance = TrackClearanceFixedPoint.squareRoot(maxOf(0L, squaredDistance))
        if (distance <= NEAR_DISTANCE) return 0L
        if (distance >= FULL_DISTANCE) return 1_000L
        return 1_000L * (distance - NEAR_DISTANCE) / (FULL_DISTANCE - NEAR_DISTANCE)
    }

    /** The intercity trips a day, one way, between hinterlands of these people at full distance, rounded down. */
    fun pairTrips(origin: Long, destination: Long): Long {
        require(origin in 0L..MAXIMUM_HINTERLAND && destination in 0L..MAXIMUM_HINTERLAND) {
            "A hinterland has 0 to $MAXIMUM_HINTERLAND people."
        }
        return origin * destination / 1_000_000L * TRIPS_PER_MILLION_SQUARED / 1_000_000L
    }

    // endregion

    // region Lines and stations

    /** Whether line [id] is a high-speed line; `false` for an unknown one. */
    fun isHighSpeedLine(lines: List<HighSpeedLine>, id: Long): Boolean = lines.firstOrNull { it.id == id }?.isHighSpeed ?: false

    /** The stations a high-speed line calls at. */
    fun highSpeedStations(lines: List<HighSpeedLine>): Set<Long> = lines.filter { it.isHighSpeed }.flatMap { it.stops }.toSet()

    /** Whether a high-speed line calls at station [id]. */
    fun isHighSpeedStation(lines: List<HighSpeedLine>, id: Long): Boolean = lines.any { it.isHighSpeed && id in it.stops }

    /** Whether these passengers ride a high-speed line on their way. */
    fun ridesHighSpeed(lines: List<HighSpeedLine>, ride: HighSpeedRide): Boolean =
        (ride.journeyLines ?: listOf(ride.line)).any { isHighSpeedLine(lines, it) }

    /** Whether these passengers ride a line bought on the state's track (decision 828) on their way. */
    fun ridesStateTrack(purchases: List<HighSpeedPurchase>, ride: HighSpeedRide): Boolean =
        (ride.journeyLines ?: listOf(ride.line)).any { line -> purchases.any { it.stateTrack && it.line == line } }

    // endregion

    // region Deriving

    /**
     * The people of each open high-speed station's hinterland. [openStations]
     * are the stations that are not closed, in the world's order; [people]
     * shares the residents and jobs within a radius among the stations it is
     * given (iOS `LandDemand.shares`), leaving out those that reach none.
     */
    fun hinterlands(
        lines: List<HighSpeedLine>,
        openStations: List<Long>,
        people: (stations: List<Long>, radius: Long) -> Map<Long, Long>,
    ): Map<Long, Long> {
        val served = highSpeedStations(lines)
        val stations = openStations.filter { it in served }
        if (stations.isEmpty()) return emptyMap()
        return people(stations, HINTERLAND_RADIUS).mapValues { (_, count) -> minOf(MAXIMUM_HINTERLAND, count) }
    }

    /**
     * Today's intercity trips from station [origin], with [originHinterland]
     * people, to [destination], before the minutes of the way take their
     * share. [squaredDistance] is `null` when one of them is gone.
     */
    fun intercityTrips(
        origin: Long,
        originHinterland: Long,
        destination: Long,
        destinationHinterland: Long,
        squaredDistance: Long?,
        today: HighSpeedDemandDay = HighSpeedDemandDay(),
    ): Long {
        if (originHinterland <= 0L || destinationHinterland <= 0L || origin == destination || squaredDistance == null) return 0L
        val share = share(squaredDistance)
        if (share <= 0L) return 0L
        var trips = (pairTrips(originHinterland, destinationHinterland) * share + 500L) / 1_000L
        if (today.weeklyDay != null) trips = weekdayTrips(trips, today.weeklyDay)
        val raised = Math.multiplyExact(Math.multiplyExact(trips, today.localMultiplier), today.networkMultiplier)
        trips = Math.addExact(raised, 500_000L) / 1_000_000L
        // The smaller of the two ends', once even when a typhoon blows over both.
        val left = minOf(today.typhoons[origin] ?: 1_000L, today.typhoons[destination] ?: 1_000L)
        return if (left == 1_000L) trips else Math.addExact(Math.multiplyExact(trips, left), 500L) / 1_000L
    }

    /** [trips] on game day [day], a game starting on a Monday, rounded half up (iOS `StationDemand.trips(_:onDay:)`). */
    private fun weekdayTrips(trips: Long, day: Long): Long =
        (trips * WEEKDAY_FACTORS[Math.floorMod(Math.addExact(day, 1L), 7L).toInt()] + 500L) / 1_000L

    // endregion
}
