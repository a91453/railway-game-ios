package io.github.a91453.railwaygame

/*
 * Decision 2181 (Android port of Phase 4.5 Stages S3 and S3A, ARCHITECTURE
 * decisions 29 and 51): trains and the railway graph,
 * `Sources/GameCore/Railway/RailwayNetworkTrains.swift`, rule for rule: which
 * edge a train may enter, its body behind it, turning round, the track it
 * occupies, and where all of that lies in the world.
 *
 * It stands on the ports there already are: the graph [InterlockingNetwork]
 * (decision 2136), its platforms and the ways along it [EmptyRunPlatNetwork]
 * (2153), the spans of [BlockSectionsEngine] (2136) and the centre lines of
 * [TrackGeometry] (2166). Two rules it reads live in other Swift files:
 * `resources(covering:)` (`RouteResources.swift`) and `bodyStretches(of:)`
 * (`RouteNeeds.swift`).
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Movement and routes read
 * only lengths and exits; geometry is for the world coordinates renderers ask
 * for. Where Swift unwraps an edge that is not there this throws
 * [IllegalArgumentException], on an overflow [ArithmeticException]. Change iOS
 * first: the tests lock the Swift source.
 */

/** An edge's shape: its curve in plan and its profile in height. */
internal data class RailwayTrainsShape(
    val curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
    val profile: TrackProfile = TrackProfile.UNIFORM,
)

