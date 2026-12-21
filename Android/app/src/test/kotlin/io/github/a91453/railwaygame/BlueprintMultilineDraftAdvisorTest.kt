package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1728: the multi-line blueprint planner, as iOS
 * `BlueprintMultilineDraftAdvisorTests` (decision 1627) and
 * `BlueprintMultilineDraftTests` (decision 1577) pin it, the same numbers.
 * The iOS tests that read SwiftUI files or open a `GameSession` are the iOS
 * screen's; the planner arithmetic of the world test is kept here.
 */
class BlueprintMultilineDraftAdvisorTest {
    private val spec = BlueprintMultilineDraftSpec
    private val engine = BlueprintMultilineDraftEngine
    private val all = BlueprintMultilineDraftSelection.ALL_PHASES
    private val only1 = BlueprintMultilineDraftSelection.PHASE1_ONLY
    private val only2 = BlueprintMultilineDraftSelection.PHASE2_AFTER_PHASE1
    private val languages = AdvisorLanguage.entries

    private fun station(id: String) = spec.stations.firstOrNull { it.id == id } ?: error("no station $id")

    private fun line(id: String) = spec.lines.firstOrNull { it.id == id } ?: error("no line $id")

    private fun draft(stations: List<String>, lines: List<String>) = BlueprintMultilineDraft(stations.map(::station), lines.map(::line))

    private fun scenario(id: String) = spec.scenarios.firstOrNull { it.id == id } ?: error("no scenario $id")

    private fun verdict(id: String) = engine.verdict(scenario(id)) ?: error("scenario $id names something unknown")

    private fun codes(issues: List<BlueprintMultilineDraftIssue>) = issues.map { it.code }

    private fun plan(id: String) = BlueprintMultilineDraftAdvisor.create(id) ?: error("no plan $id")

    private fun initial() = BlueprintMultilineDraftAdvisor.initial ?: error("no initial plan")

    private fun segment(
        meters: Long,
        tier: BlueprintMultilineDraftElevationTier,
        water: BlueprintMultilineDraftWaterCrossing,
        tracks: BlueprintMultilineDraftTrackCount,
        land: BlueprintMultilineDraftLandClass,
    ) = BlueprintMultilineDraftSegment(meters, tier, water, tracks, land, 0)

    // MARK: - The ladder and the multipliers (BlueprintMultilineDraftTests)

    @Test
    fun theLadderHasSevenTiersFromDeepTunnelToHighViaduct() {
        val tiers = BlueprintMultilineDraftElevationTier.entries
        assertEquals(listOf("deepTunnel", "cutAndCover", "cutting", "atGrade", "embankment", "viaduct", "highViaduct"), tiers.map { it.raw })
        assertEquals(listOf(-3, -2, -1, 0, 1, 2, 3), tiers.map { it.tier })
        assertEquals(listOf(180_000L, 115_000L, 52_000L, 30_000L, 41_000L, 86_000L, 132_000L), tiers.map { it.baseCreditsPerMeter })
        assertEquals(BlueprintMultilineDraftElevationTier.AT_GRADE, tiers.minBy { it.baseCreditsPerMeter })
    }

    @Test
    fun theWaterAndTrackMultipliers() {
        assertEquals(listOf(1_000L, 1_650L, 2_600L, 3_100L), BlueprintMultilineDraftWaterCrossing.entries.map { it.permille })
        assertEquals(listOf(1_000L, 1_750L, 3_150L), BlueprintMultilineDraftTrackCount.entries.map { it.permille })
        assertEquals(listOf(1, 2, 4), BlueprintMultilineDraftTrackCount.entries.map { it.tracks })
    }

