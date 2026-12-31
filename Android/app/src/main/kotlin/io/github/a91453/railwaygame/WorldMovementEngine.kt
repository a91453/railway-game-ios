package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of Stages S3, T, U, U2, W2b, W2c and decisions
 * 55, 56, 59, 207, 212, 217, 223, 228, 248, 294, 308, 379, 703, 718, 756, 910,
 * 1061 and 1199): arrival recording, service event & run-move wake timing,
 * step shortening for route ends / freeing routes / traffic-plan waits, batch
 * train movement, held-up run dropping & delaying, incremental passed-track
 * release, and following authority extension of
 * `Sources/GameCore/Railway/WorldMovement.swift`, rule for rule.
 *
 * Pure values, whole numbers only: all new types live inside
 * [WorldMovementEngine] to guarantee zero top-level symbol collisions.
 * GameCore stays the sole authority for a running game; change iOS first
 * (tests lock the Swift source).
 */

/** Train movement, run-curve evaluation, authority extension, and step-shortening rules (`WorldMovement.swift`). */
internal object WorldMovementEngine {
    /** Junction fouling zone from a node: 16 m (`RailwayNetwork.junctionZone`). */
    const val JUNCTION_ZONE: Long = BlockSectionsEngine.JUNCTION_ZONE

    /** Audit counter mirroring `GameWorld.AnswerAudit.checked` (decision 1199). */
    class AnswerAudit(
        var checked: Int = 0,
    )

    /**
     * Remaining distance a real-timetable train may travel in the current
     * minute with traffic control off (`SpacingAllowance`, decision 248).
     */
    data class SpacingAllowance(
        val left: Long,
        val stop: Int,
        val cycle: Long,
    ) {
        val isValid: Boolean get() = left >= 0L && stop >= 0 && cycle >= 0L
    }

    /** Cache key for a solved running curve (`DirectionMemo.CurveQuery`). */
    data class CurveQuery(
        val length: Long,
        val seconds: Long,
        val performance: RollingStockPerformance,
        val limits: List<TrackSpeedLimit>,
    )

    /**
     * A train's route ahead and saturating cumulative ends (`AuthorityEnvelopes`).
     */
    data class AuthorityEnvelopes(
        val stretches: List<TrackStretch>,
        val ends: List<Long>,
        val base: List<TrackResource>,
    ) {
        val length: Long get() = ends.lastOrNull() ?: 0L
    }

    /** Result of `authorityEnd(_:to:)`: stretch index and clipped prefix stretch. */
    data class AuthorityEnd(
        val index: Int,
        val part: TrackStretch,
    )

    /** A following train's current movement authority (`authority(of:memo:)`). */
    data class Authority(
        val left: Long,
        val envelopes: AuthorityEnvelopes,
    )

    /** Result of `travelling(_:distance:memo:)`. */
    data class TravelOutcome(
        val position: TrainCorePosition,
        val cursor: Int,
    )

    /** Snapshot recorded in `moves[seconds]` by [secondsUntilARouteFrees]. */
    data class MoveSnapshot(
        val trains: List<WorldDepartureEngine.SimTrain>,
        val spacingAllowances: Map<TrainID, SpacingAllowance>,
        val switchLies: Map<TrackNodeID, SwitchLie>,
        val moved: Boolean,
    )

    /** Wait entry read by [secondsUntilTrafficChanges] (`ScheduledTrafficWait`). */
    data class TrafficWait(
        val train: TrainID,
        val station: StationID,
        val stop: Int,
        val cycle: Long,
        val other: TrainID,
        val otherStop: Int,
        val otherCycle: Long,
        val departure: GameTime,
    )

    /** Planned corridor point read by [secondsUntilTrafficChanges] (`TrafficPoint`). */
    data class TrafficPoint(
        val station: StationID,
        val stop: Int,
        val cycle: Long,
        val calls: Boolean,
    )

    /** Planned service read by [secondsUntilTrafficChanges] (`TrafficService`). */
    data class TrafficService(
        val trainId: TrainID,
        val points: List<TrafficPoint>,
    )

    /** Traffic plan slice read by [secondsUntilTrafficChanges] (`TrafficPlan`). */
    data class TrafficPlan(
        val services: List<TrafficService> = emptyList(),
        val waits: List<TrafficWait> = emptyList(),
    )

    /** Waiting group readiness time read by [wholeMinutesUntilNextServiceEvent]. */
    data class StationWaitingReadiness(
        val readyAt: List<GameTime?>,
    )

    /** Abstract resource cover read by [releasePassedTrack] and [extendAuthorities]. */
    interface CoverView {
        operator fun contains(resource: TrackResource): Boolean
        val resources: Set<TrackResource>
        fun kept(reservation: List<TrackResource>): List<TrackResource>
    }

    /** Abstract clearance tester returned by `clearOfBlocked` (decision 1199). */
    interface ClearView {
        fun base(resources: List<TrackResource>): Boolean
        fun stretch(stretch: TrackStretch): Boolean
    }

    /** Movement-side direction memo holding curves and released-train LRU (decision 1199). */
    class MovementMemo<PathMemo>(
        val paths: PathMemo,
        val curves: MutableMap<CurveQuery, ServiceRunCurve?> = HashMap(),
        val released: MutableMap<TrainID, MutableList<WorldDepartureEngine.SimTrain>> = HashMap(),
    ) {
        /** Keeps up to 4 most recent released snapshots per train (`DirectionMemo.release(_:)`). */
        fun release(train: WorldDepartureEngine.SimTrain) {
            val known = released.getOrPut(train.id) { ArrayList() }
            if (train in known) return
            known.add(0, train)
            if (known.size > 4) known.removeAt(known.lastIndex)
        }
    }

