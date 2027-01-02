package io.github.a91453.railwaygame

/*
 * Decision 2196 (Android 1:1 port of ARCHITECTURE decision 60 and those after
 * it): `Sources/GameCore/Railway/ScheduledTraffic.swift`, rule for rule, over
 * plain values.
 *
 * Where each running service passes and calls, and when; where two of them
 * would meet on single track or one would catch another, which waits, where
 * and until when; and the way a waiting train is sent. Beside it
 * [ScheduledOvertakeTracksEngine] says which track it can wait on, and
 * [HeadwayOvertakeEngine] plans the overtakes of trains sent by headway.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * world; whole numbers only. Where Swift traps on overflow this throws
 * [ArithmeticException], and where Swift saturates so does this. Swift's plans
 * and parts are values: here a [TrafficPlan] is copied where one is kept.
 * Change iOS first: the tests lock the Swift source.
 */

/** Meets and overtakes planned between services from their timetables (`ScheduledTraffic.swift`). */
internal object ScheduledTrafficEngine {
    /** The most seconds past its departure a train is held for an overtake (`timetabledOvertakeHold`). */
    const val TIMETABLED_OVERTAKE_HOLD: Long = 300L

    /** What a platform track of a station costs a train meant for another (`trafficStationPenalty`). */
    const val STATION_PENALTY: Long = 25_600L

    /** What the wrong sort of track costs it (`trafficMismatchPenalty`). */
    const val MISMATCH_PENALTY: Long = 51_200L

    /** How much longer than the shortest a way may be, 400 m (`detourAllowance`). */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /** How many shapes of a train's service are kept (`TrafficParts.keptShapes`). */
    const val KEPT_SHAPES: Int = 2

    /** How many runs' points, and services' directions, are kept at least (`TrafficParts.leastKeptRuns`, decision 2606). */
    const val LEAST_KEPT_RUNS: Int = 256

    /** How many times a plan's meets and its overtakes are worked over. */
    private const val ROUNDS: Int = 8

    /** Seconds kept between one train and the next at a station. */
    private const val CLEARANCE: Long = 30L

    /** Seconds two trains' times at a station may lie apart to be a meet there. */
    private const val NEAR: Long = 1_800L

    /** The most seconds a meet may delay a departure. */
    private const val MAXIMUM_SHIFT: Long = 300L

    /** The most seconds an overtake may keep a train at a station. */
    private const val MAXIMUM_STAND: Long = 600L

    // region What the rules read

    /** A train and the station visits it has made (`Train`, `Train.trafficVisits`). */
    data class TrafficTrain(val train: DeadlockDetTrain, val visits: List<HeadwayOvTrafficVisit> = emptyList()) {
        val id: Long get() = train.id
        val length: Long get() = train.length
        val position: EmptyRunPlatPosition? get() = train.position
        val timetable: List<EmptyRunPlatScheduledStop> get() = train.timetable
        val execution: EmptyRunPlatExecution? get() = train.execution

        internal val snapshot: LineRoutePreferenceEngine.TrainSnapshot by lazy {
            LineRoutePreferenceEngine.TrainSnapshot(
                id = TrainID(id),
                length = length,
                timetable = timetable.map { ScheduledStop(StationID(it.station), it.arrival, it.departure, it.reverses) },
            )
        }

        internal val headway: HeadwayOvTrain by lazy {
            HeadwayOvTrain(
                id = id,
                position = position?.let { HeadwayOvPosition(it.traversal, it.offset) },
                movement = HeadwayOvMovement(train.movementEdges, train.movementCursor, train.movementEnd),
                execution = when (val now = execution) {
                    is EmptyRunPlatExecution.WaitingAtStop -> HeadwayOvExecution.WaitingAtStop(now.stop, now.cycle)
                    is EmptyRunPlatExecution.TravellingToStop -> HeadwayOvExecution.TravellingToStop(now.stop, now.cycle)
                    null -> null
                },
                times = train.times?.let { HeadwayOvTimes(it.arrival, it.departure) },
                timetable = timetable.map { HeadwayOvStop(it.station, it.arrival, it.departure) },
                timetablePeriod = train.timetablePeriod,
                isDeadheading = train.isDeadheading,
                trafficVisits = visits,
            )
        }
    }

    /**
     * What the rules read of a `GameWorld`: [ways], the lines with their
     * chosen routes and runs, and the visits each train has made.
     */
    data class World(
        val ways: ServicePathEngine.World,
        val lines: List<LineRoutePreferenceEngine.ServiceLineSnapshot> = emptyList(),
        val visits: Map<Long, List<HeadwayOvTrafficVisit>> = emptyMap(),
    ) {
        val base: DepotEngine.World get() = ways.base
        val network: EmptyRunPlatNetwork get() = ways.network
        val now: GameTime get() = base.now

        val trains: List<TrafficTrain> by lazy { base.trains.map { TrafficTrain(it, visits[it.id].orEmpty()) } }

        fun train(id: Long): TrafficTrain? = base.trainIndex(id)?.let { trains[it] }

        internal val routing: LineRoutePreferenceEngine.WorldSnapshot by lazy {
            LineRoutePreferenceEngine.WorldSnapshot(
                network = LineRoutePreferenceEngine.NetworkSnapshot(
                    nodes = ways.geometry.nodes.map { node ->
                        LineRoutePreferenceEngine.Node(
                            TrackNodeID(node.id),
                            node.ends.map { end -> LineRoutePreferenceEngine.NodeEnd(TrackEdgeID(end.edge), end.direction, end.exits.map(::TrackEdgeID)) },
                        )
                    },
                    edges = ways.geometry.edges.map {
                        LineRoutePreferenceEngine.Edge(TrackEdgeID(it.id), TrackNodeID(it.from), TrackNodeID(it.to), ways.length(it.id))
                    },
                    platforms = network.platforms.map(TrackPlatform::fromEmptyRunPlat),
                ),
                lines = lines,
                keepLeft = ways.keepLeft,
                flexDispatch = base.flexDispatch,
            )
        }

        internal val headway: HeadwayOvWorld by lazy {
            HeadwayOvWorld(
                lines = lines.map { line ->
                    HeadwayOvLine(line.trains.map { it.rawValue }, line.patterns.map { pattern -> pattern.trains.map { it.rawValue } }, line.hasRuns)
                },
                keepLeft = ways.keepLeft,
                isTrafficControlEnabled = base.isTrafficControlEnabled,
                blockSections = base.blockSections,
            )
        }

        internal val resources: TrackResourcesNetwork by lazy {
            TrackResourcesNetwork(
                nodes = routing.network.nodes.map { node ->
                    TrackResourcesNode(node.id, node.ends.map { TrackResourcesNodeEnd(it.edge, it.exits) })
                },
                edges = routing.network.edges.map { TrackResourcesEdge(it.id, it.from, it.to, it.length) },
                platforms = routing.network.platforms,
            )
        }
    }

    /** The rules of other files a wait is weighed by, answered by whoever asks. */
    interface Context {
        /** The ways the services against a train go, and those it goes itself (`berthOpposingParts(for:memo:)`). */
        fun berthOpposingParts(world: World, train: TrafficTrain, memo: Memo): OpposingParts

        /** The route a train asks for and does not have, or `null` (`waitingRoute(of:memo:)`). */
        fun waitingRoute(world: World, train: TrafficTrain, memo: Memo): WaitingRoute?

        /** Whether it could move even one unit on the track it has (`travelling(_:distance:memo:)` against where it is). */
        fun canMove(world: World, train: TrafficTrain, memo: Memo): Boolean

        /** The train holding track it must have before it moves on (`holder(of:except:holders:)` of `envelopeCover(of:memo:)`). */
        fun holderAhead(world: World, train: TrafficTrain, memo: Memo): Long?

        /** Whether it would leave stop [stop] of [cycle] with no way to go (`leaving(_:stop:cycle:memo:)` is `.noRoute`). */
        fun leavesWithoutRoute(world: World, train: TrafficTrain, stop: Int, cycle: Long, memo: Memo): Boolean
    }

    data class OpposingParts(val directions: List<Set<InterlockingTraversal>>, val defaultWays: Set<InterlockingTraversal>)

    data class WaitingRoute(val departs: Boolean)

    // endregion

    // region The plan

    /** A station a service calls at or passes (`TrafficPoint`). */
    data class TrafficPoint(
        val station: Long,
        val stop: Int,
        val cycle: Long,
        val arrival: Long,
        val departure: Long,
        val calls: Boolean,
        val berth: EmptyRunPlatBerth,
        /** From the point before. */
        val distance: Long,
        /** On to the call it is on the way to. */
        val onward: Long,
        /** From the call before. */
        val along: Long = 0L,
        /** The speed limits of the leg it is on, from the call before. */
        val legLimits: List<TrackSpeedLimit> = emptyList(),
    )

    /** A train and the points of its service (`TrafficService`). */
    data class TrafficService(val train: TrafficTrain, val points: List<TrafficPoint>) {
        internal val routed: LineRoutePreferenceEngine.TrafficService by lazy {
            LineRoutePreferenceEngine.TrafficService(train.snapshot, points.map(::routed))
        }

        internal fun toHeadway(): HeadwayOvService = HeadwayOvService(
            train.headway,
            points.map {
                HeadwayOvPoint(it.station, it.stop, it.cycle, it.arrival, it.departure, it.calls, HeadwayOvBerth(it.berth.traversal), it.distance)
            },
        )
    }

    private fun routed(point: TrafficPoint): LineRoutePreferenceEngine.TrafficPoint =
        LineRoutePreferenceEngine.TrafficPoint(StationID(point.station), point.stop, point.calls, point.berth)

