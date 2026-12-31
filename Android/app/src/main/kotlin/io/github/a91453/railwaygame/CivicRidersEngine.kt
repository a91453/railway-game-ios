package io.github.a91453.railwaygame

/*
 * Decision 2148 (Android port of decisions 533 and 1104): the riders the
 * company's schools, hospitals and venues bring, as
 * `Sources/GameCore/Passenger/CivicRiders.swift` works them out. A school or
 * hospital a station serves draws riders from the other stations within its
 * reach, shared by their residents, who ride there and back on the day's own
 * hours: students on a school day, in the morning and home in the afternoon;
 * patients and visitors through the day, fewer at the weekend. Since
 * decision 1104 a venue brings riders the same way, each at its own hours.
 *
 * Pure values, whole numbers only. What Swift reads from `GameWorld`, this
 * takes as a [CivicRiderWorld] snapshot: the stations' points and demand,
 * the candidates tourists set out from, which station serves a point, the
 * day's holiday and typhoons, and a venue's own numbers ([CivicRiderVenues],
 * from `Venues.swift`, which this decision does not port). The calendar is
 * the package's [GameHolidayCalendar]. GameCore stays the one authority for
 * a running game; nothing in the app reads this yet. Where Swift traps on an
 * integer overflow this throws [ArithmeticException].
 */

/** The numbers of decision 533 (iOS `CivicRiderRules`). */
internal object CivicRiderRules {
    /** The students a school draws on a school day, at most, each riding there in the morning and home in the afternoon. */
    const val SCHOOL_STUDENTS: Long = 500

    /** The patients and visitors a hospital draws on a weekday, at most. */
    const val HOSPITAL_VISITORS: Long = 300

    /** One student a day for every this many residents of the stations within reach (and one patient for twice as many). */
    const val RESIDENTS_PER_STUDENT: Long = 40

    /** How far students come: the stations within 12 km of the school (64 world units to the metre). */
    const val SCHOOL_REACH: Long = 768_000

    /** How far patients come: 25 km. */
    const val HOSPITAL_REACH: Long = 1_600_000

    /** A hospital's patients on a Saturday, in thousandths of a weekday's. */
    const val HOSPITAL_SATURDAY: Long = 500

    /** A hospital's patients on a Sunday and a holiday, in thousandths of a weekday's. */
    const val HOSPITAL_DAY_OFF: Long = 200

    /** The months of the summer holiday, when no school opens (1 for the first). */
    val SUMMER_MONTHS: IntRange = 7..8

    /** How close buildings of a kind stand to share their riders (iOS `Tourism.reach`, `Land.catchmentRadius`): 800 m. */
    const val SHARING_REACH: Long = 51_200

    /** Each hour's share of the students' rides to school, hour 0 first. */
    val SCHOOL_OUTBOUND: List<Long> = listOf(0, 0, 0, 0, 0, 0, 2, 7, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

    /** And home. */
    val SCHOOL_BACK: List<Long> = listOf(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 1, 4, 3, 1, 0, 0, 1, 0, 0)

    /** The patients': to the morning clinics from seven and the afternoon ones after lunch. */
    val HOSPITAL_OUTBOUND: List<Long> = listOf(0, 0, 0, 0, 0, 0, 0, 2, 4, 4, 2, 0, 0, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0)

    /** And home from late morning. */
    val HOSPITAL_BACK: List<Long> = listOf(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 3, 0, 0, 2, 2, 1, 0, 0, 0, 0, 0, 0)
}

/** Every building kind the player can place (iOS `PlacedBuildingKind`), in exact Swift case order. */
internal enum class CivicRiderBuildingKind(override val rawValue: String) : MultiRegionRawValue {
    HOUSE("house"),
    SHOP("shop"),
    OFFICE("office"),
    WHARF("wharf"),
    MARINA("marina"),
    DEPARTMENT_STORE("departmentStore"),
    HOTEL("hotel"),
    AMUSEMENT_PARK("amusementPark"),
    PARK("park"),
    TEMPLE("temple"),
    SCHOOL("school"),
    HOSPITAL("hospital"),
    NIGHT_MARKET("nightMarket"),
    RAILWAY_MUSEUM("railwayMuseum"),
    MORNING_MARKET("morningMarket"),
    OFFICE_TOWER("officeTower"),
    LEISURE_FARM("leisureFarm"),
    THEATRE("theatre"),
    SPORTS_ARENA("sportsArena"),
    ;

