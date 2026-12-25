package io.github.a91453.railwaygame

/*
 * Decision 2142 (iOS decision 1104, FUSE-BUILDING-KINDS): the five company
 * venues (morning market, office tower, leisure farm, theatre and sports arena)
 * that draw riders on hours of their own and count the riders who reached them
 * as their customers at midnight. A 1:1 port of GameCore's `City/Venues.swift`.
 *
 * Pure values, whole numbers only: what Swift mutates on `GameWorld`, this
 * takes as immutable inputs and returns as new values. GameCore remains the
 * one authority for a world's state; nothing in the app reads this yet.
 * Where Swift traps on integer overflow this throws [ArithmeticException].
 * Change iOS first: the tests read the Swift sources directly.
 */

/** A day's weather (iOS `Weather`, decision 162). */
internal enum class VenueWeather(override val rawValue: String) : MultiRegionRawValue {
    CLEAR("clear"),
    RAIN("rain"),
    THUNDERSTORM("thunderstorm"),
}

/** The numbers and schedules of decision 1104 (iOS `VenueRules`). */
internal object VenueRules {
    /** How far a school / morning market draws riders: 12 km (iOS `CivicRiderRules.schoolReach`). */
    const val SCHOOL_REACH: Long = 768_000L

    /** How far a hospital / other venue draws riders: 25 km (iOS `CivicRiderRules.hospitalReach`). */
    const val HOSPITAL_REACH: Long = 1_600_000L

    /** Distance within which venues of the same kind share riders: 800 m (iOS `Tourism.reach`). */
    const val SHARING_REACH: Long = 51_200L

    /** Maximum visitors stored in a save (iOS `GameWorld.maximumAccrued`): 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** The five venue building kinds, in catalog order. */
    val VENUES: List<CityPlacedBuildingKind> = listOf(
        CityPlacedBuildingKind.MORNING_MARKET,
        CityPlacedBuildingKind.OFFICE_TOWER,
        CityPlacedBuildingKind.LEISURE_FARM,
        CityPlacedBuildingKind.THEATRE,
        CityPlacedBuildingKind.SPORTS_ARENA,
    )

