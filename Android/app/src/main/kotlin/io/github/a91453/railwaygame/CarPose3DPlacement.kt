package io.github.a91453.railwaygame

import kotlin.math.cos
import kotlin.math.sin

/*
 * Decision 1712: the 3D map draws each car of a train where GameCore says that
 * car stands ([QuadCarPoseBridge], `rg_world_car_poses_3d_v1`): its own centre,
 * heading and grade, so a train bends round a curve and tilts on a ramp car by
 * car instead of running out straight from the head as one rigid body. A car a
 * tunnel hides whole is not drawn. A train with no poses (no native library,
 * an older one, a refused or stale answer, a train the request did not name)
 * keeps the straight placement from its head (`placeConsist`).
 *
 * Everything here is plain Kotlin, so the JVM tests check it with no device.
 */

/** One tick's per-car poses, by train number, each train's cars in order from the leading car. */
class CarPoseFrame private constructor(
    /** The snapshot these poses came from (`snapshotSeq`); 0 for [EMPTY]. */
    val snapshotSeq: Long,
    private val byTrain: Map<Long, List<CarPose3DV1>>,
) {
    /** How many trains have poses. */
    val trainCount: Int get() = byTrain.size

    /** Train [trainId]'s cars from the leading one, or `null` when this frame has none of it. */
    fun posesFor(trainId: Long): List<CarPose3DV1>? = byTrain[trainId]

    /** Decision 2405: the same frame with train [trainId]'s cars standing as [cars]. */
    internal fun replacing(trainId: Long, cars: List<CarPose3DV1>): CarPoseFrame = CarPoseFrame(snapshotSeq, byTrain + (trainId to cars))

    companion object {
        val EMPTY = CarPoseFrame(0L, emptyMap())

        /**
         * Groups [snapshot]'s cars by train and orders each train's by car index;
         * a car index given twice keeps its first pose.
         */
        fun from(snapshot: QuadCarPoseSnapshot): CarPoseFrame {
            if (snapshot.poses.isEmpty()) return CarPoseFrame(snapshot.header.snapshotSeq, emptyMap())
            val grouped = LinkedHashMap<Long, MutableList<CarPose3DV1>>()
            for (pose in snapshot.poses) {
                grouped.getOrPut(pose.trainId.toLong()) { ArrayList() }.add(pose)
            }
            val ordered = LinkedHashMap<Long, List<CarPose3DV1>>(grouped.size)
            for ((id, cars) in grouped) {
                ordered[id] = cars.sortedBy { it.carIndex }.distinctBy { it.carIndex }
            }
            return CarPoseFrame(snapshot.header.snapshotSeq, ordered)
        }

        /** The poses of a [QuadCarPoseBridge.query] answer; `null` unless it succeeded with at least one car. */
        fun fromResult(result: QuadCarPoseResult): CarPoseFrame? {
            val snapshot = (result as? QuadCarPoseResult.Success)?.snapshot ?: return null
            if (snapshot.poses.isEmpty()) return null
            return from(snapshot)
        }
    }
}

/**
 * Decision 1712: asks GameCore for the poses of the trains the 3D map draws,
 * on the GameCore thread, and never throws. A stale snapshot is fetched once
 * more ([QuadCarPoseBridge]'s retry, [MAX_ATTEMPTS]); any answer but success
 * gives `null`, and a native library without the call turns the source off
 * for the rest of the session ([supported]), so every train keeps the
 * straight placement.
 */
class CarPoseSource(
    nativeApi: QuadCarPoseNativeApi = QuadCarPoseNativeApi.JNI,
) {
    private val bridge = QuadCarPoseBridge(nativeApi = nativeApi, maxRetries = MAX_ATTEMPTS)

    /** `false` once the native call was found missing; no call is made after that. */
    var supported: Boolean = true
        private set

    fun fetch(world: Long, trainIds: IntArray, region: Scene3DRegion): CarPoseFrame? {
        if (!supported || world == 0L || trainIds.isEmpty()) return null
        return try {
            CarPoseFrame.fromResult(bridge.query(world, trainIds, region))
        } catch (missing: LinkageError) {
            supported = false
            null
        } catch (failed: RuntimeException) {
            null
        }
    }

    companion object {
        /** The first fetch and one more after a stale snapshot. */
        const val MAX_ATTEMPTS = 2
    }
}

/** Decision 1712: the scene the poses are asked for: the four-track Kansai scene in Japan, else the Taipei one. */
fun scene3DRegionFor(region: WorldRegionInfo?): Scene3DRegion =
    if (region?.isJapan == true) Scene3DRegion.KANSAI_QUAD else Scene3DRegion.TAIPEI_DEMO

/**
 * Decision 1712: the trains the 3D map draws, told to [GameSession] only when
 * the set changes. [update] takes the frame's train numbers (any order) in
 * `ids[0 until count]`, sorts that part in place, and gives a new array when it
 * differs from the last one given, else `null`: no allocation on a steady frame.
 */
