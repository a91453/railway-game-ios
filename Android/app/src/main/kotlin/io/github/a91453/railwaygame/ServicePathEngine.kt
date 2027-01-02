package io.github.a91453.railwaygame

/*
 * Decision 2196 (Android 1:1 port of ARCHITECTURE decisions 31, 51 and 202 and
 * of the passing-loop rules after them): `Sources/GameCore/Railway/ServicePath.swift`,
 * rule for rule, over plain values.
 *
 * Where a station's trains stop, the route there, and where a train and its
 * body are after turning round or following a route. Timetables, dwells,
 * lines, dispatch and traffic plans are written on top of these.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * world; whole numbers only. Where Swift traps on overflow this throws
 * [ArithmeticException], where it unwraps an edge that is not there
 * [IllegalArgumentException]. Change iOS first: the tests lock the Swift source.
 */

/** Routes to a station's berths and the passing loops they keep off (`ServicePath.swift`). */
internal object ServicePathEngine {
    /** What it costs a route to run along an edge to keep off, 1,000 km: only for want of any other way (`standingPenalty`). */
    const val STANDING_PENALTY: Long = 1_000_000L * WorldCoordinate.UNITS_PER_METRE

    /** What it costs a route to run through a passing loop on its way elsewhere, 400 m (`passingLoopPenalty`). */
    const val PASSING_LOOP_PENALTY: Long = 25_600L

    /** Decision 2576: wrong-way traversal penalty per world unit (`wrongWayPenalty`). */
    const val WRONG_WAY_PENALTY: Long = 1_000L

    /** How many edges a loop's chain, and the way past it, are followed over. */
    private const val CHAIN_EDGES: Int = 16

    /** How much longer than a slower loop the way past it may be, 100 m. */
    private const val SLOWER_LOOP_ALLOWANCE: Long = 6_400L

    // region What the routes read

    /** What the route rules read of a `GameWorld`: [base], and the parts of its network [base] leaves out. */
    data class World(
        val base: DepotEngine.World,
        /** The nodes' places and tangents and the edges, for keeping left (decision 202). */
        val geometry: KeepLeftNetwork,
        /** Each edge's speed limits (`TrackEdge.speedLimits`). */
        val speeds: CurveSpeedNetwork,
        val keepLeft: Boolean = false,
        val curveSpeedLimits: Boolean = false,
        /** The lines that keep right (`ServiceLine.keepsRight`). */
        val linesKeepingRight: Set<Long> = emptySet(),
        /** `RailwayNetwork.closedEdges` and `closingEdges`. */
        val closed: Set<Long> = emptySet(),
        val closing: Set<Long> = emptySet(),
        /** The spans too close to each span to be used with it (`RailwayNetwork.foulingSpans`). */
        val foulingSpans: Map<LoopCrossingResource.Span, Set<LoopCrossingResource.Span>> = emptyMap(),
    ) {
        val network: EmptyRunPlatNetwork get() = base.network

        internal val ways: RailwayTrainsNetwork by lazy { RailwayTrainsNetwork(base.network) }

        internal val sideLines: List<KeepLeftLine> by lazy {
            base.lines.map { KeepLeftLine(it.id, it.stops, it.depots, it.id in linesKeepingRight) }
        }

        internal fun length(edge: Long): Long = requireNotNull(network.edge(edge)) { "Unknown edge $edge." }.length
    }

    /** Track other trains hold or wait for (`GameWorld.BlockedTrack`). */
    interface BlockedTrack {
        val isEmpty: Boolean

        fun blocks(cover: Set<LoopCrossingResource>): Boolean
    }

    /** A path found and the track refused on the way to it (`path(from:toStation:length:avoiding:refused:)`). */
    data class Refused(val path: EmptyRunPlatPath?, val refused: List<Set<LoopCrossingResource>>)

    /**
     * Paths found once and kept while the network and the lines stay as they
     * are (`GameWorld.PathMemo`): the parts of it the rules of this file read
     * and write.
     */
    class PathMemo {
        /** `PathMemo.Query`. */
        internal data class Query(
            val start: InterlockingTraversal,
            val offset: Long,
            val station: Long,
            val length: Long,
            val eligible: Set<EmptyRunPlatBerth>?,
            val keepingLeft: Boolean,
        )

