package io.github.a91453.railwaygame

/*
 * Decision 2192 (Android port of decisions 61, 202, 228, 291, 687, 703, 740,
 * 878, 1038, 1066, 1199, 1304, 1322, 1394 and 1404): physical directed leg
 * route preferences, platform lists (up to 4 platforms), lane-aware preference
 * lookup, LCS stop remapping on edits, keep-left tie detour crossover rules,
 * joining preferred walks, scheduled-traffic corridor overlap & caching, and
 * strict save JSON coding — a 1:1 port of
 * `Sources/GameCore/Railway/LineRoutePreference.swift`.
 *
 * Pure values, whole numbers only: all new types are nested inside
 * [LineRoutePreferenceEngine] to guarantee zero top-level symbol collisions.
 * GameCore remains the sole authority for a running game; change iOS first
 * (tests lock the Swift source).
 */

/** Physical route preference, lane matching, and corridor rules (`LineRoutePreference.swift`). */
internal object LineRoutePreferenceEngine {
    /** Maximum alternate platforms after the primary platform: 4 in all (`LineRoutePreference.maximumAlternates`). */
    const val MAXIMUM_ALTERNATES: Int = 3

    /**
     * Minimum allowance for a detour to a chosen platform when crossover counts
     * tie (decision 1394): 500 m (`GameWorld.keepLeftTieDetourFloor`).
     */
    const val KEEP_LEFT_TIE_DETOUR_FLOOR: Long = 500L * WorldCoordinate.UNITS_PER_METRE

    /** Key of a service's unique preference slot: directed leg + lane (decision 1304). */
    data class Leg(
        val from: Int,
        val to: Int,
        val lane: LineRunsEngine.RunLane?,
    )

    /**
     * A preferred physical path and destination platform (with optional
     * alternates and lane) for one directed leg (`LineRoutePreference`).
     */
    data class LineRoutePreference(
        val from: Int,
        val to: Int,
        val tracks: List<TrackTraversal> = emptyList(),
        val platform: TrackPlatform,
        val alternates: List<TrackPlatform> = emptyList(),
        val lane: LineRunsEngine.RunLane? = null,
    ) : MultiRegionEncodable {
        /** Unique preference key (`LineRoutePreference.leg`). */
        val leg: Leg get() = Leg(from = from, to = to, lane = lane)

        /** Same leg and lane to [platform] alone, automatic path (`LineRoutePreference.toPlatformAlone(_:)`). */
        fun toPlatformAlone(platform: TrackPlatform): LineRoutePreference =
            LineRoutePreference(from = from, to = to, platform = platform, lane = lane)

        /** `[platform] + alternates` when [alternates] is non-empty, else `null` (`LineRoutePreference.platformList`). */
        val platformList: List<TrackPlatform>?
            get() = if (alternates.isEmpty()) null else listOf(platform) + alternates

        /** Decision 740 validity of [alternates] (`LineRoutePreference.hasValidAlternates`). */
        val hasValidAlternates: Boolean
            get() = alternates.size <= MAXIMUM_ALTERNATES &&
                alternates.all {
                    it.station == platform.station &&
                        it != platform &&
                        it.start >= 0L &&
                        it.end > it.start &&
                        (it.edge.networkNumber ?: 0L) >= 1L
                } &&
                alternates.toSet().size == alternates.size

        /** Same leg and walk, updated to [platform] (`LineRoutePreference.onPlatform(_:)`). */
        fun onPlatform(platform: TrackPlatform): LineRoutePreference =
            LineRoutePreference(from = from, to = to, tracks = tracks, platform = platform, alternates = alternates, lane = lane)

        /** Replaces [old] with [new] in [platform] and [alternates] (`LineRoutePreference.replacing(_:with:)`). */
        fun replacing(old: TrackPlatform, new: TrackPlatform): LineRoutePreference =
            LineRoutePreference(
                from = from,
                to = to,
                tracks = tracks,
                platform = if (platform == old) new else platform,
                alternates = alternates.map { if (it == old) new else it },
                lane = lane,
            )

        /** Same platforms, walk and lane for leg `[from] -> [to]` (`LineRoutePreference.between(_:_:)`). */
        fun between(from: Int, to: Int): LineRoutePreference =
            LineRoutePreference(from = from, to = to, tracks = tracks, platform = platform, alternates = alternates, lane = lane)

        /** Converts to decision 2153's [EmptyRunPlatRoutePreference]. */
        fun toEmptyRunPlat(): EmptyRunPlatRoutePreference = EmptyRunPlatRoutePreference(
            from = from,
            to = to,
            tracks = tracks.map { it.toInterlocking() },
            platform = platform.toEmptyRunPlat(),
            alternates = alternates.map { it.toEmptyRunPlat() },
            lane = lane?.toEmptyRunPlat(),
        )

        /** Encodes with Swift's exact omissions (`LineRoutePreference.encode(to:)`). */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "from" to MultiRegionJson.number(from.toLong()),
            "to" to MultiRegionJson.number(to.toLong()),
            "tracks" to JsonValue.Array(
                tracks.map { traversal ->
                    MultiRegionJson.obj(
                        "edge" to MultiRegionJson.number(traversal.edge.networkNumber!!),
                        "forward" to JsonValue.Bool(traversal.direction == TrackEdgeDirection.FORWARD),
                    )
                },
            ),
            "platform" to platform.toJson(),
            "alternates" to if (alternates.isNotEmpty()) MultiRegionJson.array(alternates) else null,
            "lane" to lane?.toJson(),
        )

