package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CatalogWorldVector as Vector
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2290: where the Taiwan High Speed Rail's tracks lie at Miaoli, a
 * port of `HighSpeedMiaoliTracks.swift`: the line's published shape passes the
 * station some seven metres east of its tracks, so both builders of the line
 * lay it over the real ones there, and back on the shape within 1.2 km.
 */
internal object HighSpeedMiaoliTracks {
    /** The station's middle, the model's origin (`middle`). */
    private const val LATITUDE = 24.605436
    private const val LONGITUDE = 120.825565

    /** The through track each builder lays along its path, how far across. */
    const val BOUGHT_TRACK = -10.615 * METRE
    const val DEMO_TRACK = -5.615 * METRE

    /** How far outside its through track each loop is (`loopOffset`). */
    const val LOOP_OFFSET = 6.5 * METRE

    /** How much further than its platforms the demo's loops and level track run either way (`demoRunOn`). */
    const val DEMO_RUN_ON = 75 * METRE
    private const val STRAIGHT = 400 * METRE
    private const val BACK = 1_200 * METRE
    private const val STEP = 25 * METRE

    /** The ways across the tracks, to the south-east, and along them, to the north-east (`across`, `along`). */
    private val ACROSS = unit(23.0, 48.0)
    private val ALONG = unit(48.0, -23.0)

    private fun unit(x: Double, y: Double): Vector = sqrt(x * x + y * y).let { Vector(x / it, y / it) }

    /**
     * The points of a line running south, its nodes at [distances] along it,
     * with its track [track] across from the station's middle; `null` if it
     * does not run south past the station (`aligned(_:frame:track:)`).
     */
    fun aligned(
        distances: List<Double>, frame: CatalogWorldFrame, track: Double,
        nearest: (Vector) -> Pair<Double, Double>, point: (Double) -> Vector,
    ): List<Vector>? {
        val origin = frame.worldPosition(LATITUDE, LONGITUDE)
        val (near, away) = nearest(origin)
        if (away >= 30 * METRE) return null
        val north = point(near - 300 * METRE)
        val south = point(near + 300 * METRE)
        if ((north.x - south.x) * ALONG.x + (north.y - south.y) * ALONG.y <= 590 * METRE) return null
        val length = distances.last()
        val more = (-50..50).map { near + it.toDouble() * STEP }.filter { it > 0 && it < length }
        return (distances + more).sorted().map { distance ->
            val at = point(distance)
            if (abs(distance - near) > BACK + 4 * STEP) return@map at
            val x = at.x - origin.x
            val y = at.y - origin.y
            val share = min(1.0, max(0.0, (BACK - abs(x * ALONG.x + y * ALONG.y)) / (BACK - STRAIGHT)))
            val moved = (track - (x * ACROSS.x + y * ACROSS.y)) * (share * share * (3 - 2 * share))
            Vector(at.x + ACROSS.x * moved, at.y + ACROSS.y * moved)
        }
    }
}
