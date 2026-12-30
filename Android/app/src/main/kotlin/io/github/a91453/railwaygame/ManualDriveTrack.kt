package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
import kotlin.math.atan2

/*
 * Decision 2405: the track a run driven by hand goes along on Android, for standing the train on it
 * (`ManualDriveTrack.swift`). Decision 2455: GameCore reads it out of the world ([ManualDriveTakeOver]).
 */

/** The track from behind a train's tail to a little past its next stop, tail end first, in world units on the plan. */
internal class ManualDriveTrack(
    private val points: List<Point3D>,
    /** Where the head was when the track was read. */
    val origin: Double,
    /** The stretches in a tunnel, along the track. */
    private val tunnels: List<ClosedFloatingPointRange<Double>>,
) {
    init {
        require(points.size > 1) { "a track needs two points" }
    }

    private val distances = distancesOf(points)
    val length: Double get() = distances.last()

    /** The last point at or before [distance], short of the last one. */
    private fun segment(distance: Double): Int {
        var low = 0
        var high = distances.size - 2
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (distances[middle] <= distance) low = middle else high = middle - 1
        }
        return low
    }

    /** The place [distance] along the track; past either end, straight on from it. */
    fun at(distance: Double): Point3D {
        val index = segment(distance)
        val a = points[index]
        val b = points[index + 1]
        val share = (distance - distances[index]) / (distances[index + 1] - distances[index])
        // The climb is not carried on past the ends.
        val rise = share.coerceIn(0.0, 1.0)
        return Point3D(a.x + (b.x - a.x) * share, a.y + (b.y - a.y) * share, a.z + (b.z - a.z) * rise)
    }

    /** The way the track runs there, radians, +x toward +y (the scene's +x toward +z). */
    fun yaw(distance: Double): Double {
        val index = segment(distance)
        return atan2(points[index + 1].y - points[index].y, points[index + 1].x - points[index].x)
    }

    fun isInTunnel(distance: Double): Boolean = tunnels.any { distance in it }

    companion object {
        const val UNITS: Double = 64.0

        private fun distancesOf(points: List<Point3D>): DoubleArray {
            val distances = DoubleArray(points.size)
            for (index in 1 until points.size) distances[index] = distances[index - 1] + points[index - 1].horizontalDistance(points[index])
            return distances
        }
    }
}

/** Where the 3D scene's origin is in the world: scene metres are world units less it, over 64. */
internal data class ManualDriveScene(val originX: Double, val originY: Double) {
    fun x(point: Point3D): Double = (point.x - originX) / ManualDriveTrack.UNITS
    fun y(point: Point3D): Double = point.z / ManualDriveTrack.UNITS + RAIL_LIFT
    fun z(point: Point3D): Double = (point.y - originY) / ManualDriveTrack.UNITS

    companion object {
        /** `Scene3DBuilder.railLift`. */
        const val RAIL_LIFT: Double = 0.85
    }
}
