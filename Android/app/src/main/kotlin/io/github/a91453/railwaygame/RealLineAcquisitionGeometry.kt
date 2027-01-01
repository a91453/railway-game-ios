package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CatalogWorldVector as Vector
import io.github.a91453.railwaygame.RealLineAcquisitionEngine.METRE
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

internal object RealLineAcquisitionGeometry {
    internal const val CROSSING_REACH = 9 * METRE
    private const val RUN_ON = 260 * METRE
    private operator fun Vector.plus(b: Vector) = Vector(x + b.x, y + b.y)
    private operator fun Vector.minus(b: Vector) = Vector(x - b.x, y - b.y)
    private operator fun Vector.times(scale: Double) = Vector(x * scale, y * scale)
    private fun Vector.dot(b: Vector) = x * b.x + y * b.y
    private val Vector.length get() = sqrt(dot(this))
    private val Vector.unit get() = length.let { if (it > 0) Vector(x / it, y / it) else this }

    fun merged(
        from: WorldCoordinate, first: TrackClearanceCurve, middle: WorldCoordinate, second: TrackClearanceCurve, to: WorldCoordinate,
    ): TrackClearanceCurve? {
        if (first !is TrackClearanceCurve.Cubic || second !is TrackClearanceCurve.Cubic) return null
        val one = TrackGeometry.of(from, middle, first) ?: return null
        val other = TrackGeometry.of(middle, to, second) ?: return null
        val length = (one.length + other.length).toDouble()
        if (length > 960 * METRE) return null
        val a = from.plan.vector
        val d = to.plan.vector
        val handle = length / 3
        val curve = TrackClearanceCurve.Cubic((a + (first.control1.vector - a).unit * handle).plan,
            (d - (d - second.control2.vector).unit * handle).plan)
        val whole = TrackGeometry.of(from, to, curve) ?: return null
        val path = Path(whole.points.map { it.plan.vector })
        if ((one.points + other.points).any { path.nearest(it.plan.vector).away > 0.25 * METRE }) return null
        val level = from.z + (to.z - from.z) * (one.length / length)
        return curve.takeIf { abs(level - middle.z) <= 0.25 * METRE }
    }

    fun diagonals(main: TrackPlan, second: TrackPlan, piece: Int, span: ClosedRange<Double>): List<RealLineAcquisitionBuild.Piece>? {
        data class Corner(val ref: RealLineAcquisitionBuild.NodeAt, val node: Node)
        data class Cut(val from: Corner, val to: Corner, val out: Vector, val before: Vector, val after: Vector, val back: Vector) {
            val middle get() = (before + after) * 0.5
        }
        val low = span.start
        val high = span.endInclusive
        val handle = (high - low) / 3
        fun corner(plan: TrackPlan, id: Int, at: Double) = plan.index(at)?.let { Corner(RealLineAcquisitionBuild.NodeAt(id, it), plan.nodes[it]) }
        fun cut(from: Corner, to: Corner): Cut {
            val a = from.node.point.vector
            val d = to.node.point.vector
            val b = a + from.node.direction * handle
            val c = d - to.node.direction * handle
            val ab = (a + b) * 0.5
            val bc = (b + c) * 0.5
            val cd = (c + d) * 0.5
            return Cut(from, to, ab, (ab + bc) * 0.5, (bc + cd) * 0.5, cd)
        }
        val one = cut(corner(main, 0, low) ?: return null, corner(second, piece, high) ?: return null)
        val other = cut(corner(second, piece, low) ?: return null, corner(main, 0, high) ?: return null)
        val center = ((one.middle + other.middle) * 0.5).plan
        val z = listOf(one, other).sumOf { it.from.node.height + it.to.node.height } / 4
        fun Node.coordinate() = WorldCoordinate(point.x, point.y, height)
        return listOf(one, other).mapIndexed { index, cut ->
            val moved = center.vector - cut.middle
            val nodes = listOf(cut.from.node.coordinate(), WorldCoordinate(center.x, center.y, z), cut.to.node.coordinate())
            val curves = listOf(TrackClearanceCurve.Cubic(cut.out.plan, (cut.before + moved).plan),
                TrackClearanceCurve.Cubic((cut.after + moved).plan, cut.back.plan))
            val ground = curves.indices.flatMap { i ->
                listOf(nodes[i].plan, nodes[i + 1].plan) +
                    TrackGeometry.of(nodes[i], nodes[i + 1], curves[i])?.let(RealLineAcquisitionLaying::groundCover).orEmpty()
            }
            RealLineAcquisitionBuild.Piece(nodes, curves, listOf(low, (low + high) / 2, high),
                TrackProfileStructure.AUTOMATIC, true, ground, cut.from.ref, cut.to.ref, crossings = listOf(1).takeIf { index == 1 })
        }
    }

    data class Near(val along: Double, val away: Double)

    class Path(input: List<Vector>) {
        val points = buildList<Vector> {
            for (p in input) if (isEmpty() || (last() - p).length >= 0.64) add(p)
        }
        val distances = points.zipWithNext { a, b -> (b - a).length }.runningFold(0.0, Double::plus)
        val length = distances.last()

        fun point(at: Double): Vector {
            val d = at.coerceIn(0.0, length)
            val result = distances.binarySearch(d)
            val i = if (result >= 0) result else -result - 2
            if (i >= points.lastIndex) return points.last()
            val t = (d - distances[i]) / (distances[i + 1] - distances[i])
            return points[i] + (points[i + 1] - points[i]) * t
        }

        fun tangent(at: Double) = (point(at + 25 * METRE) - point(at - 25 * METRE)).unit

        fun nearest(p: Vector, segments: Iterable<Int> = 0 until points.lastIndex): Near {
            var best = Near(0.0, Double.POSITIVE_INFINITY)
            for (i in segments) {
                val a = points[i]
                val delta = points[i + 1] - a
                val t = ((p - a).dot(delta) / delta.dot(delta)).coerceIn(0.0, 1.0)
                val away = (a + delta * t - p).length
                if (away < best.away) best = Near(distances[i] + t * (distances[i + 1] - distances[i]), away)
            }
            return best
        }

        fun smoothed(): Path {
            val count = maxOf(2, (length / (5 * METRE)).roundToInt())
            val samples = (0..count).map { point(length * it / count) }
            return Path(samples.indices.map { i ->
                val window = minOf(3, i, count - i)
                var sum = Vector(0.0, 0.0)
                for (j in i - window..i + window) sum += samples[j]
                sum * (1.0 / (2 * window + 1))
            })
        }

        fun drawnWay(ring: Boolean): Path? {
            if (points.isEmpty()) return null
            val traced = smoothed()
            if (traced.length <= 2 * RUN_ON) return null
            if (ring) return traced
            val start = traced.points.first() - traced.tangent(0.0) * RUN_ON
            val end = traced.points.last() + traced.tangent(traced.length) * RUN_ON
            return Path(listOf(start) + traced.points + end)
        }
    }