        internal val found: MutableMap<Query, DepotEngine.Kept<EmptyRunPlatPath>> = HashMap()

        /** Whether each edge asked about is a passing loop. */
        internal val passingLoops: MutableMap<Long, Boolean> = HashMap()

        /** Where the depot sidings are kept. */
        internal val depots: DepotEngine.Memo = DepotEngine.Memo()
    }

    // endregion

    // region Berths and paths

    /** Where a train [length] long stops at station [id]: at the far end of each platform it fits, each way (`berths(of:length:)`). */
    fun berths(world: World, id: Long, length: Long): List<EmptyRunPlatBerth> = world.network.berths(id, length)

    /** The shortest way from [start] to a berth of station [id], keeping left where the world does (`path(from:toStation:length:)`). */
    fun path(world: World, start: EmptyRunPlatPosition, id: Long, length: Long = 0L): EmptyRunPlatPath? =
        networkPath(world, start, id, length)

    /** The same, found once for each question [memo] is asked (`path(from:toStation:length:memo:)`). */
    fun path(world: World, start: EmptyRunPlatPosition, id: Long, length: Long, memo: PathMemo): EmptyRunPlatPath? {
        val query = PathMemo.Query(start.traversal, start.offset, id, length, eligible = null, keepingLeft = true)
        return memo.found.getOrPut(query) { DepotEngine.Kept(networkPath(world, start, id, length, memo = memo)) }.value
    }

    /** The shortest way to one of the berths [eligible] (`path(from:toStation:length:eligible:keepingLeft:memo:)`). */
    fun path(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>,
        keepingLeft: Boolean = false,
        memo: PathMemo,
    ): EmptyRunPlatPath? {
        val query = PathMemo.Query(start.traversal, start.offset, id, length, eligible, keepingLeft)
        return memo.found.getOrPut(query) {
            DepotEngine.Kept(networkPath(world, start, id, length, eligible = eligible, keepingLeft = keepingLeft, memo = memo))
        }.value
    }

    /** The way to one of [eligible] off the edges [avoiding] where another serves (`path(…eligible:keepingLeft:avoiding:)`). */
    fun pathAvoidingEdges(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>,
        keepingLeft: Boolean,
        avoiding: Set<Long>,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length,
        edgePenalty = avoiding.associateWith { STANDING_PENALTY }, eligible = eligible, keepingLeft = keepingLeft,
    )

    /** The way without the traversals [forbidden], off the edges [avoiding] where another serves (`path(…forbidden:avoiding:)`). */
    fun pathAvoidingEdges(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        forbidden: Set<InterlockingTraversal>,
        avoiding: Set<Long>,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length, forbidden = forbidden, edgePenalty = avoiding.associateWith { STANDING_PENALTY },
    )

    /** Decision 2576: the way penalising wrong-way traversals [penalising] and avoiding edges [avoiding] (`path(…penalising:avoiding:)`). */
    fun pathPenalising(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        penalising: Set<InterlockingTraversal>,
        avoiding: Set<Long>,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length, edgePenalty = avoiding.associateWith { STANDING_PENALTY }, penalising = penalising,
    )

    /** The way over no track of [blocked] nor any that fouls it (`path(…avoiding:forbidden:only:)`). */
    fun pathAvoiding(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        blocked: Set<LoopCrossingResource>,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        only: EmptyRunPlatBerth? = null,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length,
        clear = if (blocked.isEmpty()) null else { step -> !fouls(world, cover(world, listOf(step)), blocked) },
        forbidden = forbidden, only = only,
    )

    /** The same, off the track other trains hold (`path(…avoiding: BlockedTrack, forbidden:only:)`). */
    fun pathAvoiding(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        blocked: BlockedTrack,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        only: EmptyRunPlatBerth? = null,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length,
        clear = if (blocked.isEmpty) null else { step -> !blocked.blocks(cover(world, listOf(step))) },
        forbidden = forbidden, only = only,
    )

