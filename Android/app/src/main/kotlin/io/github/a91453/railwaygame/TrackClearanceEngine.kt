package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2141 (Android port of decisions 30 and 1709): the clearance rules
 * of `Sources/GameCore/Geometry/TrackClearance.swift`, rule for rule, over
 * plain values, with the track geometry they stand on (`TrackGeometry.swift`,
 * `FixedPoint.swift` and `PlanBox`).
 *
 * Only a shared node joins two edges. Wherever the centre lines of two edges
 * meet in plan anywhere else, one must pass over the other with the clearance
 * between them: 512 units (8 m), or 384 (6 m) where both are in a tunnel.
 * Edges that share a node leave it side by side, so they are not checked
 * within [TrackClearanceEngine.JUNCTION_ZONE] of it.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world: every function takes values and returns values, in exact
 * 64-bit integers (128 where a product needs it), never floating point.
 * Within [TrackClearancePoint.LIMIT] nothing overflows, as in Swift.
 */

/** A point of the world, in world units: x east, y south, z up (`WorldCoordinate`). */
internal data class TrackClearancePoint(val x: Long, val y: Long, val z: Long = 0) {
    /** The point seen from above. */
    val plan: CatalogPlanPoint get() = CatalogPlanPoint(x, y)

    /** Whether every component lies within [LIMIT]. */
    val isWithinLimits: Boolean get() = isWithinLimits(plan) && z in -LIMIT..LIMIT

    companion object {
        /** The largest magnitude any component may have: within it the geometry never overflows. */
        const val LIMIT = 1L shl 29

        fun isWithinLimits(point: CatalogPlanPoint): Boolean = point.x in -LIMIT..LIMIT && point.y in -LIMIT..LIMIT
    }
}

/** A displacement seen from above, in world units (`PlanVector`). */
internal data class TrackClearanceVector(val dx: Long, val dy: Long) {
    fun dot(other: TrackClearanceVector): Long = dx * other.dx + dy * other.dy

    fun cross(other: TrackClearanceVector): Long = dx * other.dy - dy * other.dx

    /** The length rounded to the nearest unit. */
    val length: Long get() = TrackClearanceFixedPoint.roundedSquareRoot(dx * dx + dy * dy)

    companion object {
        /** The vector from [from] to [to]. */
        fun between(from: CatalogPlanPoint, to: CatalogPlanPoint) = TrackClearanceVector(to.x - from.x, to.y - from.y)
    }
}

/** Exact integer arithmetic, the same on every platform (`FixedPoint`, and `WideInteger`'s comparison). */
internal object TrackClearanceFixedPoint {
    /** The largest integer whose square is at most [n], by the binary digit-by-digit method. */
    fun squareRoot(n: Long): Long {
        require(n >= 0) { "squareRoot needs a non-negative value" }
        var remainder = n
        var root = 0L
        var bit = 1L shl 62
        while (bit > remainder) bit = bit shr 2
        while (bit != 0L) {
            if (remainder >= root + bit) {
                remainder -= root + bit
                root = (root shr 1) + bit
            } else {
                root = root shr 1
            }
            bit = bit shr 2
        }
        return root
    }

    /** The square root of [n] rounded to the nearest integer; there is never a tie. */
    fun roundedSquareRoot(n: Long): Long {
        val root = squareRoot(n)
        return if (n - root * root > root) root + 1 else root
    }

    /** `numerator / 2^shift` rounded to the nearest integer, halves up, for either sign. */
    fun roundedShift(numerator: Long, shift: Int): Long = (numerator + (1L shl (shift - 1))) shr shift

    /** `numerator / denominator` rounded to the nearest integer, halves up, for either sign of the numerator. */
    fun roundedDivision(numerator: Long, denominator: Long): Long {
        require(denominator > 0) { "roundedDivision needs a positive denominator" }
        return Math.floorDiv(2 * numerator + denominator, 2 * denominator)
    }

