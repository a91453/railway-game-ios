package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of Stages S5, T, U2, V1, V3, W2b, W2c and
 * decisions 49, 55, 59, 61, 133, 207, 212, 217, 221, 228, 290, 306, 308, 379,
 * 526, 527, 535, 547, 703, 718, 735, 740, 755, 910, 1071, 1286 and 1701):
 * when and how a service leaves a stop, door closing / departure due timing,
 * default / preferred / scheduled departure path selection, route reservation
 * priority, and running-curve selection of
 * `Sources/GameCore/Railway/WorldDeparture.swift`, rule for rule.
 *
 * Pure values, whole numbers only: all new types live inside
 * [WorldDepartureEngine] to guarantee zero top-level symbol collisions.
 * GameCore stays the sole authority for a running game; change iOS first
 * (tests lock the Swift source).
 */

/** Service departure, door-closing, path-selection, and run-building rules (`WorldDeparture.swift`). */
internal object WorldDepartureEngine {
    /** Where a train stands and how its body lies (`TrainPlacement`, Stage S5). */
    data class TrainPlacement(
        val position: TrainCorePosition,
        val trailEdges: List<TrackEdgeID> = emptyList(),
        val length: Long = 0L,
    )

    /** A stopping berth for a train on a platform (`GameWorld.Berth`, Stage S5). */
    data class Berth(
        val traversal: TrackTraversal,
        val offset: Long,
    )

    /** A directed path to a station (`TrainPath`, Stage S5). */
    data class TrainPath(
        val traversals: List<TrackTraversal>,
        val end: Long?,
        val distance: Long,
    )

    /** Stretches ahead along a train's route (`routeStretches(of:)`). */
    data class RouteStretches(
        val stretches: List<TrackStretch>,
        val moves: Boolean,
    )

    /** A path chosen for a departure, with optional scheduled run time in seconds. */
    data class ChosenPath(
        val path: TrainPath,
        val seconds: Long? = null,
    )

    /**
     * Live service timing record carrying a [ServiceRun] with its transient
     * solved-curve cache (`ServiceTimes`).
     */
    data class SimTimes(
        val arrival: GameTime,
        val exchangeEnd: GameTime? = null,
        val closing: GameTime? = null,
        val departure: GameTime? = null,
        val run: ServiceRun? = null,
    )

    /**
     * Train snapshot used across [WorldDepartureEngine], [WorldDispatchEngine],
     * and [WorldMovementEngine] (`Train`).
     */
    data class SimTrain(
        val id: TrainID,
        val position: TrainCorePosition? = null,
        val movement: TrainCoreMovement = TrainCoreMovement.IDLE,
        val timetable: List<ScheduledStop> = emptyList(),
        val timetablePeriod: Long? = null,
        val execution: ServiceDwellExecution? = null,
        val trafficVisits: List<HeadwayOvTrafficVisit> = emptyList(),
        val times: SimTimes? = null,
        val cars: Int = TrainLengthEngine.MINIMUM_CARS,
        val type: TrainType? = null,
        val carPitch: Long = TrainLengthEngine.CAR_LENGTH,
        val trailEdges: List<TrackEdgeID> = emptyList(),
        val reservation: List<TrackResource> = emptyList(),
        val performance: RollingStockPerformance = RollingStockPerformance.STANDARD,
        val isDeadheading: Boolean = false,
        val isStandingAside: Boolean = false,
    ) {
        /** Body length from first car centre to last car centre (`Train.length`). */
        val length: Long get() = TrainLengthEngine.length(cars, carPitch)

        /** Where the train stands, or `null` while unplaced (`Train.placement`). */
        val placement: TrainPlacement?
            get() = position?.let { TrainPlacement(position = it, trailEdges = trailEdges, length = length) }

        /** Scheduled departure at [stop] of [cycle] (`Train.scheduledDeparture(of:cycle:)`). */
        fun scheduledDeparture(stop: Int, cycle: Long): GameTime {
            val departure = timetable[stop].departure
            val period = timetablePeriod
            if (cycle <= 0L || period == null) return departure
            return GameTime(Math.addExact(departure.seconds, Math.multiplyExact(cycle, period)))
        }

        /** Scheduled arrival at [stop] of [cycle] (`Train.scheduledArrival(of:cycle:)`). */
        fun scheduledArrival(stop: Int, cycle: Long): GameTime {
            val arrival = timetable[stop].arrival
            val period = timetablePeriod
            if (cycle <= 0L || period == null) return arrival
            return GameTime(Math.addExact(arrival.seconds, Math.multiplyExact(cycle, period)))
        }

        /** Call after ([stop], [cycle]), or `null` when complete (`Train.call(after:cycle:)`). */
        fun callAfter(stop: Int, cycle: Long): TrainCall? {
            if (stop + 1 < timetable.size) return TrainCall(stop = stop + 1, cycle = cycle)
            val period = timetablePeriod ?: return null
            if (cycle >= ScheduledStop.lastCycle(timetable, period)) return null
            return TrainCall(stop = 0, cycle = cycle + 1L)
        }

        /** Call before ([stop], [cycle]), or `null` at `(0, 0)` (`Train.call(before:cycle:)`). */
        fun callBefore(stop: Int, cycle: Long): TrainCall? {
            if (stop > 0) return TrainCall(stop = stop - 1, cycle = cycle)
            return if (cycle > 0L) TrainCall(stop = timetable.size - 1, cycle = cycle - 1L) else null
        }

        /** Whole seconds for [count] passengers to exchange in [crowd] thousandths (`Train.exchangeSeconds`). */
        fun exchangeSeconds(count: Long, crowd: Long = 0L): Long =
            TrainTypeEngine.exchangeSeconds(count = count, of = type, cars = cars, crowd = crowd)
    }

