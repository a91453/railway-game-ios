package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.Junction
import io.github.a91453.railwaygame.Map3DTrafficSignalQueueEngine.QueueClass
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2335: how the streets' vehicles wait at a junction, a 1:1 port of
 * iOS's `Map3DSignalTiming` (decision 429) and the vehicles' half of
 * `Map3DStreetStops` (decision 596). Where a vehicle is comes from the clock
 * alone: a trip along a road lasts a whole number of the signals' 70 s cycles,
 * so every trip meets the same lights and its stops are worked out once, off
 * the main thread. The walkers' half stays on iOS: Android draws no one on foot
 * in the streets. Decision 2351: how close each kind stands, when it goes, the
 * scooter box and who goes on at amber are [Map3DTrafficSignalQueueEngine]'s
 * (decision 2345); the scooters pass the queue along the kerb to the box.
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

    /**
     * Where a lane's traffic going one way ([direction] 1 along the path, -1 against it) stops: the middle of the painted
     * line, [at] metres along the path, on a road of [kind].
     */
    data class Stop(val at: Float, val direction: Float, val road: SignalRoad, val group: Int, val kind: RoadKind = RoadKind.PRIMARY)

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

    /**
     * Decision 2351: how far out from the middle of the lane (toward the kerb) a scooter rides where there are scooter
     * boxes, metres: clear of a bus or a lorry beside it (1.28 and its own 0.34), so that it can pass the queue to the box.
     */
    const val KERB_TRACK = 1.65

    /**
     * Over how many metres a scooter from the box comes back to that track once it is up to speed, and over how many it
     * turns into its place.
     */
    const val MERGE_LENGTH = 25.0
    const val TURN_IN_LENGTH = 14.0

    /** The least from one's tail to the next's front once a green's traffic is up to speed, metres. */
    const val RIDING_GAP = 0.7

    /**
     * How far behind the scooter that is to stand beside it one is, middle to middle, metres, while that one has still so
     * far to go: it has turned out of the way by then.
     */
    const val TURNING_GAP = 2.0
    const val TURNED_BY = 0.7

    /**
     * How much sooner than the line before, or than the one ahead slows, one may begin to slow for that one to rest first,
     * metres: the second of two scooters side by side came 2.3 m behind the first but stands 2.6 m behind it. So gently at
     * first that it is over the line some hundredths of a second later.
     */
    const val EARLY_SLOWING = 3.5

    /**
     * Between two lines too near one another to get up to speed: how much sooner than elsewhere, at the most, one may be up
     * to it, as a share of the time, so that it comes to rest no sooner than the one ahead.
     */
    const val BRISK_PULL = 0.75

    /** A trip's length, seconds: a whole number of cycles, enough for the way and the longest wait at each stop. */
    fun lap(moving: Double, stops: Int): Double = CYCLE * ceil((moving + stops.toDouble() * CYCLE + 10) / CYCLE)

    /** How far apart a junction's two crossings are taken to be, outside to outside, where no traffic comes the other way. */
    private const val ACROSS = 20.0

    /**
     * A line a lane's traffic waits at: the junction it is of, measured the way the vehicles go, and when they may cross
     * it. [at]: its painted middle, metres along the way; [opposite]: that of the traffic the other way at the junction's
     * far side.
     */
    class Line(at: Double, opposite: Double?, kind: RoadKind, region: StreetRegion, val window: Window, speed: Double) {
        // How many may be drawn is the frame's to say.
        val junction = Junction(
            region = region, kind = kind,
            laneWidth = Map3DRoadBedEngine.StreetRegion.valueOf(region.name).laneWidth(Map3DRoadBedEngine.RoadKind.valueOf(kind.name)).toDouble(),
            crosswalkStart = at + Map3DRoadMarkingsEngine.STOP_DEPTH / 2 +
                (if (Map3DTrafficSignalQueueEngine.hasScooterBox(kind, isRamp = false, region)) Map3DTrafficSignalQueueEngine.SCOOTER_BOX_DEPTH else 0.0) +
                Map3DTrafficSignalQueueEngine.CROSSWALK_GAP,
            speed = speed, light = Map3DTrafficSignalQueueEngine.Light.RED, limits = Map3DStreetLimits(0, 1_000_000, 1_000_000),
        )

        /** Where the crossing on the junction's far side ends: a vehicle standing beyond has its tail clear of the junction. */
        val clear: Double = opposite?.let { it - (junction.crosswalkStart - at) } ?: (junction.crosswalkStart + ACROSS)

        /** When its [number]th green comes on and goes off. */
        fun opens(number: Long): Double = (window.opens - offset(window.group) + number * CYCLE).toDouble()
        fun closes(number: Long): Double = opens(number) + window.seconds.toDouble()

        /** The last green to come on by [time]. */
        fun green(time: Double): Long = floor((time - opens(0)) / CYCLE.toDouble()).toLong()
    }

    /**
     * One vehicle of a way's traffic (a scooter beside another is one of its own): when it comes onto the lane, and how
     * far [out] from the lane's middle it rides.
     */
    class Rider(val kind: QueueClass, val half: Double, val entry: Double, val out: Double)

    /**
     * Where a vehicle stood on its trip (its middle, metres along its way), [from] when (had it not slowed into it) and
     * [until] when (had it been at its speed at once), seconds; it slows over [brake] either side of the first and pulls
     * away over [pull] either side of the last. How far [out] from the lane's middle it stood, how far out it came up
     * ([via]), and over how many metres it turned in from there ([ramp]).
     */
    data class Stood(
        val at: Double, val from: Double, val until: Double, val brake: Double, val pull: Double, val out: Double, val via: Double, val ramp: Double,
    ) {
        /** The same stand of a trip [seconds] later. */
        internal fun moved(seconds: Double): Stood = copy(from = from + seconds, until = until + seconds)
    }

    /**
     * Where a vehicle is: how far [along] its way, how far [out] from the lane's middle, and how much farther out a metre
     * on ([turn]). One a frame, filled anew for each vehicle.
     */
    class Place {
        var along = 0.0
        var out = 0.0
        var turn = 0.0
    }

    class Trip {
        internal val stood = ArrayList<Stood>()
        internal var end = 0.0
    }

    /**
     * One way along a lane with signals: its [lines] in the order they are met, how fast, how far, and each trip's length,
     * [cycles] longer than it need be; [room] from the lane's middle to the kerb.
     */
    class Way(val lines: List<Line>, speed: Float, length: Float, room: Double, cycles: Int = 0) {
        val speed = max(speed, 0.5f).toDouble()
        val length = length.toDouble()
        val lap = lap(this.length / this.speed, lines.size) + cycles.toDouble() * CYCLE.toDouble()

        /** Where its scooters ride: [KERB_TRACK], as far as the road goes; `null` where there is no box, and each keeps to its own. */
        val track: Double? = if (lines.any { it.junction.hasScooterBox }) min(KERB_TRACK, room - 0.1) else null

        /** Half the time it takes to stop, and to be up to speed again. */
        val brake = this.speed / BRAKING / 2
        val pull = this.speed / PULLING / 2

        /** How far it goes while getting up to speed: a scooter from the box keeps its place among the others so far. */
        val hold = this.speed * pull

        private class State(var clock: Double, var at: Double, var out: Double)

        /**
         * The trips of [riders], all coming onto the lane within one trip's length: line by line, each waiting behind
         * those ahead of it there (decision 2345's queue), the first of a trip behind the last of the trip before.
         */
        fun trips(riders: List<Rider>): List<Trip> {
            val trips = List(riders.size) { Trip() }
            val states = riders.map { State(it.entry, 0.0, it.out) }
            class Coming(val index: Int, val time: Double, val late: Double)
            for ((number, line) in lines.withIndex()) {
                // In the order they come by, a lap's worth and enough of the laps before and after it for the queues at
                // its ends.
                val passing = riders.indices.map { index ->
                    val time = states[index].clock - states[index].at / speed
                    val late = -floor(time / lap) * lap
                    Coming(index, time + late, late)
                }.sortedWith(compareBy<Coming> { it.time }.thenBy { it.index })
                val queue = Queue(this, line, if (number > 0) lines[number - 1] else null)
                for (round in -1..1) {
                    val laps = round.toDouble() * lap
                    for (one in passing) {
                        val time = one.time + laps
                        if (!(time >= -2 * CYCLE.toDouble() && time < lap + CYCLE.toDouble())) continue
                        val late = one.late + laps
                        val state = states[one.index]
                        val rider = riders[one.index]
                        queue.arrive(
                            Passing(
                                one.index, rider.kind, rider.half, late, isKept = round == 0, clock = state.clock + late, at = state.at, out = state.out,
                                last = trips[one.index].stood.lastOrNull()?.moved(late),
                            ),
                        )
                    }
                }
                queue.finish()
                for (one in queue.gone) {
                    if (!one.isKept) continue
                    val stand = one.stand?.moved(-one.late) ?: continue
                    val stood = trips[one.rider].stood
                    one.last?.let { stood[stood.size - 1] = stood[stood.size - 1].copy(pull = it.pull) }
                    stood += stand
                    states[one.rider].apply {
                        clock = stand.until
                        at = stand.at
                        out = stand.out
                    }
                }
            }
            for (index in riders.indices) trips[index].end = states[index].clock + (length - states[index].at) / speed
            return trips
        }

        /**
         * Puts into [into] where a vehicle that came onto the lane at [entry], [out] from its middle, stood at
         * [stood]`[first..<last]` and leaves it at [end] is at [time] (seconds, on the same clock), slowing into each stand
         * and pulling away from it; `false` once it has left the lane. Just before it comes onto it, somewhat behind its
         * start: it may slow already.
         */
        internal fun place(stood: Array<Stood>, first: Int, last: Int, entry: Double, out: Double, end: Double, time: Double, into: Place): Boolean {
            val local = entry - brake + wrapped(time - entry + brake, lap)
            if (!(local < end)) return false
            var clock = entry
            var at = 0.0
            var next = first
            var along = Double.NaN
            while (next < last && along.isNaN()) {
                val stand = stood[next]
                if (local <= stand.from - stand.brake) {
                    along = at + speed * (local - clock)
                } else if (local <= stand.from + stand.brake) {
                    along = stand.at - speed * squared(stand.from + stand.brake - local) / (4 * max(stand.brake, 1e-9))
                } else if (local <= stand.until - stand.pull) {
                    along = stand.at
                } else {
                    next += 1
                    clock = stand.until
                    at = stand.at
                    if (local <= stand.until + stand.pull) {
                        along = stand.at + speed * squared(local - stand.until + stand.pull) / (4 * max(stand.pull, 1e-9))
                    }
                }
            }
            into.along = if (along.isNaN()) at + speed * (local - clock) else along
            across(into, if (next > first) stood[next - 1] else null, if (next < last) stood[next] else null, out)
            return true
        }

        /** How far out from the lane's middle a vehicle is between two stands (or the lane's ends), and how much more a metre on. */
        private fun across(place: Place, from: Stood?, to: Stood?, out: Double) {
            place.out = out
            place.turn = 0.0
            if (track == null || out == 0.0) return
            val along = place.along
            val start = from?.out ?: out
            val via = to?.via ?: track
            val back = (along - (from?.at ?: -hold) - hold) / MERGE_LENGTH
            place.out = start + (via - start) * eased(back)
            place.turn = (via - start) * easing(back) / MERGE_LENGTH
            if (to != null && to.ramp > 0) {
                val turn = (along - (to.at - to.ramp)) / to.ramp
                val away = to.out - place.out
                place.turn = place.turn * (1 - eased(turn)) + away * easing(turn) / to.ramp
                place.out += away * eased(turn)
            }
        }

        /** From 0 to 1 as [t] does, starting and ending level, and how fast. */
        private fun eased(t: Double): Double = min(max(t, 0.0), 1.0).let { it * it * (3 - 2 * it) }
        private fun easing(t: Double): Double = min(max(t, 0.0), 1.0).let { 6 * it * (1 - it) }

        fun schedule(direction: Float, count: Int, slots: IntArray, isBeside: BooleanArray, riders: List<Rider>): Schedule =
            Schedule(direction, this, count, slots, isBeside, riders, trips(riders))
    }

    /**
     * A vehicle on its way to a line: since when ([clock]) it has been going at its speed, from where ([at]) and how far
     * [out], and its [last] stand. [late]: how much later than its own trip it is taken here; [isKept]: whether it is the
     * lap's own rather than one of the laps beside it.
     */
    private data class Passing(
        val rider: Int, val kind: QueueClass, val half: Double, val late: Double, val isKept: Boolean,
        val clock: Double, val at: Double, val out: Double, val last: Stood?,
        /** Where it stands for this line. */
        val stand: Stood? = null,
    )

    /**
     * The queue at one line, the vehicles given in the order they come by: [Map3DTrafficSignalQueueEngine]'s, made of
     * trips. [behind]: the line before it. [gone]: those past the line, in the order they passed it.
     */
    private class Queue(private val way: Way, private val line: Line, private val behind: Line?) {
        val gone = ArrayList<Passing>()

        /** Those waiting for green number [green]. */
        private var waiting = ArrayList<Passing>()
        private var green = 0L

        /** When the tail of the last that went would have been at the lane's start, had it always gone at its speed. */
        private var trail = Double.NEGATIVE_INFINITY

        /** When the last of the lane's queue began to slow, and came to rest. */
        private var slowed = Double.POSITIVE_INFINITY
        private var rested = Double.NEGATIVE_INFINITY

        /** The tail of the last that went at the green, when it went, and whether that was from the box. */
        private var tail = Double.POSITIVE_INFINITY
        private var left = Double.NEGATIVE_INFINITY
        private var leftBox = false

        /** When [one] is at [spot], going on as it is. */
        private fun arrival(one: Passing, spot: Double): Double = one.clock + (spot - one.at) / way.speed

        /**
         * How long [one] may take over slowing to a stand it is at at [from]: all the way from the junction before, or from
         * out of sight; or since the one ahead [slowed], once over the line before, or [sooner] metres sooner than either.
         */
        private fun slowing(one: Passing, from: Double, slowed: Double, sooner: Double = 0.0): Double {
            val behind = behind ?: return Double.POSITIVE_INFINITY
            return from - min(arrival(one, behind.clear + one.half), max(arrival(one, behind.junction.frontLine + one.half), slowed) - sooner / way.speed)
        }

        /** The line [one] stops at. */
        private fun front(one: Passing): Double = if (one.kind == QueueClass.SCOOTER) line.junction.frontLine else line.junction.carStopLine

        fun arrive(one: Passing) {
            val reach = arrival(one, front(one) - one.half)
            while (waiting.isNotEmpty()) {
                if (reach < line.opens(green)) {
                    waiting += one
                    return
                }
                go()
            }
            // Those that went at the green are still pulling away ahead.
            val spot = min(line.junction.carStopLine, tail - one.kind.stoppingGap) - one.half
            val leave = max(left + if (leftBox) Map3DTrafficSignalQueueEngine.AFTER_SCOOTER_BOX_DELAY else one.kind.reactionDelay, following(one, spot))
            if (arrival(one, spot) < leave) {
                val standing = standing(one, spot, leave)
                if (goes(standing)) take(standing) else wait(standing, green + 1)
                return
            }
            val number = line.green(reach)
            // Over the line at green, or too near it at amber to stop.
            if (crosses(one, one.last, front(one), line.closes(number))) gone += one else wait(one, number + 1)
        }

        fun finish() {
            while (waiting.isNotEmpty()) go()
        }

        private fun wait(one: Passing, number: Long) {
            waiting = arrayListOf(one)
            green = number
        }

        /** The next of the lane's queue goes. */
        private fun take(one: Passing) {
            val stand = one.stand ?: return
            gone += one
            tail = stand.at - one.half
            left = stand.until
            leftBox = false
            slowed = stand.from - stand.brake
            rested = stand.from + stand.brake
            trail = stand.until - tail / way.speed
        }

        /** The soonest [one] may be at its speed, going from [spot], and clear of the tail of the last that went. */
        private fun following(one: Passing, spot: Double): Double = trail + (spot + one.half + RIDING_GAP) / way.speed

        private class Boxed(val one: Passing, val slows: Double, val rest: Double)

        /** The green comes on: those waiting go, the box first, but for any that would not be over the line before it ends. */
        private fun go() {
            val opens = line.opens(green)
            val junction = line.junction
            val scooter = QueueClass.SCOOTER
            val boxed = ArrayList<Boxed>()
            val file = ArrayList<Passing>()
            // The tail of the lane's queue, at the farthest back.
            var back = min(junction.carStopLine, junction.frontLine - ROW_PITCH * Map3DTrafficSignalQueueEngine.SCOOTER_ROWS.toDouble() + scooter.stoppingGap)
            // Once a scooter turns in behind the queue, none comes past it.
            var isClosed = false
            for (one in waiting) {
                val rest = if (isClosed) null else rest(one, boxed, if (file.isEmpty()) null else back, opens)
                if (rest != null) {
                    boxed += rest
                } else {
                    back = min(one.stand?.at ?: Double.POSITIVE_INFINITY, back - one.kind.stoppingGap - one.half) - one.half
                    file += one
                    isClosed = isClosed || one.kind == scooter && one.stand == null
                }
            }
            waiting = ArrayList()

            // The box, by decision 2345's places: in each row the first to come goes farthest from the kerb, so none
            // crosses one that already stands.
            val columns = junction.scooterColumns
            val order = (0 until boxed.size step columns).flatMap { start -> (start until min(start + columns, boxed.size)).reversed() }
            val places = arrayOfNulls<Map3DTrafficSignalQueueEngine.Placement>(boxed.size)
            for (place in Map3DTrafficSignalQueueEngine.solve(order.map { Map3DTrafficSignalQueueEngine.Vehicle(scooter, halfLength = boxed[it].one.half) }, junction)) {
                places[order[place.index]] = place
            }
            tail = Double.POSITIVE_INFINITY
            for (place in places) if (place != null) tail = min(tail, place.positionAlongLane - place.halfLength)
            var delay: Double? = null
            // Where the front of the lane's queue stands.
            val first = file.firstOrNull()
            val head = first?.let { ahead -> ahead.stand?.let { it.at + ahead.half } ?: min(junction.carStopLine, tail - ahead.kind.stoppingGap) }
            trail = Double.NEGATIVE_INFINITY
            for ((number, each) in boxed.withIndex()) {
                val place = places[number] ?: continue
                val one = each.one
                val at = place.positionAlongLane
                val from = arrival(one, at)
                val start = opens + place.launchDelaySeconds
                val isOnTrack = isOnTrack(one, at - TURN_IN_LENGTH)
                var ramp = TURN_IN_LENGTH
                // Where the queue's first stands sooner, past it and round its nose.
                if (isOnTrack && first != null && head != null &&
                    (first.stand != null || first.kind != scooter && arrival(first, head - first.half) + way.brake < each.rest)
                ) {
                    // One no wider than itself, from beside it on.
                    ramp = min(ramp, at - head + if (first.kind == scooter) 2 * first.half else 0.0)
                }
                // Those of a row go at once, each a little less briskly than the one before, and so come to ride in file.
                val pull = max(way.pull, following(one, at) - start)
                trail = start + pull - (at - one.half) / way.speed
                delay = place.launchDelaySeconds
                gone += one.copy(
                    stand = Stood(
                        at, from, until = start + pull, brake = each.rest - from, pull = pull, out = place.lateralOffset,
                        via = if (isOnTrack) way.track ?: one.out else one.out, ramp = if (one.last == null) ramp else min(ramp, at - one.at),
                    ),
                )
            }
            leftBox = delay != null
            left = opens + (delay ?: 0.0) + way.pull

            // The lane's queue behind it.
            var ends = tail
            var isHeld = false
            // Nobody comes to rest before the one ahead; a scooter, before the box's last.
            slowed = Double.POSITIVE_INFINITY
            rested = Double.NEGATIVE_INFINITY
            for ((number, one) in file.withIndex()) {
                val wait = if (number > 0) {
                    (delay ?: 0.0) + one.kind.reactionDelay
                } else {
                    delay?.let { it + Map3DTrafficSignalQueueEngine.AFTER_SCOOTER_BOX_DELAY } ?: one.kind.firstStartDelay
                }
                delay = wait
                val spot = one.stand?.at ?: min(junction.carStopLine - one.half, ends - one.half - one.kind.stoppingGap)
                val start = opens + wait
                val standing = standing(one, spot, max(start + way.pull, following(one, spot)), start, if (one.kind == scooter) boxed.lastOrNull() else null)
                standing.stand?.let {
                    slowed = it.from - it.brake
                    rested = it.from + it.brake
                }
                ends = (standing.stand?.at ?: spot) - one.half
                // The first always goes, so that the queue moves.
                isHeld = isHeld || number > 0 && !goes(standing)
                if (isHeld) waiting += standing else take(standing)
            }
            if (isHeld) green += 1
        }

        /** Whether [one] rides on the scooters' track by [spot]. */
        private fun isOnTrack(one: Passing, spot: Double): Boolean {
            val track = way.track ?: return true
            return one.out == track || (if (one.last == null) -way.hold else one.at) + way.hold + MERGE_LENGTH <= spot
        }

        /**
         * When scooter [one] slows to and comes to rest in the box behind those already [boxed], the lane's queue ending at
         * [behind]; `null` when it waits in the lane: no scooter, no room, the green on before it is there, or not yet on
         * the track past the queue.
         */
        private fun rest(one: Passing, boxed: List<Boxed>, behind: Double?, opens: Double): Boxed? {
            val scooter = QueueClass.SCOOTER
            if (one.kind != scooter || one.stand != null || boxed.size >= line.junction.scooterCapacity) return null
            val columns = line.junction.scooterColumns
            val row = boxed.size / columns
            val spot = line.junction.frontLine - one.half - row.toDouble() * ROW_PITCH
            val from = arrival(one, spot)
            // The queue's cars slow down before they stand.
            if (behind != null && !isOnTrack(one, behind - way.speed * way.brake - 2)) return null
            var rest = from + way.brake
            val last = boxed.lastOrNull()
            if (last != null) {
                rest = max(rest, last.rest)
                if (boxed.size % columns != 0) {
                    // At rest `wait` after the one it is to stand beside: when that one, slowing over `slowing`, has
                    // TURNED_BY to go, `left` seconds before it rests, this one is TURNING_GAP behind it.
                    val slowing = last.rest - arrival(last.one, spot)
                    val sooner = last.rest - from
                    val left = sqrt(4 * TURNED_BY * slowing / way.speed)
                    val reach = 4 * (TURNED_BY + TURNING_GAP) / way.speed
                    val half = reach / 2 - left
                    val wait = half + sqrt(max(half * half - left * left + reach * sooner, 0.0))
                    rest = max(rest, last.rest + wait)
                }
            }
            val isInTime = rest <= opens + scooter.firstStartDelay + row.toDouble() * scooter.reactionDelay &&
                rest - from <= min(slowing(one, from, last?.slows ?: Double.POSITIVE_INFINITY), from - one.clock - (one.last?.pull ?: -way.brake))
            return if (isInTime) Boxed(one, 2 * from - rest, rest) else null
        }

        /**
         * [one] standing in the lane's queue at [spot] until [leave], having come there when it could: as much slowing and
         * pulling away as the stand and the way to it allow, at rest no sooner than the one ahead (nor than the
         * last in the [box]) where it can; or pulling away from [start] on.
         */
        private fun standing(one: Passing, spot: Double, leave: Double, start: Double? = null, box: Boxed? = null): Passing {
            val from = arrival(one, spot)
            val share = min(1.0, max(leave - from, 0.0) / (way.brake + way.pull))
            val begin = start ?: (leave - way.pull)
            var brake = max(way.brake * share, min(min(rested, begin) - from, slowing(one, from, slowed, sooner = EARLY_SLOWING)))
            if (box != null) brake = max(brake, min(min(max(rested, box.rest), begin) - from, slowing(one, from, min(slowed, box.slows))))
            // Nobody minds how it slows before it comes onto the lane.
            var last = one.last
            val before = last?.pull ?: 0.0
            val room = if (last == null) Double.POSITIVE_INFINITY else max(from - one.clock, 0.0)
            if (one.stand != null) {
                brake = one.stand.brake
            } else if (before + brake > room) {
                // Both shorter by as much, but for what of the slowing it takes to rest no sooner than the one ahead.
                val fits = room / (before + brake)
                val least = min(before * fits, way.pull * BRISK_PULL)
                brake = max(brake * fits, min(min(brake, rested - from), room - least))
                last = last?.copy(pull = room - brake)
            }
            val turnsIn = way.track != null && one.kind == QueueClass.SCOOTER
            val ramp = when {
                !turnsIn -> 0.0
                last == null -> TURN_IN_LENGTH
                else -> min(TURN_IN_LENGTH, max(spot - one.at, 0.0))
            }
            return one.copy(
                last = last,
                stand = Stood(
                    spot, from, leave, brake, pull = if (start != null) leave - start else way.pull * share, out = if (turnsIn) 0.0 else one.out,
                    via = if (turnsIn && isOnTrack(one, spot - ramp)) way.track else one.out, ramp = ramp,
                ),
            )
        }

        /** Whether [one], which stands in the lane's queue, goes at this green. */
        private fun goes(one: Passing): Boolean = crosses(one, one.stand, line.junction.carStopLine, line.closes(green))

        /**
         * Whether [one], pulling away from [stand] (at its speed all along without one), is over [spot] as the light turns
         * amber at [end], or too near it to stop.
         */
        private fun crosses(one: Passing, stand: Stood?, spot: Double, end: Double): Boolean {
            var speed = way.speed
            var front = one.at + one.half + way.speed * (end - one.clock)
            if (stand != null) {
                val time = max(end - (stand.until - stand.pull), 0.0)
                val full = 2 * stand.pull
                front = stand.at + one.half + if (time < full) way.speed * time * time / (2 * full) else way.speed * (time - stand.pull)
                if (time < full) speed = way.speed * time / full
            }
            return Map3DTrafficSignalQueueEngine.shouldProceedOnYellow(speed, spot - front)
        }

        private companion object {
            /** From one row of the box to the next. */
            val ROW_PITCH = 2 * QueueClass.SCOOTER.defaultHalfLength + QueueClass.SCOOTER.stoppingGap
        }
    }

    /**
     * One way's vehicles, the same every lap: when each comes onto the lane and leaves it, and where it stands on the way.
     * [slots]: each one's place of the [count] in the way's traffic, and [isBeside] whether it is the scooter beside the
     * one that has it.
     */
    class Schedule(
        val direction: Float,
        val way: Way,
        val count: Int,
        val slots: IntArray,
        val isBeside: BooleanArray,
        val riders: List<Rider>,
        trips: List<Trip>,
    ) {
        val ends: DoubleArray = DoubleArray(trips.size) { trips[it].end }

        /** Vehicle `i`'s stands are `stood[first[i]..<first[i + 1]]`. */
        private val first = IntArray(trips.size + 1).also { for ((index, trip) in trips.withIndex()) it[index + 1] = it[index] + trip.stood.size }
        private val stood: Array<Stood> = trips.flatMap { it.stood }.toTypedArray()

        /** Whether every trip is over before its next begins. */
        val fits: Boolean get() = riders.indices.all { ends[it] - riders[it].entry <= way.lap - way.brake }

        /**
         * Whether no queue reaches back over the junction before it: nobody behind the first of one stands on a crossing or
         * between the two.
         */
        val keepsClear: Boolean
            get() = riders.indices.all { rider ->
                stands(rider).all { stand ->
                    val front = stand.at + riders[rider].half
                    val tail = stand.at - riders[rider].half
                    way.lines.all { line -> front <= line.junction.frontLine + 1e-6 || tail >= line.clear - 1e-6 } ||
                        way.lines.any { abs(it.junction.carStopLine - front) < 1e-6 || abs(it.junction.frontLine - front) < 1e-6 }
                }
            }

        fun stands(rider: Int): List<Stood> = stood.asList().subList(first[rider], first[rider + 1])

        /** Puts into [into] where vehicle [rider] is at [time]; `false` while it is off the lane. */
        fun place(rider: Int, time: Double, into: Place): Boolean {
            val one = riders[rider]
            return way.place(stood, first[rider], first[rider + 1], one.entry, one.out, ends[rider], time, into)
        }
    }

    fun wrapped(value: Double, length: Double): Double {
        val rest = value % length
        return if (rest < 0) rest + length else rest
    }

    private fun squared(value: Double): Double = value * value

    // endregion
}