    // Keep segment order within each cell so equal-distance projections pick the first segment.
    private class Grid(path: Path, reach: Double) {
        private val cells = mutableMapOf<Pair<Int, Int>, MutableList<Int>>()
        private fun cell(d: Double) = floor(d / (256 * METRE)).toInt()
        init {
            for (i in 0 until path.points.lastIndex) {
                val a = path.points[i]
                val b = path.points[i + 1]
                for (x in cell(minOf(a.x, b.x) - reach)..cell(maxOf(a.x, b.x) + reach)) {
                    for (y in cell(minOf(a.y, b.y) - reach)..cell(maxOf(a.y, b.y) + reach)) {
                        cells.getOrPut(x to y) { mutableListOf() }.add(i)
                    }
                }
            }
        }
        operator fun get(p: Vector) = cells[cell(p.x) to cell(p.y)]
    }

    data class Lane(
        val beside: String, val offset: Double, val turnCosine: Double = 0.8, val sharesIslands: Boolean = false,
        val shared: OverseasMapsEngine.RealLineLane.Shared? = null,
    )
    data class Island(val along: Double, val offset: Double)

    fun laneIsland(theirs: ClosedRange<Double>, own: ClosedRange<Double>, side: Double): Double {
        val past = if (side < 0) -theirs.start else theirs.endInclusive
        val toward = if (side < 0) own.endInclusive else -own.start
        return side * (past + 11 * METRE + toward)
    }

    /** [shared] is where along [other] the stations of the lane's shared stretch are (decision 2305). */
    fun keptInLane(
        way: Path, other: Path, lane: Lane, offset: Double, islands: List<Island>, platform: Double,
        shared: ClosedRange<Double>? = null,
    ): Path {
        val reach = 40 * METRE
        val grid = Grid(other, 2 * reach)
        val count = maxOf(2, (way.length / (5 * METRE)).roundToInt())
        fun blend(value: Double): Double {
            val t = value.coerceIn(0.0, 1.0)
            return 1 - t * t * (3 - 2 * t)
        }
        return Path((0..count).map { step ->
            val along = way.length * step / count
            val point = way.point(along)
            val near = other.nearest(point, grid[point] ?: return@map point)
            if (near.away >= 2 * reach) return@map point
            val tangent = other.tangent(near.along)
            if (abs(way.tangent(along).dot(tangent)) <= lane.turnCosine) return@map point
            val on = other.point(near.along)
            val normal = Vector(-tangent.y, tangent.x)
            val side = (point - on).dot(normal)
            val stretch = lane.shared
            val from = shared?.let { ends -> islands.firstOrNull { abs(it.along - ends.start) < 1 } }
            val to = shared?.let { ends -> islands.firstOrNull { abs(it.along - ends.endInclusive) < 1 } }
            if (shared != null && stretch != null && from != null && to != null) {
                fun eased(place: Double, low: Double, high: Double): Double {
                    val t = min(max((place - low) / (high - low), 0.0), 1.0)
                    return t * t * (3 - 2 * t)
                }
                fun passed(part: OverseasMapsEngine.RealLineLane.Stretch) =
                    eased(near.along, shared.endInclusive - part.begins * METRE, shared.endInclusive - part.ends * METRE)
                val closes = shared.start + platform
                val held = from.offset * (1 - eased(near.along, closes, closes + stretch.closes * METRE) + passed(stretch.opens)) +
                    (to.offset - from.offset) * passed(stretch.returns)
                val isShort = near.along < shared.start - platform
                val off = if (!isShort) held - side else if (offset > 0) max(0.0, held - side) else min(0.0, held - side)
                return@map point + normal * (off * (1 - eased(near.away, reach, 2 * reach)))
            }
            val north = lane.beside == "jrwest:A" && offset < 0 &&
                (near.along < 5200 * METRE || near.along > 30210 * METRE)
            val target = if (north) -offset else offset
            val short = if (target > 0) maxOf(0.0, target - side) else minOf(0.0, target - side)
            val share = blend((near.away - reach) / reach)
            val moved = if (short == 0.0) point else point + normal * (short * share)
            val island = islands.minByOrNull { abs(it.along - near.along) } ?: return@map moved
            val islandShare = blend((abs(near.along - island.along) - platform) / (200 * METRE)) * share
            val laneSide = (moved - on).dot(normal)
            val sign = if (offset > 0) 1 else -1
            if (islandShare > 0 && laneSide * sign > abs(island.offset)) {
                moved + normal * ((island.offset - laneSide) * islandShare)
            } else moved
        }).smoothed()
    }

    fun ontoPlatformTrack(drawn: Path, atStart: Boolean, west: Vector, east: Vector, straight: Double): Path {
        val middle = (west + east) * 0.5
        val toEnd = if (atStart) drawn.tangent(0.0) * -1.0 else drawn.tangent(drawn.length)
        val along = (east - west).unit
        val way = if (along.dot(toEnd) >= 0) along else along * -1.0
        val at = drawn.nearest(middle).along
        fun curve(a: Vector, aWay: Vector, b: Vector, bWay: Vector): List<Vector> {
            val handle = (b - a).length / 3
            val c1 = a + aWay * handle
            val c2 = b - bWay * handle
            return (1..16).map {
                val t = it / 16.0
                val u = 1 - t
                a * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + b * (t * t * t)
            }
        }
        val out = middle - way * straight
        val blend = 700 * METRE
        if (atStart) {
            val leaves = minOf(drawn.length, at + straight + blend)
            val kept = drawn.points.filterIndexed { i, _ -> drawn.distances[i] > leaves + METRE }
            return Path(listOf(middle, out) + curve(out, way * -1.0, drawn.point(leaves), drawn.tangent(leaves)) + kept)
        }
        val leaves = maxOf(0.0, at - straight - blend)
        val kept = drawn.points.filterIndexed { i, _ -> drawn.distances[i] < leaves - METRE }
        return Path(kept + drawn.point(leaves) + curve(drawn.point(leaves), drawn.tangent(leaves), out, way) + middle)
    }

    data class Edge(val geometry: TrackGeometry, val spans: List<TrackSectionSpan>)
    data class Level(val along: Double, val from: Double, val to: Double)

    fun isInTunnel(edge: Edge, distance: Long): Boolean {
        val within = (CROSSING_REACH + 4 * METRE).toLong()
        return edge.spans.any {
            it.kind == TrackSectionKind.TUNNEL && (it.start == 0L || it.start + within <= distance) &&
                (it.end >= edge.geometry.length || distance + within <= it.end) && distance in it.start..it.end
        }
    }

