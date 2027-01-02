package io.github.a91453.railwaygame

/*
 * Decision 2191 (Android 1:1 port of ARCHITECTURE decisions 209, 221, 228, 280,
 * 535, 547, 559, 612, 1254, 1286, 1306, 1398, 1725 and 1994):
 * `Sources/GameCore/Railway/Depot.swift`, rule for rule, over plain values.
 *
 * A depot is a station flagged as one: no line calls at it and no line's
 * service runs over its sidings. A line given a depot sends a train there empty
 * when it no longer needs it, and out of it empty in time for the trip it is
 * wanted for. With traffic control off, trains of real runs keep off platforms
 * another train is due on.
 *
 * This object also holds the world snapshot ([World], [Line]), the per-step
 * cache ([Memo]) and the callbacks ([Paths], [Context]) that
 * [TandemDepotEngine], [RunDepotEngine] and [RunSpacingEngine] read too. A
 * callback stands for a rule whose Swift source is another file: the shortest
 * path, the route a departure reserves, a line's plan of service.
 *
 * GameCore stays the only authority for a running game. Nothing here changes a
 * world; whole numbers only. Where Swift traps on overflow this throws
 * [ArithmeticException]. The answers a memo keeps are the answers worked out
 * again, which GameCore's own `AnswerAudit` checks in its tests and this port
 * leaves out. Change iOS first: the tests lock the Swift source.
 */

/** Depots of lines that run by headway, and what every depot rule reads (`Depot.swift`). */
internal object DepotEngine {
    /** Decision 228: how long before and after another train's time at a platform this one keeps off it (`platformClearance`). */
    const val PLATFORM_CLEARANCE: Long = 3L * GameTime.SECONDS_PER_MINUTE

    /** Decision 228: how long a train bound for a depot stands where it is ready before it has left (`depotLeaving`). */
    const val DEPOT_LEAVING: Long = 5L * GameTime.SECONDS_PER_MINUTE

    /** The most whole minutes a train out of the depot stands at its end before its trip (`waitingLead`). */
    const val WAITING_LEAD: Long = 2L

    /** `ServiceDwell.terminalMinimum`, in seconds. */
    const val TERMINAL_MINIMUM_DWELL: Long = EmptyRunPlatLineRun.TERMINAL_MINIMUM_DWELL

    /** Decision 209: what a depot costs a day for each of its sidings, in cents (`depotSidingDailyFee`). */
    val DEPOT_SIDING_DAILY_FEE: Money = Money(120_000L)

    // region What the rules read

    /** A line, with its depots (`ServiceLine`): [service] is all of it but them. */
    data class Line(
        val service: EmptyRunPlatLine,
        val depots: List<Long> = emptyList(),
        /** Whether it is a high-speed line (`ServiceLine.isHighSpeed`, decision 168). */
        val isHighSpeed: Boolean = false,
    ) {
        val id: Long get() = service.id
        val stops: List<Long> get() = service.stops
        val trains: List<Long> get() = service.trains
        val isRing: Boolean get() = service.isRing
        val hasRuns: Boolean get() = service.hasRuns
        val runs: List<EmptyRunPlatLineRun> get() = service.runs

        /** `runDays[index] ?? -1`: the last day run [index] sent a train out on. */
        fun lastRunDay(index: Int): Long = service.runDays[index] ?: -1L

        fun sends(run: EmptyRunPlatLineRun): Boolean = service.sends(run)

        /** `ServiceLine.dispatchStreams`. */
        val dispatchStreams: List<DeadlockDetDispatchStream>
            get() = if (isRing) {
                EmptyRunPlatRingDirection.entries.map { DeadlockDetDispatchStream(service = 0, direction = it) }
            } else {
                (0 until service.serviceCount).map { DeadlockDetDispatchStream(service = it) }
            }

        /** `ServiceLine.trains(of:)`: on a ring the trains of even place run the inner way. */
        fun trainsOf(stream: DeadlockDetDispatchStream): List<Long> = when (stream.direction) {
            null -> service.trainsOfService(stream.service)
            EmptyRunPlatRingDirection.INNER -> trains.filterIndexed { place, _ -> place % 2 == 0 }
            EmptyRunPlatRingDirection.OUTER -> trains.filterIndexed { place, _ -> place % 2 != 0 }
        }

        /** `ServiceLine.dispatchStream(of:)`. */
        fun dispatchStreamOf(train: Long): DeadlockDetDispatchStream? = dispatchStreams.firstOrNull { train in trainsOf(it) }
    }

    /** A line bought (`LineAcquisition`): the line it runs as and the first day it runs (`opens`). */
    data class Acquisition(val line: Long?, val opens: Long)

    /** Decision 248: how far a train of real runs may still go on before the minute ends (`SpacingAllowance`). */
    data class SpacingAllowance(
        /** World units; [Long.MAX_VALUE] when nothing holds it. */
        val left: Long,
        val stop: Int,
        val cycle: Long,
    ) {
        /** Well formed: nothing negative (`SpacingAllowance.isValid`). */
        val isValid: Boolean get() = left >= 0L && stop >= 0 && cycle >= 0L
    }