    private val MORNING_MARKET_OUTBOUND = listOf(
        0L, 0L, 0L, 0L, 0L, 2L, 4L, 3L, 1L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L,
    )
    private val OFFICE_TOWER_OUTBOUND = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 2L, 5L, 3L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L,
    )
    private val LEISURE_FARM_OUTBOUND = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 3L, 4L, 2L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L,
    )
    private val THEATRE_OUTBOUND = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 4L, 5L, 0L, 0L, 0L, 0L,
    )
    private val SPORTS_ARENA_OUTBOUND = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 3L, 5L, 1L, 0L, 0L, 0L, 0L,
    )

    private val MORNING_MARKET_BACK = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 3L, 3L, 2L, 1L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L,
    )
    private val OFFICE_TOWER_BACK = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 2L, 4L, 3L, 1L, 0L, 0L, 0L,
    )
    private val LEISURE_FARM_BACK = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 3L, 4L, 2L, 0L, 0L, 0L, 0L, 0L, 0L,
    )
    private val THEATRE_BACK = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 2L, 6L, 2L,
    )
    private val SPORTS_ARENA_BACK = listOf(
        0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 0L, 1L, 7L, 2L, 0L,
    )
    private val ZERO_HOURS = List(24) { 0L }

    /** The riders a venue of [kind] draws on an ordinary day, at most. */
    fun riders(kind: CityPlacedBuildingKind): Long = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> 240L
        CityPlacedBuildingKind.OFFICE_TOWER -> 360L
        CityPlacedBuildingKind.LEISURE_FARM -> 240L
        CityPlacedBuildingKind.THEATRE -> 240L
        CityPlacedBuildingKind.SPORTS_ARENA -> 480L
        else -> 0L
    }

    /** One rider a day for every this many residents of the stations within reach. */
    fun residentsPerRider(kind: CityPlacedBuildingKind): Long = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET, CityPlacedBuildingKind.OFFICE_TOWER -> 40L
        CityPlacedBuildingKind.THEATRE -> 60L
        CityPlacedBuildingKind.LEISURE_FARM -> 80L
        CityPlacedBuildingKind.SPORTS_ARENA -> 20L
        else -> 40L
    }

    /** How far its riders come, in world units: 12 km for a market, 25 km for the others. */
    fun reach(kind: CityPlacedBuildingKind): Long =
        if (kind == CityPlacedBuildingKind.MORNING_MARKET) SCHOOL_REACH else HOSPITAL_REACH

    /** Tourism base day factor in thousandths (iOS `Tourism.dayFactor(weekday:holiday:)`). */
    fun tourismDayFactor(weekday: Int, holiday: Boolean): Long {
        if (holiday) return 2_000L
        return when (weekday) {
            6 -> 1_600L
            0 -> 1_300L
            else -> 600L
        }
    }

    /** Weekday of game day [day], 0 for Sunday to 6 for Saturday (day 0 is Monday). */
    fun weekday(ofDay: Long): Int = ((Math.addExact(ofDay, 1L) % 7L + 7L) % 7L).toInt()

    /**
     * The day's factor of a venue of [kind], in thousandths ([weekday] is 0 for
     * Sunday). Exact 1:1 match to `VenueRules.dayFactor(_:weekday:holiday:weather:)`.
     */
    fun dayFactor(
        kind: CityPlacedBuildingKind,
        weekday: Int,
        holiday: Boolean,
        weather: VenueWeather,
    ): Long = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> {
            if (weekday == 1 && !holiday) {
                0L
            } else if (holiday || weekday == 0 || weekday == 6) {
                1_300L
            } else {
                1_000L
            }
        }
        CityPlacedBuildingKind.OFFICE_TOWER -> {
            if (holiday || weekday == 0) {
                0L
            } else if (weekday == 6) {
                150L
            } else {
                1_000L
            }
        }
        CityPlacedBuildingKind.LEISURE_FARM -> {
            val rain = when (weather) {
                VenueWeather.CLEAR -> 1_000L
                VenueWeather.RAIN -> 700L
                VenueWeather.THUNDERSTORM -> 400L
            }
            tourismDayFactor(weekday = weekday, holiday = holiday) * rain / 1_000L
        }
        CityPlacedBuildingKind.THEATRE -> {
            if (weekday == 1 && !holiday) {
                0L
            } else if (holiday || weekday == 5 || weekday == 6) {
                1_300L
            } else {
                1_000L
            }
        }
        CityPlacedBuildingKind.SPORTS_ARENA -> {
            if (holiday || weekday == 5 || weekday == 6 || weekday == 0) 1_000L else 80L
        }
        else -> 0L
    }

    /** Each hour's share of outbound rides to the venue, hour 0 first (24 entries). */
    fun outbound(kind: CityPlacedBuildingKind): List<Long> = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> MORNING_MARKET_OUTBOUND
        CityPlacedBuildingKind.OFFICE_TOWER -> OFFICE_TOWER_OUTBOUND
        CityPlacedBuildingKind.LEISURE_FARM -> LEISURE_FARM_OUTBOUND
        CityPlacedBuildingKind.THEATRE -> THEATRE_OUTBOUND
        CityPlacedBuildingKind.SPORTS_ARENA -> SPORTS_ARENA_OUTBOUND
        else -> ZERO_HOURS
    }

    /** Each hour's share of return rides home from the venue, hour 0 first (24 entries). */
    fun back(kind: CityPlacedBuildingKind): List<Long> = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> MORNING_MARKET_BACK
        CityPlacedBuildingKind.OFFICE_TOWER -> OFFICE_TOWER_BACK
        CityPlacedBuildingKind.LEISURE_FARM -> LEISURE_FARM_BACK
        CityPlacedBuildingKind.THEATRE -> THEATRE_BACK
        CityPlacedBuildingKind.SPORTS_ARENA -> SPORTS_ARENA_BACK
        else -> ZERO_HOURS
    }

    /** What the company takes per customer, in cents. */
    fun spend(kind: CityPlacedBuildingKind): Long = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> 1_500L
        CityPlacedBuildingKind.OFFICE_TOWER -> 2_500L
        CityPlacedBuildingKind.LEISURE_FARM -> 10_000L
        CityPlacedBuildingKind.THEATRE -> 10_000L
        CityPlacedBuildingKind.SPORTS_ARENA -> 6_000L
        else -> 0L
    }

    /** Goods and running costs, in hundredths of what the venue takes. */
    fun variableCostPercent(kind: CityPlacedBuildingKind): Long = when (kind) {
        CityPlacedBuildingKind.MORNING_MARKET -> 30L
        CityPlacedBuildingKind.OFFICE_TOWER -> 40L
        CityPlacedBuildingKind.LEISURE_FARM -> 80L
        CityPlacedBuildingKind.THEATRE -> 90L
        CityPlacedBuildingKind.SPORTS_ARENA -> 80L
        else -> 0L
    }
}

