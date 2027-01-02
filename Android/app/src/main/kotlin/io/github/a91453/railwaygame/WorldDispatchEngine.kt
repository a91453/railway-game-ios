package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of Stages T, V2, V3, W2b, W2c and decisions 49,
 * 55, 58, 59, 61, 133, 169, 172, 207, 209, 221, 223, 228, 278, 283, 309, 379,
 * 542, 556, 570, 666, 756, 878, 910, 1306 and 1701): line dispatching, real
 * timetable run dispatching, service dwell / departure / passing-place /
 * run-resumption phase, berth change, depot-bound make-way, and dispatch wake
 * timing of `Sources/GameCore/Railway/WorldDispatch.swift`, rule for rule.
 *
 * Pure values, whole numbers only: all new types live inside
 * [WorldDispatchEngine] to guarantee zero top-level symbol collisions.
 * GameCore stays the sole authority for a running game; change iOS first
 * (tests lock the Swift source).
 */

/** Line dispatching, service dwell progression, and step phase rules (`WorldDispatch.swift`). */
internal object WorldDispatchEngine {
    /** Audit counter mirroring `GameWorld.AnswerAudit.runQuestionsOfOneMemo` (decision 1306). */
    class AnswerAudit(
        var runQuestionsOfOneMemo: Int = 0,
    )

    /** Cached trip lookup keyed by where the train stood (`DispatchMemo.trips`). */
    data class CachedTrip(
        val from: WorldDepartureEngine.TrainPlacement,
        val trip: LineJourneyEngine.LineTrip?,
    )

    /** Dispatch-level memo matching `GameWorld.DispatchMemo`. */
    class DispatchMemo<DirMemo>(
        val directions: DirMemo,
        val journeys: MutableMap<Long, MutableMap<Int, LineJourneyEngine.LineJourney?>> = HashMap(),
        val capacityLayouts: MutableMap<Long, LineCapacityEngine.LineCapacityLayout> = HashMap(),
        val capacities: MutableMap<Long, MutableMap<Int, LineCapacityEngine.ServiceCapacityProfile?>> = HashMap(),
        val outerCapacityJourneys: MutableMap<Long, LineJourneyEngine.LineJourney?> = HashMap(),
        val trips: MutableMap<TrainID, CachedTrip> = HashMap(),
    )

    /** Pattern slice of a service line read and updated by [WorldDispatchEngine]. */
    data class DispatchPatternSlot(
        val calls: List<Int>,
        val trains: List<TrainID> = emptyList(),
        val lastDispatch: GameTime? = null,
    )

    /** Service line snapshot read and updated by [WorldDispatchEngine] (`ServiceLine`). */
    data class DispatchLine(
        val id: Long,
        val stops: List<StationID>,
        val trains: List<TrainID> = emptyList(),
        val patterns: List<DispatchPatternSlot> = emptyList(),
        val isRing: Boolean = false,
        val runs: List<LineRunsEngine.LineRun> = emptyList(),
        val runDays: List<Long?> = emptyList(),
        val window: LineJourneyEngine.ServiceWindow = LineJourneyEngine.ServiceWindow.Hours(360, 1_440),
        val dispatchPattern: DispatchPattern = DispatchPattern.Even,
        val lastDispatch: GameTime? = null,
        val outerLastDispatch: GameTime? = null,
        val endLastDispatch: GameTime? = null,
        val opensPair: Boolean = false,
        val deadheadDistance: Long = 0L,
    ) {
        val hasRuns: Boolean get() = runs.isNotEmpty()
        val serviceCount: Int get() = 1 + patterns.size

        fun calls(ofService: Int): List<Int> =
            if (ofService == 0) stops.indices.toList() else patterns[ofService - 1].calls

        fun trainsOfService(service: Int): List<TrainID> =
            if (service == 0) trains else patterns[service - 1].trains

        val assignedTrains: List<TrainID>
            get() = trains + patterns.flatMap { it.trains }

        fun ringTrains(direction: DispatchPatRingDirection): List<TrainID> =
            trains.indices
                .filter { (it % 2 == 0) == (direction == DispatchPatRingDirection.INNER) }
                .map { trains[it] }

        val dispatchStreams: List<DispatchPatStream>
            get() = if (isRing) {
                listOf(
                    DispatchPatStream(service = 0, direction = DispatchPatRingDirection.INNER),
                    DispatchPatStream(service = 0, direction = DispatchPatRingDirection.OUTER),
                )
            } else {
                (0 until serviceCount).map { DispatchPatStream(service = it, direction = null) }
            }

        fun trains(of: DispatchPatStream): List<TrainID> = when (of.direction) {
            null -> trainsOfService(of.service)
            else -> ringTrains(of.direction)
        }

        fun recordDispatch(of: DispatchPatStream, at: GameTime): DispatchLine = when (of.direction) {
            DispatchPatRingDirection.INNER -> copy(lastDispatch = at)
            DispatchPatRingDirection.OUTER -> copy(outerLastDispatch = at)
            null -> if (of.service == 0) {
                copy(lastDispatch = at)
            } else {
                val updated = patterns.toMutableList()
                updated[of.service - 1] = updated[of.service - 1].copy(lastDispatch = at)
                copy(patterns = updated)
            }
        }

        /**
         * First minute strictly after [now]'s minute at which this line's
         * window opens/closes or a band of [day] starts (`ServiceLine.nextChange(after:in:)`).
         */
        fun nextChange(after: GameTime, inDay: LineJourneyEngine.ServiceDay): GameTime? {
            val minutesOfDay = ArrayList<Int>(inDay.bands.size + 2)
            for (band in inDay.bands) minutesOfDay += band.start
            if (window is LineJourneyEngine.ServiceWindow.Hours) {
                minutesOfDay += window.open
                minutesOfDay += window.close % LineRunsEngine.MINUTES_PER_DAY.toInt()
            }
            val today = minuteOfDay(after).toLong()
            val nowMinute = after.minute
            var best: GameTime? = null
            for (minute in minutesOfDay) {
                val ahead = (minute.toLong() - today + LineRunsEngine.MINUTES_PER_DAY - 1L) %
                    LineRunsEngine.MINUTES_PER_DAY + 1L
                val targetMinute = LineRunsEngine.addReportingOverflow(nowMinute, ahead) ?: continue
                val targetSeconds = LineRunsEngine.multiplyReportingOverflow(targetMinute, GameTime.SECONDS_PER_MINUTE)
                    ?: continue
                val candidate = GameTime(targetSeconds)
                if (best == null || candidate < best) best = candidate
            }
            return best
        }

        fun toDispatchPatLine(): DispatchPatLine = DispatchPatLine(
            id = id,
            stops = stops.map { it.rawValue },
            trains = trains.map { it.rawValue },
            patterns = patterns.map { slot ->
                DispatchPatPattern(
                    calls = slot.calls,
                    trains = slot.trains.map { it.rawValue },
                    lastDispatch = slot.lastDispatch,
                )
            },
            isRing = isRing,
            dispatchPattern = dispatchPattern,
            lastDispatch = lastDispatch,
            outerLastDispatch = outerLastDispatch,
            endLastDispatch = endLastDispatch,
            opensPair = opensPair,
        )

        fun toTrainLineIndexLine(): TrainLineIndexLine = TrainLineIndexLine(
            id = id,
            trains = trains.map { it.rawValue },
            patternTrains = patterns.map { slot -> slot.trains.map { it.rawValue } },
            isRing = isRing,
        )
    }

