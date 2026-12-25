package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import io.github.a91453.railwaygame.RailICFareClearingGateEngine as Engine
import io.github.a91453.railwaygame.RailICFareClearingRegistry as Registry

/**
 * Decision 2098 (Android port of iOS decision 1566): the cross-operator IC card
 * gates. Replays all 12 scenarios and 16 standard cases, verifies clearing
 * conservation over 4,800 deterministic random events, exercises every system's
 * overdraft, lock, transfer, no-tap-in and rejection edge, and reads the Swift
 * specification and engine directly to verify zero cross-platform drift.
 */
class RailICFareClearingGateEngineTest {

    // Helpers

    private fun event(
        kind: RailICFareClearingEventKind,
        station: String = "",
        at: Int,
        amount: Int = 0,
    ) = RailICFareClearingEvent(kind = kind, stationID = station, timeSec = at, amountMinor = amount)

    private fun card(
        system: RailICFareClearingCardSystem,
        balance: Int,
        profile: RailICFareClearingRiderProfile = RailICFareClearingRiderProfile.ADULT,
    ) = RailICFareClearingCardState(
        RailICFareClearingCardSeed(cardID = "t", system = system, profile = profile, balanceMinor = balance),
    )

    private fun play(
        system: RailICFareClearingCardSystem,
        balance: Int,
        events: List<RailICFareClearingEvent>,
        profile: RailICFareClearingRiderProfile = RailICFareClearingRiderProfile.ADULT,
    ): RailICFareClearingRun = Engine.run(
        RailICFareClearingCase(
            id = "t",
            region = RailICFareClearingRegion.TAIPEI,
            title = "",
            card = RailICFareClearingCardSeed(cardID = "t", system = system, profile = profile, balanceMinor = balance),
            events = events,
            expected = "",
        ),
    )

    // Registry

    @Test
    fun registryShapeAndSelfCheck() {
        val registry = Registry.standard
        assertEquals(emptyList<String>(), Engine.selfCheck(registry))
        assertEquals(4, registry.cardRules.size)
        assertEquals(RailICFareClearingCardSystem.entries.toSet(), registry.cardRules.map { it.system }.toSet())
        assertEquals(16, registry.profileRules.size)
        assertEquals(12, Registry.standardScenarios.size)
        assertEquals(16, Registry.standardAuditCases.size)
        val ids = Engine.allStandardCases.map { it.id }
        assertEquals(28, ids.toSet().size)
        assertEquals(
            listOf(
                "card.easyCardNTD", "card.manacaSuicaJPY", "card.octopusHKD", "card.walttiEUR",
                "fares.operators", "stations.positions", "through.discounts", "transfer.windows",
                "transfer.discounts", "profile.multipliers", "scenario.numbers",
            ),
            registry.pendingAssumptions,
        )
        val math = registry.provenance
            .filter { it.kind == RailICFareClearingProvenanceKind.EXACT_MATH }
            .map { it.key }
        assertTrue("formula.clearingConservation" in math)
        assertTrue("formula.overdraft" in math)
        assertEquals(60, registry.cardRule(RailICFareClearingCardSystem.EASY_CARD_NTD)?.overdraftLimitMinor)
        assertEquals(5000, registry.cardRule(RailICFareClearingCardSystem.OCTOPUS_HKD)?.overdraftLimitMinor)
        assertEquals(0, registry.cardRule(RailICFareClearingCardSystem.MANACA_SUICA_JPY)?.overdraftLimitMinor)
        assertEquals(0, registry.cardRule(RailICFareClearingCardSystem.WALTTI_EUR)?.overdraftLimitMinor)
    }

    // Pinned cases

    @Test
    fun twelveScenariosMatchTheirSignatures() {
        for (testCase in Registry.standardScenarios) {
            assertEquals(testCase.id, testCase.expected, Engine.run(testCase).signature)
        }
    }

    @Test
    fun sixteenAuditCasesMatchTheirSignatures() {
        for (testCase in Registry.standardAuditCases) {
            assertEquals(testCase.id, testCase.expected, Engine.run(testCase).signature)
        }
        assertEquals(emptyList<String>(), Engine.mismatches())
    }

    @Test
    fun digestIsPinned() {
        assertEquals(Registry.EXPECTED_DIGEST, Engine.signatureDigest())
        assertEquals("cbf29ce484222325", Engine.fnv1a64(""))
        assertEquals("af63dc4c8601ec8c", Engine.fnv1a64("a"))
    }

    @Test
    fun theDecisionListsEverySignature() {
        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/1566.md").readText()
        assertTrue(doc.startsWith("### 1566. "))
        for (testCase in Engine.allStandardCases) {
            assertTrue(testCase.id, "| `${testCase.id}` |" in doc)
            assertTrue(testCase.id, "`${testCase.expected}`" in doc)
        }
        assertTrue("`${Registry.EXPECTED_DIGEST}`" in doc)
        for (key in Registry.standard.pendingAssumptions) {
            assertTrue(key, "`$key`" in doc)
        }
    }

