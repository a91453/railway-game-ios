package io.github.a91453.railwaygame

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Decision 2335: how the streets' vehicles wait at a junction, a 1:1 port of
 * iOS's `Map3DSignalTiming` (decision 429) and the vehicles' half of
 * `Map3DStreetStops` (decision 596). Where a vehicle is comes from the clock
 * alone: a trip along a road lasts a whole number of the signals' 70 s cycles,
 * so every trip meets the same lights and its stops are worked out once, off
 * the main thread. The walkers' half stays on iOS: Android draws no one on foot
 * in the streets.
 *
 * Rules alone, in 64 bits as on iOS; nothing of Android or Filament.
 */
internal object Map3DStreetStopsEngine {
    // region The signals (Map3DSignalTiming)

    /** Which of a junction's roads a signal faces: its widest, or the one crossing it. */
    enum class SignalRoad { MAIN, CROSS }

    /** A cycle's length in game seconds, and where in it the lights change. */
    const val CYCLE = 70L
    const val MAIN_AMBER = 32L
    const val MAIN_RED = 35L
    const val CROSS_AMBER = 64L

    /** How many offsets the junctions are spread over. */
    const val GROUPS = 4

    /** The shortest a cycle may last on the screen, in real seconds, for the lights to change. */
    const val SHORTEST_CYCLE = 4.0

    fun offset(group: Int): Long = group * CYCLE / GROUPS

    /** The offset of the junction at ([x], [z]) metres, the same every time. */
    fun group(x: Double, z: Double): Int {
        val r = Map3DRealGroundEngine.map3DRandom(
            Map3DRealGroundEngine.swiftRoundedLong(x).toInt(), Map3DRealGroundEngine.swiftRoundedLong(z).toInt(), salt = 429,
        )
        return min(GROUPS - 1, (r * GROUPS).toInt())
    }

    /** Whether the lights change at a speed of [tenthsPerTick] (as many game seconds a real second). */
    fun changes(tenthsPerTick: Int): Boolean = CYCLE.toDouble() >= SHORTEST_CYCLE * tenthsPerTick

    // endregion

    // region Stops and trips (Map3DStreetStops)

    /** Where a lane's traffic going one way ([direction] 1 along the path, -1 against it) stops, [at] metres along the path. */
    data class Stop(val at: Float, val direction: Float, val road: SignalRoad, val group: Int)

    /** When a road's vehicles may go: from [opens] until before [closes] in the cycle of a junction of [group]. */
    data class Window(val opens: Long, val closes: Long, val group: Int) {
        val seconds: Long get() = closes - opens

        private fun phase(second: Long): Long = Math.floorMod(second + offset(group), CYCLE)

        private fun holds(phase: Long): Boolean = phase in opens until closes

        fun isOpen(time: Double): Boolean = holds(phase(floor(time).toLong()))

        /** The first moment from [time] on that is open and at least [delay] seconds after it opened. */
        fun next(time: Double, delay: Double): Double {
            val wait = min(delay, seconds - 0.5)
            val second = floor(time)
            val at = phase(second.toLong())
            if (holds(at)) return max(time, second - (at - opens) + wait)
            return second + Math.floorMod(opens - at, CYCLE) + wait
        }

        companion object {
            /** A vehicle's: while its road's signal is green. Amber stops it as red does. */
            fun driving(road: SignalRoad, group: Int): Window = when (road) {
                SignalRoad.MAIN -> Window(0, MAIN_AMBER, group)
                SignalRoad.CROSS -> Window(MAIN_RED + 1, CROSS_AMBER, group)
            }
        }
    }

    /** A vehicle's braking and pulling away, metres a second squared. */
    const val BRAKING = 3.0
    const val PULLING = 2.2

    /** Behind a vehicle that stopped, the next stops this far from its tail and goes this many seconds after it. */
    const val QUEUE_GAP = 2f
    const val REACTION = 0.4

    /** A trip's length, seconds: a whole number of cycles, enough for the way and the longest wait at each stop. */
    fun lap(moving: Double, stops: Int): Double = CYCLE * ceil((moving + stops.toDouble() * CYCLE + 10) / CYCLE)

    /** The shortest time between vehicles on a lane with signals: few enough that a green clears what a cycle brings. */
    fun headway(speed: Float): Double {
        val shortestGreen = Window.driving(SignalRoad.CROSS, 0).seconds.toDouble()
        return CYCLE / shortestGreen * (REACTION + 6.5 / max(speed, 1f).toDouble()) * 1.1
    }

    /** Where a vehicle stood on its way, from when (had it not slowed into it) and until when. */
    class Stood(val at: Double, val from: Double, val until: Double)

    private class Trip(val stood: Array<Stood?>, val end: Double)

