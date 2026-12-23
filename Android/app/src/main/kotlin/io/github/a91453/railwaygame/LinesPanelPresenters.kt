package io.github.a91453.railwaygame

// Decision 1862: what the lines panel shows of the company's air routes and of
// one line's timetable, from the snapshots the panel already reads. Pure
// Kotlin, JVM-testable: the views only lay these states out. Read-only: buying
// or changing a route, and editing a timetable, need commands GameCore does
// not offer to Android yet.

/** An air route the company flies (iOS `AirRouteCard`'s rows, as numbers). */
data class AirRouteRowState(
    val id: Long,
    val origin: String,
    val destination: String,
    val departures: Long,
    val realDepartures: Long,
    val aircraft: Long,
    /** `null` for a size this build does not know. */
    val aircraftSize: ApronAircraftSize?,
    val kilometres: Long,
    val flightMinutes: Long,
    val fareCents: Long,
    val dailySeats: Long,
    val yesterday: AirRouteYesterday,
)

sealed interface AirRouteYesterday {
    /** Bought today: its first day is counted at midnight. */
    data object NotCountedYet : AirRouteYesterday

    data class Flown(val passengers: Long, val fareCents: Long, val costCents: Long) : AirRouteYesterday

    /** A typhoon closed the airport; the aircraft cost money all the same. */
    data class Grounded(val costCents: Long) : AirRouteYesterday
}

data class AirportRowState(
    val id: Long,
    val name: String,
    val firstHour: Int,
    val lastHour: Int,
    val dailyFlights: Long,
)

data class AirRoutesState(val routes: List<AirRouteRowState>, val airports: List<AirportRowState>)

object AirRoutesPresenter {
    /** `null` where the lines panel has no air section: a world with no airport and no air route (iOS `showsAirRoutes`). */
    fun present(air: AirFreightTelemetry?, language: AdvisorLanguage): AirRoutesState? {
        if (air == null || (air.airports.isEmpty() && air.airRoutes.isEmpty())) return null
        val airports = air.airports.associateBy { it.id }
        fun name(airport: AirportTelemetry): String =
            if (language == AdvisorLanguage.ENGLISH) airport.englishName.ifBlank { airport.name } else airport.name
        return AirRoutesState(
            routes = air.airRoutes.map { route ->
                AirRouteRowState(
                    id = route.id,
                    origin = airports[route.airport]?.let(::name) ?: route.airportName.orEmpty(),
                    destination = route.farAirport?.let { airports[it] }?.let(::name) ?: route.destination,
                    departures = route.departures,
                    realDepartures = route.realDepartures,
                    aircraft = route.aircraft,
                    aircraftSize = ApronAircraftSize.entries.firstOrNull { it.raw == route.aircraftSize },
                    kilometres = maxOf(1L, (route.metres + 500L) / 1_000L),
                    flightMinutes = route.flightMinutes,
                    fareCents = route.fare,
                    dailySeats = route.dailySeats,
                    yesterday = yesterday(route.lastDay),
                )
            },
            airports = air.airports.map { AirportRowState(it.id, name(it), it.firstHour, it.lastHour, it.dailyFlights) },
        )
    }

    private fun yesterday(day: AirRouteDayTelemetry?): AirRouteYesterday {
        if (day == null) return AirRouteYesterday.NotCountedYet
        val cost = day.running + day.landingFees
        return if (day.closed) AirRouteYesterday.Grounded(cost) else AirRouteYesterday.Flown(day.passengers, day.fares, cost)
    }
}

/** One line's timetable at a glance, on its own page. */
data class LineTimetableState(
    /** Runs at the real line's times; otherwise trains leave by the interval the player sets. */
    val isRealTimetable: Boolean,
    val serviceLevel: ServiceLevelKind,
    /** The interval of the present hours; `null` with no service now. */
    val headwayMinutes: Long?,
    /** Runs a day, both ways; `null` for a line that leaves by interval. */
    val runsPerDay: Int?,
    /** There and back with its stops, rounded up; `null` when not known. */
    val roundTripMinutes: Long?,
)

object LineTimetablePresenter {
    /** [live] counts only when it is about [line]: it trails the selection by a moment. */
    fun present(line: LineSummary, live: LineCapacityTelemetry?): LineTimetableState {
        val own = live?.takeIf { it.lineIndex == line.index && it.lineId == line.id }
        return LineTimetableState(
            isRealTimetable = line.hasRuns,
            serviceLevel = line.serviceLevel,
            headwayMinutes = line.headwayMinutes.takeIf { it > 0L && line.serviceLevel != ServiceLevelKind.CLOSED },
            runsPerDay = line.runCount.takeIf { line.hasRuns && it > 0 },
            roundTripMinutes = own?.roundTripSeconds?.takeIf { it > 0L }?.let { (it + 59L) / 60L },
        )
    }
}
