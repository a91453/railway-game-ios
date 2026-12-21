package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DegradedSignalSingleTrackAdvisor.Target
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import io.github.a91453.railwaygame.DegradedSignalSingleTrackConstants as C
import io.github.a91453.railwaygame.DegradedSignalSingleTrackEngine as Engine
import io.github.a91453.railwaygame.DegradedSignalSingleTrackError as Failure
import io.github.a91453.railwaygame.DegradedSignalSingleTrackSpec as Spec

/**
 * Decisions 1559 and 1635: the contract, engine and advisor, as iOS
 * `DegradedSignalSingleTrackTests` and `DegradedSignalSingleTrackAdvisorTests`
 * pin them. The advisor's world scenarios are rebuilt as network snapshots
 * with the same coordinates.
 */
class DegradedSignalSingleTrackAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE
    private val up = DegradedSignalSingleTrackDirection.UP
    private val down = DegradedSignalSingleTrackDirection.DOWN
    private val idle = DegradedSignalSingleTrackTokenState.IDLE

    // MARK: - Helpers

    private fun fault(
        region: DegradedSignalRegion = DegradedSignalRegion.TAIWAN,
        lineClass: DegradedSignalLineClass = DegradedSignalLineClass.CONVENTIONAL,
        lineSpeedKmh: Long = 110, failedTrackCircuits: Long = 1, expectedFaultMin: Long = 10, usableTracks: Long = 2,
        frozenSwitchAlarm: Boolean = false, dispatcherConfirmed: Boolean = false, sightDistanceM: Long = 450,
        sectionLengthM: Long = 3_000,
    ) = DegradedSignalFault(
        region, lineClass, lineSpeedKmh, failedTrackCircuits, expectedFaultMin, usableTracks, frozenSwitchAlarm,
        dispatcherConfirmed, sightDistanceM, sectionLengthM,
    )

    private fun section(
        length: Long = 3_200, speed: Long = 45, margin: Long = 120, up: Long = 3, down: Long = 3, follow: Long = 180,
        handover: Long = 240,
    ) = DegradedSignalSingleTrackWorkingSection(length, speed, margin, up, down, follow, handover)

    private fun request(
        region: DegradedSignalRegion = DegradedSignalRegion.TAIWAN, permille: Long = 500, repairMin: Long = 120,
        crossover: Boolean = true, priority: Long = 4, local: Long = 10, demand: Long = 6_000, cycleMin: Long = 60,
        capacity: Long = 60,
    ) = DegradedSignalDisruptionResponseRequest(region, permille, repairMin, crossover, priority, local, demand, cycleMin, capacity)

    private fun enter(train: String, direction: DegradedSignalSingleTrackDirection) =
        DegradedSignalSingleTrackTokenEvent.Enter(train, direction)

    private fun clear(train: String) = DegradedSignalSingleTrackTokenEvent.Clear(train)

    private val handBack = DegradedSignalSingleTrackTokenEvent.HandBack

    private fun assertThrows(expected: Failure, body: () -> Unit) {
        try {
            body()
        } catch (error: Failure) {
            assertEquals(expected, error)
            return
        }
        fail("expected $expected")
    }

    // MARK: - Registry (iOS DegradedSignalSingleTrackTests)

    @Test
    fun registryIsComplete() {
        assertEquals(1559, Spec.DECISION)
        assertEquals("DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC", Spec.SPEC_ID)
        assertEquals(12, Spec.standardScenarios.size)
        assertEquals(16, Spec.standardAuditCases.size)
        assertEquals((1..12).map { "S%02d".format(it) }, Spec.standardScenarios.map { it.id })
        assertEquals((1..16).map { "C%02d".format(it) }, Spec.standardAuditCases.map { it.id })

        val listed = Spec.standardScenarios.flatMap { it.caseIDs }
        assertEquals(Spec.standardAuditCases.map { it.id }, listed.sorted())
        for (auditCase in Spec.standardAuditCases) {
            val scenario = Spec.standardScenarios.firstOrNull { it.id == auditCase.scenarioID }
            assertNotNull(auditCase.id, scenario)
            assertTrue(auditCase.id, scenario!!.caseIDs.contains(auditCase.id))
            assertTrue(auditCase.id, auditCase.expected.startsWith(auditCase.id + " "))
        }
        for (region in DegradedSignalRegion.entries) {
            assertTrue(region.raw, Spec.standardScenarios.count { it.region == region } >= 2)
            assertNotNull(region.raw, Spec.busActivations.firstOrNull { it.region == region })
        }

        val kinds = mutableSetOf<String>()
        val modes = mutableSetOf<DegradedSignalMode>()
        val decisions = mutableSetOf<Engine.ResponseDecision>()
        for (auditCase in Spec.standardAuditCases) {
            when (val input = auditCase.input) {
                is DegradedSignalAuditInput.Escalation -> {
                    kinds.add("escalation")
                    modes.add(Engine.mode(input.fault))
                }
                is DegradedSignalAuditInput.SingleTrack -> kinds.add("singleTrack")
                is DegradedSignalAuditInput.Token -> kinds.add("token")
                is DegradedSignalAuditInput.Response -> {
                    kinds.add("response")
                    decisions.add(Engine.respond(input.request).decision)
                }
            }
        }
        assertEquals(setOf("escalation", "singleTrack", "token", "response"), kinds)
        assertEquals(
            "normal is pinned by escalationLadder",
            setOf(DegradedSignalMode.RESTRICTIVE_SIGHT, DegradedSignalMode.SUBSTITUTE_BLOCK, DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE),
            modes,
        )
        assertEquals(Engine.ResponseDecision.entries.toSet(), decisions)
    }

    @Test
    fun constantsTableMatchesTheConstants() {
        val table = Spec.constants.associateBy { it.name }
        assertEquals("a constant is listed twice", Spec.constants.size, table.size)
        val values = mapOf(
            "substituteBlockTrackCircuitThreshold" to C.SUBSTITUTE_BLOCK_TRACK_CIRCUIT_THRESHOLD,
            "substituteBlockFaultMin" to C.SUBSTITUTE_BLOCK_FAULT_MIN,
            "substituteBlockClearSightM" to C.SUBSTITUTE_BLOCK_CLEAR_SIGHT_M,
            "substituteBlockClearSightKmh" to C.SUBSTITUTE_BLOCK_CLEAR_SIGHT_KMH,
            "substituteBlockShortSightKmh" to C.SUBSTITUTE_BLOCK_SHORT_SIGHT_KMH,
            "restrictiveSightMarginSec" to C.RESTRICTIVE_SIGHT_MARGIN_SEC,
            "substituteBlockMarginSec" to C.SUBSTITUTE_BLOCK_MARGIN_SEC,
            "maxConvoyCount" to C.MAX_CONVOY_COUNT,
            "speedRestrictionOnlyPermille" to C.SPEED_RESTRICTION_ONLY_PERMILLE,
            "shortRepairMin" to C.SHORT_REPAIR_MIN,
            "permilleDenominator" to C.PERMILLE_DENOMINATOR,
            "secondsPerHour" to C.SECONDS_PER_HOUR,
            "minutesPerHour" to C.MINUTES_PER_HOUR,
            "metresPerKilometre" to C.METRES_PER_KILOMETRE,
            "maximumInputValue" to C.MAXIMUM_INPUT_VALUE,
        )
        assertEquals(values.keys, table.keys)
        for ((name, value) in values) assertEquals(name, value, table[name]?.value)
        val exact = setOf("permilleDenominator", "secondsPerHour", "minutesPerHour", "metresPerKilometre", "maximumInputValue")
        for (row in Spec.constants) {
            val expected = if (row.name in exact) DegradedSignalValueStatus.EXACT_MATH else DegradedSignalValueStatus.GAME_DEFAULT
            assertEquals(row.name, expected, row.status)
        }
        assertTrue(Spec.sightCaps.all { it.status == DegradedSignalValueStatus.GAME_DEFAULT })
        assertTrue(Spec.busActivations.all { it.status == DegradedSignalValueStatus.GAME_DEFAULT })
        assertTrue(Spec.formulas.all { it.status == DegradedSignalValueStatus.EXACT_MATH })
        assertEquals(
            listOf("tokenUniqueness", "traverseSec", "phaseClearSec", "cycleSec", "pairsPerHour", "capacityTph", "busFleet"),
            Spec.formulas.map { it.id },
        )
        assertEquals(listOf(DegradedSignalServiceTier.LOCAL, DegradedSignalServiceTier.PRIORITY), Spec.withdrawalOrder)
    }

    @Test
    fun pendingAssumptionsListEveryGameDefault() {
        val pending = Spec.pendingAssumptions
        assertEquals(20, pending.size)
        assertEquals(pending.size, pending.map { it.name }.toSet().size)
        assertTrue(pending.contains(DegradedSignalPendingAssumption("sightCap.hongKong.metro", "22 km/h")))
        assertTrue(pending.contains(DegradedSignalPendingAssumption("constant.maxConvoyCount", "3 count")))
        assertTrue(pending.contains(DegradedSignalPendingAssumption("busActivation.japan", "45 min")))
        assertTrue(pending.contains(DegradedSignalPendingAssumption("withdrawalOrder", "local>priority")))
        assertFalse("exact mathematics is not pending", pending.any { it.name == "constant.secondsPerHour" })
    }

    // MARK: - The sixteen cases

    @Test
    fun standardCasesPrintTheirPinnedLines() {
        assertEquals(emptyList<String>(), Engine.auditStandardCases())
        for (auditCase in Spec.standardAuditCases) assertEquals(auditCase.id, auditCase.expected, Engine.format(auditCase))
    }

    @Test
    fun decisionTextBlockMatchesTheEngine() {
        val text = StringsAndWiringTestSources.repositoryFile("docs/decisions/1559.md").readText(Charsets.UTF_8)
        assertTrue(
            text.startsWith(
                "### 1559. 號誌聯鎖故障降級行車（指導通信／代用閉塞）、複線暫改單線雙向調度與搶修封鎖安全契約（DEGRADED-SIGNAL-SINGLE-TRACK-SHUTTLE-SPEC）\n",
            ),
        )
        val blocks = text.split("```text\n").drop(1).map { it.split("```")[0] }
        val block = blocks.firstOrNull { it.startsWith("C01 ") }
        assertNotNull(block)
        val lines = block!!.split("\n").filter { it.isNotEmpty() }
        assertEquals(Spec.standardAuditCases.map { Engine.format(it) }, lines)
        assertTrue(text.contains("`--pending` 共列 ${Spec.pendingAssumptions.size} 項"))
    }

    // MARK: - 1. Degraded modes

    @Test
    fun escalationLadder() {
        // Nothing failed: normal at line speed, no margin.
        val normal = Engine.escalate(fault(failedTrackCircuits = 0, sectionLengthM = 2_750))
        assertEquals(Engine.EscalationResult(DegradedSignalMode.NORMAL, 110, 90, 0, 90), normal)

        // One failed circuit, short fault: restrictive sight.
        assertEquals(DegradedSignalMode.RESTRICTIVE_SIGHT, Engine.mode(fault(failedTrackCircuits = 1)))
        // Thresholds: 2 circuits / 19 min stay restrictive even confirmed; 3 circuits or 20 min, confirmed, are a substitute block.
        assertEquals(
            DegradedSignalMode.RESTRICTIVE_SIGHT,
            Engine.mode(fault(failedTrackCircuits = 2, expectedFaultMin = 19, dispatcherConfirmed = true)),
        )
        assertEquals(
            DegradedSignalMode.SUBSTITUTE_BLOCK,
            Engine.mode(fault(failedTrackCircuits = 3, expectedFaultMin = 0, dispatcherConfirmed = true)),
        )
        assertEquals(
            DegradedSignalMode.SUBSTITUTE_BLOCK,
            Engine.mode(fault(failedTrackCircuits = 1, expectedFaultMin = 20, dispatcherConfirmed = true)),
        )
        // Serious but not confirmed: restrictive sight.
        assertEquals(
            DegradedSignalMode.RESTRICTIVE_SIGHT,
            Engine.mode(fault(failedTrackCircuits = 9, expectedFaultMin = 600, dispatcherConfirmed = false)),
        )
        // No usable track closes the section whatever else holds.
        assertEquals(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, Engine.mode(fault(failedTrackCircuits = 0, usableTracks = 0)))
        assertEquals(
            Engine.EscalationResult(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, 0, null, null, null),
            Engine.escalate(fault(usableTracks = 0)),
        )
        // One usable track is not a closure.
        assertEquals(DegradedSignalMode.NORMAL, Engine.mode(fault(failedTrackCircuits = 0, usableTracks = 1)))
        // A frozen points alarm alone is enough to leave normal.
        assertEquals(
            DegradedSignalMode.RESTRICTIVE_SIGHT,
            Engine.mode(fault(region = DegradedSignalRegion.FINLAND, failedTrackCircuits = 0, frozenSwitchAlarm = true)),
        )

        // Substitute block speed by sight: 399 m short, 400 m clear.
        val short = Engine.escalate(fault(failedTrackCircuits = 3, dispatcherConfirmed = true, sightDistanceM = 399, sectionLengthM = 4_500))
        assertEquals(45L, short.capKmh)
        assertEquals(360L, short.runSec)
        assertEquals(480L, short.traverseSec)
        val clear = Engine.escalate(fault(failedTrackCircuits = 3, dispatcherConfirmed = true, sightDistanceM = 400, sectionLengthM = 4_500))
        assertEquals(60L, clear.capKmh)
        assertEquals(270L + 120, clear.traverseSec)
        // The line speed caps every mode.
        assertEquals(40L, Engine.escalate(fault(lineSpeedKmh = 40, failedTrackCircuits = 3, dispatcherConfirmed = true)).capKmh)
        assertEquals(15L, Engine.escalate(fault(lineSpeedKmh = 15, failedTrackCircuits = 1)).capKmh)
    }

    @Test
    fun regionalSightCaps() {
        val expected = listOf(
            Triple(DegradedSignalRegion.TAIWAN, DegradedSignalLineClass.CONVENTIONAL, 25L),
            Triple(DegradedSignalRegion.HONG_KONG, DegradedSignalLineClass.METRO, 22L),
            Triple(DegradedSignalRegion.JAPAN, DegradedSignalLineClass.CONVENTIONAL, 25L),
            Triple(DegradedSignalRegion.JAPAN, DegradedSignalLineClass.SHINKANSEN, 30L),
            Triple(DegradedSignalRegion.FINLAND, DegradedSignalLineClass.CONVENTIONAL, 35L),
        )
        assertEquals(expected.size, Spec.sightCaps.size)
        for ((region, lineClass, kmh) in expected) {
            assertEquals(kmh, Engine.regionalSightCapKmh(region, lineClass))
            assertEquals(
                kmh,
                Engine.escalate(fault(region = region, lineClass = lineClass, lineSpeedKmh = 300, failedTrackCircuits = 1)).capKmh,
            )
        }
        assertThrows(Failure.NoSightCap(DegradedSignalRegion.TAIWAN, DegradedSignalLineClass.METRO)) {
            Engine.escalate(fault(region = DegradedSignalRegion.TAIWAN, lineClass = DegradedSignalLineClass.METRO))
        }
        assertThrows(Failure.NoSightCap(DegradedSignalRegion.FINLAND, DegradedSignalLineClass.SHINKANSEN)) {
            Engine.regionalSightCapKmh(DegradedSignalRegion.FINLAND, DegradedSignalLineClass.SHINKANSEN)
        }
        // A substitute block needs no sight cap row.
        assertEquals(
            DegradedSignalMode.SUBSTITUTE_BLOCK,
            Engine.mode(
                fault(
                    region = DegradedSignalRegion.TAIWAN, lineClass = DegradedSignalLineClass.METRO,
                    failedTrackCircuits = 3, dispatcherConfirmed = true,
                ),
            ),
        )
    }

    @Test
    fun transitionsEscalateFreelyAndRestoreOneStepAtATime() {
        for (from in DegradedSignalMode.entries) {
            for (to in DegradedSignalMode.entries.filter { it.level >= from.level }) {
                assertEquals(to, Engine.transition(from, to, repairConfirmed = false))
            }
        }
        assertEquals(
            DegradedSignalMode.SUBSTITUTE_BLOCK,
            Engine.transition(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, DegradedSignalMode.SUBSTITUTE_BLOCK, repairConfirmed = true),
        )
        assertEquals(
            DegradedSignalMode.NORMAL,
            Engine.transition(DegradedSignalMode.RESTRICTIVE_SIGHT, DegradedSignalMode.NORMAL, repairConfirmed = true),
        )
        assertThrows(Failure.RepairNotConfirmed) {
            Engine.transition(DegradedSignalMode.SUBSTITUTE_BLOCK, DegradedSignalMode.RESTRICTIVE_SIGHT, repairConfirmed = false)
        }
        assertThrows(Failure.DeescalationSkipsStep(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, DegradedSignalMode.NORMAL)) {
            Engine.transition(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, DegradedSignalMode.NORMAL, repairConfirmed = true)
        }
        assertThrows(Failure.DeescalationSkipsStep(DegradedSignalMode.SUBSTITUTE_BLOCK, DegradedSignalMode.NORMAL)) {
            Engine.transition(DegradedSignalMode.SUBSTITUTE_BLOCK, DegradedSignalMode.NORMAL, repairConfirmed = true)
        }
        assertEquals(listOf(0, 1, 2, 3), DegradedSignalMode.entries.map { it.level })
    }

    @Test
    fun traverseRoundsUp() {
        assertEquals(2L, Engine.ceilDiv(10, 5))
        assertEquals(3L, Engine.ceilDiv(11, 5))
        assertEquals(0L, Engine.ceilDiv(0, 5))
        // 5,400 m at 60 km/h is exactly 324 s.
        assertEquals(324L, Engine.traverseSec(5_400, 60, 0))
        // One metre more is 324.06 s, rounded up.
        assertEquals(325L, Engine.traverseSec(5_401, 60, 0))
        assertEquals(778L + 60, Engine.traverseSec(5_400, 25, 60))
        assertEquals(60L, Engine.traverseSec(0, 25, 60))
        assertThrows(Failure.OutOfRange("speedKmh")) { Engine.traverseSec(100, 0, 0) }
        assertThrows(Failure.OutOfRange("distanceM")) { Engine.traverseSec(-1, 25, 0) }
        assertThrows(Failure.OutOfRange("distanceM")) { Engine.traverseSec(C.MAXIMUM_INPUT_VALUE + 1, 25, 0) }
        // The largest input stays inside 64 bits.
        assertEquals(
            3_600_000_000L + C.MAXIMUM_INPUT_VALUE,
            Engine.traverseSec(C.MAXIMUM_INPUT_VALUE, 1, C.MAXIMUM_INPUT_VALUE),
        )
    }

    // MARK: - 2. Single-track working

    @Test
    fun singleTrackCycleAndThroughput() {
        val three = Engine.singleTrackCycle(section())
        assertEquals(Engine.SingleTrackCycleResult(376, 736, 736, 1_952, 5, 5, 5), three)
        // A convoy of one each way: a shorter cycle but fewer trains an hour.
        val one = Engine.singleTrackCycle(section(up = 1, down = 1))
        assertEquals(376L + 376 + 480, one.cycleSec)
        assertEquals(3_600L / 1_232, one.pairsPerHour)
        assertTrue("convoys carry more than one train at a time", one.pairsPerHour < three.pairsPerHour)
        // Each convoy train adds exactly one follow interval to its phase.
        val two = Engine.singleTrackCycle(section(up = 2, down = 3))
        assertEquals(376L + 180, two.upClearSec)
        assertEquals(376L + 360, two.downClearSec)
        assertEquals(2L * 3_600 / (556 + 736 + 480), two.pairsPerHour)
        assertEquals(3L * 3_600 / (556 + 736 + 480), two.downPerHour)
        // Two handovers a cycle, not one.
        val noHandover = Engine.singleTrackCycle(section(handover = 0))
        assertEquals(2L * 240, three.cycleSec - noHandover.cycleSec)
        // The pinned asymmetric case.
        val asymmetric = Engine.singleTrackCycle(section(length = 6_000, speed = 60, margin = 120, up = 2, down = 1, follow = 240, handover = 300))
        assertEquals(1_800L, asymmetric.cycleSec)
        assertEquals(listOf(2L, 4L, 2L), listOf(asymmetric.pairsPerHour, asymmetric.upPerHour, asymmetric.downPerHour))

        assertThrows(Failure.ConvoyBatchOutOfRange(0)) { Engine.singleTrackCycle(section(up = 0)) }
        assertThrows(Failure.ConvoyBatchOutOfRange(4)) { Engine.singleTrackCycle(section(down = 4)) }
        assertThrows(Failure.OutOfRange("speedKmh")) { Engine.singleTrackCycle(section(speed = 0)) }
        assertThrows(Failure.OutOfRange("cycleSec")) {
            Engine.singleTrackCycle(section(length = 0, margin = 0, up = 1, down = 1, follow = 0, handover = 0))
        }
    }

    @Test
    fun opposingEntryIsRejectedAndChangesNothing() {
        val held = Engine.apply(enter("T1", up), idle)
        assertEquals(DegradedSignalSingleTrackTokenState(up, 1, listOf(DegradedSignalSingleTrackOccupant("T1", up))), held)
        assertThrows(Failure.OpposingTokenConflict("T2")) { Engine.apply(enter("T2", down), held) }
        // After T1 clears the token is still held up: the down train still waits.
        val cleared = Engine.apply(clear("T1"), held)
        assertEquals(DegradedSignalSingleTrackTokenState(up, 1, emptyList()), cleared)
        assertThrows(Failure.OpposingTokenConflict("T2")) { Engine.apply(enter("T2", down), cleared) }
        // Handed back, the down train may take it.
        val reversed = Engine.apply(enter("T2", down), Engine.apply(handBack, cleared))
        assertEquals(down, reversed.holder)
        // A run keeps the state of a refused event.
        val result = Engine.run(listOf(enter("T1", up), enter("T2", down)))
        assertEquals(held, result.finalState)
        assertEquals(listOf("enter up T1 granted", "enter down T2 rejected=opposingTokenConflict"), result.trace)
    }

    @Test
    fun convoyFollowsUpToTheLimitThenTheTokenMustReturn() {
        var state = idle
        for (train in listOf("T1", "T2", "T3")) state = Engine.apply(enter(train, up), state)
        assertEquals(C.MAX_CONVOY_COUNT, state.issuedInBatch)
        assertEquals(3, state.occupants.size)
        val full = state
        assertThrows(Failure.ConvoyLimitReached("T4")) { Engine.apply(enter("T4", up), full) }
        // Clearing does not make room: the limit counts admissions.
        for (train in listOf("T1", "T2", "T3")) state = Engine.apply(clear(train), state)
        val emptied = state
        assertThrows(Failure.ConvoyLimitReached("T4")) { Engine.apply(enter("T4", up), emptied) }
        state = Engine.apply(handBack, state)
        assertEquals(idle, state)
        // Back in the same direction is a new batch.
        assertEquals(1L, Engine.apply(enter("T4", up), state).issuedInBatch)
    }

    @Test
    fun handBackAndClearRules() {
        assertThrows(Failure.TokenNotHeld) { Engine.apply(handBack, idle) }
        val held = Engine.apply(enter("T1", down), idle)
        assertThrows(Failure.SectionOccupied) { Engine.apply(handBack, held) }
        assertThrows(Failure.UnknownTrain("T9")) { Engine.apply(clear("T9"), held) }
        assertThrows(Failure.UnknownTrain("T1")) { Engine.apply(clear("T1"), idle) }
        assertThrows(Failure.DuplicateTrain("T1")) { Engine.apply(enter("T1", down), held) }
        assertThrows(Failure.DuplicateTrain("T1")) { Engine.apply(enter("T1", up), held) }
        for (bad in listOf("", "T 1", "列車", "ABCDEFGHIJKLMNOPQ")) {
            assertThrows(Failure.InvalidTrainID(bad)) { Engine.apply(enter(bad, up), idle) }
        }
        assertEquals(listOf("handBack rejected=tokenNotHeld"), Engine.run(listOf(handBack)).trace)
    }

    @Test
    fun corruptStatesAreDetected() {
        val upTrain = DegradedSignalSingleTrackOccupant("U1", up)
        val downTrain = DegradedSignalSingleTrackOccupant("D1", down)
        assertThrows(Failure.OpposingHoldersDetected) { Engine.assertTokenUniqueness(listOf(upTrain, downTrain)) }
        Engine.assertTokenUniqueness(listOf(upTrain, DegradedSignalSingleTrackOccupant("U2", up)))
        Engine.assertTokenUniqueness(emptyList())
        assertThrows(Failure.OpposingHoldersDetected) {
            Engine.validate(DegradedSignalSingleTrackTokenState(up, 2, listOf(upTrain, downTrain)))
        }
        assertThrows(Failure.OpposingHoldersDetected) {
            Engine.apply(handBack, DegradedSignalSingleTrackTokenState(up, 2, listOf(upTrain, downTrain)))
        }
        val corrupt = listOf(
            DegradedSignalSingleTrackTokenState(null, 1, listOf(upTrain)),
            DegradedSignalSingleTrackTokenState(null, 1, emptyList()),
            DegradedSignalSingleTrackTokenState(down, 1, listOf(upTrain)),
            DegradedSignalSingleTrackTokenState(up, 0, emptyList()),
            DegradedSignalSingleTrackTokenState(up, 1, listOf(upTrain, DegradedSignalSingleTrackOccupant("U2", up))),
            DegradedSignalSingleTrackTokenState(up, C.MAX_CONVOY_COUNT + 1, emptyList()),
            DegradedSignalSingleTrackTokenState(up, 2, listOf(upTrain, upTrain)),
            DegradedSignalSingleTrackTokenState(up, -1, emptyList()),
        )
        for (state in corrupt) {
            assertThrows(Failure.CorruptTokenState) { Engine.validate(state) }
            assertThrows(Failure.CorruptTokenState) { Engine.run(emptyList(), state) }
        }
        Engine.validate(idle)
    }

    /** Thousands of deterministic event sequences: after every event the state is valid. */
    @Test
    fun theTokenInvariantHoldsOverRandomSequences() {
        var seed = 1_559L
        fun next(bound: Int): Int {
            // Swift's `&*` and `&+` on UInt64 wrap exactly as Long arithmetic does.
            seed = seed * 6_364_136_223_846_793_005L + 1_442_695_040_888_963_407L
            return ((seed ushr 33) % bound.toLong()).toInt()
        }
        val trains = listOf("A1", "A2", "A3", "A4", "B1", "B2", "B3", "B4")
        var granted = 0
        var refusedOpposing = 0
        repeat(2_000) {
            var state = idle
            repeat(30) {
                val event: DegradedSignalSingleTrackTokenEvent = when (next(4)) {
                    0, 1 -> enter(trains[next(trains.size)], if (next(2) == 0) up else down)
                    2 -> clear(trains[next(trains.size)])
                    else -> handBack
                }
                try {
                    val after = Engine.apply(event, state)
                    if (event is DegradedSignalSingleTrackTokenEvent.Enter) granted += 1
                    state = after
                } catch (error: Failure) {
                    if (error is Failure.OpposingTokenConflict) refusedOpposing += 1
                }
                Engine.validate(state)
                assertTrue(state.occupants.map { it.direction }.toSet().size <= 1)
                assertTrue(state.occupants.size <= C.MAX_CONVOY_COUNT)
            }
        }
        assertTrue(granted > 1_000)
        assertTrue(refusedOpposing > 1_000)
    }

    // MARK: - 3. Response and bus bridge

    @Test
    fun responseBoundaries() {
        val speedOnly = Engine.ResponseDecision.SPEED_RESTRICTION_ONLY
        val shortTurn = Engine.ResponseDecision.SHORT_TURN
        val busBridge = Engine.ResponseDecision.BUS_BRIDGE
        // 700 permille runs every train; 699 with a long repair turns back.
        assertEquals(speedOnly, Engine.respond(request(permille = 700)).decision)
        assertEquals(shortTurn, Engine.respond(request(permille = 699)).decision)
        // A repair of 30 minutes runs every train; 31 turns back.
        assertEquals(speedOnly, Engine.respond(request(permille = 100, repairMin = 30)).decision)
        assertEquals(shortTurn, Engine.respond(request(permille = 100, repairMin = 31)).decision)
        // Nothing left is a bus bridge, even for a short repair.
        assertEquals(busBridge, Engine.respond(request(permille = 0, repairMin = 5)).decision)
        // No crossover: no short turn and no single-track working, so a bus bridge.
        assertEquals(busBridge, Engine.respond(request(permille = 699, crossover = false)).decision)
        // No crossover does not matter when every train runs.
        assertEquals(speedOnly, Engine.respond(request(permille = 700, crossover = false)).decision)

        val all = Engine.respond(request(permille = 800))
        assertEquals(Engine.DisruptionResponse(speedOnly, null, 4, 10, 0, 0, null), all)
        // Priority services are kept first; locals are withdrawn first.
        val turned = Engine.respond(request(permille = 500))
        assertEquals(Engine.DisruptionResponse(shortTurn, 7, 4, 3, 7, 0, null), turned)
        // Capacity below the priority services: even some priority trains turn back, no local runs.
        val tight = Engine.respond(request(permille = 200))
        assertEquals(listOf<Long?>(2, 2, 0, 12), listOf(tight.capacityTph, tight.keptPriorityTph, tight.keptLocalTph, tight.withdrawnTph))
        // Capacity is rounded down: 14 x 1 / 1000 is 0 trains an hour.
        assertEquals(0L, Engine.respond(request(permille = 1)).capacityTph)
        // Every region has a bus activation time.
        for (region in DegradedSignalRegion.entries) {
            val bridge = Engine.respond(request(region = region, permille = 0))
            assertEquals(Spec.busActivations.firstOrNull { it.region == region }?.minutes, bridge.activationMin)
            assertEquals(14L, bridge.withdrawnTph)
            assertEquals(0L, bridge.keptPriorityTph + bridge.keptLocalTph)
        }
    }

    @Test
    fun busFleetIsRoundedUp() {
        // 6,000 x 60 / (60 x 60) = 100 exactly.
        assertEquals(100L, Engine.busFleet(6_000, 60, 60))
        assertEquals(101L, Engine.busFleet(6_001, 60, 60))
        assertEquals(0L, Engine.busFleet(0, 60, 60))
        assertEquals(1L, Engine.busFleet(1, 1, 1))
        assertEquals(132L, Engine.busFleet(9_000, 70, 80))
        assertEquals(72L, Engine.busFleet(2_400, 80, 45))
        // Enough buses: one fewer could not carry the demand.
        for ((demand, cycle, capacity) in listOf(Triple(9_000L, 70L, 80L), Triple(4_200L, 55L, 75L), Triple(2_400L, 80L, 45L), Triple(17L, 13L, 7L))) {
            val buses = Engine.busFleet(demand, cycle, capacity)
            assertTrue(buses * 60 * capacity >= demand * cycle)
            assertTrue((buses - 1) * 60 * capacity < demand * cycle)
        }
        assertThrows(Failure.OutOfRange("busCapacity")) { Engine.busFleet(100, 60, 0) }
        assertThrows(Failure.OutOfRange("busCycleMin")) { Engine.busFleet(100, 0, 60) }
        assertThrows(Failure.OutOfRange("affectedDemandPph")) { Engine.busFleet(-1, 60, 60) }
        // The largest inputs stay inside 64 bits.
        assertEquals(
            Engine.ceilDiv(C.MAXIMUM_INPUT_VALUE * C.MAXIMUM_INPUT_VALUE, 60),
            Engine.busFleet(C.MAXIMUM_INPUT_VALUE, C.MAXIMUM_INPUT_VALUE, 1),
        )
    }

    @Test
    fun outOfRangeInputsAreRefused() {
        assertThrows(Failure.OutOfRange("remainingCapacityPermille")) { Engine.respond(request(permille = 1_001)) }
        assertThrows(Failure.OutOfRange("remainingCapacityPermille")) { Engine.respond(request(permille = -1)) }
        assertThrows(Failure.OutOfRange("localTph")) { Engine.respond(request(local = -1)) }
        assertThrows(Failure.OutOfRange("usableTracks")) { Engine.escalate(fault(usableTracks = 3)) }
        assertThrows(Failure.OutOfRange("lineSpeedKmh")) { Engine.escalate(fault(lineSpeedKmh = 0)) }
        assertThrows(Failure.OutOfRange("sectionLengthM")) { Engine.escalate(fault(sectionLengthM = C.MAXIMUM_INPUT_VALUE + 1)) }
        assertThrows(Failure.OutOfRange("handoverSec")) { Engine.singleTrackCycle(section(handover = -1)) }
    }

    /** iOS also round-trips the cases through JSON; Android has no Codable, so only the values are compared. */
    @Test
    fun deterministicValues() {
        val first = Spec.standardAuditCases.map { Engine.format(it) }
        val second = Spec.standardAuditCases.map { Engine.format(it) }
        assertEquals(first, second)
        assertEquals(16, Spec.standardAuditCases.toSet().size)
        assertEquals(down, up.opposite)
        assertEquals(up, down.opposite)
    }

    // MARK: - The advisor (iOS DegradedSignalSingleTrackAdvisorTests)

    /** A network built as iOS's tests build their world: nodes, straight level edges, closures, platforms. */
    private class Railway {
        val nodes = mutableListOf<DegradedSignalNode>()
        val edges = mutableListOf<DegradedSignalTrack>()
        val closed = mutableListOf<Long>()
        val closing = mutableListOf<Long>()
        val platforms = mutableMapOf<Long, List<Long>>()
        var country = DegradedSignalNetwork.HOME_COUNTRY

        fun node(x: Long, y: Long): Long {
            val id = nodes.size + 1L
            nodes.add(DegradedSignalNode(id, DegradedSignalPoint(x, y), emptyList()))
            return id
        }

        /** A straight level edge, as `buildTrackEdge(from:to:)` lays one along an axis. */
        fun edge(from: Long, to: Long): Long {
            val id = edges.size + 1L
            val a = nodes.first { it.id == from }.position
            val b = nodes.first { it.id == to }.position
            val length = kotlin.math.abs(b.x - a.x) + kotlin.math.abs(b.y - a.y)
            edges.add(DegradedSignalTrack(id, from, to, length, midpoint = DegradedSignalPoint((a.x + b.x) / 2, (a.y + b.y) / 2)))
            for (end in listOf(from, to)) {
                val index = nodes.indexOfFirst { it.id == end }
                nodes[index] = nodes[index].copy(ends = (nodes[index].ends + id).sorted())
            }
            return id
        }

        fun close(id: Long) {
            closed.add(id)
            closed.sort()
        }

        fun network() = DegradedSignalNetwork(nodes.toList(), edges.toList(), closed.toList(), closing.toList(), platforms.toMap(), country)
    }

    /** Edge 1: 5,400 m from (10,000, 40,000) to (355,600, 40,000). */
    private fun railway(): Railway {
        val world = Railway()
        val a = world.node(10_000, 40_000)
        val b = world.node(355_600, 40_000)
        world.edge(a, b)
        return world
    }

    private fun read(
        world: Railway,
        target: Target = Target.Edge(1),
        language: AdvisorLanguage = en,
    ): DegradedSignalSingleTrackAdvisor {
        val advice = DegradedSignalSingleTrackAdvisor.make(world.network(), target, language)
        assertNotNull(advice)
        return advice!!
    }

    @Test
    fun emptyWorldAndMissingTrackHideTheCard() {
        assertNull(DegradedSignalSingleTrackAdvisor.make(DegradedSignalNetwork(), Target.Network, en))
        assertNull(DegradedSignalSingleTrackAdvisor.make(railway().network(), Target.Edge(999), en))
        // A map outside the four regions shows nothing.
        val elsewhere = railway().apply { country = "DE" }
        assertNull(DegradedSignalSingleTrackAdvisor.make(elsewhere.network(), Target.Edge(1), en))
    }

    @Test
    fun mapControlsSightRunningAndFirstBus() {
        // 5,400 m at 25 km/h takes 777.6 s. Round up before adding 60 s.
        // Three trains each way at 180 s spacing with two 240 s handovers
        // take 2,876 s per cycle, so 10,800 / 2,876 gives 3 pairs per hour.
        data class Row(val country: String, val cap: Long, val seconds: Long, val pairs: Long, val delay: Long)
        val cases = listOf(
            Row("TW", 25, 838, 3, 60), // Taiwan
            Row("HK", 22, 944, 3, 30), // Hong Kong
            Row("JP", 25, 838, 3, 45), // Japan
            Row("FI", 35, 616, 4, 60), // Finland
        )
        val world = railway()
        for (row in cases) {
            world.country = row.country
            val advice = read(world)
            assertEquals(DegradedSignalMode.NORMAL, advice.current.mode)
            assertEquals(row.cap, advice.sightKmh)
            assertEquals(row.delay, advice.activationMin)
            assertEquals(
                listOf(DegradedSignalMode.RESTRICTIVE_SIGHT, DegradedSignalMode.SUBSTITUTE_BLOCK, DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE),
                advice.comparisons.map { it.mode },
            )
            val sight = advice.comparisons.first()
            assertEquals(row.cap, sight.speedKmh)
            assertEquals(row.seconds, sight.traverseSec)
            assertEquals(row.pairs, sight.pairsPerHour)
            assertTrue(advice.bus.contains("${row.delay} min"))
            assertTrue(advice.bus.contains("70%"))
        }
    }

    @Test
    fun confirmationRequiredAndClosureOverridesAnyFault() {
        val section = DegradedSignalSingleTrackAdvisor.Section(
            DegradedSignalRegion.JAPAN, DegradedSignalLineClass.SHINKANSEN, 3_200, 285, 1,
        )
        val sight = section.estimate(en, failed = 3)
        assertEquals(DegradedSignalMode.RESTRICTIVE_SIGHT, sight.mode)
        assertEquals(30L, sight.speedKmh)
        assertEquals(DegradedSignalMode.RESTRICTIVE_SIGHT, section.estimate(en, failed = 2, confirmed = true).mode)
        val token = section.estimate(en, failed = 3, confirmed = true)
        assertEquals(DegradedSignalMode.SUBSTITUTE_BLOCK, token.mode)
        assertEquals(45L, token.speedKmh)
        assertEquals(376L, token.traverseSec)
        assertEquals(5L, token.pairsPerHour) // Decision 1559, C03
        val closed = section.estimate(en, failed = 3, confirmed = true, closed = true)
        assertEquals(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, closed.mode)
        assertEquals(0L, closed.speedKmh)
        assertNull(closed.traverseSec)
        assertEquals(0L, closed.pairsPerHour)
    }

    @Test
    fun stationUsesItsOwnPlatformAndNetworkUsesTheClosedTrack() {
        val world = railway()
        val station = 1L
        world.platforms[station] = emptyList()
        assertNull(DegradedSignalSingleTrackAdvisor.make(world.network(), Target.Station(station), en))
        val a = world.node(10_000, 50_000)
        val b = world.node(74_000, 50_000)
        val local = world.edge(a, b)
        world.platforms[station] = listOf(local)
        assertEquals(local, read(world, Target.Station(station)).edge)
        // A station signal does not change the advice.
        assertEquals(33L, read(world, Target.Station(station)).current.traverseSec)
        world.close(local)
        assertEquals(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, read(world, Target.Station(station)).current.mode)
        assertEquals(local, read(world, Target.Network).edge)
        assertEquals(DegradedSignalMode.NORMAL, read(world).current.mode)
        // A node reads the edges that end there.
        assertEquals(local, read(world, Target.Node(a)).edge)
    }

    @Test
    fun oneOfTwoTracksClosedStillHasCapacity() {
        val world = railway()
        val y = 40_000 + DegradedSignalNetwork.DOUBLE_TRACK_SPACING
        val a = world.node(355_600, y)
        val b = world.node(10_000, y)
        val other = world.edge(a, b)
        assertTrue(read(world).section.contains("Both tracks open"))
        world.close(1)
        val single = read(world)
        assertEquals(other, single.edge)
        assertEquals(6L, single.current.pairsPerHour)
        assertEquals(DegradedSignalMode.NORMAL, single.current.mode)
        assertTrue(single.section.contains("One track remains open"))
        world.close(other)
        val closed = read(world)
        assertEquals(DegradedSignalMode.FULL_CLOSURE_BUS_BRIDGE, closed.current.mode)
        assertNull(closed.current.traverseSec)
        assertEquals(0L, closed.current.pairsPerHour)
        assertTrue(closed.comparisons.isEmpty())
    }

    @Test
    fun occupiedSignalIsNotAFaultAndPendingClosureStopsNewEntries() {
        val world = railway()
        // A train on the track is not part of the snapshot: the advice is normal.
        assertEquals(DegradedSignalMode.NORMAL, read(world).current.mode)
        // Closing with a train on it: closing, not closed.
        world.closing.add(1)
        val advice = read(world)
        assertTrue(advice.section.contains("Closing"))
        assertEquals(0L, advice.current.pairsPerHour)
    }

    @Test
    fun lowerLineSpeed() {
        val slow = DegradedSignalSingleTrackAdvisor.Section(
            DegradedSignalRegion.FINLAND, DegradedSignalLineClass.CONVENTIONAL, 101, 15, 1,
        )
        val estimate = slow.estimate(en, failed = 1)
        assertEquals(15L, estimate.speedKmh)
        assertEquals(85L, estimate.traverseSec)
    }

    @Test
    fun allLanguagesAndBackgroundReadLeaveTheWorldUntouched() {
        val world = railway()
        val titles = mutableSetOf<String>()
        for (language in AdvisorLanguage.entries) {
            val before = world.network()
            val advice = DegradedSignalSingleTrackAdvisor.advisory(before, Target.Edge(1), language)
            assertNotNull(advice)
            val labels = listOf(advice!!.title, advice.section, advice.comparisonTitle, advice.token, advice.bus) +
                (listOf(advice.current) + advice.comparisons).flatMap { listOf(it.title, it.metrics) }
            assertTrue(labels.all { it.isNotEmpty() && !it.contains("{0}") })
            if (language == ja) {
                assertTrue(advice.token.contains("通票"))
                assertTrue(advice.bus.contains("バス"))
            }
            titles.add(advice.title)
            assertEquals(before, world.network())
            assertEquals(read(world, language = language), advice)
        }
        assertEquals(3, titles.size)
    }

    /** The whole card in each language, as iOS writes it from the English and Chinese and its Japanese table. */
    @Test
    fun cardTextInEachLanguage() {
        val english = read(railway())
        assertEquals("Single-track and degraded signalling advisor", english.title)
        assertEquals("Taiwan · Track #1 · 5400 m · Single track · Regional sight limit 25 km/h", english.section)
        assertEquals("Normal operation", english.current.title)
        assertEquals("110 km/h · 177 s · single track up to 6 pairs/h", english.current.metrics)
        assertEquals("normal", english.current.id)
        assertEquals("Confirmed single-track token · visibility under 400 m", english.comparisons[1].title)
        assertEquals("45 km/h · 552 s · single track up to 4 pairs/h", english.comparisons[1].metrics)
        assertEquals("No through trains · 0 pairs/h", english.comparisons[2].metrics)
        assertEquals(
            "One token allows up to 3 trains in one direction. Reverse only after all trains clear and the token returns.",
            english.token,
        )
        assertEquals(
            "Plan buses on full closure, or below 70% capacity if repairs exceed 30 min and trains cannot turn back. First bus after 60 min.",
            english.bus,
        )
        val chinese = read(railway(), Target.Network, zh)
        assertEquals("路網範例 · 台灣 · 軌段 #1 · 5400 公尺 · 單線 · 區域目視限速 25 km/h", chinese.section)
        assertEquals("自動閉塞失效 · 目視行車", chinese.comparisons[0].title)
        assertEquals("25 km/h · 通過 838 秒 · 單線每小時最多 3 對", chinese.comparisons[0].metrics)
        val japanese = read(railway(), language = ja)
        assertEquals("台湾 · 区間 #1 · 5400 m · 単線 · この地域の見通し運転の上限 25 km/h", japanese.section)
        assertEquals("110 km/h・通過に177秒・単線で毎時最大6往復", japanese.current.metrics)
        assertEquals("指令確認済みの指導通信式・視距離400 m未満", japanese.comparisons[1].title)
        assertEquals("全面運休時、または輸送力が70%未満で復旧に30分を超え、折り返せない場合はバス代行を推奨します。初便は60分後の見込みです。", japanese.bus)
    }

    /** A purchase's line sets the speed; a Japanese shinkansen system uses the shinkansen sight speed. */
    @Test
    fun purchasedLineSetsSpeedAndShinkansenClass() {
        val world = railway()
        world.country = "JP"
        val base = world.network()
        val network = base.copy(
            purchases = listOf(
                DegradedSignalPurchase(listOf(9), 7, "other:line"),
                DegradedSignalPurchase(listOf(1), 7, "jr-shinkansen:tokaido"),
            ),
            lines = listOf(DegradedSignalServiceLine(7, 285, false)),
        )
        val advice = DegradedSignalSingleTrackAdvisor.make(network, Target.Edge(1), en)!!
        assertEquals(30L, advice.sightKmh)
        assertEquals(285L, advice.current.speedKmh)
        val curved = network.copy(edges = network.edges.map { it.copy(speedLimitsKmh = listOf(160, 120)) })
        assertEquals(120L, DegradedSignalSingleTrackAdvisor.make(curved, Target.Edge(1), en)!!.current.speedKmh)
        val guideway = network.copy(edges = network.edges.map { it.copy(system = "maglev") })
        assertNull(DegradedSignalSingleTrackAdvisor.make(guideway, Target.Edge(1), en))
    }
}