    /**
     * A departure due at the start of a step whose route another train holds
     * (`GameWorld.HeldRoute`, Stage T / decisions 59, 61, 212).
     */
    data class HeldRoute(
        val candidate: SimTrain,
        val whole: List<SimTrain> = emptyList(),
    )

    /** Result of attempting a route reservation under traffic control (`GameWorld.Reserving`). */
    sealed interface Reserving {
        data class Granted(val train: SimTrain) : Reserving
        data class Held(val by: TrainID) : Reserving
    }

    /** What leaving a stop does to a waiting train (`GameWorld.Leaving`). */
    sealed interface Leaving {
        /** The train as the departure leaves it, or `null` without a route (`Leaving.train`). */
        val train: SimTrain?

        /** Distance to the next call, or `null` when the service ends or has no route (`Leaving.distance`). */
        val distance: Long?

        /** The service is complete: the train stands where it is. */
        data class Completes(override val train: SimTrain) : Leaving {
            override val distance: Long? get() = null
        }

        /** Already stopped at the next call's station; waits there at once. */
        data class Arrives(override val train: SimTrain) : Leaving {
            override val distance: Long get() = 0L
        }

        /** Sets off along a path [distance] world units long to the next call. */
        data class SetsOff(override val train: SimTrain, override val distance: Long) : Leaving

        /** No path to the next call: nothing changes. */
        data object NoRoute : Leaving {
            override val train: SimTrain? get() = null
            override val distance: Long? get() = null
        }
    }

    /** World state slice read and updated by [WorldDepartureEngine]. */
    data class DepartureWorld(
        val now: GameTime,
        val trains: List<SimTrain>,
        val lines: List<TrainLineIndexLine> = emptyList(),
        val edgeLengths: Map<TrackEdgeID, Long> = emptyMap(),
        val isTrafficControlEnabled: Boolean = false,
        val blockSections: Boolean = false,
        val realisticOperation: Boolean = false,
    )

    /** Result of [departService]. */
    data class DepartResult(
        val world: DepartureWorld,
        val changed: Boolean,
    )

    /** External world / routing / traffic-control callbacks for [WorldDepartureEngine]. */
    interface DepartureOps<Plan, PathMemo, DirMemo, DispMemo> {
        fun directions(memo: DispMemo): DirMemo
        fun paths(memo: DirMemo): PathMemo
        fun trafficPlan(world: DepartureWorld, memo: DirMemo): Plan
        fun currentTrafficWait(world: DepartureWorld, train: SimTrain, plan: Plan, memo: DirMemo): Any?
        fun pathIntoDepot(
            world: DepartureWorld,
            station: StationID,
            from: TrainCorePosition,
            train: SimTrain,
            memo: PathMemo,
        ): TrainPath?

        fun turnBackBerths(
            world: DepartureWorld,
            train: SimTrain,
            leaving: Int,
            to: StationID,
            from: TrainCorePosition,
            memo: PathMemo,
        ): Set<Berth>?