    /** What the depot and spacing rules read of a `GameWorld`. [stations] and [trains] are in ascending ID. */
    data class World(
        val network: EmptyRunPlatNetwork,
        val stations: List<DeadlockDetStation>,
        val lines: List<Line> = emptyList(),
        val trains: List<DeadlockDetTrain> = emptyList(),
        val now: GameTime = GameTime.ZERO,
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val flexDispatch: Boolean = false,
        val passesHeldTrains: Boolean = false,
        val acquisitions: List<Acquisition> = emptyList(),
        val spacingAllowances: Map<Long, SpacingAllowance> = emptyMap(),
    ) {
        private val stationsById: Map<Long, DeadlockDetStation> by lazy { firstBy(stations) { it.id } }
        private val trainPlaces: Map<Long, Int> by lazy {
            val places = HashMap<Long, Int>(trains.size * 2)
            for ((place, train) in trains.withIndex()) places.putIfAbsent(train.id, place)
            places
        }

        /** The place, among [lines], of the line each train is on, to its own service or a pattern. */
        private val trainLines: Map<Long, Line> by lazy {
            val found = HashMap<Long, Line>()
            for (line in lines) {
                for (service in 0 until line.service.serviceCount) {
                    for (train in line.service.trainsOfService(service)) found.putIfAbsent(train, line)
                }
            }
            found
        }

        fun station(id: Long): DeadlockDetStation? = stationsById[id]

        fun isDepot(id: Long): Boolean = stationsById[id]?.isDepot == true

        /** `station(id:)?.isDepot == false`: a station there is, and no depot. */
        fun isPlainStation(id: Long): Boolean = stationsById[id]?.isDepot == false

        fun trainIndex(id: Long): Int? = trainPlaces[id]

        fun train(id: Long): DeadlockDetTrain? = trainPlaces[id]?.let { trains[it] }

        /** `assignedLine(of:)`, the line itself. */
        fun assignedLine(train: Long): Line? = trainLines[train]

        /** `lines.first { $0.hasRuns && $0.trains.contains(train) }`. */
        fun lineWithRunsOf(train: Long): Line? = lines.firstOrNull { it.hasRuns && train in it.trains }

        /** `followsRealTimetable(_:)`. */
        fun followsRealTimetable(train: DeadlockDetTrain): Boolean = lineWithRunsOf(train.id) != null

        /** `stationsStoppedAt(by:)`, of the world's own train of that ID. */
        fun stationsStoppedAt(id: Long): List<Long> {
            val train = train(id) ?: return emptyList()
            return network.stationsStoppedAt(train.position, train.remainingEdges, train.movementEnd)
        }

        /** `isStopped(_:at:)`. */
        fun isStopped(train: DeadlockDetTrain, station: Long): Boolean =
            network.isStopped(train.position, train.remainingEdges, train.movementEnd, station)

        /** `bodyStretches(of:)`. */
        fun bodyStretches(train: DeadlockDetTrain): List<EmptyRunPlatStretch> =
            network.bodyStretches(train.position, train.trailEdges, train.length)

        /** The edges [bodyStretches] lie on. */
        fun bodyEdges(train: DeadlockDetTrain): Set<Long> = bodyStretches(train).mapTo(LinkedHashSet()) { it.traversal.edge }

        /** `bodyMayTouch(_:of:)`. */
        fun bodyMayTouch(edges: Set<Long>, train: DeadlockDetTrain): Boolean {
            val head = train.position?.traversal?.edge ?: return false
            return head in edges || train.trailEdges.any { it in edges }
        }

        /** `pathAhead(of:)`. */
        fun pathAhead(train: DeadlockDetTrain): List<InterlockingTraversal> = network.pathAhead(train.position, train.remainingEdges)

        /** `lateness(of:)`. */
        fun lateness(id: Long): Long? {
            val train = train(id) ?: return null
            val times = train.times ?: return null
            return when (val execution = train.execution) {
                null -> null
                is EmptyRunPlatExecution.WaitingAtStop -> {
                    val departure = scheduledDeparture(train, execution.stop, execution.cycle)
                    val arrival = scheduledArrival(train, execution.stop, execution.cycle)
                    when {
                        now > departure -> EmptyRunPlatformsEngine.gap(departure, now)
                        times.arrival < arrival -> -EmptyRunPlatformsEngine.gap(times.arrival, arrival)
                        else -> 0L
                    }
                }
                is EmptyRunPlatExecution.TravellingToStop -> {
                    var late = 0L
                    val left = times.departure
                    val previous = callBefore(execution.stop, execution.cycle, train)
                    if (left != null && previous != null) {
                        late = maxOf(late, EmptyRunPlatformsEngine.gap(scheduledDeparture(train, previous.first, previous.second), left))
                    }
                    val arrival = scheduledArrival(train, execution.stop, execution.cycle)
                    if (now > arrival) late = maxOf(late, EmptyRunPlatformsEngine.gap(arrival, now))
                    late
                }
            }
        }

        private fun <T> firstBy(list: List<T>, key: (T) -> Long): Map<Long, T> {
            val found = HashMap<Long, T>(list.size * 2)
            for (item in list) found.putIfAbsent(key(item), item)
            return found
        }
    }

    /** `Train.scheduledDeparture(of:cycle:)`. */
    fun scheduledDeparture(train: DeadlockDetTrain, stop: Int, cycle: Long): GameTime =
        shifted(train.timetable[stop].departure, train, cycle)

    /** `Train.scheduledArrival(of:cycle:)`. */
    fun scheduledArrival(train: DeadlockDetTrain, stop: Int, cycle: Long): GameTime =
        shifted(train.timetable[stop].arrival, train, cycle)

    private fun shifted(time: GameTime, train: DeadlockDetTrain, cycle: Long): GameTime {
        val period = train.timetablePeriod
        if (cycle <= 0L || period == null) return time
        return GameTime(Math.addExact(time.seconds, Math.multiplyExact(cycle, period)))
    }

    /** `Train.call(before:cycle:)`. */
    fun callBefore(stop: Int, cycle: Long, train: DeadlockDetTrain): Pair<Int, Long>? = when {
        stop > 0 -> (stop - 1) to cycle
        cycle > 0L -> (train.timetable.size - 1) to (cycle - 1L)
        else -> null
    }

    /** How many trains a stream runs and its headway (`plannedService(of:_:at:memo:)`). */
    data class Planned(val trains: Int, val headway: Long)

    /**
     * What `yardBerths(_:_:for:)` answers at a depot where some sidings are
     * reached only by turning back inside it (decision 1994): [berths] is
     * `null` when none is left.
     */
    data class Yard(val berths: Set<EmptyRunPlatBerth>?)

    /** A train, by its place among the world's, and the empty run to send it on. */
    data class Move(val index: Int, val trip: EmptyTurnBackTrip)

    /** An empty run into a depot, and the train as it would leave on it (`runDepotEntry(of:index:memo:)`). */
    data class Entry(val trip: EmptyTurnBackTrip, val leaving: DeadlockDetTrain?)

    /** From when to when a train is at a platform, in seconds. */
    data class Stay(val from: Long, val until: Long)

    /** Track a train without a service holds (`HeldTrack`). */
    data class HeldTrack(val body: List<LoopCrossingResource>, val reservation: List<LoopCrossingResource>)

    /** A due run that cannot leave, and the track its route needs (`heldRunDepartures(memo:)`). */
    data class HeldRun(val train: Long, val needs: Set<LoopCrossingResource>)

    /** Depot platform edges, worked out once per [Memo] (`PathMemo.DepotSidings`, decision 1254). */
    data class DepotSidings(
        val all: Set<Long>,
        /** (station, edge) of each platform of a depot. */
        val platforms: List<Pair<Long, Long>>,
        val stationsByEdge: Map<Long, Set<Long>>,
    )

    /** `PathMemo.RingBerths`. */
    data class RingBerthsQuery(val line: Long, val station: Long, val way: EmptyRunPlatRingDirection, val length: Long)

    /** `PathMemo.LineAgainst` (decision 527 / 2576). */
    data class LineAgainstQuery(val line: Long, val length: Long)

    /** `RunDepotQuery`. */
    data class RunDepotQuery(
        val train: Long,
        val from: EmptyRunPlatPlacement,
        val to: Long,
        val way: EmptyRunPlatRingDirection?,
        val lane: EmptyRunPlatLane?,
    )

    /** An answer that may be `null`, kept. */
    data class Kept<out T>(val value: T?)

    /**
     * What one step or question works out once: the parts of `DispatchMemo`,
     * `DirectionMemo` and `PathMemo` these rules read and write. Good while the
     * network and the lines do not change; [answers] are of one world only.
     */
    open class Memo {
        val depotTrips: MutableMap<Long, Pair<EmptyRunPlatPlacement, EmptyTurnBackTrip?>> = HashMap()
        val runDepotTrips: MutableMap<RunDepotQuery, Kept<EmptyTurnBackTrip>> = HashMap()
        val ringBerths: MutableMap<RingBerthsQuery, Kept<Set<EmptyRunPlatBerth>>> = HashMap()
        val platformTracks: MutableMap<Long, Set<Long>> = HashMap()

        /** `PathMemo.passingLoops`: by edge, whether it is on a passing loop. */
        val passingLoops: MutableMap<Long, Boolean> = HashMap()

        /** `PathMemo.against`: by line and length, traversals only run the opposite way. */
        val against: MutableMap<LineAgainstQuery, Set<InterlockingTraversal>> = HashMap()
        var depotSidings: DepotSidings? = null
        var answers: Answers? = null
        private val runIndexes: MutableMap<Long, EmptyRunPlatLineRunIndex> = HashMap()