    /** Decision 2386: a track on the path's right only within [right] of it: the second track is on its left. */
    fun crossingLevels(
        network: List<Edge>, path: Path, height: (Double) -> Double, ground: ((Vector) -> Double)? = null,
        right: Double = CROSSING_REACH,
    ): List<Level> {
        val keep = TrackProfileStructure.OVERHEAD_CLEARANCE + 2 * METRE
        val compact = TrackProfileStructure.COMPACT_CLEARANCE + 2 * METRE
        val highest = 56 * METRE
        val found = sortedMapOf<Int, Level>()
        val whole = mutableSetOf<Int>()
        val grid = Grid(path, CROSSING_REACH)
        for (edge in network) {
            for (d in 0L..edge.geometry.length step 256L) {
                val p = edge.geometry.location(d).position
                val v = Vector(p.x.toDouble(), p.y.toDouble())
                val near = path.nearest(v, grid[v] ?: continue)
                val at = near.along
                if (near.away > CROSSING_REACH || at <= 0 || at >= path.length) continue
                if (near.away > right && (v - path.point(at)).dot(path.tangent(at).normal) > 0) continue
                val other = p.z.toDouble()
                val above = height(at) >= other
                val metre = (at / METRE).roundToInt()
                if (ground != null && isInTunnel(edge, d)) {
                    val roof = ground(path.point(at)) - 13 * METRE
                    if (height(at) <= roof && (if (above) other + compact else other - compact) <= roof) {
                        if (metre !in whole) found[metre] = if (above) Level(at, other + compact, roof)
                        else Level(at, other - compact - highest, other - compact)
                        continue
                    }
                }
                whole.add(metre)
                found[metre] = if (above) Level(at, other + keep, other + keep + highest)
                else Level(at, other - keep - highest, other - keep)
            }
        }
        return found.values.toList()
    }

    data class GradeLimit(val range: ClosedRange<Double>, val share: Double)

    fun steeperThan(grade: Double, distances: List<Double>, edges: List<TrackGeometry?>) =
        edges.mapIndexedNotNull { i, edge ->
            val steepest = edge?.steepestGrade ?: return@mapIndexedNotNull null
            val along = distances[i + 1] - distances[i]
            if (steepest.run <= 0 || abs(steepest.rise.toDouble()) <= grade * steepest.run || along <= 0) return@mapIndexedNotNull null
            val share = maxOf(0.5, (grade * edge.length - 1) / (grade * along))
            GradeLimit(distances[i]..distances[i + 1], minOf(share, 1 - 1 / (grade * along)))
        }

    fun offset(path: Path, span: RealLineAcquisitionStations.Span, startBase: Double? = null, endBase: Double? = null): Path {
        val start = span.range.start
        val end = span.range.endInclusive
        val base = if (span.loop.second) -5 * METRE else 0.0
        val count = maxOf(8, ((end - start) / (10 * METRE)).roundToInt())
        return Path((0..count).map {
            val distance = start + (end - start) * it / count
            val edge = when {
                span.open > 0 -> distance - start
                span.open < 0 -> end - distance
                else -> minOf(distance - start, end - distance)
            }
            val t = (edge / span.ramp).coerceIn(0.0, 1.0)
            val smooth = t * t * (3 - 2 * t)
            val from = when {
                span.open != 0 -> base
                endBase != null -> if (end - distance < distance - start) endBase else base
                startBase != null && distance - start < end - distance -> startBase
                else -> base
            }
            val tangent = path.tangent(distance)
            path.point(distance) + Vector(-tangent.y, tangent.x) * (from + (base + span.loop.offset - from) * smooth)
        })
    }

    fun dryStop(path: Path, middle: Double, system: String, wet: (Vector) -> Boolean): CatalogPlanPoint {
        val at = path.point(middle)
        if (!wet(at)) return at.plan
        for (step in 1..6) for (side in listOf(-1, 1)) {
            val moved = path.point(middle + side * step * 8 * METRE)
            if (!wet(moved)) return moved.plan
        }
        if (system == "keihan") {
            val tangent = path.tangent(middle)
            for (step in 1..6) for (side in listOf(-1, 1)) {
                val bank = at + Vector(-tangent.y, tangent.x) * (side * step * 8 * METRE)
                if (!wet(bank)) return bank.plan
            }
        }
        return at.plan
    }

    fun samples(paths: List<Path>) = buildList {
        val step = 32 * METRE
        val side = 16 * METRE
        for (path in paths) {
            if (path.points.isEmpty()) continue
            for (d in (0..(path.length / step).toInt()).map { it * step } + path.length) {
                val p = path.point(d)
                for (x in listOf(-side, side)) for (y in listOf(-side, side)) add((p + Vector(x, y)).plan)
            }
        }
    }

    fun <T> endsWithoutDoublingBack(
        nearest: Pair<T, T>, firsts: List<T>, lasts: List<T>, length: (T, T) -> Double?,
    ): Pair<T, T> {
        if (firsts.size <= 1 && lasts.size <= 1) return nearest
        var best = nearest
        var distance = length(nearest.first, nearest.second) ?: return nearest
        for (a in firsts) for (b in lasts) {
            if (a == nearest.first && b == nearest.second) continue
            val way = length(a, b) ?: continue
            if (way < distance - METRE) {
                best = a to b
                distance = way
            }
        }
        return best
    }

    fun extended(path: Path, from: Double, to: Double): Path = Path(
        listOf(path.points.first() - path.tangent(0.0) * from) + path.points + (path.points.last() + path.tangent(path.length) * to),
    )

    interface Rise {
        fun node(at: Double): Long
        fun height(at: Double): Double = node(at).toDouble()
        fun fits(a: Double, b: Double): Boolean
        fun allowsNode(at: Double): Boolean
        fun allowsDeepNode(at: Double): Boolean
    }

    class LevelRise(private val height: Long) : Rise {
        override fun node(at: Double) = height
        override fun fits(a: Double, b: Double) = true
        override fun allowsNode(at: Double) = true
        override fun allowsDeepNode(at: Double) = true
    }

    private val CatalogPlanPoint.vector get() = Vector(x.toDouble(), y.toDouble())
    private val Vector.normal get() = Vector(-y, x)
    data class Node(val point: CatalogPlanPoint, val direction: Vector, val height: Long)
    private data class Cubic(val a: Vector, val b: Vector, val c: Vector, val d: Vector) {
        fun point(t: Double): Vector {
            val u = 1 - t
            return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
        }
        fun stray(main: List<Vector>, offset: Double): Double {
            var farthest = 0.0
            for (i in 1..15) {
                val p = point(i / 16.0)
                var nearest = Double.POSITIVE_INFINITY
                for (index in 0 until main.lastIndex) {
                    val start = main[index]
                    val delta = main[index + 1] - start
                    val sq = delta.dot(delta)
                    val t = if (sq > 0) ((p - start).dot(delta) / sq).coerceIn(0.0, 1.0) else 0.0
                    nearest = minOf(nearest, (p - (start + delta * t)).length)
                }
                farthest = maxOf(farthest, abs(nearest - offset))
            }
            return farthest
        }
    }