    @Test
    fun eachWaterCrossingStandsOnlyOnItsTiers() {
        assertEquals(BlueprintMultilineDraftElevationTier.entries.toList(), BlueprintMultilineDraftWaterCrossing.NONE.allowedTiers)
        assertEquals(listOf(BlueprintMultilineDraftElevationTier.EMBANKMENT, BlueprintMultilineDraftElevationTier.VIADUCT, BlueprintMultilineDraftElevationTier.HIGH_VIADUCT), BlueprintMultilineDraftWaterCrossing.RIVER_BRIDGE.allowedTiers)
        assertEquals(listOf(BlueprintMultilineDraftElevationTier.VIADUCT, BlueprintMultilineDraftElevationTier.HIGH_VIADUCT), BlueprintMultilineDraftWaterCrossing.BAY_SEA_BRIDGE.allowedTiers)
        assertEquals(listOf(BlueprintMultilineDraftElevationTier.DEEP_TUNNEL), BlueprintMultilineDraftWaterCrossing.UNDERWATER_SHIELD_TUNNEL.allowedTiers)
    }

    @Test
    fun aSegmentCostRoundsHalfUp() {
        // 7 m × 41,000 × 1,650 × 1,750 / 1,000,000 = 828,712.5.
        val piece = segment(
            7, BlueprintMultilineDraftElevationTier.EMBANKMENT, BlueprintMultilineDraftWaterCrossing.RIVER_BRIDGE,
            BlueprintMultilineDraftTrackCount.DOUBLE, BlueprintMultilineDraftLandClass.NONE,
        )
        assertEquals(828_713L, engine.trackCredits(piece))
        assertEquals(1L, engine.roundDiv(5, 10))
        assertEquals(0L, engine.roundDiv(4, 10))
        assertEquals(2L, engine.ceilDiv(10, 5))
        assertEquals(3L, engine.ceilDiv(11, 5))
    }

    @Test
    fun theLandUnderATunnelIsNotBought() {
        val dry = BlueprintMultilineDraftWaterCrossing.NONE
        val double = BlueprintMultilineDraftTrackCount.DOUBLE
        val urban = BlueprintMultilineDraftLandClass.URBAN
        val tunnel = segment(2_000, BlueprintMultilineDraftElevationTier.DEEP_TUNNEL, dry, double, urban)
        val cutting = segment(2_000, BlueprintMultilineDraftElevationTier.CUT_AND_COVER, dry, double, urban)
        assertEquals(0L, engine.landCredits(tunnel))
        assertEquals(227_500_000L, engine.landCredits(cutting))
    }

    // MARK: - The sixteen standard cases

    @Test
    fun theSixteenStandardCases() {
        val cases = engine.standardCases()
        assertEquals(16, cases.size)
        assertEquals(
            listOf(
                "track.atGrade.1000m.dry.single=30000000",
                "track.deepTunnel.1000m.dry.double=315000000",
                "track.highViaduct.1000m.baySea.quadruple=1081080000",
                "track.deepTunnel.1000m.underwater.double=976500000",
                "ladder.deepTunnelOverAtGrade.permille=6000",
                "ladder.maxStack.permille=9765",
                "track.embankment.7m.river.double.roundsHalfUp=828713",
                "land.viaduct.1000m.urban.double=45500000",
                "station.underground.4platforms=1220000000",
                "funds.headroom=5500000000",
                "payback.ceil.1000000001over1000000=1001",
                "route.catalogueL1toL6.meters=31400",
                "fullNetwork.total.equalsParts=0",
                "fullNetwork.ridersPerDay=118620",
                "fullNetwork.tripMeters=2354",
                "fullNetwork.undoFee=0",
            ),
            cases.map { it.name + "=" + it.value },
        )
        assertEquals(6, cases.count { it.category == BlueprintMultilineDraftFactCategory.EXACT_MATH })
        assertEquals(10, cases.count { it.category == BlueprintMultilineDraftFactCategory.GAME_DEFAULT })
    }

    // MARK: - The twelve scenarios

    @Test
    fun theTwelveScenariosGiveTheirVerdicts() {
        assertEquals(12, spec.scenarios.size)
        assertEquals(12, spec.scenarios.map { it.id }.toSet().size)
        for (item in spec.scenarios) {
            val result = engine.verdict(item)
            assertNotNull(item.id, result)
            assertEquals(item.id, item.expected, result!!.codes)
        }
        assertEquals(4, spec.scenarios.count { it.expected == listOf("approved") })
    }