    /** `a * b / c` rounded to the nearest integer, halves up, the product worked out in 128 bits. */
    fun roundedProduct(a: Long, b: Long, c: Long): Long {
        require(a >= 0 && b >= 0 && c > 0) { "roundedProduct needs non-negative factors and a positive divisor" }
        val quotient: Long
        val remainder: Long
        val low = a * b
        if (Math.multiplyHigh(a, b) == 0L && low >= 0) {
            quotient = low / c
            remainder = low % c
        } else {
            val (q, r) = BigInteger.valueOf(a).multiply(BigInteger.valueOf(b)).divideAndRemainder(BigInteger.valueOf(c))
            quotient = q.longValueExact()
            remainder = r.toLong()
        }
        return if (remainder >= c - remainder) Math.addExact(quotient, 1L) else quotient
    }

    /** Whether `a * b < c * d`, each product in 128 bits; none of the four is negative. */
    fun isProductLess(a: Long, b: Long, c: Long, d: Long): Boolean {
        require(a >= 0 && b >= 0 && c >= 0 && d >= 0) { "isProductLess needs non-negative factors" }
        val left = Math.multiplyHigh(a, b)
        val right = Math.multiplyHigh(c, d)
        return if (left != right) left < right else java.lang.Long.compareUnsigned(a * b, c * d) < 0
    }
}

/** An edge's shape in plan between its end nodes (`TrackCurve`). */
internal sealed interface TrackClearanceCurve {
    /** The control points of the curve: none for a straight edge. */
    val controlPoints: List<CatalogPlanPoint>

    data object Straight : TrackClearanceCurve {
        override val controlPoints: List<CatalogPlanPoint> get() = emptyList()
    }

    /** A cubic Bézier curve: [control1] sets the way it leaves the `from` node, [control2] how it reaches the `to` node. */
    data class Cubic(val control1: CatalogPlanPoint, val control2: CatalogPlanPoint) : TrackClearanceCurve {
        override val controlPoints: List<CatalogPlanPoint> get() = listOf(control1, control2)
    }
}

/** The vertical curves at an edge's ends, in units of chainage; 0 for none (`TrackProfile`). */
internal data class TrackClearanceProfile(val startTransition: Long = 0, val endTransition: Long = 0)

/** What carries an edge's track (`TrackStructure`). */
internal enum class TrackClearanceStructure { SURFACE, ELEVATED, BRIDGE, TUNNEL, AUTOMATIC }

/** What carries a stretch of an automatic edge (`TrackSectionKind`). */
internal enum class TrackClearanceSectionKind { SURFACE, EMBANKMENT, CUTTING, VIADUCT, BRIDGE, TUNNEL }

/** A run of [lengths] pricing lengths of an automatic edge carried alike (`TrackSection`). */
internal data class TrackClearanceSection(val kind: TrackClearanceSectionKind, val lengths: Long)

/** A stretch of an edge's chainage in a tunnel, both ends included. */
internal data class TrackClearanceTunnel(val start: Long, val end: Long)

/** Points along a centre line seen from above, and the chainage of each. */
internal data class TrackClearanceLine(val points: List<CatalogPlanPoint>, val distances: List<Long>)