        /** `PathMemo.runIndex(of:)`. */
        fun runIndex(line: Line): EmptyRunPlatLineRunIndex {
            val known = runIndexes[line.id]
            if (known != null && known.runs == line.runs) return known
            return EmptyRunPlatLineRunIndex(line.runs).also { runIndexes[line.id] = it }
        }
    }

    /** `WorldAnswers` (decision 878): answers of the world as it was, by its trains, its lines and its clock. */
    class Answers(private val trains: List<DeadlockDetTrain>, private val lines: List<Line>, private val now: GameTime) {
        var inTheWay: Set<Long>? = null
        var heldRuns: List<HeldRun>? = null

        fun hold(world: World): Boolean = now == world.now && trains == world.trains && lines == world.lines
    }

    /** Which tracks are passing loops (`KeepLeft.swift`). */
    fun interface PassingLoops {
        /** Whether [edge] is on a loop beside a faster or shorter way (`isPassingLoop(edge:)`). */
        fun isPassingLoop(world: World, edge: Long): Boolean
    }

    /** Which depots have tracks left only by turning back inside them (`DepotTurnBack.swift`). */
    interface Yards {
        /** `yardBerths(_:_:for:)` where `depotYard(_:length:paths:)` finds a yard; `null` where it finds none. */
        fun yard(world: World, station: Long, train: DeadlockDetTrain, memo: Memo): Yard? = null
    }

    /** The shortest paths of `ServicePath.swift`. */
    interface Paths : PassingLoops, Yards {
        /**
         * `path(from:toStation:length:…)`: the shortest way to a berth of
         * [toStation] a train [length] long fits; to one of [eligible] alone
         * when it is given; [keepingLeft] as decision 202 has it; and off the
         * edges [avoiding] where another way serves.
         */
        fun path(
            world: World,
            from: EmptyRunPlatPosition,
            toStation: Long,
            length: Long,
            eligible: Set<EmptyRunPlatBerth>? = null,
            keepingLeft: Boolean = false,
            avoiding: Set<Long>? = null,
            memo: Memo,
        ): EmptyRunPlatPath?

        /** `oneWayAgainst(_:length:)` (decision 527 / 2576). */
        fun oneWayAgainst(world: World, line: Line, length: Long): Set<InterlockingTraversal> = emptySet()
    }

    /** The rules of other Swift files the depot rules ask. */
    interface Context : Paths {
        // Where an empty run goes (`EmptyRunPlatforms.swift`, `CurveSpeedRuns.swift`, `LineRuns.swift`).

        /** `emptyRunLane(of:on:to:memo:)`. */
        fun emptyRunLane(world: World, train: DeadlockDetTrain, line: Line, station: Long, memo: Memo): EmptyRunPlatLane?

        /** `ownBerths(of:at:length:lane:memo:)`, of a line. */
        fun ownBerths(world: World, line: Line, station: Long, length: Long, lane: EmptyRunPlatLane?, memo: Memo): Set<EmptyRunPlatBerth>?

        /** `ownBerths(of:at:memo:)`, of a train's line. */
        fun ownBerths(world: World, train: DeadlockDetTrain, station: Long, memo: Memo): Set<EmptyRunPlatBerth>?

        /** `keptToOwnBerths(_:from:toStation:for:own:memo:)`. */
        fun keptToOwnBerths(
            world: World,
            path: EmptyRunPlatPath,
            from: EmptyRunPlatPosition,
            toStation: Long,
            train: DeadlockDetTrain,
            own: Set<EmptyRunPlatBerth>?,
            memo: Memo,
        ): EmptyRunPlatPath

        /** `keepsClear(_:of:at:memo:)`. */
        fun keepsClear(world: World, other: DeadlockDetTrain, own: Set<EmptyRunPlatBerth>?, station: Long, memo: Memo): Boolean

        /** `plannedSeconds(length:line:limits:)` over [along], under `speedLimits(from:along:below:)` below the line's top speed. */
        fun plannedSeconds(world: World, from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: Line): Long?

        /** `facesRingWay(_:_:on:at:paths:)`. */
        fun facesRingWay(world: World, placement: EmptyRunPlatPlacement, way: EmptyRunPlatRingDirection, line: Line, stop: Int, memo: Memo): Boolean

        // Depots left by turning back inside them (`DepotTurnBack.swift`, decision 1994).

        override fun yard(world: World, station: Long, train: DeadlockDetTrain, memo: Memo): Yard?

        /** `standsInside(_:depot:paths:)`. */
        fun standsInside(world: World, train: DeadlockDetTrain, depot: Long, memo: Memo): Boolean

        /** `trainsByWayOut(of:from:paths:)`. */
        fun trainsByWayOut(world: World, line: Line, depot: Long, memo: Memo): List<Long>

        /** `pullOutFromInside(of:for:in:to:way:paths:)`. */
        fun pullOutFromInside(
            world: World,
            line: Line,
            train: DeadlockDetTrain,
            depot: Long,
            stop: Long,
            way: EmptyRunPlatRingDirection?,
            memo: Memo,
        ): EmptyTurnBackTrip?

        /** `trainComingForward(of:memo:)`. */
        fun trainComingForward(world: World, line: Line, memo: Memo): Move?

        /** `trainPuttingAway(of:memo:)`. */
        fun trainPuttingAway(world: World, line: Line, memo: Memo): Move?

        /** The seconds `trainsToComeForward(of:memo:)` has its trains come forward at. */
        fun timesToComeForward(world: World, line: Line, memo: Memo): List<Long>

        /** `hasTrainOnAHeadshunt(of:paths:)`. */
        fun hasTrainOnAHeadshunt(world: World, line: Line, memo: Memo): Boolean

        // Dispatching (`WorldDispatch.swift`, `DispatchPattern.swift`, `ServiceLine.swift`).

        /** `plannedService(of:_:at:memo:)`. */
        fun plannedService(world: World, line: Line, service: Int, at: GameTime, memo: Memo): Planned?

        /** `nextDispatch(of:_:from:planned:)` from the first call. */
        fun nextDispatch(world: World, line: Line, stream: DeadlockDetDispatchStream, planned: Planned): GameTime?

        /** Whether `readyTrip(of:on:_:memo:)` finds a trip. */
        fun hasReadyTrip(world: World, train: DeadlockDetTrain, line: Line, service: Int, memo: Memo): Boolean

        /** `ServiceLine.nextChange(after:in:)` on the world's service day. */
        fun nextChange(world: World, line: Line, after: GameTime): GameTime?

        /** `firstDeparture(of:on:calling:)`. */
        fun firstDeparture(world: World, train: DeadlockDetTrain, trip: EmptyTurnBackTrip, stops: List<Long>): DeadlockDetTrain?

        /** Decision 1821: `dispatchTier(of:memo:)`. */
        fun dispatchTier(world: World, line: Line, memo: Memo): DispatchTier

        /** Decision 1911: `isSpreadOut(_:memo:)`. */
        fun isSpreadOut(world: World, line: Line, memo: Memo): Boolean

        /** Decision 1911: `isOnASpreadOutLine(_:memo:)`. */
        fun isOnASpreadOutLine(world: World, train: DeadlockDetTrain, memo: Memo): Boolean

