package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.TaiwanEastSouthInterlockingRegistry as Registry

/**
 * Decision 2098 (Android port of iOS decision 1510): the east coast corridor's
 * interlocking, siding, priority and meet-shift rules
 * (`TaiwanEastSouthInterlockingSpec.kt` and `TaiwanEastSouthInterlockingEngine.kt`),
 * with full unit assertions and direct cross-platform parity checks against the
 * Swift sources and `docs/decisions/1510.md`.
 */
class TaiwanEastSouthInterlockingEngineTest {

    /**
     * The sixteen outputs exactly as decision 1510's table and the audit tool
     * (`tools/taiwan-rail/east_south_interlocking_audit.py`) hold them.
     */
    private val pythonOutputs: Map<String, String> = mapOf(
        "C01" to "OK",
        "C02" to "sidingLengthExceeded(東竹,EMU3000北上,need=250000,have=220000)",
        "C03" to "OK",
        "C04" to "singleTrackOpposingOverlap(知本-太麻里,區間車往枋寮,莒光往臺東,overlap=280)",
        "C05" to "sameDirectionHeadwayViolation(光復-瑞穗,區間車南下,太魯閣南下,gap=-144)",
        "C06" to "overtakeAt station=瑞穗 hold=396",
        "C07" to "shiftMeetNorth meet=池上 score=2160 keep=2400 north=2160 south=5358",
        "C08" to "keepOriginalMeet meet=關山 score=300 keep=300 north=1320 south=3258",
        "C09" to "terminalThroatOccupiedByIdleTrain(臺東,idle=區間車終到臺東,blocked=自強往枋寮,clearTo=depotSection@臺東)",
        "C10" to "OK",
        "C11" to "stationCapacityExceeded(富里,at=46348,trains=3,tracks=2)",
        "C12" to "blockedNoPassingSiding meet=none score=none keep=blocked north=blocked south=blocked",
        "C13" to "keepOriginalMeet meet=關山 score=1320 keep=1320 north=1320 south=4278",
        "C14" to "shiftMeetNorth meet=池上 score=1320 keep=1325 north=1320 south=4283",
        "C15" to "OK",
        "C16" to "OK",
    )

    // Topology

