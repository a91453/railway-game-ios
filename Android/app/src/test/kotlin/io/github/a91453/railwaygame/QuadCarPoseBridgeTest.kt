package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.atan

/**
 * Decision 1378 + Decision 1670: tests for the `rg_world_car_poses_3d_v1` C/JNI/Kotlin
 * binary bridge: little-endian decoding of 48B headers and 36B per-car poses, truncation
 * and validation guards, stale-sequence retries, zero-car fast path, and ABI wiring.
 */
class QuadCarPoseBridgeTest {
    private fun writeHeader(
        buffer: ByteBuffer,
        offset: Int = 0,
        order: ByteOrder = ByteOrder.LITTLE_ENDIAN,
        version: Int = CarPoseHeaderV1.VERSION,
        carCount: Int,
        snapshotSeq: Long,
        originX: Double = 6400.0,
        originY: Double = 12800.0,
        worldSeconds: Long = 60_000L,
        flags: Int = CarPoseHeaderV1.FLAG_QUAD_ACTIVE or (Scene3DRegion.KANSAI_QUAD.rawValue shl CarPoseHeaderV1.REGION_SHIFT),
        reserved: Int = 0,
    ) {
        val view = buffer.duplicate().order(order)
        view.putInt(offset + 0, version)
        view.putInt(offset + 4, carCount)
        view.putLong(offset + 8, snapshotSeq)
        view.putDouble(offset + 16, originX)
        view.putDouble(offset + 24, originY)
        view.putLong(offset + 32, worldSeconds)
        view.putInt(offset + 40, flags)
        view.putInt(offset + 44, reserved)
    }

    private fun writePose(
        buffer: ByteBuffer,
        offset: Int = 0,
        order: ByteOrder = ByteOrder.LITTLE_ENDIAN,
        trainId: Int,
        carIndex: Int,
        carRole: Int,
        tunnelVisibility: Int,
        modelClass: Int,
        flags: Int,
        frontX: Float,
        frontY: Float,
        frontZ: Float,
        backX: Float,
        backY: Float,
        backZ: Float,
    ) {
        val view = buffer.duplicate().order(order)
        view.putInt(offset + 0, trainId)
        view.putShort(offset + 4, carIndex.toShort())
        view.put(offset + 6, carRole.toByte())
        view.put(offset + 7, tunnelVisibility.toByte())
        view.putShort(offset + 8, modelClass.toShort())
        view.putShort(offset + 10, flags.toShort())
        view.putFloat(offset + 12, frontX)
        view.putFloat(offset + 16, frontY)
        view.putFloat(offset + 20, frontZ)
        view.putFloat(offset + 24, backX)
        view.putFloat(offset + 28, backY)
        view.putFloat(offset + 32, backZ)
    }

    @Test
    fun headerDecode_readsExactLittleEndian48ByteLayoutAndUnsignedSnapshotSeq() {
        // High-bit 64-bit FNV-1a offset basis (negative when viewed as signed JVM Long).
        val highBitSeq = 0xCBF29CE484222325uL.toLong()
        assertTrue(highBitSeq < 0L)

        val buf = ByteBuffer.allocate(64).order(ByteOrder.BIG_ENDIAN)
        buf.position(5)
        val flags = CarPoseHeaderV1.FLAG_QUAD_ACTIVE or
            CarPoseHeaderV1.FLAG_CONTAINS_PROXY_MODELS or
            (Scene3DRegion.KANSAI_QUAD.rawValue shl CarPoseHeaderV1.REGION_SHIFT)
        writeHeader(
            buffer = buf,
            offset = 8,
            order = ByteOrder.LITTLE_ENDIAN,
            carCount = 12,
            snapshotSeq = highBitSeq,
            originX = 123_456.25,
            originY = -78_901.5,
            worldSeconds = 86_400L * 3 + 27_000L,
            flags = flags,
            reserved = 0,
        )

        val decoded = CarPoseHeaderV1.decode(buf, byteOffset = 8, byteOrder = ByteOrder.LITTLE_ENDIAN)
        assertNotNull(decoded)
        decoded!!
        // Caller buffer position and order must stay untouched.
        assertEquals(5, buf.position())
        assertEquals(ByteOrder.BIG_ENDIAN, buf.order())

        assertEquals(1, decoded.version)
        assertEquals(12, decoded.carCount)
        assertEquals(highBitSeq, decoded.snapshotSeq)
        assertEquals(123_456.25, decoded.originX, 0.0)
        assertEquals(-78_901.5, decoded.originY, 0.0)
        assertEquals(86_400L * 3 + 27_000L, decoded.worldSeconds)
        assertTrue(decoded.isQuadActive)
        assertTrue(decoded.containsProxyModels)
        assertEquals(Scene3DRegion.KANSAI_QUAD, decoded.region)
        assertEquals(0, decoded.reserved)

        // Unknown region raw byte decodes region as null without failing the header.
        val unknownRegionFlags = 99 shl CarPoseHeaderV1.REGION_SHIFT
        writeHeader(buf, offset = 0, carCount = 0, snapshotSeq = 42L, flags = unknownRegionFlags)
        val unknownRegion = CarPoseHeaderV1.decode(buf, byteOffset = 0, byteOrder = ByteOrder.LITTLE_ENDIAN)!!
        assertEquals(99, unknownRegion.regionRaw)
        assertNull(unknownRegion.region)
        assertFalse(unknownRegion.isQuadActive)
        assertFalse(unknownRegion.containsProxyModels)
    }