    @Test
    fun thePhaseOneCoreAndTheFullNetwork() {
        val core = verdict("phase1Core")
        assertEquals(listOf("L1", "L2", "L4"), core.cost.lineIDs)
        assertEquals(12_087_587_500L, core.cost.totalCredits)
        assertEquals(7, core.cost.stationCount)
        assertEquals(6_907L, core.estimate.paybackDays)
        assertEquals(emptyList<BlueprintMultilineDraftWarning>(), core.warnings)

        val full = verdict("fullNetworkOnCredit")
        assertEquals(23_234_757_500L, full.cost.totalCredits)
        assertEquals(9, full.cost.stationCount)
        assertEquals(118_620L, full.estimate.ridersPerDay)
        assertEquals(listOf("drawsCredit:3234757500", "slowPayback:13767"), full.warnings.map { it.code })
        assertEquals(0L, full.ledgerAfter.cashCredits)
        assertEquals(4_234_757_500L, full.ledgerAfter.creditDrawnCredits)
    }

    @Test
    fun phaseTwoAfterPhaseOnePaysOnlyWhatPhaseOneDidNotBuild() {
        val later = verdict("phase2AfterPhase1")
        assertEquals(listOf("L3", "L5", "L6"), later.cost.lineIDs)
        assertEquals("only S06 and S08 are new", 2, later.cost.stationCount)
        assertEquals(1_520_000_000L, later.cost.stationCredits)
        assertEquals(11_147_170_000L, later.cost.totalCredits)
        val core = verdict("phase1Core")
        val full = verdict("fullNetworkOnCredit")
        assertEquals("the two phases add up to the whole", full.cost.totalCredits, core.cost.totalCredits + later.cost.totalCredits)
    }

    @Test
    fun aSharedSegmentIsPaidOnce() {
        val trunk = line("L4")
        val shuttle = BlueprintMultilineDraftLine(
            "LX", 1_067, BlueprintMultilineDraftPower.DC1500_OVERHEAD, BlueprintMultilineDraftPhase.PHASE1,
            listOf("S04", "S07"), listOf(trunk.segments[0]),
        )
        val stations = listOf("S04", "S07", "S09").map(::station)
        val alone = engine.cost(BlueprintMultilineDraft(stations, listOf(trunk)), all)
        val shared = engine.cost(BlueprintMultilineDraft(stations, listOf(trunk, shuttle)), all)
        assertEquals(alone.totalCredits, shared.totalCredits)
        assertEquals(emptyList<BlueprintMultilineDraftIssue>(), engine.issues(BlueprintMultilineDraft(stations, listOf(trunk, shuttle)), all))
    }

    @Test
    fun theTotalIsTheSumOfItsPartsInEveryScenario() {
        for (item in spec.scenarios) {
            val cost = verdict(item.id).cost
            assertEquals(item.id, cost.trackCredits + cost.landCredits + cost.buildingCredits + cost.stationCredits + cost.crossoverCredits, cost.totalCredits)
        }
    }

    // MARK: - The gate

    @Test
    fun theReserveBufferIsNeverSpent() {
        val breached = verdict("reserveBreached")
        assertEquals(listOf("reserveBreached:587587500"), breached.codes)
        val item = scenario("reserveBreached")
        val lowered = BlueprintMultilineDraftLedger(
            item.ledger.cashCredits, item.ledger.creditLimitCredits, 0, item.ledger.reserveBufferCredits - 587_587_500,
        )
        val exact = engine.commit(draft(item.stationIDs, item.lineIDs), lowered, item.selection)
        assertTrue("spending down to the reserve, not into it, is allowed", exact.isApproved)
        val after = exact.ledgerAfter
        assertEquals(lowered.reserveBufferCredits, after.cashCredits + after.creditLimitCredits - after.creditDrawnCredits)
    }

    @Test
    fun aBlockedCommitLeavesTheLedgerAsItWas() {
        for (item in spec.scenarios) {
            if (item.expected == listOf("approved")) continue
            val result = verdict(item.id)
            assertFalse(item.id, result.isApproved)
            assertEquals(item.id, item.ledger, result.ledgerAfter)
            assertNull(item.id, result.receipt)
            assertEquals(item.id, emptyList<BlueprintMultilineDraftWarning>(), result.warnings)
        }
        assertEquals(listOf("insufficientFunds:2587587500"), verdict("shortOfFunds").codes)
    }

