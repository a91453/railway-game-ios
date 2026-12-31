package io.github.a91453.railwaygame

/*
 * Decision 2188 (iOS Phase 5C, Phase 5F, decisions 81, 149, 207, 470, 535,
 * 551, 912, 1101 and 2168): passenger service route graph construction, transfer
 * walk classification, ride-edge banning, route choice weighting and daily OD
 * allocation. A 1:1 port of GameCore's `Passenger/PassengerRoutes.swift`.
 *
 * Reuses the parts already ported by decisions 2151, 2157 and 2177 without
 * redefining them: [PaxRoute], [PaxRouteLeg], [PaxRouteMoves], [PaxRouteSearch],
 * [PaxRouteSearches], [PassengerRouteMovesEngine], [PassengerRouteSearchEngine],
 * [PaxRouteCacheWalk], [PaxRouteCacheSearchedPath], [PaxRouteCachePath],
 * [PaxRouteCacheGraph], [PaxRouteCachePart], [PaxRouteCachePair],
 * [PaxRouteCacheMemo], [PlatTransferTier], [PlatTransferPlatform],
 * [PlatTransferChange], [PlatTransferKind], [PassengerCrowdingEngine] and
 * [CivicRidersEngine.apportion].
 *
 * Pure values, whole numbers only. GameCore stays the one authority for a
 * world's routes, and nothing in the app reads this yet. Where Swift traps on
 * overflow this throws [ArithmeticException]. Change iOS first: the tests read
 * the Swift source directly.
 */

/**
 * One OD group's passengers assigned to a route (iOS `PassengerRouteAllocation`).
 * A zero count keeps the route visible when the group is smaller than the number
 * of choices.
 */
internal data class PaxRouteAllocation(
    val route: PaxRoute,
    val count: Long,
)

/** One usable route option and its inverse-cost integer weight (iOS `PassengerRouteChoice`). */
internal data class PaxRouteChoice(
    val route: PaxRoute,
    val weight: Long,
) {
    companion object {
        /**
         * How many minutes more than the [fastest] route a choice may take:
         * five, or half as many again (iOS `PassengerRouteChoice.allowance`).
         */
        fun allowance(fastest: Long): Long = PassengerRouteSearchEngine.allowance(fastest)
    }
}

/** One consecutive stop-to-stop ride edge on a route graph (iOS `PassengerRideEdge`). */
internal data class PaxRouteRideEdge(
    val line: Int,
    val from: Int,
    val to: Int,
    val direction: Int,
) {
    companion object {
        /** A fixed order of edges, to break ties without set iteration order. */
        fun precedes(lhs: PaxRouteRideEdge, rhs: PaxRouteRideEdge): Boolean {
            if (lhs.line != rhs.line) return lhs.line < rhs.line
            if (lhs.from != rhs.from) return lhs.from < rhs.from
            if (lhs.to != rhs.to) return lhs.to < rhs.to
            return lhs.direction < rhs.direction
        }
    }
}

/**
 * One call of a service path at a station (iOS `PassengerRouteNode`): ordered
 * by ascending path index, ascending stop index, and descending direction
 * (outbound `1` before inbound `-1`).
 */
internal data class PaxRouteNode(
    val line: Int,
    val stop: Int,
    val direction: Int,
) : Comparable<PaxRouteNode> {
    override fun compareTo(other: PaxRouteNode): Int {
        if (line != other.line) return line.compareTo(other.line)
        if (stop != other.stop) return stop.compareTo(other.stop)
        return other.direction.compareTo(direction)
    }
}

/** Which way round a ring line runs (iOS `RingDirection`). */
internal enum class PaxRouteRingDirection {
    INNER,
    OUTER,
}

/** An arc of a ring line with runs: its first place along the lap and how many legs it covers. */
internal data class PaxRouteRingArc(
    val start: Int,
    val legs: Int,
)

/** The whole-lap start stops and non-lap arcs of a ring line's runs in one direction. */
internal data class PaxRouteRingRunPaths(
    val laps: List<Int>,
    val arcs: List<PaxRouteRingArc>,
)

