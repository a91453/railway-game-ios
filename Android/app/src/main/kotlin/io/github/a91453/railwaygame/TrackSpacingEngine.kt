package io.github.a91453.railwaygame

/*
 * Decision 2166 (Android port of ARCHITECTURE decision 52, and of decisions
 * 1709 and 1896 where they touch it): the spacing between tracks side by
 * side, `Sources/GameCore/Geometry/TrackSpacing.swift`, rule for rule.
 *
 * Two edges at one level keep their centre lines at least 4 m apart in plan;
 * with the clearance between them one may lie over the other. Closer than
 * that is allowed only between points within [TrackSpacing.PARTING_REACH] of
 * each other along the track too: there the two are one junction's tracks
 * parting, not two tracks laid too close.
 *
 * The parts of that Swift file the fouling rules ask are ported already
 * (decision 2141) and used from there, not written again: [TrackClearanceBox]
 * (iOS `PlanBox`), [TrackFoulingPrepared] (`TrackSpacing.Prepared`),
 * [TrackFoulingEnds] (`TrackSpacing.Ends`), and [TrackFoulingEngine]'s
 * `checkpoints` and `closePoint`. The near edges come from decision 2148's
 * [TrackEdgeGrid].
 *
 * Pure values, exact whole numbers: GameCore stays the one authority for a
 * running game. Where Swift changes the network in place this returns the new
 * value; where Swift stops on a precondition this throws
 * [IllegalArgumentException].
 */

/** A pair of edges, the lower numbered first (iOS `TrackEdgePair`), made by [of]. */
@ConsistentCopyVisibility
internal data class TrackEdgePair private constructor(val first: Long, val second: Long) : Comparable<TrackEdgePair> {
    /** Whether [edge] is one of the two. */
    operator fun contains(edge: Long): Boolean = first == edge || second == edge

    override fun compareTo(other: TrackEdgePair): Int =
        if (first != other.first) first.compareTo(other.first) else second.compareTo(other.second)

    companion object {
        /** The pair of two different edges, in either order. */
        fun of(a: Long, b: Long): TrackEdgePair {
            require(a != b) { "a pair of edges needs two different edges" }
            return if (a < b) TrackEdgePair(a, b) else TrackEdgePair(b, a)
        }
    }
}

/** The rule of decision 52 for two edges (iOS `TrackSpacing`). */
internal object TrackSpacing {
    /**
     * How far apart along the track two points closer than the track spacing
     * may be: 512 m (`RailwayNetwork.partingReach`).
     */
    const val PARTING_REACH: Long = 32_768

    /**
     * Whether edges [a] and [b] keep the spacing: no checkpoint of either is
     * close to a piece of the other at a point more than [PARTING_REACH] from
     * it along the track. [distance] gives the length of the shortest way along
     * the track between two nodes, `null` when it is longer than the reach.
     */
    fun isSpaced(a: TrackClearanceShape, b: TrackClearanceShape, distance: (Long, Long) -> Long?): Boolean {
        if (!a.box.mayComeClose(b.box)) return true
        val ends = TrackFoulingEnds.between(a, b, distance)
        return keepsAway(a, b, ends) && keepsAway(b, a, ends.swapped)
    }

    /** The same answer for two edges whose checkpoints and pieces were worked out beforehand. */
    fun isSpaced(a: TrackFoulingPrepared, b: TrackFoulingPrepared, distance: (Long, Long) -> Long?): Boolean {
        if (!a.shape.box.mayComeClose(b.shape.box)) return true
        val ends = TrackFoulingEnds.between(a.shape, b.shape, distance)
        return keepsAway(a, b, ends) && keepsAway(b, a, ends.swapped)
    }

    private fun keepsAway(a: TrackFoulingPrepared, b: TrackFoulingPrepared, ends: TrackFoulingEnds): Boolean =
        closePoints(a, b) { s, t -> ends.isWithin(PARTING_REACH, s, a.shape.geometry.length, t, b.shape.geometry.length) }