/** The sampled centre line of an edge and its height along it (`TrackGeometry`); made by [of]. */
internal class TrackClearanceGeometry private constructor(
    /** The sampled centre line, the `from` node first and the `to` node last, no two neighbours equal. */
    val points: List<CatalogPlanPoint>,
    /** The chainage of each point: 0 first, the edge's length last, strictly increasing. */
    val distances: List<Long>,
    val startHeight: Long,
    val endHeight: Long,
    val profile: TrackClearanceProfile,
) {
    /** The length of the edge, measured in plan. */
    val length: Long get() = distances.last()

    /** Where the point [distance] along the edge from its `from` node lies: `location(at:)`'s position. */
    fun position(distance: Long): TrackClearancePoint {
        require(distance in 0..length) { "position needs a distance along the edge" }
        var low = 0
        var high = distances.size - 2
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (distances[middle] <= distance) low = middle else high = middle - 1
        }
        val a = points[low]
        val b = points[low + 1]
        val piece = distances[low + 1] - distances[low]
        val along = distance - distances[low]
        return TrackClearancePoint(
            a.x + TrackClearanceFixedPoint.roundedDivision((b.x - a.x) * along, piece),
            a.y + TrackClearanceFixedPoint.roundedDivision((b.y - a.y) * along, piece),
            height(distance),
        )
    }

    /** The height of the track [distance] along the edge; it never turns back between the ends. */
    fun height(distance: Long): Long {
        require(distance in 0..length) { "height needs a distance along the edge" }
        val rise = endHeight - startHeight
        if (rise == 0L) return startHeight
        val t0 = profile.startTransition
        val t1 = profile.endTransition
        val steady = 2 * length - t0 - t1
        if (distance < t0) {
            return startHeight + TrackClearanceFixedPoint.roundedDivision(rise * distance * distance, t0 * steady)
        }
        if (distance > length - t1) {
            val back = length - distance
            return startHeight + TrackClearanceFixedPoint.roundedDivision(rise * (t1 * steady - back * back), t1 * steady)
        }
        return startHeight + TrackClearanceFixedPoint.roundedDivision(rise * (2 * distance - t0), steady)
    }

    /**
     * The centre line from [start] to [end] along the edge: the point at
     * [start], every sample strictly between and the point at [end], leaving
     * out one that falls on the one before it.
     */
    fun stretch(start: Long, end: Long): TrackClearanceLine {
        require(start in 0..<end && end <= length) { "stretch needs a stretch of the edge" }
        val points = mutableListOf(position(start).plan)
        val distances = mutableListOf(start)
        fun add(point: CatalogPlanPoint, distance: Long) {
            if (point != points.last()) {
                points += point
                distances += distance
            }
        }
        for (index in this.distances.indices) {
            if (this.distances[index] > start && this.distances[index] < end) add(this.points[index], this.distances[index])
        }
        add(position(end).plan, end)
        return TrackClearanceLine(points, distances)
    }

    companion object {
        /** A curve is sampled into the fewest pieces, a power of two between these, about [SAMPLE_SPACING] long. */
        const val MINIMUM_SAMPLES = 8L
        const val MAXIMUM_SAMPLES = 1_024L
        const val SAMPLE_SPACING = 64L

        /** The largest rise and length a sloping edge may have. */
        const val MAXIMUM_RISE = 1L shl 13
        const val MAXIMUM_SLOPING_LENGTH = 1L shl 24

        /**
         * The centre line of an edge from [start] to [end], or `null` if a
         * train cannot run along it: a point beyond the limit, both ends at
         * one place in plan, a control point on its end, a line that doubles
         * back on itself, or a profile that does not fit.
         */
        fun of(
            start: TrackClearancePoint,
            end: TrackClearancePoint,
            curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
            profile: TrackClearanceProfile = TrackClearanceProfile(),
        ): TrackClearanceGeometry? {
            if (!start.isWithinLimits || !end.isWithinLimits || start.plan == end.plan) return null
            val p0 = start.plan
            val p3 = end.plan
            val plan = when (curve) {
                TrackClearanceCurve.Straight -> listOf(p0, p3)
                is TrackClearanceCurve.Cubic -> {
                    val (c1, c2) = curve
                    if (curve.controlPoints.any { !TrackClearancePoint.isWithinLimits(it) } || c1 == p0 || c2 == p3) return null
                    samples(p0, c1, c2, p3)
                }
            }
            val distances = mutableListOf(0L)
            for (index in 1..plan.lastIndex) {
                val piece = TrackClearanceVector.between(plan[index - 1], plan[index])
                if (index >= 2 && piece.dot(TrackClearanceVector.between(plan[index - 2], plan[index - 1])) <= 0) return null
                distances += distances[index - 1] + piece.length
            }
            val length = distances.last()
            val rise = end.z - start.z
            val t0 = profile.startTransition
            val t1 = profile.endTransition
            if (t0 < 0 || t1 < 0 || t0 > length || t1 > length - t0) return null
            if (rise == 0L) {
                if (t0 != 0L || t1 != 0L) return null
            } else if (Math.abs(rise) > MAXIMUM_RISE || length > MAXIMUM_SLOPING_LENGTH) {
                return null
            }
            return TrackClearanceGeometry(plan, distances, start.z, end.z, profile)
        }

        /** The sampled points of a cubic curve, repeated neighbours dropped. */
        private fun samples(p0: CatalogPlanPoint, c1: CatalogPlanPoint, c2: CatalogPlanPoint, p3: CatalogPlanPoint): List<CatalogPlanPoint> {
            val polygon = TrackClearanceVector.between(p0, c1).length +
                TrackClearanceVector.between(c1, c2).length + TrackClearanceVector.between(c2, p3).length
            var count = MINIMUM_SAMPLES
            var shift = 9 // 3 * log2(count)
            while (count < MAXIMUM_SAMPLES && count * SAMPLE_SPACING < polygon) {
                count *= 2
                shift += 3
            }
            val points = mutableListOf(p0)
            for (step in 1..count) {
                val rest = count - step
                val w0 = rest * rest * rest
                val w1 = 3 * rest * rest * step
                val w2 = 3 * rest * step * step
                val w3 = step * step * step
                val point = CatalogPlanPoint(
                    TrackClearanceFixedPoint.roundedShift(w0 * p0.x + w1 * c1.x + w2 * c2.x + w3 * p3.x, shift),
                    TrackClearanceFixedPoint.roundedShift(w0 * p0.y + w1 * c1.y + w2 * c2.y + w3 * p3.y, shift),
                )
                if (point != points.last()) points += point
            }
            return points
        }
    }
}