/** Physical running times of one service (subset of iOS `LineJourney`). */
internal data class PaxRouteLineJourney(
    val legSeconds: List<Long>,
    val roundTripMinutes: Long,
    val dwellSeconds: Long = PaxRouteTransferRules.DEFAULT_DWELL_SECONDS,
)

/** One station as seen by route graph construction and walking transfers. */
internal data class PaxRouteStationInfo(
    val id: Long,
    val point: CatalogPlanPoint,
    val allowsService: Boolean = true,
    val allowsEntry: Boolean = true,
)

/** One line as seen by route graph construction (iOS `PassengerRouteGraph.init(world:at:lineTime:)`). */
internal data class PaxRouteLineInfo(
    val id: Long,
    val isFreight: Boolean = false,
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
    val stops: List<Long>,
    val serviceCount: Int = 1,
    val window: PaxCrowdingWindow = PaxCrowdingWindow.AllDay,
    /** Largest train capacity assigned to each service index; `null` if none assigned to that service. */
    val assignedMaxCapacity: (service: Int) -> Long? = { null },
    /** Largest train capacity assigned anywhere on the line or its patterns; `null` if none. */
    val anyTrainMaxCapacity: Long? = null,
    /** Planned headway in minutes for `service` at `level`, or `null` if not running. */
    val serviceHeadway: (service: Int, level: ServiceLevelKind) -> Long?,
    /** Journey of `service` (for a ring line, the inner lap). */
    val serviceJourney: (service: Int) -> PaxRouteLineJourney?,
    /** Outer lap journey for a ring line. */
    val outerRingJourney: (service: Int) -> PaxRouteLineJourney? = { null },
    /** Stop indices called at by `service` (default: all stops in order). */
    val callsOfService: (service: Int) -> List<Int> = { stops.indices.toList() },
    /** Whether a ring line runs in `direction`. */
    val ringWayRuns: (PaxRouteRingDirection) -> Boolean = { true },
    /** Stop indices of a ring's full lap in `direction` (from stop 0 round to stop 0). */
    val ringCalls: (PaxRouteRingDirection) -> List<Int> = { direction ->
        when (direction) {
            PaxRouteRingDirection.INNER -> stops.indices.toList() + 0
            PaxRouteRingDirection.OUTER -> listOf(0) + (stops.lastIndex downTo 1).toList() + 0
        }
    },
    /** Laps and arcs of a ring line with runs in `direction`. */
    val ringRunPaths: (PaxRouteRingDirection) -> PaxRouteRingRunPaths = { PaxRouteRingRunPaths(emptyList(), emptyList()) },
    /** Place of `stop` along a ring's lap going `way` from stop 0. */
    val ringPlace: (stop: Int, way: PaxRouteRingDirection) -> Int = { stop, way ->
        if (way == PaxRouteRingDirection.INNER) stop else (stops.size - stop) % stops.size
    },
    /** Stretches of stop indices called at by runs on a non-ring line with runs. */
    val runStretchCalls: (outbound: Boolean) -> List<List<Int>> = { emptyList() },
    /** Designated platform at `stop` for `(service, direction)`, or `null` if unnamed. */
    val designatedPlatform: (service: Int, direction: PaxJourneyDirection, stop: Int) -> PlatTransferPlatform? = { _, _, _ -> null },
)

/** World inputs read by [PassengerRoutesEngine.buildGraph] and walking transfer queries. */
internal data class PaxRouteWorldSnapshot(
    val now: GameTime,
    val serviceDay: PaxCrowdingDay,
    val stations: List<PaxRouteStationInfo>,
    val lines: List<PaxRouteLineInfo>,
    val serviceLevel: (line: PaxRouteLineInfo, time: GameTime) -> ServiceLevelKind?,
    val areLinkedForTransfer: (Long, Long) -> Boolean = { _, _ -> false },
    val platformChange: (PlatTransferPlatform, PlatTransferPlatform) -> PlatTransferChange? = { _, _ -> null },
)

/**
 * Every constant and transfer-distance classifier of `PassengerTransferRules`,
 * `PassengerTransferTier` and `PassengerWalk` in `PassengerRoutes.swift`.
 */