    /** World state slice read and updated by [WorldMovementEngine]. */
    data class MovementWorld(
        val now: GameTime,
        val network: TrackResourcesNetwork,
        val trains: List<WorldDepartureEngine.SimTrain>,
        val lines: List<TrainLineIndexLine> = emptyList(),
        val freightLineIds: Set<Long> = emptySet(),
        val passengers: List<StationWaitingReadiness> = emptyList(),
        val spacingAllowances: Map<TrainID, SpacingAllowance> = emptyMap(),
        val switchLies: Map<TrackNodeID, SwitchLie> = emptyMap(),
        val cachedRouteCurves: Map<CurveQuery, ServiceRunCurve?> = emptyMap(),
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val realisticOperation: Boolean = false,
        val switchInterlocking: Boolean = false,
    ) {
        fun train(id: TrainID): WorldDepartureEngine.SimTrain? = trains.firstOrNull { it.id == id }
    }

    /** Result of [recordArrivals]. */
    data class ArrivalsResult(
        val world: MovementWorld,
        val arrived: Boolean,
    )

    /** Result of [moveTrains]. */
    data class MoveResult(
        val world: MovementWorld,
        val moved: Boolean,
    )

    /** Result of [dropRunsHeldUp]. */
    data class DropResult(
        val world: MovementWorld,
        val dropped: Boolean,
    )

    /** Result of [extendAuthorities]. */
    data class ExtendResult(
        val world: MovementWorld,
        val extended: Boolean,
    )

    /** Callbacks supplying world / reservation queries for [WorldMovementEngine]. */
    interface MovementOps<PathMemo, Holders, Blocked> {
        fun isStopped(world: MovementWorld, train: WorldDepartureEngine.SimTrain, atStation: StationID): Boolean
        fun logArrival(world: MovementWorld, index: Int): MovementWorld
        fun assignedLine(world: MovementWorld, trainId: TrainID): Long?
        fun countLineTrip(world: MovementWorld, lineId: Long, lateSeconds: Long): MovementWorld

        fun routeStretches(world: MovementWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.RouteStretches
        fun bodyStretches(world: MovementWorld, train: WorldDepartureEngine.SimTrain): List<TrackStretch>
        fun networkEntry(world: MovementWorld, after: InterlockingTraversal, intoEdge: Long): TrainMovementEntry?
        fun networkTrail(
            world: MovementWorld,
            after: TrackEdgeID,
            trail: List<TrackEdgeID>,
            entered: List<TrackEdgeID>,
            offset: Long,
            length: Long,
        ): List<TrackEdgeID>

        fun noteSwitches(
            world: MovementWorld,
            from: TrackTraversal,
            entering: List<TrackEdgeID>,
        ): MovementWorld

        fun followsRealTimetable(world: MovementWorld, train: WorldDepartureEngine.SimTrain): Boolean

        fun authority(world: MovementWorld, train: WorldDepartureEngine.SimTrain, memo: MovementMemo<PathMemo>): Authority?
        fun isFollowing(world: MovementWorld, train: WorldDepartureEngine.SimTrain, memo: MovementMemo<PathMemo>): Boolean
        fun foulingEndsTable(world: MovementWorld, paths: PathMemo): ByteArray
        fun isFoulingEnd(world: MovementWorld, edge: TrackEdgeID, node: TrackNodeID): Boolean
        fun cover(world: MovementWorld, stretches: List<TrackStretch>, foulingEnds: ByteArray): CoverView
        fun resourcesCovering(world: MovementWorld, stretches: List<TrackStretch>): List<TrackResource>
        fun foulingNodesCovering(world: MovementWorld, stretches: List<TrackStretch>): List<TrackResource>
        fun envelopeCover(world: MovementWorld, train: WorldDepartureEngine.SimTrain, memo: MovementMemo<PathMemo>): CoverView

        fun approachLimit(
            world: MovementWorld,
            train: WorldDepartureEngine.SimTrain,
            holding: Long,
            envelopes: AuthorityEnvelopes,
            paths: PathMemo,
        ): Long?

        fun followingCover(
            world: MovementWorld,
            train: WorldDepartureEngine.SimTrain,
            envelopes: AuthorityEnvelopes,
            memo: MovementMemo<PathMemo>,
        ): CoverView

        fun trackHolders(world: MovementWorld, memo: MovementMemo<PathMemo>): Holders
        fun holder(world: MovementWorld, cover: CoverView, except: TrainID, holders: Holders): TrainID?
        fun holdersHolding(world: MovementWorld, cover: CoverView, except: TrainID, holders: Holders): List<Boolean>
        fun stopsOn(world: MovementWorld, route: CoverView, train: WorldDepartureEngine.SimTrain): Boolean

        fun reachToExtend(world: MovementWorld, envelopes: AuthorityEnvelopes, beyond: Long): Long?
        fun blockedTrack(world: MovementWorld, except: TrainID, holders: Holders): Blocked
        fun clearOfBlocked(world: MovementWorld, blocked: Blocked, foulingEnds: ByteArray): ClearView
        fun longestAuthority(
            world: MovementWorld,
            envelopes: AuthorityEnvelopes,
            from: Long,
            upTo: Long?,
            clearBase: Boolean,
            startLeading: Int,
            clear: (TrackStretch) -> Boolean,
        ): Long

        fun followingAuthority(world: MovementWorld, envelopes: AuthorityEnvelopes, free: Long): Long
        fun isAuthority(
            world: MovementWorld,
            envelopes: AuthorityEnvelopes,
            to: Long,
            clearBase: Boolean,
            clear: (TrackStretch) -> Boolean,
        ): Boolean

        fun extendReservation(
            world: MovementWorld,
            reservation: List<TrackResource>,
            envelopes: AuthorityEnvelopes,
            from: Long,
            to: Long,
        ): List<TrackResource>

        fun reserving(
            world: MovementWorld,
            train: WorldDepartureEngine.SimTrain,
            following: Boolean,
            memo: MovementMemo<PathMemo>,
        ): WorldDepartureEngine.Reserving

        fun reservingDeparture(
            world: MovementWorld,
            train: WorldDepartureEngine.SimTrain,
            memo: MovementMemo<PathMemo>,
        ): WorldDepartureEngine.Reserving

        fun turnOwed(
            world: MovementWorld,
            train: WorldDepartureEngine.SimTrain,
            memo: MovementMemo<PathMemo>,
        ): TrainID?

        fun trafficHoldEnd(world: MovementWorld, wait: TrafficWait, train: WorldDepartureEngine.SimTrain): GameTime?
        fun trafficReleased(world: MovementWorld, wait: TrafficWait): GameTime?
        fun berths(world: MovementWorld, station: StationID, length: Long): List<WorldDepartureEngine.Berth>
        fun newPathMemo(): PathMemo
    }

