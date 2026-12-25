package io.github.a91453.railwaygame

/*
 * Decision 2153 (Android port of decision 1701, EMPTY-RUN-TURNS-AT-STATION,
 * with interactions from decisions 280, 1725 and 1994): the empty-run turn-back
 * rules of `Sources/GameCore/Railway/EmptyRunTurnBack.swift`, rule for rule,
 * over plain values.
 *
 * When a depot's lead joins the main line from one end only, a train from the
 * far side has no direct empty run into the depot, and a train out of the depot
 * has no direct empty run to that end. The line sends the train in two empty
 * runs: first to a non-depot stop where, turned round, a way leads on, and then
 * from there to its destination.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world; all arithmetic uses exact 64-bit integers. Change iOS first:
 * the tests lock the Swift source.
 */

/** An empty run between two stations (`LineTrip.DeadheadRun`, decisions 172 and 1701). */
internal data class EmptyTurnBackDeadheadRun(
    val from: Long,
    val to: Long,
    val seconds: Long,
    val turnsBack: Boolean = false,
    val onward: Long = 0L,
    val bound: Long? = null,
)

/** A deadhead trip produced by turn-back planning (`LineTrip` for a deadhead run). */
internal data class EmptyTurnBackTrip(
    val turnsFirst: Boolean,
    val start: EmptyRunPlatPosition,
    val deadhead: EmptyTurnBackDeadheadRun?,
) {
    /**
     * Two-stop timetable for a deadhead trip sent out at [sentOutAt], or `null`
     * on overflow (`LineTrip.timetable(calling:sentOutAt:)` for deadhead runs).
     */
    fun deadheadTimetable(sentOutAt: GameTime): List<EmptyRunPlatScheduledStop>? {
        val run = deadhead ?: return null
        val departure = EmptyRunPlatNetwork.sumOrNull(sentOutAt.seconds, EmptyRunTurnBackEngine.TERMINAL_MINIMUM_DWELL) ?: return null
        val arrival = EmptyRunPlatNetwork.sumOrNull(departure, run.seconds) ?: return null
        return listOf(
            EmptyRunPlatScheduledStop(run.from, sentOutAt, GameTime(departure), reverses = turnsFirst),
            EmptyRunPlatScheduledStop(run.to, GameTime(arrival), GameTime(arrival), reverses = run.turnsBack),
        )
    }
}

/** A line snapshot as read by empty-run turn-back rules (`ServiceLine`). */
internal data class EmptyTurnBackLine(
    val id: Long,
    val stops: List<Long>,
    val depots: List<Long> = emptyList(),
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val hasRuns: Boolean = false,
) {
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOfService(service: Int): List<Long> = if (service == 0) trains else patternTrains[service - 1]
}

/** A train snapshot as read by empty-run turn-back rules (`Train`). */
internal data class EmptyTurnBackTrain(
    val id: Long,
    val length: Long = 0L,
    val position: EmptyRunPlatPosition? = null,
    val trailEdges: List<Long> = emptyList(),
    val movementRate: Long = 0L,
    val movementEdges: List<Long> = emptyList(),
    val movementCursor: Int = 0,
    val movementEnd: Long? = null,
    val timetable: List<EmptyRunPlatScheduledStop> = emptyList(),
    val execution: EmptyRunPlatExecution? = null,
    val isDeadheading: Boolean = false,
) {
    val placement: EmptyRunPlatPlacement?
        get() = position?.let { EmptyRunPlatPlacement(it, trailEdges, length) }

    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)
}

/** World snapshot read by empty-run turn-back rules. */
internal data class EmptyTurnBackWorld(
    val network: EmptyRunPlatNetwork,
    /** Station ID -> `isDepot`; missing stations are absent (`station(id:) == nil`). */
    val stationIsDepot: Map<Long, Boolean>,
    val lines: List<EmptyTurnBackLine>,
    val trains: List<EmptyTurnBackTrain>,
    val now: GameTime,
    val isTrafficControlEnabled: Boolean,
) {
    private val trainIndicesById: Map<Long, Int> by lazy {
        val map = HashMap<Long, Int>(trains.size)
        for (i in trains.indices) map.putIfAbsent(trains[i].id, i)
        map
    }

    fun trainIndexFast(id: Long): Int? = trainIndicesById[id]

    fun trainById(id: Long): EmptyTurnBackTrain? = trainIndexFast(id)?.let { trains[it] }
}