    private fun curve(a: Node, b: Node, first: Double, last: Double) = TrackClearanceCurve.Cubic(
        (a.point.vector + a.direction * first).plan, (b.point.vector - b.direction * last).plan,
    )

    data class TrackPlan(val nodes: List<Node>, val distances: List<Double>, val curves: List<TrackClearanceCurve.Cubic>) {
        fun index(at: Double) = distances.indexOfFirst { abs(it - at) < 1 }.takeIf { it >= 0 }

        /** [slopes], how fast the offset grows at each node where a ramp has nodes along it (decision 2305); none, along this track's way. */
        fun beside(indices: List<Int>, offsets: List<Double>, following: Boolean, slopes: List<Double> = emptyList()): TrackPlan {
            val ds = indices.map { distances[it] }
            val shifted = indices.mapIndexed { i, index ->
                val n = nodes[index]
                val dir = n.direction.unit
                val slope = if (slopes.isEmpty()) 0.0 else slopes[i]
                Node((n.point.vector + dir.normal * offsets[i]).plan, if (slope == 0.0) dir else (dir + dir.normal * slope).unit, n.height)
            }
            val edges = (0 until indices.lastIndex).map { i ->
                val a = shifted[i]
                val b = shifted[i + 1]
                val j = indices[i]
                val k = indices[i + 1]
                var h = (ds[i + 1] - ds[i]) / 3
                if (!following || offsets[i] != offsets[i + 1]) return@map curve(a, b, h, h)
                val start = nodes[j].point.vector
                val end = nodes[k].point.vector
                val chord = (end - start).length
                if (chord > 0) h *= (b.point.vector - a.point.vector).length / chord
                if (k != j + 1) return@map curve(a, b, h, h)
                val main = Cubic(start, curves[j].control1.vector, curves[j].control2.vector, end)
                val samples = (0..128).map { main.point(it / 128.0) }
                fun stray(x: Double, y: Double) = Cubic(
                    a.point.vector, a.point.vector + a.direction * x, b.point.vector - b.direction * y, b.point.vector,
                ).stray(samples, abs(offsets[i]))
                var x = h
                var y = h
                var best = stray(h, h)
                if (best > 0.5 * METRE) for (step in listOf(0.005, 0.0005)) {
                    val cx = x
                    val cy = y
                    for (u in -10..10) for (v in -10..10) {
                        val hx = cx + h * step * u
                        val hy = cy + h * step * v
                        val error = stray(hx, hy)
                        if (error < best) {
                            best = error
                            x = hx
                            y = hy
                        }
                    }
                }
                curve(a, b, x, y)
            }
            return TrackPlan(shifted, ds, edges)
        }

        /** Decision 2549: with an edge more, from [node] to its first node or, [atEnd], from its last to [node], which lies at [distance]. */
        fun reaching(node: Node, distance: Double, atEnd: Boolean): TrackPlan {
            val (from, to) = if (atEnd) nodes.last() to node else node to nodes.first()
            val handle = (to.point.vector - from.point.vector).length / 3
            val edge = listOf(curve(from, to, handle, handle))
            return if (atEnd) TrackPlan(nodes + node, distances + distance, curves + edge)
            else TrackPlan(listOf(node) + nodes, listOf(distance) + distances, edge + curves)
        }

        fun coordinates() = nodes.map { WorldCoordinate(it.point.x, it.point.y, it.height) }
        fun steep(grade: Double): List<GradeLimit> {
            val coordinates = coordinates()
            return steeperThan(grade, distances, curves.mapIndexed { i, c ->
                if (coordinates[i].z == coordinates[i + 1].z) null else TrackGeometry.of(coordinates[i], coordinates[i + 1], c)
            })
        }
    }

    data class Fold(val turnout: Double, val tail: Double, val onward: Double)
    data class FoldedWay(val path: Path, val folds: List<Fold>, val stops: List<Double>, val beside: List<ClosedRange<Double>>)

    private fun Path.slice(a: Double, b: Double) = listOf(point(a)) +
        points.filterIndexed { i, _ -> distances[i] > a && distances[i] < b } + point(b)

    data class Ring(val path: Path, val seam: Path, val order: List<Int>, val turned: Boolean, val island: Int?)

    fun ring(shape: List<Vector>, stops: List<Vector>, depots: List<Pair<Vector, Vector>>, half: Double, osaka: Int?): Ring? {
        if (shape.size < 3 || stops.size < 3 || depots.isEmpty()) return null
        var round = Path(if ((shape.last() - shape.first()).length > METRE) shape + shape.first() else shape)
        if (round.length <= 0) return null
        val difference = round.nearest(stops[1]).along - round.nearest(stops[0]).along
        if ((if (difference < 0) difference + round.length else difference) >= round.length / 2) round = Path(round.points.reversed())
        val j = round.nearest(depots.first().first).along
        val turned = (depots.first().second - round.point(j)).dot(round.tangent(j).normal) > 0
        if (turned) round = Path(round.points.reversed())
        val indices = if (turned) listOf(0) + (stops.lastIndex downTo 1) else stops.indices.toList()
        val at = indices.map { round.nearest(stops[it]).along }
        val roots = depots.map { round.nearest(it.first).along }
        fun distance(a: Double, b: Double) = if (b > a) b - a else b + round.length - a
        fun gap(i: Int) = distance(at[i], at[(i + 1) % at.size])
        val longest = at.indices.filter { i ->
            roots.none { (if (it >= at[i]) it - at[i] else it + round.length - at[i]) < gap(i) }
        }.maxByOrNull(::gap) ?: return null
        val order = indices.drop(longest + 1) + indices.take(longest + 1)
        val start = (at[longest] + gap(longest) / 2) % round.length + 40 * METRE
        val smooth = Path(round.slice(start, round.length) + round.slice(0.0, minOf(start, round.length))).smoothed()
        val p = smooth.points
        val held = half + 16 * METRE
        val ramp = 150 * METRE
        val island = osaka?.let { smooth.nearest(stops[it]).along }?.takeIf {
            it > held + ramp && it < smooth.length - 80 * METRE - held - ramp
        }
        val ring = Path(p.indices.map { i ->
            val before = p[if (i == 0) p.lastIndex - 1 else i - 1]
            val after = p[if (i == p.lastIndex) 1 else i + 1]
            val t = if (island == null) 1.0 else ((abs(smooth.distances[i] - island) - held) / ramp).coerceIn(0.0, 1.0)
            p[i] + (after - before).unit.normal * (0.5 * METRE + 4 * METRE * t * t * (3 - 2 * t))
        })
        if (ring.length <= 320 * METRE) return null
        val cut = ring.length - 80 * METRE
        return Ring(Path(ring.slice(0.0, cut)), Path(ring.slice(cut, ring.length)), order, turned,
            if (island == null) null else order.indexOf(osaka))
    }

