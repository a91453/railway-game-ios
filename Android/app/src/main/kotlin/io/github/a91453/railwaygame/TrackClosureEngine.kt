package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of decision 716): manual track closure, staged
 * closing while trains leave connected closing groups, reopening and candidate
 * placement / routing checks of `Sources/GameCore/Railway/TrackClosure.swift`,
 * rule for rule.
 *
 * Reuses `TrainID`, `TrackNodeID`, `TrackEdgeID`, `TrackEdgeDirection`,
 * `TrackTraversal`, `TrackResource`, `TrainCorePosition`, `TrainCoreMovement`,
 * `GameError` and `GameErrorOutcome`. Pure values, exact integers; GameCore
 * stays the sole authority for a running game. Change iOS first: the tests
 * lock the Swift source.
 */

/** What an edge is to trains (`RailwayNetwork.Closure`, decision 716). */
internal enum class TrackClosureState {
    OPEN,
    CLOSING,
    CLOSED,
}

/** An edge end at a node as read by [TrackClosureEngine] (`TrackNodeEnd`). */
internal data class TrackClosureNodeEnd(
    val edge: TrackEdgeID,
    val exits: List<TrackEdgeID> = emptyList(),
)

/** A node of the track network as read by [TrackClosureEngine] (`TrackNode`). */
internal data class TrackClosureNode(
    val id: TrackNodeID,
    val ends: List<TrackClosureNodeEnd> = emptyList(),
) {
    fun endOf(edge: TrackEdgeID): TrackClosureNodeEnd? = ends.firstOrNull { it.edge == edge }
}

/** An edge of the track network as read by [TrackClosureEngine] (`TrackEdge`). */
internal data class TrackClosureEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
    val length: Long,
) {
    fun start(direction: TrackEdgeDirection): TrackNodeID =
        if (direction == TrackEdgeDirection.FORWARD) from else to

    fun end(direction: TrackEdgeDirection): TrackNodeID =
        if (direction == TrackEdgeDirection.FORWARD) to else from

    fun traversalLeaving(node: TrackNodeID): TrackTraversal? = when (node) {
        from -> TrackTraversal(edge = id, direction = TrackEdgeDirection.FORWARD)
        to -> TrackTraversal(edge = id, direction = TrackEdgeDirection.BACKWARD)
        else -> null
    }
}

/** Network snapshot read and updated by [TrackClosureEngine] (`RailwayNetwork`). */
internal data class TrackClosureNetwork(
    val nodes: List<TrackClosureNode>,
    val edges: List<TrackClosureEdge>,
    /** Closed edges, kept in ascending ID order. */
    val closedEdges: List<TrackEdgeID> = emptyList(),
    /** Edges being closed, kept in ascending ID order. */
    val closingEdges: List<TrackEdgeID> = emptyList(),
) {
    private val nodesById: Map<TrackNodeID, TrackClosureNode> by lazy {
        val map = HashMap<TrackNodeID, TrackClosureNode>(nodes.size)
        for (node in nodes) map.putIfAbsent(node.id, node)
        map
    }

    private val edgesById: Map<TrackEdgeID, TrackClosureEdge> by lazy {
        val map = HashMap<TrackEdgeID, TrackClosureEdge>(edges.size)
        for (edge in edges) map.putIfAbsent(edge.id, edge)
        map
    }

    fun node(id: TrackNodeID): TrackClosureNode? = nodesById[id]

    fun edge(id: TrackEdgeID): TrackClosureEdge? = edgesById[id]

    fun isClosed(id: TrackEdgeID): Boolean = closedEdges.isNotEmpty() && id in closedEdges

    fun isClosing(id: TrackEdgeID): Boolean = closingEdges.isNotEmpty() && id in closingEdges

    fun closure(id: TrackEdgeID): TrackClosureState = when {
        isClosed(id) -> TrackClosureState.CLOSED
        isClosing(id) -> TrackClosureState.CLOSING
        else -> TrackClosureState.OPEN
    }

    /** Returns a copy with [id]'s closure set to [state], keeping both lists sorted ascending. */
    fun withClosure(id: TrackEdgeID, state: TrackClosureState): TrackClosureNetwork {
        require(edge(id) != null) { "setClosure(_:_:) needs an edge of the network" }
        val nextClosed = closedEdges.filterTo(mutableListOf()) { it != id }
        val nextClosing = closingEdges.filterTo(mutableListOf()) { it != id }
        when (state) {
            TrackClosureState.OPEN -> Unit
            TrackClosureState.CLOSING -> insertSorted(nextClosing, id)
            TrackClosureState.CLOSED -> insertSorted(nextClosed, id)
        }
        return copy(closedEdges = nextClosed, closingEdges = nextClosing)
    }

    private fun insertSorted(list: MutableList<TrackEdgeID>, id: TrackEdgeID) {
        val index = list.indexOfFirst { it > id }
        if (index < 0) list.add(id) else list.add(index, id)
    }
}

