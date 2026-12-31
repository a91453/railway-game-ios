package io.github.a91453.railwaygame

/*
 * Decision 2141 (Android port of decision 53, and of 1709 and 1896 where they
 * touch it): the fouling rules of `Sources/GameCore/Geometry/TrackFouling.swift`,
 * rule for rule, over plain values, with the parts of `TrackSpacing.swift` they
 * ask (checkpoints, close points and the ways along the track).
 *
 * Two points of different edges at one level, less than
 * [TrackFoulingEngine.TRACK_SPACING] apart in plan but more than
 * [TrackFoulingEngine.FOULING_LENGTH] apart along the track, are beside each
 * other: trains on both would touch. The spans of the two edges there foul each
 * other, and under traffic control a train cannot take track that fouls track
 * another train holds.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world: Swift keeps `foulingSpans` in the network, here it comes in
 * and goes out as a value. Which track a train holds comes in too.
 */

/** A piece of track a train can occupy (`TrackResource`). */
internal sealed interface TrackFoulingResource {
    data class Node(val id: Long) : TrackFoulingResource

    data class Span(val span: BlockSectionsSpan) : TrackFoulingResource
}

/** The points [a] along one edge and [b] along another that lie beside each other. */
internal data class TrackFoulingPoints(val a: Long, val b: Long)

/**
 * The shortest ways along the track between the ends of two edges, `from` and
 * `to` of the first by `from` and `to` of the second; `null` where longer than
 * the reach (`TrackSpacing.Ends`).
 */
internal data class TrackFoulingEnds(val ways: List<List<Long?>>) {
    /** The same ways seen from the second edge. */
    val swapped: TrackFoulingEnds
        get() = TrackFoulingEnds(listOf(listOf(ways[0][0], ways[1][0]), listOf(ways[0][1], ways[1][1])))

    /**
     * Whether the point [s] along the first edge ([length] long) is within
     * [limit] along the track of the point [t] along the second ([otherLength]
     * long), out through an end of the first and in through one of the second.
     */
    fun isWithin(limit: Long, s: Long, length: Long, t: Long, otherLength: Long): Boolean {
        for ((i, out) in longArrayOf(s, length - s).withIndex()) {
            for ((j, back) in longArrayOf(t, otherLength - t).withIndex()) {
                val between = ways[i][j] ?: continue
                if (out + between + back <= limit) return true
            }
        }
        return false
    }

    companion object {
        fun between(a: TrackClearanceShape, b: TrackClearanceShape, distance: (Long, Long) -> Long?) =
            TrackFoulingEnds(listOf(a.from, a.to).map { x -> listOf(b.from, b.to).map { y -> if (x == y) 0L else distance(x, y) } })
    }
}

/** An edge's checkpoints where they lie and its pieces, both in runs, worked out once (`TrackSpacing.Prepared`). */
internal class TrackFoulingPrepared(val shape: TrackClearanceShape) {
    /** The chainage of each checkpoint, and where it lies. */
    val checkpoints: List<Pair<Long, TrackClearancePoint>> =
        TrackFoulingEngine.checkpoints(shape.geometry.length).map { it to shape.geometry.position(it) }

    /** Whether each checkpoint is in a tunnel; empty when the edge has none. */
    val checkpointsUnderground: List<Boolean> =
        if (shape.underground.isEmpty()) emptyList() else checkpoints.map { shape.isUnderground(it.first) }

    val checkpointRuns: List<TrackClearanceRun> = checkpoints.indices.chunked(TrackClearanceEngine.RUN_LENGTH).map { run ->
        val held = run.map { checkpoints[it].second }
        TrackClearanceRun(
            run,
            CatalogPlanPoint(held.minOf { it.x }, held.minOf { it.y }),
            CatalogPlanPoint(held.maxOf { it.x }, held.maxOf { it.y }),
        )
    }