internal object PaxRouteTransferRules {
    /** The transfer base the tier factors multiply: 15 minutes (iOS `PassengerTransferRules.baseSeconds`). */
    const val BASE_SECONDS: Long = 900L

    /** Tier factors, in tenths of [BASE_SECONDS]. */
    const val OVERLAP_FACTOR_TENTHS: Long = 8L
    const val SAME_PLATFORM_FACTOR_TENTHS: Long = 8L
    const val PASSAGE_FACTOR_TENTHS: Long = 12L
    const val VIRTUAL_FACTOR_TENTHS: Long = 17L

    /** Distance limits of the transfer tiers, inclusive, in metres. */
    const val OVERLAP_MAXIMUM_METRES: Long = 20L
    const val SAME_PLATFORM_MAXIMUM_METRES: Long = 50L
    const val PASSAGE_MAXIMUM_METRES: Long = 250L

    /** Stations strictly closer than this walk to each other: 450 m. */
    const val MAXIMUM_WALK_METRES: Long = 450L

    /** Walking speed between stations: 5 km/h. */
    const val WALKING_METRES_PER_HOUR: Long = 5_000L

    /** Least actual delay between getting off one train and boarding another line's: 120 s. */
    const val MINIMUM_CHANGE_SECONDS: Long = 120L

    /** Default dwell at an intermediate call when not overridden (iOS `GameWorld.defaultDwellSeconds`). */
    const val DEFAULT_DWELL_SECONDS: Long = 60L

    /** At most three distinct routes are returned per OD pair. */
    const val MAXIMUM_ROUTE_LIMIT: Int = 3

    /** Maximum legs in a route choice (matches [PaxJourney.MAXIMUM_LEGS]). */
    const val MAXIMUM_CHOICE_LEGS: Int = PaxJourney.MAXIMUM_LEGS

    /** Numerator of inverse-cost choice weights: `max(1, 10_000 / max(1, totalMinutes))`. */
    const val CHOICE_WEIGHT_SCALE: Long = 10_000L

    /** World units in a metre (iOS `WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = PlatTransferRules.UNITS_PER_METRE

    /**
     * The tier of stations [squaredDistance] world units² apart, or `null` when
     * they are [MAXIMUM_WALK_METRES] or more apart (iOS `PassengerTransferTier.of(squaredDistance:)`).
     */
    fun tierOf(squaredDistance: Long): PlatTransferTier? {
        fun within(metres: Long): Boolean {
            val units = Math.multiplyExact(metres, UNITS_PER_METRE)
            return squaredDistance <= Math.multiplyExact(units, units)
        }
        val farthest = Math.multiplyExact(MAXIMUM_WALK_METRES, UNITS_PER_METRE)
        if (squaredDistance >= Math.multiplyExact(farthest, farthest)) return null
        if (within(OVERLAP_MAXIMUM_METRES)) return PlatTransferTier.OVERLAP
        if (within(SAME_PLATFORM_MAXIMUM_METRES)) return PlatTransferTier.SAME_PLATFORM
        if (within(PASSAGE_MAXIMUM_METRES)) return PlatTransferTier.PASSAGE
        return PlatTransferTier.VIRTUAL
    }

    /**
     * The walk across [squaredDistance] world units² at [WALKING_METRES_PER_HOUR],
     * in whole seconds rounded up (iOS `PassengerTransferTier.walkSeconds(squaredDistance:)`).
     */
    fun walkSeconds(squaredDistance: Long): Long {
        var units = TrackClearanceFixedPoint.squareRoot(squaredDistance)
        if (Math.multiplyExact(units, units) < squaredDistance) {
            units = Math.addExact(units, 1L)
        }
        val perHour = Math.multiplyExact(WALKING_METRES_PER_HOUR, UNITS_PER_METRE)
        val numerator = Math.multiplyExact(units, GameTime.SECONDS_PER_HOUR)
        return Math.addExact(numerator, perHour - 1L) / perHour
    }