/** Result of [EmptyRunTurnBackEngine.turnBackDepotEntry]. */
internal data class EmptyTurnBackDepotEntry(
    val trip: EmptyTurnBackTrip,
    val leaving: EmptyTurnBackTrain?,
)

/** Result of [EmptyRunTurnBackEngine.turnBackPullOut]. */
internal data class EmptyTurnBackPullOut(
    val index: Int,
    val trip: EmptyTurnBackTrip,
)

/** Mutable per-step cache mirroring `TrainLineIndex` for turn-back queries. */
internal class EmptyTurnBackMemo {
    private var cachedLines: List<EmptyTurnBackLine>? = null
    private val trainLineIndices: MutableMap<Long, Int> = HashMap()

    fun assignedLineIndex(trainId: Long, lines: List<EmptyTurnBackLine>): Int? {
        if (cachedLines != lines) {
            trainLineIndices.clear()
            val firstById = HashMap<Long, Int>()
            for ((index, line) in lines.withIndex()) {
                val found = firstById.getOrPut(line.id) { index }
                for (service in 0 until line.serviceCount) {
                    for (t in line.trainsOfService(service)) {
                        trainLineIndices.putIfAbsent(t, found)
                    }
                }
            }
            cachedLines = lines
        }
        return trainLineIndices[trainId]
    }
}

/** World-derived routing, performance, depot-yard and timetable callbacks for [EmptyRunTurnBackEngine]. */
internal interface EmptyTurnBackContext {
    fun path(
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        eligible: Set<EmptyRunPlatBerth>?,
        keepingLeft: Boolean,
        memo: EmptyTurnBackMemo,
    ): EmptyRunPlatPath?

    fun plannedSeconds(from: EmptyRunPlatPlacement, along: EmptyRunPlatPath, line: EmptyTurnBackLine): Long?

    fun freeEndBerths(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo): List<EmptyRunPlatBerth>

    fun firstDeparture(train: EmptyTurnBackTrain, trip: EmptyTurnBackTrip, stops: List<Long>): EmptyTurnBackTrain?

    /** Non-null iff `depotYard(station, length: train.length)` exists: returns `yardSidingsLeft` (decision 1994). */
    fun yardSidingsLeft(station: Long, train: EmptyTurnBackTrain, memo: EmptyTurnBackMemo): Int? = null

    /** Non-null iff `hasTandemSidings(station, length: train.length)` is true: returns `tandemBerths.left` (decision 1725). */
    fun tandemSidingsLeft(station: Long, train: EmptyTurnBackTrain): Int? = null

    fun emptyRun(line: EmptyTurnBackLine, train: EmptyTurnBackTrain, to: List<Long>, memo: EmptyTurnBackMemo): EmptyTurnBackTrip?

    /** Whether [train] stands on an inside siding of [depot] (`standsInside(_:depot:paths:)`, decision 1994). */
    fun standsInside(train: EmptyTurnBackTrain, depot: Long, memo: EmptyTurnBackMemo): Boolean = false

    /** Whether [train] is boxed in on its siding when leaving [turned] (`isBoxedIn(_:at:turned:)`, decision 1725). */
    fun isBoxedIn(train: EmptyTurnBackTrain, depot: Long, turned: Boolean): Boolean = false

    fun pendingRunStarts(line: EmptyTurnBackLine, station: Long, memo: EmptyTurnBackMemo): List<Long> = emptyList()

    fun runTrainsReady(line: EmptyTurnBackLine, station: Long, memo: EmptyTurnBackMemo): List<Long> = emptyList()
}

/** The empty-run turn-back rules of decision 1701 (`EmptyRunTurnBack.swift`). */
internal object EmptyRunTurnBackEngine {
    /** Terminal minimum dwell in seconds (`ServiceDwell.terminalMinimum`). */
    const val TERMINAL_MINIMUM_DWELL: Long = 42L

