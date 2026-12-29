package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CatalogWorldVector as Vector
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decisions 2290 and 2377: where the Taiwan High Speed Rail's tracks lie at a
 * station whose model is built round them, a port of
 * `HighSpeedStationTracks.swift`: the line as bought is laid straight along
 * the platforms, and back on its published shape further out.
 *
 * [latitude] and [longitude] are the station's middle (`middle`), [across] the
 * way across the tracks, to the south-east, [along] along them, to the
 * north-east, [boughtTrack] how far across the line's first track is laid,
 * [loops] its loops (none where they are any station's), and the track is straight to [straight] from the middle
 * and on the shape from [back].
 */
internal class HighSpeedStationTracks private constructor(
    private val latitude: Double, private val longitude: Double,
    private val across: Vector, private val along: Vector,
    private val boughtTrack: Double, val loops: List<RealLineAcquisitionEngine.Loop>,
    private val straight: Double, private val back: Double,
) {
    /**
     * The points of a line running south, its nodes at [distances] along it,
     * with its track [boughtTrack] across from the station's middle; `null` if
     * it does not run south past the station (`aligned(_:frame:)`).
     */
    fun aligned(
        distances: List<Double>, frame: CatalogWorldFrame, nearest: (Vector) -> Double, point: (Double) -> Vector,
    ): List<Vector>? {
        val origin = frame.worldPosition(latitude, longitude)
        val near = nearest(origin)
        val beside = point(near)
        if (abs((beside.x - origin.x) * across.x + (beside.y - origin.y) * across.y - boughtTrack) >= 30 * METRE) return null
        val north = point(near - 300 * METRE)
        val south = point(near + 300 * METRE)
        if ((north.x - south.x) * along.x + (north.y - south.y) * along.y <= 590 * METRE) return null
        val length = distances.last()
        val more = (-50..50).map { near + it.toDouble() * STEP }.filter { it > 0 && it < length }
        return (distances + more).sorted().map { distance ->
            val at = point(distance)
            if (abs(distance - near) > back + 4 * STEP) return@map at
            val x = at.x - origin.x
            val y = at.y - origin.y
            val share = min(1.0, max(0.0, (back - abs(x * along.x + y * along.y)) / (back - straight)))
            val moved = (boughtTrack - (x * across.x + y * across.y)) * (share * share * (3 - 2 * share))
            Vector(at.x + across.x * moved, at.y + across.y * moved)
        }
    }

    companion object {
        private const val STEP = 25 * METRE

        private fun unit(x: Double, y: Double): Vector = sqrt(x * x + y * y).let { Vector(x / it, y / it) }

        /** Miaoli's (`miaoli`). */
        val MIAOLI = HighSpeedStationTracks(
            24.605436, 120.825565, unit(23.0, 48.0), unit(48.0, -23.0), -10.615 * METRE,
            listOf(RealLineAcquisitionEngine.Loop(6.5 * METRE, 1), RealLineAcquisitionEngine.Loop(-6.5 * METRE, 1, true)),
            400 * METRE, 1_200 * METRE,
        )

        /** Changhua's (`changhua`). */
        val CHANGHUA = HighSpeedStationTracks(
            23.8743, 120.5747, unit(2.0, 3.0), unit(3.0, -2.0), 39.76 * METRE,
            listOf(RealLineAcquisitionEngine.Loop(8 * METRE, 1), RealLineAcquisitionEngine.Loop(-5 * METRE, 1, true)),
            400 * METRE, 1_050 * METRE,
        )

        /** Chiayi's (`chiayi`), its loops any station's. */
        val CHIAYI = HighSpeedStationTracks(
            23.459199, 120.323273, unit(329.55, 15.28), unit(15.28, -329.55), 52.01 * METRE,
            emptyList(), 400 * METRE, 1_200 * METRE,
        )

        val ALL = listOf(MIAOLI, CHANGHUA, CHIAYI)
    }
}