    /**
     * Phase 4 of a basic step: records arrivals for every travelling train now
     * stopped at its target station (`GameWorld.recordArrivals()`).
     */
    fun <PathMemo, Holders, Blocked> recordArrivals(
        world: MovementWorld,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): ArrivalsResult {
        var current = world
        var arrived = false
        for (index in current.trains.indices) {
            val execution = current.trains[index].execution as? ServiceDwellExecution.TravellingToStop ?: continue
            val train = current.trains[index]
            if (!ops.isStopped(current, train, train.timetable[execution.stop].station)) continue
            val trains = current.trains.toMutableList()
            trains[index] = trains[index].copy(
                execution = ServiceDwellExecution.WaitingAtStop(execution.stop, execution.cycle),
                times = WorldDepartureEngine.SimTimes(
                    arrival = current.now,
                    departure = trains[index].times?.departure,
                ),
            )
            current = ops.logArrival(current.copy(trains = trains), index)
            arrived = true
            if (current.realisticOperation && execution.stop == train.timetable.size - 1 && !train.isDeadheading) {
                val line = ops.assignedLine(current, train.id)
                if (line != null && line !in current.freightLineIds) {
                    val scheduled = current.trains[index].scheduledArrival(execution.stop, execution.cycle)
                    current = ops.countLineTrip(
                        current,
                        line,
                        ServiceDwellEngine.gap(from = scheduled, to = current.now),
                    )
                }
            }
        }
        return ArrivalsResult(world = current, arrived = arrived)
    }

    /**
     * First second strictly after [after] at which a service dwell or run end
     * happens (`GameWorld.nextServiceEvent(after:)`).
     */
    fun nextServiceEvent(world: MovementWorld, after: GameTime): GameTime? =
        nextServiceEvent(world, after, TrainLineIndex())

    /**
     * [nextServiceEvent], looking up ring membership in [known]
     * (`GameWorld.nextServiceEvent(after:known:)`, decision 703).
     */
    fun nextServiceEvent(world: MovementWorld, after: GameTime, known: TrainLineIndex): GameTime? {
        var soonest: GameTime? = null
        for (train in world.trains) {
            val execution = train.execution ?: continue
            val times = train.times ?: continue
            val event: GameTime? = when (execution) {
                is ServiceDwellExecution.WaitingAtStop -> when {
                    times.exchangeEnd == null -> WorldDepartureEngine.saturatingPlus(
                        times.arrival,
                        ServiceDwellEngine.DOOR_OPENING,
                    )

                    times.closing == null -> WorldDepartureEngine.closingStart(
                        train = train,
                        stop = execution.stop,
                        cycle = execution.cycle,
                        times = times,
                        lines = world.lines,
                        known = known,
                    )

                    else -> WorldDepartureEngine.departureDue(train)
                }

                is ServiceDwellExecution.TravellingToStop -> times.run?.end
            }
            if (event != null && event > after && event < (soonest ?: GameTime(Long.MAX_VALUE))) {
                soonest = event
            }
        }
        return soonest
    }

    /**
     * Whole minutes an idle step may skip before the next service event or run
     * move (`GameWorld.wholeMinutesUntilNextServiceEvent(passengersWaiting:)`).
     */
    fun wholeMinutesUntilNextServiceEvent(
        world: MovementWorld,
        passengersWaiting: Boolean,
    ): Long? {
        val now = world.now
        val hasOpenDoors = world.trains.any { train ->
            train.execution is ServiceDwellExecution.WaitingAtStop && train.times?.closing == null
        }
        if (hasOpenDoors && (passengersWaiting || world.passengers.any { station ->
                station.readyAt.any { it != null && it >= now }
            })
        ) {
            return 0L
        }
        val nextService = nextServiceEvent(world, WorldDepartureEngine.saturatingPlus(now, -1L))
        val nextMove = nextRunMove(world, now)
        val event = listOfNotNull(nextService, nextMove).minOrNull() ?: return null
        val gap = event.seconds - now.seconds
        val overflow = ((event.seconds xor now.seconds) and (event.seconds xor gap)) < 0L
        return if (overflow) Long.MAX_VALUE else gap / GameTime.SECONDS_PER_MINUTE
    }

