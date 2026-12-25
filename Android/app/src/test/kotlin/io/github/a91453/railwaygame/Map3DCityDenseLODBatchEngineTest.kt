package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.Map3DCityDenseBudgetVerdict as Verdict
import io.github.a91453.railwaygame.Map3DCityDenseCaseKind as CaseKind
import io.github.a91453.railwaygame.Map3DCityDenseDeviceClass as Device
import io.github.a91453.railwaygame.Map3DCityDenseDowngradeStep as Step
import io.github.a91453.railwaygame.Map3DCityDenseLODBatchEngine as Engine
import io.github.a91453.railwaygame.Map3DCityDenseLODBatchRegistry as Registry
import io.github.a91453.railwaygame.Map3DCityDenseLODTier as Tier
import io.github.a91453.railwaygame.Map3DCityDenseRenderPass as Pass
import io.github.a91453.railwaygame.Map3DCityDenseValueKind as ValueKind

/**
 * Decision 2072: the Android copy of iOS's decision 1512. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/Map3DCityDenseLODBatchTests.swift`) by the
 * same names with the same numbers, then Android's: what those do not reach, the
 * numbers at both ends of 64 bits, the Swift files read as text and held to the
 * Kotlin ones, and checksums of what the Swift engine answers to 100,000 random
 * questions.
 */
class Map3DCityDenseLODBatchEngineTest {
    private fun item(
        pass: Pass,
        material: Long,
        count: Long,
        mesh: Long = 1,
        tier: Tier = Tier.NEAR_DETAILED,
        triangles: Long = 1,
    ) = Map3DCityDenseDrawItem(pass, mesh, tier, material, count, triangles)

    private fun group(
        at: Long,
        count: Long = 1,
        pass: Pass = Pass.OPAQUE_STRUCTURE,
        material: Long = 1,
        near: Long = 3,
        mid: Long = 2,
        far: Long = 1,
        previous: Tier? = null,
        hero: Boolean = false,
    ) = Map3DCityDenseInstanceGroup(pass, 1, material, at, previous, hero, count, near, mid, far)

    private fun view(vararg groups: Map3DCityDenseInstanceGroup, calls: Long = 0, shapes: Long = 0) =
        Map3DCityDenseViewScenario("S99", "", "", Device.GB4, calls, shapes, groups.toList(), "")

    private fun scenario(slug: String) = Registry.scenarios.first { it.slug == slug }

    // region iOS's cases

    @Test
    fun theRegistryHasNoProblems() {
        assertEquals(emptyList<String>(), Registry.problems())
        assertEquals(12, Registry.scenarios.size)
        assertEquals(16, Registry.cases.size)
        assertEquals(listOf(Device.GB4, Device.GB6, Device.GB8, Device.GB12_PLUS), Registry.deviceBudgets.map { it.deviceClass })
    }

    @Test
    fun theConstantsAreTheContracts() {
        val values = Registry.constants.associate { it.name to it.value }
        val contract = mapOf(
            "nearDetailedMaxMeters" to 350L, "midSimplifiedMaxMeters" to 1_100L, "farMassingMaxMeters" to 2_800L,
            "lodHysteresisMeters" to 35L, "heroLandmarkReachPermille" to 1_500L, "heroLandmarkCullMeters" to 4_200L,
            "maxInstancesPerBatch" to 1_024L, "instanceStrideBytes" to 64L, "ringPageAlignmentBytes" to 4_096L, "tripleBufferSlotCount" to 3L,
        )
        assertEquals(contract, values.filterKeys { it in contract })
        assertEquals(
            Registry.HERO_LANDMARK_CULL_METERS,
            Registry.FAR_MASSING_MAX_METERS * Registry.HERO_LANDMARK_REACH_PERMILLE / Registry.PERMILLE_BASE,
        )
        assertEquals(
            Registry.SHRUNK_NEAR_RADIUS_METERS,
            Registry.NEAR_DETAILED_MAX_METERS * Registry.SHRUNK_NEAR_RADIUS_PERMILLE / Registry.PERMILLE_BASE,
        )
        assertEquals("a 4 x 4 matrix of 4-byte floats", 16L * 4, Registry.INSTANCE_STRIDE_BYTES)
        assertEquals(0, Registry.FULL_BATCH_BYTES % Registry.RING_PAGE_ALIGNMENT_BYTES)
    }

    @Test
    fun onlyTheMeasuredLimitsAreGameDefaults() {
        val kinds = Registry.constants.associate { it.name to it.kind }
        for (name in listOf(
            "nearDetailedMaxMeters", "midSimplifiedMaxMeters", "farMassingMaxMeters", "lodHysteresisMeters",
            "maxInstancesPerBatch", "tripleBufferSlotCount", "ringPageAlignmentBytes",
        )) {
            assertEquals(name, ValueKind.GAME_DEFAULT, kinds[name])
        }
        for (name in listOf("heroLandmarkCullMeters", "instanceStrideBytes", "instancesPerPage", "fullBatchBytes", "permilleBase")) {
            assertEquals(name, ValueKind.EXACT_MATH, kinds[name])
        }
    }

    @Test
    fun theTierByDistance() {
        val expected = listOf(
            -5L to Tier.NEAR_DETAILED, 0L to Tier.NEAR_DETAILED, 349L to Tier.NEAR_DETAILED, 350L to Tier.MID_SIMPLIFIED,
            1_099L to Tier.MID_SIMPLIFIED, 1_100L to Tier.FAR_MASSING_BOX, 2_799L to Tier.FAR_MASSING_BOX,
            2_800L to Tier.CULLED, 9_000L to Tier.CULLED,
        )
        for ((distance, tier) in expected) {
            assertEquals("$distance m", tier, Engine.evaluateTier(distance, previousTier = null, isHeroLandmark = false))
        }
    }

