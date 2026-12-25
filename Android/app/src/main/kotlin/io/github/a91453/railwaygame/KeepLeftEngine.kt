package io.github.a91453.railwaygame

/*
 * Decision 2159 (iOS decisions 202 and 564): keeping left on double track
 * (and keeping right for lines flagged `keepsRight`). A 1:1 port of
 * GameCore's `Railway/KeepLeft.swift`.
 *
 * Pure values, whole numbers only: GameCore stays the one authority; nothing in
 * the app reads this yet. Coordinates and displacements reuse
 * [WorldCoordinate], [CatalogPlanPoint] and [WorldCoordPlanVector]. Change iOS
 * first: the tests lock the Swift source.
 */

/** An edge's end at a node with its outgoing tangent vector (`TrackNodeEnd`). */
internal data class KeepLeftNodeEnd(
    val edge: Long,
    val direction: WorldCoordPlanVector,
    val exits: List<Long> = emptyList(),
)

/** A node of the track network (`TrackNode`) read by [KeepLeftEngine]. */
internal data class KeepLeftNode(
    val id: Long,
    val position: WorldCoordinate,
    val ends: List<KeepLeftNodeEnd>,
) {
    fun end(ofEdge: Long): KeepLeftNodeEnd? = ends.firstOrNull { it.edge == ofEdge }
}

/** An edge of the track network (`TrackEdge`) read by [KeepLeftEngine]. */
internal data class KeepLeftEdge(
    val id: Long,
    val from: Long,
    val to: Long,
) {
    fun end(direction: InterlockingDirection): Long =
        if (direction == InterlockingDirection.FORWARD) to else from
}

/** A track network snapshot read by [KeepLeftEngine.rightOfLeftmost]. */
internal data class KeepLeftNetwork(
    val nodes: List<KeepLeftNode>,
    val edges: List<KeepLeftEdge>,
) {
    private val nodesById: Map<Long, KeepLeftNode> = nodes.associateBy { it.id }
    private val edgesById: Map<Long, KeepLeftEdge> = edges.associateBy { it.id }

    fun node(id: Long): KeepLeftNode? = nodesById[id]

    fun edge(id: Long): KeepLeftEdge? = edgesById[id]

    /** The traversals a train arriving along [arrival] may leave the node by (`GameWorld.transitions(after:)`). */
    fun transitions(after: InterlockingTraversal): List<InterlockingTraversal> {
        val edge = edge(after.edge) ?: return emptyList()
        val nodeId = edge.end(after.direction)
        val node = node(nodeId) ?: return emptyList()
        val exits = node.end(after.edge)?.exits ?: return emptyList()
        return exits.mapNotNull { nextId ->
            val nextEdge = edge(nextId) ?: return@mapNotNull null
            when (nodeId) {
                nextEdge.from -> InterlockingTraversal(nextId, InterlockingDirection.FORWARD)
                nextEdge.to -> InterlockingTraversal(nextId, InterlockingDirection.BACKWARD)
                else -> null
            }
        }
    }
}

/** What `KeepLeftEngine` reads of a service line (`ServiceLine`). */
internal data class KeepLeftLine(
    val id: Long,
    val stops: List<Long>,
    val depots: List<Long> = emptyList(),
    val keepsRight: Boolean = false,
)

/** What `KeepLeftEngine` reads and changes of a world. */
internal data class KeepLeftWorld(
    val network: KeepLeftNetwork,
    val lines: List<KeepLeftLine> = emptyList(),
    val keepLeft: Boolean = true,
)

/** Rules of `Railway/KeepLeft.swift` (decisions 202 and 564). */
internal object KeepLeftEngine {
    /**
     * What the route search adds for each switch where a train keeping left
     * does not take its leftmost way on (`GameWorld.keepLeftMargin`, 50 m).
     */
    const val KEEP_LEFT_MARGIN: Long = 3_200L

    /**
     * Two ways whose end tangents differ by less than a slope of 1 in
     * [SAME_WAY_SLOPE] leave the node the same way, and their chords order
     * them (`GameWorld.sameWaySlope`, decision 564).
     */
    const val SAME_WAY_SLOPE: Long = 256L

    /** Turns keeping left on or off (`GameWorld.setKeepLeft(_:)`). */
    fun setKeepLeft(world: KeepLeftWorld, enabled: Boolean): KeepLeftWorld =
        if (enabled == world.keepLeft) world else world.copy(keepLeft = enabled)

    private data class Way(
        val exit: InterlockingTraversal,
        val tangent: WorldCoordPlanVector,
        val chord: WorldCoordPlanVector,
    )

    /**
     * The ways on from [arrival] among [exits] that are not its leftmost,
     * which a train keeping left takes only for a route [KEEP_LEFT_MARGIN]
     * shorter; or with [mirrored] = `true`, the ways on that are not its
     * rightmost (`GameWorld.rightOfLeftmost(after:among:mirrored:)`).
     */
    fun rightOfLeftmost(
        network: KeepLeftNetwork,
        after: InterlockingTraversal,
        among: List<InterlockingTraversal>,
        mirrored: Boolean = false,
    ): Set<InterlockingTraversal> {
        if (among.size <= 1) return emptySet()
        val edge = network.edge(after.edge) ?: return emptySet()
        val node = network.node(edge.end(after.direction)) ?: return emptySet()
        val ways = among.mapNotNull { exit ->
            val end = node.end(exit.edge) ?: return@mapNotNull null
            val exitEdge = network.edge(exit.edge) ?: return@mapNotNull null
            val far = network.node(exitEdge.end(exit.direction)) ?: return@mapNotNull null
            val chord = WorldCoordPlanPoints.vector(far.position.plan, from = node.position.plan)
            Way(exit = exit, tangent = end.direction, chord = chord)
        }
        fun isLeft(a: Way, ofB: Way): Boolean {
            val turn = ofB.tangent.cross(a.tangent)
            val threshold = ofB.tangent.dot(a.tangent) / SAME_WAY_SLOPE
            val absTurn = if (turn < 0L) Math.negateExact(turn) else turn
            return if (absTurn > threshold) turn < 0L else ofB.chord.cross(a.chord) < 0L
        }
        return ways.filter { way ->
            ways.any { other -> if (mirrored) isLeft(way, other) else isLeft(other, way) }
        }.mapTo(LinkedHashSet()) { it.exit }
    }

    /**
     * Whether a way to station [stationId] keeps right rather than left
     * (`GameWorld.keepsRight(toward:)`, decision 564): every line that stops
     * there or keeps its trains there keeps right, and there is at least one.
     */
    fun keepsRight(lines: List<KeepLeftLine>, towardStationId: Long): Boolean {
        if (lines.none { it.keepsRight }) return false
        var serving = false
        for (line in lines) {
            if (towardStationId !in line.stops && towardStationId !in line.depots) continue
            if (!line.keepsRight) return false
            serving = true
        }
        return serving
    }
}