    @Test
    fun headerDecode_rejectsTruncatedCorruptAndInvalidHeaders() {
        val shortBuf = ByteBuffer.allocate(CarPoseHeaderV1.BYTES - 1)
        assertNull(CarPoseHeaderV1.decode(shortBuf))

        val buf = ByteBuffer.allocate(CarPoseHeaderV1.BYTES)
        writeHeader(buf, carCount = 4, snapshotSeq = 100L)
        assertNotNull(CarPoseHeaderV1.decode(buf))
        assertNull(CarPoseHeaderV1.decode(buf, byteOffset = -1))
        assertNull(CarPoseHeaderV1.decode(buf, byteOffset = 1))
        assertNull(CarPoseHeaderV1.decode(buf, byteOffset = Int.MAX_VALUE))

        // Unsupported version.
        writeHeader(buf, version = 2, carCount = 4, snapshotSeq = 100L)
        assertNull(CarPoseHeaderV1.decode(buf))

        // Zero snapshot sequence (reserved for "none").
        writeHeader(buf, version = 1, carCount = 4, snapshotSeq = 0L)
        assertNull(CarPoseHeaderV1.decode(buf))

        // Negative signed carCount (high bit set in uint32).
        writeHeader(buf, version = 1, carCount = -1, snapshotSeq = 100L)
        assertNull(CarPoseHeaderV1.decode(buf))

        // Non-finite origin.
        writeHeader(buf, version = 1, carCount = 4, snapshotSeq = 100L, originX = Double.NaN)
        assertNull(CarPoseHeaderV1.decode(buf))
        writeHeader(buf, version = 1, carCount = 4, snapshotSeq = 100L, originY = Double.POSITIVE_INFINITY)
        assertNull(CarPoseHeaderV1.decode(buf))
    }