    /** Whether it is a venue (decision 1104). */
    val isVenue: Boolean
        get() = when (this) {
            MORNING_MARKET, OFFICE_TOWER, LEISURE_FARM, THEATRE, SPORTS_ARENA -> true
            else -> false
        }

    /** Whether it brings riders of its own: a school or a hospital, and since decision 1104 a venue. */
    val bringsRiders: Boolean get() = this == SCHOOL || this == HOSPITAL || isVenue

    companion object {
        fun fromJson(json: JsonValue): CivicRiderBuildingKind = MultiRegionJson.asEnum(json)
    }
}

/** The riders a school, a hospital or a venue brings to the station that serves it today (iOS `CivicRiders`). */
internal data class CivicRiders(val kind: CivicRiderBuildingKind, val riders: Long)

/** How far a kind's riders come, one rider for how many residents, and each hour's share of their rides there and home. */
internal data class CivicRiderProfile(
    val reach: Long,
    val residentsPerRider: Long,
    val outbound: List<Long>,
    val back: List<Long>,
)

/** A venue's own numbers, from iOS `VenueRules` and `GameWorld.venueRidersExpected` (decision 1104). */
internal interface CivicRiderVenues {
    /** `(VenueRules.reach, residentsPerRider, outbound, back)` of [kind]. */
    fun profile(kind: CivicRiderBuildingKind): CivicRiderProfile

    /** The most riders a building of [kind] draws on game day [day] at [point], before the stations within reach cap it. */
    fun ridersExpected(kind: CivicRiderBuildingKind, point: CatalogPlanPoint, day: Long): Long
}

/** A placed building of the company's: its id, kind and centre. */
internal data class CivicRiderBuilding(val id: Long, val kind: CivicRiderBuildingKind, val centre: CatalogPlanPoint)

/** A station tourists may set out from (iOS `touristCandidates()`), with its catchment's residents. */
internal data class CivicRiderCandidate(val station: Long, val residents: Long)

/** What iOS's `addCivicFlows` and `civicRiders(at:)` read from the world. */
internal data class CivicRiderWorld(
    /** The company's placed buildings, in the world's order. */
    val placedBuildings: List<CivicRiderBuilding>,
    /** The candidates (`touristCandidates()`), in the world's station order. */
    val candidates: List<CivicRiderCandidate>,
    /** Every station's point, by id. */
    val stationPoints: Map<Long, CatalogPlanPoint>,
    /** Each station's daily trips (`stationDemand(of:)?.dailyTrips`); a station it lacks has no demand. */
    val dailyTrips: Map<Long, Long>,
    /** The station serving [CatalogPlanPoint] on foot (`servingStation(at:)`), or `null`. */
    val servingStation: (CatalogPlanPoint) -> Long?,
    /** Whether a typhoon active on the day covers the point (`typhoons(onDay:)`). */
    val typhoonBlows: (day: Long, point: CatalogPlanPoint) -> Boolean,
    /** Whether the day is one of the world's holidays (`holiday(onDay:) != nil`). */
    val isHoliday: (day: Long) -> Boolean,
    /** The venues' numbers. */
    val venues: CivicRiderVenues,
)

/** The riders on each pair, already shared among the 24 hours (the `hours` of iOS `TouristFlows.Pair`). */
internal class CivicRiderFlows {
    private val pairs = LinkedHashMap<Long, LinkedHashMap<Long, List<Long>>>()

    /** Adds [hours] to the pair from [origin] to [destination] (iOS `TouristFlows.add(hours:from:to:)`). */
    fun add(hours: List<Long>, origin: Long, destination: Long) {
        val row = pairs.getOrPut(origin) { LinkedHashMap() }
        val existing = row[destination]
        row[destination] = if (existing == null || existing.isEmpty()) hours.toList() else existing.zip(hours) { a, b -> Math.addExact(a, b) }
    }