    /** An overtake that could be planned (`TrafficOvertakeProposal`). */
    data class Proposal(
        val slow: Int,
        val fast: Int,
        val point: Int,
        val fastPoint: Int,
        val departure: Long,
        val need: Long,
        val hold: Long? = null,
    )

    /** Track from one station to another (`TrafficSection`). */
    data class Section(val from: Long, val to: Long)

    /** What whether a train can stand aside depends on (`TrafficSidingQuery`). */
    data class SidingQuery(val station: Long, val main: EmptyRunPlatBerth, val next: Long, val length: Long)

    /** A train's timetable as the points of its service depend on it (`TrafficParts.Run`). */
    data class Run(
        val train: Long,
        val cycle: Long,
        val timetable: List<EmptyRunPlatScheduledStop>,
        val period: Long?,
        val length: Long,
        val performance: TrainPerformance,
    )

    /** What the ways a service goes along track depend on (`TrafficParts.Nominal`). */
    data class Nominal(val train: Long, val length: Long, val timetable: List<EmptyRunPlatScheduledStop>, val points: List<Point>) {
        data class Point(val station: Long, val stop: Int, val calls: Boolean, val berth: EmptyRunPlatBerth)
    }

    /** A berth asked about at a point of a service, with the train's trail when it stands there (`TrafficParts.KeptQuery`). */
    data class KeptQuery(val point: Int, val berth: EmptyRunPlatBerth, val trail: List<Long>?)

    /** A service's calls and points without their times (`TrafficParts.Shape`). */
    data class Shape(val length: Long, val stops: List<Stop>, val points: List<Point>) {
        data class Stop(val station: Long, val reverses: Boolean)

        data class Point(val station: Long, val stop: Int, val calls: Boolean, val berth: EmptyRunPlatBerth, val distance: Long)

        constructor(service: TrafficService) : this(
            service.train.length,
            service.train.timetable.map { Stop(it.station, it.reverses) },
            service.points.map { Point(it.station, it.stop, it.calls, it.berth, it.distance) },
        )
    }

    /** What has been worked out of one shape of a train's service (`TrafficParts.Kept`). */
    class KeptService(val run: Run, val shape: Shape) {
        internal val tracks: MutableMap<KeptQuery, DepotEngine.Kept<ScheduledOvertakeTracksEngine.TrafficTrack>> = HashMap()
        internal val directions: MutableMap<KeptQuery, Set<InterlockingTraversal>> = HashMap()
        internal val straight: MutableMap<Int, EmptyRunPlatBerth> = HashMap()
        internal var nominal: Set<InterlockingTraversal>? = null

        internal fun copy(run: Run = this.run): KeptService {
            val other = KeptService(run, shape)
            other.tracks += tracks
            other.directions += directions
            other.straight += straight
            other.nominal = nominal
            return other
        }
    }

    /** The services running and the waits planned between them, with what has been worked out on the way (`TrafficPlan`). */
    class TrafficPlan private constructor(services: List<TrafficService>, waits: List<HeadwayOvScheduledWait>, known: TrafficPlan?) {
        constructor(services: List<TrafficService> = emptyList(), waits: List<HeadwayOvScheduledWait> = emptyList()) : this(services, waits, null)

        val services: MutableList<TrafficService> = services.toMutableList()
        val waits: MutableList<HeadwayOvScheduledWait> = waits.toMutableList()
        internal val tracks: MutableMap<Section, Int> = known?.tracks ?: HashMap()
        internal val moves: MutableMap<ScheduledOvertakeTracksEngine.MoveKey, List<ScheduledOvertakeTracksEngine.TrafficTrack>> =
            known?.moves ?: HashMap()
        internal val movesBySignature: MutableMap<ScheduledOvertakeTracksEngine.MoveSignature, List<ScheduledOvertakeTracksEngine.TrafficTrack>> =
            known?.movesBySignature ?: HashMap()
        internal val sidings: MutableMap<ScheduledOvertakeTracksEngine.MoveKey, List<ScheduledOvertakeTracksEngine.TrafficTrack>> =
            known?.sidings ?: HashMap()
        internal val hasSiding: MutableMap<SidingQuery, Boolean> = known?.hasSiding ?: HashMap()
        internal val nominal: MutableMap<Nominal, Set<InterlockingTraversal>> = known?.nominal ?: HashMap()
        internal val kept: MutableMap<Long, KeptService> = known?.kept ?: HashMap()
        internal var opposite: Map<InterlockingTraversal, Int>? = known?.opposite
        internal val corridors: HashMap<LineRoutePreferenceEngine.TrafficCorridorKey, List<TrackStretch>> =
            known?.corridors ?: HashMap()
        internal val corridorSpecs: HashMap<LineRoutePreferenceEngine.TrafficCorridorSpec, List<TrackStretch>> =
            known?.corridorSpecs ?: HashMap()

        /** Decision 2543: tracks and directions through a station by what they read (`trackSpecs`). */
        internal val trackSpecs: MutableMap<ScheduledOvertakeTracksEngine.TrackSpec, ScheduledOvertakeTracksEngine.TrackAnswers> =
            known?.trackSpecs ?: HashMap()

        // Neither reads a time, so an anchor does not change them.
        internal val routed: LineRoutePreferenceEngine.TrafficPlan by lazy {
            LineRoutePreferenceEngine.TrafficPlan(this.services.map { it.routed }, corridors, corridorSpecs)
        }
        internal val places: HeadwayOvPlan by lazy { toHeadway() }

        internal fun toHeadway(): HeadwayOvPlan = HeadwayOvPlan(services.map { it.toHeadway() }, waits.toList())

        /**
         * Decision 2543: the same plan, its services' trains and its waits to
         * change without changing this one; what has been worked out on the
         * way is the same for both, and kept for both.
         */
        internal fun again(): TrafficPlan = TrafficPlan(services, waits, this)

        /** The same plan, to change without changing this one. */
        fun copy(): TrafficPlan {
            val other = TrafficPlan(services, waits)
            other.tracks += tracks
            other.moves += moves
            other.movesBySignature += movesBySignature
            other.sidings += sidings
            other.hasSiding += hasSiding
            other.nominal += nominal
            kept.mapValuesTo(other.kept) { it.value.copy() }
            other.opposite = opposite
            other.corridors += corridors
            other.corridorSpecs += corridorSpecs
            other.trackSpecs += trackSpecs
            return other
        }
    }

    /** What is kept from one plan to the next while the network and the lines stay as they are (`TrafficParts`). */
    class TrafficParts {
        internal val points: MutableMap<Run, DepotEngine.Kept<List<TrafficPoint>>> = HashMap()
        internal val platformEdges: MutableMap<Long, Set<Long>> = HashMap()
        private val tracks: MutableMap<Section, Int> = HashMap()
        private val hasSiding: MutableMap<SidingQuery, Boolean> = HashMap()
        private val nominal: MutableMap<Nominal, Set<InterlockingTraversal>> = HashMap()
        internal val nominalCount: Int get() = nominal.size
        private val corridorSpecs: MutableMap<LineRoutePreferenceEngine.TrafficCorridorSpec, List<TrackStretch>> = HashMap()
        private val trackSpecs: MutableMap<ScheduledOvertakeTracksEngine.TrackSpec, ScheduledOvertakeTracksEngine.TrackAnswers> = HashMap()
        private val kept: MutableMap<Long, List<KeptService>> = HashMap()
        private var opposite: Pair<List<Run>, Map<InterlockingTraversal, Int>>? = null

        /** Decision 2543: the last plan's meets and overtakes, for the next memo these parts are kept in. */
        internal var core: TrafficCore? = null

        /** Decision 2543: the last plan's pairs (`pairs`). */
        internal var pairs: PairTable = PairTable(emptyList(), emptyList())

        /** Keeps what [plan] worked out (`keep(_:runs:)`). */
        internal fun keep(plan: TrafficPlan, runs: List<Run>) {
            replace(tracks, plan.tracks)
            replace(hasSiding, plan.hasSiding)
            replace(nominal, active(plan.nominal, runs))
            replace(corridorSpecs, plan.corridorSpecs)
            if (plan.trackSpecs.size > ServiceDirectionsEngine.ROUTE_MEMO_LIMIT) trackSpecs.clear() else replace(trackSpecs, plan.trackSpecs)
            for ((id, entry) in plan.kept) kept[id]?.let { kept[id] = listOf(entry.copy()) + it.drop(1) }
            plan.opposite?.let { opposite = runs to it }
        }

        /**
         * Decision 2606: a run's timetable has the day's own times in it, so no
         * run is asked about again once it is over: with more than [mostKept]
         * kept, only the points of [runs], the plan's, stay (`letGo(ofAllBut:)`).
         */
        internal fun letGo(runs: List<Run>) {
            if (points.size <= mostKept(runs.size)) return
            points.keys.retainAll(runs.toHashSet())
        }

        /** [letGo] for the services' directions, by the train and timetable each was worked out for (`active(_:in:)`). */
        private fun active(nominal: Map<Nominal, Set<InterlockingTraversal>>, runs: List<Run>): Map<Nominal, Set<InterlockingTraversal>> {
            if (nominal.size <= mostKept(runs.size)) return nominal
            val timetables = HashMap<Long, List<EmptyRunPlatScheduledStop>>()
            for (run in runs) timetables.putIfAbsent(run.train, run.timetable)
            return nominal.filterKeys { timetables[it.train] == it.timetable }
        }

        /** The most of each kept for a plan of [runs] services (`mostKept(for:)`). */
        private fun mostKept(runs: Int): Int = maxOf(LEAST_KEPT_RUNS, runs * 4)

