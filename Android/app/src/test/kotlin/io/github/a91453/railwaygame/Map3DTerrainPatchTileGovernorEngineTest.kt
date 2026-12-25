package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.COAST
import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.PLAIN
import io.github.a91453.railwaygame.Map3DTerrainPatchTerrain.STEEP_SLOPE
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB12_PLUS
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB4
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB6
import io.github.a91453.railwaygame.Map3DTileLoadDeviceTier.GB8
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.CANCEL
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.COMPLETE
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.ENQUEUE
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.ENTER_3D
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.EXIT_3D
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.FAST_CITY_SWITCH
import io.github.a91453.railwaygame.Map3DTileLoadEventKind.TICK
import io.github.a91453.railwaygame.Map3DTileLoadPolicy.GOVERNED
import io.github.a91453.railwaygame.Map3DTileLoadPolicy.LEGACY_RETAIN_POOL
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.Map3DTerrainGovernorEngine as Engine
import io.github.a91453.railwaygame.Map3DTerrainGovernorRegistry as Registry
import io.github.a91453.railwaygame.Map3DTerrainGovernorSpec as Spec
import io.github.a91453.railwaygame.Map3DTerrainPatchBucket as Bucket
import io.github.a91453.railwaygame.Map3DTileLoadEvent as Event

/**
 * Decision 2043: Android's terrain tile contract, held to iOS's
 * `Map3DTerrainPatchTileGovernorSpec.swift` and `...Engine.swift`. The first part
 * is iOS's own tests by their names, the second what the compiled Swift engine
 * answers and what iOS's tests leave open, the third reads the Swift source.
 */
class Map3DTerrainPatchTileGovernorEngineTest {
    private val spec = repository("Sources/GamePresentation/Map3DTerrainPatchTileGovernorSpec.swift")
    private val engine = repository("Sources/GamePresentation/Map3DTerrainPatchTileGovernorEngine.swift")

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun tile(vararg buckets: Bucket, edgeErrorMm: Long = 0, tearMm: Long = 0) =
        Map3DTerrainTileScenario("X", Map3DTerrainRegion.TAIWAN, "test", edgeErrorMm, tearMm, buckets.toList())

    /** A tile with [active] steep patches above tolerance and the rest flat. */
    private fun tile(active: Int) = tile(Bucket(STEEP_SLOPE, active, 3_000), Bucket(PLAIN, Spec.PATCH_COUNT - active, 100))

    private fun compressed(id: String) = Engine.compress(Registry.terrainScenarios.first { it.id == id })
    private fun probe(id: String) = Registry.trackProbes.first { it.id == id }
    private fun simulated(id: String) = Engine.simulate(Registry.lifecycleScenarios.first { it.id == id })
    private fun lifecycle(vararg events: Event, tier: Map3DTileLoadDeviceTier = GB8, policy: Map3DTileLoadPolicy = GOVERNED) =
        Engine.simulate(Map3DTileLifecycleScenario("X", "test", tier, policy, events.toList()))

    // region iOS's own tests

    @Test fun registryIsComplete() {
        fun ids(letter: Char, count: Int) = (1..count).map { "$letter${it.toString().padStart(2, '0')}" }
        assertEquals(ids('T', 14), Registry.terrainScenarios.map { it.id })
        assertEquals(ids('P', 6), Registry.trackProbes.map { it.id })
        assertEquals(ids('L', 8), Registry.lifecycleScenarios.map { it.id })
        assertEquals(ids('C', 16), Registry.standardCases.map { it.id })
        assertEquals(listOf(GB4, GB6, GB8, GB12_PLUS), Registry.deviceTiers)
        assertEquals(Map3DTerrainRegion.entries.toSet(), Registry.terrainScenarios.map { it.region }.toSet())
        for (scenario in Registry.terrainScenarios) assertEquals(scenario.id, Spec.PATCH_COUNT, scenario.buckets.sumOf { it.patches })
        for (scenario in Registry.lifecycleScenarios) {
            val times = scenario.events.map { it.atMs }
            assertEquals(scenario.id, times.sorted(), times)
        }
        assertEquals(Map3DTileLoadEventKind.entries.toSet(), Registry.lifecycleScenarios.flatMap { it.events }.map { it.kind }.toSet())
        assertEquals(Map3DTileLoadDeviceTier.entries.toSet(), Registry.lifecycleScenarios.map { it.tier }.toSet())
        val subjects = Registry.terrainScenarios.map { it.id } + Registry.trackProbes.map { it.id } + Registry.lifecycleScenarios.map { it.id }
        for (case in Registry.standardCases) assertTrue(case.id, case.subject in subjects)
    }