        // Runs (`LineRuns.swift`).

        /** `dueRunDeparture(of:on:memo:)`. */
        fun dueRunDeparture(world: World, train: DeadlockDetTrain, line: Line, memo: Memo): DeadlockDetTrain?

        /** `dueRunPreferredDeparture(of:on:memo:)`. */
        fun dueRunPreferredDeparture(world: World, train: DeadlockDetTrain, line: Line, memo: Memo): DeadlockDetTrain?

        /**
         * [train] sent out now on run [run] of [line] on [day]: `runTrip(of:_:for:memo:)`,
         * its `timetable(_:calling:day:sentOutAt:)`, then `sentOut(_:on:paths:)`.
         */
        fun runSentOut(world: World, line: Line, run: Int, train: DeadlockDetTrain, day: Long, memo: Memo): DeadlockDetTrain?

        // Empty runs that turn back or wait (`EmptyRunTurnBack.swift`, `EmptyRunWaits.swift`).

        /** `turnedBackForARun(of:index:memo:)`. */
        fun turnedBackForARun(world: World, line: Line, index: Int, memo: Memo): Boolean

        /** `turnBackDepotEntry(of:index:memo:)`. */
        fun turnBackDepotEntry(world: World, line: Line, index: Int, memo: Memo): Entry?

        /** `turnBackRun(of:for:to:paths:)`. */
        fun turnBackRun(world: World, line: Line, train: DeadlockDetTrain, targets: List<Long>, memo: Memo): EmptyTurnBackTrip?

        /** `turnBackPullOut(of:to:soon:ready:memo:)`. */
        fun turnBackPullOut(world: World, line: Line, station: Long, soon: List<Long>, ready: List<Long>, memo: Memo): Move?

        /** `turnBackLeads(of:to:memo:)`. */
        fun turnBackLeads(world: World, line: Line, station: Long, memo: Memo): List<Long>

        /** `emptyRunWaits(_:of:lead:memo:)`. */
        fun emptyRunWaits(world: World, leaving: DeadlockDetTrain, line: Line, lead: Long, memo: Memo): Boolean

        // Track held and asked for (`RouteNeeds.swift`, `RouteReservation.swift`, `RouteFollowing.swift`, `ApproachLocking.swift`).

        /** `reservingDeparture(_:memo:)`. */
        fun reservingDeparture(world: World, train: DeadlockDetTrain, memo: Memo): DeadlockDetReserving

        /** `reserving(_:following:memo:)`. */
        fun reserving(world: World, train: DeadlockDetTrain, following: Boolean, memo: Memo): DeadlockDetReserving

        /** The holder `awaitedRoute(of:memo:)` finds. */
        fun awaitedRouteHolder(world: World, train: Long, memo: Memo): Long?

        /** What `awaitedRouteCover(of:plan:memo:)` contains, under the step's `trafficPlan(memo:)`. */
        fun awaitedRouteCover(world: World, train: DeadlockDetTrain, memo: Memo): ((LoopCrossingResource) -> Boolean)?

        /** `heldTrack(_:memo:)`. */
        fun heldTrack(world: World, train: DeadlockDetTrain, memo: Memo): HeldTrack

        /** `held(_:)`. */
        fun held(world: World, train: DeadlockDetTrain): Set<LoopCrossingResource>

        /** The resources of `routeEnvelope(of:)`. */
        fun routeEnvelope(world: World, train: DeadlockDetTrain): Set<LoopCrossingResource>

        /** `approachEnd(of:_:)`, of `authorityEnvelopes(of:along:)`. */
        fun approachEnd(world: World, train: DeadlockDetTrain, along: List<EmptyRunPlatStretch>): Long?

        /** `authorityEnvelope(_:to:)`, of `authorityEnvelopes(of:along:)`. */
        fun authorityEnvelope(world: World, train: DeadlockDetTrain, along: List<EmptyRunPlatStretch>, to: Long): Set<LoopCrossingResource>

        /** `RailwayNetwork.fouls(_:_:)`, with the second asked a resource at a time. */
        fun fouls(world: World, track: Collection<LoopCrossingResource>, isIn: (LoopCrossingResource) -> Boolean): Boolean
    }

    // endregion

    // region Where trains stand

    /** Whether [train], without a service, stands at one of [line]'s depots (`isInDepot(_:of:)`). */
    fun isInDepot(world: World, train: DeadlockDetTrain, line: Line): Boolean {
        if (line.depots.isEmpty() || train.execution != null) return false
        return line.depots.any { world.isStopped(train, it) }
    }

    /** Whether [train], without a service, stands at any depot (`standsInADepot(_:)`). */
    fun standsInADepot(world: World, train: DeadlockDetTrain): Boolean {
        if (train.execution != null || world.stations.none { it.isDepot }) return false
        return world.stationsStoppedAt(train.id).any { world.isDepot(it) }
    }

    /** Whether [train] runs empty to one of [line]'s depots (`isPullingIn(_:of:)`). */
    fun isPullingIn(train: DeadlockDetTrain, line: Line): Boolean {
        if (line.depots.isEmpty() || !train.isDeadheading) return false
        val end = train.timetable.lastOrNull()?.station ?: return false
        return end in line.depots
    }

    /**
     * The berths of depot [station] that [train] may run in to now, or `null`
     * when the station is no depot or every berth is taken
     * (`freeDepotBerths(_:for:paths:)`, decisions 221, 1725 and 1994).
     */
    fun freeDepotBerths(world: World, station: Long, train: DeadlockDetTrain, memo: Memo, context: Context): Set<EmptyRunPlatBerth>? {
        if (!world.isDepot(station)) return null
        context.yard(world, station, train, memo)?.let { return it.berths }
        if (TandemDepotEngine.hasTandemSidings(world, station, train.length)) {
            val berths = TandemDepotEngine.tandemBerths(world, station, train)
            return berths.empty.ifEmpty { berths.behind }.toSet().ifEmpty { null }
        }
        val taken = HashSet<Long>()
        for (other in world.trains) {
            if (other.id == train.id) continue
            other.position?.let { taken += it.traversal.edge }
            if (other.execution != null && other.timetable.lastOrNull()?.station == station) {
                other.movementEdges.lastOrNull()?.let { taken += it }
            }
        }
        return world.network.berths(station, train.length).filterTo(LinkedHashSet()) { it.traversal.edge !in taken }.ifEmpty { null }
    }

    /** Whether depot [station] has a siding at all a train [length] long fits on (`depotFits(_:length:)`, decision 547). */
    fun depotFits(world: World, station: Long, length: Long): Boolean = world.network.berths(station, length).isNotEmpty()

    /**
     * Whether depot [station] has a siding for [train] beyond those the trains
     * on their way in will take (`depotHasRoom(_:for:paths:)`, decisions 280,
     * 1725 and 1994).
     */
    fun depotHasRoom(world: World, station: Long, train: DeadlockDetTrain, memo: Memo, yards: Yards): Boolean {
        yards.yard(world, station, train, memo)?.let { return it.berths != null }
        if (TandemDepotEngine.hasTandemSidings(world, station, train.length)) {
            return TandemDepotEngine.tandemBerths(world, station, train).left > 0
        }
        val sidings = world.network.berths(station, train.length).mapTo(HashSet()) { it.traversal.edge }
        val taken = HashSet<Long>()
        var coming = 0
        for (other in world.trains) {
            if (other.id == train.id) continue
            val head = other.position?.traversal?.edge
            if (head != null && head in sidings) {
                taken += head
            } else if (other.execution != null && other.timetable.lastOrNull()?.station == station) {
                coming += 1
            }
        }
        return sidings.size - taken.size > coming
    }

