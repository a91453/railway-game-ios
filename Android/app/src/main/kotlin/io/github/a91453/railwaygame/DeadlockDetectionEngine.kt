package io.github.a91453.railwaygame

/*
 * Decision 2184 (Android 1:1 port of Phase 4.6 Stage V2, ARCHITECTURE decision
 * 58, and subsequent decisions 133, 212, 255, 278, 288, 294, 308, 570, 666,
 * 718, 740, 805, 810, 1111, 1199, 1601, 1701, 1725):
 * `Sources/GameCore/Railway/Deadlock.swift`, rule for rule, over plain values.
 *
 * Covers passing-place detection & continuation, waiting-route / departure
 * request & preferred departure request, spare-train detection, fixed-point
 * deadlock graph pruning (`deadlock` / `deadlockedTrains`), passing-place
 * search (ordinary & reverse-fallback, normal & `anyWay`), spare and
 * depot-bound standing aside (`spareStandingAside`, `depotBoundMakingWay`),
 * berth change (`berthChange`, `comesThrough`, `waitsForServiceEnding`,
 * `diverted`), and short turn-back (`shortTurn`).
 *
 * GameCore stays the only authority for a running game. Nothing here mutates
 * world state in place; pure whole-number 64-bit arithmetic only (zero floats,
 * zero locale/JDK-drifting APIs). Where Swift traps on 64-bit overflow this
 * throws [ArithmeticException]. Change iOS first: the tests lock the Swift
 * source.
 */

/** Which end of a line a dispatch clock applies to (`DispatchEnd`, decision 309). */
internal enum class DeadlockDetDispatchEnd {
    FIRST,
    LAST,
}

/** One dispatch stream of a service line (`DispatchStream`). */
internal data class DeadlockDetDispatchStream(
    val service: Int,
    val direction: EmptyRunPlatRingDirection? = null,
)

/** A station snapshot read by deadlock detection and rescue rules (`Station`). */
internal data class DeadlockDetStation(
    val id: Long,
    val isDepot: Boolean = false,
)

/** A service line snapshot read by deadlock detection and rescue rules (`ServiceLine`). */
internal data class DeadlockDetLine(
    val id: Long,
    val stops: List<Long>,
    val depots: List<Long> = emptyList(),
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
    val runDays: List<Long?> = emptyList(),
    val window: PaxCrowdingWindow = PaxCrowdingWindow.AllDay,
) {
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOfService(service: Int): List<Long> =
        if (service == 0) trains else patternTrains[service - 1]

    /** `ServiceLine.ringTrains(_:)`: even indices inner, odd indices outer. */
    fun ringTrains(direction: EmptyRunPlatRingDirection): List<Long> =
        trains.indices.filter { (it % 2 == 0) == (direction == EmptyRunPlatRingDirection.INNER) }.map { trains[it] }

    /** `ServiceLine.dispatchStreams`. */
    val dispatchStreams: List<DeadlockDetDispatchStream>
        get() = if (isRing) {
            EmptyRunPlatRingDirection.entries.map { DeadlockDetDispatchStream(service = 0, direction = it) }
        } else {
            (0 until serviceCount).map { DeadlockDetDispatchStream(service = it, direction = null) }
        }

    /** `ServiceLine.trains(of:)`. */
    fun trainsOf(stream: DeadlockDetDispatchStream): List<Long> =
        stream.direction?.let { ringTrains(it) } ?: trainsOfService(stream.service)

    /** `ServiceLine.dispatchStream(of:)`. */
    fun dispatchStream(of: Long): DeadlockDetDispatchStream? =
        dispatchStreams.firstOrNull { of in trainsOf(it) }
}

/** A train snapshot read and transformed by deadlock detection and rescue rules (`Train`). */
internal data class DeadlockDetTrain(
    val id: Long,
    val length: Long = 0L,
    val position: EmptyRunPlatPosition? = null,
    val trailEdges: List<Long> = emptyList(),
    val movementRate: Long = 0L,
    val movementEdges: List<Long> = emptyList(),
    val movementCursor: Int = 0,
    val movementEnd: Long? = null,
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val timetablePeriod: Long? = null,
    val execution: EmptyRunPlatExecution? = null,
    val times: ServiceDwellTimes? = null,
    val performance: TrainPerformance = TrainPerformance.STANDARD,
    val reservation: List<LoopCrossingResource> = emptyList(),
    val isDeadheading: Boolean = false,
    val isStandingAside: Boolean = false,
    val trafficVisits: List<Long> = emptyList(),
    /** Optional opaque tag preserved across pure-value test callbacks. */
    val tag: Long = 0L,
) {
    val placement: EmptyRunPlatPlacement?
        get() = position?.let { EmptyRunPlatPlacement(it, trailEdges, length) }

    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)

    /**
     * The call a service makes after leaving [stop] of [cycle], or `null` when
     * the service is complete (`Train.call(after:cycle:)`).
     */
    fun callAfter(stop: Int, cycle: Long): Pair<Int, Long>? {
        if (stop + 1 < timetable.size) return (stop + 1) to cycle
        val period = timetablePeriod ?: return null
        if (timetable.isEmpty() || period < 1L) return null
        val lastCycle = (Long.MAX_VALUE - timetable.last().departure.seconds) / period
        return if (cycle < lastCycle) 0 to Math.addExact(cycle, 1L) else null
    }

    /** `GameWorld.follow(_:_:)` as a pure value copy. */
    fun withFollow(path: EmptyRunPlatPath): DeadlockDetTrain = copy(
        movementEdges = path.traversals.map { it.edge },
        movementEnd = path.end,
        movementCursor = 0,
    )

    /** `GameWorld.stand(_:at:)` as a pure value copy. */
    fun withStand(network: EmptyRunPlatNetwork, at: EmptyRunPlatPlacement): DeadlockDetTrain {
        val edge = requireNotNull(network.edge(at.position.traversal.edge)) {
            "Unknown edge ${at.position.traversal.edge}."
        }
        val end = if (at.position.offset < edge.length) at.position.offset else null
        return copy(
            position = at.position,
            trailEdges = at.trailEdges,
            movementEdges = emptyList(),
            movementCursor = 0,
            movementEnd = end,
        )
    }
}