        /** Puts the shape of [service] first of its train's (`keep(_:run:)`). */
        internal fun keep(service: TrafficService, run: Run) {
            val list = kept[service.train.id].orEmpty()
            if (list.firstOrNull()?.run == run) return
            val shape = Shape(service)
            val same = list.firstOrNull { it.shape == shape }
            kept[service.train.id] = if (same != null) {
                listOf(same.copy(run = run)) + list.filter { it !== same }
            } else {
                (listOf(KeptService(run, shape)) + list).take(KEPT_SHAPES)
            }
        }

        /** Gives [plan] what was kept, for its services to start from. */
        internal fun lend(plan: TrafficPlan, runs: List<Run>) {
            plan.tracks += tracks
            plan.hasSiding += hasSiding
            plan.nominal += nominal
            plan.corridorSpecs += corridorSpecs
            plan.trackSpecs += trackSpecs
            for (service in plan.services) kept[service.train.id]?.firstOrNull()?.let { plan.kept[service.train.id] = it.copy() }
            opposite?.let { (known, counts) -> if (known == runs) plan.opposite = counts }
        }

        private fun <K, V> replace(kept: MutableMap<K, V>, with: Map<K, V>) {
            kept.clear()
            kept += with
        }
    }

    /** What a plan with the headway overtakes depends on (`TrafficPlanKey`). */
    data class PlanKey(val enabled: Boolean, val entries: List<Entry>) {
        data class Entry(
            val id: Long,
            val execution: EmptyRunPlatExecution?,
            val visitedCycle: Long?,
            val arrival: GameTime?,
            val departure: GameTime?,
        )
    }

    /** What a plan's meets and timetabled overtakes depend on (`TrafficCoreKey`). */
    data class CoreKey(val blockSections: Boolean, val entries: List<Entry>) {
        /** Where a train is at the station its timetable begins at. */
        data class Near(
            val position: EmptyRunPlatPosition,
            val trail: List<Long>,
            val rate: Long,
            val edges: List<Long>,
            val cursor: Int,
            val end: Long?,
        )

        data class Entry(val run: Run, val runs: Boolean, val first: Boolean, val near: Near?)
    }

    /** A plan before its headway overtakes, and what it was worked out from (`TrafficCore`). */
    class TrafficCore(val key: CoreKey, val plan: TrafficPlan, val index: PointIndex)

    /** What one step or question works out once (the parts of `DirectionMemo` these rules read and write). */
    open class Memo {
        internal val paths: ServicePathEngine.PathMemo = ServicePathEngine.PathMemo()
        internal val parts: TrafficParts = TrafficParts()
        internal var core: TrafficCore? = null

        /** The step's plan, whatever has moved since (`stepTraffic`). */
        var stepTraffic: TrafficPlan? = null
        internal var traffic: Pair<PlanKey, TrafficPlan>? = null
    }

    // endregion

    // region Points by station

    /** A point of a service of a plan (`TrafficMeetIndex.Found`). */
    data class Found(val service: Int, val point: Int)

    /** Where services call, by the station before or after (`TrafficMeetIndex`). */
    class MeetIndex(plan: TrafficPlan) {
        private val arrivals: Map<Section, List<Found>>
        private val departures: Map<Section, List<Found>>

        init {
            val arrivals = HashMap<Section, MutableList<Found>>()
            val departures = HashMap<Section, MutableList<Found>>()
            for ((n, service) in plan.services.withIndex()) {
                val points = service.points
                for (k in 1 until points.size) {
                    if (!points[k].calls) continue
                    arrivals.getOrPut(Section(points[k - 1].station, points[k].station)) { ArrayList() } += Found(n, k)
                    if (k < points.size - 1) departures.getOrPut(Section(points[k].station, points[k + 1].station)) { ArrayList() } += Found(n, k)
                }
            }
            this.arrivals = arrivals
            this.departures = departures
        }

        /** The calls at [station] of services that come from [from] (`arriving(_:at:from:)`). */
        fun arriving(station: Long, from: Long): List<Found> = arrivals[Section(from, station)].orEmpty()

        /** The calls at [station] of services that go on to [toward] (`leaving(_:at:toward:)`). */
        fun leaving(station: Long, toward: Long): List<Found> = departures[Section(station, toward)].orEmpty()
    }

    /** Every point of a plan at each station, in the order of its services (`TrafficPointIndex`). */
    class PointIndex(plan: TrafficPlan) {
        val meets: MeetIndex = MeetIndex(plan)
        private val byStation: Map<Long, List<Found>> =
            plan.services.flatMapIndexed { n, service -> service.points.mapIndexed { k, point -> point.station to Found(n, k) } }
                .groupBy({ it.first }, { it.second })

        fun pointsAt(station: Long): List<Found> = byStation[station].orEmpty()
    }

    // endregion

    // region Planning

    /** The waits planned now (`scheduledTrafficWaits()`). */
    fun scheduledTrafficWaits(world: World): List<HeadwayOvScheduledWait> = trafficPlan(world).waits.toList()

    /** The wait that keeps train [id] where it stands, or `null` (`scheduledTrafficWait(of:)`). */
    fun scheduledTrafficWait(world: World, id: Long, context: Context, memo: Memo = Memo()): HeadwayOvScheduledWait? {
        val train = world.train(id) ?: return null
        return currentTrafficWait(world, train, trafficPlan(world, memo), context, memo)
    }

    /** `trafficPlanKey()`. */
    fun trafficPlanKey(world: World): PlanKey = PlanKey(
        world.base.isTrafficControlEnabled,
        world.trains.filter { it.position != null }.map {
            PlanKey.Entry(it.id, it.execution, it.visits.lastOrNull()?.cycle, it.train.times?.arrival, it.train.times?.departure)
        },
    )

    /** The plan now, kept in [memo] while no train has stopped or left (`trafficPlan(memo:)`). */
    fun trafficPlan(world: World, memo: Memo = Memo()): TrafficPlan {
        memo.stepTraffic?.let { return it }
        val key = trafficPlanKey(world)
        memo.traffic?.let { (known, plan) -> if (known == key) return plan }
        return workedOut(world, memo).also { memo.traffic = key to it }
    }

    /** The plan worked out from the parts kept in [memo] (`trafficPlan(parts:paths:headwayOvertakes:core:)`). */
    fun workedOut(world: World, memo: Memo, headwayOvertakes: Boolean = true): TrafficPlan {
        if (!world.base.isTrafficControlEnabled) return TrafficPlan()
        val parts = memo.parts
        val services = ArrayList<TrafficService>()
        val runs = ArrayList<Run>()
        for (source in world.trains) {
            if (source.position == null || source.execution == null && source.visits.isEmpty() || source.timetable.size < 2) continue
            val cycle = source.execution?.cycle ?: source.visits.lastOrNull()?.cycle ?: 0L
            val run = Run(source.id, cycle, source.timetable, source.train.timetablePeriod, source.length, source.train.performance)
            val points = parts.points.getOrPut(run) { DepotEngine.Kept(trafficPoints(world, source, cycle, memo.paths)) }.value
            if (points != null && points.size >= 2) {
                val service = TrafficService(source, points)
                services += service
                runs += run
                parts.keep(service, run)
            }
        }
        parts.letGo(runs)
        if (services.size < 2) return TrafficPlan(services)
        val key = CoreKey(world.base.blockSections, services.zip(runs) { service, run -> coreEntry(world, service.train, run, parts) })
        val kept = memo.core ?: parts.core
        val plan: TrafficPlan
        val index: PointIndex
        if (kept != null && kept.key == key) {
            plan = kept.plan.again()
            index = kept.index
            for (i in plan.services.indices) plan.services[i] = plan.services[i].copy(train = services[i].train)
        } else {
            plan = TrafficPlan(services)
            parts.lend(plan, runs)
            index = PointIndex(plan)
            inferTrafficMeets(world, plan, index = index)
            val context = trafficOvertakeContext(world, plan, runs, parts, index)
            for (round in 0 until ROUNDS) if (!planTrafficOvertakes(world, plan, context)) break
            memo.core = TrafficCore(key, plan.again(), index)
            parts.core = memo.core
        }
        if (headwayOvertakes) planHeadwayOvertakes(world, plan, index)
        (memo.core ?: kept)?.plan?.opposite = plan.opposite
        plan.waits.sortWith(TRAFFIC_WAIT_ORDER)
        parts.keep(plan, runs)
        return plan
    }

    private fun coreEntry(world: World, traffic: TrafficTrain, run: Run, parts: TrafficParts): CoreKey.Entry {
        val train = traffic.train
        val first = train.timetable[0].station
        val near = train.position?.takeIf {
            it.traversal.edge in parts.platformEdges.getOrPut(first) { world.network.platformsOf(first).mapTo(HashSet()) { platform -> platform.edge } }
        }?.let { CoreKey.Near(it, train.trailEdges, train.movementRate, train.movementEdges, train.movementCursor, train.movementEnd) }
        return CoreKey.Entry(run, train.execution != null, train.execution?.stop == 0, near)
    }

    /** By train, cycle, stop, station and the other train (`trafficWaitOrder(_:_:)`). */
    val TRAFFIC_WAIT_ORDER: Comparator<HeadwayOvScheduledWait> =
        compareBy({ it.train }, { it.cycle }, { it.stop }, { it.station }, { it.other })

    /** The overtakes of trains sent by headway, added to [plan] (`planHeadwayOvertakes(_:index:)`). */
    private fun planHeadwayOvertakes(world: World, plan: TrafficPlan, index: PointIndex) {
        val planned = HeadwayOvertakeEngine.planHeadwayOvertakes(world.headway, plan.toHeadway(), HeadwayOps(world, plan, index), index::pointsAt)
        plan.waits.clear()
        plan.waits += planned.waits
    }

