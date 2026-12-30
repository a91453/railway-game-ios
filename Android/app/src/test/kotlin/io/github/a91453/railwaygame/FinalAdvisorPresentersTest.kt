package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1734: the presenters of the last four advisors' cards and the inputs of decision 1731's two. */
class FinalAdvisorPresentersTest {
    private fun line(
        headway: Long = 6,
        assigned: Int = 5,
        ring: Boolean = false,
        hasRuns: Boolean = false,
        freight: Boolean = false,
        name: String = "Harbour",
        code: String = "H",
    ) = LineSummary(
        index = 0, id = 7, name = name, code = code, colorRgb = -1, isRing = ring, isFreight = freight,
        isHighSpeed = false, hasRuns = hasRuns, isOpenNow = true, stopCount = 5, assignedTrains = assigned,
        activeTrains = assigned, lateTrains = 0, maxLatenessSeconds = 0, headwayMinutes = headway, currentRiders = 0,
        waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
    )

    // MARK: - Line capacity

    @Test
    fun capacity_estimate_buildsTheJourneyFromTheInterval() {
        val snapshot = LineCapacityPresenter.estimate(line(headway = 6, assigned = 5), stopCount = 5)!!
        assertEquals(1_800L, snapshot.roundTripSeconds)
        assertEquals(30L, snapshot.roundTripMinutes)
        // GameCore's open-line maximum: the round trip over the 2-minute shortest gap.
        assertEquals(15, snapshot.maximumTrainsets)
        assertEquals(List(8) { 225L }, snapshot.legSeconds)
        assertEquals(List(4) { 2 }, snapshot.trackCounts)
        assertEquals(5, snapshot.canMeetAtStop.size)
        assertFalse(snapshot.trafficControlEnabled)

        val ring = LineCapacityPresenter.estimate(line(headway = 5, assigned = 4, ring = true), stopCount = 3)!!
        assertEquals(600L, ring.roundTripSeconds)
        assertEquals(10, ring.maximumTrainsets)
        assertEquals(3, ring.trackCounts.size)
    }

    @Test
    fun capacity_noCardForATimetableNoIntervalOrNoTrains() {
        assertNull(LineCapacityPresenter.present(line(hasRuns = true), listOf("A", "B")))
        assertNull(LineCapacityPresenter.present(line(headway = 0), listOf("A", "B")))
        assertNull(LineCapacityPresenter.present(line(assigned = 0), listOf("A", "B")))
        // A ring with one train has no pair to run.
        assertNull(LineCapacityPresenter.present(line(assigned = 1, ring = true), listOf("A", "B")))
    }

    @Test
    fun capacity_presentsNowOneMoreAndTheLimit() {
        val state = LineCapacityPresenter.present(line(headway = 6, assigned = 5), listOf("A", "B", "C", "D", "E"))!!
        assertEquals(6L, state.current.headwayMinutes)
        assertEquals(10L, state.current.tph)
        assertEquals(5L, state.addingOne.headwayMinutes)
        assertEquals(12L, state.addingOne.tph)
        assertEquals(2L, state.lineLimit.headwayMinutes)
        assertEquals(30L, state.lineLimit.tph)
        assertTrue(state.roomToAdd)
        assertEquals(5, state.assigned)
        assertEquals(15, state.maximum)
        assertEquals(LineCapacityLimit.MINIMUM_HEADWAY, state.limit)
        assertNull(state.corridorFrom)
        assertEquals(30L, state.transitionMinutes)
        assertTrue(state.estimated)
    }

    @Test
    fun capacity_atTheLimitHasNoRoom() {
        val state = LineCapacityPresenter.present(line(headway = 2, assigned = 10), listOf("A", "B"))!!
        assertEquals(10, state.maximum)
        assertEquals(state.current, state.addingOne)
        assertFalse(state.roomToAdd)
    }

    @Test
    fun capacity_aGivenSnapshotNamesTheSingleTrackBlock() {
        val legs = listOf(300L, 400L, 400L, 300L)
        val snapshot = LineCapacitySnapshot(
            hasRuns = false, isRing = false, assignedTrainsets = 1, maximumTrainsets = 2,
            roundTripSeconds = legs.sum() + 2 * 120 + 2 * 60, legSeconds = legs, dwellSeconds = 60,
            terminalDwellSeconds = 120, trafficControlEnabled = true, trackCounts = listOf(1, 1),
            canMeetAtStop = listOf(false, true, false),
        )
        val state = LineCapacityPresenter.present(line(), listOf("West", "Middle", "East"), snapshot)!!
        assertEquals(LineCapacityLimit.SINGLE_TRACK, state.limit)
        assertEquals("Middle", state.corridorFrom)
        assertEquals("East", state.corridorTo)
        // 400 + 400 s both ways, two minutes at the end, 30 s to clear the meet: 950 s, 16 minutes.
        assertEquals(16L, state.corridorHeadwayMinutes)
        assertFalse(state.estimated)
        // A stop beyond the names list is numbered.
        val unnamed = LineCapacityPresenter.present(line(), emptyList(), snapshot)!!
        assertEquals("#2", unnamed.corridorFrom)
    }

