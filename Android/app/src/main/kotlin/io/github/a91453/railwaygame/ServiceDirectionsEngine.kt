package io.github.a91453.railwaygame

/*
 * Decision 2216 (Android 1:1 port of ARCHITECTURE decisions 57, 59, 138, 202,
 * 207, 209, 212, 217, 228, 278, 344, 527, 547, 622, 703, 836, 850, 877, 878,
 * 980, 1036, 1038, 1039, 1170, 1199, 1235, 1254, 1304, 1306, 1404, 1626 and
 * 2171): `Sources/GameCore/Railway/ServiceDirections.swift`, rule for rule,
 * over plain values.
 *
 * Direction protection for borrowed alternative track and waiting on the line:
 * each running service from where it stands and each line with a placed train
 * over its whole plan (out-and-back or both ways round a ring), plus the
 * per-step [DirectionMemo], [WorldAnswers], [AnswerAudit], [RouteMemo] value
 * lending/eviction caches, one-way empty-run avoidance (`oneWayAgainst`,
 * `plannedEdges`, `lineAgainst`, `lineDirectionPath`) and single-berth
 * first-call departure exemptions (`firstCallTraversals`).
 *
 * All new types are nested inside [ServiceDirectionsEngine] to guarantee zero
 * top-level symbol collisions with existing engines or parallel branches.
 * Reuses [ServicePathEngine], [DepotEngine] and [LineRoutePreferenceEngine]
 * directly without modifying any existing file.
 *
 * Pure values, exact 64-bit integer arithmetic only (zero Float/Double, zero
 * java.time or BreakIterator). GameCore stays the sole authority for a running
 * game; change iOS first (tests lock the Swift source SHA-256).
 */

/** Service direction protection, opposing-traffic rules, and route/direction memos (`ServiceDirections.swift`). */
internal object ServiceDirectionsEngine {
    // region Constants

    /** Maximum entries retained in a bounded [RouteMemo] table (`RouteMemo.limit`). */
    const val ROUTE_MEMO_LIMIT: Int = 80_000

    /** Maximum recent snapshots kept per train in [DirectionMemo.serviceDirections] and [DirectionMemo.released]. */
    const val TRAIN_LRU_LIMIT: Int = 4

    // endregion

    // region Plan, direction, and memo types

    /** One call in a direction plan (`DirectionMemo.Call`). */
    data class Call(
        val station: Long,
        val reverses: Boolean,
    )

    /** A service or line plan walked for default traversals (`DirectionMemo.Plan`). */
    data class Plan(
        val calls: List<Call>,
        val length: Long,
        val repeats: Boolean,
        val routes: List<LineRoutePreferenceEngine.LineRoutePreference?> = emptyList(),
        val intermediateTurnbacks: Boolean = false,
    )

    /** A running service's walk cache key (`DirectionMemo.Walk`). */
    data class Walk(
        val plan: Plan,
        val start: EmptyRunPlatPlacement,
        val stop: Int,
    )

    /** A travelling service's traversal cache key (`DirectionMemo.Travel`). */
    data class Travel(
        val plan: Plan,
        val moving: List<InterlockingTraversal>,
        val end: EmptyRunPlatPlacement,
        val call: Int,
    )

    /**
     * A line plan's traversals and single-berth first-call departures
     * (`DirectionMemo.Planned`, decision 344).
     */
    data class Planned(
        val directions: Set<InterlockingTraversal> = emptySet(),
        val departures: Set<InterlockingTraversal> = emptySet(),
    )

    /** Cache key for a line service's plans (`DirectionMemo.LinePlanQuery`, decision 878). */
    data class LinePlanQuery(
        val line: Long,
        val service: Int,
        val length: Long,
    )

    /** One cached plan entry with its first call station. */
    data class LinePlanEntry(
        val planned: Planned,
        val first: Long?,
    )

    /** Cache key for `lineAgainst` (`PathMemo.LineAgainst`). */
    data class LineAgainstKey(
        val line: Long,
        val length: Long,
    )

    /** Cache key for `curve(of:for:memo:)` (`DirectionMemo.CurveQuery`). */
    data class CurveQuery(
        val length: Long,
        val seconds: Long,
        val performance: TrainPerformance,
        val limits: List<TrackSpeedLimit>,
    )

    /** Cache key for `runTrip(of:_:for:memo:)` (`DirectionMemo.RunTripQuery`, decisions 878 and 1304). */
    data class RunTripQuery(
        val line: Long,
        val calls: List<Int>,
        val from: Int,
        val way: EmptyRunPlatRingDirection?,
        val lane: EmptyRunPlatLane?,
        val placement: EmptyRunPlatPlacement,
    )

    /** Cached due runs for one line (`DirectionMemo.DueRuns`, decision 1306). */
    data class DueRuns(
        val now: GameTime,
        val runs: List<EmptyRunPlatLineRun>,
        val runDays: List<Long?>,
        val runHours: EmptyRunPlatRunHours?,
        val due: List<DueRunEntry>,
    )

    /** One due `(run, day)` pair inside [DueRuns]. */
    data class DueRunEntry(
        val run: Int,
        val day: Long,
    )

    /** Train subset read by `authority(of:memo:)` (`DirectionMemo.AuthorityKey`, decision 1199). */
    data class AuthorityKey(
        val position: EmptyRunPlatPosition?,
        val cursor: Int,
        val end: Long?,
        val length: Long,
        val trailEdges: List<Long>,
        val edges: List<Long>,
        val reservation: List<LoopCrossingResource>,
    ) {
        companion object {
            fun of(train: DeadlockDetTrain): AuthorityKey = AuthorityKey(
                position = train.position,
                cursor = train.movementCursor,
                end = train.movementEnd,
                length = train.length,
                trailEdges = train.trailEdges,
                edges = train.movementEdges,
                reservation = train.reservation,
            )
        }
    }

    /** Train subset read by route covers (`DirectionMemo.RouteCoverKey`, decision 1199). */
    data class RouteCoverKey(
        val position: EmptyRunPlatPosition?,
        val cursor: Int,
        val end: Long?,
        val length: Long,
        val trailEdges: List<Long>,
        val edges: List<Long>,
    ) {
        companion object {
            fun of(train: DeadlockDetTrain): RouteCoverKey = RouteCoverKey(
                position = train.position,
                cursor = train.movementCursor,
                end = train.movementEnd,
                length = train.length,
                trailEdges = train.trailEdges,
                edges = train.movementEdges,
            )
        }
    }

    /** Spatial index of following trains (`DirectionMemo.FollowingIndex`, decision 1199). */
    class FollowingIndex<Entry>(
        val trains: MutableList<DeadlockDetTrain> = ArrayList(),
        val entries: MutableList<Entry?> = ArrayList(),
        val byEdge: MutableMap<Long, MutableList<Int>> = HashMap(),
        val byNode: MutableMap<LoopCrossingResource, MutableList<Int>> = HashMap(),
        var count: Int = 0,
    )