    /** World snapshot read and updated by [WorldDispatchEngine]. */
    data class DispatchWorld(
        val now: GameTime,
        val trains: List<WorldDepartureEngine.SimTrain>,
        val lines: List<DispatchLine>,
        val edgeLengths: Map<TrackEdgeID, Long> = emptyMap(),
        val serviceDay: LineJourneyEngine.ServiceDay = LineJourneyEngine.ServiceDay.STANDARD,
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val realisticOperation: Boolean = false,
        val flexDispatch: Boolean = false,
    ) {
        fun train(id: TrainID): WorldDepartureEngine.SimTrain? = trains.firstOrNull { it.id == id }

        fun toDepartureWorld(): WorldDepartureEngine.DepartureWorld = WorldDepartureEngine.DepartureWorld(
            now = now,
            trains = trains,
            lines = lines.map { it.toTrainLineIndexLine() },
            edgeLengths = edgeLengths,
            isTrafficControlEnabled = isTrafficControlEnabled,
            blockSections = blockSections,
            realisticOperation = realisticOperation,
        )

        fun toDispatchPatWorld(): DispatchPatWorld = DispatchPatWorld(
            flexDispatch = flexDispatch,
            isTrafficControlEnabled = isTrafficControlEnabled,
        )
    }

    /** Selection of a train index and its [LineJourneyEngine.LineTrip]. */
    data class SelectedTrip(
        val index: Int,
        val trip: LineJourneyEngine.LineTrip,
    )

    /** A due real-timetable run index and its service day. */
    data class DueRun(
        val run: Int,
        val day: Long,
    )

    /** Selection of a train index and timetable for a due run. */
    data class ReadyRun(
        val index: Int,
        val timetable: List<ScheduledStop>,
    )

    /** Candidate selected by `depotBoundMakingWay(memo:)` (decision 666). */
    data class DepotMakeWay(
        val train: WorldDepartureEngine.SimTrain,
        val station: StationID,
        val distance: Long,
    )

    /** Outcome of `standingAsideOnTheWay` / `keepingStraightOnTheWay` (decision 542). */
    sealed interface OnTheWayOutcome {
        data class Granted(val train: WorldDepartureEngine.SimTrain) : OnTheWayOutcome
        data object Held : OnTheWayOutcome
    }

    /** Outcome of [dispatchTrains] or [dispatchRuns]. */
    data class DispatchResult(
        val world: DispatchWorld,
        val dispatched: Boolean,
    )

    /** Outcome of [runServices]. */
    data class RunServicesResult(
        val world: DispatchWorld,
        val changed: Boolean,
        val turningAside: Boolean,
    )

    /** Outcome of [stepDwell], [resumeRun], or [goOn]. */
    data class StepResult(
        val world: DispatchWorld,
        val changed: Boolean,
    )

    /** Outcome of [changeBerth] or [makeWayForDepot]. */
    data class TrainActionResult(
        val world: DispatchWorld,
        val trainId: TrainID?,
    )

    /** Outcome of a single `travelling(train, distance: 1)` probe in [resumeRun]. */
    data class TravelStep(
        val position: TrainCorePosition,
        val cursor: Int,
    )

    /** Callbacks supplying world queries and side effects for [WorldDispatchEngine]. */
    interface DispatchOps<Plan, PathMemo, DirMemo, HolderStore> {
        fun departureOps(): WorldDepartureEngine.DepartureOps<Plan, PathMemo, DirMemo, DispatchMemo<DirMemo>>
        fun paths(memo: DirMemo): PathMemo
        fun trainLines(memo: PathMemo): TrainLineIndex
        fun newDirMemo(): DirMemo
        fun newHolderStore(): HolderStore
        fun exchangeHolders(memo: DirMemo, store: HolderStore)
        fun exchangeRoutes(first: DirMemo, second: DirMemo)

        fun runDepotMove(world: DispatchWorld, line: DispatchLine, memo: DispatchMemo<DirMemo>): SelectedTrip?
        fun trainToFarEnd(world: DispatchWorld, line: DispatchLine, stream: DispatchPatStream, at: GameTime, memo: DispatchMemo<DirMemo>): SelectedTrip?
        fun trainLeavingDepot(world: DispatchWorld, line: DispatchLine, stream: DispatchPatStream, memo: DispatchMemo<DirMemo>): SelectedTrip?
        fun trainEnteringDepot(world: DispatchWorld, line: DispatchLine, stream: DispatchPatStream, memo: DispatchMemo<DirMemo>): SelectedTrip?

        fun dueRuns(world: DispatchWorld, line: DispatchLine, memo: DirMemo): List<DueRun>
        fun readyRunTrain(world: DispatchWorld, line: DispatchLine, run: LineRunsEngine.LineRun, day: Long, memo: DirMemo): ReadyRun?
        fun runningTrains(world: DispatchWorld, line: DispatchLine, stream: DispatchPatStream): Int

        fun capacityLayout(world: DispatchWorld, line: DispatchLine): LineCapacityEngine.LineCapacityLayout
        fun journey(world: DispatchWorld, line: DispatchLine, service: Int, direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER): LineJourneyEngine.LineJourney?
        fun capacityProfile(
            world: DispatchWorld,
            line: DispatchLine,
            service: Int,
            journey: LineJourneyEngine.LineJourney,
            layout: LineCapacityEngine.LineCapacityLayout,
            outer: LineJourneyEngine.LineJourney?,
        ): LineCapacityEngine.ServiceCapacityProfile
        fun lineServices(
            line: DispatchLine,
            level: LineJourneyEngine.ServiceLevel,
            roundTrips: List<Long?>,
            capacities: List<LineCapacityEngine.ServiceCapacityProfile?>,
        ): List<DispatchPatPlannedService?>

        fun isInDepot(world: DispatchWorld, train: WorldDepartureEngine.SimTrain, line: DispatchLine): Boolean
        fun standsInADepot(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): Boolean
        fun isStopped(world: DispatchWorld, train: WorldDepartureEngine.SimTrain, atStation: StationID): Boolean
        fun trip(
            world: DispatchWorld,
            line: DispatchLine,
            service: Int,
            train: WorldDepartureEngine.SimTrain,
            from: LineJourneyEngine.TripStart = LineJourneyEngine.TripStart.First,
        ): LineJourneyEngine.LineTrip?
        fun deadheadTrip(
            world: DispatchWorld,
            line: DispatchLine,
            service: Int,
            train: WorldDepartureEngine.SimTrain,
            toFirstCallOnly: Boolean = false,
        ): LineJourneyEngine.LineTrip?

