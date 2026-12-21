package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1741: decision 1736's four snapshots read into Kotlin, and the
 * advisor cards on the live world against their estimates. The fixtures are
 * written as `TelemetryJSON` writes them: keys in byte order, no spaces,
 * whole numbers, `null` for what GameCore does not have.
 */
class AdvisorTelemetryBridgeTest {
    private val lineCapacityJson =
        """{"assignedTrains":4,"code":"BL","currentHeadwayMinutes":6,"dwellSeconds":30,"hasFixedTimetable":false,""" +
            """"isFreight":false,"isLoop":false,"isSingleTrackBottleneck":true,"legs":[""" +
            """{"fromStation":1,"fromStationName":"Alpha","isSingleTrack":false,"lengthMetres":1200,"toStation":2,""" +
            """"toStationName":"Beta","tracks":2,"travelSeconds":90},""" +
            """{"fromStation":2,"fromStationName":"Beta","isSingleTrack":true,"lengthMetres":2400,"toStation":3,""" +
            """"toStationName":"Gamma","tracks":1,"travelSeconds":150}],""" +
            """"lineId":7,"lineIndex":0,"maximumTrains":6,"name":"Harbour","roundTripSeconds":1440,"schema":1,""" +
            """"singleTrackLegCount":1,"terminalDwellSeconds":60,"trafficControl":true}"""

    private val stationDwellJson =
        """{"isDepot":false,"isSignal":false,"name":"Central","nextTrain":{"atPlatform":false,"boardedPassengers":600,""" +
            """"capacity":1200,"cargoCapacityTons":0,"cargoTons":0,"cars":8,"etaSeconds":45,"freightCarCount":0,""" +
            """"isFreight":false,"latenessSeconds":30,"lineId":7,"lineIndex":0,"ratedCapacity":960,"trainId":12},""" +
            """"platformCount":2,"schema":1,"servedLineCount":2,"stationId":1,"stationIndex":0,"upcomingTrainCount":3,""" +
            """"waitingPassengers":128}"""

    private val busRoutesJson =
        """{"routes":[{"busCount":6,"dailyCapacity":4800,"dailyCost":120000,"dailyDepartures":60,"dailyFare":90000,""" +
            """"dailySubsidy":10000,"farePerRider":1500,"feederTrips":210,"feedsStationId":1,"feedsStationName":"Central",""" +
            """"headwayMinutes":10,"id":3,"lastDay":4,"lengthMetres":9500,"localTrips":90,"ridersToday":300,""" +
            """"roundTripMinutes":60,"satisfactionScore":72,"stationId":1,"stationName":"Central","stopCount":12,""" +
            """"vehicleCapacity":80,"vehicleKind":"standard"},""" +
            """{"busCount":2,"dailyCapacity":1600,"dailyCost":40000,"dailyDepartures":20,"dailyFare":null,""" +
            """"dailySubsidy":null,"farePerRider":1500,"feederTrips":0,"feedsStationId":null,"feedsStationName":null,""" +
            """"headwayMinutes":null,"id":1,"lastDay":null,"lengthMetres":4000,"localTrips":10,"ridersToday":10,""" +
            """"roundTripMinutes":30,"satisfactionScore":50,"stationId":null,"stationName":null,"stopCount":5,""" +
            """"vehicleCapacity":80,"vehicleKind":"standard"}],"schema":1}"""

    private val airFreightJson =
        """{"airRoutes":[{"aircraft":2,"aircraftSize":"regional","airport":1,"airportName":"Songshan","boughtDay":2,""" +
            """"dailySeats":560,"departures":4,"destination":"Hualien","fare":180000,"farAirport":null,"flightCost":90000,""" +
            """"flightMinutes":45,"frequency":"real","groundMinutes":30,"id":5,"lastDay":{"closed":false,"day":3,""" +
            """"fares":7200000,"landingFees":40000,"passengers":400,"running":360000},"metres":160000,""" +
            """"realDepartures":4,"seats":70,"turnaroundMinutes":40}],""" +
            """"airports":[{"dailyFlights":120,"dailyPassengers":15000,"englishName":"Songshan","firstHour":6,"id":1,""" +
            """"lastHour":23,"longestRunwayMetres":2605,"name":"Songshan","yesterdayFlights":118,""" +
            """"yesterdayPassengers":14800}],"freightEnabled":true,"freightLines":[{"assignedTrains":2,""" +
            """"capacityTons":1200,"cargoTons":500,"lineId":9,"lineIndex":1,"lineName":"Port freight","maxTrainCars":15,""" +
            """"trains":[{"cargoTons":120,"cars":10,"capacityTons":400,"trainId":21},""" +
            """{"cargoTons":380,"cars":15,"capacityTons":800,"trainId":22}]}],"schema":1,"tonsPerCar":40}"""