    /** Cached failed detour search (`DirectionMemo.NoDetour`, decision 980). */
    data class NoDetour<Cover>(
        val start: EmptyRunPlatPosition,
        val station: Long,
        val length: Long,
        val refused: List<Cover>,
    )

    /** Cached held departure witness (`DirectionMemo.HeldDeparture`, decision 980). */
    data class HeldDeparture<Cover>(
        val candidate: DeadlockDetTrain,
        val station: Long,
        val envelope: Cover,
        val ways: Set<InterlockingTraversal>,
        val witness: Int,
        val witnessId: Long,
    )

    /** Snapshot of track holders settled for a train list at a game second (`DirectionMemo.holders`). */
    data class HolderSnapshot<Cover, Holders>(
        val trains: List<DeadlockDetTrain>,
        val covers: List<Cover?>,
        val holders: Holders,
        val at: GameTime,
    )

    /** Decision 878: world-wide cached answers valid for one snapshot and holder stamp (`WorldAnswers`). */
    class WorldAnswers(
        var key: Key? = null,
        var stamp: Int = 0,
        var inTheWay: Set<Long>? = null,
        var heldRuns: List<DepotEngine.HeldRun>? = null,
    ) {
        data class Key(
            val trains: List<DeadlockDetTrain>,
            val lines: List<LineConfig>,
            val now: GameTime,
            val hasStepTraffic: Boolean,
        )

        fun copy(): WorldAnswers = WorldAnswers(
            key = key,
            stamp = stamp,
            inTheWay = inTheWay?.toSet(),
            heldRuns = heldRuns?.toList(),
        )
    }

    /** Holders and answers set aside across seconds (`DirectionMemo.HolderStore`, decision 878). */
    class HolderStore<Cover, Holders>(
        var holders: MutableList<HolderSnapshot<Cover, Holders>> = ArrayList(),
        var changes: Int = 0,
        var answers: WorldAnswers = WorldAnswers(),
    )

    /**
     * Decision 344: first call and single-berth departure traversals for one
     * line plan entry in [OpposingParts].
     */
    data class DepartureSpec(
        val station: Long,
        val traversals: Set<InterlockingTraversal>,
    )

    /**
     * Decomposed opposing directions (`GameWorld.OpposingParts`).
     */
    data class OpposingParts(
        val directions: List<Set<InterlockingTraversal>>,
        val defaultWays: Set<InterlockingTraversal>,
        val departures: Map<Int, DepartureSpec>,
    )

    /** Continuation from a passing place (`passingContinuation(from:to:)`). */
    data class Continuation(
        val start: EmptyRunPlatPlacement,
        val path: EmptyRunPlatPath,
    )

    /**
     * Decision 878 / 980 / 1039 / 1235 / 1306 / 1404 / 2171 audit counters
     * (`GameWorld.AnswerAudit`).
     */
    class AnswerAudit(
        var checked: Int = 0,
        var detoursNotSearched: Int = 0,
        var detoursSearched: Int = 0,
        var heldNotAsked: Int = 0,
        var trafficCoresKept: Int = 0,
        var berthPathsWithTheStepMemo: Int = 0,
        var answersFromAStationsPoints: Int = 0,
        var dueRunsFromTheIndex: Int = 0,
        var runChangesFromTheIndex: Int = 0,
        var pendingStartsFromTheIndex: Int = 0,
        var fitsChecked: Int = 0,
        var dueRunsKept: Int = 0,
        var runQuestionsOfOneMemo: Int = 0,
        var ringBerthsKept: Int = 0,
        var ringWaysWithTheStepPaths: Int = 0,
        var lanesFromTheIndex: Int = 0,
        var deadlocksKept: Int = 0,
        var deadlocksSearched: Int = 0,
    )

    /** Extended path memo holding [ServicePathEngine.PathMemo] plus `against` (`PathMemo.against`). */
    class PathMemo(
        val search: ServicePathEngine.PathMemo = ServicePathEngine.PathMemo(),
        val against: MutableMap<LineAgainstKey, Set<InterlockingTraversal>> = HashMap(),
    ) {
        val foundCount: Int get() = search.found.size

        fun snapshotCopy(): PathMemo {
            val copy = ServicePathEngine.PathMemo()
            copy.found.putAll(search.found)
            copy.passingLoops.putAll(search.passingLoops)
            copy.depots.depotTrips.putAll(search.depots.depotTrips)
            copy.depots.runDepotTrips.putAll(search.depots.runDepotTrips)
            copy.depots.ringBerths.putAll(search.depots.ringBerths)
            copy.depots.platformTracks.putAll(search.depots.platformTracks)
            copy.depots.depotSidings = search.depots.depotSidings
            return PathMemo(search = copy, against = HashMap(against))
        }
    }

    /** Traffic-parts table counts checked against [ROUTE_MEMO_LIMIT] on `RouteMemo.keep`. */
    data class TrafficPartsBox(
        val points: Map<Any, Any?> = emptyMap(),
        val nominal: Map<Any, Any?> = emptyMap(),
        val corridorSpecs: Map<Any, Any?> = emptyMap(),
    ) {
        val exceedsLimit: Boolean
            get() = points.size > ROUTE_MEMO_LIMIT ||
                nominal.size > ROUTE_MEMO_LIMIT ||
                corridorSpecs.size > ROUTE_MEMO_LIMIT
    }

    /** Cached service directions entry for a train. */
    data class CachedServiceDirections(
        val train: DeadlockDetTrain,
        val directions: Set<InterlockingTraversal>,
    )

    /** Cached opposing traversals entry for a candidate train. */
    data class CachedOpposing(
        val trains: List<DeadlockDetTrain>,
        val candidate: DeadlockDetTrain,
        val traversals: Set<InterlockingTraversal>,
    )

    /** Cached opposing parts entry for a candidate train. */
    data class CachedOpposingParts(
        val trains: List<DeadlockDetTrain>,
        val candidate: DeadlockDetTrain,
        val parts: OpposingParts,
    )