/** A stretch of one edge along a traversal (`TrackStretch`, for closure checks). */
internal data class TrackClosureStretch(
    val traversal: TrackTraversal,
    val from: Long,
    val to: Long,
)

/** A train snapshot as read by [TrackClosureEngine] (`Train`). */
internal data class TrackClosureTrain(
    val id: TrainID,
    val position: TrainCorePosition? = null,
    val movement: TrainCoreMovement = TrainCoreMovement.IDLE,
    val trailEdges: List<TrackEdgeID> = emptyList(),
    val length: Long = 0L,
    val reservation: List<TrackResource> = emptyList(),
)

/** World snapshot read and updated by [TrackClosureEngine] (`GameWorld`). */
internal data class TrackClosureWorld(
    val network: TrackClosureNetwork,
    val trains: List<TrackClosureTrain> = emptyList(),
)

/** Result of [TrackClosureEngine.closeTrackTrainsHaveLeft]. */
internal data class TrackClosureStepResult(
    val world: TrackClosureWorld,
    val changed: Boolean,
)

/** Track closure rules (`TrackClosure.swift`, decision 716). */
internal object TrackClosureEngine {
    /** Edges closed to trains, in ascending ID order (`GameWorld.closedTrack`). */
    fun closedTrack(world: TrackClosureWorld): List<TrackEdgeID> = world.network.closedEdges

    /** Edges being closed, in ascending ID order (`GameWorld.closingTrack`). */
    fun closingTrack(world: TrackClosureWorld): List<TrackEdgeID> = world.network.closingEdges

    /** Whether edge [id] is closed to trains (`GameWorld.isTrackClosed(_:)`). */
    fun isTrackClosed(world: TrackClosureWorld, id: TrackEdgeID): Boolean = world.network.isClosed(id)

    /** Whether edge [id] is being closed (`GameWorld.isTrackClosing(_:)`). */
    fun isTrackClosing(world: TrackClosureWorld, id: TrackEdgeID): Boolean = world.network.isClosing(id)

    /** Closes single edge [id] (`GameWorld.closeTrack(_:)-(TrackEdgeID)`). */
    fun closeTrack(world: TrackClosureWorld, id: TrackEdgeID): GameErrorOutcome<TrackClosureWorld> =
        closeTrack(world, listOf(id))

    /**
     * Closes [ids] together (`GameWorld.closeTrack(_:)-([TrackEdgeID])`):
     * validates all edge IDs before changing anything, marks open ones as
     * closing, then closes any connected closing group unused by trains.
     */
    fun closeTrack(world: TrackClosureWorld, ids: List<TrackEdgeID>): GameErrorOutcome<TrackClosureWorld> {
        for (id in ids) {
            if (world.network.edge(id) == null) {
                return GameErrorOutcome.Refused(GameError.UnknownTrackEdge(id.number))
            }
        }
        val toClose = ids.filter { world.network.closure(it) == TrackClosureState.OPEN }
        if (toClose.isEmpty()) return GameErrorOutcome.Done(world)
        var network = world.network
        for (id in toClose) {
            network = network.withClosure(id, TrackClosureState.CLOSING)
        }
        val stepped = closeTrackTrainsHaveLeft(world.copy(network = network))
        return GameErrorOutcome.Done(stepped.world)
    }