    // MARK: - Platform dwell

    private fun arrival(eta: Long, cars: Int, load: Long, at: Boolean = false) =
        StationArrivalInfo(1, 0, 2, eta, 0, load, cars, at)

    private fun station(
        waiting: Long,
        arrivals: List<StationArrivalInfo>,
        lines: List<Int> = listOf(0),
        boarded: Long = 0,
        alighted: Long = 0,
        depot: Boolean = false,
    ) = StationDetail(
        stationIndex = 0, stationId = 1, name = "Central", isDepot = depot, isSignal = false,
        operationMode = StationOperationKind.NORMAL_FLOW, platformCount = 2, waitingCount = waiting, capacity = 500,
        expansionLevel = 0, commerceLevel = 0, transferPoints = 0, todayBoarded = boarded, todayAlighted = alighted,
        todayTransferred = 0, yesterdayBoarded = 0, yesterdayAlighted = 0, servingLineIndices = lines,
        arrivals = arrivals, sceneX = 0f, sceneY = 0f, sceneZ = 0f,
    )

    @Test
    fun dwell_spreadsTheWaitingOverTheNextTrainsDoors() {
        val detail = station(
            waiting = 96,
            arrivals = listOf(arrival(120, 6, 500), arrival(30, 4, 1_000)),
            lines = listOf(0, 1),
            boarded = 200,
            alighted = 100,
        )
        val state = StationDwellPresenter.present(detail)!!
        // 96 waiting over two lines, 48 for this train, over 4 cars × 4 doors: 3 on.
        assertEquals(3L, state.boarding)
        // Half as many get off as on today here: 1.5, rounded up.
        assertEquals(2L, state.alighting)
        // A full train: 10 standing by the door.
        assertEquals(10L, state.standing)
        assertEquals(4, state.cars)
        assertFalse(state.carsAssumed)
        assertEquals(100L, state.widenedByCm)
        val expected = StationDwellAdvisor.compare(2, 3, 10, 320, 420, StationDwellAdvisor.Boarding.DUAL_SIDE)
        assertEquals(expected, state.comparison)
        assertTrue(state.comparison.proposedSeconds <= state.comparison.baselineSeconds)
    }

    @Test
    fun dwell_aTrainAtThePlatformComesFirst_andNoTrainAssumesSixCars() {
        val at = StationDwellPresenter.present(station(10, listOf(arrival(30, 4, 0), arrival(0, 8, 0, at = true))))!!
        assertEquals(8, at.cars)
        val none = StationDwellPresenter.present(station(50, emptyList(), lines = emptyList()))!!
        assertTrue(none.carsAssumed)
        assertEquals(StationDwellPresenter.USUAL_CARS, none.cars)
        // 50 over 24 doors: 3; nobody boarded today, so as many get off.
        assertEquals(3L, none.boarding)
        assertEquals(3L, none.alighting)
        assertEquals(0L, none.standing)
    }

    @Test
    fun dwell_noCardForADepotOrAnEmptyStation() {
        assertNull(StationDwellPresenter.present(station(50, emptyList(), depot = true)))
        assertNull(StationDwellPresenter.present(station(0, emptyList())))
    }

    // MARK: - Bus operations

    @Test
    fun bus_standardBusInTaiwan_fitsAndIsCrowdedWhenFull() {
        val state = BusOperatingPresenter.present(1, null)
        assertEquals(BusOperatingVehicle.Existing(BusVehicleKind.STANDARD), state.vehicle)
        assertEquals(8, state.vehicleCount)
        assertFalse(state.isPlanned)
        val clearance = checkNotNull(state.clearance)
        assertEquals(BusClearanceRegion.TAIWAN_DOUBLE_DECKER, clearance.region)
        assertEquals(ClearanceCheck.Outcome.CLEAR, clearance.outcome)
        val profile = BusOperatingProfile.profile(state.vehicle)
        assertEquals(BusOperatingAdvisor.dwell(profile, 10, 6, profile.capacity), state.dwell)
        assertTrue(state.dwell.crowded)
        val daily = BusOperatingAdvisor.dailyEstimate(profile, 12_000, 80, 8)
        assertEquals(daily, state.daily)
        assertEquals(daily.total, daily.energy + daily.maintenance + daily.driver + daily.depreciation)
        assertTrue(daily.total > 0L)
    }