    @Test
    fun cashIsSpentBeforeCredit() {
        val receipt = verdict("phase1Core").receipt!!
        assertEquals(0L, receipt.creditDrawnCredits)
        assertEquals(12_087_587_500L, receipt.cashSpentCredits)
        val full = verdict("fullNetworkOnCredit").receipt!!
        assertEquals(20_000_000_000L, full.cashSpentCredits)
        assertEquals(3_234_757_500L, full.creditDrawnCredits)
        assertEquals(full.chargedCredits, full.cashSpentCredits + full.creditDrawnCredits)
    }

    @Test
    fun undoRestoresTheLedgerExactlyWithNoFee() {
        assertEquals(0L, BlueprintMultilineDraftSpec.UNDO_FEE_CREDITS)
        for (item in spec.scenarios) {
            if (item.expected != listOf("approved")) continue
            val result = verdict(item.id)
            val receipt = result.receipt
            assertNotNull(item.id, receipt)
            assertEquals(item.id, BlueprintMultilineDraftUndoOutcome.Restored(item.ledger), engine.undo(receipt!!, result.ledgerAfter))
            val moved = result.ledgerAfter.copy(cashCredits = result.ledgerAfter.cashCredits + 1)
            assertEquals(item.id, BlueprintMultilineDraftUndoOutcome.Stale, engine.undo(receipt, moved))
        }
    }

    // MARK: - The checks the scenarios do not reach

    @Test
    fun anIllegalGaugeAnUnanchoredGroupAndAnEmptyPhase() {
        assertEquals(listOf("illegalGauge:L11:1000"), codes(engine.issues(draft(listOf("S04", "S07", "S08", "S09"), listOf("L4", "L11")), all)))
        assertEquals(listOf("unanchored:S07"), codes(engine.issues(draft(listOf("S01", "S02", "S04", "S07", "S08"), listOf("L1", "L5")), all)))
        assertEquals(listOf("emptySelection"), codes(engine.issues(draft(listOf("S07", "S08"), listOf("L5")), only1)))
        assertEquals(listOf("unknownStation:L1:S04"), codes(engine.issues(draft(listOf("S01", "S02"), listOf("L1")), all)))
    }

    @Test
    fun phaseOneMustStandOnItsOwn() {
        // L1 (Phase 1) and L5 (Phase 2) only meet through L4 (Phase 1): fine
        // whole, and fine for Phase 1 alone, which is L1 and L4.
        val whole = draft(listOf("S01", "S02", "S04", "S07", "S08", "S09"), listOf("L1", "L4", "L5"))
        assertEquals(emptyList<BlueprintMultilineDraftIssue>(), engine.issues(whole, all))
        assertEquals(emptyList<BlueprintMultilineDraftIssue>(), engine.issues(whole, only1))
        assertEquals(1, engine.components(engine.builtLines(whole, only1)).size)
    }

    @Test
    fun malformedLines() {
        val s04 = station("S04")
        val s07 = station("S07")
        val piece = segment(
            0, BlueprintMultilineDraftElevationTier.AT_GRADE, BlueprintMultilineDraftWaterCrossing.NONE,
            BlueprintMultilineDraftTrackCount.SINGLE, BlueprintMultilineDraftLandClass.RURAL,
        )
        val bad = BlueprintMultilineDraftLine(
            "LB", 1_067, BlueprintMultilineDraftPower.DC1500_OVERHEAD, BlueprintMultilineDraftPhase.PHASE1,
            listOf("S04", "S07", "S04"), listOf(piece),
            listOf(BlueprintMultilineDraftCrossover(3, BlueprintMultilineDraftCrossoverKind.SINGLE)),
        )
        val again = BlueprintMultilineDraftLine(
            "LB", 1_067, BlueprintMultilineDraftPower.DC1500_OVERHEAD, BlueprintMultilineDraftPhase.PHASE1, listOf("S07"), emptyList(),
        )
        assertEquals(
            listOf(
                "duplicateLine:LB",
                "segmentCount:LB", "repeatStation:LB:S04", "segmentLength:LB#0", "crossoverSegment:LB#3",
                "tooFewStations:LB",
            ),
            codes(engine.issues(BlueprintMultilineDraft(listOf(s04, s07), listOf(bad, again)), all)),
        )
    }