/** World snapshot read and transformed by deadlock detection and rescue rules (`GameWorld`). */
internal data class DeadlockDetWorld(
    val network: EmptyRunPlatNetwork,
    val stations: List<DeadlockDetStation>,
    val lines: List<DeadlockDetLine> = emptyList(),
    val trains: List<DeadlockDetTrain> = emptyList(),
    val now: GameTime = GameTime.ZERO,
    val isTrafficControlEnabled: Boolean = true,
    val blockSections: Boolean = false,
) {
    private val stationsById: Map<Long, DeadlockDetStation> by lazy {
        val map = HashMap<Long, DeadlockDetStation>(stations.size)
        for (station in stations) map.putIfAbsent(station.id, station)
        map
    }

    private val trainLineIndex: Map<Long, Int> by lazy {
        val map = HashMap<Long, Int>()
        val firstById = HashMap<Long, Int>()
        for ((index, line) in lines.withIndex()) {
            val found = firstById.getOrPut(line.id) { index }
            for (service in 0 until line.serviceCount) {
                for (trainId in line.trainsOfService(service)) {
                    map.putIfAbsent(trainId, found)
                }
            }
        }
        map
    }

    fun train(id: Long): DeadlockDetTrain? = trains.firstOrNull { it.id == id }

    fun station(id: Long): DeadlockDetStation? = stationsById[id]

    fun assignedLineIndex(trainId: Long): Int? = trainLineIndex[trainId]

    fun assignedLine(trainId: Long): DeadlockDetLine? = assignedLineIndex(trainId)?.let { lines[it] }

    /** `GameWorld.replacing(_:)`. */
    fun replacing(train: DeadlockDetTrain): DeadlockDetWorld {
        val index = trains.indexOfFirst { it.id == train.id }
        if (index < 0) return this
        val updated = trains.toMutableList()
        updated[index] = train
        return copy(trains = updated)
    }

    /** `GameWorld.stationsStoppedAt(by:)`. */
    fun stationsStoppedAt(trainId: Long): List<Long> {
        val train = train(trainId) ?: return emptyList()
        return network.stationsStoppedAt(train.position, train.remainingEdges, train.movementEnd)
    }

    /** `GameWorld.trackPlatformsAlongWholeTrain(_:)`. */
    fun trackPlatformsAlongWholeTrain(trainId: Long): List<EmptyRunPlatPlatform> {
        val train = train(trainId) ?: return emptyList()
        val pos = train.position ?: return emptyList()
        if (train.trailEdges.isNotEmpty()) return emptyList()
        val edge = network.edge(pos.traversal.edge) ?: return emptyList()
        val tail: Long
        val head: Long
        when (pos.traversal.direction) {
            InterlockingDirection.FORWARD -> {
                tail = Math.subtractExact(pos.offset, train.length)
                head = pos.offset
            }
            InterlockingDirection.BACKWARD -> {
                val headChainage = Math.subtractExact(edge.length, pos.offset)
                tail = headChainage
                head = Math.addExact(headChainage, train.length)
            }
        }
        val low = minOf(tail, head)
        val high = maxOf(tail, head)
        return network.platformsOn(edge.id).filter { it.start <= low && high <= it.end }
    }

    /** `GameWorld.stationsBesideWholeTrain(_:)`. */
    fun stationsBesideWholeTrain(trainId: Long): List<Long> {
        if (train(trainId) == null) return emptyList()
        val alongside = trackPlatformsAlongWholeTrain(trainId)
        return stationsStoppedAt(trainId).filter { stationId ->
            alongside.any { it.station == stationId }
        }
    }

    /** `GameWorld.isInDepot(_:of:)`. */
    fun isInDepot(train: DeadlockDetTrain, line: DeadlockDetLine): Boolean {
        if (line.depots.isEmpty() || train.execution != null) return false
        return line.depots.any { network.isStopped(train.position, train.remainingEdges, train.movementEnd, it) }
    }

    /** `GameWorld.routeLength(of:)`. */
    fun routeLength(train: DeadlockDetTrain): Long =
        network.routeLength(train.position, train.remainingEdges, train.movementEnd)
}

/** Continuation from a passing place (`passingContinuation(from:to:)`). */
internal data class DeadlockDetContinuation(
    val start: EmptyRunPlatPlacement,
    val path: EmptyRunPlatPath,
)

/** Result of advancing a train by a distance (`travelling(_:distance:memo:)`). */
internal data class DeadlockDetStep(
    val position: EmptyRunPlatPosition?,
    val cursor: Int,
)

/** Result of reserving a route or departure (`GameWorld.Reserving`). */
internal sealed interface DeadlockDetReserving {
    data class Granted(val train: DeadlockDetTrain) : DeadlockDetReserving
    data class Held(val by: Long) : DeadlockDetReserving
}

/** Outcome of `GameWorld.leaving(_:stop:cycle:memo:)` and `preferredLeaving(_:stop:cycle:memo:)`. */
internal sealed interface DeadlockDetLeaving {
    val train: DeadlockDetTrain?

    data class Completes(override val train: DeadlockDetTrain) : DeadlockDetLeaving
    data class Arrives(override val train: DeadlockDetTrain) : DeadlockDetLeaving
    data class SetsOff(override val train: DeadlockDetTrain, val distance: Long) : DeadlockDetLeaving
    data object NoRoute : DeadlockDetLeaving {
        override val train: DeadlockDetTrain? = null
    }
}

/** Metadata of a headway-ready trip (`LineTrip` slice read by `departureRequest`). */
internal data class DeadlockDetReadyTrip<out Trip>(
    val trip: Trip,
    val isDeadhead: Boolean,
    val fromLastCall: Boolean,
)

/** Result of `passingPlace(for:in:anyWay:memo:)`. */
internal data class DeadlockDetPassingPlace(
    val path: EmptyRunPlatPath,
    val distance: Long,
    val reverses: Boolean,
)

/** Result of `depotBoundMakingWay(memo:)` and `standingAside(_:at:in:memo:)`. */
internal data class DeadlockDetAsideMove(
    val train: DeadlockDetTrain,
    val to: Long,
    val distance: Long,
)

/** Remaining authority and envelopes of a following train (`authority(of:memo:)`). */
internal data class DeadlockDetAuthority<out Envelopes>(
    val left: Long,
    val envelopes: Envelopes,
)

/** Tandem depot berth partition (`tandemBerths(_:for:)`). */
internal data class DeadlockDetTandemBerths(
    val empty: List<EmptyRunPlatBerth>,
    val behind: List<EmptyRunPlatBerth>,
)

/** Target station and optional berth for standing aside. */
internal data class DeadlockDetAsideTarget(
    val station: Long,
    val berth: EmptyRunPlatBerth?,
)