    @Test fun gridConstantsAreExact() {
        assertEquals(Spec.FULL_GRID_SIDE * Spec.FULL_GRID_SIDE, Spec.FULL_GRID_SAMPLES)
        assertEquals(263_169, Spec.FULL_GRID_SAMPLES)
        assertEquals((Spec.FULL_GRID_SIDE - 1) / Spec.COARSE_STEP + 1, Spec.COARSE_SIDE)
        assertEquals(65 * 65, Spec.COARSE_SAMPLES)
        // Coarse rows land on 0, 8, ..., 512: both edges are coarse rows.
        val coarseRows = (0 until Spec.FULL_GRID_SIDE step Spec.COARSE_STEP).toList()
        assertEquals(Spec.COARSE_SIDE, coarseRows.size)
        assertEquals(512, coarseRows.last())
        assertEquals(0, (Spec.FULL_GRID_SIDE - 1) % Spec.COARSE_STEP)
        assertEquals(Spec.PATCHES_PER_SIDE * Spec.PATCHES_PER_SIDE, Spec.PATCH_COUNT)
        assertEquals(Spec.FULL_GRID_SIDE - 1, Spec.PATCH_SIDE * Spec.PATCHES_PER_SIDE)
        assertEquals("patch borders lie on coarse rows", 0, Spec.PATCH_SIDE % Spec.COARSE_STEP)
        assertEquals(1_024, Spec.PATCH_RESIDUAL_SAMPLES)

        assertEquals(Spec.FULL_GRID_SAMPLES * Spec.SAMPLE_BYTES, Spec.FULL_GRID_BYTES)
        assertEquals(526_338, Spec.FULL_GRID_BYTES)
        assertEquals(Spec.FULL_GRID_SAMPLES * Spec.AUTHORITATIVE_SAMPLE_BYTES, Spec.AUTHORITATIVE_GRID_BYTES)
        assertEquals(1_052_676, Spec.AUTHORITATIVE_GRID_BYTES)
        assertEquals(Spec.COARSE_SAMPLES * Spec.SAMPLE_BYTES, Spec.COARSE_BYTES)
        assertEquals(Spec.PATCH_RESIDUAL_SAMPLES * Spec.SAMPLE_BYTES, Spec.PATCH_RESIDUAL_BYTES)
        assertEquals(Spec.PATCH_RESIDUAL_BYTES + Spec.PATCH_HEADER_BYTES, Spec.PATCH_BYTES)
        assertEquals(2_064, Spec.PATCH_BYTES)
        assertEquals(Short.MAX_VALUE.toLong(), Spec.RESIDUAL_MAX_QUANTA)
        assertEquals(Spec.HEIGHT_QUANTUM_MM / 2, Spec.HALF_QUANTUM_MM)
        assertEquals(Spec.FULL_GRID_BYTES, Spec.DECODE_SCRATCH_BYTES_PER_WORKER)
        assertEquals(0, Spec.BOUNDARY_TEAR_TOLERANCE_MM)
        assertTrue(Spec.COMPRESSION_RATIO_THRESHOLD_PERMILLE <= 1_000)
        for (terrain in Map3DTerrainPatchTerrain.entries) assertTrue(terrain.rawValue, Spec.HALF_QUANTUM_MM <= terrain.toleranceMm)
    }

    @Test fun fallbackEdgesAreDerived() {
        val counts = 0..Spec.PATCH_COUNT
        assertEquals(Spec.MAX_PATCHES_BEFORE_FALLBACK, counts.last { !Engine.exceedsRatioGuard(Engine.compressedPayloadBytes(it)) })
        assertEquals(225, Spec.MAX_PATCHES_BEFORE_FALLBACK)
        assertEquals(Spec.BREAK_EVEN_PATCHES, counts.first { Engine.compressedPayloadBytes(it) >= Spec.FULL_GRID_BYTES })
        assertEquals(251, Spec.BREAK_EVEN_PATCHES)
    }

    @Test fun provenanceRowsMatchTheConstants() {
        assertEquals(constantsHere(), Spec.constants.associate { constant(it.name) to it.value })
        assertEquals("no name twice", 41, Spec.constants.size)
        assertEquals(17, Spec.constants.count { it.label == Map3DTerrainGovernorLabel.GAME_DEFAULT })
    }