    @Test
    fun twoLinesOnOneTrackMustBeBuiltAlike() {
        val trunk = line("L4")
        val other = segment(
            4_000, BlueprintMultilineDraftElevationTier.AT_GRADE, BlueprintMultilineDraftWaterCrossing.NONE,
            BlueprintMultilineDraftTrackCount.DOUBLE, BlueprintMultilineDraftLandClass.URBAN,
        )
        val rival = BlueprintMultilineDraftLine(
            "LR", 1_067, BlueprintMultilineDraftPower.DC1500_OVERHEAD, BlueprintMultilineDraftPhase.PHASE2, listOf("S07", "S04"), listOf(other),
        )
        val stations = listOf("S04", "S07", "S09").map(::station)
        assertEquals(listOf("sharedSegment:S04~S07"), codes(engine.issues(BlueprintMultilineDraft(stations, listOf(rival, trunk)), all)))
    }

    // MARK: - Ridership and payback

    @Test
    fun ridershipCountsCatchmentTransfersAndInterchanges() {
        val core = verdict("phase1Core").estimate
        assertEquals(97_344L, core.ridersPerDay)
        assertEquals(16_900L, core.routeMeters)
        assertEquals(2_534L, core.tripMeters)
        assertEquals(35L, core.fareCredits)
        assertEquals(3_407_040L, core.revenueCreditsPerDay)
        assertEquals(1_656_799L, core.upkeepCreditsPerDay)
        assertEquals(1_750_241L, core.netCreditsPerDay)
    }

    @Test
    fun aLineThatCannotPayItsUpkeepIsWarned() {
        val stub = BlueprintMultilineDraftLine(
            "LS", 1_067, BlueprintMultilineDraftPower.DC1500_OVERHEAD, BlueprintMultilineDraftPhase.PHASE1, listOf("S07", "S10"),
            listOf(
                segment(
                    2_000, BlueprintMultilineDraftElevationTier.AT_GRADE, BlueprintMultilineDraftWaterCrossing.NONE,
                    BlueprintMultilineDraftTrackCount.SINGLE, BlueprintMultilineDraftLandClass.RURAL,
                ),
            ),
        )
        val blueprint = BlueprintMultilineDraft(listOf(station("S07"), station("S10")), listOf(stub))
        val result = engine.commit(blueprint, spec.ampleLedger, all)
        assertTrue(result.isApproved)
        assertNull(result.estimate.paybackDays)
        assertEquals(listOf(BlueprintMultilineDraftWarning.OperatingLoss), result.warnings)
    }

    // MARK: - The fact ledger and the digest

    @Test
    fun everyGameValueIsAGameDefaultFact() {
        val keys = spec.facts.associate { it.key to it.category }
        val game = BlueprintMultilineDraftFactCategory.GAME_DEFAULT
        assertEquals(spec.facts.size, keys.size)
        for (tier in BlueprintMultilineDraftElevationTier.entries) {
            assertEquals(game, keys["tier." + tier.raw + ".base"])
            assertEquals(game, keys["tier." + tier.raw + ".footprint"])
        }
        for (water in BlueprintMultilineDraftWaterCrossing.entries) assertEquals(game, keys["water." + water.raw])
        for (tracks in BlueprintMultilineDraftTrackCount.entries) assertEquals(game, keys["tracks." + tracks.raw])
        for (item in spec.rates) assertEquals(item.key, game, keys["rate." + item.key])
        assertEquals(9, spec.facts.count { it.category == BlueprintMultilineDraftFactCategory.EXACT_MATH })
        assertEquals(58, spec.facts.size)
    }