/** World-derived routing, reservation, traffic and dispatch callbacks for [DeadlockDetectionEngine]. */
internal interface DeadlockDetContext<Memo, DispatchMemo, Plan, Holders, Blocked, Cover, Envelopes, Trip> {
    fun newDirectionMemo(): Memo

    fun newDispatchMemo(): DispatchMemo

    fun directionsOf(dispatchMemo: DispatchMemo): Memo

    fun path(world: DeadlockDetWorld, from: EmptyRunPlatPosition, toStation: Long, length: Long): EmptyRunPlatPath?

    fun fastestRun(world: DeadlockDetWorld, train: DeadlockDetTrain, length: Long): ServiceDwellRun?

    fun isFollowing(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Memo): Boolean

    fun travelling(world: DeadlockDetWorld, train: DeadlockDetTrain, distance: Long, memo: Memo): DeadlockDetStep

    fun envelopeCover(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Memo): Cover

    fun trackHolders(world: DeadlockDetWorld, memo: Memo): Holders

    fun holder(world: DeadlockDetWorld, cover: Cover, except: Long, holders: Holders): Long?

    fun takingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Memo): DeadlockDetReserving

    fun trafficPlan(world: DeadlockDetWorld, memo: Memo): Plan

    fun hasCurrentTrafficWait(world: DeadlockDetWorld, train: DeadlockDetTrain, plan: Plan, memo: Memo): Boolean

    fun preferredLeaving(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        stop: Int,
        cycle: Long,
        memo: Memo,
    ): DeadlockDetLeaving?

    fun leaving(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        stop: Int,
        cycle: Long,
        memo: Memo,
    ): DeadlockDetLeaving

    fun preferredGoingOn(world: DeadlockDetWorld, train: DeadlockDetTrain): DeadlockDetTrain?

    fun reserving(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        following: Boolean,
        memo: Memo,
    ): DeadlockDetReserving

    fun dueRunDeparture(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Memo): DeadlockDetTrain?

    fun dueRunPreferredDeparture(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        line: DeadlockDetLine,
        memo: Memo,
    ): DeadlockDetTrain?

    fun dueRunHasStarted(world: DeadlockDetWorld, train: DeadlockDetTrain, line: DeadlockDetLine, memo: Memo): Boolean

    fun readyTrip(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        line: DeadlockDetLine,
        service: Int,
        dispatchMemo: DispatchMemo,
    ): DeadlockDetReadyTrip<Trip>?

    fun isDispatchDue(
        world: DeadlockDetWorld,
        line: DeadlockDetLine,
        stream: DeadlockDetDispatchStream,
        now: GameTime,
        deadhead: Boolean,
        from: DeadlockDetDispatchEnd,
        dispatchMemo: DispatchMemo,
    ): Boolean

    fun firstDeparture(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        trip: Trip,
        stops: List<Long>,
    ): DeadlockDetTrain?

    fun blockedTrack(world: DeadlockDetWorld, except: Long, among: Set<Long>?, holders: Holders): Blocked

    fun blockedResources(blocked: Blocked): Set<LoopCrossingResource>

    fun blocks(world: DeadlockDetWorld, blocked: Blocked, cover: Cover): Boolean

    fun listedDepartures(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Memo): List<DeadlockDetTrain>?

    fun alternativeRoute(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        toStation: Long,
        avoiding: Blocked,
        memo: Memo,
    ): EmptyRunPlatPath?

    fun spacingDeadlock(world: DeadlockDetWorld): Map<Long, Long>

    fun opposingServiceTraversals(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Memo): Set<InterlockingTraversal>

    fun pathToStation(
        world: DeadlockDetWorld,
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        avoiding: Blocked,
        forbidden: Set<InterlockingTraversal>,
        only: EmptyRunPlatBerth?,
    ): EmptyRunPlatPath?

    fun reservingDeparture(world: DeadlockDetWorld, candidate: DeadlockDetTrain, memo: Memo): DeadlockDetReserving

    fun runDepotEntryCandidates(world: DeadlockDetWorld, line: DeadlockDetLine, dispatchMemo: DispatchMemo): List<Int>

    fun runDepotEntryLeaving(
        world: DeadlockDetWorld,
        line: DeadlockDetLine,
        index: Int,
        dispatchMemo: DispatchMemo,
    ): DeadlockDetTrain?

    fun turnedBackForARun(world: DeadlockDetWorld, line: DeadlockDetLine, index: Int, dispatchMemo: DispatchMemo): Boolean

    fun held(world: DeadlockDetWorld, train: DeadlockDetTrain): Set<LoopCrossingResource>

    fun routeEnvelopeResources(world: DeadlockDetWorld, train: DeadlockDetTrain): Set<LoopCrossingResource>

    fun fouls(world: DeadlockDetWorld, a: Set<LoopCrossingResource>, b: Set<LoopCrossingResource>): Boolean

    fun authority(world: DeadlockDetWorld, train: DeadlockDetTrain, memo: Memo): DeadlockDetAuthority<Envelopes>?

    fun approachesStandingTrain(world: DeadlockDetWorld, train: DeadlockDetTrain, cover: Cover, holders: Holders): Boolean

    fun approachLimit(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        holding: Long,
        envelopes: Envelopes,
        memo: Memo,
    ): Long?

    fun hasTandemSidings(world: DeadlockDetWorld, station: Long, length: Long): Boolean

    fun tandemBerths(world: DeadlockDetWorld, station: Long, train: DeadlockDetTrain): DeadlockDetTandemBerths

    fun terminusTraversals(world: DeadlockDetWorld, along: EmptyRunPlatPath, toStation: Long): Set<InterlockingTraversal>

    fun rerouted(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        along: EmptyRunPlatPath,
        stop: Int,
        cycle: Long,
    ): DeadlockDetTrain

    fun holdingMask(
        world: DeadlockDetWorld,
        holders: Holders,
        cover: Cover,
        except: Long,
        fouling: Boolean,
    ): List<Boolean>

    fun hasCurve(run: ServiceDwellRun, performance: TrainPerformance): Boolean
}

/** Deadlock detection, passing places, standing aside, berth changes and short turns (`Deadlock.swift`). */
internal object DeadlockDetectionEngine {
    /** Maximum detour over default or remaining route length: 400 m (`GameWorld.detourAllowance`). */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /** Door closing time in whole seconds (`ServiceDwell.doorClosing`: 9 s). */
    const val DOOR_CLOSING_SECONDS: Long = 9L

