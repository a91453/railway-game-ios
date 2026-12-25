package io.github.a91453.railwaygame

/*
 * Decision 2157 (iOS decisions 75 and 158): a managed company's stations grow
 * each midnight from the day's service and from how many stations their
 * passengers reach. A 1:1 port of GameCore's `Passenger/TownGrowth.swift`.
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place,
 * [TownGrowthEngine] answers as a new [TownGrowthWorld]. GameCore stays the one
 * authority, and nothing in the app reads this yet. Where Swift traps on
 * overflow this throws an [ArithmeticException]. Change iOS first: the tests
 * read the Swift source.
 */

/** One station's growth (iOS `TownGrowth.Place`). */
internal data class TownGrowthPlace(
    val station: Long,
    /** Its daily trips when growth first saw it: it grows to at most four times this, and shrinks no lower. */
    val base: Long,
    /** Its ledger's arrivals at the last midnight. */
    val counted: Long,
    /** How much it grew at the last midnight, in thousandths; negative when it shrank. */
    val lastGrowth: Long = 0L,
    /** The share of its trips served on the last day, in thousandths, measured where the land grows. */
    val lastService: Long = 0L,
    /** How many stations its passengers could reach that day, at most [TownGrowth.REACHED_STATIONS]. */
    val lastReached: Long = 0L,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "station" to MultiRegionJson.number(station),
        "base" to MultiRegionJson.number(base),
        "counted" to MultiRegionJson.number(counted),
        "lastGrowth" to MultiRegionJson.number(lastGrowth),
        "lastService" to lastService.takeIf { it != 0L }?.let(MultiRegionJson::number),
        "lastReached" to lastReached.takeIf { it != 0L }?.let(MultiRegionJson::number),
    )

    companion object {
        /** Reads a place: no `lastService` or `lastReached` is 0, an explicit `null` is refused. */
        fun fromJson(json: JsonValue): TownGrowthPlace {
            val members = MultiRegionJsonObject(json)
            fun longOrZero(key: String) = if (key in members.keys) members.long(key) else 0L
            return TownGrowthPlace(
                station = members.long("station"),
                base = members.long("base"),
                counted = members.long("counted"),
                lastGrowth = members.long("lastGrowth"),
                lastService = longOrZero("lastService"),
                lastReached = longOrZero("lastReached"),
            )
        }
    }
}

/** The stations a world's towns grow around (iOS `TownGrowth`). */
internal data class TownGrowth(
    /** By ascending station. */
    val places: List<TownGrowthPlace> = emptyList(),
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj("places" to MultiRegionJson.array(places))

    companion object {
        /** How far a station grows: four times its start. */
        const val MAXIMUM_GROWTH: Long = 4L

        /** The most a fully served day adds, in thousandths. */
        const val SERVICE_GROWTH: Long = 10L

        /** What each station reached adds, in thousandths, up to [REACHED_STATIONS] of them. */
        const val REACH_GROWTH: Long = 1L
        const val REACHED_STATIONS: Long = 5L

        /** What an unserved day takes, in thousandths. */
        const val DECLINE: Long = 2L

        /**
         * The thousandths a station grows by for a day on which [served] of its
         * [trips] arrived and its passengers could reach [reached] stations.
         */
        fun growth(served: Long, trips: Long, reached: Long): Long =
            if (served <= 0L) -DECLINE else serviceShare(served, trips) * SERVICE_GROWTH / 1_000L + reachedCount(reached) * REACH_GROWTH

        /** The share of a day's [trips] that [served] is, in thousandths, rounded down: 0 to 1000. */
        fun serviceShare(served: Long, trips: Long): Long = when {
            served <= 0L -> 0L
            served >= trips -> 1_000L
            else -> Math.multiplyExact(served, 1_000L) / maxOf(1L, trips)
        }

        /** The stations reached that count. */
        fun reachedCount(reached: Long): Long = reached.coerceIn(0L, REACHED_STATIONS)

        fun fromJson(json: JsonValue): TownGrowth = TownGrowth(MultiRegionJsonObject(json).list("places", TownGrowthPlace::fromJson))
    }
}

/** A station's passengers as growth sees them (iOS `StationPassengers`). */
internal data class TownGrowthRecord(
    val station: Long,
    /** `null` for a station that neither starts nor draws trips. */
    val demand: StationDemand?,
    /** How many of its passengers have arrived, ever. */
    val arrived: Long,
)

/** The part of a world [TownGrowthEngine] reads and changes. */
internal data class TownGrowthWorld(
    /** `null` while town growth is off. */
    val growth: TownGrowth? = null,
    /** Each station's passengers, by ascending station. */
    val passengers: List<TownGrowthRecord> = emptyList(),
    /** Whether the company is managed, not in free play (iOS `accounts.mode == .management`). */
    val isManaged: Boolean = true,
    /** Whether demand comes from land, which then grows instead. */
    val landDemand: Boolean = false,
    /** The stations short of building materials at the last midnight; `null` without freight (iOS `freight?.lastShort`). */
    val lastShort: List<Long>? = null,
)

