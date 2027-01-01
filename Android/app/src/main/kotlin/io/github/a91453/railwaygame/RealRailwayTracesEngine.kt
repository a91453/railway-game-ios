package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineAcquisitionEngine.Carried
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry.Path
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry.Snap
import io.github.a91453.railwaygame.RealLineAcquisitionGeometry.Traces
import java.util.PriorityQueue
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.CatalogWorldVector as Vector

private operator fun Vector.plus(b: Vector) = Vector(x + b.x, y + b.y)
private operator fun Vector.minus(b: Vector) = Vector(x - b.x, y - b.y)
private operator fun Vector.times(k: Double) = Vector(x * k, y * k)
private fun Vector.dot(b: Vector) = x * b.x + y * b.y
private val Vector.length get() = kotlin.math.sqrt(x * x + y * y)

/** A line drawn in the world's plan, and its box for finding the lines near a point quickly. */
private class Drawn(val system: String, val path: Path) {
    val minX = path.points.minOf { it.x }
    val maxX = path.points.maxOf { it.x }
    val minY = path.points.minOf { it.y }
    val maxY = path.points.maxOf { it.y }

    /** Its drawing ends where it began: a ring, such as the Kaohsiung light rail (decision 2540). */
    val closes = path.points.size > 2 && (path.points.last() - path.points.first()).length <= METRE

    fun isNear(p: Vector, reach: Double) = p.x >= minX - reach && p.x <= maxX + reach && p.y >= minY - reach && p.y <= maxY + reach

    /** The place nearest [p] within [reach]: how far along, and how far off. */
    fun nearest(p: Vector, reach: Double): Pair<Double, Double>? {
        if (!isNear(p, reach)) return null
        var along = 0.0
        var best = reach
        var found = false
        val points = path.points
        for (i in 0 until points.lastIndex) {
            val a = points[i]
            val b = points[i + 1]
            if (p.x < min(a.x, b.x) - reach || p.x > max(a.x, b.x) + reach || p.y < min(a.y, b.y) - reach || p.y > max(a.y, b.y) + reach) continue
            val way = b - a
            val squared = way.dot(way)
            val t = if (squared > 0) ((p - a).dot(way) / squared).coerceIn(0.0, 1.0) else 0.0
            val away = (a + way * t - p).length
            if (away > best) continue
            best = away
            along = path.distances[i] + t * (path.distances[i + 1] - path.distances[i])
            found = true
        }
        return if (found) along to best else null
    }
}

/**
 * The real lines as a network to follow (`RealRailwayTraces`, decision 213): each line in world
 * units, and where a line's end meets another line of its system within 60 m.
 */
internal class RealRailwayTracesEngine(railways: RealRailwayData, frame: CatalogWorldFrame, bounds: CatalogWorldBounds) : Traces {
    private data class Place(val line: Int, val along: Double)

    private val lines: List<Drawn> = railways.lines.mapNotNull { line ->
        val path = Path(line.points.map { frame.worldPosition(it.latitude, it.longitude) })
        if (path.points.size < 2) null else Drawn(line.system, path)
    }.filter {
        it.maxX >= -MARGIN && it.minX <= bounds.width + MARGIN && it.maxY >= -MARGIN && it.minY <= bounds.height + MARGIN
    }

    private val groups: IntArray
    private val stops = ArrayList<Place>()
    private val index = HashMap<Place, Int>()
    private val byLine: List<List<Int>>
    private val links = HashMap<Int, MutableList<Pair<Int, Double>>>()

    init {
        fun number(place: Place) = index.getOrPut(place) { stops.size.also { stops += place } }
        val parent = IntArray(lines.size) { it }
        fun root(i: Int): Int {
            var at = i
            while (parent[at] != at) at = parent[at]
            return at
        }
        val joined = ArrayList<Triple<Place, Place, Double>>()
        for ((i, line) in lines.withIndex()) for (along in listOf(0.0, line.path.length)) {
            number(Place(i, along))
            val end = line.path.point(along)
            var best: Triple<Place, Place, Double>? = null
            for ((j, other) in lines.withIndex()) {
                if (j == i || other.system != line.system) continue
                val (at, gap) = other.nearest(end, JOIN_REACH) ?: continue
                if (best == null || gap < best.third) best = Triple(Place(i, along), Place(j, at), gap)
            }
            best?.let { joined += it }
        }
        for ((a, b, gap) in joined) {
            val from = number(a)
            val to = number(b)
            links.getOrPut(from) { mutableListOf() } += to to gap
            links.getOrPut(to) { mutableListOf() } += from to gap
            val one = root(a.line)
            val two = root(b.line)
            if (one != two) parent[max(one, two)] = min(one, two)
        }
        groups = IntArray(lines.size) { root(it) }
        byLine = lines.indices.map { line -> stops.indices.filter { stops[it].line == line }.sortedBy { stops[it].along } }
    }

    /** The place nearest [point] on each line that comes within [reach], nearest first; [groupOf]: on lines joined to that one. */
    override fun snaps(point: Vector, reach: Double, system: String?, groupOf: Int?, only: Int?): List<Snap> =
        lines.indices.mapNotNull { i ->
            if ((system != null && lines[i].system != system) || (groupOf != null && groups[i] != groups[groupOf]) || (only != null && i != only)) return@mapNotNull null
            lines[i].nearest(point, reach)?.let { (along, away) -> Snap(i, along, away) }
        }.sortedBy { it.distance }