        fun freeEndBerths(
            world: DepartureWorld,
            station: StationID,
            train: SimTrain,
            memo: PathMemo,
        ): List<Berth>

        fun ringPullOutBerths(
            world: DepartureWorld,
            train: SimTrain,
            leaving: Int,
            to: StationID,
            memo: PathMemo,
        ): Set<Berth>?

        fun pullOutBerths(
            world: DepartureWorld,
            train: SimTrain,
            leaving: Int,
            to: StationID,
            memo: PathMemo,
        ): Set<Berth>?

        fun intermediatePullOutBerths(
            world: DepartureWorld,
            train: SimTrain,
            leaving: Int,
            to: StationID,
            memo: PathMemo,
        ): Set<Berth>?

        fun ownBerths(
            world: DepartureWorld,
            train: SimTrain,
            at: StationID,
            memo: PathMemo,
        ): Set<Berth>?

        fun ownWay(
            world: DepartureWorld,
            from: TrainCorePosition,
            toStation: StationID,
            train: SimTrain,
            eligible: Set<Berth>,
            memo: PathMemo,
        ): TrainPath?

        fun path(
            world: DepartureWorld,
            from: TrainCorePosition,
            toStation: StationID,
            length: Long,
            eligible: Set<Berth>?,
            keepingLeft: Boolean,
            memo: PathMemo,
        ): TrainPath?

        fun keptToOwnBerths(
            world: DepartureWorld,
            nearest: TrainPath,
            from: TrainCorePosition,
            toStation: StationID,
            train: SimTrain,
            own: Set<Berth>?,
            memo: PathMemo,
        ): TrainPath

        fun berthEndingAt(world: DepartureWorld, path: TrainPath, from: TrackTraversal): Berth?
        fun berths(world: DepartureWorld, station: StationID, length: Long): List<Berth>

        fun pathOutOfDepot(
            world: DepartureWorld,
            fromStation: StationID,
            toStation: StationID,
            from: TrainCorePosition,
            train: SimTrain,
            nearest: TrainPath,
        ): Pair<TrainPath, Set<TrackEdgeID>>?

        fun lineAgainst(world: DepartureWorld, train: SimTrain, memo: PathMemo): Set<TrackTraversal>?

        fun lineDirectionPath(
            world: DepartureWorld,
            nearest: TrainPath,
            from: TrainCorePosition,
            toStation: StationID,
            train: SimTrain,
            against: Set<TrackTraversal>,
            avoiding: Set<TrackEdgeID>,
        ): TrainPath?

        fun endsAtOwnBerth(
            world: DepartureWorld,
            path: TrainPath,
            from: TrainCorePosition,
            own: Set<Berth>?,
        ): Boolean

        fun freePlatformPath(
            world: DepartureWorld,
            nearest: TrainPath,
            from: TrainCorePosition,
            toStation: StationID,
            train: SimTrain,
            next: TrainCall,
            among: Set<TrackEdgeID>?,
            memo: PathMemo,
        ): TrainPath?

        fun routePreference(
            world: DepartureWorld,
            train: SimTrain,
            from: Int,
            to: Int,
            memo: PathMemo,
        ): LineRoutePreferenceEngine.LineRoutePreference?

        fun preferredPath(
            world: DepartureWorld,
            from: TrainCorePosition,
            preference: LineRoutePreferenceEngine.LineRoutePreference,
            length: Long,
            memo: PathMemo,
        ): TrainPath?

        fun joiningPreferredPath(
            world: DepartureWorld,
            from: TrainCorePosition,
            preference: LineRoutePreferenceEngine.LineRoutePreference,
            length: Long,
            along: TrainPath,
        ): TrainPath?

        fun followsRealTimetable(world: DepartureWorld, train: SimTrain): Boolean

        fun scheduledPath(
            world: DepartureWorld,
            train: SimTrain,
            from: TrainCorePosition,
            to: StationID,
            plan: Plan,
            memo: DirMemo,
        ): ChosenPath?

        fun turnedRound(world: DepartureWorld, placement: TrainPlacement): TrainPlacement
        fun speedLimitsAhead(world: DepartureWorld, train: SimTrain, distance: Long): List<TrackSpeedLimit>
        fun reserving(world: DepartureWorld, train: SimTrain, following: Boolean, memo: DirMemo): Reserving
        fun reservingDeparture(world: DepartureWorld, train: SimTrain, memo: DirMemo): Reserving
        fun turnOwed(world: DepartureWorld, train: SimTrain, memo: DirMemo): TrainID?
        fun waitsForPlatform(world: DepartureWorld, train: SimTrain): Boolean
        fun routeLength(world: DepartureWorld, train: SimTrain): Long
        fun setOff(world: DepartureWorld, index: Int, train: SimTrain): DepartureWorld
        fun serveDeparture(world: DepartureWorld, train: TrainID, fromStop: Int, distance: Long?): DepartureWorld
    }