    /**
     * When [train] is at the station of its timetable entry [stop] of
     * [cycle]; when the service ends there, until it leaves again, or with no
     * end (`platformTimes(of:stop:cycle:)`, decision 228).
     */
    fun platformTimes(world: World, train: DeadlockDetTrain, stop: Int, cycle: Long, memo: Memo, yards: Yards): Stay {
        val arrival = scheduledArrival(train, stop, cycle).seconds
        if (train.callAfter(stop, cycle) != null) return Stay(arrival, scheduledDeparture(train, stop, cycle).seconds)
        return Stay(arrival, runLeaving(world, train, train.timetable[stop].station, arrival, memo, yards) ?: Long.MAX_VALUE)
    }

    private data class Waiting(val order: Int, val id: Long)

    private data class Arriving(val time: Long, val order: Int, val id: Long)

    /**
     * When [train], of a line with runs, standing at [station] without a
     * service from [readyAt] on, leaves it, or `null` when it stands there
     * until it is moved (`runLeaving(of:at:readyAt:)`, decision 228). Decision
     * 2606: a depot without room for it is none to go to.
     */
    fun runLeaving(world: World, train: DeadlockDetTrain, station: Long, readyAt: Long, memo: Memo, yards: Yards): Long? {
        val line = world.lineWithRunsOf(train.id) ?: return null
        val now = world.now.seconds
        val horizon = Math.addExact(now, RunDepotEngine.RUN_DEPOT_LOOKAHEAD)
        val starts = RunDepotEngine.pendingRunStarts(world, line, station).sorted()
        val wanted = starts.count { it <= horizon }
        // Those waiting now, in ID order, and those arriving, by arrival.
        val waiting = ArrayList<Waiting>()
        val arriving = ArrayList<Arriving>()
        for ((order, id) in line.trains.withIndex()) {
            val other = (if (id == train.id) train else world.train(id)) ?: continue
            if (other.position == null || other.movementRate <= 0L) continue
            val last = other.timetable.lastOrNull()
            if (id == train.id) {
                if (readyAt <= now && other.execution == null) waiting += Waiting(order, id) else arriving += Arriving(readyAt, order, id)
            } else if (other.execution == null && world.isStopped(other, station)) {
                waiting += Waiting(order, id)
            } else if (other.execution != null && last != null && last.station == station) {
                arriving += Arriving(last.arrival.seconds, order, id)
            }
        }
        val hasRoom = line.depots.any { depotHasRoom(world, it, train, memo, yards) }
        if (hasRoom && waiting.indexOfFirst { it.id == train.id } >= wanted) return Math.addExact(now, DEPOT_LEAVING)
        val pool = (if (hasRoom) waiting.take(wanted) else waiting).toMutableList()
        arriving.sortWith(compareBy({ it.time }, { it.order }))
        var next = 0
        for (start in starts) {
            while (next < arriving.size && arriving[next].time <= start) {
                pool += Waiting(arriving[next].order, arriving[next].id)
                next += 1
            }
            val first = pool.minByOrNull { it.order } ?: continue
            if (first.id == train.id) return if (start <= horizon || !hasRoom) start else Math.addExact(readyAt, DEPOT_LEAVING)
            pool.remove(first)
        }
        return if (hasRoom) Math.addExact(readyAt, DEPOT_LEAVING) else null
    }

    /**
     * With traffic control off, until when another train is due on each
     * platform of [station] that [train], due there over [times], fits, by the
     * platform's edge: 0 for none, 1 for one standing there now but due to
     * leave in time; `null` where the rule does not apply
     * (`platformWaits(_:for:over:)`, decisions 228, 559 and 612).
     */
    fun platformWaits(world: World, station: Long, train: DeadlockDetTrain, times: Stay, memo: Memo, yards: Yards): Map<Long, Long>? {
        if (world.isTrafficControlEnabled || !world.isPlainStation(station)) return null
        // Decision 612: on a ring each way round has its own track.
        val line = world.lineWithRunsOf(train.id) ?: return null
        if (line.isRing) return null
        val edges = world.network.berths(station, train.length).mapTo(LinkedHashSet()) { it.traversal.edge }
        if (edges.size <= 1) return null
        fun plus(time: Long): Long = EmptyRunPlatNetwork.sumOrNull(time, PLATFORM_CLEARANCE) ?: Long.MAX_VALUE
        val waits = LinkedHashMap<Long, Long>()
        for (edge in edges) waits[edge] = 0L
        fun due(edge: Long, other: Stay, standing: Boolean = false) {
            val before = waits[edge] ?: return
            if (other.from < plus(times.until) && Math.subtractExact(times.from, PLATFORM_CLEARANCE) < other.until) {
                waits[edge] = maxOf(before, plus(other.until))
            } else if (standing) {
                // One standing there now and due to leave in time: free, but
                // after any empty platform.
                waits[edge] = maxOf(before, 1L)
            }
        }
        val now = world.now.seconds
        for (other in world.trains) {
            if (other.id == train.id) continue
            when (val execution = other.execution) {
                is EmptyRunPlatExecution.WaitingAtStop -> {
                    if (other.timetable[execution.stop].station != station) continue
                    val until = platformTimes(world, other, execution.stop, execution.cycle, memo, yards).until
                    for (stretch in world.bodyStretches(other)) due(stretch.traversal.edge, Stay(now, until), standing = true)
                }
                is EmptyRunPlatExecution.TravellingToStop -> {
                    if (other.timetable[execution.stop].station != station) continue
                    // Decision 559: not one that comes there only past `train`.
                    if (comesPast(world, train, other)) continue
                    val edge = other.movementEdges.lastOrNull() ?: other.position?.traversal?.edge ?: continue
                    due(edge, platformTimes(world, other, execution.stop, execution.cycle, memo, yards))
                }
                null -> {
                    val parts = world.bodyStretches(other).filter { it.traversal.edge in edges }
                    if (parts.isEmpty()) continue
                    val until = runLeaving(world, other, station, now, memo, yards) ?: Long.MAX_VALUE
                    for (stretch in parts) due(stretch.traversal.edge, Stay(now, until), standing = true)
                }
            }
        }
        return waits
    }

    /** Whether [other], on its way, can come to its call only past [train] (`comesPast(_:_:)`, decision 559). */
    fun comesPast(world: World, train: DeadlockDetTrain, other: DeadlockDetTrain): Boolean {
        val body = world.bodyStretches(train)
        val position = other.position
        if (body.isEmpty() || position == null) return false
        if (body.any { it.traversal == position.traversal && position.offset <= it.from }) return true
        val edges = body.mapTo(HashSet()) { it.traversal.edge }
        return other.remainingEdges.any { it in edges }
    }

    /** The edges trains other than [train] stand on, those travelling to a stop left out. */
    private fun standingEdges(world: World, train: DeadlockDetTrain): Set<Long> {
        val standing = LinkedHashSet<Long>()
        for (other in world.trains) {
            if (other.id != train.id && !isMoving(other)) standing += world.bodyEdges(other)
        }
        return standing
    }

