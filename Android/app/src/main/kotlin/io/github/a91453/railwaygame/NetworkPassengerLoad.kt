package io.github.a91453.railwaygame

import kotlin.math.hypot

// Decision 1950: how full the trains are on each stretch of track, for the
// network overview's passenger load layer. GameCore gives Android no hour by
// hour passenger plan (what the iOS app's `SectionFlow` draws), so this reads
// the trains themselves: where each is bound (`trainFollow`) and how full it
// is (its row in its next station's arrivals), a few at a time.

/** One stretch between two neighbouring stops, ridden one way. */
data class SectionLoad(
    val fromStation: Int,
    val toStation: Int,
    /** Riders per thousand of what the trains seen there are rated to carry. */
    val permille: Long,
) {
    val isOver: Boolean get() = permille > 1000
}

/** What the overview's layers read from the running game. */
data class NetworkAnalysis(
    /** Empty until trains with riders' room have been read. */
    val loads: List<SectionLoad> = emptyList(),
    /** Stations closed to passengers, which reach no one; `null` until they have been asked. */
    val closedStations: Set<Int>? = null,
)

/** A line as this needs it: its stops in order, once around for a ring. */
data class LoadLine(val stops: List<Int>, val isRing: Boolean, val isFreight: Boolean)

/**
 * The neighbouring stops a train of a line passes from [from] to [to], both
 * included: an express runs past stops it does not call at. The two alone
 * when the line does not have them (a train off its line); on a ring, the
 * way that passes fewer stops.
 */
fun sectionsAlong(line: LoadLine, from: Int, to: Int): List<Pair<Int, Int>> {
    if (from == to) return emptyList()
    val stops = line.stops
    val direct = listOf(from to to)
    val starts = stops.indices.filter { stops[it] == from }
    val ends = stops.indices.filter { stops[it] == to }
    if (starts.isEmpty() || ends.isEmpty()) return direct
    var start = 0
    var step = 0
    var length = Int.MAX_VALUE
    for (a in starts) for (b in ends) {
        val ahead = b - a
        val ways = if (line.isRing) listOf(ahead, ahead - stops.size, ahead + stops.size) else listOf(ahead)
        for (way in ways) {
            val passed = if (way < 0) -way else way
            if (passed in 1 until length) {
                start = a
                step = if (way < 0) -1 else 1
                length = passed
            }
        }
    }
    if (step == 0) return direct
    val path = (0..length).map { stops[Math.floorMod(start + it * step, stops.size)] }
    return path.zipWithNext().filter { (a, b) -> a != b }
}

/** GameCore's answers this needs, asked on its own thread. */
interface NetworkAnalysisSource {
    /** Train [id]'s line, the station it is at or last left and the one it is bound for; `null` for one not running. */
    fun train(id: Long): TrainPlace?

    /** The trains to call at [station], next or later: number, riders per thousand of capacity, cars. */
    fun arrivals(station: Int): List<TrainLoad>
    fun isClosed(station: Int): Boolean
    fun line(index: Int): LoadLine?
}

data class TrainPlace(val lineIndex: Int, val fromStation: Int, val toStation: Int)

data class TrainLoad(val trainId: Long, val permille: Long, val cars: Int)

/**
 * Reads [NetworkAnalysis] a few questions at a time, so a tick of the game
 * never waits for it. A stretch keeps each train's last reading for an hour
 * of the game: a stretch with a train every ten minutes is then drawn all
 * the time, by the trains of its last hour together, longer trains counting
 * for more.
 */
class NetworkAnalysisReader(private val source: NetworkAnalysisSource) {
    private class Reading(val seconds: Long, val permille: Long, val cars: Int)

    private val seen = HashMap<Pair<Int, Int>, HashMap<Long, Reading>>()
    private var stations: List<Int> = emptyList()
    private var closed = HashSet<Int>()
    private var stationsAsked = 0
    private var trains: List<Long> = emptyList()
    private var trainsAsked = 0
    /** The trains running whose load this round has not read yet. */
    private var unread = HashMap<Long, TrainPlace>()
    private var bound: List<Int> = emptyList()
    private var boundAsked = 0
    private var lastSeconds = Long.MIN_VALUE
    private var restSteps = 0
    private var restingFor: NetworkOverviewLayer? = null
    private var published = NetworkAnalysis()

    /** Another world: nothing known of it. */
    fun clear() {
        seen.clear()
        stations = emptyList()
        closed = HashSet()
        stationsAsked = 0
        startTrains(emptyList())
        lastSeconds = Long.MIN_VALUE
        restSteps = 0
        published = NetworkAnalysis()
    }

    private fun startTrains(ids: List<Long>) {
        trains = ids
        trainsAsked = 0
        unread = HashMap()
        bound = emptyList()
        boundAsked = 0
    }