    /**
     * When the doors of [train], waiting at [stop] of [cycle] with [times],
     * start closing (Stage W2b; `GameWorld.closingStart(of:stop:cycle:times:)`).
     */
    fun closingStart(
        train: SimTrain,
        stop: Int,
        cycle: Long,
        times: SimTimes,
        lines: List<TrainLineIndexLine>,
    ): GameTime? {
        if (times.exchangeEnd == null) return null
        val onRing = lines.any { it.isRing && train.id.rawValue in it.trains }
        return closingStart(train = train, stop = stop, cycle = cycle, times = times, onRing = onRing)
    }

    /**
     * [closingStart], with ring membership looked up in [known] (decision 703;
     * `GameWorld.closingStart(of:stop:cycle:times:known:)`).
     */
    fun closingStart(
        train: SimTrain,
        stop: Int,
        cycle: Long,
        times: SimTimes,
        lines: List<TrainLineIndexLine>,
        known: TrainLineIndex,
    ): GameTime? {
        if (times.exchangeEnd == null) return null
        return closingStart(
            train = train,
            stop = stop,
            cycle = cycle,
            times = times,
            onRing = known.isOnRing(train.id.rawValue, inLines = lines),
        )
    }

    private fun closingStart(
        train: SimTrain,
        stop: Int,
        cycle: Long,
        times: SimTimes,
        onRing: Boolean,
    ): GameTime? {
        val exchangeEnd = times.exchangeEnd ?: return null
        val entry = train.timetable[stop]
        val isTerminal = entry.reverses || (!onRing && (stop == 0 || stop == train.timetable.size - 1))
        val leastDwell = saturatingPlus(
            times.arrival,
            ServiceDwellEngine.minimumDwell(isTerminal) - ServiceDwellEngine.DOOR_CLOSING,
        )
        val scheduled = GameTime(
            Math.subtractExact(train.scheduledDeparture(stop, cycle).seconds, ServiceDwellEngine.DOOR_CLOSING),
        )
        return maxOf(exchangeEnd, maxOf(leastDwell, scheduled))
    }

    /**
     * When the service of [train], waiting at a stop with doors closing, may
     * leave: once they have closed (`GameWorld.departureDue(of:)`).
     */
    fun departureDue(train: SimTrain): GameTime? {
        if (train.execution !is ServiceDwellExecution.WaitingAtStop) return null
        val closing = train.times?.closing ?: return null
        return saturatingPlus(closing, ServiceDwellEngine.DOOR_CLOSING)
    }

    /**
     * [time] plus [seconds], saturating at `Long.MIN_VALUE` / `Long.MAX_VALUE`
     * (`GameWorld.saturating(_:plus:)`).
     */
    fun saturatingPlus(time: GameTime, seconds: Long): GameTime =
        ServiceRunEngine.saturatingPlus(time, seconds)

    /**
     * Seconds left to scheduled arrival at ([stop], [cycle]), at least 1
     * (`GameWorld.secondsToScheduledArrival(of:stop:cycle:)`, decision 207).
     */
    fun secondsToScheduledArrival(now: GameTime, train: SimTrain, stop: Int, cycle: Long): Long {
        val scheduled = train.scheduledArrival(stop, cycle).seconds
        val left = scheduled - now.seconds
        val overflow = ((scheduled xor now.seconds) and (scheduled xor left)) < 0L
        return if (overflow) 1L else maxOf(1L, left)
    }

