package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Decision 1862: the lines panel's air routes and a line's timetable card. */
class LinesPanelPresentersTest {
    private val taoyuan = AirportTelemetry(1, "桃園機場", "Taoyuan Airport", 0, 24, 600, 100_000, 3_660, 590, 99_000)
    private val songshan = AirportTelemetry(2, "松山機場", "", 6, 23, 180, 20_000, 2_605, 170, 19_000)

    private fun route(
        id: Long = 7,
        far: Long? = null,
        size: String = "narrowBody",
        metres: Long = 2_180_499,
        day: AirRouteDayTelemetry? = null,
    ) = AirRouteTelemetry(
        id = id, airport = 1, airportName = "桃園機場", destination = "東京", farAirport = far, metres = metres, realDepartures = 20,
        frequency = "real", aircraftSize = size, seats = 186, aircraft = 5, departures = 18, flightMinutes = 170,
        turnaroundMinutes = 60, groundMinutes = 20, dailySeats = 6_696, fare = 900_000, flightCost = 1, boughtDay = 3, lastDay = day,
    )

    private fun air(airports: List<AirportTelemetry>, routes: List<AirRouteTelemetry>) =
        AirFreightTelemetry(airports, routes, freightEnabled = false, tonsPerCar = 40, freightLines = emptyList())

    private fun present(air: AirFreightTelemetry?, language: AdvisorLanguage = AdvisorLanguage.TRADITIONAL_CHINESE) =
        AirRoutesPresenter.present(air, language)

    @Test
    fun airSection_isThereWhenTheWorldHasAnAirportOrARoute() {
        assertNull(present(null))
        assertNull(present(air(emptyList(), emptyList())))
        assertEquals(AirRoutesState(emptyList(), listOf(AirportRowState(1, "桃園機場", 0, 24, 600))), present(air(listOf(taoyuan), emptyList())))
        // Even when its airport is not in the list, a route is named by what it carries.
        val alone = present(air(emptyList(), listOf(route())))!!
        assertEquals("桃園機場", alone.routes.single().origin)
        assertEquals("東京", alone.routes.single().destination)
    }

    @Test
    fun airRoute_isShownAsGameCoreGivesIt() {
        val row = present(air(listOf(taoyuan), listOf(route())))!!.routes.single()
        assertEquals(
            AirRouteRowState(
                7, "桃園機場", "東京", 18, 20, 5, ApronAircraftSize.NARROW_BODY, 2_180, 170, 900_000, 6_696, AirRouteYesterday.NotCountedYet,
            ),
            row,
        )
        fun first(route: AirRouteTelemetry) = present(air(listOf(taoyuan), listOf(route)))!!.routes.single()
        assertEquals(1L, first(route(metres = 10)).kilometres)
        assertEquals(2_181L, first(route(metres = 2_180_500)).kilometres)
        assertNull(first(route(size = "airship")).aircraftSize)
        val flown = AirRouteDayTelemetry(4, 5_000, 4_500_000, 3_000_000, 200_000, closed = false)
        assertEquals(AirRouteYesterday.Flown(5_000, 4_500_000, 3_200_000), first(route(day = flown)).yesterday)
        assertEquals(AirRouteYesterday.Grounded(3_200_000), first(route(day = flown.copy(closed = true))).yesterday)
        for (size in ApronAircraftSize.entries) assertEquals(size, first(route(size = size.raw)).aircraftSize)
    }

    @Test
    fun airports_areNamedInThePlayersLanguage_whereAnEnglishNameExists() {
        val both = air(listOf(taoyuan, songshan), listOf(route(far = 2)))
        val english = present(both, AdvisorLanguage.ENGLISH)!!
        assertEquals("Taoyuan Airport", english.routes.single().origin)
        assertEquals("松山機場", english.routes.single().destination)
        assertEquals(listOf("Taoyuan Airport", "松山機場"), english.airports.map { it.name })
        assertEquals("桃園機場", present(both, AdvisorLanguage.JAPANESE)!!.routes.single().origin)
        // The worlds' own order is kept.
        assertEquals(listOf(9L, 7L), present(air(listOf(taoyuan), listOf(route(id = 9), route())))!!.routes.map { it.id })
    }

    private fun line(runs: Int = 0, headway: Long = 6, level: ServiceLevelKind = ServiceLevelKind.PEAK) = LineSummary(
        index = 2, id = 12, name = "文湖線", code = "BR", colorRgb = -1, isRing = false, isFreight = false, isHighSpeed = false,
        hasRuns = runs > 0, isOpenNow = true, stopCount = 24, assignedTrains = 10, activeTrains = 9, lateTrains = 0,
        maxLatenessSeconds = 0, headwayMinutes = headway, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0,
        todayRevenueCents = 0, todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = runs, serviceLevel = level,
    )

    private fun capacity(index: Int = 2, id: Long = 12, roundTrip: Long? = 5_401) = LineCapacityTelemetry(
        lineId = id, lineIndex = index, name = "文湖線", code = "BR", isLoop = false, isFreight = false, hasFixedTimetable = false,
        trafficControl = true, assignedTrains = 10, maximumTrains = 20, roundTripSeconds = roundTrip, dwellSeconds = 30,
        terminalDwellSeconds = 60, currentHeadwayMinutes = 6, singleTrackLegCount = 0, isSingleTrackBottleneck = false, legs = emptyList(),
    )

    @Test
    fun timetable_ofALineByInterval_andOfARealOne() {
        assertEquals(
            LineTimetableState(false, ServiceLevelKind.PEAK, 6, null, 91),
            LineTimetablePresenter.present(line(), capacity()),
        )
        assertEquals(
            LineTimetableState(true, ServiceLevelKind.LOW, 15, 260, 90),
            LineTimetablePresenter.present(line(runs = 260, headway = 15, level = ServiceLevelKind.LOW), capacity(roundTrip = 5_400)),
        )
    }

    @Test
    fun timetable_leavesOutWhatIsNotKnown() {
        // No interval out of hours, whatever number the summary still carries.
        assertNull(LineTimetablePresenter.present(line(level = ServiceLevelKind.CLOSED), null).headwayMinutes)
        assertNull(LineTimetablePresenter.present(line(headway = -1), null).headwayMinutes)
        // The snapshot of the line opened before, or none, or one with no round trip.
        for (live in listOf(null, capacity(index = 1), capacity(id = 11), capacity(roundTrip = null), capacity(roundTrip = 0))) {
            assertNull(LineTimetablePresenter.present(line(), live).roundTripMinutes)
        }
    }
}
