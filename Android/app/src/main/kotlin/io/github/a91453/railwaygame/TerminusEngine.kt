package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of ARCHITECTURE decisions 278 and 280): the
 * terminus-throat exemption rules of `Sources/GameCore/Railway/Terminus.swift`,
 * rule for rule.
 *
 * A traversal along a path to station `id` leads only into `id`'s terminus
 * when block sections are enabled and every onward way without reversing ends
 * at a dead end with no non-depot platform of any other station on any
 * reachable edge (and no cycle / self-loop).
 *
 * Pure values, exact integers; GameCore stays the sole authority for a running
 * game. Change iOS first: the tests lock the Swift source.
 */

/** An edge's end at a node and the edges a train arriving along it may leave by (`TrackNodeEnd`). */
internal data class TerminusNodeEnd(
    val edge: TrackEdgeID,
    val exits: List<TrackEdgeID> = emptyList(),
)

/** A node of the track network as read by [TerminusEngine] (`TrackNode`). */
internal data class TerminusNode(
    val id: TrackNodeID,
    val ends: List<TerminusNodeEnd> = emptyList(),
) {
    fun endOf(edge: TrackEdgeID): TerminusNodeEnd? = ends.firstOrNull { it.edge == edge }
}

/** An edge of the track network as read by [TerminusEngine] (`TrackEdge`). */
internal data class TerminusEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
)

/** Track network snapshot read by [TerminusEngine] (`RailwayNetwork`). */
internal data class TerminusNetwork(
    val nodes: List<TerminusNode>,
    val edges: List<TerminusEdge>,
    val platforms: List<TrackPlatform> = emptyList(),
) {
    private val nodesById: Map<TrackNodeID, TerminusNode> by lazy {
        val map = HashMap<TrackNodeID, TerminusNode>(nodes.size)
        for (node in nodes) map.putIfAbsent(node.id, node)
        map
    }

    private val edgesById: Map<TrackEdgeID, TerminusEdge> by lazy {
        val map = HashMap<TrackEdgeID, TerminusEdge>(edges.size)
        for (edge in edges) map.putIfAbsent(edge.id, edge)
        map
    }

    private val platformsByEdge: Map<TrackEdgeID, List<TrackPlatform>> by lazy {
        platforms.sorted().groupBy { it.edge }
    }

    fun node(id: TrackNodeID): TerminusNode? = nodesById[id]

    fun edge(id: TrackEdgeID): TerminusEdge? = edgesById[id]

    fun platformsOn(edge: TrackEdgeID): List<TrackPlatform> = platformsByEdge[edge].orEmpty()
}

/** World snapshot read by [TerminusEngine] (`GameWorld`). */
internal data class TerminusWorld(
    val network: TerminusNetwork,
    val blockSections: Boolean = false,
    /** Station IDs whose `Station.isDepot` is true (decision 280). */
    val depotStations: Set<StationID> = emptySet(),
) {
    fun isDepot(stationRawValue: Long): Boolean = StationID(stationRawValue) in depotStations
}

/** Terminus throat traversal rules (`Terminus.swift`, decisions 278 & 280). */
internal object TerminusEngine {
    /**
     * The traversals of [pathTraversals] that lead only into station [to]'s
     * terminus (`GameWorld.terminusTraversals(along:to:)`).
     *
     * Empty when [world.blockSections] is false.
     */
    fun terminusTraversals(
        world: TerminusWorld,
        pathTraversals: List<TrackTraversal>,
        to: StationID,
    ): Set<TrackTraversal> {
        if (!world.blockSections) return emptySet()
        val known = HashMap<TrackTraversal, Boolean>()
        return pathTraversals.filter { leadsOnlyInto(world, it, to, known) }.toSet()
    }

    private fun leadsOnlyInto(
        world: TerminusWorld,
        traversal: TrackTraversal,
        id: StationID,
        known: MutableMap<TrackTraversal, Boolean>,
    ): Boolean {
        known[traversal]?.let { return it }
        known[traversal] = false
        val edge = world.network.edge(traversal.edge) ?: return false
        val hasOtherPassengerPlatform = world.network.platformsOn(traversal.edge).any { platform ->
            platform.station != id.rawValue && !world.isDepot(platform.station)
        }
        if (hasOtherPassengerPlatform) return false
        val node = if (traversal.direction == TrackEdgeDirection.FORWARD) edge.to else edge.from
        val end = world.network.node(node)?.endOf(traversal.edge) ?: return false
        for (exit in end.exits) {
            val next = world.network.edge(exit) ?: return false
            if (next.from == next.to) return false
            val nextDirection = if (next.from == node) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
            if (!leadsOnlyInto(world, TrackTraversal(edge = exit, direction = nextDirection), id, known)) {
                return false
            }
        }
        known[traversal] = true
        return true
    }
}
