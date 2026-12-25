package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of decisions 970, 1896 and 2091): the connected
 * track-network component rules of `Sources/GameCore/Railway/TrackPieces.swift`,
 * rule for rule.
 *
 * Groups track nodes joined by edges (regardless of switch exit angles) using
 * disjoint-set union keyed by the lowest node index in `network.nodes`, then
 * answers which component an edge, station or service line belongs to and
 * which ordinary-track gauges appear in each component.
 *
 * Reuses decision 2126's [RollingStockTrackSystem] and
 * [RollingStockTrackGauge] and this decision's [TrackNodeID], [TrackEdgeID]
 * and [TrackPlatform]. Pure values, exact integers. GameCore stays the one
 * authority for a running game; nothing in the app reads this yet. Change iOS
 * first: the tests lock the Swift source.
 */

/** A node of the track network as read by [TrackPieces] (`TrackNode`). */
internal data class TrackPiecesNode(
    val id: TrackNodeID,
)

/** An edge of the track network as read by [TrackPieces] (`TrackEdge`). */
internal data class TrackPiecesEdge(
    val id: TrackEdgeID,
    val from: TrackNodeID,
    val to: TrackNodeID,
    val system: RollingStockTrackSystem = RollingStockTrackSystem.CONVENTIONAL,
    val gauge: RollingStockTrackGauge = RollingStockTrackGauge.CAPE,
)

/** Track network snapshot read by [TrackPieces] (`RailwayNetwork`). */
internal data class TrackPiecesNetwork(
    val nodes: List<TrackPiecesNode>,
    val edges: List<TrackPiecesEdge>,
    val platforms: List<TrackPlatform> = emptyList(),
) {
    private val nodeIndices: Map<TrackNodeID, Int> by lazy {
        val map = HashMap<TrackNodeID, Int>(nodes.size)
        for ((index, node) in nodes.withIndex()) {
            map.putIfAbsent(node.id, index)
        }
        map
    }

    private val edgesById: Map<TrackEdgeID, TrackPiecesEdge> by lazy {
        val map = HashMap<TrackEdgeID, TrackPiecesEdge>(edges.size)
        for (edge in edges) {
            map.putIfAbsent(edge.id, edge)
        }
        map
    }

    private val platformsByStation: Map<Long, List<TrackPlatform>> by lazy {
        platforms.sorted().groupBy { it.station }
    }

    fun nodeIndex(id: TrackNodeID): Int? = nodeIndices[id]

    fun endsOfEdge(id: TrackEdgeID): Pair<TrackNodeID, TrackNodeID>? =
        edgesById[id]?.let { it.from to it.to }

    fun platformsOf(station: Long): List<TrackPlatform> = platformsByStation[station].orEmpty()
}

/** A service line snapshot as read by [TrackPieces.pieces] (`ServiceLine`). */
internal data class TrackPiecesLine(
    val stops: List<Long>,
    val patternCalls: List<List<Int>> = emptyList(),
    val isRing: Boolean = false,
) {
    val serviceCount: Int get() = 1 + patternCalls.size

    fun callsOfService(service: Int): List<Int> =
        if (service == 0) stops.indices.toList() else patternCalls[service - 1]
}

/**
 * Connected components ("pieces") of a track network (`TrackPieces`,
 * decisions 970, 1896 and 2091).
 */
internal class TrackPieces(
    private val network: TrackPiecesNetwork,
) {
    /** By node index in [TrackPiecesNetwork.nodes], the lowest node index in its component. */
    private val piece: IntArray

    init {
        val parent = IntArray(network.nodes.size) { it }
        fun root(start: Int): Int {
            var index = start
            while (parent[index] != index) {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for (edge in network.edges) {
            val from = network.nodeIndex(edge.from) ?: continue
            val to = network.nodeIndex(edge.to) ?: continue
            val a = root(from)
            val b = root(to)
            if (a != b) {
                parent[maxOf(a, b)] = minOf(a, b)
            }
        }
        for (index in parent.indices) {
            parent[index] = root(index)
        }
        piece = parent
    }

    /** The piece edge [id] is in; `null` for an edge not in the network (`TrackPieces.piece(of:)`). */
    fun piece(of: TrackEdgeID): Int? {
        val (from, _) = network.endsOfEdge(of) ?: return null
        val fromIndex = network.nodeIndex(from) ?: return null
        return piece[fromIndex]
    }

    /** The pieces that platforms of station [stationId] lie on (`TrackPieces.pieces(of:)-(StationID)`). */
    fun pieces(ofStation: Long): Set<Int> =
        network.platformsOf(ofStation).mapNotNull { piece(of = it.edge) }.toSet()

    /**
     * The pieces a journey of [line] can be on: union over services of the
     * pieces having a platform for every call of that service
     * (`TrackPieces.pieces(of:)-(ServiceLine)`).
     */
    fun pieces(of: TrackPiecesLine): Set<Int> {
        val known = HashMap<Long, Set<Int>>()
        fun piecesAt(stop: Int): Set<Int> {
            val station = of.stops[stop]
            return known.getOrPut(station) { pieces(ofStation = station) }
        }
        val found = HashSet<Int>()
        for (service in 0 until of.serviceCount) {
            val calls = if (of.isRing) of.stops.indices.toList() else of.callsOfService(service)
            val first = calls.firstOrNull() ?: continue
            val left = HashSet(piecesAt(first))
            for (index in 1 until calls.size) {
                if (left.isEmpty()) break
                left.retainAll(piecesAt(calls[index]))
            }
            found.addAll(left)
        }
        return found
    }

    /**
     * By piece, the gauges of its ordinary-track edges (`TrackPieces.gauges()`,
     * decision 970); a piece of guideways only is absent from the map.
     */
    fun gauges(): Map<Int, Set<RollingStockTrackGauge>> {
        val result = HashMap<Int, MutableSet<RollingStockTrackGauge>>()
        for (edge in network.edges) {
            if (edge.system != RollingStockTrackSystem.CONVENTIONAL) continue
            val from = network.nodeIndex(edge.from) ?: continue
            result.getOrPut(piece[from]) { HashSet() }.add(edge.gauge)
        }
        return result
    }
}