    /** Every piece of the sampled centre line, in runs. */
    val pieceRuns: List<TrackClearanceRun> =
        TrackClearanceEngine.runs(shape.geometry.points, (0..<shape.geometry.points.lastIndex).toList())
}

/** The rules of decision 53. */
internal object TrackFoulingEngine {
    /** The least distance in plan between two tracks at one level: 4 m (`RailwayNetwork.trackSpacing`). */
    const val TRACK_SPACING = 256L

    /**
     * The least distance along the track between two points closer than
     * [TRACK_SPACING] at which trains on them stand side by side: 8 m
     * (`RailwayNetwork.foulingLength`). Nearer, they are one stretch of track
     * round a node.
     */
    const val FOULING_LENGTH = 512L

    /** How far apart the checkpoints along an edge are: 1 m (`TrackSpacing.checkpointStep`). */
    const val CHECKPOINT_STEP = 64L

    /** For every span of [network] that fouls spans of other edges, those spans (`workOutFouling()`). */
    fun workOutFouling(network: TrackClearanceNetwork): Map<BlockSectionsSpan, Set<BlockSectionsSpan>> {
        val fouling = mutableMapOf<BlockSectionsSpan, MutableSet<BlockSectionsSpan>>()
        val measured = network.edges.mapNotNull { edge -> network.shape(edge.id)?.let { edge.id to it } }
        val boxes = measured.map { it.second.box }
        val prepared = arrayOfNulls<TrackFoulingPrepared>(measured.size)
        fun edge(i: Int) = prepared[i] ?: TrackFoulingPrepared(measured[i].second).also { prepared[i] = it }
        val distance = distances(network)
        for ((i, j) in TrackClearanceBox.pairsInReach(boxes, margin = TRACK_SPACING)) {
            if (!boxes[i].mayComeClose(boxes[j])) continue
            val points = besidePoints(edge(i), edge(j), FOULING_LENGTH, distance)
            addFouling(network, measured[i].first, measured[j].first, points, fouling)
        }
        return fouling
    }

    /**
     * [foulingSpans] again after a change that can only change it between pairs
     * of edges at least one of which is in [changed], [network] being the
     * network after it: everything else is kept. The same as [workOutFouling].
     */
    fun foulingAfterChange(
        network: TrackClearanceNetwork,
        foulingSpans: Map<BlockSectionsSpan, Set<BlockSectionsSpan>>,
        changed: Set<Long>,
    ): Map<BlockSectionsSpan, Set<BlockSectionsSpan>> {
        val fouling = foulingSpans.mapValuesTo(mutableMapOf()) { it.value.toMutableSet() }
        for ((span, partners) in foulingSpans) {
            if (span.edge !in changed) continue
            fouling.remove(span)
            for (partner in partners) {
                if (partner.edge in changed) continue
                val kept = fouling[partner] ?: continue
                kept.remove(span)
                if (kept.isEmpty()) fouling.remove(partner)
            }
        }
        addFouling(network, changed, fouling)
        return fouling
    }

    /**
     * The edges whose fouling a way along the track through node [a] or [b] can
     * change: those with an end within [FOULING_LENGTH] of either.
     */
    fun edgesNear(network: TrackClearanceNetwork, a: Long, b: Long): Set<Long> =
        edgesEndingAt(network, trackDistances(network, a, FOULING_LENGTH).keys + trackDistances(network, b, FOULING_LENGTH).keys)

    /** [edgesNear] for a batch of nodes at once, with one search from all of them. */
    fun edgesNear(network: TrackClearanceNetwork, starts: Set<Long>): Set<Long> =
        if (starts.isEmpty()) emptySet() else edgesEndingAt(network, trackDistances(network, starts, FOULING_LENGTH).keys)

    /** The length of the shortest way along the track from node [start] to every node at most [reach] from it. */
    fun trackDistances(network: TrackClearanceNetwork, start: Long, reach: Long): Map<Long, Long> =
        trackDistances(network, setOf(start), reach)