    /**
     * Per-step / per-question memo matching `GameWorld.DirectionMemo`.
     */
    class DirectionMemo {
        var plans: MutableMap<Plan, Planned> = HashMap()
        var walks: MutableMap<Walk, Set<InterlockingTraversal>> = HashMap()
        var travels: MutableMap<Travel, Set<InterlockingTraversal>> = HashMap()
        var traffic: Pair<Any, Any>? = null
        var stepTraffic: Any? = null
        var trafficCore: Any? = null
        var trafficParts: TrafficPartsBox = TrafficPartsBox()
        var holders: MutableList<HolderSnapshot<Any, Any>> = ArrayList()
        var holderChanges: Int = 0
        var authorities: MutableMap<Long, MutableList<Pair<AuthorityKey, Any?>>> = HashMap()
        var heldTracks: MutableMap<Long, MutableList<Pair<DeadlockDetTrain, Any>>> = HashMap()
        var routeCovers: MutableMap<Long, MutableList<Pair<RouteCoverKey, Any>>> = HashMap()
        var followingIndex: FollowingIndex<Any>? = null
        var claimCovers: MutableMap<Long, MutableList<Pair<DeadlockDetTrain, Any?>>> = HashMap()
        var restingTracks: MutableMap<Long, Pair<DeadlockDetTrain, List<LoopCrossingResource>>> = HashMap()
        var foulingByEdge: Map<Long, List<Any>>? = null
        var paths: PathMemo = PathMemo()
        var curves: MutableMap<CurveQuery, Any?> = HashMap()
        var reserved: MutableMap<Long, Pair<List<LoopCrossingResource>, Any>> = HashMap()
        var serviceDirections: MutableMap<Long, MutableList<CachedServiceDirections>> = HashMap()
        var opposing: MutableMap<Long, CachedOpposing> = HashMap()
        var opposingParts: MutableMap<Long, CachedOpposingParts> = HashMap()
        var berthOpposingParts: MutableMap<Long, CachedOpposingParts> = HashMap()
        var released: MutableMap<Long, MutableList<DeadlockDetTrain>> = HashMap()
        var runTrips: MutableMap<RunTripQuery, Any?> = HashMap()
        var linePlans: MutableMap<LinePlanQuery, List<LinePlanEntry>> = HashMap()
        var dueRuns: MutableMap<Long, DueRuns> = HashMap()
        var answers: WorldAnswers = WorldAnswers()
        var noDetours: MutableMap<Long, NoDetour<Any>> = HashMap()
        var heldDepartures: MutableMap<Long, HeldDeparture<Any>> = HashMap()

        /** Swaps holders, change count and world answers with [store] (`exchangeHolders(with:)`). */
        fun exchangeHolders(store: HolderStore<Any, Any>) {
            val h = holders
            holders = store.holders
            store.holders = h
            val c = holderChanges
            holderChanges = store.changes
            store.changes = c
            val a = answers
            answers = store.answers
            store.answers = a
        }

        /**
         * Decision 1306: exchanges train/second-independent route tables and
         * self-keyed `dueRuns` with [other], leaving holders and train-derived
         * answers separate (`exchangeRoutes(with:)`).
         */
        fun exchangeRoutes(other: DirectionMemo) {
            val p = paths
            paths = other.paths
            other.paths = p
            val c = curves
            curves = other.curves
            other.curves = c
            val rt = runTrips
            runTrips = other.runTrips
            other.runTrips = rt
            val lp = linePlans
            linePlans = other.linePlans
            other.linePlans = lp
            val tp = trafficParts
            trafficParts = other.trafficParts
            other.trafficParts = tp
            val dr = dueRuns
            dueRuns = other.dueRuns
            other.dueRuns = dr
        }

        /** Keeps up to [TRAIN_LRU_LIMIT] distinct released snapshots for [train] (`release(_:)`). */
        fun release(train: DeadlockDetTrain) {
            val known = released.getOrPut(train.id) { ArrayList() }
            if (train in known) return
            known.add(0, train)
            if (known.size > TRAIN_LRU_LIMIT) known.removeAt(known.lastIndex)
        }
    }

    /**
     * Dispatch-level memo view used by [RouteMemo.lend] and [RouteMemo.keep]
     * (`DispatchMemo` service/route slice).
     */
    class DispatchMemoState(
        val directions: DirectionMemo = DirectionMemo(),
        var journeys: MutableMap<Long, MutableMap<Int, Any?>> = HashMap(),
        var capacityLayouts: MutableMap<Long, Any> = HashMap(),
        var capacities: MutableMap<Long, MutableMap<Int, Any?>> = HashMap(),
        var outerCapacityJourneys: MutableMap<Long, Any?> = HashMap(),
        var scheduledServices: MutableMap<Pair<Long, Int?>, Boolean> = HashMap(),
        var runDepotTrips: MutableMap<DepotEngine.RunDepotQuery, DepotEngine.Kept<EmptyTurnBackTrip>> = HashMap(),
    )

    // endregion

    // region World, LineConfig, and RouteMemo

    /**
     * A line with its stops, routes per service, depots, trains, and
     * dispatch-time-independent identity (`ServiceLine`).
     */
    data class LineConfig(
        val line: DepotEngine.Line,
        val baseRoutes: List<LineRoutePreferenceEngine.LineRoutePreference> = emptyList(),
        val patternRoutes: List<List<LineRoutePreferenceEngine.LineRoutePreference>> = emptyList(),
        val keepsRight: Boolean = false,
        val lastDispatch: GameTime? = null,
        val outerLastDispatch: GameTime? = null,
        val endLastDispatch: GameTime? = null,
        val opensPair: Boolean = false,
        val deadheadDistance: Long = 0L,
        val patternLastDispatches: List<GameTime?> = emptyList(),
    ) {
        val id: Long get() = line.id
        val stops: List<Long> get() = line.stops
        val isRing: Boolean get() = line.isRing
        val hasRuns: Boolean get() = line.hasRuns
        val trains: List<Long> get() = line.trains
        val serviceCount: Int get() = line.service.serviceCount

        fun trainsOfService(service: Int): List<Long> = line.service.trainsOfService(service)

        fun callsOfService(service: Int): List<Int> = line.service.callsOfService(service)

        fun routesOfService(service: Int): List<LineRoutePreferenceEngine.LineRoutePreference> =
            if (service == 0) baseRoutes else patternRoutes.getOrElse(service - 1) { emptyList() }

        /** `ServiceLine.ringCalls(_:)` from stop 0: `[0, 1, ..., n-1, 0]` (inner) or `[0, n-1, ..., 1, 0]` (outer). */
        fun ringCalls(direction: EmptyRunPlatRingDirection): List<Int> {
            val n = stops.size
            if (n == 0) return emptyList()
            return when (direction) {
                EmptyRunPlatRingDirection.INNER -> (0 until n).toList() + 0
                EmptyRunPlatRingDirection.OUTER -> listOf(0) + (n - 1 downTo 1).toList() + 0
            }
        }

        /**
         * Strips dispatch timestamps, `runDays`, `opensPair` and
         * `deadheadDistance` (`ServiceLine.withoutDispatchTimes`, decision 878).
         */
        val withoutDispatchTimes: LineConfig
            get() = copy(
                line = line.copy(service = line.service.copy(runDays = emptyList())),
                lastDispatch = null,
                outerLastDispatch = null,
                endLastDispatch = null,
                opensPair = false,
                deadheadDistance = 0L,
                patternLastDispatches = List(patternLastDispatches.size) { null },
            )
    }