    /** The pair's hours; empty for none. */
    fun hours(origin: Long, destination: Long): List<Long> = pairs[origin]?.get(destination) ?: emptyList()

    /** Every pair with hours, by origin then destination. */
    fun all(): List<Triple<Long, Long, List<Long>>> =
        pairs.entries.sortedBy { it.key }.flatMap { (origin, row) -> row.entries.sortedBy { it.key }.map { Triple(origin, it.key, it.value) } }

    val isEmpty: Boolean get() = pairs.isEmpty()
}

internal object CivicRidersEngine {
    /** The rider profile of [kind] (decisions 533 and 1104): a venue's from [venues]. */
    fun riderProfile(kind: CivicRiderBuildingKind, venues: CivicRiderVenues): CivicRiderProfile = when (kind) {
        CivicRiderBuildingKind.SCHOOL -> CivicRiderProfile(
            CivicRiderRules.SCHOOL_REACH, CivicRiderRules.RESIDENTS_PER_STUDENT, CivicRiderRules.SCHOOL_OUTBOUND, CivicRiderRules.SCHOOL_BACK,
        )
        CivicRiderBuildingKind.HOSPITAL -> CivicRiderProfile(
            CivicRiderRules.HOSPITAL_REACH, CivicRiderRules.RESIDENTS_PER_STUDENT * 2, CivicRiderRules.HOSPITAL_OUTBOUND, CivicRiderRules.HOSPITAL_BACK,
        )
        else -> venues.profile(kind)
    }

    /** The company's riders-bringing buildings, by placing (iOS `civicRiderBuildings`). */
    fun civicRiderBuildings(world: CivicRiderWorld): List<Long> = world.placedBuildings.filter { it.kind.bringsRiders }.map { it.id }

    /**
     * The most riders a building of [kind] draws on game day [day] at
     * [point], before the stations within reach cap it: none on a day its
     * kind is shut or a typhoon blows there.
     */
    fun civicRidersExpected(world: CivicRiderWorld, kind: CivicRiderBuildingKind, point: CatalogPlanPoint, day: Long): Long {
        if (world.typhoonBlows(day, point)) return 0
        val weekday = GameHolidayCalendar.weekday(day)
        val dayOff = world.isHoliday(day)
        return when (kind) {
            CivicRiderBuildingKind.SCHOOL -> {
                val month = GameHolidayCalendar.dateOfDay(day).month
                if (dayOff || GameHolidayCalendar.isWeekend(day) || month in CivicRiderRules.SUMMER_MONTHS) 0 else CivicRiderRules.SCHOOL_STUDENTS
            }
            CivicRiderBuildingKind.HOSPITAL -> {
                val share = if (dayOff || weekday == 0) {
                    CivicRiderRules.HOSPITAL_DAY_OFF
                } else if (weekday == 6) {
                    CivicRiderRules.HOSPITAL_SATURDAY
                } else {
                    1_000L
                }
                CivicRiderRules.HOSPITAL_VISITORS * share / 1_000
            }
            // Decision 1104: a venue's.
            else -> world.venues.ridersExpected(kind, point, day)
        }
    }