    @Test fun fallbackGuardAtTheEdgeAndNoExpansion() {
        val edge = Engine.compress(tile(225))
        assertEquals(Map3DTerrainCompressionMode.COARSE_PLUS_PATCHES, edge.mode)
        assertEquals(472_850, edge.storedPayloadBytes)
        val over = Engine.compress(tile(226))
        assertEquals(Map3DTerrainCompressionMode.FULL_GRID, over.mode)
        assertEquals(Map3DTerrainFallbackReason.RATIO_GUARD, over.reason)
        assertEquals(Spec.FULL_GRID_BYTES, over.storedPayloadBytes)
        assertEquals(0, over.savedBytes)
        for (active in 0..Spec.PATCH_COUNT) {
            val result = Engine.compress(tile(active))
            assertTrue("$active", result.storedPayloadBytes <= Spec.FULL_GRID_BYTES)
            assertEquals("$active", active > Spec.MAX_PATCHES_BEFORE_FALLBACK, result.mode == Map3DTerrainCompressionMode.FULL_GRID)
        }
    }

    @Test fun residualOverflowFallsBack() {
        val cliff = Engine.compress(tile(Bucket(STEEP_SLOPE, 1, 3_276_800), Bucket(PLAIN, 255, 0)))
        assertEquals(Map3DTerrainCompressionMode.FULL_GRID, cliff.mode)
        assertEquals(Map3DTerrainFallbackReason.RESIDUAL_OVERFLOW, cliff.reason)
        assertEquals(Spec.HALF_QUANTUM_MM, cliff.steepSlopeErrorMm)
    }

    @Test fun seamTearAndEdgeErrorAreRejected() {
        val flat = Bucket(PLAIN, 256, 0)
        assertTrue(Engine.compress(tile(flat)).accepted)
        assertEquals(listOf(Map3DTerrainTileIssue.TILE_BOUNDARY_TEAR), Engine.compress(tile(flat, tearMm = 1)).issues)
        val limit = Spec.TILE_BOUNDARY_EDGE_TOLERANCE_MM
        assertEquals(emptyList<Map3DTerrainTileIssue>(), Engine.compress(tile(flat, edgeErrorMm = limit)).issues)
        assertEquals(listOf(Map3DTerrainTileIssue.TILE_BOUNDARY_ERROR), Engine.compress(tile(flat, edgeErrorMm = limit + 1)).issues)
        assertFalse(compressed("T10").accepted)
        assertEquals(listOf(Map3DTerrainTileIssue.PATCH_COUNT_MISMATCH), Engine.compress(tile(Bucket(PLAIN, 255, 0))).issues)
    }

    @Test fun patchesTurnOnOnlyAboveTheClassTolerance() {
        for (terrain in Map3DTerrainPatchTerrain.entries) {
            assertEquals(terrain.rawValue, 0, Engine.compress(tile(Bucket(terrain, 256, terrain.toleranceMm))).activePatches)
            val above = Engine.compress(tile(Bucket(terrain, 10, terrain.toleranceMm + 1), Bucket(terrain, 246, 0)))
            assertEquals(terrain.rawValue, 10, above.activePatches)
            assertTrue(terrain.rawValue, above.accepted)
        }
        val sea = compressed("T09")
        assertEquals(0, sea.activePatches)
        assertEquals(Spec.COARSE_BYTES, sea.storedPayloadBytes)
        assertEquals(Map3DTerrainCompressionMode.FULL_GRID, compressed("T04").mode)
    }

    @Test fun trackReadingVisualTerrainIsAHardViolation() {
        val misread = Engine.verifyTrackProfileIsolation(probe("P02"))
        assertTrue(misread.hardViolation)
        assertEquals("the gradient stays the authoritative one", 62, misread.gradientPermille)
        val clean = Map3DTrackProfileProbe("X", "test", Map3DTrackStructure.AT_GRADE, true, 0, 0, 0, 0, 1_000)
        val result = Engine.verifyTrackProfileIsolation(clean)
        assertEquals(listOf(Map3DTrackIsolationIssue.TRACK_READS_VISUAL_TERRAIN), result.issues)
        assertFalse("nothing to fix on the ground", result.needsVisualFix)
        for (probe in Registry.trackProbes.filter { it.id != "P02" }) {
            assertFalse(probe.id, Engine.verifyTrackProfileIsolation(probe).hardViolation)
        }
    }