    @Test
    fun bus_doubleDeckerIsTooTallForJapanButFitsHongKong_andRovaniemiHasNoRule() {
        val index = BusOperatingVehicle.allCases.indexOf(BusOperatingVehicle.Planned(PlannedDoubleDeckerKind.DOUBLE_DECKER))
        val japan = BusOperatingPresenter.present(index, AdvisorRailRegion.KANSAI)
        assertTrue(japan.isPlanned)
        assertEquals(ClearanceCheck.Outcome.EXCEEDS_STATUTORY_LIMIT, japan.clearance!!.outcome)
        assertEquals(BusClearanceRegion.JAPAN_GENERAL_ROAD, BusOperatingPresenter.clearanceRegion(AdvisorRailRegion.KYUSHU))
        val hongKong = BusOperatingPresenter.present(index, AdvisorRailRegion.HONG_KONG)
        assertEquals(ClearanceCheck.Outcome.CLEAR, hongKong.clearance!!.outcome)
        assertNull(BusOperatingPresenter.present(index, AdvisorRailRegion.ROVANIEMI).clearance)
        // The coach seats everyone it carries: never crowded.
        val coach = BusOperatingPresenter.present(BusOperatingVehicle.allCases.indexOf(BusOperatingVehicle.Existing(BusVehicleKind.COACH)), null)
        assertFalse(coach.dwell.crowded)
    }

    @Test
    fun bus_stepsWrapBothWays() {
        assertEquals(7, BusOperatingPresenter.wrap(-1))
        assertEquals(0, BusOperatingPresenter.wrap(8))
        assertEquals(3, BusOperatingPresenter.wrap(19))
        assertEquals(BusOperatingPresenter.present(0, null), BusOperatingPresenter.present(8, null))
    }

    // MARK: - Aircraft rotation

    @Test
    fun air_taiwanRegionalDayWorks_andALateStartIsAbsorbed() {
        val state = AirRotationPresenter.present(null)!!
        assertEquals(ApronAircraftSize.REGIONAL, state.size)
        assertEquals(AirRotationAdvisory.ServiceLevel.QUICK, state.service)
        assertTrue(state.feasible)
        assertTrue(state.issues.isEmpty())
        assertEquals(listOf("TSA", "HUN", "TSA", "TTT"), state.legs.map { it.origin })
        assertEquals("07:30", state.legs[0].departureText)
        assertEquals("08:15", state.legs[0].arrivalText)
        assertEquals(listOf(null, 30L, 30L, 35L), state.legs.map { it.turnMinutes })
        assertEquals(20L, state.legs[1].minimumTurnMinutes)
        // 30 minutes late: each turn's 10 spare minutes take it back to time.
        assertEquals(30L, state.lateStartMinutes)
        assertEquals(0L, state.lateFinalDelayMinutes)
        assertEquals(state, AirRotationPresenter.present(AdvisorRailRegion.TAIWAN))
    }

    @Test
    fun air_biggerAircraftOrFullServiceCannotTurnInTime() {
        val wide = AirRotationPresenter.present(null, ApronAircraftSize.WIDE_BODY)!!
        assertFalse(wide.feasible)
        assertEquals(listOf(2, 3), wide.issues.map { it.legNumber })
        assertTrue(wide.issues.all { it.kind == AirRotationIssueKind.INFEASIBLE_TURN && it.blocks })
        assertEquals(30L, wide.issues[0].minutes)
        assertEquals(34L, wide.issues[0].requiredMinutes)

        val full = AirRotationPresenter.present(null, ApronAircraftSize.NARROW_BODY, AirRotationAdvisory.ServiceLevel.FULL)!!
        assertFalse(full.feasible)
        assertEquals(3, full.issues.size)
        assertEquals(38L, full.issues.last().requiredMinutes)
    }

    @Test
    fun air_otherRegionsHaveTheirOwnDay_andRovaniemiNone() {
        val kansai = AirRotationPresenter.present(AdvisorRailRegion.KANSAI)!!
        assertEquals(ApronAircraftSize.NARROW_BODY, kansai.size)
        assertTrue(kansai.feasible)
        assertEquals(listOf("ITM", "KMJ", "ITM"), kansai.legs.map { it.origin })
        val kyushu = AirRotationPresenter.present(AdvisorRailRegion.KYUSHU)!!
        assertTrue(kyushu.feasible)
        assertEquals("NGS", kyushu.legs.first().origin)
        val hongKong = AirRotationPresenter.present(AdvisorRailRegion.HONG_KONG)!!
        assertEquals(ApronAircraftSize.WIDE_BODY, hongKong.size)
        assertTrue(hongKong.feasible)
        assertEquals("TPE", hongKong.legs[0].destination)
        assertNull(AirRotationPresenter.present(AdvisorRailRegion.ROVANIEMI))
    }

