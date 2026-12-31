package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.WornTrainModels.Car.CAB
import io.github.a91453.railwaygame.WornTrainModels.Car.MIDDLE
import io.github.a91453.railwaygame.WornTrainModels.Car.TAIL
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random
import kotlin.math.cos
import kotlin.math.sin

/**
 * Decision 2474: dynamic live 3D consist car counts (1–16 cars), orientation,
 * reach calculation, entity-reuse resizing, per-frame entity-creation pacing,
 * zero-leak entity accounting, and exact triangle conservation.
 */
class DynamicConsistSizingTest {

    // --- 1. desiredCars ---

    @Test
    fun desiredCars_coversAllStandardFormationsFromPosesOrFrame() {
        val formations = listOf(1, 2, 3, 4, 6, 8, 12, 16)
        for (cars in formations) {
            assertEquals("poses=$cars", cars, DynamicConsistSizing.desiredCars(cars, frameCars = 4f))
            assertEquals("frame=$cars", cars, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = cars.toFloat()))
        }
    }

    @Test
    fun desiredCars_prefersValidPosesOverFrameCars() {
        assertEquals(12, DynamicConsistSizing.desiredCars(posesCount = 12, frameCars = 4f))
        assertEquals(1, DynamicConsistSizing.desiredCars(posesCount = 1, frameCars = 12f))
        assertEquals(16, DynamicConsistSizing.desiredCars(posesCount = 16, frameCars = Float.NaN))
        assertEquals(6, DynamicConsistSizing.desiredCars(posesCount = 6, frameCars = -8f))
    }

    @Test
    fun desiredCars_clampsAboveMaxAndFallsBackOnInvalidInputs() {
        assertEquals(MAX_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 17, frameCars = 4f))
        assertEquals(MAX_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 100, frameCars = 4f))
        assertEquals(MAX_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 17f))
        assertEquals(MAX_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 250f))
        assertEquals(MAX_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = Float.MAX_VALUE))

        // Rounding finite positive values
        assertEquals(1, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 0.5f))
        assertEquals(DEFAULT_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 0.4f))
        assertEquals(12, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 11.6f))
        assertEquals(11, DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = 11.4f))

        // Non-positive or non-finite values fall back to default 4
        val badFrameValues = listOf(0f, -0f, -1f, -12f, Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)
        for (bad in badFrameValues) {
            assertEquals("poses=0 frame=$bad", DEFAULT_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(0, bad))
            assertEquals("poses=-3 frame=$bad", DEFAULT_LIVE_CONSIST_CARS, DynamicConsistSizing.desiredCars(-3, bad))
        }
        // Negative posesCount falls back to valid frameCars
        assertEquals(8, DynamicConsistSizing.desiredCars(posesCount = -2, frameCars = 8f))
    }

    // --- 2. Orientation, carAt, curves & tunnel visibility across 1..16 cars ---

    @Test
    fun singleCarConsist_neverFlipsInStraightOrPosePlacement() {
        val singlePose = carPose(carIndex = 0, role = CarRole.SINGLE, flipped = false)
        assertFalse("1-car straight without own tail must face forward", DynamicConsistSizing.straightCarFlipped(0, 1, hasOwnTail = false))
        assertFalse("1-car straight with own tail must face forward", DynamicConsistSizing.straightCarFlipped(0, 1, hasOwnTail = true))
        assertFalse("1-car pose without own tail must face forward", DynamicConsistSizing.poseCarFlipped(0, 1, 1, singlePose, hasOwnTail = false))
        assertFalse("1-car pose with own tail must face forward", DynamicConsistSizing.poseCarFlipped(0, 1, 1, singlePose, hasOwnTail = true))
        assertEquals(CAB, WornTrainModels.carAt(0, 1, hasMiddle = true, hasTail = false))
        assertEquals(CAB, WornTrainModels.carAt(0, 1, hasMiddle = true, hasTail = true))
        assertEquals(CAB, WornTrainModels.carAt(0, 1, hasMiddle = false, hasTail = true))
        assertEquals(CAB, WornTrainModels.carAt(0, 1, hasMiddle = false, hasTail = false))
    }

    @Test
    fun multiCarConsists_orientFrontMiddleAndRearCorrectlyAcrossAllFormations() {
        for (cars in listOf(2, 3, 4, 6, 8, 12, 16)) {
            // Standard EMU/Shinkansen (hasMiddle = true, hasTail = false)
            val std = List(cars) { WornTrainModels.carAt(it, cars, hasMiddle = true, hasTail = false) }
            assertEquals(CAB, std.first())
            assertEquals(CAB, std.last())
            for (i in 1 until cars - 1) assertEquals("cars=$cars idx=$i", MIDDLE, std[i])

            // Locomotive + coaches + own tail (hasMiddle = true, hasTail = true)
            val ownTail = List(cars) { WornTrainModels.carAt(it, cars, hasMiddle = true, hasTail = true) }
            assertEquals(CAB, ownTail.first())
            assertEquals(TAIL, ownTail.last())
            for (i in 1 until cars - 1) assertEquals("ownTail cars=$cars idx=$i", MIDDLE, ownTail[i])

            // Straight placement flips only rear car when there is no dedicated tail mesh
            for (i in 0 until cars) {
                val isLast = i == cars - 1
                assertEquals(isLast, DynamicConsistSizing.straightCarFlipped(i, cars, hasOwnTail = false))
                assertFalse(DynamicConsistSizing.straightCarFlipped(i, cars, hasOwnTail = true))
            }

            // Pose placement matches every slot 1:1
            val poses = List(cars) { idx ->
                val role = when (idx) {
                    0 -> CarRole.CAB_FRONT
                    cars - 1 -> CarRole.CAB_REAR
                    else -> CarRole.MIDDLE
                }
                carPose(carIndex = idx, role = role, flipped = idx == cars - 1)
            }
            for (i in 0 until cars) {
                assertEquals(i, carPoseSlotFor(i, cars, poses.size))
                val isLast = i == cars - 1
                assertEquals(isLast, DynamicConsistSizing.poseCarFlipped(i, cars, poses.size, poses[i], hasOwnTail = false))
                assertFalse(DynamicConsistSizing.poseCarFlipped(i, cars, poses.size, poses[i], hasOwnTail = true))
            }
        }
    }

    @Test
    fun twelveCarConsist_curvesAndHidesOnlyCarsFullyInsideTunnel() {
        val cars = 12
        val radius = 300.0
        val carLength = 25.0
        val poses = List(cars) { idx ->
            val angle = idx * (carLength / radius)
            val nextAngle = angle - (carLength / radius)
            val vis = when {
                idx < 4 -> TunnelVisibility.HIDDEN
                idx == 4 -> TunnelVisibility.PARTIAL
                else -> TunnelVisibility.VISIBLE
            }
            val role = when (idx) {
                0 -> CarRole.CAB_FRONT
                cars - 1 -> CarRole.CAB_REAR
                else -> CarRole.MIDDLE
            }
            CarPose3DV1(
                trainId = 700,
                carIndex = idx,
                carRoleRaw = role.rawValue,
                tunnelVisibilityRaw = vis.rawValue,
                modelClass = 1,
                flags = if (idx == cars - 1) CarPose3DV1.FLAG_MODEL_FLIPPED else 0,
                frontX = (radius * cos(nextAngle)).toFloat(),
                frontY = (idx * 0.4f),
                frontZ = (radius * sin(nextAngle)).toFloat(),
                backX = (radius * cos(angle)).toFloat(),
                backY = ((idx + 1) * 0.4f),
                backZ = (radius * sin(angle)).toFloat(),
            )
        }
        val drawnOutsideBore = ArrayList<Int>()
        val drawnInsideBore = ArrayList<Int>()
        val forwardX = FloatArray(cars)
        val matrix = FloatArray(16)
        fun drawn(pose: CarPose3DV1, isInBore: Boolean) = isInBore || isCarPoseDrawn(pose)
        for (entity in 0 until cars) {
            val slot = carPoseSlotFor(entity, cars, poses.size)
            assertEquals(entity, slot)
            val pose = poses[slot]
            if (drawn(pose, isInBore = false)) drawnOutsideBore.add(entity)
            if (drawn(pose, isInBore = true)) drawnInsideBore.add(entity)
            val flipped = DynamicConsistSizing.poseCarFlipped(entity, cars, poses.size, pose, hasOwnTail = false)
            writeCarPoseTransform(pose, flipped, matrix)
            forwardX[entity] = matrix[0]
            assertEquals(pose.centerX, matrix[12], 1e-4f)
            assertEquals(pose.centerY, matrix[13], 1e-4f)
            assertEquals(pose.centerZ, matrix[14], 1e-4f)
        }
        assertEquals((4 until 12).toList(), drawnOutsideBore)
        assertEquals((0 until 12).toList(), drawnInsideBore)
        // Distinct cars along the 90-degree curve have distinct forward headings (not rigid straight body).
        assertNotEquals(forwardX[0], forwardX[5], 0.05f)
        assertNotEquals(forwardX[5], forwardX[10], 0.05f)
    }

    @Test
    fun carPoseSlots_remainValidAcrossFullOneToSixteenModelRangeAndOverflow() {
        for (models in 0..MAX_LIVE_CONSIST_CARS) {
            for (cars in 0..20) {
                val seen = HashSet<Int>()
                for (entity in 0 until models) {
                    val slot = carPoseSlotFor(entity, models, cars)
                    if (slot < 0) continue
                    assertTrue("models=$models cars=$cars entity=$entity slot=$slot", slot in 0 until cars)
                    assertTrue("duplicate slot $slot", seen.add(slot))
                }
                if (models > 0 && cars > 0) {
                    assertEquals(0, carPoseSlotFor(0, models, cars))
                    assertEquals(minOf(models, cars), seen.size)
                }
            }
        }
        // 18-car overflow clamped to 16 models: last model (index 15) stands for a middle car and flips rearwards.
        val middlePose = carPose(carIndex = 15, role = CarRole.MIDDLE, flipped = false)
        assertTrue(DynamicConsistSizing.poseCarFlipped(15, 16, 18, middlePose, hasOwnTail = false))
        assertFalse(DynamicConsistSizing.poseCarFlipped(15, 16, 18, middlePose, hasOwnTail = true))
    }

    // --- 3. Car pitch & destination board reach ---

    @Test
    fun safeStraightCarPitch_andConsistReachLength_handleLongConsistsAndInvalidFloats() {
        assertEquals(20.5f, DynamicConsistSizing.safeStraightCarPitch(20.5f), 0f)
        assertEquals(25.0f, DynamicConsistSizing.safeStraightCarPitch(25.0f), 0f)
        assertEquals(MIN_STRAIGHT_CAR_PITCH_METRES, DynamicConsistSizing.safeStraightCarPitch(14.0f), 0f)
        assertEquals(MAX_CAR_PITCH_METRES, DynamicConsistSizing.safeStraightCarPitch(120.0f), 0f)
        for (bad in listOf(0f, -5f, Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)) {
            assertEquals(DEFAULT_LIVE_CAR_PITCH_METRES, DynamicConsistSizing.safeStraightCarPitch(bad), 0f)
            assertEquals(DEFAULT_LIVE_CAR_PITCH_METRES, DynamicConsistSizing.safeStraightCarPitch(bad, bad), 0f)
        }

        // 12-car THSR 700T (25 m pitch) and 16-car Tokaido Shinkansen (25 m pitch)
        val thsrLength = DynamicConsistSizing.consistReachLengthMetres(12, 12f, 20.5f, 25f)
        assertEquals(300f, thsrLength, 0f)
        assertTrue(
            "tail car of 12-car THSR must fall within board culling reach",
            Map3DTrainBoardLOD.REACH + thsrLength >= 11 * 25.0 + Map3DTrainBoardLOD.REACH,
        )
        val shinkansenLength = DynamicConsistSizing.consistReachLengthMetres(16, 16f, 20.5f, 25f)
        assertEquals(400f, shinkansenLength, 0f)
        assertTrue(
            "tail car of 16-car Shinkansen must fall within board culling reach",
            Map3DTrainBoardLOD.REACH + shinkansenLength >= 15 * 25.0 + Map3DTrainBoardLOD.REACH,
        )

        // Single-car railcar keeps a tight reach
        assertEquals(20.5f, DynamicConsistSizing.consistReachLengthMetres(1, 1f, 20.5f, 14f), 0f)

        // Non-finite inputs never leak NaN or Infinity into board culling
        for (bad in listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, -10f)) {
            val len = DynamicConsistSizing.consistReachLengthMetres(6, bad, bad, bad)
            assertTrue("length must be finite for $bad", len.isFinite())
            assertEquals(6f * DEFAULT_LIVE_CAR_PITCH_METRES, len, 0f)
        }
    }

    // --- 4. Entity-reuse resize planner ---

    @Test
    fun planEntityResize_conservesEveryEntityAndRoleAcrossAllCombinations() {
        for (hasMiddle in listOf(false, true)) {
            for (hasTail in listOf(false, true)) {
                for (oldCars in 0..MAX_LIVE_CONSIST_CARS) {
                    val oldEntities = IntArray(oldCars) { 100 + it }
                    val oldRoleById = HashMap<Int, WornTrainModels.Car>(oldCars)
                    for (i in 0 until oldCars) {
                        oldRoleById[oldEntities[i]] = WornTrainModels.carAt(i, oldCars, hasMiddle, hasTail)
                    }
                    for (newCars in MIN_LIVE_CONSIST_CARS..MAX_LIVE_CONSIST_CARS) {
                        val plan = DynamicConsistSizing.planEntityResize(oldEntities, newCars, hasMiddle, hasTail)
                        assertEquals(newCars, plan.slots.size)
                        val reused = plan.slots.filter { it != EntityResizePlan.NEW_ENTITY }
                        val destroyed = plan.destroy.toList()
                        assertEquals(
                            "createdCount mismatch ($oldCars->$newCars mid=$hasMiddle tail=$hasTail)",
                            plan.slots.count { it == EntityResizePlan.NEW_ENTITY },
                            plan.createdCount,
                        )
                        assertEquals(
                            "newEntitiesNeeded mismatch ($oldCars->$newCars mid=$hasMiddle tail=$hasTail)",
                            DynamicConsistSizing.newEntitiesNeeded(oldCars, newCars, hasMiddle, hasTail),
                            plan.createdCount,
                        )
                        assertEquals("reused contains duplicates", reused.size, reused.toSet().size)
                        assertEquals("destroy contains duplicates", destroyed.size, destroyed.toSet().size)
                        assertTrue("entity both reused and destroyed", (reused.toSet() intersect destroyed.toSet()).isEmpty())
                        assertEquals("entity leaked or invented", oldEntities.toSet(), reused.toSet() + destroyed.toSet())
                        for (i in 0 until newCars) {
                            val entity = plan.slots[i]
                            if (entity != EntityResizePlan.NEW_ENTITY) {
                                val expectedRole = WornTrainModels.carAt(i, newCars, hasMiddle, hasTail)
                                assertEquals("role mismatch at slot $i", expectedRole, oldRoleById[entity])
                            }
                        }
                    }
                }
            }
        }
    }

    @Test
    fun planEntityResize_preservesCabEntitiesOnGrowAndShrink_andIgnoresZeroSentinel() {
        // 4 -> 6 standard EMU: reuses both cabs and both middles, creates 2 middles, destroys 0.
        val grow = DynamicConsistSizing.planEntityResize(intArrayOf(10, 11, 12, 13), 6, hasMiddle = true, hasTail = false)
        assertArrayEquals(intArrayOf(10, 11, 12, 0, 0, 13), grow.slots)
        assertEquals(0, grow.destroy.size)
        assertEquals(2, grow.createdCount)

        // 6 -> 4 standard EMU: keeps front cab (10), rear cab (13), first two middles (11, 12); destroys surplus middles (14, 15).
        val shrink = DynamicConsistSizing.planEntityResize(intArrayOf(10, 11, 12, 14, 15, 13), 4, hasMiddle = true, hasTail = false)
        assertArrayEquals(intArrayOf(10, 11, 12, 13), shrink.slots)
        assertArrayEquals(intArrayOf(14, 15), shrink.destroy)
        assertEquals(0, shrink.createdCount)

        // 4 -> 1 single railcar: keeps leading cab (10), destroys rear cab + middles.
        val toSingle = DynamicConsistSizing.planEntityResize(intArrayOf(10, 11, 12, 13), 1, hasMiddle = true, hasTail = false)
        assertArrayEquals(intArrayOf(10), toSingle.slots)
        assertEquals(setOf(11, 12, 13), toSingle.destroy.toSet())
        assertEquals(0, toSingle.createdCount)

        // Zero sentinel in input is ignored cleanly (never reused or queued for destruction).
        val withZero = DynamicConsistSizing.planEntityResize(intArrayOf(10, 0, 12), 2, hasMiddle = true, hasTail = false)
        assertArrayEquals(intArrayOf(10, 12), withZero.slots)
        assertEquals(0, withZero.destroy.size)
    }

    @Test
    fun largestAffordableCars_convergesMonotonicallyEvenWithOneEntityPerFrame() {
        for (hasMiddle in listOf(false, true)) {
            for (hasTail in listOf(false, true)) {
                var cars = 1
                var steps = 0
                while (cars < MAX_LIVE_CONSIST_CARS) {
                    val next = DynamicConsistSizing.largestAffordableCars(cars, MAX_LIVE_CONSIST_CARS, 1, hasMiddle, hasTail)
                    assertTrue("must advance ($cars, mid=$hasMiddle, tail=$hasTail)", next > cars)
                    assertTrue(DynamicConsistSizing.newEntitiesNeeded(cars, next, hasMiddle, hasTail) <= 1)
                    cars = next
                    steps++
                    assertTrue(steps <= MAX_LIVE_CONSIST_CARS)
                }
                assertEquals(MAX_LIVE_CONSIST_CARS, cars)
            }
        }
    }

    // --- 5. Full Live Pool Coordinator + Triangle & Entity Lifecycle Simulation ---

    private data class KindSpec(
        val available: Boolean = true,
        val hasMiddle: Boolean = true,
        val hasTail: Boolean = false,
        val cabTris: Int = 1200,
        val midTris: Int = 900,
        val tailTris: Int = 1100,
    ) {
        fun trisFor(role: WornTrainModels.Car): Int = when (role) {
            CAB -> cabTris
            MIDDLE -> if (hasMiddle) midTris else cabTris
            TAIL -> if (hasTail) tailTris else cabTris
        }

        fun consistTriangles(cars: Int): Int {
            var sum = 0
            for (i in 0 until cars) sum += trisFor(WornTrainModels.carAt(i, cars, hasMiddle, hasTail))
            return sum
        }
    }

    private class FakeConsist(
        val kind: Int,
        val entities: IntArray,
        val triangles: Int,
        var trainId: Long = -1L,
    )

    private class FakePoolHarness(val specs: List<KindSpec>) {
        val pools = Array(specs.size) { ArrayList<FakeConsist>() }
        val coordinator = DynamicConsistPoolCoordinator(specs.size)
        val liveEntities = LinkedHashSet<Int>()
        var nextEntityId = 1
        var trainTriangles = 0
        var totalEntityCreates = 0
        var totalEntityDestroys = 0
        var boardUnmountCount = 0

        data class TrainDemand(val kind: Int, val trainId: Long, val cars: Int)

        private fun allocEntity(): Int {
            val id = nextEntityId++
            assertTrue("duplicate entity $id", liveEntities.add(id))
            totalEntityCreates++
            return id
        }

        private fun freeEntity(id: Int) {
            assertTrue("destroyed non-live entity $id", liveEntities.remove(id))
            totalEntityDestroys++
        }

        private fun createConsist(kind: Int, cars: Int): FakeConsist {
            val spec = specs[kind]
            val entities = IntArray(cars) { allocEntity() }
            val tris = spec.consistTriangles(cars)
            trainTriangles += tris
            return FakeConsist(kind, entities, tris)
        }

        private fun resizeConsist(kind: Int, consist: FakeConsist, newCars: Int): FakeConsist {
            val spec = specs[kind]
            val plan = DynamicConsistSizing.planEntityResize(consist.entities, newCars, spec.hasMiddle, spec.hasTail)
            if (plan.destroy.isNotEmpty()) {
                boardUnmountCount++
                for (e in plan.destroy) freeEntity(e)
            }
            val entities = IntArray(newCars) { idx ->
                val slot = plan.slots[idx]
                if (slot != EntityResizePlan.NEW_ENTITY) slot else allocEntity()
            }
            val newTris = spec.consistTriangles(newCars)
            trainTriangles += newTris - consist.triangles
            return FakeConsist(kind, entities, newTris, trainId = consist.trainId)
        }

        private fun destroyConsist(consist: FakeConsist) {
            boardUnmountCount++
            for (e in consist.entities) freeEntity(e)
            trainTriangles -= consist.triangles
        }

        fun step(
            demands: List<TrainDemand>,
            maxNewCarEntities: Int = MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME,
            maxNewConsists: Int = TRAIN_MODELS_MADE_PER_FRAME,
        ): PoolReconcileStats {
            val needed = IntArray(specs.size)
            val drawnKinds = IntArray(demands.size)
            val drawnIds = LongArray(demands.size)
            val drawnCars = IntArray(demands.size)
            for ((i, d) in demands.withIndex()) {
                drawnKinds[i] = d.kind
                drawnIds[i] = d.trainId
                drawnCars[i] = d.cars
                if (d.kind in specs.indices && specs[d.kind].available) needed[d.kind]++
            }
            val pooled = IntArray(specs.size) { pools[it].size }
            val targets = pooledModelTargets(pooled, needed, maxNew = maxNewConsists)
            val createsBefore = totalEntityCreates
            val stats = coordinator.reconcile(
                pools = pools,
                targets = targets,
                drawnCount = demands.size,
                drawnKinds = drawnKinds,
                drawnTrainIds = drawnIds,
                drawnCars = drawnCars,
                kindAvailable = { specs[it].available },
                hasMiddle = { specs[it].hasMiddle },
                hasTail = { specs[it].hasTail },
                carsOf = { it.entities.size },
                trainIdOf = { it.trainId },
                create = ::createConsist,
                resize = ::resizeConsist,
                destroy = { _, c -> destroyConsist(c) },
                maxNewCarEntities = maxNewCarEntities,
            )
            val actualCreated = totalEntityCreates - createsBefore
            assertEquals("reported createdCarEntities must match actual allocations", actualCreated, stats.createdCarEntities)
            assertTrue("created $actualCreated > max $maxNewCarEntities", actualCreated <= maxNewCarEntities)

            // Simulate updateTrainsAndCamera assigning trainId to active slots & clearing idle ones.
            val used = IntArray(specs.size)
            for (d in demands) {
                if (d.kind !in specs.indices || !specs[d.kind].available) continue
                val pool = pools[d.kind]
                if (used[d.kind] < pool.size) {
                    pool[used[d.kind]++].trainId = d.trainId
                }
            }
            for (k in pools.indices) {
                for (i in used[k] until pools[k].size) {
                    pools[k][i].trainId = -1L
                }
            }
            verifyInvariants()
            return stats
        }

        fun dropPool(kind: Int) {
            for (c in pools[kind]) destroyConsist(c)
            pools[kind].clear()
            verifyInvariants()
        }

        fun dropAll() {
            for (k in pools.indices) dropPool(k)
            assertTrue("entities leaked after dropAll: $liveEntities", liveEntities.isEmpty())
            assertEquals("trainTriangles drifted after dropAll", 0, trainTriangles)
        }

        fun verifyInvariants() {
            val expectedEntities = HashSet<Int>()
            var expectedTriangles = 0
            var totalConsists = 0
            for (k in pools.indices) {
                val spec = specs[k]
                for (c in pools[k]) {
                    totalConsists++
                    for (e in c.entities) {
                        assertTrue("entity $e shared across consists", expectedEntities.add(e))
                    }
                    val tris = spec.consistTriangles(c.entities.size)
                    assertEquals("consist triangles mismatch", tris, c.triangles)
                    expectedTriangles += tris
                }
            }
            assertEquals("live entity set mismatch", expectedEntities, liveEntities)
            assertEquals("trainTriangles drift", expectedTriangles, trainTriangles)
            assertTrue("total pooled consists $totalConsists > $MAX_POOLED_TRAIN_MODELS", totalConsists <= MAX_POOLED_TRAIN_MODELS)
        }
    }

    @Test
    fun mixedFleet_rendersExactOneThroughSixteenCarsWithNoFourCarTruncation() {
        val harness = FakePoolHarness(
            listOf(
                KindSpec(cabTris = 1200, midTris = 900), // EXPRESS
                KindSpec(cabTris = 1000, midTris = 800), // COMMUTER
                KindSpec(cabTris = 1500, midTris = 1100), // INTERCITY
                KindSpec(hasMiddle = false, hasTail = true, cabTris = 1300, tailTris = 950), // Worn 2-car set
            ),
        )
        val demands = listOf(
            FakePoolHarness.TrainDemand(kind = 2, trainId = 700L, cars = 12), // THSR 700T 12-car
            FakePoolHarness.TrainDemand(kind = 2, trainId = 701L, cars = 16), // Shinkansen 16-car
            FakePoolHarness.TrainDemand(kind = 1, trainId = 100L, cars = 6),  // MRT 6-car
            FakePoolHarness.TrainDemand(kind = 1, trainId = 101L, cars = 8),  // MTR/Kansai 8-car
            FakePoolHarness.TrainDemand(kind = 0, trainId = 200L, cars = 4),  // Express 4-car
            FakePoolHarness.TrainDemand(kind = 3, trainId = 300L, cars = 1),  // Single railcar
            FakePoolHarness.TrainDemand(kind = 3, trainId = 301L, cars = 2),  // 2-car coupled
            FakePoolHarness.TrainDemand(kind = 3, trainId = 302L, cars = 3),  // 3-car local
        )
        // Total active cars = 12 + 16 + 6 + 8 + 4 + 1 + 2 + 3 = 52 <= 64: all built in frame 1!
        val first = harness.step(demands)
        assertTrue(first.createdCarEntities in 52..MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME)

        assertEquals(listOf(12, 16), harness.pools[2].take(2).map { it.entities.size })
        assertEquals(listOf(6, 8), harness.pools[1].take(2).map { it.entities.size })
        assertEquals(listOf(4), harness.pools[0].take(1).map { it.entities.size })
        assertEquals(listOf(1, 2, 3), harness.pools[3].take(3).map { it.entities.size })

        // Steady next frame is a complete NO_OP with zero entity churn.
        assertEquals(PoolReconcileStats.NO_OP, harness.step(demands))
        harness.dropAll()
    }

    @Test
    fun singleCarKind_preWarmsOneCarSparesInsteadOfFourCarSpares() {
        val harness = FakePoolHarness(listOf(KindSpec(hasMiddle = false, hasTail = false, cabTris = 800)))
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 1L, cars = 1)))
        assertEquals(TRAIN_MODEL_POOL_STEP, harness.pools[0].size)
        assertTrue("all spares for a 1-car kind should be 1 car", harness.pools[0].all { it.entities.size == 1 })
        assertEquals(TRAIN_MODEL_POOL_STEP, harness.liveEntities.size)
        harness.dropAll()
    }

    @Test
    fun trainChangingLengthMidRun_resizesInPlaceAndPreservesExactTriangles() {
        val harness = FakePoolHarness(listOf(KindSpec(cabTris = 1500, midTris = 1100)))
        // Frame 1: no carPoses yet, fallback 4 cars
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 4)))
        assertEquals(4, harness.pools[0][0].entities.size)
        val frontCabEntity = harness.pools[0][0].entities.first()
        val rearCabEntity = harness.pools[0][0].entities.last()

        // Frame 2: carPoses arrives with 12 cars -> grows in-place reusing cabs & middles, 0 boards unmounted!
        val unmountsBefore = harness.boardUnmountCount
        val growStats = harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 12)))
        assertEquals(12, harness.pools[0][0].entities.size)
        assertEquals(8, growStats.createdCarEntities)
        assertEquals(frontCabEntity, harness.pools[0][0].entities.first())
        assertEquals(rearCabEntity, harness.pools[0][0].entities.last())
        assertEquals("growing should not destroy any entity or unmount boards", unmountsBefore, harness.boardUnmountCount)

        // Frame 3: shrinks to 6 cars (0 new entities, destroys 6 middles)
        val shrinkStats = harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 6)))
        assertEquals(6, harness.pools[0][0].entities.size)
        assertEquals(0, shrinkStats.createdCarEntities)
        assertEquals(frontCabEntity, harness.pools[0][0].entities.first())
        assertEquals(rearCabEntity, harness.pools[0][0].entities.last())

        // Frame 4: shrinks to 1 car -> grows to 16 cars -> shrinks to 2 cars
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 1)))
        assertEquals(1, harness.pools[0][0].entities.size)
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 16)))
        assertEquals(16, harness.pools[0][0].entities.size)
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 42L, cars = 2)))
        assertEquals(2, harness.pools[0][0].entities.size)
        harness.dropAll()
    }

    @Test
    fun sixteenTwelveCarTrainsOnColdStart_stayWithinPerFrameCarBudgetAndPrioritizeFollowedTrain() {
        val harness = FakePoolHarness(
            listOf(
                KindSpec(cabTris = 1000, midTris = 800), // Kind 0: distant commuters
                KindSpec(cabTris = 1500, midTris = 1100), // Kind 1: THSR 12-car
            ),
        )
        // Followed train (place 0) is Kind 1 (12 cars), followed by 15 more 12-car THSR trains.
        val demands = List(16) { idx ->
            FakePoolHarness.TrainDemand(kind = 1, trainId = 700L + idx, cars = 12)
        }
        var frames = 0
        while (harness.pools[1].size < 16 || harness.pools[1].take(16).any { it.entities.size != 12 }) {
            val stats = harness.step(demands)
            assertTrue("frame $frames exceeded 64-car cap: ${stats.createdCarEntities}", stats.createdCarEntities <= MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME)
            if (frames == 0) {
                // Followed train (slot 0) gets its full 12-car consist on frame 1; 5 × 12 = 60 cars <= 64.
                assertEquals(5, harness.pools[1].size)
                assertEquals(12, harness.pools[1][0].entities.size)
                assertEquals(700L, harness.pools[1][0].trainId)
                assertEquals(60, stats.createdCarEntities)
            }
            frames++
            assertTrue("did not converge within 10 frames", frames <= 10)
        }
        assertEquals(4, frames)
        assertEquals(List(16) { 12 }, harness.pools[1].take(16).map { it.entities.size })
        harness.dropAll()
    }

    @Test
    fun tinyCustomCarBudget_convergesWithoutExceedingCapOrStarving() {
        for (budget in listOf(1, 4)) {
            val harness = FakePoolHarness(listOf(KindSpec()))
            val demand = listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 99L, cars = 12))
            var frames = 0
            while (harness.pools[0].isEmpty() || harness.pools[0][0].entities.size < 12) {
                val stats = harness.step(demand, maxNewCarEntities = budget)
                assertTrue("budget=$budget created=${stats.createdCarEntities}", stats.createdCarEntities in 1..budget)
                frames++
                assertTrue(frames <= 20)
            }
            assertEquals(12, harness.pools[0][0].entities.size)
            harness.dropAll()
        }
    }

    @Test
    fun reorderingAndEnteringLeavingMixedLengthTrains_causesZeroEntityThrashing() {
        val harness = FakePoolHarness(listOf(KindSpec()))
        val a = FakePoolHarness.TrainDemand(kind = 0, trainId = 10L, cars = 12)
        val b = FakePoolHarness.TrainDemand(kind = 0, trainId = 20L, cars = 6)
        val c = FakePoolHarness.TrainDemand(kind = 0, trainId = 30L, cars = 1)
        harness.step(listOf(a, b, c))
        val idA = harness.pools[0][0].entities.copyOf()
        val idB = harness.pools[0][1].entities.copyOf()
        val idC = harness.pools[0][2].entities.copyOf()
        val createsAfterInit = harness.totalEntityCreates
        val destroysAfterInit = harness.totalEntityDestroys

        // Swap order repeatedly and drop/re-add trains: zero entity creations or destructions!
        harness.step(listOf(c, b, a))
        assertArrayEquals(idC, harness.pools[0][0].entities)
        assertArrayEquals(idB, harness.pools[0][1].entities)
        assertArrayEquals(idA, harness.pools[0][2].entities)

        harness.step(listOf(b))
        assertArrayEquals(idB, harness.pools[0][0].entities)

        harness.step(listOf(a, c))
        assertArrayEquals(idA, harness.pools[0][0].entities)
        assertArrayEquals(idC, harness.pools[0][1].entities)

        assertEquals("no entities should be created on reorder/re-entry", createsAfterInit, harness.totalEntityCreates)
        assertEquals("no entities should be destroyed on reorder/re-entry", destroysAfterInit, harness.totalEntityDestroys)
        harness.dropAll()
    }

    @Test
    fun zeroBudgetStealsLowerPriorityMatchedConsistForFollowedTrain() {
        val harness = FakePoolHarness(listOf(KindSpec()))
        // Pre-populate 1 consist of 6 cars owned by train 20
        harness.step(listOf(FakePoolHarness.TrainDemand(kind = 0, trainId = 20L, cars = 6)), maxNewConsists = 1)
        assertEquals(1, harness.pools[0].size)
        assertEquals(20L, harness.pools[0][0].trainId)

        // Now followed train 10 (12 cars) arrives ahead of train 20 with 0 creation budget.
        val stats = harness.step(
            listOf(
                FakePoolHarness.TrainDemand(kind = 0, trainId = 10L, cars = 12),
                FakePoolHarness.TrainDemand(kind = 0, trainId = 20L, cars = 6),
            ),
            maxNewCarEntities = 0,
        )
        assertEquals(0, stats.createdCarEntities)
        assertEquals(1, harness.pools[0].size)
        assertEquals("higher-priority followed train steals existing consist", 10L, harness.pools[0][0].trainId)
        harness.dropAll()
    }

    @Test
    fun randomizedMultiKindStress_neverLeaksEntitiesOrDriftsTrianglesOrExceedsCaps() {
        val specs = listOf(
            KindSpec(available = true, hasMiddle = true, hasTail = false, cabTris = 1200, midTris = 900),
            KindSpec(available = true, hasMiddle = true, hasTail = false, cabTris = 1000, midTris = 800),
            KindSpec(available = true, hasMiddle = true, hasTail = false, cabTris = 1500, midTris = 1100),
            KindSpec(available = true, hasMiddle = true, hasTail = true, cabTris = 1400, midTris = 950, tailTris = 1300),
            KindSpec(available = true, hasMiddle = false, hasTail = true, cabTris = 1100, tailTris = 1050),
            KindSpec(available = false), // Unavailable worn set must never allocate
        )
        val harness = FakePoolHarness(specs)
        val rng = Random(2474L)
        val carChoices = intArrayOf(1, 2, 3, 4, 6, 8, 12, 16)

        repeat(500) { frame ->
            if (frame % 97 == 50) {
                harness.dropPool(rng.nextInt(specs.size))
            }
            val count = rng.nextInt(MAX_DRAWN_TRAINS + 1)
            val usedIds = HashSet<Long>(count)
            val demands = ArrayList<FakePoolHarness.TrainDemand>(count)
            for (i in 0 until count) {
                var id = 1L + rng.nextInt(140)
                while (!usedIds.add(id)) id++
                val kind = rng.nextInt(specs.size)
                val cars = carChoices[rng.nextInt(carChoices.size)]
                demands.add(FakePoolHarness.TrainDemand(kind, id, cars))
            }
            harness.step(demands)
            assertEquals("unavailable kind must stay empty", 0, harness.pools[5].size)
        }
        harness.dropAll()
    }

    // --- 6. TrainBoardLayer !! removal safety & FilamentMap3D wiring ---

    @Test
    fun trainBoardLayer_handlesOverflowOffersSafelyWithoutBangBang() {
        val layerSrc = StringsAndWiringTestSources.source("TrainBoardLayer.kt")
        assertFalse("TrainBoardLayer must not use !!", layerSrc.contains("!!"))
        val glyphs = TrainBoardGlyphFileTest.glyphs
        val mounted = HashMap<Int, Int>()
        val hand = object : TrainBoardLayer.Hand<String> {
            override fun upload(mesh: PackedMesh3D) = "m"
            override fun drop(mesh: String) = Unit
            override fun mount(slot: Int, car: Int, sign: TrainBoardSign) { mounted[slot] = car }
            override fun letters(slot: Int, sign: TrainBoardSign, mesh: String?, columns: Int) = Unit
            override fun light(slot: Int, letters: Float, face: Float) = Unit
            override fun clear(slot: Int) { mounted.remove(slot) }
        }
        val layer = TrainBoardLayer(hand) { it.run() }.also { it.glyphs = glyphs }
        val sign = TrainBoardSign(
            TrainBoardSign.Place.FRONT,
            Map3DTrainBoardLOD.Point(0f, 3f, 0f),
            Map3DTrainBoardLOD.Point(0f, 0f, -1f),
            Map3DTrainBoardLOD.Point(0f, 1f, 0f),
            Map3DTrainBoardLOD.Point(1f, 0f, 0f),
            1.4f, 0.22f, 0.006f,
        )
        val says = TrainBoardSays(null, Map3DTrainDestination.Names("台北"), null)
        // Offer 16-car consist signs twice on same cars + many trains -> never throws, stays <= MOST.
        for (car in 1..40) {
            val mat = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, -car.toFloat(), 0f, 0f, 1f)
            layer.offer(car, mat, sign, says, isOwnEnd = false)
            layer.offer(car, mat, sign, says, isOwnEnd = false)
        }
        layer.step(Map3DTrainBoardLOD.Point(0f, 3f, 0f), hidesOwnEnds = false, seconds = 0.0, reduceMotion = false, lights = 1f)
        assertTrue(layer.shown in 1..Map3DTrainBoardLOD.MOST)
    }

    @Test
    fun dynamicConsistSizing_isPureKotlinAndWiredIntoFilamentMap3D() {
        val sizing = StringsAndWiringTestSources.source("DynamicConsistSizing.kt")
        assertFalse("must be pure Kotlin without android.* imports", sizing.contains("import android."))
        assertFalse("must be pure Kotlin without androidx.* imports", sizing.contains("import androidx."))
        assertFalse("no !! in DynamicConsistSizing", sizing.contains("!!"))
        assertFalse("no .single() in DynamicConsistSizing", sizing.contains(".single("))

        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertFalse("no !! in FilamentMap3D", map.contains("!!"))
        assertTrue(map.contains("DynamicConsistSizing.desiredCars("))
        assertTrue(map.contains("DynamicConsistSizing.straightCarFlipped("))
        assertTrue(map.contains("DynamicConsistSizing.poseCarFlipped("))
        assertTrue(map.contains("DynamicConsistSizing.consistReachLengthMetres("))
        assertTrue(map.contains("DynamicConsistSizing.safeStraightCarPitch("))
        assertTrue(map.contains("DynamicConsistPoolCoordinator(WornTrainModels.KINDS)"))
        assertTrue(map.contains("private fun resizeConsist("))

        val resizeFn = map.substring(map.indexOf("private fun resizeLivePools("), map.indexOf("private fun measureSigns("))
        assertFalse("resizeLivePools must no longer hardcode cars = 4", resizeFn.contains("cars = 4"))
        assertTrue(resizeFn.contains("maxNewCarEntities = MAX_TRAIN_CAR_ENTITIES_MADE_PER_FRAME"))
    }

    private fun carPose(carIndex: Int, role: CarRole, flipped: Boolean): CarPose3DV1 = CarPose3DV1(
        trainId = 1,
        carIndex = carIndex,
        carRoleRaw = role.rawValue,
        tunnelVisibilityRaw = TunnelVisibility.VISIBLE.rawValue,
        modelClass = 1,
        flags = if (flipped) CarPose3DV1.FLAG_MODEL_FLIPPED else 0,
        frontX = 10f,
        frontY = 0f,
        frontZ = 0f,
        backX = -10f,
        backY = 0f,
        backZ = 0f,
    )
}