    @Test fun visualGapsAskForVisualFixesOnly() {
        fun issues(id: String) = Engine.verifyTrackProfileIsolation(probe(id)).issues
        assertEquals(emptyList<Map3DTrackIsolationIssue>(), issues("P01"))
        assertEquals(listOf(Map3DTrackIsolationIssue.FORMATION_GAP_NEEDS_RETAINING_WALL), issues("P03"))
        assertEquals(emptyList<Map3DTrackIsolationIssue>(), issues("P04"))
        assertEquals(listOf(Map3DTrackIsolationIssue.TUNNEL_COVER_EXPOSED), issues("P05"))
        assertEquals(listOf(Map3DTrackIsolationIssue.PLATFORM_GAP_NEEDS_EDGE_TRIM), issues("P06"))
        assertEquals("integer division truncates toward zero", -1, Engine.verifyTrackProfileIsolation(probe("P06")).visualGradientPermille)
        val intruding = Map3DTrackProfileProbe(
            "X", "test", Map3DTrackStructure.BRIDGE, false, 10_000, 10_000, 10_000 - Spec.BRIDGE_DECK_CLEARANCE_MM + 1, 0, 1_000,
        )
        assertEquals(listOf(Map3DTrackIsolationIssue.BRIDGE_DECK_INTRUSION), Engine.verifyTrackProfileIsolation(intruding).issues)
    }

    @Test fun deviceTiers() {
        val tiers = Map3DTileLoadDeviceTier.entries
        assertEquals(listOf(4, 6, 8, 8), tiers.map { it.maxConcurrentLoads })
        assertEquals(listOf(4, 6, 8, 12), tiers.map { it.nominalMemoryGB })
        assertEquals(
            listOf(GB4, GB4, GB4, GB6, GB6, GB8, GB8, GB12_PLUS, GB12_PLUS),
            listOf(3, 4, 5, 6, 7, 8, 11, 12, 16).map(Map3DTileLoadDeviceTier::forMemoryGB),
        )
        assertEquals(Spec.STARTUP_FAR_VIEW_MAX_CONCURRENT_LOADS, tiers.maxOf { it.maxConcurrentLoads })
    }

    @Test fun startupFarViewIsThrottledAtEight() {
        val result = simulated("L01")
        assertEquals(8, result.cap)
        assertEquals(8, result.peakActive)
        assertTrue(result.throttled)
        assertEquals(8 * Spec.DECODE_SCRATCH_BYTES_PER_WORKER, result.peakBufferBytes)
        assertEquals(24, result.installed)
    }

    @Test fun workersAndBuffersReturnToZero() {
        for (scenario in Registry.lifecycleScenarios.filter { it.policy == GOVERNED }) {
            val result = Engine.simulate(scenario)
            assertEquals(scenario.id, emptyList<Map3DTileLifecycleIssue>(), result.issues)
            assertEquals(scenario.id, 0, result.residualWorkers)
            assertEquals(scenario.id, 0, result.residualBufferBytes)
            assertTrue(scenario.id, result.peakWorkers <= result.cap)
        }
        val exitAndReturn = simulated("L06")
        assertEquals("re-entering 3D does not stack a second pool", 8, exitAndReturn.peakWorkers)
        assertEquals(4, exitAndReturn.rejected)
        assertEquals(8, exitAndReturn.discarded)
        assertEquals("the old city's decodes are not installed", 8, simulated("L07").discarded)
        assertEquals(3, simulated("L05").failed)
    }

    @Test fun workersStayDuringTheGracePeriod() {
        val loaded = arrayOf(Event(0, ENQUEUE, 4), Event(100, COMPLETE, 4))
        val early = lifecycle(*loaded, Event(100 + Spec.WORKER_RECLAIM_GRACE_MS - 1, TICK, 0))
        assertEquals(4, early.residualWorkers)
        assertEquals("inside the grace period workers may stay", emptyList<Map3DTileLifecycleIssue>(), early.issues)
        assertEquals(0, lifecycle(*loaded, Event(100 + Spec.WORKER_RECLAIM_GRACE_MS, TICK, 0)).residualWorkers)
        val backwards = lifecycle(Event(100, ENQUEUE, 1), Event(50, COMPLETE, 1))
        assertTrue(Map3DTileLifecycleIssue.EVENTS_OUT_OF_ORDER in backwards.issues)
    }