/** An edge's box in plan and the heights it runs between (`PlanBox`). */
internal data class TrackClearanceBox(
    val minimum: CatalogPlanPoint,
    val maximum: CatalogPlanPoint,
    val lowest: Long,
    val highest: Long,
) {
    /** Whether the two boxes meet in plan, edges included. */
    fun meets(other: TrackClearanceBox): Boolean =
        TrackClearanceEngine.boxesMeet(minimum, maximum, other.minimum, other.maximum)

    /**
     * Whether some point of the one edge can be less than the track spacing in
     * plan and less than the clearance in height from some point of the other.
     */
    fun mayComeClose(other: TrackClearanceBox): Boolean {
        val w = TrackFoulingEngine.TRACK_SPACING
        return minimum.x - w < other.maximum.x && other.minimum.x - w < maximum.x &&
            minimum.y - w < other.maximum.y && other.minimum.y - w < maximum.y &&
            lowest - other.highest < TrackClearanceEngine.OVERHEAD_CLEARANCE &&
            other.lowest - highest < TrackClearanceEngine.OVERHEAD_CLEARANCE
    }

    companion object {
        /**
         * Every pair of [boxes] (by index, the lower first) whose boxes, each
         * widened by [margin] in plan, meet, edges included, in order.
         */
        fun pairsInReach(boxes: List<TrackClearanceBox>, margin: Long): List<Pair<Int, Int>> {
            val order = boxes.indices.sortedWith(compareBy({ boxes[it].minimum.x }, { it }))
            val pairs = mutableListOf<Pair<Int, Int>>()
            for ((k, i) in order.withIndex()) {
                val box = boxes[i]
                for (next in k + 1..order.lastIndex) {
                    val j = order[next]
                    val other = boxes[j]
                    if (other.minimum.x > box.maximum.x + 2 * margin) break
                    if (box.minimum.y > other.maximum.y + 2 * margin || other.minimum.y > box.maximum.y + 2 * margin) continue
                    pairs += if (i < j) i to j else j to i
                }
            }
            return pairs.sortedWith(compareBy({ it.first }, { it.second }))
        }
    }
}