    @Test
    fun air_clockAndCodes() {
        assertEquals("07:30", AirRotationPresenter.clockText(450))
        assertEquals("00:05", AirRotationPresenter.clockText(1_445))
        assertEquals("23:50", AirRotationPresenter.clockText(-10))
        assertEquals("TPE", AirRotationPresenter.airportCode("tpe2"))
        assertEquals("KIX", AirRotationPresenter.airportCode("kix"))
        // Every example airport is in the catalogue.
        for (key in AirRotationRegionKey.entries) {
            for (leg in AirRotationPresenter.example(key).orEmpty()) {
                assertTrue(leg.origin, AirRotationAdvisory.AirportOperatingWindow.of(leg.origin) != null)
                assertTrue(leg.destination, AirRotationAdvisory.AirportOperatingWindow.of(leg.destination) != null)
            }
        }
    }

    // MARK: - Decision 1731's freight and signalling inputs

    @Test
    fun freight_onlyAFreightLineWithKnownLength() {
        assertNull(LineSpecialAdvisorInputs.freight(line(freight = false), 4, null))
        assertNull(LineSpecialAdvisorInputs.freight(line(freight = true), null, null))
        assertNull(LineSpecialAdvisorInputs.freight(line(freight = true), 0, null))
        val snapshot = LineSpecialAdvisorInputs.freight(line(freight = true), 4, null)!!
        assertEquals(AdvisorRailRegion.TAIWAN, snapshot.region)
        assertEquals(true, snapshot.assignedLineIsFreight)
        assertEquals(4L, snapshot.cars)
        assertEquals(0L, snapshot.cargoTons)
        val state = FreightTonnagePresenter.present(snapshot, AdvisorLanguage.ENGLISH)
        assertTrue("$state", state is FreightTonnageCardState.Ready)
        assertEquals(AdvisorRailRegion.KANSAI, LineSpecialAdvisorInputs.freight(line(freight = true), 4, AdvisorRailRegion.KANSAI)!!.region)
    }

    @Test
    fun signal_corridorSelectsTheLongestGap() {
        val snapshot = LineSpecialAdvisorInputs.signalCorridor(listOf(0f to 0f, 100f to 0f, 400f to 0f), null)!!
        assertEquals(2, snapshot.network.edges.size)
        assertEquals(6_400L, snapshot.network.edges[0].lengthUnits)
        assertEquals(19_200L, snapshot.network.edges[1].lengthUnits)
        assertEquals(DegradedSignalSingleTrackAdvisor.Target.Edge(2), snapshot.target)
        assertEquals(listOf(1L, 2L), snapshot.network.node(2)!!.ends)
        assertEquals("TW", snapshot.network.country)
        val state = DegradedSignalPresenter.present(snapshot, AdvisorLanguage.ENGLISH)
        assertTrue("$state", state is DegradedSignalCardState.Ready)

        assertEquals("JP", LineSpecialAdvisorInputs.signalCorridor(listOf(0f to 0f, 50f to 0f), AdvisorRailRegion.KANSAI)!!.network.country)
        assertEquals("HK", LineSpecialAdvisorInputs.country(AdvisorRailRegion.HONG_KONG))
        assertEquals("FI", LineSpecialAdvisorInputs.country(AdvisorRailRegion.ROVANIEMI))
    }

    @Test
    fun signal_noCorridorWithoutTwoDistinctStops() {
        assertNull(LineSpecialAdvisorInputs.signalCorridor(emptyList(), null))
        assertNull(LineSpecialAdvisorInputs.signalCorridor(listOf(1f to 1f), null))
        assertNull(LineSpecialAdvisorInputs.signalCorridor(listOf(1f to 1f, 1f to 1f), null))
        assertNull(LineSpecialAdvisorInputs.signalCorridor(listOf(0f to 0f, Float.NaN to 0f), null))
        assertNotEquals(DegradedSignalCardState.Hidden, DegradedSignalPresenter.present(
            LineSpecialAdvisorInputs.signalCorridor(listOf(0f to 0f, 1f to 1f, 1f to 1f), null), AdvisorLanguage.ENGLISH,
        ))
    }
}