    /**
     * The walk from [from] to [to] (the point of [station]), or `null` if they
     * stand [MAXIMUM_WALK_METRES] or more apart unless [linked] in a transfer
     * group (iOS `PassengerWalk.init?(from:to:station:linked:)`).
     */
    fun walk(from: CatalogPlanPoint, to: CatalogPlanPoint, station: Long, linked: Boolean = false): PaxRouteCacheWalk? {
        val dx = Math.subtractExact(from.x, to.x)
        val dy = Math.subtractExact(from.y, to.y)
        val squared = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
        val tier = tierOf(squared) ?: if (linked) PlatTransferTier.VIRTUAL else return null
        return PaxRouteCacheWalk(to = station, seconds = walkSeconds(squared), tier = tier)
    }
}

/**
 * Pure-value rules of `Sources/GameCore/Passenger/PassengerRoutes.swift`:
 * graph building, ride-edge banning, walking transfers, route enumeration,
 * choice weighting and daily allocation.
 */
internal object PassengerRoutesEngine {
    /** How far apart two stations may stand for walking transfer (strictly less): 450 m. */
    const val WALKING_TRANSFER_METRES: Long = PaxRouteTransferRules.MAXIMUM_WALK_METRES

    /** Copies [path] with [platforms], or empty when all elements are `null` (iOS `ServicePath.at(_:)`). */
    fun pathWithPlatforms(path: PaxRouteCachePath, platforms: List<PlatTransferPlatform?>): PaxRouteCachePath =
        path.copy(searched = path.searched.copy(platforms = if (platforms.any { it != null }) platforms else emptyList()))

    /** The platform of call [stop] on [path], if named (iOS `ServicePath.platform(_:)`). */
    fun platformAt(path: PaxRouteCachePath, stop: Int): PlatTransferPlatform? =
        if (stop in path.searched.platforms.indices) path.searched.platforms[stop] else null

    /** Calls at each station across [paths] in path and stop order (iOS `PassengerRouteGraph.stopsAt`). */
    fun stopsAt(paths: List<PaxRouteCachePath>): Map<Long, List<PaxRouteNode>> {
        val calls = LinkedHashMap<Long, MutableList<PaxRouteNode>>()
        paths.forEachIndexed { index, path ->
            val direction = if (path.searched.direction == PaxJourneyDirection.OUTBOUND) 1 else -1
            path.searched.stations.forEachIndexed { stop, station ->
                calls.getOrPut(station) { ArrayList() }
                    .add(PaxRouteNode(line = index, stop = stop, direction = direction))
            }
        }
        return calls
    }