    /**
     * First second at or after [from] in which some travelling train's run
     * moves it farther along its curve (`GameWorld.nextRunMove(from:)`).
     */
    fun nextRunMove(world: MovementWorld, from: GameTime): GameTime? {
        var soonest: GameTime? = null
        for (train in world.trains) {
            if (train.execution !is ServiceDwellExecution.TravellingToStop) continue
            val run = train.times?.run ?: continue
            if (run.end <= from) continue
            val curve = runCurve(world, run, train.performance) ?: continue
            val covered = run.distance(on = curve, from = run.start, to = from)
            var low = WorldDepartureEngine.saturatingPlus(from, 1L).seconds
            var high = run.end.seconds
            while (low < high) {
                val middle = low + Math.subtractExact(high, low) / 2L
                if (run.distance(on = curve, from = run.start, to = GameTime(middle)) > covered) {
                    high = middle
                } else {
                    low = middle + 1L
                }
            }
            if (low - 1L < (soonest?.seconds ?: Long.MAX_VALUE)) {
                soonest = GameTime(low - 1L)
            }
        }
        return soonest
    }

    /**
     * Seconds from [from] (up to [within]) in which the first moving train
     * reaches the end of its route (`GameWorld.secondsUntilARouteEnds(from:within:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> secondsUntilARouteEnds(
        world: MovementWorld,
        from: GameTime,
        within: Long,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): Long? {
        var soonest: Long? = null
        for (train in world.trains) {
            if (train.movement.rate <= 0L || train.position == null) continue
            val route = ops.routeStretches(world, train)
            if (!route.moves) continue
            var left = 0L
            for (stretch in route.stretches) {
                left = LineRunsEngine.addReportingOverflow(left, stretch.to - stretch.from) ?: Long.MAX_VALUE
            }
            val limit = soonest?.let { it - 1L } ?: within
            val share = travelShare(world, train, from, memo, ops)
            if (limit < 1L || share(limit) < left) continue
            val end = travelling(world, train, left, ops)
            val arrived = train.copy(
                position = end.position,
                movement = train.movement.copy(cursor = end.cursor),
            )
            if (ops.routeStretches(world, arrived).moves) continue
            var low = 1L
            var high = limit
            while (low < high) {
                val middle = (low + high) / 2L
                if (share(middle) >= left) {
                    high = middle
                } else {
                    low = middle + 1L
                }
            }
            soonest = low
        }
        return soonest
    }

    /**
     * Moves every placed train with a positive rate over [forSpan] seconds
     * starting at [from] (`GameWorld.moveTrains(from:for:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> moveTrains(
        world: MovementWorld,
        from: GameTime,
        forSpan: Long,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
        answerAudit: AnswerAudit? = null,
    ): MoveResult {
        var current = world
        var moved = false
        for (index in current.trains.indices) {
            val movement = current.trains[index].movement
            val position = current.trains[index].position
            if (position == null || movement.rate <= 0L) continue
            val before = current.trains[index]
            val distance = travelShare(current, before, from, memo, ops)(forSpan)
            if (distance <= 0L) continue
            val travel = travelling(current, before, distance, memo, ops)
            if (travel.position == position && travel.cursor == movement.cursor) continue
            val entered = movement.edges.subList(movement.cursor, travel.cursor)
            // Decision 2205: the way it went, not the way it was offered.
            val allowance = current.spacingAllowances[before.id]
            if (allowance != null && allowance.left != Long.MAX_VALUE) {
                val gone = wayGone(current, position, travel.position, entered)
                val updatedAllowances = current.spacingAllowances.toMutableMap()
                updatedAllowances[before.id] = allowance.copy(left = allowance.left - minOf(gone, allowance.left))
                current = current.copy(spacingAllowances = updatedAllowances)
            }
            val newTrail = ops.networkTrail(
                world = current,
                after = position.traversal.edge,
                trail = before.trailEdges,
                entered = entered,
                offset = travel.position.offset,
                length = before.length,
            )
            if (current.switchInterlocking) {
                current = ops.noteSwitches(current, position.traversal, entered)
            }
            val newMovement = if (travel.cursor == movement.edges.size) {
                movement.copy(edges = emptyList(), cursor = 0)
            } else {
                movement.copy(cursor = travel.cursor)
            }
            val trains = current.trains.toMutableList()
            trains[index] = trains[index].copy(
                trailEdges = newTrail,
                position = travel.position,
                movement = newMovement,
            )
            current = releasePassedTrack(
                world = current.copy(trains = trains),
                index = index,
                before = before,
                distance = distance,
                memo = memo,
                ops = ops,
                answerAudit = answerAudit,
            )
            moved = true
        }
        return MoveResult(world = current, moved = moved)
    }

    /** The units a head went from [position] to [reached], entering [entered] (`GameWorld.wayGone(from:to:entering:)`). */
    private fun wayGone(
        world: MovementWorld,
        position: TrainCorePosition,
        reached: TrainCorePosition,
        entered: List<TrackEdgeID>,
    ): Long {
        if (entered.isEmpty()) return reached.offset - position.offset
        fun length(id: TrackEdgeID): Long = requireNotNull(world.network.edge(id)) { "Unknown edge $id" }.length
        var gone = Math.addExact(length(position.traversal.edge) - position.offset, reached.offset)
        for (id in entered.dropLast(1)) gone = Math.addExact(gone, length(id))
        return gone
    }