    data class Zigzag(val paths: List<Path>, val turnouts: List<Double>, val legs: List<Int>, val at: List<Double>)

    fun zigzag(shapes: List<List<Vector>>, points: List<Vector>, turns: Set<Int>, reaches: List<Double>): Zigzag? {
        val raw = mutableListOf<Vector>()
        for (shape in shapes) {
            if (shape.size < 2) return null
            val from = raw.lastOrNull() ?: points.first()
            raw += if ((shape.last() - from).length < (shape.first() - from).length) shape.reversed() else shape
        }
        val drawn = Path(raw)
        if (drawn.length <= 160 * METRE) return null
        val corners = mutableListOf<Double>()
        val reach = 30 * METRE
        var from = 0.0
        for ((i, point) in points.withIndex()) {
            var near = Near(from, Double.POSITIVE_INFINITY)
            for (segment in 0 until drawn.points.lastIndex) {
                if (drawn.distances[segment + 1] < from) continue
                val candidate = drawn.nearest(point, segment..segment)
                val away = if (candidate.along < from) (drawn.points[segment] - point).length else candidate.away
                if (away < near.away) near = Near(maxOf(candidate.along, from), away)
            }
            if (near.away > 150 * METRE) return null
            from = near.along
            if (i !in turns) continue
            var at = maxOf(reach, from - 200 * METRE)
            val high = minOf(drawn.length - reach, from + 200 * METRE)
            var sharpest = 0.0
            while (at <= high) {
                val here = drawn.point(at)
                val dot = (here - drawn.point(at - reach)).unit.dot((drawn.point(at + reach) - here).unit)
                val angle = kotlin.math.acos(dot.coerceIn(-1.0, 1.0))
                if (angle > sharpest) {
                    sharpest = angle
                    from = at
                }
                at += 2 * METRE
            }
            if (sharpest < 2 * Math.PI / 3 || from <= (corners.lastOrNull() ?: 0.0) + 400 * METRE) return null
            corners += from
        }
        val bounds = listOf(0.0) + corners + drawn.length
        val incoming = corners.map { (drawn.point(it) - drawn.point(it - reach)).unit }
        val leads = corners.mapIndexed { i, at ->
            val out = (drawn.point(at + reach) - drawn.point(at)).unit
            val angle = kotlin.math.acos((-incoming[i].dot(out)).coerceIn(-1.0, 1.0))
            maxOf(15 * METRE, 60 * METRE * kotlin.math.tan(angle / 2))
        }
        val paths = mutableListOf<Path>()
        val turnouts = mutableListOf<Double>()
        for (leg in 0..corners.size) {
            val p = drawn.slice(bounds[leg], bounds[leg + 1]).toMutableList()
            if (leg == 0) {
                val way = drawn.tangent(0.0)
                val before = maxOf(0.0, (drawn.points.first() - points.first()).dot(way))
                p.add(0, drawn.points.first() - way * (before + reaches.first() + 70 * METRE))
            }
            if (leg < corners.size) {
                val tail = leads[leg] + 70 * METRE + 2 * reaches[turns.sorted()[leg]]
                p += drawn.point(corners[leg]) + incoming[leg] * tail
            } else {
                val way = drawn.tangent(drawn.length)
                val beyond = maxOf(0.0, (points.last() - drawn.points.last()).dot(way))
                p += drawn.points.last() + way * (beyond + reaches.last() + 70 * METRE)
            }
            var path = Path(p).smoothed()
            if (leg > 0) {
                val start = paths.last().point(turnouts.last())
                val lead = leads[leg - 1]
                val end = path.point(lead)
                val handle = (end - start).length * 0.4
                val curve = Cubic(start, start - paths.last().tangent(turnouts.last()) * handle, end - path.tangent(lead) * handle, end)
                path = Path((0..16).map { curve.point(it / 16.0) } + path.slice(lead, path.length).drop(1))
            }
            paths += path
            if (leg < corners.size) turnouts += path.nearest(drawn.point(corners[leg])).along + leads[leg]
        }
        val legs = points.indices.map { i -> turns.count { it < i } }
        val at = points.indices.map { i ->
            val leg = legs[i]
            if (i in turns) turnouts[leg] + reach + reaches[i] else paths[leg].nearest(points[i]).along
        }
        for (i in at.indices) {
            if (at[i] - reaches[i] <= reach || at[i] + reaches[i] >= paths[legs[i]].length - reach) return null
            if (i > 0 && legs[i] == legs[i - 1] && at[i - 1] + reaches[i - 1] + reach >= at[i] - reaches[i]) return null
        }
        return Zigzag(paths, turnouts, legs, at)
    }

    fun zigzagCrossings(path: Path, other: Path? = null): List<Pair<Double, Double>> {
        val second = other ?: path
        val size = 64 * METRE
        fun cells(a: Vector, b: Vector): List<Pair<Int, Int>> {
            val x = floor(minOf(a.x, b.x) / size).toInt()..floor(maxOf(a.x, b.x) / size).toInt()
            val y = floor(minOf(a.y, b.y) / size).toInt()..floor(maxOf(a.y, b.y) / size).toInt()
            return x.flatMap { i -> y.map { j -> i to j } }
        }
        val grid = mutableMapOf<Pair<Int, Int>, MutableList<Int>>()
        for (i in 0 until second.points.lastIndex) {
            for (cell in cells(second.points[i], second.points[i + 1])) grid.getOrPut(cell) { mutableListOf() } += i
        }
        val result = mutableListOf<Pair<Double, Double>>()
        for (i in 0 until path.points.lastIndex) {
            val a = path.points[i]
            val b = path.points[i + 1]
            val r = b - a
            for (j in cells(a, b).flatMap { grid[it].orEmpty() }.distinct()) {
                if (other == null && j <= i + 1) continue
                val c = second.points[j]
                val q = second.points[j + 1] - c
                val cross = r.x * q.y - r.y * q.x
                if (abs(cross) <= 1e-9) continue
                val w = c - a
                val u = (w.x * q.y - w.y * q.x) / cross
                val v = (w.x * r.y - w.y * r.x) / cross
                if (u < 0 || u >= 1 || v < 0 || v >= 1) continue
                val along = path.distances[i] + u * (path.distances[i + 1] - path.distances[i])
                val there = second.distances[j] + v * (second.distances[j + 1] - second.distances[j])
                if (other == null && there - along < 80 * METRE) continue
                result += along to there
            }
        }
        return result
    }

