package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTerminalEntryDirection.DOWNBOUND
import io.github.a91453.railwaygame.Map3DTerminalEntryDirection.UPBOUND
import io.github.a91453.railwaygame.Map3DTerminalTrackKind.DEAD_END_TERMINUS
import io.github.a91453.railwaygame.Map3DTerminalTrackKind.THROUGH_TERMINAL
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.Map3DCoastUnderpassEngine as Engine
import io.github.a91453.railwaygame.Map3DCoastUnderpassRegistry as Registry
import io.github.a91453.railwaygame.Map3DPierAvoidanceStrategy as Strategy
import io.github.a91453.railwaygame.Map3DPierMergeVerdict as Verdict
import io.github.a91453.railwaygame.Map3DTerminalHandoffEntry as Entry
import io.github.a91453.railwaygame.Map3DTerminalHandoffKey as Key
import io.github.a91453.railwaygame.Map3DUnderpassIssue as Issue
import io.github.a91453.railwaygame.Map3DUnderpassRamp as Ramp

/**
 * Decision 2051: Android's coast, underpass, pier and terminal contract, held to
 * iOS's `Map3DCoastUnderpassElevationSpec.swift` and `...Engine.swift`. The first
 * part is iOS's own tests by their names, the second what the compiled Swift
 * engine answers and what iOS's tests leave open, the third reads the Swift source.
 */
class Map3DCoastUnderpassElevationEngineTest {
    private val spec = repository("Sources/GamePresentation/Map3DCoastUnderpassElevationSpec.swift")
    private val engine = repository("Sources/GamePresentation/Map3DCoastUnderpassElevationEngine.swift")

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun water(kind: Map3DCoastWaterKind, rawLevelMM: Long, vararg shoreCornersMM: Long) =
        Engine.coastalDatum(Map3DCoastWaterSample(kind, rawLevelMM, shoreCornersMM.toList()))

    private fun underpass(
        roadClass: Map3DUnderpassRoadClass, headroom: Long, water: Long? = null, gate: Boolean = false, crest: Long = 0,
        ramp: Ramp? = Ramp(runMM = 60_000, dropMM = 3_000), floor: Long = -5_000,
    ): Map3DUnderpassResult {
        val top = floor + Registry.PAVEMENT_MM + headroom + Registry.DECK_SLAB_MM
        return Engine.validateUnderpass(Map3DUnderpassInput(roadClass, floor, top, listOfNotNull(ramp), water, gate, crest))
    }

    private fun pier(left: Long, right: Long, slide: Long? = null, span: Long = 30_000, foot: Long = 1_000) =
        Engine.classifyPier(Map3DPierAvoidanceInput(foot, left, right, span, slide))

    private fun entry(
        station: String, direction: Map3DTerminalEntryDirection, edge: Long, kind: Map3DTerminalTrackKind = DEAD_END_TERMINUS,
        bidirectional: Boolean = true, turnback: Boolean = true, lock: Long = 1, effective: Long = 160_000, overrun: Long = 10_000,
        consist: Long = 150_000,
    ) = Entry(Key(station, direction, edge), kind, bidirectional, turnback, lock, effective, overrun, consist)

    // region iOS's own tests

    @Test fun registryConstantsMatchTheirTableAndExactSums() {
        assertEquals(constantsHere(), Registry.constants.associate { constant(it.key) to it.value })
        assertEquals("no name twice", 28, Registry.constants.size)
        assertEquals(Registry.ARTERIAL_STACK_MM, Engine.requiredStackMM(Map3DUnderpassRoadClass.ARTERIAL))
        assertEquals(Registry.URBAN_STACK_MM, Engine.requiredStackMM(Map3DUnderpassRoadClass.URBAN))
        assertEquals(Registry.LIGHT_STACK_MM, Engine.requiredStackMM(Map3DUnderpassRoadClass.LIGHT))
        assertEquals(Registry.PORTAL_MAX_SPAN_MM, 2 * Registry.PORTAL_HALF_REACH_MM)
        assertEquals(Registry.FLOOD_SAFETY_LINE_ABOVE_WATER_MM, Registry.TIDE_BAND_MM + Registry.COASTAL_FREEBOARD_MM)
        for (row in Registry.constants.filter { it.basis == Map3DCoastUnderpassBasis.EXACT_MATH }) assertTrue(row.key, row.key.endsWith("MM"))
        assertEquals(Map3DCoastUnderpassBasis.GAME_DEFAULT, Registry.constant("coastalFreeboardMM")?.basis)
        assertEquals(Map3DCoastUnderpassBasis.INHERITED_DECISION, Registry.constant("tideBandMM")?.basis)
        assertNull(Registry.constant("missing"))
    }