/** An edge as the clearance rules see it (`ClearanceShape`). */
internal class TrackClearanceShape(
    val from: Long,
    val to: Long,
    curve: TrackClearanceCurve,
    val geometry: TrackClearanceGeometry,
    /** The stretches of the edge in a tunnel, in order (decision 1709); none when its structure is not known. */
    val underground: List<TrackClearanceTunnel> = emptyList(),
) {
    /**
     * The smallest box in plan that holds the end nodes and the control
     * points, so every sample too, and the lowest and highest the edge runs:
     * its ends, as its height never turns back.
     */
    val box: TrackClearanceBox

    init {
        val corners = listOf(geometry.points.first(), geometry.points.last()) + curve.controlPoints
        box = TrackClearanceBox(
            CatalogPlanPoint(corners.minOf { it.x }, corners.minOf { it.y }),
            CatalogPlanPoint(corners.maxOf { it.x }, corners.maxOf { it.y }),
            lowest = minOf(geometry.startHeight, geometry.endHeight),
            highest = maxOf(geometry.startHeight, geometry.endHeight),
        )
    }

    /**
     * Whether the edge is in a tunnel at [chainage]. A portal (where a stretch
     * ends short of the edge's end) is not underground; a stretch that reaches
     * the edge's end holds that end.
     */
    fun isUnderground(chainage: Long): Boolean = underground.any { stretch ->
        chainage in stretch.start..stretch.end &&
            !(chainage == stretch.start && chainage != 0L) &&
            !(chainage == stretch.end && chainage != geometry.length)
    }

    /** The clearance the point [s] along this edge and the point [t] along [other] must keep. */
    fun requiredClearance(s: Long, other: TrackClearanceShape, t: Long): Long =
        if (isUnderground(s) && other.isUnderground(t)) {
            TrackClearanceEngine.COMPACT_CLEARANCE
        } else {
            TrackClearanceEngine.OVERHEAD_CLEARANCE
        }

    companion object {
        /** The tunnel stretches of an edge [length] long of [structure] with [sections] (empty for an explicit structure). */
        fun underground(
            structure: TrackClearanceStructure,
            sections: List<TrackClearanceSection>,
            length: Long,
        ): List<TrackClearanceTunnel> {
            if (sections.isEmpty()) {
                return if (structure == TrackClearanceStructure.TUNNEL) listOf(TrackClearanceTunnel(0, length)) else emptyList()
            }
            val stretches = mutableListOf<TrackClearanceTunnel>()
            var lengths = 0L
            for (section in sections) {
                val start = minOf(length, lengths * TrackClearanceEngine.TRACK_PRICING_LENGTH)
                lengths += section.lengths
                val end = minOf(length, lengths * TrackClearanceEngine.TRACK_PRICING_LENGTH)
                if (section.kind != TrackClearanceSectionKind.TUNNEL) continue
                val last = stretches.lastOrNull()
                if (last != null && last.end == start) {
                    stretches[stretches.lastIndex] = TrackClearanceTunnel(last.start, end)
                } else {
                    stretches += TrackClearanceTunnel(start, end)
                }
            }
            return stretches
        }
    }
}

/** A node of the track network and where it stands (`TrackNode`). */
internal data class TrackClearanceNode(val id: Long, val position: TrackClearancePoint)

/** An edge of the track network: its end nodes, its shape and what carries it (`TrackEdge`). */
internal data class TrackClearanceEdge(
    val id: Long,
    val from: Long,
    val to: Long,
    val curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
    val profile: TrackClearanceProfile = TrackClearanceProfile(),
    val structure: TrackClearanceStructure = TrackClearanceStructure.SURFACE,
    /** An automatic edge's sections; empty for an explicit structure. */
    val sections: List<TrackClearanceSection> = emptyList(),
)