    fun folded(path: Path, stops: List<Pair<Vector, Double>>, offset: Double, ramp: Double): FoldedWay? {
        data class Tail(val point: Vector, val length: Double, val reach: Double, val close: Double)
        data class Across(val base: Vector, val normal: Vector, val off: Double, val along: Double)
        val reach = 30 * METRE
        val points = mutableListOf<Vector>()
        val tails = mutableListOf<Tail>()
        var from = 0.0
        for ((point, stationReach) in stops) {
            val near = path.nearest(point).along
            var at = maxOf(from + reach, near - 200 * METRE)
            val high = minOf(path.length - reach, near + 200 * METRE)
            if (at >= high) return null
            val turns = mutableListOf<Pair<Double, Double>>()
            while (at <= high) {
                val here = path.point(at)
                val dot = (here - path.point(at - reach)).unit.dot((path.point(at + reach) - here).unit)
                turns.add(at to kotlin.math.acos(dot.coerceIn(-1.0, 1.0)))
                at += 2 * METRE
            }
            val sharpest = turns.maxOf { it.second }
            if (sharpest < 2 * Math.PI / 3) return null
            val tips = turns.filter { it.second >= sharpest - 0.02 }
            val corner = (tips.first().first + tips.last().first) / 2
            val j = corner - 20 * METRE
            if (j - reach <= from) return null
            val turnout = path.point(j)
            val length = reach + 2 * stationReach + 40 * METRE
            val tail = turnout + (turnout - path.point(j - reach)).unit * length
            val out = Path(path.slice(corner, minOf(path.length, corner + 820 * METRE)))
            fun across(back: Double): Across {
                val base = path.point(j - back)
                val normal = path.tangent(j - back).normal
                val along = out.nearest(base).along
                return Across(base, normal, (out.point(along) - base).dot(normal), along)
            }
            val limit = minOf(600 * METRE, j - from - reach)
            if (limit <= ramp) return null
            var side = 1.0
            var back = 50 * METRE
            while (back <= limit) {
                val off = across(back).off
                if (abs(off) > METRE) {
                    side = if (off > 0) 1.0 else -1.0
                    break
                }
                back += 5 * METRE
            }
            points += path.slice(from, j)
            points += tail
            points += turnout
            back = 5 * METRE
            while (back <= limit) {
                val here = across(back)
                val off = maxOf(0.0, here.off * side)
                if (back >= ramp && off >= offset) {
                    from = corner + here.along
                    break
                }
                val t = minOf(1.0, back / ramp)
                val eased = t * t * (3 - 2 * t)
                points += here.base + here.normal * (side * eased * maxOf(offset, off))
                back += 5 * METRE
            }
            if (back > limit) return null
            tails += Tail(tail, length, stationReach, back + 100 * METRE)
        }
        val folded = Path(points + path.slice(from, path.length))
        val stations = mutableListOf<Double>()
        val beside = mutableListOf<ClosedRange<Double>>()
        val folds = tails.map { tail ->
            val i = folded.points.indexOf(tail.point)
            if (i !in 1 until folded.points.lastIndex) return null
            val at = folded.distances[i]
            val j = at - tail.length
            val onward = folded.distances[i + 1]
            stations += j + reach + tail.reach
            beside += maxOf(0.0, j - tail.close)..j
            beside += onward..minOf(folded.length, onward + tail.close)
            Fold(j, at, onward)
        }
        return FoldedWay(folded, folds, stations, beside)
    }

    fun trackPlan(
        path: Path, forced: List<Double>, avoiding: List<ClosedRange<Double>>, close: List<ClosedRange<Double>>,
        rise: Rise, start: Node? = null, end: Node? = null, folds: List<Fold> = emptyList(),
    ): TrackPlan {
        val keepOut = avoiding.map { (it.start - 16 * METRE)..(it.endInclusive + 16 * METRE) }
        val cuts = mutableListOf<Double>()
        fun foldedTangent(d: Double): Vector {
            var low = d - 25 * METRE
            var high = d + 25 * METRE
            for (fold in folds) {
                if (d <= fold.tail) high = minOf(high, fold.tail)
                if (d >= fold.onward) low = maxOf(low, fold.onward)
            }
            return (path.point(high) - path.point(low)).unit
        }
        fun tangent(d: Double) = when {
            d == 0.0 && start != null -> start.direction
            d == path.length && end != null -> end.direction
            folds.isEmpty() -> path.tangent(d)
            else -> folds.firstOrNull { abs(d - it.onward) < 1 }?.let { foldedTangent(it.turnout) * -1.0 } ?: foldedTangent(d)
        }
        fun split(a: Double, b: Double) {
            val length = b - a
            if (length <= 60 * METRE || folds.any { a >= it.tail - 1 && b <= it.onward + 1 }) return
            val low = abs(rise.node(b) - rise.node(a)) <= 8192
            if (low && length <= 960 * METRE && rise.fits(a, b) &&
                kotlin.math.acos(tangent(a).unit.dot(tangent(b).unit).coerceIn(-1.0, 1.0)) <= 60.0 * kotlin.math.PI / 180
            ) {
                val first = path.point(a)
                val last = path.point(b)
                val cubic = Cubic(first, first + tangent(a) * (length / 3), last - tangent(b) * (length / 3), last)
                val section = buildList {
                    add(first)
                    val index = path.distances.binarySearch(a).let { if (it < 0) -it - 1 else it + 1 }
                    for (i in index..path.points.lastIndex) {
                        if (path.distances[i] >= b) break
                        add(path.points[i])
                    }
                    add(last)
                }
                val tolerance = if (close.any { it.start <= b && it.endInclusive >= a }) METRE else 3 * METRE
                if (cubic.stray(section, 0.0) <= tolerance) return
            }
            var cut = (a + b) / 2
            keepOut.firstOrNull { cut in it }?.let {
                cut = when {
                    it.start > a + 30 * METRE -> it.start
                    it.endInclusive < b - 30 * METRE -> it.endInclusive
                    else -> return
                }
            }
            if (!rise.allowsNode(cut)) {
                val step = 16 * METRE
                val place = (1..(length / step).toInt()).asSequence().flatMap { sequenceOf(cut - it * step, cut + it * step) }
                    .firstOrNull { p -> p > a + 30 * METRE && p < b - 30 * METRE && rise.allowsNode(p) && keepOut.none { p in it } }
                if (place != null) cut = place else if (low || !rise.allowsDeepNode(cut)) return
            }
            split(a, cut)
            cuts.add(cut)
            split(cut, b)
        }
        val marks = forced.distinct().sorted()
        for (i in 0 until marks.lastIndex) split(marks[i], marks[i + 1])
        val distances = (marks + cuts).sorted()
        val nodes = distances.map { Node(path.point(it).plan, tangent(it), rise.node(it)) }.toMutableList()
        if (start != null) nodes[0] = start.copy(height = nodes.first().height)
        if (end != null) nodes[nodes.lastIndex] = end.copy(height = nodes.last().height)
        for (fold in folds) {
            val i = distances.indexOfFirst { abs(it - fold.turnout) < 1 }
            val j = distances.indexOfFirst { abs(it - fold.onward) < 1 }
            if (i >= 0 && j >= 0) nodes[j] = nodes[i].copy(direction = nodes[i].direction * -1.0)
        }
        return TrackPlan(nodes, distances, (0 until nodes.lastIndex).map {
            val handle = (distances[it + 1] - distances[it]) / 3
            curve(nodes[it], nodes[it + 1], handle, handle)
        })
    }