    /** World snapshot read by [ServiceDirectionsEngine]. */
    data class World(
        val pathsWorld: ServicePathEngine.World,
        val lines: List<LineConfig>,
        val routeMemo: RouteMemo = RouteMemo(),
        val serviceDay: LineJourneyEngine.ServiceDay = LineJourneyEngine.ServiceDay.STANDARD,
        val realisticOperation: Boolean = false,
        val answerAudit: AnswerAudit? = null,
    ) {
        val base: DepotEngine.World get() = pathsWorld.base
        val network: EmptyRunPlatNetwork get() = pathsWorld.network
        val trains: List<DeadlockDetTrain> get() = base.trains
        val now: GameTime get() = base.now
        val isTrafficControlEnabled: Boolean get() = base.isTrafficControlEnabled
        val flexDispatch: Boolean get() = base.flexDispatch
        val keepLeft: Boolean get() = pathsWorld.keepLeft
        val curveSpeedLimits: Boolean get() = pathsWorld.curveSpeedLimits

        private val trainLines: Map<Long, LineConfig> by lazy {
            val map = HashMap<Long, LineConfig>()
            for (config in lines) {
                for (service in 0 until config.serviceCount) {
                    for (t in config.trainsOfService(service)) {
                        map.putIfAbsent(t, config)
                    }
                }
            }
            map
        }

        fun assignedLine(trainId: Long): LineConfig? = trainLines[trainId]

        fun followsRealTimetable(train: DeadlockDetTrain): Boolean =
            lines.any { it.hasRuns && train.id in it.trains }
    }

    /**
     * Cross-advance route and service cache (`GameWorld.RouteMemo`, decisions
     * 138, 202, 207, 209, 217, 878). Defensive copies on [lend] and [keep]
     * preserve Swift's value semantics so questions or aborted advances never
     * mutate retained caches.
     */
    class RouteMemo {
        data class Key(
            val network: EmptyRunPlatNetwork,
            val closed: Set<Long>,
            val closing: Set<Long>,
            val lines: List<LineConfig>,
            val stations: List<Long>,
            val depots: List<Long>,
            val flexDispatch: Boolean,
            val keepLeft: Boolean,
            val realisticOperation: Boolean,
            val curveSpeedLimits: Boolean,
        ) {
            companion object {
                fun of(world: World): Key = Key(
                    network = world.network,
                    closed = world.pathsWorld.closed,
                    closing = world.pathsWorld.closing,
                    lines = world.lines.map { it.withoutDispatchTimes },
                    stations = world.base.stations.map { it.id },
                    depots = world.base.stations.filter { it.isDepot }.map { it.id },
                    flexDispatch = world.flexDispatch,
                    keepLeft = world.keepLeft,
                    realisticOperation = world.realisticOperation,
                    curveSpeedLimits = world.curveSpeedLimits,
                )
            }
        }

        data class ServiceKey(
            val network: EmptyRunPlatNetwork,
            val closed: Set<Long>,
            val closing: Set<Long>,
            val lines: List<LineConfig>,
            val stations: List<Long>,
            val depots: List<Long>,
            val flexDispatch: Boolean,
            val keepLeft: Boolean,
            val realisticOperation: Boolean,
            val curveSpeedLimits: Boolean,
            val trafficControl: Boolean,
            val serviceDay: LineJourneyEngine.ServiceDay,
            val trains: List<Long>,
            val trainLengths: List<Long>,
        ) {
            companion object {
                fun of(world: World): ServiceKey = ServiceKey(
                    network = world.network,
                    closed = world.pathsWorld.closed,
                    closing = world.pathsWorld.closing,
                    lines = world.lines.map { it.withoutDispatchTimes },
                    stations = world.base.stations.map { it.id },
                    depots = world.base.stations.filter { it.isDepot }.map { it.id },
                    flexDispatch = world.flexDispatch,
                    keepLeft = world.keepLeft,
                    realisticOperation = world.realisticOperation,
                    curveSpeedLimits = world.curveSpeedLimits,
                    trafficControl = world.isTrafficControlEnabled,
                    serviceDay = world.serviceDay,
                    trains = world.trains.map { it.id },
                    trainLengths = world.trains.map { it.length },
                )
            }
        }

        private var key: Key? = null
        private var serviceKey: ServiceKey? = null
        private var journeys: Map<Long, Map<Int, Any?>> = emptyMap()
        private var capacityLayouts: Map<Long, Any> = emptyMap()
        private var capacities: Map<Long, Map<Int, Any?>> = emptyMap()
        private var outerCapacityJourneys: Map<Long, Any?> = emptyMap()
        private var scheduledServices: Map<Pair<Long, Int?>, Boolean> = emptyMap()
        private var runDepotTrips: Map<DepotEngine.RunDepotQuery, DepotEngine.Kept<EmptyTurnBackTrip>> = emptyMap()
        private var trafficParts: TrafficPartsBox = TrafficPartsBox()
        private var paths: PathMemo = PathMemo()
        private var curves: Map<CurveQuery, Any?> = emptyMap()
        private var runTrips: Map<RunTripQuery, Any?> = emptyMap()
        private var linePlans: Map<LinePlanQuery, List<LinePlanEntry>> = emptyMap()

        val isEmpty: Boolean get() = key == null

        val keepsServices: Boolean get() = serviceKey != null

        /** `RouteMemo.==`: never game state, always equal to any other [RouteMemo]. */
        override fun equals(other: Any?): Boolean = other is RouteMemo

        override fun hashCode(): Int = 0

        /** Lends cached paths and curves when [key] matches (`lend(to:for:)`). */
        fun lend(memo: DirectionMemo, forKey: Key) {
            if (key != forKey) return
            memo.paths = paths.snapshotCopy()
            memo.curves = HashMap(curves)
        }

        /**
         * Decision 138 (TRAFFIC-READ): lends paths/curves when [Key] matches
         * and service-scoped caches when [ServiceKey] matches (`lend(toQuestion:of:)`).
         */
        fun lendToQuestion(memo: DirectionMemo, world: World) {
            if (key != null && key == Key.of(world)) {
                memo.paths = paths.snapshotCopy()
                memo.curves = HashMap(curves)
            }
            if (serviceKey != null && serviceKey == ServiceKey.of(world)) {
                memo.trafficParts = trafficParts
                memo.runTrips = HashMap(runTrips)
                memo.linePlans = HashMap(linePlans)
            }
        }

