package io.github.a91453.railwaygame

/*
 * Decision 2193 (Android 1:1 port of Phase 4.5 Stages S3/S3A/S3B/S4/F2/F2b/F3c,
 * ARCHITECTURE decisions 29, 30, 51, 52, 53, 124, 217, 513, 515, 687, 691, 716,
 * 951, 970, 1038, 1199, 1709 and 1896): the continuous railway network of
 * `Sources/GameCore/Railway/RailwayNetwork.swift`, rule for rule.
 *
 * All new types are nested inside [RailwayNetworkEngine] to prevent top-level
 * symbol collisions with existing engines (`RailwayNetworkTrainsEngine`,
 * `TrackGraphEngine`, `TrackResourcesEngine`) or parallel branches. Reuses
 * existing value types on `main`: `TrackNodeID`, `TrackEdgeID`,
 * `TrackEdgeDirection`, `TrackTraversal`, `TrackPlatform`, `TrackSpan`,
 * `TrackEdgePair`, `TrackEdgeGrid`, `TrackEdgeGridBox`, `TrackClearanceCurve`,
 * `TrackClearanceGeometry`, `TrackClearancePoint`, `TrackClearanceProfile`,
 * `TrackClearanceStructure`, `TrackClearanceSection`, `TrackClearanceShape`,
 * `TrackClearanceBox`, `TrackFoulingEngine`, `TrackFoulingPrepared`,
 * `TrackGeometry`, `TrackGeometryCurves`, `TrackProfile`, `TrackProfileGrade`,
 * `TrackProfileStructure`, `TrackEdgeSection`, `TrackSectionKind`,
 * `TrackSectionSpan`, `TrackSectionsEngine`, `TrackSpeedLimit`, `TrackSystem`,
 * `TrackSystemEngine`, `TrackGauge`, `CurveSpeedCurve`, `CurveSpeedPlanPoint`,
 * `StationID`, `WorldCoordinate`, `WorldCoordPlanVector`, `CatalogPlanPoint`,
 * `GameEconConstructionCosts` and `MultiRegionJson`.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). Where Swift traps on precondition failure this
 * throws [IllegalArgumentException]; on signed integer overflow this throws
 * [ArithmeticException]. GameCore stays the sole authority for a running game;
 * change iOS first (tests lock the Swift source SHA-256).
 */

internal object RailwayNetworkEngine {
    // region Constants

    /** Valid node heights in a world (`RailwayNetwork.heightRange`, decision 513). */
    val HEIGHT_RANGE: LongRange = -65_536L..4_096L

    /** How far from a node two edges ending there may meet in plan (`RailwayNetwork.junctionZone`). */
    const val JUNCTION_ZONE: Long = 1_024L

    /** Least plan spacing between centre lines of two edges at one level (`RailwayNetwork.trackSpacing`). */
    const val TRACK_SPACING: Long = 256L

    /** Maximum track distance between points closer than [TRACK_SPACING] (`RailwayNetwork.partingReach`). */
    const val PARTING_REACH: Long = 32_768L

    /** Longest equal span of an edge: 1,024 units / 16 m (`RailwayNetwork.spanLength`). */
    const val SPAN_LENGTH: Long = 1_024L

    /** Track distance threshold for fouling spans: 512 units / 8 m (`RailwayNetwork.foulingLength`). */
    const val FOULING_LENGTH: Long = 512L

    // endregion

    // region Graph value types

    /** An edge's end at a node and the edges a train arriving along it may leave by (`TrackNodeEnd`). */
    data class TrackNodeEnd(
        val edge: TrackEdgeID,
        val direction: WorldCoordPlanVector,
        val exits: List<TrackEdgeID> = emptyList(),
    )

    /** A node of the track network: a point where edges end and meet (`TrackNode`). */
    data class TrackNode(
        val id: TrackNodeID,
        val position: WorldCoordinate,
        val ends: List<TrackNodeEnd> = emptyList(),
    ) {
        /** The end of [edge] at this node, if the edge ends here (`TrackNode.end(of:)`). */
        fun endOf(edge: TrackEdgeID): TrackNodeEnd? = ends.firstOrNull { it.edge == edge }
    }

    /** One edge to build with `GameWorld.buildTrackEdges(_:)` (`TrackEdgePlan`). */
    data class TrackEdgePlan(
        val from: TrackNodeID,
        val to: TrackNodeID,
        val curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
        val profile: TrackProfile = TrackProfile.UNIFORM,
        val structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
        val mountain: Boolean = false,
        val system: TrackSystem? = null,
        val gauge: TrackGauge? = null,
    )

    /** An edge of the railway graph: a stretch of track between two nodes (`TrackEdge`). */
    @ConsistentCopyVisibility
    data class TrackEdge private constructor(
        val id: TrackEdgeID,
        val from: TrackNodeID,
        val to: TrackNodeID,
        val curve: TrackClearanceCurve,
        val length: Long,
        val profile: TrackProfile,
        val structure: TrackProfileStructure,
        val sections: List<TrackEdgeSection>,
        val speedLimits: List<TrackSpeedLimit>,
        val mountain: Boolean,
        val system: TrackSystem,
        val gauge: TrackGauge,
    ) {
        /** The steepest grade it may have (`TrackEdge.maximumGrade`, decision 515). */
        val maximumGrade: TrackProfileGrade
            get() = TrackProfile.maximumGrade(mountain = mountain)

        /** The node a traversal of this edge ends at (`TrackEdge.end(of:)`). */
        fun end(direction: TrackEdgeDirection): TrackNodeID =
            if (direction == TrackEdgeDirection.FORWARD) to else from

        /** The node a traversal of this edge starts from (`TrackEdge.start(of:)`). */
        fun start(direction: TrackEdgeDirection): TrackNodeID =
            if (direction == TrackEdgeDirection.FORWARD) from else to

        /** The traversal of this edge leaving [node], or `null` (`TrackEdge.traversal(leaving:)`). */
        fun traversalLeaving(node: TrackNodeID): TrackTraversal? = when (node) {
            from -> TrackTraversal(edge = id, direction = TrackEdgeDirection.FORWARD)
            to -> TrackTraversal(edge = id, direction = TrackEdgeDirection.BACKWARD)
            else -> null
        }

        /** Stretches carried alike (`TrackEdge.sectionSpans`). */
        val sectionSpans: List<TrackSectionSpan>
            get() = TrackSectionsEngine.sectionSpans(length = length, structure = structure, sections = sections)

        /** What carries the edge where it meets [node] (`TrackEdge.kind(at:)`). */
        fun kind(at: TrackNodeID): TrackSectionKind {
            val spans = sectionSpans
            return if (at == from) spans[0].kind else spans[spans.size - 1].kind
        }

        companion object {
            /** Creates a [TrackEdge], resetting [gauge] to [TrackGauge.DEFAULT] for guideways. */
            operator fun invoke(
                id: TrackEdgeID,
                from: TrackNodeID,
                to: TrackNodeID,
                curve: TrackClearanceCurve,
                length: Long,
                profile: TrackProfile = TrackProfile.UNIFORM,
                structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
                sections: List<TrackEdgeSection> = emptyList(),
                speedLimits: List<TrackSpeedLimit> = emptyList(),
                mountain: Boolean = false,
                system: TrackSystem = TrackSystem.CONVENTIONAL,
                gauge: TrackGauge = TrackGauge.DEFAULT,
            ): TrackEdge = TrackEdge(
                id = id,
                from = from,
                to = to,
                curve = curve,
                length = length,
                profile = profile,
                structure = structure,
                sections = sections,
                speedLimits = speedLimits,
                mountain = mountain,
                system = system,
                gauge = if (system.isGuideway) TrackGauge.DEFAULT else gauge,
            )
        }
    }