    @Test
    fun theDigestMatchesThePinAndTheAudit() {
        assertEquals(0xCBF2_9CE4_8422_2325uL, engine.fnv1a64(""))
        assertEquals(0xAF63_DC4C_8601_EC8CuL, engine.fnv1a64("a"))
        assertEquals("canonical text moved: " + engine.hex(engine.digest()), engine.canonicalDigest, engine.digest())
        assertEquals("2168CBC7F90C1845", engine.hex(engine.canonicalDigest))
        val audit = StringsAndWiringTestSources.repositoryFile("tools/ui-checks/blueprint_multiline_draft_audit.py").readText()
        assertTrue("the audit pins another digest", audit.contains("DIGEST_PINNED = 0x" + engine.hex(engine.canonicalDigest)))
    }

    // MARK: - The planner (BlueprintMultilineDraftAdvisorTests)

    @Test
    fun allCataloguePlansLoadWithTheirPhaseAndOptionalSampleFunding() {
        assertEquals(12, spec.scenarios.size)
        assertNull(BlueprintMultilineDraftAdvisor.create("unknown"))
        for (scenario in spec.scenarios) {
            var advisor = plan(scenario.id)
            assertEquals(scenario.lineIDs, advisor.draft.lines.map { it.id })
            assertEquals(scenario.stationIDs, advisor.draft.stations.map { it.id })
            assertEquals(scenario.selection, advisor.selection)
            assertFalse(advisor.usesScenarioFunds)
            assertNull(advisor.trial)
            advisor = advisor.withScenarioFunds(true).simulate(0)
            assertEquals(scenario.id, scenario.expected, advisor.trial?.codes)
        }
    }

    @Test
    fun allFiveCostsAndTheRidershipUseTheSameSelection() {
        var advisor = initial()
        val full = advisor.quote(0)
        assertEquals(14_175_945_000L, full.cost.trackCredits)
        assertEquals(753_812_500L, full.cost.landCredits)
        assertEquals(675_000_000L, full.cost.buildingCredits)
        assertEquals(7_320_000_000L, full.cost.stationCredits)
        assertEquals(310_000_000L, full.cost.crossoverCredits)
        assertEquals(23_234_757_500L, full.cost.totalCredits)
        assertEquals(118_620L, full.estimate.ridersPerDay)
        assertEquals(13_767L, full.estimate.paybackDays)
        val atGrade = plan("seaBridgeAtGrade")
        assertEquals(
            BlueprintMultilineDraftElevationTier.entries.toSet(),
            (advisor.stretches + atGrade.stretches).map { it.segment.tier }.toSet(),
        )
        assertEquals(BlueprintMultilineDraftWaterCrossing.entries.toSet(), advisor.stretches.map { it.segment.water }.toSet())
        assertEquals(BlueprintMultilineDraftTrackCount.entries.toSet(), advisor.stretches.map { it.segment.tracks }.toSet())

        advisor = advisor.selectPhase(only1)
        val first = advisor.quote(0)
        assertEquals(listOf("L1", "L2", "L4"), first.cost.lineIDs)
        assertEquals(97_344L, first.estimate.ridersPerDay)
        assertTrue(advisor.stretches.all { it.phase == BlueprintMultilineDraftPhase.PHASE1 })
        advisor = advisor.selectPhase(only2)
        val second = advisor.quote(0)
        assertEquals(listOf("L3", "L5", "L6"), second.cost.lineIDs)
        assertEquals(2, second.cost.stationCount)
        assertEquals(1_520_000_000L, second.cost.stationCredits)
        assertEquals(5_874L, second.estimate.paybackDays)
        assertEquals(second.cost.lineIDs, advisor.stretches.map { it.lineID })
        assertEquals(full.cost.totalCredits, first.cost.totalCredits + second.cost.totalCredits)
        advisor = advisor.selectScenario("phase1Core").selectPhase(only2)
        assertTrue(advisor.stretches.isEmpty())
        assertEquals(listOf(BlueprintMultilineDraftIssue.EmptySelection), advisor.quote(0).blockers)
    }