/** A snapshot of the track network: what the clearance and fouling rules read of `RailwayNetwork`. */
internal class TrackClearanceNetwork(
    nodes: List<TrackClearanceNode>,
    /** The edges in ascending order, as GameCore keeps them. */
    val edges: List<TrackClearanceEdge>,
    platforms: List<BlockSectionsPlatform> = emptyList(),
    /** Gives an edge's shape, by its id: worked out here, or as it was the last time. */
    geometryOf: (Long, () -> TrackClearanceGeometry?) -> TrackClearanceGeometry? = { _, make -> make() },
) {
    private val nodesByID = nodes.associateBy { it.id }
    private val edgesByID = edges.associateBy { it.id }
    private val edgesByNode: Map<Long, List<TrackClearanceEdge>>
    private val shapes: Map<Long, TrackClearanceShape>

    /** Cut when first asked for: laying a line asks for shapes only. */
    private val edgeSpans: Map<Long, List<BlockSectionsSpan>> by lazy {
        val platformsByEdge = platforms.groupBy { it.edge }
        edges.associate { edge -> edge.id to BlockSectionsEngine.spans(edge.id, length(edge.id), platformsByEdge[edge.id].orEmpty()) }
    }

    init {
        require(edges.zipWithNext().all { (one, next) -> one.id < next.id }) { "A network's edges are in ascending order." }
        shapes = edges.associate { edge ->
            val from = requireNotNull(nodesByID[edge.from]) { "Edge ${edge.id} has no node ${edge.from}." }
            val to = requireNotNull(nodesByID[edge.to]) { "Edge ${edge.id} has no node ${edge.to}." }
            val geometry = requireNotNull(geometryOf(edge.id) { TrackClearanceGeometry.of(from.position, to.position, edge.curve, edge.profile) }) {
                "Edge ${edge.id} has no geometry."
            }
            val underground = TrackClearanceShape.underground(edge.structure, edge.sections, geometry.length)
            edge.id to TrackClearanceShape(edge.from, edge.to, edge.curve, geometry, underground)
        }
        val ends = mutableMapOf<Long, MutableList<TrackClearanceEdge>>()
        for (edge in edges) for (node in listOf(edge.from, edge.to)) ends.getOrPut(node) { mutableListOf() } += edge
        edgesByNode = ends
    }

    fun node(id: Long): TrackClearanceNode? = nodesByID[id]

    fun edge(id: Long): TrackClearanceEdge? = edgesByID[id]

    /** The edges that end at node [id]. */
    fun edgesAt(id: Long): List<TrackClearanceEdge> = edgesByNode[id].orEmpty()

    /** The shape of edge [id] for the clearance rules, or `null` if there is no such edge (`clearanceShape(of:)`). */
    fun shape(id: Long): TrackClearanceShape? = shapes[id]

    /** The length of edge [id], which is on the network. */
    fun length(id: Long): Long = shapes.getValue(id).geometry.length

    /** The spans of edge [id], cut at its platforms' ends, in order along it; none when it is not on the network. */
    fun spans(id: Long): List<BlockSectionsSpan> = edgeSpans[id].orEmpty()
}

/** Where two pieces meet: the chainage along each edge. */
internal data class TrackClearanceMeeting(val a: Long, val b: Long)

/** Up to [TrackClearanceEngine.RUN_LENGTH] pieces (or checkpoints) one after another, and the box that holds them all. */
internal data class TrackClearanceRun(val pieces: List<Int>, val minimum: CatalogPlanPoint, val maximum: CatalogPlanPoint) {
    /** Whether the two boxes meet, edges included. */
    fun meets(other: TrackClearanceRun): Boolean =
        TrackClearanceEngine.boxesMeet(minimum, maximum, other.minimum, other.maximum)
}

/** The rules of decisions 30 and 1709. */
internal object TrackClearanceEngine {
    /** The clearance, rail to rail, where the lower track may carry an overhead line: 8 m (`TrackStructure.overheadClearance`). */
    const val OVERHEAD_CLEARANCE = 512L

    /** The clearance, rail to rail, between two tunnels: 6 m (`TrackStructure.compactClearance`). */
    const val COMPACT_CLEARANCE = 384L

    /** How far from a node two edges that end there may meet at any height: 16 m (`RailwayNetwork.junctionZone`). */
    const val JUNCTION_ZONE = BlockSectionsEngine.JUNCTION_ZONE

    /** The length one lot of an automatic edge's sections covers: 16 m (`ConstructionCosts.trackPricingLength`). */
    const val TRACK_PRICING_LENGTH = 1_024L

    /** How many pieces a run holds (`TrackClearance.runLength`). */
    const val RUN_LENGTH = 16

    /**
     * Whether edges [a] and [b] are clear of each other: wherever their centre
     * lines meet in plan, all of one's heights at the meeting points of two
     * pieces are at least the clearance above all of the other's (the most any
     * of those points asks). Not checked within [JUNCTION_ZONE] of a node both
     * end at.
     */
    fun isClear(a: TrackClearanceShape, b: TrackClearanceShape): Boolean {
        if (!a.box.meets(b.box)) return true
        if (a.box.lowest - b.box.highest >= OVERHEAD_CLEARANCE || b.box.lowest - a.box.highest >= OVERHEAD_CLEARANCE) return true
        val shared = setOf(a.from, a.to) intersect setOf(b.from, b.to)
        val first = stretch(a, shared) ?: return true
        val second = stretch(b, shared) ?: return true
        // Only pieces within the other edge's box can meet it, and only pieces
        // in runs whose boxes meet.
        val firstRuns = runs(first.points, pieces(first.points, b.box))
        val secondRuns = runs(second.points, pieces(second.points, a.box))
        for (firstRun in firstRuns) {
            for (secondRun in secondRuns) {
                if (!firstRun.meets(secondRun)) continue
                for (i in firstRun.pieces) {
                    for (j in secondRun.pieces) {
                        if (!isPieceClear(a, first, i, b, second, j)) return false
                    }
                }
            }
        }
        return true
    }