    /**
     * The way from [start] into one of depot [station]'s free sidings for
     * [train], or `null` (`pathIntoDepot(_:from:for:memo:)`, decisions 202, 221
     * and 228).
     */
    fun pathIntoDepot(
        world: World,
        station: Long,
        start: EmptyRunPlatPosition,
        train: DeadlockDetTrain,
        memo: Memo,
        context: Context,
    ): EmptyRunPlatPath? {
        val free = freeDepotBerths(world, station, train, memo, context) ?: return null
        if (!world.isTrafficControlEnabled && world.followsRealTimetable(train)) {
            val standing = standingEdges(world, train)
            if (standing.isNotEmpty()) {
                return context.path(world, start, station, train.length, free, keepingLeft = true, avoiding = standing, memo = memo)
            }
        }
        return context.path(world, start, station, train.length, free, keepingLeft = true, memo = memo)
    }

    /** A way out of a depot, and the edges it keeps off. */
    data class WayOut(val path: EmptyRunPlatPath, val standing: Set<Long>)

    /**
     * The way out of depot [depot] to station [call] for [train], with traffic
     * control off, when [nearest], its shortest, runs over track where another
     * train stands; `null` when it may stay as it is
     * (`pathOutOfDepot(_:to:from:for:nearest:)`, decision 547).
     */
    fun pathOutOfDepot(
        world: World,
        depot: Long,
        call: Long,
        start: EmptyRunPlatPosition,
        train: DeadlockDetTrain,
        nearest: EmptyRunPlatPath,
        memo: Memo,
        paths: Paths,
    ): WayOut? {
        if (world.isTrafficControlEnabled || !world.isDepot(depot) || !world.followsRealTimetable(train)) return null
        val standing = standingEdges(world, train)
        if (nearest.traversals.none { it.edge in standing }) return null
        val eligible = world.network.berths(call, train.length).toSet()
        val kept = paths.path(world, start, call, train.length, eligible, keepingLeft = false, avoiding = standing, memo = memo)
        // Only a way that does keep off them.
        if (kept == null || kept.traversals.any { it.edge in standing }) return null
        return WayOut(kept, standing)
    }

    /** Whether [train] is travelling to a stop of its service (`isMoving(_:)`). */
    private fun isMoving(train: DeadlockDetTrain): Boolean = train.execution is EmptyRunPlatExecution.TravellingToStop

    /**
     * The edges with a platform of a depot, but those of a depot with a
     * platform on [except], where a train starts (`sidings(except:cache:)`,
     * decisions 209 and 1254).
     */
    fun sidings(world: World, except: Long, memo: Memo): Set<Long> {
        val index = memo.depotSidings ?: depotSidings(world).also { memo.depotSidings = it }
        if (index.all.isEmpty()) return emptySet()
        val starting = index.stationsByEdge[except] ?: return index.all
        return index.platforms.filter { it.first !in starting }.mapTo(LinkedHashSet()) { it.second }
    }

    private fun depotSidings(world: World): DepotSidings {
        val platforms = if (world.stations.any { it.isDepot }) {
            world.network.platforms.sorted().filter { world.isDepot(it.station) }
        } else {
            emptyList()
        }
        return DepotSidings(
            all = platforms.mapTo(LinkedHashSet()) { it.edge },
            platforms = platforms.map { it.station to it.edge },
            stationsByEdge = platforms.groupBy({ it.edge }, { it.station }).mapValues { it.value.toSet() },
        )
    }

    /**
     * The fastest empty run that takes [train], stopped at a station, to one of
     * [targets], as it stands or turned round; `null` when there is none
     * (`emptyRun(of:for:to:facing:turning:paths:)`, decisions 172, 209, 535,
     * 1199, 1286, 1398 and 1725).
     *
     * With [facing], first to a berth it stands at facing that way round the
     * ring. With [turning], only as it stands (`false`) or turned round (`true`).
     */
    fun emptyRun(
        world: World,
        line: Line,
        train: DeadlockDetTrain,
        targets: List<Long>,
        facing: EmptyRunPlatRingDirection? = null,
        turning: Boolean? = null,
        memo: Memo,
        context: Context,
    ): EmptyTurnBackTrip? {
        val placement = train.placement ?: return null
        val here = world.stationsStoppedAt(train.id).firstOrNull() ?: return null
        var best: EmptyTurnBackTrip? = null
        var bestSeconds = 0L
        // With a way, a facing berth first, and any berth only when no facing
        // one can be reached.
        for (facingOnly in if (facing == null) listOf(false) else listOf(true, false)) {
            if (best != null) continue
            for (end in targets) {
                val berths = if (facingOnly && facing != null) ringBerths(world, end, facing, line, train.length, memo, context) else null
                if (facingOnly && berths == null) continue
                // Decision 1286: to a stop of the line, the way to one of its
                // own berths there. Decision 1398: those of the lane of the
                // run it is for.
                val own = if (berths == null) {
                    val lane = context.emptyRunLane(world, train, line, end, memo)
                    context.ownBerths(world, line, end, train.length, lane, memo)
                } else {
                    null
                }
                for (turns in booleanArrayOf(false, true)) {
                    if (turning != null && turning != turns) continue
                    val from = if (turns) world.network.turnedRound(placement) else placement
                    val path = if (berths != null) {
                        context.path(world, from.position, end, train.length, berths, keepingLeft = true, memo = memo)
                    } else {
                        context.path(world, from.position, end, train.length, memo = memo)
                            ?.let { context.keptToOwnBerths(world, it, from.position, end, train, own, memo) }
                    } ?: continue
                    val seconds = if (path.distance > 0L) context.plannedSeconds(world, from, path, line) ?: continue else 0L
                    if (best == null || seconds < bestSeconds) {
                        bestSeconds = seconds
                        best = EmptyTurnBackTrip(turns, placement.position, EmptyTurnBackDeadheadRun(here, end, seconds))
                    }
                }
            }
        }
        return best
    }

    /**
     * The berths of [station], a stop of ring [line], where a train [length]
     * long stands facing [way] round it; `null` when there are none, or the line
     * is no ring (`ringBerths(of:facing:on:length:paths:)`, decisions 535 and 1306).
     */
    fun ringBerths(
        world: World,
        station: Long,
        way: EmptyRunPlatRingDirection,
        line: Line,
        length: Long,
        memo: Memo,
        context: Context,
    ): Set<EmptyRunPlatBerth>? {
        val query = RingBerthsQuery(line.id, station, way, length)
        memo.ringBerths[query]?.let { return it.value }
        val stop = line.stops.indexOf(station)
        val found = if (line.isRing && stop >= 0) {
            world.network.berths(station, length).filterTo(LinkedHashSet<EmptyRunPlatBerth>()) { berth ->
                val standing = EmptyRunPlatPlacement(EmptyRunPlatPosition(berth.traversal, berth.offset), emptyList(), length)
                context.facesRingWay(world, standing, way, line, stop, memo)
            }.ifEmpty { null }
        } else {
            null
        }
        memo.ringBerths[query] = Kept(found)
        return found
    }