/** A midnight's growth: the world after, and whether the passengers' plan must be worked out again. */
internal data class TownGrowthMidnight(val world: TownGrowthWorld, val forgetsPlan: Boolean)

/** What `TownGrowth.swift` adds to `GameWorld`, on values. */
internal object TownGrowthEngine {
    /**
     * Turns town growth on or off. Off keeps every station's ridership as it
     * has grown, and no station is short of building materials any more.
     */
    fun setTownGrowth(world: TownGrowthWorld, enabled: Boolean): TownGrowthWorld = when {
        enabled == (world.growth != null) -> world
        enabled -> world.copy(growth = TownGrowth())
        else -> withoutShortages(world).copy(growth = null)
    }

    /** How station [id] has grown, or `null` if growth has not seen it. */
    fun place(world: TownGrowthWorld, id: Long): TownGrowthPlace? = world.growth?.places?.firstOrNull { it.station == id }

    /** How many destinations each origin of a release plan sends passengers to, from each flow's origin. */
    fun reachedStations(flowOrigins: List<Long>): Map<Long, Long> =
        flowOrigins.groupingBy { it }.eachCount().mapValues { it.value.toLong() }

    /**
     * Midnight's growth from the day that ended, [reached] being how many
     * stations each origin's passengers could reach in that day's plan. `null`
     * when demand comes from land: the caller grows the land instead (iOS
     * `growLand`).
     */
    fun growTowns(world: TownGrowthWorld, reached: Map<Long, Long>): TownGrowthMidnight? {
        if (world.landDemand) return null
        // Only the land's growth uses building materials.
        val cleared = withoutShortages(world)
        if (cleared.growth == null || !cleared.isManaged) return TownGrowthMidnight(cleared, forgetsPlan = false)
        val known = HashMap<Long, TownGrowthPlace>()
        for (place in cleared.growth.places) known.putIfAbsent(place.station, place)
        val places = ArrayList<TownGrowthPlace>()
        var forgetsPlan = false
        val passengers = cleared.passengers.map { record ->
            val demand = record.demand
            if (demand == null || demand.dailyTrips <= 0L) return@map record
            val place = known[record.station]
            if (place == null) {
                places += TownGrowthPlace(record.station, base = demand.dailyTrips, counted = record.arrived)
                return@map record
            }
            val served = Math.subtractExact(record.arrived, place.counted)
            val rate = TownGrowth.growth(served, demand.dailyTrips, reached[record.station] ?: 0L)
            val trips = grown(demand.dailyTrips, rate, place.base)
            val change = Math.multiplyExact(trips - demand.dailyTrips, 1_000L) / maxOf(1L, demand.dailyTrips)
            places += place.copy(counted = record.arrived, lastGrowth = change.coerceIn(-1_000L, 1_000L))
            if (trips == demand.dailyTrips) return@map record
            forgetsPlan = true
            // As on iOS, the grown demand keeps no home share: only demand from land has one.
            record.copy(demand = StationDemand(demand.kind, trips, demand.hinterland))
        }
        return TownGrowthMidnight(cleared.copy(growth = TownGrowth(places), passengers = passengers), forgetsPlan)
    }

    /** [trips] a day after growing by [rate] thousandths, rounded half away from zero, at least 1 more when it grows. */
    private fun grown(trips: Long, rate: Long, base: Long): Long {
        val limit = minOf(StationDemand.MAXIMUM_DAILY_TRIPS, Math.multiplyExact(base, TownGrowth.MAXIMUM_GROWTH))
        val product = Math.multiplyExact(trips, rate)
        var grown = Math.addExact(trips, Math.addExact(product, if (rate >= 0L) 500L else -500L) / 1_000L)
        if (rate > 0L && grown == trips) grown += 1L
        return maxOf(base, minOf(limit, grown))
    }

    /**
     * Why the growth breaks a rule, or `null`: places once each, by ascending
     * station among [stations], the ones that exist, with counts in range.
     */
    fun problem(growth: TownGrowth?, stations: Set<Long>): String? {
        if (growth == null) return null
        if (!growth.places.zipWithNext().all { (one, next) -> one.station < next.station }) {
            return "Town growth must list each station once, by ascending station."
        }
        val fits = growth.places.all { place ->
            place.station in stations && place.base in 1L..StationDemand.MAXIMUM_DAILY_TRIPS && place.counted >= 0L &&
                place.lastGrowth in -1_000L..1_000L && place.lastService in 0L..1_000L &&
                place.lastReached in 0L..TownGrowth.REACHED_STATIONS
        }
        return if (fits) null else "A station's town growth is out of range."
    }

    private fun withoutShortages(world: TownGrowthWorld): TownGrowthWorld =
        if (world.lastShort.isNullOrEmpty()) world else world.copy(lastShort = emptyList())
}
