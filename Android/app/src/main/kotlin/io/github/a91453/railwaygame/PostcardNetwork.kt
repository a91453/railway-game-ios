package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2413: the network as the postcard draws it where it really runs
// (iOS decision 215, v2): iOS's `PostcardNetwork.swift` rule for rule. The
// track thin, each line a stroke of its colour, side by side where lines share
// track; a station a small dot across the lines that call at it; each name on
// a plate off the lines and off the other names, with a thin leader only where
// nothing nearer is free. Only which track a line takes is found another way
// (`PostcardTrackRoutes`). Pure Kotlin, JVM-testable.

/** The part of the world a postcard shows, metres, x east and y south. */
internal data class PostcardRegion(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
    val width: Double get() = maxX - minX
    val height: Double get() = maxY - minY

    companion object {
        /** The share of the built region's longer side left round it (iOS `NetworkPostcard.margin`). */
        const val MARGIN = 0.08

        /** So one station alone is not drawn huge, metres. */
        const val LEAST = 256.0

        /** What is built, with room round it; `null` where nothing is. */
        fun of(tracks: List<DoubleArray>, stations: List<PostcardSchematicInput.Station>): PostcardRegion? {
            var minX = Double.POSITIVE_INFINITY
            var minY = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var maxY = Double.NEGATIVE_INFINITY
            fun hold(x: Double, y: Double) {
                if (!x.isFinite() || !y.isFinite()) return
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
            for (track in tracks) for (i in 0 until track.size - 1 step 2) hold(track[i], track[i + 1])
            for (station in stations) hold(station.x, station.y)
            if (minX > maxX) return null
            val room = max(max(maxX - minX, maxY - minY), LEAST) * MARGIN
            val halfWidth = max(maxX - minX, LEAST) / 2 + room
            val halfHeight = max(maxY - minY, LEAST) / 2 + room
            val x = (minX + maxX) / 2
            val y = (minY + maxY) / 2
            return PostcardRegion(x - halfWidth, y - halfHeight, x + halfWidth, y + halfHeight)
        }
    }
}

/** [region] fitted into a map [width] by [height] points, north up (iOS `PostcardProjection`). */
internal class PostcardProjection(region: PostcardRegion, val width: Double, val height: Double) {
    val pointsPerMetre = min(min(width / region.width, height / region.height), CLOSEST)
    private val centerX = (region.minX + region.maxX) / 2
    private val centerY = (region.minY + region.maxY) / 2

    fun point(x: Double, y: Double) = ScreenPoint((x - centerX) * pointsPerMetre + width / 2, (y - centerY) * pointsPerMetre + height / 2)

    companion object {
        /** The map's closest zoom: iOS's `MapScale.largestSize` over its `referenceLength`, in points a metre. */
        const val CLOSEST = 64.0 / 1_024 * NetworkExtremesEngine.WORLD_UNITS_PER_METRE
    }
}

/** The postcard's map of the lines, in points of the map it was made for. */
internal class PostcardNetwork private constructor(
    /** Every piece of track, thin, under the lines. */
    val track: List<List<ScreenPoint>>,
    val strokes: List<Stroke>,
    val dots: List<Dot>,
    val labels: List<Label>,
    /** The strokes' width: thinner when lines share track. */
    val lineWidth: Double,
) {
    /** One line's stroke along one stretch of track. */
    data class Stroke(val line: Long, val rgb: Int, val points: List<ScreenPoint>)

    /** A station's dot: a capsule from [from] to [to], a circle where they meet. */
    data class Dot(val from: ScreenPoint, val to: ScreenPoint)

    /** A name on its plate, and the leader back to its dot where it had to stand further out. */
    data class Label(val name: String, val frame: ScreenFrame, val leader: List<ScreenPoint>?)

    private class Place(val name: String, val at: ScreenPoint, val tangent: ScreenPoint, val reach: Double)

    /** An axis-aligned box on the map. */
    data class Box(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
        val midX: Double get() = (minX + maxX) / 2
        val midY: Double get() = (minY + maxY) / 2

        fun expanded(margin: Double) = Box(minX - margin, minY - margin, maxX + margin, maxY + margin)

        fun intersects(other: Box) = minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY

        fun contains(point: ScreenPoint) = point.x in minX..maxX && point.y in minY..maxY

        fun contains(other: Box) = minX <= other.minX && minY <= other.minY && other.maxX <= maxX && other.maxY <= maxY

        fun distance(point: ScreenPoint) =
            hypot(max(max(minX - point.x, 0.0), point.x - maxX), max(max(minY - point.y, 0.0), point.y - maxY))

        /** The least distance from the box to the polyline: 0 where it crosses the box. */
        fun distance(points: List<ScreenPoint>): Double {
            if (points.size == 1) return distance(points[0])
            var least = Double.POSITIVE_INFINITY
            for (i in 1 until points.size) {
                least = min(least, distance(points[i - 1], points[i]))
                if (least == 0.0) return 0.0
            }
            return least
        }

        private fun distance(a: ScreenPoint, b: ScreenPoint): Double {
            if (contains(a) || contains(b)) return 0.0
            val corners = listOf(ScreenPoint(minX, minY), ScreenPoint(maxX, minY), ScreenPoint(maxX, maxY), ScreenPoint(minX, maxY))
            for (i in corners.indices) if (cross(a, b, corners[i], corners[(i + 1) % 4])) return 0.0
            return min(min(distance(a), distance(b)), corners.minOf { distance(it, a, b) })
        }

        companion object {
            fun centred(midX: Double, midY: Double, width: Double, height: Double) =
                Box(midX - width / 2, midY - height / 2, midX + width / 2, midY + height / 2)

            fun enclosing(points: List<ScreenPoint>) =
                Box(points.minOf { it.x }, points.minOf { it.y }, points.maxOf { it.x }, points.maxOf { it.y })
        }
    }

    companion object {
        /** iOS's own numbers, which the test reads out of its source. */
        const val SHARED_LINE_WIDTH = 2.6
        const val LINE_SPACING = 3.4
        const val SINGLE_LINE_WIDTH = 4.0

        /** What is under every stroke is this much wider. */
        const val CASING = 3.0
        const val TRACK_WIDTH = 1.2
        const val DOT_RADIUS = 2.6
        const val DOT_EDGE = 1.1
        const val LABEL_SIZE = 8.5
        const val PLATE_PADDING_X = 3.0
        const val PLATE_PADDING_Y = 2.5
        const val EDGE_INSET = 4.0

        /** How far a simplified polyline may stray from the track, points. */
        const val TOLERANCE = 0.25

        private val SLIDES = doubleArrayOf(0.0, 0.35, -0.35, 0.7, -0.7)
        private const val RINGS = 3

        fun of(input: PostcardSchematicInput, routes: PostcardTrackRoutes, projection: PostcardProjection): PostcardNetwork {
            val placed = input.stations.filter { it.x.isFinite() && it.y.isFinite() }
            val at = placed.associate { it.id to projection.point(it.x, it.y) }
            fun drawn(points: List<ScreenPoint>) = simplified(points.map { projection.point(it.x, it.y) })
            val track = routes.pieces.map { drawn(it.points) }

            // Each line's stops, the way it is drawn: from the end met first
            // along the network's longer side, so lines sharing a corridor run
            // the same way.
            val chains = input.lines.associate { line ->
                val chain = line.stops.mapNotNull(at::get)
                val first = chain.firstOrNull()
                val last = chain.lastOrNull()
                val turned = first != null && last != null &&
                    if (abs(last.x - first.x) >= abs(last.y - first.y)) last.x < first.x else last.y < first.y
                line.id to if (turned) chain.reversed() else chain
            }
            val colors = input.lines.associate { it.id to it.rgb }

            val byPiece = routes.stretches.groupBy { it.piece }
            val shared = byPiece.values.any { all -> all.any { a -> all.any { b -> a.line != b.line && a.start < b.end && b.start < a.end } } }
            val strokes = mutableListOf<Stroke>()
            for (stretch in routes.stretches) {
                var points = drawn(routes.pieces[stretch.piece].points(stretch.start, stretch.end))
                if (points.size < 2) continue
                val chain = chains[stretch.line].orEmpty()
                if (chain.size > 1 && along(chain, points.first()) > along(chain, points.last())) points = points.reversed()
                val middle = (stretch.start + stretch.end) / 2
                val order = byPiece.getValue(stretch.piece).filter { middle in it.start..it.end }.map { it.line }.distinct().sorted()
                val offset = (order.indexOf(stretch.line) - (order.size - 1) / 2.0) * LINE_SPACING
                strokes += Stroke(stretch.line, colors.getValue(stretch.line), offset(points, offset))
            }
            // Where the track between two stops is not known, straight from one
            // to the other, so the line is not drawn in parts.
            for (leg in routes.missing) {
                val from = at.getValue(leg.from)
                val to = at.getValue(leg.to)
                if (from != to) strokes += Stroke(leg.line, colors.getValue(leg.line), listOf(from, to))
            }

            // The dots: across the lines that call at each station. A depot is
            // no stop of a line: no dot, no name.
            val stopping = HashMap<Long, MutableSet<Long>>()
            for (line in input.lines) for (stop in line.stops) stopping.getOrPut(stop) { mutableSetOf() } += line.id
            val byLine = strokes.groupBy({ it.line }, { it.points })
            val all = strokes.map { it.points }
            val dots = mutableListOf<Dot>()
            val places = mutableListOf<Place>()
            for (station in placed) {
                if (station.isDepot) continue
                val here = at.getValue(station.id)
                val tangent = nearest(here, all)?.second ?: nearest(here, track)?.second ?: ScreenPoint(1.0, 0.0)
                val normal = ScreenPoint(-tangent.y, tangent.x)
                val across = stopping[station.id].orEmpty().mapNotNull { line -> nearest(here, byLine[line].orEmpty()) }
                    .map { (point, _) -> (point.x - here.x) * normal.x + (point.y - here.y) * normal.y }
                val low = across.minOrNull() ?: 0.0
                val high = across.maxOrNull() ?: 0.0
                fun off(distance: Double) = ScreenPoint(here.x + normal.x * distance, here.y + normal.y * distance)
                dots += Dot(off(low), off(high))
                places += Place(station.name, off((low + high) / 2), tangent, (high - low) / 2 + DOT_RADIUS + DOT_EDGE)
            }
            val lineWidth = if (shared) SHARED_LINE_WIDTH else SINGLE_LINE_WIDTH
            return PostcardNetwork(track, strokes, dots, labels(places, all, track, lineWidth, projection.width, projection.height), lineWidth)
        }

        // Names

        /** The plate a name needs at [LABEL_SIZE]: a CJK character an em wide, others about 0.6 em. */
        fun plateSize(name: String): Pair<Double, Double> {
            val em = name.codePoints().toArray().sumOf { if (it >= 0x2E80) 1.0 else 0.6 }
            return em * LABEL_SIZE + 2 * PLATE_PADDING_X to LABEL_SIZE + 2 * PLATE_PADDING_Y
        }

        private class Obstacle(val points: List<ScreenPoint>, val pad: Double) {
            val box = Box.enclosing(points)
        }

        private class Candidate(val box: Box, val cost: Double, val leader: Boolean)

        private fun labels(
            places: List<Place>, lines: List<List<ScreenPoint>>, track: List<List<ScreenPoint>>, lineWidth: Double, width: Double, height: Double,
        ): List<Label> {
            val obstacles = lines.map { Obstacle(it, lineWidth / 2 + 1.5) } + track.map { Obstacle(it, TRACK_WIDTH / 2 + 1.5) }
            val bounds = Box(EDGE_INSET, EDGE_INSET, width - EDGE_INSET, height - EDGE_INSET)
            val placed = mutableListOf<Box>()
            return places.mapIndexed { index, place ->
                val (w, h) = plateSize(place.name)
                val t = place.tangent
                val n = ScreenPoint(-t.y, t.x)
                val candidates = mutableListOf<Candidate>()
                for (ring in 0 until RINGS) for (side in doubleArrayOf(1.0, -1.0)) for ((slideIndex, slide) in SLIDES.withIndex()) {
                    val reach = place.reach + 4 + ring * (h + 2) + w / 2 * abs(n.x) + h / 2 * abs(n.y)
                    val shift = slide * (w * abs(t.x) + h * abs(t.y))
                    val x = place.at.x + side * n.x * reach + t.x * shift
                    val y = place.at.y + side * n.y * reach + t.y * shift
                    // A plate a little over the map's edge is slid back in.
                    val midX = min(max(x, bounds.minX + w / 2), bounds.maxX - w / 2)
                    val midY = min(max(y, bounds.minY + h / 2), bounds.maxY - h / 2)
                    candidates += Candidate(Box.centred(midX, midY, w, h), 0.6 * ring + 0.1 * slideIndex, ring > 0)
                }
                // Beside the names of the two stations before it, on their row.
                for (neighbour in placed.takeLast(2)) {
                    if (abs(neighbour.midX - place.at.x) >= 60 || abs(neighbour.midY - place.at.y) >= 40) continue
                    for (x in doubleArrayOf(neighbour.minX - 3 - w, neighbour.maxX + 3)) {
                        candidates += Candidate(Box(x, neighbour.minY, x + w, neighbour.minY + h), 0.3, false)
                    }
                }
                fun penalty(box: Box): Double {
                    var cost = 0.0
                    if (obstacles.any { box.expanded(it.pad).intersects(it.box) && box.distance(it.points) < it.pad }) cost += 10
                    if (places.any { box.expanded(4.0).contains(it.at) }) cost += 6
                    val own = box.distance(place.at)
                    if (places.indices.any { it != index && box.distance(places[it].at) < own - 0.5 }) cost += 9
                    if (placed.any { it.expanded(2.0).intersects(box) }) cost += 20
                    if (!bounds.contains(box)) cost += 8
                    return cost
                }
                val best = candidates.minBy { penalty(it.box) + it.cost }
                val box = best.box
                placed += box
                Label(
                    place.name, ScreenFrame(box.minX, box.minY, w, h),
                    if (best.leader) {
                        listOf(place.at, ScreenPoint(min(max(place.at.x, box.minX), box.maxX), min(max(place.at.y, box.minY), box.maxY)))
                    } else {
                        null
                    },
                )
            }
        }

        // Geometry

        /** Whether segments [a]–[b] and [c]–[d] cross. */
        private fun cross(a: ScreenPoint, b: ScreenPoint, c: ScreenPoint, d: ScreenPoint): Boolean {
            fun side(p: ScreenPoint, q: ScreenPoint, r: ScreenPoint) = (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
            return side(c, d, a) * side(c, d, b) < 0 && side(a, b, c) * side(a, b, d) < 0
        }

        private fun distance(p: ScreenPoint, a: ScreenPoint, b: ScreenPoint): Double {
            val dx = b.x - a.x
            val dy = b.y - a.y
            val square = dx * dx + dy * dy
            val t = if (square > 0) (((p.x - a.x) * dx + (p.y - a.y) * dy) / square).coerceIn(0.0, 1.0) else 0.0
            return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
        }

        /** The point of [polylines] nearest [point], and the unit direction of the segment it is on. */
        fun nearest(point: ScreenPoint, polylines: List<List<ScreenPoint>>): Pair<ScreenPoint, ScreenPoint>? {
            var best: Pair<ScreenPoint, ScreenPoint>? = null
            var least = Double.POSITIVE_INFINITY
            for (points in polylines) for (i in 1 until points.size) {
                val a = points[i - 1]
                val dx = points[i].x - a.x
                val dy = points[i].y - a.y
                val square = dx * dx + dy * dy
                if (square <= 0) continue
                val t = (((point.x - a.x) * dx + (point.y - a.y) * dy) / square).coerceIn(0.0, 1.0)
                val x = a.x + t * dx
                val y = a.y + t * dy
                val distance = hypot(point.x - x, point.y - y)
                if (distance < least) {
                    val norm = sqrt(square)
                    least = distance
                    best = ScreenPoint(x, y) to ScreenPoint(dx / norm, dy / norm)
                }
            }
            return best
        }

        /** How far along [chain] (a polyline) [point] lies, by its nearest point on it. */
        private fun along(chain: List<ScreenPoint>, point: ScreenPoint): Double {
            var travelled = 0.0
            var least = Double.POSITIVE_INFINITY
            var best = 0.0
            for (i in 1 until chain.size) {
                val a = chain[i - 1]
                val dx = chain[i].x - a.x
                val dy = chain[i].y - a.y
                val square = dx * dx + dy * dy
                val length = sqrt(square)
                val t = if (square > 0) (((point.x - a.x) * dx + (point.y - a.y) * dy) / square).coerceIn(0.0, 1.0) else 0.0
                val distance = hypot(point.x - a.x - t * dx, point.y - a.y - t * dy)
                if (distance < least) {
                    least = distance
                    best = travelled + t * length
                }
                travelled += length
            }
            return best
        }

        /** [points] without those the line passes within [TOLERANCE] of anyway (Douglas and Peucker's simplification). */
        fun simplified(points: List<ScreenPoint>): List<ScreenPoint> {
            if (points.size <= 2) return points
            val keep = BooleanArray(points.size)
            keep[0] = true
            keep[points.size - 1] = true
            val spans = ArrayDeque(listOf(0 to points.size - 1))
            while (spans.isNotEmpty()) {
                val (first, last) = spans.removeLast()
                var farthest = first
                var most = 0.0
                for (index in first + 1 until last) {
                    val distance = distance(points[index], points[first], points[last])
                    if (distance > most) {
                        farthest = index
                        most = distance
                    }
                }
                if (most > TOLERANCE) {
                    keep[farthest] = true
                    spans += first to farthest
                    spans += farthest to last
                }
            }
            return points.filterIndexed { index, _ -> keep[index] }
        }

        /** [points] moved [distance] to their left (as they run; y grows downwards), each by the mean of its segments' normals. */
        fun offset(points: List<ScreenPoint>, distance: Double): List<ScreenPoint> {
            if (distance == 0.0 || points.size < 2) return points
            return points.indices.map { index ->
                val a = points[max(index - 1, 0)]
                val b = points[min(index + 1, points.size - 1)]
                val dx = b.x - a.x
                val dy = b.y - a.y
                val length = max(sqrt(dx * dx + dy * dy), 1e-9)
                ScreenPoint(points[index].x + dy / length * distance, points[index].y - dx / length * distance)
            }
        }
    }
}
