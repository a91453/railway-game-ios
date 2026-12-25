package io.github.a91453.railwaygame

/*
 * Decision 2159 (iOS decision 1139): why a train of a line cannot drive a leg
 * that decision 1050 (`LineDrivenParts`) found broken. A 1:1 port of
 * GameCore's `Railway/LineBlockReason.swift`.
 *
 * Pure values, whole numbers only: GameCore stays the one authority; nothing in
 * the app reads this yet. Route planning (`linePath` / `drivenParts`) is
 * supplied via [LineBlockOracle], while platform, berth, turnback and
 * `joinedTrack` topology checks run directly here. Change iOS first: the
 * tests lock the Swift source.
 */

/** A leg of a service (`LineDrivenParts.Leg`). */
internal data class LineBlockLeg(
    val from: Int,
    val to: Int,
)

/** Why no train of a line drives one of its legs (`LineBlockReason`, decision 1139). */
internal sealed interface LineBlockReason {
    /** The station has no platform on the track, so no train stops there. */
    data class NoPlatform(val station: Long) : LineBlockReason

    /** No track joins a platform of the leg's first station to one of its last, however a train went. */
    data object NotJoined : LineBlockReason

    /** Track joins them only over this edge or others closed to trains (decision 716): lowest-ID edge next to open track. */
    data class ClosedTrack(val edge: Long) : LineBlockReason

    /** Track joins them only through the sidings of this depot (decision 209). */
    data class ThroughDepot(val station: Long) : LineBlockReason

    /** The platform track the train stops on at the first station does not lead to the last; another platform does. */
    data object PlatformDoesNotLeadOn : LineBlockReason

    /** From where the train stops at the first station, it reaches the last only by turning round without traffic control. */
    data object TurnsRoundWithoutTrafficControl : LineBlockReason

    /** Track joins them, but only by reversing on the way: a junction faces the other way. */
    data object FacesTheOtherWay : LineBlockReason

    /** None of these: the leg has a way, but no run over it can be planned. */
    data object Other : LineBlockReason
}

/** A broken leg of a line and why (`LineBlock`, decision 1139). */
internal data class LineBlock(
    val leg: LineBlockLeg,
    val reason: LineBlockReason,
)

/** A station's platform along an edge (`TrackPlatform`). */
internal data class LineBlockPlatform(
    val station: Long,
    val edge: Long,
    val start: Long,
    val end: Long,
) {
    val length: Long get() = end - start
}