    private fun line(
        index: Int = 0,
        id: Long = 7,
        headway: Long = 6,
        assigned: Int = 4,
        freight: Boolean = false,
        hasRuns: Boolean = false,
    ) = LineSummary(
        index = index, id = id, name = "Harbour", code = "BL", colorRgb = -1, isRing = false, isFreight = freight,
        isHighSpeed = false, hasRuns = hasRuns, isOpenNow = true, stopCount = 3, assignedTrains = assigned,
        activeTrains = assigned, lateTrains = 0, maxLatenessSeconds = 0, headwayMinutes = headway, currentRiders = 0,
        waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun station(index: Int = 0, id: Long = 1, waiting: Long = 0, arrivals: List<StationArrivalInfo> = emptyList()) =
        StationDetail(
            stationIndex = index, stationId = id, name = "Central", isDepot = false, isSignal = false,
            operationMode = StationOperationKind.NORMAL_FLOW, platformCount = 2, waitingCount = waiting, capacity = 500,
            expansionLevel = 0, commerceLevel = 0, transferPoints = 0, todayBoarded = 0, todayAlighted = 0,
            todayTransferred = 0, yesterdayBoarded = 0, yesterdayAlighted = 0, servingLineIndices = listOf(0),
            arrivals = arrivals, sceneX = 0f, sceneY = 0f, sceneZ = 0f,
        )

    // MARK: - The reader

    @Test
    fun miniJson_readsWhatGameCoreWrites() {
        val value = MiniJson.parse("""{"a":[1,-2,0,true,false,null,"x\"\\\/\n\u00e9"],"b":{}, "c" : [ ] }""")
        val root = value as JsonValue.Object
        val items = root.array("a")!!
        assertEquals(JsonValue.Number(1), items[0])
        assertEquals(JsonValue.Number(-2), items[1])
        assertEquals(JsonValue.Number(0), items[2])
        assertEquals(JsonValue.Bool(true), items[3])
        assertEquals(JsonValue.Bool(false), items[4])
        assertEquals(JsonValue.Null, items[5])
        assertEquals(JsonValue.Text("x\"\\/\n\u00e9"), items[6])
        assertEquals(JsonValue.Object(emptyMap()), root.obj("b"))
        assertEquals(emptyList<JsonValue>(), root.array("c"))
        assertEquals(9_223_372_036_854_775_807L, (MiniJson.parse("9223372036854775807") as JsonValue.Number).value)
        // UTF-8 bytes, as the bridge returns them.
        assertEquals("台北", (MiniJson.parse("\"台北\"".toByteArray(Charsets.UTF_8)) as JsonValue.Text).value)
    }

    @Test
    fun miniJson_refusesWhatIsNotWholeJson() {
        val bad = listOf(
            "", "{", "}", "[1,]", "{\"a\":1,}", "{\"a\" 1}", "{a:1}", "01", "1.5", "1e3", "-", "tru", "nul",
            "\"open", "\"bad\\q\"", "\"\\u12\"", "{\"a\":1}x", "[1 2]", "{\"a\":1,\"a\":2}",
            "99999999999999999999", "\"tab\there\"",
        )
        for (text in bad) assertNull(text, MiniJson.parse(text))
        assertNull(MiniJson.parse(null as String?))
        assertNull(MiniJson.parse(null as ByteArray?))
        // Nesting deeper than the limit is refused, not a stack overflow.
        assertNull(MiniJson.parse("[".repeat(MiniJson.MAX_DEPTH + 2) + "]".repeat(MiniJson.MAX_DEPTH + 2)))
        assertNotNull(MiniJson.parse("[".repeat(MiniJson.MAX_DEPTH) + "]".repeat(MiniJson.MAX_DEPTH)))
    }

    // MARK: - The four schemas

    @Test
    fun lineCapacity_isReadKeyByKey() {
        val t = AdvisorTelemetryJson.lineCapacity(lineCapacityJson.toByteArray())!!
        assertEquals(7L, t.lineId)
        assertEquals(0, t.lineIndex)
        assertEquals("Harbour", t.name)
        assertEquals("BL", t.code)
        assertFalse(t.isLoop)
        assertFalse(t.isFreight)
        assertFalse(t.hasFixedTimetable)
        assertTrue(t.trafficControl)
        assertEquals(4, t.assignedTrains)
        assertEquals(6, t.maximumTrains)
        assertEquals(1_440L, t.roundTripSeconds)
        assertEquals(30L, t.dwellSeconds)
        assertEquals(60L, t.terminalDwellSeconds)
        assertEquals(6L, t.currentHeadwayMinutes)
        assertEquals(1, t.singleTrackLegCount)
        assertTrue(t.isSingleTrackBottleneck)
        assertEquals(2, t.legs.size)
        assertEquals(LineCapacityLegTelemetry(2, "Beta", 3, "Gamma", 2_400, 1, true, 150), t.legs[1])
    }

    @Test
    fun lineCapacity_nullsAreKept_andAMissingKeyGivesNothing() {
        val sparse = lineCapacityJson
            .replace("\"code\":\"BL\"", "\"code\":null")
            .replace("\"maximumTrains\":6", "\"maximumTrains\":null")
            .replace("\"travelSeconds\":90", "\"travelSeconds\":null")
        val t = AdvisorTelemetryJson.lineCapacity(sparse)!!
        assertNull(t.code)
        assertNull(t.maximumTrains)
        assertNull(t.legs[0].travelSeconds)
        assertNull(AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"lineId\":7,", "")))
        assertNull(AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"schema\":1", "\"schema\":2")))
        assertNull(AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"tracks\":2", "\"tracks\":\"two\"")))
    }

    @Test
    fun stationDwell_isReadWithOrWithoutATrainDue() {
        val t = AdvisorTelemetryJson.stationDwell(stationDwellJson)!!
        assertEquals(1L, t.stationId)
        assertEquals(0, t.stationIndex)
        assertEquals("Central", t.name)
        assertEquals(128L, t.waitingPassengers)
        assertEquals(2, t.servedLineCount)
        assertEquals(2, t.platformCount)
        assertEquals(3, t.upcomingTrainCount)
        val next = t.nextTrain!!
        assertEquals(12L, next.trainId)
        assertEquals(8, next.cars)
        assertEquals(600L, next.boardedPassengers)
        assertEquals(1_200L, next.capacity)
        assertEquals(960L, next.ratedCapacity)
        assertEquals(45L, next.etaSeconds)
        assertEquals(30L, next.latenessSeconds)
        assertFalse(next.isFreight)

        val empty = stationDwellJson.substring(0, stationDwellJson.indexOf("{\"atPlatform\"")) + "null," +
            stationDwellJson.substring(stationDwellJson.indexOf("\"platformCount\""))
        val none = AdvisorTelemetryJson.stationDwell(empty)!!
        assertNull(none.nextTrain)
        // "nextTrain" must be there, as an object or null.
        assertNull(AdvisorTelemetryJson.stationDwell(empty.replace("\"nextTrain\":null,", "")))
    }

    @Test
    fun busRoutes_areReadInOrder_andAnEmptyWorldHasNone() {
        val routes = AdvisorTelemetryJson.busRoutes(busRoutesJson)!!
        assertEquals(listOf(3L, 1L), routes.map { it.id })
        assertEquals(9_500L, routes[0].lengthMetres)
        assertEquals("standard", routes[0].vehicleKind)
        assertEquals(10L, routes[0].headwayMinutes)
        assertEquals(10_000L, routes[0].dailySubsidy)
        assertNull(routes[1].stationId)
        assertNull(routes[1].dailyFare)
        // decision 1736's own fixture of a world with no bus.
        assertEquals(emptyList<BusRouteTelemetry>(), AdvisorTelemetryJson.busRoutes("""{"routes":[],"schema":1}"""))
        assertNull(AdvisorTelemetryJson.busRoutes("""{"schema":1}"""))
    }

    @Test
    fun airFreight_readsAirportsRoutesAndFreightLines() {
        val t = AdvisorTelemetryJson.airFreight(airFreightJson)!!
        assertEquals(1, t.airports.size)
        assertEquals(2_605L, t.airports[0].longestRunwayMetres)
        assertEquals(6, t.airports[0].firstHour)
        val route = t.airRoutes.single()
        assertEquals("regional", route.aircraftSize)
        assertEquals(45L, route.flightMinutes)
        assertEquals(40L, route.turnaroundMinutes)
        assertEquals(AirRouteDayTelemetry(3, 400, 7_200_000, 360_000, 40_000, false), route.lastDay)
        assertNull(route.farAirport)
        assertTrue(t.freightEnabled)
        assertEquals(40L, t.tonsPerCar)
        val freight = t.freightLines.single()
        assertEquals(1, freight.lineIndex)
        assertEquals(15, freight.maxTrainCars)
        assertEquals(listOf(21L, 22L), freight.trains.map { it.trainId })

        val empty = """{"airRoutes":[],"airports":[],"freightEnabled":false,"freightLines":[],"schema":1,"tonsPerCar":40}"""
        val none = AdvisorTelemetryJson.airFreight(empty)!!
        assertTrue(none.airRoutes.isEmpty() && none.airports.isEmpty() && none.freightLines.isEmpty())
        assertNull(AdvisorTelemetryJson.airFreight(airFreightJson.replace("\"lastDay\":{", "\"lastDay\":[{").replace("\"running\":360000}", "\"running\":360000}]")))
    }

    @Test
    fun malformedSnapshots_giveNothing() {
        for (text in listOf(null, "", "null", "[]", "{}", "{\"schema\":1", "not json")) {
            assertNull(AdvisorTelemetryJson.lineCapacity(text))
            assertNull(AdvisorTelemetryJson.stationDwell(text))
            assertNull(AdvisorTelemetryJson.busRoutes(text))
            assertNull(AdvisorTelemetryJson.airFreight(text))
        }
    }

    // MARK: - One read on the world thread

    @Test
    fun reader_asksEachSourceOnce_andSurvivesAMissingLibrary() {
        val asked = mutableListOf<String>()
        val telemetry = LiveAdvisorTelemetryReader.read(
            lineIndex = 0,
            stationIndex = 4,
            lineCapacity = { asked.add("line $it"); lineCapacityJson.toByteArray() },
            stationDwell = { asked.add("station $it"); stationDwellJson.toByteArray() },
            busRoutes = { asked.add("bus"); busRoutesJson.toByteArray() },
            airFreight = { asked.add("air"); airFreightJson.toByteArray() },
        )!!
        assertEquals(listOf("line 0", "station 4", "bus", "air"), asked)
        assertNotNull(telemetry.lineCapacity)
        assertNotNull(telemetry.stationDwell)
        assertEquals(2, telemetry.busRoutes!!.size)
        assertNotNull(telemetry.airFreight)

        // No selection: neither the line nor the station is asked.
        asked.clear()
        val unselected = LiveAdvisorTelemetryReader.read(
            null, null,
            { asked.add("line"); null }, { asked.add("station"); null },
            { busRoutesJson.toByteArray() }, { null },
        )!!
        assertEquals(emptyList<String>(), asked)
        assertNull(unselected.lineCapacity)
        assertNull(unselected.airFreight)

        // A JVM test with no native library: nothing, and no throw.
        val missing = LiveAdvisorTelemetryReader.read(
            0, 0,
            { throw UnsatisfiedLinkError("no GameCoreC") }, { throw UnsatisfiedLinkError("no GameCoreC") },
            { throw UnsatisfiedLinkError("no GameCoreC") }, { throw IllegalStateException("closed") },
        )
        assertNull(missing)
        assertNull(LiveAdvisorTelemetryReader.read(0, 0, { null }, { "{".toByteArray() }, { null }, { ByteArray(0) }))
    }

    // MARK: - The cards on the live world

    @Test
    fun capacity_usesGameCoresJourney_whenItIsThere() {
        val live = AdvisorTelemetryJson.lineCapacity(lineCapacityJson)
        val snapshot = LiveAdvisorInputs.lineCapacity(line(), live)!!
        assertEquals(1_440L, snapshot.roundTripSeconds)
        assertEquals(listOf(90L, 150L, 150L, 90L), snapshot.legSeconds)
        assertEquals(listOf(2, 1), snapshot.trackCounts)
        assertEquals(3, snapshot.canMeetAtStop.size)
        assertEquals(6, snapshot.maximumTrainsets)
        assertTrue(snapshot.trafficControlEnabled)

        val names = listOf("Alpha", "Beta", "Gamma")
        val liveState = LineCapacityPresenter.present(line(), names, snapshot)!!
        assertFalse(liveState.estimated)
        assertEquals(6, liveState.maximum)
        assertEquals(24L, liveState.roundTripMinutes)
        val estimate = LineCapacityPresenter.present(line(), names, null)!!
        assertTrue(estimate.estimated)
        assertEquals(estimate, LineCapacityPresenter.present(line(), names))
    }

    @Test
    fun capacity_fallsBack_forAnotherLineOrNoJourney() {
        val live = AdvisorTelemetryJson.lineCapacity(lineCapacityJson)
        assertNull(LiveAdvisorInputs.lineCapacity(line(index = 1), live))
        assertNull(LiveAdvisorInputs.lineCapacity(line(id = 8), live))
        assertNull(LiveAdvisorInputs.lineCapacity(line(), null))
        assertNull(LiveAdvisorInputs.lineCapacity(line(), AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"roundTripSeconds\":1440", "\"roundTripSeconds\":null"))))
        assertNull(LiveAdvisorInputs.lineCapacity(line(), AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"travelSeconds\":150", "\"travelSeconds\":null"))))
        assertNull(LiveAdvisorInputs.lineCapacity(line(), AdvisorTelemetryJson.lineCapacity(lineCapacityJson.replace("\"assignedTrains\":4", "\"assignedTrains\":0"))))
    }

    @Test
    fun dwell_usesTheStationsNextTrain_whenItIsThere() {
        val live = AdvisorTelemetryJson.stationDwell(stationDwellJson)!!
        val detail = station(waiting = 10, arrivals = listOf(StationArrivalInfo(1, 0, 2, 60, 0, 0, 4, false)))
        val estimate = StationDwellPresenter.present(detail)!!
        assertFalse(estimate.live)
        assertEquals(4, estimate.cars)
        assertEquals(estimate, StationDwellPresenter.present(detail, null))

        val state = StationDwellPresenter.present(detail, live)!!
        assertTrue(state.live)
        // GameCore's 128 waiting over its 2 lines, 64 for this train, over 8 cars × 4 doors: 2 on.
        assertEquals(8, state.cars)
        assertFalse(state.carsAssumed)
        assertEquals(2L, state.boarding)
        // 600 aboard of 1,200: half full, 5 standing by the door.
        assertEquals(5L, state.standing)

        // Another station's snapshot is not used.
        assertFalse(StationDwellPresenter.present(station(index = 3, waiting = 10), live)!!.live)
        assertFalse(StationDwellPresenter.present(station(id = 9, waiting = 10), live)!!.live)
        // A freight train due leaves the estimate in charge.
        val freight = AdvisorTelemetryJson.stationDwell(stationDwellJson.replace("\"isFreight\":false", "\"isFreight\":true"))
        assertFalse(StationDwellPresenter.present(detail, freight)!!.live)
    }

    @Test
    fun bus_pricesTheBusiestRoute_whenTheWorldRunsOne() {
        val routes = AdvisorTelemetryJson.busRoutes(busRoutesJson)
        val busiest = LiveAdvisorInputs.primaryBusRoute(routes)!!
        assertEquals(3L, busiest.id)
        val state = BusOperatingPresenter.present(1, null, busiest)
        assertTrue(state.liveRoute)
        assertEquals(9_500L, state.routeMetres)
        assertEquals(60L, state.departures)
        assertEquals(6L, state.buses)
        assertEquals(BusOperatingAdvisor.dailyEstimate(state.profile, 9_500, 60, 6), state.daily)

        val example = BusOperatingPresenter.present(1, null)
        assertFalse(example.liveRoute)
        assertEquals(BusOperatingPresenter.ROUTE_METRES, example.routeMetres)
        assertEquals(example, BusOperatingPresenter.present(1, null, null))
        assertNull(LiveAdvisorInputs.primaryBusRoute(emptyList()))
        assertNull(LiveAdvisorInputs.primaryBusRoute(null))
        // A route with no buses is not priced.
        assertNull(LiveAdvisorInputs.primaryBusRoute(routes!!.map { it.copy(busCount = 0) }))
    }

    @Test
    fun airRotation_fliesTheBusiestRoute_whenTheWorldFliesOne() {
        val air = AdvisorTelemetryJson.airFreight(airFreightJson)!!
        val route = LiveAdvisorInputs.primaryAirRoute(air)!!
        val airport = air.airports.first { it.id == route.airport }
        val legs = AirRotationPresenter.liveDay(route, airport)!!
        assertEquals(AirRotationPresenter.LIVE_MAX_LEGS, legs.size)
        assertEquals(AirRotationAdvisory.RotationLeg("Songshan", "Hualien", 360, 405), legs[0])
        // The turn is GameCore's turnaround, 40 minutes.
        assertEquals(AirRotationAdvisory.RotationLeg("Hualien", "Songshan", 445, 490), legs[1])

        val state = AirRotationPresenter.present(AdvisorRailRegion.TAIWAN, null, AirRotationAdvisory.ServiceLevel.QUICK, route, airport)!!
        assertTrue(state.live)
        assertEquals(ApronAircraftSize.REGIONAL, state.size)
        assertEquals("06:00", state.legs[0].departureText)

        val example = AirRotationPresenter.present(AdvisorRailRegion.TAIWAN)!!
        assertFalse(example.live)
        assertEquals(example, AirRotationPresenter.present(AdvisorRailRegion.TAIWAN, null, AirRotationAdvisory.ServiceLevel.QUICK, null))
        // Rovaniemi has no example, but its own air route still makes a card.
        assertNull(AirRotationPresenter.present(AdvisorRailRegion.ROVANIEMI))
        assertTrue(AirRotationPresenter.present(AdvisorRailRegion.ROVANIEMI, live = route, liveAirport = airport)!!.live)
        // No departures: the example again.
        assertNull(LiveAdvisorInputs.primaryAirRoute(air.copy(airRoutes = air.airRoutes.map { it.copy(departures = 0) })))
        assertNull(AirRotationPresenter.liveDay(route.copy(flightMinutes = 0), airport))
        // One departure each way is one round trip.
        assertEquals(2, AirRotationPresenter.liveDay(route.copy(departures = 1), null)!!.size)
    }

    @Test
    fun freight_ratesTheMostLoadedTrain_whenTheWorldGivesItsLoads() {
        val air = AdvisorTelemetryJson.airFreight(airFreightJson)!!
        val freightLine = line(index = 1, id = 9, freight = true)
        val live = LiveAdvisorInputs.freightLine(freightLine, air)!!
        val snapshot = LineSpecialAdvisorInputs.freight(freightLine, 6, AdvisorRailRegion.TAIWAN, live)!!
        assertEquals(15L, snapshot.cars)
        assertEquals(380L, snapshot.cargoTons)

        val assumed = LineSpecialAdvisorInputs.freight(freightLine, 6, AdvisorRailRegion.TAIWAN)!!
        assertEquals(6L, assumed.cars)
        assertEquals(0L, assumed.cargoTons)
        assertEquals(assumed, LineSpecialAdvisorInputs.freight(freightLine, 6, AdvisorRailRegion.TAIWAN, null))
        // Another line's loads are not used; a passenger line has no card.
        assertNull(LiveAdvisorInputs.freightLine(line(index = 0, id = 7, freight = true), air))
        assertNull(LineSpecialAdvisorInputs.freight(line(index = 1, id = 9), 6, null, live))
    }

    @Test
    fun anEmptyWorld_leavesEveryCardOnItsEstimate() {
        val empty = LiveAdvisorTelemetry(
            busRoutes = AdvisorTelemetryJson.busRoutes("""{"routes":[],"schema":1}"""),
            airFreight = AdvisorTelemetryJson.airFreight(
                """{"airRoutes":[],"airports":[],"freightEnabled":false,"freightLines":[],"schema":1,"tonsPerCar":40}""",
            ),
        )
        assertFalse(empty.isEmpty)
        assertNull(LiveAdvisorInputs.primaryBusRoute(empty.busRoutes))
        assertNull(LiveAdvisorInputs.primaryAirRoute(empty.airFreight))
        assertNull(LiveAdvisorInputs.lineCapacity(line(), empty.lineCapacity))
        assertNull(LiveAdvisorInputs.freightLine(line(freight = true), empty.airFreight))
        assertTrue(LiveAdvisorTelemetry().isEmpty)
    }
}