/** Placed-building snapshot for [VenuesEngine] (compatible with `PlacedBuilding` JSON fields). */
internal data class VenuePlacedBuilding(
    val id: Long,
    val kind: CityPlacedBuildingKind,
    val centre: CityPlanPoint,
    val visitors: Long = 0L,
    val look: Int = 0,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "kind" to kind.toJson(),
        "centre" to centre.toJson(),
        "look" to if (look != 0) MultiRegionJson.number(look.toLong()) else null,
        "visitors" to if (visitors != 0L) MultiRegionJson.number(visitors) else null,
    )

    companion object {
        fun fromJson(json: JsonValue): VenuePlacedBuilding {
            val members = MultiRegionJsonObject(json)
            return VenuePlacedBuilding(
                id = members.long("id"),
                kind = members.enum("kind"),
                centre = CityPlanPoint.fromJson(members.value("centre")),
                visitors = members.optional("visitors")?.let(MultiRegionJson::asLong) ?: 0L,
                look = members.optional("look")?.let {
                    val value = MultiRegionJson.asLong(it)
                    if (value !in Int.MIN_VALUE..Int.MAX_VALUE) {
                        throw MultiRegionDecodingException("\"look\" is out of range.")
                    }
                    value.toInt()
                } ?: 0,
            )
        }
    }
}

/** Source station candidate for computing venue civic rider flows. */
internal data class VenueSourceStation(
    val stationId: Long,
    val point: CityPlanPoint,
    val residents: Long,
    val dailyTrips: Long,
)

/** Computed venue arrivals per building ID and hourly OD flows `(fromStation to toStation) -> 24 hours`. */
internal data class VenueFlowResult(
    val arrivals: Map<Long, Long>,
    val hourlyFlows: Map<Pair<Long, Long>, List<Long>>,
) {
    fun hourly(from: Long, to: Long): List<Long> = hourlyFlows[from to to] ?: List(24) { 0L }
}

/** Pure-value counterparts of `GameWorld`'s venue rules (iOS `Venues.swift`). */
internal object VenuesEngine {
    /**
     * The most riders a venue of [kind] draws on game day [onDay] at [at]
     * (decision 1104), before stations within reach cap it. Only queries
     * [weatherAt] for [CityPlacedBuildingKind.LEISURE_FARM].
     */
    fun venueRidersExpected(
        kind: CityPlacedBuildingKind,
        at: CityPlanPoint,
        onDay: Long,
        isHoliday: (Long) -> Boolean = { false },
        weatherAt: (Long, CityPlanPoint) -> VenueWeather = { _, _ -> VenueWeather.CLEAR },
    ): Long {
        val weather = if (kind == CityPlacedBuildingKind.LEISURE_FARM) {
            weatherAt(onDay, at)
        } else {
            VenueWeather.CLEAR
        }
        val factor = VenueRules.dayFactor(
            kind = kind,
            weekday = VenueRules.weekday(onDay),
            holiday = isHoliday(onDay),
            weather = weather,
        )
        return Math.multiplyExact(VenueRules.riders(kind), factor) / 1_000L
    }

    /**
     * Counts the riders who reached each venue on [day] (decision 1104),
     * storing each venue's count in `visitors`. Does nothing when [day] < 0 or
     * when no venue exists in [buildings]; leaves non-venue buildings unchanged.
     */
    fun closeVenueDay(
        buildings: List<VenuePlacedBuilding>,
        day: Long,
        arrivalsOnDay: (Long) -> Map<Long, Long>,
    ): List<VenuePlacedBuilding> {
        if (day < 0L || buildings.none { it.kind.isVenue }) return buildings
        val arrivals = arrivalsOnDay(day)
        return buildings.map { building ->
            if (building.kind.isVenue) building.copy(visitors = arrivals[building.id] ?: 0L) else building
        }
    }