    /** Opens edge [id], whether closed or being closed (`GameWorld.openTrack(_:)`). */
    fun openTrack(world: TrackClosureWorld, id: TrackEdgeID): GameErrorOutcome<TrackClosureWorld> {
        if (world.network.edge(id) == null) {
            return GameErrorOutcome.Refused(GameError.UnknownTrackEdge(id.number))
        }
        if (world.network.closure(id) == TrackClosureState.OPEN) {
            return GameErrorOutcome.Done(world)
        }
        return GameErrorOutcome.Done(world.copy(network = world.network.withClosure(id, TrackClosureState.OPEN)))
    }

    /**
     * The lowest-numbered train that uses edge [id], or `null`
     * (`GameWorld.trainUsing(_:)`).
     */
    fun trainUsing(world: TrackClosureWorld, id: TrackEdgeID): TrainID? =
        world.trains.filter { id in edgesUsed(world.network, it) }.minOfOrNull { it.id }

    /**
     * Closes connected groups of closing edges no train uses anymore
     * (`GameWorld.closeTrackTrainsHaveLeft()`).
     */
    fun closeTrackTrainsHaveLeft(world: TrackClosureWorld): TrackClosureStepResult {
        val closing = world.network.closingEdges
        if (closing.isEmpty()) return TrackClosureStepResult(world = world, changed = false)
        val used = HashSet<TrackEdgeID>()
        for (train in world.trains) {
            used.addAll(edgesUsed(world.network, train))
        }
        val grouped = HashSet<TrackEdgeID>()
        var network = world.network
        var changed = false
        for (first in closing) {
            if (first in grouped) continue
            val group = mutableListOf(first)
            grouped.add(first)
            var next = 0
            while (next < group.size) {
                val edge = network.edge(group[next])!!
                next += 1
                for (nodeId in listOf(edge.from, edge.to)) {
                    for (end in network.node(nodeId)?.ends.orEmpty()) {
                        if (network.isClosing(end.edge) && end.edge !in grouped) {
                            grouped.add(end.edge)
                            group.add(end.edge)
                        }
                    }
                }
            }
            if (group.any { it in used }) continue
            for (id in group) {
                network = network.withClosure(id, TrackClosureState.CLOSED)
            }
            changed = true
        }
        return TrackClosureStepResult(world = world.copy(network = network), changed = changed)
    }

    /**
     * The lowest-numbered closed (or closing, unless [current] stands on
     * closing track) edge [candidate] would stand on or run along, or `null`
     * (`GameWorld.closedTrack(under:now:)`).
     */
    fun closedTrack(
        world: TrackClosureWorld,
        candidate: TrackClosureTrain,
        current: TrackClosureTrain,
    ): TrackEdgeID? {
        if ((world.network.closedEdges.isEmpty() && world.network.closingEdges.isEmpty()) ||
            candidate.position == null
        ) {
            return null
        }
        val leaving = world.network.closingEdges.isNotEmpty() &&
            bodyStretches(world.network, current).any { world.network.isClosing(it.traversal.edge) }
        val body = bodyStretches(world.network, candidate).map { it.traversal.edge }
        val route = routeStretches(world.network, candidate).filter { it.to > it.from }.map { it.traversal.edge }
        return (body + route)
            .filter { world.network.isClosed(it) || (!leaving && world.network.isClosing(it)) }
            .minOrNull()
    }

    private fun edgesUsed(network: TrackClosureNetwork, train: TrackClosureTrain): Set<TrackEdgeID> {
        if (train.position == null) return emptySet()
        val edges = HashSet<TrackEdgeID>()
        for (stretch in bodyStretches(network, train)) {
            edges.add(stretch.traversal.edge)
        }
        for (stretch in routeStretches(network, train)) {
            if (stretch.to > stretch.from) edges.add(stretch.traversal.edge)
        }
        for (resource in train.reservation) {
            if (resource is TrackResource.Span) edges.add(resource.span.edge)
        }
        return edges
    }