/** Where a train's head stands on an edge (`TrainPosition.onEdge`). */
internal data class LineBlockPosition(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** A train's physical placement on the network (`TrainPlacement`). */
internal data class LineBlockPlacement(
    val position: LineBlockPosition,
    val trailEdges: List<Long> = emptyList(),
    val length: Long = 0L,
)

/** A stopping point for a train on a platform (`GameWorld.Berth`). */
internal data class LineBlockBerth(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** Track network snapshot read by [LineBlockReasonEngine]. */
internal data class LineBlockNetwork(
    val nodes: List<InterlockingNode>,
    val edges: List<InterlockingEdge>,
    val platforms: List<LineBlockPlatform>,
    val closedEdges: Set<Long> = emptySet(),
    val closingEdges: Set<Long> = emptySet(),
    val depotStations: Set<Long> = emptySet(),
) {
    private val nodesById: Map<Long, InterlockingNode> = nodes.associateBy { it.id }
    private val edgesById: Map<Long, InterlockingEdge> = edges.associateBy { it.id }

    fun node(id: Long): InterlockingNode? = nodesById[id]

    fun edge(id: Long): InterlockingEdge? = edgesById[id]

    fun platformsOf(stationId: Long): List<LineBlockPlatform> =
        platforms.filter { it.station == stationId }

    fun isClosed(edgeId: Long): Boolean = edgeId in closedEdges

    fun isClosing(edgeId: Long): Boolean = edgeId in closingEdges

    fun isDepot(stationId: Long): Boolean = stationId in depotStations
}

/** What `LineBlockReasonEngine` reads of a service line (`ServiceLine`). */
internal data class LineBlockLine(
    val id: Long,
    val stops: List<Long>,
    val patternCount: Int = 0,
    val routesByService: Map<Int, List<EmptyRunPlatRoutePreference>> = emptyMap(),
) {
    fun service(pattern: Int?): Int? = when {
        pattern == null -> 0
        pattern in 0 until patternCount -> pattern + 1
        else -> null
    }

    fun routesOfService(service: Int): List<EmptyRunPlatRoutePreference> =
        routesByService[service].orEmpty()
}

/** What `LineBlockReasonEngine` reads of a world. */
internal data class LineBlockWorld(
    val network: LineBlockNetwork,
    val lines: List<LineBlockLine>,
    val isTrafficControlEnabled: Boolean = false,
) {
    fun line(id: Long): LineBlockLine? = lines.firstOrNull { it.id == id }
}

/** Result of `drivenParts(of:service:)` supplied to [LineBlockReasonEngine]. */
internal data class LineBlockDrivenParts(
    val broken: List<LineBlockLeg>,
    val arrivals: Map<LineBlockLeg, LineBlockPlacement> = emptyMap(),
)

/** Result of [LineBlockReasonEngine.joinedTrack]. */
internal data class LineBlockJoinedTrack(
    val reached: Set<Long>,
    val blockedBy: Set<Long>,
)

/** Result of [LineBlockReasonEngine.lineBlockedParts]. */
internal data class LineBlockPartsAndBlocks(
    val parts: LineBlockDrivenParts,
    val blocks: List<LineBlock>,
)

/** Route-planning callback supplying `drivenParts` and `linePath` existence. */
internal interface LineBlockOracle {
    fun drivenParts(world: LineBlockWorld, line: LineBlockLine, service: Int): LineBlockDrivenParts

    fun canDrive(
        world: LineBlockWorld,
        line: LineBlockLine,
        from: Int,
        to: Int,
        start: LineBlockPosition,
        length: Long,
        routes: List<EmptyRunPlatRoutePreference>,
    ): Boolean
}

/** Rules of `Railway/LineBlockReason.swift` (decision 1139). */
internal object LineBlockReasonEngine {
    /**
     * Each leg of line [lineId]'s own service, or of its pattern at index
     * [pattern], that no train can drive, in order, with why; empty when
     * drivable, `null` when the line or pattern does not exist (`GameWorld.lineBlocks(_:pattern:)`).
     */
    fun lineBlocks(
        world: LineBlockWorld,
        lineId: Long,
        pattern: Int? = null,
        oracle: LineBlockOracle,
    ): List<LineBlock>? = lineBlockedParts(world, lineId, pattern, oracle)?.blocks

    /** [drivenParts] and [lineBlocks] together (`GameWorld.lineBlockedParts(_:pattern:)`). */
    fun lineBlockedParts(
        world: LineBlockWorld,
        lineId: Long,
        pattern: Int? = null,
        oracle: LineBlockOracle,
    ): LineBlockPartsAndBlocks? {
        val line = world.line(lineId) ?: return null
        val service = line.service(pattern) ?: return null
        val parts = oracle.drivenParts(world, line, service)
        val routes = line.routesOfService(service)
        val blocks = parts.broken.map { leg ->
            LineBlock(
                leg = leg,
                reason = blockReason(
                    world = world,
                    line = line,
                    leg = leg,
                    arrival = parts.arrivals[leg],
                    routes = routes,
                    oracle = oracle,
                ),
            )
        }
        return LineBlockPartsAndBlocks(parts = parts, blocks = blocks)
    }

    /** `GameWorld.berths(of:length:)` for [stationId] and train [length]. */
    fun berths(network: LineBlockNetwork, stationId: Long, length: Long = 0L): List<LineBlockBerth> =
        network.platformsOf(stationId).flatMap { platform ->
            val edge = network.edge(platform.edge)
            if (platform.length < length || edge == null) {
                emptyList()
            } else {
                listOf(
                    LineBlockBerth(InterlockingTraversal(platform.edge, InterlockingDirection.FORWARD), platform.end),
                    LineBlockBerth(InterlockingTraversal(platform.edge, InterlockingDirection.BACKWARD), edge.length - platform.start),
                )
            }
        }

    /** `GameWorld.turnedRound(_:)` for a [LineBlockPlacement]. */
    fun turnedRound(network: LineBlockNetwork, placement: LineBlockPlacement): LineBlockPlacement {
        val traversal = placement.position.traversal
        val offset = placement.position.offset
        val edgeLength = network.edge(traversal.edge)!!.length
        val reversedTraversal = reversed(traversal)
        if (placement.length <= 0L) {
            return LineBlockPlacement(
                position = LineBlockPosition(reversedTraversal, edgeLength - offset),
                trailEdges = emptyList(),
                length = placement.length,
            )
        }
        val trailTraversals = trailTraversals(network, behind = traversal, trail = placement.trailEdges)
        val tailEdge = trailTraversals?.lastOrNull()
        if (tailEdge == null) {
            return LineBlockPlacement(
                position = LineBlockPosition(reversedTraversal, edgeLength - offset + placement.length),
                trailEdges = emptyList(),
                length = placement.length,
            )
        }
        val before = offset + placement.trailEdges.dropLast(1).sumOf { network.edge(it)!!.length }
        return LineBlockPlacement(
            position = LineBlockPosition(reversed(tailEdge), placement.length - before),
            trailEdges = placement.trailEdges.dropLast(1).reversed() + traversal.edge,
            length = placement.length,
        )
    }

    /**
     * Why [leg] of [line] cannot be driven (`GameWorld.blockReason(_:leg:arrival:routes:)`).
     */
    fun blockReason(
        world: LineBlockWorld,
        line: LineBlockLine,
        leg: LineBlockLeg,
        arrival: LineBlockPlacement?,
        routes: List<EmptyRunPlatRoutePreference>,
        oracle: LineBlockOracle,
    ): LineBlockReason {
        if (leg.from !in line.stops.indices || leg.to !in line.stops.indices) {
            return LineBlockReason.Other
        }
        val first = line.stops[leg.from]
        val last = line.stops[leg.to]
        for (station in listOf(last, first)) {
            if (world.network.platformsOf(station).isEmpty()) {
                return LineBlockReason.NoPlatform(station)
            }
        }
        fun drives(placement: LineBlockPlacement): Boolean =
            oracle.canDrive(world, line, leg.from, leg.to, placement.position, placement.length, routes)

        if (arrival != null) {
            if (drives(arrival) || (world.isTrafficControlEnabled && drives(turnedRound(world.network, arrival)))) {
                return LineBlockReason.Other
            }
            val firstBerths = berths(world.network, first, length = 0L).map { berth ->
                LineBlockPlacement(
                    position = LineBlockPosition(berth.traversal, berth.offset),
                    trailEdges = emptyList(),
                    length = 0L,
                )
            }
            if (firstBerths.any(::drives)) {
                return if (!world.isTrafficControlEnabled && drives(turnedRound(world.network, arrival))) {
                    LineBlockReason.TurnsRoundWithoutTrafficControl
                } else {
                    LineBlockReason.PlatformDoesNotLeadOn
                }
            }
        }

        val from = world.network.platformsOf(first).mapTo(LinkedHashSet()) { it.edge }
        val to = world.network.platformsOf(last).mapTo(LinkedHashSet()) { it.edge }
        if (joinedTrack(world.network, from = from, excluding = emptySet()).reached.intersect(to).isEmpty()) {
            return LineBlockReason.NotJoined
        }
        val closed = world.network.edges.asSequence()
            .map { it.id }
            .filter { world.network.isClosed(it) || world.network.isClosing(it) }
            .toSet()
        val open = joinedTrack(world.network, from = from, excluding = closed)
        if (open.reached.intersect(to).isEmpty()) {
            return open.blockedBy.minOrNull()?.let { LineBlockReason.ClosedTrack(it) } ?: LineBlockReason.NotJoined
        }
        val depotPlatforms = world.network.platforms.filter {
            world.network.isDepot(it.station) && it.edge !in from && it.edge !in to
        }
        val sidings = depotPlatforms.mapTo(LinkedHashSet()) { it.edge }
        val offSidings = joinedTrack(world.network, from = from, excluding = closed + sidings)
        if (offSidings.reached.intersect(to).isEmpty()) {
            val siding = (offSidings.blockedBy - closed).minOrNull()
            return depotPlatforms.firstOrNull { it.edge == siding }?.let { LineBlockReason.ThroughDepot(it.station) }
                ?: LineBlockReason.NotJoined
        }
        return LineBlockReason.FacesTheOtherWay
    }

    /**
     * The edges joined to [from], by way of the switches a train can run
     * through whichever way it went, keeping off [excluding]; and the edges of
     * [excluding] it came to (`GameWorld.joinedTrack(from:excluding:)`).
     */
    fun joinedTrack(
        network: LineBlockNetwork,
        from: Set<Long>,
        excluding: Set<Long>,
    ): LineBlockJoinedTrack {
        val reached = LinkedHashSet(from)
        val blocked = LinkedHashSet<Long>()
        val queue = ArrayList(from)
        while (queue.isNotEmpty()) {
            val id = queue.removeAt(queue.lastIndex)
            val edge = network.edge(id) ?: continue
            for (nodeId in listOf(edge.from, edge.to)) {
                val node = network.node(nodeId) ?: continue
                val joined = ArrayList<Long>()
                node.ends.firstOrNull { it.edge == id }?.let { joined.addAll(it.exits) }
                for (end in node.ends) {
                    if (id in end.exits) joined.add(end.edge)
                }
                for (next in joined) {
                    if (next in reached) continue
                    if (next in excluding) {
                        blocked.add(next)
                    } else {
                        reached.add(next)
                        queue.add(next)
                    }
                }
            }
        }
        return LineBlockJoinedTrack(reached = reached, blockedBy = blocked)
    }

    private fun reversed(traversal: InterlockingTraversal): InterlockingTraversal =
        InterlockingTraversal(
            edge = traversal.edge,
            direction = if (traversal.direction == InterlockingDirection.FORWARD) {
                InterlockingDirection.BACKWARD
            } else {
                InterlockingDirection.FORWARD
            },
        )

    private fun trailTraversals(
        network: LineBlockNetwork,
        behind: InterlockingTraversal,
        trail: List<Long>,
    ): List<InterlockingTraversal>? {
        val edge = network.edge(behind.edge) ?: return null
        var node = edge.end(if (behind.direction == InterlockingDirection.FORWARD) InterlockingDirection.BACKWARD else InterlockingDirection.FORWARD)
        val result = ArrayList<InterlockingTraversal>(trail.size)
        for (edgeId in trail) {
            val nextEdge = network.edge(edgeId) ?: return null
            val traversal = when (node) {
                nextEdge.from -> {
                    node = nextEdge.to
                    InterlockingTraversal(edgeId, InterlockingDirection.BACKWARD)
                }
                nextEdge.to -> {
                    node = nextEdge.from
                    InterlockingTraversal(edgeId, InterlockingDirection.FORWARD)
                }
                else -> return null
            }
            result += traversal
        }
        return result
    }
}
