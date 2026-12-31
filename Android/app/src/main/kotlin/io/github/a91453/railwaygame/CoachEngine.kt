package io.github.a91453.railwaygame

/*
 * Decision 2187 (iOS decision 706): intercity coaches, a 1:1 port of
 * GameCore's `Passenger/Coach.swift`. The company runs none of them: between
 * two stations that each serve a coach stop, part of the railway's trips ride a
 * direct coach that is cheaper or quicker; and the coach stops bring the station
 * that serves them passengers, on the hours the coaches call.
 *
 * Everything is nested in [CoachEngine], so the package gains one name. The
 * riders are shared out as an airport's are ([AirportEngine.shareRiders]).
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place
 * comes back as a new value. GameCore stays the one authority for a world, and
 * nothing in the app reads this yet. IDs are their raw values. Where Swift
 * traps this throws. Change iOS first: the tests read the Swift source.
 */

/** The rules of the coaches. */
internal object CoachEngine {
    /** The most coach stops a world holds, and the most links each lists. */
    const val MAXIMUM_STOPS: Int = 128
    const val MAXIMUM_LINKS: Int = 16

    /** The passengers of an average coach. */
    const val PASSENGERS_PER_COACH: Long = 24L

    /** The rail riders for every thousand coach passengers of a stop, before the stations within reach cap them. */
    const val RIDERS_PER_THOUSAND: Long = 200L

    /** As an airport's. */
    const val RESIDENTS_PER_RIDER: Long = AirportEngine.RESIDENTS_PER_RIDER
    const val BUSIEST_STATIONS: Int = AirportEngine.BUSIEST_STATIONS

    /** The most of a pair's trips the coach takes, in thousandths. */
    const val CAP: Long = 250L

    /** What a minute is worth beside the fares, in money. */
    const val MONEY_PER_MINUTE: Long = 5L

    /** The minutes a day the coaches of a link are spread over, and the longest wait counted. */
    const val SERVICE_MINUTES: Long = 16L * 60L
    const val LONGEST_WAIT: Long = 30L

    /** The coach takes nothing while the train costs no more than this many thousandths of it, and [CAP] from [ALL_AT] on. */
    const val NONE_AT: Long = 700L
    const val ALL_AT: Long = 1_300L

    private const val MAXIMUM_ACCRUED: Long = OperationsEngine.MAXIMUM_ACCRUED

    // region Numbers

    /** A day's coaches and passengers, in thousandths of a weekday's; [weekday] 0 is Sunday. */
    fun dayFactor(weekday: Int, holiday: Boolean): Long = when {
        holiday || weekday == 5 -> 1_090L
        weekday == 6 -> 900L
        weekday == 0 -> 930L
        else -> 1_000L
    }

    /** The minutes waited for one of [coaches] a day: half the gap between them, at most [LONGEST_WAIT]. */
    fun waitMinutes(coaches: Long): Long = minOf(LONGEST_WAIT, SERVICE_MINUTES / Math.multiplyExact(2L, maxOf(1L, coaches)))

    /** The share of a pair's trips that ride the coach, in thousandths, when the train costs [rail] and the coach [coach] minutes. */
    fun share(rail: Long, coach: Long): Long {
        val ratio = Math.multiplyExact(rail, 1_000L) / maxOf(1L, coach)
        if (ratio <= NONE_AT) return 0L
        return minOf(CAP, Math.multiplyExact(ratio - NONE_AT, CAP) / (ALL_AT - NONE_AT))
    }

    // endregion

    // region Values

    /** The direct coaches from a stop to another (iOS `CoachLink`). */
    data class Link(
        /** The other stop's number. */
        val to: Long,
        /** The coaches of a weekday, their minutes on the way and the fare, in whole dollars. */
        val dailyCoaches: Long,
        val minutes: Long,
        val fare: Long,
    ) {
        val isValid: Boolean
            get() = to >= 1L && dailyCoaches in 1L..MAXIMUM_ACCRUED && minutes in 1L..MAXIMUM_ACCRUED && fare in 0L..MAXIMUM_ACCRUED

        /** What riding it costs, in minutes: the ride, the wait and the fare. */
        val cost: Long get() = Math.addExact(Math.addExact(minutes, waitMinutes(dailyCoaches)), fare / MONEY_PER_MINUTE)
    }