    /**
     * Adds the riders of the company's schools, hospitals and venues on game
     * day [day] to [flows], [reaches] saying which pairs can ride, and
     * returns how many come to each, by building id (iOS `addCivicFlows`).
     * A building draws from the candidates within its reach that can ride to
     * the station serving it, never that station itself, shared by their
     * residents (or, on a map without a city, their daily trips); at most one
     * rider for its residents per rider. Buildings of a kind within
     * [CivicRiderRules.SHARING_REACH] of one another share their riders.
     * Each rides back on its kind's hours when the way back is open too.
     */
    fun addCivicFlows(world: CivicRiderWorld, day: Long, flows: CivicRiderFlows, reaches: (Long, Long) -> Boolean): Map<Long, Long> {
        val buildings = world.placedBuildings.filter { it.kind.bringsRiders }
        if (buildings.isEmpty()) return emptyMap()
        val candidates = world.candidates
        val cityless = candidates.all { it.residents == 0L }
        val points = world.stationPoints
        val near = Math.multiplyExact(CivicRiderRules.SHARING_REACH, CivicRiderRules.SHARING_REACH)
        val arrivals = LinkedHashMap<Long, Long>()
        for (building in buildings) {
            val expected = civicRidersExpected(world, building.kind, building.centre, day)
            if (expected <= 0) continue
            val station = world.servingStation(building.centre) ?: continue
            val profile = riderProfile(building.kind, world.venues)
            val reach = profile.reach
            val reachSquared = Math.multiplyExact(reach, reach)
            val sources = candidates.mapNotNull { candidate ->
                if (candidate.station == station) return@mapNotNull null
                val point = points[candidate.station] ?: return@mapNotNull null
                if (squaredDistance(point, building.centre) > reachSquared) return@mapNotNull null
                val weight = if (cityless) world.dailyTrips[candidate.station] ?: 0 else candidate.residents
                if (weight <= 0 || !reaches(candidate.station, station)) return@mapNotNull null
                candidate.station to weight
            }
            if (sources.isEmpty()) continue
            val sharing = maxOf(1, buildings.count { other -> other.kind == building.kind && squaredDistance(other.centre, building.centre) <= near }).toLong()
            val potential = sources.fold(0L) { sum, source -> Math.addExact(sum, source.second) } / profile.residentsPerRider
            val riders = minOf(expected, potential) / sharing
            if (riders <= 0) continue
            val shares = apportion(riders, sources.map { it.second })
            for ((source, share) in sources.zip(shares)) {
                if (share <= 0) continue
                flows.add(apportion(share, profile.outbound), source.first, station)
                if (reaches(station, source.first)) flows.add(apportion(share, profile.back), station, source.first)
            }
            arrivals[building.id] = riders
        }
        return arrivals
    }

    /**
     * The riders the company's schools, hospitals and venues served by
     * station [id] bring on game day [day], a kind at a time in the kinds'
     * order, as [reaches] has the passenger model reach them; empty when none
     * comes (iOS `civicRiders(at:)`, on the world's current day).
     */
    fun civicRiders(world: CivicRiderWorld, id: Long, day: Long, reaches: (Long, Long) -> Boolean): List<CivicRiders> {
        val served = world.placedBuildings.filter { it.kind.bringsRiders && world.servingStation(it.centre) == id }
        if (served.isEmpty()) return emptyList()
        val arrivals = addCivicFlows(world, day, CivicRiderFlows(), reaches)
        return CivicRiderBuildingKind.entries.filter { it.bringsRiders }.mapNotNull { kind ->
            val riders = served.filter { it.kind == kind }.fold(0L) { sum, building -> Math.addExact(sum, arrivals[building.id] ?: 0) }
            if (riders > 0) CivicRiders(kind, riders) else null
        }
    }

    /**
     * [total] shared in proportion to [weights] by largest remainder, ties to
     * the earlier (iOS `GameWorld.apportion(_:by:)`); all zeros when the
     * weights add up to nothing.
     */
    fun apportion(total: Long, weights: List<Long>): List<Long> {
        val sum = weights.fold(0L) { acc, weight -> Math.addExact(acc, weight) }
        if (sum <= 0) return List(weights.size) { 0L }
        val shares = weights.map { Math.multiplyExact(total, it) / sum }.toMutableList()
        val remainders = weights.map { Math.multiplyExact(total, it) % sum }
        val left = Math.subtractExact(total, shares.fold(0L) { acc, share -> Math.addExact(acc, share) })
        require(left >= 0) { "Can't take a prefix of negative length from a collection" }
        val order = weights.indices.sortedWith { a, b -> if (remainders[a] != remainders[b]) remainders[b].compareTo(remainders[a]) else a.compareTo(b) }
        for (index in order.take(minOf(left, order.size.toLong()).toInt())) shares[index] = Math.addExact(shares[index], 1L)
        return shares
    }

    private fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }
}