    /** The same, with the track it was refused, in the order it was asked for (`path(…avoiding:refused:)`). */
    fun pathAvoidingRefused(world: World, start: EmptyRunPlatPosition, id: Long, length: Long, blocked: BlockedTrack): Refused {
        if (blocked.isEmpty) return Refused(networkPath(world, start, id, length), emptyList())
        val refused = ArrayList<Set<LoopCrossingResource>>()
        val found = networkPath(world, start, id, length, clear = { step ->
            val cover = cover(world, listOf(step))
            val isBlocked = blocked.blocks(cover)
            if (isBlocked) refused += cover
            !isBlocked
        })
        return Refused(found, refused)
    }

    /** The same, over no traversal [forbids] says no to (`path(…avoiding:forbids:)`). */
    fun pathAvoiding(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        blocked: BlockedTrack,
        forbids: (InterlockingTraversal) -> Boolean,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length,
        clear = if (blocked.isEmpty) null else { step -> !blocked.blocks(cover(world, listOf(step))) },
        forbids = forbids,
    )

    /** Whether [path] from [start] runs along a traversal [forbids] says yes to, for any length (`runsAlongAny(_:from:_:)`). */
    fun runsAlongAny(
        world: World,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        forbids: (InterlockingTraversal) -> Boolean,
    ): Boolean {
        val firstLength = world.network.edge(start.traversal.edge)?.length ?: return false
        val firstEnd = if (path.traversals.isEmpty()) path.end ?: firstLength else firstLength
        if (firstEnd > start.offset && forbids(start.traversal)) return true
        for ((index, traversal) in path.traversals.withIndex()) {
            val length = world.network.edge(traversal.edge)?.length ?: continue
            val end = if (index == path.traversals.size - 1) path.end ?: length else length
            if (end > 0L && forbids(traversal)) return true
        }
        return false
    }

    /** The way a traffic plan reads: with what each berth and edge costs beside its length (`trafficPath(…)`). */
    fun trafficPath(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        berthPenalty: Map<EmptyRunPlatBerth, Long> = emptyMap(),
        edgePenalty: Map<Long, Long> = emptyMap(),
        only: EmptyRunPlatBerth? = null,
        eligible: Set<EmptyRunPlatBerth>? = null,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        forbids: ((InterlockingTraversal) -> Boolean)? = null,
        keepingLeft: Boolean = true,
    ): EmptyRunPlatPath? = networkPath(
        world, start, id, length, forbidden = forbidden, forbids = forbids, berthPenalty = berthPenalty,
        edgePenalty = edgePenalty, only = only, eligible = eligible, keepingLeft = keepingLeft,
    )

    /** [placement] after the train turns round where it stands (`turnedRound(_:)`). */
    fun turnedRound(world: World, placement: EmptyRunPlatPlacement): EmptyRunPlatPlacement = world.network.turnedRound(placement)

    /** [placement] after the train has followed [path] (`placement(_:after:)`). */
    fun placementAfter(world: World, placement: EmptyRunPlatPlacement, path: EmptyRunPlatPath): EmptyRunPlatPlacement =
        world.network.placementAfter(placement, path)

    // endregion

    // region The search

    /** A place of the search (`BerthSearch`). */
    private sealed interface Place {
        data object Start : Place

        data class Entered(val traversal: InterlockingTraversal) : Place

        data class Berth(val traversal: InterlockingTraversal, val offset: Long) : Place
    }