    @Test
    fun poseDecode_readsLittleEndian36ByteLayoutUnsignedFieldsAndGeometry() {
        val buf = ByteBuffer.allocate(CarPose3DV1.BYTES * 2).order(ByteOrder.LITTLE_ENDIAN)
        // Car 0: rear cab climbing +25‰ heading southeast (45 deg), model flipped + proxy.
        writePose(
            buffer = buf,
            offset = 0,
            trainId = 42,
            carIndex = 11,
            carRole = CarRole.CAB_REAR.rawValue,
            tunnelVisibility = TunnelVisibility.PARTIAL.rawValue,
            modelClass = CarPose3DV1.PROXY_MODEL_CLASS,
            flags = CarPose3DV1.FLAG_MODEL_FLIPPED or CarPose3DV1.FLAG_PROXY_MODEL,
            frontX = 110.0f,
            frontY = 10.5f,
            frontZ = 210.0f,
            backX = 100.0f,
            backY = 10.0f,
            backZ = 200.0f,
        )
        // Car 1: high-bit unsigned uint16/uint8 values must decode without sign extension.
        writePose(
            buffer = buf,
            offset = CarPose3DV1.BYTES,
            trainId = 7,
            carIndex = 0x8001,
            carRole = 0xFE,
            tunnelVisibility = 0xFF,
            modelClass = 0x9002,
            flags = 0x8002, // high bit + FLAG_REVERSED_TRAVEL
            frontX = 20.0f,
            frontY = 2.0f,
            frontZ = 0.0f,
            backX = 0.0f,
            backY = 2.0f,
            backZ = 0.0f,
        )

        val poses = CarPose3DV1.decodeAll(buf, count = 2, byteOrder = ByteOrder.LITTLE_ENDIAN)
        assertNotNull(poses)
        assertEquals(2, poses!!.size)

        val rearCab = poses[0]
        assertEquals(42, rearCab.trainId)
        assertEquals(11, rearCab.carIndex)
        assertEquals(CarRole.CAB_REAR, rearCab.role)
        assertEquals(TunnelVisibility.PARTIAL, rearCab.visibility)
        assertEquals(0, rearCab.modelClass)
        assertTrue(rearCab.isModelFlipped)
        assertFalse(rearCab.isReversedTravel)
        assertTrue(rearCab.isProxyModel)
        assertEquals(105.0f, rearCab.centerX, 1e-5f)
        assertEquals(10.25f, rearCab.centerY, 1e-5f)
        assertEquals(205.0f, rearCab.centerZ, 1e-5f)
        // Yaw stays along car's own ends (45 deg = pi/4), never flipped by FLAG_MODEL_FLIPPED.
        assertEquals(PI / 4.0, rearCab.yawRadians, 1e-6)
        assertEquals(atan(0.5 / kotlin.math.sqrt(200.0)), rearCab.pitchRadians, 1e-6)

        val unsignedCar = poses[1]
        assertEquals(7, unsignedCar.trainId)
        assertEquals(0x8001, unsignedCar.carIndex)
        assertEquals(0xFE, unsignedCar.carRoleRaw)
        assertNull(unsignedCar.role)
        assertEquals(0xFF, unsignedCar.tunnelVisibilityRaw)
        assertNull(unsignedCar.visibility)
        assertEquals(0x9002, unsignedCar.modelClass)
        assertEquals(0x8002, unsignedCar.flags)
        assertTrue(unsignedCar.isReversedTravel)
        assertFalse(unsignedCar.isModelFlipped)
        assertEquals(0.0, unsignedCar.yawRadians, 1e-6)
        assertEquals(0.0, unsignedCar.pitchRadians, 1e-6)
    }

    @Test
    fun poseDecodeAll_guardsTruncationOverflowAndNonFiniteCoordinates() {
        val buf = ByteBuffer.allocate(CarPose3DV1.BYTES * 2).order(ByteOrder.LITTLE_ENDIAN)
        writePose(buf, 0, trainId = 1, carIndex = 0, carRole = 1, tunnelVisibility = 2, modelClass = 0, flags = 0,
            frontX = 20f, frontY = 1f, frontZ = 0f, backX = 0f, backY = 1f, backZ = 0f)
        writePose(buf, CarPose3DV1.BYTES, trainId = 1, carIndex = 1, carRole = 2, tunnelVisibility = 2, modelClass = 0, flags = 1,
            frontX = 0f, frontY = 1f, frontZ = 0f, backX = -20f, backY = 1f, backZ = 0f)

        assertEquals(emptyList<CarPose3DV1>(), CarPose3DV1.decodeAll(buf, count = 0))
        assertNull(CarPose3DV1.decodeAll(buf, count = -1))
        assertNull(CarPose3DV1.decodeAll(buf, count = 3)) // truncated by 36 bytes
        assertNull(CarPose3DV1.decodeAll(buf, count = Int.MAX_VALUE)) // integer overflow guard
        assertNull(CarPose3DV1.decodeAll(buf, count = 2, byteOffset = 1)) // truncated by 1 byte
        assertNull(CarPose3DV1.decodeAll(buf, count = 1, byteOffset = -4))

        // Truncated via smaller limit().
        val limited = buf.duplicate()
        limited.limit(CarPose3DV1.BYTES * 2 - 1)
        assertNull(CarPose3DV1.decodeAll(limited, count = 2))
        assertEquals(1, CarPose3DV1.decodeAll(limited, count = 1)?.size)

        // NaN coordinate in second car fails the whole batch.
        writePose(buf, CarPose3DV1.BYTES, trainId = 1, carIndex = 1, carRole = 2, tunnelVisibility = 2, modelClass = 0, flags = 1,
            frontX = Float.NaN, frontY = 1f, frontZ = 0f, backX = -20f, backY = 1f, backZ = 0f)
        assertNull(CarPose3DV1.decodeAll(buf, count = 2))
    }