    @Test
    fun changingAnUnderwaterTunnelToAQuadrupleSeaBridgeRepricesTheNetwork() {
        var advisor = initial()
        val tunnel = advisor.stretches.first { it.lineID == "L3" }
        assertEquals(6_347_250_000L, tunnel.trackCredits)
        assertEquals(0L, tunnel.landCredits)
        var choice = tunnel.construction.copy(water = BlueprintMultilineDraftWaterCrossing.BAY_SEA_BRIDGE)
        advisor = advisor.revise(tunnel.id, choice).simulate(40_000_000_000)
        assertEquals(listOf(BlueprintMultilineDraftIssue.WaterTier("L3", 0)), advisor.trial?.blockers)
        assertNull(advisor.trial?.receipt)
        advisor = advisor.selectPhase(only1)
        assertTrue(advisor.hasHiddenConstructionIssue(advisor.quote(0)))
        advisor = advisor.selectPhase(all)
        assertFalse(advisor.hasHiddenConstructionIssue(advisor.quote(0)))
        advisor = advisor.simulate(40_000_000_000)

        choice = choice.copy(tier = BlueprintMultilineDraftElevationTier.HIGH_VIADUCT, tracks = BlueprintMultilineDraftTrackCount.QUADRUPLE)
        advisor = advisor.revise(tunnel.id, choice)
        assertNull(advisor.trial)
        val bridge = advisor.stretches.first { it.id == tunnel.id }
        assertEquals(7_027_020_000L, bridge.trackCredits)
        assertEquals(0L, bridge.landCredits)
        val result = advisor.quote(40_000_000_000)
        assertTrue(result.isApproved)
        assertEquals(23_914_527_500L, result.cost.totalCredits)
        assertEquals(14_343L, result.estimate.paybackDays)
        assertEquals(result.cost.trackCredits, advisor.stretches.sumOf { it.trackCredits })
        assertEquals(result.cost.landCredits, advisor.stretches.sumOf { it.landCredits })
    }

    @Test
    fun sharedTrackHasOneEditorAndTheSameConstructionOnBothLines() {
        var advisor = plan("gaugeClash")
        assertEquals(2, advisor.stretches.size)
        val shared = advisor.stretches.first { it.id == "S04~S07" }
        val choice = shared.construction.copy(tracks = BlueprintMultilineDraftTrackCount.SINGLE)
        advisor = advisor.revise(shared.id, choice)
        val result = advisor.quote(0)
        assertEquals(
            listOf(BlueprintMultilineDraftIssue.CrossoverSingle("L4", 0), BlueprintMultilineDraftIssue.GaugeMix("S04~S07")),
            result.blockers,
        )
        assertEquals(result.cost.trackCredits, advisor.stretches.sumOf { it.trackCredits })
    }

    @Test
    fun cashOnlyIsAtomicEvenOneMinorUnitShortAndUndoRestoresExactly() {
        var advisor = initial()
        val cash = 23_234_757_499L
        val ledger = advisor.ledger(cash)
        assertEquals(23_234_757_499L, ledger.cashCredits)
        assertEquals(0L, ledger.creditLimitCredits)
        assertEquals(0L, ledger.reserveBufferCredits)
        assertEquals(0L, advisor.ledger(Long.MIN_VALUE).cashCredits)
        advisor = advisor.simulate(cash)
        assertEquals(listOf(BlueprintMultilineDraftIssue.InsufficientFunds(1)), advisor.trial?.blockers)
        assertEquals(ledger, advisor.trial?.ledgerAfter)
        assertNull(advisor.trial?.receipt)
        advisor = advisor.previewUndo()
        assertNull(advisor.undoOutcome)

        advisor = advisor.simulate(23_234_757_500)
        val receipt = advisor.trial?.receipt!!
        assertEquals(listOf("L1", "L2", "L3", "L4", "L5", "L6"), receipt.lineIDs)
        assertEquals(0L, receipt.after.cashCredits)
        assertEquals(0L, receipt.creditDrawnCredits)
        advisor = advisor.previewUndo()
        assertEquals(0L, BlueprintMultilineDraftSpec.UNDO_FEE_CREDITS)
        assertEquals(BlueprintMultilineDraftUndoOutcome.Restored(advisor.ledger(23_234_757_500)), advisor.undoOutcome)
    }