    /** Whether piece [i] of [first], part of [a], keeps the clearance where it meets piece [j] of [second], part of [b]. */
    private fun isPieceClear(
        a: TrackClearanceShape, first: TrackClearanceLine, i: Int,
        b: TrackClearanceShape, second: TrackClearanceLine, j: Int,
    ): Boolean {
        val p = first.points[i]
        val q = first.points[i + 1]
        val r = second.points[j]
        val s = second.points[j + 1]
        if (minOf(p.x, q.x) > maxOf(r.x, s.x) || minOf(r.x, s.x) > maxOf(p.x, q.x) ||
            minOf(p.y, q.y) > maxOf(r.y, s.y) || minOf(r.y, s.y) > maxOf(p.y, q.y)
        ) {
            return true
        }
        val meetings = meetingPoints(
            p, q, first.distances[i], first.distances[i + 1],
            r, s, second.distances[j], second.distances[j + 1],
        )
        if (meetings.isEmpty()) return true
        val heightsA = meetings.map { a.geometry.height(it.a) }
        val heightsB = meetings.map { b.geometry.height(it.b) }
        val clearance = meetings.maxOf { a.requiredClearance(it.a, b, it.b) }
        return heightsA.min() - heightsB.max() >= clearance || heightsB.min() - heightsA.max() >= clearance
    }

    /** The pieces [pieces] of [points] (each the index of its first point) cut into runs of [RUN_LENGTH], in order. */
    fun runs(points: List<CatalogPlanPoint>, pieces: List<Int>): List<TrackClearanceRun> =
        pieces.chunked(RUN_LENGTH) { run ->
            val held = run.flatMap { listOf(points[it], points[it + 1]) }
            // The list `chunked` hands over is only valid here: keep a copy.
            TrackClearanceRun(
                run.toList(),
                CatalogPlanPoint(held.minOf { it.x }, held.minOf { it.y }),
                CatalogPlanPoint(held.maxOf { it.x }, held.maxOf { it.y }),
            )
        }

    /** Whether two boxes in plan meet, edges included. */
    fun boxesMeet(minimum: CatalogPlanPoint, maximum: CatalogPlanPoint, otherMinimum: CatalogPlanPoint, otherMaximum: CatalogPlanPoint): Boolean =
        minimum.x <= otherMaximum.x && otherMinimum.x <= maximum.x && minimum.y <= otherMaximum.y && otherMinimum.y <= maximum.y

    /** The index of the first point of every piece of [points] whose box meets [box] in plan. */
    private fun pieces(points: List<CatalogPlanPoint>, box: TrackClearanceBox): List<Int> = (0..<points.lastIndex).filter { i ->
        val p = points[i]
        val q = points[i + 1]
        minOf(p.x, q.x) <= box.maximum.x && box.minimum.x <= maxOf(p.x, q.x) &&
            minOf(p.y, q.y) <= box.maximum.y && box.minimum.y <= maxOf(p.y, q.y)
    }

    /**
     * The part of [shape]'s centre line checked against an edge that shares the
     * nodes [shared] with it: all of it, less [JUNCTION_ZONE] at each shared
     * end; `null` when nothing is left.
     */
    private fun stretch(shape: TrackClearanceShape, shared: Set<Long>): TrackClearanceLine? {
        val length = shape.geometry.length
        val start = if (shape.from in shared) JUNCTION_ZONE else 0
        val end = if (shape.to in shared) length - JUNCTION_ZONE else length
        return if (start < end) shape.geometry.stretch(start, end) else null
    }

