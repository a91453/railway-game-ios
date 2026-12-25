package io.github.a91453.railwaygame

/*
 * Decision 2159 (TestFlight 60.1, "assigned trains never leave"): why a train
 * assigned to a line waits instead of being sent out. A 1:1 port of GameCore's
 * `Railway/LineDispatchHold.swift`.
 *
 * Pure values, whole numbers only: GameCore stays the one authority; nothing in
 * the app reads this yet. Dispatch-trip planning, due timing, and traffic-control
 * route reservation are supplied via [LineDispHoldOracle], while stream lookup,
 * depot standing/pulling-in, running-train counting, and hold precedence run
 * directly here. Change iOS first: the tests lock the Swift source.
 */

/** Why a train assigned to a line waits instead of being sent out (`LineDispatchHold`). */
internal sealed interface LineDispHoldReason {
    /** Not on the track: the line can only send out a placed train. */
    data class NotPlaced(val firstStop: Long) : LineDispHoldReason

    /** Stopped by the player (its rate is 0). */
    data object Stopped : LineDispHoldReason

    /** Not stopped at its service's first call, and flexible dispatch is off. */
    data class AwayFromFirstStop(val firstStop: Long) : LineDispHoldReason

    /** Where it stands, it cannot drive the whole round trip. */
    data class NoRoundTrip(val firstStop: Long) : LineDispHoldReason

    /** Its service already runs as many trains as it plans to now. */
    data class ServiceFull(val running: Int, val planned: Int) : LineDispHoldReason

    /** Under traffic control, the route of its first departure is taken. */
    data object RouteHeld : LineDispHoldReason
}

/** A service pattern of a line (`LinePattern`). */
internal data class LineDispHoldPattern(
    val calls: List<Int>,
    val trains: List<Long> = emptyList(),
)

/** One stream of trains on a line (`DispatchStream`). */
internal data class LineDispHoldStream(
    val service: Int,
    val direction: EmptyRunPlatRingDirection? = null,
)

/** What `LineDispatchHoldEngine` reads of a service line (`ServiceLine`). */
internal data class LineDispHoldLine(
    val id: Long,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patterns: List<LineDispHoldPattern> = emptyList(),
    val depots: List<Long> = emptyList(),
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
) {
    val serviceCount: Int get() = 1 + patterns.size

    val assignedTrains: List<Long>
        get() = (trains + patterns.flatMap { it.trains }).sorted()

    fun callsOfService(service: Int): List<Int> =
        if (service == 0) stops.indices.toList() else patterns[service - 1].calls

    fun trainsOfService(service: Int): List<Long> =
        if (service == 0) trains else patterns[service - 1].trains

    fun ringTrains(direction: EmptyRunPlatRingDirection): List<Long> =
        trains.indices
            .filter { index -> (index % 2 == 0) == (direction == EmptyRunPlatRingDirection.INNER) }
            .map { trains[it] }

    val dispatchStreams: List<LineDispHoldStream>
        get() = if (isRing) {
            listOf(
                LineDispHoldStream(0, EmptyRunPlatRingDirection.INNER),
                LineDispHoldStream(0, EmptyRunPlatRingDirection.OUTER),
            )
        } else {
            (0 until serviceCount).map { LineDispHoldStream(it, null) }
        }

    fun trainsOf(stream: LineDispHoldStream): List<Long> =
        stream.direction?.let(::ringTrains) ?: trainsOfService(stream.service)

    fun dispatchStream(ofTrainId: Long): LineDispHoldStream? =
        dispatchStreams.firstOrNull { ofTrainId in trainsOf(it) }
}

/** What `LineDispatchHoldEngine` reads of a train (`Train`). */
internal data class LineDispHoldTrain(
    val id: Long,
    val isPlaced: Boolean,
    val hasExecution: Boolean,
    val movementRate: Long,
    val isDeadheading: Boolean = false,
    val timetableLastStation: Long? = null,
    val stoppedAtStations: Set<Long> = emptySet(),
)

/** What `LineDispatchHoldEngine` reads of a world. */
internal data class LineDispHoldWorld(
    val nowSeconds: Long,
    val trains: List<LineDispHoldTrain>,
    val lines: List<LineDispHoldLine>,
    val flexDispatch: Boolean = false,
    val isTrafficControlEnabled: Boolean = false,
) {
    fun train(id: Long): LineDispHoldTrain? = trains.firstOrNull { it.id == id }
}

/** Planned service counts at `now` (`plannedService(of:_:at:memo:)`). */
internal data class LineDispHoldPlannedService(
    val trains: Int,
    val headway: Long,
)

/** Ready round trip summary (`LineTrip`). */
internal data class LineDispHoldTrip(
    val hasDeadhead: Boolean = false,
    val fromLastCall: Boolean = false,
)

/** Dispatch planning & reservation callbacks matching `WorldDispatch` and `RouteNeeds`. */
internal interface LineDispHoldOracle {
    fun readyTrip(world: LineDispHoldWorld, train: LineDispHoldTrain, line: LineDispHoldLine, service: Int): LineDispHoldTrip?