    private fun networkPath(
        world: World,
        start: EmptyRunPlatPosition,
        id: Long,
        length: Long,
        clear: ((EmptyRunPlatStretch) -> Boolean)? = null,
        forbidden: Set<InterlockingTraversal> = emptySet(),
        forbids: ((InterlockingTraversal) -> Boolean)? = null,
        berthPenalty: Map<EmptyRunPlatBerth, Long> = emptyMap(),
        edgePenalty: Map<Long, Long> = emptyMap(),
        penalising: Set<InterlockingTraversal> = emptySet(),
        only: EmptyRunPlatBerth? = null,
        eligible: Set<EmptyRunPlatBerth>? = null,
        keepingLeft: Boolean = true,
        memo: PathMemo = PathMemo(),
    ): EmptyRunPlatPath? {
        val (first, offset) = start
        val network = world.network
        if (!world.ways.isOnNetwork(first, offset)) return null
        val keepsLeft = world.keepLeft && keepingLeft
        // Decision 564: a way to a station whose lines keep right keeps right.
        val mirrored = keepingLeft && KeepLeftEngine.keepsRight(world.sideLines, id)
        val avoidPassingLoops = keepsLeft && !mirrored && (world.base.isTrafficControlEnabled || world.curveSpeedLimits)
        val along = HashMap<InterlockingTraversal, MutableList<Long>>()
        fun add(berths: List<EmptyRunPlatBerth>) {
            for (berth in berths) {
                if ((only == null || berth == only) && (eligible == null || berth in eligible)) {
                    along.getOrPut(berth.traversal) { ArrayList() } += berth.offset
                }
            }
        }
        add(network.berths(id, length))
        // Decision 1254: the places further back on a long siding, only for a train sent to one of them.
        if (only != null || eligible?.isEmpty() == false) add(TandemDepotEngine.tandemBerths(world.base, id, length))
        if (along.isEmpty()) return null
        along.values.forEach { it.sort() }
        // Decision 209: no way to a stop runs through a depot, but out of the one it starts in.
        val yard = if (world.base.isDepot(id)) emptySet() else DepotEngine.sidings(world.base, first.edge, memo.depots)
        val leaving = first.edge in world.closing
        val route = TrainRoute.shortest<Place>(start = Place.Start, isDestination = { it is Place.Berth }) { place ->
            val traversal: InterlockingTraversal
            val from: Long
            when (place) {
                is Place.Start -> {
                    traversal = first
                    from = offset
                }
                is Place.Entered -> {
                    traversal = place.traversal
                    from = 0L
                }
                is Place.Berth -> return@shortest emptyList()
            }
            val edgeLength = world.length(traversal.edge)
            fun allowed(end: Long): Boolean {
                if (end > from && (traversal in forbidden || forbids?.invoke(traversal) == true || traversal.edge in yard)) return false
                if (end > from && (traversal.edge in world.closed || !leaving && traversal.edge in world.closing)) return false
                return clear == null || clear(EmptyRunPlatStretch(traversal, from, end))
            }
            val edgeCost = edgePenalty[traversal.edge] ?: 0L
            fun wrongWayCost(distance: Long): Long {
                if (traversal !in penalising || distance <= 0L) return 0L
                return if (distance > Long.MAX_VALUE / WRONG_WAY_PENALTY) STANDING_PENALTY else distance * WRONG_WAY_PENALTY
            }
            val steps = ArrayList<Pair<Place, Long>>()
            for (stop in along[traversal].orEmpty()) {
                if (stop < from || !allowed(stop)) continue
                val berthCost = berthPenalty[EmptyRunPlatBerth(traversal, stop)] ?: 0L
                steps += Place.Berth(traversal, stop) to Math.addExact(
                    Math.addExact(Math.addExact(stop - from, berthCost), edgeCost),
                    wrongWayCost(stop - from),
                )
            }
            if (!allowed(edgeLength)) return@shortest steps
            val exits = world.ways.transitions(traversal)
            val loopExits = if (avoidPassingLoops && exits.size > 1) {
                exits.filterTo(HashSet()) { isIntermediatePassingLoopBranch(world, it, id, memo.passingLoops) }
            } else {
                emptySet()
            }
            val mainExits = if (loopExits.isEmpty()) exits else exits.filter { it !in loopExits }
            val right = if ((keepsLeft || mirrored) && mainExits.size > 1) {
                KeepLeftEngine.rightOfLeftmost(world.geometry, traversal, mainExits, mirrored)
            } else {
                emptySet()
            }
            for (next in exits) {
                var cost = Math.addExact(Math.addExact(edgeLength - from, edgeCost), wrongWayCost(edgeLength - from))
                if (next in right) cost = Math.addExact(cost, KeepLeftEngine.KEEP_LEFT_MARGIN)
                if (next in loopExits) cost = Math.addExact(cost, PASSING_LOOP_PENALTY)
                steps += Place.Entered(next) to cost
            }
            steps
        } ?: return null
        val (last, end) = route.lastOrNull() as? Place.Berth ?: return null
        val traversals = route.dropLast(1).map { place ->
            (place as? Place.Entered ?: error("only the last place of a route is a berth")).traversal
        }
        val stop = if (end == world.length(last.edge)) null else end
        if (traversals.isEmpty()) return EmptyRunPlatPath(emptyList(), stop, end - offset)
        var distance = world.length(first.edge) - offset
        for (part in traversals.dropLast(1).map { world.length(it.edge) } + end) {
            distance = EmptyRunPlatNetwork.sumOrNull(distance, part) ?: return null
        }
        return EmptyRunPlatPath(traversals, stop, distance)
    }