    @Test
    fun theHysteresisBandKeepsTheTierWithin35Metres() {
        val expected = listOf(
            Triple(384L, Tier.NEAR_DETAILED, Tier.NEAR_DETAILED), Triple(385L, Tier.NEAR_DETAILED, Tier.MID_SIMPLIFIED),
            Triple(315L, Tier.MID_SIMPLIFIED, Tier.MID_SIMPLIFIED), Triple(314L, Tier.MID_SIMPLIFIED, Tier.NEAR_DETAILED),
            Triple(1_134L, Tier.MID_SIMPLIFIED, Tier.MID_SIMPLIFIED), Triple(1_135L, Tier.MID_SIMPLIFIED, Tier.FAR_MASSING_BOX),
            Triple(1_065L, Tier.FAR_MASSING_BOX, Tier.FAR_MASSING_BOX), Triple(1_064L, Tier.FAR_MASSING_BOX, Tier.MID_SIMPLIFIED),
            Triple(2_834L, Tier.FAR_MASSING_BOX, Tier.FAR_MASSING_BOX), Triple(2_835L, Tier.FAR_MASSING_BOX, Tier.CULLED),
            Triple(2_765L, Tier.CULLED, Tier.CULLED), Triple(2_764L, Tier.CULLED, Tier.FAR_MASSING_BOX),
            Triple(1_500L, Tier.NEAR_DETAILED, Tier.FAR_MASSING_BOX),
        )
        for ((distance, previous, tier) in expected) {
            assertEquals("$distance m from $previous", tier, Engine.evaluateTier(distance, previous, isHeroLandmark = false))
        }
    }

    @Test
    fun aSlowDollyAcross350MetresChangesTierOnceEachWay() {
        fun changes(path: List<Long>, start: Tier?): Int {
            val seen = path.runningFold(start) { tier, distance -> Engine.evaluateTier(distance, tier, isHeroLandmark = false) }
            return seen.filterNotNull().zipWithNext().count { (before, after) -> before != after }
        }
        val out = (300L..420L).toList()
        assertEquals("out at 385 m, back at 314 m", 2, changes(out + out.reversed(), null))
        val shaking = List(200) { 350L + if (it % 2 == 0) 20 else -20 }
        assertEquals("a camera shaking 20 m about the threshold never pops", 0, changes(shaking, Tier.NEAR_DETAILED))
    }

    @Test
    fun aHeroLandmarkReachesOneAndAHalfTimesFarther() {
        fun hero(distance: Long, previous: Tier? = null) = Engine.evaluateTier(distance, previous, isHeroLandmark = true)
        assertEquals(Tier.FAR_MASSING_BOX, hero(2_800))
        assertEquals(Tier.CULLED, Engine.evaluateTier(2_800, null, isHeroLandmark = false))
        assertEquals(Tier.FAR_MASSING_BOX, hero(4_199))
        assertEquals(Tier.CULLED, hero(4_200))
        assertEquals("within its reach it is never culled, hysteresis or not", Tier.FAR_MASSING_BOX, hero(4_180, Tier.CULLED))
        assertEquals(Tier.FAR_MASSING_BOX, hero(4_234, Tier.FAR_MASSING_BOX))
        assertEquals(Tier.CULLED, hero(4_235, Tier.FAR_MASSING_BOX))
        assertEquals(Tier.NEAR_DETAILED, hero(200))
    }

    @Test
    fun batchesSplitPast1024Instances() {
        val sizes = mapOf(
            1L to listOf(1L), 1_024L to listOf(1_024L), 1_025L to listOf(1_024L, 1L), 2_048L to listOf(1_024L, 1_024L),
            2_049L to listOf(1_024L, 1_024L, 1L),
        )
        for ((count, split) in sizes) {
            val plan = Engine.batch(listOf(item(Pass.OPAQUE_STRUCTURE, material = 1, count = count)))
            assertEquals("$count", split, plan.batches.map { it.instanceCount })
        }
    }

    @Test
    fun oneKeyMergesAndEachPartOfTheKeySeparates() {
        val merged = Engine.batch(listOf(item(Pass.OPAQUE_STRUCTURE, 1, 600), item(Pass.OPAQUE_STRUCTURE, 1, 500)))
        assertEquals(listOf(1_024L, 76L), merged.batches.map { it.instanceCount })
        val apart = Engine.batch(
            listOf(
                item(Pass.OPAQUE_STRUCTURE, mesh = 1, material = 1, count = 10),
                item(Pass.OPAQUE_STRUCTURE, mesh = 2, material = 1, count = 10),
                item(Pass.OPAQUE_STRUCTURE, mesh = 1, tier = Tier.MID_SIMPLIFIED, material = 1, count = 10),
                item(Pass.OPAQUE_STRUCTURE, mesh = 1, material = 2, count = 10),
                item(Pass.OPAQUE_STRUCTURE, mesh = 1, tier = Tier.CULLED, material = 1, count = 10),
            ),
        )
        assertEquals("mesh, tier and material each make a batch; culled makes none", 4, apart.batches.size)
        assertEquals(40, apart.triangles)
    }

    @Test
    fun thePassesStayApartAndInOrder() {
        val plan = Engine.batch(
            listOf(item(Pass.TRANSPARENT_GLASS, 2_001, 5), item(Pass.ROLLING_STOCK, 1_001, 5), item(Pass.OPAQUE_STRUCTURE, 1, 5)),
        )
        assertEquals(listOf(Pass.OPAQUE_STRUCTURE, Pass.ROLLING_STOCK, Pass.TRANSPARENT_GLASS), plan.batches.map { it.pass })
        for (batch in plan.batches) assertEquals(batch.pass, Registry.pass(batch.materialBucketID))
    }

    @Test
    fun aMaterialOfAnotherPassIsTurnedAway() {
        val plan = Engine.batch(
            listOf(
                item(Pass.OPAQUE_STRUCTURE, 2_009, 80),
                item(Pass.TRANSPARENT_GLASS, 101, 7),
                item(Pass.ROLLING_STOCK, 3_000, 3),
                item(Pass.OPAQUE_STRUCTURE, -1, 2),
                item(Pass.TRANSPARENT_GLASS, 2_009, 80, triangles = 240),
            ),
        )
        assertEquals(1, plan.batches.size)
        assertEquals(4, plan.rejected.size)
        assertEquals(92, plan.rejectedInstances)
        assertEquals(80L * 240, plan.triangles)
    }