        fun hasReadyRun(world: DispatchWorld, line: DispatchLine, memo: DirMemo): Boolean
        fun hasReadyRunFresh(world: DispatchWorld, line: DispatchLine): Boolean =
            hasReadyRun(world, line, newDirMemo())
        fun nextRunChange(world: DispatchWorld, line: DispatchLine, after: GameTime, paths: PathMemo): GameTime?
        fun heldRunStart(world: DispatchWorld, line: DispatchLine, memo: DirMemo): GameTime?
        fun heldRunStartFresh(world: DispatchWorld, line: DispatchLine): GameTime? =
            heldRunStart(world, line, newDirMemo())
        fun minutesUntilRunDepotMove(world: DispatchWorld, line: DispatchLine, memo: DispatchMemo<DirMemo>): Long?
        fun minutesUntilDepotMove(world: DispatchWorld, line: DispatchLine, stream: DispatchPatStream, memo: DispatchMemo<DirMemo>): Long?
        fun hasRunWaitingForRoute(world: DispatchWorld, line: DispatchLine, memo: DirMemo): Boolean
        fun hasRunWaitingForRouteFresh(world: DispatchWorld, line: DispatchLine): Boolean =
            hasRunWaitingForRoute(world, line, newDirMemo())

        fun standingEdges(world: DispatchWorld): Set<TrackEdgeID>
        fun movingEdges(world: DispatchWorld): Set<TrackEdgeID>
        fun freePlatformOnTheWay(
            world: DispatchWorld,
            train: WorldDepartureEngine.SimTrain,
            standing: Set<TrackEdgeID>,
            moving: Set<TrackEdgeID>,
            paths: PathMemo,
        ): WorldDepartureEngine.TrainPath?
        fun standingAsideOnTheWay(
            world: DispatchWorld,
            train: WorldDepartureEngine.SimTrain,
            plan: Plan,
            memo: DirMemo,
        ): OnTheWayOutcome?
        fun keepingStraightOnTheWay(
            world: DispatchWorld,
            train: WorldDepartureEngine.SimTrain,
            plan: Plan,
            memo: DirMemo,
        ): OnTheWayOutcome?