    /** What [HeadwayOvertakeEngine] asks, answered of [plan], whose services and points are those it is given. */
    private class HeadwayOps(val world: World, val plan: TrafficPlan, val index: PointIndex?) : HeadwayOvOps {
        override fun keptStraightBerth(plan: HeadwayOvPlan, service: Int, at: Int): HeadwayOvBerth =
            HeadwayOvBerth(ScheduledOvertakeTracksEngine.keptStraightBerth(world, this.plan, service, at).traversal)

        override fun trafficHasSiding(point: HeadwayOvPoint, train: HeadwayOvTrain): Boolean {
            val service = plan.services.first { it.train.id == train.id }
            // A leg comes to a station once, so this is the same point.
            val same = service.points.first { it.station == point.station && it.stop == point.stop && it.calls == point.calls }
            return trafficHasSiding(world, same, service.train, plan.hasSiding)
        }

        override fun overtakeTrackFree(plan: HeadwayOvPlan, service: Int, at: Int, departure: Long): Boolean =
            ScheduledOvertakeTracksEngine.overtakeTrackFree(world, this.plan, service, at, departure, index)

        // Only the two rules that turn a moving train aside ask these, and they are not planned from here.
        override fun trafficStraightBerth(service: HeadwayOvService, at: Int): HeadwayOvBerth = throw UnsupportedOperationException()

        override fun scheduledPath(train: HeadwayOvTrain, from: HeadwayOvPosition, toStation: Long, plan: HeadwayOvPlan): HeadwayOvPath =
            throw UnsupportedOperationException()

        override fun reserving(train: HeadwayOvTrain, following: Boolean): HeadwayOvReserving = throw UnsupportedOperationException()
    }

    private fun sameTrafficCorridor(world: World, plan: TrafficPlan, a: Int, i: Int, b: Int, j: Int): Boolean =
        HeadwayOvertakeEngine.sameTrafficCorridor(world.headway, plan.places, a, i, b, j, HeadwayOps(world, plan, null))

    // endregion

    // region A line's chosen routes

    /** What [LineRoutePreferenceEngine] asks of the track, with the paths kept in [paths]. */
    /** The route rules as [LineRoutePreferenceEngine] asks for them; the trip challenge's distances (decision 2440) go by them too. */
    internal class Routing(val ways: ServicePathEngine.World, val paths: ServicePathEngine.PathMemo) : LineRoutePreferenceEngine.RoutingOps {
        override fun path(
            start: TrainPosition,
            toStation: StationID,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>?,
            keepingLeft: Boolean,
            memo: LineRoutePreferenceEngine.PathMemo,
        ): EmptyRunPlatPath? = if (eligible == null) {
            ServicePathEngine.path(ways, plain(start), toStation.rawValue, length, paths)
        } else {
            ServicePathEngine.path(ways, plain(start), toStation.rawValue, length, eligible, keepingLeft, paths)
        }

        override fun trafficPath(
            start: TrainPosition,
            toStation: StationID,
            length: Long,
            only: EmptyRunPlatBerth?,
            keepingLeft: Boolean,
        ): EmptyRunPlatPath? = ServicePathEngine.trafficPath(ways, plain(start), toStation.rawValue, length, only = only, keepingLeft = keepingLeft)

        override fun turnedRound(placement: LineRunsEngine.TrainPlacement): LineRunsEngine.TrainPlacement =
            placed(ServicePathEngine.turnedRound(ways, plain(placement)))

        override fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath): LineRunsEngine.TrainPlacement =
            placed(ServicePathEngine.placementAfter(ways, plain(placement), path))

        private fun plain(position: TrainPosition): EmptyRunPlatPosition =
            (position as TrainPosition.OnEdge).let { EmptyRunPlatPosition(it.traversal, it.offset) }

        private fun plain(placement: LineRunsEngine.TrainPlacement): EmptyRunPlatPlacement =
            EmptyRunPlatPlacement(plain(placement.position), placement.trailEdges.map { it.number }, placement.length)