    /** Earliest run dispatch lead before first departure (`LineRun.earliestDispatch`: 5 minutes). */
    const val EARLIEST_DISPATCH: Long = 5L * GameTime.SECONDS_PER_MINUTE

    /** Run-depot lookahead horizon (`GameWorld.runDepotLookahead`: 2 hours). */
    const val RUN_DEPOT_LOOKAHEAD: Long = 2L * GameTime.SECONDS_PER_HOUR

    // region The run

    /**
     * Berths of [station] where a train [length] long, turned round where it
     * stands, has a way to at least one of [targets]
     * (`GameWorld.turnBackBerths(at:for:length:paths:)`).
     */
    fun turnBackBerths(
        world: EmptyTurnBackWorld,
        station: Long,
        targets: List<Long>,
        length: Long,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): Set<EmptyRunPlatBerth> {
        val found = HashSet<EmptyRunPlatBerth>()
        for (berth in world.network.berths(station, length)) {
            val turned = world.network.turnedRound(
                EmptyRunPlatPlacement(EmptyRunPlatPosition(berth.traversal, berth.offset), emptyList(), length),
            )
            if (targets.any { context.path(turned.position, it, length, eligible = null, keepingLeft = false, memo = memo) != null }) {
                found.add(berth)
            }
        }
        return found
    }

    /**
     * Fastest empty run that takes [train] to a non-depot stop of [line] where
     * it turns back for one of [targets] (`GameWorld.turnBackRun(of:for:to:paths:)`).
     */
    fun turnBackRun(
        world: EmptyTurnBackWorld,
        line: EmptyTurnBackLine,
        train: EmptyTurnBackTrain,
        targets: List<Long>,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): EmptyTurnBackTrip? {
        val placement = train.placement ?: return null
        val here = world.network.stationsStoppedAt(train.position, train.remainingEdges, train.movementEnd).firstOrNull() ?: return null
        if (targets.isEmpty()) return null
        var bestTotal = Long.MAX_VALUE
        var bestSeconds = 0L
        var bestTurns = false
        var bestAt = 0L
        var bestBound = 0L
        var hasBest = false
        val seen = HashSet<Long>()
        for (stop in line.stops) {
            if (!seen.add(stop)) continue
            if (stop == here || stop in targets || world.stationIsDepot[stop] != false) continue
            for (target in targets) {
                val eligible = turnBackBerths(world, stop, listOf(target), train.length, memo, context)
                if (eligible.isEmpty()) continue
                for (turns in booleanArrayOf(false, true)) {
                    val from = if (turns) world.network.turnedRound(placement) else placement
                    val first = context.path(from.position, stop, train.length, eligible = eligible, keepingLeft = true, memo = memo) ?: continue
                    if (first.distance <= 0L) continue
                    val seconds = context.plannedSeconds(from, first, line) ?: continue
                    val there = world.network.turnedRound(world.network.placementAfter(from, first))
                    val second = context.path(there.position, target, train.length, eligible = null, keepingLeft = false, memo = memo) ?: continue
                    var onward = TERMINAL_MINIMUM_DWELL
                    if (second.distance > 0L) {
                        val least = context.plannedSeconds(there, second, line) ?: continue
                        onward = Math.addExact(onward, least)
                    }
                    val total = Math.addExact(seconds, onward)
                    if (!hasBest || total < bestTotal) {
                        hasBest = true
                        bestTotal = total
                        bestSeconds = seconds
                        bestTurns = turns
                        bestAt = stop
                        bestBound = target
                    }
                }
            }
        }
        if (!hasBest) return null
        return EmptyTurnBackTrip(
            turnsFirst = bestTurns,
            start = placement.position,
            deadhead = EmptyTurnBackDeadheadRun(
                from = here,
                to = bestAt,
                seconds = bestSeconds,
                turnsBack = true,
                onward = bestTotal - bestSeconds,
                bound = bestBound,
            ),
        )
    }