    /**
     * Train [index]'s service leaves the stop it waits at if its departure is
     * due (`GameWorld.departService(_:at:unroutable:held:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, DispMemo> departService(
        world: DepartureWorld,
        index: Int,
        at: GameTime,
        unroutable: MutableSet<TrainID>,
        held: MutableList<HeldRoute>,
        memo: DispMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): DepartResult {
        val waiting = world.trains[index]
        val execution = waiting.execution as? ServiceDwellExecution.WaitingAtStop
            ?: return DepartResult(world, changed = false)
        val due = departureDue(waiting) ?: return DepartResult(world, changed = false)
        if (due > at || waiting.id in unroutable || waiting.placement == null) {
            return DepartResult(world, changed = false)
        }
        val dirMemo = ops.directions(memo)
        val plan = ops.trafficPlan(world, dirMemo)
        if (ops.currentTrafficWait(world, waiting, plan, dirMemo) != null) {
            return DepartResult(world, changed = false)
        }
        val departure = leaving(
            world = world,
            train = waiting,
            stop = execution.stop,
            cycle = execution.cycle,
            memo = ops.paths(dirMemo),
            ops = ops,
        )
        val moved = departure.train
        if (moved == null) {
            unroutable.add(waiting.id)
            return DepartResult(world, changed = false)
        }
        val train = resolvedDepartureTrain(
            world = world,
            waiting = waiting,
            moved = moved,
            departure = departure,
            stop = execution.stop,
            cycle = execution.cycle,
            plan = plan,
            held = held,
            memo = memo,
            ops = ops,
        ) ?: return DepartResult(world, changed = false)
        if (ops.waitsForPlatform(world, train)) {
            return DepartResult(world, changed = false)
        }
        val afterSetOff = ops.setOff(world, index, train)
        val setsOff = train.execution is ServiceDwellExecution.TravellingToStop
        val distance = departure.distance?.let { if (setsOff) ops.routeLength(afterSetOff, train) else 0L }
        val finalWorld = ops.serveDeparture(afterSetOff, train.id, execution.stop, distance)
        return DepartResult(finalWorld, changed = true)
    }

    private fun <Plan, PathMemo, DirMemo, DispMemo> resolvedDepartureTrain(
        world: DepartureWorld,
        waiting: SimTrain,
        moved: SimTrain,
        departure: Leaving,
        stop: Int,
        cycle: Long,
        plan: Plan,
        held: MutableList<HeldRoute>,
        memo: DispMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): SimTrain? {
        val dirMemo = ops.directions(memo)
        var granted: SimTrain? = null
        var asked: SimTrain? = null
        val whole = ArrayList<SimTrain>()
        var scheduledFollowing: SimTrain? = null
        if (departure is Leaving.SetsOff) {
            val schedLeaving = scheduledLeaving(world, waiting, stop, cycle, plan, dirMemo, ops)
            if (schedLeaving is Leaving.SetsOff) {
                val scheduled = schedLeaving.train
                when (val res = ops.reserving(world, scheduled, following = world.blockSections, memo = dirMemo)) {
                    is Reserving.Granted -> {
                        granted = res.train
                        asked = scheduled
                    }

                    is Reserving.Held -> {
                        whole.add(scheduled)
                        scheduledFollowing = scheduled
                    }
                }
            }
        }
        if (granted == null) {
            val prefLeaving = preferredLeaving(world, waiting, stop, cycle, ops.paths(dirMemo), ops)
            if (prefLeaving is Leaving.SetsOff) {
                val preferred = prefLeaving.train
                when (val res = ops.reserving(world, preferred, following = world.blockSections, memo = dirMemo)) {
                    is Reserving.Granted -> {
                        granted = res.train
                        asked = preferred
                    }

                    is Reserving.Held -> {
                        whole.add(preferred)
                    }
                }
            }
        }
        if (granted == null &&
            scheduledFollowing != null &&
            !world.blockSections &&
            scheduledFollowing.movement.edges != moved.movement.edges
        ) {
            val res = ops.reserving(world, scheduledFollowing, following = true, memo = dirMemo)
            if (res is Reserving.Granted) {
                granted = res.train
                asked = scheduledFollowing
            }
        }
        if (granted != null) {
            if (ops.turnOwed(world, granted, dirMemo) != null) {
                held.add(HeldRoute(candidate = moved, whole = whole + (asked ?: moved)))
                return null
            }
            return granted
        }
        return when (val res = ops.reservingDeparture(world, moved, dirMemo)) {
            is Reserving.Granted -> res.train
            is Reserving.Held -> {
                held.add(HeldRoute(candidate = moved, whole = whole))
                null
            }
        }
    }

    /**
     * What leaving [stop] of [cycle] does to [train] along its default path
     * (`GameWorld.leaving(_:stop:cycle:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, DispMemo> leaving(
        world: DepartureWorld,
        train: SimTrain,
        stop: Int,
        cycle: Long,
        memo: PathMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): Leaving = leavingWithRoute(world, train, stop, cycle, ops) { start, call ->
        defaultPath(
            world = world,
            train = train,
            leavingStop = stop,
            cycle = cycle,
            from = start,
            to = call,
            lookingOn = true,
            memo = memo,
            ops = ops,
        )
    } ?: Leaving.NoRoute

    private fun <Plan, PathMemo, DirMemo, DispMemo> defaultPath(
        world: DepartureWorld,
        train: SimTrain,
        leavingStop: Int,
        cycle: Long,
        from: TrainCorePosition,
        to: StationID,
        lookingOn: Boolean,
        memo: PathMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): ChosenPath? {
        ops.pathIntoDepot(world, to, from, train, memo)?.let { return ChosenPath(it) }

        ops.turnBackBerths(world, train, leavingStop, to, from, memo)?.let { turning ->
            val free = if (world.isTrafficControlEnabled) {
                ops.freeEndBerths(world, to, train, memo).toSet().intersect(turning)
            } else {
                emptySet()
            }
            for (eligible in listOf(free, turning)) {
                if (eligible.isNotEmpty()) {
                    ops.path(world, from, to, train.length, eligible, keepingLeft = true, memo = memo)
                        ?.let { return ChosenPath(it) }
                }
            }
        }

        ops.ringPullOutBerths(world, train, leavingStop, to, memo)?.let { facing ->
            val free = ops.pullOutBerths(world, train, leavingStop, to, memo)?.intersect(facing) ?: emptySet()
            for (eligible in listOf(free, facing)) {
                if (eligible.isNotEmpty()) {
                    ops.path(world, from, to, train.length, eligible, keepingLeft = true, memo = memo)
                        ?.let { return ChosenPath(it) }
                }
            }
        }

        val own = if (train.isDeadheading) ops.ownBerths(world, train, to, memo) else null
        ops.intermediatePullOutBerths(world, train, leavingStop, to, memo)?.let { preferred ->
            val path = if (own == null) {
                ops.path(world, from, to, train.length, preferred, keepingLeft = true, memo = memo)
            } else {
                ops.ownWay(world, from, to, train, preferred, memo)
            }
            if (path != null) return ChosenPath(path)
        }

        ops.pullOutBerths(world, train, leavingStop, to, memo)?.let { free ->
            val path = if (own == null) {
                ops.path(world, from, to, train.length, free, keepingLeft = true, memo = memo)
            } else {
                ops.ownWay(world, from, to, train, free, memo)
            }
            if (path != null) return ChosenPath(path)
        }

        var nearest = ops.path(world, from, to, train.length, eligible = null, keepingLeft = true, memo = memo)
            ?: return null
        if (!lookingOn) return ChosenPath(nearest)

        nearest = ops.keptToOwnBerths(world, nearest, from, to, train, own, memo)

        val next = train.callAfter(leavingStop, cycle)
        if (next != null && train.callAfter(next.stop, next.cycle) != null && nearest.distance > 0L) {
            val stopsAt = ops.berthEndingAt(world, nearest, from.traversal)
            if (stopsAt != null && !wayOn(world, stopsAt, train, next.stop, next.cycle, memo, ops)) {
                val leading = ops.berths(world, to, train.length).filter {
                    wayOn(world, it, train, next.stop, next.cycle, memo, ops)
                }
                if (leading.isNotEmpty()) {
                    ops.path(world, from, to, train.length, leading.toSet(), keepingLeft = true, memo = memo)
                        ?.let { nearest = it }
                }
            }
        }

        var standing: Set<TrackEdgeID> = emptySet()
        ops.pathOutOfDepot(world, train.timetable[leavingStop].station, to, from, train, nearest)?.let { kept ->
            nearest = kept.first
            standing = kept.second
        }

        val against = ops.lineAgainst(world, train, memo)
        if (against != null) {
            val kept = ops.lineDirectionPath(world, nearest, from, to, train, against, standing)
            if (kept != null && ops.endsAtOwnBerth(world, kept, from, own)) {
                nearest = kept
            }
        }

        if (next != null) {
            val free = ops.freePlatformPath(
                world = world,
                nearest = nearest,
                from = from,
                toStation = to,
                train = train,
                next = next,
                among = own?.map { it.traversal.edge }?.toSet(),
                memo = memo,
            )
            val entersAgainst = against != null &&
                free != null &&
                free.traversals.any { it in against } &&
                nearest.traversals.none { it in against }
            if (free != null && !entersAgainst) {
                return ChosenPath(free)
            }
        }
        return ChosenPath(nearest)
    }

    private fun <Plan, PathMemo, DirMemo, DispMemo> wayOn(
        world: DepartureWorld,
        berth: Berth,
        train: SimTrain,
        afterStop: Int,
        cycle: Long,
        memo: PathMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): Boolean {
        val next = train.callAfter(afterStop, cycle) ?: return true
        val standing = stand(
            world = world,
            train = train,
            placement = TrainPlacement(
                position = TrainCorePosition(traversal = berth.traversal, offset = berth.offset),
                trailEdges = emptyList(),
                length = train.length,
            ),
        ).copy(execution = ServiceDwellExecution.WaitingAtStop(afterStop, cycle))
        val placement = standing.placement ?: return true
        val start = if (standing.timetable[afterStop].reverses) ops.turnedRound(world, placement) else placement
        return defaultPath(
            world = world,
            train = standing,
            leavingStop = afterStop,
            cycle = cycle,
            from = start.position,
            to = standing.timetable[next.stop].station,
            lookingOn = false,
            memo = memo,
            ops = ops,
        ) != null
    }

    /**
     * Decision 61 / 228 / 740 / 755: leaving along a line's preferred physical
     * path (`GameWorld.preferredLeaving(_:stop:cycle:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, DispMemo> preferredLeaving(
        world: DepartureWorld,
        train: SimTrain,
        stop: Int,
        cycle: Long,
        memo: PathMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): Leaving? {
        val next = train.callAfter(stop, cycle) ?: return null
        val preference = ops.routePreference(world, train, stop, next.stop, memo) ?: return null
        return leavingWithRoute(world, train, stop, cycle, ops) { start, _ ->
            var preferred = ops.preferredPath(world, start, preference, train.length, memo)
            if (preferred == null && !world.isTrafficControlEnabled && ops.followsRealTimetable(world, train)) {
                val nearest = ops.path(
                    world = world,
                    from = start,
                    toStation = StationID(preference.platform.station),
                    length = train.length,
                    eligible = null,
                    keepingLeft = true,
                    memo = memo,
                )
                if (nearest != null) {
                    preferred = ops.joiningPreferredPath(world, start, preference, train.length, nearest)
                }
            }
            if (preferred == null && !world.isTrafficControlEnabled) {
                val list = preference.platformList
                if (list != null) {
                    for (platform in list.drop(1)) {
                        val leg = preference.toPlatformAlone(platform)
                        val candidate = ops.preferredPath(world, start, leg, train.length, memo)
                        if (candidate != null) {
                            preferred = candidate
                            break
                        }
                    }
                }
            }
            val resolved = preferred ?: return@leavingWithRoute null
            val listed = preference.platformList?.map { it.edge }?.toSet()
            val chosen = ops.freePlatformPath(
                world = world,
                nearest = resolved,
                from = start,
                toStation = StationID(preference.platform.station),
                train = train,
                next = next,
                among = listed,
                memo = memo,
            ) ?: resolved
            ChosenPath(chosen)
        }
    }

    /**
     * Stage V3 (decision 59): leaving along a scheduled traffic-plan path
     * (`GameWorld.scheduledLeaving(_:stop:cycle:plan:memo:)`).
     */
    fun <Plan, PathMemo, DirMemo, DispMemo> scheduledLeaving(
        world: DepartureWorld,
        train: SimTrain,
        stop: Int,
        cycle: Long,
        plan: Plan,
        memo: DirMemo,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): Leaving? = leavingWithRoute(world, train, stop, cycle, ops) { start, call ->
        ops.scheduledPath(world, train, start, call, plan, memo)
    }