    /**
     * Derives the route graph of [world] at [at] (default `world.now`), or each
     * line at [lineTime] when given (iOS `PassengerRouteGraph.init(world:at:lineTime:)`).
     */
    fun buildGraph(
        world: PaxRouteWorldSnapshot,
        at: GameTime? = null,
        lineTime: ((PaxRouteLineInfo) -> GameTime)? = null,
    ): PaxRouteCacheGraph {
        val included = ArrayList<PaxRouteCachePath>()
        val calls = LinkedHashMap<Long, MutableList<PaxRouteNode>>()

        fun add(path: PaxRouteCachePath) {
            val index = included.size
            included.add(path)
            val direction = if (path.searched.direction == PaxJourneyDirection.OUTBOUND) 1 else -1
            path.searched.stations.forEachIndexed { stop, station ->
                calls.getOrPut(station) { ArrayList() }
                    .add(PaxRouteNode(line = index, stop = stop, direction = direction))
            }
        }

        for (line in world.lines) {
            if (line.isFreight) continue
            val queryTime = lineTime?.invoke(line) ?: at ?: world.now
            val level = world.serviceLevel(line, queryTime) ?: continue
            val journeys = List(line.serviceCount) { service -> line.serviceJourney(service) }
            for (service in 0..<line.serviceCount) {
                val pattern: Long? = if (service == 0) null else (service - 1).toLong()
                fun platforms(stops: List<Int>, direction: PaxJourneyDirection): List<PlatTransferPlatform?> =
                    stops.map { stop -> line.designatedPlatform(service, direction, stop) }

                val headway = line.serviceHeadway(service, level) ?: continue
                val journey = journeys[service] ?: continue
                val trainCapacity = line.assignedMaxCapacity(service)
                    ?: line.anyTrainMaxCapacity
                    ?: PassengerCrowdingEngine.DEFAULT_TRAIN_CAPACITY
                val dailyCapacity = PassengerCrowdingEngine.dailyCapacity(
                    window = line.window,
                    day = world.serviceDay,
                    capacity = trainCapacity,
                ) { lvl -> line.serviceHeadway(service, lvl) }

                if (line.isRing && line.hasRuns) {
                    val count = line.stops.size
                    for (direction in listOf(PaxRouteRingDirection.INNER, PaxRouteRingDirection.OUTER)) {
                        val lap = if (direction == PaxRouteRingDirection.INNER) journey else line.outerRingJourney(service)
                        if (lap == null || lap.legSeconds.size != count) continue
                        val seconds = lap.legSeconds
                        val way = if (direction == PaxRouteRingDirection.INNER) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
                        val step = if (direction == PaxRouteRingDirection.INNER) 1 else count - 1
                        fun stations(from: Int, legs: Int): List<Long> =
                            (0..legs).map { offset -> line.stops[(from + offset * step) % count] }
                        fun legSeconds(from: Int, legs: Int): List<Long> =
                            (0..<legs).map { offset -> seconds[(from + offset) % count] }
                        fun stops(from: Int, legs: Int): List<Int> =
                            (0..legs).map { offset -> (from + offset * step) % count }

                        val (laps, arcs) = line.ringRunPaths(direction)
                        for (start in laps) {
                            val path = PaxRouteCachePath(
                                searched = PaxRouteCacheSearchedPath(
                                    line = line.id,
                                    pattern = null,
                                    direction = way,
                                    stations = stations(from = start, legs = count),
                                    runSeconds = legSeconds(from = line.ringPlace(start, direction), legs = count),
                                    headway = headway,
                                    isRing = true,
                                    dwellSeconds = lap.dwellSeconds,
                                ),
                                dailyCapacity = dailyCapacity,
                            )
                            add(pathWithPlatforms(path, platforms(stops(from = start, legs = count), way)))
                        }
                        for (arc in arcs) {
                            val first = if (direction == PaxRouteRingDirection.INNER) arc.start else (count - arc.start) % count
                            val path = PaxRouteCachePath(
                                searched = PaxRouteCacheSearchedPath(
                                    line = line.id,
                                    pattern = null,
                                    direction = way,
                                    stations = stations(from = first, legs = arc.legs),
                                    runSeconds = legSeconds(from = arc.start, legs = arc.legs),
                                    headway = headway,
                                    isRing = false,
                                    dwellSeconds = lap.dwellSeconds,
                                ),
                                dailyCapacity = dailyCapacity,
                            )
                            add(pathWithPlatforms(path, platforms(stops(from = first, legs = arc.legs), way)))
                        }
                    }
                } else if (line.isRing) {
                    for (direction in listOf(PaxRouteRingDirection.INNER, PaxRouteRingDirection.OUTER)) {
                        if (!line.ringWayRuns(direction)) continue
                        val lap = if (direction == PaxRouteRingDirection.INNER) journey else line.outerRingJourney(service)
                            ?: continue
                        val ringStops = line.ringCalls(direction)
                        val way = if (direction == PaxRouteRingDirection.INNER) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND
                        val path = PaxRouteCachePath(
                            searched = PaxRouteCacheSearchedPath(
                                line = line.id,
                                pattern = null,
                                direction = way,
                                stations = ringStops.map { line.stops[it] },
                                runSeconds = lap.legSeconds,
                                headway = headway,
                                isRing = true,
                                dwellSeconds = lap.dwellSeconds,
                            ),
                            dailyCapacity = dailyCapacity,
                        )
                        add(pathWithPlatforms(path, platforms(ringStops, way)))
                    }
                } else if (line.hasRuns) {
                    val count = line.stops.size
                    val out = journey.legSeconds.take(count - 1)
                    val back = journey.legSeconds.takeLast(count - 1)
                    if (out.size != count - 1 || back.size != count - 1) continue
                    for (stretch in line.runStretchCalls(true)) {
                        val runSeconds = stretch.zipWithNext { a, b ->
                            var sum = 0L
                            for (i in a..<b) sum = Math.addExact(sum, out[i])
                            sum
                        }
                        val path = PaxRouteCachePath(
                            searched = PaxRouteCacheSearchedPath(
                                line = line.id,
                                pattern = null,
                                direction = PaxJourneyDirection.OUTBOUND,
                                stations = stretch.map { line.stops[it] },
                                runSeconds = runSeconds,
                                headway = headway,
                                isRing = false,
                                dwellSeconds = journey.dwellSeconds,
                            ),
                            dailyCapacity = dailyCapacity,
                        )
                        add(pathWithPlatforms(path, platforms(stretch, PaxJourneyDirection.OUTBOUND)))
                    }
                    for (stretch in line.runStretchCalls(false)) {
                        val going = stretch.asReversed()
                        val runSeconds = going.zipWithNext { a, b ->
                            var sum = 0L
                            for (i in (count - 1 - a)..<(count - 1 - b)) sum = Math.addExact(sum, back[i])
                            sum
                        }
                        val path = PaxRouteCachePath(
                            searched = PaxRouteCacheSearchedPath(
                                line = line.id,
                                pattern = null,
                                direction = PaxJourneyDirection.INBOUND,
                                stations = going.map { line.stops[it] },
                                runSeconds = runSeconds,
                                headway = headway,
                                isRing = false,
                                dwellSeconds = journey.dwellSeconds,
                            ),
                            dailyCapacity = dailyCapacity,
                        )
                        add(pathWithPlatforms(path, platforms(going, PaxJourneyDirection.INBOUND)))
                    }
                } else {
                    val callIndices = line.callsOfService(service)
                    val half = callIndices.size - 1
                    val forward = PaxRouteCachePath(
                        searched = PaxRouteCacheSearchedPath(
                            line = line.id,
                            pattern = pattern,
                            direction = PaxJourneyDirection.OUTBOUND,
                            stations = callIndices.map { line.stops[it] },
                            runSeconds = journey.legSeconds.take(half),
                            headway = headway,
                            isRing = false,
                            dwellSeconds = journey.dwellSeconds,
                        ),
                        dailyCapacity = dailyCapacity,
                    )
                    val reversedCalls = callIndices.asReversed()
                    val backward = PaxRouteCachePath(
                        searched = PaxRouteCacheSearchedPath(
                            line = line.id,
                            pattern = pattern,
                            direction = PaxJourneyDirection.INBOUND,
                            stations = reversedCalls.map { line.stops[it] },
                            runSeconds = journey.legSeconds.takeLast(half),
                            headway = headway,
                            isRing = false,
                            dwellSeconds = journey.dwellSeconds,
                        ),
                        dailyCapacity = dailyCapacity,
                    )
                    add(pathWithPlatforms(forward, platforms(callIndices, PaxJourneyDirection.OUTBOUND)))
                    add(pathWithPlatforms(backward, platforms(reversedCalls, PaxJourneyDirection.INBOUND)))
                }
            }
        }

        val served = world.stations.filter { it.id in calls }.sortedBy { it.id }
        val closed = served.filter { !it.allowsService }.map { it.id }.toSet()
        val open = served.filter { it.allowsService }
        val walks = LinkedHashMap<Long, List<PaxRouteCacheWalk>>()
        for (from in open) {
            val fromWalks = ArrayList<PaxRouteCacheWalk>()
            for (to in open) {
                if (to.id == from.id) continue
                val walk = PaxRouteTransferRules.walk(
                    from = from.point,
                    to = to.point,
                    station = to.id,
                    linked = world.areLinkedForTransfer(from.id, to.id),
                )
                if (walk != null) fromWalks.add(walk)
            }
            if (fromWalks.isNotEmpty()) walks[from.id] = fromWalks
        }

        val changes = LinkedHashMap<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>()
        val unknown = PlatTransferChange(PlatTransferKind.UNSPECIFIED)
        for (nodes in calls.values) {
            val named = nodes.mapNotNull { node ->
                platformAt(included[node.line], node.stop)?.let { platform ->
                    included[node.line].searched.line to platform
                }
            }
            for ((lineA, a) in named) {
                for ((lineB, b) in named) {
                    if (lineA == lineB) continue
                    val pair = a to b
                    if (pair in changes) continue
                    changes[pair] = world.platformChange(a, b) ?: unknown
                }
            }
        }

        return PaxRouteCacheGraph(
            paths = included,
            walks = walks,
            closed = closed,
            platformChanges = changes,
        )
    }