    @Test fun scenariosCoverEveryCaseOnceInThreeRegions() {
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.cases.size)
        assertEquals(12, Registry.scenarios.map { it.id }.toSet().size)
        assertEquals(Map3DCoastUnderpassRegion.entries.toSet(), Registry.scenarios.map { it.region }.toSet())
        assertEquals((1..16).map { "CU${it.toString().padStart(2, '0')}" }, Registry.cases.map { it.id })
        assertEquals(Registry.cases.map { it.id }, Registry.scenarios.flatMap { it.caseIDs }.sorted())
        for (case in Registry.cases) assertTrue(case.id, case.id in Registry.scenarios.first { it.id == case.scenarioID }.caseIDs)
    }

    /** iOS writes the registry as JSON and reads it back; here nothing is written, so only that an equal copy is equal and answers the same. */
    @Test fun registryRoundTripsThroughCodable() {
        for (case in Registry.cases) {
            assertEquals(case, case.copy())
            assertEquals(Engine.digest(case), Engine.digest(case.copy()))
        }
        assertEquals(Registry.scenarios, Registry.scenarios.map { it.copy(caseIDs = it.caseIDs.toList()) })
    }

    @Test fun openWaterSnapsToTheSeaWithinTheOneMetreTideBand() {
        for (kind in listOf(Map3DCoastWaterKind.OPEN_SEA, Map3DCoastWaterKind.TIDAL_ESTUARY, Map3DCoastWaterKind.RIVER)) {
            val atBand = water(kind, 1_000)
            assertEquals(kind.rawValue, 0, atBand.levelMM)
            assertTrue(kind.rawValue, atBand.tideSnapped)
            val above = water(kind, 1_001)
            assertEquals(kind.rawValue, 1_001, above.levelMM)
            assertFalse(kind.rawValue, above.tideSnapped)
            assertEquals(kind.rawValue, 0, water(kind, -2_000).levelMM)
        }
    }

    @Test fun closedLakeDropsCornersMoreThanThirtyMetresBelowTheMedian() {
        // Lower median 100_000: 70_000 is exactly 30 m below and stays, 69_999 is a hole.
        val lake = water(Map3DCoastWaterKind.CLOSED_LAKE, 0, 100_000, 101_000, 70_000, 69_999, 102_000)
        assertEquals(70_000, lake.levelMM)
        assertEquals(1, lake.faultCornersDropped)
        val tight = water(Map3DCoastWaterKind.CLOSED_LAKE, 0, 100_000, 101_000, 70_001, 102_000)
        assertEquals(70_001, tight.levelMM)
        assertEquals(0, tight.faultCornersDropped)
    }

    @Test fun closedLakeNeverLiesBelowTheSeaAndNeedsAShore() {
        val lagoon = water(Map3DCoastWaterKind.CLOSED_LAKE, 0, -500, -300, -200)
        assertEquals(Registry.SEA_DATUM_MM, lagoon.levelMM)
        assertTrue(lagoon.clampedToSea)
        assertEquals(listOf(Map3DCoastDatumIssue.EMPTY_SHORE), water(Map3DCoastWaterKind.CLOSED_LAKE, 0).issues)
    }

    @Test fun underpassClearanceThresholdsByRoadClass() {
        val clearances = listOf(4_700L, 4_500L, 3_000L)
        for ((roadClass, clearance) in Map3DUnderpassRoadClass.entries.zip(clearances)) {
            assertEquals(roadClass.rawValue, emptyList<Issue>(), underpass(roadClass, clearance).issues)
            assertEquals(roadClass.rawValue, listOf(Issue.CLEARANCE_CONFLICT), underpass(roadClass, clearance - 1).issues)
            assertEquals(roadClass.rawValue, clearance, underpass(roadClass, clearance).headroomMM)
        }
    }

    @Test fun floodLineNeedsAGateAndPumpWithFreeboard() {
        val urban = Map3DUnderpassRoadClass.URBAN
        // Floor just below water + tide band: needs protection.
        assertEquals(listOf(Issue.FLOOD_RISK_UNPROTECTED), underpass(urban, 4_500, water = 0, floor = 999).issues)
        assertEquals(emptyList<Issue>(), underpass(urban, 4_500, water = 0, floor = 1_000).issues)
        assertEquals(emptyList<Issue>(), underpass(urban, 4_500, water = 0, gate = true, crest = 2_200, floor = -3_000).issues)
        assertEquals(listOf(Issue.FREEBOARD_VIOLATION), underpass(urban, 4_500, water = 0, gate = true, crest = 2_199, floor = -3_000).issues)
        assertNull(underpass(urban, 4_500, floor = -30_000).floodLineMM)
        assertEquals(3_000L, underpass(urban, 4_500, water = 2_000, gate = true, crest = 4_200).floodLineMM)
    }

    @Test fun rampGradeIsRoundedUpAndLimitedByClass() {
        val arterial = Map3DUnderpassRoadClass.ARTERIAL
        val light = Map3DUnderpassRoadClass.LIGHT
        assertEquals(emptyList<Issue>(), underpass(arterial, 4_700, ramp = Ramp(60_000, 4_800)).issues)
        val over = underpass(arterial, 4_700, ramp = Ramp(60_000, 4_801))
        assertEquals(81, over.steepestRampPermille)
        assertEquals(listOf(Issue.RAMP_TOO_STEEP), over.issues)
        assertEquals(emptyList<Issue>(), underpass(light, 3_000, ramp = Ramp(10_000, 1_200)).issues)
        assertEquals(listOf(Issue.RAMP_TOO_STEEP), underpass(light, 3_000, ramp = Ramp(10_000, 1_201)).issues)
        assertEquals(listOf(Issue.INVALID_GEOMETRY), underpass(Map3DUnderpassRoadClass.URBAN, 4_500, ramp = Ramp(0, 1)).issues)
    }

    @Test fun carriagewayClearanceBoundaryIsOneHundredMillimetres() {
        val clear = pier(left = 1_100, right = 8_000)
        assertEquals(0, clear.intrusionMM)
        assertEquals(Strategy.KEEP_IN_PLACE, clear.strategy)
        val touching = pier(left = 1_099, right = 8_000)
        assertEquals(1, touching.intrusionMM)
        assertNotEquals(Strategy.KEEP_IN_PLACE, touching.strategy)
    }

    @Test fun slideIsWholeStepsWithinThreeTenthsOfASpan() {
        // 0.3 of a 30 m span is 9 m; 8_001 mm rounds up to 9 whole steps and fits.
        val slid = pier(left = -50_000, right = 50_000, slide = 8_001)
        assertEquals(Strategy.SLIDE_ALONG_SPAN, slid.strategy)
        assertEquals(9_000, slid.slideMM)
        assertEquals(Strategy.SLIDE_ALONG_SPAN, pier(left = -50_000, right = 50_000, slide = 9_000).strategy)
        // 9_001 mm rounds up to 10 steps, past 0.3 of the span; a crossing road leaves no side or portal.
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = -50_000, right = 50_000, slide = 9_001).strategy)
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = -50_000, right = 50_000, slide = 0, span = 0).strategy)
    }

    @Test fun hammerheadThenPortalThenBlocked() {
        val aside = pier(left = -1_900, right = 5_000)
        assertEquals(Strategy.HAMMERHEAD_ASIDE, aside.strategy)
        assertEquals(3_000, aside.offsetMM)
        assertEquals(Strategy.PORTAL_FRAME, pier(left = -1_901, right = 5_000).strategy)
        val portal = pier(left = -15_100, right = 15_100)
        assertEquals(Strategy.PORTAL_FRAME, portal.strategy)
        assertEquals(Registry.PORTAL_MAX_SPAN_MM, portal.portalSpanMM)
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = -15_100, right = 15_101).strategy)
    }

    private fun verdict(first: Map3DPierOwner, second: Map3DPierOwner, spacing: Long, parallel: Long = 1_000) =
        Engine.mergeVerdict(Map3DPierMergeInput(first, second, spacing, parallel))

    @Test fun roadPiersMergeOnlyInsideTheWindow() {
        val road = Map3DPierOwner.ROAD
        assertEquals(Verdict.MERGE, verdict(road, road, 1_500))
        assertEquals(Verdict.TOO_CLOSE, verdict(road, road, 1_499))
        assertEquals(Verdict.MERGE, verdict(road, road, 8_600))
        assertEquals(Verdict.TOO_FAR, verdict(road, road, 8_601))
        assertEquals(Verdict.MERGE, verdict(road, road, 4_000, 900))
        assertEquals(Verdict.NOT_PARALLEL, verdict(road, road, 4_000, 899))
    }

    @Test fun railwayAndRoadPiersNeverMerge() {
        val railway = Map3DPierOwner.RAILWAY
        for (spacing in listOf(0L, 1_500, 4_000, 8_600)) {
            assertEquals(Verdict.RAILWAY_AND_ROAD_MERGE_FORBIDDEN, verdict(railway, Map3DPierOwner.ROAD, spacing))
            assertEquals(Verdict.RAILWAY_AND_ROAD_MERGE_FORBIDDEN, verdict(Map3DPierOwner.ROAD, railway, spacing))
        }
        assertEquals(Verdict.RAILWAY_PAIR_DEFERRED_TO_DECISION1417, verdict(railway, railway, 4_000))
    }

    @Test fun indexLooksUpByCompositeKey() {
        val rows = (1L..500).map { entry("s${it % 25}", if (it % 2 == 0L) UPBOUND else DOWNBOUND, it) }
        val (index, findings) = Map3DTerminalHandoffIndex.build(rows)
        assertEquals(emptyList<Map3DTerminalHandoffFinding>(), findings)
        assertEquals(500, index.count)
        assertEquals(rows.map { it.key }.sorted(), index.sortedKeys)
        val key = Key("s7", DOWNBOUND, 257)
        assertEquals(Map3DTerminalHandoffLookup.Found(rows[256]), index.lookupTerminalHandoff(key, 160_000))
        assertEquals(
            Map3DTerminalHandoffLookup.Rejected(Map3DTerminalHandoffIssue.TRAIN_TOO_LONG_FOR_PLATFORM),
            index.lookupTerminalHandoff(key, 160_001),
        )
        assertEquals(Map3DTerminalHandoffLookup.Missing, index.lookupTerminalHandoff(Key("s7", UPBOUND, 257), 1))
    }

    @Test fun indexRejectsDuplicatesMislabelsShortPlatformsAndMargins() {
        val findings = Engine.validateTerminalIndex(
            listOf(
                entry("a", UPBOUND, 1),
                entry("a", UPBOUND, 1, consist = 1),
                entry("a", UPBOUND, 2, bidirectional = false),
                entry("a", UPBOUND, 3, turnback = false),
                entry("a", UPBOUND, 4, effective = 140_000),
                entry("a", UPBOUND, 5, overrun = 9_999),
                entry("a", UPBOUND, 6, kind = THROUGH_TERMINAL, overrun = 4_999),
                entry("a", UPBOUND, 7, kind = THROUGH_TERMINAL, overrun = 5_000),
                entry("a", UPBOUND, 8, lock = 0),
            ),
        )
        assertEquals(
            listOf(
                "duplicateHandoffKey@a/upbound/1",
                "turnbackOnUnidirectionalTrack@a/upbound/2",
                "deadEndWithoutTurnback@a/upbound/3",
                "trainTooLongForPlatform@a/upbound/4",
                "insufficientOverrunMargin@a/upbound/5",
                "insufficientOverrunMargin@a/upbound/6",
                "invalidThroatLockGroup@a/upbound/8",
            ),
            findings.map { "${it.issue.rawValue}@${it.key.label}" },
        )
    }

    @Test fun standardCasesMatchTheirExpectedDigests() {
        assertEquals(emptyList<String>(), Engine.mismatchedCases())
        for (case in Registry.cases) assertEquals(case.id, case.expected, Engine.digest(case))
        assertEquals("a wrong line is told", listOf("CU02"), Engine.mismatchedCases(listOf(Registry.cases[0], Registry.cases[1].copy(expected = ""))))
    }

    /** The checker's 16 lines, and decision 1509's. */
    @Test fun standardCasesMatchThePythonCheckerVerbatim() {
        val digests = Registry.cases.map(Engine::digest)
        val python = repository("tools/map3d-preview/coast_underpass_elevation_audit.py").substringAfter("EXPECTED_DIGESTS = (\n").substringBefore("\n)\n")
        assertEquals(python.lines().map { it.trim().removeSurrounding("\"", "\",") }, digests)
        assertEquals(repository("docs/decisions/1509.md").substringAfter("```text\n").substringBefore("\n```").lines(), digests)
    }

    /** A test added on iOS turns this red until it is here too. */
    @Test fun everyIosTestIsHere() {
        val here = javaClass.declaredMethods.map { it.name.lowercase() }.toSet()
        val ios = all("""func test(\w+)\(\)""", repository("Tests/GamePresentationTests/Map3DCoastUnderpassElevationTests.swift")).map { it[0] }
        assertEquals(18, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it.lowercase() !in here })
    }

    // endregion

    // region What the compiled Swift engine answers, and what iOS's tests leave open

    /** The draws of decision 2051's Swift program, number for number. */
    private class Draw {
        private var state = 2051uL
        fun below(limit: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % limit.toULong()).toInt()
        }
        fun <T> one(of: List<T>): T = of[below(of.size)]
        fun flag() = below(2) == 0

        /** 1 mm short, exact, or 1 mm over. */
        fun near(value: Long): Long = value + below(3) - 1
    }

    /** Decision 2051's 60,000 made-up questions, 12,000 of a kind, their numbers on and beside every threshold. */
    private fun answers(): Map<String, List<String>> {
        val far = 5_000_000_000L
        val stations = listOf("", "a", "ab", "B", "é", "e\u0301", "Z\u0323\u0307", "Z\u0307\u0323", "\u212B", "\u00C5", "台北", "～", "𠮷")
        val draw = Draw()

        fun water(): Map3DCoastUnderpassCaseInput {
            val kind = if (draw.flag()) Map3DCoastWaterKind.CLOSED_LAKE else draw.one(Map3DCoastWaterKind.entries)
            val raw = draw.near(draw.one(listOf(0, 1_000, -2_000, far, -far)))
            val shore = draw.one(listOf(0, 1_000, 30_000, 747_000, -20_000, far))
            val corners = List(draw.below(9)) { draw.near(shore + draw.one(listOf(0, 0, 400, 2_000, 90_000, -30_000, -60_000))) }
            return Map3DCoastUnderpassCaseInput.CoastDatum(Map3DCoastWaterSample(kind, raw, corners))
        }

        fun underpass(): Map3DCoastUnderpassCaseInput {
            val roadClass = draw.one(Map3DUnderpassRoadClass.entries)
            val level = draw.one(listOf(0, -700, 2_000, 748_000, far))
            val floor = draw.near(level + draw.one(listOf(1_000, -4_500, 9_000)))
            val top = draw.near(floor + 1_000 + draw.one(listOf(4_700, 4_500, 3_000, -200)))
            val ramps = List(draw.below(4)) {
                val run = draw.one(listOf(10_000L, 60_000, 33_333, 3_000_000_000, 1, 0, -1))
                Ramp(run, draw.near(run * draw.one(listOf(0, 50, 80, 80, 120)) / 1_000))
            }
            val near = draw.below(4) > 0
            val gate = draw.below(3) > 0
            val crest = draw.near(level + draw.one(listOf(2_200, 2_200, 1_000)))
            return Map3DCoastUnderpassCaseInput.Underpass(Map3DUnderpassInput(roadClass, floor, top, ramps, if (near) level else null, gate, crest))
        }

        fun pier(): Map3DCoastUnderpassCaseInput {
            val foot = draw.one(listOf(1_000L, 1_000, 1_450, 2_900, 6_000, 1, 0, -1))
            // The road's edge on the left; the right one is its mirror image.
            fun edge() = draw.near(draw.one(listOf(foot - 2_900, foot + 100, -foot - 100, -15_100, -15_100, -50_000, -far, foot + 3_100, -draw.below(16_000).toLong())))
            val left = edge()
            val right = -edge()
            val span = draw.one(listOf(30_000L, 29_999, 30_001, 3_333, 3_334, 20_000_000_000, 1, 0, -1))
            val slides = draw.below(3) == 0
            val need = draw.near(draw.one(listOf(0L, 1_000, 5_400, 9_000, far)))
            return Map3DCoastUnderpassCaseInput.PierAvoidance(Map3DPierAvoidanceInput(foot, left, right, span, if (slides) need else null))
        }

        fun merge(): Map3DCoastUnderpassCaseInput {
            val first = if (draw.below(8) == 0) Map3DPierOwner.RAILWAY else Map3DPierOwner.ROAD
            val second = if (draw.below(8) == 0) Map3DPierOwner.RAILWAY else Map3DPierOwner.ROAD
            val spacing = draw.near(draw.one(listOf(1_500, 8_600, 4_000, 7_000, 0, far)))
            return Map3DCoastUnderpassCaseInput.PierMerge(Map3DPierMergeInput(first, second, spacing, draw.near(draw.one(listOf(900L, 1_000, 0)))))
        }

        fun key() = Key(draw.one(stations), draw.one(Map3DTerminalEntryDirection.entries), draw.one(listOf(1L, 2, -far)))

        fun terminal(): Map3DCoastUnderpassCaseInput {
            val entries = List(draw.below(8)) {
                val key = key()
                val kind = draw.one(Map3DTerminalTrackKind.entries)
                val bothWays = draw.below(4) > 0
                val turnback = draw.below(4) > 0
                val lock = draw.one(listOf(1L, 2, 0, -1, far))
                val length = draw.one(listOf(160_000L, 160_000, 0, far))
                val margin = draw.near(draw.one(listOf(10_000L, 5_000, 0)))
                Entry(key, kind, bothWays, turnback, lock, length, margin, draw.near(draw.one(listOf(length, 1, 120_000))))
            }
            val key = if (entries.isNotEmpty() && draw.below(4) > 0) draw.one(entries).key else key()
            return Map3DCoastUnderpassCaseInput.TerminalIndex(Map3DTerminalIndexInput(entries, key, draw.near(draw.one(listOf(160_000, 0, far)))))
        }

        fun line(index: Int, input: Map3DCoastUnderpassCaseInput): String {
            val text = Engine.digest(Map3DCoastUnderpassCase("Q$index", "", input, ""))
            if (input !is Map3DCoastUnderpassCaseInput.TerminalIndex) return text
            return "$text|" + Map3DTerminalHandoffIndex.build(input.input.entries).index.sortedKeys.joinToString(" ") { it.label }
        }

        return mapOf("water" to ::water, "underpass" to ::underpass, "pier" to ::pier, "merge" to ::merge, "terminal" to ::terminal)
            .mapValues { (_, question) -> List(12_000) { line(it, question()) } }
    }

    /**
     * Against the digests the iOS engine itself printed when it was compiled and
     * run (the program is in decision 2051, section 4).
     */
    @Test fun theAnswersAreTheCompiledSwiftEngines() {
        assertEquals(SWIFT_ANSWERS, answers().mapValues { (_, lines) -> fnv1a64(lines.joinToString("") { "$it\n" }) })
    }

    /** The questions reach every issue, strategy and verdict, so equal answers mean something. */
    @Test fun theQuestionsReachEveryAnswer() {
        val said = answers().values.flatten().flatMap { it.split('|', '=', '+', '@', '/') }.toSet()
        val possible = Map3DCoastDatumIssue.entries.map { it.rawValue } + Issue.entries.map { it.rawValue } + Strategy.entries.map { it.rawValue } +
            Verdict.entries.map { it.rawValue } + Map3DTerminalHandoffIssue.entries.map { it.rawValue } + listOf("missing", "rejected", "deadEndTerminus", "throughTerminal")
        assertEquals(emptyList<String>(), possible.filter { it !in said })
    }

    /** iOS's Int has 64 bits: 2,148 m of drop times 1,000 does not fit in 32. */
    @Test fun numbersPast32BitsAreIoss() {
        val long = underpass(Map3DUnderpassRoadClass.URBAN, 4_500, ramp = Ramp(runMM = 40_000_000, dropMM = 2_148_000))
        assertEquals(54, long.steepestRampPermille)
        val slid = pier(left = -50_000, right = 50_000, slide = 5_000_000_000, span = 20_000_000_000)
        assertEquals(5_000_000_000, slid.slideMM)
    }

    /** Where Swift stops the app, this throws; the last number that Swift answers is answered. */
    @Test fun numbersPast64BitsAreRefused() {
        val most = Long.MAX_VALUE
        val least = Long.MIN_VALUE
        fun refused(question: () -> Unit) {
            assertThrows(ArithmeticException::class.java) { question() }
        }
        val urban = Map3DUnderpassRoadClass.URBAN

        assertEquals(most, water(Map3DCoastWaterKind.RIVER, most).levelMM)
        assertEquals(0, water(Map3DCoastWaterKind.CLOSED_LAKE, 0, least, least).levelMM)
        assertEquals(1, water(Map3DCoastWaterKind.CLOSED_LAKE, 0, -most, 0, 1).faultCornersDropped)
        refused { water(Map3DCoastWaterKind.CLOSED_LAKE, 0, least, 0, 1) }

        fun ramp(drop: Long) = underpass(urban, 4_500, ramp = Ramp(runMM = 1, dropMM = drop))
        assertEquals(most / 1_000 * 1_000, ramp(most / 1_000).steepestRampPermille)
        refused { ramp(most / 1_000 + 1) }
        fun flooded(water: Long, gate: Boolean) = underpass(urban, 4_500, water = water, gate = gate)
        assertEquals(most, flooded(most - 1_000, gate = false).floodLineMM)
        refused { flooded(most - 999, gate = false) }
        assertEquals(most - 1_200, flooded(most - 2_200, gate = true).floodLineMM)
        refused { flooded(most - 2_199, gate = true) }
        fun deep(floor: Long, top: Long) = Engine.validateUnderpass(Map3DUnderpassInput(urban, floor, top, emptyList(), null, false, 0))
        assertEquals(most, deep(least + 1_000, 1_999).headroomMM)
        refused { deep(least + 1_000, 2_000) }
        refused { deep(most - 199, 0) }
        refused { deep(0, least + 799) }

        refused { pier(left = -1, right = 1, foot = most - 99) }
        refused { pier(left = -50_000, right = 50_000, slide = most) }
        refused { pier(left = -50_000, right = 50_000, slide = 0, span = most / 300 + 1) }
        assertEquals(Strategy.SLIDE_ALONG_SPAN, pier(left = -50_000, right = 50_000, slide = 0, span = most / 300).strategy)
        refused { pier(left = least + 1_099, right = 50_000) }
        refused { pier(left = least + 1_100, right = 50_000) }
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = least + 1_101, right = 50_000).strategy)
        refused { pier(left = least + 900, right = 50_000, foot = 1) }
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = least + 901, right = 50_000, foot = 1).strategy)
        refused { pier(left = -50_000, right = most - 1_099) }
        assertEquals(Strategy.COLLISION_BLOCKED, pier(left = -50_000, right = most - 1_100).strategy)
    }

    @Test fun anUnderpassNeedsAGoodRampAndTellsEverythingInOrder() {
        val none = underpass(Map3DUnderpassRoadClass.URBAN, 4_500, ramp = null)
        assertEquals(listOf(Issue.INVALID_GEOMETRY), none.issues)
        assertEquals(0, none.steepestRampPermille)
        val ramps = listOf(Ramp(10_000, -1), Ramp(10_000, 900), Ramp(10_000, 100))
        fun all(gate: Boolean) = Engine.validateUnderpass(Map3DUnderpassInput(Map3DUnderpassRoadClass.URBAN, 0, 0, ramps, 0, gate, 0))
        assertEquals("the good ramps still count", 90, all(gate = true).steepestRampPermille)
        assertEquals(
            listOf(Issue.INVALID_GEOMETRY, Issue.CLEARANCE_CONFLICT, Issue.FLOOD_RISK_UNPROTECTED, Issue.RAMP_TOO_STEEP), all(gate = false).issues,
        )
        assertEquals(listOf(Issue.INVALID_GEOMETRY, Issue.CLEARANCE_CONFLICT, Issue.FREEBOARD_VIOLATION, Issue.RAMP_TOO_STEEP), all(gate = true).issues)
    }

    /** Swift compares text by its characters, a Kotlin String by its UTF-16 halves. */
    @Test fun stationIdsAreTheSameAndSortAsInSwift() {
        val typed = entry("Caf\u00E9", UPBOUND, 1)
        val (index, findings) = Map3DTerminalHandoffIndex.build(listOf(typed, entry("Cafe\u0301", UPBOUND, 1)))
        assertEquals(listOf(Map3DTerminalHandoffIssue.DUPLICATE_HANDOFF_KEY), findings.map { it.issue })
        assertEquals("the finding keeps its own spelling", "Cafe\u0301/upbound/1", findings.single().key.label)
        assertEquals(Map3DTerminalHandoffLookup.Found(typed), index.lookupTerminalHandoff(Key("Cafe\u0301", UPBOUND, 1), 1))
        // Asked directly: in a map a different hash hides an equals that is wrong.
        assertEquals(Key("Caf\u00E9", UPBOUND, 1), Key("Cafe\u0301", UPBOUND, 1))
        for (other in listOf(Key("Cafe", UPBOUND, 1), Key("Caf\u00E9", DOWNBOUND, 1), Key("Caf\u00E9", UPBOUND, 2))) assertNotEquals(typed.key, other)
        val sorted = listOf("", "Z", "a", "ab", "台北", "～", "𠮷")
        assertEquals(sorted, sorted.reversed().map { Key(it, UPBOUND, 1) }.sorted().map { it.stationID })
        assertEquals("upbound first, then the edge", listOf(2L, 10, 1), listOf(Key("a", DOWNBOUND, 1), Key("a", UPBOUND, 10), Key("a", UPBOUND, 2)).sorted().map { it.trackEdgeID })
    }

    // endregion

    // region Held to iOS's source

    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()
    private fun plain(text: String) = text.replace(Regex("""(?<=\d)_(?=\d)"""), "")

    /** `seaDatumMM` as Kotlin writes a constant: `SEA_DATUM_MM`. */
    private fun constant(name: String) = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    private fun constantsHere(): Map<String, Long> = Registry::class.java.declaredFields.filter { it.type.isPrimitive && "$" !in it.name }
        .associate { it.name to (it.get(null) as Number).toLong() }

    /** Every constant is iOS's, and there is none here that iOS has not. */
    @Test fun theConstantsAreIoss() {
        val ios = all("""(?m)^    static let (\w+) = (.+)$""", spec).associate { constant(it[0]) to plain(it[1]).toLong() }
        assertEquals(28, ios.size)
        assertEquals(ios, constantsHere())
    }

    private fun swift(value: Any?): String = when (value) {
        null -> "nil"
        is String -> "\"$value\""
        is Enum<*> -> ".${value.javaClass.getMethod("getRawValue").invoke(value)}"
        is List<*> -> value.joinToString(", ", "[", "]") { swift(it) }
        is Map3DCoastUnderpassCaseInput -> {
            val name = value.javaClass.simpleName.replaceFirstChar { it.lowercase() }
            ".$name(${swift(value.javaClass.declaredFields.single { !Modifier.isStatic(it.modifiers) }.also { it.isAccessible = true }.get(value))})"
        }
        is Long, is Boolean -> "$value"
        else -> fields(value.javaClass).joinToString(", ", "${value.javaClass.simpleName}(", ")") { "${it.name}: ${swift(it.apply { isAccessible = true }.get(value))}" }
    }

    /** What a type holds: its fields in order, without the key's canonical spelling, which is worked out from its id. */
    private fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && it.name != "canonicalStationID" }

    /** Each table of the registry, written as iOS writes it, with nothing left over. */
    @Test fun theTablesAreIoss() {
        for ((name, rows) in listOf("constants" to Registry.constants, "scenarios" to Registry.scenarios, "cases" to Registry.cases)) {
            val ios = plain(spec.substringAfter("static let $name: [").substringAfter("[\n").substringBefore("\n    ]\n")).lines()
            assertEquals(name, ios, rows.map { "        ${swift(it)}," })
        }
    }

    /** Decision 1509's table of constants has the same names, values, units and bases. */
    @Test fun theConstantsAreDecision1509s() {
        val units = mapOf("mm" to "millimetre", "‰" to "permille", "格" to "count")
        val rows = all("""(?m)^\| `(\w+)` \| ([\d_]+) \| (\S+) \| (\w+) \|""", repository("docs/decisions/1509.md"))
        assertEquals(
            rows.map { (key, value, unit, basis) -> listOf(key, plain(value), units[unit], basis) },
            Registry.constants.map { listOf(it.key, "${it.value}", it.unit.rawValue, it.basis.rawValue) },
        )
    }

    /** Every enum's cases in order. */
    @Test fun theKindsAreIoss() {
        val ios = all("""(?s)(?m)^enum (\w+): String,[^{]*\{(.*?)^\}""", spec + "\n" + engine)
            .associate { (name, body) -> name to all("""(?m)^    case (\w+)$""", body).map { it[0] } }
        assertEquals(13, ios.size)
        for ((name, cases) in ios) {
            val entries = Class.forName("${javaClass.packageName}.$name").enumConstants!!.map { it as Enum<*> }
            assertEquals(name, cases.map(::constant), entries.map { it.name })
            assertEquals(name, cases, entries.map { it.javaClass.getMethod("getRawValue").invoke(it) })
        }
        for (name in listOf("Map3DCoastUnderpassCaseInput", "Map3DTerminalHandoffLookup")) {
            val cases = all("""(?m)^    case (\w+)""", (spec + "\n" + engine).substringAfter("\nenum $name:").substringBefore("\n}\n")).map { it[0] }
            assertEquals(name, cases.toSet(), Class.forName("${javaClass.packageName}.$name").declaredClasses.map { it.simpleName.replaceFirstChar(Char::lowercase) }.toSet())
        }
    }

    /** A field, a type or a function new on iOS turns this red until it is ported. */
    @Test fun everyNameIsHere() {
        val types = all("""(?s)(?m)^struct (\w+):[^{]*\{(.*?)^\}""", spec + "\n" + engine)
        assertEquals(16, types.size)
        for ((name, body) in types) {
            val stored = all("""(?m)^    (?:let|private\(set\) var) (\w+):""", body).map { it[0] }
            assertEquals(name, stored, fields(Class.forName("${javaClass.packageName}.$name")).map { it.name })
        }
        val functions = Engine::class.java.declaredMethods.filter { Modifier.isPublic(it.modifiers) && "$" !in it.name }.map { it.name }.sorted()
        assertEquals(all("""(?m)^    static func (\w+)""", engine.substringAfter("\nenum Map3DCoastUnderpassEngine {")).map { it[0] }.sorted(), functions)
    }

    /**
     * iOS's two files, without comments and spaces, are the ones ported. Red: port
     * what changed there, run decision 2051's Swift program again for
     * [SWIFT_ANSWERS], then put the new numbers here.
     */
    @Test fun theRulesAreTheOnesPorted() {
        fun code(swift: String) = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertTrue("staticfuncclassifyPier(" in code(engine) && code(engine).endsWith("}"))
        assertTrue("staticfunc<(" in code(spec) && code(spec).endsWith("}"))
        assertEquals("the engine", IOS_ENGINE, fnv1a64(code(engine)))
        assertEquals("the spec", IOS_SPEC, fnv1a64(code(spec)))
    }

    @Test fun neitherFileKnowsAndroid() {
        for (name in listOf("Spec", "Engine")) {
            val imports = all("""(?m)^import ([\w.]+)""", StringsAndWiringTestSources.source("Map3DCoastUnderpassElevation$name.kt")).map { it[0] }
            assertTrue(imports.isNotEmpty())
            val others = imports.filterNot { it.startsWith("kotlin.math.") || it.startsWith("io.github.a91453.railwaygame.Map3D") }
            assertEquals(name, if (name == "Spec") listOf("java.text.Normalizer") else emptyList(), others)
        }
    }

    // endregion

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        return digest.toString(16)
    }

    private companion object {
        const val IOS_ENGINE = "712427492521c6f9"
        const val IOS_SPEC = "fbdcc9960a1b32aa"
        val SWIFT_ANSWERS = mapOf(
            "water" to "b8911bd3ff965b6f", "underpass" to "8f8d308fa0a093d2", "pier" to "70c3bf6185062ea1",
            "merge" to "e8a539b22f0c497f", "terminal" to "6787fbfa381fdc",
        )
    }
}