    @Test
    fun bridge_zeroCarBoundaryReturnsEmptyWithoutAllocatingPosesBuffer() {
        var calls = 0
        val seq = 0x1122334455667788L
        val bridge = QuadCarPoseBridge(
            nativeApi = { world, quadIds, region, expectedSeq, headerBuf, posesBuf, outMeta ->
                calls++
                assertEquals(99L, world)
                assertEquals(GameCoreNative.SCENE3D_REGION_KANSAI_QUAD, region)
                assertEquals(0L, expectedSeq)
                assertNull("copy phase must not run for 0 cars", posesBuf)
                assertTrue(quadIds == null || quadIds.isEmpty())
                val flags = Scene3DRegion.KANSAI_QUAD.rawValue shl CarPoseHeaderV1.REGION_SHIFT
                writeHeader(headerBuf!!, carCount = 0, snapshotSeq = seq, flags = flags)
                outMeta!![0] = 0L
                outMeta[1] = seq
                GameCoreNative.CAR_POSES_STATUS_OK
            },
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )

        val resultNull = bridge.query(world = 99L, quadTrainIds = null, region = Scene3DRegion.KANSAI_QUAD)
        val successNull = resultNull as QuadCarPoseResult.Success
        assertEquals(0, successNull.snapshot.header.carCount)
        assertFalse(successNull.snapshot.header.isQuadActive)
        assertEquals(Scene3DRegion.KANSAI_QUAD, successNull.snapshot.header.region)
        assertTrue(successNull.snapshot.poses.isEmpty())
        assertEquals(1, calls)
        assertEquals(0, bridge.allocatedPoseCapacityCars)

        val resultEmpty = bridge.query(world = 99L, quadTrainIds = IntArray(0), region = Scene3DRegion.KANSAI_QUAD)
        assertTrue(resultEmpty is QuadCarPoseResult.Success)
        assertEquals(2, calls)
        assertEquals(0, bridge.allocatedPoseCapacityCars)
    }