    /**
     * The cheapest route from [origin] to [destination] on [graph] with the
     * rides in [banning] banned (iOS `PassengerRouteGraph.shortest(from:to:banning:)`).
     */
    fun shortest(
        graph: PaxRouteCacheGraph,
        origin: Long,
        destination: Long,
        banning: Set<PaxRouteRideEdge> = emptySet(),
    ): Pair<PaxRoute, List<PaxRouteRideEdge>>? {
        val moves = PaxRouteMoves(graph)
        val from = moves.slotOf[origin] ?: return null
        val to = moves.slotOf[destination] ?: return null
        val bannedCalls = banning.mapNotNull { edge -> callLeftBy(edge, graph, moves) }
        val search = PaxRouteSearch(moves)
        search.restart(from, banned = bannedCalls)
        val way = search.way(to) ?: return null
        val route = moves.route(way)
        val edges = moves.rides(way).map { call ->
            val pathIndex = moves.path[call]
            val stop = moves.stop(call)
            val direction = if (graph.paths[pathIndex].searched.direction == PaxJourneyDirection.OUTBOUND) 1 else -1
            PaxRouteRideEdge(line = pathIndex, from = stop, to = stop + 1, direction = direction)
        }
        return route to edges
    }

    private fun callLeftBy(edge: PaxRouteRideEdge, graph: PaxRouteCacheGraph, moves: PaxRouteMoves): Int? {
        if (edge.line !in graph.paths.indices) return null
        if (edge.to != edge.from + 1) return null
        val path = graph.paths[edge.line].searched
        if (edge.from < 0 || edge.to !in path.stations.indices) return null
        val expectedDir = if (path.direction == PaxJourneyDirection.OUTBOUND) 1 else -1
        if (edge.direction != expectedDir) return null
        return moves.firstCall[edge.line] + edge.from
    }