    @Test fun legacyRetainedPoolIsCaught() {
        val result = simulated("L08")
        assertEquals(
            listOf(
                Map3DTileLifecycleIssue.CONCURRENCY_EXCEEDED,
                Map3DTileLifecycleIssue.WORKERS_RETAINED_AFTER_DRAIN,
                Map3DTileLifecycleIssue.BUFFERS_RETAINED_AFTER_DRAIN,
            ),
            result.issues,
        )
        assertEquals(24 * Spec.DECODE_SCRATCH_BYTES_PER_WORKER, result.residualBufferBytes)
    }

    @Test fun standardCasesMatchTheRegistry() {
        val outcomes = Engine.evaluateStandardCases()
        assertEquals(Registry.standardCases, outcomes.map { it.standardCase })
        for (outcome in outcomes) {
            assertEquals(outcome.standardCase.id, outcome.standardCase.expected, outcome.actual)
            assertTrue(outcome.standardCase.id, outcome.matches)
        }
        assertFalse(Map3DTerrainGovernorCaseOutcome(Registry.standardCases[0], null).matches)
        assertNull(Engine.summary(forSubject = "T99"))
    }

    @Test fun decisionCarriesTheSameLinesAndConstants() {
        val decision = repository("docs/decisions/1507.md")
        assertTrue(decision.startsWith("### 1507. "))
        for (case in Registry.standardCases) assertTrue(case.id, "| ${case.id} | ${case.title} | `${case.expected}` |" in decision)
        for (row in Spec.constants) {
            val value = "${row.value}".reversed().chunked(3).joinToString(",").reversed()
            assertTrue(row.name, "| `${row.name}` | $value | ${row.unit} | `${row.label.rawValue}` |" in decision)
        }
        assertTrue("gameDefault 共 17 項" in decision)
    }

    /** iOS writes the registry as JSON and reads it back; here nothing is written, so only that the same input gives the same result. */
    @Test fun codableRoundTrip() {
        for (tile in Registry.terrainScenarios) assertEquals(Engine.compress(tile), Engine.compress(tile.copy(buckets = tile.buckets.map { it.copy() })))
        for (probe in Registry.trackProbes) assertEquals(Engine.verifyTrackProfileIsolation(probe), Engine.verifyTrackProfileIsolation(probe.copy()))
        for (scenario in Registry.lifecycleScenarios) assertEquals(Engine.simulate(scenario), Engine.simulate(scenario.copy(events = scenario.events.map { it.copy() })))
    }

