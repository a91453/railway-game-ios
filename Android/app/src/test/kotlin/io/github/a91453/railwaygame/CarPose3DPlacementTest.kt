package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Decision 1712: the 3D map's per-car placement from GameCore's car poses:
 * the car matrix on curves and grades, which model draws which car, tunnel
 * hiding, the fetch with its stale re-fetch and its fallbacks, and the drawn
 * trains' request. No device, no native library.
 */
class CarPose3DPlacementTest {
    private val eps = 1e-4f

    private fun pose(
        trainId: Int = 7,
        carIndex: Int = 0,
        role: CarRole = CarRole.MIDDLE,
        visibility: TunnelVisibility = TunnelVisibility.VISIBLE,
        flags: Int = 0,
        front: Triple<Float, Float, Float>,
        back: Triple<Float, Float, Float>,
    ) = CarPose3DV1(
        trainId = trainId,
        carIndex = carIndex,
        carRoleRaw = role.rawValue,
        tunnelVisibilityRaw = visibility.rawValue,
        modelClass = 1,
        flags = flags,
        frontX = front.first, frontY = front.second, frontZ = front.third,
        backX = back.first, backY = back.second, backZ = back.third,
    )

    private fun header(cars: Int, seq: Long = 0x51L) = CarPoseHeaderV1(
        version = CarPoseHeaderV1.VERSION, carCount = cars, snapshotSeq = seq,
        originX = 0.0, originY = 0.0, worldSeconds = 0L,
        flags = CarPoseHeaderV1.FLAG_QUAD_ACTIVE, reserved = 0,
    )

    private fun matrixOf(p: CarPose3DV1, flipped: Boolean = false) =
        FloatArray(16).also { writeCarPoseTransform(p, flipped, it) }

    private fun column(m: FloatArray, c: Int) = floatArrayOf(m[c * 4], m[c * 4 + 1], m[c * 4 + 2])