    /**
     * Goes on reading for [layer] while [mayAsk] says there is time, one
     * question at the least; what there is to draw once a round is done,
     * `null` when nothing changed. [trainIds] are the trains running now,
     * [stationIndices] the stations a passenger may use.
     */
    fun step(
        layer: NetworkOverviewLayer,
        seconds: Long,
        trainIds: () -> List<Long>,
        stationIndices: List<Int>,
        mayAsk: () -> Boolean,
    ): NetworkAnalysis? {
        if (restSteps > 0 && restingFor == layer) {
            restSteps -= 1
            return null
        }
        restSteps = 0
        val next = when (layer) {
            NetworkOverviewLayer.POPULATION -> return null
            NetworkOverviewLayer.COVERAGE -> stepStations(stationIndices, mayAsk)
            NetworkOverviewLayer.PASSENGER_LOAD -> stepTrains(seconds, trainIds, mayAsk)
        } ?: return null
        restSteps = REST_STEPS
        restingFor = layer
        if (next == published) return null
        published = next
        return next
    }

    private fun stepStations(indices: List<Int>, mayAsk: () -> Boolean): NetworkAnalysis? {
        if (stations != indices) {
            stations = indices
            stationsAsked = 0
            closed = HashSet()
        }
        while (stationsAsked < stations.size) {
            val station = stations[stationsAsked]
            if (source.isClosed(station)) closed.add(station)
            stationsAsked += 1
            if (!mayAsk()) break
        }
        if (stationsAsked < stations.size) return null
        val done = closed.toSet()
        stationsAsked = 0
        closed = HashSet()
        return published.copy(closedStations = done)
    }

    private fun stepTrains(seconds: Long, trainIds: () -> List<Long>, mayAsk: () -> Boolean): NetworkAnalysis? {
        // Another day read back, or the clock put back: nothing seen so far is of this hour.
        if (seconds < lastSeconds) seen.clear()
        lastSeconds = seconds
        if (trainsAsked >= trains.size && boundAsked >= bound.size) startTrains(trainIds())
        while (trainsAsked < trains.size) {
            val id = trains[trainsAsked]
            trainsAsked += 1
            val place = source.train(id)
            if (place != null && place.fromStation >= 0 && place.toStation >= 0 && place.fromStation != place.toStation &&
                source.line(place.lineIndex)?.isFreight == false
            ) {
                unread[id] = place
            }
            if (trainsAsked == trains.size) bound = unread.values.map { it.toStation }.distinct()
            if (!mayAsk()) return null
        }
        while (boundAsked < bound.size) {
            val station = bound[boundAsked]
            boundAsked += 1
            // A station's answer has the trains that call there later as well, so most need no question of their own.
            if (unread.values.none { it.toStation == station }) continue
            for (load in source.arrivals(station)) {
                val place = unread.remove(load.trainId) ?: continue
                val line = source.line(place.lineIndex) ?: continue
                for (section in sectionsAlong(line, place.fromStation, place.toStation)) {
                    seen.getOrPut(section) { HashMap() }[load.trainId] =
                        Reading(seconds, load.permille.coerceAtLeast(0), load.cars.coerceAtLeast(1))
                }
            }
            if (boundAsked < bound.size && !mayAsk()) return null
        }
        return published.copy(loads = sections(seconds))
    }

    private fun sections(now: Long): List<SectionLoad> {
        val out = ArrayList<SectionLoad>(seen.size)
        val each = seen.entries.iterator()
        while (each.hasNext()) {
            val (section, readings) = each.next()
            readings.values.removeAll { now - it.seconds > KEPT_SECONDS }
            if (readings.isEmpty()) {
                each.remove()
                continue
            }
            val cars = readings.values.sumOf { it.cars.toLong() }
            val riders = readings.values.sumOf { it.permille * it.cars }
            // Rounded up, so a stretch a little over full is not drawn as just full.
            val permille = (riders + cars - 1) / cars
            out.add(SectionLoad(section.first, section.second, permille))
        }
        // The fullest last, so they lie on top.
        return out.sortedWith(compareBy({ it.permille }, { it.fromStation }, { it.toStation }))
    }

    companion object {
        /** An hour of the game. */
        const val KEPT_SECONDS = 3_600L

        /** How many steps go by between one round and the next: two seconds of the game's ten a second. */
        const val REST_STEPS = 20
    }
}

/** A stretch as drawn, screen dp. */
data class LoadStroke(val startX: Double, val startY: Double, val endX: Double, val endY: Double)

/** The stretch from ([ax], [ay]) to ([bx], [by]) moved [offset] to the left of the way it is ridden, so the two ways lie side by side. */
fun loadStroke(ax: Double, ay: Double, bx: Double, by: Double, offset: Double): LoadStroke {
    val length = hypot(bx - ax, by - ay)
    if (!(length > 0.0)) return LoadStroke(ax, ay, bx, by)
    // y grows southward on the screen, so left of (dx, dy) is (dy, -dx).
    val dx = (by - ay) / length * offset
    val dy = -(bx - ax) / length * offset
    return LoadStroke(ax + dx, ay + dy, bx + dx, by + dy)
}