class CarPoseTrainRequest {
    var current: IntArray = IntArray(0)
        private set

    fun update(ids: IntArray, count: Int): IntArray? {
        val n = count.coerceIn(0, ids.size)
        ids.sort(0, n)
        if (n == current.size) {
            var same = true
            for (i in 0 until n) {
                if (ids[i] != current[i]) {
                    same = false
                    break
                }
            }
            if (same) return null
        }
        val next = ids.copyOf(n)
        current = next
        return next
    }

    /** Forgets the last set, so the next [update] is told even when equal; gives the empty set. */
    fun clear(): IntArray {
        current = IntArray(0)
        return current
    }
}

/**
 * Which of a train's [poseCount] cars model [entity] of a consist of
 * [entityCount] models draws, or -1 for none (the model is put away).
 *
 * The consist's first and last models are cabs. With as many cars as models
 * each draws its own car; a longer train draws its first [entityCount] cars
 * (as the straight placement draws a fixed number of cars); a shorter one
 * draws its cars on the first models and its last car on the last model, the
 * rear cab, and puts away the middle models it has no car for.
 */
fun carPoseSlotFor(entity: Int, entityCount: Int, poseCount: Int): Int {
    if (poseCount <= 0 || entityCount <= 0 || entity < 0 || entity >= entityCount) return -1
    if (entityCount == 1) return 0
    if (poseCount == 1) return if (entity == 0) 0 else -1
    if (entity == entityCount - 1) return minOf(poseCount, entityCount) - 1
    return if (entity < poseCount - 1) entity else -1
}

/**
 * Whether model [entity] is turned round: the rear cab GameCore marks, or the
 * consist's last model (a cab) standing for a middle car of a longer train,
 * so its tail lamps face backwards as the straight placement's do.
 */
fun carPoseFlippedFor(entity: Int, entityCount: Int, poseCount: Int, pose: CarPose3DV1): Boolean =
    pose.isModelFlipped || (entityCount > 1 && entity == entityCount - 1 && poseCount > entityCount)

/** Whether a car is drawn: all but those a tunnel hides whole (a partly hidden car is drawn). */
fun isCarPoseDrawn(pose: CarPose3DV1): Boolean =
    pose.tunnelVisibilityRaw != TunnelVisibility.HIDDEN.rawValue

/**
 * Writes the column-major 4×4 model matrix of [pose] into [out] (16 floats from
 * [offset]): the model's +X along the car from back to front (its heading and
 * grade), +Y up tilted with the grade, centred between the car's two ends.
 * [flipped] turns it round about its own up axis. The car model's axes are
 * those `placeConsist` uses (a level car comes out as its matrix exactly).
 *
 * Decision 2349: on canted track the car turns about its own length with it, about the
 * inner rail's head ([CarPose3DV1.lean]), as iOS's `Map3DTrains.instance` turns it.
 */
fun writeCarPoseTransform(pose: CarPose3DV1, flipped: Boolean, out: FloatArray, offset: Int = 0) {
    require(offset >= 0 && out.size - offset >= 16) { "needs 16 floats from $offset" }
    val yaw = pose.yawRadians
    val pitch = pose.pitchRadians
    val cy = cos(yaw).toFloat()
    val sy = sin(yaw).toFloat()
    val cp = cos(pitch).toFloat()
    val sp = sin(pitch).toFloat()
    val s = if (flipped) -1f else 1f
    // Column 0: forward (cosP·cosY, sinP, cosP·sinY), negated when turned round.
    out[offset + 0] = s * cp * cy
    out[offset + 1] = s * sp
    out[offset + 2] = s * cp * sy
    out[offset + 3] = 0f
    // Column 1: up (−sinP·cosY, cosP, −sinP·sinY), the same either way round.
    out[offset + 4] = -sp * cy
    out[offset + 5] = cp
    out[offset + 6] = -sp * sy
    out[offset + 7] = 0f
    // Column 2: forward × up = (−sinY, 0, cosY), negated when turned round.
    out[offset + 8] = -s * sy
    out[offset + 9] = 0f
    out[offset + 10] = s * cy
    out[offset + 11] = 0f
    // Column 3: the car's centre.
    out[offset + 12] = pose.centerX
    out[offset + 13] = pose.centerY
    out[offset + 14] = pose.centerZ
    out[offset + 15] = 1f
    val lean = pose.lean ?: return
    val cosine = lean.up.height.toFloat()
    val sine = -lean.up.lateral.toFloat()
    // The car's own up and right, whichever way round its model is.
    for (axis in 0..2) {
        val up = out[offset + 4 + axis]
        val right = s * out[offset + 8 + axis]
        out[offset + 4 + axis] = up * cosine - right * sine
        out[offset + 8 + axis] = s * (right * cosine + up * sine)
        out[offset + 12 + axis] += right * lean.lateralOffset.toFloat()
    }
    out[offset + 13] += lean.centreLiftMetres.toFloat()
}