    @Test
    fun bridge_retriesOnStaleSnapshotSeqAndGrowsBufferWhenCarCountChanges() {
        val seq1 = 0xABCD000000000001uL.toLong()
        val seq2 = 0xABCD000000000002uL.toLong()
        var phaseStep = 0
        val observedSeqs = mutableListOf<Long>()

        val bridge = QuadCarPoseBridge(
            nativeApi = { _, _, _, expectedSeq, headerBuf, posesBuf, outMeta ->
                phaseStep++
                observedSeqs.add(expectedSeq)
                when (phaseStep) {
                    // Attempt 1 count: 2 cars at seq1.
                    1 -> {
                        assertNull(posesBuf)
                        assertEquals(0L, expectedSeq)
                        writeHeader(headerBuf!!, carCount = 2, snapshotSeq = seq1)
                        outMeta!![0] = 2L
                        outMeta[1] = seq1
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    // Attempt 1 copy: world advanced to seq2 -> STALE, leaves header untouched.
                    2 -> {
                        assertNotNull(posesBuf)
                        assertEquals(seq1, expectedSeq)
                        outMeta!![0] = -1L
                        outMeta[1] = seq2
                        GameCoreNative.CAR_POSES_STATUS_STALE
                    }
                    // Attempt 2 count: now 3 cars at seq2.
                    3 -> {
                        assertNull(posesBuf)
                        assertEquals(0L, expectedSeq)
                        writeHeader(headerBuf!!, carCount = 3, snapshotSeq = seq2)
                        outMeta!![0] = 3L
                        outMeta[1] = seq2
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    // Attempt 2 copy: succeeds with 3 cars.
                    4 -> {
                        assertNotNull(posesBuf)
                        assertEquals(seq2, expectedSeq)
                        assertTrue(posesBuf!!.capacity() >= 3 * CarPose3DV1.BYTES)
                        writeHeader(headerBuf!!, carCount = 3, snapshotSeq = seq2)
                        for (i in 0 until 3) {
                            val role = when (i) {
                                0 -> CarRole.CAB_FRONT.rawValue
                                2 -> CarRole.CAB_REAR.rawValue
                                else -> CarRole.MIDDLE.rawValue
                            }
                            val flags = (if (i == 2) CarPose3DV1.FLAG_MODEL_FLIPPED else 0) or CarPose3DV1.FLAG_PROXY_MODEL
                            writePose(
                                buffer = posesBuf,
                                offset = i * CarPose3DV1.BYTES,
                                trainId = 10,
                                carIndex = i,
                                carRole = role,
                                tunnelVisibility = TunnelVisibility.VISIBLE.rawValue,
                                modelClass = 0,
                                flags = flags,
                                frontX = (60 - i * 20).toFloat(),
                                frontY = 5.0f,
                                frontZ = 0.0f,
                                backX = (40 - i * 20).toFloat(),
                                backY = 5.0f,
                                backZ = 0.0f,
                            )
                        }
                        outMeta!![0] = 3L
                        outMeta[1] = seq2
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    else -> error("unexpected call #$phaseStep")
                }
            },
            maxRetries = 3,
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )

        val result = bridge.query(world = 1L, quadTrainIds = intArrayOf(10), region = Scene3DRegion.KANSAI_QUAD)
        val success = result as QuadCarPoseResult.Success
        assertEquals(listOf(0L, seq1, 0L, seq2), observedSeqs)
        assertEquals(seq2, success.snapshot.header.snapshotSeq)
        assertEquals(3, success.snapshot.poses.size)
        assertEquals(listOf(CarRole.CAB_FRONT, CarRole.MIDDLE, CarRole.CAB_REAR), success.snapshot.poses.map { it.role })
        assertEquals(listOf(false, false, true), success.snapshot.poses.map { it.isModelFlipped })
        assertEquals(3, bridge.allocatedPoseCapacityCars)
    }

    @Test
    fun bridge_stopsAfterMaxRetriesOnContinuousStaleSnapshots() {
        var seqCounter = 100L
        var attempts = 0
        val bridge = QuadCarPoseBridge(
            nativeApi = { _, _, _, expectedSeq, headerBuf, posesBuf, outMeta ->
                if (posesBuf == null) {
                    attempts++
                    val seq = seqCounter++
                    writeHeader(headerBuf!!, carCount = 1, snapshotSeq = seq)
                    outMeta!![0] = 1L
                    outMeta[1] = seq
                    GameCoreNative.CAR_POSES_STATUS_OK
                } else {
                    val newer = seqCounter++
                    assertTrue(expectedSeq != newer)
                    outMeta!![0] = -1L
                    outMeta[1] = newer
                    GameCoreNative.CAR_POSES_STATUS_STALE
                }
            },
            maxRetries = 2,
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )

        val result = bridge.query(world = 1L, quadTrainIds = intArrayOf(5), region = Scene3DRegion.KANSAI_QUAD)
        val exhausted = result as QuadCarPoseResult.StaleExhausted
        assertEquals(2, exhausted.attempts)
        assertEquals(2, attempts)
        assertTrue(exhausted.lastSnapshotSeq >= 103L)
    }

    @Test
    fun bridge_retriesOnInsufficientCapacityAndReusesAllocatedBuffer() {
        var step = 0
        val seq = 777L
        val bridge = QuadCarPoseBridge(
            nativeApi = { _, _, _, expectedSeq, headerBuf, posesBuf, outMeta ->
                step++
                when (step) {
                    1 -> {
                        writeHeader(headerBuf!!, carCount = 2, snapshotSeq = seq)
                        outMeta!![0] = 2L
                        outMeta[1] = seq
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    2 -> {
                        assertEquals(seq, expectedSeq)
                        writeHeader(headerBuf!!, carCount = 4, snapshotSeq = seq + 1)
                        outMeta!![0] = 4L
                        outMeta[1] = seq + 1
                        GameCoreNative.CAR_POSES_STATUS_INSUFFICIENT_CAPACITY
                    }
                    3 -> {
                        writeHeader(headerBuf!!, carCount = 4, snapshotSeq = seq + 1)
                        outMeta!![0] = 4L
                        outMeta[1] = seq + 1
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    4 -> {
                        assertEquals(seq + 1, expectedSeq)
                        assertTrue(posesBuf!!.capacity() >= 4 * CarPose3DV1.BYTES)
                        writeHeader(headerBuf!!, carCount = 4, snapshotSeq = seq + 1)
                        for (i in 0 until 4) {
                            writePose(
                                posesBuf, i * CarPose3DV1.BYTES,
                                trainId = 3, carIndex = i, carRole = CarRole.MIDDLE.rawValue,
                                tunnelVisibility = TunnelVisibility.VISIBLE.rawValue, modelClass = 1, flags = 0,
                                frontX = 10f, frontY = 0f, frontZ = 0f, backX = 0f, backY = 0f, backZ = 0f,
                            )
                        }
                        outMeta!![0] = 4L
                        outMeta[1] = seq + 1
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    // Second query with only 1 car reuses the 4-car direct buffer without shrinking.
                    5 -> {
                        writeHeader(headerBuf!!, carCount = 1, snapshotSeq = seq + 2)
                        outMeta!![0] = 1L
                        outMeta[1] = seq + 2
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    6 -> {
                        assertEquals(4 * CarPose3DV1.BYTES, posesBuf!!.capacity())
                        writeHeader(headerBuf!!, carCount = 1, snapshotSeq = seq + 2)
                        writePose(
                            posesBuf, 0,
                            trainId = 3, carIndex = 0, carRole = CarRole.SINGLE.rawValue,
                            tunnelVisibility = TunnelVisibility.HIDDEN.rawValue, modelClass = 1, flags = 0,
                            frontX = 10f, frontY = 0f, frontZ = 0f, backX = 0f, backY = 0f, backZ = 0f,
                        )
                        outMeta!![0] = 1L
                        outMeta[1] = seq + 2
                        GameCoreNative.CAR_POSES_STATUS_OK
                    }
                    else -> error("unexpected call #$step")
                }
            },
            maxRetries = 3,
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )

        val first = bridge.query(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO) as QuadCarPoseResult.Success
        assertEquals(4, first.snapshot.poses.size)
        assertEquals(4, bridge.allocatedPoseCapacityCars)

        val second = bridge.query(1L, intArrayOf(3), Scene3DRegion.TAIPEI_DEMO) as QuadCarPoseResult.Success
        assertEquals(1, second.snapshot.poses.size)
        assertEquals(CarRole.SINGLE, second.snapshot.poses[0].role)
        assertEquals(TunnelVisibility.HIDDEN, second.snapshot.poses[0].visibility)
        assertEquals(4, bridge.allocatedPoseCapacityCars)
    }

    @Test
    fun bridge_rejectsNullWorldInvalidStatusAndMetadataMismatch() {
        val bridge = QuadCarPoseBridge(
            nativeApi = { _, _, _, _, _, _, _ -> GameCoreNative.CAR_POSES_STATUS_INVALID },
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )
        assertTrue(bridge.query(0L, null, Scene3DRegion.KANSAI_QUAD) is QuadCarPoseResult.Invalid)
        assertTrue(bridge.query(1L, null, Scene3DRegion.KANSAI_QUAD) is QuadCarPoseResult.Invalid)

        val mismatchBridge = QuadCarPoseBridge(
            nativeApi = { _, _, _, _, headerBuf, _, outMeta ->
                writeHeader(headerBuf!!, carCount = 2, snapshotSeq = 55L)
                outMeta!![0] = 3L // disagrees with header.carCount == 2
                outMeta[1] = 55L
                GameCoreNative.CAR_POSES_STATUS_OK
            },
            byteOrder = ByteOrder.LITTLE_ENDIAN,
        )
        assertTrue(mismatchBridge.query(1L, intArrayOf(1), Scene3DRegion.KANSAI_QUAD) is QuadCarPoseResult.Invalid)
    }

    @Test
    fun cHeaderJniAndKotlinDeclarations_stayAlignedForCarPoses3DV1() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        assertTrue(header.contains("#define RG_CAR_POSE_HEADER_V1_BYTES 48"))
        assertTrue(header.contains("#define RG_CAR_POSE_3D_V1_BYTES 36"))
        assertTrue(header.contains("int32_t rg_world_car_poses_3d_v1("))

        val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
        assertTrue(
            jni.contains(
                """{"carPoses3DV1", "(J[IIJLjava/nio/ByteBuffer;Ljava/nio/ByteBuffer;[J)I", (void *)car_poses_3d_v1}""",
            ),
        )
        assertTrue(jni.contains("rg_world_car_poses_3d_v1("))

        val nativeKt = StringsAndWiringTestSources.source("GameCoreNative.kt")
        assertTrue(nativeKt.contains("const val CAR_POSE_HEADER_V1_BYTES = 48"))
        assertTrue(nativeKt.contains("const val CAR_POSE_3D_V1_BYTES = 36"))
        assertTrue(nativeKt.contains("@JvmStatic external fun carPoses3DV1("))
    }
}