    /** Whether no checkpoint of [a] is close to a piece of [b] at a point beyond the reach along the track. */
    private fun keepsAway(a: TrackClearanceShape, b: TrackClearanceShape, ends: TrackFoulingEnds): Boolean {
        val pieces = Pieces(b, near = a)
        if (pieces.indices.isEmpty()) return true
        val length = a.geometry.length
        return TrackFoulingEngine.checkpoints(length).all { s ->
            closePieces(a.geometry.position(s), a.isUnderground(s), pieces)
                .all { t -> ends.isWithin(PARTING_REACH, s, length, t, b.geometry.length) }
        }
    }

    /**
     * Goes through the checkpoints of [a] close to a piece of [b], and the
     * chainage along [b] of each such piece's point nearest them, until [body]
     * answers `false`; whether it never did. The same pairs as [closePieces]
     * finds, in another order: only runs whose boxes come within the spacing
     * of each other are tried.
     */
    fun closePoints(a: TrackFoulingPrepared, b: TrackFoulingPrepared, body: (Long, Long) -> Boolean): Boolean {
        val w = TrackFoulingEngine.TRACK_SPACING
        val deep = a.checkpointsUnderground.isNotEmpty() && b.shape.underground.isNotEmpty()
        for (checkpointRun in a.checkpointRuns) {
            for (pieceRun in b.pieceRuns) {
                if (pieceRun.minimum.x - w >= checkpointRun.maximum.x || checkpointRun.minimum.x >= pieceRun.maximum.x + w ||
                    pieceRun.minimum.y - w >= checkpointRun.maximum.y || checkpointRun.minimum.y >= pieceRun.maximum.y + w
                ) {
                    continue
                }
                val pieces = pieceRun.pieces.filter { Pieces.isNear(it, b.shape, a.shape) }
                for (c in checkpointRun.pieces) {
                    val (s, position) = a.checkpoints[c]
                    val underground = deep && a.checkpointsUnderground[c]
                    for (piece in pieces) {
                        val t = TrackFoulingEngine.closePoint(position, underground, piece, b.shape) ?: continue
                        if (!body(s, t)) return false
                    }
                }
            }
        }
        return true
    }

    /**
     * Where [point] is close to the edge whose [pieces] these are: for each
     * piece less than the track spacing from it in plan where the edge is less
     * than the clearance above or below it, the chainage of the piece's point
     * nearest it, in order along the edge.
     */
    fun closePieces(point: TrackClearancePoint, underground: Boolean, pieces: Pieces): List<Long> =
        pieces.near(point.plan).mapNotNull { TrackFoulingEngine.closePoint(point, underground, it, pieces.shape) }

    /**
     * The pieces of [shape]'s centre line that come within the track spacing of
     * another edge's box, filed by the cells of the plan that hold every point
     * less than the spacing from them (iOS `TrackSpacing.Pieces`). Only a way
     * to find them faster: which pieces are close does not depend on it.
     */
    class Pieces(val shape: TrackClearanceShape, near: TrackClearanceShape) {
        /** The pieces filed, each the index of its first point, in order. */
        val indices: List<Int> = (0..<shape.geometry.points.lastIndex).filter { isNear(it, shape, near) }

        private val cells: Map<Cell, List<Int>> = HashMap<Cell, MutableList<Int>>().apply {
            val points = shape.geometry.points
            for (i in indices) {
                for (cell in cells(points[i], points[i + 1], TrackFoulingEngine.TRACK_SPACING)) getOrPut(cell) { mutableListOf() } += i
            }
        }

        /** The pieces that may be less than the spacing from [point], in order along the edge. */
        fun near(point: CatalogPlanPoint): List<Int> = cells[Cell.of(point)].orEmpty()

        /** A square of the plan, [CELL_SIZE] a side. */
        data class Cell(val x: Long, val y: Long) {
            companion object {
                /** The cell [point] lies in. */
                fun of(point: CatalogPlanPoint) = Cell(cell(point.x), cell(point.y))

                /** [v] divided by [CELL_SIZE], rounded down. */
                fun cell(v: Long): Long = Math.floorDiv(v, CELL_SIZE)
            }
        }

