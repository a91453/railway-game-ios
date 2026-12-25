package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of decisions 30, 124 and 1368): the renderer's
 * read-only snapshot of the railway network, its platforms, placed trains, and
 * four-track corridor bindings, a 1:1 port of
 * `Sources/GameCore/Railway/RailwaySnapshot.swift`.
 *
 * Reuses `TrackGeometry` and `TrackLocation` (decision 2166), `WorldCoordinate`,
 * `TrackProfile`, `TrackProfileGrade`, `TrackProfileSegment`,
 * `TrackProfileSectionKind`, `TrackProfileStructure` (decision 2148),
 * `TrackClearanceCurve` (decision 2141), `InterlockingNodeEnd`,
 * `InterlockingTraversal`, `InterlockingDirection` (decision 2136),
 * `EmptyRunPlatPlatform` (decision 2153), and `TrainPosition`.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** One run of an automatic edge's pricing lengths carried alike (`TrackSection`). */
internal data class RailwaySnapSection(
    val kind: TrackProfileSectionKind,
    val lengths: Int,
)

/** A stretch of an edge carried alike, measured from its `from` node (`TrackSectionSpan`). */
internal data class RailwaySnapSectionSpan(
    val kind: TrackProfileSectionKind,
    val start: Long,
    val end: Long,
)

/** A node of the track network as read by [RailwaySnapshotEngine] (`TrackNode`). */
internal data class RailwaySnapNode(
    val id: Long,
    val position: WorldCoordinate,
    val ends: List<InterlockingNodeEnd> = emptyList(),
)

/** An edge of the track network as read by [RailwaySnapshotEngine] (`TrackEdge`). */
internal data class RailwaySnapEdge(
    val id: Long,
    val from: Long,
    val to: Long,
    val curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
    val length: Long,
    val profile: TrackProfile = TrackProfile.UNIFORM,
    val structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
    val sections: List<RailwaySnapSection> = emptyList(),
) {
    /** Stretches of the edge carried alike from its `from` node (`TrackEdge.sectionSpans`). */
    val sectionSpans: List<RailwaySnapSectionSpan>
        get() {
            if (sections.isEmpty()) {
                return listOf(RailwaySnapSectionSpan(RailwaySnapshotEngine.sectionKindFor(structure), 0L, length))
            }
            val result = ArrayList<RailwaySnapSectionSpan>(sections.size)
            var lengths = 0L
            for (section in sections) {
                val start = Math.multiplyExact(lengths, GameEconConstructionCosts.TRACK_PRICING_LENGTH)
                lengths = Math.addExact(lengths, section.lengths.toLong())
                val end = minOf(length, Math.multiplyExact(lengths, GameEconConstructionCosts.TRACK_PRICING_LENGTH))
                result += RailwaySnapSectionSpan(section.kind, start, end)
            }
            return result
        }

    /** What carries the edge where it meets [nodeId] (`TrackEdge.kind(at:)`). */
    fun kindAt(nodeId: Long): TrackProfileSectionKind {
        val spans = sectionSpans
        return if (nodeId == from) spans.first().kind else spans.last().kind
    }

    fun start(direction: InterlockingDirection): Long =
        if (direction == InterlockingDirection.FORWARD) from else to

    fun end(direction: InterlockingDirection): Long =
        if (direction == InterlockingDirection.FORWARD) to else from

    fun traversalLeaving(nodeId: Long): InterlockingTraversal? = when (nodeId) {
        from -> InterlockingTraversal(id, InterlockingDirection.FORWARD)
        to -> InterlockingTraversal(id, InterlockingDirection.BACKWARD)
        else -> null
    }
}

/** A train as read by [RailwaySnapshotEngine] (`Train`). */
internal data class RailwaySnapTrain(
    val id: Long,
    val position: TrainPosition? = null,
    val trailEdges: List<Long> = emptyList(),
    val length: Long = 0L,
)

/** One four-track corridor member carried through [RailwaySnapshot] (`QuadTrackBinding.Member`). */
internal data class RailwaySnapQuadMember(
    val edge: Long,
    val slot: Int,
    val rangeStart: Long,
    val rangeEnd: Long,
    val reversed: Boolean = false,
    val corridorStart: Long,
    val corridorEnd: Long,
    val supportGroup: Int = 0,
)