    fun sharedEnds(
        path: Path, layout: RealLineAcquisitionStations.LayoutInput, stops: List<RealLineAcquisitionBuild.Stop>,
        world: GameWorldEngine.GameWorld, through: Boolean,
    ): Pair<Path, List<Int>> {
        data class Move(val stop: Int, val at: Double, val before: Double?, val after: Double?, val by: Double)
        val moves = mutableListOf<Move>()
        val line = layout.line
        val gap = 11 * METRE
        val box = if (line.id in setOf("tra:宜蘭線", "tra:SHENAO")) 1100 * METRE else RUN_ON + 450 * METRE
        val last = stops.lastIndex
        for (i in stops.indices) {
            if ((!through && i != 0 && i != last) || (layout.joined && i == 0)) continue
            val station = stops[i].existing ?: continue
            if (world.lines.none { station in it.stops } || (line.id == "jrwest:R" && line.stops[i] == "天王寺")) continue
            val point = stops[i].at.vector
            val at = path.nearest(point).along
            val own = layout.extent(i)
            val toward = mutableListOf<Double>()
            val away = mutableListOf<Double>()
            var low = Double.POSITIVE_INFINITY
            var high = Double.NEGATIVE_INFINITY
            for (edge in world.network.edges) {
                val a = world.network.node(edge.from)?.position?.plan ?: continue
                val b = world.network.node(edge.to)?.position?.plan ?: continue
                if (minOf((a.vector - point).length, (b.vector - point).length) >= box + edge.length) continue
                val geometry = world.network.geometry(edge.id) ?: continue
                for (p in NetworkSessionEngine.surveyedPoints(geometry) + listOf(a, b)) {
                    val near = path.nearest(p.vector)
                    if (near.away >= 60 * METRE) continue
                    val along = near.along - at
                    if (i == 0 || i == last) {
                        val behind = if (i == 0) along else -along
                        if (behind >= box || behind <= -40 * METRE) continue
                        if (i == 0) away += behind else toward += behind
                    } else {
                        if (abs(along) >= box) continue
                        if (along < 0) toward += -along else away += along
                    }
                    val side = (p.vector - path.point(near.along)).dot(path.tangent(near.along).normal)
                    low = minOf(low, side)
                    high = maxOf(high, side)
                }
            }
            if (high <= own.start - gap || low >= own.endInclusive + gap) continue
            val right = high + gap - own.start
            val left = low - gap - own.endInclusive
            fun hold(distances: List<Double>): Double {
                var held = RUN_ON
                for (d in distances.sorted()) {
                    if (d > held + 50 * METRE) break
                    held = maxOf(held, d)
                }
                return held
            }
            moves += Move(i, at, if (i == 0) null else hold(toward), if (i == last) null else hold(away),
                if (abs(right) <= abs(left)) right else left)
        }
        if (moves.isEmpty()) return path to emptyList()
        val count = maxOf(2, (path.length / (5 * METRE)).roundToInt())
        val moved = (0..count).map { step ->
            val distance = path.length * step / count
            var p = path.point(distance)
            for (move in moves) {
                val held = if (distance < move.at) move.before else move.after
                val t = if (held == null) 0.0 else ((abs(distance - move.at) - held) / (200 * METRE)).coerceIn(0.0, 1.0)
                if (t < 1) p += path.tangent(distance).normal * (move.by * (1 - t * t * (3 - 2 * t)))
            }
            p
        }
        return Path(moved).smoothed() to moves.map { it.stop }
    }

    fun beside(laid: Path, stop: Vector, parts: Int, world: GameWorldEngine.GameWorld): Path {
        val first = laid.nearest(stop).along
        val full = first + RUN_ON
        val blend = 150 * METRE
        fun vote(points: List<CatalogPlanPoint>): Double {
            var votes = 0.0
            for (plan in points) {
                val p = plan.vector
                if ((p - stop).length >= (if (parts == 0) full else RUN_ON + 150 * METRE) + blend) continue
                val near = laid.nearest(p)
                if ((parts != 0 && near.along <= first - RUN_ON) || near.along >= full + blend ||
                    near.away <= 10 * METRE || near.away >= 150 * METRE
                ) continue
                votes += (p - laid.point(near.along)).dot(laid.tangent(near.along).normal)
            }
            return votes
        }
        var votes = vote(world.network.nodes.map { it.position.plan })
        if (votes == 0.0) {
            votes = vote(world.network.edges.flatMap { e ->
                val a = world.network.node(e.from) ?: return@flatMap emptyList()
                val b = world.network.node(e.to) ?: return@flatMap emptyList()
                TrackGeometry.of(a.position, b.position, e.curve)?.let(NetworkSessionEngine::surveyedPoints).orEmpty()
            })
        }
        val side = if (votes > 0) -1 else 1
        val moved = Path(laid.points.mapIndexed { i, p ->
            val d = laid.distances[i]
            val t = ((d - full) / blend).coerceIn(0.0, 1.0)
            val share = 1 - t * t * (3 - 2 * t)
            val normal = if (parts == 0) laid.tangent(d).normal else (laid.point(d + 50 * METRE) - laid.point(d - 50 * METRE)).unit.normal
            p + normal * (side * 30 * METRE * share)
        })
        return if (parts > 0) moved.smoothed() else moved
    }

    data class Join(val node: WorldCoordinate, val direction: Vector, val stop: Int, val split: Path? = null)