        companion object {
            const val CELL_SIZE: Long = 1_024

            /** Whether piece [i] of [shape] comes within the spacing of [other]'s box. */
            fun isNear(i: Int, shape: TrackClearanceShape, other: TrackClearanceShape): Boolean {
                val w = TrackFoulingEngine.TRACK_SPACING
                val p = shape.geometry.points[i]
                val q = shape.geometry.points[i + 1]
                val box = other.box
                return minOf(p.x, q.x) - w < box.maximum.x && box.minimum.x - w < maxOf(p.x, q.x) &&
                    minOf(p.y, q.y) - w < box.maximum.y && box.minimum.y - w < maxOf(p.y, q.y)
            }

            /**
             * The cells a point less than [w] from the piece from [p] to [q] can
             * lie in: column by column, the rows the piece runs through within
             * [w] of the column, widened by [w]. As many as the piece is long,
             * not as its box is large. Within the coordinate limit the products
             * stay below 2^61.
             */
            fun cells(p: CatalogPlanPoint, q: CatalogPlanPoint, w: Long): List<Cell> {
                val (left, right) = if (p.x <= q.x) p to q else q to p
                val run = right.x - left.x
                val rise = right.y - left.y
                fun below(x: Long): Long = left.y + Math.floorDiv((x - left.x) * rise, run)
                fun above(x: Long): Long = left.y - Math.floorDiv(-(x - left.x) * rise, run)
                val found = mutableListOf<Cell>()
                for (column in Cell.cell(left.x - w)..Cell.cell(right.x + w)) {
                    val low = maxOf(left.x, column * CELL_SIZE - w)
                    val high = minOf(right.x, (column + 1) * CELL_SIZE + w)
                    if (low > high) continue
                    val bottom = if (run == 0L) minOf(left.y, right.y) else minOf(below(low), below(high))
                    val top = if (run == 0L) maxOf(left.y, right.y) else maxOf(above(low), above(high))
                    for (row in Cell.cell(bottom - w)..Cell.cell(top + w)) found += Cell(column, row)
                }
                return found
            }
        }
    }
}

/**
 * The spacing rules over a snapshot of the track network (iOS
 * `RailwayNetwork`'s extension): [track], and the pairs of edges too close
 * that were built before the rule, in order, which no new edge may add to.
 */
internal class TrackSpacingNetwork(val track: TrackClearanceNetwork, val spacingExemptions: List<TrackEdgePair> = emptyList()) {
    /** The edges by where they lie in plan (iOS `edgeGrid`). */
    private val grid: TrackEdgeGrid by lazy {
        TrackEdgeGrid().also { grid ->
            for (edge in track.edges) planBox(edge)?.let { grid.insert(edge.id, TrackEdgeGridBox(it.minimum, it.maximum)) }
        }
    }

    /** The edges that may come close to [box], in ascending order. */
    private fun edgesNear(box: TrackClearanceBox): List<TrackClearanceEdge> =
        grid.edgesNear(TrackEdgeGridBox(box.minimum, box.maximum), TrackFoulingEngine.TRACK_SPACING).mapNotNull(track::edge)

    /**
     * The length of the shortest way along the track from node [start] to every
     * node at most [reach] from it, by edges in either direction whatever they
     * join; [without] an edge, as if it had been removed.
     */
    fun trackDistances(start: Long, reach: Long, without: Long? = null): Map<Long, Long> {
        val settled = HashMap<Long, Long>()
        val frontier = hashMapOf(start to 0L)
        while (true) {
            val (node, distance) = frontier.entries.minWithOrNull(compareBy({ it.value }, { it.key }))?.toPair() ?: break
            frontier.remove(node)
            settled[node] = distance
            for (edge in track.edgesAt(node)) {
                if (edge.id == without) continue
                val other = if (edge.from == node) edge.to else edge.from
                val next = distance + track.length(edge.id)
                if (other in settled || next > reach || next >= (frontier[other] ?: Long.MAX_VALUE)) continue
                frontier[other] = next
            }
        }
        return settled
    }

