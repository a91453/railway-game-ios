package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of Phase 4.5 Stage S1 / S3A / F3c, Phase 4.6
 * Stage T, ARCHITECTURE decisions 29 and 51): track resources, spans,
 * occupancy conflicts, network sections between branch points, and maximum-flow
 * parallel track counts of `Sources/GameCore/Railway/TrackResources.swift`,
 * rule for rule.
 *
 * Reuses `StationID`, `TrainID`, `TrackNodeID`, `TrackEdgeID`,
 * `TrackEdgeDirection`, `TrackTraversal`, `TrackPlatform` (decision 2178),
 * `ApproachLockingResource` (decision 2139) and `MultiRegionJson` (decision
 * 2119). Pure values, whole numbers only; GameCore stays the sole authority
 * for a running game. Change iOS first: the tests lock the Swift source.
 */

/**
 * A stretch of an edge's chainage from [start] to [end], measured from its
 * `from` node (`TrackSpan`, Stage S3A).
 */
internal data class TrackSpan(
    val edge: TrackEdgeID,
    val start: Long,
    val end: Long,
) : Comparable<TrackSpan> {
    /** How long the span is (`TrackSpan.length`). */
    val length: Long get() = Math.subtractExact(end, start)

    /** By edge, then start, then end (`TrackSpan.<`). */
    override fun compareTo(other: TrackSpan): Int =
        compareValuesBy(this, other, TrackSpan::edge, TrackSpan::start, TrackSpan::end)

    /**
     * 64-bit mixed hash word identical to Swift's `TrackSpan.hashWord`.
     */
    val hashWord: ULong
        get() = (edge.number.toULong() * 0x9E37_79B9_7F4A_7C15uL) xor
            (start.toULong() * 0xC2B2_AE3D_27D4_EB4FuL) xor
            end.toULong()

    /** Converts to decision 2139's [ApproachLockingResource.Span]. */
    fun toApproachLocking(): ApproachLockingResource.Span =
        ApproachLockingResource.Span(edge = edge.number, start = start, end = end)

    companion object {
        fun fromApproachLocking(span: ApproachLockingResource.Span): TrackSpan =
            TrackSpan(edge = TrackEdgeID.edge(span.edge), start = span.start, end = span.end)
    }
}

/**
 * A piece of track a train can occupy or reserve: a node of the railway graph
 * or a span of an edge (`TrackResource`, Stage S3A / Stage T).
 */
internal sealed interface TrackResource : Comparable<TrackResource>, MultiRegionEncodable {
    data class Node(val node: TrackNodeID) : TrackResource {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "node" to MultiRegionJson.number(node.number),
        )
    }

    data class Span(val span: TrackSpan) : TrackResource {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "edge" to MultiRegionJson.number(span.edge.number),
            "start" to MultiRegionJson.number(span.start),
            "end" to MultiRegionJson.number(span.end),
        )
    }

    /** Nodes before spans; each kind in its own order (`TrackResource.<`). */
    override fun compareTo(other: TrackResource): Int = when (this) {
        is Node -> when (other) {
            is Node -> node.compareTo(other.node)
            is Span -> -1
        }

        is Span -> when (other) {
            is Node -> 1
            is Span -> span.compareTo(other.span)
        }
    }

    /** Converts to decision 2139's [ApproachLockingResource]. */
    fun toApproachLocking(): ApproachLockingResource = when (this) {
        is Node -> ApproachLockingResource.Node(node.number)
        is Span -> span.toApproachLocking()
    }

    companion object {
        private val TAG_KEYS = listOf("tile", "node", "link", "edge")

        fun fromApproachLocking(resource: ApproachLockingResource): TrackResource = when (resource) {
            is ApproachLockingResource.Node -> Node(TrackNodeID.node(resource.node))
            is ApproachLockingResource.Span -> Span(TrackSpan.fromApproachLocking(resource))
        }

        /**
         * Decodes `{"node": n}` (`n >= 1`) or `{"edge": n, "start": s, "end": e}`
         * (`n >= 1`, `0 <= s < e`), refusing legacy grid `"tile"` / `"link"`
         * tags and missing or multiple tags (`TrackResource.init(from:)`).
         */
        fun fromJson(json: JsonValue): TrackResource {
            val container = MultiRegionJsonObject(json)
            val tags = TAG_KEYS.filter { it in container.keys }
            if (tags.size != 1) {
                throw MultiRegionDecodingException("A track resource is exactly one of a node or an edge's span.")
            }
            return when (val tag = tags[0]) {
                "tile", "link" -> throw MultiRegionDecodingException(
                    "Track on the grid (\"$tag\") is no longer supported: " +
                        "the grid was removed in Stage F3c. Only a save made by hand could hold it.",
                )

                "node" -> {
                    val number = container.long("node")
                    if (number < 1L) {
                        throw MultiRegionDecodingException("Track node numbers start at 1.")
                    }
                    Node(TrackNodeID.node(number))
                }

                else -> {
                    val number = container.long("edge")
                    val start = container.long("start")
                    val end = container.long("end")
                    if (number < 1L || start < 0L || start >= end) {
                        throw MultiRegionDecodingException(
                            "A span lies along an edge numbered from 1, from 0 or more to further on.",
                        )
                    }
                    Span(TrackSpan(edge = TrackEdgeID.edge(number), start = start, end = end))
                }
            }
        }

        fun fromJson(text: String): TrackResource = fromJson(MultiRegionJson.parse(text))
    }
}