        fun goingOn(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.SimTrain?
        fun preferredGoingOn(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.SimTrain?
        fun berthChange(world: DispatchWorld, memo: DispatchMemo<DirMemo>): WorldDepartureEngine.SimTrain?
        fun depotBoundMakingWay(world: DispatchWorld, memo: DispatchMemo<DirMemo>): DepotMakeWay?
        fun stationsStoppedAt(world: DispatchWorld, trainId: TrainID): List<StationID>
        fun dueRunDeparture(world: DispatchWorld, train: WorldDepartureEngine.SimTrain, line: DispatchLine, memo: DirMemo): Any?

        fun doorCrowd(world: DispatchWorld, trainId: TrainID, atStation: StationID): Long
        fun boardPassengers(world: DispatchWorld, train: WorldDepartureEngine.SimTrain, atStop: Int): Pair<DispatchWorld, Long>
        fun exchangePassengers(world: DispatchWorld, index: Int, atStop: Int, memo: DispatchMemo<DirMemo>): Pair<DispatchWorld, Long>

        fun routeStretches(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.RouteStretches
        fun travellingOneUnit(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): TravelStep

        /** Whether [end], a route's last stretch, ends at other stations than [station] only ([CurveSpeedRunsEngine.endsElsewhere]). */
        fun endsElsewhere(world: DispatchWorld, end: TrackStretch, station: StationID): Boolean

        /** The whole leg [train] is on since timetable entry [since] ([CurveSpeedRunsEngine.wholeLeg]). */
        fun wholeLeg(world: DispatchWorld, train: WorldDepartureEngine.SimTrain, since: Int, left: Long): CurveSpeedRunLeg?

        fun recordTrafficDeparture(world: DispatchWorld, index: Int): DispatchWorld
        fun runAfterThrowingSwitches(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): ServiceRun?
        fun logArrival(world: DispatchWorld, index: Int): DispatchWorld
        fun logDeparture(world: DispatchWorld, trainId: TrainID, fromStation: StationID): DispatchWorld
        fun countLineDeadhead(world: DispatchWorld, distance: Long, lineId: Long): DispatchWorld
        fun serveDeparture(world: DispatchWorld, trainId: TrainID, fromStop: Int, distance: Long?): DispatchWorld
    }

    /** Minute of the day (`0..<1440`), matching `GameTime.minuteOfDay`. */
    fun minuteOfDay(time: GameTime): Int {
        val rem = (time.minute % LineRunsEngine.MINUTES_PER_DAY).toInt()
        return if (rem < 0) rem + LineRunsEngine.MINUTES_PER_DAY.toInt() else rem
    }

    /**
     * Whole minutes from [now] (start of a minute) until the start of the
     * first minute at or after [until], saturating to `Long.MAX_VALUE`
     * (`GameWorld.minutes(from:until:)`).
     */
    fun minutes(from: GameTime, until: GameTime): Long {
        val gap = until.seconds - from.seconds
        val overflow = ((until.seconds xor from.seconds) and (until.seconds xor gap)) < 0L
        if (overflow) return Long.MAX_VALUE
        val minute = GameTime.SECONDS_PER_MINUTE
        return gap / minute + if (gap % minute == 0L) 0L else 1L
    }

    /**
     * Phase 0 of a basic step: dispatches due runs and headway/deadhead/depot
     * trips across all lines in order (`GameWorld.dispatchTrains(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> dispatchTrains(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchResult {
        var current = world
        val now = current.now
        var dispatched = false
        val runHolders = ops.newHolderStore()
        for (index in current.lines.indices) {
            if (current.lines[index].hasRuns) {
                ops.exchangeHolders(memo.directions, runHolders)
                val runResult = dispatchRuns(current, index, memo.directions, ops)
                current = runResult.world
                ops.exchangeHolders(memo.directions, runHolders)
                if (runResult.dispatched) dispatched = true

                val line = current.lines[index]
                val move = ops.runDepotMove(current, line, memo)
                val timetable = move?.trip?.timetable(line.stops, sentOutAt = now)
                if (move != null && timetable != null) {
                    val trains = current.trains.toMutableList()
                    trains[move.index] = trains[move.index].copy(
                        trafficVisits = emptyList(),
                        timetable = timetable,
                        timetablePeriod = null,
                        execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
                        isDeadheading = true,
                        isStandingAside = false,
                        times = WorldDepartureEngine.SimTimes(arrival = now),
                    )
                    current = ops.logArrival(current.copy(trains = trains), move.index)
                    dispatched = true
                }
                continue
            }

            val streams = current.lines[index].dispatchStreams.flatMap { stream ->
                if (keepsEndClocks(current, current.lines[index], stream, now, memo, ops)) {
                    listOf(stream, stream)
                } else {
                    listOf(stream)
                }
            }
            for (stream in streams) {
                if (current.lines[index].trains(stream).isEmpty()) continue
                val line = current.lines[index]
                var selected: SelectedTrip? = null
                var deadhead = false

                val due = dueTrain(current, line, stream, now, memo, ops)
                if (due != null) {
                    selected = due
                    deadhead = false
                } else if (isDispatchDue(current, line, stream, now, deadhead = true, memo = memo, ops = ops)) {
                    val readyDeadhead = readyTrain(current, line, stream, deadhead = true, memo = memo, ops = ops)
                    if (readyDeadhead != null) {
                        selected = readyDeadhead
                        deadhead = true
                    }
                }
                if (selected == null) {
                    val farEnd = ops.trainToFarEnd(current, line, stream, now, memo)
                    if (farEnd != null) {
                        selected = farEnd
                        deadhead = true
                    } else {
                        val depotMove = ops.trainLeavingDepot(current, line, stream, memo)
                            ?: ops.trainEnteringDepot(current, line, stream, memo)
                        if (depotMove != null) {
                            selected = depotMove
                            deadhead = true
                        }
                    }
                }

                val sending = selected ?: continue
                val timetable = sending.trip.timetable(line.stops, sentOutAt = now) ?: continue
                val trains = current.trains.toMutableList()
                trains[sending.index] = trains[sending.index].copy(
                    trafficVisits = emptyList(),
                    timetable = timetable,
                    timetablePeriod = null,
                    execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
                    isDeadheading = deadhead,
                    isStandingAside = false,
                    times = WorldDepartureEngine.SimTimes(arrival = now),
                )
                current = ops.logArrival(current.copy(trains = trains), sending.index)
                if (!deadhead) {
                    current = recordDispatch(
                        world = current,
                        lineIndex = index,
                        stream = stream,
                        from = if (sending.trip.fromLastCall) DispatchEnd.LAST else DispatchEnd.FIRST,
                        at = now,
                        memo = memo,
                        ops = ops,
                    )
                }
                dispatched = true
            }
        }
        return DispatchResult(world = current, dispatched = dispatched)
    }

    /**
     * Records that line [lineIndex]'s [stream] sent a train out from [from] at
     * [at] (`GameWorld.recordDispatch(ofLine:_:from:at:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> recordDispatch(
        world: DispatchWorld,
        lineIndex: Int,
        stream: DispatchPatStream,
        from: DispatchEnd,
        at: GameTime,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchWorld {
        val line = world.lines[lineIndex]
        val planned = plannedService(world, line, stream.service, at, memo, ops)
        val pattern = planned?.let {
            DispatchPatternEngine.dispatchPattern(world.toDispatchPatWorld(), line.toDispatchPatLine(), stream, it) to it.headway
        }
        val updatedLine = when {
            pattern != null && pattern.first == DispatchPattern.FromBothEnds && from == DispatchEnd.LAST -> {
                line.copy(endLastDispatch = at)
            }

            pattern != null && pattern.first is DispatchPattern.Staggered -> {
                val headway = pattern.second
                val closes = line.opensPair &&
                    line.lastDispatch?.let { DispatchPatternEngine.timePlusMinutes(it, Math.multiplyExact(2L, headway)) }
                        ?.let { at < it } == true
                line.copy(opensPair = !closes).recordDispatch(stream, at)
            }

            else -> line.recordDispatch(stream, at)
        }
        val lines = world.lines.toMutableList()
        lines[lineIndex] = updatedLine
        return world.copy(lines = lines)
    }

    /**
     * Sends out a train for each due run of line [lineIndex]
     * (`GameWorld.dispatchRuns(ofLine:memo:)`, decision 133 / 878 / 1306).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> dispatchRuns(
        world: DispatchWorld,
        lineIndex: Int,
        memo: DirMemo,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchResult {
        var current = world
        var dispatched = false
        for ((run, day) in ops.dueRuns(current, current.lines[lineIndex], memo)) {
            val line = current.lines[lineIndex]
            val ready = ops.readyRunTrain(current, line, line.runs[run], day, memo) ?: continue
            val trains = current.trains.toMutableList()
            trains[ready.index] = trains[ready.index].copy(
                trafficVisits = emptyList(),
                timetable = ready.timetable,
                timetablePeriod = null,
                execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
                isStandingAside = false,
                times = WorldDepartureEngine.SimTimes(arrival = current.now),
            )
            current = ops.logArrival(current.copy(trains = trains), ready.index)
            val lines = current.lines.toMutableList()
            val runDays = lines[lineIndex].runDays.toMutableList()
            runDays[run] = day
            lines[lineIndex] = lines[lineIndex].copy(runDays = runDays)
            current = current.copy(lines = lines)
            dispatched = true
        }
        return DispatchResult(world = current, dispatched = dispatched)
    }

    /**
     * Whether [line]'s [stream] is due to send a train out at [at]
     * (`GameWorld.isDispatchDue(_:_:at:deadhead:from:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> isDispatchDue(
        world: DispatchWorld,
        line: DispatchLine,
        stream: DispatchPatStream,
        at: GameTime,
        deadhead: Boolean = false,
        from: DispatchEnd = DispatchEnd.FIRST,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): Boolean {
        if (at.seconds < 0L || line.hasRuns) return false
        val planned = plannedService(world, line, stream.service, at, memo, ops) ?: return false
        if (!deadhead) {
            val due = DispatchPatternEngine.nextDispatch(
                world = world.toDispatchPatWorld(),
                line = line.toDispatchPatLine(),
                stream = stream,
                from = from,
                planned = planned,
            )
            if (due != null && due > at) return false
        }
        val running = ops.runningTrains(world, line, stream)
        val cap = if (stream.direction == null) planned.trains else planned.trains / 2
        return running < cap
    }

    private fun <Plan, PathMemo, DirMemo, HolderStore> keepsEndClocks(
        world: DispatchWorld,
        line: DispatchLine,
        stream: DispatchPatStream,
        at: GameTime,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): Boolean = DispatchPatternEngine.keepsEndClocks(
        world = world.toDispatchPatWorld(),
        line = line.toDispatchPatLine(),
        stream = stream,
        at = at,
    ) { _, service, time -> plannedService(world, line, service, time, memo, ops) }

    private fun <Plan, PathMemo, DirMemo, HolderStore> dueTrain(
        world: DispatchWorld,
        line: DispatchLine,
        stream: DispatchPatStream,
        at: GameTime,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): SelectedTrip? {
        if (!keepsEndClocks(world, line, stream, at, memo, ops)) {
            if (!isDispatchDue(world, line, stream, at, memo = memo, ops = ops)) return null
            return readyTrain(world, line, stream, memo = memo, ops = ops)
        }
        for (end in listOf(DispatchEnd.FIRST, DispatchEnd.LAST)) {
            if (isDispatchDue(world, line, stream, at, from = end, memo = memo, ops = ops)) {
                readyTrain(world, line, stream, from = end, memo = memo, ops = ops)?.let { return it }
            }
        }
        return null
    }

    /**
     * Planned train count and headway for [line]'s [service] at [at]
     * (`GameWorld.plannedService(of:_:at:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> plannedService(
        world: DispatchWorld,
        line: DispatchLine,
        service: Int,
        at: GameTime,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchPatPlannedService? {
        val minute = minuteOfDay(at)
        if (!line.window.contains(minute)) return null
        val layout = memo.capacityLayouts.getOrPut(line.id) { ops.capacityLayout(world, line) }
        val roundTrips = ArrayList<Long?>(service + 1)
        val capacities = ArrayList<LineCapacityEngine.ServiceCapacityProfile?>(service + 1)
        val lineJourneys = memo.journeys.getOrPut(line.id) { HashMap() }
        val lineCaps = memo.capacities.getOrPut(line.id) { HashMap() }
        for (earlier in 0..service) {
            val journey = if (earlier in lineJourneys) {
                lineJourneys[earlier]
            } else {
                ops.journey(world, line, earlier).also { lineJourneys[earlier] = it }
            }
            roundTrips += journey?.roundTripMinutes
            if (earlier in lineCaps) {
                capacities += lineCaps[earlier]
            } else {
                var outer: LineJourneyEngine.LineJourney? = null
                if (line.isRing && layout.blocks.isNotEmpty()) {
                    outer = if (line.id in memo.outerCapacityJourneys) {
                        memo.outerCapacityJourneys[line.id]
                    } else {
                        ops.journey(world, line, earlier, EmptyRunPlatRingDirection.OUTER)
                            .also { memo.outerCapacityJourneys[line.id] = it }
                    }
                }
                val profile = if (layout.blocks.isEmpty()) {
                    null
                } else {
                    journey?.let { ops.capacityProfile(world, line, earlier, it, layout, outer) }
                }
                lineCaps[earlier] = profile
                capacities += profile
            }
        }
        if (roundTrips[service] == null) return null
        val level = world.serviceDay.level(minute)
        return ops.lineServices(line, level, roundTrips, capacities)[service]
    }

    private fun <Plan, PathMemo, DirMemo, HolderStore> readyTrain(
        world: DispatchWorld,
        line: DispatchLine,
        stream: DispatchPatStream,
        deadhead: Boolean = false,
        from: DispatchEnd? = null,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): SelectedTrip? {
        val depOps = ops.departureOps()
        val depWorld = world.toDepartureWorld()
        for (id in line.trains(stream)) {
            val index = world.trains.indexOfFirst { it.id == id }
            if (index < 0) continue
            val trip = readyTrip(world, world.trains[index], line, stream.service, memo, ops) ?: continue
            if ((trip.deadhead != null) != deadhead) continue
            if (from != null && (from == DispatchEnd.LAST) != trip.fromLastCall) continue
            if (world.isTrafficControlEnabled) {
                val leaving = firstDeparture(world, world.trains[index], trip, line.stops, ops)
                if (leaving != null && depOps.reservingDeparture(depWorld, leaving, memo.directions) is WorldDepartureEngine.Reserving.Held) {
                    continue
                }
            }
            return SelectedTrip(index = index, trip = trip)
        }
        return null
    }

    /**
     * Round trip or deadhead trip [line]'s [service] would send [train] on now
     * (`GameWorld.readyTrip(of:on:_:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> readyTrip(
        world: DispatchWorld,
        train: WorldDepartureEngine.SimTrain,
        line: DispatchLine,
        service: Int,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): LineJourneyEngine.LineTrip? {
        val placement = train.placement
        if (train.execution != null || placement == null || train.movement.rate <= 0L) return null
        val known = memo.trips[train.id]
        if (known != null && known.from == placement) return known.trip
        val calls = line.calls(service)
        val trip: LineJourneyEngine.LineTrip? = when {
            ops.isInDepot(world, train, line) -> null
            ops.isStopped(world, train, line.stops[calls[0]]) -> ops.trip(world, line, service, train)
            !world.flexDispatch -> {
                if (train.isStandingAside || ops.standsInADepot(world, train)) {
                    ops.deadheadTrip(world, line, service, train, toFirstCallOnly = true)
                } else {
                    null
                }
            }

            line.isRing -> {
                val ringStop = line.stops.indices.firstOrNull { ops.isStopped(world, train, line.stops[it]) }
                if (ringStop != null) {
                    ops.trip(world, line, service, train, from = LineJourneyEngine.TripStart.RingStop(ringStop))
                } else {
                    ops.deadheadTrip(world, line, service, train, toFirstCallOnly = false)
                }
            }

            ops.isStopped(world, train, line.stops[calls[calls.size - 1]]) -> {
                ops.trip(world, line, service, train, from = LineJourneyEngine.TripStart.Last)
                    ?.copy(fromLastCall = true)
            }

            else -> ops.deadheadTrip(world, line, service, train, toFirstCallOnly = false)
        }
        memo.trips[train.id] = CachedTrip(from = placement, trip = trip)
        return trip
    }

    /**
     * Adds [distance] world units to the empty running of [trainId]'s line
     * (`GameWorld.countDeadhead(_:of:)`, decision 172).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> countDeadhead(
        world: DispatchWorld,
        distance: Long,
        trainId: TrainID,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchWorld {
        val lineIndex = world.lines.indexOfFirst { trainId in it.assignedTrains }
        if (lineIndex < 0) return world
        val line = world.lines[lineIndex]
        val total = LineRunsEngine.addReportingOverflow(line.deadheadDistance, distance) ?: Long.MAX_VALUE
        val lines = world.lines.toMutableList()
        lines[lineIndex] = line.copy(deadheadDistance = total)
        return ops.countLineDeadhead(world.copy(lines = lines), distance, line.id)
    }

    /**
     * [train] sent out now on [trip] as it would be once it leaves its first
     * call (`GameWorld.firstDeparture(of:on:calling:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> firstDeparture(
        world: DispatchWorld,
        train: WorldDepartureEngine.SimTrain,
        trip: LineJourneyEngine.LineTrip,
        stops: List<StationID>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): WorldDepartureEngine.SimTrain? {
        val timetable = trip.timetable(stops, sentOutAt = world.now) ?: return null
        val sent = train.copy(
            timetable = timetable,
            timetablePeriod = null,
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(arrival = world.now),
            isDeadheading = if (trip.deadhead?.turnsBack == true) true else train.isDeadheading,
        )
        val freshMemo = ops.newDirMemo()
        return WorldDepartureEngine.leaving(
            world = world.toDepartureWorld(),
            train = sent,
            stop = 0,
            cycle = 0L,
            memo = ops.paths(freshMemo),
            ops = ops.departureOps(),
        ).train
    }

    /**
     * Whole minutes from now until the first minute at or after now at which
     * some service might send a train out (`GameWorld.minutesUntilNextDispatch(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> minutesUntilNextDispatch(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
        answerAudit: AnswerAudit? = null,
    ): Long? {
        val now = world.now
        var soonest: Long? = null
        val asked = ops.newDirMemo()
        for (line in world.lines) {
            if (line.hasRuns) {
                if (line.trains.isEmpty()) continue
                ops.exchangeRoutes(asked, memo.directions)
                val ready = ops.hasReadyRun(world, line, asked)
                val wake = if (ready) now else ops.nextRunChange(world, line, now, ops.paths(asked))
                val held = ops.heldRunStart(world, line, asked)
                ops.exchangeRoutes(asked, memo.directions)
                if (answerAudit != null) {
                    answerAudit.runQuestionsOfOneMemo += 1
                    require(ready == ops.hasReadyRunFresh(world, line) && held == ops.heldRunStartFresh(world, line)) {
                        "a line's runs asked of one memo for the whole look answer otherwise than asked of a memo each"
                    }
                }
                if (wake != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, wake))
                if (held != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, held))
                ops.minutesUntilRunDepotMove(world, line, memo)?.let {
                    soonest = minOf(soonest ?: Long.MAX_VALUE, it)
                }
                continue
            }
            for (stream in line.dispatchStreams) {
                if (line.trains(stream).isEmpty()) continue
                ops.minutesUntilDepotMove(world, line, stream, memo)?.let {
                    soonest = minOf(soonest ?: Long.MAX_VALUE, it)
                }
                if (readyTrain(world, line, stream, deadhead = true, memo = memo, ops = ops) != null) {
                    val wake = when {
                        now.seconds < 0L -> GameTime.ZERO
                        isDispatchDue(world, line, stream, now, deadhead = true, memo = memo, ops = ops) -> now
                        else -> line.nextChange(now, world.serviceDay)
                    }
                    if (wake != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, wake))
                }
                if (ops.trainToFarEnd(world, line, stream, now, memo) != null) {
                    soonest = minOf(soonest ?: Long.MAX_VALUE, 0L)
                }
                val ends: List<DispatchEnd?> = if (keepsEndClocks(world, line, stream, now, memo, ops)) {
                    listOf(DispatchEnd.FIRST, DispatchEnd.LAST)
                } else {
                    listOf(null)
                }
                for (end in ends) {
                    if (readyTrain(world, line, stream, from = end, memo = memo, ops = ops) == null) continue
                    val effectiveEnd = end ?: DispatchEnd.FIRST
                    var wake: GameTime?
                    if (now.seconds < 0L) {
                        wake = GameTime.ZERO
                    } else if (isDispatchDue(world, line, stream, now, from = effectiveEnd, memo = memo, ops = ops)) {
                        wake = now
                    } else {
                        wake = line.nextChange(now, world.serviceDay)
                        val planned = plannedService(world, line, stream.service, now, memo, ops)
                        val due = planned?.let {
                            DispatchPatternEngine.nextDispatch(
                                world = world.toDispatchPatWorld(),
                                line = line.toDispatchPatLine(),
                                stream = stream,
                                from = effectiveEnd,
                                planned = it,
                            )
                        }
                        if (due != null && due > now) {
                            wake = minOf(wake ?: due, due)
                        }
                    }
                    if (wake != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, wake))
                }
            }
        }
        return soonest
    }

    /**
     * Stage V2: whole minutes from now until a line whose ready train is only
     * held by its route starts or stops being due (`GameWorld.minutesUntilLineWaitsChange(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> minutesUntilLineWaitsChange(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
        answerAudit: AnswerAudit? = null,
    ): Long? {
        if (!world.isTrafficControlEnabled) return null
        val now = world.now
        var soonest: Long? = null
        val asked = ops.newDirMemo()
        for (line in world.lines) {
            if (line.hasRuns) {
                ops.exchangeRoutes(asked, memo.directions)
                val waits = ops.hasRunWaitingForRoute(world, line, asked)
                val wake = if (waits) ops.nextRunChange(world, line, now, ops.paths(asked)) else null
                ops.exchangeRoutes(asked, memo.directions)
                if (answerAudit != null) {
                    answerAudit.runQuestionsOfOneMemo += 1
                    require(waits == ops.hasRunWaitingForRouteFresh(world, line)) {
                        "a line's runs asked of one memo for the whole look answer otherwise than asked of a memo each"
                    }
                }
                if (wake != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, wake))
                continue
            }
            for (stream in line.dispatchStreams) {
                if (line.trains(stream).isEmpty()) continue
                val waits = line.trains(stream).any { id ->
                    val train = world.train(id) ?: return@any false
                    val trip = readyTrip(world, train, line, stream.service, memo, ops)
                    trip != null && trip.deadhead == null
                }
                if (!waits || readyTrain(world, line, stream, memo = memo, ops = ops) != null) continue
                var wake: GameTime?
                if (now.seconds < 0L) {
                    wake = GameTime.ZERO
                } else {
                    wake = line.nextChange(now, world.serviceDay)
                    val ends = if (keepsEndClocks(world, line, stream, now, memo, ops)) {
                        listOf(DispatchEnd.FIRST, DispatchEnd.LAST)
                    } else {
                        listOf(DispatchEnd.FIRST)
                    }
                    for (end in ends) {
                        if (!isDispatchDue(world, line, stream, now, from = end, memo = memo, ops = ops)) {
                            val planned = plannedService(world, line, stream.service, now, memo, ops)
                            val due = planned?.let {
                                DispatchPatternEngine.nextDispatch(
                                    world = world.toDispatchPatWorld(),
                                    line = line.toDispatchPatLine(),
                                    stream = stream,
                                    from = end,
                                    planned = it,
                                )
                            }
                            if (due != null && due > now) {
                                wake = minOf(wake ?: due, due)
                            }
                        }
                    }
                }
                if (wake != null) soonest = minOf(soonest ?: Long.MAX_VALUE, minutes(now, wake))
            }
        }
        return soonest
    }

    /**
     * The services' phase of a basic step (`GameWorld.runServices(at:unroutable:held:turningAside:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> runServices(
        world: DispatchWorld,
        at: GameTime,
        unroutable: MutableSet<TrainID>,
        held: MutableList<WorldDepartureEngine.HeldRoute>,
        turningAside: Boolean,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): RunServicesResult {
        var current = world
        var changed = false
        var aside = turningAside
        val standing = if (at.isWholeMinute) ops.standingEdges(current) else emptySet()
        val moving = if (at.isWholeMinute) ops.movingEdges(current) else emptySet()
        val depOps = ops.departureOps()
        for (index in current.trains.indices) {
            if (current.trains[index].execution == null) continue

            val dwell = stepDwell(current, index, at, memo, ops)
            current = dwell.world
            if (dwell.changed) changed = true

            val depart = WorldDepartureEngine.departService(
                world = current.toDepartureWorld(),
                index = index,
                at = at,
                unroutable = unroutable,
                held = held,
                memo = memo,
                ops = depOps,
            )
            if (depart.changed) {
                current = current.copy(trains = depart.world.trains)
                changed = true
            }

            val train = current.trains[index]
            if (at.isWholeMinute) {
                ops.freePlatformOnTheWay(current, train, standing, moving, ops.paths(memo.directions))?.let { path ->
                    val trains = current.trains.toMutableList()
                    trains[index] = WorldDepartureEngine.follow(path, trains[index])
                    current = current.copy(trains = trains)
                    changed = true
                }
            }

            val plan = depOps.trafficPlan(current.toDepartureWorld(), memo.directions)
            val nowTrain = current.trains[index]
            val turnOutcome = ops.standingAsideOnTheWay(current, nowTrain, plan, memo.directions)
                ?: ops.keepingStraightOnTheWay(current, nowTrain, plan, memo.directions)
            when (turnOutcome) {
                is OnTheWayOutcome.Granted -> {
                    val trains = current.trains.toMutableList()
                    trains[index] = turnOutcome.train
                    current = current.copy(trains = trains)
                    changed = true
                }

                OnTheWayOutcome.Held -> {
                    aside = true
                }

                null -> Unit
            }

            val resumed = resumeRun(current, index, at, ops)
            current = resumed.world
            if (resumed.changed) changed = true

            val wentOn = goOn(current, index, held, memo, ops)
            current = wentOn.world
            if (wentOn.changed) changed = true
        }
        return RunServicesResult(world = current, changed = changed, turningAside = aside)
    }

    /**
     * Stage V2 / V3: resumes a train stopped at a passing place on its way
     * (`GameWorld.goOn(_:held:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> goOn(
        world: DispatchWorld,
        index: Int,
        held: MutableList<WorldDepartureEngine.HeldRoute>,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): StepResult {
        val depOps = ops.departureOps()
        val depWorld = world.toDepartureWorld()
        val plan = depOps.trafficPlan(depWorld, memo.directions)
        val train = world.trains[index]
        if (depOps.currentTrafficWait(depWorld, train, plan, memo.directions) != null) {
            return StepResult(world, changed = false)
        }
        val going = ops.goingOn(world, train) ?: return StepResult(world, changed = false)
        val whole = ArrayList<WorldDepartureEngine.SimTrain>()
        val stop = requireNotNull(train.execution).stop
        val pos = requireNotNull(train.position)
        val chosen = depOps.scheduledPath(depWorld, train, pos, train.timetable[stop].station, plan, memo.directions)
        if (chosen != null) {
            var scheduled = WorldDepartureEngine.follow(chosen.path, going)
            val plannedRun = WorldDepartureEngine.run(
                world = depWorld,
                train = scheduled,
                length = chosen.path.distance,
                scheduled = chosen.seconds,
                ops = depOps,
            )
            scheduled = scheduled.copy(times = scheduled.times?.copy(run = plannedRun))
            val res = depOps.reserving(depWorld, scheduled, following = world.blockSections, memo = memo.directions)
            if (res is WorldDepartureEngine.Reserving.Granted) {
                return StepResult(setOff(world, index, res.train, ops), changed = true)
            }
            whole.add(scheduled)
        }
        val preferred = ops.preferredGoingOn(world, train)
        if (preferred != null) {
            val res = depOps.reserving(depWorld, preferred, following = world.blockSections, memo = memo.directions)
            if (res is WorldDepartureEngine.Reserving.Granted) {
                return StepResult(setOff(world, index, res.train, ops), changed = true)
            }
            whole.add(preferred)
        }
        return when (val res = depOps.reservingDeparture(depWorld, going, memo.directions)) {
            is WorldDepartureEngine.Reserving.Granted -> {
                val granted = res.train
                val fastest = WorldDepartureEngine.run(
                    world = depWorld,
                    train = granted,
                    length = depOps.routeLength(depWorld, granted),
                    ops = depOps,
                )
                StepResult(
                    world = setOff(world, index, granted.copy(times = granted.times?.copy(run = fastest)), ops),
                    changed = true,
                )
            }

            is WorldDepartureEngine.Reserving.Held -> {
                held.add(WorldDepartureEngine.HeldRoute(candidate = going, whole = whole))
                StepResult(world, changed = false)
            }
        }
    }

    /**
     * Train [index] set off as [train], keeping its traffic visits, noting
     * switch throw delay, and logging departure/arrival (`GameWorld.setOff(_:as:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> setOff(
        world: DispatchWorld,
        index: Int,
        train: WorldDepartureEngine.SimTrain,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): DispatchWorld {
        var current = ops.recordTrafficDeparture(world, index)
        val left = (current.trains[index].execution as? ServiceDwellExecution.WaitingAtStop)?.stop
        val departed = train.copy(trafficVisits = current.trains[index].trafficVisits)
        val trains = current.trains.toMutableList()
        trains[index] = departed
        current = current.copy(trains = trains)
        ops.runAfterThrowingSwitches(current, current.trains[index])?.let { thrown ->
            val updated = current.trains.toMutableList()
            updated[index] = updated[index].copy(times = updated[index].times?.copy(run = thrown))
            current = current.copy(trains = updated)
        }
        if (left != null) {
            current = ops.logDeparture(current, train.id, train.timetable[left].station)
            if (train.execution is ServiceDwellExecution.WaitingAtStop) {
                current = ops.logArrival(current, index)
            }
        }
        return current
    }

    /**
     * Decision 278: applies a berth change for a blocked following train
     * (`GameWorld.changeBerth(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> changeBerth(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): TrainActionResult {
        val changed = ops.berthChange(world, memo) ?: return TrainActionResult(world, null)
        val index = world.trains.indexOfFirst { it.id == changed.id }
        if (index < 0) return TrainActionResult(world, null)
        val trains = world.trains.toMutableList()
        trains[index] = changed
        return TrainActionResult(world.copy(trains = trains), changed.id)
    }

    /**
     * Decision 666: moves a depot-bound run-line train standing in the way as
     * an empty run (`GameWorld.makeWayForDepot(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> makeWayForDepot(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): TrainActionResult {
        val move = ops.depotBoundMakingWay(world, memo) ?: return TrainActionResult(world, null)
        val index = world.trains.indexOfFirst { it.id == move.train.id }
        if (index < 0) return TrainActionResult(world, null)
        val here = ops.stationsStoppedAt(world, move.train.id).firstOrNull() ?: return TrainActionResult(world, null)
        val now = world.now
        val run = WorldDepartureEngine.run(
            world = world.toDepartureWorld(),
            train = move.train,
            length = move.distance,
            ops = ops.departureOps(),
        )
        val seconds = run?.seconds ?: 0L
        val arrival = GameTime(Math.addExact(now.seconds, seconds))
        val moved = move.train.copy(
            trafficVisits = emptyList(),
            timetable = listOf(
                ScheduledStop(station = here, arrival = now, departure = now),
                ScheduledStop(station = move.station, arrival = arrival, departure = arrival),
            ),
            timetablePeriod = null,
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            isDeadheading = true,
            isStandingAside = false,
            times = WorldDepartureEngine.SimTimes(arrival = now, departure = now, run = run),
        )
        val trains = world.trains.toMutableList()
        trains[index] = moved
        val updated = countDeadhead(world.copy(trains = trains), move.distance, move.train.id, ops)
        return TrainActionResult(updated, move.train.id)
    }

    /**
     * Cheap pre-check of whether any idle train may be due to be sent out now
     * (`GameWorld.anyTrainMayBeSentOut(memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> anyTrainMayBeSentOut(
        world: DispatchWorld,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): Boolean {
        val lineOf = HashMap<TrainID, Int>()
        for ((index, line) in world.lines.withIndex()) {
            for (service in 0 until line.serviceCount) {
                for (id in line.trainsOfService(service)) {
                    if (id !in lineOf) lineOf[id] = index
                }
            }
        }
        val streams = HashMap<Int, Map<TrainID, DispatchPatStream>>()
        val due = HashMap<Int, MutableMap<DispatchPatStream, Boolean>>()
        for (train in world.trains) {
            if (train.execution != null) continue
            val index = lineOf[train.id] ?: continue
            val line = world.lines[index]
            if (line.hasRuns) {
                if (ops.dueRunDeparture(world, train, line, memo.directions) != null) return true
                continue
            }
            val of = streams.getOrPut(index) {
                val map = HashMap<TrainID, DispatchPatStream>()
                for (stream in line.dispatchStreams) {
                    for (id in line.trains(stream)) {
                        if (id !in map) map[id] = stream
                    }
                }
                map
            }
            val stream = of[train.id] ?: continue
            val lineDue = due.getOrPut(index) { HashMap() }
            val isDue = lineDue.getOrPut(stream) {
                isDispatchDue(world, line, stream, world.now, deadhead = true, memo = memo, ops = ops)
            }
            if (isDue) return true
        }
        return false
    }

    /** Copy of [world] with [train] replacing the entry matching its ID (`GameWorld.replacing(_:)`). */
    fun replacing(world: DispatchWorld, train: WorldDepartureEngine.SimTrain): DispatchWorld {
        val index = world.trains.indexOfFirst { it.id == train.id }
        if (index < 0) return world
        val trains = world.trains.toMutableList()
        trains[index] = train
        return world.copy(trains = trains)
    }

    /**
     * Advances dwell of waiting train [index] at [at] (`GameWorld.stepDwell(_:at:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> stepDwell(
        world: DispatchWorld,
        index: Int,
        at: GameTime,
        memo: DispatchMemo<DirMemo>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): StepResult {
        var current = world
        val execution = current.trains[index].execution as? ServiceDwellExecution.WaitingAtStop
            ?: return StepResult(current, changed = false)
        var times = current.trains[index].times ?: return StepResult(current, changed = false)
        var changed = false
        val end = times.exchangeEnd
        if (end != null) {
            if (times.closing == null && at.isWholeMinute) {
                val train = current.trains[index]
                val crowd = ops.doorCrowd(current, train.id, train.timetable[execution.stop].station)
                val (afterBoard, boarded) = ops.boardPassengers(current, current.trains[index], execution.stop)
                current = afterBoard
                if (boarded > 0L) {
                    times = times.copy(
                        exchangeEnd = WorldDepartureEngine.saturatingPlus(
                            maxOf(end, at),
                            current.trains[index].exchangeSeconds(boarded, crowd = crowd),
                        ),
                    )
                    changed = true
                }
            }
        } else {
            if (at < WorldDepartureEngine.saturatingPlus(times.arrival, ServiceDwellEngine.DOOR_OPENING)) {
                return StepResult(current, changed = false)
            }
            val train = current.trains[index]
            val crowd = ops.doorCrowd(current, train.id, train.timetable[execution.stop].station)
            val (afterExchange, busy) = ops.exchangePassengers(current, index, execution.stop, memo)
            current = afterExchange
            times = times.copy(
                exchangeEnd = WorldDepartureEngine.saturatingPlus(
                    at,
                    current.trains[index].exchangeSeconds(busy, crowd = crowd),
                ),
            )
            changed = true
        }
        if (times.closing == null) {
            val start = WorldDepartureEngine.closingStart(
                train = current.trains[index],
                stop = execution.stop,
                cycle = execution.cycle,
                times = times,
                lines = current.lines.map { it.toTrainLineIndexLine() },
                known = ops.trainLines(ops.paths(memo.directions)),
            )
            if (start != null && at >= start) {
                times = times.copy(closing = at)
                changed = true
            }
        }
        val trains = current.trains.toMutableList()
        trains[index] = trains[index].copy(times = times)
        return StepResult(current.copy(trains = trains), changed = changed)
    }

    /**
     * The run [train], a service's held up on its way, sets off again on over
     * [route], what is left of its route (`GameWorld.resumedRun(of:over:)` in
     * `CurveSpeedRuns.swift`, decisions 207, 2205 and 2439).
     *
     * Under the curve limits exactly when its leg set off under them: the
     * timetable's own time for the leg is asked against the whole of it, not
     * against what is left. On its way to a passing place it goes as fast as
     * it can.
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> resumedRun(
        world: DispatchWorld,
        train: WorldDepartureEngine.SimTrain,
        route: List<TrackStretch>,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): ServiceRun? {
        val execution = train.execution as? ServiceDwellExecution.TravellingToStop ?: return null
        val end = route.lastOrNull() ?: return null
        var left = 0L
        for (stretch in route) {
            left = LineRunsEngine.addReportingOverflow(left, stretch.to - stretch.from) ?: Long.MAX_VALUE
        }
        val there = world.toDepartureWorld()
        if (ops.endsElsewhere(world, end, train.timetable[execution.stop].station)) {
            return WorldDepartureEngine.run(world = there, train = train, length = left, ops = ops.departureOps())
        }
        val scheduled = if (world.realisticOperation) {
            WorldDepartureEngine.secondsToScheduledArrival(world.now, train, execution.stop, execution.cycle)
        } else {
            null
        }
        val call = train.callBefore(execution.stop, execution.cycle)
        if (call == null || !ops.departureOps().followsRealTimetable(there, train)) {
            return WorldDepartureEngine.run(world = there, train = train, length = left, scheduled = scheduled, ops = ops.departureOps())
        }
        return WorldDepartureEngine.run(
            world = there,
            train = train,
            length = left,
            scheduled = scheduled,
            timetabled = Math.subtractExact(
                train.scheduledArrival(execution.stop, execution.cycle).seconds,
                train.scheduledDeparture(call.stop, call.cycle).seconds,
            ),
            leg = ops.wholeLeg(world, train, since = call.stop, left = left),
            ops = ops.departureOps(),
        )
    }

    /**
     * Resumes a held-up travelling train [index] on a new run from a stand
     * (`GameWorld.resumeRun(_:at:)`).
     */
    fun <Plan, PathMemo, DirMemo, HolderStore> resumeRun(
        world: DispatchWorld,
        index: Int,
        at: GameTime,
        ops: DispatchOps<Plan, PathMemo, DirMemo, HolderStore>,
    ): StepResult {
        val execution = world.trains[index].execution as? ServiceDwellExecution.TravellingToStop
            ?: return StepResult(world, changed = false)
        var times = world.trains[index].times ?: return StepResult(world, changed = false)
        var changed = false
        val existing = times.run
        if (existing != null) {
            if (existing.end > at) return StepResult(world, changed = false)
            times = times.copy(run = null)
            changed = true
        }
        val train = world.trains[index]
        val route = ops.routeStretches(world, train)
        if (train.movement.rate > 0L && route.moves) {
            val step = ops.travellingOneUnit(world, train)
            if (step.position != train.position || step.cursor != train.movement.cursor) {
                val newRun = resumedRun(world, train, route.stretches, ops)
                if (newRun != null) {
                    times = times.copy(run = newRun)
                    changed = true
                }
            }
        }
        val trains = world.trains.toMutableList()
        trains[index] = trains[index].copy(times = times)
        return StepResult(world.copy(trains = trains), changed = changed)
    }
}