    /**
     * Stage W2c / decisions 228, 248: drops (or delays, for un-controlled real
     * timetables on whole minutes) runs that fell behind their curve by [endingAt]
     * (`GameWorld.dropRunsHeldUp(endingAt:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> dropRunsHeldUp(
        world: MovementWorld,
        endingAt: GameTime,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): DropResult {
        var current = world
        var dropped = false
        for (index in current.trains.indices) {
            if (current.trains[index].execution !is ServiceDwellExecution.TravellingToStop) continue
            val run = current.trains[index].times?.run ?: continue
            val train = current.trains[index]
            val curve = curve(run, train.performance, memo) ?: continue
            var left = 0L
            for (stretch in ops.routeStretches(current, train).stretches) {
                left = LineRunsEngine.addReportingOverflow(left, stretch.to - stretch.from) ?: Long.MAX_VALUE
            }
            if (left <= run.length - run.distance(on = curve, from = run.start, to = endingAt)) continue
            val spaced = !current.isTrafficControlEnabled && ops.followsRealTimetable(current, train)
            if (spaced && !endingAt.isWholeMinute) continue
            val trains = current.trains.toMutableList()
            if (spaced) {
                val late = runDelay(run, curve = curve, covered = run.length - left, at = endingAt)
                if (late != null) {
                    trains[index] = trains[index].copy(times = trains[index].times?.copy(run = run.delayed(by = late)))
                    current = current.copy(trains = trains)
                    dropped = true
                    continue
                }
            }
            trains[index] = trains[index].copy(times = trains[index].times?.copy(run = null))
            current = current.copy(trains = trains)
            dropped = true
        }
        return DropResult(world = current, dropped = dropped)
    }

    /**
     * Decision 228: how much later [run] would have to have started for a train
     * that covered [covered] to match its curve at [at] (`GameWorld.runDelay(_:curve:covered:at:)`).
     */
    fun runDelay(run: ServiceRun, curve: ServiceRunCurve, covered: Long, at: GameTime): Long? {
        if (at <= run.start) return null
        var low = run.start.seconds
        var high = minOf(at.seconds, run.end.seconds)
        if (run.distance(on = curve, from = run.start, to = GameTime(low)) > covered) return null
        while (low < high) {
            val middle = low + (high - low + 1L) / 2L
            if (run.distance(on = curve, from = run.start, to = GameTime(middle)) <= covered) {
                low = middle
            } else {
                high = middle - 1L
            }
        }
        val late = at.seconds - low
        return if (late > 0L) late else null
    }

    /**
     * Distance function `k -> units` for [train] over the first `k` seconds
     * starting at [from] (`GameWorld.travelShare(of:from:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> travelShare(
        world: MovementWorld,
        train: WorldDepartureEngine.SimTrain,
        from: GameTime,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): (Long) -> Long {
        if (train.execution is ServiceDwellExecution.TravellingToStop) {
            val run = train.times?.run
            if (run != null) {
                val c = curve(run, train.performance, memo) ?: return { 0L }
                return { k -> run.distance(on = c, from = from, to = WorldDepartureEngine.saturatingPlus(from, k)) }
            }
        }
        val rate = train.movement.rate
        val second = from.secondOfMinute
        return { k -> TrainMovementEngine.distance(rate = rate, start = second, end = second + k) }
    }

    /**
     * Pre-solves and caches curves for every active [ServiceRun]
     * (`GameWorld.solveRuns()`, decisions 217, 1061).
     */
    fun solveRuns(world: MovementWorld): MovementWorld {
        val trains = world.trains.map { train ->
            val run = train.times?.run ?: return@map train
            train.copy(times = train.times.copy(run = run.solving(forPerformance = train.performance)))
        }
        return world.copy(trains = trains)
    }

    /** Curve of [run] for [performance], reading `routeMemo` cache first (`GameWorld.runCurve(of:for:)`). */
    fun runCurve(
        world: MovementWorld,
        run: ServiceRun,
        performance: RollingStockPerformance,
    ): ServiceRunCurve? {
        val query = CurveQuery(length = run.length, seconds = run.seconds, performance = performance, limits = run.limits)
        if (query in world.cachedRouteCurves) return world.cachedRouteCurves[query]
        return run.curve(forPerformance = performance)
    }

    /** Curve of [run] for [performance], cached in [memo] (`GameWorld.curve(of:for:memo:)`). */
    fun <PathMemo> curve(
        run: ServiceRun,
        performance: RollingStockPerformance,
        memo: MovementMemo<PathMemo>,
    ): ServiceRunCurve? {
        val query = CurveQuery(length = run.length, seconds = run.seconds, performance = performance, limits = run.limits)
        if (query in memo.curves) return memo.curves[query]
        val computed = run.curve(forPerformance = performance)
        memo.curves[query] = computed
        return computed
    }

    /** Where [train] ends up after travelling up to [distance] units (`GameWorld.travelling(_:distance:)`). */
    fun <PathMemo, Holders, Blocked> travelling(
        world: MovementWorld,
        train: WorldDepartureEngine.SimTrain,
        distance: Long,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): TravelOutcome = travelling(world, train, distance, MovementMemo(ops.newPathMemo()), ops)

    /** [travelling] with authority memoized in [memo] (`GameWorld.travelling(_:distance:memo:)`). */
    fun <PathMemo, Holders, Blocked> travelling(
        world: MovementWorld,
        train: WorldDepartureEngine.SimTrain,
        distance: Long,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): TravelOutcome {
        var limit = ops.authority(world, train, memo)?.let { minOf(distance, it.left) } ?: distance
        val allowance = world.spacingAllowances[train.id]
        if (allowance != null && allowance.left < limit) {
            limit = maxOf(0L, allowance.left)
        }
        val movement = train.movement
        val pos = requireNotNull(train.position) { "travelling requires a placed train" }
        val edge = requireNotNull(world.network.edge(pos.traversal.edge)) {
            "Unknown edge ${pos.traversal.edge}"
        }
        val result = TrainMovementEngine.travel(
            traversal = pos.traversal.toInterlocking(),
            offset = pos.offset,
            length = edge.length,
            distance = limit,
            edges = movement.edges.map { it.number },
            cursor = movement.cursor,
            end = movement.end,
            enter = { current, nextEdge -> ops.networkEntry(world, current, nextEdge) },
        )
        return TravelOutcome(
            position = TrainCorePosition(
                traversal = TrackTraversal.fromInterlocking(result.position.traversal),
                offset = result.position.offset,
            ),
            cursor = result.cursor,
        )
    }