    private fun <Plan, PathMemo, DirMemo, DispMemo> leavingWithRoute(
        world: DepartureWorld,
        train: SimTrain,
        stop: Int,
        cycle: Long,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
        route: (TrainCorePosition, StationID) -> ChosenPath?,
    ): Leaving? {
        val placement = train.placement ?: return Leaving.NoRoute
        val start = if (train.timetable[stop].reverses) ops.turnedRound(world, placement) else placement
        val next = train.callAfter(stop, cycle)
        if (next == null) {
            val moved = stand(world, train, start).copy(
                execution = null,
                isDeadheading = false,
                times = null,
            )
            return Leaving.Completes(moved)
        }
        val chosen = route(start.position, train.timetable[next.stop].station) ?: return null
        val path = chosen.path
        var moved = stand(world, train, start)
        val now = world.now
        if (path.distance == 0L) {
            moved = moved.copy(
                execution = ServiceDwellExecution.WaitingAtStop(next.stop, next.cycle),
                times = SimTimes(arrival = now, departure = now),
            )
            return Leaving.Arrives(moved)
        }
        moved = follow(path, moved).copy(
            execution = ServiceDwellExecution.TravellingToStop(next.stop, next.cycle),
        )
        val timetabled = Math.subtractExact(
            train.scheduledArrival(next.stop, next.cycle).seconds,
            train.scheduledDeparture(stop, cycle).seconds,
        )
        val scheduled = if (world.realisticOperation || ops.followsRealTimetable(world, train)) {
            secondsToScheduledArrival(now, train, next.stop, next.cycle)
        } else {
            timetabled
        }
        val serviceRun = run(
            world = world,
            train = moved,
            length = path.distance,
            scheduled = chosen.seconds ?: scheduled,
            timetabled = chosen.seconds ?: timetabled,
            ops = ops,
        )
        moved = moved.copy(
            times = SimTimes(
                arrival = train.times?.arrival ?: now,
                departure = now,
                run = serviceRun,
            ),
        )
        return Leaving.SetsOff(moved, distance = path.distance)
    }