    /**
     * Where piece [p]–[q] of one edge (chainages [aStart] to [aEnd]) meets
     * piece [r]–[s] of another ([bStart] to [bEnd]); empty when they do not.
     * A crossing gives one point; otherwise every end of one piece that lies on
     * the other is a meeting point.
     */
    fun meetingPoints(
        p: CatalogPlanPoint, q: CatalogPlanPoint, aStart: Long, aEnd: Long,
        r: CatalogPlanPoint, s: CatalogPlanPoint, bStart: Long, bEnd: Long,
    ): List<TrackClearanceMeeting> {
        val d1 = orientation(p, q, r)
        val d2 = orientation(p, q, s)
        val d3 = orientation(r, s, p)
        val d4 = orientation(r, s, q)
        if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
            return listOf(
                TrackClearanceMeeting(
                    aStart + TrackClearanceFixedPoint.roundedProduct(Math.abs(d3), aEnd - aStart, Math.abs(d3) + Math.abs(d4)),
                    bStart + TrackClearanceFixedPoint.roundedProduct(Math.abs(d1), bEnd - bStart, Math.abs(d1) + Math.abs(d2)),
                ),
            )
        }
        val meetings = mutableListOf<TrackClearanceMeeting>()
        if (d1 == 0L && lies(r, p, q)) meetings += TrackClearanceMeeting(chainage(r, p, q, aStart, aEnd), bStart)
        if (d2 == 0L && lies(s, p, q)) meetings += TrackClearanceMeeting(chainage(s, p, q, aStart, aEnd), bEnd)
        if (d3 == 0L && lies(p, r, s)) meetings += TrackClearanceMeeting(aStart, chainage(p, r, s, bStart, bEnd))
        if (d4 == 0L && lies(q, r, s)) meetings += TrackClearanceMeeting(aEnd, chainage(q, r, s, bStart, bEnd))
        return meetings
    }

    /** Which side of the line from [p] through [q] the point [r] lies: positive, negative, or 0 on the line. */
    private fun orientation(p: CatalogPlanPoint, q: CatalogPlanPoint, r: CatalogPlanPoint): Long =
        TrackClearanceVector.between(p, q).cross(TrackClearanceVector.between(p, r))

    /** Whether [x], on the line through [p] and [q], lies between them. */
    private fun lies(x: CatalogPlanPoint, p: CatalogPlanPoint, q: CatalogPlanPoint): Boolean =
        x.x in minOf(p.x, q.x)..maxOf(p.x, q.x) && x.y in minOf(p.y, q.y)..maxOf(p.y, q.y)

    /** The chainage of [x], which lies on the piece from [p] ([start]) to [q] ([end]), rounded, halves up. */
    private fun chainage(x: CatalogPlanPoint, p: CatalogPlanPoint, q: CatalogPlanPoint, start: Long, end: Long): Long {
        val way = TrackClearanceVector.between(p, q)
        return start + TrackClearanceFixedPoint.roundedProduct(TrackClearanceVector.between(p, x).dot(way), end - start, way.dot(way))
    }

    /**
     * The lowest numbered edge of [network] that a new edge from node [from] to
     * node [to] shaped by [curve] into [geometry] would meet without clearance,
     * or `null`. Without [structure] and [sections] it keeps the overhead
     * clearance everywhere.
     *
     * Swift looks up the edges near the new one in a grid; asking every edge's
     * box in ascending order gives the same answer.
     */
    fun firstConflict(
        network: TrackClearanceNetwork,
        from: Long,
        to: Long,
        curve: TrackClearanceCurve,
        geometry: TrackClearanceGeometry,
        structure: TrackClearanceStructure = TrackClearanceStructure.SURFACE,
        sections: List<TrackClearanceSection> = emptyList(),
    ): Long? {
        val underground = TrackClearanceShape.underground(structure, sections, geometry.length)
        val shape = TrackClearanceShape(from, to, curve, geometry, underground)
        return network.edges.firstOrNull { edge -> network.shape(edge.id)?.let { !isClear(shape, it) } ?: false }?.id
    }

    /** The first two edges of [network], in order, that meet without clearance, or `null`: what a save is refused for. */
    fun firstConflictingPair(network: TrackClearanceNetwork): Pair<Long, Long>? {
        val shapes = network.edges.mapNotNull { edge -> network.shape(edge.id)?.let { edge.id to it } }
        val boxes = shapes.map { it.second.box }
        for ((i, j) in TrackClearanceBox.pairsInReach(boxes, margin = 0)) {
            if (boxes[i].meets(boxes[j]) && !isClear(shapes[i].second, shapes[j].second)) return shapes[i].first to shapes[j].first
        }
        return null
    }
}