    /**
     * Stage U / decision 1199: releases track behind train [index] after it
     * moved from [before] by [distance] (`GameWorld.releasePassedTrack(_:before:distance:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> releasePassedTrack(
        world: MovementWorld,
        index: Int,
        before: WorldDepartureEngine.SimTrain,
        distance: Long,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
        answerAudit: AnswerAudit? = null,
    ): MovementWorld {
        val train = world.trains[index]
        if (train.reservation.isEmpty()) return world
        val foulingEnds = ops.foulingEndsTable(world, memo.paths)
        if (memo.released[before.id]?.contains(before) == true && distance <= before.length) {
            val route = ops.routeStretches(world, train)
            if (!route.moves) {
                val trains = world.trains.toMutableList()
                trains[index] = train.copy(reservation = emptyList())
                memo.release(trains[index])
                return world.copy(trains = trains)
            }
            val nowCover = ops.cover(world, ops.bodyStretches(world, train), foulingEnds)
            val was = ops.bodyStretches(world, before)
            val dropped = ArrayList<TrackResource>()
            for (resource in ops.resourcesCovering(world, was)) {
                if (resource !in nowCover) dropped += resource
            }
            for (resource in ops.foulingNodesCovering(world, was)) {
                if (resource !in nowCover) dropped += resource
            }
            if (dropped.isEmpty()) {
                memo.release(train)
                return world
            }
            val toDrop = HashSet<TrackResource>()
            for (resource in dropped) {
                if (!routeStretchesCover(world.network, route.stretches, resource, foulingEnds) { e, n ->
                        ops.isFoulingEnd(world, e, n)
                    }
                ) {
                    toDrop += resource
                }
            }
            if (toDrop.isEmpty()) {
                memo.release(train)
                return world
            }
            val updated = train.reservation.filterNot { it in toDrop }
            if (answerAudit != null) {
                answerAudit.checked += 1
                val expected = ops.cover(world, ops.bodyStretches(world, train) + route.stretches, foulingEnds)
                    .kept(train.reservation)
                require(updated == expected) { "incremental releasePassedTrack did not match full envelope.kept" }
            }
            val trains = world.trains.toMutableList()
            if (updated.size != train.reservation.size) {
                trains[index] = train.copy(reservation = updated)
            }
            memo.release(trains[index])
            return world.copy(trains = trains)
        }

        val route = ops.routeStretches(world, train)
        val trains = world.trains.toMutableList()
        if (!route.moves) {
            trains[index] = train.copy(reservation = emptyList())
        } else {
            val envelope = ops.envelopeCover(world, train, memo)
            trains[index] = train.copy(reservation = envelope.kept(train.reservation))
        }
        memo.release(trains[index])
        return world.copy(trains = trains)
    }

    /**
     * Whether a span shares a point with `[low, high]` strictly between an
     * edge's ends (`TrackCover.covers(_:_:_:length:)`).
     */
    fun trackCoverCovers(low: Long, high: Long, span: TrackSpan, length: Long): Boolean {
        val a = maxOf(low, span.start)
        val b = minOf(high, span.end)
        return a < b || (a == b && a > 0L && a < length)
    }

    /**
     * Decision 1199: direct stretch scan checking whether [stretches] cover
     * [resource] without allocating a `TrackCover` (`GameWorld.routeStretchesCover`).
     */
    fun routeStretchesCover(
        network: TrackResourcesNetwork,
        stretches: List<TrackStretch>,
        resource: TrackResource,
        foulingEnds: ByteArray,
        isFoulingEnd: (TrackEdgeID, TrackNodeID) -> Boolean,
    ): Boolean {
        val hasTable = foulingEnds.size == network.edges.size
        return when (resource) {
            is TrackResource.Node -> {
                val nodeID = resource.node
                for (stretch in stretches) {
                    val id = TrackEdgeID.edge(stretch.traversal.edge)
                    val edgeIndex = network.edgeIndex(id) ?: continue
                    val edge = network.edges[edgeIndex]
                    if (edge.from != nodeID && edge.to != nodeID) continue
                    val length = edge.length
                    val forward = stretch.traversal.direction == InterlockingDirection.FORWARD
                    val low = if (forward) stretch.from else length - stretch.to
                    val high = if (forward) stretch.to else length - stretch.from
                    if (edge.from == nodeID) {
                        if (if (forward) stretch.from == 0L else stretch.to == length) return true
                        if (low < JUNCTION_ZONE) {
                            val fouls = if (hasTable) {
                                (foulingEnds[edgeIndex].toInt() and 1) != 0
                            } else {
                                isFoulingEnd(id, edge.from)
                            }
                            if (fouls) return true
                        }
                    }
                    if (edge.to == nodeID) {
                        if (if (forward) stretch.to == length else stretch.from == 0L) return true
                        if (length - high < JUNCTION_ZONE) {
                            val fouls = if (hasTable) {
                                (foulingEnds[edgeIndex].toInt() and 2) != 0
                            } else {
                                isFoulingEnd(id, edge.to)
                            }
                            if (fouls) return true
                        }
                    }
                }
                false
            }

            is TrackResource.Span -> {
                val span = resource.span
                for (stretch in stretches) {
                    if (stretch.traversal.edge != span.edge.number) continue
                    val edge = network.edge(span.edge) ?: continue
                    val length = edge.length
                    val forward = stretch.traversal.direction == InterlockingDirection.FORWARD
                    val low = if (forward) stretch.from else length - stretch.to
                    val high = if (forward) stretch.to else length - stretch.from
                    if (trackCoverCovers(low, high, span, length)) {
                        val spans = network.spans(span.edge)
                        var lo = 0
                        var hi = spans.size
                        while (lo < hi) {
                            val mid = (lo + hi) / 2
                            if (spans[mid] < span) lo = mid + 1 else hi = mid
                        }
                        if (lo < spans.size && spans[lo] == span) return true
                    }
                }
                false
            }
        }
    }