/** A resource occupied by two or more trains (`TrackConflict`). */
internal data class TrackConflict(
    val resource: TrackResource,
    /** Trains occupying it, in ascending ID order. */
    val trains: List<TrainID>,
)

/** A run of the track network between branch points (`NetworkSection`, Stage F3c). */
internal data class NetworkSection(
    val traversals: List<TrackTraversal>,
    val nodes: List<TrackNodeID>,
    val isLoop: Boolean,
)

/** An edge end at a node as read by [TrackResourcesEngine] (`TrackNodeEnd`). */
internal data class TrackResourcesNodeEnd(
    val edge: TrackEdgeID,
    val exits: List<TrackEdgeID> = emptyList(),
)

/** A node of the track network as read by [TrackResourcesEngine] (`TrackNode`). */
internal data class TrackResourcesNode(
    val id: TrackNodeID,
    val ends: List<TrackResourcesNodeEnd> = emptyList(),
) {
    fun endOf(edge: TrackEdgeID): TrackResourcesNodeEnd? = ends.firstOrNull { it.edge == edge }
}

/** An edge of the track network as read by [TrackResourcesEngine] (`TrackEdge`). */
internal data class TrackResourcesEdge(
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

/** Track network snapshot read by [TrackResourcesEngine] (`RailwayNetwork`). */
internal data class TrackResourcesNetwork(
    /** Nodes in ascending ID order. */
    val nodes: List<TrackResourcesNode>,
    /** Edges in ascending ID order. */
    val edges: List<TrackResourcesEdge>,
    /** Platforms (sorted into canonical `TrackPlatform` order internally). */
    val platforms: List<TrackPlatform> = emptyList(),
) {
    private val nodesById: Map<TrackNodeID, TrackResourcesNode> by lazy {
        val map = HashMap<TrackNodeID, TrackResourcesNode>(nodes.size)
        for (node in nodes) map.putIfAbsent(node.id, node)
        map
    }

    private val edgeIndices: Map<TrackEdgeID, Int> by lazy {
        val map = HashMap<TrackEdgeID, Int>(edges.size)
        for ((index, edge) in edges.withIndex()) map.putIfAbsent(edge.id, index)
        map
    }

    val orderedPlatforms: List<TrackPlatform> by lazy { platforms.sorted() }

    private val platformsByEdge: Map<TrackEdgeID, List<TrackPlatform>> by lazy {
        orderedPlatforms.groupBy { it.edge }
    }

    private val spansByEdge: Map<TrackEdgeID, List<TrackSpan>> by lazy {
        edges.associate { it.id to cutSpans(it.id, it.length) }
    }

    fun node(id: TrackNodeID): TrackResourcesNode? = nodesById[id]

    fun edgeIndex(id: TrackEdgeID): Int? = edgeIndices[id]

    fun edge(id: TrackEdgeID): TrackResourcesEdge? = edgeIndices[id]?.let { edges[it] }

    fun platformsOn(edge: TrackEdgeID): List<TrackPlatform> = platformsByEdge[edge].orEmpty()

    fun spans(id: TrackEdgeID): List<TrackSpan> = spansByEdge[id].orEmpty()

    private fun cutSpans(id: TrackEdgeID, length: Long): List<TrackSpan> {
        val equal = TrackResourcesEngine.equalSpans(id, length)
        val cuts = platformsOn(id).flatMap { listOf(it.start, it.end) }
        if (cuts.isEmpty()) return equal
        val boundaries = ArrayList<Long>(equal.size + cuts.size + 1)
        var next = 0
        for (boundary in equal.map { it.start } + length) {
            while (next < cuts.size && cuts[next] <= boundary) {
                if (boundaries.lastOrNull() != cuts[next]) boundaries.add(cuts[next])
                next += 1
            }
            if (boundaries.lastOrNull() != boundary) boundaries.add(boundary)
        }
        return boundaries.zipWithNext { start, end -> TrackSpan(edge = id, start = start, end = end) }
    }
}

/** A train snapshot as read by [TrackResourcesEngine] (`Train`). */
internal data class TrackResourcesTrain(
    val id: TrainID,
    val position: TrainCorePosition? = null,
    val trailEdges: List<TrackEdgeID> = emptyList(),
    val length: Long = 0L,
)

/** A service line snapshot as read by [TrackResourcesEngine.lineTrackCounts] (`ServiceLine`). */
internal data class TrackResourcesLine(
    val id: Long,
    val stops: List<StationID>,
)

/** World snapshot read by [TrackResourcesEngine] (`GameWorld`). */
internal data class TrackResourcesWorld(
    val network: TrackResourcesNetwork,
    val trains: List<TrackResourcesTrain> = emptyList(),
    val lines: List<TrackResourcesLine> = emptyList(),
) {
    fun train(id: TrainID): TrackResourcesTrain? = trains.firstOrNull { it.id == id }

    fun line(id: Long): TrackResourcesLine? = lines.firstOrNull { it.id == id }
}

/** Occupancy, conflict, network section, and parallel track rules (`TrackResources.swift`). */
internal object TrackResourcesEngine {
    /** Longest equal span of an edge: 1,024 units / 16 m (`RailwayNetwork.spanLength`). */
    const val SPAN_LENGTH: Long = 1_024L

    /** Equal spans of [edge] of [length] (`RailwayNetwork.spans(of:length:)`). */
    fun equalSpans(edge: TrackEdgeID, length: Long): List<TrackSpan> {
        require(length > 0L) { "spans(of:length:) needs a length" }
        val count = Math.addExact(length, SPAN_LENGTH - 1L) / SPAN_LENGTH
        val result = ArrayList<TrackSpan>(count.toInt())
        var k = 0L
        while (k < count) {
            result.add(
                TrackSpan(
                    edge = edge,
                    start = Math.multiplyExact(k, length) / count,
                    end = Math.multiplyExact(k + 1L, length) / count,
                ),
            )
            k += 1L
        }
        return result
    }

    /** Resources occupied by train [id] in resource order (`GameWorld.occupiedResources(of:)`). */
    fun occupiedResources(world: TrackResourcesWorld, id: TrainID): List<TrackResource> {
        val train = world.train(id) ?: return emptyList()
        return occupied(world.network, train)
    }

    /** Resources occupied by [train] in resource order (`GameWorld.occupied(_:)`). */
    fun occupied(network: TrackResourcesNetwork, train: TrackResourcesTrain): List<TrackResource> {
        val pos = train.position ?: return emptyList()
        val headEdge = network.edge(pos.traversal.edge) ?: return emptyList()
        val resources = HashSet<TrackResource>()

        fun cover(traversal: TrackTraversal, from: Long, to: Long) {
            val edge = network.edge(traversal.edge) ?: return
            val forward = traversal.direction == TrackEdgeDirection.FORWARD
            if (from == 0L) {
                resources.add(TrackResource.Node(if (forward) edge.from else edge.to))
            }
            if (to == edge.length) {
                resources.add(TrackResource.Node(if (forward) edge.to else edge.from))
            }
            val low = if (forward) from else edge.length - to
            val high = if (forward) to else edge.length - from
            for (span in network.spans(edge.id)) {
                val a = maxOf(low, span.start)
                val b = minOf(high, span.end)
                if (a < b || (a == b && a > 0L && a < edge.length)) {
                    resources.add(TrackResource.Span(span))
                }
            }
        }

        cover(pos.traversal, maxOf(0L, pos.offset - train.length), pos.offset)
        var remaining = Math.subtractExact(train.length, pos.offset)
        if (remaining > 0L && train.trailEdges.isNotEmpty()) {
            val behind = trailTraversals(network, headEdge, pos.traversal, train.trailEdges)
            if (behind != null) {
                for (traversal in behind) {
                    if (remaining <= 0L) break
                    val edge = network.edge(traversal.edge) ?: break
                    cover(traversal, maxOf(0L, edge.length - remaining), edge.length)
                    remaining = Math.subtractExact(remaining, edge.length)
                }
            }
        }
        return resources.sorted()
    }

    /** Every resource occupied by two or more trains (`GameWorld.occupancyConflicts()`). */
    fun occupancyConflicts(world: TrackResourcesWorld): List<TrackConflict> {
        val occupants = HashMap<TrackResource, MutableList<TrainID>>()
        for (train in world.trains) {
            for (resource in occupiedResources(world, train.id)) {
                occupants.getOrPut(resource) { mutableListOf() }.add(train.id)
            }
        }
        return occupants
            .filter { it.value.size > 1 }
            .map { TrackConflict(resource = it.key, trains = it.value.sorted()) }
            .sortedBy { it.resource }
    }

    /** Every section of [network] between branch points, then plain rings (`GameWorld.networkSections()`). */
    fun networkSections(network: TrackResourcesNetwork): List<NetworkSection> {
        fun isPlain(node: TrackResourcesNode): Boolean =
            node.ends.size == 2 && node.ends[1].edge in node.ends[0].exits

        val sections = mutableListOf<NetworkSection>()
        val covered = HashSet<TrackEdgeID>()

        fun walk(start: TrackResourcesNode, first: TrackTraversal) {
            val traversals = mutableListOf(first)
            val nodes = mutableListOf(start.id)
            val startPlain = isPlain(start)
            while (true) {
                val last = traversals[traversals.size - 1]
                val edge = network.edge(last.edge) ?: break
                val here = network.node(edge.end(last.direction)) ?: break
                val isEnd = here.id == start.id || !isPlain(here)
                if (!isEnd || !startPlain) {
                    nodes.add(here.id)
                }
                if (isEnd) break
                val nextEnd = here.ends.firstOrNull { it.edge != edge.id } ?: break
                val step = network.edge(nextEnd.edge)?.traversalLeaving(here.id) ?: break
                traversals.add(step)
            }
            for (traversal in traversals) covered.add(traversal.edge)
            sections.add(NetworkSection(traversals = traversals, nodes = nodes, isLoop = startPlain))
        }

        for (node in network.nodes) {
            if (isPlain(node)) continue
            for (end in node.ends) {
                if (end.edge in covered) continue
                val first = network.edge(end.edge)?.traversalLeaving(node.id) ?: continue
                walk(node, first)
            }
        }
        for (edge in network.edges) {
            if (edge.id in covered) continue
            val start = network.node(edge.from) ?: continue
            walk(start, TrackTraversal(edge = edge.id, direction = TrackEdgeDirection.FORWARD))
        }
        return sections
    }

    /**
     * Maximum number of track-disjoint paths joining stations [a] and [b]
     * (`GameWorld.parallelTracks(between:and:)`).
     */
    fun parallelTracks(network: TrackResourcesNetwork, a: StationID, b: StationID): Int {
        if (a == b) return 0
        var hasA = false
        var hasB = false
        val cutsByEdge = HashMap<TrackEdgeID, MutableList<TrackPlatform>>()
        var totalCuts = 0
        for (platform in network.orderedPlatforms) {
            if (platform.station == a.rawValue) {
                hasA = true
                cutsByEdge.getOrPut(platform.edge) { mutableListOf() }.add(platform)
                totalCuts += 1
            } else if (platform.station == b.rawValue) {
                hasB = true
                cutsByEdge.getOrPut(platform.edge) { mutableListOf() }.add(platform)
                totalCuts += 1
            }
        }
        if (!hasA || !hasB) return 0
        val edgeCount = network.edges.size
        val totalStretches = edgeCount + totalCuts
        val graph = UnitFlow(2 + 2 * totalStretches)
        val firstStretch = IntArray(edgeCount)
        val lastStretch = IntArray(edgeCount)
        var stretches = 0
        for ((edgeIdx, edge) in network.edges.withIndex()) {
            firstStretch[edgeIdx] = stretches
            val cuts = cutsByEdge[edge.id]
            if (cuts != null) {
                for ((index, platform) in cuts.withIndex()) {
                    val left = stretches + index
                    val right = left + 1
                    if (platform.station == a.rawValue) {
                        graph.add(UnitFlow.SOURCE, UnitFlow.entry(left), UnitFlow.UNLIMITED)
                        graph.add(UnitFlow.SOURCE, UnitFlow.entry(right), UnitFlow.UNLIMITED)
                    } else {
                        graph.add(UnitFlow.exit(left), UnitFlow.SINK, UnitFlow.UNLIMITED)
                        graph.add(UnitFlow.exit(right), UnitFlow.SINK, UnitFlow.UNLIMITED)
                    }
                }
                lastStretch[edgeIdx] = stretches + cuts.size
                stretches += cuts.size + 1
            } else {
                lastStretch[edgeIdx] = stretches
                stretches += 1
            }
        }
        for (stretch in 0 until stretches) {
            graph.add(UnitFlow.entry(stretch), UnitFlow.exit(stretch), 1)
        }
        fun stretchAt(edge: TrackEdgeID, node: TrackNodeID): Int? {
            val edgeIdx = network.edgeIndex(edge) ?: return null
            return if (network.edges[edgeIdx].from == node) firstStretch[edgeIdx] else lastStretch[edgeIdx]
        }
        for (node in network.nodes) {
            for (end in node.ends) {
                val from = stretchAt(end.edge, node.id) ?: continue
                for (exit in end.exits) {
                    val to = stretchAt(exit, node.id) ?: continue
                    graph.add(UnitFlow.exit(from), UnitFlow.entry(to), UnitFlow.UNLIMITED)
                }
            }
        }
        return graph.maximumFlow()
    }

    /**
     * Separate track counts between consecutive stops of line [lineId], or
     * `null` if the line does not exist (`GameWorld.lineTrackCounts(_:)`).
     */
    fun lineTrackCounts(world: TrackResourcesWorld, lineId: Long): List<Int>? {
        val line = world.line(lineId) ?: return null
        if (line.stops.size < 2) return emptyList()
        return (0 until line.stops.size - 1).map { i ->
            parallelTracks(world.network, line.stops[i], line.stops[i + 1])
        }
    }

    private fun trailTraversals(
        network: TrackResourcesNetwork,
        headEdge: TrackResourcesEdge,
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

    private class UnitFlow(vertexCount: Int) {
        private val arcs = ArrayList<MutableList<Int>>(maxOf(2, vertexCount)).apply {
            repeat(maxOf(2, vertexCount)) { add(mutableListOf()) }
        }
        private val targets = ArrayList<Int>(maxOf(2, vertexCount) * 3)
        private val room = ArrayList<Int>(maxOf(2, vertexCount) * 3)

        fun add(from: Int, to: Int, capacity: Int) {
            val needed = maxOf(from, to) + 1
            while (arcs.size < needed) arcs.add(mutableListOf())
            arcs[from].add(targets.size)
            targets.add(to)
            room.add(capacity)
            arcs[to].add(targets.size)
            targets.add(from)
            room.add(0)
        }

        fun maximumFlow(): Int {
            val vertexCount = arcs.size
            val arrivedBy = IntArray(vertexCount) { -1 }
            val seenStamp = IntArray(vertexCount)
            val queue = IntArray(vertexCount)
            var stamp = 0
            var flow = 0
            while (true) {
                stamp += 1
                seenStamp[SOURCE] = stamp
                arrivedBy[SOURCE] = -1
                var head = 0
                var tail = 0
                queue[tail++] = SOURCE
                while (head < tail && seenStamp[SINK] != stamp) {
                    val here = queue[head++]
                    for (arc in arcs[here]) {
                        if (room[arc] <= 0) continue
                        val target = targets[arc]
                        if (seenStamp[target] != stamp) {
                            seenStamp[target] = stamp
                            arrivedBy[target] = arc
                            queue[tail++] = target
                        }
                    }
                }
                if (seenStamp[SINK] != stamp) return flow
                var vertex = SINK
                while (arrivedBy[vertex] != -1) {
                    val arc = arrivedBy[vertex]
                    room[arc] = room[arc] - 1
                    room[arc xor 1] = room[arc xor 1] + 1
                    vertex = targets[arc xor 1]
                }
                flow += 1
            }
        }

        companion object {
            const val SOURCE = 0
            const val SINK = 1
            const val UNLIMITED = Int.MAX_VALUE / 2

            fun entry(stretch: Int): Int = 2 + 2 * stretch

            fun exit(stretch: Int): Int = 3 + 2 * stretch
        }
    }
}