    /** Minutes in one game day (`GameTime.minutesPerDay`). */
    const val MINUTES_PER_DAY: Long = 1_440L

    /** `GameTime.minuteOfDay`, exact including negative timestamps. */
    fun minuteOfDay(time: GameTime): Int {
        val minute = GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_MINUTE)
        val mod = minute % MINUTES_PER_DAY
        return (if (mod < 0L) mod + MINUTES_PER_DAY else mod).toInt()
    }

    /** `GameWorld.departureDue(of:)`. */
    fun departureDue(train: DeadlockDetTrain): GameTime? {
        if (train.execution !is EmptyRunPlatExecution.WaitingAtStop) return null
        val closing = train.times?.closing ?: return null
        return GameTime(EmptyRunPlatNetwork.saturatingAdd(closing.seconds, DOOR_CLOSING_SECONDS))
    }

    // region Passing places

    /** `GameWorld.isAtPassingPlace(_:)`. */
    fun isAtPassingPlace(world: DeadlockDetWorld, train: DeadlockDetTrain): Boolean {
        val exec = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: return false
        if (world.network.standingPoint(train.position, train.remainingEdges, train.movementEnd) == null) return false
        return !world.network.isStopped(
            train.position,
            train.remainingEdges,
            train.movementEnd,
            train.timetable[exec.stop].station,
        )
    }

    /** `GameWorld.passingPlace(of:)`. */
    fun passingPlace(world: DeadlockDetWorld, id: Long): Long? {
        val train = world.train(id) ?: return null
        if (!isAtPassingPlace(world, train)) return null
        return world.stationsStoppedAt(id).firstOrNull()
    }

    /** `GameWorld.goingOn(_:)`. */
    fun <M, DM, P, H, B, C, E, T> goingOn(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        if (!isAtPassingPlace(world, train)) return null
        val exec = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: return null
        val placement = train.placement ?: return null
        val onward = passingContinuation(world, placement, train.timetable[exec.stop].station, context) ?: return null
        var going = train.copy(position = onward.start.position, trailEdges = onward.start.trailEdges)
        going = going.withFollow(onward.path)
        val fastest = context.fastestRun(world, going, onward.path.distance)
        if (going.times != null) {
            going = going.copy(times = going.times.copy(run = fastest))
        }
        return going
    }

    /** `GameWorld.passingContinuation(from:to:)`. */
    fun <M, DM, P, H, B, C, E, T> passingContinuation(
        world: DeadlockDetWorld,
        from: EmptyRunPlatPlacement,
        toStation: Long,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetContinuation? {
        for (start in listOf(from, world.network.turnedRound(from))) {
            val path = context.path(world, start.position, toStation, start.length)
            if (path != null && path.distance > 0L) {
                return DeadlockDetContinuation(start, path)
            }
        }
        return null
    }

    // endregion

    // region Who waits for whom

    /** `GameWorld.waitingRoute(of:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> waitingRoute(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockResStuckEntry<DeadlockDetTrain>? {
        if (!world.isTrafficControlEnabled || train.position == null) return null
        if (context.isFollowing(world, train, memo)) {
            val step = context.travelling(world, train, 1L, memo)
            if (step.position != train.position || step.cursor != train.movementCursor) return null
            val holders = context.trackHolders(world, memo)
            if (context.holder(world, context.envelopeCover(world, train, memo), train.id, holders) == null) return null
            return DeadlockResStuckEntry(train, departs = false)
        }
        val candidate = departureRequest(world, train, memo, context) ?: return null
        if (context.takingDeparture(world, candidate, memo) !is DeadlockDetReserving.Held) return null
        return DeadlockResStuckEntry(candidate, departs = true)
    }

    /** `GameWorld.departureRequest(of:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> departureRequest(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        val plan = context.trafficPlan(world, memo)
        return departureRequest(world, train, plan, memo, context)
    }

    /** `GameWorld.departureRequest(of:plan:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> departureRequest(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        plan: P,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        if (context.hasCurrentTrafficWait(world, train, plan, memo)) return null
        return when (val exec = train.execution) {
            is EmptyRunPlatExecution.WaitingAtStop -> {
                val due = departureDue(train) ?: return null
                if (due > world.now) return null
                val preferred = context.preferredLeaving(world, train, exec.stop, exec.cycle, memo)?.train
                if (preferred != null && context.reserving(world, preferred, following = false, memo) is DeadlockDetReserving.Granted) {
                    return preferred
                }
                context.leaving(world, train, exec.stop, exec.cycle, memo).train
            }
            is EmptyRunPlatExecution.TravellingToStop -> {
                val preferred = context.preferredGoingOn(world, train)
                if (preferred != null && context.reserving(world, preferred, following = false, memo) is DeadlockDetReserving.Granted) {
                    return preferred
                }
                goingOn(world, train, context)
            }
            null -> {
                val line = world.assignedLine(train.id) ?: return null
                if (line.hasRuns) return context.dueRunDeparture(world, train, line, memo)
                val stream = line.dispatchStream(train.id) ?: return null
                val dispatchMemo = context.newDispatchMemo()
                val trip = context.readyTrip(world, train, line, stream.service, dispatchMemo) ?: return null
                val fromEnd = if (trip.fromLastCall) DeadlockDetDispatchEnd.LAST else DeadlockDetDispatchEnd.FIRST
                if (!context.isDispatchDue(world, line, stream, world.now, deadhead = trip.isDeadhead, from = fromEnd, dispatchMemo = dispatchMemo)) {
                    return null
                }
                context.firstDeparture(world, train, trip.trip, line.stops)
            }
        }
    }

    /** `GameWorld.preferredDepartureRequest(of:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> preferredDepartureRequest(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? = when (val exec = train.execution) {
        is EmptyRunPlatExecution.WaitingAtStop -> {
            val due = departureDue(train)
            if (due == null || due > world.now) {
                null
            } else {
                (context.preferredLeaving(world, train, exec.stop, exec.cycle, memo) as? DeadlockDetLeaving.SetsOff)?.train
            }
        }
        is EmptyRunPlatExecution.TravellingToStop -> context.preferredGoingOn(world, train)
        null -> {
            val line = world.assignedLine(train.id)
            if (line != null && line.hasRuns) context.dueRunPreferredDeparture(world, train, line, memo) else null
        }
    }

    /** `GameWorld.isSpare(_:)`. */
    fun <M, DM, P, H, B, C, E, T> isSpare(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Boolean = isSpare(world, train, context.newDispatchMemo(), context)

    /** `GameWorld.isSpare(_:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> isSpare(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        dispatchMemo: DM,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Boolean {
        if (train.execution != null || train.movementRate <= 0L) return false
        if (world.network.standingPoint(train.position, train.remainingEdges, train.movementEnd) == null) return false
        val line = world.assignedLine(train.id) ?: return false
        if (line.hasRuns) {
            return world.blockSections && context.dueRunDeparture(world, train, line, context.directionsOf(dispatchMemo)) == null
        }
        if (!line.window.contains(minuteOfDay(world.now))) return false
        val stream = line.dispatchStream(train.id) ?: return false
        return !context.isDispatchDue(
            world,
            line,
            stream,
            world.now,
            deadhead = true,
            from = DeadlockDetDispatchEnd.FIRST,
            dispatchMemo = dispatchMemo,
        )
    }

    /** `GameWorld.standingAsideTargets(for:memo:)`. */
    fun standingAsideTargets(world: DeadlockDetWorld, spare: DeadlockDetTrain): List<DeadlockDetAsideTarget> {
        if (world.assignedLine(spare.id)?.hasRuns != true) {
            return world.stations.map { DeadlockDetAsideTarget(it.id, null) }
        }
        val here = world.stationsStoppedAt(spare.id).toHashSet()
        return world.stations.filter { it.id in here }.flatMap { station ->
            world.network.berths(station.id, spare.length).map { DeadlockDetAsideTarget(station.id, it) }
        }
    }

    /** `GameWorld.blockedTrack(except:among:)`. */
    fun <M, DM, P, H, B, C, E, T> blockedTrackResources(
        world: DeadlockDetWorld,
        except: Long,
        among: Set<Long>,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Set<LoopCrossingResource> = blockedTrackResources(world, except, among, context.newDirectionMemo(), context)

    /** `GameWorld.blockedTrack(except:among:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> blockedTrackResources(
        world: DeadlockDetWorld,
        except: Long,
        among: Set<Long>,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Set<LoopCrossingResource> =
        context.blockedResources(context.blockedTrack(world, except, among, context.trackHolders(world, memo)))

    private fun <M, DM, P, H, B, C, E, T> couldGo(
        world: DeadlockDetWorld,
        request: DeadlockResStuckEntry<DeadlockDetTrain>,
        preferred: DeadlockDetTrain?,
        among: Set<Long>,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Boolean {
        val candidate = request.candidate
        val blocked = context.blockedTrack(world, candidate.id, among, context.trackHolders(world, memo))
        if (request.departs) {
            val listed = context.listedDepartures(world, candidate, memo)
            if (listed != null) {
                return listed.any { !context.blocks(world, blocked, context.envelopeCover(world, it, memo)) }
            }
        }
        if (!context.blocks(world, blocked, context.envelopeCover(world, candidate, memo))) return true
        if (preferred != null && !context.blocks(world, blocked, context.envelopeCover(world, preferred, memo))) return true
        if (!request.departs) return false
        val exec = candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: return false
        val alternative = context.alternativeRoute(
            world,
            candidate,
            candidate.timetable[exec.stop].station,
            blocked,
            memo,
        ) ?: return false
        val rerouted = candidate.withFollow(alternative)
        return !context.blocks(world, blocked, context.envelopeCover(world, rerouted, memo))
    }

    /** `GameWorld.deadlock(memo:)`. */
    fun <M, DM, P, H, B, C, E, T> deadlock(
        world: DeadlockDetWorld,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>> {
        val waiting = LinkedHashMap<Long, DeadlockResStuckEntry<DeadlockDetTrain>>()
        val preferred = HashMap<Long, DeadlockDetTrain>()
        for (train in world.trains) {
            if (train.execution == null) {
                val line = world.assignedLine(train.id)
                if (line != null && line.hasRuns && !context.dueRunHasStarted(world, train, line, memo)) {
                    continue
                }
            }
            val request = waitingRoute(world, train, memo, context) ?: continue
            waiting[train.id] = request
            if (request.departs) {
                preferredDepartureRequest(world, train, memo, context)?.let { preferred[train.id] = it }
            }
        }
        val dispatch = context.newDispatchMemo()
        val spares = if (waiting.isEmpty()) {
            emptySet()
        } else {
            world.trains.filter { it.id !in waiting && isSpare(world, it, dispatch, context) }.mapTo(HashSet()) { it.id }
        }
        fun takeAwayThoseThatCouldGo(spares: Set<Long>) {
            var changed = true
            while (changed) {
                changed = false
                for (id in waiting.keys.sorted()) {
                    val entry = waiting[id] ?: continue
                    val others = HashSet<Long>(waiting.size + spares.size)
                    others.addAll(waiting.keys)
                    others.addAll(spares)
                    others.remove(id)
                    if (couldGo(world, entry, preferred[id], others, memo, context)) {
                        waiting.remove(id)
                        changed = true
                    }
                }
            }
        }
        takeAwayThoseThatCouldGo(spares)
        // Decision 2194: a spare on its way into a depot gives up its
        // track; asked only while trains are left waiting.
        val entering = if (waiting.isEmpty()) emptySet() else trainsEnteringDepots(world, spares, waiting.keys, dispatch, context)
        if (entering.isNotEmpty()) takeAwayThoseThatCouldGo(spares - entering)
        return waiting
    }

    /** `GameWorld.trainsEnteringDepots(among:waiting:memo:)` (decision 2194; decision 2205: past the trains that will leave). */
    private fun <M, DM, P, H, B, C, E, T> trainsEnteringDepots(
        world: DeadlockDetWorld,
        spares: Set<Long>,
        waiting: Set<Long>,
        dispatchMemo: DM,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Set<Long> {
        if (!world.blockSections) return emptySet()
        val staying = waiting + spares
        val entering = HashSet<Long>()
        for (line in world.lines) {
            if (!line.hasRuns || line.trains.none { it in spares }) continue
            for (index in context.runDepotEntryCandidates(world, line, dispatchMemo)) {
                val id = world.trains[index].id
                if (id !in spares || context.turnedBackForARun(world, line, index, dispatchMemo)) continue
                val leaving = context.runDepotEntryLeaving(world, line, index, dispatchMemo) ?: continue
                val request = DeadlockResStuckEntry(leaving, departs = true)
                if (couldGo(world, request, null, staying - id, context.directionsOf(dispatchMemo), context)) entering.add(id)
            }
        }
        return entering
    }

    /** `GameWorld.deadlockedTrains()`. */
    fun <M, DM, P, H, B, C, E, T> deadlockedTrains(
        world: DeadlockDetWorld,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): List<Long> {
        if (!world.isTrafficControlEnabled) return context.spacingDeadlock(world).keys.sorted()
        return deadlock(world, context.newDirectionMemo(), context).keys.sorted()
    }

    // endregion

    // region The way out

    /** `GameWorld.passingPlace(for:in:anyWay:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> passingPlace(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        anyWay: Boolean = false,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetPassingPlace? {
        val forbidden = if (anyWay) emptySet() else context.opposingServiceTraversals(world, candidate, memo)
        val length = if (anyWay) Long.MAX_VALUE else world.routeLength(candidate)
        passingPlaceSearch(world, candidate, stuck, forbidden, length, allBerths = false, memo, context)?.let {
            return DeadlockDetPassingPlace(it.first, it.second, reverses = false)
        }
        if (!world.isTrafficControlEnabled || world.stationsBesideWholeTrain(candidate.id).isEmpty()) return null
        val place = candidate.placement ?: return null
        val reverse = world.network.turnedRound(place)
        val backing = candidate.copy(position = reverse.position, trailEdges = reverse.trailEdges)
        val way = passingPlaceSearch(world, backing, stuck, forbidden, length, allBerths = true, memo, context) ?: return null
        return DeadlockDetPassingPlace(way.first, way.second, reverses = true)
    }

    private fun <M, DM, P, H, B, C, E, T> passingPlaceSearch(
        world: DeadlockDetWorld,
        candidate: DeadlockDetTrain,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        forbidden: Set<InterlockingTraversal>,
        defaultLength: Long,
        allBerths: Boolean,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Pair<EmptyRunPlatPath, Long>? {
        val exec = candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: return null
        val start = candidate.placement ?: return null
        val call = candidate.timetable[exec.stop].station
        val blocked = context.blockedTrack(world, candidate.id, null, context.trackHolders(world, memo))
        val limit = EmptyRunPlatNetwork.sumOrNull(defaultLength, DETOUR_ALLOWANCE)
        var bestPath: EmptyRunPlatPath? = null
        var bestDistance = Long.MAX_VALUE
        for (station in world.stations) {
            if (station.id == call) continue
            val targets: List<EmptyRunPlatBerth?> = if (allBerths) {
                world.network.berths(station.id, candidate.length)
            } else {
                listOf(null)
            }
            for (target in targets) {
                val way = context.pathToStation(world, start.position, station.id, candidate.length, blocked, forbidden, target)
                    ?: continue
                if (way.distance <= 0L) continue
                val there = world.network.placementAfter(start, way)
                val next = passingContinuation(world, there, call, context) ?: continue
                if (next.path.traversals.any { it in forbidden }) continue
                val onward = next.path
                val nextStartEdge = requireNotNull(world.network.edge(next.start.position.traversal.edge)) {
                    "Unknown edge ${next.start.position.traversal.edge}."
                }
                if (next.start.position.offset < nextStartEdge.length && next.start.position.traversal in forbidden) {
                    continue
                }
                val distance = EmptyRunPlatNetwork.sumOrNull(way.distance, onward.distance) ?: continue
                if (limit != null && distance > limit) continue
                if (distance >= bestDistance) continue
                val routed = candidate.withFollow(way)
                if (context.reserving(world, routed, following = false, memo) !is DeadlockDetReserving.Granted) continue
                val standing = candidate.copy(
                    position = there.position,
                    trailEdges = there.trailEdges,
                    movementEdges = emptyList(),
                    movementCursor = 0,
                    movementEnd = way.end,
                    reservation = emptyList(),
                )
                val aside = world.replacing(standing)
                var freed = false
                for (otherId in stuck.keys.sorted()) {
                    if (otherId == candidate.id) continue
                    val request = stuck.getValue(otherId)
                    if (request.departs) {
                        if (context.reservingDeparture(aside, request.candidate, memo) is DeadlockDetReserving.Granted) {
                            freed = true
                        }
                    } else if (
                        context.holder(
                            aside,
                            context.envelopeCover(aside, request.candidate, memo),
                            otherId,
                            context.trackHolders(aside, memo),
                        ) == null
                    ) {
                        freed = true
                    }
                    if (freed) break
                }
                if (!freed) continue
                bestPath = way
                bestDistance = distance
            }
        }
        return bestPath?.let { it to bestDistance }
    }

    // endregion

    // region A spare out of the way

    /** `GameWorld.spareStandingAside(in:memo:)`. */
    fun <M, DM, P, H, B, C, E, T> spareStandingAside(
        world: DeadlockDetWorld,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        if (!world.isTrafficControlEnabled || stuck.isEmpty()) return null
        val dispatch = context.newDispatchMemo()
        for (spare in world.trains) {
            if (!isSpare(world, spare, dispatch, context)) continue
            standingAside(world, spare, standingAsideTargets(world, spare), stuck, memo, context)?.let { return it.train }
        }
        return null
    }

    /** `GameWorld.depotBoundMakingWay(memo:)`. */
    fun <M, DM, P, H, B, C, E, T> depotBoundMakingWay(
        world: DeadlockDetWorld,
        dispatchMemo: DM,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetAsideMove? {
        if (!world.isTrafficControlEnabled || world.blockSections || world.trains.none { it.execution == null }) {
            return null
        }
        val targets = world.stations.map { DeadlockDetAsideTarget(it.id, null) }
        val dirMemo = context.directionsOf(dispatchMemo)
        var waiting: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>? = null
        for (line in world.lines) {
            if (!line.hasRuns || line.depots.isEmpty()) continue
            for (index in context.runDepotEntryCandidates(world, line, dispatchMemo)) {
                val leaving = context.runDepotEntryLeaving(world, line, index, dispatchMemo) ?: continue
                if (context.reservingDeparture(world, leaving, dirMemo) !is DeadlockDetReserving.Held) continue
                if (waiting == null) waiting = routeWaiting(world, dirMemo, context)
                if (waiting.isEmpty()) return null
                standingAside(world, world.trains[index], targets, waiting, dirMemo, context)?.let { return it }
            }
        }
        return null
    }

    private fun <M, DM, P, H, B, C, E, T> routeWaiting(
        world: DeadlockDetWorld,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>> {
        val waiting = LinkedHashMap<Long, DeadlockResStuckEntry<DeadlockDetTrain>>()
        for (train in world.trains) {
            if (train.execution == null) {
                val line = world.assignedLine(train.id)
                if (line != null && line.hasRuns && !context.dueRunHasStarted(world, train, line, memo)) {
                    continue
                }
            }
            waitingRoute(world, train, memo, context)?.let { waiting[train.id] = it }
        }
        return waiting
    }

    private fun <M, DM, P, H, B, C, E, T> standingAside(
        world: DeadlockDetWorld,
        spare: DeadlockDetTrain,
        targets: List<DeadlockDetAsideTarget>,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetAsideMove? {
        val place = spare.placement ?: return null
        val own = context.held(world, spare)
        val waiting = stuck.keys.sorted().filter { id ->
            id != spare.id && context.fouls(world, own, context.routeEnvelopeResources(world, stuck.getValue(id).candidate))
        }
        if (waiting.isEmpty()) return null
        val blocked = context.blockedTrack(world, spare.id, null, context.trackHolders(world, memo))
        val starts = if (world.stationsBesideWholeTrain(spare.id).isEmpty()) {
            listOf(place)
        } else {
            listOf(place, world.network.turnedRound(place))
        }
        var best: DeadlockDetAsideMove? = null
        for (start in starts) {
            for (target in targets) {
                val way = context.pathToStation(
                    world,
                    start.position,
                    target.station,
                    spare.length,
                    blocked,
                    emptySet(),
                    target.berth,
                ) ?: continue
                if (way.distance <= 0L || way.distance >= (best?.distance ?: Long.MAX_VALUE)) continue
                val moving = spare.copy(position = start.position, trailEdges = start.trailEdges).withFollow(way)
                val granted = (context.reserving(world, moving, following = false, memo) as? DeadlockDetReserving.Granted)?.train
                    ?: continue
                val there = world.network.placementAfter(start, way)
                val standing = spare.copy(
                    position = there.position,
                    trailEdges = there.trailEdges,
                    movementEdges = emptyList(),
                    movementCursor = 0,
                    movementEnd = way.end,
                    reservation = emptyList(),
                )
                val aside = world.replacing(standing)
                val frees = waiting.any { id ->
                    val request = stuck.getValue(id)
                    if (!request.departs) {
                        context.holder(
                            aside,
                            context.envelopeCover(aside, request.candidate, memo),
                            id,
                            context.trackHolders(aside, memo),
                        ) == null
                    } else {
                        context.reservingDeparture(aside, request.candidate, memo) is DeadlockDetReserving.Granted
                    }
                }
                if (!frees) continue
                best = DeadlockDetAsideMove(granted, target.station, way.distance)
            }
        }
        return best
    }

    // endregion

    // region Another berth

    /** `GameWorld.berthChange(memo:)`. */
    fun <M, DM, P, H, B, C, E, T> berthChange(
        world: DeadlockDetWorld,
        dispatchMemo: DM,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        if (!world.isTrafficControlEnabled) return null
        val idle = world.trains.filter { it.execution == null && it.position != null }.mapTo(HashSet()) { it.id }
        // Decision 2194: a train standing for the last call of its service is one to look at too.
        if (idle.isEmpty() && world.blockSections && world.trains.none(::standsForLastCall)) return null
        val dirMemo = context.directionsOf(dispatchMemo)
        var spares: Set<Long>? = null
        for (train in world.trains.sortedBy { it.id }) {
            val exec = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            if (train.movementRate <= 0L) continue
            val position = train.position ?: continue
            val auth = context.authority(world, train, dirMemo) ?: continue
            val stop = exec.stop
            val cycle = exec.cycle
            val step = context.travelling(world, train, 1L, dirMemo)
            val stopped = step.position == train.position && step.cursor == train.movementCursor
            val blocking = context.blockedTrack(world, train.id, idle, context.trackHolders(world, dirMemo))
            val blocked = context.blocks(world, blocking, context.envelopeCover(world, train, dirMemo))
            if (stopped) {
                val holders = context.trackHolders(world, dirMemo)
                if (
                    !blocked &&
                    !context.approachesStandingTrain(world, train, context.envelopeCover(world, train, dirMemo), holders) &&
                    !waitsForServiceEnding(world, train, holders, dirMemo, context)
                ) {
                    continue
                }
            } else {
                if (!blocked || context.approachLimit(world, train, auth.left, auth.envelopes, dirMemo) != null) continue
                if (spares == null) {
                    spares = world.trains.filter { it.id in idle && isSpare(world, it, dispatchMemo, context) }
                        .mapTo(HashSet()) { it.id }
                }
                if (spares.isEmpty()) continue
                val spareBlocked = context.blockedTrack(world, train.id, spares, context.trackHolders(world, dirMemo))
                if (!context.blocks(world, spareBlocked, context.envelopeCover(world, train, dirMemo))) continue
            }
            val station = train.timetable[stop].station
            val taken = HashSet<Long>()
            val fallback = HashSet<Long>()
            for (other in world.trains) {
                if (other.id == train.id) continue
                val otherExec = other.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
                if (other.timetable[otherExec.stop].station != station) continue
                val last = other.movementEdges.lastOrNull()
                if (last != null) {
                    val origin = other.timetable.firstOrNull()?.station
                    val here = position.traversal
                    if (
                        world.blockSections && stopped && blocked && !train.isDeadheading &&
                        train.callAfter(stop, cycle) == null &&
                        other.isDeadheading && origin != null && world.station(origin)?.isDepot == true &&
                        comesThrough(other, position) &&
                        world.network.pathAhead(other.position, other.remainingEdges).firstOrNull { it.edge == here.edge } == here &&
                        waitingRoute(world, other, dirMemo, context)?.departs == false &&
                        context.holder(
                            world,
                            context.envelopeCover(world, other, dirMemo),
                            other.id,
                            context.trackHolders(world, dirMemo),
                        ) == train.id
                    ) {
                        fallback.add(last)
                    } else {
                        taken.add(last)
                    }
                } else {
                    other.position?.traversal?.edge?.let { taken.add(it) }
                }
            }
            val forbidden = context.opposingServiceTraversals(world, train, dirMemo)
            val left = world.routeLength(train)
            val limit = EmptyRunPlatNetwork.sumOrNull(left, DETOUR_ALLOWANCE)
            val anySiding = world.station(station)?.isDepot == true
            val slots: List<EmptyRunPlatBerth>? = if (anySiding && context.hasTandemSidings(world, station, train.length)) {
                val tandem = context.tandemBerths(world, station, train)
                if (tandem.empty.isEmpty()) tandem.behind else tandem.empty
            } else {
                null
            }
            var bestTrain: DeadlockDetTrain? = null
            var bestDistance = Long.MAX_VALUE
            var borrowedTrain: DeadlockDetTrain? = null
            var borrowedDistance = Long.MAX_VALUE
            for (berth in slots ?: world.network.berths(station, train.length)) {
                if (berth.traversal.edge in taken) continue
                val yields = berth.traversal.edge in fallback
                if (yields && bestTrain != null) continue
                val shortest = if (yields) borrowedDistance else bestDistance
                val free = context.pathToStation(world, position, station, train.length, blocking, emptySet(), berth) ?: continue
                val allowedForbidden = forbidden - context.terminusTraversals(world, free, station)
                val way = context.pathToStation(world, position, station, train.length, blocking, allowedForbidden, berth)
                    ?: continue
                if (way.distance <= 0L) continue
                if (limit != null && !anySiding && way.distance > limit) continue
                if (way.distance >= shortest) continue
                val candidate = if (stopped) {
                    context.rerouted(world, train, way, stop, cycle)
                } else {
                    diverted(train, way, left, context)
                }
                val granted = (context.reserving(world, candidate, following = true, dirMemo) as? DeadlockDetReserving.Granted)?.train
                    ?: continue
                if (yields) {
                    borrowedTrain = granted
                    borrowedDistance = way.distance
                } else {
                    bestTrain = granted
                    bestDistance = way.distance
                }
            }
            (bestTrain ?: borrowedTrain)?.let { return it }
        }
        return null
    }

    /** `GameWorld.comesThrough(_:_:)`. */
    fun comesThrough(other: DeadlockDetTrain, position: EmptyRunPlatPosition): Boolean {
        val start = other.movementCursor + 1
        if (start >= other.movementEdges.size) return false
        return other.movementEdges.subList(maxOf(0, start), other.movementEdges.size).contains(position.traversal.edge)
    }

    /** `GameWorld.waitsForServiceEnding(_:holders:)`. */
    fun <M, DM, P, H, B, C, E, T> waitsForServiceEnding(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        holders: H,
        memo: M,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): Boolean {
        if (!world.blockSections) return false
        val holding = context.holdingMask(
            world,
            holders,
            context.envelopeCover(world, train, memo),
            except = train.id,
            fouling = false,
        )
        val count = minOf(world.trains.size, holding.size)
        for (i in 0 until count) {
            if (!holding[i]) continue
            if (standsForLastCall(world.trains[i])) return true
        }
        return false
    }

    /** `GameWorld.standsForLastCall(_:)`. */
    private fun standsForLastCall(train: DeadlockDetTrain): Boolean {
        val exec = train.execution as? EmptyRunPlatExecution.WaitingAtStop ?: return false
        return train.callAfter(exec.stop, exec.cycle) == null
    }

    /** `GameWorld.diverted(_:along:left:)`. */
    fun <M, DM, P, H, B, C, E, T> diverted(
        train: DeadlockDetTrain,
        along: EmptyRunPlatPath,
        left: Long,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain {
        val diverted = train.withFollow(along)
        val run = train.times?.run ?: return diverted
        if (left >= Long.MAX_VALUE) return diverted
        val delta = Math.subtractExact(along.distance, left)
        val length = EmptyRunPlatNetwork.sumOrNull(run.length, delta) ?: return diverted
        if (length < 1L || length == run.length) return diverted
        val limits = run.limits.filter { it.end <= length }
        val fitted = ServiceDwellRun(start = run.start, length = length, seconds = run.seconds, limits = limits)
        return if (context.hasCurve(fitted, train.performance)) {
            diverted.copy(times = diverted.times?.copy(run = fitted))
        } else {
            diverted
        }
    }

    // endregion

    // region Turning back short

    /** `GameWorld.shortTurn(of:in:)`. */
    fun <M, DM, P, H, B, C, E, T> shortTurn(
        world: DeadlockDetWorld,
        train: DeadlockDetTrain,
        stuck: Map<Long, DeadlockResStuckEntry<DeadlockDetTrain>>,
        context: DeadlockDetContext<M, DM, P, H, B, C, E, T>,
    ): DeadlockDetTrain? {
        if (!world.isTrafficControlEnabled) return null
        val exec = train.execution as? EmptyRunPlatExecution.WaitingAtStop ?: return null
        val place = train.placement ?: return null
        val stop = exec.stop
        val cycle = exec.cycle
        val station = train.timetable[stop].station
        if (stop <= 0 || station !in world.stationsBesideWholeTrain(train.id)) return null
        val back = ((stop + 1) until train.timetable.size).firstOrNull { train.timetable[it].station == station }
            ?: return null
        if (back >= train.timetable.size - 1) return null
        if (((stop + 1) until back).none { train.timetable[it].reverses }) return null

        val now = world.now
        val updatedTimetable = train.timetable.toMutableList()
        val early = Math.subtractExact(train.timetable[back].arrival.seconds, now.seconds)
        if (train.timetablePeriod == null && early > 0L) {
            for (index in (stop + 1) until updatedTimetable.size) {
                val call = updatedTimetable[index]
                val left = index < back
                updatedTimetable[index] = EmptyRunPlatScheduledStop(
                    station = call.station,
                    arrival = if (left) now else GameTime(Math.subtractExact(call.arrival.seconds, early)),
                    departure = if (left) now else GameTime(Math.subtractExact(call.departure.seconds, early)),
                    reverses = call.reverses,
                )
            }
        }
        val turned = train.withStand(world.network, world.network.turnedRound(place)).copy(
            reservation = emptyList(),
            execution = EmptyRunPlatExecution.WaitingAtStop(back, cycle = cycle),
            times = ServiceDwellTimes(arrival = now, departure = now),
            timetable = updatedTimetable,
        )
        val there = world.replacing(turned)
        val memo = context.newDirectionMemo()
        val leaving = context.leaving(there, turned, back, cycle, memo).train ?: return null
        if (leaving.execution !is EmptyRunPlatExecution.TravellingToStop) return null
        val granted = (context.reservingDeparture(there, leaving, memo) as? DeadlockDetReserving.Granted)?.train
            ?: return null
        val gone = there.replacing(granted)
        val after = context.newDirectionMemo()
        val left = deadlock(gone, after, context)
        if (stuck.keys.none { it != train.id && it !in left }) return null
        return turned
    }

    // endregion
}