    /**
     * Stretch index and clipped prefix of [envelopes] up to [distance]
     * (`GameWorld.authorityEnd(_:to:)`).
     */
    fun authorityEnd(envelopes: AuthorityEnvelopes, to: Long): AuthorityEnd {
        val index = envelopes.ends.indexOfFirst { to <= it }.let { if (it >= 0) it else envelopes.stretches.lastIndex }
        val stretch = envelopes.stretches[index]
        val start = if (index == 0) 0L else envelopes.ends[index - 1]
        val length = minOf(stretch.to - stretch.from, maxOf(to - start, 0L))
        return AuthorityEnd(
            index = index,
            part = TrackStretch(traversal = stretch.traversal, from = stretch.from, to = stretch.from + length),
        )
    }

    /**
     * Stage U2: extends movement authorities of following trains in ascending
     * ID order (`GameWorld.extendAuthorities(memo:)`).
     */
    fun <PathMemo, Holders, Blocked> extendAuthorities(
        world: MovementWorld,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): ExtendResult {
        var current = world
        var extended = false
        var holders: Holders? = null
        var foulingEnds: ByteArray? = null
        for (index in current.trains.indices) {
            val train = current.trains[index]
            val auth = ops.authority(current, train, memo) ?: continue
            val held = auth.left
            val envelopes = auth.envelopes
            val limit = ops.approachLimit(current, train, held, envelopes, memo.paths)
            if (limit != null && held >= limit) continue
            val route = if (limit == null || !current.blockSections) {
                ops.followingCover(current, train, envelopes, memo)
            } else {
                null
            }
            if (holders == null) holders = ops.trackHolders(current, memo)
            val currentHolders = holders!!
            if (limit == null && route != null && ops.holder(current, route, train.id, currentHolders) == null) {
                val trains = current.trains.toMutableList()
                trains[index] = train.copy(reservation = route.resources.sorted())
                current = current.copy(trains = trains)
                extended = true
                holders = null
                continue
            }
            if (route != null && approachesStandingTrain(current, train, route, currentHolders, ops)) continue
            val reach = minOf(
                ops.reachToExtend(current, envelopes, held) ?: Long.MAX_VALUE,
                limit ?: Long.MAX_VALUE,
            )
            if (reach > envelopes.length) continue
            if (foulingEnds == null) foulingEnds = ops.foulingEndsTable(current, memo.paths)
            val currentFouling = foulingEnds
            val clear = ops.clearOfBlocked(current, ops.blockedTrack(current, train.id, currentHolders), currentFouling)
            if (!clear.base(envelopes.base)) continue
            if (envelopes.stretches.isEmpty()) continue
            val reachEnd = authorityEnd(envelopes, reach)
            var reachClear = true
            for (i in 0 until reachEnd.index) {
                if (!clear.stretch(envelopes.stretches[i])) {
                    reachClear = false
                    break
                }
            }
            if (!reachClear || !clear.stretch(reachEnd.part)) continue
            val free = ops.longestAuthority(
                world = current,
                envelopes = envelopes,
                from = reach,
                upTo = limit,
                clearBase = true,
                startLeading = reachEnd.index,
                clear = clear::stretch,
            )
            val newAuthority = if (limit != null && free >= limit) {
                limit
            } else {
                minOf(ops.followingAuthority(current, envelopes, free), limit ?: Long.MAX_VALUE)
            }
            if (newAuthority <= held) continue
            val trains = current.trains.toMutableList()
            trains[index] = train.copy(
                reservation = ops.extendReservation(current, train.reservation, envelopes, held, newAuthority),
            )
            current = current.copy(trains = trains)
            extended = true
            holders = null
        }
        return ExtendResult(world = current, extended = extended)
    }

    /**
     * Whether [extendAuthorities] would extend any train now
     * (`GameWorld.canExtendAnyAuthority(memo:)`).
     */
    fun <PathMemo, Holders, Blocked> canExtendAnyAuthority(
        world: MovementWorld,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): Boolean {
        val authorities = world.trains.map { ops.authority(world, it, memo) }
        if (authorities.none { it != null }) return false
        val holders = ops.trackHolders(world, memo)
        val foulingEnds = ops.foulingEndsTable(world, memo.paths)
        for (i in world.trains.indices) {
            val auth = authorities[i] ?: continue
            val train = world.trains[i]
            val held = auth.left
            val envelopes = auth.envelopes
            val limit = ops.approachLimit(world, train, held, envelopes, memo.paths)
            if (limit != null && held >= limit) continue
            val reach = minOf(
                ops.reachToExtend(world, envelopes, held) ?: Long.MAX_VALUE,
                limit ?: Long.MAX_VALUE,
            )
            val clear = ops.clearOfBlocked(world, ops.blockedTrack(world, train.id, holders), foulingEnds)
            if (ops.isAuthority(world, envelopes, reach, clear.base(envelopes.base), clear::stretch) &&
                !approachesStandingTrain(world, train, ops.followingCover(world, train, envelopes, memo), holders, ops)
            ) {
                return true
            }
        }
        return false
    }