/** One platform face carried through [RailwaySnapshot] (`QuadTrackBinding.StationFace`). */
internal data class RailwaySnapQuadFace(
    val station: Long,
    val faceId: String,
    val edge: Long,
    val boardRule: String = "open",
    val islandId: String? = null,
    val maxCars: Int? = null,
)

/** A four-track binding record carried through [RailwaySnapshot] (`QuadTrackBinding`, decision 1368). */
internal data class RailwaySnapQuadBinding(
    val id: Long,
    val realLine: String? = null,
    val arrangement: String,
    val trackCount: Int = 4,
    val members: List<RailwaySnapQuadMember>,
    val stationFaces: List<RailwaySnapQuadFace> = emptyList(),
)

/** Track network snapshot read by [RailwaySnapshotEngine] (`RailwayNetwork`). */
internal data class RailwaySnapNetwork(
    val nodes: List<RailwaySnapNode>,
    val edges: List<RailwaySnapEdge>,
    val platforms: List<EmptyRunPlatPlatform> = emptyList(),
) {
    private val nodesById: Map<Long, RailwaySnapNode> by lazy { nodes.associateBy { it.id } }
    private val edgesById: Map<Long, RailwaySnapEdge> by lazy { edges.associateBy { it.id } }
    private val platformsByEdge: Map<Long, List<EmptyRunPlatPlatform>> by lazy {
        platforms.groupBy { it.edge }
    }

    fun node(id: Long): RailwaySnapNode? = nodesById[id]

    fun edge(id: Long): RailwaySnapEdge? = edgesById[id]

    fun platformsOn(edgeId: Long): List<EmptyRunPlatPlatform> = platformsByEdge[edgeId].orEmpty()

    /** The centre line of edge [id], or `null` (`RailwayNetwork.geometry(of:)`). */
    fun geometry(id: Long): TrackGeometry? {
        val edge = edge(id) ?: return null
        val from = node(edge.from) ?: return null
        val to = node(edge.to) ?: return null
        return TrackGeometry.of(from.position, to.position, edge.curve, edge.profile)
    }

    /**
     * Whether node [id] is a tunnel portal: both a tunnel edge and a non-tunnel
     * edge meet there (`RailwayNetwork.isTunnelPortal(_:)`).
     */
    fun isTunnelPortal(id: Long): Boolean {
        val node = node(id) ?: return false
        val kinds = node.ends.mapNotNull { edge(it.edge)?.kindAt(id) }
        return kinds.any { it == TrackProfileSectionKind.TUNNEL } &&
            kinds.any { it != TrackProfileSectionKind.TUNNEL }
    }
}

/** World snapshot read by [RailwaySnapshotEngine] (`GameWorld`). */
internal data class RailwaySnapWorld(
    val network: RailwaySnapNetwork,
    val trains: List<RailwaySnapTrain> = emptyList(),
    val quadTrackBindings: List<RailwaySnapQuadBinding> = emptyList(),
) {
    fun train(id: Long): RailwaySnapTrain? = trains.firstOrNull { it.id == id }
}

/** An edge with its whole alignment, for renderers (`TrackAlignment`). */
internal data class TrackAlignment(
    val edge: RailwaySnapEdge,
    val geometry: TrackGeometry,
) {
    /** Stretches of the vertical profile from `from` node (`TrackAlignment.segments`). */
    val segments: List<TrackProfileSegment> get() = geometry.segments

    /** Steepest grade on the edge toward its `to` node (`TrackAlignment.steepestGrade`). */
    val steepestGrade: TrackProfileGrade get() = geometry.steepestGrade
}

/** The railway as a renderer needs it at one moment (`RailwaySnapshot`). */
internal data class RailwaySnapshot(
    val nodes: List<Node>,
    val edges: List<TrackAlignment>,
    val platforms: List<Platform>,
    val trains: List<Train>,
    val quadTrackBindings: List<RailwaySnapQuadBinding>,
) {
    /** A node of the track network (`RailwaySnapshot.Node`). */
    data class Node(
        val id: Long,
        val position: WorldCoordinate,
        val isTunnelPortal: Boolean,
    )

    /** A station's platform on the track network (`RailwaySnapshot.Platform`). */
    data class Platform(
        val platform: EmptyRunPlatPlatform,
        val height: Long,
        val structure: TrackProfileStructure,
        val points: List<WorldCoordinate>,
    )

    /** A placed train (`RailwaySnapshot.Train`). */
    data class Train(
        val id: Long,
        val head: TrackLocation,
        val body: List<WorldCoordinate>,
    )
}