    private fun trackDistances(network: TrackClearanceNetwork, starts: Set<Long>, reach: Long): Map<Long, Long> {
        val settled = mutableMapOf<Long, Long>()
        val frontier = starts.associateWithTo(mutableMapOf()) { 0L }
        while (true) {
            val (node, distance) = frontier.entries.minWithOrNull(compareBy({ it.value }, { it.key }))?.toPair() ?: break
            frontier.remove(node)
            settled[node] = distance
            for (edge in network.edgesAt(node)) {
                val other = if (edge.from == node) edge.to else edge.from
                val next = distance + network.length(edge.id)
                if (other in settled || next > reach || next >= (frontier[other] ?: Long.MAX_VALUE)) continue
                frontier[other] = next
            }
        }
        return settled
    }

    private fun edgesEndingAt(network: TrackClearanceNetwork, nodes: Set<Long>): Set<Long> =
        nodes.flatMapTo(mutableSetOf()) { node -> network.edgesAt(node).map { it.id } }

    /** The way along [network] between two nodes, `null` when longer than [FOULING_LENGTH]; each start worked out once. */
    private fun distances(network: TrackClearanceNetwork): (Long, Long) -> Long? {
        val reach = mutableMapOf<Long, Map<Long, Long>>()
        return { a, b -> reach.getOrPut(a) { trackDistances(network, a, FOULING_LENGTH) }[b] }
    }

    /**
     * Adds to [fouling] the spans that foul each other of every pair of edges at
     * least one of which is in [changed], each pair once, the lower numbered
     * edge first.
     */
    private fun addFouling(
        network: TrackClearanceNetwork,
        changed: Set<Long>,
        fouling: MutableMap<BlockSectionsSpan, MutableSet<BlockSectionsSpan>>,
    ) {
        val prepared = mutableMapOf<Long, TrackFoulingPrepared>()
        val distance = distances(network)
        for (id in changed) {
            val shape = network.shape(id) ?: continue
            for (near in network.edges) {
                if (near.id == id || (near.id < id && near.id in changed)) continue
                val other = network.shape(near.id) ?: continue
                if (!shape.box.mayComeClose(other.box) || !mayTouch(shape, other)) continue
                val first = minOf(id, near.id)
                val second = maxOf(id, near.id)
                val a = prepared.getOrPut(first) { TrackFoulingPrepared(if (first == id) shape else other) }
                val b = prepared.getOrPut(second) { TrackFoulingPrepared(if (second == id) shape else other) }
                addFouling(network, first, second, besidePoints(a, b, FOULING_LENGTH, distance), fouling)
            }
        }
    }

    /**
     * Adds to [fouling] the spans of edges [a] and [b] that hold [points] (on a
     * span's end, both that meet there), each fouling the other.
     */
    private fun addFouling(
        network: TrackClearanceNetwork,
        a: Long,
        b: Long,
        points: List<TrackFoulingPoints>,
        fouling: MutableMap<BlockSectionsSpan, MutableSet<BlockSectionsSpan>>,
    ) {
        if (points.isEmpty()) return
        val spansA = network.spans(a)
        val spansB = network.spans(b)
        for ((s, t) in points) {
            for (x in spansA) {
                if (s !in x.start..x.end) continue
                for (y in spansB) {
                    if (t !in y.start..y.end) continue
                    fouling.getOrPut(x) { mutableSetOf() } += y
                    fouling.getOrPut(y) { mutableSetOf() } += x
                }
            }
        }
    }

    /**
     * Whether track in [a] and track in [b] are the same or foul each other: a
     * resource in both, or a span in one that fouls a span in the other.
     */
    fun fouls(
        foulingSpans: Map<BlockSectionsSpan, Set<BlockSectionsSpan>>,
        a: Set<TrackFoulingResource>,
        b: Set<TrackFoulingResource>,
    ): Boolean = fouls(foulingSpans, a.toList()) { it in b }