    /** The shortest way along the lines and across the links between them; `null` where none joins the two. */
    override fun path(a: Snap, b: Snap): List<Vector>? {
        val places = ArrayList(stops)
        fun number(place: Place): Int = index[place]
            ?: (stops.size until places.size).firstOrNull { places[it] == place } ?: places.size.also { places += place }
        val from = number(Place(a.line, a.along))
        val to = number(Place(b.line, b.along))
        val alongLine = setOf(a.line, b.line).associateWith { line ->
            (byLine[line] + (stops.size until places.size).filter { places[it].line == line }).sortedBy { places[it].along }
        }
        val distance = DoubleArray(places.size) { Double.POSITIVE_INFINITY }
        val previous = IntArray(places.size) { -1 }
        val done = BooleanArray(places.size)
        // The nearest first, the lower number of two as near.
        val heap = PriorityQueue<Pair<Double, Int>>(compareBy({ it.first }, { it.second }))
        distance[from] = 0.0
        heap += 0.0 to from
        while (true) {
            val (reached, here) = heap.poll() ?: break
            if (done[here] || reached != distance[here]) continue
            if (here == to) break
            done[here] = true
            fun step(next: Int, cost: Double) {
                if (reached + cost >= distance[next]) return
                distance[next] = reached + cost
                previous[next] = here
                heap += distance[next] to next
            }
            val order = alongLine[places[here].line] ?: byLine[places[here].line]
            val at = order.indexOf(here)
            for (next in listOf(at - 1, at + 1)) order.getOrNull(next)?.let { step(it, kotlin.math.abs(places[it].along - places[here].along)) }
            // A closed line's two ends are one place.
            if (lines[places[here].line].closes && order.size > 1 && (at == 0 || at == order.lastIndex)) step(if (at == 0) order.last() else order.first(), 0.0)
            links[here]?.forEach { (next, gap) -> step(next, gap) }
        }
        if (distance[to].isInfinite()) return null
        val route = generateSequence(to) { previous[it].takeIf { before -> before >= 0 } }.toList().asReversed()
        val points = ArrayList<Vector>()
        points += lines[a.line].path.point(a.along)
        for ((p, q) in route.map(places::get).zipWithNext()) {
            val line = lines[q.line].path
            if (p.line != q.line) {
                points += line.point(q.along)
                continue
            }
            val low = min(p.along, q.along)
            val high = max(p.along, q.along)
            // Across a closed line's join, not along all of it.
            if (lines[p.line].closes && low == 0.0 && high == line.length) {
                points += line.point(q.along)
                continue
            }
            val between = listOf(line.point(low)) + line.points.indices.filter { line.distances[it] > low && line.distances[it] < high }.map(line.points::get) +
                line.point(high)
            points += if (p.along <= q.along) between else between.asReversed()
        }
        return points
    }

    private companion object {
        /** How far a line's end may stand from another and still join it. */
        const val JOIN_REACH = 60 * METRE

        /** How far past the world's edge the lines are kept, so one that leaves the map and comes back stays one. */
        const val MARGIN = 2_000 * METRE
    }
}

/** Where a real line is on a bridge or in a tunnel along a way (`RealRailStructures.stretches`, decision 279). */
internal class RealRailStructuresEngine(structures: List<RealRailwayData.Structure>, system: String, frame: CatalogWorldFrame) {
    private val structures = structures.filter { it.system == system }.map { structure ->
        structure.tunnel to structure.points.map { frame.worldPosition(it.latitude, it.longitude) }
    }

    fun stretches(way: Path, reach: Double = REACH): List<Carried> {
        val whole = Drawn("", way)
        val found = ArrayList<Carried>()
        for ((tunnel, points) in structures) {
            val near = points.zipWithNext().any { (a, b) ->
                min(a.x, b.x) <= whole.maxX + reach && whole.minX - reach <= max(a.x, b.x) &&
                    min(a.y, b.y) <= whole.maxY + reach && whole.minY - reach <= max(a.y, b.y)
            }
            if (!near) continue
            val samples = arrayListOf(points.first())
            for ((a, b) in points.zipWithNext()) {
                val steps = max(1, ceil((b - a).length / SAMPLE).toInt())
                for (step in 1..steps) samples += a + (b - a) * (step.toDouble() / steps)
            }
            val run = ArrayList<Double>()
            var length = 0.0
            var first = 0
            fun close(last: Int) {
                if (run.size >= 2) {
                    val start = run.min()
                    val end = run.max()
                    val isWhole = first == 0 && last == samples.lastIndex
                    if (end - start >= ALONG_SHARE * length && (isWhole || end - start >= SHORTEST_PART)) found += Carried(start, end, tunnel)
                }
                run.clear()
                length = 0.0
            }
            for ((i, sample) in samples.withIndex()) {
                val nearest = whole.nearest(sample, reach)
                if (nearest == null) {
                    close(i - 1)
                    continue
                }
                if (run.isEmpty()) first = i else length += (sample - samples[i - 1]).length
                run += nearest.first
            }
            close(samples.lastIndex)
        }
        return listOf(false, true).flatMap { tunnel ->
            val merged = ArrayList<Carried>()
            for (stretch in found.filter { it.tunnel == tunnel }.sortedBy { it.start }) {
                val last = merged.lastOrNull()
                if (last != null && stretch.start <= last.end) merged[merged.lastIndex] = last.copy(end = max(last.end, stretch.end)) else merged += stretch
            }
            merged
        }.sortedBy { it.start }
    }

    companion object {
        /** How far a structure may lie from the way: the other track of a double line, and the metres a centre line strays. */
        const val REACH = 20 * METRE
        private const val SAMPLE = 16 * METRE

        /** Less of its length along the way than this, and it crosses it. */
        private const val ALONG_SHARE = 0.8

        /** How long a run that is only part of its structure must be. */
        private const val SHORTEST_PART = 64 * METRE
    }
}