    @Test
    fun theRingIsPageAlignedAndTripled() {
        assertEquals(listOf(0L, 4_096L, 4_096L, 8_192L), listOf<Long>(0, 1, 4_096, 4_097).map(Engine::pageAligned))
        assertEquals(listOf(4_096L, 8_192L, 65_536L), listOf<Long>(64, 65, 1_024).map(Engine::batchBytes))
        val plan = Engine.batch(listOf(item(Pass.OPAQUE_STRUCTURE, 1, 1_025)))
        assertEquals(listOf(0L, 65_536L), plan.batches.map { it.byteOffset })
        assertEquals(69_632, plan.frameBytes)
        assertEquals(208_896, plan.ringBytes)
        assertEquals(plan.frameBytes * Registry.TRIPLE_BUFFER_SLOT_COUNT, plan.ringBytes)
        for (batch in plan.batches) assertEquals(0, batch.byteOffset % Registry.RING_PAGE_ALIGNMENT_BYTES)
    }

    @Test
    fun eachDevicesSoftAndHardLimits() {
        for (budget in Registry.deviceBudgets) {
            fun expect(verdict: Verdict, draws: Long, triangles: Long, ring: Long = 0) =
                assertEquals(budget.deviceClass.rawValue, verdict, Engine.gate(budget.deviceClass, draws, triangles, ring).verdict)
            val (_, ds, dh, ts, th) = budget
            val most = budget.maxInstanceRingBytesHard
            expect(Verdict.WITHIN_BUDGET, ds, ts, most)
            expect(Verdict.THROTTLE_LOD_BIAS, ds + 1, ts)
            expect(Verdict.THROTTLE_LOD_BIAS, ds, ts + 1)
            expect(Verdict.THROTTLE_LOD_BIAS, dh, th)
            expect(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, dh + 1, ts)
            expect(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, ds, th + 1)
            expect(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, ds, ts, most + 1)
        }
        assertEquals(
            listOf(
                listOf<Long>(220, 300, 350_000, 500_000), listOf<Long>(320, 420, 550_000, 800_000),
                listOf<Long>(450, 600, 850_000, 1_200_000), listOf<Long>(600, 800, 1_200_000, 1_800_000),
            ),
            Registry.deviceBudgets.map { listOf(it.maxDrawCallsSoft, it.maxDrawCallsHard, it.maxTrianglesSoft, it.maxTrianglesHard) },
        )
    }

    @Test
    fun theLadderIsClimbedInOrder() {
        val harbour = scenario("hong-kong-harbour-gb4-downgrade")
        val outcome = Engine.run(harbour)
        assertEquals(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, outcome.initial.verdict)
        assertEquals(listOf(Step.DEMOTE_MID_TO_FAR_MASSING, Step.SHRINK_NEAR_RADIUS, Step.FORCE_BOX_FALLBACK), outcome.applied)
        assertEquals(Verdict.WITHIN_BUDGET, outcome.final.verdict)
        val levels = (0..3).map { Engine.measure(harbour, it).first.triangles }
        assertEquals("each step draws fewer triangles", levels.sortedDescending(), levels)

        assertEquals(
            listOf(Step.DEMOTE_MID_TO_FAR_MASSING, Step.SHRINK_NEAR_RADIUS), Engine.run(scenario("taipei-xinyi-main-station")).applied,
        )
        val train = group(500, pass = Pass.ROLLING_STOCK, material = 1_001)
        assertEquals("the ladder leaves trains alone", Tier.MID_SIMPLIFIED, Engine.tier(train, level = 3))
    }