    @Test
    fun corridorTopologyIsComplete() {
        val nodes = Registry.nodes
        assertTrue(nodes.size >= 14)
        assertEquals((0 until nodes.size).toList(), nodes.map { it.index })
        assertEquals(nodes.size, nodes.map { it.name }.toSet().size)
        val required = listOf(
            "花蓮", "吉安", "壽豐", "鳳林", "光復", "瑞穗", "玉里", "東竹", "富里", "池上", "關山", "鹿野",
            "臺東", "康樂", "知本", "太麻里", "金崙", "大武", "古莊號誌", "中央號誌", "枋山", "枋寮",
        )
        assertEquals(required, nodes.map { it.name }.filter { it in required })
        assertEquals(nodes.size - 1, Registry.segments.size)
        for ((index, segment) in Registry.segments.withIndex()) {
            assertEquals(nodes[index].name, segment.from)
            assertEquals(nodes[index + 1].name, segment.to)
            assertTrue(segment.localRunSec > 0)
        }
        val doubles = Registry.segments
            .filter { it.kind == EastSouthTrackKind.DOUBLE_TRACK }
            .map { "${it.from}-${it.to}" }
        assertEquals(listOf("花蓮-吉安", "古莊號誌-中央號誌"), doubles)
        assertEquals(listOf("花蓮", "玉里", "臺東", "枋寮"), nodes.filter { it.isTerminalClearanceStation }.map { it.name })
        for (node in nodes) {
            assertEquals(node.name, node.isTerminalClearanceStation, node.clearanceTarget != EastSouthClearanceTarget.NONE)
            if (node.sidingTracks == 0) {
                assertEquals(node.name, 0, node.sidingEffectiveLengthMM)
            } else {
                assertTrue(node.name, node.sidingEffectiveLengthMM in 200_000..360_000)
            }
        }
        assertEquals(12, Registry.scenarios.size)
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Registry.standardCases.map { it.id })
    }

    @Test
    fun constantsCarryTheirSources() {
        assertEquals(180, Registry.headwayBufferSec)
        assertEquals(60, Registry.opposingClearanceSec)
        assertEquals(10_000, Registry.berthSafetyMarginMM)
        assertEquals(2, Registry.minimumMeetTracks)
        assertEquals(100, Registry.percentDenominator)
        val exact = Registry.constants.filter { it.source == EastSouthValueSource.EXACT_MATH }.map { it.name }
        assertEquals(listOf("minimumMeetTracks", "percentDenominator"), exact)
        assertEquals(listOf(4, 3, 2, 1), Registry.tiers.map { it.weight })
        assertEquals(EastSouthTier.entries, Registry.tiers.map { it.tier })
        for (consist in Registry.consists) {
            assertEquals(consist.id, consist.cars * Registry.nominalCarLengthMM, consist.lengthMM)
        }
        assertEquals(240_000, Registry.consist(id = "emu3000x12")?.lengthMM)
        assertEquals(160_000, Registry.consist(id = "temu2000x8")?.lengthMM)
        assertEquals(100_000, Registry.consist(id = "localx5")?.lengthMM)
    }

    @Test
    fun runPercentRoundsUp() {
        assertEquals(480, EastSouthInterlockingMath.runSec(localRunSec = 600, tier = EastSouthTier.EXPRESS_TILT))
        assertEquals(481, EastSouthInterlockingMath.runSec(localRunSec = 601, tier = EastSouthTier.EXPRESS_TILT))
        assertEquals(648, EastSouthInterlockingMath.runSec(localRunSec = 720, tier = EastSouthTier.SEMI_EXPRESS))
        assertEquals(721, EastSouthInterlockingMath.runSec(localRunSec = 721, tier = EastSouthTier.LOCAL))
    }

    // Interlocking

    private fun run(
        train: String,
        consist: String,
        stops: List<Triple<String, Int, Int>>,
        siding: Set<String> = emptySet(),
        ended: Boolean = false,
        cleared: Boolean = false,
    ): EastSouthRun = EastSouthRun(
        train = train,
        consist = consist,
        stops = stops.map { (node, arr, dep) ->
            EastSouthStop(
                node = node,
                arrSec = arr,
                depSec = dep,
                track = if (node in siding) EastSouthTrackUse.SIDING else EastSouthTrackUse.MAIN,
            )
        },
        isServiceEnded = ended,
        clearedToStabling = cleared,
    )

    private fun rendered(runs: List<EastSouthRun>, topology: EastSouthTopology = EastSouthTopology.registry): String =
        EastSouthInterlockingMath.render(EastSouthInterlockingValidator.validate(runs = runs, topology = topology))

    @Test
    fun singleTrackOverlapIsBlockedWhereDoubleTrackIsNot() {
        val single = listOf(
            run("A", "localx5", listOf(Triple("知本", 40_000, 40_000), Triple("太麻里", 40_720, 40_720))),
            run("B", "chukuangx9", listOf(Triple("太麻里", 40_500, 40_500), Triple("知本", 41_148, 41_148))),
        )
        assertEquals("singleTrackOpposingOverlap(知本-太麻里,A,B,overlap=280)", rendered(single))
        val hualien = listOf(
            run("A", "localx5", listOf(Triple("花蓮", 40_000, 40_000), Triple("吉安", 40_720, 40_720))),
            run("B", "chukuangx9", listOf(Triple("吉安", 40_500, 40_500), Triple("花蓮", 41_148, 41_148))),
        )
        assertEquals("OK", rendered(hualien))
        val signalPosts = listOf(
            run("A", "localx5", listOf(Triple("古莊號誌", 40_000, 40_000), Triple("中央號誌", 40_720, 40_720))),
            run("B", "chukuangx9", listOf(Triple("中央號誌", 40_500, 40_500), Triple("古莊號誌", 41_148, 41_148))),
        )
        assertEquals("OK", rendered(signalPosts))
    }

    @Test
    fun opposingClearanceIsHalfOpen() {
        fun pair(entry: Int) = listOf(
            run("A", "localx5", listOf(Triple("知本", 40_000, 40_000), Triple("太麻里", 40_720, 40_720))),
            run("B", "chukuangx9", listOf(Triple("太麻里", entry, entry), Triple("知本", entry + 648, entry + 648))),
        )
        assertEquals("singleTrackOpposingOverlap(知本-太麻里,A,B,overlap=1)", rendered(pair(40_779)))
        assertEquals("OK", rendered(pair(40_780)))
    }

    @Test
    fun sameDirectionHeadwayBoundary() {
        fun pair(gap: Int) = listOf(
            run("L", "localx5", listOf(Triple("光復", 32_400, 32_400), Triple("瑞穗", 33_720, 33_720))),
            run("F", "localx5", listOf(Triple("光復", 32_400 + gap, 32_400 + gap), Triple("瑞穗", 33_720 + gap, 33_720 + gap))),
        )
        assertEquals("sameDirectionHeadwayViolation(光復-瑞穗,L,F,gap=179)", rendered(pair(179)))
        assertEquals("OK", rendered(pair(180)))
    }

    @Test
    fun emu3000SidingLengthBoundaryKeepsTheTenMetreMargin() {
        fun topology(sidingMM: Int): EastSouthTopology {
            val nodes = Registry.nodes.map { node ->
                if (node.name != "東竹") node else node.copy(sidingEffectiveLengthMM = sidingMM)
            }
            return EastSouthTopology(nodes = nodes, segments = Registry.segments)
        }
        val runs = listOf(
            run("E", "emu3000x12", listOf(Triple("富里", 30_600, 30_600), Triple("東竹", 31_032, 31_300)), siding = setOf("東竹")),
        )
        assertEquals("OK", rendered(runs, topology = topology(sidingMM = 250_000)))
        assertEquals("sidingLengthExceeded(東竹,E,need=250000,have=249999)", rendered(runs, topology = topology(sidingMM = 249_999)))
        assertEquals("sidingLengthExceeded(東竹,E,need=250000,have=220000)", rendered(runs))
        val eightCar = listOf(
            run("P", "temu2000x8", listOf(Triple("富里", 30_600, 30_600), Triple("東竹", 31_032, 31_300)), siding = setOf("東竹")),
        )
        assertEquals("OK", rendered(eightCar))
    }

    @Test
    fun idleTrainMustClearTheTerminalThroat() {
        val idle = run("收班", "localx5", listOf(Triple("鹿野", 60_000, 60_000), Triple("臺東", 61_080, 61_380)), ended = true)
        val next = run("下一班", "emu3000x12", listOf(Triple("鹿野", 61_500, 61_500), Triple("臺東", 62_364, 62_424)))
        assertEquals(
            "terminalThroatOccupiedByIdleTrain(臺東,idle=收班,blocked=下一班,clearTo=depotSection@臺東)",
            rendered(listOf(idle, next)),
        )
        val cleared = run("收班", "localx5", listOf(Triple("鹿野", 60_000, 60_000), Triple("臺東", 61_080, 61_380)), ended = true, cleared = true)
        assertEquals("OK", rendered(listOf(cleared, next)))
        // At a two-track station the ended consist takes the only meet track.
        val stuck = run("收班", "localx5", listOf(Triple("玉里", 50_000, 50_000), Triple("東竹", 50_900, 50_900)), ended = true)
        val later = run("後車", "localx5", listOf(Triple("玉里", 52_000, 52_000), Triple("東竹", 52_900, 52_930), Triple("富里", 53_470, 53_470)))
        assertEquals(
            "terminalThroatOccupiedByIdleTrain(東竹,idle=收班,blocked=後車,clearTo=depotSection@玉里)",
            rendered(listOf(stuck, later)),
        )
        // A train that left before the consist ended its service is not blocked.
        val earlier = run("先行", "localx5", listOf(Triple("玉里", 48_000, 48_000), Triple("東竹", 48_900, 48_930), Triple("富里", 49_470, 49_470)))
        assertEquals("OK", rendered(listOf(stuck, earlier)))

        // Equidistant between 花蓮 (index 0) and 玉里 (index 6) is 鳳林 (index 3): tie goes to lower index 花蓮.
        val fenglin = requireNotNull(EastSouthTopology.registry.node(named = "鳳林"))
        assertEquals("depotSection@花蓮", EastSouthInterlockingValidator.clearanceTarget(forNode = fenglin, topology = EastSouthTopology.registry))
    }

    @Test
    fun stationCapacityCountsEveryStandingTrain() {
        val a = run("A", "localx5", listOf(Triple("池上", 40_000, 40_000), Triple("富里", 40_720, 41_500)), siding = setOf("富里"))
        val b = run("B", "localx5", listOf(Triple("池上", 40_400, 40_400), Triple("富里", 41_120, 41_400)))
        assertEquals("OK", rendered(listOf(a, b)))
        val c = run("C", "localx5", listOf(Triple("東竹", 40_000, 40_000), Triple("富里", 40_540, 41_200)))
        assertEquals(
            "stationCapacityExceeded(富里,at=41120,trains=3,tracks=2)",
            rendered(listOf(a, b, c)).split("; ").last(),
        )
    }

    @Test
    fun malformedRunsAreReportedAndSkipped() {
        assertEquals("unknownConsist(X,nope)", rendered(listOf(run("X", "nope", listOf(Triple("花蓮", 0, 0), Triple("吉安", 300, 300))))))
        assertEquals("tooFewStops(X)", rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 0, 0))))))
        assertEquals("unknownNode(X,台北)", rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 0, 0), Triple("台北", 300, 300))))))
        assertEquals("nonAdjacentStops(X,花蓮-壽豐)", rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 0, 0), Triple("壽豐", 300, 300))))))
        assertEquals("timeRunsBackwards(X,吉安)", rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 500, 500), Triple("吉安", 300, 300))))))
        assertEquals(
            "timeRunsBackwards(X,花蓮)",
            rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 500, 400), Triple("吉安", 800, 800))))),
        )
        assertEquals(
            "nonAdjacentStops(X,吉安-花蓮)",
            rendered(listOf(run("X", "localx5", listOf(Triple("花蓮", 0, 0), Triple("吉安", 300, 300), Triple("花蓮", 600, 600))))),
        )
    }

    // Priority and meet shift

    @Test
    fun overtakeAtRuisuiAndFollowWhenNotHigherPriority() {
        val scenario = requireNotNull(Registry.overtakeScenarios.firstOrNull())
        assertEquals("overtakeAt station=瑞穗 hold=396", EastSouthPriorityJudge.judge(scenario).rendered)
        val sameClass = EastSouthOvertakeScenario(
            id = "T", title = "T", path = scenario.path, leader = scenario.leader,
            follower = EastSouthOvertakeTrain(train = "區間車", consist = "localx5", departureSec = 32_580),
        )
        assertEquals("noConflict", EastSouthPriorityJudge.judge(sameClass).rendered)
        val lowerFollower = EastSouthOvertakeScenario(
            id = "T", title = "T", path = scenario.path,
            leader = EastSouthOvertakeTrain(train = "莒光", consist = "chukuangx9", departureSec = 32_400),
            follower = EastSouthOvertakeTrain(train = "區間車", consist = "localx5", departureSec = 32_580),
        )
        assertEquals("noConflict", EastSouthPriorityJudge.judge(lowerFollower).rendered)
        val tooClose = EastSouthOvertakeScenario(
            id = "T", title = "T", path = scenario.path, leader = scenario.leader,
            follower = EastSouthOvertakeTrain(train = "太魯閣", consist = "temu1000x8", departureSec = 32_500),
        )
        assertEquals("invalidStartHeadway", EastSouthPriorityJudge.judge(tooClose).rendered)
        val blockedBySlow = EastSouthOvertakeScenario(
            id = "T", title = "T", path = scenario.path,
            leader = EastSouthOvertakeTrain(train = "太魯閣", consist = "temu1000x8", departureSec = 32_400),
            follower = EastSouthOvertakeTrain(train = "普悠瑪", consist = "temu2000x8", departureSec = 32_580),
        )
        assertEquals("noConflict", EastSouthPriorityJudge.judge(blockedBySlow).rendered)
        val slowLeader = EastSouthOvertakeScenario(
            id = "T", title = "T", path = listOf("光復", "瑞穗", "玉里"),
            leader = EastSouthOvertakeTrain(train = "區間車", consist = "localx5", departureSec = 32_400),
            follower = EastSouthOvertakeTrain(train = "莒光", consist = "chukuangx9", departureSec = 32_720),
        )
        assertEquals("overtakeAt station=瑞穗 hold=368", EastSouthPriorityJudge.judge(slowLeader).rendered)
        val equalWeight = EastSouthOvertakeScenario(
            id = "T", title = "T", path = listOf("光復", "瑞穗", "玉里"),
            leader = EastSouthOvertakeTrain(train = "莒光", consist = "chukuangx9", departureSec = 32_400),
            follower = EastSouthOvertakeTrain(train = "莒光二", consist = "chukuangx9", departureSec = 32_400 + 179),
        )
        assertEquals("invalidStartHeadway", EastSouthPriorityJudge.judge(equalWeight).rendered)
        val invalid = EastSouthOvertakeScenario(
            id = "T", title = "T", path = listOf("光復", "玉里"), leader = scenario.leader, follower = scenario.follower,
        )
        assertEquals("invalidPath", EastSouthPriorityJudge.judge(invalid).rendered)

        // PP自強 (280 m + 10 m margin = 290 m) cannot fit 太麻里 (280 m) or 金崙 (240 m) -> noSidingAvailable.
        val noSiding = EastSouthOvertakeScenario(
            id = "N", title = "N", path = listOf("太麻里", "金崙", "大武"),
            leader = EastSouthOvertakeTrain(train = "PP自強", consist = "pushPullx14", departureSec = 40_000),
            follower = EastSouthOvertakeTrain(train = "太魯閣", consist = "temu1000x8", departureSec = 40_180),
        )
        assertEquals(EastSouthOvertakeDecision.NO_SIDING_AVAILABLE, EastSouthPriorityJudge.judge(noSiding).decision)
        assertTrue(EastSouthPriorityJudge.judge(noSiding).rendered.startsWith("noSidingAvailable delay="))
    }

    @Test
    fun meetShiftThresholdIsExactly265Seconds() {
        val scenario = requireNotNull(Registry.meetShiftScenarios.firstOrNull { it.id == "S07" })
        for (delay in 0..900) {
            val result = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec = delay)
            val expected = if (delay >= 265) EastSouthMeetDecision.SHIFT_MEET_NORTH else EastSouthMeetDecision.KEEP_ORIGINAL_MEET
            assertEquals("delay $delay", expected, result.decision)
            assertEquals("delay $delay", 5 * delay, result.keep.value)
        }
        assertEquals("池上", EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec = 480).meetStation)
        assertEquals("關山", EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec = 60).meetStation)
    }

    @Test
    fun meetShiftScoresAreMonotonicInDelayAndWeight() {
        val scenario = requireNotNull(Registry.meetShiftScenarios.firstOrNull { it.id == "S07" })
        var previous: List<Int?> = listOf(null, null, null)
        for (delay in 0..1_800 step 15) {
            val result = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec = delay)
            val scores = listOf(result.keep.value, result.north.value, result.south.value)
            for ((now, before) in scores.zip(previous)) {
                if (now != null && before != null) assertTrue("delay $delay", now >= before)
            }
            previous = scores
        }
        val lighter = EastSouthMeetShiftScenario(
            id = "W", title = "W", originalMeet = "關山",
            towardFangliao = EastSouthMeetTrain(
                train = "莒光南下", consist = "chukuangx9", plannedArrivalSec = 36_000, plannedDepartureSec = 36_030,
            ),
            towardHualien = scenario.towardHualien,
            delayedTrain = EastSouthDirection.TOWARD_FANGLIAO,
            delaySec = 480,
        )
        val heavy = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec = 480)
        val light = EastSouthMeetShiftEvaluator.evaluate(lighter, delaySec = 480)
        assertTrue(requireNotNull(heavy.keep.value) >= requireNotNull(light.keep.value))
    }

    @Test
    fun meetShiftSouthMirrorsNorth() {
        val mirrored = EastSouthMeetShiftScenario(
            id = "M", title = "M", originalMeet = "池上",
            towardFangliao = EastSouthMeetTrain(
                train = "區間車南下", consist = "localx5", plannedArrivalSec = 35_100, plannedDepartureSec = 36_060,
            ),
            towardHualien = EastSouthMeetTrain(
                train = "普悠瑪北上", consist = "temu2000x8", plannedArrivalSec = 36_000, plannedDepartureSec = 36_030,
            ),
            delayedTrain = EastSouthDirection.TOWARD_HUALIEN,
            delaySec = 480,
        )
        val result = EastSouthMeetShiftEvaluator.evaluate(mirrored)
        assertEquals(EastSouthMeetDecision.SHIFT_MEET_SOUTH, result.decision)
        assertEquals("關山", result.meetStation)
        assertEquals(2_160, result.bestScore)
        assertEquals(2_400, result.keep.value)
        assertEquals(EastSouthMeetDecision.KEEP_ORIGINAL_MEET, EastSouthMeetShiftEvaluator.evaluate(mirrored, delaySec = 60).decision)
    }

    @Test
    fun meetWithNoRoomIsBlockedAndDoubleTrackEndHostsWithoutSiding() {
        val scenario = requireNotNull(Registry.meetShiftScenarios.firstOrNull { it.id == "S12" })
        val result = EastSouthMeetShiftEvaluator.evaluate(scenario)
        assertEquals(EastSouthMeetDecision.BLOCKED_NO_PASSING_SIDING, result.decision)
        assertNull(result.meetStation)
        val corridorEnd = EastSouthMeetShiftScenario(
            id = "E", title = "E", originalMeet = "花蓮",
            towardFangliao = scenario.towardFangliao,
            towardHualien = EastSouthMeetTrain(
                train = "區間車", consist = "localx5", plannedArrivalSec = 69_800, plannedDepartureSec = 70_090,
            ),
            delayedTrain = EastSouthDirection.TOWARD_FANGLIAO,
            delaySec = 0,
        )
        val end = EastSouthMeetShiftEvaluator.evaluate(corridorEnd)
        assertEquals(EastSouthMeetCandidate.Absent, end.north)
        assertEquals(EastSouthMeetDecision.KEEP_ORIGINAL_MEET, end.decision)

        // 古莊號誌 has 2 mainTracks and 0 sidingTracks -> can still host a meet of long consists.
        val guzhuang = requireNotNull(EastSouthTopology.registry.node(named = "古莊號誌"))
        val pp = requireNotNull(Registry.consist("pushPullx14"))
        val emu = requireNotNull(Registry.consist("emu3000x12"))
        assertTrue(EastSouthMeetShiftEvaluator.canHostMeet(guzhuang, fangliao = emu, hualien = pp))
        // Equal-weight tie-break: shorter temu2000x8 (160m + 10m = 170m) fits 東竹 (220m) even when paired with emu3000x12 (240m).
        val dongzhu = requireNotNull(EastSouthTopology.registry.node(named = "東竹"))
        val puyuma = requireNotNull(Registry.consist("temu2000x8"))
        assertTrue(EastSouthMeetShiftEvaluator.canHostMeet(dongzhu, fangliao = emu, hualien = puyuma))
        assertTrue(EastSouthMeetShiftEvaluator.canHostMeet(dongzhu, fangliao = puyuma, hualien = emu))
        assertFalse(EastSouthMeetShiftEvaluator.canHostMeet(dongzhu, fangliao = emu, hualien = emu))
    }

    // Standard cases

    @Test
    fun sixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        val results = EastSouthStandardCaseRunner.results()
        assertEquals(16, results.size)
        for (result in results) {
            assertEquals(result.id, result.expected, result.actual)
            assertEquals(result.id, pythonOutputs[result.id], result.actual)
        }
        assertEquals(pythonOutputs.keys, results.map { it.id }.toSet())
        val unknown = EastSouthStandardCase("C99", "S99", null, 0, false, "")
        assertEquals("unknownScenario(S99)", EastSouthStandardCaseRunner.output(unknown))
    }

    @Test
    fun everyScenarioIsHeldOnceWithItsKind() {
        val held = mutableMapOf<String, EastSouthScenarioKind>()
        for (scenario in Registry.timetableScenarios) held[scenario.id] = EastSouthScenarioKind.TIMETABLE
        for (scenario in Registry.meetShiftScenarios) held[scenario.id] = EastSouthScenarioKind.MEET_SHIFT
        for (scenario in Registry.overtakeScenarios) held[scenario.id] = EastSouthScenarioKind.OVERTAKE
        assertEquals(12, held.size)
        for (entry in Registry.scenarios) {
            assertEquals(entry.id, entry.kind, held[entry.id])
        }
        for (standard in Registry.standardCases) {
            assertNotNull(standard.id, held[standard.scenario])
        }
    }

    // Cross-platform zero-drift checks against Swift sources and decision 1510

    private val swiftSpecRaw = StringsAndWiringTestSources
        .repositoryFile("Sources/GamePresentation/TaiwanEastSouthInterlockingSpec.swift")
        .readText()
    private val swiftEngineRaw = StringsAndWiringTestSources
        .repositoryFile("Sources/GamePresentation/TaiwanEastSouthInterlockingEngine.swift")
        .readText()
    private val swiftSpec = swiftSpecRaw.replace(Regex("//.*"), "")
    private val swiftEngine = swiftEngineRaw.replace(Regex("//.*"), "")

    private fun fnv1a64(text: String): String {
        var hash: ULong = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    private fun swiftEnumCases(source: String, enumName: String): List<String> {
        val body = source.substringAfter("enum $enumName:").substringBefore("\n}")
        return Regex("""(?m)^\s+case (\w+)\b""").findAll(body).map { it.groupValues[1] }.toList()
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        assertEquals(EastSouthValueSource.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthValueSource"))
        assertEquals(EastSouthLine.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthLine"))
        assertEquals(EastSouthTrackKind.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthTrackKind"))
        assertEquals(EastSouthClearanceTarget.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthClearanceTarget"))
        assertEquals(EastSouthTier.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthTier"))
        assertEquals(EastSouthDirection.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthDirection"))
        assertEquals(EastSouthTrackUse.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthTrackUse"))
        assertEquals(EastSouthScenarioKind.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "EastSouthScenarioKind"))
        assertEquals(EastSouthIssueKind.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "EastSouthIssueKind"))
        assertEquals(EastSouthOvertakeDecision.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "EastSouthOvertakeDecision"))
        assertEquals(EastSouthMeetDecision.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "EastSouthMeetDecision"))
    }

    @Test
    fun everySwiftConstantAndTableMatchesVerbatim() {
        fun compactCode(text: String): String {
            val sb = StringBuilder(text.length)
            var inQuotes = false
            for (i in text.indices) {
                val ch = text[i]
                if (ch == '"') {
                    inQuotes = !inQuotes
                    sb.append(ch)
                } else if (inQuotes) {
                    sb.append(ch)
                } else if (
                    !ch.isWhitespace() &&
                    !(ch == '_' && i > 0 && i + 1 < text.length && text[i - 1].isDigit() && text[i + 1].isDigit())
                ) {
                    sb.append(ch)
                }
            }
            return sb.toString()
        }
        val compactSpec = compactCode(swiftSpec)
        val compactEngine = compactCode(swiftEngine)

        assertTrue("staticletdecision=${Registry.DECISION}" in compactSpec)
        assertTrue("staticletspecID=\"${Registry.SPEC_ID}\"" in compactSpec)
        assertTrue("staticletformulaVersion=\"${EastSouthInterlockingMath.FORMULA_VERSION}\"" in compactEngine)

        for (c in Registry.constants) {
            val swiftCall = "EastSouthConstant(name:\"${c.name}\",value:${c.value},unit:\"${c.unit}\",source:.${c.source.rawValue})"
            assertTrue("constant ${c.name}", swiftCall in compactSpec)
        }
        assertEquals(Registry.constants.size, Regex("EastSouthConstant\\(").findAll(compactSpec).count())

        for (n in Registry.nodes) {
            val swiftCall = "EastSouthNode(index:${n.index},name:\"${n.name}\",line:.${n.line.rawValue}," +
                "isSignalPost:${n.isSignalPost},mainTracks:${n.mainTracks},sidingTracks:${n.sidingTracks}," +
                "sidingEffectiveLengthMM:${n.sidingEffectiveLengthMM},isTerminalClearanceStation:${n.isTerminalClearanceStation}," +
                "clearanceTarget:.${n.clearanceTarget.rawValue},source:.${n.source.rawValue})"
            assertTrue("node ${n.name}", swiftCall in compactSpec)
        }
        assertEquals(Registry.nodes.size, Regex("EastSouthNode\\(").findAll(compactSpec).count())

        for (s in Registry.segments) {
            val swiftCall = "EastSouthSegment(from:\"${s.from}\",to:\"${s.to}\",kind:.${s.kind.rawValue}," +
                "localRunSec:${s.localRunSec},kindSource:.${s.kindSource.rawValue},runSource:.${s.runSource.rawValue})"
            assertTrue("segment ${s.from}-${s.to}", swiftCall in compactSpec)
        }
        assertEquals(Registry.segments.size, Regex("EastSouthSegment\\(").findAll(compactSpec).count())

        for (t in Registry.tiers) {
            val swiftCall = "EastSouthTierRule(tier:.${t.tier.rawValue},weight:${t.weight},runPercent:${t.runPercent},source:.${t.source.rawValue})"
            assertTrue("tier ${t.tier.rawValue}", swiftCall in compactSpec)
        }
        assertEquals(Registry.tiers.size, Regex("EastSouthTierRule\\(").findAll(compactSpec).count())

        for (c in Registry.consists) {
            val swiftCall = "EastSouthConsist(id:\"${c.id}\",displayName:\"${c.displayName}\"," +
                "tier:.${c.tier.rawValue},cars:${c.cars},lengthMM:${c.lengthMM},source:.${c.source.rawValue})"
            assertTrue("consist ${c.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.consists.size, Regex("EastSouthConsist\\(").findAll(compactSpec).count())

        for (s in Registry.scenarios) {
            val swiftCall = "EastSouthScenarioEntry(id:\"${s.id}\",title:\"${s.title}\",kind:.${s.kind.rawValue})"
            assertTrue("scenario ${s.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.scenarios.size, Regex("EastSouthScenarioEntry\\(").findAll(compactSpec).count())

        for (s in Registry.timetableScenarios) {
            val runsSwift = s.runs.joinToString(",") { r ->
                val stopsSwift = r.stops.joinToString(",") { st ->
                    "EastSouthStop(node:\"${st.node}\",arrSec:${st.arrSec},depSec:${st.depSec},track:.${st.track.rawValue})"
                }
                "EastSouthRun(train:\"${r.train}\",consist:\"${r.consist}\",stops:[$stopsSwift,]," +
                    "isServiceEnded:${r.isServiceEnded},clearedToStabling:${r.clearedToStabling})"
            }
            val swiftCall = "EastSouthTimetableScenario(id:\"${s.id}\",title:\"${s.title}\",runs:[$runsSwift,])"
            assertTrue("timetableScenario ${s.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.timetableScenarios.size, Regex("EastSouthTimetableScenario\\(").findAll(compactSpec).count())

        for (s in Registry.meetShiftScenarios) {
            fun trainSwift(t: EastSouthMeetTrain) =
                "EastSouthMeetTrain(train:\"${t.train}\",consist:\"${t.consist}\"," +
                    "plannedArrivalSec:${t.plannedArrivalSec},plannedDepartureSec:${t.plannedDepartureSec})"
            val swiftCall = "EastSouthMeetShiftScenario(id:\"${s.id}\",title:\"${s.title}\",originalMeet:\"${s.originalMeet}\"," +
                "towardFangliao:${trainSwift(s.towardFangliao)},towardHualien:${trainSwift(s.towardHualien)}," +
                "delayedTrain:.${s.delayedTrain.rawValue},delaySec:${s.delaySec})"
            assertTrue("meetShiftScenario ${s.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.meetShiftScenarios.size, Regex("EastSouthMeetShiftScenario\\(").findAll(compactSpec).count())

        for (s in Registry.overtakeScenarios) {
            val pathSwift = s.path.joinToString(",") { "\"$it\"" }
            fun trainSwift(t: EastSouthOvertakeTrain) =
                "EastSouthOvertakeTrain(train:\"${t.train}\",consist:\"${t.consist}\",departureSec:${t.departureSec})"
            val swiftCall = "EastSouthOvertakeScenario(id:\"${s.id}\",title:\"${s.title}\",path:[$pathSwift]," +
                "leader:${trainSwift(s.leader)},follower:${trainSwift(s.follower)})"
            assertTrue("overtakeScenario ${s.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.overtakeScenarios.size, Regex("EastSouthOvertakeScenario\\(").findAll(compactSpec).count())

        for (c in Registry.standardCases) {
            val overrideText = c.delaySecOverride?.toString() ?: "nil"
            val swiftCall = "EastSouthStandardCase(id:\"${c.id}\",scenario:\"${c.scenario}\"," +
                "delaySecOverride:$overrideText,timeShiftLastRunSec:${c.timeShiftLastRunSec}," +
                "clearIdleTrains:${c.clearIdleTrains},expected:\"${c.expected}\")"
            assertTrue("standardCase ${c.id}", swiftCall in compactSpec)
        }
        assertEquals(Registry.standardCases.size, Regex("EastSouthStandardCase\\(").findAll(compactSpec).count())
    }

    @Test
    fun theDecisionAndSwiftTestsHoldTheSameOutputs() {
        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/1510.md").readText()
        assertTrue(doc.startsWith("### 1510. "))
        for (entry in Registry.scenarios) {
            assertTrue(entry.id, "| ${entry.id} | ${entry.title} |" in doc)
        }
        for (standard in Registry.standardCases) {
            assertTrue(standard.id, "| ${standard.id} | ${standard.scenario} | `${standard.expected}` |" in doc)
        }
        val swiftTest = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationTests/TaiwanEastSouthInterlockingTests.swift")
            .readText()
        for ((id, expected) in pythonOutputs) {
            assertTrue(id, "\"$id\": \"$expected\"" in swiftTest)
        }
    }

    /**
     * Locks the Swift specification and engine without comments or whitespace.
     * When either Swift file changes, carry the change over and update this lock.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals(
            "TaiwanEastSouthInterlockingSpec.swift changed: carry it over, then update this lock",
            "aa69651968445003",
            lock(swiftSpec),
        )
        assertEquals(
            "TaiwanEastSouthInterlockingEngine.swift changed: carry it over, then update this lock",
            "a66197fd43ebb693",
            lock(swiftEngine),
        )
    }

    @Test
    fun kotlinSourcesAreWholeNumbersAndPlainKotlinOnly() {
        for (name in listOf("TaiwanEastSouthInterlockingSpec.kt", "TaiwanEastSouthInterlockingEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name)
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "")
                .replace(Regex("\"[^\"\n]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it == "kotlin.math.abs" })
            assertFalse("$name uses a floating-point type", Regex("""\b(Double|Float|BigDecimal)\b""").containsMatchIn(code))
            assertFalse("$name names an Android/platform type", Regex("""\b(android|androidx|com\.google)\.""").containsMatchIn(code))
            assertFalse("$name uses clock or randomness", Regex("""\b(Random|currentTimeMillis|nanoTime|Instant|Clock)\b""").containsMatchIn(code))
        }
    }
}