    /** One way along a lane with signals. */
    class Way(private val stopsAt: DoubleArray, private val windows: List<Window>, speed: Float, length: Float) {
        private val speed = max(speed, 0.5f).toDouble()
        private val length = length.toDouble()
        val lap = lap(this.length / this.speed, stopsAt.size)

        /**
         * The trips of vehicles entering at [entries] (slot `i + 1` before slot `i`), each behind the one that entered
         * before it, the last behind the first of the trip before: worked out twice round for that.
         */
        private fun trips(entries: DoubleArray, fronts: FloatArray, rears: FloatArray): List<Trip> {
            val count = entries.size
            val trips = MutableList(count) { Trip(arrayOfNulls(stopsAt.size), 0.0) }
            for (round in 0 until 2) {
                for (slot in count - 1 downTo 0) {
                    val hasAhead = slot < count - 1 || !(round == 0 || count == 1)
                    val ahead = if (slot < count - 1) slot + 1 else 0
                    trips[slot] = trip(
                        entries[slot], fronts[slot], if (hasAhead) trips[ahead] else null,
                        shift = if (slot < count - 1) 0.0 else -lap, rear = rears[ahead],
                    )
                }
            }
            return trips
        }

        private fun trip(entry: Double, half: Float, behind: Trip?, shift: Double, rear: Float): Trip {
            val stood = arrayOfNulls<Stood>(stopsAt.size)
            var clock = entry
            var at = 0.0
            val pull = speed / PULLING / 2
            for (index in stopsAt.indices) {
                val stopAt = stopsAt[index]
                var standAt = stopAt
                var earliest = Double.NEGATIVE_INFINITY
                var queued = false
                behind?.stood?.get(index)?.let { ahead ->
                    val spot = ahead.at - (rear + half + QUEUE_GAP).toDouble()
                    val leave = ahead.until + shift + REACTION
                    if (clock + (spot - at) / speed < leave) {
                        // A queue back past the stop before waits over that line; past the lane's start, before it.
                        standAt = max(spot, if (index > 0) stopsAt[index - 1] else Double.NEGATIVE_INFINITY)
                        earliest = leave
                        queued = true
                    }
                }
                if (!queued && windows[index].isOpen(clock + (stopAt - at) / speed)) continue
                val reach = clock + (standAt - at) / speed
                var until = max(reach, earliest)
                val crossing = until + (stopAt - standAt) / speed
                val allowed = windows[index].next(crossing, pull)
                if (allowed > crossing) until = allowed - (stopAt - standAt) / speed
                stood[index] = Stood(standAt, reach, until)
                clock = until
                at = standAt
            }
            return Trip(stood, clock + (length - at) / speed)
        }

        fun schedule(direction: Float, entries: DoubleArray, fronts: FloatArray, rears: FloatArray): Schedule {
            val trips = trips(entries, fronts, rears)
            return Schedule(direction, this, entries, trips.map { trip -> trip.stood.filterNotNull().toTypedArray() }, trips.map { it.end }.toDoubleArray())
        }

        /** How far along a vehicle is at [time]: slowing into each stop, pulling away from it; not a number off the lane. */
        internal fun position(stood: Array<Stood>, entry: Double, end: Double, time: Double): Double {
            val local = entry + wrapped(time - entry, lap)
            if (!(local < end)) return Double.NaN
            val brake = speed / BRAKING / 2
            val pull = speed / PULLING / 2
            var clock = entry
            var at = 0.0
            var moving = entry
            for (stop in stood) {
                // As much slowing and pulling away as the stop and the way to it allow.
                val still = max(stop.until - stop.from, 0.0)
                val share = min(1.0, still / max(brake + pull, 1e-9))
                val b = min(brake * share, max(stop.from - moving, 0.0))
                val p = pull * share
                if (local <= stop.from - b) return at + speed * (local - clock)
                if (local <= stop.from + b) return stop.at - speed * squared(stop.from + b - local) / (4 * max(b, 1e-9))
                if (local <= stop.until - p) return stop.at
                if (local <= stop.until + p) return stop.at + speed * squared(local - stop.until + p) / (4 * max(p, 1e-9))
                clock = stop.until
                at = stop.at
                moving = stop.until + p
            }
            return at + speed * (local - clock)
        }
    }

    /** One way's vehicles, the same every lap: when each enters, where it stands and when it leaves the lane. */
    class Schedule(
        val direction: Float,
        val way: Way,
        private val entries: DoubleArray,
        private val stood: List<Array<Stood>>,
        private val ends: DoubleArray,
    ) {
        val count: Int get() = entries.size

        /** How far along its way slot [slot]'s vehicle is at [time]; not a number while it is off the lane. */
        fun position(slot: Int, time: Double): Double = way.position(stood[slot], entries[slot], ends[slot], time)
    }

    fun wrapped(value: Double, length: Double): Double {
        val rest = value % length
        return if (rest < 0) rest + length else rest
    }

    private fun squared(value: Double): Double = value * value

    // endregion
}