    /** [fouls] with the track of [a] listed (it may list a resource twice), and [isInB] asked a resource at a time. */
    fun fouls(
        foulingSpans: Map<BlockSectionsSpan, Set<BlockSectionsSpan>>,
        a: List<TrackFoulingResource>,
        isInB: (TrackFoulingResource) -> Boolean,
    ): Boolean = a.any { resource ->
        isInB(resource) || (
            resource is TrackFoulingResource.Span &&
                foulingSpans[resource.span].orEmpty().any { isInB(TrackFoulingResource.Span(it)) }
            )
    }

    /**
     * The points of [a] and [b] beside each other farther apart along the track
     * than [limit]: for each checkpoint of either close to the other, its
     * chainage along its own edge and the nearest point's along the other.
     * [distance] gives the shortest way along the track between two nodes, or
     * `null` when it is longer than [limit].
     */
    fun besidePoints(
        a: TrackFoulingPrepared,
        b: TrackFoulingPrepared,
        limit: Long,
        distance: (Long, Long) -> Long?,
    ): List<TrackFoulingPoints> {
        if (!a.shape.box.mayComeClose(b.shape.box)) return emptyList()
        val ends = TrackFoulingEnds.between(a.shape, b.shape, distance)
        val found = mutableListOf<TrackFoulingPoints>()
        closePoints(a, b) { s, t ->
            if (!ends.isWithin(limit, s, a.shape.geometry.length, t, b.shape.geometry.length)) found += TrackFoulingPoints(s, t)
        }
        val back = ends.swapped
        closePoints(b, a) { s, t ->
            if (!back.isWithin(limit, s, b.shape.geometry.length, t, a.shape.geometry.length)) found += TrackFoulingPoints(t, s)
        }
        return found
    }

    /**
     * [besidePoints] for two edges whose checkpoints and pieces were not worked
     * out beforehand: the same points, in order along the edge asked.
     *
     * Swift files the pieces by cells of the plan to find them faster; trying
     * every piece near the other edge's box in order gives the same points in
     * the same order.
     */
    fun besidePoints(
        a: TrackClearanceShape,
        b: TrackClearanceShape,
        limit: Long,
        distance: (Long, Long) -> Long?,
    ): List<TrackFoulingPoints> {
        if (!a.box.mayComeClose(b.box)) return emptyList()
        val ends = TrackFoulingEnds.between(a, b, distance)
        val found = mutableListOf<TrackFoulingPoints>()
        fun search(first: TrackClearanceShape, second: TrackClearanceShape, way: TrackFoulingEnds, add: (Long, Long) -> Unit) {
            val pieces = (0..<second.geometry.points.lastIndex).filter { isPieceNear(it, second, first.box) }
            if (pieces.isEmpty()) return
            val length = first.geometry.length
            for (s in checkpoints(length)) {
                val position = first.geometry.position(s)
                val underground = first.isUnderground(s)
                for (piece in pieces) {
                    val t = closePoint(position, underground, piece, second) ?: continue
                    if (!way.isWithin(limit, s, length, t, second.geometry.length)) add(s, t)
                }
            }
        }
        search(a, b, ends) { s, t -> found += TrackFoulingPoints(s, t) }
        search(b, a, ends.swapped) { s, t -> found += TrackFoulingPoints(t, s) }
        return found
    }

    /** The checkpoints along an edge [length] long: every [CHECKPOINT_STEP] from its `from` node, and its `to` node. */
    fun checkpoints(length: Long): List<Long> = (0..<length step CHECKPOINT_STEP) + length