    /** End nodes and length of an edge (`RailwayNetwork.ends(ofEdge:)`). */
    data class EdgeEnds(val from: TrackNodeID, val to: TrackNodeID, val length: Long)

    /** Track system and lowest edge at a node (`RailwayNetwork.system(at:)`). */
    data class NodeSystem(val system: TrackSystem, val edge: TrackEdgeID)

    /** What an edge is to trains (`RailwayNetwork.Closure`, decision 716). */
    enum class Closure { OPEN, CLOSING, CLOSED }

    /** Deferred fouling updates accumulated during a batch track edit (`DeferredFouling`). */
    private data class DeferredFouling(
        var depth: Int = 1,
        val nodes: MutableSet<TrackNodeID> = LinkedHashSet(),
        val edges: MutableSet<TrackEdgeID> = LinkedHashSet(),
    ) {
        fun copy(): DeferredFouling = DeferredFouling(
            depth = depth,
            nodes = LinkedHashSet(nodes),
            edges = LinkedHashSet(edges),
        )
    }

    // endregion

    // region Static span & search helpers

    /**
     * Equal spans of [edge] of [length], from its `from` node
     * (`RailwayNetwork.spans(of:length:)`).
     */
    fun spans(edge: TrackEdgeID, length: Long): List<TrackSpan> {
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

    /**
     * Interpolation-assisted binary search for [number] among [count] elements
     * whose ascending numbers are read by [numberAt] (`RailwayNetwork.index(of:count:numberAt:)`,
     * decision 1038).
     */
    fun index(number: Long, count: Int, numberAt: (Int) -> Long): Int? {
        var low = 0
        var high = count - 1
        if (count > 0) {
            val first = numberAt(0)
            val guess = number - first
            val overflow = ((number xor first) and (number xor guess)) < 0L
            if (!overflow && guess >= 0L) {
                val place = minOf(guess, (count - 1).toLong()).toInt()
                val at = numberAt(place)
                if (at == number) return place
                if (at < number) {
                    return null
                } else {
                    high = place - 1
                    val past = at - number
                    val overflowed = ((at xor number) and (at xor past)) < 0L
                    if (!overflowed && past <= place.toLong()) {
                        val back = place - past.toInt()
                        val there = numberAt(back)
                        if (there == number) return back
                        if (there > number) return null
                        low = back + 1
                    }
                }
            }
        }
        while (low <= high) {
            val middle = low + (high - low) / 2
            val candidate = numberAt(middle)
            if (candidate == number) return middle
            if (candidate < number) {
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return null
    }

    // endregion

    // region RailwayNetwork

    /**
     * The continuous railway of a world (`RailwayNetwork`), with value-type
     * [copy] semantics and full JSON serialization matching Swift's `Codable`.
     */
    class RailwayNetwork private constructor(
        private val _nodes: MutableList<TrackNode>,
        private val _edges: MutableList<TrackEdge>,
        nextNodeNumber: Long,
        nextEdgeNumber: Long,
        private val _platforms: MutableList<TrackPlatform>,
        private val _spacingExemptions: MutableList<TrackEdgePair>,
        private val _closedEdges: MutableList<TrackEdgeID>,
        private val _closingEdges: MutableList<TrackEdgeID>,
        private var _foulingSpans: Map<TrackSpan, Set<TrackSpan>>,
        private val edgeSpans: MutableMap<TrackEdgeID, List<TrackSpan>>,
        private val platformsByEdge: MutableMap<TrackEdgeID, MutableList<TrackPlatform>>,
        private val platformsByStation: MutableMap<StationID, MutableList<TrackPlatform>>,
        private val _edgeGrid: TrackEdgeGrid,
        private val deferredFouling: MutableList<DeferredFouling>,
    ) : MultiRegionEncodable {

        /** An empty network, handing out numbers from 1 (`RailwayNetwork.init()`). */
        constructor() : this(
            _nodes = mutableListOf(),
            _edges = mutableListOf(),
            nextNodeNumber = 1L,
            nextEdgeNumber = 1L,
            _platforms = mutableListOf(),
            _spacingExemptions = mutableListOf(),
            _closedEdges = mutableListOf(),
            _closingEdges = mutableListOf(),
            _foulingSpans = emptyMap(),
            edgeSpans = HashMap(),
            platformsByEdge = HashMap(),
            platformsByStation = HashMap(),
            _edgeGrid = TrackEdgeGrid(),
            deferredFouling = mutableListOf(),
        )

        var nextNodeNumber: Long = nextNodeNumber
            private set

        var nextEdgeNumber: Long = nextEdgeNumber
            private set

        val nodes: List<TrackNode> get() = _nodes
        val edges: List<TrackEdge> get() = _edges
        val platforms: List<TrackPlatform> get() = _platforms
        val spacingExemptions: List<TrackEdgePair> get() = _spacingExemptions
        val closedEdges: List<TrackEdgeID> get() = _closedEdges
        val closingEdges: List<TrackEdgeID> get() = _closingEdges
        val foulingSpans: Map<TrackSpan, Set<TrackSpan>> get() = _foulingSpans
        val edgeGrid: TrackEdgeGrid get() = _edgeGrid

        /** Whether the network has no nodes/edges and has never handed out an ID (`isPristine`). */
        val isPristine: Boolean
            get() = _nodes.isEmpty() && _edges.isEmpty() && nextNodeNumber == 1L && nextEdgeNumber == 1L

        /** Independent deep value copy (matching Swift struct copy semantics). */
        fun copy(): RailwayNetwork = RailwayNetwork(
            _nodes = ArrayList(_nodes),
            _edges = ArrayList(_edges),
            nextNodeNumber = nextNodeNumber,
            nextEdgeNumber = nextEdgeNumber,
            _platforms = ArrayList(_platforms),
            _spacingExemptions = ArrayList(_spacingExemptions),
            _closedEdges = ArrayList(_closedEdges),
            _closingEdges = ArrayList(_closingEdges),
            _foulingSpans = _foulingSpans.mapValues { it.value.toSet() },
            edgeSpans = HashMap(edgeSpans),
            platformsByEdge = platformsByEdge.mapValuesTo(HashMap()) { ArrayList(it.value) },
            platformsByStation = platformsByStation.mapValuesTo(HashMap()) { ArrayList(it.value) },
            _edgeGrid = _edgeGrid.copy(),
            deferredFouling = deferredFouling.mapTo(mutableListOf()) { it.copy() },
        )

        // region Spans

        /** Spans of edge [id] of [length], cut at platform ends (`spans(of:length:)`). */
        fun spans(of: TrackEdgeID, length: Long): List<TrackSpan> {
            val cached = edgeSpans[of]
            if (cached != null && cached.lastOrNull()?.end == length) return cached
            return cutSpans(of, length)
        }

        /** Works out [spans] from the edge's length and platforms (`cutSpans(of:length:)`). */
        private fun cutSpans(id: TrackEdgeID, length: Long): List<TrackSpan> {
            val equal = RailwayNetworkEngine.spans(edge = id, length = length)
            val cuts = platformsOn(id).flatMap { listOf(it.start, it.end) }
            if (cuts.isEmpty()) return equal
            val boundaries = ArrayList<Long>(equal.size + cuts.size + 1)
            var next = 0
            val targets = ArrayList<Long>(equal.size + 1)
            for (span in equal) targets.add(span.start)
            targets.add(length)
            for (boundary in targets) {
                while (next < cuts.size && cuts[next] <= boundary) {
                    if (boundaries.lastOrNull() != cuts[next]) boundaries.add(cuts[next])
                    next += 1
                }
                if (boundaries.lastOrNull() != boundary) boundaries.add(boundary)
            }
            val spans = ArrayList<TrackSpan>(maxOf(0, boundaries.size - 1))
            for (i in 0 until boundaries.size - 1) {
                spans.add(TrackSpan(edge = id, start = boundaries[i], end = boundaries[i + 1]))
            }
            return spans
        }

        // endregion

        // region Platforms

        /** The platforms on edge [id], in order along it (`platforms(on:)`). */
        fun platformsOn(id: TrackEdgeID): List<TrackPlatform> = platformsByEdge[id] ?: emptyList()

        /** The platforms of station [id], in order along the track (`platforms(of:)`). */
        fun platformsOf(id: StationID): List<TrackPlatform> = platformsByStation[id] ?: emptyList()

        /** Adds [platform], which the caller has checked fits its edge (`addPlatform(_:)`). */
        fun addPlatform(platform: TrackPlatform) {
            val insertAt = _platforms.indexOfFirst { platform < it }.let { if (it >= 0) it else _platforms.size }
            _platforms.add(insertAt, platform)
            insertIndexedPlatform(platform)
            recutSpans(platform.edge)
            updateFouling(setOf(platform.edge))
        }

        /** Removes the platform at [index] of [platforms] (`removePlatform(at:)`). */
        fun removePlatform(index: Int) {
            val platform = _platforms.removeAt(index)
            removeIndexedPlatform(platform)
            recutSpans(platform.edge)
            updateFouling(setOf(platform.edge))
        }

        /** Replaces the platform at [index] with [platform] (`replacePlatform(at:with:)`, decision 687). */
        fun replacePlatform(index: Int, platform: TrackPlatform) {
            val old = _platforms.removeAt(index)
            removeIndexedPlatform(old)
            val insertAt = _platforms.indexOfFirst { platform < it }.let { if (it >= 0) it else _platforms.size }
            _platforms.add(insertAt, platform)
            insertIndexedPlatform(platform)
            recutSpans(platform.edge)
            if (old.edge != platform.edge) recutSpans(old.edge)
            updateFouling(setOf(old.edge, platform.edge))
        }

        private fun insertIndexedPlatform(platform: TrackPlatform) {
            val onEdge = platformsByEdge.getOrPut(platform.edge) { mutableListOf() }
            val edgePos = onEdge.indexOfFirst { platform < it }.let { if (it >= 0) it else onEdge.size }
            onEdge.add(edgePos, platform)
            val stationId = StationID(platform.station)
            val ofStation = platformsByStation.getOrPut(stationId) { mutableListOf() }
            val stationPos = ofStation.indexOfFirst { platform < it }.let { if (it >= 0) it else ofStation.size }
            ofStation.add(stationPos, platform)
        }

        private fun removeIndexedPlatform(platform: TrackPlatform) {
            platformsByEdge[platform.edge]?.let { onEdge ->
                val idx = onEdge.indexOf(platform)
                if (idx >= 0) onEdge.removeAt(idx)
                if (onEdge.isEmpty()) platformsByEdge.remove(platform.edge)
            }
            val stationId = StationID(platform.station)
            platformsByStation[stationId]?.let { ofStation ->
                val idx = ofStation.indexOf(platform)
                if (idx >= 0) ofStation.removeAt(idx)
                if (ofStation.isEmpty()) platformsByStation.remove(stationId)
            }
        }

        private fun rebuildPlatformIndexes() {
            platformsByEdge.clear()
            platformsByStation.clear()
            for (platform in _platforms) {
                platformsByEdge.getOrPut(platform.edge) { mutableListOf() }.add(platform)
                platformsByStation.getOrPut(StationID(platform.station)) { mutableListOf() }.add(platform)
            }
        }

        private fun recutSpans(id: TrackEdgeID) {
            val e = edge(id)
            if (e == null) {
                edgeSpans.remove(id)
            } else {
                edgeSpans[id] = cutSpans(id, e.length)
            }
        }

        // endregion

        // region Queries

        /** The node with [id], or `null` (`node(_:)`). */
        fun node(id: TrackNodeID): TrackNode? = nodeIndex(id)?.let { _nodes[it] }

        /** The edge with [id], or `null` (`edge(_:)`). */
        fun edge(id: TrackEdgeID): TrackEdge? = edgeIndex(id)?.let { _edges[it] }

        /** Edge [id]'s length, or `null` (`length(ofEdge:)`). */
        fun lengthOfEdge(id: TrackEdgeID): Long? = edgeIndex(id)?.let { _edges[it].length }

        /** Edge [id]'s end nodes and length, or `null` (`ends(ofEdge:)`). */
        fun endsOfEdge(id: TrackEdgeID): EdgeEnds? = edgeIndex(id)?.let { idx ->
            val e = _edges[idx]
            EdgeEnds(e.from, e.to, e.length)
        }

        /** The node [traversal] ends at, or `null` (`endNode(of:)`). */
        fun endNode(traversal: TrackTraversal): TrackNodeID? =
            edgeIndex(traversal.edge)?.let { _edges[it].end(traversal.direction) }

        /** Traversal of edge [id] leaving [node], or `null` (`traversal(ofEdge:leaving:)`). */
        fun traversalLeaving(edge: TrackEdgeID, node: TrackNodeID): TrackTraversal? =
            edgeIndex(edge)?.let { _edges[it].traversalLeaving(node) }

        /** Edges a train arriving at [node] along [edge] may leave by, or `null` (`exits(at:arrivingBy:)`). */
        fun exits(at: TrackNodeID, arrivingBy: TrackEdgeID): List<TrackEdgeID>? =
            nodeIndex(at)?.let { _nodes[it].endOf(arrivingBy)?.exits }

        /** Index of node [id], or `null` (`nodeIndex(_:)`). */
        fun nodeIndex(id: TrackNodeID): Int? {
            val number = id.networkNumber ?: return null
            return index(number, _nodes.size) { _nodes[it].id.networkNumber ?: 0L }
        }

        /** Index of edge [id], or `null` (`edgeIndex(_:)`). */
        fun edgeIndex(id: TrackEdgeID): Int? {
            val number = id.networkNumber ?: return null
            return index(number, _edges.size) { _edges[it].id.networkNumber ?: 0L }
        }

        /** Whether a node stands at exactly [position] (`hasNode(at:)`). */
        fun hasNode(at: WorldCoordinate): Boolean = _nodes.any { it.position == at }

        /** Whether node [id] is a tunnel portal (`isTunnelPortal(_:)`). */
        fun isTunnelPortal(id: TrackNodeID): Boolean {
            val n = node(id) ?: return false
            val kinds = n.ends.mapNotNull { edge(it.edge)?.kind(at = id) }
            return kinds.any { it == TrackSectionKind.TUNNEL } && kinds.any { it != TrackSectionKind.TUNNEL }
        }

        /** The centre line of edge [id], or `null` (`geometry(of:)`). */
        fun geometry(of: TrackEdgeID): TrackGeometry? {
            val e = edge(of) ?: return null
            val from = node(e.from) ?: return null
            val to = node(e.to) ?: return null
            return TrackGeometry.of(from.position, to.position, e.curve, e.profile)
        }

        /** Edges ending at any of [targetNodes] (`edges(endingAt:)`). */
        fun edgesEndingAt(targetNodes: Iterable<TrackNodeID>): Set<TrackEdgeID> {
            val found = LinkedHashSet<TrackEdgeID>()
            for (n in targetNodes) {
                val trackNode = node(n) ?: continue
                for (end in trackNode.ends) found.add(end.edge)
            }
            return found
        }

        /** Whether edge [id] is closed to trains (`isClosed(_:)`, decision 716). */
        fun isClosed(id: TrackEdgeID): Boolean = _closedEdges.isNotEmpty() && id in _closedEdges

        /** Whether edge [id] is being closed (`isClosing(_:)`, decision 716). */
        fun isClosing(id: TrackEdgeID): Boolean = _closingEdges.isNotEmpty() && id in _closingEdges

        /** Closure status of edge [id] (`closure(of:)`, decision 716). */
        fun closure(of: TrackEdgeID): Closure = when {
            isClosed(of) -> Closure.CLOSED
            isClosing(of) -> Closure.CLOSING
            else -> Closure.OPEN
        }

        /** Track system and lowest edge ending at node [id], or `null` (`system(at:)`, decision 951). */
        fun system(at: TrackNodeID): NodeSystem? {
            val end = node(at)?.ends?.minOfOrNull { it.edge } ?: return null
            val e = edge(end) ?: return null
            return NodeSystem(e.system, end)
        }

        /** Gauge of ordinary track ending at node [id], lowest numbered edge's (`gauge(at:)`, decision 970). */
        fun gauge(at: TrackNodeID): TrackGauge? {
            val n = node(at) ?: return null
            return n.ends.map { it.edge }.sorted().mapNotNull { edge(it) }.firstOrNull { !it.system.isGuideway }?.gauge
        }

        /** Transitions a train arriving by [traversal] may enter (`transitions(after:)`). */
        fun transitions(after: TrackTraversal): List<TrackTraversal> {
            val n = endNode(after) ?: return emptyList()
            val exits = exits(at = n, arrivingBy = after.edge) ?: return emptyList()
            return exits.mapNotNull { traversalLeaving(edge = it, node = n) }
        }

        /** Plan bounding box of [edge] (`planBox(of:)`). */
        fun planBox(edge: TrackEdge): TrackClearanceBox? {
            val from = node(edge.from) ?: return null
            val to = node(edge.to) ?: return null
            var minX = minOf(from.position.x, to.position.x)
            var maxX = maxOf(from.position.x, to.position.x)
            var minY = minOf(from.position.y, to.position.y)
            var maxY = maxOf(from.position.y, to.position.y)
            if (edge.curve is TrackClearanceCurve.Cubic) {
                val c1 = edge.curve.control1
                val c2 = edge.curve.control2
                minX = minOf(minX, minOf(c1.x, c2.x))
                maxX = maxOf(maxX, maxOf(c1.x, c2.x))
                minY = minOf(minY, minOf(c1.y, c2.y))
                maxY = maxOf(maxY, maxOf(c1.y, c2.y))
            }
            return TrackClearanceBox(
                minimum = CatalogPlanPoint(minX, minY),
                maximum = CatalogPlanPoint(maxX, maxY),
                lowest = minOf(from.position.z, to.position.z),
                highest = maxOf(from.position.z, to.position.z),
            )
        }

        // endregion

        // region Mutations

        /** Adds a node at [position] with [nextNodeNumber] and advances to [next] (`addNode(at:next:)`). */
        fun addNode(at: WorldCoordinate, next: Long): TrackNodeID {
            val id = TrackNodeID.node(nextNodeNumber)
            _nodes.add(TrackNode(id = id, position = at))
            nextNodeNumber = next
            return id
        }

        /** Adds an edge with [nextEdgeNumber] between [from] and [to] (`addEdge(...)`). */
        fun addEdge(
            from: TrackNodeID,
            to: TrackNodeID,
            curve: TrackClearanceCurve,
            profile: TrackProfile,
            structure: TrackProfileStructure,
            sections: List<TrackEdgeSection> = emptyList(),
            mountain: Boolean = false,
            system: TrackSystem = TrackSystem.CONVENTIONAL,
            gauge: TrackGauge = TrackGauge.DEFAULT,
            geometry: TrackGeometry,
            next: Long,
        ): TrackEdgeID {
            val id = TrackEdgeID.edge(nextEdgeNumber)
            val limits = computeSpeedLimits(from, to, curve, profile, mountain, system)
            _edges.add(
                TrackEdge(
                    id = id,
                    from = from,
                    to = to,
                    curve = curve,
                    length = geometry.length,
                    profile = profile,
                    structure = structure,
                    sections = sections,
                    speedLimits = limits,
                    mountain = mountain,
                    system = system,
                    gauge = gauge,
                ),
            )
            nextEdgeNumber = next
            attach(id, direction = geometry.startDirection, at = from)
            attach(id, direction = geometry.endDirection, at = to)
            noteInGrid(id)
            recutSpans(id)
            if (deferredFouling.isNotEmpty()) {
                deferredFouling[0].nodes.add(from)
                deferredFouling[0].nodes.add(to)
                deferredFouling[0].edges.add(id)
            } else {
                _foulingSpans = foulingAfterChange(edgesNear(from, to) + id)
            }
            return id
        }

        /** Removes edge [id], its ends at its nodes, and its spacing exemptions (`removeEdge(_:updatingFouling:)`). */
        fun removeEdge(id: TrackEdgeID, updatingFouling: Boolean = true) {
            val idx = edgeIndex(id)
            require(idx != null) { "removeEdge(_:) needs an edge of the network" }
            val changed = if (updatingFouling) edgesNear(_edges[idx].from, _edges[idx].to) else emptySet()
            planBox(_edges[idx])?.let { _edgeGrid.remove(id.number, TrackEdgeGridBox(it.minimum, it.maximum)) }
            val removed = _edges.removeAt(idx)
            recutSpans(id)
            _spacingExemptions.removeAll { id.number in it }
            _closedEdges.removeAll { it == id }
            _closingEdges.removeAll { it == id }
            for (nodeId in listOf(removed.from, removed.to)) {
                val nIdx = nodeIndex(nodeId) ?: continue
                val remaining = _nodes[nIdx].ends.filter { it.edge != id }
                _nodes[nIdx] = _nodes[nIdx].copy(ends = joinEnds(remaining))
            }
            if (updatingFouling) {
                updateFouling(changed)
            }
        }

        /** Sets closure status of existing edge [id] (`setClosure(_:_:)`, decision 716). */
        fun setClosure(id: TrackEdgeID, closure: Closure) {
            require(edge(id) != null) { "setClosure(_:_:) needs an edge of the network" }
            _closedEdges.removeAll { it == id }
            _closingEdges.removeAll { it == id }
            when (closure) {
                Closure.OPEN -> Unit
                Closure.CLOSING -> {
                    val pos = _closingEdges.indexOfFirst { it > id }.let { if (it >= 0) it else _closingEdges.size }
                    _closingEdges.add(pos, id)
                }

                Closure.CLOSED -> {
                    val pos = _closedEdges.indexOfFirst { it > id }.let { if (it >= 0) it else _closedEdges.size }
                    _closedEdges.add(pos, id)
                }
            }
        }

        /** Moves a node with no edges to [position] (`moveNode(_:to:)`, decision 691). */
        fun moveNode(id: TrackNodeID, to: WorldCoordinate) {
            val idx = nodeIndex(id)
            require(idx != null && _nodes[idx].ends.isEmpty()) { "moveNode(_:to:) needs a node with no edges" }
            _nodes[idx] = TrackNode(id = id, position = to)
        }

        /** Restores a previously removed edge under its own ID (`restoreEdge(_:curve:sections:geometry:)`, decision 691). */
        fun restoreEdge(
            edge: TrackEdge,
            curve: TrackClearanceCurve,
            sections: List<TrackEdgeSection>,
            geometry: TrackGeometry,
        ) {
            require(this.edge(edge.id) == null) { "restoreEdge(_:curve:sections:geometry:) needs an edge taken out" }
            val limits = computeSpeedLimits(edge.from, edge.to, curve, edge.profile, edge.mountain, edge.system)
            val restored = TrackEdge(
                id = edge.id,
                from = edge.from,
                to = edge.to,
                curve = curve,
                length = geometry.length,
                profile = edge.profile,
                structure = edge.structure,
                sections = sections,
                speedLimits = limits,
                mountain = edge.mountain,
                system = edge.system,
                gauge = edge.gauge,
            )
            val pos = _edges.indexOfFirst { it.id > edge.id }.let { if (it >= 0) it else _edges.size }
            _edges.add(pos, restored)
            attach(edge.id, direction = geometry.startDirection, at = edge.from)
            attach(edge.id, direction = geometry.endDirection, at = edge.to)
            noteInGrid(edge.id)
            recutSpans(edge.id)
        }

        /** Updates systems and recomputes speed limits (`setSystems(_:)`, decision 951). */
        fun setSystems(systems: Map<TrackEdgeID, TrackSystem>) {
            if (systems.isEmpty()) return
            for (i in _edges.indices) {
                val e = _edges[i]
                val system = systems[e.id] ?: continue
                if (system == e.system) continue
                if (geometry(e.id) == null) continue
                val limits = computeSpeedLimits(e.from, e.to, e.curve, e.profile, e.mountain, system)
                _edges[i] = TrackEdge(
                    id = e.id,
                    from = e.from,
                    to = e.to,
                    curve = e.curve,
                    length = e.length,
                    profile = e.profile,
                    structure = e.structure,
                    sections = e.sections,
                    speedLimits = limits,
                    mountain = e.mountain,
                    system = system,
                    gauge = e.gauge,
                )
            }
        }

        /** Updates gauges of ordinary edges (`setGauges(_:)`, decision 970). */
        fun setGauges(gauges: Map<TrackEdgeID, TrackGauge>) {
            if (gauges.isEmpty()) return
            for (i in _edges.indices) {
                val e = _edges[i]
                val gauge = gauges[e.id] ?: continue
                if (gauge == e.gauge || e.system.isGuideway) continue
                _edges[i] = TrackEdge(
                    id = e.id,
                    from = e.from,
                    to = e.to,
                    curve = e.curve,
                    length = e.length,
                    profile = e.profile,
                    structure = e.structure,
                    sections = e.sections,
                    speedLimits = e.speedLimits,
                    mountain = e.mountain,
                    system = e.system,
                    gauge = gauge,
                )
            }
        }

        /** Refreshes fouling for [changed] (`refreshFouling(of:)`, decision 691). */
        fun refreshFouling(changed: Set<TrackEdgeID>) {
            updateFouling(changed)
        }

        /** Defers fouling updates until matching [endDeferringFouling] (`beginDeferringFouling()`). */
        fun beginDeferringFouling() {
            if (deferredFouling.isEmpty()) {
                deferredFouling.add(DeferredFouling())
            } else {
                deferredFouling[0].depth += 1
            }
        }

        /** Ends a [beginDeferringFouling] scope (`endDeferringFouling(flushing:)`). */
        fun endDeferringFouling(flushing: Boolean = true) {
            require(deferredFouling.isNotEmpty()) { "endDeferringFouling() without beginDeferringFouling()" }
            deferredFouling[0].depth -= 1
            if (deferredFouling[0].depth != 0) return
            val deferred = deferredFouling.removeAt(deferredFouling.size - 1)
            if (!flushing) return
            val changed = LinkedHashSet(deferred.edges)
            if (deferred.nodes.isNotEmpty()) {
                changed.addAll(edgesNear(deferred.nodes))
            }
            if (changed.isNotEmpty()) {
                _foulingSpans = foulingAfterChange(changed)
            }
        }

        /** Sets spacing exemptions (`exemptFromSpacing(_:)`). */
        fun exemptFromSpacing(pairs: List<TrackEdgePair>) {
            _spacingExemptions.clear()
            _spacingExemptions.addAll(pairs)
        }

        /** Removes node [id] (`removeNode(_:)`). */
        fun removeNode(id: TrackNodeID) {
            val idx = nodeIndex(id)
            require(idx != null) { "removeNode(_:) needs a node of the network" }
            _nodes.removeAt(idx)
        }

        private fun noteInGrid(id: TrackEdgeID) {
            val e = edge(id) ?: return
            val box = planBox(e) ?: return
            _edgeGrid.insert(id.number, TrackEdgeGridBox(box.minimum, box.maximum))
        }

        private fun attach(edgeId: TrackEdgeID, direction: WorldCoordPlanVector, at: TrackNodeID) {
            val idx = nodeIndex(at)
            require(idx != null) { "an edge ends at nodes of the network" }
            val current = _nodes[idx].ends.toMutableList()
            val end = TrackNodeEnd(edge = edgeId, direction = direction, exits = emptyList())
            val pos = current.indexOfFirst { it.edge > edgeId }.let { if (it >= 0) it else current.size }
            current.add(pos, end)
            _nodes[idx] = _nodes[idx].copy(ends = joinEnds(current))
        }

        private fun updateFouling(changed: Set<TrackEdgeID>) {
            if (deferredFouling.isNotEmpty()) {
                deferredFouling[0].edges.addAll(changed)
            } else {
                _foulingSpans = foulingAfterChange(changed)
            }
        }

        // endregion

        // region Fouling calculation (delegates geometry to TrackFoulingEngine)

        private fun clearanceShape(id: TrackEdgeID): TrackClearanceShape? {
            val e = edge(id) ?: return null
            val from = node(e.from) ?: return null
            val to = node(e.to) ?: return null
            val geom = TrackClearanceGeometry.of(
                TrackClearancePoint(from.position.x, from.position.y, from.position.z),
                TrackClearancePoint(to.position.x, to.position.y, to.position.z),
                e.curve,
                TrackClearanceProfile(e.profile.startTransition, e.profile.endTransition),
            ) ?: return null
            val underground = TrackClearanceShape.underground(
                structure = toClearanceStructure(e.structure),
                sections = e.sections.map { TrackClearanceSection(it.kind.toClearanceSectionKind(), it.lengths.toLong()) },
                length = geom.length,
            )
            return TrackClearanceShape(e.from.number, e.to.number, e.curve, geom, underground)
        }

        private fun trackDistances(starts: Set<TrackNodeID>, reach: Long): Map<TrackNodeID, Long> {
            if (starts.isEmpty()) return emptyMap()
            val settled = HashMap<TrackNodeID, Long>()
            val frontier = HashMap<TrackNodeID, Long>()
            for (s in starts) settled[s] = 0L
            for (s in starts) {
                for (end in node(s)?.ends ?: emptyList()) {
                    val e = edge(end.edge) ?: continue
                    val other = if (e.from == s) e.to else e.from
                    val next = e.length
                    if (other in settled || next > reach || next >= (frontier[other] ?: Long.MAX_VALUE)) continue
                    frontier[other] = next
                }
            }
            while (true) {
                val best = frontier.entries.minWithOrNull(compareBy({ it.value }, { it.key })) ?: break
                val (current, dist) = best
                frontier.remove(current)
                settled[current] = dist
                for (end in node(current)?.ends ?: emptyList()) {
                    val e = edge(end.edge) ?: continue
                    val other = if (e.from == current) e.to else e.from
                    val next = Math.addExact(dist, e.length)
                    if (other in settled || next > reach || next >= (frontier[other] ?: Long.MAX_VALUE)) continue
                    frontier[other] = next
                }
            }
            return settled
        }

        fun edgesNear(a: TrackNodeID, b: TrackNodeID): Set<TrackEdgeID> {
            val near = trackDistances(setOf(a), FOULING_LENGTH).keys + trackDistances(setOf(b), FOULING_LENGTH).keys
            return edgesEndingAt(near)
        }

        fun edgesNear(starts: Set<TrackNodeID>): Set<TrackEdgeID> =
            if (starts.isEmpty()) emptySet() else edgesEndingAt(trackDistances(starts, FOULING_LENGTH).keys)

        fun workOutFouling(): Map<TrackSpan, Set<TrackSpan>> {
            val fouling = HashMap<TrackSpan, MutableSet<TrackSpan>>()
            data class Measured(val edge: TrackEdge, val box: TrackClearanceBox, val shape: TrackClearanceShape)
            val measured = _edges.mapNotNull { e ->
                val box = planBox(e) ?: return@mapNotNull null
                val shape = clearanceShape(e.id) ?: return@mapNotNull null
                Measured(e, box, shape)
            }
            val boxes = measured.map { it.box }
            val prepared = arrayOfNulls<TrackFoulingPrepared>(measured.size)
            fun prep(i: Int): TrackFoulingPrepared = prepared[i] ?: TrackFoulingPrepared(measured[i].shape).also { prepared[i] = it }
            val reach = HashMap<TrackNodeID, Map<TrackNodeID, Long>>()
            fun distance(a: Long, b: Long): Long? {
                val na = TrackNodeID.node(a)
                val nb = TrackNodeID.node(b)
                return reach.getOrPut(na) { trackDistances(setOf(na), FOULING_LENGTH) }[nb]
            }
            for ((i, j) in TrackClearanceBox.pairsInReach(boxes, margin = TRACK_SPACING)) {
                if (!boxes[i].mayComeClose(boxes[j])) continue
                val pairs = TrackFoulingEngine.besidePoints(prep(i), prep(j), FOULING_LENGTH, ::distance)
                addFoulingPairs(measured[i].edge, measured[j].edge, pairs, fouling)
            }
            return fouling
        }

        fun foulingAfterChange(changed: Set<TrackEdgeID>): Map<TrackSpan, Set<TrackSpan>> {
            val fouling = _foulingSpans.mapValuesTo(HashMap()) { it.value.toMutableSet() }
            for ((span, partners) in _foulingSpans) {
                if (span.edge !in changed) continue
                fouling.remove(span)
                for (partner in partners) {
                    if (partner.edge in changed) continue
                    val kept = fouling[partner] ?: continue
                    kept.remove(span)
                    if (kept.isEmpty()) fouling.remove(partner)
                }
            }
            addFouling(changed, fouling)
            return fouling
        }

        private fun addFouling(changed: Set<TrackEdgeID>, fouling: MutableMap<TrackSpan, MutableSet<TrackSpan>>) {
            val shapes = HashMap<TrackEdgeID, TrackClearanceShape>()
            val prepared = HashMap<TrackEdgeID, TrackFoulingPrepared>()
            val reach = HashMap<TrackNodeID, Map<TrackNodeID, Long>>()
            fun shapeOf(id: TrackEdgeID): TrackClearanceShape? = shapes[id] ?: clearanceShape(id)?.also { shapes[id] = it }
            fun prepOf(id: TrackEdgeID): TrackFoulingPrepared? = prepared[id] ?: shapeOf(id)?.let { TrackFoulingPrepared(it).also { p -> prepared[id] = p } }
            fun distance(a: Long, b: Long): Long? {
                val na = TrackNodeID.node(a)
                val nb = TrackNodeID.node(b)
                return reach.getOrPut(na) { trackDistances(setOf(na), FOULING_LENGTH) }[nb]
            }
            for (id in changed) {
                val e = edge(id) ?: continue
                val box = planBox(e) ?: continue
                val nearIds = _edgeGrid.edgesNear(TrackEdgeGridBox(box.minimum, box.maximum), TRACK_SPACING)
                for (nearNum in nearIds) {
                    val near = TrackEdgeID.edge(nearNum)
                    if (near == id || (near < id && near in changed)) continue
                    val other = edge(near) ?: continue
                    val otherBox = planBox(other) ?: continue
                    if (!box.mayComeClose(otherBox)) continue
                    val (first, second) = if (id < near) e to other else other to e
                    val shapeA = shapeOf(first.id) ?: continue
                    val shapeB = shapeOf(second.id) ?: continue
                    if (!mayTouch(shapeA, shapeB)) continue
                    val prepA = prepOf(first.id) ?: continue
                    val prepB = prepOf(second.id) ?: continue
                    val pairs = TrackFoulingEngine.besidePoints(prepA, prepB, FOULING_LENGTH, ::distance)
                    addFoulingPairs(first, second, pairs, fouling)
                }
            }
        }

        private fun mayTouch(a: TrackClearanceShape, b: TrackClearanceShape): Boolean {
            fun isPieceNear(i: Int, shape: TrackClearanceShape, box: TrackClearanceBox): Boolean {
                val p = shape.geometry.points[i]
                val q = shape.geometry.points[i + 1]
                return minOf(p.x, q.x) - TRACK_SPACING < box.maximum.x &&
                    box.minimum.x - TRACK_SPACING < maxOf(p.x, q.x) &&
                    minOf(p.y, q.y) - TRACK_SPACING < box.maximum.y &&
                    box.minimum.y - TRACK_SPACING < maxOf(p.y, q.y)
            }
            return (0 until a.geometry.points.lastIndex).any { isPieceNear(it, a, b.box) } ||
                (0 until b.geometry.points.lastIndex).any { isPieceNear(it, b, a.box) }
        }

        private fun addFoulingPairs(
            a: TrackEdge,
            b: TrackEdge,
            pairs: List<TrackFoulingPoints>,
            fouling: MutableMap<TrackSpan, MutableSet<TrackSpan>>,
        ) {
            if (pairs.isEmpty()) return
            val spansA = spans(a.id, a.length)
            val spansB = spans(b.id, b.length)
            for ((s, t) in pairs) {
                for (x in spansA) {
                    if (s !in x.start..x.end) continue
                    for (y in spansB) {
                        if (t !in y.start..y.end) continue
                        fouling.getOrPut(x) { LinkedHashSet() }.add(y)
                        fouling.getOrPut(y) { LinkedHashSet() }.add(x)
                    }
                }
            }
        }

        private fun computeSpeedLimits(
            from: TrackNodeID,
            to: TrackNodeID,
            curve: TrackClearanceCurve,
            profile: TrackProfile,
            mountain: Boolean,
            system: TrackSystem,
        ): List<TrackSpeedLimit> {
            val fromPos = node(from)?.position ?: return emptyList()
            val toPos = node(to)?.position ?: return emptyList()
            val clearanceGeom = TrackClearanceGeometry.of(
                TrackClearancePoint(fromPos.x, fromPos.y, fromPos.z),
                TrackClearancePoint(toPos.x, toPos.y, toPos.z),
                curve,
                TrackClearanceProfile(profile.startTransition, profile.endTransition),
            ) ?: return emptyList()
            val speedCurve = when (curve) {
                TrackClearanceCurve.Straight -> CurveSpeedCurve.Straight
                is TrackClearanceCurve.Cubic -> CurveSpeedCurve.Cubic(
                    CurveSpeedPlanPoint(curve.control1.x, curve.control1.y),
                    CurveSpeedPlanPoint(curve.control2.x, curve.control2.y),
                )
            }
            return TrackSystemEngine.speedLimits(clearanceGeom, speedCurve, mountain, system)
        }

        // endregion

        // region Equality & JSON Codable

        override fun equals(other: Any?): Boolean {
            if (this === other) return true
            if (other !is RailwayNetwork) return false
            return _nodes == other._nodes &&
                _edges == other._edges &&
                nextNodeNumber == other.nextNodeNumber &&
                nextEdgeNumber == other.nextEdgeNumber &&
                _platforms == other._platforms &&
                _spacingExemptions == other._spacingExemptions &&
                _closedEdges == other._closedEdges &&
                _closingEdges == other._closingEdges &&
                _foulingSpans == other._foulingSpans &&
                edgeSpans == other.edgeSpans &&
                platformsByEdge == other.platformsByEdge &&
                platformsByStation == other.platformsByStation &&
                deferredFouling == other.deferredFouling
        }

        override fun hashCode(): Int {
            var result = _nodes.hashCode()
            result = 31 * result + _edges.hashCode()
            result = 31 * result + nextNodeNumber.hashCode()
            result = 31 * result + nextEdgeNumber.hashCode()
            result = 31 * result + _platforms.hashCode()
            result = 31 * result + _spacingExemptions.hashCode()
            result = 31 * result + _closedEdges.hashCode()
            result = 31 * result + _closingEdges.hashCode()
            result = 31 * result + _foulingSpans.hashCode()
            return result
        }

        /** Encodes matching `RailwayNetwork.encode(to:)` (omitting defaults and empty optional arrays). */
        override fun toJson(): JsonValue {
            val encodedNodes = JsonValue.Array(
                _nodes.map { n ->
                    MultiRegionJson.obj(
                        "id" to MultiRegionJson.number(n.id.number),
                        "x" to MultiRegionJson.number(n.position.x),
                        "y" to MultiRegionJson.number(n.position.y),
                        "z" to MultiRegionJson.number(n.position.z),
                    )
                },
            )
            val encodedEdges = JsonValue.Array(
                _edges.map { e ->
                    MultiRegionJson.obj(
                        "id" to MultiRegionJson.number(e.id.number),
                        "from" to MultiRegionJson.number(e.from.number),
                        "to" to MultiRegionJson.number(e.to.number),
                        "curve" to TrackGeometryCurves.toJson(e.curve),
                        "profile" to if (e.profile != TrackProfile.UNIFORM) e.profile.toJson() else null,
                        "structure" to if (e.structure != TrackProfileStructure.SURFACE) e.structure.toJson() else null,
                        "sections" to if (e.sections.isNotEmpty()) MultiRegionJson.array(e.sections) else null,
                        "mountain" to if (e.mountain) JsonValue.Bool(true) else null,
                        "system" to if (e.system.isGuideway) e.system.toJson() else null,
                        "gauge" to if (!e.system.isGuideway && e.gauge != TrackGauge.DEFAULT) e.gauge.toJson() else null,
                    )
                },
            )
            return MultiRegionJson.obj(
                "nodes" to encodedNodes,
                "edges" to encodedEdges,
                "nextNodeID" to MultiRegionJson.number(nextNodeNumber),
                "nextEdgeID" to MultiRegionJson.number(nextEdgeNumber),
                "platforms" to if (_platforms.isNotEmpty()) MultiRegionJson.array(_platforms) else null,
                "spacingExemptions" to if (_spacingExemptions.isNotEmpty()) {
                    JsonValue.Array(
                        _spacingExemptions.map { pair ->
                            MultiRegionJson.numbers(listOf(pair.first, pair.second))
                        },
                    )
                } else {
                    null
                },
                "closedEdges" to if (_closedEdges.isNotEmpty()) {
                    MultiRegionJson.numbers(_closedEdges.map { it.number })
                } else {
                    null
                },
                "closingEdges" to if (_closingEdges.isNotEmpty()) {
                    MultiRegionJson.numbers(_closingEdges.map { it.number })
                } else {
                    null
                },
            )
        }

        // endregion

        companion object {
            private fun joinEnds(ends: List<TrackNodeEnd>): List<TrackNodeEnd> =
                ends.indices.map { i ->
                    val exits = ArrayList<TrackEdgeID>()
                    for (other in ends.indices) {
                        if (other != i && ends[i].direction.isOpposite(ends[other].direction)) {
                            exits.add(ends[other].edge)
                        }
                    }
                    ends[i].copy(exits = exits)
                }

            private fun toClearanceStructure(structure: TrackProfileStructure): TrackClearanceStructure = when (structure) {
                TrackProfileStructure.SURFACE -> TrackClearanceStructure.SURFACE
                TrackProfileStructure.ELEVATED -> TrackClearanceStructure.ELEVATED
                TrackProfileStructure.BRIDGE -> TrackClearanceStructure.BRIDGE
                TrackProfileStructure.TUNNEL -> TrackClearanceStructure.TUNNEL
                TrackProfileStructure.AUTOMATIC -> TrackClearanceStructure.AUTOMATIC
            }

            /** Decodes matching `RailwayNetwork.init(from:)` rule for rule. */
            fun fromJson(json: JsonValue): RailwayNetwork {
                val container = MultiRegionJsonObject(json)
                fun corrupt(description: String): Nothing = throw MultiRegionDecodingException(description)
                val network = RailwayNetwork()
                network.nextNodeNumber = container.long("nextNodeID")
                network.nextEdgeNumber = container.long("nextEdgeID")
                val positions = HashSet<WorldCoordinate>()
                val rawNodes = container.list("nodes") { it }
                for (rawNode in rawNodes) {
                    val nodeObj = MultiRegionJsonObject(rawNode)
                    val number = nodeObj.long("id")
                    val position = WorldCoordinate(
                        x = nodeObj.long("x"),
                        y = nodeObj.long("y"),
                        z = nodeObj.long("z"),
                    )
                    val lastNode = network._nodes.lastOrNull()?.id?.networkNumber ?: 0L
                    if (number < 1L || number >= network.nextNodeNumber || number <= lastNode) {
                        corrupt("Track node IDs must be ascending, from 1 and below nextNodeID.")
                    }
                    if (!position.isWithinLimits) {
                        corrupt("Track node $number lies beyond ${WorldCoordinate.LIMIT}.")
                    }
                    if (!positions.add(position)) {
                        corrupt("Two track nodes stand at one point.")
                    }
                    network._nodes.add(TrackNode(id = TrackNodeID.node(number), position = position))
                }
                val rawEdges = container.list("edges") { it }
                var lastEdge = 0L
                for (rawEdge in rawEdges) {
                    val edgeObj = MultiRegionJsonObject(rawEdge)
                    val number = edgeObj.long("id")
                    val from = TrackNodeID.node(edgeObj.long("from"))
                    val to = TrackNodeID.node(edgeObj.long("to"))
                    val curve = TrackGeometryCurves.fromJson(edgeObj.value("curve"))
                    val profile = if ("profile" in edgeObj.keys) {
                        TrackProfile.fromJson(edgeObj.value("profile"))
                    } else {
                        TrackProfile.UNIFORM
                    }
                    val structure = if ("structure" in edgeObj.keys) {
                        TrackProfileStructure.fromJson(edgeObj.value("structure"))
                    } else {
                        TrackProfileStructure.SURFACE
                    }
                    val sections = if ("sections" in edgeObj.keys) {
                        edgeObj.list("sections", TrackEdgeSection::fromJson)
                    } else {
                        emptyList()
                    }
                    val mountain = if ("mountain" in edgeObj.keys) {
                        edgeObj.bool("mountain")
                    } else {
                        false
                    }
                    val hasSystem = "system" in edgeObj.keys
                    val system = if (hasSystem) {
                        edgeObj.enum<TrackSystem>("system")
                    } else {
                        TrackSystem.CONVENTIONAL
                    }
                    if (system == TrackSystem.CONVENTIONAL && hasSystem) {
                        corrupt("Track edge $number writes the system of ordinary track, which has none written.")
                    }
                    if (mountain && system.isGuideway) {
                        corrupt("Track edge $number is mountain track and a guideway.")
                    }
                    val hasGauge = "gauge" in edgeObj.keys
                    val gauge = if (hasGauge) {
                        TrackGauge.fromJson(edgeObj.value("gauge"))
                    } else {
                        TrackGauge.DEFAULT
                    }
                    if (hasGauge && (gauge == TrackGauge.DEFAULT || system.isGuideway)) {
                        corrupt("Track edge $number writes the default gauge, or a guideway's, which have none written.")
                    }
                    if (number < 1L || number >= network.nextEdgeNumber || number <= lastEdge) {
                        corrupt("Track edge IDs must be ascending, from 1 and below nextEdgeID.")
                    }
                    lastEdge = number
                    val start = network.node(from)
                    val end = network.node(to)
                    if (start == null || end == null || from == to) {
                        corrupt("Track edge $number does not join two different nodes of the network.")
                    }
                    val geometry = TrackGeometry.of(start.position, end.position, curve, profile)
                        ?: corrupt("Track edge $number's curve or profile does not make an edge between its nodes.")
                    val priced = GameEconConstructionCosts.TRACK_PRICING_LENGTH
                    val lengths = maxOf(1L, Math.addExact(geometry.length, priced - 1L) / priced)
                    val sectionsValid = ((structure == TrackProfileStructure.AUTOMATIC) == sections.isNotEmpty()) &&
                        sections.all { it.lengths > 0 && it.lengths.toLong() <= lengths } &&
                        sections.zipWithNext().all { (a, b) -> a.kind != b.kind } &&
                        (sections.isEmpty() || sections.fold(0L) { acc, s -> Math.addExact(acc, s.lengths.toLong()) } == lengths)
                    if (!sectionsValid) {
                        corrupt(
                            "Track edge $number's sections must cover an automatic edge's every length once, " +
                                "runs apart, and only an automatic edge has them.",
                        )
                    }
                    val id = TrackEdgeID.edge(number)
                    val limits = network.computeSpeedLimits(from, to, curve, profile, mountain, system)
                    network._edges.add(
                        TrackEdge(
                            id = id,
                            from = from,
                            to = to,
                            curve = curve,
                            length = geometry.length,
                            profile = profile,
                            structure = structure,
                            sections = sections,
                            speedLimits = limits,
                            mountain = mountain,
                            system = system,
                            gauge = gauge,
                        ),
                    )
                    network.attach(id, direction = geometry.startDirection, at = from)
                    network.attach(id, direction = geometry.endDirection, at = to)
                }
                for (n in network._nodes) {
                    val systems = n.ends.mapNotNull { network.edge(it.edge)?.system }.toSet()
                    if (systems.size > 1) {
                        corrupt("Track of two systems meets at node ${n.id.networkNumber ?: 0L}.")
                    }
                }
                if ("platforms" in container.keys) {
                    network._platforms.addAll(container.list("platforms", TrackPlatform::fromJson))
                }
                if (!network._platforms.zipWithNext().all { (a, b) -> a < b && !a.overlaps(b) }) {
                    corrupt("Platforms must be in order along the track and must not overlap.")
                }
                if (!network._platforms.all { network.edge(it.edge) != null }) {
                    corrupt("A platform lies on an edge that does not exist.")
                }
                network.rebuildPlatformIndexes()
                for (e in network._edges) {
                    network.noteInGrid(e.id)
                    network.recutSpans(e.id)
                }
                if ("spacingExemptions" in container.keys) {
                    val exempted = container.list("spacingExemptions") { MultiRegionJson.list(it, MultiRegionJson::asLong) }
                    for (pair in exempted) {
                        if (pair.size != 2 || pair[0] >= pair[1] ||
                            network.edge(TrackEdgeID.edge(pair[0])) == null ||
                            network.edge(TrackEdgeID.edge(pair[1])) == null
                        ) {
                            corrupt("A spacing exemption must be two edges of the network, the lower numbered first.")
                        }
                        val nextPair = TrackEdgePair.of(pair[0], pair[1])
                        val prev = network._spacingExemptions.lastOrNull()
                        if (prev != null && !(prev < nextPair)) {
                            corrupt("Spacing exemptions must be in order, each once.")
                        }
                        network._spacingExemptions.add(nextPair)
                    }
                }
                if ("closedEdges" in container.keys) {
                    for (num in container.longs("closedEdges")) {
                        val id = TrackEdgeID.edge(num)
                        val prev = network._closedEdges.lastOrNull()
                        if (network.edge(id) == null || (prev != null && !(prev < id))) {
                            corrupt("Closed edges must be edges of the network, in order, each once.")
                        }
                        network._closedEdges.add(id)
                    }
                }
                if ("closingEdges" in container.keys) {
                    for (num in container.longs("closingEdges")) {
                        val id = TrackEdgeID.edge(num)
                        val prev = network._closingEdges.lastOrNull()
                        if (network.edge(id) == null || (prev != null && !(prev < id)) || id in network._closedEdges) {
                            corrupt("Edges being closed must be edges of the network that are not closed, in order, each once.")
                        }
                        network._closingEdges.add(id)
                    }
                }
                network._foulingSpans = network.workOutFouling()
                return network
            }

            fun fromJson(text: String): RailwayNetwork = fromJson(MultiRegionJson.parse(text))
        }
    }

    // endregion
}
