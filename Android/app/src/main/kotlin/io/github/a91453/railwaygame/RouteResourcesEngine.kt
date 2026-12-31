package io.github.a91453.railwaygame

/*
 * Decision 2193 (Android 1:1 port of Phase 4.6 Stage T, ARCHITECTURE decisions
 * 32, 910, 1199 and 1896): track stretches, covers, junction-zone fouling
 * queries, sorted-edge tables and stretch-to-resource rules of
 * `Sources/GameCore/Railway/RouteResources.swift`, rule for rule.
 *
 * All new types are nested inside [RouteResourcesEngine] to guarantee zero
 * top-level symbol collisions with existing engines (`RouteReservationEngine`,
 * `TrackResourcesEngine`) or parallel branches.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

internal object RouteResourcesEngine {
    // region Value types

    /**
     * A stretch of one edge that a train covers along [traversal], from [from]
     * to [to], measured in the traversal's direction (`TrackStretch`).
     */
    data class TrackStretch(
        val traversal: TrackTraversal,
        val from: Long,
        val to: Long,
    ) {
        /** Interop conversion to decision 2180's [io.github.a91453.railwaygame.TrackStretch]. */
        fun toReservationStretch(): io.github.a91453.railwaygame.TrackStretch =
            io.github.a91453.railwaygame.TrackStretch(traversal = traversal.toInterlocking(), from = from, to = to)

        companion object {
            fun fromReservationStretch(stretch: io.github.a91453.railwaygame.TrackStretch): TrackStretch =
                TrackStretch(
                    traversal = TrackTraversal.fromInterlocking(stretch.traversal),
                    from = stretch.from,
                    to = stretch.to,
                )
        }
    }

    /** End nodes, length, and spans of an edge (`GameWorld.stretchFacts(of:)`). */
    data class StretchFacts(
        val from: TrackNodeID,
        val to: TrackNodeID,
        val length: Long,
        val spans: List<TrackSpan>,
    )

    /** Chainage window `[low, high]` along an edge from its `from` node. */
    data class ChainageWindow(val low: Long, val high: Long)

    /** One edge's contribution inside a [TrackCover]. */
    data class CoverPart(
        val length: Long,
        val spans: List<TrackSpan>,
        val windows: List<ChainageWindow>,
    )

    /**
     * A few values keyed by [TrackEdgeID] in strictly ascending edge order,
     * queried by binary search (`EdgeTable`).
     */
    class EdgeTable<Value> {
        private val _edges: MutableList<TrackEdgeID>
        private val _values: MutableList<Value>

        constructor() {
            _edges = mutableListOf()
            _values = mutableListOf()
        }

        constructor(dictionary: Map<TrackEdgeID, Value>) {
            val sorted = dictionary.keys.sorted()
            _edges = ArrayList(sorted)
            _values = sorted.mapTo(ArrayList(sorted.size)) { dictionary.getValue(it) }
        }

        val edges: List<TrackEdgeID> get() = _edges
        val allValues: List<Value> get() = _values

        /** Appends [value] for [edge], which must be strictly greater than all existing edges. */
        fun append(edge: TrackEdgeID, value: Value) {
            val last = _edges.lastOrNull()
            require(last == null || last < edge) { "edges are added in order" }
            _edges.add(edge)
            _values.add(value)
        }

        operator fun get(edge: TrackEdgeID): Value? {
            var low = 0
            var high = _edges.size
            while (low < high) {
                val middle = (low + high) ushr 1
                if (_edges[middle] < edge) {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return if (low < _edges.size && _edges[low] == edge) _values[low] else null
        }
    }

    /**
     * The track stretches cover, stored compactly as node set plus per-edge
     * chainage windows (`GameWorld.TrackCover`).
     */
    class TrackCover(
        val nodes: Set<TrackResource>,
        val parts: EdgeTable<CoverPart>,
    ) {
        /** The edges it lies on, in ascending order (`TrackCover.edges`). */
        val edges: List<TrackEdgeID> get() = parts.edges

        /** Whether this cover holds the same nodes, edges, lengths, spans, and windows (`matches(_:)`). */
        fun matches(other: TrackCover): Boolean {
            if (nodes != other.nodes || edges != other.edges) return false
            for (edge in edges) {
                val a = parts[edge] ?: return false
                val b = other.parts[edge] ?: return false
                if (a.length != b.length || a.spans != b.spans || a.windows != b.windows) return false
            }
            return true
        }

        /** Whether this cover covers [resource] (`TrackCover.contains(_:)`). */
        operator fun contains(resource: TrackResource): Boolean = when (resource) {
            is TrackResource.Node -> resource in nodes
            is TrackResource.Span -> {
                val span = resource.span
                val part = parts[span.edge]
                if (part == null || part.windows.none { covers(it.low, it.high, span, part.length) }) {
                    false
                } else {
                    var low = 0
                    var high = part.spans.size
                    while (low < high) {
                        val middle = (low + high) ushr 1
                        if (part.spans[middle] < span) {
                            low = middle + 1
                        } else {
                            high = middle
                        }
                    }
                    low < part.spans.size && part.spans[low] == span
                }
            }
        }

        /** The least and most chainage of [edge] covered, or `null` (`TrackCover.bounds(on:)`). */
        fun bounds(on: TrackEdgeID): ChainageWindow? {
            val part = parts[on] ?: return null
            var low = Long.MAX_VALUE
            var high = Long.MIN_VALUE
            for (window in part.windows) {
                if (window.low < low) low = window.low
                if (window.high > high) high = window.high
            }
            return ChainageWindow(low = low, high = high)
        }

        /**
         * Calls [predicate] with every span of [edge] covered, in order, that
         * starts at or before [high] and ends at or after [low], returning
         * whether any returned `true` (`TrackCover.anySpan(of:from:to:where:)`).
         */
        fun anySpan(edge: TrackEdgeID, from: Long, to: Long, predicate: (TrackSpan) -> Boolean): Boolean {
            val part = parts[edge] ?: return false
            var lower = 0
            var upper = part.spans.size
            while (lower < upper) {
                val middle = (lower + upper) ushr 1
                if (part.spans[middle].end < from) {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            for (i in lower until part.spans.size) {
                val span = part.spans[i]
                if (span.start > to) break
                if (part.windows.any { covers(it.low, it.high, span, part.length) } && predicate(span)) {
                    return true
                }
            }
            return false
        }

        /**
         * The resources of [reservation] covered by this cover, in their order
         * (`TrackCover.kept(of:)`).
         */
        fun kept(of: List<TrackResource>): List<TrackResource> {
            val kept = ArrayList<TrackResource>(of.size)
            var currentEdge: TrackEdgeID? = null
            var currentPart: CoverPart? = null
            var next = 0
            for (index in of.indices) {
                val resource = of[index]
                if (index > 0 && !(of[index - 1] < resource)) {
                    return of.filter(::contains)
                }
                when (resource) {
                    is TrackResource.Node -> if (resource in nodes) kept.add(resource)
                    is TrackResource.Span -> {
                        val span = resource.span
                        if (span.edge != currentEdge) {
                            currentEdge = span.edge
                            currentPart = parts[span.edge]
                            next = 0
                        }
                        val part = currentPart ?: continue
                        if (part.windows.none { covers(it.low, it.high, span, part.length) }) continue
                        while (next < part.spans.size && part.spans[next] < span) {
                            next += 1
                        }
                        if (next < part.spans.size && part.spans[next] == span) {
                            kept.add(resource)
                        }
                    }
                }
            }
            return if (kept.size == of.size) of else kept
        }

        /** Everything this cover covers (`TrackCover.resources`). */
        val resources: List<TrackResource>
            get() {
                val list = ArrayList<TrackResource>(nodes.size)
                list.addAll(nodes)
                for (part in parts.allValues) {
                    for (span in part.spans) {
                        if (part.windows.any { covers(it.low, it.high, span, part.length) }) {
                            list.add(TrackResource.Span(span))
                        }
                    }
                }
                return list
            }

        companion object {
            /**
             * Whether [span] shares a point strictly between the edge's ends
             * with `[low, high]` (`TrackCover.covers(_:_:_:length:)`).
             */
            fun covers(low: Long, high: Long, span: TrackSpan, length: Long): Boolean {
                val a = maxOf(low, span.start)
                val b = minOf(high, span.end)
                return a < b || (a == b && a > 0L && a < length)
            }
        }
    }

    // endregion

    // region Rules

    /** End nodes, length, and spans of edge [id], or `null` (`GameWorld.stretchFacts(of:)`). */
    fun stretchFacts(network: RailwayNetworkEngine.RailwayNetwork, id: TrackEdgeID): StretchFacts? {
        val ends = network.endsOfEdge(id) ?: return null
        return StretchFacts(
            from = ends.from,
            to = ends.to,
            length = ends.length,
            spans = network.spans(of = id, length = ends.length),
        )
    }

    /** Route envelope cover from body and route stretches (`GameWorld.envelopeCover(of:)`). */
    fun envelopeCover(
        network: RailwayNetworkEngine.RailwayNetwork,
        bodyStretches: List<TrackStretch>,
        routeStretches: List<TrackStretch>,
        foulingEnds: ByteArray? = null,
    ): TrackCover = cover(network, bodyStretches + routeStretches, foulingEnds)

    /**
     * Single-pass [TrackCover] of [stretches], optionally reading precomputed
     * [foulingEnds] bitmask (`GameWorld.cover(of:foulingEnds:)`, decision 1199).
     */
    fun cover(
        network: RailwayNetworkEngine.RailwayNetwork,
        stretches: List<TrackStretch>,
        foulingEnds: ByteArray? = null,
    ): TrackCover {
        val nodes = LinkedHashSet<TrackResource>()
        val parts = HashMap<TrackEdgeID, MutableCoverPart>(stretches.size)
        val hasTable = foulingEnds != null && foulingEnds.size == network.edges.size
        for (stretch in stretches) {
            val id = stretch.traversal.edge
            val edgeIndex = network.edgeIndex(id) ?: continue
            val edge = network.edges[edgeIndex]
            val length = edge.length
            val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
            val low = if (forward) stretch.from else Math.subtractExact(length, stretch.to)
            val high = if (forward) stretch.to else Math.subtractExact(length, stretch.from)
            if (stretch.from == 0L) {
                nodes.add(TrackResource.Node(if (forward) edge.from else edge.to))
            }
            if (stretch.to == length) {
                nodes.add(TrackResource.Node(if (forward) edge.to else edge.from))
            }
            if (low < RailwayNetworkEngine.JUNCTION_ZONE) {
                val foulsFrom = if (hasTable) {
                    (foulingEnds[edgeIndex].toInt() and 1) != 0
                } else {
                    isFoulingEnd(network, id, edge.from)
                }
                if (foulsFrom) nodes.add(TrackResource.Node(edge.from))
            }
            if (Math.subtractExact(length, high) < RailwayNetworkEngine.JUNCTION_ZONE) {
                val foulsTo = if (hasTable) {
                    (foulingEnds[edgeIndex].toInt() and 2) != 0
                } else {
                    isFoulingEnd(network, id, edge.to)
                }
                if (foulsTo) nodes.add(TrackResource.Node(edge.to))
            }
            val window = ChainageWindow(low = low, high = high)
            val existing = parts[id]
            if (existing == null) {
                parts[id] = MutableCoverPart(
                    length = length,
                    spans = network.spans(of = id, length = length),
                    windows = mutableListOf(window),
                )
            } else {
                existing.windows.add(window)
            }
        }
        val frozen = HashMap<TrackEdgeID, CoverPart>(parts.size)
        for ((k, v) in parts) {
            frozen[k] = CoverPart(v.length, v.spans, v.windows)
        }
        return TrackCover(nodes = nodes, parts = EdgeTable(frozen))
    }

    private class MutableCoverPart(
        val length: Long,
        val spans: List<TrackSpan>,
        val windows: MutableList<ChainageWindow>,
    )

    /**
     * Per-edge fouling-end bitmask (bit 0 = `from` fouls, bit 1 = `to` fouls;
     * `GameWorld.foulingEndsTable(memo:)`, decision 1199).
     */
    fun foulingEndsTable(
        network: RailwayNetworkEngine.RailwayNetwork,
        cached: ByteArray? = null,
    ): ByteArray {
        val count = network.edges.size
        if (cached != null && cached.size == count) return cached
        val table = ByteArray(count)
        for (index in 0 until count) {
            val edge = network.edges[index]
            var bits = 0
            if (isFoulingEnd(network, edge.id, edge.from)) bits = bits or 1
            if (isFoulingEnd(network, edge.id, edge.to)) bits = bits or 2
            table[index] = bits.toByte()
        }
        return table
    }

    /**
     * Track resources covered by [stretches] (`GameWorld.resources(covering:)`).
     */
    fun resources(
        network: RailwayNetworkEngine.RailwayNetwork,
        stretches: List<TrackStretch>,
    ): List<TrackResource> {
        val out = ArrayList<TrackResource>()
        for (stretch in stretches) {
            val edge = stretchFacts(network, stretch.traversal.edge) ?: continue
            val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
            if (stretch.from == 0L) out.add(TrackResource.Node(if (forward) edge.from else edge.to))
            if (stretch.to == edge.length) out.add(TrackResource.Node(if (forward) edge.to else edge.from))
            val low = if (forward) stretch.from else Math.subtractExact(edge.length, stretch.to)
            val high = if (forward) stretch.to else Math.subtractExact(edge.length, stretch.from)
            for (span in edge.spans) {
                val a = maxOf(low, span.start)
                val b = minOf(high, span.end)
                if (a < b || (a == b && a > 0L && a < edge.length)) {
                    out.add(TrackResource.Span(span))
                }
            }
        }
        return out
    }

    /**
     * Junction nodes fouled by [stretches] (`GameWorld.foulingNodes(covering:)`).
     */
    fun foulingNodes(
        network: RailwayNetworkEngine.RailwayNetwork,
        stretches: List<TrackStretch>,
    ): List<TrackResource> {
        val nodes = ArrayList<TrackResource>()
        for (stretch in stretches) {
            val id = stretch.traversal.edge
            val edge = network.endsOfEdge(id) ?: continue
            val forward = stretch.traversal.direction == TrackEdgeDirection.FORWARD
            val low = if (forward) stretch.from else Math.subtractExact(edge.length, stretch.to)
            val high = if (forward) stretch.to else Math.subtractExact(edge.length, stretch.from)
            if (low < RailwayNetworkEngine.JUNCTION_ZONE && isFoulingEnd(network, id, edge.from)) {
                nodes.add(TrackResource.Node(edge.from))
            }
            if (Math.subtractExact(edge.length, high) < RailwayNetworkEngine.JUNCTION_ZONE && isFoulingEnd(network, id, edge.to)) {
                nodes.add(TrackResource.Node(edge.to))
            }
        }
        return nodes
    }

    /**
     * Whether holding [resource] holds track at or within [RailwayNetworkEngine.JUNCTION_ZONE]
     * of [node] (`GameWorld.isWithinJunctionZone(_:of:)`).
     */
    fun isWithinJunctionZone(
        network: RailwayNetworkEngine.RailwayNetwork,
        resource: TrackResource,
        node: TrackNodeID,
    ): Boolean = when (resource) {
        is TrackResource.Node -> resource.node == node
        is TrackResource.Span -> {
            val edge = network.edge(resource.span.edge)
            if (edge == null) {
                false
            } else {
                (edge.from == node && resource.span.start < RailwayNetworkEngine.JUNCTION_ZONE) ||
                    (edge.to == node && Math.subtractExact(edge.length, resource.span.end) < RailwayNetworkEngine.JUNCTION_ZONE)
            }
        }
    }

    /**
     * The first train in [trains] holding track at or within [RailwayNetworkEngine.JUNCTION_ZONE]
     * of one of [nodes] (`GameWorld.firstTrainHolding(within:)`, decision 1896).
     */
    fun firstTrainHolding(
        network: RailwayNetworkEngine.RailwayNetwork,
        trains: List<Train>,
        within: List<TrackNodeID>,
        held: (Train) -> Set<TrackResource>,
    ): TrainID? {
        val ending = network.edgesEndingAt(within)
        fun isNear(resource: TrackResource): Boolean = when (resource) {
            is TrackResource.Node -> resource.node in within
            is TrackResource.Span -> resource.span.edge in ending &&
                within.any { isWithinJunctionZone(network, resource, it) }
        }
        return trains.firstOrNull { train ->
            if (train.reservation.any(::isNear)) return@firstOrNull true
            val pos = train.position ?: return@firstOrNull false
            if (ending.isEmpty()) return@firstOrNull false
            if (pos.traversal.edge !in ending && train.trailEdges.none { it in ending }) return@firstOrNull false
            held(train).any(::isNear)
        }?.id
    }

    /**
     * Whether edge [edge]'s end at [node] is a fouling end (`GameWorld.isFoulingEnd(of:at:)`).
     */
    fun isFoulingEnd(
        network: RailwayNetworkEngine.RailwayNetwork,
        edge: TrackEdgeID,
        at: TrackNodeID,
    ): Boolean {
        val index = network.nodeIndex(at) ?: return false
        val ends = network.nodes[index].ends
        val endIdx = ends.indexOfFirst { it.edge == edge }
        if (endIdx < 0) return false
        val exits = ends[endIdx].exits
        return ends.any { it.edge != edge && it.edge !in exits }
    }

    /** Whether [resource] is a span of [edge] (`TrackResource.isSpan(of:)`). */
    fun isSpanOf(resource: TrackResource, edge: TrackEdgeID): Boolean =
        resource is TrackResource.Span && resource.span.edge == edge

    /**
     * Whether any resource in [a] satisfies [predicate] or is a span fouling a
     * span satisfying [predicate] (`RailwayNetwork.fouls(_:_:)`).
     */
    fun fouls(
        network: RailwayNetworkEngine.RailwayNetwork,
        a: Iterable<TrackResource>,
        predicate: (TrackResource) -> Boolean,
    ): Boolean {
        for (resource in a) {
            if (predicate(resource)) return true
            if (resource !is TrackResource.Span) continue
            val partners = network.foulingSpans[resource.span] ?: continue
            if (partners.any { predicate(TrackResource.Span(it)) }) return true
        }
        return false
    }

    /** Whether any resource in [a] is in [b] or fouls a span in [b] (`RailwayNetwork.fouls(_:_:)`). */
    fun fouls(
        network: RailwayNetworkEngine.RailwayNetwork,
        a: Set<TrackResource>,
        b: Set<TrackResource>,
    ): Boolean = fouls(network, a) { it in b }

    // endregion
}
