package io.github.a91453.railwaygame

/*
 * Decision 2187 (iOS decisions 695, 700, 758 and 1277): airports as hubs, a
 * 1:1 port of GameCore's `Passenger/Airport.swift`. An airport's flights come
 * and go by themselves; the station that serves its terminal takes the air
 * passengers the railway can carry, on the hours of the flights, and the better
 * it carries them the more flights the airport draws.
 *
 * Everything is nested in [AirportEngine], so the package gains one name.
 * [AirportEngine.RiderNetwork] and [AirportEngine.shareRiders] are what the
 * coach stops ([CoachEngine]) share out their riders with too: Swift writes the
 * same lines twice. The riders' hours go into decision 2166's
 * [CivicRiderFlows], the `hours` of iOS's `TouristFlows`.
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place
 * comes back as a new value. GameCore stays the one authority for a world, and
 * nothing in the app reads this yet. IDs are their raw values. Where Swift
 * traps this throws. Names are equal as Swift's strings are ([compareAsSwift]).
 * Change iOS first: the tests read the Swift source.
 */

/** The rules of the airports. */
internal object AirportEngine {
    /** The most airports a world holds. */
    const val MAXIMUM_AIRPORTS: Int = 16

    /** The most destinations an airport lists. */
    const val MAXIMUM_DESTINATIONS: Int = 24

    /** The longest runway an airport may list: 6 km. */
    const val MAXIMUM_RUNWAY_METRES: Long = 6_000L

    /** The rail riders for every thousand air passengers, each way, before the stations within reach cap them. */
    const val RIDERS_PER_THOUSAND: Long = 150L

    /** One rider a day, each way, for every this many residents of the stations the airport's station can ride to. */
    const val RESIDENTS_PER_RIDER: Long = 60L

    /** The stations riders are shared among: the busiest this many by residents. */
    const val BUSIEST_STATIONS: Int = 12

    /** The flights and air passengers a fully served airport gains, in thousandths. */
    const val RAIL_BONUS: Long = 200L

    /** What an outside connection counts as, in residents (iOS `Tourism.outsideWeight`). */
    const val OUTSIDE_WEIGHT: Long = 200_000L

    /** Each hour's share of a day's flights at an airport open round the clock, hour 0 first. */
    val FLIGHT_SHAPE: List<Long> = listOf(2, 1, 0, 0, 0, 1, 4, 7, 8, 7, 6, 5, 5, 6, 7, 7, 7, 6, 6, 5, 5, 4, 4, 3)

    // region Numbers

    /** A day's flights and passengers, in thousandths of the average day; [weekday] 0 is Sunday. */
    fun dayFactor(weekday: Int, holiday: Boolean): Long = when {
        holiday -> 1_150L
        weekday == 0 || weekday == 5 -> 1_100L
        weekday == 6 -> 1_000L
        else -> 950L
    }

    /** The flights of a day at an airport open from [first] to [last] (hours, [last] not included), shared among its hours. */
    fun flightsByHour(flights: Long, first: Long, last: Long): List<Long> {
        require(first <= last) { "An airport opens before it closes." }
        return apportion(flights, FLIGHT_SHAPE.mapIndexed { hour, share -> if (hour in first..<last) maxOf(1L, share) else 0L })
    }

    /** The weights of the riders from the airport by hour: an hour after the flights land, or in the hour of a [domestic] one. */
    fun landedShape(first: Long, last: Long, domestic: Boolean = false): List<Long> {
        val flights = flightsByHour(1_000L, first, last)
        return if (domestic) flights else List(24) { flights[(it + 23) % 24] }
    }

    /** The weights of the riders to the airport by hour: two hours before the flights leave, or one before a [domestic] one. */
    fun leavingShape(first: Long, last: Long, domestic: Boolean = false): List<Long> {
        val flights = flightsByHour(1_000L, first, last)
        return List(24) { flights[(it + if (domestic) 1 else 2) % 24] }
    }

    private fun apportion(total: Long, weights: List<Long>): List<Long> = CivicRidersEngine.apportion(total, weights)