    /**
     * Builds the [ServiceRun] a service train sets off on over [length] world
     * units (`GameWorld.run(of:length:scheduled:timetabled:leg:)`, Stage W2c /
     * decisions 133, 217, 306). Where [length] is only what is left of a leg,
     * [leg] is the whole of it, which is what [timetabled] is for (decision
     * 2439).
     */
    fun <Plan, PathMemo, DirMemo, DispMemo> run(
        world: DepartureWorld,
        train: SimTrain,
        length: Long,
        scheduled: Long? = null,
        timetabled: Long? = null,
        leg: CurveSpeedRunLeg? = null,
        ops: DepartureOps<Plan, PathMemo, DirMemo, DispMemo>,
    ): ServiceRun? {
        var limits = ops.speedLimitsAhead(world, train, length)
        val effectiveTimetabled = timetabled ?: scheduled
        if (effectiveTimetabled != null &&
            effectiveTimetabled in 1L..ServiceRunRunningCurve.MAXIMUM_SECONDS &&
            limits.isNotEmpty() &&
            ops.followsRealTimetable(world, train) &&
            !ServiceRunCurve.fits(
                length = leg?.length ?: length,
                duration = Math.multiplyExact(effectiveTimetabled, 1_000L),
                performance = train.performance,
                limits = leg?.limits ?: limits,
            )
        ) {
            limits = emptyList()
        }
        if (scheduled != null && scheduled in 1L..ServiceRunRunningCurve.MAXIMUM_SECONDS) {
            val duration = Math.multiplyExact(scheduled, 1_000L)
            if (ServiceRunCurve.fits(length = length, duration = duration, performance = train.performance, limits = limits)) {
                return ServiceRun(start = world.now, length = length, seconds = scheduled, limits = limits)
            }
        }
        return ServiceRunCurve.leastSeconds(length = length, performance = train.performance, limits = limits)
            ?.let { ServiceRun(start = world.now, length = length, seconds = it, limits = limits) }
    }

    /** Gives [train] [path] as its path from cursor 0 (`GameWorld.follow(_:_:)`). */
    fun follow(path: TrainPath, train: SimTrain): SimTrain = train.copy(
        movement = train.movement.copy(
            edges = path.traversals.map { it.edge },
            end = path.end,
            cursor = 0,
        ),
    )

    /** Puts [train] standing at [placement] with its path spent (`GameWorld.stand(_:at:)`). */
    fun stand(world: DepartureWorld, train: SimTrain, placement: TrainPlacement): SimTrain {
        val edgeLength = requireNotNull(world.edgeLengths[placement.position.traversal.edge]) {
            "Unknown edge ${placement.position.traversal.edge} in stand(_:at:)"
        }
        val end = if (placement.position.offset < edgeLength) placement.position.offset else null
        return train.copy(
            position = placement.position,
            trailEdges = placement.trailEdges,
            movement = train.movement.copy(
                edges = emptyList(),
                cursor = 0,
                end = end,
            ),
        )
    }
}