    /** A coach stop on the map (iOS `CoachStop`): the real stops within a short walk of each other, taken as one. */
    data class Stop(
        /** Its number, from 1 in the order the map lists them. */
        val id: Long,
        val name: String,
        val point: CatalogPlanPoint,
        /** The coaches that call on a weekday, and the passengers who get on and off them here. */
        val dailyCoaches: Long,
        val dailyPassengers: Long,
        /** The weights of the 24 hours its coaches call in, hour 0 first. */
        val hours: List<Long>,
        /** The direct coaches to the map's other stops, by ascending number. */
        val links: List<Link> = emptyList(),
        /** The passengers here and the riders among them, both ways together, of the day that last ended. */
        val yesterdayPassengers: Long = 0L,
        val yesterdayRiders: Long = 0L,
    ) : MultiRegionEncodable {
        internal val hasValidCounts: Boolean
            get() = dailyCoaches in 1L..MAXIMUM_ACCRUED && dailyPassengers in 1L..MAXIMUM_ACCRUED && hours.size == 24 &&
                hours.all { it in 0L..MAXIMUM_ACCRUED } && hours.any { it > 0L }

        internal fun isSameAs(other: Stop): Boolean = AirportEngine.sameText(name, other.name) && copy(name = "") == other.copy(name = "")

        /** A link is four numbers: the stop, its coaches, minutes and fare. */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.number(id),
            "name" to MultiRegionJson.text(name),
            "x" to MultiRegionJson.number(point.x),
            "y" to MultiRegionJson.number(point.y),
            "dailyCoaches" to MultiRegionJson.number(dailyCoaches),
            "dailyPassengers" to MultiRegionJson.number(dailyPassengers),
            "hours" to MultiRegionJson.numbers(hours),
            "links" to if (links.isEmpty()) {
                null
            } else {
                MultiRegionJson.numbers(links.flatMap { listOf(it.to, it.dailyCoaches, it.minutes, it.fare) })
            },
            "yesterdayPassengers" to yesterdayPassengers.takeIf { it != 0L }?.let(MultiRegionJson::number),
            "yesterdayRiders" to yesterdayRiders.takeIf { it != 0L }?.let(MultiRegionJson::number),
        )