    // Clearing identity

    @Test
    fun everyStandardChargeConserves() {
        var charges = 0
        for (testCase in Engine.allStandardCases) {
            for (step in Engine.run(testCase).steps) {
                val charge = step.charge ?: continue
                charges += 1
                assertTrue("${testCase.id}: ${charge.signature}", charge.conserves)
                assertEquals(testCase.id, charge.concessionMinor - charge.transferDiscountMinor, charge.netPaidMinor)
            }
        }
        assertTrue(charges >= 30)
    }

    @Test
    fun deterministicRandomTripsConserve() {
        val registry = Registry.standard
        var seed = 1566uL
        fun next(bound: Int): Int {
            seed = seed * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((seed shr 33) % bound.toULong()).toInt()
        }
        var charges = 0
        for (round in 0 until 400) {
            val system = RailICFareClearingCardSystem.entries[round % 4]
            val profile = RailICFareClearingRiderProfile.entries[next(4)]
            val stations = registry.stations.filter { station -> registry.operatorRecord(station.operatorID)?.system == system }
            val rule = registry.cardRule(system) ?: error("missing rule")
            val issued = Engine.issue(
                RailICFareClearingCardSeed(cardID = "r$round", system = system, profile = profile, balanceMinor = next(3000)),
                registry = registry,
            )
            var state = (issued as? RailICFareClearingResult.Success)?.value ?: error("cannot issue")
            var time = 18_000
            repeat(12) {
                time += next(2400)
                val roll = next(10)
                val kind = when {
                    roll < 4 -> RailICFareClearingEventKind.TAP_IN
                    roll < 8 -> RailICFareClearingEventKind.TAP_OUT
                    roll < 9 -> RailICFareClearingEventKind.TOP_UP
                    else -> RailICFareClearingEventKind.COUNTER_CLEAR
                }
                val stationID = if (kind == RailICFareClearingEventKind.TAP_IN || kind == RailICFareClearingEventKind.TAP_OUT) {
                    stations[next(stations.size)].id
                } else {
                    ""
                }
                val ev = event(kind, stationID, at = time, amount = next(800) + 1)
                when (val result = Engine.process(state, ev, registry = registry)) {
                    is RailICFareClearingResult.Success -> {
                        val outcome = result.value
                        val charge = outcome.step.charge
                        if (charge != null) {
                            charges += 1
                            assertTrue(charge.signature, charge.conserves)
                            assertTrue(charge.netPaidMinor >= 0)
                            assertEquals(
                                charge.netPaidMinor,
                                charge.allocations.sumOf { it.minorUnits } + charge.clearingFeeMinor,
                            )
                        }
                        assertTrue(outcome.state.balanceMinor >= -rule.overdraftLimitMinor)
                        if (outcome.state.balanceMinor < 0) {
                            assertNotEquals(RailICFareClearingLock.NONE, outcome.state.lock)
                        }
                        if (outcome.step.gate != RailICFareClearingGateVerdict.OPEN &&
                            outcome.step.gate != RailICFareClearingGateVerdict.SERVICE &&
                            outcome.step.charge == null
                        ) {
                            assertEquals(state.balanceMinor, outcome.state.balanceMinor)
                        }
                        state = outcome.state
                    }
                    is RailICFareClearingResult.Failure -> {
                        assertEquals(
                            "only a gated pair without a through rule is refused here",
                            RailICFareClearingRejection.NO_THROUGH_ROUTE,
                            result.reason,
                        )
                    }
                }
            }
        }
        assertTrue(charges > 300)
    }

    // Rules at their edges

    @Test
    fun legFareConcessionAndAllocation() {
        val registry = Registry.standard
        val trtc = requireNotNull(registry.operatorRecord("trtc"))
        assertEquals(20, Engine.legFare(trtc, meters = 5_000))
        assertEquals(25, Engine.legFare(trtc, meters = 5_001))
        assertEquals(65, Engine.legFare(trtc, meters = 400_000))
        assertEquals(200, Engine.concession(1590, system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.SENIOR, registry = registry))
        assertEquals(285, Engine.concession(571, system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.CHILD, registry = registry))
        assertEquals(listOf(4, 3), Engine.allocate(7, weights = listOf(1, 1)))
        assertEquals(listOf(296, 269), Engine.allocate(565, weights = listOf(320, 290)))
        assertEquals(listOf(5, 0), Engine.allocate(5, weights = listOf(0, 0)))
        assertEquals(emptyList<Int>(), Engine.allocate(5, weights = emptyList()))
        for (total in 0 until 500 step 7) {
            for (weights in listOf(listOf(3, 5), listOf(1, 1, 1), listOf(270, 270), listOf(0, 9), listOf(17))) {
                val shares = Engine.allocate(total, weights = weights)
                assertEquals(total, shares.sum())
                assertTrue((shares.minOrNull() ?: 0) >= 0)
            }
        }
        // Large minor amounts stay overflow-safe (matching 64-bit Swift Int).
        assertEquals(
            100_000_000,
            Engine.concession(100_000_000, system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, registry = registry),
        )
        assertEquals(
            listOf(50_000_000, 50_000_000),
            Engine.allocate(100_000_000, weights = listOf(100_000_000, 100_000_000)),
        )
    }