        companion object {
            fun fromEmptyRunPlat(pref: EmptyRunPlatRoutePreference): LineRoutePreference = LineRoutePreference(
                from = pref.from,
                to = pref.to,
                tracks = pref.tracks.map { TrackTraversal.fromInterlocking(it) },
                platform = TrackPlatform.fromEmptyRunPlat(pref.platform),
                alternates = pref.alternates.map { TrackPlatform.fromEmptyRunPlat(it) },
                lane = pref.lane?.let { LineRunsEngine.RunLane.fromEmptyRunPlat(it) },
            )

            /** Decodes with Swift's exact `contains` (alternates) vs `decodeIfPresent` (lane) rules. */
            fun fromJson(json: JsonValue): LineRoutePreference {
                val container = MultiRegionJsonObject(json)
                val tracks = container.list("tracks") { item ->
                    val obj = MultiRegionJsonObject(item)
                    val edge = obj.long("edge")
                    if (edge < 1L) throw MultiRegionDecodingException("Track IDs start at 1.")
                    val forward = obj.bool("forward")
                    TrackTraversal(
                        edge = TrackEdgeID.edge(edge),
                        direction = if (forward) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD,
                    )
                }
                val from = container.int("from")
                val to = container.int("to")
                val platform = TrackPlatform.fromJson(container.value("platform"))
                val alternates = if ("alternates" in container.keys) {
                    container.list("alternates", TrackPlatform::fromJson)
                } else {
                    emptyList()
                }
                val lane = container.optional("lane")?.let { MultiRegionJson.asEnum<LineRunsEngine.RunLane>(it) }
                val pref = LineRoutePreference(
                    from = from,
                    to = to,
                    tracks = tracks,
                    platform = platform,
                    alternates = alternates,
                    lane = lane,
                )
                if (from < 0 || to < 0 || from == to || platform.start < 0L || platform.end <= platform.start ||
                    (tracks.isNotEmpty() && tracks.last().edge != platform.edge)
                ) {
                    throw MultiRegionDecodingException(
                        "A preference needs distinct nonnegative calls and a platform on its last track.",
                    )
                }
                if (!pref.hasValidAlternates) {
                    throw MultiRegionDecodingException(
                        "A preference's other platforms are at most three of its platform's station, each once.",
                    )
                }
                return pref
            }

            fun fromJson(text: String): LineRoutePreference = fromJson(MultiRegionJson.parse(text))
        }
    }

    /**
     * Decision 1304: preference for directed leg `[from] -> [to]` taking a lazy
     * [lanedBy] provider, invoked ONLY when the leg has a laned preference
     * (`Sequence.preference(from:to:lanedBy:)`).
     */
    fun preference(
        routes: Iterable<LineRoutePreference>,
        from: Int,
        to: Int,
        lanedBy: () -> LineRunsEngine.RunLane?,
    ): LineRoutePreference? {
        var shared: LineRoutePreference? = null
        var laned = false
        for (route in routes) {
            if (route.from == from && route.to == to) {
                if (route.lane != null) {
                    laned = true
                } else if (shared == null) {
                    shared = route
                }
            }
        }
        if (!laned) return shared
        val lane = lanedBy() ?: return shared
        return routes.firstOrNull { it.from == from && it.to == to && it.lane == lane } ?: shared
    }

    /** Eager-lane overload (`Sequence.preference(from:to:lane:)`). */
    fun preference(
        routes: Iterable<LineRoutePreference>,
        from: Int,
        to: Int,
        lane: LineRunsEngine.RunLane? = null,
    ): LineRoutePreference? {
        if (lane == null) {
            return routes.firstOrNull { it.from == from && it.to == to && it.lane == null }
        }
        return preference(routes, from, to) { lane }
    }

    /**
     * LCS stop-index remapping when editing a line's stops (`ServiceLine.stopIndices(from:to:)`,
     * decision 291).
     */
    fun stopIndices(from: List<StationID>, to: List<StationID>): List<Int?> {
        val m = from.size
        val n = to.size
        val kept = Array(m + 1) { IntArray(n + 1) }
        for (i in m - 1 downTo 0) {
            for (j in n - 1 downTo 0) {
                kept[i][j] = if (from[i] == to[j]) {
                    kept[i + 1][j + 1] + 1
                } else {
                    maxOf(kept[i + 1][j], kept[i][j + 1])
                }
            }
        }
        val moved = arrayOfNulls<Int>(m)
        val taken = HashSet<Int>()
        var i = 0
        var j = 0
        while (i < m && j < n) {
            if (from[i] == to[j]) {
                moved[i] = j
                taken += j
                i += 1
                j += 1
            } else if (kept[i + 1][j] >= kept[i][j + 1]) {
                i += 1
            } else {
                j += 1
            }
        }
        for (idx in 0 until m) {
            if (moved[idx] == null && from.count { it == from[idx] } == 1) {
                val at = to.indices.filter { to[it] == from[idx] }
                if (at.size == 1 && at[0] !in taken) {
                    moved[idx] = at[0]
                }
            }
        }
        return moved.toList()
    }

    /** Pattern slice read by [LineRoutePreferenceEngine]. */
    data class PatternSnapshot(
        val calls: List<Int>,
        val routePreferences: List<LineRoutePreference> = emptyList(),
        val trains: List<TrainID> = emptyList(),
    )

    /** One stream of trains on a line (`DispatchStream`). */
    data class DispatchStream(
        val service: Int,
        val direction: EmptyRunPlatRingDirection? = null,
    )

    /** Service line snapshot read by [LineRoutePreferenceEngine] (`ServiceLine`). */
    data class ServiceLineSnapshot(
        val id: Long,
        val stops: List<StationID>,
        val isRing: Boolean = false,
        val routePreferences: List<LineRoutePreference> = emptyList(),
        val trains: List<TrainID> = emptyList(),
        val patterns: List<PatternSnapshot> = emptyList(),
        val runs: List<LineRunsEngine.LineRun> = emptyList(),
        val runDays: List<Long?> = List(runs.size) { null },
        val runHours: LineRunsEngine.LineRunHours? = null,
    ) {
        val serviceCount: Int get() = 1 + patterns.size

        val hasRuns: Boolean get() = runs.isNotEmpty()

        fun routesOfService(service: Int): List<LineRoutePreference> =
            if (service == 0) routePreferences else patterns[service - 1].routePreferences

        fun service(pattern: Int?): Int? = when {
            pattern == null -> 0
            pattern in patterns.indices -> pattern + 1
            else -> null
        }

        fun callsOfService(service: Int): List<Int> =
            if (service == 0) stops.indices.toList() else patterns[service - 1].calls

        fun trainsOfService(service: Int): List<TrainID> =
            if (service == 0) trains else patterns[service - 1].trains

        fun ringTrains(direction: EmptyRunPlatRingDirection): List<TrainID> =
            trains.indices
                .filter { (it % 2 == 0) == (direction == EmptyRunPlatRingDirection.INNER) }
                .map { trains[it] }

        val dispatchStreams: List<DispatchStream>
            get() = if (isRing) {
                EmptyRunPlatRingDirection.entries.map { DispatchStream(0, it) }
            } else {
                (0 until serviceCount).map { DispatchStream(it, null) }
            }

        fun trainsOf(stream: DispatchStream): List<TrainID> =
            stream.direction?.let(::ringTrains) ?: trainsOfService(stream.service)

        fun dispatchStream(of: TrainID): DispatchStream? =
            dispatchStreams.firstOrNull { of in trainsOf(it) }

        fun ringCalls(direction: EmptyRunPlatRingDirection, from: Int = 0): List<Int> = when (direction) {
            EmptyRunPlatRingDirection.INNER ->
                (from until stops.size).toList() + (0 until from).toList() + listOf(from)
            EmptyRunPlatRingDirection.OUTER ->
                (from downTo 0).toList() + (stops.size - 1 downTo from + 1).toList() + listOf(from)
        }

        fun ringCallsToFirst(direction: EmptyRunPlatRingDirection, from: Int): List<Int> {
            if (from <= 0) return ringCalls(direction)
            val toFirst = when (direction) {
                EmptyRunPlatRingDirection.INNER -> (from until stops.size).toList()
                EmptyRunPlatRingDirection.OUTER -> (from downTo 1).toList()
            }
            return toFirst + ringCalls(direction)
        }

        /** Ordered stop indices including return calls (`ServiceLine.routeOrder(service:direction:)`). */
        fun routeOrder(service: Int, direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER): List<Int> {
            if (isRing) return ringCalls(direction)
            val calls = callsOfService(service)
            return calls + calls.dropLast(1).asReversed()
        }

        /** Whether all route preferences across base and patterns are valid (`ServiceLine.validRoutePreferences`). */
        val validRoutePreferences: Boolean
            get() {
                if (!isStopList(stops)) return false
                for (service in 0 until serviceCount) {
                    if (service > 0 && !isCallList(patterns[service - 1].calls, stops.size)) return false
                    val order = routeOrder(service)
                    val keys = HashSet<Leg>()
                    for (route in routesOfService(service)) {
                        if (!isValidRoute(route, order)) return false
                        if (service != 0 && route.lane != null) return false
                        if (!keys.add(route.leg)) return false
                    }
                }
                return true
            }

        /** Remaps [routes] of [service] using [moved] (`ServiceLine.movedRoutes(_:service:by:)`). */
        fun movedRoutes(routes: List<LineRoutePreference>, service: Int, by: List<Int?>): List<LineRoutePreference> {
            val order = routeOrder(service)
            return routes.mapNotNull { route ->
                if (route.from !in by.indices || route.to !in by.indices) return@mapNotNull null
                val newFrom = by[route.from] ?: return@mapNotNull null
                val newTo = by[route.to] ?: return@mapNotNull null
                val kept = route.between(newFrom, newTo)
                if (isValidRoute(kept, order)) kept else null
            }
        }

        /** Whether [route] fits [order] (adjacent or express-run leg) (`ServiceLine.isValidRoute(_:order:)`). */
        fun isValidRoute(route: LineRoutePreference, order: List<Int>): Boolean {
            var adjacent = false
            for (i in 0 until order.size - 1) {
                val a = order[i]
                val b = order[i + 1]
                if ((a == route.from && b == route.to) || (isRing && b == route.from && a == route.to)) {
                    adjacent = true
                    break
                }
            }
            val runLeg = !adjacent && hasRuns && runs.any { run ->
                val c = run.calls(stops.size)
                (0 until c.size - 1).any { idx -> c[idx] == route.from && c[idx + 1] == route.to }
            }
            return route.from >= 0 &&
                route.to >= 0 &&
                route.from != route.to &&
                route.from in stops.indices &&
                route.to in stops.indices &&
                route.platform.station == stops[route.to].rawValue &&
                (route.platform.edge.networkNumber ?: 0L) >= 1L &&
                route.tracks.all { (it.edge.networkNumber ?: 0L) >= 1L } &&
                route.platform.start >= 0L &&
                route.platform.end > route.platform.start &&
                (route.tracks.isEmpty() || route.tracks.last().edge == route.platform.edge) &&
                route.hasValidAlternates &&
                (adjacent || runLeg)
        }

        fun toRunsSnapshot(): LineRunsEngine.ServiceLineSnapshot = LineRunsEngine.ServiceLineSnapshot(
            id = id,
            stops = stops,
            isRing = isRing,
            patternCount = patterns.size,
            trains = trains,
            routePreferences = routePreferences,
            runs = runs,
            runDays = runDays,
            runHours = runHours,
        )

        fun toTrainLineIndexLine(): TrainLineIndexLine = TrainLineIndexLine(
            id = id,
            trains = trains.map { it.rawValue },
            patternTrains = patterns.map { p -> p.trains.map { it.rawValue } },
            isRing = isRing,
        )
    }

    /** Edge end tangent and allowed exits at a node (`TrackNodeEnd`). */
    data class NodeEnd(
        val edge: TrackEdgeID,
        val direction: WorldCoordPlanVector,
        val exits: List<TrackEdgeID>,
    )

    /** Track node with derived edge ends (`TrackNode`). */
    data class Node(
        val id: TrackNodeID,
        val ends: List<NodeEnd>,
    ) {
        fun end(of: TrackEdgeID): NodeEnd? = ends.firstOrNull { it.edge == of }
    }

    /** Track edge (`TrackEdge`). */
    data class Edge(
        val id: TrackEdgeID,
        val from: TrackNodeID,
        val to: TrackNodeID,
        val length: Long,
    ) {
        fun endNode(direction: TrackEdgeDirection): TrackNodeID =
            if (direction == TrackEdgeDirection.FORWARD) to else from

        fun traversalLeaving(node: TrackNodeID): TrackTraversal? = when (node) {
            from -> TrackTraversal(id, TrackEdgeDirection.FORWARD)
            to -> TrackTraversal(id, TrackEdgeDirection.BACKWARD)
            else -> null
        }
    }

    /** Network snapshot read by [LineRoutePreferenceEngine] (`RailwayNetwork`). */
    data class NetworkSnapshot(
        val nodes: List<Node>,
        val edges: List<Edge>,
        val platforms: List<TrackPlatform>,
    ) {
        private val nodesById: Map<TrackNodeID, Node> = nodes.associateBy { it.id }
        private val edgesById: Map<TrackEdgeID, Edge> = edges.associateBy { it.id }
        private val platformSet: Set<TrackPlatform> = platforms.toSet()

        fun node(id: TrackNodeID): Node? = nodesById[id]

        fun edge(id: TrackEdgeID): Edge? = edgesById[id]

        fun hasPlatform(platform: TrackPlatform): Boolean = platform in platformSet

        fun platformsOf(station: StationID): List<TrackPlatform> =
            platforms.filter { it.station == station.rawValue }.sorted()

        fun isOnNetwork(traversal: TrackTraversal, offset: Long): Boolean {
            val edge = edge(traversal.edge) ?: return false
            return offset in 0L..edge.length
        }

        fun transitionsAfter(traversal: TrackTraversal): List<TrackTraversal> {
            val edge = edge(traversal.edge) ?: return emptyList()
            val node = node(edge.endNode(traversal.direction)) ?: return emptyList()
            val end = node.end(traversal.edge) ?: return emptyList()
            return end.exits.mapNotNull { exit ->
                val nextEdge = edge(exit) ?: return@mapNotNull null
                if (nextEdge.from == node.id) {
                    TrackTraversal(exit, TrackEdgeDirection.FORWARD)
                } else if (nextEdge.to == node.id) {
                    TrackTraversal(exit, TrackEdgeDirection.BACKWARD)
                } else {
                    null
                }
            }
        }

        fun berths(of: StationID, length: Long): List<EmptyRunPlatBerth> =
            platformsOf(of).flatMap { platform ->
                val edge = edge(platform.edge)
                if (platform.length < length || edge == null) {
                    emptyList()
                } else {
                    listOf(
                        EmptyRunPlatBerth(InterlockingTraversal(platform.edge.number, InterlockingDirection.FORWARD), platform.end),
                        EmptyRunPlatBerth(
                            InterlockingTraversal(platform.edge.number, InterlockingDirection.BACKWARD),
                            Math.subtractExact(edge.length, platform.start),
                        ),
                    )
                }
            }
    }

    /** Train snapshot read by [LineRoutePreferenceEngine] (`Train`). */
    data class TrainSnapshot(
        val id: TrainID,
        val length: Long = 0L,
        val placement: LineRunsEngine.TrainPlacement? = null,
        val timetable: List<ScheduledStop> = emptyList(),
        val travellingToStop: Int? = null,
    )

    /** Scheduled-traffic point (`GameWorld.TrafficPoint` subset read here). */
    data class TrafficPoint(
        val station: StationID,
        val stop: Int,
        val calls: Boolean,
        val berth: EmptyRunPlatBerth,
    )

    /** Scheduled-traffic service (`GameWorld.TrafficService`). */
    data class TrafficService(
        val train: TrainSnapshot,
        val points: List<TrafficPoint>,
    )

    /** Directed runs of a [TrafficService] (`GameWorld.TrafficRuns`). */
    data class TrafficRuns(
        val ranges: List<IntRange>,
        val first: List<Map<StationID, Int>>,
    )

    /** Pair of point indices matched across two services (`(ai, bi)`). */
    data class CommonPointPair(val ai: Int, val bi: Int)

    /** Cache key for corridor stretches per service (`TrafficCorridorKey`). */
    data class TrafficCorridorKey(
        val train: TrainID,
        val from: Int,
        val to: Int,
    )

    /** Cache key for physical corridor stretches across plans (`TrafficCorridorSpec`). */
    data class TrafficCorridorSpec(
        val fromBerth: EmptyRunPlatBerth,
        val reverses: Boolean,
        val toStation: StationID,
        val toBerth: EmptyRunPlatBerth,
        val length: Long,
        val preference: LineRoutePreference?,
    )

    /** Mutable corridor-caching slice of `GameWorld.TrafficPlan`. */
    class TrafficPlan(
        val services: List<TrafficService>,
        val corridors: HashMap<TrafficCorridorKey, List<TrackStretch>> = HashMap(),
        val corridorSpecs: HashMap<TrafficCorridorSpec, List<TrackStretch>> = HashMap(),
    )

    /** Mutable memo combining [TrainLineIndex] and [LineRunsEngine.PathMemo] (`GameWorld.PathMemo`). */
    class PathMemo {
        val trainLines: TrainLineIndex = TrainLineIndex()
        val runs: LineRunsEngine.PathMemo = LineRunsEngine.PathMemo()
    }

    /** Continuation from a passing place (`passingContinuation` result). */
    data class PassingContinuation(
        val start: LineRunsEngine.TrainPlacement,
        val path: EmptyRunPlatPath,
    )

    /** World snapshot read by [LineRoutePreferenceEngine]. */
    data class WorldSnapshot(
        val network: NetworkSnapshot,
        val lines: List<ServiceLineSnapshot> = emptyList(),
        val keepLeft: Boolean = false,
        val flexDispatch: Boolean = false,
        val audit: LineRunsEngine.AnswerAudit? = null,
    ) {
        fun line(id: Long): ServiceLineSnapshot? = lines.firstOrNull { it.id == id }

        fun assignedLine(of: TrainID): Long? =
            lines.firstOrNull { line ->
                of in line.trains || line.patterns.any { of in it.trains }
            }?.id

        fun toTrainLineIndexLines(): List<TrainLineIndexLine> = lines.map { it.toTrainLineIndexLine() }
    }

    /**
     * External shortest-path, placement, and traffic callbacks for [LineRoutePreferenceEngine].
     * `keepingLeft` is Swift's argument of that name: whether the way keeps to its side at all, left
     * in a world that keeps left, right to a station whose lines keep right.
     */
    interface RoutingOps {
        fun path(
            start: TrainPosition,
            toStation: StationID,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>? = null,
            keepingLeft: Boolean = false,
            memo: PathMemo,
        ): EmptyRunPlatPath?

        fun trafficPath(
            start: TrainPosition,
            toStation: StationID,
            length: Long,
            only: EmptyRunPlatBerth?,
            keepingLeft: Boolean,
        ): EmptyRunPlatPath?

        fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement

        fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath): LineRunsEngine.TrainPlacement

        fun isAtPassingPlace(train: TrainSnapshot): Boolean = false

        fun passingContinuation(from: LineRunsEngine.TrainPlacement, to: StationID): PassingContinuation? = null

        fun applyFollowAndFastestRun(
            train: TrainSnapshot,
            start: LineRunsEngine.TrainPlacement,
            path: EmptyRunPlatPath,
        ): TrainSnapshot = train.copy(placement = start)
    }

    /** Deterministic physical choices for a service leg (`GameWorld.lineRouteChoices`). */
    fun lineRouteChoices(
        world: WorldSnapshot,
        lineId: Long,
        from: Int,
        to: Int,
        pattern: Int? = null,
        ops: RoutingOps,
    ): List<LineRoutePreference> {
        val line = world.line(lineId) ?: return emptyList()
        val service = line.service(pattern) ?: return emptyList()
        if (from !in line.stops.indices || to !in line.stops.indices) return emptyList()
        val order = line.routeOrder(service)
        val adjacent = (0 until order.size - 1).any { i ->
            (order[i] == from && order[i + 1] == to) || (line.isRing && order[i + 1] == from && order[i] == to)
        }
        if (!adjacent) return emptyList()
        val choices = ArrayList<LineRoutePreference>()
        for (platform in world.network.platformsOf(line.stops[to])) {
            choices += LineRoutePreference(from = from, to = to, platform = platform)
            for (start in world.network.berths(line.stops[from], length = 0L)) {
                val position = TrainPosition.OnEdge(start.traversal, start.offset)
                val platformStation = StationID(platform.station)
                for (destination in world.network.berths(platformStation, length = 0L)) {
                    if (destination.traversal.edge != platform.edge.number) continue
                    val edge = world.network.edge(platform.edge) ?: continue
                    val expectedOffset = if (destination.traversal.direction == InterlockingDirection.FORWARD) {
                        platform.end
                    } else {
                        Math.subtractExact(edge.length, platform.start)
                    }
                    if (destination.offset != expectedOffset) continue
                    val found = ops.trafficPath(position, platformStation, 0L, only = destination, keepingLeft = false)
                        ?: continue
                    val walk = listOf(TrackTraversal.fromInterlocking(start.traversal)) +
                        found.traversals.map { TrackTraversal.fromInterlocking(it) }
                    val choice = LineRoutePreference(from = from, to = to, tracks = walk, platform = platform)
                    if (choice !in choices) choices += choice
                }
            }
        }
        return choices
    }

    /** Resolves exact walk or platform-only preferred path (`GameWorld.preferredPath(from:preference:length:memo:)`). */
    fun preferredPath(
        world: WorldSnapshot,
        start: TrainPosition,
        preference: LineRoutePreference,
        length: Long,
        memo: PathMemo = PathMemo(),
        ops: RoutingOps,
    ): EmptyRunPlatPath? {
        val platform = preference.platform
        val onEdge = start as? TrainPosition.OnEdge ?: return null
        val current = TrackTraversal.fromInterlocking(onEdge.traversal)
        val offset = onEdge.offset
        val lastEdge = world.network.edge(platform.edge) ?: return null
        if (!world.network.hasPlatform(platform) ||
            platform.length < length ||
            !world.network.isOnNetwork(current, offset)
        ) {
            return null
        }
        if (preference.tracks.isEmpty()) {
            val stationId = StationID(platform.station)
            val fitting = world.network.berths(stationId, length).filterTo(HashSet()) { berth ->
                berth.traversal.edge == platform.edge.number &&
                    if (berth.traversal.direction == InterlockingDirection.FORWARD) {
                        berth.offset == platform.end
                    } else {
                        berth.offset == Math.subtractExact(lastEdge.length, platform.start)
                    }
            }
            val shortest = ops.path(start, stationId, length, eligible = fitting, keepingLeft = false, memo = memo)
            if (!world.keepLeft || shortest == null) return shortest
            val kept = ops.path(start, stationId, length, eligible = fitting, keepingLeft = true, memo = memo)
            if (kept == null || kept.traversals == shortest.traversals) return shortest
            val keptCrossovers = crossovers(world.network, kept)
            val shortestCrossovers = crossovers(world.network, shortest)
            if (keptCrossovers < shortestCrossovers) return kept
            if (keptCrossovers != shortestCrossovers) return shortest
            val maxDetour = maxOf(KEEP_LEFT_TIE_DETOUR_FLOOR, shortest.distance / 50L)
            return if (Math.subtractExact(kept.distance, shortest.distance) <= maxDetour) kept else shortest
        }
        for (index in preference.tracks.indices) {
            if (preference.tracks[index] != current) continue
            val walk = preference.tracks.subList(index, preference.tracks.size)
            if (!walk.all { world.network.edge(it.edge) != null }) continue
            val connected = (0 until walk.size - 1).all { k -> walk[k + 1] in world.network.transitionsAfter(walk[k]) }
            if (!connected) continue
            val last = walk.last()
            val end = if (last.direction == TrackEdgeDirection.FORWARD) {
                platform.end
            } else {
                Math.subtractExact(lastEdge.length, platform.start)
            }
            if (walk.size == 1 && end < offset) continue
            var distance = Math.negateExact(offset)
            for (k in 0 until walk.size - 1) {
                val sum = LineRunsEngine.addReportingOverflow(distance, world.network.edge(walk[k].edge)!!.length)
                    ?: return null
                distance = sum
            }
            val total = LineRunsEngine.addReportingOverflow(distance, end) ?: return null
            if (total < 0L) return null
            return EmptyRunPlatPath(
                traversals = walk.drop(1).map { it.toInterlocking() },
                end = if (end == lastEdge.length) null else end,
                distance = total,
            )
        }
        return null
    }

    /** Counts crossover edges on [path] (`GameWorld.crossovers(on:)`). */
    fun crossovers(network: NetworkSnapshot, path: EmptyRunPlatPath): Int =
        path.traversals.count { traversal ->
            val edge = network.edge(TrackEdgeID.edge(traversal.edge)) ?: return@count false
            if (edge.from == edge.to) return@count false
            listOf(edge.from, edge.to).all { nodeId ->
                val node = network.node(nodeId) ?: return@all false
                val end = node.end(edge.id) ?: return@all false
                node.ends.any { it.edge != edge.id && it.direction.dot(end.direction) > 0L }
            }
        }

    /** Decision 228: joins [preference]'s walk from where [along] meets it (`GameWorld.joiningPreferredPath`). */
    fun joiningPreferredPath(
        network: NetworkSnapshot,
        start: TrainPosition,
        preference: LineRoutePreference,
        length: Long,
        along: EmptyRunPlatPath,
    ): EmptyRunPlatPath? {
        val platform = preference.platform
        val onEdge = start as? TrainPosition.OnEdge ?: return null
        val currentEdge = network.edge(TrackEdgeID.edge(onEdge.traversal.edge)) ?: return null
        val lastEdge = network.edge(platform.edge) ?: return null
        if (preference.tracks.isEmpty() || !network.hasPlatform(platform) || platform.length < length) return null
        var meetingPathIdx = -1
        var meetingWalkIdx = -1
        for (i in along.traversals.indices) {
            val t = TrackTraversal.fromInterlocking(along.traversals[i])
            val found = preference.tracks.indexOf(t)
            if (found >= 0) {
                meetingPathIdx = i
                meetingWalkIdx = found
                break
            }
        }
        if (meetingPathIdx < 0) return null
        val traversals = along.traversals.subList(0, meetingPathIdx + 1) +
            preference.tracks.subList(meetingWalkIdx + 1, preference.tracks.size).map { it.toInterlocking() }
        val last = traversals.lastOrNull() ?: return null
        val end = if (last.direction == InterlockingDirection.FORWARD) {
            platform.end
        } else {
            Math.subtractExact(lastEdge.length, platform.start)
        }
        var distance = Math.subtractExact(currentEdge.length, onEdge.offset)
        for (k in 0 until traversals.size - 1) {
            val edge = network.edge(TrackEdgeID.edge(traversals[k].edge)) ?: return null
            distance = Math.addExact(distance, edge.length)
        }
        return EmptyRunPlatPath(
            traversals = traversals,
            end = if (end == lastEdge.length) null else end,
            distance = Math.addExact(distance, end),
        )
    }

    /** Preferred or automatic path for a leg of [line] (`GameWorld.linePath`). */
    fun linePath(
        world: WorldSnapshot,
        line: ServiceLineSnapshot,
        from: Int,
        to: Int,
        start: TrainPosition,
        length: Long,
        routes: List<LineRoutePreference>,
        lane: LineRunsEngine.RunLane? = null,
        memo: PathMemo = PathMemo(),
        ops: RoutingOps,
    ): EmptyRunPlatPath? =
        preference(routes, from, to, lane)?.let { pref ->
            preferredPath(world, start, pref, length, memo, ops)
        } ?: ops.path(start, line.stops[to], length, eligible = null, keepingLeft = true, memo = memo)

    /** `GameWorld.routePreference(for:from:to:)` without memo. */
    fun routePreference(world: WorldSnapshot, train: TrainSnapshot, from: Int, to: Int): LineRoutePreference? {
        val lineId = world.assignedLine(train.id) ?: return null
        val line = world.line(lineId) ?: return null
        return routePreference(world, train, line, from, to)
    }

    /** `GameWorld.routePreference(for:from:to:known:)`. */
    fun routePreference(
        world: WorldSnapshot,
        train: TrainSnapshot,
        from: Int,
        to: Int,
        known: TrainLineIndex,
    ): LineRoutePreference? {
        val index = known.index(train.id.rawValue, world.toTrainLineIndexLines()) ?: return null
        return routePreference(world, train, world.lines[index], from, to)
    }

    /** `GameWorld.routePreference(for:from:to:paths:)` (decision 1404). */
    fun routePreference(
        world: WorldSnapshot,
        train: TrainSnapshot,
        from: Int,
        to: Int,
        paths: PathMemo,
    ): LineRoutePreference? {
        val index = paths.trainLines.index(train.id.rawValue, world.toTrainLineIndexLines()) ?: return null
        return routePreference(world, train, world.lines[index], from, to, paths)
    }

    /** `GameWorld.routePreference(for:on:from:to:)`. */
    fun routePreference(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        from: Int,
        to: Int,
    ): LineRoutePreference? {
        val runsLine = line.toRunsSnapshot()
        return routePreferenceWithLane(world, train, line, from, to) { order -> runsLine.lane(calling = order) }
    }

    /** `GameWorld.routePreference(for:on:from:to:paths:)` (decision 1404). */
    fun routePreference(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        from: Int,
        to: Int,
        paths: PathMemo,
    ): LineRoutePreference? {
        val runsLine = line.toRunsSnapshot()
        return routePreferenceWithLane(world, train, line, from, to) { order ->
            LineRunIndexEngine.lane(runsLine, calling = order, index = paths.runs.runIndex(runsLine), audit = world.audit)
        }
    }

    private fun routePreferenceWithLane(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        from: Int,
        to: Int,
        lane: (List<Int>) -> LineRunsEngine.RunLane?,
    ): LineRoutePreference? {
        if (line.hasRuns) {
            val order = runOrder(train, line) ?: return null
            if (from !in order.indices || to !in order.indices) return null
            return preference(line.routePreferences, order[from], order[to]) { lane(order) }
        }
        val stream = line.dispatchStream(train.id) ?: return null
        val routes = line.routesOfService(stream.service)
        if (routes.isEmpty()) return null
        val order = routeOrder(world, train, line, stream) ?: return null
        if (from !in order.indices || to !in order.indices) return null
        return preference(routes, order[from], order[to])
    }

    /** Decision 1038: preference for every leg of [train]'s timetable (`GameWorld.legRoutePreferences(for:on:)`). */
    fun legRoutePreferences(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
    ): List<LineRoutePreference?> {
        val runsLine = line.toRunsSnapshot()
        return legRoutePreferencesWithLane(world, train, line) { order -> runsLine.lane(calling = order) }
    }

    /** Indexed `GameWorld.legRoutePreferences(for:on:paths:)` (decision 1404). */
    fun legRoutePreferences(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        paths: PathMemo,
    ): List<LineRoutePreference?> {
        val runsLine = line.toRunsSnapshot()
        return legRoutePreferencesWithLane(world, train, line) { order ->
            LineRunIndexEngine.lane(runsLine, calling = order, index = paths.runs.runIndex(runsLine), audit = world.audit)
        }
    }

    private fun legRoutePreferencesWithLane(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        found: (List<Int>) -> LineRunsEngine.RunLane?,
    ): List<LineRoutePreference?> {
        val count = train.timetable.size
        val legs = (0 until count).map { it to (it + 1) % count }
        if (line.hasRuns) {
            val order = runOrder(train, line) ?: return List(legs.size) { null }
            var laneComputed = false
            var cachedLane: LineRunsEngine.RunLane? = null
            return legs.map { (from, to) ->
                if (from !in order.indices || to !in order.indices) return@map null
                preference(line.routePreferences, order[from], order[to]) {
                    if (!laneComputed) {
                        cachedLane = found(order)
                        laneComputed = true
                    }
                    cachedLane
                }
            }
        }
        val stream = line.dispatchStream(train.id) ?: return List(legs.size) { null }
        val routes = line.routesOfService(stream.service)
        if (routes.isEmpty()) return List(legs.size) { null }
        val order = routeOrder(world, train, line, stream) ?: return List(legs.size) { null }
        return legs.map { (from, to) ->
            if (from in order.indices && to in order.indices) preference(routes, order[from], order[to]) else null
        }
    }

    private fun routeOrder(
        world: WorldSnapshot,
        train: TrainSnapshot,
        line: ServiceLineSnapshot,
        stream: DispatchStream,
    ): List<Int>? {
        val stations = train.timetable.map { it.station }
        val orders = ArrayList<List<Int>>()
        orders += line.routeOrder(stream.service, stream.direction ?: EmptyRunPlatRingDirection.INNER)
        if (world.flexDispatch) {
            if (line.isRing) {
                val way = stream.direction ?: EmptyRunPlatRingDirection.INNER
                for (stop in 1 until line.stops.size) {
                    orders += line.ringCallsToFirst(way, stop)
                    orders += line.ringCalls(way, stop)
                }
            } else {
                val back = line.callsOfService(stream.service).asReversed()
                orders += back + back.dropLast(1).asReversed()
            }
        }
        return orders.firstOrNull { order -> order.map { line.stops[it] } == stations }
    }

    /** Stop indices of [train]'s timetable on a line with runs (`GameWorld.runOrder(of:on:)`). */
    fun runOrder(train: TrainSnapshot, line: ServiceLineSnapshot): List<Int>? {
        if (train.timetable.isEmpty()) return null
        val order = ArrayList<Int>(train.timetable.size)
        for (stop in train.timetable) {
            val idx = line.stops.indexOf(stop.station)
            if (idx < 0) return null
            order += idx
        }
        return order
    }

    fun hasRoutePreferences(world: WorldSnapshot, train: TrainSnapshot): Boolean {
        val id = world.assignedLine(train.id) ?: return false
        val line = world.line(id) ?: return false
        return hasRoutePreferences(world, train, line)
    }

    fun hasRoutePreferences(world: WorldSnapshot, train: TrainSnapshot, known: TrainLineIndex): Boolean {
        val index = known.index(train.id.rawValue, world.toTrainLineIndexLines()) ?: return false
        return hasRoutePreferences(world, train, world.lines[index])
    }

    fun hasRoutePreferences(world: WorldSnapshot, train: TrainSnapshot, line: ServiceLineSnapshot): Boolean {
        if (line.hasRuns) {
            return line.routePreferences.isNotEmpty() && runOrder(train, line) != null
        }
        val stream = line.dispatchStream(train.id) ?: return false
        if (line.routesOfService(stream.service).isEmpty()) return false
        return routeOrder(world, train, line, stream) != null
    }

    /** Splits a [TrafficService] into directed runs at reversal calls (`GameWorld.trafficRuns(_:)`). */
    fun trafficRuns(service: TrafficService): TrafficRuns {
        val ranges = ArrayList<IntRange>()
        var start = 0
        for (i in service.points.indices) {
            if (i > 0 && i + 1 < service.points.size) {
                val point = service.points[i]
                if (point.calls && service.train.timetable[point.stop].reverses) {
                    ranges += start..i
                    start = i
                }
            }
        }
        ranges += start until service.points.size
        val first = ranges.map { range ->
            val map = HashMap<StationID, Int>()
            for (idx in range.last downTo range.first) {
                map[service.points[idx].station] = idx
            }
            map
        }
        return TrafficRuns(ranges = ranges, first = first)
    }

    /** Common directed station sequences between [a] and [b] (`GameWorld.preferredTrafficCommon`). */
    fun preferredTrafficCommon(a: TrafficService, b: TrafficService): List<List<CommonPointPair>> =
        preferredTrafficCommon(a, trafficRuns(a), b, trafficRuns(b))

    fun preferredTrafficCommon(
        a: TrafficService,
        ar: TrafficRuns,
        b: TrafficService,
        br: TrafficRuns,
    ): List<List<CommonPointPair>> {
        val sequences = ArrayList<List<CommonPointPair>>()
        for (x in ar.first) {
            for (y in br.ranges) {
                val common = ArrayList<CommonPointPair>()
                for (j in y) {
                    val ai = x[b.points[j].station] ?: continue
                    common += CommonPointPair(ai = ai, bi = j)
                }
                if (common.size >= 2 && (0 until common.size - 1).all { common[it].ai < common[it + 1].ai }) {
                    sequences += common
                }
            }
        }
        return sequences
    }

    /** Positive head stretches along [path] starting from [position] (`GameWorld.trafficStretches`). */
    fun trafficStretches(
        network: NetworkSnapshot,
        position: TrainPosition,
        along: EmptyRunPlatPath,
    ): List<TrackStretch> {
        val onEdge = position as? TrainPosition.OnEdge ?: return emptyList()
        val traversals = listOf(onEdge.traversal) + along.traversals
        return traversals.mapIndexed { index, traversal ->
            val edgeLen = network.edge(TrackEdgeID.edge(traversal.edge))!!.length
            TrackStretch(
                traversal = traversal,
                from = if (index == 0) onEdge.offset else 0L,
                to = if (index == traversals.lastIndex) (along.end ?: edgeLen) else edgeLen,
            )
        }
    }

    /** Whether any same-direction stretches overlap (`GameWorld.trafficStretchesOverlap`). */
    fun trafficStretchesOverlap(x: List<TrackStretch>, y: List<TrackStretch>): Boolean =
        x.any { p -> y.any { q -> p.traversal == q.traversal && p.from < q.to && q.from < p.to } }

    /** Direct corridor sharing test (`GameWorld.preferredTrafficSharesCorridor`). */
    fun preferredTrafficSharesCorridor(
        world: WorldSnapshot,
        a: TrafficService,
        ai: Int,
        aj: Int,
        b: TrafficService,
        bi: Int,
        bj: Int,
        ops: RoutingOps,
    ): Boolean = trafficStretchesOverlap(
        preferredTrafficStretches(world, a, ai, aj, ops),
        preferredTrafficStretches(world, b, bi, bj, ops),
    )

    /** Plan-cached corridor sharing test (`GameWorld.preferredTrafficSharesCorridor(_:_:from:to:_:from:to:)`). */
    fun preferredTrafficSharesCorridor(
        world: WorldSnapshot,
        plan: TrafficPlan,
        ia: Int,
        ai: Int,
        aj: Int,
        ib: Int,
        bi: Int,
        bj: Int,
        ops: RoutingOps,
    ): Boolean = trafficStretchesOverlap(
        preferredTrafficStretches(world, plan, ia, ai, aj, ops),
        preferredTrafficStretches(world, plan, ib, bi, bj, ops),
    )

    /** Plan-cached positive head stretches (`GameWorld.preferredTrafficStretches(_:_:_:_:)`). */
    fun preferredTrafficStretches(
        world: WorldSnapshot,
        plan: TrafficPlan,
        s: Int,
        i: Int,
        j: Int,
        ops: RoutingOps,
    ): List<TrackStretch> {
        val service = plan.services[s]
        val key = TrafficCorridorKey(train = service.train.id, from = i, to = j)
        plan.corridors[key]?.let { return it }
        val p = service.points[i]
        val q = service.points[j]
        val reverses = p.calls && service.train.timetable[p.stop].reverses
        val pref = if (q.stop > 0) routePreference(world, service.train, q.stop - 1, q.stop) else null
        val spec = TrafficCorridorSpec(
            fromBerth = p.berth,
            reverses = reverses,
            toStation = q.station,
            toBerth = q.berth,
            length = service.train.length,
            preference = pref,
        )
        plan.corridorSpecs[spec]?.let { kept ->
            plan.corridors[key] = kept
            return kept
        }
        val stretches = preferredTrafficStretches(world, service, i, j, ops)
        plan.corridorSpecs[spec] = stretches
        plan.corridors[key] = stretches
        return stretches
    }

    /**
     * Direct positive head stretches from point [i] to [j] (`GameWorld.preferredTrafficStretches(_:_:_:)`).
     * As in Swift the way always keeps to its side: to a station whose lines keep right it keeps
     * right whether or not the world keeps left (decision 2200).
     */
    fun preferredTrafficStretches(
        world: WorldSnapshot,
        service: TrafficService,
        i: Int,
        j: Int,
        ops: RoutingOps,
    ): List<TrackStretch> {
        val p = service.points[i]
        val q = service.points[j]
        var start = LineRunsEngine.TrainPlacement(
            position = TrainPosition.OnEdge(p.berth.traversal, p.berth.offset),
            trailEdges = emptyList(),
            length = service.train.length,
        )
        if (p.calls && service.train.timetable[p.stop].reverses) {
            start = ops.turnedRound(start)
        }
        val path = preferredTrafficPath(world, service, q, start.position, q.berth, ops)
            ?: ops.trafficPath(start.position, q.station, service.train.length, only = q.berth, keepingLeft = true)
            ?: return emptyList()
        return trafficStretches(world.network, start.position, path).filter { it.to > it.from }
    }

    /** `GameWorld.plannedPath(for:from:departing:to:)`. */
    fun plannedPath(
        world: WorldSnapshot,
        train: TrainSnapshot,
        start: TrainPosition,
        stop: Int,
        next: Int,
        ops: RoutingOps,
    ): EmptyRunPlatPath? =
        routePreference(world, train, stop, next)?.let { pref ->
            preferredPath(world, start, pref, train.length, ops = ops)
        } ?: ops.path(start, train.timetable[next].station, train.length, eligible = null, keepingLeft = true, memo = PathMemo())

    /** `GameWorld.preferredGoingOn(_:)`. */
    fun preferredGoingOn(
        world: WorldSnapshot,
        train: TrainSnapshot,
        ops: RoutingOps,
    ): TrainSnapshot? {
        if (!ops.isAtPassingPlace(train)) return null
        val stop = train.travellingToStop ?: return null
        if (stop <= 0) return null
        val place = train.placement ?: return null
        val route = routePreference(world, train, stop - 1, stop) ?: return null
        val start = ops.passingContinuation(place, train.timetable[stop].station)?.start ?: return null
        val path = preferredPath(world, start.position, route, train.length, ops = ops) ?: return null
        if (path.distance <= 0L) return null
        return ops.applyFollowAndFastestRun(train, start, path)
    }

    /** Counts legs matching explicit preferences (`GameWorld.matchedRoutes(_:routes:start:)`). */
    fun matchedRoutes(
        world: WorldSnapshot,
        journey: LineJourneyEngine.LineJourney,
        routes: List<LineRoutePreference>,
        start: LineRunsEngine.TrainPlacement,
        ops: RoutingOps,
    ): Int {
        if (routes.isEmpty()) return 0
        var place = start
        var count = 0
        for ((index, leg) in journey.legs.withIndex()) {
            if (!journey.isRing && (index == journey.legs.size / 2 || index in journey.intermediateTurnbacks)) {
                place = ops.turnedRound(place)
            }
            val pref = preference(routes, leg.from, leg.to)
            if (pref != null && preferredPath(world, place.position, pref, place.length, ops = ops) == leg.path) {
                count += 1
            }
            place = ops.placementAfter(place, leg.path)
        }
        return count
    }

    /** Cuts a shared physical walk at an intermediate station berth (`GameWorld.preferredTrafficPath`). */
    fun preferredTrafficPath(
        world: WorldSnapshot,
        service: TrafficService,
        to: TrafficPoint,
        start: TrainPosition,
        berth: EmptyRunPlatBerth,
        ops: RoutingOps,
    ): EmptyRunPlatPath? {
        if (to.stop <= 0) return null
        val route = routePreference(world, service.train, to.stop - 1, to.stop) ?: return null
        if (route.tracks.isEmpty()) return null
        val targetTraversal = TrackTraversal.fromInterlocking(berth.traversal)
        val index = route.tracks.indexOf(targetTraversal)
        if (index < 0) return null
        val platform = world.network.platformsOf(to.station).firstOrNull { p ->
            if (p.edge.number != berth.traversal.edge) return@firstOrNull false
            val edge = world.network.edge(p.edge) ?: return@firstOrNull false
            val expected = if (berth.traversal.direction == InterlockingDirection.FORWARD) {
                p.end
            } else {
                Math.subtractExact(edge.length, p.start)
            }
            berth.offset == expected
        } ?: return null
        val partial = LineRoutePreference(
            from = route.from,
            to = route.to,
            tracks = route.tracks.subList(0, index + 1),
            platform = platform,
            lane = route.lane,
        )
        return preferredPath(world, start, partial, service.train.length, ops = ops)
    }

    private fun isStopList(stops: List<StationID>): Boolean =
        stops.size >= 2 && (0 until stops.size - 1).all { stops[it] != stops[it + 1] }

    private fun isCallList(calls: List<Int>, stopCount: Int): Boolean =
        calls.size >= 2 && calls[0] >= 0 && calls.last() < stopCount &&
            (0 until calls.size - 1).all { calls[it] < calls[it + 1] }
}