        companion object {
            /** Reads a coach stop; its bounds are [problem]'s to check. */
            fun fromJson(json: JsonValue): Stop {
                val members = MultiRegionJsonObject(json)
                val flat = members.optional("links")?.let { MultiRegionJson.list(it, MultiRegionJson::asLong) }.orEmpty()
                if (flat.size % 4 != 0) throw MultiRegionDecodingException("A coach stop's links are four numbers each.")
                return Stop(
                    id = members.long("id"),
                    name = members.text("name"),
                    point = CatalogPlanPoint(members.long("x"), members.long("y")),
                    dailyCoaches = members.long("dailyCoaches"),
                    dailyPassengers = members.long("dailyPassengers"),
                    hours = members.longs("hours"),
                    links = flat.chunked(4) { (to, coaches, minutes, fare) -> Link(to, coaches, minutes, fare) },
                    yesterdayPassengers = members.optional("yesterdayPassengers")?.let(MultiRegionJson::asLong) ?: 0L,
                    yesterdayRiders = members.optional("yesterdayRiders")?.let(MultiRegionJson::asLong) ?: 0L,
                )
            }
        }
    }

    /** A coach stop's day (iOS `CoachDay`). */
    data class Day(
        val stop: Stop,
        /** The station whose trains its passengers ride, or `null` when none serves it. */
        val station: Long?,
        /** Whether a typhoon stops the coaches. */
        val isClosed: Boolean,
        /** The day's coaches and the passengers who get on and off here. */
        val coaches: Long,
        val passengers: Long,
        /** Those of them who ride the company's trains from the stop and to it. */
        val ridersFrom: Long,
        val ridersTo: Long,
    ) {
        val riders: Long get() = Math.addExact(ridersFrom, ridersTo)
    }

    // endregion

    // region The world's coach stops

    /** The part of a `GameWorld` the coaches read and change. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val stops: List<Stop> = emptyList(),
        /** The holidays and the typhoons; `null` without them. */
        val disruptions: HolidayDisruptions? = null,
    )

    /** The world after a command, and whether its passenger plan has to be worked out again. */
    data class Change(val world: World, val invalidatesPassengerPlan: Boolean)

    /** A stop's day with the stations its riders are shared among. */
    data class Counted(val day: Day, val shares: AirportEngine.Shares)

    /**
     * Sets the coach stops of the map, numbered from 1 in the order given.
     * Free. Those outside the map, without coaches or passengers, and past
     * [MAXIMUM_STOPS] are left out, as are a stop's links to stops left out, to
     * itself, or past [MAXIMUM_LINKS]; a link's `to` counts the stops of [list]
     * from 1. A stop the map already had, by its name and point, keeps the
     * counts of the day that last ended.
     */
    fun setStops(world: World, list: List<Stop>): Change {
        val picked = list.withIndex().filter { (_, stop) ->
            stop.point.x in 0L..<world.bounds.width && stop.point.y in 0L..<world.bounds.height && stop.name.isNotEmpty() && stop.hasValidCounts
        }.take(MAXIMUM_STOPS)
        val number = picked.withIndex().associate { (at, entry) -> entry.index + 1L to at + 1L }
        val kept = picked.map { (index, stop) ->
            val links = stop.links
                .filter { it.isValid && it.to != index + 1L }
                .mapNotNull { link -> number[link.to]?.let { link.copy(to = it) } }
                .distinctBy { it.to }
                .sortedBy { it.to }
                .take(MAXIMUM_LINKS)
            val old = world.stops.firstOrNull { AirportEngine.sameText(it.name, stop.name) && it.point == stop.point }
            stop.copy(
                id = number.getValue(index + 1L),
                links = links,
                yesterdayPassengers = old?.yesterdayPassengers ?: 0L,
                yesterdayRiders = old?.yesterdayRiders ?: 0L,
            )
        }
        if (kept.size == world.stops.size && kept.zip(world.stops).all { (a, b) -> a.isSameAs(b) }) return Change(world, false)
        return Change(world.copy(stops = kept), true)
    }

    /** The coach stops' stations today, in the stops' order; `null` for a stop no station serves. */
    fun stations(world: World, network: AirportEngine.RiderNetwork): List<Long?> = world.stops.map { network.servingStation(it.point) }

    /** The cheapest direct coach between each pair of stations that both serve a coach stop, by origin and destination. */
    fun rivals(world: World, network: AirportEngine.RiderNetwork): Map<Long, Map<Long, Link>> {
        val serving = stations(world, network)
        val rivals = LinkedHashMap<Long, LinkedHashMap<Long, Link>>()
        for ((index, stop) in world.stops.withIndex()) {
            val origin = serving[index] ?: continue
            for (link in stop.links) {
                val destination = serving[Math.toIntExact(link.to - 1L)]
                if (destination == null || destination == origin) continue
                val old = rivals[origin]?.get(destination)
                if (old != null && old.cost <= link.cost) continue
                rivals.getOrPut(origin) { LinkedHashMap() }[destination] = link
            }
        }
        return rivals
    }

    /**
     * [trips] less those that ride [rival]'s coach instead, when the railway's
     * fastest way takes [minutes] and pays [fare] (iOS `tripFare`; `null` for none).
     */
    fun kept(trips: Long, minutes: Long, fare: Money?, rival: Link?): Long {
        if (rival == null || trips <= 0L) return trips
        val dollars = OperationsEngine.wholeDollars(fare?.amount ?: 0L).amount / 100L
        val rail = Math.addExact(minutes, dollars / MONEY_PER_MINUTE)
        return Math.subtractExact(trips, ModeShiftEngine.lost(trips, share(rail, rival.cost)))
    }

    /** Whether a route over [lines] rides one of [highSpeedLines]. */
    fun ridesHighSpeed(lines: List<Long>, highSpeedLines: Set<Long>): Boolean = lines.any { it in highSpeedLines }

    /** How many pairs of stations, counted each way, have a direct coach between coach stops they serve. */
    fun pairCount(world: World, network: AirportEngine.RiderNetwork): Int = rivals(world, network).values.sumOf { it.size }

    /**
     * The trips a day from a station that ride a direct coach instead of the
     * company's trains: [byCoach] is what each of its destinations lost to them
     * (iOS `DemandDetail.byCoach`). 0 without coach stops, and while passengers
     * are not routed over the network.
     */
    fun tripsTaken(world: World, routing: PaxJourneyRoutingMode, byCoach: List<Long>): Long {
        if (world.stops.isEmpty() || routing != PaxJourneyRoutingMode.NETWORK) return 0L
        return byCoach.fold(0L, Math::addExact)
    }

    /** [stop]'s day [day], with the stations its riders are shared among each way. */
    fun countDay(world: World, network: AirportEngine.RiderNetwork, stop: Stop, day: Long): Counted {
        val station = network.servingStation(stop.point)
        val isClosed = WeatherEngine.typhoonBlows(world.disruptions, world.bounds, day, stop.point)
        val factor = if (isClosed) 0L else dayFactor(StationDemandEngine.weekday(day), HolidaysEngine.holiday(world.disruptions, day) != null)
        val passengers = Math.multiplyExact(stop.dailyPassengers, factor) / 1_000L
        // The coach passengers each way that would take the train.
        val wanting = Math.multiplyExact(passengers, RIDERS_PER_THOUSAND) / 2_000L
        val shares = if (station == null) AirportEngine.Shares.NONE else AirportEngine.shareRiders(network, station, wanting)
        val result = Day(
            stop = stop,
            station = station,
            isClosed = isClosed,
            coaches = Math.multiplyExact(stop.dailyCoaches, factor) / 1_000L,
            passengers = passengers,
            ridersFrom = shares.ridersFrom,
            ridersTo = shares.ridersTo,
        )
        return Counted(result, shares)
    }

    /** Adds the coach stops' riders of game day [day] to [flows], and answers each stop's day, in the stops' order. */
    fun addFlows(world: World, network: AirportEngine.RiderNetwork, day: Long, flows: CivicRiderFlows): List<Day> = world.stops.map { stop ->
        val counted = countDay(world, network, stop, day)
        val station = counted.day.station ?: return@map counted.day
        fun hours(riders: Long): List<Long> = CivicRidersEngine.apportion(riders, stop.hours)
        for (entry in counted.shares.from) flows.add(hours(entry.riders), origin = station, destination = entry.station)
        for (entry in counted.shares.to) flows.add(hours(entry.riders), origin = entry.station, destination = station)
        counted.day
    }

    /** Every coach stop's day [today], as the railway reaches the stations now, in the stops' order. */
    fun days(world: World, network: AirportEngine.RiderNetwork, today: Long): List<Day> = addFlows(world, network, today, CivicRiderFlows())

    /** The days of the coach stops [station] serves today; empty for none. */
    fun daysAt(world: World, network: AirportEngine.RiderNetwork, today: Long, station: Long): List<Day> {
        if (stopsAt(world, network, station).isEmpty()) return emptyList()
        return days(world, network, today).filter { it.station == station }
    }

    /** The coach stops [station] serves, with the counts of the day that last ended. */
    fun stopsAt(world: World, network: AirportEngine.RiderNetwork, station: Long): List<Stop> =
        world.stops.filter { network.servingStation(it.point) == station }

    /** Counts the coach stops' day [day] that ended, on the [network] as it ran at noon of that day. */
    fun closeDay(world: World, network: AirportEngine.RiderNetwork, day: Long): World {
        if (world.stops.isEmpty() || day < 0L) return world
        return world.copy(
            stops = world.stops.zip(days(world, network, day)) { stop, ended ->
                stop.copy(yesterdayPassengers = ended.passengers, yesterdayRiders = ended.riders)
            },
        )
    }

    /** Why the coach stops break a rule, or `null`. */
    fun problem(world: World): String? {
        if (world.stops.size > MAXIMUM_STOPS) return "A world has at most $MAXIMUM_STOPS coach stops."
        for ((index, stop) in world.stops.withIndex()) {
            if (stop.id != index + 1L || stop.name.isEmpty()) return "Coach stops are numbered from 1 and named."
            if (stop.point.x !in 0L..<world.bounds.width || stop.point.y !in 0L..<world.bounds.height) {
                return "A coach stop lies outside the world."
            }
            if (!stop.hasValidCounts || stop.yesterdayPassengers !in 0L..MAXIMUM_ACCRUED || stop.yesterdayRiders !in 0L..MAXIMUM_ACCRUED) {
                return "A coach stop's coaches, passengers, hours or counts are out of range."
            }
            val linksFit = stop.links.size <= MAXIMUM_LINKS && stop.links.all { it.isValid && it.to <= world.stops.size && it.to != stop.id } &&
                stop.links.zipWithNext().all { (a, b) -> a.to < b.to }
            if (!linksFit) return "A coach stop's links are too many, out of order or out of range."
        }
        return null
    }

    // endregion
}
