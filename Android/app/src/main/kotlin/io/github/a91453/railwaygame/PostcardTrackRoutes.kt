package io.github.a91453.railwaygame

import java.util.PriorityQueue
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

// Decision 2413: which track each line runs on, for the postcard's map of the
// lines where they really run. iOS asks GameCore (`LineMap`, from each line's
// own journey); Android is given the track and the stops but not the way
// between them, so it is found here: the shortest along the track from stop to
// stop. Metres, x east and y south. Pure Kotlin, JVM-testable.

/** A stretch of one piece of track that one line runs along, from [start] to [end] metres along it. */
internal data class PostcardStretch(val line: Long, val piece: Int, val start: Double, val end: Double)

/** Two stops of a line with no way between them on the track. */
internal data class PostcardMissingLeg(val line: Long, val from: Long, val to: Long)

internal class PostcardTrackRoutes private constructor(
    val pieces: List<Piece>,
    /** By line, then piece, then start; no two of one line on one piece touch. */
    val stretches: List<PostcardStretch>,
    val missing: List<PostcardMissingLeg>,
) {
    /** A piece of track, and how far along it each of its points is. */
    class Piece(val points: List<ScreenPoint>) {
        val along = DoubleArray(points.size).also { along ->
            for (i in 1 until points.size) along[i] = along[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        val length: Double get() = along.last()
        private val minX = points.minOf { it.x }
        private val minY = points.minOf { it.y }
        private val maxX = points.maxOf { it.x }
        private val maxY = points.maxOf { it.y }

        /** No point of it is nearer to [point] than this. */
        fun leastDistance(point: ScreenPoint): Double =
            hypot(max(max(minX - point.x, 0.0), point.x - maxX), max(max(minY - point.y, 0.0), point.y - maxY))

        /** How far [point] is from it, and how far along it the nearest place is. */
        fun nearest(point: ScreenPoint): Pair<Double, Double> {
            var least = Double.POSITIVE_INFINITY
            var at = 0.0
            for (i in 1 until points.size) {
                val a = points[i - 1]
                val dx = points[i].x - a.x
                val dy = points[i].y - a.y
                val square = dx * dx + dy * dy
                val t = if (square > 0) (((point.x - a.x) * dx + (point.y - a.y) * dy) / square).coerceIn(0.0, 1.0) else 0.0
                val distance = hypot(point.x - a.x - t * dx, point.y - a.y - t * dy)
                if (distance < least) {
                    least = distance
                    at = along[i - 1] + t * (along[i] - along[i - 1])
                }
            }
            return least to at
        }

        /** Its points from [start] to [end] metres along it. */
        fun points(start: Double, end: Double): List<ScreenPoint> {
            val out = mutableListOf(at(start))
            for (i in points.indices) if (along[i] > start && along[i] < end) out += points[i]
            out += at(end)
            return out
        }

        private fun at(distance: Double): ScreenPoint {
            if (distance <= 0) return points.first()
            if (distance >= length) return points.last()
            var i = 1
            while (along[i] < distance) i += 1
            val span = along[i] - along[i - 1]
            val t = if (span > 0) (distance - along[i - 1]) / span else 0.0
            return ScreenPoint(points[i - 1].x + t * (points[i].x - points[i - 1].x), points[i - 1].y + t * (points[i].y - points[i - 1].y))
        }
    }

    /** A place a train may stand at a station: on [piece], [along] it, at a [cost] in metres. */
    private class Berth(val piece: Int, val along: Double, val cost: Double)

    /** The way of one leg, and the berth it ends at. */
    private class Way(val runs: List<PostcardStretch>, val end: Berth)

    /** The track as a graph: each piece may be run along either way, `2 * piece` from its start and one more from its end. */
    private class Graph(val pieces: List<Piece>) {
        private val startNode = IntArray(pieces.size)
        private val endNode = IntArray(pieces.size)
        private val leaving: List<List<Int>>
        private val cost = DoubleArray(2 * pieces.size)
        private val before = IntArray(2 * pieces.size)
        private val seenIn = IntArray(2 * pieces.size)
        private var search = 0

        /** The pieces an earlier line runs on: it is joined there where the way is as good, so lines on one railway share its track. */
        val used = BooleanArray(pieces.size)

        init {
            val nodes = Nodes()
            for ((i, piece) in pieces.withIndex()) {
                startNode[i] = nodes.at(piece.points.first())
                endNode[i] = nodes.at(piece.points.last())
            }
            val out = List(nodes.count) { mutableListOf<Int>() }
            for (i in pieces.indices) {
                out[startNode[i]] += 2 * i
                out[endNode[i]] += 2 * i + 1
            }
            leaving = out
        }

        private fun cost(piece: Int, metres: Double) = if (used[piece]) metres * SHARED_TRACK else metres

        /** Whether running on to [next] after [run] turns back on itself, as no train does between two stops. */
        private fun turnsBack(run: Int, next: Int): Boolean {
            val a = pieces[run / 2].points.let { if (run % 2 == 0) it[it.size - 2] to it.last() else it[1] to it.first() }
            val b = pieces[next / 2].points.let { if (next % 2 == 0) it.first() to it[1] else it.last() to it[it.size - 2] }
            return (a.second.x - a.first.x) * (b.second.x - b.first.x) + (a.second.y - a.first.y) * (b.second.y - b.first.y) < 0
        }

        /** The cheapest way from one of [from] to one of [to], no dearer than [limit]. */
        fun way(line: Long, from: List<Berth>, to: List<Berth>, limit: Double): Way? {
            search += 1
            var best = limit
            var end: Berth? = null
            // The run before the last piece, and the way that piece is entered.
            var last = NONE
            var entered = NONE
            var start: Berth? = null
            val goals = to.groupBy { it.piece }
            // Both on one piece.
            for (a in from) for (b in goals[a.piece].orEmpty()) {
                val total = a.cost + b.cost + cost(a.piece, abs(a.along - b.along))
                if (total < best) {
                    best = total
                    end = b
                    start = a
                }
            }
            val queue = PriorityQueue<Pair<Double, Int>>(compareBy<Pair<Double, Int>> { it.first }.thenBy { it.second })
            val starts = arrayOfNulls<Berth>(2 * pieces.size)
            fun reach(run: Int, total: Double, by: Int): Boolean {
                if (total >= best || seenIn[run] == search && cost[run] <= total) return false
                seenIn[run] = search
                cost[run] = total
                before[run] = by
                queue += total to run
                return true
            }
            for (a in from) {
                val length = pieces[a.piece].length
                if (reach(2 * a.piece, a.cost + cost(a.piece, length - a.along), NONE)) starts[2 * a.piece] = a
                if (reach(2 * a.piece + 1, a.cost + cost(a.piece, a.along), NONE)) starts[2 * a.piece + 1] = a
            }
            while (queue.isNotEmpty()) {
                val (total, run) = queue.poll() ?: break
                if (total >= best) break
                if (total > cost[run]) continue
                for (next in leaving[if (run % 2 == 0) endNode[run / 2] else startNode[run / 2]]) {
                    if (next / 2 == run / 2) continue
                    val here = total + if (turnsBack(run, next)) TURNING_BACK else 0.0
                    val piece = pieces[next / 2]
                    for (goal in goals[next / 2].orEmpty()) {
                        val whole = here + goal.cost + cost(next / 2, if (next % 2 == 0) goal.along else piece.length - goal.along)
                        if (whole < best) {
                            best = whole
                            end = goal
                            last = run
                            entered = next
                        }
                    }
                    if (reach(next, here + cost(next / 2, piece.length), run)) starts[next] = null
                }
            }
            val goal = end ?: return null
            if (last == NONE) {
                val begun = start ?: return null
                return Way(listOf(stretch(line, goal.piece, begun.along, goal.along)), goal)
            }
            val runs = mutableListOf<PostcardStretch>()
            runs += stretch(line, goal.piece, if (entered % 2 == 0) 0.0 else pieces[goal.piece].length, goal.along)
            var run = last
            while (run != NONE) {
                val length = pieces[run / 2].length
                val first = if (before[run] == NONE) starts[run] else null
                runs += when {
                    first == null -> stretch(line, run / 2, 0.0, length)
                    run % 2 == 0 -> stretch(line, run / 2, first.along, length)
                    else -> stretch(line, run / 2, 0.0, first.along)
                }
                run = before[run]
            }
            return Way(runs, goal)
        }

        private fun stretch(line: Long, piece: Int, a: Double, b: Double) = PostcardStretch(line, piece, min(a, b), max(a, b))
    }

    /** The places where pieces meet: ends within [JOINT] of each other are one. */
    private class Nodes {
        private val byCell = HashMap<Pair<Long, Long>, MutableList<Pair<ScreenPoint, Int>>>()
        var count = 0
            private set

        fun at(point: ScreenPoint): Int {
            val column = floor(point.x / JOINT).toLong()
            val row = floor(point.y / JOINT).toLong()
            for (r in row - 1..row + 1) for (c in column - 1..column + 1) {
                byCell[c to r]?.firstOrNull { (at, _) -> hypot(at.x - point.x, at.y - point.y) <= JOINT }?.let { return it.second }
            }
            byCell.getOrPut(column to row) { mutableListOf() } += point to count
            count += 1
            return count - 1
        }
    }

    companion object {
        private const val NONE = -1

        /** Two pieces' ends this near are joined, metres: a map's rounding apart, and less than two tracks side by side. */
        private const val JOINT = 0.5

        /** The farthest a station may be from its track, metres. */
        private const val STATION_REACH = 400.0

        /** Its other platforms are no farther from it than this past the nearest, metres. */
        private const val PLATFORMS = 60.0

        /** What going on from another platform than the one arrived at counts as, metres. */
        private const val OTHER_PLATFORM = 200.0

        /** What running back the way it came counts as, metres: only where there is no other way. */
        private const val TURNING_BACK = 5_000.0

        /** What a metre of track another line runs on already counts as. */
        private const val SHARED_TRACK = 0.98

        /** A way longer than this, for stops [straight] metres apart, is no line's: the track between them is not all there. */
        private fun longestWay(straight: Double) = 4 * straight + 10_000

        /**
         * The ways of [lines] along [tracks] (x, y pairs, metres), each from
         * stop to stop, the lines in the order of their IDs whatever order they
         * are given in. A line with fewer than two stops has none.
         */
        fun of(tracks: List<DoubleArray>, stations: List<PostcardSchematicInput.Station>, lines: List<PostcardSchematicInput.Line>): PostcardTrackRoutes {
            val pieces = tracks.mapNotNull(::piece)
            val graph = Graph(pieces)
            val places = stations.filter { it.x.isFinite() && it.y.isFinite() }.associate { it.id to ScreenPoint(it.x, it.y) }
            val berths = HashMap<Long, List<Berth>>()
            fun berthsAt(station: Long) = berths.getOrPut(station) { berths(places.getValue(station), pieces) }

            val stretches = mutableListOf<PostcardStretch>()
            val missing = mutableListOf<PostcardMissingLeg>()
            for (line in lines.sortedBy { it.id }) {
                val stops = line.stops.filter { it in places }.let { stops -> stops.filterIndexed { i, stop -> i == 0 || stop != stops[i - 1] } }
                val round = if (line.isRing && stops.size > 2 && stops.first() != stops.last()) stops + stops.first() else stops
                val runs = mutableListOf<PostcardStretch>()
                var arrived: Berth? = null
                for ((from, to) in round.zipWithNext()) {
                    val here = arrived
                    val leaving = if (here == null) {
                        berthsAt(from)
                    } else {
                        listOf(Berth(here.piece, here.along, 0.0)) +
                            berthsAt(from).filter { it.piece != here.piece }.map { Berth(it.piece, it.along, it.cost + OTHER_PLATFORM) }
                    }
                    val a = places.getValue(from)
                    val b = places.getValue(to)
                    val way = graph.way(line.id, leaving, berthsAt(to), longestWay(hypot(b.x - a.x, b.y - a.y)))
                    if (way == null) missing += PostcardMissingLeg(line.id, from, to) else runs += way.runs
                    arrived = way?.end
                }
                val joined = joined(runs)
                for (run in joined) graph.used[run.piece] = true
                stretches += joined
            }
            return PostcardTrackRoutes(pieces, stretches, missing)
        }

        /** `null` for one with no length. */
        private fun piece(track: DoubleArray): Piece? {
            val points = mutableListOf<ScreenPoint>()
            for (i in 0 until track.size - 1 step 2) {
                val point = ScreenPoint(track[i], track[i + 1])
                if (point.x.isFinite() && point.y.isFinite() && point != points.lastOrNull()) points += point
            }
            return if (points.size < 2) null else Piece(points)
        }

        /** Where a train may stand at a station at [place], the nearest track first. */
        private fun berths(place: ScreenPoint, pieces: List<Piece>): List<Berth> {
            val near = pieces.indices.filter { pieces[it].leastDistance(place) <= STATION_REACH }
                .map { it to pieces[it].nearest(place) }.filter { it.second.first <= STATION_REACH }
            val least = near.minOfOrNull { it.second.first } ?: return emptyList()
            return near.filter { it.second.first <= least + PLATFORMS }
                .map { (piece, at) -> Berth(piece, at.second, at.first - least) }.sortedWith(compareBy({ it.cost }, { it.piece }))
        }

        /** One line's [runs] with those that meet or overlap made one. */
        private fun joined(runs: List<PostcardStretch>): List<PostcardStretch> {
            val out = mutableListOf<PostcardStretch>()
            for (run in runs.filter { it.end > it.start }.sortedWith(compareBy({ it.piece }, { it.start }, { it.end }))) {
                val last = out.lastOrNull()
                if (last != null && last.piece == run.piece && run.start <= last.end + JOINT) {
                    out[out.size - 1] = last.copy(end = max(last.end, run.end))
                } else {
                    out += run
                }
            }
            return out
        }
    }
}