        /** Lends service-scoped caches when [forKey] matches (`lend(to: DispatchMemo, for: ServiceKey)`). */
        fun lend(memo: DispatchMemoState, forKey: ServiceKey) {
            if (serviceKey != forKey) return
            memo.journeys = journeys.mapValuesTo(HashMap()) { HashMap(it.value) }
            memo.capacityLayouts = HashMap(capacityLayouts)
            memo.capacities = capacities.mapValuesTo(HashMap()) { HashMap(it.value) }
            memo.outerCapacityJourneys = HashMap(outerCapacityJourneys)
            memo.scheduledServices = HashMap(scheduledServices)
            memo.runDepotTrips = HashMap(runDepotTrips)
            memo.directions.trafficParts = trafficParts
            memo.directions.runTrips = HashMap(runTrips)
            memo.directions.linePlans = HashMap(linePlans)
        }

        /** Retains service-scoped caches from [memo] with [ROUTE_MEMO_LIMIT] bounds (`keep(_: DispatchMemo, for: ServiceKey)`). */
        fun keep(memo: DispatchMemoState, forKey: ServiceKey) {
            serviceKey = forKey
            journeys = memo.journeys.mapValues { HashMap(it.value) }
            capacityLayouts = HashMap(memo.capacityLayouts)
            capacities = memo.capacities.mapValues { HashMap(it.value) }
            outerCapacityJourneys = HashMap(memo.outerCapacityJourneys)
            scheduledServices = HashMap(memo.scheduledServices)
            runDepotTrips = if (memo.runDepotTrips.size > ROUTE_MEMO_LIMIT) emptyMap() else HashMap(memo.runDepotTrips)
            val parts = memo.directions.trafficParts
            trafficParts = if (parts.exceedsLimit) TrafficPartsBox() else parts
            runTrips = if (memo.directions.runTrips.size > ROUTE_MEMO_LIMIT) emptyMap() else HashMap(memo.directions.runTrips)
            linePlans = HashMap(memo.directions.linePlans)
        }

        /** Looks up a cached curve regardless of key (`curve(for:)`). Returns `null` if absent, `Kept(value)` if present. */
        fun curve(query: CurveQuery): DepotEngine.Kept<Any>? =
            if (query in curves) DepotEngine.Kept(curves[query]) else null

        /** Retains route-scoped caches from [memo] with [ROUTE_MEMO_LIMIT] bounds (`keep(_: DirectionMemo, for: Key)`). */
        fun keep(memo: DirectionMemo, forKey: Key) {
            key = forKey
            paths = if (memo.paths.foundCount > ROUTE_MEMO_LIMIT) PathMemo() else memo.paths.snapshotCopy()
            curves = if (memo.curves.size > ROUTE_MEMO_LIMIT) emptyMap() else HashMap(memo.curves)
        }
    }

    /** External callbacks for route preferences, passing continuations, and train ways. */
    interface Context {
        /** `preferredPath(from:preference:length:memo:)`. */
        fun preferredPath(
            world: World,
            from: EmptyRunPlatPosition,
            preference: LineRoutePreferenceEngine.LineRoutePreference,
            length: Long,
            paths: PathMemo,
        ): EmptyRunPlatPath? = null

        /** `hasRoutePreferences(_:on:)`. */
        fun hasRoutePreferences(world: World, train: DeadlockDetTrain, line: LineConfig): Boolean = false

        /** `legRoutePreferences(for:on:paths:)`. */
        fun legRoutePreferences(
            world: World,
            train: DeadlockDetTrain,
            line: LineConfig,
            paths: PathMemo,
        ): List<LineRoutePreferenceEngine.LineRoutePreference?> = emptyList()

        /**
         * `passingContinuation(from:to:)` (`Deadlock.swift`): tries [from] then
         * turned round for a positive-distance default path to [toStation].
         */
        fun passingContinuation(world: World, from: EmptyRunPlatPlacement, toStation: Long): Continuation? {
            for (start in listOf(from, ServicePathEngine.turnedRound(world.pathsWorld, from))) {
                val found = ServicePathEngine.path(world.pathsWorld, start.position, toStation, start.length)
                if (found != null && found.distance > 0L) return Continuation(start, found)
            }
            return null
        }

        /**
         * `ways(of:)` (`RouteFollowing.swift`): traversals of [train]'s body
         * stretches plus its route stretches.
         */
        fun ways(world: World, train: DeadlockDetTrain): Set<InterlockingTraversal> {
            val result = LinkedHashSet<InterlockingTraversal>()
            for (stretch in world.base.bodyStretches(train)) result += stretch.traversal
            val route = world.network.routeStretches(train.position, train.remainingEdges, train.movementEnd)
            for (stretch in route.stretches) result += stretch.traversal
            return result
        }
    }

    /** Default [Context] when lines have no physical route preferences. */
    val DEFAULT_CONTEXT: Context = object : Context {}

    // endregion

    // region Question memos & WorldAnswers

    /** A fresh [DirectionMemo] lent what [world.routeMemo] kept (`questionMemo()`). */
    fun questionMemo(world: World): DirectionMemo {
        val memo = DirectionMemo()
        world.routeMemo.lendToQuestion(memo, world)
        return memo
    }

    /**
     * Decision 1254: a fresh [DispatchMemoState] lent both question routes and
     * service memos (`questionDispatchMemo()`).
     */
    fun questionDispatchMemo(world: World): DispatchMemoState {
        val memo = DispatchMemoState()
        world.routeMemo.lendToQuestion(memo.directions, world)
        if (world.routeMemo.keepsServices) {
            world.routeMemo.lend(memo, RouteMemo.ServiceKey.of(world))
        }
        return memo
    }

    /** Whether [memo]'s [WorldAnswers] still match [world] and [memo]'s holders (`answersHold(_:)`). */
    fun answersHold(world: World, memo: DirectionMemo): Boolean {
        val key = memo.answers.key ?: return false
        return memo.answers.stamp == memo.holderChanges &&
            key.now == world.now &&
            key.hasStepTraffic == (memo.stepTraffic != null) &&
            key.trains == world.trains &&
            key.lines == world.lines
    }

    /** Resets [memo]'s [WorldAnswers] to [world] and current holders when stale (`settleAnswers(_:)`). */
    fun settleAnswers(world: World, memo: DirectionMemo) {
        if (answersHold(world, memo)) return
        memo.answers = WorldAnswers(
            key = WorldAnswers.Key(
                trains = world.trains,
                lines = world.lines,
                now = world.now,
                hasStepTraffic = memo.stepTraffic != null,
            ),
            stamp = memo.holderChanges,
        )
    }

    // endregion

    // region Direction walking and plans

    private data class DirectionState(
        val placement: EmptyRunPlatPlacement,
        val stop: Int,
    )