    /** The way between two nodes, `null` when longer than the reach; the ways from each start are worked out once. */
    private fun ways(without: Long? = null): (Long, Long) -> Long? {
        val reach = HashMap<Long, Map<Long, Long>>()
        return { a, b -> reach.getOrPut(a) { trackDistances(a, TrackSpacing.PARTING_REACH, without) }[b] }
    }

    /**
     * The lowest numbered edge that an edge from node [from] to node [to] shaped
     * by [curve] into [geometry] would come closer to than the track spacing
     * beyond the reach along the track, or `null`. The ways along the track are
     * this network's, without the new edge.
     */
    fun firstTooClose(
        from: Long,
        to: Long,
        curve: TrackClearanceCurve,
        geometry: TrackClearanceGeometry,
        structure: TrackClearanceStructure = TrackClearanceStructure.SURFACE,
        sections: List<TrackClearanceSection> = emptyList(),
    ): Long? {
        val underground = TrackClearanceShape.underground(structure, sections, geometry.length)
        val shape = TrackClearanceShape(from, to, curve, geometry, underground)
        val distance = ways()
        return edgesNear(shape.box).firstOrNull { edge ->
            val other = track.shape(edge.id)
            planBox(edge)?.mayComeClose(shape.box) == true && other != null && !TrackSpacing.isSpaced(shape, other, distance)
        }?.id
    }

    /**
     * The lowest numbered edge other than [id] and those in [besides] that edge
     * [id] of this network comes closer to than the track spacing beyond the
     * reach, or `null`: for the parts of a split edge. What it works out is kept
     * in [memo], made for this same network, for the next edge asked.
     */
    fun firstTooClose(id: Long, besides: Set<Long>, memo: TrackSpacingMemo = TrackSpacingMemo(this)): Long? {
        require(memo.network === this) { "a memo is of one network" }
        val box = track.edge(id)?.let(::planBox) ?: return null
        return edgesNear(box).firstOrNull { near ->
            if (near.id == id || near.id in besides || planBox(near)?.mayComeClose(box) != true || !memo.mayTouch(id, near.id)) {
                return@firstOrNull false
            }
            val shape = memo.prepared(id)
            val other = memo.prepared(near.id)
            shape != null && other != null && !TrackSpacing.isSpaced(shape, other, memo::distance)
        }?.id
    }

    /**
     * Every pair of edges closer than the track spacing beyond the reach, in
     * order: what a save's [spacingExemptions] must be.
     */
    fun tooClosePairs(): List<TrackEdgePair> {
        val shapes = track.edges.mapNotNull { edge -> track.shape(edge.id)?.let { edge.id to it } }
        val boxes = shapes.map { it.second.box }
        val prepared = arrayOfNulls<TrackFoulingPrepared>(shapes.size)
        fun edge(i: Int) = prepared[i] ?: TrackFoulingPrepared(shapes[i].second).also { prepared[i] = it }
        val distance = ways()
        return TrackClearanceBox.pairsInReach(boxes, margin = TrackFoulingEngine.TRACK_SPACING)
            .filter { (i, j) -> boxes[i].mayComeClose(boxes[j]) && !TrackSpacing.isSpaced(edge(i), edge(j), distance) }
            .map { (i, j) -> TrackEdgePair.of(shapes[i].first, shapes[j].first) }
    }