    /** Hands [body] each checkpoint of [a] close to a piece of [b], and the chainage along [b] of the nearest point of that piece. */
    private fun closePoints(a: TrackFoulingPrepared, b: TrackFoulingPrepared, body: (Long, Long) -> Unit) {
        val w = TRACK_SPACING
        val deep = a.checkpointsUnderground.isNotEmpty() && b.shape.underground.isNotEmpty()
        for (checkpointRun in a.checkpointRuns) {
            for (pieceRun in b.pieceRuns) {
                if (pieceRun.minimum.x - w >= checkpointRun.maximum.x || checkpointRun.minimum.x >= pieceRun.maximum.x + w ||
                    pieceRun.minimum.y - w >= checkpointRun.maximum.y || checkpointRun.minimum.y >= pieceRun.maximum.y + w
                ) {
                    continue
                }
                val pieces = pieceRun.pieces.filter { isPieceNear(it, b.shape, a.shape.box) }
                for (c in checkpointRun.pieces) {
                    val (s, position) = a.checkpoints[c]
                    for (piece in pieces) {
                        closePoint(position, deep && a.checkpointsUnderground[c], piece, b.shape)?.let { body(s, it) }
                    }
                }
            }
        }
    }

    /** Whether some piece of either edge comes within the spacing of the other's box; if not, no point is close. */
    private fun mayTouch(a: TrackClearanceShape, b: TrackClearanceShape): Boolean {
        fun comesNear(shape: TrackClearanceShape, other: TrackClearanceShape) =
            (0..<shape.geometry.points.lastIndex).any { isPieceNear(it, shape, other.box) }
        return comesNear(a, b) || comesNear(b, a)
    }

    /** Whether piece [i] of [shape] comes within the spacing of [box] in plan. */
    private fun isPieceNear(i: Int, shape: TrackClearanceShape, box: TrackClearanceBox): Boolean {
        val w = TRACK_SPACING
        val p = shape.geometry.points[i]
        val q = shape.geometry.points[i + 1]
        return minOf(p.x, q.x) - w < box.maximum.x && box.minimum.x - w < maxOf(p.x, q.x) &&
            minOf(p.y, q.y) - w < box.maximum.y && box.minimum.y - w < maxOf(p.y, q.y)
    }

    /**
     * The chainage along [shape]'s edge of the point of its piece [i] nearest
     * [point], if that is less than [TRACK_SPACING] from it in plan where the
     * edge is less than the clearance above or below it: the overhead clearance,
     * or the compact one where the point is [underground] and the edge is in a
     * tunnel there. The nearest point is an end of the piece, or the point's
     * foot on it, its chainage rounded, halves up.
     */
    fun closePoint(point: TrackClearancePoint, underground: Boolean, i: Int, shape: TrackClearanceShape): Long? {
        val geometry = shape.geometry
        val w = TRACK_SPACING
        val p = point.plan
        val r = geometry.points[i]
        val s = geometry.points[i + 1]
        if (minOf(r.x, s.x) - w >= p.x || p.x >= maxOf(r.x, s.x) + w || minOf(r.y, s.y) - w >= p.y || p.y >= maxOf(r.y, s.y) + w) return null
        val way = TrackClearanceVector.between(r, s)
        val offset = TrackClearanceVector.between(r, p)
        val along = offset.dot(way)
        val squared = way.dot(way)
        val chainage: Long
        if (along <= 0) {
            if (offset.dot(offset) >= w * w) return null
            chainage = geometry.distances[i]
        } else if (along >= squared) {
            val beyond = TrackClearanceVector.between(s, p)
            if (beyond.dot(beyond) >= w * w) return null
            chainage = geometry.distances[i + 1]
        } else {
            val cross = Math.abs(way.cross(offset))
            if (!TrackClearanceFixedPoint.isProductLess(cross, cross, w * w, squared)) return null
            chainage = geometry.distances[i] +
                TrackClearanceFixedPoint.roundedProduct(along, geometry.distances[i + 1] - geometry.distances[i], squared)
        }
        val apart = Math.abs(point.z - geometry.height(chainage))
        if (apart >= TrackClearanceEngine.OVERHEAD_CLEARANCE) return null
        // Decision 1709: two tunnels may lie 6 m over each other.
        if (apart >= TrackClearanceEngine.COMPACT_CLEARANCE && underground && shape.isUnderground(chainage)) return null
        return chainage
    }
}