    /**
     * Traversals the head of a train at [start] enters along [path], plus the
     * edge it stands on if it advances along it; empty when distance is 0
     * (`directions(of:from:)`).
     */
    internal fun directions(world: World, path: EmptyRunPlatPath, start: EmptyRunPlatPlacement): Set<InterlockingTraversal> {
        if (path.distance <= 0L) return emptySet()
        val run = start.position.traversal
        val offset = start.position.offset
        val result = path.traversals.toCollection(LinkedHashSet())
        val edgeLength = requireNotNull(world.network.edge(run.edge)) { "Unknown edge ${run.edge}." }.length
        val end = if (path.traversals.isEmpty()) path.end ?: edgeLength else edgeLength
        if (end > offset) result += run
        return result
    }

    private data class LegResult(
        val directions: Set<InterlockingTraversal>,
        val place: EmptyRunPlatPlacement,
        val stop: Int,
    )

    /**
     * Walks [plan] from [start] standing for [stop] until state repeats or is
     * unroutable (`walkedDirections(_:from:stop:paths:)`).
     */
    internal fun walkedDirections(
        world: World,
        plan: Plan,
        start: EmptyRunPlatPlacement,
        stop: Int,
        paths: PathMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Set<InterlockingTraversal> {
        val result = LinkedHashSet<InterlockingTraversal>()
        var place = start
        var currentStop = stop
        val visited = HashSet<DirectionState>()
        while (visited.add(DirectionState(place, currentStop))) {
            val step = leg(world, plan, place, currentStop, paths, context) ?: break
            result += step.directions
            place = step.place
            currentStop = step.stop
        }
        return result
    }

    /** One leg of [plan] from [start] at [stop] (`leg(of:from:stop:paths:)`). */
    private fun leg(
        world: World,
        plan: Plan,
        start: EmptyRunPlatPlacement,
        stop: Int,
        paths: PathMemo,
        context: Context,
    ): LegResult? {
        val next = if (stop + 1 == plan.calls.size) 0 else stop + 1
        if (next == 0 && !plan.repeats) return null
        var from = if (plan.calls[stop].reverses) ServicePathEngine.turnedRound(world.pathsWorld, start) else start
        val preference = if (stop in plan.routes.indices) plan.routes[stop] else null
        var chosen = preference?.let { context.preferredPath(world, from.position, it, plan.length, paths) }
            ?: ServicePathEngine.path(world.pathsWorld, from.position, plan.calls[next].station, plan.length, paths.search)
        if (chosen == null && plan.intermediateTurnbacks && stop > 0 && stop < plan.calls.size - 1 && !plan.calls[stop].reverses) {
            from = ServicePathEngine.turnedRound(world.pathsWorld, from)
            chosen = preference?.let { context.preferredPath(world, from.position, it, plan.length, paths) }
                ?: ServicePathEngine.path(world.pathsWorld, from.position, plan.calls[next].station, plan.length, paths.search)
        }
        val path = chosen ?: return null
        return LegResult(
            directions = directions(world, path, from),
            place = ServicePathEngine.placementAfter(world.pathsWorld, from, path),
            stop = next,
        )
    }

    /**
     * Decision 344: a line plan's traversals from every fitting berth of its
     * first call, and the traversals taken only by one berth's first leg
     * (`plannedDirections(_:memo:)`).
     */
    internal fun plannedDirections(
        world: World,
        plan: Plan,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Planned {
        memo.plans[plan]?.let { return it }
        var planned = Planned()
        val first = plan.calls.firstOrNull()
        if (first != null) {
            val firstLegs = ArrayList<Set<InterlockingTraversal>>()
            val later = LinkedHashSet<InterlockingTraversal>()
            for (berth in ServicePathEngine.berths(world.pathsWorld, first.station, plan.length)) {
                val place = EmptyRunPlatPlacement(
                    position = EmptyRunPlatPosition(berth.traversal, berth.offset),
                    trailEdges = emptyList(),
                    length = plan.length,
                )
                val step = leg(world, plan, place, 0, memo.paths, context) ?: continue
                firstLegs += step.directions
                later += walkedDirections(world, plan, step.place, step.stop, memo.paths, context)
            }
            val legsTaking = LinkedHashMap<InterlockingTraversal, Int>()
            for (firstLeg in firstLegs) {
                for (traversal in firstLeg) {
                    legsTaking[traversal] = (legsTaking[traversal] ?: 0) + 1
                }
            }
            val allDirections = LinkedHashSet<InterlockingTraversal>(later)
            allDirections += legsTaking.keys
            val uniqueDepartures = legsTaking.entries
                .filter { it.value == 1 && it.key !in later }
                .mapTo(LinkedHashSet()) { it.key }
            planned = Planned(directions = allDirections, departures = uniqueDepartures)
        }
        memo.plans[plan] = planned
        return planned
    }

    /**
     * Running service traversals from where [train] currently stands, cached in
     * a 4-entry per-train LRU (`serviceDirections(of:memo:)`).
     */
    internal fun serviceDirections(
        world: World,
        train: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Set<InterlockingTraversal> {
        memo.serviceDirections[train.id]?.firstOrNull { it.train == train }?.let { return it.directions }
        val worked = workedOutServiceDirections(world, train, memo, context)
        val known = memo.serviceDirections.getOrPut(train.id) { ArrayList() }
        known.add(0, CachedServiceDirections(train, worked))
        if (known.size > TRAIN_LRU_LIMIT) known.removeAt(known.lastIndex)
        return worked
    }

    private fun workedOutServiceDirections(
        world: World,
        train: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context,
    ): Set<InterlockingTraversal> {
        val execution = train.execution ?: return emptySet()
        var start = train.placement ?: return emptySet()
        val line = world.assignedLine(train.id)
        val routes = if (line != null && context.hasRoutePreferences(world, train, line)) {
            context.legRoutePreferences(world, train, line, memo.paths)
        } else {
            emptyList()
        }
        val plan = Plan(
            calls = train.timetable.map { Call(station = it.station, reverses = it.reverses) },
            length = train.length,
            repeats = train.timetablePeriod != null,
            routes = routes,
        )
        val result = LinkedHashSet<InterlockingTraversal>()
        val stop: Int
        when (execution) {
            is EmptyRunPlatExecution.WaitingAtStop -> {
                stop = execution.stop
            }
            is EmptyRunPlatExecution.TravellingToStop -> {
                val next = execution.stop
                val moving = world.network.routeStretches(train.position, train.remainingEdges, train.movementEnd)
                    .stretches
                    .filter { it.to > it.from }
                    .map { it.traversal }
                result += moving
                val ahead = world.base.pathAhead(train)
                val end = if (ahead.size == train.remainingEdges.size) train.movementEnd else null
                start = ServicePathEngine.placementAfter(
                    world.pathsWorld,
                    start,
                    EmptyRunPlatPath(traversals = ahead, end = end, distance = 0L),
                )
                val travel = Travel(plan = plan, moving = moving, end = start, call = next)
                memo.travels[travel]?.let { return it }
                val ordinary = ServicePathEngine.path(
                    world.pathsWorld,
                    start.position,
                    plan.calls[next].station,
                    plan.length,
                    memo.paths.search,
                )
                val continuation = ordinary?.let { Continuation(start, it) }
                    ?: context.passingContinuation(world, start, plan.calls[next].station)
                if (continuation == null) {
                    memo.travels[travel] = result
                    return result
                }
                result += directions(world, continuation.path, continuation.start)
                start = ServicePathEngine.placementAfter(world.pathsWorld, continuation.start, continuation.path)
                val walk = Walk(plan = plan, start = start, stop = next)
                val walked = memo.walks[walk] ?: walkedDirections(world, plan, start, next, memo.paths, context)
                memo.walks[walk] = walked
                val all = LinkedHashSet<InterlockingTraversal>(result)
                all += walked
                memo.travels[travel] = all
                return all
            }
        }
        val walk = Walk(plan = plan, start = start, stop = stop)
        memo.walks[walk]?.let { known ->
            val combined = LinkedHashSet<InterlockingTraversal>(result)
            combined += known
            return combined
        }
        val walked = walkedDirections(world, plan, start, stop, memo.paths, context)
        memo.walks[walk] = walked
        result += walked
        return result
    }

    // endregion

    // region Opposing traffic protection

    /**
     * Decision 57: opposing traversals protected by other running services and
     * line plans with another placed train (`opposingServiceTraversals(for:memo:)`).
     */
    fun opposingServiceTraversals(
        world: World,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Set<InterlockingTraversal> {
        val known = memo.opposing[candidate.id]
        if (known != null && known.candidate == candidate && known.trains == world.trains) {
            return known.traversals
        }
        val traversals = workedOutOpposingServiceTraversals(world, candidate, memo, context)
        memo.opposing[candidate.id] = CachedOpposing(world.trains, candidate, traversals)
        return traversals
    }

    private fun workedOutOpposingServiceTraversals(
        world: World,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context,
    ): Set<InterlockingTraversal> {
        val parts = opposingParts(world, candidate, memo, context)
        val directions = LinkedHashSet<InterlockingTraversal>()
        for (part in parts.directions) directions += part
        return directions
            .mapTo(LinkedHashSet()) { EmptyRunPlatNetwork.reverseTraversal(it) }
            .filterTo(LinkedHashSet()) { it !in parts.defaultWays }
    }

    /**
     * Decomposed opposing traversals (`opposingParts(for:memo:)`).
     */
    fun opposingParts(
        world: World,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): OpposingParts {
        val known = memo.opposingParts[candidate.id]
        if (known != null && known.candidate == candidate && known.trains == world.trains) {
            return known.parts
        }
        val parts = workedOutOpposingParts(world, candidate, memo, context)
        memo.opposingParts[candidate.id] = CachedOpposingParts(world.trains, candidate, parts)
        return parts
    }

    /**
     * Decision 1626: stricter check for waiting out on the line — includes
     * candidate's own running service, every pattern of its line, and all other
     * placed trains' current bodies and paths (`hasOpposingTraffic(_:for:memo:)`).
     */
    fun hasOpposingTraffic(
        world: World,
        reverse: Set<InterlockingTraversal>,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Boolean {
        val parts = opposingParts(world, candidate, memo, context)
        if (parts.directions.any { dir -> dir.any { it in reverse } }) return true
        if (serviceDirections(world, candidate, memo, context).any { it in reverse }) return true
        val line = world.assignedLine(candidate.id)
        if (line != null) {
            for (service in 0 until line.serviceCount) {
                for (plan in linePlans(world, line, service, candidate.length, memo, context)) {
                    if (plan.planned.directions.any { it in reverse }) return true
                }
            }
        }
        return world.trains.any { other ->
            other.id != candidate.id && other.position != null &&
                context.ways(world, other).any { it in reverse }
        }
    }

    /**
     * Decision 1235 (TICK-PERF-2): opposing parts kept in a separate slot for
     * scheduled berth path queries (`berthOpposingParts(for:memo:)`).
     */
    fun berthOpposingParts(
        world: World,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): OpposingParts {
        val known = memo.berthOpposingParts[candidate.id]
        if (known != null && known.candidate == candidate && known.trains == world.trains) {
            return known.parts
        }
        val parts = workedOutOpposingParts(world, candidate, memo, context)
        memo.berthOpposingParts[candidate.id] = CachedOpposingParts(world.trains, candidate, parts)
        return parts
    }

    private fun workedOutOpposingParts(
        world: World,
        candidate: DeadlockDetTrain,
        memo: DirectionMemo,
        context: Context,
    ): OpposingParts {
        val directions = ArrayList<Set<InterlockingTraversal>>()
        val departures = LinkedHashMap<Int, DepartureSpec>()
        val placed = HashMap<Long, Long>()
        for (train in world.trains) {
            if (train.id == candidate.id || train.position == null) continue
            directions += serviceDirections(world, train, memo, context)
            placed[train.id] = train.length
        }
        for (line in world.lines) {
            for (service in 0 until line.serviceCount) {
                val lengths = line.trainsOfService(service).mapNotNullTo(LinkedHashSet()) { placed[it] }.sorted()
                if (lengths.isEmpty()) continue
                val planned = lengths.map { linePlans(world, line, service, it, memo, context) }
                val planCount = planned.firstOrNull()?.size ?: 0
                for (planIndex in 0 until planCount) {
                    for (plans in planned) {
                        val entry = plans[planIndex]
                        if (entry.planned.departures.isNotEmpty() && entry.first != null) {
                            departures[directions.size] = DepartureSpec(entry.first, entry.planned.departures)
                        }
                        directions += entry.planned.directions
                    }
                }
            }
        }
        val defaultWays = world.network.routeStretches(candidate.position, candidate.remainingEdges, candidate.movementEnd)
            .stretches
            .filter { it.to > it.from }
            .mapTo(LinkedHashSet()) { it.traversal }
        return OpposingParts(directions = directions, defaultWays = defaultWays, departures = departures)
    }

    /**
     * Decision 878: cached plans of [line]'s [service] for [length]
     * (`linePlans(of:service:length:memo:)`).
     */
    internal fun linePlans(
        world: World,
        line: LineConfig,
        service: Int,
        length: Long,
        memo: DirectionMemo,
        context: Context = DEFAULT_CONTEXT,
    ): List<LinePlanEntry> {
        val query = LinePlanQuery(line.id, service, length)
        val known = memo.linePlans[query]
        if (known != null) {
            world.answerAudit?.let { audit ->
                audit.checked += 1
                val again = plans(world, line, service).map { makePlan ->
                    val plan = makePlan(length)
                    LinePlanEntry(plannedDirections(world, plan, memo, context), plan.calls.firstOrNull()?.station)
                }
                require(again == known) {
                    "a line's plans kept are not the plans worked out again"
                }
            }
            return known
        }
        val worked = plans(world, line, service).map { makePlan ->
            val plan = makePlan(length)
            LinePlanEntry(plannedDirections(world, plan, memo, context), plan.calls.firstOrNull()?.station)
        }
        memo.linePlans[query] = worked
        return worked
    }

    /**
     * Plans of [line]'s [service] (both ways round a ring, or out and back)
     * (`plans(of:service:)`).
     */
    internal fun plans(world: World, line: LineConfig, service: Int): List<(Long) -> Plan> {
        val orders: List<List<Int>> = if (line.isRing) {
            EmptyRunPlatRingDirection.entries.map { line.ringCalls(it) }
        } else {
            val baseCalls = line.callsOfService(service)
            listOf(baseCalls + baseCalls.dropLast(1).reversed())
        }
        val routes = line.routesOfService(service)
        val turnbacks = world.isTrafficControlEnabled && !line.isRing
        return orders.map { order ->
            val calls = order.mapIndexed { index, stopIndex ->
                Call(
                    station = line.stops[stopIndex],
                    reverses = !line.isRing && (index == order.size / 2 || index == order.size - 1),
                )
            }
            val preferences: List<LineRoutePreferenceEngine.LineRoutePreference?> = if (routes.isEmpty()) {
                emptyList()
            } else {
                order.zipWithNext { a, b -> LineRoutePreferenceEngine.preference(routes, a, b) } + null
            }
            { length: Long ->
                Plan(
                    calls = calls,
                    length = length,
                    repeats = true,
                    routes = preferences,
                    intermediateTurnbacks = turnbacks,
                )
            }
        }
    }

    // endregion

    // region One-way empty-run rules and first-call exemptions

    /**
     * Decision 527: traversals [line]'s plans take one way only, reversed
     * (`oneWayAgainst(_:length:)`).
     */
    fun oneWayAgainst(
        world: World,
        line: LineConfig,
        length: Long,
        context: Context = DEFAULT_CONTEXT,
    ): Set<InterlockingTraversal> {
        val memo = DirectionMemo()
        val planned = LinkedHashSet<InterlockingTraversal>()
        for (service in 0 until line.serviceCount) {
            for (makePlan in plans(world, line, service)) {
                planned += plannedDirections(world, makePlan(length), memo, context).directions
            }
        }
        return planned
            .filter { EmptyRunPlatNetwork.reverseTraversal(it) !in planned }
            .mapTo(LinkedHashSet()) { EmptyRunPlatNetwork.reverseTraversal(it) }
    }

    /**
     * Decision 1170: edges [line]'s plans run along either way for [length]
     * (`plannedEdges(of:length:)`).
     */
    fun plannedEdges(
        world: World,
        line: LineConfig,
        length: Long,
        context: Context = DEFAULT_CONTEXT,
    ): Set<Long> {
        val memo = DirectionMemo()
        val edges = LinkedHashSet<Long>()
        for (service in 0 until line.serviceCount) {
            for (makePlan in plans(world, line, service)) {
                for (traversal in plannedDirections(world, makePlan(length), memo, context).directions) {
                    edges += traversal.edge
                }
            }
        }
        return edges
    }

    /**
     * Decision 527: for a deadheading train of a line with runs when traffic
     * control is off, traversals its line takes only the other way, cached in
     * [memo]; `null` otherwise (`lineAgainst(for:memo:)`).
     */
    fun lineAgainst(
        world: World,
        train: DeadlockDetTrain,
        memo: PathMemo,
        context: Context = DEFAULT_CONTEXT,
    ): Set<InterlockingTraversal>? {
        if (!train.isDeadheading || world.isTrafficControlEnabled || !world.followsRealTimetable(train)) return null
        val line = world.lines.firstOrNull { train.id in it.trains } ?: return null
        val key = LineAgainstKey(line.id, train.length)
        memo.against[key]?.let { return it }
        val against = oneWayAgainst(world, line, train.length, context)
        memo.against[key] = against
        return against
    }

    /**
     * Decisions 527 and 547: reroutes [path] off [against] (and off [standing]
     * where another way serves), or `null` if [path] already avoids [against]
     * or no alternative exists (`lineDirectionPath(_:from:toStation:for:against:avoiding:)`).
     */
    fun lineDirectionPath(
        world: World,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        toStation: Long,
        train: DeadlockDetTrain,
        against: Set<InterlockingTraversal>,
        avoidingStanding: Set<Long> = emptySet(),
    ): EmptyRunPlatPath? {
        if (path.traversals.none { it in against }) return null
        val clear = if (avoidingStanding.isNotEmpty()) {
            ServicePathEngine.pathAvoidingEdges(
                world = world.pathsWorld,
                start = start,
                id = toStation,
                length = train.length,
                forbidden = against,
                avoiding = avoidingStanding,
            )
        } else {
            ServicePathEngine.pathAvoiding(
                world = world.pathsWorld,
                start = start,
                id = toStation,
                length = train.length,
                blocked = emptySet(),
                forbidden = against,
            )
        }
        if (clear != null) return clear
        // Decision 2576: fall back to penalising wrong-way traversals when no
        // route avoids `against` completely (e.g. leaving a single-lead depot).
        return ServicePathEngine.pathPenalising(
            world = world.pathsWorld,
            start = start,
            id = toStation,
            length = train.length,
            penalising = against,
            avoiding = avoidingStanding,
        )
    }

    /**
     * Decision 344: traversals of [path] into [toStation] whose opposites are
     * taken solely by single-berth first-call departures from [toStation]
     * (`firstCallTraversals(along:to:parts:)`).
     */
    fun firstCallTraversals(
        path: EmptyRunPlatPath,
        toStation: Long,
        parts: OpposingParts,
    ): Set<InterlockingTraversal> {
        val departures = parts.departures.filterValues { it.station == toStation }
        if (departures.isEmpty()) return emptySet()
        return path.traversals.filterTo(LinkedHashSet()) { traversal ->
            val opposite = EmptyRunPlatNetwork.reverseTraversal(traversal)
            if (departures.values.none { opposite in it.traversals }) return@filterTo false
            parts.directions.indices.none { index ->
                opposite in parts.directions[index] && departures[index]?.traversals?.contains(opposite) != true
            }
        }
    }

    // endregion
}