    private fun <T> List<T>.total(value: (T) -> Long): Long = fold(0L) { sum, item -> Math.addExact(sum, value(item)) }

    /** iOS `GameWorld.maximumAccrued`: the most a count may be. */
    private const val MAXIMUM_ACCRUED: Long = OperationsEngine.MAXIMUM_ACCRUED

    internal fun sameText(a: String, b: String): Boolean = compareAsSwift(a, b) == 0

    // endregion

    // region Values

    /** A place an airport's flights go to (iOS `AirDestination`). */
    data class Destination(
        /** Its name; empty for the rest of the airport's destinations of its kind taken together. */
        val name: String,
        val englishName: String,
        /** Whether the flights stay in the country. */
        val isDomestic: Boolean,
        /** The passengers and the flights between the airport and it in a year, both ways together. */
        val yearlyPassengers: Long,
        val yearlyFlights: Long,
    ) : MultiRegionEncodable {
        /** Whether it stands for the rest of its kind. */
        val isRest: Boolean get() = name.isEmpty()

        val isValid: Boolean
            get() = yearlyPassengers in 1L..MAXIMUM_ACCRUED && yearlyFlights in 0L..MAXIMUM_ACCRUED && name.isEmpty() == englishName.isEmpty()

        internal fun isSameAs(other: Destination): Boolean = sameText(name, other.name) && sameText(englishName, other.englishName) &&
            copy(name = "", englishName = "") == other.copy(name = "", englishName = "")

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "name" to name.takeIf { it.isNotEmpty() }?.let(MultiRegionJson::text),
            "englishName" to englishName.takeIf { it.isNotEmpty() }?.let(MultiRegionJson::text),
            "domestic" to JsonValue.Bool(true).takeIf { isDomestic },
            "passengers" to MultiRegionJson.number(yearlyPassengers),
            "flights" to yearlyFlights.takeIf { it != 0L }?.let(MultiRegionJson::number),
        )