/** Read-only snapshot rules (`RailwaySnapshot.swift`). */
internal object RailwaySnapshotEngine {
    /** Explicit structure to section kind (`TrackSectionKind.init(_:)`). */
    fun sectionKindFor(structure: TrackProfileStructure): TrackProfileSectionKind = when (structure) {
        TrackProfileStructure.SURFACE, TrackProfileStructure.AUTOMATIC -> TrackProfileSectionKind.SURFACE
        TrackProfileStructure.ELEVATED -> TrackProfileSectionKind.VIADUCT
        TrackProfileStructure.BRIDGE -> TrackProfileSectionKind.BRIDGE
        TrackProfileStructure.TUNNEL -> TrackProfileSectionKind.TUNNEL
    }

    /** Section kind to explicit structure (`TrackSectionKind.structure`). */
    fun structureFor(kind: TrackProfileSectionKind): TrackProfileStructure = when (kind) {
        TrackProfileSectionKind.SURFACE,
        TrackProfileSectionKind.EMBANKMENT,
        TrackProfileSectionKind.CUTTING,
        -> TrackProfileStructure.SURFACE

        TrackProfileSectionKind.VIADUCT -> TrackProfileStructure.ELEVATED
        TrackProfileSectionKind.BRIDGE -> TrackProfileStructure.BRIDGE
        TrackProfileSectionKind.TUNNEL -> TrackProfileStructure.TUNNEL
    }

    /** Edge [edgeId] with its alignment, or `null` (`GameWorld.trackAlignment(of:)`). */
    fun trackAlignment(world: RailwaySnapWorld, edgeId: Long): TrackAlignment? {
        val edge = world.network.edge(edgeId) ?: return null
        val geometry = world.network.geometry(edgeId) ?: return null
        return TrackAlignment(edge = edge, geometry = geometry)
    }

    /** Whether node [nodeId] is a tunnel portal (`GameWorld.isTunnelPortal(_:)`). */
    fun isTunnelPortal(world: RailwaySnapWorld, nodeId: Long): Boolean =
        world.network.isTunnelPortal(nodeId)

    /** Whether [position] is well formed and lies on [network] (`GameWorld.isOnTrack(_:)`). */
    fun isOnTrack(network: RailwaySnapNetwork, position: TrainPosition): Boolean {
        if (!position.isWellFormed) return false
        return when (position) {
            is TrainPosition.OnEdge -> {
                val edge = network.edge(position.traversal.edge) ?: return false
                position.offset in 0L..edge.length
            }
        }
    }

    /** Head location of [position] in world coordinates, or `null` (`GameWorld.location(of:)`). */
    fun location(world: RailwaySnapWorld, position: TrainPosition): TrackLocation? {
        if (!isOnTrack(world.network, position)) return null
        return when (position) {
            is TrainPosition.OnEdge ->
                world.network.geometry(position.traversal.edge)?.location(position.offset, position.traversal.direction)
        }
    }

    /** Centre line train [trainId]'s cars stand along, head to tail (`GameWorld.bodyPath(of:)`). */
    fun bodyPath(world: RailwaySnapWorld, trainId: Long): List<WorldCoordinate> {
        val train = world.train(trainId) ?: return emptyList()
        val position = train.position ?: return emptyList()
        val head = location(world, position) ?: return emptyList()
        val points = mutableListOf(head.position)
        var remaining = train.length

        fun follow(traversal: InterlockingTraversal, start: Long) {
            if (remaining <= 0L) return
            val geometry = world.network.geometry(traversal.edge) ?: return
            val end = maxOf(0L, Math.subtractExact(start, remaining))
            val distances = geometry.distances
            val (from, to) = if (traversal.direction == InterlockingDirection.FORWARD) {
                start to end
            } else {
                Math.subtractExact(geometry.length, start) to Math.subtractExact(geometry.length, end)
            }
            val between = distances.indices.filter { index ->
                if (from < to) {
                    distances[index] > from && distances[index] < to
                } else {
                    distances[index] < from && distances[index] > to
                }
            }
            val ordered = if (from < to) between else between.asReversed()
            for (index in ordered) {
                points += geometry.points[index]
            }
            points += geometry.location(to).position
            remaining = Math.subtractExact(remaining, Math.subtractExact(start, end))
        }

        when (position) {
            is TrainPosition.OnEdge -> {
                follow(position.traversal, position.offset)
                val trail = trailTraversals(world.network, position.traversal, train.trailEdges).orEmpty()
                for (behind in trail) {
                    if (remaining <= 0L) break
                    val behindEdge = requireNotNull(world.network.edge(behind.edge)) { "Unknown trail edge ${behind.edge}" }
                    follow(behind, behindEdge.length)
                }
            }
        }
        return points
    }