    /**
     * The customers venue [building] has on [onDay] (decision 1104): for the
     * day that just closed (`today - 1`), returns the stored [building.visitors];
     * for any other day, queries [currentArrivalsOnDay].
     */
    fun venueCustomers(
        building: VenuePlacedBuilding,
        onDay: Long,
        now: GameTime,
        currentArrivalsOnDay: (Long) -> Map<Long, Long>,
    ): Long {
        val today = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY)
        if (onDay == Math.subtractExact(today, 1L)) return building.visitors
        return currentArrivalsOnDay(onDay)[building.id] ?: 0L
    }

    /**
     * Pure-value civic-flow allocation for venue buildings (mirroring
     * `addCivicFlows` in `CivicRiders.swift` for venues): computes each venue's
     * arrivals and 24-hour outbound/return passenger flows using
     * [LineAccounts.apportion].
     */
    fun computeVenueFlows(
        buildings: List<VenuePlacedBuilding>,
        sources: List<VenueSourceStation>,
        servingStationOf: (CityPlanPoint) -> Long?,
        onDay: Long,
        isHoliday: (Long) -> Boolean = { false },
        weatherAt: (Long, CityPlanPoint) -> VenueWeather = { _, _ -> VenueWeather.CLEAR },
        typhoonCovers: (Long, CityPlanPoint) -> Boolean = { _, _ -> false },
        reaches: (Long, Long) -> Boolean = { _, _ -> true },
    ): VenueFlowResult {
        val venues = buildings.filter { it.kind.isVenue }
        if (venues.isEmpty()) return VenueFlowResult(emptyMap(), emptyMap())
        val cityless = sources.all { it.residents == 0L }
        val nearSquared = VenueRules.SHARING_REACH * VenueRules.SHARING_REACH
        val arrivals = linkedMapOf<Long, Long>()
        val flows = linkedMapOf<Pair<Long, Long>, LongArray>()

        fun addHours(from: Long, to: Long, hours: List<Long>) {
            val bucket = flows.getOrPut(from to to) { LongArray(24) }
            for (h in 0 until 24) bucket[h] = Math.addExact(bucket[h], hours[h])
        }

        for (building in venues) {
            if (typhoonCovers(onDay, building.centre)) continue
            val expected = venueRidersExpected(building.kind, building.centre, onDay, isHoliday, weatherAt)
            if (expected <= 0L) continue
            val station = servingStationOf(building.centre) ?: continue
            val reach = VenueRules.reach(building.kind)
            val reachSquared = Math.multiplyExact(reach, reach)
            val matchedSources = sources.mapNotNull { candidate ->
                if (candidate.stationId == station) return@mapNotNull null
                val dx = candidate.point.x - building.centre.x
                val dy = candidate.point.y - building.centre.y
                if (dx * dx + dy * dy > reachSquared) return@mapNotNull null
                val weight = if (cityless) candidate.dailyTrips else candidate.residents
                if (weight <= 0L || !reaches(candidate.stationId, station)) return@mapNotNull null
                candidate.stationId to weight
            }
            if (matchedSources.isEmpty()) continue
            val sharing = maxOf(
                1,
                venues.count { other ->
                    val dx = other.centre.x - building.centre.x
                    val dy = other.centre.y - building.centre.y
                    other.kind == building.kind && dx * dx + dy * dy <= nearSquared
                },
            ).toLong()
            val totalWeight = matchedSources.fold(0L) { sum, pair -> Math.addExact(sum, pair.second) }
            val potential = totalWeight / VenueRules.residentsPerRider(building.kind)
            val riders = minOf(expected, potential) / sharing
            if (riders <= 0L) continue
            val outboundWeights = VenueRules.outbound(building.kind)
            val backWeights = VenueRules.back(building.kind)
            val shares = LineAccounts.apportion(riders, matchedSources.map { it.second })
            for ((source, share) in matchedSources.zip(shares)) {
                if (share <= 0L) continue
                addHours(source.first, station, LineAccounts.apportion(share, outboundWeights))
                if (reaches(station, source.first)) {
                    addHours(station, source.first, LineAccounts.apportion(share, backWeights))
                }
            }
            arrivals[building.id] = riders
        }
        return VenueFlowResult(
            arrivals = arrivals,
            hourlyFlows = flows.mapValues { it.value.toList() },
        )
    }

    /** Whether a building's stored [visitors] count obeys `placedBuildingProblem()`'s rule. */
    fun isValidVisitors(kind: CityPlacedBuildingKind, visitors: Long): Boolean =
        if (kind.isSight || kind.isVenue) visitors in 0L..VenueRules.MAXIMUM_ACCRUED else visitors == 0L
}