    // endregion

    // region Passing loops

    /** Whether [exit] leads, with no other way on, into a passing loop of a station short of [destination] (`isIntermediatePassingLoopBranch`). */
    private fun isIntermediatePassingLoopBranch(
        world: World,
        exit: InterlockingTraversal,
        destination: Long,
        cache: MutableMap<Long, Boolean>,
    ): Boolean {
        var step = exit
        val visited = hashSetOf(step.edge)
        repeat(CHAIN_EDGES) {
            when (intermediatePassingLoopCheck(world, step.edge, destination, cache)) {
                LoopCheck.PASSING_LOOP -> return true
                LoopCheck.DESTINATION -> return false
                LoopCheck.NONE -> Unit
            }
            step = onlyWayOn(world, step) ?: return false
            if (!visited.add(step.edge)) return false
        }
        return false
    }

    /** The one traversal after [step] at a node of two ends, else `null`. */
    private fun onlyWayOn(world: World, step: InterlockingTraversal): InterlockingTraversal? {
        val edge = world.network.edge(step.edge) ?: return null
        val node = world.network.node(edge.end(step.direction)) ?: return null
        return if (node.ends.size == 2) world.ways.transitions(step).singleOrNull() else null
    }

    private enum class LoopCheck { NONE, DESTINATION, PASSING_LOOP }

    private fun intermediatePassingLoopCheck(
        world: World,
        edge: Long,
        destination: Long,
        cache: MutableMap<Long, Boolean>,
    ): LoopCheck {
        var hasIntermediateStation = false
        for (platform in world.network.platformsOn(edge)) {
            if (platform.station == destination) return LoopCheck.DESTINATION
            if (!world.base.isDepot(platform.station) && stationAvoidsPassingLoops(world, platform.station, cache)) {
                hasIntermediateStation = true
            }
        }
        if (!hasIntermediateStation) return LoopCheck.NONE
        return if (cache.getOrPut(edge) { isPassingLoop(world, edge) }) LoopCheck.PASSING_LOOP else LoopCheck.NONE
    }

    /** Whether trains that do not call at [station] keep off its passing loops (`stationAvoidsPassingLoops(_:)`). */
    fun stationAvoidsPassingLoops(world: World, station: Long): Boolean = stationAvoidsPassingLoops(world, station, HashMap())

    private fun stationAvoidsPassingLoops(world: World, station: Long, cache: MutableMap<Long, Boolean>): Boolean {
        var served = false
        var skipped = false
        for (line in world.base.lines) {
            val service = line.service
            val stopIndices = line.stops.indices.filter { line.stops[it] == station }
            if (stopIndices.isEmpty()) continue
            served = true
            if (service.routePreferences.isEmpty() || (line.runs.isEmpty() && service.patterns.isEmpty())) return true
            if (stopIndices.any { stop ->
                    service.patterns.any { pattern ->
                        val calls = pattern.calls
                        calls.isNotEmpty() && calls.first() < stop && stop < calls.last() && stop !in calls
                    } || line.runs.any { stop in it.passes }
                }
            ) {
                skipped = true
            }
        }
        if (served && !skipped) return false
        val calling = RunSpacingEngine.callingPlatforms(world.base, station)
        return calling.isEmpty() || calling.any { edge -> cache.getOrPut(edge) { isPassingLoop(world, edge) } }
    }