    /**
     * Platforms on the track network that the whole of train [trainId] stands
     * along (`GameWorld.trackPlatformsAlongWholeTrain(_:)`).
     */
    fun trackPlatformsAlongWholeTrain(world: RailwaySnapWorld, trainId: Long): List<EmptyRunPlatPlatform> {
        val train = world.train(trainId) ?: return emptyList()
        val position = train.position as? TrainPosition.OnEdge ?: return emptyList()
        if (train.trailEdges.isNotEmpty()) return emptyList()
        val edge = world.network.edge(position.traversal.edge) ?: return emptyList()
        val (tail, head) = if (position.traversal.direction == InterlockingDirection.FORWARD) {
            Math.subtractExact(position.offset, train.length) to position.offset
        } else {
            val fromEnd = Math.subtractExact(edge.length, position.offset)
            fromEnd to Math.addExact(fromEnd, train.length)
        }
        val low = minOf(tail, head)
        val high = maxOf(tail, head)
        return world.network.platformsOn(edge.id).filter { it.start <= low && high <= it.end }
    }

    /** Complete read-only renderer snapshot (`GameWorld.railwaySnapshot()`). */
    fun railwaySnapshot(world: RailwaySnapWorld): RailwaySnapshot {
        val nodes = world.network.nodes.map { node ->
            RailwaySnapshot.Node(
                id = node.id,
                position = node.position,
                isTunnelPortal = world.network.isTunnelPortal(node.id),
            )
        }
        val edges = world.network.edges.mapNotNull { trackAlignment(world, it.id) }
        val platforms = world.network.platforms.mapNotNull { platform ->
            val edge = world.network.edge(platform.edge) ?: return@mapNotNull null
            val geometry = world.network.geometry(platform.edge) ?: return@mapNotNull null
            val spanKind = edge.sectionSpans.firstOrNull { it.start <= platform.start && platform.start < it.end }?.kind
            val structure = spanKind?.let(::structureFor) ?: edge.structure
            RailwaySnapshot.Platform(
                platform = platform,
                height = geometry.height(platform.start),
                structure = structure,
                points = geometry.points(platform.start, platform.end),
            )
        }
        val trains = world.trains.mapNotNull { train ->
            val position = train.position ?: return@mapNotNull null
            val head = location(world, position) ?: return@mapNotNull null
            RailwaySnapshot.Train(
                id = train.id,
                head = head,
                body = bodyPath(world, train.id),
            )
        }
        return RailwaySnapshot(
            nodes = nodes,
            edges = edges,
            platforms = platforms,
            trains = trains,
            quadTrackBindings = world.quadTrackBindings,
        )
    }

    private fun trailTraversals(
        network: RailwaySnapNetwork,
        head: InterlockingTraversal,
        trail: List<Long>,
    ): List<InterlockingTraversal>? {
        val headEdge = network.edge(head.edge) ?: return null
        var node = headEdge.start(head.direction)
        val result = ArrayList<InterlockingTraversal>(trail.size)
        for (edgeId in trail) {
            val edge = network.edge(edgeId) ?: return null
            val leaving = edge.traversalLeaving(node) ?: return null
            val reversed = InterlockingTraversal(
                leaving.edge,
                if (leaving.direction == InterlockingDirection.FORWARD) InterlockingDirection.BACKWARD else InterlockingDirection.FORWARD,
            )
            result += reversed
            node = edge.start(reversed.direction)
        }
        return result
    }
}