    private fun dot(a: FloatArray, b: FloatArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

    private fun cross(a: FloatArray, b: FloatArray) = floatArrayOf(
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )

    private fun assertRigid(m: FloatArray) {
        val x = column(m, 0)
        val y = column(m, 1)
        val z = column(m, 2)
        assertEquals(1f, dot(x, x), eps)
        assertEquals(1f, dot(y, y), eps)
        assertEquals(1f, dot(z, z), eps)
        assertEquals(0f, dot(x, y), eps)
        assertEquals(0f, dot(y, z), eps)
        assertEquals(0f, dot(x, z), eps)
        // Right-handed: X × Y = Z, so a model is never mirrored.
        assertArrayEquals(z, cross(x, y), eps)
        assertEquals(1f, m[15], 0f)
    }

    /** `placeConsist`'s matrix for one car at ([x], [y], [z]) facing [yaw]. */
    private fun straightMatrix(x: Float, y: Float, z: Float, yaw: Float): FloatArray {
        val cy = cos(yaw)
        val sy = sin(yaw)
        return floatArrayOf(cy, 0f, sy, 0f, 0f, 1f, 0f, 0f, -sy, 0f, cy, 0f, x, y, z, 1f)
    }

    // --- The car matrix ---

    @Test
    fun levelCar_givesTheStraightPlacementsMatrix() {
        val yaw = 0.6f
        val p = pose(
            front = Triple(100f + 10f * cos(yaw), 12f, 50f + 10f * sin(yaw)),
            back = Triple(100f - 10f * cos(yaw), 12f, 50f - 10f * sin(yaw)),
        )
        assertArrayEquals(straightMatrix(100f, 12f, 50f, yaw), matrixOf(p), eps)
        // Turned round, as `placeConsist` turns its rear cab by half a turn.
        assertArrayEquals(straightMatrix(100f, 12f, 50f, yaw + PI.toFloat()), matrixOf(p, flipped = true), eps)
    }

    @Test
    fun curve_eachCarFollowsItsOwnChord_notTheHeadsHeading() {
        // Three 20 m cars on a 150 m radius curve turning from +X towards +Z.
        val radius = 150.0
        val carLength = 20.0
        val step = carLength / radius
        val poses = (0 until 3).map { i ->
            val a0 = -i * step // front angle (car 0 leads)
            val a1 = a0 - step * 0.95
            fun at(a: Double) = Triple((radius * sin(a)).toFloat(), 8f, (radius - radius * cos(a)).toFloat())
            pose(carIndex = i, front = at(a0), back = at(a1))
        }
        val head = matrixOf(poses[0])
        val headYaw = poses[0].yawRadians.toFloat()
        for ((i, p) in poses.withIndex()) {
            val m = matrixOf(p)
            assertRigid(m)
            assertEquals(p.centerX, m[12], eps)
            assertEquals(p.centerY, m[13], eps)
            assertEquals(p.centerZ, m[14], eps)
            // Its forward axis is its own back→front chord.
            val dx = p.frontX - p.backX
            val dz = p.frontZ - p.backZ
            val len = hypot(dx, dz)
            assertEquals(dx / len, m[0], eps)
            assertEquals(dz / len, m[2], eps)
            if (i > 0) {
                // The rigid placement would put this car on the head's straight line.
                val rigidX = head[12] - cos(headYaw) * carLength.toFloat() * i
                val rigidZ = head[14] - sin(headYaw) * carLength.toFloat() * i
                assertTrue("car $i bends off the head's line", hypot(m[12] - rigidX, m[14] - rigidZ) > 0.5f)
                assertTrue("car $i turns with the curve", abs(p.yawRadians.toFloat() - headYaw) > 0.05f)
            }
        }
    }

    @Test
    fun grade_tiltsTheCarUphill_andKeepsTheFrameRigid() {
        // 20 m car climbing 1 m: a 5 % grade towards its front.
        val p = pose(front = Triple(10f, 21f, 0f), back = Triple(-10f, 20f, 0f))
        val m = matrixOf(p)
        assertRigid(m)
        val pitch = kotlin.math.atan2(1.0, 20.0).toFloat()
        assertEquals(cos(pitch), m[0], eps)
        assertEquals(sin(pitch), m[1], eps)
        assertEquals(0f, m[2], eps)
        assertTrue("its up axis leans back on a climb", m[4] < 0f)
        assertEquals(20.5f, m[13], eps)

        // Turned round on the same grade: it faces downhill, its up axis stays up.
        val flipped = matrixOf(p, flipped = true)
        assertRigid(flipped)
        assertEquals(-sin(pitch), flipped[1], eps)
        assertEquals(m[5], flipped[5], eps)
        assertArrayEquals(column(m, 1), column(flipped, 1), eps)
    }

    @Test
    fun descentAndDiagonalHeading_stayRigid() {
        val p = pose(front = Triple(-3f, 4f, -9f), back = Triple(11f, 6.5f, 5f))
        val m = matrixOf(p)
        assertRigid(m)
        assertTrue("descending to the front", m[1] < 0f)
        assertRigid(matrixOf(p, flipped = true))
    }

    @Test
    fun zeroLengthCar_givesAFiniteMatrix() {
        val p = pose(front = Triple(3f, 4f, 5f), back = Triple(3f, 4f, 5f))
        val m = matrixOf(p)
        assertTrue(m.all { it.isFinite() })
        assertRigid(m)
    }

    @Test
    fun transformWritesAtAnOffset_andRefusesTooShortArrays() {
        val p = pose(front = Triple(1f, 0f, 0f), back = Triple(-1f, 0f, 0f))
        val out = FloatArray(20) { -9f }
        writeCarPoseTransform(p, false, out, offset = 4)
        assertEquals(-9f, out[3], 0f)
        assertEquals(1f, out[4], eps)
        assertEquals(1f, out[19], 0f)
        val refused = runCatching { writeCarPoseTransform(p, false, FloatArray(15)) }
        assertTrue(refused.exceptionOrNull() is IllegalArgumentException)
    }

    // --- Tunnels ---

    @Test
    fun hiddenCarsAreNotDrawn_partialAndVisibleAre() {
        val ends = Triple(1f, 0f, 0f) to Triple(-1f, 0f, 0f)
        assertFalse(isCarPoseDrawn(pose(visibility = TunnelVisibility.HIDDEN, front = ends.first, back = ends.second)))
        assertTrue(isCarPoseDrawn(pose(visibility = TunnelVisibility.PARTIAL, front = ends.first, back = ends.second)))
        assertTrue(isCarPoseDrawn(pose(visibility = TunnelVisibility.VISIBLE, front = ends.first, back = ends.second)))
    }

    // --- Which model draws which car ---

    private fun slots(models: Int, cars: Int) = IntArray(models) { carPoseSlotFor(it, models, cars) }

    @Test
    fun asManyCarsAsModels_eachDrawsItsOwn() {
        assertArrayEquals(intArrayOf(0, 1, 2, 3), slots(4, 4))
    }

    @Test
    fun longerTrain_drawsItsFirstCars() {
        assertArrayEquals(intArrayOf(0, 1, 2, 3), slots(4, 10))
    }

    @Test
    fun shorterTrain_keepsItsRearCabOnTheLastModel() {
        assertArrayEquals(intArrayOf(0, -1, -1, 1), slots(4, 2))
        assertArrayEquals(intArrayOf(0, 1, -1, 2), slots(4, 3))
        assertArrayEquals(intArrayOf(0, -1, -1, -1), slots(4, 1))
    }

    @Test
    fun noCarsOrNoModels_drawNothing_andOutOfRangeModelsAreRefused() {
        assertArrayEquals(intArrayOf(-1, -1, -1, -1), slots(4, 0))
        assertEquals(-1, carPoseSlotFor(0, 0, 4))
        assertEquals(-1, carPoseSlotFor(-1, 4, 4))
        assertEquals(-1, carPoseSlotFor(4, 4, 4))
        assertArrayEquals(intArrayOf(0), slots(1, 6))
    }

    @Test
    fun noModelCount_andNoCarCount_everReachesOutsideTheLists() {
        for (models in 0..8) {
            for (cars in 0..16) {
                val used = HashSet<Int>()
                for (entity in 0 until models) {
                    val slot = carPoseSlotFor(entity, models, cars)
                    if (slot < 0) continue
                    assertTrue("models $models cars $cars entity $entity slot $slot", slot in 0 until cars)
                    assertTrue("models $models cars $cars: car $slot drawn twice", used.add(slot))
                }
                if (models > 0 && cars > 0) {
                    assertEquals("the leading car is always drawn", 0, carPoseSlotFor(0, models, cars))
                    assertEquals(minOf(models, cars), used.size)
                }
            }
        }
    }

    @Test
    fun rearCabTurnsRound_asDoesTheLastModelStandingForAMiddleCar() {
        val ends = Triple(1f, 0f, 0f) to Triple(-1f, 0f, 0f)
        val rear = pose(role = CarRole.CAB_REAR, flags = CarPose3DV1.FLAG_MODEL_FLIPPED, front = ends.first, back = ends.second)
        val middle = pose(role = CarRole.MIDDLE, front = ends.first, back = ends.second)
        val front = pose(role = CarRole.CAB_FRONT, front = ends.first, back = ends.second)
        assertTrue(carPoseFlippedFor(3, 4, 4, rear))
        assertTrue(carPoseFlippedFor(3, 4, 2, rear))
        assertTrue("a ten-car train's fourth car on the rear cab model", carPoseFlippedFor(3, 4, 10, middle))
        assertFalse(carPoseFlippedFor(1, 4, 10, middle))
        assertFalse(carPoseFlippedFor(0, 4, 4, front))
        assertFalse("a single model never turns for length", carPoseFlippedFor(0, 1, 6, front))
    }

    // --- One tick's poses ---

    @Test
    fun frameGroupsByTrain_ordersByCar_andKeepsTheFirstOfATwiceGivenCar() {
        val ends = Triple(1f, 0f, 0f) to Triple(-1f, 0f, 0f)
        val poses = listOf(
            pose(trainId = 9, carIndex = 1, front = ends.first, back = ends.second),
            pose(trainId = 4, carIndex = 0, front = ends.first, back = ends.second),
            pose(trainId = 9, carIndex = 0, front = Triple(5f, 0f, 0f), back = ends.second),
            pose(trainId = 9, carIndex = 0, front = Triple(6f, 0f, 0f), back = ends.second),
            pose(trainId = 9, carIndex = 2, front = ends.first, back = ends.second),
        )
        val frame = CarPoseFrame.from(QuadCarPoseSnapshot(header(poses.size, seq = 77L), poses))
        assertEquals(77L, frame.snapshotSeq)
        assertEquals(2, frame.trainCount)
        val nine = frame.posesFor(9L)!!
        assertEquals(listOf(0, 1, 2), nine.map { it.carIndex })
        assertEquals(5f, nine[0].frontX, 0f)
        assertEquals(1, frame.posesFor(4L)!!.size)
        assertNull("a train the request did not name falls back", frame.posesFor(5L))
        assertEquals(0, CarPoseFrame.EMPTY.trainCount)
    }

    @Test
    fun onlyASuccessWithCarsGivesAFrame() {
        val ends = Triple(1f, 0f, 0f) to Triple(-1f, 0f, 0f)
        val one = listOf(pose(front = ends.first, back = ends.second))
        assertNotNull(CarPoseFrame.fromResult(QuadCarPoseResult.Success(QuadCarPoseSnapshot(header(1), one))))
        assertNull(CarPoseFrame.fromResult(QuadCarPoseResult.Success(QuadCarPoseSnapshot(header(0), emptyList()))))
        assertNull(CarPoseFrame.fromResult(QuadCarPoseResult.StaleExhausted(attempts = 2, lastSnapshotSeq = 3L)))
        assertNull(CarPoseFrame.fromResult(QuadCarPoseResult.Invalid("refused")))
    }

    // --- The fetch: stale re-fetch and fallbacks ---

    /** A GameCore stand-in following the count + copy protocol over [poses], with the snapshot moving as [seqs] say. */
    private class FakeGameCore(
        private val poses: List<CarPose3DV1>,
        private val seqs: MutableList<Long>,
    ) : QuadCarPoseNativeApi {
        var calls = 0
        var copies = 0
        var lastIds: IntArray? = null
        private val order = ByteOrder.nativeOrder()

        private fun currentSeq(): Long = if (seqs.size > 1) seqs.removeAt(0) else seqs[0]

        override fun carPoses3DV1(
            world: Long, quadTrainIds: IntArray?, region: Int, expectedSnapshotSeq: Long,
            headerBuffer: ByteBuffer?, posesBuffer: ByteBuffer?, outMeta: LongArray?,
        ): Int {
            calls += 1
            lastIds = quadTrainIds?.copyOf()
            val seq = currentSeq()
            fun writeHeader() {
                val h = headerBuffer!!.duplicate().order(order)
                h.putInt(0, CarPoseHeaderV1.VERSION)
                h.putInt(4, poses.size)
                h.putLong(8, seq)
                h.putDouble(16, 0.0)
                h.putDouble(24, 0.0)
                h.putLong(32, 0L)
                h.putInt(40, CarPoseHeaderV1.FLAG_QUAD_ACTIVE)
                h.putInt(44, 0)
            }
            if (posesBuffer == null) {
                writeHeader()
                outMeta!![0] = poses.size.toLong()
                outMeta[1] = seq
                return GameCoreNative.CAR_POSES_STATUS_OK
            }
            if (expectedSnapshotSeq != seq) {
                outMeta!![1] = seq
                return GameCoreNative.CAR_POSES_STATUS_STALE
            }
            copies += 1
            writeHeader()
            val b = posesBuffer.duplicate().order(order)
            for ((i, p) in poses.withIndex()) {
                val o = i * CarPose3DV1.BYTES
                b.putInt(o, p.trainId)
                b.putShort(o + 4, p.carIndex.toShort())
                b.put(o + 6, p.carRoleRaw.toByte())
                b.put(o + 7, p.tunnelVisibilityRaw.toByte())
                b.putShort(o + 8, p.modelClass.toShort())
                b.putShort(o + 10, p.flags.toShort())
                b.putFloat(o + 12, p.frontX)
                b.putFloat(o + 16, p.frontY)
                b.putFloat(o + 20, p.frontZ)
                b.putFloat(o + 24, p.backX)
                b.putFloat(o + 28, p.backY)
                b.putFloat(o + 32, p.backZ)
            }
            outMeta!![0] = poses.size.toLong()
            outMeta[1] = seq
            return GameCoreNative.CAR_POSES_STATUS_OK
        }
    }

    private val twoCars = listOf(
        pose(trainId = 3, carIndex = 1, visibility = TunnelVisibility.HIDDEN, front = Triple(0f, 0f, 0f), back = Triple(-20f, 0f, 0f)),
        pose(trainId = 3, carIndex = 0, front = Triple(20.5f, 0f, 0f), back = Triple(0.5f, 0f, 0f)),
    )

    @Test
    fun fetch_givesTheTrainsCarsInOrder_withTheirTunnelState() {
        val core = FakeGameCore(twoCars, mutableListOf(11L))
        val frame = CarPoseSource(core).fetch(world = 1L, trainIds = intArrayOf(3), region = Scene3DRegion.TAIPEI_DEMO)!!
        assertArrayEquals(intArrayOf(3), core.lastIds)
        assertEquals(11L, frame.snapshotSeq)
        val cars = frame.posesFor(3L)!!
        assertEquals(listOf(0, 1), cars.map { it.carIndex })
        assertTrue(isCarPoseDrawn(cars[0]))
        assertFalse(isCarPoseDrawn(cars[1]))
    }

    @Test
    fun fetch_reFetchesOnceAfterAStaleSnapshot() {
        // Count sees 11, the copy sees 12 (stale); the second count and copy see 12.
        val core = FakeGameCore(twoCars, mutableListOf(11L, 12L, 12L))
        val frame = CarPoseSource(core).fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO)
        assertNotNull(frame)
        assertEquals(12L, frame!!.snapshotSeq)
        assertEquals(4, core.calls)
        assertEquals(1, core.copies)
    }

