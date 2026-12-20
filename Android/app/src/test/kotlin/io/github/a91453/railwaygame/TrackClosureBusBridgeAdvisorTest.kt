package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Decision 1720: the bus bridge and turnback estimates, as iOS
 * `TrackClosureBusBridgeAdvisorTests` and `TaiwanRailDisasterBusBridgeTests`
 * pin them (decisions 1564, 1631, 1655).
 */
class TrackClosureBusBridgeAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    // Stations A, B, C, D = 1, 2, 3, 4 on line 10 "Local"; each leg 1 km.
    private val stations = mapOf(1L to "A", 2L to "B", 3L to "C", 4L to "D")
    private val km = 1_000L * TrackClosureBusBridgeAdvisor.UNITS_PER_METRE

    private fun legs(vararg pairs: Pair<Int, Int>) = pairs.map { BusBridgeJourneyLeg(it.first, it.second, km) }

    private fun shuttle(vararg pairs: Pair<Int, Int>) = BusBridgeJourney(legs(*pairs), false, 600, 60)

    /** With every closure open: one round trip A–D and back. */
    private val whole = BusBridgeDrivenParts(
        listOf(shuttle(0 to 1, 1 to 2, 2 to 3, 3 to 2, 2 to 1, 1 to 0)),
        emptyList(),
    )

    private fun line(
        current: BusBridgeDrivenParts? = whole,
        trains: Int = 0,
        highSpeed: Boolean = false,
        freight: Boolean = false,
        ring: Boolean = false,
        stops: List<Long> = listOf(1, 2, 3, 4),
        open: BusBridgeDrivenParts? = whole,
    ) = BusBridgeLine(
        id = 10, name = "Local", stops = stops, isFreight = freight, isHighSpeed = highSpeed, isRing = ring,
        assignedTrains = trains, current = current, open = open, peakHeadway = null,
    )

    private fun network(
        vararg lines: BusBridgeLine,
        closure: Boolean = false,
        taiwan: Boolean = false,
        waiting: Map<Long, List<BusBridgeWaitingGroup>> = emptyMap(),
        daily: Map<Long, Long> = stations.keys.associateWith { 2_401L },
        names: Map<Long, String> = stations,
    ) = BusBridgeNetwork(lines.toList(), names, closure, waiting, daily, taiwan)

    /** B–C closed: A–B and C–D shuttles survive. */
    private val cutBC = BusBridgeDrivenParts(
        listOf(shuttle(0 to 1, 1 to 0), shuttle(2 to 3, 3 to 2)),
        listOf(BusBridgeLeg(1, 2), BusBridgeLeg(2, 1)),
    )

    @Test
    fun everyPinnedAuditCaseMatchesIos() {
        assertEquals(16, BusBridgeSpec.standardAuditCases.size)
        assertEquals(emptyList<String>(), BusBridgeEngine.auditStandardCases())
        for (case in BusBridgeSpec.standardAuditCases) assertEquals(case.expected, BusBridgeEngine.format(case))
    }

    @Test
    fun hiddenWithoutPassengerLines() {
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(), en))
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(line(freight = true)), en))
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(line(current = cutBC, freight = true), closure = true), en))
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(line(stops = listOf(1))), en))
    }

    @Test
    fun drillUsesFenglinYuliAndFirstHourCharter() {
        val advisor = TrackClosureBusBridgeAdvisor.advise(network(line(), taiwan = true), zh)!!
        assertTrue(advisor.isDrill)
        val example = advisor.estimates.single()
        assertEquals("台鐵 · 鳳林 ↔ 玉里", example.corridor)
        assertEquals(8L, example.bridge.fleet.requiredBuses)
        assertEquals(168L, example.bridge.fleet.hourlyCapacityPax)
        assertEquals(BusBridgeGuidance.BUS_BRIDGE_ONLY, example.bridge.guidance)
        assertEquals(77L, example.bridge.afterDrainMin)
        assertEquals(4L, example.turnback!!.north.trainsetsAssigned)
        assertEquals(6L, example.turnback.south!!.trainsetsAssigned)
        assertEquals(2L, example.turnback.spareTrainsets)
        // 8 emergency dispatches and 8 one-way trips of 48.4 km.
        assertEquals(87_488L, example.settlement.payableNtd)
        assertEquals(0L, example.settlement.passengerExtraFareNtd)
        assertEquals("首小時客運業者結算 NT$ 87,488 · 持票旅客免補差額", example.settlementText(zh))
        assertEquals("鳳林 折返 · 分配 4 組，需 4 組 · 每小時 2 對\n玉里 折返 · 分配 6 組，需 6 組 · 每小時 2 對", example.turnbackText(zh))
        assertEquals("Taiwan Railway · Fenglin ↔ Yuli", TrackClosureBusBridgeAdvisor.advise(network(line(), taiwan = true), en)!!.estimates[0].corridor)
        assertEquals("台鉄 · 鳳林 ↔ 玉里", TrackClosureBusBridgeAdvisor.advise(network(line(), taiwan = true), ja)!!.estimates[0].corridor)
    }

    @Test
    fun highSpeedDrillUsesShortFleetAndProportionalAllocation() {
        val example = TrackClosureBusBridgeAdvisor.advise(network(line(highSpeed = true), taiwan = true), en)!!.estimates.single()
        assertTrue(example.corridor.contains("Miaoli ↔ Taichung"))
        assertEquals("Taiwan High Speed Rail · Miaoli ↔ Taichung", example.corridor)
        assertTrue(example.guidanceText(zh).contains("台鐵自強號"))
        assertEquals(22L, example.bridge.fleet.requiredBuses)
        assertEquals(12L, example.bridge.fleet.dispatchedBuses)
        assertEquals(10L, example.bridge.fleet.shortfallBuses)
        assertEquals(BusBridgeGuidance.REROUTE_VIA_OTHER_TRUNK, example.bridge.guidance)
        assertEquals(9L, example.turnback!!.north.trainsetsAssigned)
        assertEquals(13L, example.turnback.south!!.trainsetsAssigned)
        assertEquals(4L, example.turnback.north.pairsPerHour)
        assertEquals(5L, example.turnback.south.pairsPerHour)
        assertEquals(
            "Coaches required 22 · Available to dispatch 12 · 252 seats per hour each way",
            example.fleetText(en),
        )
        assertEquals("必要なバス 22台・配車可能 12台・片道毎時 252席", example.fleetText(ja))
        assertEquals(
            "Waiting 3,000 · Arriving per hour 2,400\nDirect some passengers to Taiwan Railway express trains. Queue clears in 399 min.",
            example.guidanceText(en),
        )
    }

    @Test
    fun nonTaiwanMapsUseTheNetworksOwnSectionAndNeutralTrunkReroute() {
        val local = TrackClosureBusBridgeAdvisor.advise(network(line()), zh)!!
        assertTrue(local.isDrill)
        assertEquals("Local · B ↔ C", local.estimates.single().corridor)
        for ((language, advice) in listOf(en to "parallel trunk express trains", zh to "替代幹線列車", ja to "代替の幹線特急列車")) {
            val estimate = TrackClosureBusBridgeAdvisor.advise(network(line(highSpeed = true)), language)!!.estimates.single()
            assertEquals("Local · B ↔ C", estimate.corridor)
            val guidance = estimate.guidanceText(language)
            assertTrue(guidance, guidance.contains(advice))
            for (word in listOf("Taiwan Railway", "台鐵", "台鉄")) assertFalse(guidance.contains(word))
        }
        // A two-stop line takes its only section; with no station names, neutral words.
        val short = TrackClosureBusBridgeAdvisor.advise(network(line(stops = listOf(1, 2))), en)!!
        assertEquals("Local · A ↔ B", short.estimates.single().corridor)
        val unnamed = TrackClosureBusBridgeAdvisor.advise(network(line(), names = emptyMap()), en)!!
        assertEquals("Trunk rail sample · Station A ↔ Station B", unnamed.estimates.single().corridor)
        val unnamedHsr = TrackClosureBusBridgeAdvisor.advise(network(line(highSpeed = true), names = emptyMap()), ja)!!
        assertEquals("高速鉄道の試算例 · A駅 ↔ B駅", unnamedHsr.estimates.single().corridor)
    }

    @Test
    fun taiwanMapNeedsBothTheBoundsAndTheCountry() {
        assertTrue(TrackClosureBusBridgeAdvisor.isTaiwanMap(250_478_000, 1_215_170_000, "TW"))
        assertFalse(TrackClosureBusBridgeAdvisor.isTaiwanMap(222_820_000, 1_141_585_000, "TW"))
        assertFalse(TrackClosureBusBridgeAdvisor.isTaiwanMap(250_478_000, 1_215_170_000, "JP"))
        assertFalse(TrackClosureBusBridgeAdvisor.isTaiwanMap(null, 1_215_170_000, "TW"))
        assertTrue(TrackClosureBusBridgeAdvisor.isTaiwanMap(215_000_000, 1_225_000_000, "TW"))
        assertFalse(TrackClosureBusBridgeAdvisor.isTaiwanMap(265_000_001, 1_200_000_000, "TW"))
    }

    @Test
    fun closureUsesRealGapDemandAndAssignedTrains() {
        val waiting = mapOf(
            2L to listOf(
                BusBridgeWaitingGroup(10, 3, 30), BusBridgeWaitingGroup(10, 4, 20),
                BusBridgeWaitingGroup(10, 1, 99), BusBridgeWaitingGroup(11, 4, 500),
            ),
            3L to listOf(BusBridgeWaitingGroup(10, 1, 40), BusBridgeWaitingGroup(10, 2, 30), BusBridgeWaitingGroup(10, 4, 77)),
        )
        val net = network(line(current = cutBC, trains = 2), closure = true, waiting = waiting)
        val advisor = TrackClosureBusBridgeAdvisor.advise(net, en)!!
        assertFalse(advisor.isDrill)
        val estimate = advisor.estimates.single()
        assertEquals("line-10-1", estimate.id)
        assertEquals("Local · B ↔ C", estimate.corridor)
        assertEquals(101L, estimate.request.arrivalRatePerHour)
        assertEquals(70L, estimate.request.strandedPax)
        assertEquals(100L, estimate.request.outboundSec)
        assertEquals(2L, estimate.bridge.fleet.requiredBuses)
        assertEquals(252L, estimate.bridge.fleet.hourlyCapacityPax)
        val turnback = estimate.turnback!!
        assertTrue(turnback.blockedCorridorGuard)
        assertEquals(1L, turnback.north.trainsetsAssigned)
        assertEquals(1L, turnback.south!!.trainsetsAssigned)
        assertEquals(0L, turnback.spareTrainsets)
        assertEquals(2L, estimate.settlement.totalBuses)
        assertEquals(18_000L, estimate.settlement.baseNtd)
        assertEquals(480L, estimate.settlement.mileageNtd)
        assertEquals(0L, estimate.settlement.passengerExtraFareNtd)
        assertEquals(
            "Waiting 70 · Arriving per hour 101\nDirect passengers to the replacement buses. Queue clears in 28 min.",
            estimate.guidanceText(en),
        )
        assertEquals(
            "Waiting 70 · Arriving per hour 101\n代行バスに案内します。 約28分で待ち列が解消する見込みです。",
            estimate.guidanceText(ja),
        )
        assertEquals(
            "Turn back at B · 1 of 1 trainsets · 2 round trips per hour\nTurn back at C · 1 of 1 trainsets · 2 round trips per hour",
            estimate.turnbackText(en),
        )
        assertEquals("Bで折り返し・1編成のうち1編成を配分・毎時2往復\nCで折り返し・1編成のうち1編成を配分・毎時2往復", estimate.turnbackText(ja))
        assertEquals(advisor, TrackClosureBusBridgeAdvisor.advise(net, en))
        // Opened again: the drill.
        assertEquals(true, TrackClosureBusBridgeAdvisor.advise(network(line(trains = 2)), en)!!.isDrill)
    }

    @Test
    fun peakHeadwaySetsTheScheduledPairs() {
        val net = network(line(current = cutBC, trains = 9).copy(peakHeadway = 10), closure = true)
        val estimate = TrackClosureBusBridgeAdvisor.advise(net, en)!!.estimates.single()
        // 60 / 10 = 6 pairs an hour; a 600 s cycle needs ceil(600 * 6 / 3600) = 1 set a side.
        assertEquals(6L, estimate.turnback!!.north.pairsPerHour)
        // A headway of 0 counts as 1: 60 pairs asked, 10 sets a side needed, 9 shared 4 and 5.
        val dense = network(line(current = cutBC, trains = 9).copy(peakHeadway = 0), closure = true)
        val denseTurnback = TrackClosureBusBridgeAdvisor.advise(dense, en)!!.estimates.single().turnback!!
        assertEquals(10L, denseTurnback.north.trainsetsNeeded)
        assertEquals(4L, denseTurnback.north.trainsetsAssigned)
        assertEquals(5L, denseTurnback.south!!.trainsetsAssigned)
        assertEquals(24L, denseTurnback.north.pairsPerHour)
        assertEquals(30L, denseTurnback.south.pairsPerHour)
        val hsr = network(line(current = cutBC, trains = 9, highSpeed = true), closure = true)
        val hsrEstimate = TrackClosureBusBridgeAdvisor.advise(hsr, en)!!.estimates.single()
        assertEquals(6L, hsrEstimate.turnback!!.north.pairsPerHour)
        assertEquals(BusBridgeRailOperator.THSR, hsrEstimate.request.railOperator)
        assertEquals(300L, hsrEstimate.request.targetHeadwaySec)
        assertEquals(12L, hsrEstimate.request.availableBuses)
    }

    @Test
    fun adjacentCutsCombineAndOnlySurvivingSideGetsTrain() {
        val cutABC = BusBridgeDrivenParts(
            listOf(shuttle(2 to 3, 3 to 2)),
            listOf(BusBridgeLeg(0, 1), BusBridgeLeg(1, 0), BusBridgeLeg(1, 2), BusBridgeLeg(2, 1)),
        )
        val estimate = TrackClosureBusBridgeAdvisor.advise(network(line(current = cutABC, trains = 1), closure = true), en)!!
            .estimates.single()
        assertEquals("Local · A ↔ C", estimate.corridor)
        assertEquals(2_000L / 10, estimate.request.outboundSec)
        assertEquals("C", estimate.firstStation)
        assertNull(estimate.secondStation)
        assertEquals(1L, estimate.turnback!!.north.trainsetsAssigned)
        assertNull(estimate.turnback.south)
        val cutAll = BusBridgeDrivenParts(
            emptyList(),
            listOf(0 to 1, 1 to 0, 1 to 2, 2 to 1, 2 to 3, 3 to 2).map { BusBridgeLeg(it.first, it.second) },
        )
        val whole = TrackClosureBusBridgeAdvisor.advise(network(line(current = cutAll, trains = 1), closure = true), en)!!
            .estimates.single()
        assertEquals("Local · A ↔ D", whole.corridor)
        assertNull(whole.turnback)
        assertEquals("No section is available for a return trip.", whole.turnbackText(en))
        assertEquals("折り返し運転ができる区間はありません。", whole.turnbackText(ja))
    }

    @Test
    fun separateCutsAreSeparateEstimates() {
        val cutTwice = BusBridgeDrivenParts(
            listOf(shuttle(1 to 2, 2 to 1)),
            listOf(BusBridgeLeg(0, 1), BusBridgeLeg(1, 0), BusBridgeLeg(2, 3), BusBridgeLeg(3, 2)),
        )
        val advisor = TrackClosureBusBridgeAdvisor.advise(network(line(current = cutTwice, trains = 2), closure = true), en)!!
        assertEquals(listOf("Local · A ↔ B", "Local · C ↔ D"), advisor.estimates.map { it.corridor })
        assertEquals(listOf("line-10-0", "line-10-2"), advisor.estimates.map { it.id })
    }

    @Test
    fun unusedClosureDoesNotTriggerDrillOrInventInterruption() {
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(line(), closure = true), en))
        // Legs already broken with every closure open are not the closure's.
        val alreadyBroken = BusBridgeDrivenParts(whole.journeys, listOf(BusBridgeLeg(1, 2)))
        assertNull(
            TrackClosureBusBridgeAdvisor.advise(
                network(line(current = alreadyBroken, open = BusBridgeDrivenParts(emptyList(), listOf(BusBridgeLeg(1, 2)))), closure = true),
                en,
            ),
        )
    }

    @Test
    fun heavyDemandCanOutrunCoachesEvenAfterTicketSalesStop() {
        val daily = stations.keys.associateWith { 2_401L } + (3L to 24_000L)
        val net = network(line(current = cutBC), closure = true, daily = daily)
        val estimate = TrackClosureBusBridgeAdvisor.advise(net, en)!!.estimates.single()
        assertEquals(BusBridgeGuidance.SUSPEND_ORIGIN_TICKETING, estimate.bridge.guidance)
        assertEquals(-48L, estimate.bridge.afterNetDrainPerHour)
        assertNull(estimate.bridge.afterDrainMin)
        assertTrue(estimate.guidanceText(zh).contains("仍無法疏運完畢"))
        assertTrue(estimate.guidanceText(en).endsWith("Pause ticket sales into the closed section. The queue will not clear."))
    }

    @Test
    fun aRingCountsOnlyRidersBetweenTheTwoEndpoints() {
        val ringOpen = BusBridgeDrivenParts(
            listOf(BusBridgeJourney(legs(0 to 1, 1 to 2, 2 to 0), true, 900, 60)),
            emptyList(),
        )
        val ringCut = BusBridgeDrivenParts(emptyList(), listOf(BusBridgeLeg(1, 2)))
        val waiting = mapOf(2L to listOf(BusBridgeWaitingGroup(10, 3, 12), BusBridgeWaitingGroup(10, 1, 400)))
        val ring = line(current = ringCut, open = ringOpen, ring = true, stops = listOf(1, 2, 3))
        val estimate = TrackClosureBusBridgeAdvisor.advise(network(ring, closure = true, waiting = waiting), en)!!.estimates.single()
        assertEquals("Local · B ↔ C", estimate.corridor)
        assertEquals(12L, estimate.request.strandedPax)
        assertNull(estimate.turnback)
    }

    @Test
    fun anOverflowingQueueOrAMissingStationDropsTheEstimate() {
        val huge = mapOf(2L to listOf(BusBridgeWaitingGroup(10, 3, 999_999), BusBridgeWaitingGroup(10, 4, 2)))
        assertNull(TrackClosureBusBridgeAdvisor.advise(network(line(current = cutBC), closure = true, waiting = huge), en))
        assertNull(
            TrackClosureBusBridgeAdvisor.advise(network(line(current = cutBC), closure = true, names = stations - 3L), en),
        )
    }

    @Test
    fun trilingualCopyInBothModes() {
        for (closed in listOf(false, true)) {
            val net = if (closed) network(line(current = cutBC), closure = true) else network(line())
            val titles = mutableSetOf<String>()
            for (language in AdvisorLanguage.values()) {
                val advisor = TrackClosureBusBridgeAdvisor.advise(net, language)!!
                assertEquals(!closed, advisor.isDrill)
                val estimate = advisor.estimates.first()
                titles.add(advisor.title(language))
                val texts = listOf(
                    advisor.title(language), advisor.note(language), estimate.corridor, estimate.fleetText(language),
                    estimate.guidanceText(language), estimate.turnbackText(language), estimate.settlementText(language),
                )
                for (text in texts) {
                    assertTrue(text.isNotEmpty())
                    assertFalse(text.contains("{0}"))
                }
                if (language == ja) assertTrue(estimate.turnbackText(language).contains("折り返し"))
            }
            assertEquals(3, titles.size)
        }
    }

    @Test
    fun theEngineRefusesBadInputsRatherThanClamping() {
        val good = (BusBridgeSpec.standardAuditCases.first { it.id == "C03" }.input as BusBridgeAuditInput.Bridge).request
        fun refused(request: BusBridgeRequest): String = try {
            BusBridgeEngine.evaluate(request)
            fail("accepted $request")
            ""
        } catch (error: BusBridgeError) {
            error.auditText
        }
        assertEquals("invalidIdentifier", refused(good.copy(corridorId = "Fenglin")))
        assertEquals("invalidIdentifier", refused(good.copy(corridorId = "")))
        assertEquals("invalidIdentifier", refused(good.copy(corridorId = "a".repeat(33))))
        assertNotNull(BusBridgeEngine.evaluate(good.copy(corridorId = "a".repeat(32))))
        assertEquals("outOfRange field=outboundSec", refused(good.copy(outboundSec = 0)))
        assertEquals("outOfRange field=busCapacityPax", refused(good.copy(busCapacityPax = 61)))
        assertEquals("outOfRange field=availableBuses", refused(good.copy(availableBuses = 10_001)))
        assertEquals("outOfRange field=arrivalRatePerHour", refused(good.copy(arrivalRatePerHour = 1_000_001)))
        assertEquals("spareSeatsWithoutAlternate", refused(good.copy(alternateSparePaxPerHour = 1)))

        val turnback = (BusBridgeSpec.standardAuditCases.first { it.id == "C04" }.input as BusBridgeAuditInput.Turnback).request
        val noTrack = BusBridgeAuditCase("X", BusBridgeAuditInput.Turnback(turnback.copy(north = turnback.north.copy(turnbackTracks = 0))), "")
        assertEquals("X turnback corridor=fenglin-yuli rejected=noTurnbackTrack station=鳳林", BusBridgeEngine.format(noTrack))
        val longName = turnback.copy(north = turnback.north.copy(station = "站".repeat(17)))
        assertTrue(BusBridgeEngine.format(BusBridgeAuditCase("Y", BusBridgeAuditInput.Turnback(longName), "")).endsWith("rejected=invalidIdentifier"))
        val inside = turnback.copy(north = turnback.north.copy(chainageMeters = 39_201))
        assertTrue(BusBridgeEngine.format(BusBridgeAuditCase("Z", BusBridgeAuditInput.Turnback(inside), "")).endsWith("station=鳳林"))

        val settlement = BusBridgeSettlementRequest("a", listOf(BusBridgeOperatorShare("x", 1)), 1, 1, 1, false, 0)
        fun settleRefused(request: BusBridgeSettlementRequest) =
            BusBridgeEngine.format(BusBridgeAuditCase("S", BusBridgeAuditInput.Settlement(request), "")).substringAfter("rejected=")
        assertEquals("noOperators", settleRefused(settlement.copy(operators = emptyList())))
        assertEquals("duplicateOperator", settleRefused(settlement.copy(operators = listOf(BusBridgeOperatorShare("x", 1), BusBridgeOperatorShare("x", 2)))))
        assertEquals("outOfRange field=buses", settleRefused(settlement.copy(operators = listOf(BusBridgeOperatorShare("x", 0)))))
        assertEquals(
            "outOfRange field=totalBuses",
            settleRefused(settlement.copy(operators = listOf(BusBridgeOperatorShare("x", 6_000), BusBridgeOperatorShare("y", 5_000)))),
        )
    }

    @Test
    fun theSettlementSplitKeepsEveryDollar() {
        val shares = listOf(BusBridgeOperatorShare("a", 3), BusBridgeOperatorShare("b", 3), BusBridgeOperatorShare("c", 1))
        val result = BusBridgeEngine.settle(BusBridgeSettlementRequest("split", shares, 7, 1_001, 30_000, true, 0))
        assertEquals(result.payableNtd, result.split.sumOf { it.payableNtd })
        // 7 buses: base ceil(42,000 * 1.5) = 63,000; mileage ceil(7 * 1,001 * 40 / 1,000) = 281;
        // overtime ceil(1,200 s * 7 * 300 / 3,600) = 700.
        assertEquals(63_000L, result.baseNtd)
        assertEquals(281L, result.mileageNtd)
        assertEquals(700L, result.overtimeNtd)
        assertEquals(63_981L, result.payableNtd)
        assertEquals(listOf(27_421L, 27_420L, 9_140L), result.split.map { it.payableNtd })
        // The largest inputs stay exact in 64 bits.
        val big = BusBridgeEngine.settle(
            BusBridgeSettlementRequest("big", listOf(BusBridgeOperatorShare("a", 10_000)), 1_000_000, 1_000_000, 1_000_000, true, 0),
        )
        assertEquals(40_000_000_000L, big.mileageNtd)
    }

    @Test
    fun drainMinutesAndCeilingDivision() {
        assertEquals(0L, BusBridgeEngine.drainMinutes(0, 0))
        assertNull(BusBridgeEngine.drainMinutes(1, 0))
        assertNull(BusBridgeEngine.drainMinutes(0, -1))
        assertEquals(1L, BusBridgeEngine.drainMinutes(1, 60))
        assertEquals(2L, BusBridgeEngine.drainMinutes(2, 61))
        assertEquals(0L, BusBridgeEngine.ceilDiv(0, 7))
        assertEquals(1L, BusBridgeEngine.ceilDiv(7, 7))
        assertEquals(2L, BusBridgeEngine.ceilDiv(8, 7))
    }

    @Test
    fun gapsSkipReturnLegsOnALineAndMergeOnlyForward() {
        val open = BusBridgeDrivenParts(listOf(shuttle(0 to 1, 1 to 2, 2 to 3, 3 to 2, 2 to 1, 1 to 0)), emptyList())
        // Only the return leg reported broken still cuts the line (parallel tracks are one-way).
        val returnOnly = BusBridgeDrivenParts(emptyList(), listOf(BusBridgeLeg(2, 1)))
        assertEquals(
            listOf(TrackClosureBusBridgeAdvisor.Gap(1, 2, 1_000)),
            TrackClosureBusBridgeAdvisor.gaps(open, returnOnly, ring = false),
        )
        val tiny = BusBridgeDrivenParts(listOf(BusBridgeJourney(listOf(BusBridgeJourneyLeg(0, 1, 10)), false, 60, 0)), emptyList())
        assertEquals(1L, TrackClosureBusBridgeAdvisor.gaps(tiny, BusBridgeDrivenParts(emptyList(), listOf(BusBridgeLeg(0, 1))), false).single().metres)
    }
}