    /**
     * The way round ring [line] that a train sent out of a depot to [station]
     * is for: of the runs still to leave there, the way of the first no train
     * waiting there takes; `null` when every run has a train
     * (`ringPullOutWay(of:to:paths:)`, decisions 535 and 1306).
     */
    fun ringPullOutWay(world: World, line: Line, station: Long, memo: Memo, context: Context): EmptyRunPlatRingDirection? {
        if (!line.isRing || !line.hasRuns) return null
        val stop = line.stops.indexOf(station)
        if (stop < 0) return null
        var best: EmptyRunPlatRingDirection? = null
        var bestStart = 0L
        for (way in EmptyRunPlatRingDirection.entries) {
            val waiting = line.trains.count { id ->
                val train = world.train(id)
                val placement = train?.placement
                train != null && train.execution == null && placement != null && world.isStopped(train, station) &&
                    context.facesRingWay(world, placement, way, line, stop, memo)
            }
            val starts = RunDepotEngine.pendingRunStarts(world, line, station, way, memo).sorted()
            if (starts.size <= waiting || (best != null && starts[waiting] >= bestStart)) continue
            best = way
            bestStart = starts[waiting]
        }
        return best
    }

    /**
     * The berths a train of a ring with runs, sent out of a depot and leaving
     * it from stop [leaving], runs to at [call]; `null` for any other departure
     * (`ringPullOutBerths(of:leaving:to:memo:)`, decisions 535 and 1306).
     */
    fun ringPullOutBerths(
        world: World,
        train: DeadlockDetTrain,
        leaving: Int,
        call: Long,
        memo: Memo,
        context: Context,
    ): Set<EmptyRunPlatBerth>? {
        if (!train.isDeadheading || !world.isDepot(train.timetable[leaving].station) || !world.isPlainStation(call)) return null
        val line = world.lines.firstOrNull { it.isRing && it.hasRuns && train.id in it.trains } ?: return null
        val way = ringPullOutWay(world, line, call, memo, context) ?: return null
        return ringBerths(world, call, way, line, train.length, memo, context)
    }

    /** Where a train out of [line]'s depot runs to for [service] (`pullOutTargets(of:service:)`). */
    private fun pullOutTargets(world: World, line: Line, service: Int): List<Long> {
        val calls = line.service.callsOfService(service)
        if (!world.flexDispatch) return listOf(line.stops[calls[0]])
        if (line.isRing) return line.stops
        return listOf(line.stops[calls[0]], line.stops[calls[calls.size - 1]])
    }

    /** The empty run out of [line]'s depot for [train], kept for where it stands (`pullOutTrip(of:on:_:memo:)`). */
    private fun pullOutTrip(world: World, train: DeadlockDetTrain, line: Line, service: Int, memo: Memo, context: Context): EmptyTurnBackTrip? {
        val placement = train.placement ?: return null
        val known = memo.depotTrips[train.id]
        if (known != null && known.first == placement) return known.second
        val trip = emptyRun(world, line, train, pullOutTargets(world, line, service), memo = memo, context = context)
        memo.depotTrips[train.id] = placement to trip
        return trip
    }

    /**
     * The whole minutes before its trip a train out of the depot leaves: its
     * least dwell and the run's seconds, and the way on of a run that turns
     * back, rounded up, and a minute more (`lead(of:)`, decisions 209 and 1701).
     */
    fun lead(run: EmptyTurnBackDeadheadRun): Long {
        val seconds = Math.addExact(Math.addExact(TERMINAL_MINIMUM_DWELL, run.seconds), run.onward)
        return roundedUpMinutes(seconds) + 1L
    }

    private fun roundedUpMinutes(seconds: Long): Long =
        seconds / GameTime.SECONDS_PER_MINUTE + if (seconds % GameTime.SECONDS_PER_MINUTE == 0L) 0L else 1L

    /** How many trains [line]'s [stream] runs at [time] and its headway then, or `null` (`wanted(_:_:at:memo:)`). */
    private fun wanted(world: World, line: Line, stream: DeadlockDetDispatchStream, time: GameTime, memo: Memo, context: Context): Planned? {
        val planned = context.plannedService(world, line, stream.service, time, memo) ?: return null
        return if (stream.direction == null) planned else planned.copy(trains = planned.trains / 2)
    }

    /** The trains of [line]'s [stream] that run a service, but those running empty to the depot (`runningTrains(of:_:)`). */
    fun runningTrains(world: World, line: Line, stream: DeadlockDetDispatchStream): Int = line.trainsOf(stream).toSet().count { id ->
        val index = trainPosition(world, id)
        index != null && world.trains[index].execution != null && !isPullingIn(world.trains[index], line)
    }

    /** Where train [id] is among the world's, found by halving, and from the start were it not found so (`trainPosition(of:)`). */
    fun trainPosition(world: World, id: Long): Int? {
        var low = 0
        var high = world.trains.size
        while (low < high) {
            val middle = (low + high) / 2
            if (world.trains[middle].id < id) low = middle + 1 else high = middle
        }
        if (low < world.trains.size && world.trains[low].id == id) return low
        return world.trains.indexOfFirst { it.id == id }.takeIf { it >= 0 }
    }

    // endregion

    // region Out of the depot

    /** Whether a train of [line]'s [stream] waits to be sent out or is on its way to an end to be (`hasTrainOnItsWay(_:_:memo:)`). */
    private fun hasTrainOnItsWay(world: World, line: Line, stream: DeadlockDetDispatchStream, memo: Memo, context: Context): Boolean {
        for (id in line.trainsOf(stream)) {
            val train = world.train(id) ?: continue
            if (train.execution != null) {
                if (train.isDeadheading && !isPullingIn(train, line)) return true
                continue
            }
            if (!isInDepot(world, train, line) && context.hasReadyTrip(world, train, line, stream.service, memo)) return true
        }
        return false
    }

    /** Whether the run out of the depot that takes [lead] minutes is due now for [line]'s [stream] (`isPullOutDue(_:_:lead:memo:)`). */
    private fun isPullOutDue(world: World, line: Line, stream: DeadlockDetDispatchStream, lead: Long, memo: Memo, context: Context): Boolean {
        val time = timePlusMinutes(world.now, lead) ?: return false
        val wanted = wanted(world, line, stream, time, memo, context) ?: return false
        if (runningTrains(world, line, stream) >= wanted.trains) return false
        // Decision 309: when the line's pattern sends its next train out.
        val due = context.nextDispatch(world, line, stream, wanted) ?: return true
        return due <= time
    }

