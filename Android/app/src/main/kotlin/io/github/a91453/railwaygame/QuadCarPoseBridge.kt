package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.atan2
import kotlin.math.sqrt

/**
 * Decision 1378 + Decision 1670: scene 3D asset region recorded in
 * [CarPoseHeaderV1.flags] and passed to [GameCoreNative.carPoses3DV1].
 */
enum class Scene3DRegion(val rawValue: Int) {
    TAIPEI_DEMO(GameCoreNative.SCENE3D_REGION_TAIPEI_DEMO),
    KANSAI_QUAD(GameCoreNative.SCENE3D_REGION_KANSAI_QUAD),
    ;

    companion object {
        fun fromRaw(rawValue: Int): Scene3DRegion? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** What part of a formation a car occupies (`RGCarRole` in `QuadCarPoses.swift`). */
enum class CarRole(val rawValue: Int) {
    MIDDLE(0),
    CAB_FRONT(1),
    CAB_REAR(2),
    SINGLE(3),
    ;

    companion object {
        fun fromRaw(rawValue: Int): CarRole? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/** How much of a car a tunnel conceals (`RGTunnelVisibility` in `QuadCarPoses.swift`). */
enum class TunnelVisibility(val rawValue: Int) {
    HIDDEN(0),
    PARTIAL(1),
    VISIBLE(2),
    ;

    companion object {
        fun fromRaw(rawValue: Int): TunnelVisibility? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * Decoded 48-byte fixed-layout snapshot header matching Swift's `RGCarPoseHeaderV1`
 * and C's `rg_car_pose_header_v1_t`:
 * - offset  0: `version` (`uint32_t`, always 1)
 * - offset  4: `carCount` (`uint32_t`)
 * - offset  8: `snapshotSeq` (`uint64_t`, deterministic non-zero FNV-1a 64-bit bit pattern)
 * - offset 16: `originX` (`double`, world units)
 * - offset 24: `originY` (`double`, world units)
 * - offset 32: `worldSeconds` (`int64_t`)
 * - offset 40: `flags` (`uint32_t`)
 * - offset 44: `reserved` (`uint32_t`, 0)
 */
data class CarPoseHeaderV1(
    val version: Int,
    val carCount: Int,
    val snapshotSeq: Long,
    val originX: Double,
    val originY: Double,
    val worldSeconds: Long,
    val flags: Int,
    val reserved: Int,
) {
    /** At least one four-track train was requested. */
    val isQuadActive: Boolean
        get() = (flags and FLAG_QUAD_ACTIVE) != 0

    /** At least one car has no regional model and is drawn as a sized proxy. */
    val containsProxyModels: Boolean
        get() = (flags and FLAG_CONTAINS_PROXY_MODELS) != 0

    /** Raw region byte encoded in bits 8–15 of [flags]. */
    val regionRaw: Int
        get() = (flags ushr REGION_SHIFT) and 0xFF

    /** Decoded [Scene3DRegion], or `null` for an unknown region code. */
    val region: Scene3DRegion?
        get() = Scene3DRegion.fromRaw(regionRaw)

    companion object {
        const val VERSION = GameCoreNative.CAR_POSE_3D_V1_VERSION
        const val BYTES = GameCoreNative.CAR_POSE_HEADER_V1_BYTES

        const val FLAG_QUAD_ACTIVE = 1 shl 0
        const val FLAG_CONTAINS_PROXY_MODELS = 1 shl 1
        const val REGION_SHIFT = 8

        /**
         * Decodes a 48-byte header from [buffer] starting at [byteOffset] without
         * mutating [buffer]'s position, limit, or byte order. Returns `null` when
         * the buffer is truncated, the format version is unsupported, `snapshotSeq`
         * is zero, `carCount` overflows signed 32-bit range, or origin coordinates
         * are non-finite.
         */
        fun decode(
            buffer: ByteBuffer,
            byteOffset: Int = 0,
            byteOrder: ByteOrder = ByteOrder.LITTLE_ENDIAN,
        ): CarPoseHeaderV1? {
            if (byteOffset < 0 || byteOffset > buffer.limit()) return null
            if (buffer.limit() - byteOffset < BYTES) return null

            val view = buffer.duplicate().order(byteOrder)
            val version = view.getInt(byteOffset + 0)
            val carCount = view.getInt(byteOffset + 4)
            val snapshotSeq = view.getLong(byteOffset + 8)
            val originX = view.getDouble(byteOffset + 16)
            val originY = view.getDouble(byteOffset + 24)
            val worldSeconds = view.getLong(byteOffset + 32)
            val flags = view.getInt(byteOffset + 40)
            val reserved = view.getInt(byteOffset + 44)

            if (version != VERSION) return null
            if (carCount < 0) return null
            if (snapshotSeq == 0L) return null
            if (!originX.isFinite() || !originY.isFinite()) return null

            return CarPoseHeaderV1(
                version = version,
                carCount = carCount,
                snapshotSeq = snapshotSeq,
                originX = originX,
                originY = originY,
                worldSeconds = worldSeconds,
                flags = flags,
                reserved = reserved,
            )
        }
    }
}

/**
 * Decoded 36-byte fixed-layout per-car 3D pose matching Swift's `RGCarPose3DV1`
 * and C's `rg_car_pose_3d_v1_t`:
 * - offset  0: `trainId` (`int32_t`)
 * - offset  4: `carIndex` (`uint16_t`, 0 = leading car)
 * - offset  6: `carRoleRaw` (`uint8_t`, [CarRole])
 * - offset  7: `tunnelVisibilityRaw` (`uint8_t`, [TunnelVisibility])
 * - offset  8: `modelClass` (`uint16_t`, 0 = proxy)
 * - offset 10: `flags` (`uint16_t`)
 * - offset 12: `frontX, frontY, frontZ` (`float`, scene metres)
 * - offset 24: `backX, backY, backZ` (`float`, scene metres)
 *
 * Scene metres match `rg_world_trains_3d`: x east, y up (rail top with one rail
 * lift), z south, relative to the header's origin.
 */
data class CarPose3DV1(
    val trainId: Int,
    val carIndex: Int,
    val carRoleRaw: Int,
    val tunnelVisibilityRaw: Int,
    val modelClass: Int,
    val flags: Int,
    val frontX: Float,
    val frontY: Float,
    val frontZ: Float,
    val backX: Float,
    val backY: Float,
    val backZ: Float,
) {
    val role: CarRole?
        get() = CarRole.fromRaw(carRoleRaw)

    val visibility: TunnelVisibility?
        get() = TunnelVisibility.fromRaw(tunnelVisibilityRaw)

    /** Draw this car's model turned round (rear cab of a multi-car formation). */
    val isModelFlipped: Boolean
        get() = (flags and FLAG_MODEL_FLIPPED) != 0

    /** Train runs against its edge's canonical direction (metadata only). */
    val isReversedTravel: Boolean
        get() = (flags and FLAG_REVERSED_TRAVEL) != 0

    /** No reviewed model for this region: draw a correctly sized proxy. */
    val isProxyModel: Boolean
        get() = (flags and FLAG_PROXY_MODEL) != 0

    /**
     * Decision 2349: the cant of the track under the car, mm, positive leaning left along
     * it: what `Map3DTrackCantField` laid its rails with (`RGCarPose3DV1.signedCantMm`).
     */
    val signedCantMm: Double
        get() = (flags.toShort().toInt() shr CANT_SHIFT) / 4.0

    /** Decision 2349: how the car stands on that track, looking to its front; `null` on level track. */
    internal val lean: Map3DTrackCantEngine.Pose? =
        CANT_SYSTEMS[(flags ushr CANT_SPAN_SHIFT) and 3]?.let { Map3DTrackCantEngine.pose(signedCantMm, it) }

    /** Midpoint of front and back ends, in scene metres. */
    val centerX: Float get() = (frontX + backX) * 0.5f
    val centerY: Float get() = (frontY + backY) * 0.5f
    val centerZ: Float get() = (frontZ + backZ) * 0.5f

    /**
     * Yaw from this car's own two ends, in radians, +X east toward +Z south
     * (matches `RGCarPose3DV1.yawRadians` in `QuadCarPoses.swift`).
     */
    val yawRadians: Double
        get() = atan2(frontZ.toDouble() - backZ.toDouble(), frontX.toDouble() - backX.toDouble())

    /**
     * Pitch from this car's own two ends, in radians, positive when climbing
     * toward the front (matches `RGCarPose3DV1.pitchRadians` in `QuadCarPoses.swift`).
     */
    val pitchRadians: Double
        get() {
            val dx = frontX.toDouble() - backX.toDouble()
            val dz = frontZ.toDouble() - backZ.toDouble()
            return atan2(frontY.toDouble() - backY.toDouble(), sqrt(dx * dx + dz * dz))
        }

    companion object {
        const val BYTES = GameCoreNative.CAR_POSE_3D_V1_BYTES

        const val PROXY_MODEL_CLASS = 0
        const val FLAG_MODEL_FLIPPED = 1 shl 0
        const val FLAG_REVERSED_TRAVEL = 1 shl 1
        const val FLAG_PROXY_MODEL = 1 shl 2
        const val CANT_SPAN_SHIFT = 3
        const val CANT_SHIFT = 5

        /** What the cant is measured over, by its number: 1,120, 1,500 and 1,600 mm; none on level track. */
        private val CANT_SYSTEMS = arrayOf(
            null,
            Map3DTrackCantEngine.CantProfile.tra,
            Map3DTrackCantEngine.CantProfile.metro,
            Map3DTrackCantEngine.CantProfile.finlandVR,
        )

        /**
         * Decodes one 36-byte pose record from [buffer] at [byteOffset] without
         * mutating [buffer]'s position, limit, or byte order. Returns `null` when
         * truncated or any scene coordinate is non-finite.
         */
        fun decode(
            buffer: ByteBuffer,
            byteOffset: Int = 0,
            byteOrder: ByteOrder = ByteOrder.LITTLE_ENDIAN,
        ): CarPose3DV1? {
            if (byteOffset < 0 || byteOffset > buffer.limit()) return null
            if (buffer.limit() - byteOffset < BYTES) return null

            val view = buffer.duplicate().order(byteOrder)
            val trainId = view.getInt(byteOffset + 0)
            val carIndex = view.getShort(byteOffset + 4).toInt() and 0xFFFF
            val carRoleRaw = view.get(byteOffset + 6).toInt() and 0xFF
            val tunnelVisibilityRaw = view.get(byteOffset + 7).toInt() and 0xFF
            val modelClass = view.getShort(byteOffset + 8).toInt() and 0xFFFF
            val flags = view.getShort(byteOffset + 10).toInt() and 0xFFFF
            val frontX = view.getFloat(byteOffset + 12)
            val frontY = view.getFloat(byteOffset + 16)
            val frontZ = view.getFloat(byteOffset + 20)
            val backX = view.getFloat(byteOffset + 24)
            val backY = view.getFloat(byteOffset + 28)
            val backZ = view.getFloat(byteOffset + 32)

            if (!frontX.isFinite() || !frontY.isFinite() || !frontZ.isFinite() ||
                !backX.isFinite() || !backY.isFinite() || !backZ.isFinite()
            ) {
                return null
            }

            return CarPose3DV1(
                trainId = trainId,
                carIndex = carIndex,
                carRoleRaw = carRoleRaw,
                tunnelVisibilityRaw = tunnelVisibilityRaw,
                modelClass = modelClass,
                flags = flags,
                frontX = frontX,
                frontY = frontY,
                frontZ = frontZ,
                backX = backX,
                backY = backY,
                backZ = backZ,
            )
        }

        /**
         * Decodes [count] contiguous 36-byte pose records from [buffer] starting at
         * [byteOffset]. Returns `null` if [count] or [byteOffset] is invalid, if the
         * buffer holds fewer than `count * 36` bytes, or if any record is invalid.
         */
        fun decodeAll(
            buffer: ByteBuffer,
            count: Int,
            byteOffset: Int = 0,
            byteOrder: ByteOrder = ByteOrder.LITTLE_ENDIAN,
        ): List<CarPose3DV1>? {
            if (count < 0 || byteOffset < 0 || byteOffset > buffer.limit()) return null
            val availableBytes = (buffer.limit() - byteOffset).toLong()
            val neededBytes = count.toLong() * BYTES.toLong()
            if (neededBytes > availableBytes) return null
            if (count == 0) return emptyList()

            val result = ArrayList<CarPose3DV1>(count)
            for (index in 0 until count) {
                val pose = decode(buffer, byteOffset + index * BYTES, byteOrder) ?: return null
                result.add(pose)
            }
            return result
        }
    }
}

/** One consistent per-car 3D pose snapshot: its 48-byte header and every decoded car. */
data class QuadCarPoseSnapshot(
    val header: CarPoseHeaderV1,
    val poses: List<CarPose3DV1>,
)

/** Injectable seam over [GameCoreNative.carPoses3DV1] so JVM unit tests load no `.so`. */
fun interface QuadCarPoseNativeApi {
    fun carPoses3DV1(
        world: Long,
        quadTrainIds: IntArray?,
        region: Int,
        expectedSnapshotSeq: Long,
        headerBuffer: ByteBuffer?,
        posesBuffer: ByteBuffer?,
        outMeta: LongArray?,
    ): Int

    companion object {
        val JNI = QuadCarPoseNativeApi { world, quadTrainIds, region, expectedSnapshotSeq, headerBuffer, posesBuffer, outMeta ->
            GameCoreNative.carPoses3DV1(
                world = world,
                quadTrainIds = quadTrainIds,
                region = region,
                expectedSnapshotSeq = expectedSnapshotSeq,
                headerBuffer = headerBuffer,
                posesBuffer = posesBuffer,
                outMeta = outMeta,
            )
        }
    }
}

/** Outcome of [QuadCarPoseBridge.query]. */
sealed class QuadCarPoseResult {
    data class Success(val snapshot: QuadCarPoseSnapshot) : QuadCarPoseResult()
    data class StaleExhausted(val attempts: Int, val lastSnapshotSeq: Long) : QuadCarPoseResult()
    data class Invalid(val reason: String) : QuadCarPoseResult()
}

/**
 * Decision 1378 + Decision 1670: stateful Kotlin client for `rg_world_car_poses_3d_v1`.
 *
 * Implements the two-phase count + copy protocol over reusable direct `ByteBuffer`s:
 * 1. Count phase (`posesBuffer == null`, `expectedSnapshotSeq == 0`) reads the 48-byte
 *    header and `[requiredCarCount, snapshotSeq]`. When `requiredCarCount == 0`, returns
 *    immediately without allocating any pose buffer.
 * 2. Copy phase supplies a reusable direct `ByteBuffer` sized for at least
 *    `requiredCarCount` cars and pins `expectedSnapshotSeq`.
 * 3. On `CAR_POSES_STATUS_STALE` or `CAR_POSES_STATUS_INSUFFICIENT_CAPACITY`, re-counts
 *    and retries up to [maxRetries] times.
 */
class QuadCarPoseBridge(
    private val nativeApi: QuadCarPoseNativeApi = QuadCarPoseNativeApi.JNI,
    private val maxRetries: Int = DEFAULT_MAX_RETRIES,
    private val byteOrder: ByteOrder = ByteOrder.nativeOrder(),
) {
    init {
        require(maxRetries >= 1) { "maxRetries must be >= 1 (got $maxRetries)" }
    }

    private val headerBuffer: ByteBuffer = ByteBuffer.allocateDirect(CarPoseHeaderV1.BYTES).order(byteOrder)
    private var posesBuffer: ByteBuffer? = null
    private val meta = LongArray(GameCoreNative.CAR_POSES_META_STRIDE)

    /** Number of 36-byte car slots currently allocated in the reusable direct poses buffer. */
    var allocatedPoseCapacityCars: Int = 0
        private set

    fun query(
        world: Long,
        quadTrainIds: IntArray?,
        region: Scene3DRegion,
    ): QuadCarPoseResult {
        if (world == 0L) return QuadCarPoseResult.Invalid("null world handle")

        var lastSnapshotSeq = 0L
        var minCapacityCars = 0

        for (attempt in 1..maxRetries) {
            meta[0] = -1L
            meta[1] = 0L
            val countStatus = nativeApi.carPoses3DV1(
                world = world,
                quadTrainIds = quadTrainIds,
                region = region.rawValue,
                expectedSnapshotSeq = 0L,
                headerBuffer = headerBuffer,
                posesBuffer = null,
                outMeta = meta,
            )
            if (countStatus != GameCoreNative.CAR_POSES_STATUS_OK) {
                return QuadCarPoseResult.Invalid("count phase failed with status $countStatus")
            }

            val countHeader = CarPoseHeaderV1.decode(headerBuffer, 0, byteOrder)
                ?: return QuadCarPoseResult.Invalid("corrupt or unsupported count header")
            val requiredLong = meta[0]
            val snapshotSeq = meta[1]
            if (requiredLong < 0L || requiredLong > MAX_CAR_COUNT.toLong()) {
                return QuadCarPoseResult.Invalid("invalid required car count $requiredLong")
            }
            val requiredCars = requiredLong.toInt()
            if (requiredCars != countHeader.carCount || snapshotSeq == 0L || snapshotSeq != countHeader.snapshotSeq) {
                return QuadCarPoseResult.Invalid("count header and metadata disagree")
            }
            lastSnapshotSeq = snapshotSeq

            if (requiredCars == 0) {
                return QuadCarPoseResult.Success(QuadCarPoseSnapshot(countHeader, emptyList()))
            }

            val targetCapacity = maxOf(requiredCars, minCapacityCars)
            val buffer = ensurePosesBuffer(targetCapacity)
                ?: return QuadCarPoseResult.Invalid("requested pose buffer exceeds maximum size")

            meta[0] = -1L
            meta[1] = 0L
            val copyStatus = nativeApi.carPoses3DV1(
                world = world,
                quadTrainIds = quadTrainIds,
                region = region.rawValue,
                expectedSnapshotSeq = snapshotSeq,
                headerBuffer = headerBuffer,
                posesBuffer = buffer,
                outMeta = meta,
            )

            when (copyStatus) {
                GameCoreNative.CAR_POSES_STATUS_OK -> {
                    val copyHeader = CarPoseHeaderV1.decode(headerBuffer, 0, byteOrder)
                        ?: return QuadCarPoseResult.Invalid("corrupt or unsupported copy header")
                    if (copyHeader.snapshotSeq != snapshotSeq ||
                        meta[1] != snapshotSeq ||
                        copyHeader.carCount != requiredCars ||
                        meta[0] != requiredCars.toLong()
                    ) {
                        return QuadCarPoseResult.Invalid("copy header and metadata disagree")
                    }
                    val poses = CarPose3DV1.decodeAll(buffer, copyHeader.carCount, 0, byteOrder)
                        ?: return QuadCarPoseResult.Invalid("truncated or invalid poses buffer")
                    return QuadCarPoseResult.Success(QuadCarPoseSnapshot(copyHeader, poses))
                }

                GameCoreNative.CAR_POSES_STATUS_STALE -> {
                    if (meta[1] != 0L) lastSnapshotSeq = meta[1]
                }

                GameCoreNative.CAR_POSES_STATUS_INSUFFICIENT_CAPACITY -> {
                    val hinted = meta[0]
                    if (hinted in 1L..MAX_CAR_COUNT.toLong()) {
                        minCapacityCars = maxOf(minCapacityCars, hinted.toInt())
                    }
                    if (meta[1] != 0L) lastSnapshotSeq = meta[1]
                }

                else -> return QuadCarPoseResult.Invalid("copy phase failed with status $copyStatus")
            }
        }

        return QuadCarPoseResult.StaleExhausted(attempts = maxRetries, lastSnapshotSeq = lastSnapshotSeq)
    }

    private fun ensurePosesBuffer(requiredCars: Int): ByteBuffer? {
        if (requiredCars <= 0 || requiredCars > MAX_CAR_COUNT) return null
        val existing = posesBuffer
        if (existing != null && allocatedPoseCapacityCars >= requiredCars) {
            return existing
        }
        val bytes = requiredCars.toLong() * CarPose3DV1.BYTES.toLong()
        if (bytes > Int.MAX_VALUE.toLong()) return null
        val allocated = ByteBuffer.allocateDirect(bytes.toInt()).order(byteOrder)
        posesBuffer = allocated
        allocatedPoseCapacityCars = requiredCars
        return allocated
    }

    companion object {
        const val DEFAULT_MAX_RETRIES = 3

        /** Maximum car count whose 36-byte pose buffer fits safely inside a JVM ByteBuffer. */
        const val MAX_CAR_COUNT = Int.MAX_VALUE / CarPose3DV1.BYTES
    }
}