    /**
     * The walk from [origin] to [destination], or `null` for the same station,
     * an unknown station, or one too far away and not linked (iOS `GameWorld.walkingTransfer(from:to:)`).
     */
    fun walkingTransfer(
        stations: Map<Long, CatalogPlanPoint>,
        origin: Long,
        destination: Long,
        linked: Boolean = false,
    ): PaxRouteCacheWalk? {
        if (origin == destination) return null
        val from = stations[origin] ?: return null
        val to = stations[destination] ?: return null
        return PaxRouteTransferRules.walk(from = from, to = to, station = destination, linked = linked)
    }

    fun walkingTransfer(world: PaxRouteWorldSnapshot, origin: Long, destination: Long): PaxRouteCacheWalk? {
        if (origin == destination) return null
        val from = world.stations.firstOrNull { it.id == origin } ?: return null
        val to = world.stations.firstOrNull { it.id == destination } ?: return null
        return PaxRouteTransferRules.walk(
            from = from.point,
            to = to.point,
            station = destination,
            linked = world.areLinkedForTransfer(origin, destination),
        )
    }

    /**
     * Whether a journey may go on from [previous] to [next]: from the same
     * station, or by a walking transfer (iOS `GameWorld.connects(_:to:)`).
     */
    fun connects(
        stations: Map<Long, CatalogPlanPoint>,
        previous: PaxJourneyLeg,
        next: PaxJourneyLeg,
        areLinkedForTransfer: (Long, Long) -> Boolean = { _, _ -> false },
    ): Boolean = previous.to == next.from ||
        walkingTransfer(stations, previous.to, next.from, linked = areLinkedForTransfer(previous.to, next.from)) != null