    fun joinedPath(
        traced: Path, join: Join, end: List<Vector>, daimotsu: Boolean, missingCrossing: (Path) -> Boolean,
    ): Path {
        val start = join.node.plan.vector
        val lead = 30 * METRE
        val distance = (traced.point(0.0) - start).length
        val way = join.direction
        fun tail(d: Double) = traced.points.filterIndexed { i, _ -> traced.distances[i] > d }
        if (daimotsu || (join.stop == 0 && join.split == null && distance > 20 * METRE)) {
            val p = if (daimotsu) start else start + way * lead
            val reach = if (daimotsu) 235 * METRE else maxOf(lead * 4, distance * 14)
            val rejoin = minOf(traced.length - 60 * METRE, reach)
            val target = traced.point(rejoin)
            val handle = (target - p).length / 3
            val curve = Cubic(p, p + way * handle, target - traced.tangent(rejoin) * handle, target)
            val entry = if (daimotsu) listOf(start) else listOf(start, start + way * (lead / 2), p)
            return Path(entry + (1..16).map { curve.point(it / 16.0) } + tail(rejoin) + end)
        }
        join.split?.let { return it }
        val direct = Path(listOf(start, start + way * (lead / 2)) + tail(lead) + end)
        if (!missingCrossing(direct)) return direct
        val left = way.normal * -1.0
        val rejoin = minOf(280 * METRE, maxOf(lead, traced.length - 60 * METRE))
        val swing = listOf(
            start, start + way * (20 * METRE), start + way * (55 * METRE) + left * (13 * METRE),
            start + way * (100 * METRE) + left * (18 * METRE), start + way * (180 * METRE) + left * (18 * METRE),
            traced.point(rejoin),
        )
        return Path(swing + tail(rejoin) + end)
    }

    data class Snap(val line: Int, val along: Double, val distance: Double)
    interface Traces {
        fun snaps(point: Vector, reach: Double, system: String? = null, groupOf: Int? = null, only: Int? = null): List<Snap>
        fun path(a: Snap, b: Snap): List<Vector>?
    }

    fun trace(line: RealLineAcquisitionEngine.RealBranchLine, points: List<Vector>, traces: Traces): Path? {
        if (points.size < 2) return null
        val system = if (line.isUrban) line.system else null
        val reach = 150 * METRE
        val start = points.first()
        val end = points.last()
        val parting = line.after?.let { traces.snaps(end, reach, system).firstOrNull() }?.let {
            traces.snaps(start, reach, only = it.line).firstOrNull()
        }
        val a = parting ?: traces.snaps(start, reach, system).firstOrNull() ?: return null
        val b = traces.snaps(end, reach, groupOf = a.line).firstOrNull() ?: return null
        val (first, last) = if (parting != null) a to b else endsWithoutDoublingBack(
            a to b, traces.snaps(start, a.distance + 30 * METRE, groupOf = a.line),
            traces.snaps(end, b.distance + 30 * METRE, groupOf = a.line),
        ) { x, y -> traces.path(x, y)?.let { Path(it).length } }
        val way = traces.path(first, last) ?: return null
        if (way.isEmpty()) return null
        return Path(way).smoothed().takeIf { it.length > 2 * RUN_ON }
    }

    fun landmarkFeet(frame: CatalogWorldFrame): List<Vector> {
        val centre = frame.worldPosition(33.8869182, 130.8832203)
        return listOf(-1 to -1, 1 to -1, 1 to 1, -1 to 1).map { (x, y) ->
            centre + Vector(x * 200.815 * METRE, y * 98.8 * METRE)
        }
    }

    fun landmarkHeight(frame: CatalogWorldFrame, ground: (Vector) -> Double) =
        landmarkFeet(frame).minOf(ground) + (11.663 - 0.85f.toDouble()) * METRE

    fun drawnWay(
        input: RealLineAcquisitionStations.LayoutInput, frame: CatalogWorldFrame, traces: Traces,
        world: GameWorldEngine.GameWorld, otherStops: List<String>,
    ): Pair<Path, RealLineAcquisitionStations.LayoutInput>? {
        val traced = trace(input.line, input.stations.map { it.point }, traces) ?: return null
        return drawnWay(input, frame, traced, world, otherStops)
    }

    fun drawnWay(
        input: RealLineAcquisitionStations.LayoutInput, frame: CatalogWorldFrame, trace: Path,
        world: GameWorldEngine.GameWorld, otherStops: List<String>,
        surveyed: List<RealLineAcquisitionPlanning.SurveyedDepot> = emptyList(),
    ): Pair<Path, RealLineAcquisitionStations.LayoutInput> {
        val line = input.line
        val data = input.stations.toMutableList()
        // Decisions 2290 and 2377: along Miaoli's, Changhua's and Chiayi's platforms.
        var traced = trace
        if (line.id == "thsr_sched:THSR") {
            for (station in HighSpeedStationTracks.ALL) {
                val way = traced
                traced = station.aligned(way.distances, frame, { way.nearest(it).along }, way::point)?.let(::Path) ?: way
            }
        }
        fun inside(v: Vector) = WorldBoundsEngine.contains(world.bounds, v.plan)
        val buffers = mutableMapOf<Int, Vector>()
        for (i in listOf(0, data.lastIndex)) {
            val name = line.stops[i]
            val h = line.platformLength(input.real, name, data[i].tier, data[i].measured) / 2.0 + 16 * METRE
            if (name == "新大阪" && !input.sanyoAfterTokaido && line.id in setOf("sanyoshinkansen:SYK", "tokaidoshinkansen:TK")) {
                val west = frame.worldPosition(34.7327180, 135.4981197)
                val east = frame.worldPosition(34.7340459, 135.5021825)
                if (inside(west) && inside(east)) {
                    traced = ontoPlatformTrack(traced, i == 0, west, east, h)
                    data[i] = data[i].copy(point = (west + east) * 0.5)
                }
            }
            if (line.id == "jrwest:HRK" && name == "京都") {
                val buffer = frame.worldPosition(34.9856160, 135.7571083)
                val from = traced.point(if (i == 0) 0.0 else traced.length)
                if (inside(buffer) && (buffer - from).length > METRE) {
                    buffers[i] = buffer
                    data[i] = data[i].copy(point = buffer - (buffer - from).unit * h)
                }
            }
        }
        fun runOn(i: Int, end: Vector, way: Vector): List<Vector> {
            buffers[i]?.let { return listOf(it) }
            val least = input.runOnLength(i, data[i].throat?.straight == false)
            val depot = surveyed.firstOrNull { it.site.beyond == line.stops[i] }
            return depot?.runOn(frame, end, way, least) ?: listOf(end + way * least)
        }
        val start = runOn(0, traced.points.first(), traced.tangent(0.0) * -1.0)
        val last = runOn(data.lastIndex, traced.points.last(), traced.tangent(traced.length))
        val laid = Path(start.reversed() + traced.points + last)
        val parts = (0 until data.lastIndex).firstOrNull { line.stops[it + 1] !in otherStops } ?: 0
        val way = if (line.after == null || input.joined) laid else beside(laid, data[parts].point, parts, world)
        return way to input.copy(stations = data)
    }
}