    /** A test added on iOS turns this red until it is here too. */
    @Test fun everyIosTestIsHere() {
        val here = javaClass.declaredMethods.map { it.name.lowercase() }.toSet()
        val ios = all("""func test(\w+)\(\)""", repository("Tests/GamePresentationTests/Map3DTerrainPatchTileGovernorTests.swift")).map { it[0] }
        assertEquals(18, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it.lowercase() !in here })
    }

    // endregion

    // region What the compiled Swift engine answers, and what iOS's tests leave open

    /** The draws of decision 2043's Swift program, number for number. */
    private class Draw {
        private var state = 2043uL
        fun below(limit: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % limit.toULong()).toInt()
        }
        fun <T> one(of: List<T>): T = of[below(of.size)]
    }

    /**
     * 15,000 made-up tiles, probes and lifecycles, their numbers on and beside
     * every threshold, against the digests the iOS engine itself printed when it
     * was compiled and run (the program is in decision 2043, section 4).
     */
    @Test fun theAnswersAreTheCompiledSwiftEngines() {
        val errors = listOf(-1L, 0, 49, 50, 51, 150, 299, 300, 301, 499, 500, 501, 1_499, 1_500, 1_501, 4_800, 3_276_749, 3_276_750, 4_294_967_297)
        val gaps = listOf(-4_294_967_297, -7_000, -3_001, -3_000, -1_501, -1_500, -1_499, -301, -300, -151, -150, 0, 150, 151, 300, 301, 3_000, 3_001, 6_999, 7_000, 7_001)
        val waits = listOf(0L, 1, 100, 400, 1_999, 2_000, 2_001, -50)
        val draw = Draw()

        fun tile(index: Int): String {
            var left = 256
            val buckets = mutableListOf<Bucket>()
            repeat(1 + draw.below(5)) {
                val patches = draw.below(left + 1)
                left -= patches
                buckets += Bucket(draw.one(Map3DTerrainPatchTerrain.entries), patches, draw.one(errors))
            }
            if (draw.below(8) > 0) buckets += Bucket(draw.one(Map3DTerrainPatchTerrain.entries), left, draw.below(600).toLong())
            val result = Engine.compress(Map3DTerrainTileScenario("T$index", Map3DTerrainRegion.TAIWAN, "", draw.one(errors), draw.below(4) / 3L, buckets))
            return "${Engine.summary(result)} ${result.compressedPayloadBytes} ${result.accepted}"
        }

        fun probe(index: Int): String {
            val structure = draw.one(Map3DTrackStructure.entries)
            val reads = draw.below(4) == 0
            val start = draw.below(4_000_000).toLong()
            val end = start + draw.below(3_000_000) - 1_500_000
            val result = Engine.verifyTrackProfileIsolation(
                Map3DTrackProfileProbe("P$index", "", structure, reads, start, end, start + draw.one(gaps), end + draw.one(gaps), 1L + draw.below(400_000)),
            )
            return "${Engine.summary(result)} ${result.needsVisualFix}"
        }

        fun lifecycle(index: Int): String {
            val tier = draw.one(Map3DTileLoadDeviceTier.entries)
            val policy = if (draw.below(5) == 0) LEGACY_RETAIN_POOL else GOVERNED
            var at = 0L
            val events = List(1 + draw.below(16)) {
                at += draw.one(waits)
                Event(at, draw.one(Map3DTileLoadEventKind.entries), draw.below(draw.one(listOf(4, 24))))
            }
            return Engine.summary(Engine.simulate(Map3DTileLifecycleScenario("L$index", "", tier, policy, events)))
        }

        fun digest(line: (Int) -> String) = fnv1a64((0 until 5_000).joinToString("") { "${line(it)}\n" })
        assertEquals(listOf(SWIFT_TILES, SWIFT_PROBES, SWIFT_LIFECYCLES), listOf(digest(::tile), digest(::probe), digest(::lifecycle)))
    }

    /** iOS's Int has 64 bits. In 32, 2,148 m of difference in height times 1,000 comes round to a gradient the other way. */
    @Test fun numbersPast32BitsAreIoss() {
        val climb = Map3DTrackProfileProbe("X", "test", Map3DTrackStructure.AT_GRADE, false, 0, 2_148_000, 0, 2_148_000, 40_000_000)
        assertEquals(53, Engine.verifyTrackProfileIsolation(climb).gradientPermille)
        // A phone up for a month: its clock in milliseconds.
        val now = 30L * 24 * 3_600 * 1_000
        val result = lifecycle(Event(now, ENQUEUE, 1), Event(now + 100, COMPLETE, 1), Event(now + 2_100, TICK, 0))
        assertEquals(now + 100, result.drainMs)
        assertEquals(0, result.residualWorkers)
        val pool = lifecycle(Event(0, ENQUEUE, 5_000), policy = LEGACY_RETAIN_POOL)
        assertEquals(2_631_690_000, pool.peakBufferBytes)
    }

    @Test fun nothingToLoadIsNotADrain() {
        val none = lifecycle()
        assertNull(none.drainMs)
        assertEquals(listOf(Map3DTileLifecycleIssue.NOT_DRAINED), none.issues)
        val idle = lifecycle(Event(5, TICK, 0))
        assertEquals(5L, idle.drainMs)
        assertEquals(emptyList<Map3DTileLifecycleIssue>(), idle.issues)
    }

    @Test fun waitingTilesAreCancelledAndDecodingOnesFinish() {
        // City A fills the 4 slots and 2 wait; both are cancelled, then city B comes.
        val result = lifecycle(
            Event(0, ENQUEUE, 6), Event(10, CANCEL, 1), Event(20, CANCEL, 9), Event(30, FAST_CITY_SWITCH, 3), Event(40, COMPLETE, 99), Event(50, COMPLETE, 99),
            tier = GB4,
        )
        assertEquals(2, result.cancelled)
        assertEquals(4, result.discarded)
        assertEquals(3, result.installed)
        assertEquals("city B decodes on city A's workers", 4, result.peakWorkers)
        assertEquals(50L, result.drainMs)
    }

    /** The longest idle one is left to its grace period, so a pool shrinks to what the loading needs. */
    @Test fun aNewTileTakesTheWorkerThatStoppedLast() {
        val result = lifecycle(
            Event(0, ENQUEUE, 2), Event(100, COMPLETE, 1), Event(1_500, COMPLETE, 1), Event(1_600, ENQUEUE, 1), Event(2_100, TICK, 0),
        )
        assertEquals("the one decoding; the other was idle from 100", 1, result.residualWorkers)
    }

    @Test fun whatWasDecodingWhen3DWasLeftIsNotInstalledOnReturn() {
        val result = lifecycle(Event(0, ENQUEUE, 2), Event(10, EXIT_3D, 0), Event(20, ENTER_3D, 0), Event(30, COMPLETE, 2))
        assertEquals(0, result.installed)
        assertEquals(2, result.discarded)
    }

    // endregion

    // region Held to iOS's source

    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()
    private fun long(text: String) = text.replace("_", "").toLong()
    private fun plain(text: String) = text.replace(Regex("""(?<=\d)_(?=\d)"""), "")

    /** `gb12PlusMaxConcurrentLoads` and `exit3D` as Kotlin writes a constant: `GB12_PLUS_MAX_CONCURRENT_LOADS`, `EXIT_3D`. */
    private fun constant(name: String) = name.replace("3D", "_3d").replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    private fun constantsHere(): Map<String, Long> = Spec::class.java.declaredFields.filter { it.type.isPrimitive && "$" !in it.name }
        .associate { it.name to (it.get(null) as Number).toLong() }

    /** Every constant is iOS's, and there is none here that iOS has not. */
    @Test fun theConstantsAreIoss() {
        val ios = all("""(?m)^    static let (\w+) = (.+)$""", spec).associate { constant(it[0]) to long(it[1]) }
        assertEquals(41, ios.size)
        assertEquals(ios, constantsHere())
    }

    /** Each list of the registry and the provenance rows, written as iOS writes them, with nothing left over. */
    @Test fun theTablesAreIoss() {
        fun table(name: String) = plain(spec.substringAfter("static let $name: [").substringAfter("[\n").substringBefore("\n    ]\n"))
        fun written(rows: List<String>) = rows.joinToString("\n") { "        $it," }
        assertEquals(
            table("constants"),
            written(Spec.constants.map { """Map3DTerrainGovernorConstant(name: "${it.name}", value: ${it.value}, unit: "${it.unit}", label: .${it.label.rawValue}, note: "${it.note}")""" }),
        )
        assertEquals(
            table("terrainScenarios"),
            written(Registry.terrainScenarios.map { tile ->
                """Map3DTerrainTileScenario(id: "${tile.id}", region: .${tile.region.rawValue}, label: "${tile.label}", edgeCoarseErrorMm: ${tile.edgeCoarseErrorMm}, edgeTearMm: ${tile.edgeTearMm}, buckets: [""" +
                    tile.buckets.joinToString("") { "\n            Map3DTerrainPatchBucket(terrain: .${it.terrain.rawValue}, patches: ${it.patches}, coarseErrorMm: ${it.coarseErrorMm})," } + "\n        ])"
            }),
        )
        assertEquals(
            table("trackProbes"),
            written(Registry.trackProbes.map {
                """Map3DTrackProfileProbe(id: "${it.id}", label: "${it.label}", structure: .${it.structure.rawValue}, trackReadsVisualTerrain: ${it.trackReadsVisualTerrain}, """ +
                    "authoritativeStartMm: ${it.authoritativeStartMm}, authoritativeEndMm: ${it.authoritativeEndMm}, " +
                    "visualStartMm: ${it.visualStartMm}, visualEndMm: ${it.visualEndMm}, runMm: ${it.runMm})"
            }),
        )
        assertEquals(
            table("lifecycleScenarios"),
            written(Registry.lifecycleScenarios.map { scenario ->
                """Map3DTileLifecycleScenario(id: "${scenario.id}", label: "${scenario.label}", tier: .${scenario.tier.rawValue}, policy: .${scenario.policy.rawValue}, events: [""" +
                    scenario.events.joinToString("") { "\n            Map3DTileLoadEvent(atMs: ${it.atMs}, kind: .${it.kind.rawValue}, count: ${it.count})," } + "\n        ])"
            }),
        )
        assertEquals(
            table("standardCases"),
            written(Registry.standardCases.map { """Map3DTerrainGovernorStandardCase(id: "${it.id}", title: "${it.title}", subject: "${it.subject}", expected: "${it.expected}")""" }),
        )
    }

    /** Every enum's cases in order, and what iOS's switches give each: its tolerance, memory, limit and tier. */
    @Test fun theKindsAreIoss() {
        val ios = all("""(?s)(?m)^enum (\w+): String,[^{]*\{(.*?)^\}""", spec + "\n" + engine)
            .associate { (name, body) -> name to all("""(?m)^    case ([\w, ]+)$""", body).flatMap { it[0].split(", ") } }
        assertEquals(12, ios.size)
        for ((name, cases) in ios) {
            val entries = Class.forName("${javaClass.packageName}.$name").enumConstants!!.map { it as Enum<*> }
            assertEquals(name, cases.map(::constant), entries.map { it.name })
            assertEquals(name, cases, entries.map { it.javaClass.getMethod("getRawValue").invoke(it) })
        }

        val values = constantsHere()
        val given = all("""case \.(\w+): Map3DTerrainGovernorSpec\.(\w+)""", spec).associate { (case, name) -> case to values.getValue(constant(name)) }
        val here = Map3DTerrainPatchTerrain.entries.associate { it.rawValue to it.toleranceMm } +
            Map3DTileLoadDeviceTier.entries.associate { it.rawValue to it.maxConcurrentLoads.toLong() }
        assertEquals(given, here)
        val memory = all("""case \.(\w+): (\d+)""", spec).associate { (case, gigabytes) -> case to gigabytes.toInt() }
        assertEquals(memory, Map3DTileLoadDeviceTier.entries.associate { it.rawValue to it.nominalMemoryGB })
        val steps = all("""if memoryGB >= (\d+) \{ return \.(\w+) \}""", spec)
        val lowest = all("""(?m)^        return \.(\w+)$""", spec).single()[0]
        assertEquals(3, steps.size)
        for (gigabytes in -1..40) {
            val tier = steps.firstOrNull { gigabytes >= it[0].toInt() }?.get(1) ?: lowest
            assertEquals("$gigabytes GB", tier, Map3DTileLoadDeviceTier.forMemoryGB(gigabytes).rawValue)
        }
    }

    /** A field, a type or a function new on iOS turns this red until it is ported. */
    @Test fun everyNameIsHere() {
        val types = all("""(?s)(?m)^struct (\w+):[^{]*\{(.*?)^\}""", spec + "\n" + engine)
        assertEquals(11, types.size)
        for ((name, body) in types) {
            val stored = all("""(?m)^    let (\w+):""", body).map { it[0] }
            val fields = Class.forName("${javaClass.packageName}.$name").declaredFields.filter { !Modifier.isStatic(it.modifiers) }.map { it.name }
            assertEquals(name, stored, fields)
        }
        val functions = Engine::class.java.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name && !it.name.startsWith("get") }.map { it.name }.sorted()
        assertEquals(all("""(?m)^    static func (\w+)""", engine).map { it[0] }.sorted(), functions)
        for ((name, keys) in listOf("terrain" to Engine.terrainSummaryKeys, "track" to Engine.trackSummaryKeys, "lifecycle" to Engine.lifecycleSummaryKeys)) {
            assertEquals(all(""""(\w+)"""", engine.substringAfter("static let ${name}SummaryKeys = [").substringBefore("]")).map { it[0] }, keys)
        }
    }

    /**
     * iOS's engine, without comments and spaces, is the one ported. Red: port what
     * changed there, run decision 2043's Swift program again for the three answers
     * below, then put the new numbers here.
     */
    @Test fun theRulesAreTheOnesPorted() {
        val code = engine.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertTrue("staticfuncsimulate(" in code && code.endsWith("}"))
        assertEquals(IOS_ENGINE, fnv1a64(code))
    }

    @Test fun neitherFileKnowsAndroid() {
        for (name in listOf("Spec", "Engine")) {
            val imports = all("""(?m)^import ([\w.]+)""", StringsAndWiringTestSources.source("Map3DTerrainPatchTileGovernor$name.kt")).map { it[0] }
            assertTrue(imports.isNotEmpty())
            assertEquals(name, emptyList<String>(), imports.filterNot { it.startsWith("kotlin.math.") || it.startsWith("io.github.a91453.railwaygame.Map3D") })
        }
    }

    // endregion

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        return digest.toString(16)
    }

    private companion object {
        const val IOS_ENGINE = "e28e162571f00483"
        const val SWIFT_TILES = "767efa94a2ac6854"
        const val SWIFT_PROBES = "316d43ddcaa12311"
        const val SWIFT_LIFECYCLES = "980943f5d8d780d8"
    }
}