    /**
     * Decision 308: whether [train], following along [route] without block
     * sections, approaches a line's train ending or reversing on [route]
     * (`GameWorld.approachesStandingTrain(_:along:holders:)`).
     */
    fun <PathMemo, Holders, Blocked> approachesStandingTrain(
        world: MovementWorld,
        train: WorldDepartureEngine.SimTrain,
        route: CoverView,
        holders: Holders,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): Boolean {
        if (world.blockSections) return false
        val holding = ops.holdersHolding(world, route, train.id, holders)
        for (i in world.trains.indices) {
            if (!holding[i]) continue
            val other = world.trains[i]
            if (ops.assignedLine(world, other.id) == null) continue
            val blocking = when (val exec = other.execution) {
                null -> !ops.routeStretches(world, other).moves
                is ServiceDwellExecution.WaitingAtStop -> {
                    other.timetable[exec.stop].reverses || other.callAfter(exec.stop, exec.cycle) == null
                }

                is ServiceDwellExecution.TravellingToStop -> {
                    (other.timetable[exec.stop].reverses || other.callAfter(exec.stop, exec.cycle) == null) &&
                        ops.stopsOn(world, route, other)
                }
            }
            if (blocking) return true
        }
        return false
    }

    /**
     * Stage U: earliest second in `1..<within` after which a held departure or
     * following train frees (`GameWorld.secondsUntilARouteFrees(_:from:within:moves:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> secondsUntilARouteFrees(
        world: MovementWorld,
        held: List<WorldDepartureEngine.HeldRoute>,
        from: GameTime,
        within: Long,
        moves: MutableMap<Long, MoveSnapshot>,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): Long? {
        fun frees(afterSeconds: Long): Boolean {
            val result = moveTrains(world, from, afterSeconds, memo, ops)
            val moved = result.world
            moves[afterSeconds] = MoveSnapshot(
                trains = moved.trains,
                spacingAllowances = moved.spacingAllowances,
                switchLies = moved.switchLies,
                moved = result.moved,
            )
            if (canExtendAnyAuthority(moved, memo, ops)) return true
            return held.any { route ->
                for (train in route.whole) {
                    val res = ops.reserving(moved, train, following = moved.blockSections, memo = memo)
                    if (res is WorldDepartureEngine.Reserving.Granted && ops.turnOwed(moved, res.train, memo) == null) {
                        return@any true
                    }
                }
                ops.reservingDeparture(moved, route.candidate, memo) is WorldDepartureEngine.Reserving.Granted
            }
        }

        var low = 1L
        if (world.trains.any { ops.isFollowing(world, it, memo) }) {
            if (frees(1L)) return 1L
            low = 2L
        }
        val last = within - 1L
        if (last < 1L || !frees(last)) return null
        var high = last
        var width = 1L
        while (low < high) {
            val probe = minOf(low + width - 1L, high - 1L)
            if (frees(probe)) {
                high = probe
                break
            }
            low = probe + 1L
            width *= 2L
        }
        while (low < high) {
            val middle = (low + high) / 2L
            if (frees(middle)) {
                high = middle
            } else {
                low = middle + 1L
            }
        }
        return low
    }

    /**
     * Decision 59: earliest second in `1..<within` at which a scheduled-traffic
     * wait ends, releases, or a train reaches a needed berth
     * (`GameWorld.secondsUntilTrafficChanges(_:from:within:memo:)`).
     */
    fun <PathMemo, Holders, Blocked> secondsUntilTrafficChanges(
        world: MovementWorld,
        plan: TrafficPlan,
        from: GameTime,
        within: Long,
        memo: MovementMemo<PathMemo>,
        ops: MovementOps<PathMemo, Holders, Blocked>,
    ): Long? {
        var soonest: Long? = null
        fun note(seconds: Long) {
            if (seconds >= 1L && seconds < (soonest ?: within)) soonest = seconds
        }
        for (wait in plan.waits) {
            val holdEnd = world.train(wait.train)?.let { ops.trafficHoldEnd(world, wait, it) }
            val candidates = listOfNotNull(wait.departure, ops.trafficReleased(world, wait), holdEnd)
            for (time in candidates) {
                if (time <= from) continue
                val gap = time.seconds - from.seconds
                val overflow = ((time.seconds xor from.seconds) and (time.seconds xor gap)) < 0L
                if (!overflow) note(gap)
            }
        }
        for (train in world.trains) {
            if (train.movement.rate <= 0L || train.position == null) continue
            val execution = train.execution ?: continue
            val service = plan.services.firstOrNull { it.trainId == train.id } ?: continue
            val needed = service.points.filter { p ->
                execution.cycle == p.cycle &&
                    (execution.stop == p.stop || (p.calls && execution.stop + 1 == p.stop)) &&
                    plan.waits.any { w ->
                        w.station == p.station &&
                            ((w.train == train.id && w.stop == p.stop && w.cycle == p.cycle) ||
                                (w.other == train.id && w.otherStop == p.stop && w.otherCycle == p.cycle))
                    }
            }
            if (needed.isEmpty()) continue
            val share = travelShare(world, train, from, memo, ops)
            val neededBerths = needed.map { ops.berths(world, it.station, train.length) }
            var distance = 0L
            for (stretch in ops.routeStretches(world, train).stretches) {
                val stretchTraversal = TrackTraversal.fromInterlocking(stretch.traversal)
                for (stationBerths in neededBerths) {
                    for (berth in stationBerths) {
                        if (berth.traversal != stretchTraversal) continue
                        val reach = Math.subtractExact(Math.addExact(distance, berth.offset), stretch.from)
                        if (berth.offset < stretch.from || berth.offset > stretch.to || reach <= 0L) continue
                        val limit = soonest?.let { it - 1L } ?: within
                        if (limit < 1L || share(limit) < reach) continue
                        var low = 1L
                        var high = limit
                        while (low < high) {
                            val middle = (low + high) / 2L
                            if (share(middle) >= reach) {
                                high = middle
                            } else {
                                low = middle + 1L
                            }
                        }
                        note(low)
                    }
                }
                distance = Math.addExact(distance, stretch.to - stretch.from)
            }
        }
        return soonest
    }
}