    private fun bodyStretches(network: TrackClosureNetwork, train: TrackClosureTrain): List<TrackClosureStretch> {
        val pos = train.position ?: return emptyList()
        val headEdge = network.edge(pos.traversal.edge) ?: return emptyList()
        val stretches = mutableListOf(
            TrackClosureStretch(
                traversal = pos.traversal,
                from = maxOf(0L, pos.offset - train.length),
                to = pos.offset,
            ),
        )
        var remaining = Math.subtractExact(train.length, pos.offset)
        if (remaining > 0L && train.trailEdges.isNotEmpty()) {
            val trail = trailTraversals(network, headEdge, pos.traversal, train.trailEdges)
            if (trail != null) {
                for (behind in trail) {
                    if (remaining <= 0L) break
                    val edge = network.edge(behind.edge) ?: break
                    stretches.add(
                        TrackClosureStretch(
                            traversal = behind,
                            from = maxOf(0L, edge.length - remaining),
                            to = edge.length,
                        ),
                    )
                    remaining = Math.subtractExact(remaining, edge.length)
                }
            }
        }
        return stretches
    }

    private fun routeStretches(network: TrackClosureNetwork, train: TrackClosureTrain): List<TrackClosureStretch> {
        val pos = train.position ?: return emptyList()
        val edgeLength = network.edge(pos.traversal.edge)?.length ?: return emptyList()
        val ahead = pathAhead(network, pos, train.movement)
        val followed = ahead.size == train.movement.remainingEdges.size
        fun lastStop(len: Long): Long = if (followed) (train.movement.end ?: len) else len
        val last = ahead.lastOrNull() ?: run {
            val stop = lastStop(edgeLength)
            return listOf(TrackClosureStretch(pos.traversal, pos.offset, maxOf(pos.offset, stop)))
        }
        val stretches = ArrayList<TrackClosureStretch>(ahead.size + 1)
        stretches.add(TrackClosureStretch(pos.traversal, pos.offset, edgeLength))
        for (i in 0 until ahead.size - 1) {
            val next = ahead[i]
            stretches.add(TrackClosureStretch(next, 0L, network.edge(next.edge)!!.length))
        }
        stretches.add(TrackClosureStretch(last, 0L, lastStop(network.edge(last.edge)!!.length)))
        return stretches
    }

    private fun pathAhead(
        network: TrackClosureNetwork,
        position: TrainCorePosition,
        movement: TrainCoreMovement,
    ): List<TrackTraversal> {
        val path = mutableListOf<TrackTraversal>()
        var arrival = position.traversal
        for (nextEdgeId in movement.remainingEdges) {
            val currentEdge = network.edge(arrival.edge) ?: break
            val nodeId = currentEdge.end(arrival.direction)
            val exits = network.node(nodeId)?.endOf(arrival.edge)?.exits ?: break
            if (nextEdgeId !in exits) break
            val nextEdge = network.edge(nextEdgeId) ?: break
            val entry = nextEdge.traversalLeaving(nodeId) ?: break
            path.add(entry)
            arrival = entry
        }
        return path
    }

    private fun trailTraversals(
        network: TrackClosureNetwork,
        headEdge: TrackClosureEdge,
        head: TrackTraversal,
        trail: List<TrackEdgeID>,
    ): List<TrackTraversal>? {
        var node = headEdge.start(head.direction)
        val result = ArrayList<TrackTraversal>(trail.size)
        for (id in trail) {
            val edge = network.edge(id) ?: return null
            val leaving = edge.traversalLeaving(node) ?: return null
            val traversal = leaving.reversed
            result.add(traversal)
            node = edge.start(traversal.direction)
        }
        return result
    }
}
