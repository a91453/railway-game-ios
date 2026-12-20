package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1724: the states the finance and line panels' advisor cards show,
 * built from what those panels read (decisions 1623, 1631 and 1620 through
 * decision 1720's ports).
 */
class OperationalAdvisorPresentersTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private fun economy(trips: Long, revenue: Long) = WorldEconomySummary(
        balanceCents = 0, unlimitedFunds = false, managementMode = true, loanCents = 0,
        todayRevenueCents = revenue, todayCostCents = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        ridersInTransit = 0, waitingTotal = 0, todayFareTrips = trips, yesterdayFareTrips = 0,
        lineCount = 1, passengerStationCount = 3, depotCount = 0, trainCount = 2,
    )

    private fun line(
        isOpenNow: Boolean = true,
        level: ServiceLevelKind = ServiceLevelKind.PEAK,
        assigned: Int = 4,
        active: Int = 4,
        stops: Int = 3,
        freight: Boolean = false,
        headway: Long = 10,
        yesterdayBoardings: Long = 2_400,
    ) = LineSummary(
        index = 0, id = 7, name = "Harbour", code = "H", colorRgb = -1, isRing = false, isFreight = freight,
        isHighSpeed = false, hasRuns = false, isOpenNow = isOpenNow, stopCount = stops, assignedTrains = assigned,
        activeTrains = active, lateTrains = 0, maxLatenessSeconds = 0, headwayMinutes = headway, currentRiders = 0,
        waitingAlongLine = 0, todayBoardings = 100, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = yesterdayBoardings, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = level,
    )

    // MARK: - Language

    @Test
    fun languageFollowsTheLocalesLanguage() {
        assertEquals(zh, OperationalAdvisorLanguage.of("zh"))
        assertEquals(zh, OperationalAdvisorLanguage.of("zh-TW"))
        assertEquals(zh, OperationalAdvisorLanguage.of("ZH_hant"))
        assertEquals(ja, OperationalAdvisorLanguage.of("ja"))
        assertEquals(en, OperationalAdvisorLanguage.of("en"))
        assertEquals(en, OperationalAdvisorLanguage.of("fr"))
        assertEquals(en, OperationalAdvisorLanguage.of(null))
    }

    // MARK: - E-ticket clearing

    @Test
    fun clearing_zeroRevenueOrNoTrips_saysNoFaresYet() {
        assertNull(FinanceClearingPresenter.present(null as WorldEconomySummary?, null, en))
        assertEquals(FinanceClearingCardState.NoFaresYet, FinanceClearingPresenter.present(economy(0, 0), null, en))
        assertEquals(FinanceClearingCardState.NoFaresYet, FinanceClearingPresenter.present(economy(12, 0), null, en))
        assertEquals(FinanceClearingCardState.NoFaresYet, FinanceClearingPresenter.present(economy(0, 50_000), null, en))
        assertEquals(FinanceClearingCardState.NoFaresYet, FinanceClearingPresenter.present(economy(3, -100), null, en))
    }

    @Test
    fun clearing_taiwanSplitsTheDaysFaresAndKeepsEveryCent() {
        val state = FinanceClearingPresenter.present(economy(40, 1_000_000), null, en) as FinanceClearingCardState.Ready
        // EasyCard: 20 permille of NT$ 10,000.
        assertEquals("EasyCard", state.systemName)
        assertEquals("NT$ 10,000", state.grossText)
        assertEquals("NT$ 200", state.feeText)
        assertEquals("Clearing fee (20‰)", state.feeLabel)
        assertEquals("NT$ 9,800", state.netText)
        assertEquals(980, state.netPermille)
        assertEquals(listOf("TRA", "Taipei Metro", "Taoyuan Airport MRT"), state.allocations.map { it.name })
        assertEquals(state.summary.operatorNet, state.summary.allocations.sumOf { it.amountCents })
        assertEquals(state.summary.gross, state.summary.operatorNet + state.summary.clearingFee)
        // 15 : 20 : 30 of 980,000 cents.
        assertEquals(listOf(226_154L, 301_538L, 452_308L), state.summary.allocations.map { it.amountCents })
        assertEquals(listOf(230, 307, 461), state.allocations.map { it.permille })
        assertEquals("Estimate if all 40 trips paid by card", state.basis)
        assertEquals("Free exit at the same station within 5 min", state.ruleSummary)
    }

    @Test
    fun clearing_speaksEachLanguageAndRegion() {
        val zhState = FinanceClearingPresenter.present(economy(1, 10_000), null, zh) as FinanceClearingCardState.Ready
        assertEquals("悠遊卡", zhState.systemName)
        assertEquals("1 班全額刷卡試算", zhState.basis)
        assertEquals("業者淨收", zhState.netLabel)
        val jaState = FinanceClearingPresenter.present(economy(1, 10_000), null, ja) as FinanceClearingCardState.Ready
        assertEquals("悠遊カード", jaState.systemName)
        assertEquals("事業者の手取り", jaState.netLabel)
        assertTrue(jaState.allocations.any { it.name == "桃園空港MRT" })
        val hk = FinanceClearingPresenter.present(economy(5, 100_000), AdvisorRailRegion.HONG_KONG, en)
            as FinanceClearingCardState.Ready
        assertEquals("Octopus", hk.systemName)
        assertEquals(listOf("MTR", "Light Rail"), hk.allocations.map { it.name })
        assertEquals("NT$ 15", hk.feeText)
    }

    @Test
    fun clearing_fromTheTripLog_countsOnlyTodaysFinishedTrips() {
        val now = 2L * 86_400L + 3_600L
        fun trip(arrival: Long?, fare: Long, deadhead: Boolean = false) =
            SettlementTripRecord(1, 7, "A", "B", arrival, false, deadhead, false, 0, fare)
        val trips = listOf(
            trip(now - 60, 30_000), trip(now - 120, 20_000),
            trip(now - 86_400, 99_999), trip(null, 5_000), trip(now - 30, 7_000, deadhead = true),
        )
        val state = FinanceClearingPresenter.present(trips, now, null, en) as FinanceClearingCardState.Ready
        assertEquals("NT$ 500", state.grossText)
        assertEquals("Estimate if all 2 trips paid by card", state.basis)
        assertEquals(FinanceClearingCardState.NoFaresYet, FinanceClearingPresenter.present(emptyList(), now, null, en))
    }

    @Test
    fun clearing_permilleNeverOverflows() {
        assertEquals(0, FinanceClearingPresenter.permille(5, 0))
        assertEquals(0, FinanceClearingPresenter.permille(-5, 10))
        assertEquals(1000, FinanceClearingPresenter.permille(11, 10))
        assertEquals(500, FinanceClearingPresenter.permille(Long.MAX_VALUE / 2, Long.MAX_VALUE - 1))
        val huge = FinanceClearingPresenter.present(10, Long.MAX_VALUE, null, en) as FinanceClearingCardState.Ready
        assertEquals(980, huge.netPermille)
    }

    // MARK: - Replacement buses

    private val stops = listOf(
        LineDisruptionStop("Pier", 0f, 0f, 30),
        LineDisruptionStop("Market", 3_000f, 0f, 20),
        LineDisruptionStop("Hill", 6_000f, 0f, 10),
    )

    @Test
    fun disruption_onlyWhenPausedOrNotRunningInServiceHours() {
        // Running normally: nothing.
        assertNull(LineDisruptionPresenter.cause(line()))
        assertNull(LineDisruptionPresenter.present(line(), stops, operating = true, language = en))
        // Off hours ("Off Hours" in the list) is not a disruption.
        assertNull(LineDisruptionPresenter.cause(line(isOpenNow = false, level = ServiceLevelKind.CLOSED, active = 0)))
        // The player suspended it.
        assertEquals(LineDisruptionCause.PAUSED, LineDisruptionPresenter.cause(line(), operating = false))
        // Service hours, trains assigned, none runs.
        assertEquals(LineDisruptionCause.NOT_RUNNING, LineDisruptionPresenter.cause(line(isOpenNow = false, active = 0)))
        // No trains at all, freight, or a single stop: nothing to bridge.
        assertNull(LineDisruptionPresenter.cause(line(isOpenNow = false, active = 0, assigned = 0)))
        assertNull(LineDisruptionPresenter.cause(line(freight = true), operating = false))
        assertNull(LineDisruptionPresenter.cause(line(stops = 1), operating = false))
        val list = listOf(line(), line(isOpenNow = false, active = 0).copy(index = 1, name = "Valley"))
        assertEquals(listOf("Valley"), LineDisruptionPresenter.disruptedLines(list).map { it.name })
        assertEquals(emptyList<LineSummary>(), LineDisruptionPresenter.disruptedLines(listOf(line(), line())))
    }

    @Test
    fun disruption_wholeLineSuspended_sizesTheCoachesAndHasNoTurnback() {
        val state = LineDisruptionPresenter.present(line(), stops, operating = false, language = en)!!
        assertEquals(LineDisruptionCause.PAUSED, state.cause)
        assertEquals("Harbour", state.lineName)
        assertTrue(!state.isDrill)
        assertEquals("Replacement buses and train turnbacks during a closure", state.title)
        val row = state.estimates.single()
        assertEquals("line-7-0", row.id)
        assertEquals("Harbour · Pier ↔ Hill", row.corridor)
        // 6 km at 36 km/h: 600 s each way, 600 + 300 s at the ends; a coach every 10 min.
        assertEquals(4L, row.busesNeeded)
        assertEquals(4L, row.busesDispatched)
        assertEquals(0L, row.busShortfall)
        assertEquals(10L, row.busHeadwayMinutes)
        assertEquals(252L, row.seatsPerHour)
        // Every rider waiting for the line, all three stops.
        assertEquals(60L, row.strandedPax)
        assertEquals(BusBridgeGuidance.BUS_BRIDGE_ONLY, row.guidance)
        assertEquals(TurnbackCoverage.NONE, row.turnback)
        assertEquals(0L, row.trainsetsAssigned)
        assertEquals("Coaches required 4 · Available to dispatch 4 · 252 seats per hour each way", row.fleetText)
        assertEquals("No section is available for a return trip.", row.turnbackText)
        assertTrue(row.guidanceText.startsWith("Waiting 60 · Arriving per hour 100\n"))
    }

    @Test
    fun disruption_speaksEachLanguage() {
        val zhRow = LineDisruptionPresenter.present(line(), stops, false, zh)!!.estimates.single()
        assertEquals("需大客車 4 輛，可派 4 輛，單向每小時 252 席", zhRow.fleetText)
        assertEquals("沒有可往返的折返區間。", zhRow.turnbackText)
        val jaState = LineDisruptionPresenter.present(line(), stops, false, ja)!!
        assertEquals("運転見合わせ区間のバス代行輸送と両端での折り返し運転の試算", jaState.title)
        assertEquals("必要なバス 4台・配車可能 4台・片道毎時 252席", jaState.estimates.single().fleetText)
        assertTrue(jaState.estimates.single().settlementText.startsWith("最初の1時間のバス事業者への支払額 NT$ "))
    }

    @Test
    fun disruption_aLineTheEstimateCannotSize_stillSaysItIsOut() {
        val state = LineDisruptionPresenter.present(line(), stops.take(1), operating = false, language = en)!!
        assertEquals(LineDisruptionCause.PAUSED, state.cause)
        assertEquals(emptyList<LineDisruptionEstimateRow>(), state.estimates)
    }

    @Test
    fun disruption_aCutBetweenStations_turnsBackAtBothEnds() {
        val km = 1_000L * TrackClosureBusBridgeAdvisor.UNITS_PER_METRE
        fun shuttle(vararg pairs: Pair<Int, Int>) =
            BusBridgeJourney(pairs.map { BusBridgeJourneyLeg(it.first, it.second, km) }, false, 600, 60)
        val whole = BusBridgeDrivenParts(listOf(shuttle(0 to 1, 1 to 2, 2 to 3, 3 to 2, 2 to 1, 1 to 0)), emptyList())
        val cut = BusBridgeDrivenParts(
            listOf(shuttle(0 to 1, 1 to 0), shuttle(2 to 3, 3 to 2)),
            listOf(BusBridgeLeg(1, 2), BusBridgeLeg(2, 1)),
        )
        val network = BusBridgeNetwork(
            lines = listOf(BusBridgeLine(7, "Harbour", listOf(1, 2, 3, 4), assignedTrains = 2, current = cut, open = whole)),
            stations = mapOf(1L to "A", 2L to "B", 3L to "C", 4L to "D"),
            hasClosure = true,
            waiting = mapOf(2L to listOf(BusBridgeWaitingGroup(7, 4, 50))),
            dailyTrips = mapOf(2L to 2_401L, 3L to 2_401L),
        )
        val state = LineDisruptionPresenter.present(network, 7, 0, "Harbour", LineDisruptionCause.NOT_RUNNING, en)!!
        val row = state.estimates.single()
        assertEquals("Harbour · B ↔ C", row.corridor)
        assertEquals(TurnbackCoverage.BOTH_ENDS, row.turnback)
        assertEquals(2L, row.trainsetsAssigned)
        assertEquals(2L, row.trainsetsNeeded)
        assertEquals(
            "Turn back at B · 1 of 1 trainsets · 2 round trips per hour\nTurn back at C · 1 of 1 trainsets · 2 round trips per hour",
            row.turnbackText,
        )
        // Only the far side left: one end.
        val farOnly = network.copy(
            lines = listOf(
                network.lines.single().copy(
                    current = BusBridgeDrivenParts(listOf(shuttle(2 to 3, 3 to 2)), listOf(BusBridgeLeg(0, 1), BusBridgeLeg(1, 2))),
                ),
            ),
        )
        val one = LineDisruptionPresenter.present(farOnly, 7, 0, "Harbour", LineDisruptionCause.NOT_RUNNING, en)!!
        assertEquals(TurnbackCoverage.ONE_END, one.estimates.single().turnback)
        // Another line's cut is not this line's card.
        assertNull(LineDisruptionPresenter.present(network, 8, 1, "Other", LineDisruptionCause.NOT_RUNNING, en))
    }

    // MARK: - Train diagram diagnostics

    // Three stops 3 km apart: 240 s a segment at 45 km/h, 30 s at the middle one, 510 s end to end.
    private val diagramStops = listOf(
        DiagramStopInput("A", 0, 0f, 0f),
        DiagramStopInput("B", 1, 3_000f, 0f),
        DiagramStopInput("C", 2, 6_000f, 0f),
    )
    private val now = 100_000L
    private val timeOfDay = (now - 86_400L).toDouble()

    private fun diagram(vararg trains: Pair<Float, DiagramDirection>): LineDiagram = LineDiagram(
        stations = listOf(DiagramStation("A", 0, 0f, true), DiagramStation("B", 1, 0.5f, true), DiagramStation("C", 2, 1f, true)),
        window = LineDiagramMath.window(timeOfDay),
        ticks = emptyList(),
        trips = emptyList(),
        liveTrains = trains.mapIndexed { i, (y, direction) -> DiagramLiveTrain(i + 1L, 0.25f, y, direction, true) },
        proportional = true,
        headwaySeconds = 600.0,
    )

    private fun report(
        d: LineDiagram,
        headwayMinutes: Long,
        language: AdvisorLanguage = en,
        inService: Boolean = true,
    ) = DiagramAnomalyPresenter.present(
        diagram = d, stops = diagramStops, headwayMinutes = headwayMinutes,
        speedKmh = LineDiagramMath.COMMUTER_KMH, inService = inService, nowSeconds = now,
        timeOfDaySeconds = timeOfDay, isRing = false, isFreight = false, region = null, language = language,
    )

    private val out = DiagramDirection.OUTBOUND
    private val back = DiagramDirection.INBOUND

    @Test
    fun diagram_runsAreReadFromPlaceAndDirection() {
        val segment = LineDiagramMath.segmentSeconds(LineDiagramMath.cumulativeDistances(diagramStops), 45.0)
        val runs = DiagramAnomalyPresenter.runs(diagram(0.75f to out, 0.25f to back), segment, now)
        assertEquals(2, runs.size)
        assertEquals(now - 390L, runs[0].departed)
        assertEquals(now + 120L, runs[0].arrives)
        // Inbound from C: 0.25 is three quarters of the way, as outbound 0.75.
        assertEquals(now - 390L, runs[1].departed)
        // Standing at an end is a layover, not a run; no heading, no run.
        val still = diagram().copy(
            liveTrains = listOf(
                DiagramLiveTrain(9, 0f, 0f, out, false),
                DiagramLiveTrain(8, 0f, 0.5f, null, true),
            ),
        )
        assertEquals(emptyList<DiagramAnomalyPresenter.Run>(), DiagramAnomalyPresenter.runs(still, segment, now))
    }

    @Test
    fun diagram_healthyLineShowsTheHealthyBadge() {
        val state = report(diagram(0.75f to out, 0.25f to out), headwayMinutes = 4)
        assertEquals(DiagramAnomalySummaryState.Status.HEALTHY, state.status)
        assertEquals(TimetableAnomalySeverity.NORMAL, state.severity)
        assertEquals(2, state.trainsChecked)
        assertEquals(0, state.anomalyCount)
        assertEquals("Normal", state.badge)
        assertEquals("運行正常", report(diagram(0.75f to out, 0.25f to out), 4, zh).badge)
    }

    @Test
    fun diagram_closedOrWithoutHeadway_isNoService() {
        val closed = report(diagram(0.75f to out, 0.7f to out), headwayMinutes = 10, inService = false)
        assertEquals(DiagramAnomalySummaryState.Status.NO_SERVICE, closed.status)
        assertEquals(emptyList<DiagramAnomalyPill>(), closed.pills)
        assertEquals(DiagramAnomalySummaryState.Status.NO_SERVICE, report(diagram(0.75f to out), headwayMinutes = 0).status)
    }

    @Test
    fun diagram_bunchingIsAWarningPill() {
        // 24 s apart on a 10-minute headway.
        val state = report(diagram(0.75f to out, 0.7f to out), headwayMinutes = 10)
        assertEquals(DiagramAnomalySummaryState.Status.ANOMALIES, state.status)
        assertEquals(listOf(DiagramAnomalyPillKind.BUNCHING), state.pills.map { it.kind })
        val pill = state.pills.single()
        assertEquals(1, pill.count)
        assertEquals(TimetableAnomalySeverity.WARNING, pill.severity)
        assertEquals(576L, pill.maxImpactSec)
        assertEquals(TimetableAnomalySeverity.WARNING, state.severity)
        assertEquals("Warning · #1 · #2", state.lines.single().title)
        assertEquals("Bunching. Departures were 576 s closer than scheduled.", state.lines.single().detail)
        assertEquals("Warning · 1", state.badge)
    }

    @Test
    fun diagram_bunchingSaysItInEachLanguage() {
        val d = diagram(0.75f to out, 0.7f to out)
        assertEquals("串車，實際發車間距比表定短 576 秒", report(d, 10, zh).lines.single().detail)
        assertEquals("団子運転。発車間隔が所定より576秒短縮", report(d, 10, ja).lines.single().detail)
        assertEquals("運行診斷", report(d, 10, zh).title)
        assertEquals("運行診断", report(d, 10, ja).title)
    }

    @Test
    fun diagram_aHoleInTheServiceIsAHeadwayGapPill() {
        // 462 s apart on a 3-minute headway: more than two headways, less than three.
        val state = report(diagram(0.95f to out, 0.05f to out), headwayMinutes = 3)
        assertEquals(listOf(DiagramAnomalyPillKind.HEADWAY_GAP), state.pills.map { it.kind })
        assertEquals(TimetableAnomalySeverity.ADVISORY, state.pills.single().severity)
        assertEquals(282L, state.pills.single().maxImpactSec)
        // Three headways or more: a warning.
        val gaps = DiagramAnomalyPresenter.gaps(
            listOf(
                DiagramAnomalyPresenter.Run(1, "#1", true, 0, 500),
                DiagramAnomalyPresenter.Run(2, "#2", true, 600, 1_100),
                DiagramAnomalyPresenter.Run(3, "#3", false, 0, 500),
            ),
            headway = 200,
        )
        assertEquals(listOf(2L to 400L), gaps.map { it.first.trainId to it.second })
        // Below the bunching rule's minimum headway, gaps are not judged either.
        assertEquals(emptyList<Pair<DiagramAnomalyPresenter.Run, Long>>(), DiagramAnomalyPresenter.gaps(
            listOf(DiagramAnomalyPresenter.Run(1, "#1", true, 0, 500), DiagramAnomalyPresenter.Run(2, "#2", true, 900, 1_400)),
            headway = 120,
        ))
    }

    @Test
    fun diagram_arrivingJustBeforeTheReturnDepartureIsATurnaroundSqueeze() {
        // Reaches C at 100,490; the cadence leaves C the other way at 100,500: 10 s of the 42 needed.
        val state = report(diagram(20f / 480f to out), headwayMinutes = 10)
        assertEquals(listOf(DiagramAnomalyPillKind.TURNAROUND), state.pills.map { it.kind })
        assertEquals(TimetableAnomalySeverity.ADVISORY, state.pills.single().severity)
        assertEquals(32L, state.pills.single().maxImpactSec)
        assertEquals("Terminal turnaround short by an estimated 32 s.", state.lines.single().detail)
        assertEquals("終點站折返時間估計不足 32 秒", report(diagram(20f / 480f to out), 10, zh).lines.single().detail)
        val run = DiagramAnomalyPresenter.Run(1, "#1", true, 0, 100_490)
        assertEquals(100_500L, DiagramAnomalyPresenter.nextOppositeDeparture(run, 600, now, timeOfDay))
        val inbound = run.copy(outbound = false)
        assertEquals(100_800L, DiagramAnomalyPresenter.nextOppositeDeparture(inbound, 600, now, timeOfDay))
    }

    @Test
    fun diagram_pillsGoWorstFirst() {
        // Bunched pair outbound (warning) beside a lone train inbound reaching A at 100,190,
        // ten seconds before the cadence leaves A at 100,200 (advisory).
        val state = report(diagram(0.75f to out, 0.7f to out, (1f - (0.5f + 50f / 480f)) to back), headwayMinutes = 10)
        val kinds = state.pills.map { it.kind }
        assertEquals(listOf(DiagramAnomalyPillKind.BUNCHING, DiagramAnomalyPillKind.TURNAROUND), kinds)
        assertEquals(TimetableAnomalySeverity.WARNING, state.severity)
        assertTrue(state.pills.zipWithNext().all { (a, b) -> a.severity >= b.severity })
        assertNotEquals(0, state.anomalyCount)
        assertTrue(state.lines.size <= DiagramAnomalyPresenter.MAX_LINES)
    }
}