    /**
     * Up to [limit] (at most 3) distinct routes from [origin] to [destination],
     * sorted by [PassengerRouteSearchEngine.routeOrder] (iOS `GameWorld.passengerRoutes`).
     */
    fun passengerRoutes(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        limit: Int = PaxRouteTransferRules.MAXIMUM_ROUTE_LIMIT,
        choicesOnly: Boolean = false,
        searches: PaxRouteSearches,
    ): List<PaxRoute> {
        if (origin == destination || origin !in stationIds || destination !in stationIds || limit <= 0) {
            return emptyList()
        }
        return searches.routes(
            origin = origin,
            destination = destination,
            limit = minOf(limit, PaxRouteTransferRules.MAXIMUM_ROUTE_LIMIT),
            choicesOnly = choicesOnly,
        ).sortedWith(PassengerRouteSearchEngine.routeOrder)
    }

    fun passengerRoutes(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        limit: Int = PaxRouteTransferRules.MAXIMUM_ROUTE_LIMIT,
        graph: PaxRouteCacheGraph,
    ): List<PaxRoute> {
        if (origin == destination || origin !in stationIds || destination !in stationIds || limit <= 0) {
            return emptyList()
        }
        return passengerRoutes(stationIds, origin, destination, limit = limit, choicesOnly = false, searches = PaxRouteSearches(graph))
    }

    /**
     * Usable route choices from [origin] to [destination] with inverse-cost
     * weights (iOS `GameWorld.passengerRouteChoices`).
     */
    fun passengerRouteChoices(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        searches: PaxRouteSearches,
    ): List<PaxRouteChoice> {
        val routes = passengerRoutes(
            stationIds = stationIds,
            origin = origin,
            destination = destination,
            limit = PaxRouteTransferRules.MAXIMUM_ROUTE_LIMIT,
            choicesOnly = true,
            searches = searches,
        )
        val fastest = routes.firstOrNull()?.totalMinutes ?: return emptyList()
        val allowance = PaxRouteChoice.allowance(fastest)
        return routes
            .filter { route -> Math.subtractExact(route.totalMinutes, fastest) <= allowance && route.legs.size <= PaxRouteTransferRules.MAXIMUM_CHOICE_LEGS }
            .map { route ->
                PaxRouteChoice(
                    route = route,
                    weight = maxOf(1L, PaxRouteTransferRules.CHOICE_WEIGHT_SCALE / maxOf(1L, route.totalMinutes)),
                )
            }
    }

    fun passengerRouteChoices(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        graph: PaxRouteCacheGraph,
    ): List<PaxRouteChoice> = passengerRouteChoices(stationIds, origin, destination, PaxRouteSearches(graph))

    /**
     * Whether [origin] can reach [destination] in [passengerRouteChoices]
     * (iOS `GameWorld.hasPassengerRouteChoice`).
     */
    fun hasPassengerRouteChoice(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        searches: PaxRouteSearches,
    ): Boolean {
        if (origin == destination || origin !in stationIds || destination !in stationIds) return false
        val first = searches.route(origin, destination) ?: return false
        return (first.legs.isNotEmpty() && first.legs.size <= PaxRouteTransferRules.MAXIMUM_CHOICE_LEGS) ||
            passengerRouteChoices(stationIds, origin, destination, searches).isNotEmpty()
    }

    /**
     * Splits one day's OD demand [count] among the usable route options
     * (iOS `GameWorld.passengerRouteAllocations`).
     */
    fun passengerRouteAllocations(
        stationIds: Set<Long>,
        origin: Long,
        destination: Long,
        count: Long,
        graph: PaxRouteCacheGraph,
    ): List<PaxRouteAllocation> {
        if (count !in 1L..StationDemand.MAXIMUM_DAILY_TRIPS) return emptyList()
        val choices = passengerRouteChoices(stationIds, origin, destination, graph)
        val shares = CivicRidersEngine.apportion(count, choices.map { it.weight })
        return choices.zip(shares) { choice, share -> PaxRouteAllocation(route = choice.route, count = share) }
    }
}