    @Test
    fun overdraftEdgeOfEverySystem() {
        // EasyCard: A1 to A12 is 150; 90 leaves exactly -60, 89 is one short.
        val easyAllowed = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            90,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "tymetro-a1", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "tymetro-a12", at = 2000)),
        )
        assertEquals(RailICFareClearingGateVerdict.OPEN, easyAllowed.steps.lastOrNull()?.gate)
        assertEquals(-60, easyAllowed.finalState?.balanceMinor)
        assertEquals(RailICFareClearingLock.TOP_UP, easyAllowed.finalState?.lock)
        assertEquals(60, easyAllowed.steps.lastOrNull()?.charge?.overdraftUsedMinor)
        val easyBlocked = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            89,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "tymetro-a1", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "tymetro-a12", at = 2000)),
        )
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_TOP_UP, easyBlocked.steps.lastOrNull()?.gate)
        assertEquals(1, easyBlocked.steps.lastOrNull()?.needMinor)
        assertEquals(89, easyBlocked.finalState?.balanceMinor)
        assertNotNull("the trip stays open until the fare is paid", easyBlocked.finalState?.openEntry)

        // manaca: no overdraft. Iwakura to Fushimi is 570.
        val manacaExact = play(
            RailICFareClearingCardSystem.MANACA_SUICA_JPY,
            570,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "subway-fushimi", at = 2000)),
        )
        assertEquals(0, manacaExact.finalState?.balanceMinor)
        assertEquals(RailICFareClearingLock.NONE, manacaExact.finalState?.lock)
        val manacaShort = play(
            RailICFareClearingCardSystem.MANACA_SUICA_JPY,
            569,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "subway-fushimi", at = 2000)),
        )
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_TOP_UP, manacaShort.steps.lastOrNull()?.gate)
        assertEquals(1, manacaShort.steps.lastOrNull()?.needMinor)

        // Octopus: the highest fare, 6000, from 1000 leaves exactly -5000.
        assertEquals(
            -5000,
            play(RailICFareClearingCardSystem.OCTOPUS_HKD, 1000, listOf(event(RailICFareClearingEventKind.TAP_OUT, "mtr-yuen-long", at = 100))).finalState?.balanceMinor,
        )
        assertEquals(
            1,
            play(RailICFareClearingCardSystem.OCTOPUS_HKD, 999, listOf(event(RailICFareClearingEventKind.TAP_OUT, "mtr-yuen-long", at = 100))).steps.lastOrNull()?.needMinor,
        )

        // Waltti: no overdraft; the station to Keskusta is 320.
        val walttiExact = play(
            RailICFareClearingCardSystem.WALTTI_EUR,
            320,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "linkkari-keskusta", at = 900)),
        )
        assertEquals(0, walttiExact.finalState?.balanceMinor)
        val walttiShort = play(
            RailICFareClearingCardSystem.WALTTI_EUR,
            320,
            listOf(event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 100), event(RailICFareClearingEventKind.TAP_OUT, "linkkari-napapiiri", at = 900)),
        )
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_TOP_UP, walttiShort.steps.lastOrNull()?.gate)
        assertEquals(150, walttiShort.steps.lastOrNull()?.needMinor)
    }

    @Test
    fun lockedAndShortCardsCannotEnter() {
        val locked = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            0,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "tymetro-a1", at = 100),
                event(RailICFareClearingEventKind.TAP_OUT, "tymetro-a3", at = 900),
                event(RailICFareClearingEventKind.TAP_IN, "tymetro-a3", at = 1000),
                event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = 60),
                event(RailICFareClearingEventKind.TAP_IN, "tymetro-a3", at = 1200),
            ),
        )
        assertEquals(
            listOf(
                RailICFareClearingGateVerdict.OPEN,
                RailICFareClearingGateVerdict.OPEN,
                RailICFareClearingGateVerdict.BLOCKED_LOCKED,
                RailICFareClearingGateVerdict.SERVICE,
                RailICFareClearingGateVerdict.OPEN,
            ),
            locked.steps.map { it.gate },
        )
        assertEquals(
            RailICFareClearingGateVerdict.BLOCKED_BALANCE,
            play(RailICFareClearingCardSystem.MANACA_SUICA_JPY, 169, listOf(event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 100))).steps.lastOrNull()?.gate,
        )
        assertEquals(
            RailICFareClearingGateVerdict.OPEN,
            play(RailICFareClearingCardSystem.MANACA_SUICA_JPY, 170, listOf(event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 100))).steps.lastOrNull()?.gate,
        )
        assertEquals(
            RailICFareClearingGateVerdict.BLOCKED_BALANCE,
            play(RailICFareClearingCardSystem.WALTTI_EUR, 319, listOf(event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 100))).steps.lastOrNull()?.gate,
        )
        assertEquals(
            RailICFareClearingGateVerdict.OPEN,
            play(RailICFareClearingCardSystem.OCTOPUS_HKD, 0, listOf(event(RailICFareClearingEventKind.TAP_IN, "mtr-tuen-mun", at = 100))).steps.lastOrNull()?.gate,
        )
    }

    @Test
    fun noTapInPolicyOfEverySystem() {
        val easy = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            100,
            listOf(event(RailICFareClearingEventKind.TAP_OUT, "trtc-zhongshan", at = 100), event(RailICFareClearingEventKind.TAP_IN, "trtc-zhongshan", at = 200)),
        )
        assertEquals(listOf(RailICFareClearingGateVerdict.OPEN, RailICFareClearingGateVerdict.BLOCKED_LOCKED), easy.steps.map { it.gate })
        assertEquals(RailICFareClearingLock.REVIEW, easy.finalState?.lock)
        assertEquals(listOf("trtc"), easy.steps.firstOrNull()?.charge?.allocations?.map { it.partyID })

        val manaca = play(
            RailICFareClearingCardSystem.MANACA_SUICA_JPY,
            1000,
            listOf(event(RailICFareClearingEventKind.TAP_OUT, "subway-fushimi", at = 100)),
        )
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_NO_ENTRY, manaca.steps.firstOrNull()?.gate)
        assertNull(manaca.steps.firstOrNull()?.charge)
        assertEquals(1000, manaca.finalState?.balanceMinor)

        val octopus = play(
            RailICFareClearingCardSystem.OCTOPUS_HKD,
            10_000,
            listOf(event(RailICFareClearingEventKind.TAP_OUT, "lr-siu-hong", at = 100)),
        )
        assertEquals(800, octopus.steps.firstOrNull()?.charge?.netPaidMinor)
        assertEquals(RailICFareClearingLock.NONE, octopus.finalState?.lock)

        val waltti = play(
            RailICFareClearingCardSystem.WALTTI_EUR,
            1000,
            listOf(event(RailICFareClearingEventKind.TAP_OUT, "linkkari-keskusta", at = 100)),
        )
        assertEquals(520, waltti.steps.firstOrNull()?.charge?.netPaidMinor)
    }

    @Test
    fun sameStationWindowEdges() {
        fun exit(system: RailICFareClearingCardSystem, station: String, after: Int): RailICFareClearingStepKind? =
            play(
                system,
                5000,
                listOf(event(RailICFareClearingEventKind.TAP_IN, station, at = 100), event(RailICFareClearingEventKind.TAP_OUT, station, at = 100 + after)),
            ).steps.lastOrNull()?.kind

        assertEquals(RailICFareClearingStepKind.SAME_FREE, exit(RailICFareClearingCardSystem.EASY_CARD_NTD, "trtc-ximen", after = 300))
        assertEquals(RailICFareClearingStepKind.SAME_CHARGED, exit(RailICFareClearingCardSystem.EASY_CARD_NTD, "trtc-ximen", after = 301))
        assertEquals(RailICFareClearingStepKind.SAME_FREE, exit(RailICFareClearingCardSystem.OCTOPUS_HKD, "mtr-yuen-long", after = 1200))
        assertEquals(RailICFareClearingStepKind.SAME_CHARGED, exit(RailICFareClearingCardSystem.OCTOPUS_HKD, "mtr-yuen-long", after = 1201))
        assertEquals(RailICFareClearingStepKind.SAME_CHARGED, exit(RailICFareClearingCardSystem.MANACA_SUICA_JPY, "subway-fushimi", after = 301))
    }

    @Test
    fun transferWindowAndChain() {
        val free = play(
            RailICFareClearingCardSystem.OCTOPUS_HKD,
            10_000,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "mtr-yuen-long", at = 100),
                event(RailICFareClearingEventKind.TAP_OUT, "mtr-tuen-mun", at = 1000),
                event(RailICFareClearingEventKind.TAP_IN, "lr-tuen-mun", at = 2800),
                event(RailICFareClearingEventKind.TAP_OUT, "lr-siu-hong", at = 3400),
            ),
        )
        assertEquals(0, free.steps.lastOrNull()?.charge?.netPaidMinor)
        val late = play(
            RailICFareClearingCardSystem.OCTOPUS_HKD,
            10_000,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "mtr-yuen-long", at = 100),
                event(RailICFareClearingEventKind.TAP_OUT, "mtr-tuen-mun", at = 1000),
                event(RailICFareClearingEventKind.TAP_IN, "lr-tuen-mun", at = 2801),
                event(RailICFareClearingEventKind.TAP_OUT, "lr-siu-hong", at = 3400),
            ),
        )
        assertEquals(0, late.steps.lastOrNull()?.charge?.transferDiscountMinor)
        assertEquals(1801, late.steps.lastOrNull()?.charge?.transferGapSec)
        // Waltti allows three transfers in a row within the hour; the fifth trip pays again.
        val chain = play(
            RailICFareClearingCardSystem.WALTTI_EUR,
            5000,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 100),
                event(RailICFareClearingEventKind.TAP_OUT, "linkkari-keskusta", at = 200),
                event(RailICFareClearingEventKind.TAP_IN, "linkkari-keskusta", at = 300),
                event(RailICFareClearingEventKind.TAP_OUT, "linkkari-station", at = 400),
                event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 500),
                event(RailICFareClearingEventKind.TAP_OUT, "linkkari-keskusta", at = 600),
                event(RailICFareClearingEventKind.TAP_IN, "linkkari-keskusta", at = 700),
                event(RailICFareClearingEventKind.TAP_OUT, "linkkari-station", at = 800),
                event(RailICFareClearingEventKind.TAP_IN, "linkkari-station", at = 900),
                event(RailICFareClearingEventKind.TAP_OUT, "linkkari-keskusta", at = 1000),
            ),
        )
        assertEquals(listOf(320, 0, 0, 0, 320), chain.steps.mapNotNull { it.charge?.netPaidMinor })
    }

    @Test
    fun throughDiscountIsCappedAndNeverNegative() {
        val modifiedThrough = Registry.standard.throughRules.mapIndexed { index, rule ->
            if (index == 0) rule.copy(throughDiscountMinor = 100_000) else rule
        }
        val registry = Registry.standard.copy(throughRules = modifiedThrough)
        val run = Engine.run(
            RailICFareClearingCase(
                id = "cap",
                region = RailICFareClearingRegion.NAGOYA,
                title = "",
                card = RailICFareClearingCardSeed(cardID = "x", system = RailICFareClearingCardSystem.MANACA_SUICA_JPY, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 2000),
                events = listOf(
                    event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 100),
                    event(RailICFareClearingEventKind.TAP_OUT, "subway-fushimi", at = 2000),
                ),
                expected = "",
            ),
            registry = registry,
        )
        val charge = run.steps.lastOrNull()?.charge
        assertEquals("never more than the cheaper leg", 290, charge?.throughDiscountMinor)
        assertEquals(320, charge?.netPaidMinor)
        assertEquals(true, charge?.conserves)
    }

    @Test
    fun missedOutAndCounterClearEdgeCases() {
        // Missed tap-out that exceeds overdraft blocks tap-in, preserves openEntry and advances lastEventSec.
        val blockedMissed = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            100,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "tra-taipei", at = 1000),
                event(RailICFareClearingEventKind.TAP_IN, "tra-banqiao", at = 2000),
            ),
        )
        assertEquals(RailICFareClearingStepKind.MISSED_OUT, blockedMissed.steps.lastOrNull()?.kind)
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_TOP_UP, blockedMissed.steps.lastOrNull()?.gate)
        assertEquals(240, blockedMissed.steps.lastOrNull()?.needMinor)
        assertEquals("tra-taipei", blockedMissed.finalState?.openEntry?.stationID)
        assertEquals(2000, blockedMissed.finalState?.lastEventSec)

        // Missed tap-out that pushes EasyCard negative charges penalty and locks card (blockedLocked).
        val negativeMissed = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            350,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "tra-taipei", at = 1000),
                event(RailICFareClearingEventKind.TAP_IN, "tra-banqiao", at = 2000),
            ),
        )
        assertEquals(RailICFareClearingStepKind.MISSED_OUT, negativeMissed.steps.lastOrNull()?.kind)
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_LOCKED, negativeMissed.steps.lastOrNull()?.gate)
        assertEquals(-50, negativeMissed.finalState?.balanceMinor)
        assertEquals(RailICFareClearingLock.TOP_UP, negativeMissed.finalState?.lock)
        assertNull(negativeMissed.finalState?.openEntry)

        // Missed tap-out on manaca leaving balance < baseFare blocks with blockedBalance.
        val shortAfterMissed = play(
            RailICFareClearingCardSystem.MANACA_SUICA_JPY,
            1300,
            listOf(
                event(RailICFareClearingEventKind.TAP_IN, "meitetsu-iwakura", at = 1000),
                event(RailICFareClearingEventKind.TAP_IN, "meitetsu-inuyama", at = 2000),
            ),
        )
        assertEquals(RailICFareClearingStepKind.MISSED_OUT, shortAfterMissed.steps.lastOrNull()?.kind)
        assertEquals(RailICFareClearingGateVerdict.BLOCKED_BALANCE, shortAfterMissed.steps.lastOrNull()?.gate)
        assertEquals(100, shortAfterMissed.finalState?.balanceMinor)
        assertNull(shortAfterMissed.finalState?.openEntry)

        // Counter clear on a card with negative balance transitions REVIEW -> TOP_UP; top-up while REVIEW stays REVIEW.
        val negativeReview = play(
            RailICFareClearingCardSystem.EASY_CARD_NTD,
            10,
            listOf(
                event(RailICFareClearingEventKind.TAP_OUT, "trtc-zhongshan", at = 1000),
                event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = 10),
                event(RailICFareClearingEventKind.COUNTER_CLEAR, at = 1200),
                event(RailICFareClearingEventKind.TOP_UP, at = 1300, amount = 45),
            ),
        )
        assertEquals(
            listOf(
                RailICFareClearingLock.REVIEW,
                RailICFareClearingLock.REVIEW,
                RailICFareClearingLock.TOP_UP,
                RailICFareClearingLock.NONE,
            ),
            negativeReview.steps.map { it.lockAfter },
        )
        assertEquals(0, negativeReview.finalState?.balanceMinor)
    }

    // Rejections

    @Test
    fun everyRejectionLeavesTheCardAsItWas() {
        val open = card(RailICFareClearingCardSystem.EASY_CARD_NTD, 100)
        val entered = (Engine.process(open, event(RailICFareClearingEventKind.TAP_IN, "tra-taipei", at = 1000)) as? RailICFareClearingResult.Success)?.value
            ?: error("tap-in failed")
        val refusals = listOf(
            event(RailICFareClearingEventKind.TAP_OUT, "nowhere", at = 1100) to RailICFareClearingRejection.UNKNOWN_STATION,
            event(RailICFareClearingEventKind.TAP_OUT, "meitetsu-iwakura", at = 1100) to RailICFareClearingRejection.CARD_NOT_ACCEPTED,
            event(RailICFareClearingEventKind.TAP_OUT, "tra-songshan", at = -1) to RailICFareClearingRejection.NEGATIVE_TIME,
            event(RailICFareClearingEventKind.TAP_OUT, "tra-songshan", at = 172_801) to RailICFareClearingRejection.TIME_OUT_OF_RANGE,
            event(RailICFareClearingEventKind.TAP_OUT, "tra-songshan", at = 999) to RailICFareClearingRejection.TIME_WENT_BACKWARDS,
            event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = 0) to RailICFareClearingRejection.NON_POSITIVE_AMOUNT,
            event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = -100) to RailICFareClearingRejection.NON_POSITIVE_AMOUNT,
            event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = 100_000_000) to RailICFareClearingRejection.AMOUNT_OUT_OF_RANGE,
            event(RailICFareClearingEventKind.TOP_UP, at = 1100, amount = Int.MAX_VALUE) to RailICFareClearingRejection.AMOUNT_OUT_OF_RANGE,
            event(RailICFareClearingEventKind.TAP_OUT, "trtc-zhongshan", at = 1100) to RailICFareClearingRejection.NO_THROUGH_ROUTE,
        )
        for ((ev, reason) in refusals) {
            when (val got = Engine.process(entered.state, ev)) {
                is RailICFareClearingResult.Success -> fail("$ev passed: ${got.value.step.signature}")
                is RailICFareClearingResult.Failure -> assertEquals("$ev", reason, got.reason)
            }
        }
        for (seed in listOf(
            RailICFareClearingCardSeed(cardID = "", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 0),
            RailICFareClearingCardSeed(cardID = "n", system = RailICFareClearingCardSystem.EASY_CARD_NTD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = -1),
            RailICFareClearingCardSeed(cardID = "n", system = RailICFareClearingCardSystem.OCTOPUS_HKD, profile = RailICFareClearingRiderProfile.ADULT, balanceMinor = 100_000_001),
        )) {
            assertEquals(
                "reject:invalidCard",
                Engine.run(RailICFareClearingCase(id = "x", region = RailICFareClearingRegion.TAIPEI, title = "", card = seed, events = emptyList(), expected = "")).signature,
            )
        }
        val stopped = Engine.run(Registry.standardAuditCases[12])
        assertEquals(RailICFareClearingRejection.UNKNOWN_STATION, stopped.rejection)
        assertEquals("trtc-zhongshan", stopped.finalState?.openEntry?.stationID)
    }

    @Test
    fun selfCheckReportsBrokenRegistries() {
        val empty = Registry.standard.copy(cardRules = emptyList())
        assertTrue(Engine.selfCheck(empty).any { it == "no card rule for easyCardNTD" })
        val dupStations = Registry.standard.copy(stations = Registry.standard.stations + Registry.standard.stations.first())
        assertTrue("a station id is used twice" in Engine.selfCheck(dupStations))
        val badThrough = Registry.standard.copy(
            throughRules = listOf(Registry.standard.throughRules.first().copy(throughDiscountMinor = -1)),
        )
        assertTrue(Engine.selfCheck(badThrough).any { it.startsWith("through rule ") })
        val badTransfer = Registry.standard.copy(
            transferRules = listOf(Registry.standard.transferRules.first().copy(maxChain = 9)),
        )
        assertTrue(Engine.selfCheck(badTransfer).any { it.startsWith("transfer rule ") })
    }

    // Cross-platform zero-drift checks against Swift sources

    private val swiftSpecRaw = StringsAndWiringTestSources
        .repositoryFile("Sources/GamePresentation/RailICFareClearingGateSpec.swift")
        .readText()
    private val swiftEngineRaw = StringsAndWiringTestSources
        .repositoryFile("Sources/GamePresentation/RailICFareClearingGateEngine.swift")
        .readText()
    private val swiftSpec = swiftSpecRaw.replace(Regex("//.*"), "")
    private val swiftEngine = swiftEngineRaw.replace(Regex("//.*"), "")

    private fun swiftEnumCases(source: String, enumName: String): List<String> {
        val body = source.substringAfter("enum $enumName:").substringBefore("\n}")
        return Regex("""(?m)^\s+case (\w+)\b""").findAll(body).map { it.groupValues[1] }.toList()
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        assertEquals(RailICFareClearingCardSystem.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingCardSystem"))
        assertEquals(RailICFareClearingRegion.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingRegion"))
        assertEquals(RailICFareClearingRiderProfile.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingRiderProfile"))
        assertEquals(RailICFareClearingMissingEntryPolicy.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingMissingEntryPolicy"))
        assertEquals(RailICFareClearingTransferAnchor.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingTransferAnchor"))
        assertEquals(RailICFareClearingTransferMode.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingTransferMode"))
        assertEquals(RailICFareClearingProvenanceKind.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingProvenanceKind"))
        assertEquals(RailICFareClearingEventKind.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingEventKind"))
        assertEquals(RailICFareClearingLock.entries.map { it.rawValue }, swiftEnumCases(swiftSpec, "RailICFareClearingLock"))
        assertEquals(RailICFareClearingStepKind.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "RailICFareClearingStepKind"))
        assertEquals(RailICFareClearingGateVerdict.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "RailICFareClearingGateVerdict"))
        assertEquals(RailICFareClearingRejection.entries.map { it.rawValue }, swiftEnumCases(swiftEngine, "RailICFareClearingRejection"))
    }

    @Test
    fun everySwiftConstantAndDigestMatches() {
        val body = swiftSpec.substringAfter("enum RailICFareClearingConstants {").substringBefore("\n}")
        val swiftConstants = Regex("""static let (\w+) = ([\d_]+)""").findAll(body)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toInt() }
        val here = mapOf(
            "permilleDenominator" to RailICFareClearingConstants.PERMILLE_DENOMINATOR,
            "maxAmountMinor" to RailICFareClearingConstants.MAX_AMOUNT_MINOR,
            "maxTimeSec" to RailICFareClearingConstants.MAX_TIME_SEC,
            "maxMeters" to RailICFareClearingConstants.MAX_METERS,
            "maxChainLimit" to RailICFareClearingConstants.MAX_CHAIN_LIMIT,
        )
        assertEquals(here, swiftConstants)
        val digestMatch = Regex("""static let expectedDigest = "([0-9a-f]+)"""").find(swiftSpec)
        assertEquals(Registry.EXPECTED_DIGEST, digestMatch?.groupValues?.get(1))
    }

    @Test
    fun everySwiftRegistryTableMatchesVerbatim() {
        val std = Registry.standard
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

        for (r in std.cardRules) {
            val swiftCall = "RailICFareClearingCardRule(system:.${r.system.rawValue},currency:\"${r.currency}\"," +
                "minorPerMajor:${r.minorPerMajor},clearingHouseID:\"${r.clearingHouseID}\"," +
                "clearingFeePermille:${r.clearingFeePermille},entryMinimumMinor:${r.entryMinimumMinor}," +
                "entryNeedsBaseFare:${r.entryNeedsBaseFare},overdraftLimitMinor:${r.overdraftLimitMinor}," +
                "sameStationWindowSec:${r.sameStationWindowSec},missingEntryPolicy:.${r.missingEntryPolicy.rawValue}," +
                "missingEntryPenaltyMinor:${r.missingEntryPenaltyMinor})"
            assertTrue("cardRule ${r.system.rawValue}", swiftCall in compactSpec)
        }
        assertEquals(std.cardRules.size, Regex("RailICFareClearingCardRule\\(").findAll(compactSpec).count())

        for (o in std.operators) {
            val swiftCall = "RailICFareClearingOperator(id:\"${o.id}\",system:.${o.system.rawValue},name:\"${o.name}\"," +
                "baseFareMinor:${o.baseFareMinor},baseMeters:${o.baseMeters}," +
                "stepMeters:${o.stepMeters},stepFareMinor:${o.stepFareMinor},maxFareMinor:${o.maxFareMinor})"
            assertTrue("operator ${o.id}", swiftCall in compactSpec)
        }
        assertEquals(std.operators.size, Regex("RailICFareClearingOperator\\(").findAll(compactSpec).count())

        for (s in std.stations) {
            val swiftCall = "RailICFareClearingStation(id:\"${s.id}\",operatorID:\"${s.operatorID}\"," +
                "name:\"${s.name}\",positionMeters:${s.positionMeters})"
            assertTrue("station ${s.id}", swiftCall in compactSpec)
        }
        assertEquals(std.stations.size, Regex("RailICFareClearingStation\\(").findAll(compactSpec).count())

        for (t in std.throughRules) {
            val swiftCall = "RailICFareClearingThroughRule(id:\"${t.id}\",operatorA:\"${t.operatorA}\"," +
                "boundaryStationA:\"${t.boundaryStationA}\",operatorB:\"${t.operatorB}\"," +
                "boundaryStationB:\"${t.boundaryStationB}\",throughDiscountMinor:${t.throughDiscountMinor})"
            assertTrue("throughRule ${t.id}", swiftCall in compactSpec)
        }
        assertEquals(std.throughRules.size, Regex("RailICFareClearingThroughRule\\(").findAll(compactSpec).count())

        for (t in std.transferRules) {
            val swiftCall = "RailICFareClearingTransferRule(id:\"${t.id}\",fromOperatorID:\"${t.fromOperatorID}\"," +
                "toOperatorID:\"${t.toOperatorID}\",windowSec:${t.windowSec},anchor:.${t.anchor.rawValue}," +
                "mode:.${t.mode.rawValue},discountMinor:${t.discountMinor},maxChain:${t.maxChain})"
            assertTrue("transferRule ${t.id}", swiftCall in compactSpec)
        }
        assertEquals(std.transferRules.size, Regex("RailICFareClearingTransferRule\\(").findAll(compactSpec).count())

        for (p in std.profileRules) {
            val swiftCall = "RailICFareClearingProfileRule(system:.${p.system.rawValue},profile:.${p.profile.rawValue}," +
                "permille:${p.permille},capMinor:${p.capMinor})"
            assertTrue("profileRule ${p.system.rawValue}/${p.profile.rawValue}", swiftCall in compactSpec)
        }
        assertEquals(std.profileRules.size, Regex("RailICFareClearingProfileRule\\(").findAll(compactSpec).count())

        for (p in std.provenance) {
            val swiftCall = "RailICFareClearingProvenance(key:\"${p.key}\",kind:.${p.kind.rawValue},note:\"${p.note}\")"
            assertTrue("provenance ${p.key}", swiftCall in compactSpec)
        }
        assertEquals(std.provenance.size, Regex("RailICFareClearingProvenance\\(").findAll(compactSpec).count())

        for (c in Engine.allStandardCases) {
            val eventsSwift = c.events.joinToString(",") { e ->
                "RailICFareClearingEvent(kind:.${e.kind.rawValue},stationID:\"${e.stationID}\",timeSec:${e.timeSec},amountMinor:${e.amountMinor})"
            }
            val swiftCall = "RailICFareClearingCase(id:\"${c.id}\",region:.${c.region.rawValue},title:\"${c.title}\"," +
                "card:RailICFareClearingCardSeed(cardID:\"${c.card.cardID}\",system:.${c.card.system.rawValue}," +
                "profile:.${c.card.profile.rawValue},balanceMinor:${c.card.balanceMinor})," +
                "events:[$eventsSwift,],expected:\"${c.expected}\")"
            assertTrue("case ${c.id}", swiftCall in compactSpec)
        }
        assertEquals(Engine.allStandardCases.size, Regex("RailICFareClearingCase\\(").findAll(compactSpec).count())
    }

    /**
     * Locks the Swift specification and engine without comments or whitespace.
     * When either Swift file changes, carry the change over and update this lock.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        fun lock(code: String) = Engine.fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals(
            "RailICFareClearingGateSpec.swift changed: carry it over, then update this lock",
            "82c108b4d6afd73c",
            lock(swiftSpec),
        )
        assertEquals(
            "RailICFareClearingGateEngine.swift changed: carry it over, then update this lock",
            "e0ec24cd1ac2bb88",
            lock(swiftEngine),
        )
    }

    @Test
    fun kotlinSourcesAreWholeNumbersAndPlainKotlinOnly() {
        for (name in listOf("RailICFareClearingGateSpec.kt", "RailICFareClearingGateEngine.kt")) {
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