    fun plannedService(world: LineDispHoldWorld, line: LineDispHoldLine, service: Int): LineDispHoldPlannedService?

    /**
     * Whether a headway slot is due now (`due <= now` or `deadhead == true` or no prior dispatch);
     * combined by [LineDispatchHoldEngine.isDispatchDue] with `runningTrains < room`.
     */
    fun isHeadwaySlotDue(
        world: LineDispHoldWorld,
        line: LineDispHoldLine,
        stream: LineDispHoldStream,
        planned: LineDispHoldPlannedService,
        deadhead: Boolean,
        fromLastCall: Boolean,
    ): Boolean

    fun isFirstDepartureRouteHeld(
        world: LineDispHoldWorld,
        train: LineDispHoldTrain,
        line: LineDispHoldLine,
        trip: LineDispHoldTrip,
    ): Boolean
}

/** Rules of `Railway/LineDispatchHold.swift`. */
internal object LineDispatchHoldEngine {
    /** Whether [train], without a service, stands at one of [line]'s depots (`GameWorld.isInDepot(_:of:)`). */
    fun isInDepot(train: LineDispHoldTrain, line: LineDispHoldLine): Boolean =
        line.depots.isNotEmpty() && !train.hasExecution && line.depots.any { it in train.stoppedAtStations }

    /** Whether [train] runs empty to one of [line]'s depots (`GameWorld.isPullingIn(_:of:)`). */
    fun isPullingIn(train: LineDispHoldTrain, line: LineDispHoldLine): Boolean {
        if (line.depots.isEmpty() || !train.isDeadheading) return false
        val end = train.timetableLastStation ?: return false
        return end in line.depots
    }

    /** The trains of [line]'s [stream] running a service other than pulling into a depot (`GameWorld.runningTrains(of:_:)`). */
    fun runningTrains(world: LineDispHoldWorld, line: LineDispHoldLine, stream: LineDispHoldStream): Int =
        line.trainsOf(stream).toSet().count { id ->
            val train = world.train(id) ?: return@count false
            train.hasExecution && !isPullingIn(train, line)
        }

    /** Whether [line]'s [stream] can send a train out now (`GameWorld.isDispatchDue(...)`). */
    fun isDispatchDue(
        world: LineDispHoldWorld,
        line: LineDispHoldLine,
        stream: LineDispHoldStream,
        deadhead: Boolean,
        fromLastCall: Boolean,
        oracle: LineDispHoldOracle,
    ): Boolean {
        if (world.nowSeconds < 0L || line.hasRuns) return false
        val planned = oracle.plannedService(world, line, stream.service) ?: return false
        if (!oracle.isHeadwaySlotDue(world, line, stream, planned, deadhead, fromLastCall)) return false
        val room = if (stream.direction == null) planned.trains else planned.trains / 2
        return runningTrains(world, line, stream) < room
    }

    /**
     * Why train [trainId], assigned to a line and without a service, is not sent out now,
     * or `null` when nothing holds it beyond the next headway slot, or when it is not a
     * line's waiting train, its line runs to timed runs, it stands in its line's depot,
     * or the line's window is closed or service cannot be planned (`GameWorld.lineDispatchHold(of:)`).
     */
    fun lineDispatchHold(
        world: LineDispHoldWorld,
        trainId: Long,
        oracle: LineDispHoldOracle,
    ): LineDispHoldReason? {
        val train = world.train(trainId) ?: return null
        if (train.hasExecution) return null
        val line = world.lines.firstOrNull { trainId in it.assignedTrains } ?: return null
        if (line.hasRuns) return null
        val stream = line.dispatchStream(trainId) ?: return null
        val firstStop = line.stops[line.callsOfService(stream.service)[0]]
        if (!train.isPlaced) return LineDispHoldReason.NotPlaced(firstStop = firstStop)
        if (train.movementRate <= 0L) return LineDispHoldReason.Stopped
        if (isInDepot(train, line)) return null
        val trip = oracle.readyTrip(world, train, line, stream.service)
            ?: return if (!world.flexDispatch && firstStop !in train.stoppedAtStations) {
                LineDispHoldReason.AwayFromFirstStop(firstStop = firstStop)
            } else {
                LineDispHoldReason.NoRoundTrip(firstStop = firstStop)
            }
        if (!isDispatchDue(world, line, stream, deadhead = trip.hasDeadhead, fromLastCall = trip.fromLastCall, oracle = oracle)) {
            val planned = oracle.plannedService(world, line, stream.service) ?: return null
            val room = if (stream.direction == null) planned.trains else planned.trains / 2
            val running = runningTrains(world, line, stream)
            return if (running >= room) {
                LineDispHoldReason.ServiceFull(running = running, planned = planned.trains)
            } else {
                null
            }
        }
        if (world.isTrafficControlEnabled && oracle.isFirstDepartureRouteHeld(world, train, line, trip)) {
            return LineDispHoldReason.RouteHeld
        }
        return null
    }
}