/** The track network as the rules of its trains read it. */
internal class RailwayTrainsNetwork(
    /** The graph and its platforms. */
    val ways: EmptyRunPlatNetwork,
    /** Where each node stands. */
    val positions: Map<Long, WorldCoordinate> = emptyMap(),
    /** The shape of each edge; one left out is straight and level or evenly graded. */
    val shapes: Map<Long, RailwayTrainsShape> = emptyMap(),
) {
    // region The graph

    /** The node [id], or `null` (`trackNode(_:)`). */
    fun node(id: Long): InterlockingNode? = ways.node(id)

    /** The edge [id], or `null` (`trackEdge(_:)`). */
    fun edge(id: Long): InterlockingEdge? = ways.edge(id)

    /** The centre line of edge [id] with its heights, worked out on each call, or `null` (`trackGeometry(of:)`). */
    fun geometry(id: Long): TrackGeometry? {
        val edge = edge(id) ?: return null
        val from = nodePosition(edge.from) ?: return null
        val to = nodePosition(edge.to) ?: return null
        val shape = shapes[id] ?: RailwayTrainsShape()
        return TrackGeometry.of(from, to, shape.curve, shape.profile)
    }

    /** Where node [id] stands, or `null` (`trackNodePosition(_:)`). */
    fun nodePosition(id: Long): WorldCoordinate? = if (node(id) == null) null else positions[id]

    /**
     * The traversals a train may go on to after [traversal], in ascending order
     * of edge; never back along the same edge (`transitions(after:)`).
     */
    fun transitions(traversal: InterlockingTraversal): List<InterlockingTraversal> {
        val node = edge(traversal.edge)?.end(traversal.direction) ?: return emptyList()
        val exits = node(node)?.ends?.firstOrNull { it.edge == traversal.edge }?.exits ?: return emptyList()
        return exits.mapNotNull { edge(it)?.traversalLeaving(node) }
    }

    // endregion

    // region Trains on the network

    /**
     * The traversal of [next] a train arriving by [arrival] may enter where that
     * ends, and its length, or `null` when it does not exist or does not join
     * (`networkEntry(after:into:)`): what [TrainMovementEngine.travel] enters by.
     */
    fun entry(arrival: InterlockingTraversal, next: Long): TrainMovementEntry? =
        ways.networkEntry(after = arrival, into = next)?.let { (traversal, length) -> TrainMovementEntry(traversal, length) }

    /**
     * The traversals behind a train whose head travels [head], for its [trail]
     * in order, each ending where the one before it starts; `null` when an edge
     * does not exist or does not end there (`trailTraversals(behind:trail:)`).
     */
    fun trailTraversals(head: InterlockingTraversal, trail: List<Long>): List<InterlockingTraversal>? =
        ways.trailTraversals(behind = head, trail = trail)

    /** Whether [offset] along [traversal] lies on the network (`isOnNetwork(_:offset:)`). */
    fun isOnNetwork(traversal: InterlockingTraversal, offset: Long): Boolean {
        val edge = edge(traversal.edge) ?: return false
        return offset in 0..edge.length
    }

    /**
     * The trail a train [length] long with its head at [offset] along
     * [traversal] would have if placed there: back the way it could have come,
     * by the lowest numbered edge that joins where the track branches; `null`
     * when the track behind ends first (`networkTrailBehind(_:offset:length:)`).
     */
    fun trailBehind(traversal: InterlockingTraversal, offset: Long, length: Long): List<Long>? {
        var covered = offset
        val trail = mutableListOf<Long>()
        var ahead = traversal
        while (covered < length) {
            val node = edge(ahead.edge)?.start(ahead.direction)?.let(::node) ?: return null
            val back = node.ends.firstOrNull { ahead.edge in it.exits } ?: return null
            val behind = edge(back.edge) ?: return null
            val leaving = behind.traversalLeaving(node.id) ?: return null
            trail += behind.id
            covered = Math.addExact(covered, behind.length)
            ahead = EmptyRunPlatNetwork.reverseTraversal(leaving)
        }
        return trail
    }

    /**
     * Whether [trail] is the body of a train [length] long with its head at
     * [offset] along [traversal]: just enough edges to reach its tail, each
     * joining the one before it as a train could have come
     * (`isNetworkTrail(_:behind:offset:length:)`).
     */
    fun isTrail(trail: List<Long>, traversal: InterlockingTraversal, offset: Long, length: Long): Boolean {
        val traversals = trailTraversals(traversal, trail) ?: return false
        var covered = offset
        var ahead = traversal
        for (behind in traversals) {
            if (covered >= length || ahead !in transitions(behind)) return false
            covered = Math.addExact(covered, lengthOf(behind.edge))
            ahead = behind
        }
        return covered >= length
    }

    /**
     * The trail after the head moved from edge [old] (with [trail] behind it),
     * entering [entered] on the way, to [offset] along the last of them: the
     * edges now behind it, nearest first, cut to what its [length] needs
     * (`networkTrail(after:trail:entered:offset:length:)`).
     */
    fun trailAfter(old: Long, trail: List<Long>, entered: List<Long>, offset: Long, length: Long): List<Long> {
        if (length <= 0) return emptyList()
        // From far behind to the head's edge, which is the last and left out.
        val history = (trail.asReversed() + old + entered).dropLast(1)
        var covered = offset
        val result = mutableListOf<Long>()
        for (edge in history.asReversed()) {
            if (covered >= length) break
            result += edge
            covered = Math.addExact(covered, lengthOf(edge))
        }
        return result
    }

    /**
     * [placement] after the train turns round where it stands: its head goes
     * where its tail was, facing away, and its body lies back over the same
     * track (`reversedOnNetwork(_:offset:trail:length:)`). [placement] is a
     * train's body ([isTrail]), with an offset above 0 when it has one. Turning
     * round twice gives back the original.
     */
    fun reversed(placement: EmptyRunPlatPlacement): EmptyRunPlatPlacement {
        val (position, trail, length) = placement
        val (traversal, offset) = position
        val rest = Math.subtractExact(lengthOf(traversal.edge), offset)
        val back = EmptyRunPlatNetwork.reverseTraversal(traversal)
        if (length <= 0) return EmptyRunPlatPlacement(EmptyRunPlatPosition(back, rest), emptyList(), length)
        val tail = trailTraversals(traversal, trail)?.lastOrNull()
            // The whole body is on the head's edge.
            ?: return EmptyRunPlatPlacement(EmptyRunPlatPosition(back, Math.addExact(rest, length)), emptyList(), length)
        // From the head back to where the tail's edge ends; the tail lies further back on it.
        val between = trail.dropLast(1)
        val before = between.fold(offset) { sum, edge -> Math.addExact(sum, lengthOf(edge)) }
        val head = EmptyRunPlatPosition(EmptyRunPlatNetwork.reverseTraversal(tail), Math.subtractExact(length, before))
        return EmptyRunPlatPlacement(head, between.asReversed() + traversal.edge, length)
    }

    /**
     * The track [placement] occupies (`networkResources(of:)`): every node its
     * centre line reaches or passes, from head to tail, and every span that
     * shares a point with it other than the edge's ends.
     */
    fun resources(placement: EmptyRunPlatPlacement?): List<LoopCrossingResource> =
        placement?.let { resourcesCovering(bodyStretches(it)) }.orEmpty()

    /**
     * The stretch of each edge [placement] covers, the way it is travelled: the
     * head's edge, then its body's, nearest first (`bodyStretches(of:)`).
     */
    fun bodyStretches(placement: EmptyRunPlatPlacement): List<EmptyRunPlatStretch> {
        val (position, trail, length) = placement
        val (traversal, offset) = position
        if (edge(traversal.edge) == null) return emptyList()
        val stretches = mutableListOf(EmptyRunPlatStretch(traversal, maxOf(0L, Math.subtractExact(offset, length)), offset))
        var remaining = Math.subtractExact(length, offset)
        for (behind in trailTraversals(traversal, trail).orEmpty()) {
            if (remaining <= 0) break
            val edge = lengthOf(behind.edge)
            stretches += EmptyRunPlatStretch(behind, maxOf(0L, Math.subtractExact(edge, remaining)), edge)
            remaining = Math.subtractExact(remaining, edge)
        }
        return stretches
    }

    /**
     * The track [stretches] cover (`resources(covering:)`): every node a stretch
     * reaches, and every span sharing a point with one strictly between the
     * edge's ends, so a train on the boundary of two spans holds both.
     */
    fun resourcesCovering(stretches: List<EmptyRunPlatStretch>): List<LoopCrossingResource> = buildList {
        for ((traversal, start, end) in stretches) {
            val edge = edge(traversal.edge) ?: continue
            if (start == 0L) add(LoopCrossingResource.Node(edge.start(traversal.direction)))
            if (end == edge.length) add(LoopCrossingResource.Node(edge.end(traversal.direction)))
            // In the edge's own chainage, from its `from` node.
            val forward = traversal.direction == InterlockingDirection.FORWARD
            val low = if (forward) start else Math.subtractExact(edge.length, end)
            val high = if (forward) end else Math.subtractExact(edge.length, start)
            for (span in spans(edge.id)) {
                val a = maxOf(low, span.start)
                val b = minOf(high, span.end)
                if (a < b || (a == b && a > 0 && a < edge.length)) add(LoopCrossingResource.Span(span.edge, span.start, span.end))
            }
        }
    }

    // endregion

    // region The resources along an edge

    /**
     * The spans of edge [id], from its `from` node to its `to` node, cut again
     * at the ends of its platforms; none if there is no such edge
     * (`trackSpans(of:)`).
     */
    fun spans(id: Long): List<BlockSectionsSpan> {
        val edge = edge(id) ?: return emptyList()
        val platforms = ways.platformsOn(id).map { BlockSectionsPlatform(it.edge, it.start, it.end) }
        return BlockSectionsEngine.spans(id, edge.length, platforms)
    }

    /**
     * The traversals a train at [position] with [movement] will enter after the
     * one it is on, up to one it cannot enter; none for an unplaced train
     * (`pathAhead(of:)`).
     */
    fun pathAhead(position: EmptyRunPlatPosition?, movement: TrainMovement): List<InterlockingTraversal> =
        if (position == null) emptyList() else ways.pathAhead(position, movement.remainingEdges)

    // endregion

    // region World coordinates, for renderers

    /**
     * Where a train at [position] is in the world and the way it faces, or
     * `null` when that is not on the track (`location(of:)`).
     */
    fun location(position: EmptyRunPlatPosition): TrackLocation? {
        if (!position.isWellFormed || !isOnNetwork(position.traversal, position.offset)) return null
        return geometry(position.traversal.edge)?.location(position.offset, going = position.traversal.direction)
    }

    /**
     * The centre line the cars of the train at [placement] stand along, from its
     * head to its tail: the head, every sampled point of the track between and
     * the tail; just the head for a train of one car, none for one that is not
     * on the track (`bodyPath(of:)`).
     */
    fun bodyPath(placement: EmptyRunPlatPlacement?): List<WorldCoordinate> {
        val (position, trail, length) = placement ?: return emptyList()
        val head = location(position) ?: return emptyList()
        val points = mutableListOf(head.position)
        var remaining = length
        fun follow(traversal: InterlockingTraversal, start: Long) {
            if (remaining <= 0) return
            val geometry = geometry(traversal.edge) ?: return
            val end = maxOf(0L, Math.subtractExact(start, remaining))
            val forward = traversal.direction == InterlockingDirection.FORWARD
            val from = if (forward) start else Math.subtractExact(geometry.length, start)
            val to = if (forward) end else Math.subtractExact(geometry.length, end)
            // Every sample strictly between, then the end point.
            val distances = geometry.distances
            if (from < to) {
                for (index in distances.indices) if (distances[index] > from && distances[index] < to) points += geometry.points[index]
            } else {
                for (index in distances.indices.reversed()) if (distances[index] < from && distances[index] > to) points += geometry.points[index]
            }
            points += geometry.location(to).position
            remaining = Math.subtractExact(remaining, Math.subtractExact(start, end))
        }
        follow(position.traversal, position.offset)
        for (behind in trailTraversals(position.traversal, trail).orEmpty()) {
            if (remaining > 0) follow(behind, lengthOf(behind.edge))
        }
        return points
    }

    // endregion

    /** The node a train going [direction] along the edge starts from (iOS `TrackEdge.start(of:)`). */
    private fun InterlockingEdge.start(direction: InterlockingDirection): Long =
        if (direction == InterlockingDirection.FORWARD) from else to

    private fun lengthOf(edge: Long): Long = requireNotNull(edge(edge)) { "Edge $edge is not on the network." }.length
}