        private fun placed(placement: EmptyRunPlatPlacement): LineRunsEngine.TrainPlacement = LineRunsEngine.TrainPlacement(
            onEdge(placement.position), placement.trailEdges.map(::TrackEdgeID), placement.length,
        )
    }

    private fun onEdge(position: EmptyRunPlatPosition): TrainPosition.OnEdge = TrainPosition.OnEdge(position.traversal, position.offset)

    /** The route the line of [train] chose from stop [from] to [to] (`routePreference(for:from:to:)`). */
    internal fun routePreference(world: World, train: TrafficTrain, from: Int, to: Int): LineRoutePreferenceEngine.LineRoutePreference? =
        LineRoutePreferenceEngine.routePreference(world.routing, train.snapshot, from, to)

    /** The part of a line's chosen way as far as [berth] at [to], or `null` (`preferredTrafficPath(_:to:from:berth:)`). */
    internal fun preferredTrafficPath(
        world: World,
        service: TrafficService,
        to: TrafficPoint,
        start: EmptyRunPlatPosition,
        berth: EmptyRunPlatBerth,
    ): EmptyRunPlatPath? = LineRoutePreferenceEngine.preferredTrafficPath(
        world.routing, service.routed, routed(to), onEdge(start), berth, Routing(world.ways, ServicePathEngine.PathMemo()),
    )

    private fun preferredTrafficSharesCorridor(world: World, plan: TrafficPlan, a: Int, ai: Int, aj: Int, b: Int, bi: Int, bj: Int): Boolean =
        LineRoutePreferenceEngine.preferredTrafficSharesCorridor(
            world.routing, plan.routed, a, ai, aj, b, bi, bj, Routing(world.ways, ServicePathEngine.PathMemo()),
        )

    // endregion

    // region Where a service passes, and when

    private class Way(val points: List<TrafficPoint>, val distance: Long, val matched: Int)

    private class Passed(val distance: Long, val station: Long, val berth: EmptyRunPlatBerth)

    /**
     * The stations [train] calls at and passes in [cycle], with its time at
     * each: from the berth of the first that follows most of its line's chosen
     * routes, then the shortest way; `null` when it cannot get to them all
     * (`trafficPoints(of:cycle:paths:)`).
     */
    fun trafficPoints(
        world: World,
        train: TrafficTrain,
        cycle: Long,
        paths: ServicePathEngine.PathMemo = ServicePathEngine.PathMemo(),
    ): List<TrafficPoint>? {
        // Decision 2543: every station's berths, asked for once, not again
        // for each leg from each berth of the first call.
        val places = world.base.stations.map { it.id to ServicePathEngine.berths(world.ways, it.id, train.length) }
        var best: Way? = null
        for (berth in ServicePathEngine.berths(world.ways, train.timetable[0].station, train.length)) {
            val way = wayFrom(world, train, cycle, berth, paths, places) ?: continue
            val known = best
            if (known == null || way.matched > known.matched || way.matched == known.matched && way.distance < known.distance) best = way
        }
        return best?.points
    }

    private fun arrival(train: TrafficTrain, stop: Int, cycle: Long): Long = DepotEngine.scheduledArrival(train.train, stop, cycle).seconds

    private fun departure(train: TrafficTrain, stop: Int, cycle: Long): Long = DepotEngine.scheduledDeparture(train.train, stop, cycle).seconds

    private fun wayFrom(
        world: World,
        train: TrafficTrain,
        cycle: Long,
        berth: EmptyRunPlatBerth,
        paths: ServicePathEngine.PathMemo,
        places: List<Pair<Long, List<EmptyRunPlatBerth>>>,
    ): Way? {
        val ways = world.ways
        val length = train.length
        val routing = Routing(ways, paths)
        var placement = EmptyRunPlatPlacement(EmptyRunPlatPosition(berth.traversal, berth.offset), emptyList(), length)
        val points = arrayListOf(
            TrafficPoint(
                train.timetable[0].station, 0, cycle, arrival(train, 0, cycle), departure(train, 0, cycle),
                calls = true, berth = berth, distance = 0L, onward = 0L,
            ),
        )
        var total = 0L
        var matched = 0
        for (stop in 1 until train.timetable.size) {
            if (train.timetable[stop - 1].reverses) placement = ServicePathEngine.turnedRound(ways, placement)
            val target = train.timetable[stop].station
            val preferred = routePreference(world, train, stop - 1, stop)?.let {
                LineRoutePreferenceEngine.preferredPath(world.routing, onEdge(placement.position), it, length, ops = routing)
            }
            val path = preferred ?: ServicePathEngine.path(ways, placement.position, target, length, paths) ?: return null
            if (preferred != null) matched += 1
            val leaves = departure(train, stop - 1, cycle)
            val duration = Math.subtractExact(arrival(train, stop, cycle), leaves)
            val limits = speedLimits(ways, placement, path, train.train.performance.topSpeed)
            val curve = if (duration in 1L..RunningCurveEngine.MAXIMUM_SECONDS && path.distance > 0L) {
                LimitedRunningCurveEngine.runCurve(path.distance, duration * 1_000L, train.train.performance, limits)
            } else {
                null
            }
            if (curve != null) {
                val seen = HashSet<Long>()
                var previous = 0L
                for (p in passed(places, points.last().station, target, trafficStretches(world, placement.position, path))) {
                    if (!seen.add(p.station)) continue
                    val time = Math.addExact(leaves, trafficTime(curve, p.distance))
                    points += TrafficPoint(
                        p.station, stop, cycle, time, time, calls = false, berth = p.berth, distance = p.distance - previous,
                        onward = path.distance - p.distance, along = p.distance, legLimits = limits,
                    )
                    previous = p.distance
                }
            }
            val there = ServicePathEngine.placementAfter(ways, placement, path)
            val last = points.last()
            points += TrafficPoint(
                target, stop, cycle, arrival(train, stop, cycle), departure(train, stop, cycle), calls = true,
                berth = EmptyRunPlatBerth(there.position.traversal, there.position.offset),
                distance = if (last.calls) path.distance else last.onward, onward = 0L, along = path.distance, legLimits = limits,
            )
            placement = there
            total = EmptyRunPlatNetwork.sumOrNull(total, path.distance) ?: return null
        }
        return Way(points, total, matched)
    }

    /** The berths in [places] of stations other than [from] and [target] that [stretches] run past, the nearest first. */
    private fun passed(
        places: List<Pair<Long, List<EmptyRunPlatBerth>>>,
        from: Long,
        target: Long,
        stretches: List<EmptyRunPlatStretch>,
    ): List<Passed> {
        val pass = ArrayList<Passed>()
        for ((station, berths) in places) {
            if (station == from || station == target) continue
            for (place in berths) {
                var before = 0L
                for (stretch in stretches) {
                    if (stretch.traversal == place.traversal && place.offset > stretch.from && place.offset < stretch.to) {
                        pass += Passed(Math.addExact(before, place.offset) - stretch.from, station, place)
                    }
                    before = Math.addExact(before, stretch.to - stretch.from)
                }
            }
        }
        return pass.sortedWith(compareBy({ it.distance }, { it.station }))
    }

    /** `speedLimits(from:along:below:)`. */
    private fun speedLimits(
        ways: ServicePathEngine.World,
        placement: EmptyRunPlatPlacement,
        path: EmptyRunPlatPath,
        below: Long,
    ): List<TrackSpeedLimit> {
        if (!ways.curveSpeedLimits) return emptyList()
        val (traversal, offset) = placement.position
        return ways.speeds.speedLimits(traversal, offset, path.traversals, path.distance, trailing = placement.length, below = below)
    }

    /** The track the head runs over along [path] (`trafficStretches(from:along:)`). */
    internal fun trafficStretches(world: World, position: EmptyRunPlatPosition, path: EmptyRunPlatPath): List<EmptyRunPlatStretch> {
        val traversals = listOf(position.traversal) + path.traversals
        return traversals.mapIndexed { i, traversal ->
            val length = world.ways.length(traversal.edge)
            EmptyRunPlatStretch(
                traversal,
                from = if (i == 0) position.offset else 0L,
                to = if (i == traversals.size - 1) path.end ?: length else length,
            )
        }
    }

    /** The first whole second after leaving that a train has run [distance] by (`trafficTime(on:distance:)`). */
    internal fun trafficTime(curve: LimitedRunningCurveEngine.RunCurve, distance: Long): Long {
        var low = 0L
        var high = curve.duration / 1_000L
        while (low < high) {
            val middle = low + (high - low) / 2L
            if (curve.distance(middle * 1_000L) >= distance) high = middle else low = middle + 1L
        }
        return low
    }

    // endregion

    // region Meets

    private class Meet(val point: Int, val peer: Int, val peerPoint: Int, val time: Long, val shift: Long, val clearance: Long)

    /**
     * Has each service, or only train [id]'s, wait where one coming the other
     * way would still be on the single track ahead (`inferTrafficMeets(_:only:index:)`).
     */
    internal fun inferTrafficMeets(world: World, plan: TrafficPlan, id: Long? = null, index: PointIndex? = null) {
        val meets = index?.meets ?: MeetIndex(plan)
        for (s in plan.services.indices) {
            if (id != null && plan.services[s].train.id != id) continue
            val sidings = HashMap<Int, Boolean>()
            for (round in 0 until ROUNDS) {
                val x = plan.services[s]
                if (x.train.execution == null) break
                val c = meetCandidates(world, plan, s, meets, sidings).firstOrNull { trafficStopBuildable(x, it.point, it.time) } ?: break
                val p = x.points[c.point]
                val y = plan.services[c.peer]
                val q = y.points[c.peerPoint]
                plan.waits += HeadwayOvScheduledWait(
                    x.train.id, p.station, p.stop, p.cycle, y.train.id, q.stop, q.cycle,
                    HeadwayOvWaitKind.MEET, GameTime(c.time), c.clearance,
                )
                plan.services[s] = applyTrafficAnchor(plan.services[s], c.point, c.time)
            }
        }
        inferTrafficDepartureMeets(world, plan, id, meets)
    }

    private fun meetCandidates(world: World, plan: TrafficPlan, s: Int, meets: MeetIndex, sidings: MutableMap<Int, Boolean>): List<Meet> {
        val x = plan.services[s]
        val found = ArrayList<Meet>()
        for (j in 0 until x.points.size - 1) {
            val p = x.points[j]
            for ((peer, k) in meets.arriving(p.station, from = x.points[j + 1].station)) {
                if (peer == s) continue
                val y = plan.services[peer]
                val q = y.points[k]
                val dwell = Math.subtractExact(q.departure, q.arrival)
                val terminal = k == 0 || k == y.points.size - 1
                if (!terminal && dwell < CLEARANCE) continue
                val margin = if (terminal) CLEARANCE else minOf(CLEARANCE, dwell / 3L)
                val previousCall = (k - 1 downTo 0).firstOrNull { y.points[it].calls } ?: continue
                if (minOf(trafficDifference(p.arrival, q.arrival), trafficDifference(p.arrival, q.departure)) > NEAR) continue
                if (!sidings.getOrPut(j) { trafficHasSiding(world, p, x.train, plan.hasSiding) }) continue
                val target = seconds(q.arrival, margin)
                if (p.arrival >= target) continue
                val left = y.points[previousCall]
                val end = (j + 1 until x.points.size).firstOrNull { x.points[it].station == left.station }
                if (!trafficConflict(world, x.points, j, end ?: (x.points.size - 1), q.arrival, left.departure, end != null, plan.tracks)) continue
                val shift = Math.subtractExact(target, p.departure)
                if (shift !in 1L..MAXIMUM_SHIFT) continue
                if (plan.waits.any { waitsAt(it, x.train.id, p) && it.other == y.train.id }) continue
                if (plan.waits.any { it.train == y.train.id && it.other == x.train.id && it.station == p.station }) continue
                found += Meet(j, peer, k, target, shift, margin)
            }
        }
        return found.sortedWith(compareBy({ it.shift }, { it.point }, { plan.services[it.peer].train.id }))
    }

    /** Whether [wait] is of [train] at [point]. */
    private fun waitsAt(wait: HeadwayOvScheduledWait, train: Long, point: TrafficPoint): Boolean =
        wait.train == train && wait.station == point.station && wait.stop == point.stop && wait.cycle == point.cycle

    /**
     * Has a service standing at a call wait for one that passes it there from
     * the single track it would leave by (`inferTrafficDepartureMeets(_:only:meets:)`).
     */
    internal fun inferTrafficDepartureMeets(world: World, plan: TrafficPlan, id: Long?, meets: MeetIndex = MeetIndex(plan)) {
        // As Swift's `for in`: over the services as they were before any of these waits.
        for (x in plan.services.toList()) {
            if (id != null && x.train.id != id) continue
            for (j in 1 until x.points.size) {
                val p = x.points[j]
                if (p.calls) continue
                var peer = x
                var loaded = -1
                for ((y, k) in meets.leaving(p.station, toward = x.points[j - 1].station)) {
                    if (plan.services[y].train.id == x.train.id) continue
                    if (y != loaded) {
                        peer = plan.services[y]
                        loaded = y
                    }
                    departureMeet(world, plan, x, j, peer, k)?.let { wait ->
                        plan.waits += wait
                        plan.services[y] = applyTrafficAnchor(plan.services[y], k, wait.departure.seconds)
                    }
                }
            }
        }
    }

    private fun departureMeet(world: World, plan: TrafficPlan, x: TrafficService, j: Int, peer: TrafficService, k: Int): HeadwayOvScheduledWait? {
        if (peer.train.execution == null) return null
        val p = x.points[j]
        val q = peer.points[k]
        val dwell = Math.subtractExact(q.departure, q.arrival)
        if (dwell < CLEARANCE || !trafficHasSiding(world, q, peer.train, plan.hasSiding)) return null
        if (minOf(trafficDifference(p.arrival, q.arrival), trafficDifference(p.arrival, q.departure)) > NEAR) return null
        val margin = minOf(CLEARANCE, dwell / 3L)
        val next = peer.points.drop(k + 1).firstOrNull { it.calls } ?: return null
        if (p.arrival <= Math.subtractExact(q.departure, margin)) return null
        val start = (j - 1 downTo 0).firstOrNull { x.points[it].station == next.station }
        if (!trafficConflict(world, x.points, start ?: 0, j, next.arrival, q.departure, start != null, plan.tracks)) return null
        val target = seconds(p.arrival, margin)
        if (Math.subtractExact(target, q.departure) > MAXIMUM_SHIFT) return null
        if (plan.waits.any { it.station == p.station && (it.train == x.train.id || it.train == peer.train.id) }) return null
        if (!trafficStopBuildable(peer, k, target)) return null
        return HeadwayOvScheduledWait(
            peer.train.id, p.station, q.stop, q.cycle, x.train.id, p.stop, p.cycle, HeadwayOvWaitKind.MEET, GameTime(target), margin,
        )
    }

    /**
     * Whether a train at [points] from [a] to [b] would be on a stretch with
     * one track while another, there from [otherFrom] to [otherTo], is
     * (`trafficConflict(_:from:to:otherFrom:otherTo:exact:tracks:)`).
     */
    internal fun trafficConflict(
        world: World,
        points: List<TrafficPoint>,
        a: Int,
        b: Int,
        otherFrom: Long,
        otherTo: Long,
        exact: Boolean,
        tracks: MutableMap<Section, Int>,
    ): Boolean {
        if (a >= b) return false
        val length = distance(points, a, b)
        val measured = exact && length > 0L
        var distance = 0L
        for (i in a until b) {
            val next = Math.addExact(distance, points[i + 1].distance)
            val section = Section(points[i].station, points[i + 1].station)
            val count = tracks.getOrPut(section) {
                TrackResourcesEngine.parallelTracks(world.resources, StationID(section.from), StationID(section.to))
            }
            if (count == 1) {
                val from = if (measured) trafficInterpolate(otherFrom, otherTo, next, length) else minOf(otherFrom, otherTo)
                val to = if (measured) trafficInterpolate(otherFrom, otherTo, distance, length) else maxOf(otherFrom, otherTo)
                if ((if (i == a) points[a].departure else points[i].arrival) < to && from < points[i + 1].arrival) return true
            }
            distance = next
        }
        return false
    }

    /** From point [a] to point [b]. */
    private fun distance(points: List<TrafficPoint>, a: Int, b: Int): Long =
        points.subList(a + 1, b + 1).fold(0L) { sum, point -> Math.addExact(sum, point.distance) }

    /**
     * [numerator] parts in [denominator] of the way from [a] to [b], rounded
     * towards the smaller, for any two times (`trafficInterpolate(_:_:_:_:)`).
     */
    internal fun trafficInterpolate(a: Long, b: Long, numerator: Long, denominator: Long): Long {
        val low = minOf(a, b)
        // Up to 2^64 - 1: the difference wraps into an unsigned one.
        val width = (maxOf(a, b) - low).toULong()
        val n = if (a <= b) numerator else Math.subtractExact(denominator, numerator)
        if (n < 0L || denominator < 0L) throw ArithmeticException("a negative part of the way")
        val product = WideInteger.product(width, n.toULong())
        return low + WideInteger.divideFullWidth(product.high, product.low, denominator.toULong()).quotient.toLong()
    }

    /** How far apart two times are, saturating (`trafficDifference(_:_:)`). */
    internal fun trafficDifference(a: Long, b: Long): Long {
        val difference = maxOf(a, b) - minOf(a, b)
        return if (difference < 0L) Long.MAX_VALUE else difference
    }

    /** [time] and [plus] seconds, saturating (`saturating(_:plus:)`). */
    internal fun seconds(time: Long, plus: Long): Long = EmptyRunPlatNetwork.saturatingAdd(time, plus)

    // endregion

    // region Standing longer

    /** The leg's speed limits between points [from] and [to], from the first (`trafficLimits(_:from:to:)`). */
    internal fun trafficLimits(points: List<TrafficPoint>, from: Int, to: Int): List<TrackSpeedLimit> {
        val start = if (points[from].calls) 0L else points[from].along
        val end = points[to].along
        return points[to].legLimits.mapNotNull { limit ->
            val low = maxOf(limit.start, start)
            val high = minOf(limit.end, end)
            if (low < high) TrackSpeedLimit(low - start, high - start, limit.speed) else null
        }
    }

    private fun curveBetween(service: TrafficService, from: Int, to: Int, seconds: Long): LimitedRunningCurveEngine.RunCurve? {
        val distance = distance(service.points, from, to)
        if (distance <= 0L || seconds !in 1L..RunningCurveEngine.MAXIMUM_SECONDS) return null
        return LimitedRunningCurveEngine.runCurve(
            distance, seconds * 1_000L, service.train.train.performance, trafficLimits(service.points, from, to),
        )
    }

    /** Whether [service] can stop at point [j], leave at [departure] and still keep its times (`trafficStopBuildable(_:at:departure:)`). */
    internal fun trafficStopBuildable(service: TrafficService, j: Int, departure: Long): Boolean {
        val points = service.points
        var a = j - 1
        var b = j + 1
        while (a > 0 && !points[a].calls && points[a].departure == points[a].arrival) a -= 1
        while (b < points.size - 1 && !points[b].calls && points[b].departure == points[b].arrival) b += 1
        if (j != 0 && curveBetween(service, a, j, Math.subtractExact(points[j].arrival, points[a].departure)) == null) return false
        return curveBetween(service, j, b, Math.subtractExact(points[b].arrival, departure)) != null
    }

    /** [service] leaving point [j] no sooner than [departure], with its times up to its next stop (`applyTrafficAnchor(_:at:departure:)`). */
    internal fun applyTrafficAnchor(service: TrafficService, j: Int, departure: Long): TrafficService {
        val points = service.points.toMutableList()
        points[j] = points[j].copy(departure = maxOf(points[j].departure, departure))
        val left = points[j].departure
        var b = j + 1
        while (b < points.size - 1 && !points[b].calls && points[b].arrival == points[b].departure) b += 1
        val moved = service.copy(points = points)
        val curve = curveBetween(moved, j, b, Math.subtractExact(points[b].arrival, left)) ?: return moved
        var covered = 0L
        for (i in j + 1 until b) {
            covered = Math.addExact(covered, points[i].distance)
            val time = Math.addExact(left, trafficTime(curve, covered))
            points[i] = points[i].copy(arrival = time, departure = time)
        }
        return service.copy(points = points.toList())
    }

    // endregion

    // region Overtakes

    /** Two services that go the same way through two stations or more (`TrafficOvertakeContext`). */
    class OvertakeContext(internal val pairs: List<Pair>, internal val index: PointIndex) {
        class Pair(
            val a: Int,
            val b: Int,
            val physical: Boolean,
            val timetabled: Boolean,
            val runs: List<List<LineRoutePreferenceEngine.CommonPointPair>>,
        )
    }

    /**
     * Decision 2543: the pairs of the last plan worked out, by the runs of its
     * services (`TrafficPairTable`): the pairs of two services of the same runs
     * as before are as they were.
     */
    internal class PairTable(val services: List<Service>, val pairs: List<List<OvertakeContext.Pair>>) {
        /** One service: its [run], whether it has chosen routes, and the first point at each of its stations. */
        class Service(val run: Run, val prefers: Boolean, val first: Map<Long, Int>) {
            /** Its directed runs, once a pair has asked for them. */
            var directed: LineRoutePreferenceEngine.TrafficRuns? = null
        }
    }

    /**
     * `trafficOvertakeContext(for:runs:kept:lines:index:)`: [plan]'s services
     * are of [runs]; what two of them shared in the plan before comes from
     * [parts], whose table is then this plan's.
     */
    internal fun trafficOvertakeContext(
        world: World,
        plan: TrafficPlan,
        runs: List<Run>,
        parts: TrafficParts = TrafficParts(),
        index: PointIndex = PointIndex(plan),
    ): OvertakeContext {
        val table = parts.pairs
        val count = plan.services.size
        // Where each service was in the plan before; both are in the order of the trains.
        val was = IntArray(count) { -1 }
        val now = IntArray(table.services.size) { -1 }
        var next = 0
        for (s in 0 until count) {
            while (next < table.services.size && table.services[next].run.train < runs[s].train) next += 1
            if (next >= table.services.size) break
            if (table.services[next].run == runs[s]) {
                was[s] = next
                now[next] = s
                next += 1
            }
        }
        val lines = TrainLineIndex()
        val services = plan.services.mapIndexed { s, service ->
            if (was[s] >= 0) return@mapIndexed table.services[was[s]]
            val first = HashMap<Long, Int>()
            for ((i, point) in service.points.withIndex()) first.putIfAbsent(point.station, i)
            PairTable.Service(runs[s], LineRoutePreferenceEngine.hasRoutePreferences(world.routing, service.train.snapshot, lines), first)
        }
        val real = plan.services.map { world.base.blockSections && world.base.followsRealTimetable(it.train.train) }
        val partners = trafficPartners(services.map { it.first }, BooleanArray(count) { was[it] < 0 }, index::pointsAt)
        val pairs = services.indices.map { a ->
            val mine = ArrayList<OvertakeContext.Pair>()
            if (was[a] >= 0) {
                for (pair in table.pairs[was[a]]) {
                    val b = now[pair.b]
                    if (b >= 0) mine += OvertakeContext.Pair(a, b, pair.physical, real[a] && real[b], pair.runs)
                }
            }
            val kept = mine.size
            for (b in partners[a]) pairOf(plan, services, a, b, real[a] && real[b])?.let { mine += it }
            if (kept > 0 && mine.size > kept) mine.sortBy { it.b }
            mine
        }
        parts.pairs = PairTable(services, pairs)
        return OvertakeContext(pairs.flatten(), index)
    }

    /** What services [a] and [b] share, or `null` when they go the same way nowhere. */
    private fun pairOf(plan: TrafficPlan, services: List<PairTable.Service>, a: Int, b: Int, timetabled: Boolean): OvertakeContext.Pair? {
        val physical = services[a].prefers || services[b].prefers
        fun directed(s: Int): LineRoutePreferenceEngine.TrafficRuns = services[s].directed
            ?: LineRoutePreferenceEngine.trafficRuns(plan.services[s].routed).also { services[s].directed = it }
        val runs = if (physical) {
            LineRoutePreferenceEngine.preferredTrafficCommon(plan.services[a].routed, directed(a), plan.services[b].routed, directed(b))
        } else {
            listOf(
                plan.services[b].points.mapIndexedNotNull { j, p ->
                    services[a].first[p.station]?.let { LineRoutePreferenceEngine.CommonPointPair(it, j) }
                },
            )
        }.filter { common -> common.size >= 2 && common.zipWithNext().all { (p, q) -> p.ai < q.ai } }
        return if (runs.isEmpty()) null else OvertakeContext.Pair(a, b, physical, timetabled, runs)
    }

    /** For each service the later ones it shares two stations or more with (`trafficPartners(_:)`). */
    internal fun trafficPartners(first: List<Map<Long, Int>>): List<List<Int>> {
        val calling = HashMap<Long, MutableList<Found>>()
        for ((n, stations) in first.withIndex()) {
            for ((station, point) in stations) calling.getOrPut(station) { ArrayList() } += Found(n, point)
        }
        return trafficPartners(first, BooleanArray(first.size) { true }) { calling.getValue(it) }
    }

    /**
     * For each service the later ones it shares two stations or more with, of
     * the pairs with a service that is [new] alone (`trafficPartners(_:new:at:)`).
     */
    internal fun trafficPartners(first: List<Map<Long, Int>>, new: BooleanArray, at: (Long) -> List<Found>): List<List<Int>> {
        val partners = first.map { ArrayList<Int>() }
        val shared = IntArray(first.size)
        for (a in first.indices) {
            if (!new[a]) continue
            shared.fill(0)
            for (station in first[a].keys) {
                var last = -1
                for (found in at(station)) {
                    if (found.service == last) continue
                    last = found.service
                    shared[last] += 1
                }
            }
            // A pair of two new ones is found once, from the earlier.
            for (b in first.indices) if (shared[b] >= 2 && b != a && (b > a || !new[b])) partners[minOf(a, b)] += maxOf(a, b)
        }
        for (mine in partners) mine.sort()
        return partners
    }

    /**
     * Has the slower of two services stand aside where the faster would catch
     * it; whether any wait was added (`planTrafficOvertakes(_:context:)`).
     */
    internal fun planTrafficOvertakes(world: World, plan: TrafficPlan, context: OvertakeContext): Boolean {
        val proposals = ArrayList<Proposal>()
        fun propose(proposal: Proposal) {
            val old = proposals.indexOfFirst { it.slow == proposal.slow && it.point == proposal.point }
            if (old < 0) proposals += proposal else if (proposals[old].departure < proposal.departure) proposals[old] = proposal
        }
        for (pair in context.pairs) {
            for (common in pair.runs) {
                for (n in 0 until common.size - 1) crossing(world, plan, pair, common, n, context.index)?.let(::propose)
                if (!pair.timetabled) continue
                for (n in 0 until common.size - 1) {
                    timetabledOvertake(world, plan, pair.a, pair.b, common[n], common[n + 1], pair.physical, context.index)?.let(::propose)
                }
            }
        }
        proposals.sortWith(compareBy({ it.slow }, { it.point }))
        val rebuilt = HashSet<Int>()
        val relied = HashSet<Int>()
        var changed = false
        for (p in proposals) {
            val l = plan.services[p.slow]
            val f = plan.services[p.fast]
            val st = l.points[p.point]
            val fst = f.points[p.fastPoint]
            if (p.fast in rebuilt || p.slow in relied) continue
            if (p.slow in rebuilt &&
                (Math.subtractExact(p.departure, st.arrival) > MAXIMUM_STAND || Math.subtractExact(fst.arrival, st.arrival) < p.need)
            ) {
                continue
            }
            if (!ScheduledOvertakeTracksEngine.overtakeTrackFree(world, plan, p.slow, p.point, p.departure, context.index)) continue
            if (!trafficStopBuildable(l, p.point, p.departure)) continue
            plan.waits.removeAll { waitsAt(it, l.train.id, st) }
            plan.waits += HeadwayOvScheduledWait(
                l.train.id, st.station, st.stop, st.cycle, f.train.id, fst.stop, fst.cycle,
                HeadwayOvWaitKind.OVERTAKE, GameTime(p.departure), CLEARANCE, p.hold,
            )
            plan.services[p.slow] = applyTrafficAnchor(plan.services[p.slow], p.point, p.departure)
            rebuilt += p.slow
            relied += p.fast
            changed = true
            inferTrafficMeets(world, plan, l.train.id, context.index)
        }
        return changed
    }

    /** Where the slower of [pair] can let the other by, when one catches the other between stations [n] and `n + 1` of [common]. */
    private fun crossing(
        world: World,
        plan: TrafficPlan,
        pair: OvertakeContext.Pair,
        common: List<LineRoutePreferenceEngine.CommonPointPair>,
        n: Int,
        index: PointIndex,
    ): Proposal? {
        val p = common[n]
        val q = common[n + 1]
        if (q.ai != p.ai + 1 || q.bi != p.bi + 1) return null
        val a = plan.services[pair.a].points
        val b = plan.services[pair.b].points
        val before = Math.subtractExact(a[p.ai].departure, b[p.bi].departure)
        val after = Math.subtractExact(a[q.ai].arrival, b[q.bi].arrival)
        if (before == 0L || after == 0L || before < 0L == after < 0L) return null
        val together = if (pair.physical) {
            preferredTrafficSharesCorridor(world, plan, pair.a, p.ai, q.ai, pair.b, p.bi, q.bi)
        } else {
            sameTrafficCorridor(world, plan, pair.a, p.ai, pair.b, p.bi) && sameTrafficCorridor(world, plan, pair.a, q.ai, pair.b, q.bi)
        }
        if (!together) return null
        val slow = if (before < 0L) pair.a else pair.b
        val fast = if (before < 0L) pair.b else pair.a
        val l = plan.services[slow]
        val f = plan.services[fast]
        if (l.train.execution == null) return null
        val performance = l.train.train.performance
        val need = CLEARANCE + (performance.topSpeed * 1_000L + performance.braking - 1L) / performance.braking
        var look = 0L
        for (c in n downTo 0) {
            if (c < n && (common[c + 1].ai != common[c].ai + 1 || common[c + 1].bi != common[c].bi + 1)) break
            val at = if (before < 0L) common[c].ai else common[c].bi
            val fastAt = if (before < 0L) common[c].bi else common[c].ai
            look = Math.addExact(look, l.points[at + 1].distance)
            if (look > HeadwayOvertakeEngine.OVERTAKE_LOOKAHEAD) break
            val st = l.points[at]
            val fst = f.points[fastAt]
            val departure = seconds(fst.departure, CLEARANCE)
            if (Math.subtractExact(fst.arrival, st.arrival) < need || Math.subtractExact(departure, st.arrival) > MAXIMUM_STAND) continue
            if (departure <= st.departure || !canWait(world, plan, slow, at, departure, index)) continue
            return Proposal(slow, fast, at, fastAt, departure, need)
        }
        return null
    }

    /** Whether service [s] has a siding free at point [at] until [departure], and is not waiting there as long already. */
    private fun canWait(world: World, plan: TrafficPlan, s: Int, at: Int, departure: Long, index: PointIndex?): Boolean {
        val service = plan.services[s]
        val point = service.points[at]
        return trafficHasSiding(world, point, service.train, plan.hasSiding) &&
            plan.waits.none { waitsAt(it, service.train.id, point) && it.departure.seconds >= departure } &&
            ScheduledOvertakeTracksEngine.overtakeTrackFree(world, plan, s, at, departure, index)
    }

    /** The overtake the timetables themselves have at [point], where one train comes first and leaves last (`timetabledOvertake(…)`). */
    internal fun timetabledOvertake(
        world: World,
        plan: TrafficPlan,
        a: Int,
        b: Int,
        point: LineRoutePreferenceEngine.CommonPointPair,
        next: LineRoutePreferenceEngine.CommonPointPair,
        physical: Boolean,
        index: PointIndex? = null,
    ): Proposal? {
        if (next.ai != point.ai + 1 || next.bi != point.bi + 1) return null
        val pa = plan.services[a].points[point.ai]
        val pb = plan.services[b].points[point.bi]
        val aWaits = pa.calls && pa.arrival < pb.arrival && pa.departure > pb.departure
        if (!aWaits && !(pb.calls && pb.arrival < pa.arrival && pb.departure > pa.departure)) return null
        val together = if (physical) {
            preferredTrafficSharesCorridor(world, plan, a, point.ai, next.ai, b, point.bi, next.bi)
        } else {
            sameTrafficCorridor(world, plan, a, next.ai, b, next.bi)
        }
        val slow = if (aWaits) a else b
        if (!together || plan.services[slow].train.execution == null) return null
        val at = if (aWaits) point.ai else point.bi
        val departure = seconds((if (aWaits) pb else pa).departure, CLEARANCE)
        if (departure <= (if (aWaits) pa else pb).arrival || !canWait(world, plan, slow, at, departure, index)) return null
        return Proposal(
            slow, if (aWaits) b else a, at, if (aWaits) point.bi else point.ai, departure, need = 0L, hold = TIMETABLED_OVERTAKE_HOLD,
        )
    }

    /**
     * Whether [train] could stand at another berth of the station of [point]
     * than the one it is planned at and go on from there; [known] keeps the
     * answers (`trafficHasSiding(at:train:known:)`).
     */
    internal fun trafficHasSiding(world: World, point: TrafficPoint, train: TrafficTrain, known: MutableMap<SidingQuery, Boolean>): Boolean {
        val next = if (point.calls) point.stop + 1 else point.stop
        if (next !in train.timetable.indices) return false
        val main = point.berth
        // A train already standing on it at its first call is not moved.
        if (point.calls && point.stop == 0 && train.execution?.stop == 0 && world.base.isStopped(train.train, point.station) &&
            train.position?.traversal?.edge == main.traversal.edge
        ) {
            return false
        }
        val query = SidingQuery(point.station, main, train.timetable[next].station, train.length)
        return known.getOrPut(query) { hasSiding(world, query) }
    }

    private fun hasSiding(world: World, query: SidingQuery): Boolean {
        val network = world.network
        val main = query.main.traversal
        val edge = requireNotNull(network.edge(main.edge)) { "Unknown edge ${main.edge}." }
        val outgoing = if (main.direction == InterlockingDirection.FORWARD) edge.to else edge.from
        val incoming = if (main.direction == InterlockingDirection.FORWARD) edge.from else edge.to
        return ServicePathEngine.berths(world.ways, query.station, query.length).any { berth ->
            val other = network.edge(berth.traversal.edge)
            if (berth.traversal.edge == main.edge || other == null) return@any false
            if ((if (berth.traversal.direction == InterlockingDirection.FORWARD) other.to else other.from) == incoming) return@any false
            ServicePathEngine.path(world.ways, EmptyRunPlatPosition(berth.traversal, berth.offset), query.next, query.length) != null ||
                // As Swift: the far end of the edge itself, whichever way it is entered.
                world.ways.ways.transitions(berth.traversal).any { network.edge(it.edge)?.to == outgoing }
        }
    }

    // endregion

    // region Waiting now

    /** When the other train of [wait] has cleared the way, or `null` while it has not (`trafficReleased(_:)`). */
    internal fun trafficReleased(world: World, wait: HeadwayOvScheduledWait): GameTime? {
        val peer = world.train(wait.other) ?: return world.now
        val gone = if (peer.execution == null) world.now else null
        val visit = peer.visits.firstOrNull { it.station == wait.station && it.stop == wait.otherStop && it.cycle == wait.otherCycle }
        if (visit != null) {
            val event = if (wait.kind == HeadwayOvWaitKind.MEET) visit.arrival else visit.departure
            return if (event != null) GameTime(seconds(event.seconds, wait.clearance)) else gone
        }
        val execution = peer.execution
        val times = peer.train.times
        if (execution != null && times != null &&
            (execution.cycle > wait.otherCycle || execution.cycle == wait.otherCycle && execution.stop > wait.otherStop)
        ) {
            return GameTime(seconds(times.arrival.seconds, wait.clearance))
        }
        return gone
    }

    /** When [train] is held no longer whatever the other does, or `null` (`trafficHoldEnd(_:of:)`). */
    internal fun trafficHoldEnd(wait: HeadwayOvScheduledWait, train: TrafficTrain): GameTime? {
        val hold = wait.hold ?: return null
        val due = DeadlockDetectionEngine.departureDue(train.train) ?: return null
        return GameTime(seconds(due.seconds, hold))
    }

    /** The wait of [plan] that [train], standing at its station, has yet to see out (`pendingTrafficWait(_:plan:)`). */
    internal fun pendingTrafficWait(world: World, train: TrafficTrain, plan: TrafficPlan): HeadwayOvScheduledWait? {
        val execution = train.execution
        if (!world.base.isTrafficControlEnabled || execution == null) return null
        return plan.waits.firstOrNull { wait ->
            if (wait.train != train.id || wait.stop != execution.stop || wait.cycle != execution.cycle) return@firstOrNull false
            if (!world.base.isStopped(train.train, wait.station)) return@firstOrNull false
            val end = trafficHoldEnd(wait, train)
            if (end != null && world.now >= end) return@firstOrNull false
            val released = trafficReleased(world, wait)
            released == null || world.now < maxOf(wait.departure, released)
        }
    }

    /**
     * The wait that keeps [train] now: none when the train waited for waits in
     * turn for it, or cannot come (`currentTrafficWait(_:plan:memo:)`).
     */
    internal fun currentTrafficWait(
        world: World,
        train: TrafficTrain,
        plan: TrafficPlan,
        context: Context,
        memo: Memo = Memo(),
    ): HeadwayOvScheduledWait? {
        val wait = pendingTrafficWait(world, train, plan) ?: return null
        val met = hashSetOf(train.id)
        var other = wait.other
        while (true) {
            val next = world.train(other) ?: return wait
            if (!met.add(other)) return null
            val further = pendingTrafficWait(world, next, plan)
            if (further != null) {
                other = further.other
                continue
            }
            val request = context.waitingRoute(world, next, memo) ?: return if (isStranded(world, next, context, memo)) null else wait
            if (request.departs || wait.kind != HeadwayOvWaitKind.MEET || context.canMove(world, next, memo)) return null
            val blocker = context.holderAhead(world, next, memo) ?: return null
            if (world.train(blocker)?.execution == null) return null
            other = blocker
        }
    }

    /** Whether [train] is due away and has no way to go (`isStranded(_:memo:)`). */
    internal fun isStranded(world: World, train: TrafficTrain, context: Context, memo: Memo = Memo()): Boolean {
        val execution = train.execution as? EmptyRunPlatExecution.WaitingAtStop ?: return false
        val due = DeadlockDetectionEngine.departureDue(train.train) ?: return false
        return due <= world.now && context.leavesWithoutRoute(world, train, execution.stop, execution.cycle, memo)
    }

    // endregion

    // region The way a planned train is sent

    /** A way chosen for the plan's sake, and the seconds to run it in. */
    data class ScheduledPath(val path: EmptyRunPlatPath, val seconds: Long?)

    /**
     * The way of [train] from [start] on to [call]: first to where it is to
     * wait on the way, and at the stations of the plan's waits by the track
     * that leaves the other its own; `null` when the plan asks nothing of it
     * (`scheduledPath(for:from:to:plan:memo:)`).
     */
    fun scheduledPath(
        world: World,
        train: TrafficTrain,
        start: EmptyRunPlatPosition,
        call: Long,
        plan: TrafficPlan,
        context: Context,
        memo: Memo = Memo(),
    ): ScheduledPath? {
        val ways = world.ways
        val execution = train.execution
        if (plan.waits.isEmpty() || execution == null) return null
        val service = plan.services.firstOrNull { it.train.id == train.id } ?: return null
        val points = service.points
        val normal = ServicePathEngine.path(ways, start, call, train.length, memo.paths) ?: return null
        val waiting = execution is EmptyRunPlatExecution.WaitingAtStop
        val stop = if (waiting) train.train.callAfter(execution.stop, execution.cycle)?.first ?: execution.stop else execution.stop
        var target = call
        var targetPoint = points.firstOrNull { it.stop == stop && it.calls }
        var nearest = Long.MAX_VALUE
        for (wait in plan.waits) {
            if (wait.train != train.id || wait.stop != stop || wait.cycle != execution.cycle || wait.station == call) continue
            if (train.visits.any { it.station == wait.station && it.stop == stop && it.cycle == wait.cycle && it.departure != null }) continue
            val to = ServicePathEngine.path(ways, start, wait.station, train.length, memo.paths) ?: continue
            if (to.distance <= 0L || to.distance >= normal.distance || to.distance >= nearest) continue
            nearest = to.distance
            target = wait.station
            targetPoint = points.firstOrNull { it.station == target && it.stop == stop }
        }
        val berthPenalty = HashMap<EmptyRunPlatBerth, Long>()
        val edgePenalty = HashMap<Long, Long>()
        val known = HashMap(plan.hasSiding)
        for (station in plan.waits.mapTo(HashSet()) { it.station }.sorted()) {
            val j = points.indexOfFirst { it.station == station && (it.stop == stop || it.station == target) }
            if (j < 0) continue
            val point = points[j]
            val stopsHere = point.calls || plan.waits.any { it.train == train.id && it.station == station && it.stop == point.stop }
            val straight = ScheduledOvertakeTracksEngine.trafficStraightBerth(world, service, j).traversal.edge
            val corridor = if (stopsHere) point.berth.traversal.edge else straight
            for (platform in world.network.platformsOf(station)) {
                if (platform.edge != corridor) edgePenalty[platform.edge] = STATION_PENALTY + if (stopsHere) 0L else MISMATCH_PENALTY
            }
            if (station == target && stopsHere && trafficHasSiding(world, point, train, known)) {
                for (berth in ServicePathEngine.berths(ways, station, train.length)) {
                    if (berth.traversal.edge == straight) berthPenalty[berth] = MISMATCH_PENALTY
                }
            }
        }
        val timingChanged = points.any { it.calls && it.stop == execution.stop && it.departure != departure(train, it.stop, it.cycle) }
        if (!timingChanged && berthPenalty.isEmpty() && edgePenalty.isEmpty() && target == call) return null
        val chosen = ScheduledOvertakeTracksEngine.scheduledBerthPath(
            world, train, start, target, stop, normal, plan, berthPenalty, edgePenalty, memo, context,
        ) ?: return null
        val onward = if (target == call) {
            0L
        } else {
            val there = ServicePathEngine.placementAfter(ways, EmptyRunPlatPlacement(start, train.train.trailEdges, train.length), chosen)
            ServicePathEngine.path(ways, there.position, call, train.length, memo.paths)?.distance ?: return null
        }
        if (chosen.distance > Math.subtractExact(Math.addExact(normal.distance, DETOUR_ALLOWANCE), onward)) return null
        val arrives = targetPoint?.arrival ?: return ScheduledPath(chosen, null)
        val leaves = if (waiting) {
            points.firstOrNull { it.calls && it.stop == execution.stop }?.departure ?: departure(train, execution.stop, execution.cycle)
        } else {
            points.firstOrNull { p ->
                train.visits.any { it.station == p.station && it.stop == p.stop && it.cycle == p.cycle && it.departure != null } &&
                    world.base.isStopped(train.train, p.station)
            }?.departure ?: world.now.seconds
        }
        return ScheduledPath(chosen, maxOf(0L, Math.subtractExact(arrives, leaves)))
    }

    // endregion
}