    @Test
    fun everyScenarioAndCaseMatchesVerbatim() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        for (check in Registry.cases) assertEquals(check.id, check.expected, Engine.outcome(check))
        for (scenario in Registry.scenarios) assertEquals(scenario.id, scenario.expected, Engine.summary(Engine.run(scenario)))
    }

    @Test
    fun theDecisionWritesTheSameResults() {
        assertTrue(
            decision1512.startsWith(
                "### 1512. Map3D 多城市高密建物 LOD 視距分級、GPU 實例批次合併與 Draw Call 預算契約（MAP3D-CITY-DENSE-LOD-GPU-BATCH-SPEC）\n",
            ),
        )
        val answers = Registry.scenarios.map { listOf(it.id, Engine.summary(Engine.run(it))) } +
            Registry.cases.map { listOf(it.id, Engine.outcome(it)) }
        assertEquals(28, answers.size)
        assertEquals(answers, all("""(?m)^([SC]\d\d) (.+)$""", decision1512))
    }

    @Test
    fun thePythonAuditHoldsTheSameContract() {
        val audit = repository("tools/map3d-preview/city_dense_lod_batch_audit.py")
        assertEquals(
            Registry.constants.map { listOf(it.name, "${it.value}", it.kind.rawValue) },
            all("""(?m)^    "(\w+)": \((\d+), "(exactMath|gameDefault)"\),$""", audit),
        )
        for (budget in Registry.deviceBudgets) {
            val values = numbers(budget).joinToString(", ") { it.grouped("_") }
            assertTrue(budget.deviceClass.rawValue, "\"${budget.deviceClass.rawValue}\": ($values)" in audit)
        }
        for (scenario in Registry.scenarios) assertTrue(scenario.slug, "\"${scenario.slug}\"" in audit)
    }

    /** Nothing is saved on Android: what remains of iOS's Codable case is value equality and the same answers twice. */
    @Test
    fun theRegistryRoundTripsAndRunsTheSameTwice() {
        assertEquals(Registry.scenarios, Registry.scenarios.map { view -> view.copy(groups = view.groups.map { it.copy() }) })
        assertEquals(Registry.cases, Registry.cases.map { it.copy() })
        assertEquals(Registry.scenarios.map(Engine::run), Registry.scenarios.map(Engine::run))
    }

    // endregion

    // region What iOS's cases do not reach

    /** Both ends of every tier's hysteresis, one metre either side, for buildings and landmarks. */
    @Test
    fun everyTierIsKeptExactlyWithinItsBand() {
        for (hero in listOf(false, true)) {
            for (previous in Tier.entries) {
                val (lower, upper) = Engine.range(previous, hero)
                for (distance in 0L..4_300L) {
                    val kept = distance >= lower - 35 && (upper == null || distance < upper + 35)
                    val landmark = hero && previous == Tier.CULLED && distance < 4_200
                    val expected = if (kept && !landmark) previous else Engine.rawTier(distance, hero)
                    assertEquals("$distance m from $previous, hero $hero", expected, Engine.evaluateTier(distance, previous, hero))
                }
            }
        }
    }

    @Test
    fun aRangeIsTheTiersOwnAndTheNearRadiusCanBeAnother() {
        assertEquals(listOf(0L to 350L, 350L to 1_100L, 1_100L to 2_800L, 2_800L to null), Tier.entries.map { Engine.range(it, false) })
        assertEquals(listOf(0L to 175L, 175L to 1_100L, 1_100L to 4_200L, 4_200L to null), Tier.entries.map { Engine.range(it, true, 175) })
        assertEquals(Tier.NEAR_DETAILED, Engine.rawTier(174, false, nearMaxMeters = 175))
        assertEquals(Tier.MID_SIMPLIFIED, Engine.rawTier(175, false, nearMaxMeters = 175))
    }

    @Test
    fun batchesAreSortedByNumbersNotByWhenTheyCame() {
        val items = listOf(
            item(Pass.OPAQUE_STRUCTURE, 1, 1, mesh = 10), item(Pass.OPAQUE_STRUCTURE, 10, 1, mesh = 9), item(Pass.OPAQUE_STRUCTURE, 9, 1, mesh = 9),
            item(Pass.OPAQUE_STRUCTURE, 2, 1, mesh = 9, tier = Tier.FAR_MASSING_BOX), item(Pass.OPAQUE_STRUCTURE, 1, 1, mesh = -1),
        )
        val order = Engine.batch(items).batches.map { listOf(it.meshAssetID, it.lodTier.rank.toLong(), it.materialBucketID) }
        assertEquals(listOf<List<Long>>(listOf(-1, 0, 1), listOf(9, 0, 9), listOf(9, 0, 10), listOf(9, 2, 2), listOf(10, 0, 1)), order)
        assertEquals(Engine.batch(items), Engine.batch(items.reversed()))
    }

    @Test
    fun nothingToDrawIsNeitherABatchNorTurnedAway() {
        val nothing = Map3DCityDenseBatchPlan(emptyList(), emptyList(), triangles = 0, frameBytes = 0, ringBytes = 0)
        assertEquals(nothing, Engine.batch(emptyList()))
        val wrong = 2_001L
        assertEquals(
            "a culled or empty group is left out before its material is looked at", nothing,
            Engine.batch(
                listOf(
                    item(Pass.OPAQUE_STRUCTURE, wrong, 5, tier = Tier.CULLED), item(Pass.OPAQUE_STRUCTURE, wrong, 0),
                    item(Pass.OPAQUE_STRUCTURE, 1, 0), item(Pass.OPAQUE_STRUCTURE, 1, -3),
                ),
            ),
        )
        assertEquals("tiers=near:0,mid:0,far:0,culled:0", Engine.summary(Engine.run(view())).substringBefore(";batches=0;"))
    }

    /** One step at a time, for each tier either side of the shrunk radius. */
    @Test
    fun eachStepMovesOnlyWhatItSays() {
        fun tiers(group: Map3DCityDenseInstanceGroup) = (-1..4).map { Engine.tier(group, it) }
        val (near, mid, far, culled) = Tier.entries
        assertEquals(listOf(near, near, near, near, far, far), tiers(group(174)))
        assertEquals(listOf(near, near, near, far, far, far), tiers(group(175)))
        assertEquals("kept near by its last frame", listOf(near, near, near, far, far, far), tiers(group(384, previous = near)))
        assertEquals(listOf(mid, mid, far, far, far, far), tiers(group(350)))
        assertEquals("a landmark too", listOf(mid, mid, far, far, far, far), tiers(group(350, hero = true)))
        assertEquals(List(6) { far }, tiers(group(1_100)))
        assertEquals("what is culled is not brought back", List(6) { culled }, tiers(group(2_800)))
        assertEquals(List(6) { near }, tiers(group(200, pass = Pass.ROLLING_STOCK)))
        assertEquals(List(6) { mid }, tiers(group(500, pass = Pass.TRANSPARENT_GLASS)))
    }

    @Test
    fun theLadderStopsAtTheFirstStepThatFitsOrAtItsEnd() {
        val one = Engine.run(view(group(500, count = 1, mid = 350_001, far = 1)))
        assertEquals(listOf(Step.DEMOTE_MID_TO_FAR_MASSING), one.applied)
        assertEquals(Verdict.WITHIN_BUDGET, one.final.verdict)
        val never = Engine.run(view(shapes = 500_001))
        assertEquals(Step.entries, never.applied)
        assertEquals(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, never.final.verdict)
    }

    /** Broken tables, each fault named as iOS names it. */
    @Test
    fun everyFaultOfTheRegistryIsNamed() {
        val (gb4, gb6, gb8, gb12) = Registry.deviceBudgets
        assertEquals(listOf("a constant is listed twice"), Registry.problems(constants = Registry.constants + Registry.constants.last().copy(value = 1)))
        fun budgets(vararg budgets: Map3DCityDenseDeviceBudget) = Registry.problems(deviceBudgets = budgets.toList())
        assertEquals(listOf("one budget per device class, in order"), budgets(gb4, gb6, gb12))
        assertEquals(listOf("gb4: a soft limit over its hard limit"), budgets(gb4.copy(maxDrawCallsSoft = 301), gb6, gb8, gb12))
        assertEquals(listOf("gb4: a soft limit over its hard limit"), budgets(gb4.copy(maxTrianglesSoft = 500_001), gb6, gb8, gb12))
        assertEquals("equal is allowed", emptyList<String>(), budgets(gb4.copy(maxDrawCallsSoft = 300, maxTrianglesSoft = 500_000), gb6, gb8, gb12))
        for (same in listOf(gb6.copy(maxDrawCallsHard = 600), gb6.copy(maxTrianglesHard = 1_200_000), gb6.copy(maxInstanceRingBytesHard = 8_388_608))) {
            assertEquals(listOf("gb8: must allow more than gb6"), budgets(gb4, same, gb8, gb12))
        }

        val views = Registry.scenarios
        assertEquals(listOf("scenarios must be S01 to S12 in order"), Registry.problems(scenarios = views.dropLast(1)))
        assertEquals(listOf("a scenario slug is used twice"), Registry.problems(scenarios = views.dropLast(1) + views.last().copy(slug = views[0].slug)))
        fun lastWith(vararg groups: Map3DCityDenseInstanceGroup) = Registry.problems(scenarios = views.dropLast(1) + views.last().copy(groups = groups.toList()))
        assertEquals(listOf("S12: no groups"), lastWith())
        assertEquals(emptyList<String>(), lastWith(group(0, count = 1, near = 1, mid = 1, far = 1)))
        for (bad in listOf(group(0, count = 0), group(-1), group(0, near = 1), group(0, mid = 0), group(0, far = 0))) {
            assertEquals("$bad", listOf("S12: mesh 1 has a bad count, distance or triangles"), lastWith(bad))
        }

        assertEquals(listOf("cases must be C01 to C16 in order"), Registry.problems(cases = Registry.cases.reversed()))
        val oneKind = Registry.cases.map { it.copy(kind = CaseKind.LOD_TIER) }
        assertEquals(listOf("a case kind has no case"), Registry.problems(cases = oneKind))
        assertEquals(listOf("X09", "X10"), Registry.numbered("X", 10).takeLast(2))
    }

    @Test
    fun aWrongAnswerIsNamed() {
        val view = Registry.scenarios[0]
        val check = Registry.cases[0]
        assertEquals(
            listOf("S01: got ${view.expected} expected ?", "C01: got tier=nearDetailed expected !"),
            Engine.mismatches(listOf(view.copy(expected = "?"), Registry.scenarios[1]), listOf(check.copy(expected = "!"), Registry.cases[1])),
        )
    }

    /** iOS's Int has 64 bits: a bucket or a sum past 32 is not cut short. */
    @Test
    fun numbersPast32BitsAreIoss() {
        assertNull("4,294,967,296 is no pass, though its low 32 bits are 0", Registry.pass(4_294_967_296_000))
        assertNull(Registry.pass(Long.MAX_VALUE))
        assertNull(Registry.pass(Long.MIN_VALUE))
        assertEquals(5_120_000_000_000, Engine.batch(listOf(item(Pass.OPAQUE_STRUCTURE, 1, 1_024, triangles = 5_000_000_000))).triangles)
        assertEquals(Tier.CULLED, Engine.evaluateTier((1L shl 32) + 1, Tier.CULLED, isHeroLandmark = true))
    }

    /** Where Swift stops the app, this throws; the last number that Swift answers is answered. Each was asked of Swift. */
    @Test
    fun numbersPast64BitsAreRefused() {
        fun refused(question: () -> Unit) {
            assertThrows(ArithmeticException::class.java) { question() }
        }
        fun opaque(count: Long, triangles: Long) = item(Pass.OPAQUE_STRUCTURE, 1, count, triangles = triangles)
        val most = Long.MAX_VALUE
        val least = Long.MIN_VALUE

        // Rounding up, then the stride before it.
        assertEquals(9_223_372_036_854_771_712, Engine.pageAligned(most - 4_096))
        refused { Engine.pageAligned(most - 4_095) }
        assertEquals(-9_223_372_036_854_771_712, Engine.pageAligned(least))
        val widest = (most - 4_096) / 64
        assertEquals(9_223_372_036_854_771_712, Engine.batchBytes(widest))
        refused { Engine.batchBytes(widest + 1) }
        refused { Engine.batchBytes(1L shl 58) }
        assertEquals(-9_223_372_036_854_771_712, Engine.batchBytes(least / 64))
        refused { Engine.batchBytes(least / 64 - 1) }

        // A frame's triangles, a key's instances and what was turned away.
        assertEquals(most, Engine.batch(listOf(opaque(1, most))).triangles)
        refused { Engine.batch(listOf(opaque(1, most), opaque(1, 1))) }
        refused { Engine.batch(listOf(opaque(2, most / 2 + 1))) }
        assertEquals(least, Engine.batch(listOf(opaque(1, least))).triangles)
        refused { Engine.batch(listOf(opaque(1, least), opaque(1, -1))) }
        refused { Engine.batch(listOf(opaque(1, 0), opaque(most, 0))) }
        val glass = item(Pass.OPAQUE_STRUCTURE, 2_000, most, triangles = most)
        assertEquals(most, Engine.batch(listOf(glass)).rejectedInstances)
        val turnedAway = Engine.batch(listOf(glass, glass.copy(instanceCount = 1)))
        assertEquals(2, turnedAway.rejected.size)
        refused { turnedAway.rejectedInstances }

        // What a scenario brings of its own, and its instances at one tier.
        val one = group(0, near = 10)
        assertEquals(most, Engine.measure(view(one, calls = most - 1), 0).first.drawCalls)
        refused { Engine.measure(view(one, calls = most), 0) }
        assertEquals(most, Engine.measure(view(one, shapes = most - 10), 0).first.triangles)
        refused { Engine.measure(view(one, shapes = most - 9), 0) }
        val culled = group(2_800, count = most)
        assertEquals(listOf(1, 0, 0, most), Engine.run(view(culled, one)).instancesPerTier)
        refused { Engine.run(view(culled, group(2_800))) }
        refused { Engine.run(view(group(0, count = least), group(0, count = -1))) }

        assertEquals(Tier.CULLED, Engine.evaluateTier(most, Tier.CULLED, isHeroLandmark = true))
        assertEquals(Tier.NEAR_DETAILED, Engine.evaluateTier(least, Tier.CULLED, isHeroLandmark = true))
        assertEquals(Verdict.EXCEEDED_FORCE_BOX_FALLBACK, Engine.gate(Device.GB12_PLUS, most, most, most).verdict)
        assertEquals(Verdict.WITHIN_BUDGET, Engine.gate(Device.GB12_PLUS, least, least, least).verdict)
    }

    // endregion

    // region Held to iOS's source

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val specSwift = repository("Sources/GamePresentation/Map3DCityDenseLODBatchSpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/Map3DCityDenseLODBatchEngine.swift")
    private val iosTests = repository("Tests/GamePresentationStandaloneTests/Map3DCityDenseLODBatchTests.swift")
    private val decision1512 = repository("docs/decisions/1512.md")

    private fun rawValue(value: Any): String = value.javaClass.getMethod("getRawValue").invoke(value) as String

    private fun typeHere(name: String): Class<*> = Class.forName("${javaClass.packageName}.$name")

    /** What a type holds, its fields in order. */
    private fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) }.onEach { it.isAccessible = true }

    /** `nearDetailed` as Kotlin writes it: `NEAR_DETAILED`. */
    private fun upper(name: String) = name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase()

    private fun numbers(budget: Map3DCityDenseDeviceBudget) = fields(budget.javaClass).drop(1).map { it.get(budget) as Long }

    /** With [mark] between every three digits. */
    private fun Long.grouped(mark: String) = "$this".reversed().chunked(3).joinToString(mark).reversed()

    @Test
    fun everyIosCaseIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTests).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }
        assertEquals(18, ios.size)
        assertEquals(emptyList<String>(), ios - here.toSet())
    }

    /** Every `static let` that is one number, and no constant here that iOS does not have. */
    @Test
    fun everyConstantIsIoss() {
        val ios = all("""(?m)^    public static let (\w+) = (.+)$""", specSwift + engineSwift)
            .associate { (name, value) -> upper(name) to value.replace("_", "").toLong() }
        val here = Registry.javaClass.declaredFields.filter { Modifier.isStatic(it.modifiers) && it.type == Long::class.java }
            .associate { it.name to it.getLong(null) }
        assertEquals(16, ios.size)
        assertEquals(ios, here)
        assertEquals("each is listed", ios.toList(), Registry.constants.map { upper(it.name) to it.value })
    }

    /** A Kotlin value written as iOS writes it. */
    private fun swift(value: Any?): String = when (value) {
        null -> "nil"
        is Long, is Boolean -> "$value"
        is String -> "\"$value\""
        is Enum<*> -> ".${rawValue(value)}"
        is List<*> -> value.joinToString(", ", "[", "]") { swift(it) }
        else -> fields(value.javaClass).joinToString(", ", ".init(", ")") { "${it.name}: ${swift(it.get(value))}" }
    }

    /** Each table of the registry, row by row and field by field, and no table on iOS that is not here. */
    @Test
    fun everyTableIsIoss() {
        val tables = mapOf(
            "constants" to Registry.constants, "deviceBudgets" to Registry.deviceBudgets,
            "scenarios" to Registry.scenarios, "cases" to Registry.cases,
        )
        assertEquals(tables.keys.toList(), all("""static let (\w+): \[""", specSwift + engineSwift).map { (name) -> name })
        val values = Registry.constants.associate { it.name to it.value }
        for ((name, rows) in tables) {
            val ios = specSwift.substringAfter("static let $name: [").substringAfter("= [\n").substringBefore("\n    ]\n")
                .replace(Regex("""(?<=\d)_(?=\d)"""), "").replace("Map3DCityDenseViewScenario(", ".init(")
                .replace(Regex("""(?<=[(\[])\n\s*|,?\n\s*(?=[)\]])"""), "").replace(Regex(""",\n\s*"""), ", ").trim().removeSuffix(",")
                .replace(Regex("""value: (\w+)""")) { "value: ${values[it.groupValues[1]]}" }
            fun lines(row: String) = row.replace(", .init(", ",\n.init(")
            assertEquals(name, lines(ios), lines(swift(rows).removeSurrounding("[", "]")))
        }
    }

    /** Decision 1512's tables of constants and of device budgets. */
    @Test
    fun theDecisionsTablesAreTheRegistrys() {
        assertEquals(
            Registry.constants.map { listOf(it.name, it.value.grouped(","), it.unit, it.kind.rawValue) },
            all("""(?m)^\| `(\w+)` \| ([\d,]+) \| (\w+) \| `(exactMath|gameDefault)` \|$""", decision1512),
        )
        assertEquals(
            Registry.deviceBudgets.map { budget -> listOf(budget.deviceClass.rawValue) + numbers(budget).map { it.grouped(",") } },
            all("""(?m)^\| `(gb\w+)` \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \| ([\d,]+) \|$""", decision1512),
        )
    }

    @Test
    fun everyEnumHasIossCasesInItsOrder() {
        val ios = all("""(?ms)^public enum (\w+): String,[^{]*\{(.*?)^}""", specSwift + engineSwift)
        assertEquals(7, ios.size)
        for ((name, body) in ios) {
            val cases = all("""(?m)^    case (\w+)$""", body).map { (case) -> case }
            val here = typeHere(name).enumConstants!!
            assertEquals(name, cases, here.map { rawValue(it) })
            assertEquals(name, cases.map(::upper), here.map { (it as Enum<*>).name })
            val ranks = all("""case \.(\w+): (\d)""", body.substringAfter("var rank: Int", ""))
            val hasRank = here.first().javaClass.methods.any { it.name == "getRank" }
            assertEquals(name, ranks, if (hasRank) here.map { listOf(rawValue(it), "${it.javaClass.getMethod("getRank").invoke(it)}") } else emptyList<Any>())
        }
    }

    @Test
    fun everyStructHasIossFieldsInItsOrder() {
        val ios = all("""(?ms)^public struct (\w+):[^{]*\{(.*?)^}""", specSwift + engineSwift)
        assertEquals(11, ios.size)
        for ((name, body) in ios) {
            val stored = all("""(?m)^    public var (\w+): (\S+)$""", body).map { (field, type) ->
                field to when {
                    type == "Int" -> "long"
                    type == "Bool" -> "boolean"
                    type.startsWith("[") -> "List"
                    else -> type.removeSuffix("?")
                }
            }
            assertEquals(name, stored, fields(typeHere(name)).map { it.name to it.type.simpleName })
        }
    }

    @Test
    fun everyFunctionOfIossIsHereByItsName() {
        val ios = all("""(?ms)^public enum (\w+) \{(.*?)^}""", specSwift + engineSwift)
        assertEquals(2, ios.size)
        for ((name, body) in ios) {
            val functions = all("""(?m)^    (?:public )?static func (\w+)""", body).map { (function) -> function }.sorted()
            val here = typeHere(name).declaredMethods.filter { Modifier.isPublic(it.modifiers) && '$' !in it.name && !it.name.startsWith("get") }
            assertEquals(name, functions, here.map { it.name }.sorted())
        }
    }

    /** What `problems()` says, word for word and in order. */
    @Test
    fun everyFaultIsWordedAsOnIos() {
        val ios = all("""found\.append\("(.+?)"\) *[\n}]""", specSwift).map { (words) -> words.replace(Regex("""\\\(([\w.]+)\)"""), "\\\${$1}") }
        val here = all("""found \+= "(.+?)"\n""", StringsAndWiringTestSources.source("Map3DCityDenseLODBatchSpec.kt")).map { (words) -> words }
        assertEquals(18, ios.size)
        assertEquals(ios, here)
    }

    /** The checks of the constants themselves: with the right constants no answer tells a wrong check from a right one. */
    @Test
    fun theConstantsAreCheckedAsOnIos() {
        fun plain(code: String) = code.filterNot(Char::isWhitespace).replace(",)", ")").replace("0L", "0")
        val swift = specSwift.substringAfter("func problems()").substringBefore("let constantNames")
        val kotlin = StringsAndWiringTestSources.source("Map3DCityDenseLODBatchSpec.kt").substringAfter("fun problems(").substringBefore("if (constants.")
        val named = Registry.constants.fold(swift) { code, constant -> code.replace(constant.name, upper(constant.name)) }
        val ios = all("""if (.+?) \{\s*found""", named).map { (check) -> plain(check) }
        val here = all("""if \((.+)\) (?:\{\s*)?found""", kotlin).map { (check) -> plain(check) }
        assertEquals(8, ios.size)
        assertEquals(ios, here)
        assertEquals(plain(named.substringAfter("min(").substringBefore("\n        if")), plain(kotlin.substringAfter("minOf(").substringBefore("\n        if")))
    }

    /**
     * iOS's two files, without comments and white space, are the ones ported. Red:
     * port what changed there, run decision 2072's Swift program again for
     * [swiftAnswers], then put the new numbers here.
     */
    @Test
    fun iosFilesAreTheOnesPorted() {
        fun code(swift: String) = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertEquals("the spec", "7dc96d9c943a37b0", fnv(code(specSwift)))
        assertEquals("the engine", "1217cea39d7f6155", fnv(code(engineSwift)))
    }

    /** No platform type and no fraction; an Int only counts what is in a list. */
    @Test
    fun bothFilesArePlainKotlin() {
        for (name in listOf("Spec", "Engine")) {
            val code = StringsAndWiringTestSources.source("Map3DCityDenseLODBatch$name.kt")
                .replace(Regex("""(?s)/\*.*?\*/"""), "").replace(Regex("//.*"), "")
            val imports = all("""(?m)^import (\S+)""", code).map { (import) -> import }
            assertEquals(name, emptyList<String>(), imports.filterNot { it.startsWith("io.github.a91453.railwaygame.Map3DCityDense") })
            assertFalse(name, Regex("""\b(android|androidx|java|javax)\.|\b(Float|Double)\b""").containsMatchIn(code))
            assertEquals(name, emptyList<String>(), all("""(\w+): Int\b""", code).map { (of) -> of } - setOf("rank", "level", "count"))
        }
    }

    // endregion

    // region The Swift engine's own answers

    /**
     * What the Swift engine answered: how many questions of each kind, asked from a
     * generator started at 2072, and the FNV-1a of the answers' lines. Worked out by
     * running the Swift files with the program in decision 2072 §4, not by this
     * code. The questions below are that program's, draw for draw.
     */
    private val swiftAnswers = listOf(
        Triple("tier", 30_000, "71954b273bff3c3a"),
        Triple("batch", 25_000, "e4ab22cefa6cedc5"),
        Triple("gate", 15_000, "a531d5cbb3ee490c"),
        Triple("scenario", 20_000, "1443c463b1686ae9"),
        Triple("check", 10_000, "3c33e4a43c3b3ea4"),
    )

    @Test
    fun answersAHundredThousandRandomQuestionsAsSwiftDoes() {
        val draw = Draw()
        val questions = mapOf<String, (Draw) -> String>(
            "tier" to ::tier, "batch" to ::batch, "gate" to ::gate, "scenario" to ::scenario, "check" to ::check,
        )
        val lines = swiftAnswers.map { (name, count, _) -> List(count) { questions.getValue(name)(draw) } }
        assertEquals(swiftAnswers, swiftAnswers.zip(lines) { (name, count, _), said -> Triple(name, count, fnv(said.joinToString("") { "$it\n" })) })

        // The questions reach every kind of answer, so equal ones mean something.
        val said = lines.flatten().flatMap { it.split(' ', '/', '[', ']', ',', ';', '=') }.toSet()
        val possible = listOf(Tier.entries, Pass.entries, Verdict.entries, Step.entries).flatten().map { rawValue(it) } +
            listOf("none", "true", "false", "sizes", "frameBytes", "rejectedItems", "recommended", "tier")
        assertEquals(emptyList<String>(), possible - said)
        val ladders = lines[3].map { it.substringAfter("applied=").substringBefore(";finalDrawCalls") }.toSet()
        assertEquals("the ladder ends at every step, and past the last", 6, ladders.size)
    }

    private class Draw {
        private var state = 2072uL

        fun below(n: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % n.toULong()).toLong()
        }

        fun <T> one(of: List<T>): T = of[below(of.size.toLong()).toInt()]
        fun flag() = below(2) == 0L

        /** One short, exact, or one over. */
        fun near(vararg of: Long): Long = one(of.toList()) + below(3) - 1
    }

    private val beyond = 5_000_000_000L

    /** Beside every threshold and both ends of its band. */
    private fun distance(draw: Draw): Long {
        val anywhere = draw.below(4_500)
        return draw.near(
            0, 175, 315, 350, 385, 1_065, 1_100, 1_135, 2_765, 2_800, 2_835, 4_165, 4_200, 4_235, beyond, -beyond, anywhere, anywhere,
        )
    }

    private fun previous(draw: Draw): Tier? = if (draw.below(3) == 0L) null else draw.one(Tier.entries)
    private fun count(draw: Draw) = draw.near(0, 1, 1, 64, 128, 600, 1_024, 1_024, 2_048, -5)

    /** Mostly a bucket of the pass, sometimes at the edge of any. */
    private fun bucket(draw: Draw, pass: Pass): Long {
        val own = pass.rank * 1_000 + draw.below(2)
        val edge = draw.near(0, 1_000, 2_000, 3_000, beyond, -beyond)
        return if (draw.below(4) == 0L) edge else own
    }

    private fun tier(draw: Draw): String {
        val distance = distance(draw)
        val previous = previous(draw)
        val hero = draw.flag()
        val near = draw.one(listOf(350, 350, 175, 0, 1_100, 2_000, beyond, -beyond))
        val ranges = Tier.entries.joinToString(" ") { tier -> Engine.range(tier, hero, near).let { (lower, upper) -> "$lower-${upper ?: "none"}" } }
        return "${Engine.evaluateTier(distance, previous, hero).rawValue} ${Engine.rawTier(distance, hero, near).rawValue} ${Engine.cullMeters(hero)} $ranges"
    }

    private fun item(draw: Draw): Map3DCityDenseDrawItem {
        val pass = draw.one(Pass.entries)
        val mesh = draw.one(listOf(1, 1, 2, 10, -1, beyond))
        val tier = draw.one(Tier.entries)
        val material = bucket(draw, pass)
        val count = count(draw)
        return Map3DCityDenseDrawItem(pass, mesh, tier, material, count, draw.near(1, 10, 400, 5_000, 0, beyond, -beyond))
    }

    private fun line(plan: Map3DCityDenseBatchPlan): String {
        val batches = plan.batches.joinToString(" ") {
            "${it.pass.rawValue}/${it.meshAssetID}/${it.lodTier.rawValue}/${it.materialBucketID}/${it.instanceCount}@${it.byteOffset}"
        }
        val rejected = plan.rejected.joinToString(" ") {
            "${it.pass.rawValue}/${it.meshAssetID}/${it.lodTier.rawValue}/${it.materialBucketID}/${it.instanceCount}/${it.trianglesPerInstance}"
        }
        return "[$batches] [$rejected] ${plan.triangles} ${plan.frameBytes} ${plan.ringBytes} ${plan.rejectedInstances}"
    }

    private fun batch(draw: Draw): String {
        val items = List(draw.below(9).toInt()) { item(draw) }
        val bytes = draw.near(0, 4_096, 8_192, beyond, -beyond, -4_096)
        val some = count(draw)
        val pass = Registry.pass(bucket(draw, Pass.OPAQUE_STRUCTURE))?.rawValue ?: "none"
        return "${line(Engine.batch(items))} [${items.joinToString(" ") { "${Engine.accepts(it)}" }}] ${Engine.pageAligned(bytes)} ${Engine.batchBytes(some)} $pass"
    }

    private fun gate(draw: Draw): String {
        val b = Registry.budget(draw.one(Device.entries))
        val calls = draw.near(b.maxDrawCallsSoft, b.maxDrawCallsSoft, b.maxDrawCallsHard, 0, -beyond, beyond)
        val shapes = draw.near(b.maxTrianglesSoft, b.maxTrianglesSoft, b.maxTrianglesHard, 0, -beyond, beyond)
        val ring = draw.near(b.maxInstanceRingBytesHard, b.maxInstanceRingBytesHard, 0, 0, -beyond, beyond)
        return Engine.gate(b.deviceClass, calls, shapes, ring).let { "${it.verdict.rawValue} ${Engine.list(it.recommended)}" }
    }

    private fun group(draw: Draw): Map3DCityDenseInstanceGroup {
        val pass = draw.one(List(3) { Pass.OPAQUE_STRUCTURE } + Pass.entries)
        val mesh = 1 + draw.below(3)
        val material = bucket(draw, pass)
        val distance = distance(draw)
        val previous = previous(draw)
        val hero = draw.below(4) == 0L
        val count = count(draw)
        val near = draw.one(listOf<Long>(5_000, 1_200, 240))
        val mid = draw.one(listOf<Long>(900, 200, 60))
        val far = draw.one(listOf<Long>(10, 40, 400))
        return Map3DCityDenseInstanceGroup(pass, mesh, material, distance, previous, hero, count, near, mid, far)
    }

    private fun line(m: Map3DCityDenseFrameMeasure) = "${m.drawCalls}/${m.triangles}/${m.frameBytes}/${m.ringBytes}/${m.batches}/${m.verdict.rawValue}"

    private fun scenario(draw: Draw): String {
        val b = Registry.budget(draw.one(Device.entries))
        val calls = draw.one(listOf(b.maxDrawCallsSoft - 3, b.maxDrawCallsHard - 3, 0))
        val shapes = draw.one(listOf(0, 0, b.maxTrianglesSoft / 2, b.maxTrianglesSoft - 5_000))
        val groups = List(draw.below(7).toInt()) { group(draw) }
        val view = Map3DCityDenseViewScenario("S99", "", "", b.deviceClass, calls, shapes, groups, "")
        val outcome = Engine.run(view)
        val levels = (-1..4).joinToString(" ") { level ->
            "${line(Engine.measure(view, level).first)} ${groups.joinToString(",") { Engine.tier(it, level).rawValue }}"
        }
        return "${Engine.summary(outcome)} ${outcome.instancesPerTier} ${line(outcome.initial)} ${line(outcome.final)} $levels"
    }

    private fun check(draw: Draw): String {
        val pass = draw.one(Pass.entries)
        val kind = draw.one(CaseKind.entries)
        val distance = distance(draw)
        val previous = previous(draw)
        val hero = draw.flag()
        val material = bucket(draw, pass)
        val count = count(draw)
        val b = Registry.budget(draw.one(Device.entries))
        val calls = draw.near(b.maxDrawCallsSoft, b.maxDrawCallsHard)
        val shapes = draw.near(b.maxTrianglesSoft, b.maxTrianglesHard)
        val ring = draw.near(0, b.maxInstanceRingBytesHard)
        return Engine.outcome(
            Map3DCityDenseVerificationCase("C99", "", kind, distance, previous, hero, pass, material, count, b.deviceClass, calls, shapes, ring, ""),
        )
    }

    private fun fnv(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        return digest.toString(16)
    }

    // endregion
}