    /**
     * Whether [edge] is part of a loop beside another way between the same two
     * junctions that is faster and no more than 100 m longer, or as fast and
     * shorter (`isPassingLoop(edge:)`).
     */
    fun isPassingLoop(world: World, edge: Long): Boolean {
        val network = world.network
        if (network.edge(edge) == null) return false
        // The chain of edges from junction to junction, going forward.
        val chain = ArrayDeque(listOf(InterlockingTraversal(edge, InterlockingDirection.FORWARD)))
        val visited = hashSetOf(edge)
        var head = InterlockingTraversal(edge, InterlockingDirection.BACKWARD)
        for (step in 0 until CHAIN_EDGES) {
            val next = onlyWayOn(world, head) ?: break
            if (!visited.add(next.edge)) break
            head = next
            chain.addFirst(EmptyRunPlatNetwork.reverseTraversal(head))
        }
        var tail = InterlockingTraversal(edge, InterlockingDirection.FORWARD)
        for (step in 0 until CHAIN_EDGES) {
            val next = onlyWayOn(world, tail) ?: break
            if (!visited.add(next.edge)) break
            tail = next
            chain.addLast(tail)
        }
        val first = chain.first()
        val last = chain.last()
        val firstEdge = network.edge(first.edge) ?: return false
        val lastEdge = network.edge(last.edge) ?: return false
        val u = EmptyRunPlatNetwork.edgeStart(firstEdge, first.direction)
        val v = lastEdge.end(last.direction)
        if (u == v) return false
        val uNode = network.node(u)?.takeIf { it.ends.size >= 3 } ?: return false
        val vNode = network.node(v)?.takeIf { it.ends.size >= 3 } ?: return false
        var chainLength = 0L
        var chainMinSpeed = CurveSpeedLimitEngine.HIGHEST
        for (step in chain) {
            chainLength = Math.addExact(chainLength, (network.edge(step.edge) ?: return false).length)
            chainMinSpeed = minOf(chainMinSpeed, edgeMinSpeed(world, step.edge))
        }
        val siblingExits = LinkedHashSet<InterlockingTraversal>()
        for (end in uNode.ends) {
            if (end.edge == first.edge) continue
            val exits = world.ways.transitions(arriving(network, end.edge, u) ?: continue)
            if (first !in exits) continue
            exits.filterTo(siblingExits) { it.edge != first.edge }
        }
        if (siblingExits.isEmpty()) return false
        val outgoing = world.ways.transitions(last).toSet()
        if (outgoing.isEmpty()) return false
        val siblingEntries = LinkedHashSet<InterlockingTraversal>()
        for (end in vNode.ends) {
            if (end.edge == last.edge) continue
            val arriving = arriving(network, end.edge, v) ?: continue
            if (world.ways.transitions(arriving).any { it in outgoing }) siblingEntries += arriving
        }
        if (siblingEntries.isEmpty()) return false
        val around = Around(world, edge, siblingExits, siblingEntries)
        // A slower loop: a faster way past it, up to 100 m longer.
        if (chainMinSpeed < CurveSpeedLimitEngine.HIGHEST &&
            around.hasRoute(chainMinSpeed + 1L, Math.addExact(chainLength, SLOWER_LOOP_ALLOWANCE))
        ) {
            return true
        }
        // A longer loop: a shorter way past it, as fast.
        return chainLength > 0L && around.hasRoute(chainMinSpeed, chainLength - 1L)
    }

    /** The way along [edge] that ends at [node], or `null` when it is no edge, or one from a node to itself. */
    private fun arriving(network: EmptyRunPlatNetwork, edge: Long, node: Long): InterlockingTraversal? {
        val ends = network.edge(edge) ?: return null
        if (ends.from == ends.to) return null
        return InterlockingTraversal(edge, if (ends.to == node) InterlockingDirection.FORWARD else InterlockingDirection.BACKWARD)
    }