    /** Whether [train]'s timetable is a two-stop run turning back at its end (`GameWorld.turnsBack(_:)`). */
    fun turnsBack(train: EmptyTurnBackTrain): Boolean =
        train.timetable.size == 2 && train.timetable[1].reverses

    /** Depot inside whose yard [train] runs, or `null` (`GameWorld.yard(ofRun:)`, decision 1994). */
    fun yardOfRun(world: EmptyTurnBackWorld, train: EmptyTurnBackTrain): Long? {
        if (train.timetable.size != 2) return null
        val first = train.timetable[0].station
        if (first != train.timetable[1].station || world.stationIsDepot[first] != true) return null
        return first
    }

    /** Whether [train] stands without a service at one of [line]'s depots (`GameWorld.isInDepot(_:of:)`). */
    fun isInDepot(world: EmptyTurnBackWorld, train: EmptyTurnBackTrain, line: EmptyTurnBackLine): Boolean {
        if (line.depots.isEmpty() || train.execution != null) return false
        return line.depots.any { world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, it) }
    }

    /**
     * Whether [train] of [line] is on its way to turn back, or stands without a
     * service where it did, having come from a depot ([outOfDepot]) or a stop
     * (`GameWorld.isTurningBack(_:of:outOfDepot:)`).
     */
    fun isTurningBack(world: EmptyTurnBackWorld, train: EmptyTurnBackTrain, line: EmptyTurnBackLine, outOfDepot: Boolean): Boolean {
        if (!turnsBack(train)) return false
        if ((world.stationIsDepot[train.timetable[0].station] == true) != outOfDepot) return false
        if (yardOfRun(world, train) != null) return false
        if (train.execution != null) return train.isDeadheading
        return world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, train.timetable[1].station) &&
            !isInDepot(world, train, line)
    }

    /**
     * Berths at [call] that [train], leaving [stop] from [start] on a turn-back
     * empty run, keeps to (`GameWorld.turnBackBerths(of:leaving:to:from:memo:)`).
     */
    fun turnBackBerths(
        world: EmptyTurnBackWorld,
        train: EmptyTurnBackTrain,
        leavingStop: Int,
        toCall: Long,
        fromStart: EmptyRunPlatPosition,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): Set<EmptyRunPlatBerth>? {
        if (!train.isDeadheading || leavingStop != 0 || !turnsBack(train) || world.stationIsDepot[toCall] != false) return null
        val index = memo.assignedLineIndex(train.id, world.lines) ?: return null
        val line = world.lines[index]
        if (!line.hasRuns || line.depots.isEmpty()) return null
        val targets = ArrayList<Long>()
        if (world.stationIsDepot[train.timetable[0].station] == true) {
            for (at in line.stops.indices) {
                if (line.stops[at] != toCall) continue
                for (next in intArrayOf(at - 1, at + 1)) {
                    if (next in line.stops.indices && line.stops[next] !in targets && line.stops[next] != toCall) {
                        if (context.path(fromStart, line.stops[next], train.length, eligible = null, keepingLeft = false, memo = memo) == null) {
                            targets.add(line.stops[next])
                        }
                    }
                }
            }
        } else {
            targets.addAll(line.depots)
        }
        val berths = turnBackBerths(world, toCall, targets, train.length, memo, context)
        return berths.ifEmpty { null }
    }

    // endregion

    // region Into a depot

    /**
     * Number of trains of [line] other than [besides] turning back
     * (`GameWorld.trainsTurningBack(of:besides:outOfDepot:)`).
     */
    fun trainsTurningBack(world: EmptyTurnBackWorld, line: EmptyTurnBackLine, besides: EmptyTurnBackTrain, outOfDepot: Boolean): Int =
        line.trains.count { id ->
            if (id == besides.id) return@count false
            val other = world.trainById(id) ?: return@count false
            isTurningBack(world, other, line, outOfDepot)
        }

    /**
     * Turn-back depot entry trip for `world.trains[index]` and its leaving
     * train snapshot (`GameWorld.turnBackDepotEntry(of:index:memo:)`).
     */
    fun turnBackDepotEntry(
        world: EmptyTurnBackWorld,
        line: EmptyTurnBackLine,
        index: Int,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): EmptyTurnBackDepotEntry? {
        val train = world.trains[index]
        val before = trainsTurningBack(world, line, train, outOfDepot = false)
        val depots = line.depots.filter { depotSidingsLeft(world, it, train, memo, context) > before }
        val trip = turnBackRun(world, line, train, depots, memo, context) ?: return null
        val run = trip.deadhead ?: return null
        val bound = run.bound ?: return null
        if (world.isTrafficControlEnabled) {
            val eligible = turnBackBerths(world, run.to, listOf(bound), train.length, memo, context)
            val free = context.freeEndBerths(run.to, train, memo)
                .filter { it in eligible }
                .map { it.traversal.edge }
                .toSet()
            val coming = line.trains.count { id ->
                if (id == train.id) return@count false
                val other = world.trainById(id) ?: return@count false
                other.execution != null && other.isDeadheading && turnsBack(other) && other.timetable[1].station == run.to
            }
            if (free.size <= coming) return null
        }
        return EmptyTurnBackDepotEntry(trip, context.firstDeparture(train, trip, line.stops))
    }

    /**
     * Free sidings of depot [station] for [train] beyond trains already bound
     * there (`GameWorld.depotSidingsLeft(_:for:paths:)`, decisions 280, 1701,
     * 1725 and 1994).
     */
    fun depotSidingsLeft(
        world: EmptyTurnBackWorld,
        station: Long,
        train: EmptyTurnBackTrain,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): Int {
        context.yardSidingsLeft(station, train, memo)?.let { return it }
        context.tandemSidingsLeft(station, train)?.let { return it }
        val sidings = world.network.berths(station, train.length).map { it.traversal.edge }.toSet()
        val taken = HashSet<Long>()
        var coming = 0
        for (other in world.trains) {
            if (other.id == train.id) continue
            val head = other.position?.traversal?.edge
            if (head != null && head in sidings) {
                taken.add(head)
            } else if (other.execution != null && other.timetable.lastOrNull()?.station == station) {
                coming += 1
            }
        }
        return (sidings - taken).size - coming
    }

    // endregion

    // region Out of a depot

    /**
     * Train of [line] to send towards [station] when no direct pull-out exists:
     * either a train already turned back out of a depot, or the first unboxed,
     * non-inside train in the depot with shortest turn-back way
     * (`GameWorld.turnBackPullOut(of:to:soon:ready:memo:)`).
     */
    fun turnBackPullOut(
        world: EmptyTurnBackWorld,
        line: EmptyTurnBackLine,
        station: Long,
        soon: List<Long>,
        ready: List<Long>,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): EmptyTurnBackPullOut? {
        var turning = 0
        for (id in line.trains) {
            val index = world.trainIndexFast(id) ?: continue
            val train = world.trains[index]
            if (!isTurningBack(world, train, line, outOfDepot = true)) continue
            turning += 1
            if (train.execution != null || train.movementRate <= 0L ||
                world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, station)
            ) {
                continue
            }
            val trip = context.emptyRun(line, train, listOf(station), memo) ?: continue
            return EmptyTurnBackPullOut(index, trip)
        }
        val combinedReady = (ready + List(turning) { world.now.seconds }).sorted()
        if (runsWithoutTrains(soon, combinedReady) <= 0) return null
        var bestIndex = -1
        var bestTrip: EmptyTurnBackTrip? = null
        var bestSeconds = Long.MAX_VALUE
        for (depot in line.depots) {
            var firstIndex = -1
            var firstTrip: EmptyTurnBackTrip? = null
            for (id in line.trains) {
                val index = world.trainIndexFast(id) ?: continue
                val train = world.trains[index]
                if (train.execution != null || train.movementRate <= 0L ||
                    !world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, depot) ||
                    context.standsInside(train, depot, memo)
                ) {
                    continue
                }
                val trip = turnBackRun(world, line, train, listOf(station), memo, context) ?: break
                if (context.isBoxedIn(train, depot, trip.turnsFirst)) continue
                firstIndex = index
                firstTrip = trip
                break
            }
            val trip = firstTrip ?: continue
            val run = trip.deadhead ?: continue
            val total = Math.addExact(run.seconds, run.onward)
            if (bestTrip == null || total < bestSeconds) {
                bestIndex = firstIndex
                bestTrip = trip
                bestSeconds = total
            }
        }
        return bestTrip?.let { EmptyTurnBackPullOut(bestIndex, it) }
    }

    /**
     * Lead times in seconds of turn-back pull-outs [line] may send towards
     * [station] (`GameWorld.turnBackLeads(of:to:memo:)`).
     */
    fun turnBackLeads(
        world: EmptyTurnBackWorld,
        line: EmptyTurnBackLine,
        station: Long,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): List<Long> {
        val leads = ArrayList<Long>()
        val depots = LinkedHashSet(line.depots)
        for (id in line.trains) {
            val index = world.trainIndexFast(id) ?: continue
            val train = world.trains[index]
            if (train.execution != null || train.movementRate <= 0L) continue
            var run: EmptyTurnBackDeadheadRun? = null
            if (isTurningBack(world, train, line, outOfDepot = true) &&
                !world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, station)
            ) {
                run = context.emptyRun(line, train, listOf(station), memo)?.deadhead
            } else {
                val depot = depots.firstOrNull { world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, it) }
                if (depot != null && !context.standsInside(train, depot, memo)) {
                    val trip = turnBackRun(world, line, train, listOf(station), memo, context)
                    if (trip != null && context.isBoxedIn(train, depot, trip.turnsFirst)) continue
                    depots.remove(depot)
                    run = trip?.deadhead
                }
            }
            if (run != null) {
                leads.add(Math.multiplyExact(lead(run), GameTime.SECONDS_PER_MINUTE))
            }
        }
        return leads
    }

    /**
     * Whether `world.trains[index]`, standing where it turned back out of a
     * depot, is still wanted by a run within [RUN_DEPOT_LOOKAHEAD]
     * (`GameWorld.turnedBackForARun(of:index:memo:)`).
     */
    fun turnedBackForARun(
        world: EmptyTurnBackWorld,
        line: EmptyTurnBackLine,
        index: Int,
        memo: EmptyTurnBackMemo,
        context: EmptyTurnBackContext,
    ): Boolean {
        val train = world.trains[index]
        if (train.execution != null || !isTurningBack(world, train, line, outOfDepot = true)) return false
        val now = world.now.seconds
        val seen = HashSet<Long>()
        for (station in line.stops) {
            if (!seen.add(station) || world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, station)) continue
            val soon = context.pendingRunStarts(line, station, memo).filter { it - EARLIEST_DISPATCH - RUN_DEPOT_LOOKAHEAD <= now }
            if (soon.isEmpty()) continue
            if (runsWithoutTrains(soon, context.runTrainsReady(line, station, memo)) <= 0) continue
            if (context.emptyRun(line, train, listOf(station), memo) == null) continue
            return true
        }
        return false
    }

    /** Whole minutes before its trip a depot empty run leaves (`GameWorld.lead(of:)`, decisions 209 and 1701). */
    fun lead(run: EmptyTurnBackDeadheadRun): Long {
        val seconds = Math.addExact(Math.addExact(TERMINAL_MINIMUM_DWELL, run.seconds), run.onward)
        val extra = if (seconds % GameTime.SECONDS_PER_MINUTE == 0L) 0L else 1L
        return Math.addExact(seconds / GameTime.SECONDS_PER_MINUTE + extra, 1L)
    }

    /** Number of runs in [starts] left without a train from sorted [ready] (`GameWorld.runsWithoutTrains(_:ready:)`). */
    fun runsWithoutTrains(starts: List<Long>, ready: List<Long>): Int {
        var next = 0
        var missing = 0
        for (start in starts.sorted()) {
            if (next < ready.size && ready[next] <= start) {
                next += 1
            } else {
                missing += 1
            }
        }
        return missing
    }

    // endregion
}