    @Test
    fun fetch_givesUpAfterTheReFetch_soTheTrainsFallBack() {
        // Every copy finds the snapshot moved on.
        val core = FakeGameCore(twoCars, mutableListOf(1L, 2L, 3L, 4L, 5L, 6L, 7L))
        val source = CarPoseSource(core)
        assertNull(source.fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertEquals(2 * CarPoseSource.MAX_ATTEMPTS, core.calls)
        assertEquals(0, core.copies)
        assertTrue("a stale world is no reason to stop asking", source.supported)
    }

    @Test
    fun fetch_aRefusalOrNoCars_fallsBack() {
        val refused = CarPoseSource { _, _, _, _, _, _, _ -> GameCoreNative.CAR_POSES_STATUS_INVALID }
        assertNull(refused.fetch(1L, intArrayOf(3), Scene3DRegion.KANSAI_QUAD))
        assertTrue(refused.supported)
        val empty = FakeGameCore(emptyList(), mutableListOf(9L))
        assertNull(CarPoseSource(empty).fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertEquals("no cars: no copy phase", 1, empty.calls)
    }

    @Test
    fun fetch_aMissingNativeCall_turnsTheSourceOff_withoutThrowing() {
        var calls = 0
        val source = CarPoseSource { _, _, _, _, _, _, _ ->
            calls += 1
            throw UnsatisfiedLinkError("no carPoses3DV1")
        }
        assertNull(source.fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertFalse(source.supported)
        assertNull(source.fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertEquals("not asked again", 1, calls)
    }

    @Test
    fun fetch_aRuntimeFailure_fallsBackForThisTickOnly() {
        var calls = 0
        val source = CarPoseSource { _, _, _, _, _, _, _ ->
            calls += 1
            throw IllegalStateException("fake")
        }
        assertNull(source.fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertTrue(source.supported)
        assertNull(source.fetch(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertEquals(2, calls)
    }

    @Test
    fun fetch_noTrainsOrNoWorld_asksNothing() {
        var calls = 0
        val source = CarPoseSource { _, _, _, _, _, _, _ ->
            calls += 1
            GameCoreNative.CAR_POSES_STATUS_OK
        }
        assertNull(source.fetch(1L, IntArray(0), Scene3DRegion.TAIPEI_DEMO))
        assertNull(source.fetch(0L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO))
        assertEquals(0, calls)
    }

    @Test
    fun theSceneIsKansaiInJapan_elseTaipei() {
        fun region(japan: Boolean) = WorldRegionInfo(
            regionId = if (japan) "kansai" else "taiwan",
            isJapan = japan, isOpenForGameplay = true,
            boundsWidth = 1L, boundsHeight = 1L,
            anchorLatitudeE7 = 0L, anchorLongitudeE7 = 0L,
            portalCount = 0, neighbourCount = 0,
        )
        assertEquals(Scene3DRegion.KANSAI_QUAD, scene3DRegionFor(region(true)))
        assertEquals(Scene3DRegion.TAIPEI_DEMO, scene3DRegionFor(region(false)))
        assertEquals(Scene3DRegion.TAIPEI_DEMO, scene3DRegionFor(null))
    }

    // --- The drawn trains' request ---

    @Test
    fun request_isToldOnlyWhenTheSetChanges_inAnyOrder() {
        val request = CarPoseTrainRequest()
        val scratch = IntArray(8)
        fun send(vararg ids: Int): IntArray? {
            ids.copyInto(scratch)
            return request.update(scratch, ids.size)
        }
        assertNull("nothing drawn, nothing new", send())
        assertArrayEquals(intArrayOf(2, 5, 9), send(9, 2, 5))
        assertNull(send(5, 9, 2))
        assertArrayEquals(intArrayOf(2, 9), send(9, 2))
        assertArrayEquals(intArrayOf(), send())
        assertArrayEquals(intArrayOf(4), send(4))
        assertArrayEquals(intArrayOf(), request.clear())
        assertArrayEquals(intArrayOf(4), send(4))
        // A count past the scratch array is cut to it.
        assertNotNull(request.update(IntArray(3) { it }, 99))
        assertEquals(3, request.current.size)
    }

    @Test
    fun theRendererAndTheSession_areWiredToThePoses() {
        val main = listOf(File("src/main"), File("app/src/main"), File("Android/app/src/main"))
            .first { File(it, "AndroidManifest.xml").isFile }
        fun source(name: String) = File(main, "kotlin/io/github/a91453/railwaygame/$name").readText()
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("frame.carPoses?.posesFor(trainIdAt(frame.trains3d, row))"))
        assertTrue(map.contains("placeConsistFromPoses(tm, consist, poses)"))
        assertTrue("the straight placement stays the fallback", map.contains("placeConsist(tm, consist, tx, ty, tz, yaw, pitch)"))
        assertTrue(map.contains("isCarPoseDrawn(pose)"))
        assertTrue(map.contains("latestOnCarPoseTrains?.invoke(IntArray(0))"))
        val session = source("GameSession.kt")
        assertTrue(session.contains("carPoseSource.fetch(ctx.world, carPoseTrainIds, scene3DRegionFor(_region.value))"))
        assertTrue(session.contains("carPoses = carPoses,"))
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("onCarPoseTrainsChange = { ids -> session.requestCarPoses(ids) },"))
    }
}