    private fun edgeMinSpeed(world: World, edge: Long): Long {
        val limits = (world.speeds.edge(edge) ?: return 0L).speedLimits
        return limits.fold(CurveSpeedLimitEngine.HIGHEST) { low, limit -> minOf(low, limit.speed) }
    }

    /** The ways past the loop [loop] is on, from one of [exits] to one of [entries] (`hasSiblingRoute(minSpeed:maxDistance:)`). */
    private class Around(
        private val world: World,
        private val loop: Long,
        private val exits: Set<InterlockingTraversal>,
        private val entries: Set<InterlockingTraversal>,
    ) {
        private data class Step(val traversal: InterlockingTraversal, val distance: Long, val hops: Int)

        fun hasRoute(minSpeed: Long, maxDistance: Long): Boolean {
            val best = HashMap<InterlockingTraversal, Long>()
            val frontier = ArrayList<Step>()
            for (start in exits) {
                val edge = world.network.edge(start.edge)
                if (start.edge == loop || edge == null || edgeMinSpeed(world, start.edge) < minSpeed || edge.length > maxDistance) continue
                if (start in entries) return true
                if (edge.length < (best[start] ?: Long.MAX_VALUE)) {
                    best[start] = edge.length
                    frontier += Step(start, edge.length, 1)
                }
            }
            while (frontier.isNotEmpty()) {
                // The first of the nearest.
                val current = frontier.removeAt(frontier.indices.minBy { frontier[it].distance })
                if (current.distance != best[current.traversal] || current.hops >= CHAIN_EDGES) continue
                for (next in world.ways.transitions(current.traversal)) {
                    val edge = world.network.edge(next.edge)
                    if (next.edge == loop || edge == null || edgeMinSpeed(world, next.edge) < minSpeed) continue
                    val distance = Math.addExact(current.distance, edge.length)
                    if (distance > maxDistance) continue
                    if (next in entries) return true
                    if (distance < (best[next] ?: Long.MAX_VALUE)) {
                        best[next] = distance
                        frontier += Step(next, distance, current.hops + 1)
                    }
                }
            }
            return false
        }
    }

    // endregion

    // region Track (`RouteResources.swift`, `TrackFouling.swift`)

    /** The track of [stretches] with the junctions they come too near (`cover(of:)`, `resources(covering:)` and `foulingNodes(covering:)`). */
    internal fun cover(world: World, stretches: List<EmptyRunPlatStretch>): Set<LoopCrossingResource> {
        val resources = LinkedHashSet<LoopCrossingResource>(world.ways.resourcesCovering(stretches))
        for ((traversal, start, end) in stretches) {
            val edge = world.network.edge(traversal.edge) ?: continue
            val forward = traversal.direction == InterlockingDirection.FORWARD
            val low = if (forward) start else edge.length - end
            val high = if (forward) end else edge.length - start
            if (low < BlockSectionsEngine.JUNCTION_ZONE && isFoulingEnd(world, edge.id, edge.from)) resources += LoopCrossingResource.Node(edge.from)
            if (edge.length - high < BlockSectionsEngine.JUNCTION_ZONE && isFoulingEnd(world, edge.id, edge.to)) {
                resources += LoopCrossingResource.Node(edge.to)
            }
        }
        return resources
    }

    /** Whether [edge] meets at [node] another it does not lead on to (`isFoulingEnd(of:at:)`). */
    private fun isFoulingEnd(world: World, edge: Long, node: Long): Boolean {
        val ends = world.network.node(node)?.ends ?: return false
        val exits = ends.firstOrNull { it.edge == edge }?.exits ?: return false
        return ends.any { it.edge != edge && it.edge !in exits }
    }

    /** Whether track [a] shares any with [b], or comes too near it (`RailwayNetwork.fouls(_:_:)`). */
    internal fun fouls(world: World, a: Set<LoopCrossingResource>, b: Set<LoopCrossingResource>): Boolean = a.any { resource ->
        resource in b || resource is LoopCrossingResource.Span && world.foulingSpans[resource].orEmpty().any { it in b }
    }

    // endregion
}