    /**
     * The first pair of edges, in order, that removing edge [id] would leave
     * closer than the track spacing beyond the reach and that
     * [spacingExemptions] does not list; `null` when there is none, or no such
     * edge.
     *
     * Removing an edge only makes ways through it longer, and those run within
     * the reach of its ends: only edges ending there are checked, along the
     * network without it.
     */
    fun firstPairLeftTooClose(removing: Long): TrackEdgePair? {
        val removed = track.edge(removing) ?: return null
        val near = trackDistances(removed.from, TrackSpacing.PARTING_REACH).keys + trackDistances(removed.to, TrackSpacing.PARTING_REACH).keys
        val candidates = near.flatMapTo(sortedSetOf<Long>()) { node -> track.edgesAt(node).map { it.id } }
            .apply { remove(removing) }.mapNotNull(track::edge)
        val boxes = candidates.map(::planBox)
        val distance = ways(without = removing)
        for (i in candidates.indices) {
            val a = boxes[i] ?: continue
            for (j in i + 1..candidates.lastIndex) {
                val b = boxes[j] ?: continue
                if (!a.mayComeClose(b)) continue
                val pair = TrackEdgePair.of(candidates[i].id, candidates[j].id)
                if (pair in spacingExemptions) continue
                val first = track.shape(pair.first) ?: continue
                val second = track.shape(pair.second) ?: continue
                if (!TrackSpacing.isSpaced(first, second, distance)) return pair
            }
        }
        return null
    }

    /**
     * [spacingExemptions] without the pairs that keep the spacing now, as a new
     * edge may join them within the reach (iOS `dropSpacedExemptions()`, which
     * changes the network), or that are gone.
     */
    fun exemptionsStillTooClose(): List<TrackEdgePair> {
        val distance = ways()
        return spacingExemptions.filter { pair ->
            val a = track.shape(pair.first)
            val b = track.shape(pair.second)
            a != null && b != null && !TrackSpacing.isSpaced(a, b, distance)
        }
    }

    /**
     * The box in plan [edge]'s centre line stays within, from its end nodes and
     * control points, and the lowest and highest it runs: the box its shape
     * has, without sampling the curve. `null` when a node is missing.
     */
    fun planBox(edge: TrackClearanceEdge): TrackClearanceBox? {
        val from = track.node(edge.from)?.position ?: return null
        val to = track.node(edge.to)?.position ?: return null
        val corners = listOf(from.plan, to.plan) + edge.curve.controlPoints
        return TrackClearanceBox(
            CatalogPlanPoint(corners.minOf { it.x }, corners.minOf { it.y }),
            CatalogPlanPoint(corners.maxOf { it.x }, corners.maxOf { it.y }),
            lowest = minOf(from.z, to.z),
            highest = maxOf(from.z, to.z),
        )
    }
}

/**
 * What the spacing rules work out of [network]'s edges, each once, for the
 * questions asked of that one network (iOS `SpacingMemo`, decision 1896). The
 * shapes themselves are the network's own.
 */
internal class TrackSpacingMemo(val network: TrackSpacingNetwork) {
    private val prepared = HashMap<Long, TrackFoulingPrepared>()
    private val reach = HashMap<Long, Map<Long, Long>>()

    /**
     * Whether some piece of either edge comes within the spacing of the other's
     * box; where none does, no point of one is close to the other and their
     * checkpoints need not be worked out.
     */
    fun mayTouch(a: Long, b: Long): Boolean {
        val first = network.track.shape(a) ?: return false
        val second = network.track.shape(b) ?: return false
        fun comesNear(shape: TrackClearanceShape, other: TrackClearanceShape) =
            (0..<shape.geometry.points.lastIndex).any { TrackSpacing.Pieces.isNear(it, shape, other) }
        return comesNear(first, second) || comesNear(second, first)
    }

    /** Edge [id]'s checkpoints and pieces, or `null` when there is no such edge. */
    fun prepared(id: Long): TrackFoulingPrepared? =
        prepared[id] ?: network.track.shape(id)?.let { shape -> TrackFoulingPrepared(shape).also { prepared[id] = it } }

    /** The shortest way along the track from node [a] to node [b], `null` when longer than the reach. */
    fun distance(a: Long, b: Long): Long? = reach.getOrPut(a) { network.trackDistances(a, TrackSpacing.PARTING_REACH) }[b]
}