    /**
     * The train of [line]'s [stream] to send out of the depot now, with its
     * empty run, or `null` (`trainLeavingDepot(of:_:memo:)`, decisions 209, 221
     * and 1725).
     */
    fun trainLeavingDepot(world: World, line: Line, stream: DeadlockDetDispatchStream, memo: Memo, context: Context): Move? {
        if (line.depots.isEmpty() || line.hasRuns || world.now.seconds < 0L || hasTrainOnItsWay(world, line, stream, memo, context)) return null
        var ids = line.trainsOf(stream)
        if (line.depots.size > 1) {
            val seconds = HashMap<Long, Long>()
            for (id in ids) {
                val train = world.train(id) ?: continue
                if (!isInDepot(world, train, line)) continue
                pullOutTrip(world, train, line, stream.service, memo, context)?.deadhead?.let { seconds[id] = it.seconds }
            }
            ids = ids.sortedWith(compareBy({ seconds[it] ?: Long.MAX_VALUE }, { it }))
        }
        for (id in ids) {
            val index = world.trainIndex(id) ?: continue
            val train = world.trains[index]
            if (train.movementRate <= 0L || !isInDepot(world, train, line)) continue
            var trip = pullOutTrip(world, train, line, stream.service, memo, context) ?: continue
            // Decision 1725: not one boxed in on its siding; the other way off
            // it where that way is clear.
            val depot = line.depots.firstOrNull { world.isStopped(train, it) }
            if (depot != null && TandemDepotEngine.isBoxedIn(world, train, depot, trip.turnsFirst)) {
                val turned = !trip.turnsFirst
                if (TandemDepotEngine.isBoxedIn(world, train, depot, turned)) continue
                trip = emptyRun(
                    world, line, train, pullOutTargets(world, line, stream.service),
                    turning = turned, memo = memo, context = context,
                ) ?: continue
            }
            val run = trip.deadhead ?: continue
            if (!isPullOutDue(world, line, stream, lead(run), memo, context)) continue
            if (isRouteHeld(world, line, train, trip, memo, context)) continue
            return Move(index, trip)
        }
        return null
    }

    /** Whether, under traffic control, [train] cannot take its route now on [trip]. */
    private fun isRouteHeld(world: World, line: Line, train: DeadlockDetTrain, trip: EmptyTurnBackTrip, memo: Memo, context: Context): Boolean {
        if (!world.isTrafficControlEnabled) return false
        val leaving = context.firstDeparture(world, train, trip, line.stops) ?: return false
        return context.reservingDeparture(world, leaving, memo) is DeadlockDetReserving.Held
    }

    // endregion

    // region Into the depot

    /**
     * The train of [line]'s [stream] to send into the depot now, with its empty
     * run to the depot it reaches soonest, or `null`
     * (`trainEnteringDepot(of:_:memo:)`, decisions 209, 221 and 280).
     */
    fun trainEnteringDepot(world: World, line: Line, stream: DeadlockDetDispatchStream, memo: Memo, context: Context): Move? {
        for (index in depotEntryCandidates(world, line, stream, memo, context)) {
            val train = world.trains[index]
            val trip = emptyRun(world, line, train, line.depots, memo = memo, context = context) ?: continue
            // Decision 280: under traffic control, only with a siding for it.
            val depot = trip.deadhead?.to
            if (world.isTrafficControlEnabled && depot != null && !depotHasRoom(world, depot, train, memo, context)) continue
            if (isRouteHeld(world, line, train, trip, memo, context)) continue
            return Move(index, trip)
        }
        return null
    }

    /**
     * The trains [trainEnteringDepot] would send into a depot, by index, in the
     * order it tries them (`depotEntryCandidates(of:_:memo:)`, decision 497).
     */
    fun depotEntryCandidates(world: World, line: Line, stream: DeadlockDetDispatchStream, memo: Memo, context: Context): List<Int> {
        if (line.depots.isEmpty() || line.hasRuns || world.now.seconds < 0L) return emptyList()
        val waiting = ArrayList<Int>()
        val stranded = ArrayList<Int>()
        for (id in line.trainsOf(stream)) {
            val index = world.trainIndex(id) ?: continue
            val train = world.trains[index]
            if (train.execution != null || train.position == null || train.movementRate <= 0L || isInDepot(world, train, line) ||
                world.stationsStoppedAt(id).isEmpty()
            ) {
                continue
            }
            if (context.hasReadyTrip(world, train, line, stream.service, memo)) waiting += index else stranded += index
        }
        // A train sent out for a trip reaches its end up to [WAITING_LEAD]
        // minutes before it: it is not surplus meanwhile.
        val soon = timePlusMinutes(world.now, WAITING_LEAD)
        val needed = maxOf(
            wanted(world, line, stream, world.now, memo, context)?.trains ?: 0,
            soon?.let { wanted(world, line, stream, it, memo, context) }?.trains ?: 0,
        )
        val surplus = runningTrains(world, line, stream) + waiting.size > needed
        return if (surplus) stranded + waiting.reversed() else stranded
    }

    // endregion

    // region Waking

    /**
     * The whole minutes from now until the first minute at which [line]'s
     * [stream] may send a train into or out of its depot, or `null` if none can
     * before something changes (`minutesUntilDepotMove(of:_:memo:)`, decision 209).
     */
    fun minutesUntilDepotMove(world: World, line: Line, stream: DeadlockDetDispatchStream, memo: Memo, context: Context): Long? {
        if (line.depots.isEmpty() || line.hasRuns) return null
        val now = world.now
        if (now.seconds < 0L) return minutes(now, GameTime.ZERO)
        if (trainEnteringDepot(world, line, stream, memo, context) != null || trainLeavingDepot(world, line, stream, memo, context) != null) return 0L
        var soonest: Long? = null
        fun wake(time: GameTime?) {
            if (time == null || time <= now) return
            soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, time))
        }
        fun wakeAtChange(lead: Long, after: GameTime) = wake(context.nextChange(world, line, after)?.let { timePlusMinutes(it, -lead) })
        val waits = line.trainsOf(stream).any { id ->
            val train = world.train(id)
            train != null && train.execution == null && !isInDepot(world, train, line) && world.stationsStoppedAt(id).isNotEmpty()
        }
        if (waits) {
            wake(context.nextChange(world, line, now))
            timePlusMinutes(now, WAITING_LEAD)?.let { wakeAtChange(WAITING_LEAD, it) }
        }
        if (hasTrainOnItsWay(world, line, stream, memo, context)) return soonest
        for (id in line.trainsOf(stream)) {
            val train = world.train(id) ?: continue
            if (train.movementRate <= 0L || !isInDepot(world, train, line)) continue
            val run = pullOutTrip(world, train, line, stream.service, memo, context)?.deadhead ?: continue
            val lead = lead(run)
            val time = timePlusMinutes(now, lead) ?: continue
            wakeAtChange(lead, time)
            val wanted = wanted(world, line, stream, time, memo, context) ?: continue
            context.nextDispatch(world, line, stream, wanted)?.let { wake(timePlusMinutes(it, -lead)) }
        }
        return soonest
    }

    /** [time] plus [minutes] whole minutes, or `null` when that does not fit (`time(_:plusMinutes:)`). */
    fun timePlusMinutes(time: GameTime, minutes: Long): GameTime? {
        val high = Math.multiplyHigh(minutes, GameTime.SECONDS_PER_MINUTE)
        val seconds = minutes * GameTime.SECONDS_PER_MINUTE
        if (high != seconds shr 63) return null
        return EmptyRunPlatNetwork.sumOrNull(time.seconds, seconds)?.let(::GameTime)
    }

    /** The whole minutes from [now] until the first minute at or after [time] (`minutes(from:until:)`). */
    fun minutes(now: GameTime, time: GameTime): Long {
        val gap = time.seconds - now.seconds
        if (((time.seconds xor now.seconds) and (time.seconds xor gap)) < 0L) return Long.MAX_VALUE
        return roundedUpMinutes(gap)
    }

    // endregion

    // region Costs

    /** The sidings of the depots, one a platform (`depotSidingCount()`, decision 209). */
    fun depotSidingCount(world: World): Long = world.network.platforms.count { world.isDepot(it.station) }.toLong()

    // endregion
}