    @Test
    fun everyChangeInvalidatesTheReceiptAndUndo() {
        var advisor = initial().withScenarioFunds(true).simulate(0)
        assertEquals(3_234_757_500L, advisor.trial?.receipt?.creditDrawnCredits)
        advisor = advisor.previewUndo()
        assertEquals(BlueprintMultilineDraftUndoOutcome.Restored(advisor.scenario.ledger), advisor.undoOutcome)
        advisor = advisor.selectPhase(only1)
        assertNull(advisor.trial)
        assertNull(advisor.undoOutcome)
        advisor = advisor.simulate(0).selectScenario("airportExpress")
        assertNull(advisor.trial)
        assertEquals(all, advisor.selection)
        assertTrue(advisor.usesScenarioFunds)
        advisor = advisor.simulate(0).previewUndo().withScenarioFunds(false)
        assertNull(advisor.trial)
        assertNull(advisor.undoOutcome)
    }

    @Test
    fun allPickerLabelsAndReachableBlockersAreTranslated() {
        fun check(text: (AdvisorLanguage) -> String) {
            for (language in languages) {
                val rendered = text(language)
                assertFalse(rendered.isEmpty())
                assertFalse(rendered.contains("{0}"))
                if (language != AdvisorLanguage.ENGLISH) assertNotEquals(text(AdvisorLanguage.ENGLISH), rendered)
            }
        }
        check { BlueprintMultilineDraftAdvisor.title(it) }
        for (item in spec.scenarios) {
            check { BlueprintMultilineDraftAdvisor.scenarioTitle(item.id, it) }
            var advisor = plan(item.id).withScenarioFunds(true)
            for (phase in BlueprintMultilineDraftSelection.entries) {
                advisor = advisor.selectPhase(phase)
                for (issue in advisor.quote(0).blockers) check { BlueprintMultilineDraftAdvisor.reason(issue, it) }
            }
        }
        for (phase in BlueprintMultilineDraftSelection.entries) check { BlueprintMultilineDraftAdvisor.phaseTitle(phase, it) }
        for (tier in BlueprintMultilineDraftElevationTier.entries) check { BlueprintMultilineDraftAdvisor.tierTitle(tier, it) }
        for (water in BlueprintMultilineDraftWaterCrossing.entries) check { BlueprintMultilineDraftAdvisor.waterTitle(water, it) }
        for (tracks in BlueprintMultilineDraftTrackCount.entries) check { BlueprintMultilineDraftAdvisor.trackTitle(tracks, it) }
    }

    @Test
    fun theBlockersReadAsIOSWritesThem() {
        val en = AdvisorLanguage.ENGLISH
        val zh = AdvisorLanguage.TRADITIONAL_CHINESE
        val ja = AdvisorLanguage.JAPANESE
        val short = BlueprintMultilineDraftIssue.InsufficientFunds(2_587_587_500)
        assertEquals("Short by NT$ 25,875,875.00.", BlueprintMultilineDraftAdvisor.reason(short, en))
        assertEquals("資金還差 NT$ 25,875,875.00。", BlueprintMultilineDraftAdvisor.reason(short, zh))
        assertEquals("資金がNT$ 25,875,875.00不足しています。", BlueprintMultilineDraftAdvisor.reason(short, ja))
        val water = BlueprintMultilineDraftIssue.WaterTier("L9", 0)
        assertEquals("Change the crossing or elevation on L9, section 1.", BlueprintMultilineDraftAdvisor.reason(water, en))
        assertEquals("請調整 L9 第 1 段的水域工法或高程。", BlueprintMultilineDraftAdvisor.reason(water, zh))
        assertEquals("L9の第1区間の横断方法か高さを変更してください。", BlueprintMultilineDraftAdvisor.reason(water, ja))
    }

    /** iOS `testOpeningSimulatingAndUndoing…`: the planner's part, on a new game's NT$ 300,000,000.00 balance. */
    @Test
    fun simulatingAndUndoingOnANewGameBalance() {
        val balance = 30_000_000_000L
        var advisor = initial().simulate(balance)
        assertEquals(6_765_242_500L, advisor.trial?.ledgerAfter?.cashCredits)
        advisor = advisor.previewUndo()
        assertEquals(BlueprintMultilineDraftUndoOutcome.Restored(advisor.ledger(balance)), advisor.undoOutcome)
    }
}
