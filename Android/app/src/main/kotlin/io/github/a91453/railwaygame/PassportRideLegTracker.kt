package io.github.a91453.railwaygame

import kotlin.math.cos
import kotlin.math.sqrt

/**
 * Decision 2314: iOS's `PassportRideLegTracker` (decision 2261): which rides the player takes on
 * the 3D map count for the passport's local food. It holds no time or world of its own, so the
 * same sightings always give the same rides. Android has one view from a train, the rail-level
 * one, which stands for iOS's window and cab.
 */
internal class PassportRideLegTracker {
    /** A call the followed train stands at. */
    data class Stop(val station: Int, val latitude: Double, val longitude: Double)

    /** What the 3D map shows at one moment; [stop] is `null` between stops, [atEpochSec] the player's time. */
    data class Sighting(val train: Long, val isInside: Boolean, val stop: Stop?, val atEpochSec: Long)

    /** A ride that ended at a station. */
    data class Arrival(val station: Int, val leg: RideLegQualification, val atEpochSec: Long)

    /** [origin] is `null` for a ride taken up between stops, [since] when the train was last seen there. */
    private data class Ride(val train: Long, val origin: Stop?, val since: Long, val isInside: Boolean)

    private var ride: Ride? = null

    /** Takes in what the map shows now, `null` when it follows no train; returns the ride that ended, once a stop. */
    fun observe(sighting: Sighting?): Arrival? {
        val current = ride
        if (sighting == null) {
            ride = null
            return null
        }
        val stop = sighting.stop
        val begun = Ride(sighting.train, stop, sighting.atEpochSec, sighting.isInside)
        if (current == null || current.train != sighting.train || stop != null && stop.station == current.origin?.station) {
            // Another train, or not left yet: only how it is left counts.
            ride = begun
            return null
        }
        val isInside = current.isInside && sighting.isInside
        if (stop == null) {
            ride = current.copy(isInside = isInside)
            return null
        }
        ride = begun
        return Arrival(
            stop.station,
            RideLegQualification(
                isWindowOrCabView = isInside,
                boardedAtPreviousStop = current.origin != null,
                isContinuous = true,
                // GameCore's train waits at a stop with its doors open to its riders.
                doorsOpenedOnArrival = true,
                distanceM = current.origin?.let { metres(it, stop) } ?: 0,
                elapsedSec = maxOf(0, sighting.atEpochSec - current.since),
            ),
            sighting.atEpochSec,
        )
    }

    private fun metres(a: Stop, b: Stop): Long {
        val north = (a.latitude - b.latitude) * METRES_PER_DEGREE
        val east = (a.longitude - b.longitude) * METRES_PER_DEGREE * cos(Math.toRadians(a.latitude))
        return sqrt(north * north + east * east).toLong()
    }

    private companion object {
        const val METRES_PER_DEGREE = 111_319.49
    }
}