        companion object {
            fun fromJson(json: JsonValue): Destination {
                val members = MultiRegionJsonObject(json)
                return Destination(
                    name = members.optional("name")?.let(MultiRegionJson::asText).orEmpty(),
                    englishName = members.optional("englishName")?.let(MultiRegionJson::asText).orEmpty(),
                    isDomestic = members.optional("domestic") != null && members.bool("domestic"),
                    yearlyPassengers = members.long("passengers"),
                    yearlyFlights = members.optional("flights")?.let(MultiRegionJson::asLong) ?: 0L,
                )
            }
        }
    }

    /** An airport on the map (iOS `Airport`). */
    data class Airport(
        /** Its number, from 1 in the order the map lists them. */
        val id: Long,
        val name: String,
        val englishName: String,
        /** Its passenger terminal. */
        val point: CatalogPlanPoint,
        /** The air passengers and the flights of an average day, both ways together. */
        val dailyPassengers: Long,
        val dailyFlights: Long,
        /** The hours flights land and leave in, [lastHour] not included. */
        val firstHour: Long = 0L,
        val lastHour: Long = 24L,
        /** Where its flights go, in the map's order; empty when the map does not say. */
        val destinations: List<Destination> = emptyList(),
        /** Its longest runway, metres; `null` when the map does not say, and then every aircraft uses it. */
        val longestRunwayMetres: Long? = null,
        /** The flights, the air passengers and the riders (both ways together) of the day that last ended. */
        val yesterdayFlights: Long = 0L,
        val yesterdayPassengers: Long = 0L,
        val yesterdayRiders: Long = 0L,
    ) : MultiRegionEncodable {
        /** The domestic passengers among a thousand of the airport's; 0 with no destinations. */
        val domesticShare: Long
            get() {
                val all = destinations.total { it.yearlyPassengers }
                if (all <= 0L) return 0L
                return Math.multiplyExact(destinations.total { if (it.isDomestic) it.yearlyPassengers else 0L }, 1_000L) / all
            }

        /** Whether aircraft that need [minimumRunwayMetres] (iOS `AircraftSize.minimumRunwayMetres`) can land and take off here. */
        fun takes(minimumRunwayMetres: Long): Boolean = longestRunwayMetres == null || longestRunwayMetres >= minimumRunwayMetres

        internal fun isSameAs(other: Airport): Boolean = sameText(name, other.name) && sameText(englishName, other.englishName) &&
            destinations.size == other.destinations.size && destinations.zip(other.destinations).all { (a, b) -> a.isSameAs(b) } &&
            copy(name = "", englishName = "", destinations = emptyList()) ==
            other.copy(name = "", englishName = "", destinations = emptyList())

        override fun toJson(): JsonValue {
            fun unless(value: Long, usual: Long): JsonValue? = if (value == usual) null else MultiRegionJson.number(value)
            return MultiRegionJson.obj(
                "id" to MultiRegionJson.number(id),
                "name" to MultiRegionJson.text(name),
                "englishName" to MultiRegionJson.text(englishName),
                "x" to MultiRegionJson.number(point.x),
                "y" to MultiRegionJson.number(point.y),
                "dailyPassengers" to MultiRegionJson.number(dailyPassengers),
                "dailyFlights" to MultiRegionJson.number(dailyFlights),
                "firstHour" to unless(firstHour, 0L),
                "lastHour" to unless(lastHour, 24L),
                "yesterdayFlights" to unless(yesterdayFlights, 0L),
                "yesterdayPassengers" to unless(yesterdayPassengers, 0L),
                "yesterdayRiders" to unless(yesterdayRiders, 0L),
                "destinations" to if (destinations.isEmpty()) null else MultiRegionJson.array(destinations),
                "runway" to longestRunwayMetres?.let(MultiRegionJson::number),
            )
        }

        companion object {
            /** Reads an airport; its bounds are [problem]'s to check. */
            fun fromJson(json: JsonValue): Airport {
                val members = MultiRegionJsonObject(json)
                fun optional(key: String): Long? = members.optional(key)?.let(MultiRegionJson::asLong)
                return Airport(
                    id = members.long("id"),
                    name = members.text("name"),
                    englishName = members.text("englishName"),
                    point = CatalogPlanPoint(members.long("x"), members.long("y")),
                    dailyPassengers = members.long("dailyPassengers"),
                    dailyFlights = members.long("dailyFlights"),
                    firstHour = optional("firstHour") ?: 0L,
                    lastHour = optional("lastHour") ?: 24L,
                    destinations = members.optional("destinations")?.let { MultiRegionJson.list(it, Destination::fromJson) }.orEmpty(),
                    longestRunwayMetres = optional("runway"),
                    yesterdayFlights = optional("yesterdayFlights") ?: 0L,
                    yesterdayPassengers = optional("yesterdayPassengers") ?: 0L,
                    yesterdayRiders = optional("yesterdayRiders") ?: 0L,
                )
            }
        }
    }

    /** The flights that leave for a destination in a day, and the passengers between them both ways (iOS `AirportDeparture`). */
    data class Departure(val destination: Destination, val flights: Long, val passengers: Long)

    /** An airport's day (iOS `AirportDay`). */
    data class Day(
        val airport: Airport,
        /** The station whose trains its passengers ride, or `null` when none serves the terminal. */
        val station: Long?,
        /** Whether a typhoon shuts it: no flight, no passenger. */
        val isClosed: Boolean,
        /** The day's flights and air passengers, both ways together. */
        val flights: Long,
        val passengers: Long,
        /** The air passengers who ride the company's trains from the airport and to it. */
        val ridersFrom: Long,
        val ridersTo: Long,
        /** The most the railway could carry each way. */
        val ridersAtMost: Long,
        /** The day's landings and take-offs in each hour, hour 0 first. */
        val landings: List<Long>,
        val takeOffs: List<Long>,
        /** The domestic passengers among [passengers]. */
        val domesticPassengers: Long,
        /** The day by destination, in the airport's order; empty when it is shut or lists none. */
        val departures: List<Departure>,
    ) {
        val riders: Long get() = Math.addExact(ridersFrom, ridersTo)
        val internationalPassengers: Long get() = Math.subtractExact(passengers, domesticPassengers)
    }

    // endregion

    // region Sharing riders among the stations

    /** A station riders may come from or go to (an entry of iOS `touristCandidates()`). */
    data class Candidate(val station: Long, val isOutside: Boolean, val residents: Long)

    /** What the airports and the coach stops ask of the railway. */
    data class RiderNetwork(
        /** iOS `touristCandidates()`, in the world's station order. */
        val candidates: List<Candidate>,
        /** The station that serves a place on foot (iOS `servingStation(at:)`), or `null`. */
        val servingStation: (CatalogPlanPoint) -> Long?,
        /** A station's daily trips (iOS `stationDemand(of:)?.dailyTrips`), or `null` without demand. */
        val dailyTrips: (station: Long) -> Long?,
        /** Whether anyone at one station can ride to another (iOS `reaches(from:to:graph:)`). */
        val reaches: (from: Long, to: Long) -> Boolean,
    )

    /** The riders between a place's station and another. */
    data class Share(val station: Long, val riders: Long)

    /** The riders each way, each by ascending station. */
    data class Shares(val from: List<Share>, val to: List<Share>) {
        val ridersFrom: Long get() = from.total { it.riders }
        val ridersTo: Long get() = to.total { it.riders }

        companion object {
            val NONE = Shares(emptyList(), emptyList())
        }
    }

    /**
     * Up to [wanting] riders each way between [station] and the
     * [BUSIEST_STATIONS] busiest stations that can ride there or be ridden to:
     * one for every [RESIDENTS_PER_RIDER] residents. In a city where nobody
     * lives yet, a station's daily trips stand for its residents.
     */
    fun shareRiders(network: RiderNetwork, station: Long, wanting: Long): Shares {
        if (wanting <= 0L) return Shares.NONE
        val isCityless = network.candidates.all { it.residents == 0L }
        val weighed = network.candidates.mapNotNull { candidate ->
            if (candidate.station == station) return@mapNotNull null
            val own = if (isCityless) network.dailyTrips(candidate.station) ?: 0L else candidate.residents
            val weight = Math.addExact(own, if (candidate.isOutside) OUTSIDE_WEIGHT else 0L)
            if (weight > 0L) candidate.station to weight else null
        }.sortedWith(compareByDescending<Pair<Long, Long>> { it.second }.thenBy { it.first })

        fun shared(rides: (Long) -> Boolean): List<Share> {
            val picked = weighed.asSequence().filter { rides(it.first) }.take(BUSIEST_STATIONS).sortedBy { it.first }.toList()
            val riders = minOf(wanting, picked.total { it.second } / RESIDENTS_PER_RIDER)
            return picked.zip(apportion(riders, picked.map { it.second })) { (id, _), count -> Share(id, count) }.filter { it.riders > 0L }
        }
        val to = shared { network.reaches(it, station) }
        val from = shared { network.reaches(station, it) }
        return Shares(from = from, to = to)
    }

    // endregion

    // region The world's airports

    /** The part of a `GameWorld` the airports read and change. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val airports: List<Airport> = emptyList(),
        /** The holidays and the typhoons; `null` without them. */
        val disruptions: HolidayDisruptions? = null,
    )

    /** The world after a command, and whether its passenger plan has to be worked out again. */
    data class Change(val world: World, val invalidatesPassengerPlan: Boolean)

    /** An airport's day with the stations its riders are shared among. */
    data class Counted(val day: Day, val shares: Shares)

    /** The world after its airports' day was counted, and each one's day, which the air routes are settled on. */
    data class Closed(val world: World, val days: List<Day>)

    /**
     * Sets the airports of the map, numbered from 1 in the order given. Free.
     * Those outside the map, without passengers or flights, with hours that
     * make no day, and past [MAXIMUM_AIRPORTS] are left out, as are bad or too
     * many destinations. An airport the map already had, by its name and
     * terminal, keeps the counts of the day that last ended.
     */
    fun setAirports(world: World, list: List<Airport>): Change {
        val kept = ArrayList<Airport>()
        for (airport in list) {
            if (kept.size >= MAXIMUM_AIRPORTS) break
            val fits = airport.point.x in 0L..<world.bounds.width && airport.point.y in 0L..<world.bounds.height &&
                airport.dailyPassengers in 1L..MAXIMUM_ACCRUED && airport.dailyFlights in 1L..MAXIMUM_ACCRUED &&
                airport.name.isNotEmpty() && airport.firstHour >= 0L && airport.firstHour < airport.lastHour && airport.lastHour <= 24L
            if (!fits) continue
            val old = world.airports.firstOrNull { sameText(it.name, airport.name) && it.point == airport.point }
            kept += airport.copy(
                id = kept.size + 1L,
                destinations = airport.destinations.filter { it.isValid }.take(MAXIMUM_DESTINATIONS),
                longestRunwayMetres = airport.longestRunwayMetres?.takeIf { it in 1L..MAXIMUM_RUNWAY_METRES },
                yesterdayFlights = old?.yesterdayFlights ?: 0L,
                yesterdayPassengers = old?.yesterdayPassengers ?: 0L,
                yesterdayRiders = old?.yesterdayRiders ?: 0L,
            )
        }
        if (kept.size == world.airports.size && kept.zip(world.airports).all { (a, b) -> a.isSameAs(b) }) return Change(world, false)
        return Change(world.copy(airports = kept), true)
    }

    /** The airports' stations and what each weighs as a place tourists set out from: its airports' passengers of an average day. */
    fun touristWeights(world: World, network: RiderNetwork): Map<Long, Long> {
        val weights = LinkedHashMap<Long, Long>()
        for (airport in world.airports) {
            val station = network.servingStation(airport.point) ?: continue
            weights[station] = Math.addExact(weights[station] ?: 0L, airport.dailyPassengers)
        }
        return weights
    }

    /** The airports' stations today, in the airports' order; `null` for an airport no station serves. */
    fun stations(world: World, network: RiderNetwork): List<Long?> = world.airports.map { network.servingStation(it.point) }

    /** [airport]'s day [day], with the stations its riders are shared among each way. */
    fun countDay(world: World, network: RiderNetwork, airport: Airport, day: Long): Counted {
        val station = network.servingStation(airport.point)
        val isClosed = WeatherEngine.typhoonBlows(world.disruptions, world.bounds, day, airport.point)
        val factor = if (isClosed) 0L else dayFactor(StationDemandEngine.weekday(day), HolidaysEngine.holiday(world.disruptions, day) != null)
        fun today(average: Long): Long = Math.multiplyExact(average, factor) / 1_000L
        // The air passengers each way that would take the train.
        val wanting = Math.multiplyExact(today(airport.dailyPassengers), RIDERS_PER_THOUSAND) / 2_000L
        val shares = if (station == null) Shares.NONE else shareRiders(network, station, wanting)
        val riders = Math.addExact(shares.ridersFrom, shares.ridersTo)
        // The railway's share of what it could carry draws more flights.
        val bonus = if (wanting > 0L) Math.multiplyExact(RAIL_BONUS, riders) / Math.multiplyExact(2L, wanting) else 0L
        val flights = Math.multiplyExact(today(airport.dailyFlights), 1_000L + bonus) / 1_000L
        val passengers = Math.multiplyExact(today(airport.dailyPassengers), 1_000L + bonus) / 1_000L
        val leaving = apportion(flights / 2L, airport.destinations.map { it.yearlyFlights })
        val carried = apportion(passengers, airport.destinations.map { it.yearlyPassengers })
        val result = Day(
            airport = airport,
            station = station,
            isClosed = isClosed,
            flights = flights,
            passengers = passengers,
            ridersFrom = shares.ridersFrom,
            ridersTo = shares.ridersTo,
            ridersAtMost = wanting,
            landings = flightsByHour(Math.addExact(flights, 1L) / 2L, airport.firstHour, airport.lastHour),
            takeOffs = flightsByHour(flights / 2L, airport.firstHour, airport.lastHour),
            domesticPassengers = Math.multiplyExact(passengers, airport.domesticShare) / 1_000L,
            departures = if (isClosed) emptyList() else airport.destinations.mapIndexed { at, place -> Departure(place, leaving[at], carried[at]) },
        )
        return Counted(result, shares)
    }

    /** Adds the airports' riders of game day [day] to [flows], and answers each airport's day, in the airports' order. */
    fun addFlows(world: World, network: RiderNetwork, day: Long, flows: CivicRiderFlows): List<Day> = world.airports.map { airport ->
        val counted = countDay(world, network, airport, day)
        val station = counted.day.station ?: return@map counted.day
        // The domestic riders keep their own hours.
        val share = airport.domesticShare
        fun hours(riders: Long, shape: (first: Long, last: Long, domestic: Boolean) -> List<Long>): List<Long> {
            val domestic = Math.multiplyExact(riders, share) / 1_000L
            val far = apportion(Math.subtractExact(riders, domestic), shape(airport.firstHour, airport.lastHour, false))
            if (domestic <= 0L) return far
            return far.zip(apportion(domestic, shape(airport.firstHour, airport.lastHour, true)), Math::addExact)
        }
        for (entry in counted.shares.from) flows.add(hours(entry.riders, ::landedShape), origin = station, destination = entry.station)
        for (entry in counted.shares.to) flows.add(hours(entry.riders, ::leavingShape), origin = entry.station, destination = station)
        counted.day
    }

    /** Every airport's day [today], as the railway reaches the stations now, in the airports' order. */
    fun days(world: World, network: RiderNetwork, today: Long): List<Day> = addFlows(world, network, today, CivicRiderFlows())

    /** The days of the airports [station] serves today; empty for none. */
    fun daysAt(world: World, network: RiderNetwork, today: Long, station: Long): List<Day> {
        if (world.airports.none { network.servingStation(it.point) == station }) return emptyList()
        return days(world, network, today).filter { it.station == station }
    }

    /**
     * Counts the airports' day [day] that ended, on the [network] as it ran at
     * noon of that day, or answers `null` when there is nothing to count or to
     * settle ([hasAirRoutes]: iOS settles the company's air routes on the days
     * this answers).
     */
    fun closeDay(world: World, network: RiderNetwork, day: Long, hasAirRoutes: Boolean): Closed? {
        if ((world.airports.isEmpty() && !hasAirRoutes) || day < 0L) return null
        val days = days(world, network, day)
        val counted = world.airports.zip(days) { airport, ended ->
            airport.copy(yesterdayFlights = ended.flights, yesterdayPassengers = ended.passengers, yesterdayRiders = ended.riders)
        }
        return Closed(world.copy(airports = counted), days)
    }

    /** Why the airports break a rule, or `null`. */
    fun problem(world: World): String? {
        if (world.airports.size > MAXIMUM_AIRPORTS) return "A world has at most $MAXIMUM_AIRPORTS airports."
        for ((index, airport) in world.airports.withIndex()) {
            if (airport.id != index + 1L || airport.name.isEmpty()) return "Airports are numbered from 1 and named."
            if (airport.point.x !in 0L..<world.bounds.width || airport.point.y !in 0L..<world.bounds.height) {
                return "An airport lies outside the world."
            }
            val counts = listOf(airport.yesterdayFlights, airport.yesterdayPassengers, airport.yesterdayRiders)
            val inRange = airport.dailyPassengers in 1L..MAXIMUM_ACCRUED && airport.dailyFlights in 1L..MAXIMUM_ACCRUED &&
                airport.firstHour >= 0L && airport.firstHour < airport.lastHour && airport.lastHour <= 24L &&
                counts.all { it in 0L..MAXIMUM_ACCRUED }
            if (!inRange) return "An airport's passengers, flights, hours or counts are out of range."
            if (airport.destinations.size > MAXIMUM_DESTINATIONS || !airport.destinations.all { it.isValid }) {
                return "An airport's destinations are too many or out of range."
            }
            if (airport.longestRunwayMetres != null && airport.longestRunwayMetres !in 1L..MAXIMUM_RUNWAY_METRES) {
                return "An airport's runway is 1 to $MAXIMUM_RUNWAY_METRES m long."
            }
        }
        return null
    }

    // endregion
}
