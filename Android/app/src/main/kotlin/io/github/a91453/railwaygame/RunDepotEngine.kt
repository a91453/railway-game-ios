package io.github.a91453.railwaygame

/*
 * Decision 2191 (Android 1:1 port of ARCHITECTURE decisions 221, 228, 280, 290,
 * 296, 297, 302, 535, 547, 556, 609, 808, 816, 954, 1071, 1125, 1157, 1163,
 * 1199, 1270, 1286, 1306, 1398, 1701, 1725, 1821, 1880, 1911 and 1994):
 * `Sources/GameCore/Railway/RunDepot.swift`, rule for rule, over plain values.
 *
 * A line with runs sends a train out at a run's times from where it stands, so
 * its depots work by its runs: a train waiting where no run of its line leaves
 * for a while runs empty into the depot it reaches soonest, and a train runs
 * empty out of the depot nearest a stop in time for a run that would find none
 * there.
 *
 * What other Swift files answer comes through [DepotEngine.Context]. GameCore
 * stays the only authority for a running game. Nothing here changes a world;
 * whole numbers only. Where Swift traps on overflow this throws
 * [ArithmeticException]. Change iOS first: the tests lock the Swift source.
 */

/** Depots of lines with runs (`RunDepot.swift`). */
internal object RunDepotEngine {
    /** How far ahead a line looks for a run a waiting train could take: two hours (`runDepotLookahead`). */
    const val RUN_DEPOT_LOOKAHEAD: Long = 2L * GameTime.SECONDS_PER_HOUR

    /** Decision 609: how far ahead, under traffic control, it looks to tell a waiting train one too many: an hour (`runDepotSurplusLookahead`). */
    const val RUN_DEPOT_SURPLUS_LOOKAHEAD: Long = GameTime.SECONDS_PER_HOUR

    /** Decision 954: how far an end must be from its nearest depot to keep trains overnight: 20 minutes (`dawnKeepDepotRun`). */
    const val DAWN_KEEP_DEPOT_RUN: Long = 20L * GameTime.SECONDS_PER_MINUTE

    /** Decision 1125: the least lead, in minutes, of the empty run into a depot that is far (`farDepotLead`). */
    const val FAR_DEPOT_LEAD: Long = 8L

    /** Decision 1071: how long before a follower is due a pull-out's run must leave not to hold it (`pullOutClearsFollower`). */
    const val PULL_OUT_CLEARS_FOLLOWER: Long = 10L * GameTime.SECONDS_PER_MINUTE

    /** `LineRun.earliestDispatch`, in seconds. */
    const val EARLIEST_DISPATCH: Long = EmptyRunTurnBackEngine.EARLIEST_DISPATCH

    /** `LineRun.latestDispatch`, in seconds. */
    const val LATEST_DISPATCH: Long = EmptyRunPlatLineRun.LATEST_DISPATCH

    /** `GameWorld.approachReach`, in world units. */
    const val APPROACH_REACH: Long = ApproachLockingEngine.APPROACH_REACH

    /** A train, by its place among the world's, its line and the empty run to send it on. */
    data class LineMove(val index: Int, val line: DepotEngine.Line, val trip: EmptyTurnBackTrip)

    // region Runs and the trains for them

    /** Decision 609: whether [station] tells a waiting train one too many by the runs of the next hour (`countsSurplus(on:at:way:blockSections:)`). */
    fun countsSurplus(line: DepotEngine.Line, station: Long, way: EmptyRunPlatRingDirection?, blockSections: Boolean): Boolean {
        if (way != null) return line.isRing
        return !blockSections || (station != line.stops.firstOrNull() && station != line.stops.lastOrNull())
    }

    /**
     * The first departures, in seconds, of [line]'s runs that leave from
     * [station], have not sent a train out on their day and may still, found by
     * going through every run (`pendingRunStarts(of:from:way:)`).
     */
    fun pendingRunStarts(world: DepotEngine.World, line: DepotEngine.Line, station: Long, way: EmptyRunPlatRingDirection? = null): List<Long> {
        val starts = ArrayList<Long>()
        for ((index, run) in line.runs.withIndex()) {
            if (line.stops[run.from] != station || (way != null && run.way != way) || !line.sends(run)) continue
            addStarts(starts, world, line, index, run.lastSecond)
        }
        return starts
    }

    /** The same from the index of the line's runs, kept in [memo] (`pendingRunStarts(of:from:way:paths:)`, decision 1306). */
    fun pendingRunStarts(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        memo: DepotEngine.Memo,
    ): List<Long> {
        val stop = line.stops.indexOf(station)
        if (stop < 0) return emptyList()
        if (line.stops.lastIndexOf(station) != stop) return pendingRunStarts(world, line, station, way)
        val index = memo.runIndex(line)
        val starts = ArrayList<Long>()
        for (place in line.service.runsLeaving(stop, index)) {
            val run = line.runs[place]
            if ((way != null && run.way != way) || !line.sends(run)) continue
            addStarts(starts, world, line, place, index.lastSeconds[place])
        }
        return starts
    }

    private fun addStarts(starts: MutableList<Long>, world: DepotEngine.World, line: DepotEngine.Line, place: Int, lastSecond: Long?) {
        val now = world.now.seconds
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        val run = line.runs[place]
        for (day in today - 2L..today + 1L) {
            if (day < 0L || !run.runsOnDay(day) || line.lastRunDay(place) >= day || !EmptyRunPlatLineRun.fits(lastSecond, day)) continue
            val start = run.startOnDay(day)
            if (Math.addExact(start, LATEST_DISPATCH) >= now) starts += start
        }
    }

    /** Decision 535: the ways round a stop's trains and runs are counted by: both on a ring, one, `null`, elsewhere (`runWays(of:)`). */
    fun runWays(line: DepotEngine.Line): List<EmptyRunPlatRingDirection?> =
        if (line.isRing) listOf(EmptyRunPlatRingDirection.INNER, EmptyRunPlatRingDirection.OUTER) else listOf(null)

    /**
     * [line]'s trains without a service waiting at [station], in ID order; with
     * [way], those facing that way round the ring and those facing the other
     * way its runs do not need (`runTrainsWaiting(of:at:way:paths:)`).
     */
    fun runTrainsWaiting(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): List<Int> {
        val waiting = line.trains.mapNotNull { id ->
            world.trainIndex(id)?.takeIf { index ->
                val train = world.trains[index]
                train.execution == null && train.placement != null && train.movementRate > 0L && world.isStopped(train, station)
            }
        }
        if (way == null) return waiting
        val stop = line.stops.indexOf(station)
        if (stop < 0) return waiting
        val facing = waiting.filterTo(HashSet()) { index ->
            context.facesRingWay(world, requireNotNull(world.trains[index].placement), way, line, stop, memo)
        }
        val other = if (way == EmptyRunPlatRingDirection.INNER) EmptyRunPlatRingDirection.OUTER else EmptyRunPlatRingDirection.INNER
        val needed = pendingRunStarts(world, line, station, other, memo).size
        val spare = waiting.filter { it !in facing }.drop(needed).toSet()
        return waiting.filter { it in facing || it in spare }
    }

    /** Decision 535: whether [train], on its way to end at a stop of ring [line], stands there facing [way] (`arrives(_:on:facing:)`). */
    private fun arrives(train: DeadlockDetTrain, line: DepotEngine.Line, way: EmptyRunPlatRingDirection): Boolean {
        val count = train.timetable.size
        if (train.isDeadheading || count < 2) return true
        val last = line.stops.indexOf(train.timetable[count - 1].station)
        val before = line.stops.indexOf(train.timetable[count - 2].station)
        if (last < 0 || before < 0) return true
        return (last == (before + 1) % line.stops.size) == (way == EmptyRunPlatRingDirection.INNER)
    }

    /**
     * When each of [line]'s trains for [station] can take a run there, earliest
     * first: now for those waiting there, their arrival for those on their way
     * to end there, as late as they run under traffic control
     * (`runTrainsReady(of:at:way:paths:)`).
     */
    fun runTrainsReady(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): List<Long> {
        val times = runTrainsWaiting(world, line, station, way, memo, context).mapTo(ArrayList()) { world.now.seconds }
        for (id in line.trains) {
            val train = world.train(id) ?: continue
            val last = train.timetable.lastOrNull()
            if (train.execution == null || last == null || last.station != station) continue
            if (way != null && !arrives(train, line, way)) continue
            var arrival = last.arrival.seconds
            if (world.isTrafficControlEnabled) {
                val late = world.lateness(id)
                if (late != null && late > 0L) arrival = EmptyRunPlatNetwork.sumOrNull(arrival, late) ?: Long.MAX_VALUE
            }
            times += arrival
        }
        return times.sorted()
    }

    /** Decision 1821: the first of [starts] that finds no train of [ready], or `null` (`firstRunWithoutTrain(_:ready:)`). */
    fun firstRunWithoutTrain(starts: List<Long>, ready: List<Long>): Long? {
        var next = 0
        for (start in starts.sorted()) {
            if (next < ready.size && ready[next] <= start) next += 1 else return start
        }
        return null
    }

    /** How many of the runs leaving at [starts] find no train of [ready] there by their first departure (`runsWithoutTrains(_:ready:)`). */
    fun runsWithoutTrains(starts: List<Long>, ready: List<Long>): Int {
        var next = 0
        var missing = 0
        for (start in starts.sorted()) {
            if (next < ready.size && ready[next] <= start) next += 1 else missing += 1
        }
        return missing
    }

    /** The days a run of `today - 1` to `today + 1` can come in on. */
    private fun arrivalDays(world: DepotEngine.World): LongRange {
        val today = GameTime.floorDivide(world.now.seconds, GameTime.SECONDS_PER_DAY)
        return today - 1L..today + 1L
    }

    private fun arrivalOn(day: Long, arrival: Long): Long = Math.addExact(Math.multiplyExact(day, GameTime.SECONDS_PER_DAY), arrival)

    /**
     * Decision 954: how many of [line]'s trains waiting at [station] an end of
     * the line keeps through the night for its first runs of the morning there,
     * with block sections (`dawnRunsKept(of:at:for:memo:)`, decisions 954 and 1270).
     */
    fun dawnRunsKept(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        train: DeadlockDetTrain,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Int {
        if (!world.blockSections || line.isRing) return 0
        val first = line.stops.firstOrNull() ?: return 0
        val last = line.stops.last()
        if (first == last || (station != first && station != last)) return 0
        val other = if (station == first) last else first
        val now = world.now.seconds
        val starts = pendingRunStarts(world, line, station, null, memo).sorted()
        val next = starts.firstOrNull() ?: return 0
        // Decision 1270: not on a run of a day before the line's first.
        val opens = maxOf(0L, world.acquisitions.firstOrNull { it.line == line.id }?.opens ?: 0L)
        val arrivals = ArrayList<Long>()
        for (run in line.runs) {
            if (line.stops[run.to] != station || line.stops[run.from] != other || !line.sends(run)) continue
            val arrival = run.times.lastOrNull()?.arrival ?: continue
            for (day in arrivalDays(world)) {
                if (day < opens || !run.runsOnDay(day) || !EmptyRunPlatLineRun.fits(run.lastSecond, day)) continue
                arrivals += Math.addExact(arrivalOn(day, arrival), DepotEngine.TERMINAL_MINIMUM_DWELL)
            }
        }
        arrivals.sort()
        fun coveredSoon(start: Long): Boolean = arrivals.any { it <= start && it > start - RUN_DEPOT_LOOKAHEAD }
        if (coveredSoon(next)) return 0
        var needed = 0
        var arrived = 0
        var coming = arrivals.indexOfFirst { it > now }.let { if (it < 0) arrivals.size else it }
        for ((out, start) in starts.takeWhile { !coveredSoon(it) }.withIndex()) {
            while (coming < arrivals.size && arrivals[coming] <= start) {
                arrived += 1
                coming += 1
            }
            needed = maxOf(needed, out + 1 - arrived)
        }
        if (needed <= 0) return 0
        // Near a depot, trains out of it are there in time. With no train of
        // the line in a depot, the way there is this train's own.
        val run = runPullOut(world, line, station, null, memo, context)?.trip?.deadhead
            ?: DepotEngine.emptyRun(world, line, train, line.depots, memo = memo, context = context)?.deadhead
            // Decision 1701: or the way round by a stop it turns back at.
            ?: context.turnBackRun(world, line, train, line.depots, memo)?.deadhead
        if (run != null && Math.addExact(run.seconds, run.onward) < DAWN_KEEP_DEPOT_RUN) return 0
        val tracks = world.network.berths(station, train.length).mapTo(HashSet()) { it.traversal.edge }.size
        return minOf(needed, tracks)
    }

    // endregion

    // region Into the depot

    /**
     * The train of [line] to send into a depot now, with its empty run, or
     * `null` (`runTrainEnteringDepot(of:memo:)`, decisions 221, 296, 297, 1701
     * and 1911).
     */
    fun runTrainEnteringDepot(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): DepotEngine.Move? {
        for (index in runDepotEntryCandidates(world, line, memo, context)) {
            // Decision 1701: not one that turned back out of a depot for a run
            // that still wants it.
            if (context.turnedBackForARun(world, line, index, memo)) continue
            val entry = runDepotEntry(world, line, index, memo, context) ?: continue
            val leaving = entry.leaving
            if (leaving != null) {
                if (world.isTrafficControlEnabled && isHeld(world, leaving, memo, context)) continue
                // Decision 1911: nor ahead of a run it would hold back.
                val run = entry.trip.deadhead
                if (run != null && context.emptyRunWaits(world, leaving, line, DepotEngine.lead(run), memo)) continue
            }
            return DepotEngine.Move(index, entry.trip)
        }
        if (line.depots.isEmpty() || !line.hasRuns || world.now.seconds < 0L) return null
        return makingWay(world, line, memo, context)
    }

    private fun isHeld(world: DepotEngine.World, leaving: DeadlockDetTrain, memo: DepotEngine.Memo, context: DepotEngine.Context): Boolean =
        context.reservingDeparture(world, leaving, memo) is DeadlockDetReserving.Held

    /**
     * The empty run [runTrainEnteringDepot] would send the world's train
     * [index] into a depot on, and the train as it would leave on it
     * (`runDepotEntry(of:index:memo:)`, decisions 280, 547, 556 and 1701).
     */
    fun runDepotEntry(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        index: Int,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): DepotEngine.Entry? {
        val train = world.trains[index]
        var trip = DepotEngine.emptyRun(world, line, train, line.depots, memo = memo, context = context)
            // Decision 1701: with no way into any depot, to a stop it turns
            // back at for one.
            ?: return context.turnBackDepotEntry(world, line, index, memo)
        val depot = trip.deadhead?.to
        if (depot != null && !DepotEngine.depotHasRoom(world, depot, train, memo, context)) {
            trip = otherDepotRun(world, line, train, depot, memo, context) ?: return null
        }
        return DepotEngine.Entry(trip, context.firstDeparture(world, train, trip, line.stops))
    }

    private data class Counted(val way: EmptyRunPlatRingDirection?, val waiting: List<Int>, val wanted: Int) {
        val kept: List<Int> get() = waiting.take(wanted)
    }

    /**
     * The trains [runTrainEnteringDepot] would send into a depot, by index, in
     * the order it tries them (`runDepotEntryCandidates(of:memo:)`).
     */
    fun runDepotEntryCandidates(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): List<Int> {
        val now = world.now.seconds
        if (line.depots.isEmpty() || !line.hasRuns || now < 0L) return emptyList()
        val stations = LinkedHashSet<Long>()
        for (id in line.trains) {
            val train = world.train(id) ?: continue
            if (train.execution != null || train.placement == null || train.movementRate <= 0L || DepotEngine.isInDepot(world, train, line)) continue
            stations += world.stationsStoppedAt(id).firstOrNull() ?: continue
        }
        val controlled = world.isTrafficControlEnabled
        val horizon = Math.addExact(now, RUN_DEPOT_LOOKAHEAD)
        val inTheWay by lazy(LazyThreadSafetyMode.NONE) { trainsInTheWay(world, memo, context) }
        val heldRuns by lazy(LazyThreadSafetyMode.NONE) { heldRunDepartures(world, memo, context).mapTo(HashSet()) { it.train } }
        val candidates = ArrayList<Int>()
        for (station in stations) {
            // Decision 535: on a ring, the trains facing each way round against
            // the runs going that way.
            val counted = runWays(line).map { way ->
                Counted(
                    way,
                    runTrainsWaiting(world, line, station, way, memo, context),
                    pendingRunStarts(world, line, station, way, memo).count { it <= horizon },
                )
            }
            // Decision 954: an end of the line keeps the trains for its first
            // runs of the morning.
            val dawnKept = counted.firstOrNull()?.waiting?.firstOrNull()?.let { dawnRunsKept(world, line, station, world.trains[it], memo, context) } ?: 0
            val kept = counted.flatMapTo(HashSet()) { it.kept }
            for ((way, waiting, wanted) in counted) {
                // Decision 296: a train out of a depot for a run due here is
                // not one too many until that run leaves or is dropped.
                val due = controlled && pendingRunStarts(world, line, station, null, memo).any { it - EARLIEST_DISPATCH <= now }
                val keep = maxOf(wanted, dawnKept)
                var leaving = if (waiting.size > keep) waiting.drop(keep).reversed().filter { it !in kept } else emptyList()
                // Decisions 609 and 1157: under traffic control, the last
                // waiting is one too many too when the runs leaving within the
                // hour still each find a train without it.
                val last = waiting.lastOrNull()
                if (controlled && leaving.isEmpty() && last != null &&
                    (
                        countsSurplus(line, station, way, world.blockSections) ||
                            (
                                way == null && waiting.size > dawnKept && line.runs.none { it.passes.isNotEmpty() } &&
                                    endIsFull(world, station, line) && depotIsNear(world, world.trains[last], line, memo, context)
                                )
                        ) &&
                    counted.none { it.way != way && last in it.kept }
                ) {
                    val soon = pendingRunStarts(world, line, station, way, memo).filter { it <= now + RUN_DEPOT_SURPLUS_LOOKAHEAD }
                    val ready = runTrainsReady(world, line, station, way, memo, context).toMutableList()
                    ready.remove(now)
                    if (runsWithoutTrains(soon, ready) == 0) leaving = listOf(last)
                }
                // Decisions 297, 1125 and 1880: while no run from here is due,
                // a train in the way of a service waiting for its route too.
                if (controlled && !due && waiting.any { it !in leaving }) {
                    val sent = leaving
                    val next = pendingRunStarts(world, line, station, way, memo).minOrNull()
                    leaving = sent + waiting.filterIndexed { place, index ->
                        val train = world.trains[index]
                        when {
                            train.id !in inTheWay || index in sent -> false
                            place != 0 || next == null -> true
                            world.blockSections ->
                                !leavesBeforeBack(world, train, line, next, memo, context) || trackWanted(world, train, next, memo, context)
                            else -> !leavesBeforeIn(world, train, line, station, way, next, memo, context)
                        }
                    }
                }
                // Decision 609: so too, though a run from here is due, one
                // whose own due run cannot leave now.
                var stuck = emptySet<Int>()
                if (controlled && !world.blockSections && due) {
                    val sent = leaving
                    stuck = waiting.filterTo(HashSet()) { world.trains[it].id in inTheWay && world.trains[it].id in heldRuns && it !in sent }
                    leaving = sent + waiting.filter { it in stuck }
                }
                for (index in leaving) {
                    if (index in candidates) continue
                    if (due && index !in stuck && cameOutOfDepot(world, world.trains[index], station)) continue
                    candidates += index
                }
            }
        }
        return candidates
    }

    /** The lead, in minutes, of [train]'s empty run into the depot it reaches soonest, or `null`. */
    private fun leadIn(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Long? = DepotEngine.emptyRun(world, line, train, line.depots, memo = memo, context = context)?.deadhead?.let(DepotEngine::lead)

    /** Decision 1157: whether the depot [train] reaches soonest is near (`depotIsNear(_:of:paths:)`). */
    fun depotIsNear(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean = leadIn(world, train, line, memo, context)?.let { it < FAR_DEPOT_LEAD } ?: false

    /** Decision 1125: whether [train] would not be back from the depot by [start] (`leavesBeforeBack(_:of:on:paths:)`). */
    fun leavesBeforeBack(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        start: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean {
        val lead = leadIn(world, train, line, memo, context) ?: return false
        return lead >= FAR_DEPOT_LEAD &&
            Math.subtractExact(start, world.now.seconds) < Math.multiplyExact(Math.multiplyExact(2L, lead), GameTime.SECONDS_PER_MINUTE)
    }

    /**
     * Decision 1880: whether [train] is out of the way sooner on its own run,
     * first leaving at [start], than in the depot
     * (`leavesBeforeIn(_:of:at:way:on:memo:)`).
     */
    fun leavesBeforeIn(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        start: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean {
        val now = world.now.seconds
        val lead = leadIn(world, train, line, memo, context) ?: return false
        if (lead < FAR_DEPOT_LEAD ||
            Math.multiplyExact(2L, Math.subtractExact(start, now)) > Math.multiplyExact(lead, GameTime.SECONDS_PER_MINUTE)
        ) {
            return false
        }
        val starts = pendingRunStarts(world, line, station, way, memo).filter { it <= start }
        val ready = runTrainsReady(world, line, station, way, memo, context).toMutableList()
        ready.remove(now)
        if (runsWithoutTrains(starts, ready) <= 0) return false
        return runCouldLeaveNow(world, train, line, station, way, start, memo, context)
    }

    /** Decision 1880: whether [train] could set off at once on the run first leaving at [start] (`runCouldLeaveNow(_:of:at:way:on:memo:)`). */
    private fun runCouldLeaveNow(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        start: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean {
        val today = GameTime.floorDivide(start, GameTime.SECONDS_PER_DAY)
        for ((index, run) in line.runs.withIndex()) {
            if (line.stops[run.from] != station || (way != null && run.way != way) || !line.sends(run)) continue
            // A run may first leave after midnight of its service day.
            for (day in today - 2L..today) {
                if (day < 0L || !run.runsOnDay(day) || line.lastRunDay(index) >= day ||
                    !EmptyRunPlatLineRun.fits(run.lastSecond, day) || run.startOnDay(day) != start
                ) {
                    continue
                }
                val leaving = context.runSentOut(world, line, index, train, day, memo) ?: continue
                if (context.reservingDeparture(world, leaving, memo) is DeadlockDetReserving.Granted) return true
            }
        }
        return false
    }

    /** Decisions 1125 and 1911: whether another train wants the track [train] stands on before [start] (`trackWanted(of:before:memo:)`). */
    fun trackWanted(world: DepotEngine.World, train: DeadlockDetTrain, start: Long, memo: DepotEngine.Memo, context: DepotEngine.Context): Boolean {
        val edges = world.bodyEdges(train)
        val anyTime = !context.isOnASpreadOutLine(world, train, memo)
        for (other in world.trains) {
            if (other.id == train.id) continue
            when (val execution = other.execution) {
                is EmptyRunPlatExecution.TravellingToStop -> {
                    val last = other.movementEdges.lastOrNull() ?: continue
                    if (last !in edges) continue
                    val arrival = Math.addExact(
                        DepotEngine.scheduledArrival(other, execution.stop, execution.cycle).seconds,
                        maxOf(0L, world.lateness(other.id) ?: 0L),
                    )
                    if (anyTime || arrival < start) return true
                }
                is EmptyRunPlatExecution.WaitingAtStop -> {
                    if (execution.stop !in other.timetable.indices ||
                        DepotEngine.scheduledDeparture(other, execution.stop, execution.cycle).seconds >= start
                    ) {
                        continue
                    }
                    if (context.awaitedRouteHolder(world, other.id, memo) == train.id) return true
                }
                null -> continue
            }
        }
        return false
    }

    private data class Bound(val station: Long, val arrival: Long)

    /**
     * Decision 228: with traffic control off, the first train of [line] that
     * would still stand where another train on its way is due, with its empty
     * run into a depot (`makingWay(of:paths:)`).
     */
    private fun makingWay(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): DepotEngine.Move? {
        if (world.isTrafficControlEnabled) return null
        val now = world.now.seconds
        // Where the trains on their way to a call stop, and when the first of
        // them arrives there.
        val bound = HashMap<Long, Bound>()
        for (other in world.trains) {
            val execution = other.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            val last = other.movementEdges.lastOrNull() ?: other.position?.traversal?.edge ?: continue
            val at = DepotEngine.scheduledArrival(other, execution.stop, execution.cycle).seconds
            if (at < (bound[last]?.arrival ?: Long.MAX_VALUE)) bound[last] = Bound(other.timetable[execution.stop].station, at)
        }
        if (bound.isEmpty()) return null
        for (id in line.trains) {
            val index = world.trainIndex(id) ?: continue
            val train = world.trains[index]
            if (train.execution != null || train.placement == null || train.movementRate <= 0L) continue
            val edges = world.bodyEdges(train)
            val station = world.stationsStoppedAt(id).firstOrNull() ?: continue
            if (!world.isPlainStation(station) || DepotEngine.isInDepot(world, train, line)) continue
            val arrival = edges.mapNotNull { edge -> bound[edge]?.takeIf { it.station == station }?.arrival }.minOrNull() ?: continue
            val until = DepotEngine.runLeaving(world, train, station, now, memo, context) ?: Long.MAX_VALUE
            if (until <= Math.subtractExact(arrival, DepotEngine.PLATFORM_CLEARANCE)) continue
            var trip = DepotEngine.emptyRun(world, line, train, line.depots, memo = memo, context = context) ?: continue
            // Decision 547: only with a siding for it (decision 280);
            // decision 2576: or the next depot with room when the nearest is full.
            val depot = trip.deadhead?.to
            if (depot != null && !DepotEngine.depotHasRoom(world, depot, train, memo, context)) {
                trip = otherDepotRun(world, line, train, depot, memo, context) ?: continue
            }
            return DepotEngine.Move(index, trip)
        }
        return null
    }

    // endregion

    // region Out of the depot

    /**
     * The empty run to [station] of the train that leaves first of those of
     * [line] standing in its depots, with its index
     * (`runPullOut(of:to:way:memo:)`, decisions 535, 1398, 1725 and 1994).
     */
    fun runPullOut(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        station: Long,
        way: EmptyRunPlatRingDirection?,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): DepotEngine.Move? {
        var best: DepotEngine.Move? = null
        var bestSeconds = 0L
        for (depot in line.depots) {
            var index: Int? = null
            var trip: EmptyTurnBackTrip? = null
            // Decision 1994: the first that has to come forward inside the
            // depot before it leaves, for a depot with no other.
            var inside: Int? = null
            for (id in context.trainsByWayOut(world, line, depot, memo)) {
                val place = world.trainIndex(id) ?: continue
                val train = world.trains[place]
                if (train.execution != null || train.movementRate <= 0L || !world.isStopped(train, depot)) continue
                val placement = train.placement ?: continue
                if (context.standsInside(world, train, depot, memo)) {
                    if (inside == null) inside = place
                    continue
                }
                // Decision 1398: kept by the lane of the run it would be sent
                // for too.
                val lane = context.emptyRunLane(world, train, line, station, memo)
                val query = DepotEngine.RunDepotQuery(train.id, placement, station, way, lane)
                var leaving = memo.runDepotTrips.getOrPut(query) {
                    DepotEngine.Kept(DepotEngine.emptyRun(world, line, train, listOf(station), way, memo = memo, context = context))
                }.value
                // Decision 1725: one boxed in the way it would set off leaves
                // the other way where that is clear, and is passed over where
                // it is not.
                if (leaving != null && TandemDepotEngine.isBoxedIn(world, train, depot, leaving.turnsFirst)) {
                    val turned = !leaving.turnsFirst
                    if (TandemDepotEngine.isBoxedIn(world, train, depot, turned)) continue
                    leaving = DepotEngine.emptyRun(world, line, train, listOf(station), way, turned, memo, context) ?: continue
                }
                index = place
                trip = leaving
                break
            }
            if (index == null && inside != null) {
                index = inside
                trip = context.pullOutFromInside(world, line, world.trains[inside], depot, station, way, memo)
            }
            if (index == null || trip == null) continue
            val run = trip.deadhead ?: continue
            val seconds = Math.addExact(run.seconds, run.onward)
            if (best != null && seconds >= bestSeconds) continue
            best = DepotEngine.Move(index, trip)
            bestSeconds = seconds
        }
        return best
    }

    /**
     * The train of [line] to send out of a depot now, with its empty run, or
     * `null` (`runTrainLeavingDepot(of:memo:)`, decisions 221, 290, 296, 302,
     * 1701, 1821 and 1994).
     */
    fun runTrainLeavingDepot(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): DepotEngine.Move? {
        val now = world.now.seconds
        if (line.depots.isEmpty() || !line.hasRuns || now < 0L) return null
        val controlled = world.isTrafficControlEnabled
        for (station in line.stops.distinct()) {
            // Decision 535: on a ring, each way round on its own.
            for (way in runWays(line)) {
                val starts = pendingRunStarts(world, line, station, way, memo)
                // Nothing is due within the look ahead: no run out takes longer.
                val soon = starts.filter { it - EARLIEST_DISPATCH - RUN_DEPOT_LOOKAHEAD <= now }
                if (soon.isEmpty()) continue
                val ready = runTrainsReady(world, line, station, way, memo, context)
                if (runsWithoutTrains(soon, ready) <= 0) continue
                // Decision 1701: where no train in a depot has a way there, one
                // that turns back on its way, or has.
                val move = runPullOut(world, line, station, way, memo, context)
                    ?: (if (way == null) context.turnBackPullOut(world, line, station, soon, ready, memo) else null)
                    ?: continue
                val (index, trip) = move
                // Decision 1994: one inside a depot comes forward in its own time.
                val run = trip.deadhead ?: continue
                if (run.from == run.to) continue
                val lead = Math.multiplyExact(DepotEngine.lead(run), GameTime.SECONDS_PER_MINUTE)
                val there = Math.addExact(now, lead)
                // Decision 296: under traffic control, only the runs it can
                // stand at in time for.
                val reachable = soon.filter { !controlled || Math.addExact(it, LATEST_DISPATCH) >= there }
                // Decision 302: under traffic control, a train on its way that
                // stands there by the time this one would takes any run.
                val covering = if (controlled) ready.map { if (it > now && it <= there) Long.MIN_VALUE else it }.sorted() else ready
                val due = reachable.filter { Math.subtractExact(it - EARLIEST_DISPATCH, lead) <= now }
                if (runsWithoutTrains(due, covering) <= 0) continue
                val train = world.trains[index]
                // Decision 290: under traffic control, only with a berth there.
                if (controlled && !endHasRoom(world, station, train, memo, context)) continue
                val leaving = if (controlled) context.firstDeparture(world, train, trip, line.stops) else null
                val asked = leaving?.let { context.reservingDeparture(world, it, memo) }
                if (leaving != null && asked is DeadlockDetReserving.Held) {
                    // Decision 1821: on a short line without block sections,
                    // held on its way to the nearest berth of an end only the
                    // depots feed, it is asked again to a free berth.
                    if (world.blockSections || train.isDeadheading || (station != line.stops.first() && station != line.stops.last())) continue
                    val uncovered = firstRunWithoutTrain(due, covering) ?: continue
                    if (Math.subtractExact(uncovered, lead) >= clearing(world, asked.by, station, line) ||
                        context.dispatchTier(world, line, memo) != DispatchTier.SHORT ||
                        !depotFeedsAlone(world, station, line, Math.addExact(there, EARLIEST_DISPATCH))
                    ) {
                        continue
                    }
                    val empty = context.firstDeparture(world, train.copy(isDeadheading = true), trip, line.stops)
                        ?.copy(isDeadheading = leaving.isDeadheading) ?: continue
                    if (isHeld(world, empty, memo, context)) continue
                }
                return move
            }
        }
        return null
    }

    /** Decision 1821: the soonest a train of [line] out of a depot, kept from its way by [holder], could be let go (`clearing(_:at:of:)`). */
    private fun clearing(world: DepotEngine.World, holder: Long, station: Long, line: DepotEngine.Line): Long {
        val now = world.now.seconds
        if (holder !in line.trains) return now
        val ahead = world.train(holder) ?: return now
        val last = ahead.timetable.lastOrNull()
        if (!ahead.isDeadheading || ahead.execution == null || last == null || last.station != station) return now
        val arrival = EmptyRunPlatNetwork.sumOrNull(last.arrival.seconds, maxOf(0L, world.lateness(holder) ?: 0L))
        return if (arrival == null) Long.MAX_VALUE else maxOf(now, arrival)
    }

    /** Decision 1821: whether [station] is fed by its depots alone until [until] (`depotFeedsAlone(_:of:until:)`). */
    fun depotFeedsAlone(world: DepotEngine.World, station: Long, line: DepotEngine.Line, until: Long): Boolean {
        val now = world.now.seconds
        for (id in line.trains) {
            val train = world.train(id) ?: continue
            val last = train.timetable.lastOrNull()
            if (train.execution == null || train.isDeadheading || last == null || last.station != station) continue
            // As late as it runs now: one behind its time there is still to
            // come in.
            val arrival = EmptyRunPlatNetwork.sumOrNull(last.arrival.seconds, maxOf(0L, world.lateness(id) ?: 0L))
            if (arrival != null && arrival <= until) return false
        }
        for (run in line.runs) {
            if (line.stops[run.to] != station || !line.sends(run)) continue
            val arrival = run.times.lastOrNull()?.arrival ?: continue
            for (day in arrivalDays(world)) {
                if (day < 0L || !run.runsOnDay(day) || !EmptyRunPlatLineRun.fits(run.lastSecond, day)) continue
                if (arrivalOn(day, arrival) in now..until) return false
            }
        }
        return true
    }

    // endregion

    // region In the way

    /** The memo's answers of this world, new ones when it has moved on (`settleAnswers(_:)`). */
    private fun settled(world: DepotEngine.World, memo: DepotEngine.Memo): DepotEngine.Answers =
        memo.answers?.takeIf { it.hold(world) } ?: DepotEngine.Answers(world.trains, world.lines, world.now).also { memo.answers = it }

    /**
     * Decisions 297 and 609: the trains without a service holding track that a
     * service waiting for its route, or another train's due run, needs
     * (`trainsInTheWay(memo:)`).
     */
    fun trainsInTheWay(world: DepotEngine.World, memo: DepotEngine.Memo, context: DepotEngine.Context): Set<Long> {
        memo.answers?.takeIf { it.hold(world) }?.inTheWay?.let { return it }
        val worked = workedOutTrainsInTheWay(world, memo, context)
        settled(world, memo).inTheWay = worked
        return worked
    }

    private fun workedOutTrainsInTheWay(world: DepotEngine.World, memo: DepotEngine.Memo, context: DepotEngine.Context): Set<Long> {
        val idle = world.trains.filter { it.execution == null && it.position != null }
        if (idle.isEmpty()) return emptySet()
        val ways = ArrayList<Pair<Long, (LoopCrossingResource) -> Boolean>>()
        for (train in world.trains) {
            if (train.execution == null) continue
            context.awaitedRouteCover(world, train, memo)?.let { ways += train.id to it }
        }
        for (held in heldRunDepartures(world, memo, context)) ways += held.train to held.needs::contains
        if (ways.isEmpty()) return emptySet()
        val result = LinkedHashSet<Long>()
        for (train in idle) {
            val own = context.heldTrack(world, train, memo)
            val inTheWay = ways.any { (id, cover) ->
                id != train.id &&
                    (
                        context.fouls(world, own.body, cover) ||
                            (own.reservation.isNotEmpty() && context.fouls(world, own.reservation, cover))
                        )
            }
            if (inTheWay) result += train.id
        }
        return result
    }

    /**
     * Decisions 609 and 1163: under traffic control, the trains without a
     * service, of lines with runs, whose due run the dispatcher cannot send out
     * now, each with the track its route needs, in ID order
     * (`heldRunDepartures(memo:)`).
     */
    fun heldRunDepartures(world: DepotEngine.World, memo: DepotEngine.Memo, context: DepotEngine.Context): List<DepotEngine.HeldRun> {
        if (!world.isTrafficControlEnabled) return emptyList()
        memo.answers?.takeIf { it.hold(world) }?.heldRuns?.let { return it }
        val worked = workedOutHeldRunDepartures(world, memo, context)
        settled(world, memo).heldRuns = worked
        return worked
    }

    private fun workedOutHeldRunDepartures(
        world: DepotEngine.World,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): List<DepotEngine.HeldRun> {
        val held = ArrayList<DepotEngine.HeldRun>()
        for (train in world.trains) {
            if (train.execution != null || train.position == null) continue
            val line = world.lineWithRunsOf(train.id) ?: continue
            val departing = context.dueRunDeparture(world, train, line, memo) ?: continue
            // Decisions 1163 and 1199: with block sections, only a long leg
            // with an approach end counts.
            var approach: Set<LoopCrossingResource>? = null
            if (world.blockSections) {
                val route = world.network.routeStretches(departing.position, departing.remainingEdges, departing.movementEnd)
                if (!route.moves) continue
                val total = route.stretches.fold(0L) { sum, stretch -> EmptyRunPlatNetwork.sumOrNull(sum, stretch.to - stretch.from) ?: Long.MAX_VALUE }
                if (total == Long.MAX_VALUE || total <= APPROACH_REACH) continue
                val end = context.approachEnd(world, departing, route.stretches) ?: continue
                if (!isHeld(world, departing, memo, context)) continue
                approach = context.authorityEnvelope(world, departing, route.stretches, end)
            } else if (!isHeld(world, departing, memo, context)) {
                continue
            }
            val preferred = context.dueRunPreferredDeparture(world, train, line, memo)
            if (preferred != null && context.reserving(world, preferred, world.blockSections, memo) is DeadlockDetReserving.Granted) continue
            held += DepotEngine.HeldRun(train.id, approach ?: context.routeEnvelope(world, departing))
        }
        return held
    }

    /**
     * Decision 556: the empty run of [train] into the soonest depot other than
     * [full] with a siding; under traffic control only when [train] is in the
     * way, and (decision 2576) with traffic control off for any train whose
     * nearest depot is full (`otherDepotRun(of:for:besides:memo:)`).
     */
    fun otherDepotRun(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        train: DeadlockDetTrain,
        full: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): EmptyTurnBackTrip? {
        if (!line.hasRuns) return null
        val others = line.depots.filter { it != full && DepotEngine.depotHasRoom(world, it, train, memo, context) }
        if (others.isEmpty()) return null
        if (world.isTrafficControlEnabled && train.id !in trainsInTheWay(world, memo, context)) return null
        return DepotEngine.emptyRun(world, line, train, others, memo = memo, context = context)
    }

    /**
     * Decision 808: the first train kept from a full depot, in no service's way
     * itself, that holds track of the empty run a train in the way would make,
     * with its own run into another depot (`depotRunClearing(memo:)`).
     */
    fun depotRunClearing(world: DepotEngine.World, memo: DepotEngine.Memo, context: DepotEngine.Context): LineMove? {
        if (!world.isTrafficControlEnabled) return null
        for (line in world.lines) {
            if (!line.hasRuns || line.depots.size <= 1) continue
            for (index in runDepotEntryCandidates(world, line, memo, context)) {
                val train = world.trains[index]
                val nearest = DepotEngine.emptyRun(world, line, train, line.depots, memo = memo, context = context)?.deadhead?.to ?: continue
                if (DepotEngine.depotHasRoom(world, nearest, train, memo, context)) continue
                val others = line.depots.filter { it != nearest && DepotEngine.depotHasRoom(world, it, train, memo, context) }
                if (others.isEmpty()) continue
                val inTheWay = trainsInTheWay(world, memo, context)
                if (train.id in inTheWay || !holdsDepotRun(world, train, inTheWay, memo, context)) continue
                val trip = DepotEngine.emptyRun(world, line, train, others, memo = memo, context = context) ?: continue
                val leaving = context.firstDeparture(world, train, trip, line.stops) ?: continue
                if (context.reservingDeparture(world, leaving, memo) !is DeadlockDetReserving.Granted) continue
                return LineMove(index, line, trip)
            }
        }
        return null
    }

    /** Decision 808: whether [train] holds track of the held empty run one of [inTheWay] would make into a depot (`holdsDepotRun(_:ofAny:memo:)`). */
    private fun holdsDepotRun(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        inTheWay: Set<Long>,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean {
        if (inTheWay.isEmpty()) return false
        val own = context.held(world, train)
        for (other in world.trains) {
            if (other.id == train.id || other.id !in inTheWay) continue
            val line = world.lines.firstOrNull { it.hasRuns && it.depots.isNotEmpty() && other.id in it.trains } ?: continue
            if (DepotEngine.isInDepot(world, other, line)) continue
            val depots = line.depots.filter { DepotEngine.depotHasRoom(world, it, other, memo, context) }
            if (depots.isEmpty()) continue
            val trip = DepotEngine.emptyRun(world, line, other, depots, memo = memo, context = context) ?: continue
            val leaving = context.firstDeparture(world, other, trip, line.stops) ?: continue
            if (!isHeld(world, leaving, memo, context)) continue
            if (context.fouls(world, own, context.routeEnvelope(world, leaving)::contains)) return true
        }
        return false
    }

    /** Decision 296: whether [train], standing at [station], last ran there empty out of a depot (`cameOutOfDepot(_:to:)`). */
    fun cameOutOfDepot(world: DepotEngine.World, train: DeadlockDetTrain, station: Long): Boolean {
        val first = train.timetable.firstOrNull() ?: return false
        return train.timetable.last().station == station && world.isDepot(first.station)
    }

    // endregion

    // region Room at the end

    /** The edge [train] is bound for on its way to call at [station], or `null`. */
    private fun boundFor(train: DeadlockDetTrain, station: Long): Long? {
        val execution = train.execution as? EmptyRunPlatExecution.TravellingToStop ?: return null
        if (train.timetable[execution.stop].station != station) return null
        return train.movementEdges.lastOrNull()
    }

    /** Decisions 290 and 1286: the berths of [station] that [train] fits and that are free for it (`freeEndBerths(_:for:memo:)`). */
    fun freeEndBerths(
        world: DepotEngine.World,
        station: Long,
        train: DeadlockDetTrain,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): List<EmptyRunPlatBerth> {
        val taken = HashSet<Long>()
        for (other in world.trains) {
            if (other.id == train.id) continue
            taken += world.bodyEdges(other)
            boundFor(other, station)?.let { taken += it }
        }
        val own = context.ownBerths(world, train, station, memo)
        return world.network.berths(station, train.length).filter { it.traversal.edge !in taken && (own == null || it in own) }
    }

    /** Decision 1157: whether [station], an end of [line], has no track left for the train after the one on its way in (`endIsFull(_:of:)`). */
    fun endIsFull(world: DepotEngine.World, station: Long, line: DepotEngine.Line): Boolean {
        if (!world.blockSections || line.isRing || (station != line.stops.firstOrNull() && station != line.stops.lastOrNull())) return false
        val tracks = world.network.platformsOf(station).mapTo(HashSet()) { it.edge }
        if (tracks.isEmpty()) return false
        val taken = HashSet<Long>()
        var bound = false
        for (other in world.trains) {
            taken += world.bodyEdges(other)
            val last = boundFor(other, station)
            if (last != null && last in tracks) {
                taken += last
                bound = true
            }
        }
        return bound && taken.containsAll(tracks)
    }

    /** Decisions 290 and 1286: whether [station] has a berth for [train] beyond those trains already sent out will take (`endHasRoom(_:for:memo:)`). */
    fun endHasRoom(world: DepotEngine.World, station: Long, train: DeadlockDetTrain, memo: DepotEngine.Memo, context: DepotEngine.Context): Boolean {
        val free = freeEndBerths(world, station, train, memo, context).mapTo(HashSet()) { it.traversal.edge }
        val own = context.ownBerths(world, train, station, memo)
        var coming = 0
        for (other in world.trains) {
            val execution = other.execution
            if (other.id == train.id || !other.isDeadheading || execution !is EmptyRunPlatExecution.WaitingAtStop || execution.stop != 0 ||
                other.timetable.size <= 1 || other.timetable.last().station != station || !world.isDepot(other.timetable[0].station)
            ) {
                continue
            }
            if (context.keepsClear(world, other, own, station, memo)) continue
            coming += 1
        }
        return free.size > coming
    }

    /** Decisions 290 and 816: the free berths a train sent out of a depot runs to at [call], or `null` (`pullOutBerths(of:leaving:to:memo:)`). */
    fun pullOutBerths(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        leaving: Int,
        call: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Set<EmptyRunPlatBerth>? {
        if (!world.isTrafficControlEnabled || !train.isDeadheading || !world.isPlainStation(call) || !world.followsRealTimetable(train)) return null
        if (!world.isDepot(train.timetable[leaving].station) &&
            world.lines.none { it.hasRuns && it.depots.isEmpty() && train.id in it.trains }
        ) {
            return null
        }
        return freeEndBerths(world, call, train, memo, context).toSet().ifEmpty { null }
    }

    private data class Pending(val start: Long, val outbound: Boolean)

    /**
     * Decision 1071: the free berths of an intermediate stop [call] on the
     * platforms of the direction of the run [train] is for, that it stands at
     * facing that way (`intermediatePullOutBerths(of:leaving:to:memo:)`,
     * decisions 1071, 1306 and 1398).
     */
    fun intermediatePullOutBerths(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        leaving: Int,
        call: Long,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Set<EmptyRunPlatBerth>? {
        if (!world.isTrafficControlEnabled || !world.blockSections || !train.isDeadheading ||
            !world.isDepot(train.timetable[leaving].station) || !world.isPlainStation(call)
        ) {
            return null
        }
        val line = world.lines.firstOrNull { it.hasRuns && !it.isRing && train.id in it.trains } ?: return null
        val stop = line.stops.indexOf(call)
        if (stop <= 0 || stop >= line.stops.size - 1 || world.lines.any { it.id != line.id && it.hasRuns && call in it.stops }) return null
        val now = world.now.seconds
        val today = GameTime.floorDivide(now, GameTime.SECONDS_PER_DAY)
        val pending = ArrayList<Pending>()
        val runIndex = memo.runIndex(line)
        for (index in line.service.runsLeaving(stop, runIndex)) {
            val run = line.runs[index]
            if (!line.sends(run)) continue
            for (day in today - 2L..today + 1L) {
                if (day < 0L || !run.runsOnDay(day) || line.lastRunDay(index) >= day ||
                    !EmptyRunPlatLineRun.fits(runIndex.lastSeconds[index], day)
                ) {
                    continue
                }
                val start = run.startOnDay(day)
                if (Math.addExact(start, LATEST_DISPATCH) >= now) pending += Pending(start, isOutbound(run))
            }
        }
        pending.sortBy { it.start }
        val already = runTrainsWaiting(world, line, call, null, memo, context).size
        val outbound = (pending.getOrNull(already) ?: return null).outbound
        // Decision 1398: on a line with lanes, only the preferences a run of
        // the lane it is for takes.
        val lane = context.emptyRunLane(world, train, line, call, memo)
        val preferences = line.service.routePreferences
        val routes = if (lane == null) preferences else EmptyRunPlatformsEngine.preferences(preferences, line.service, lane)
        val edges = HashSet<Long>()
        for (route in routes) {
            if (route.to != stop || (route.from < stop) != outbound) continue
            edges += route.platform.edge
            route.alternates.forEach { edges += it.edge }
        }
        if (edges.isEmpty()) return null
        val ahead = line.stops[if (outbound) stop + 1 else stop - 1]
        val behind = line.stops[if (outbound) stop - 1 else stop + 1]
        return freeEndBerths(world, call, train, memo, context).filterTo(LinkedHashSet()) { berth ->
            if (berth.traversal.edge !in edges) return@filterTo false
            val at = EmptyRunPlatPosition(berth.traversal, berth.offset)
            val there = context.path(world, at, ahead, train.length, memo = memo) ?: return@filterTo false
            val back = context.path(world, at, behind, train.length, memo = memo) ?: return@filterTo true
            there.distance < back.distance
        }.ifEmpty { null }
    }

    /** `LineRun.isOutbound`. */
    private fun isOutbound(run: EmptyRunPlatLineRun): Boolean =
        run.way?.let { it == EmptyRunPlatRingDirection.INNER } ?: (run.from < run.to)

    /**
     * Decision 1071: whether [candidate], out of a depot to stand at its last
     * call for a run, leaves there ten minutes or more before [other] is due
     * (`pullOutLeavesBefore(_:arrivalOf:paths:)`).
     */
    fun pullOutLeavesBefore(
        world: DepotEngine.World,
        candidate: DeadlockDetTrain,
        other: DeadlockDetTrain,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): Boolean {
        val first = candidate.timetable.firstOrNull() ?: return false
        val last = candidate.timetable.last()
        if (!world.isDepot(first.station) || !world.isPlainStation(last.station)) return false
        val line = world.lineWithRunsOf(candidate.id) ?: return false
        val execution = other.execution as? EmptyRunPlatExecution.TravellingToStop ?: return false
        val call = other.timetable[execution.stop]
        if (call.station != last.station) return false
        val starts = pendingRunStarts(world, line, last.station, null, memo).sorted()
        val waiting = runTrainsWaiting(world, line, last.station, null, memo, context).size
        val start = starts.getOrNull(waiting) ?: return false
        if (last.arrival.seconds > start) return false
        val due = Math.addExact(call.arrival.seconds, maxOf(0L, world.lateness(other.id) ?: 0L))
        return Math.addExact(start, PULL_OUT_CLEARS_FOLLOWER) <= due
    }

    // endregion

    // region Lines without a depot, or without room in one

    /**
     * Decisions 816 and 1911: of the deadlock [stuck] (each train with the
     * departure it waits for), the first train without a run due that holds
     * track one of them needs, with its empty run to an end of its line with
     * room (`runTrainToAnotherEnd(in:memo:)`).
     */
    fun runTrainToAnotherEnd(
        world: DepotEngine.World,
        stuck: Map<Long, DeadlockDetTrain>,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): LineMove? {
        if (!world.isTrafficControlEnabled || stuck.isEmpty()) return null
        val needs by lazy(LazyThreadSafetyMode.NONE) { stuck.keys.sorted().map { context.routeEnvelope(world, stuck.getValue(it)) } }
        for (line in world.lines) {
            if (!line.hasRuns) continue
            for (id in line.trains) {
                if (id in stuck) continue
                val index = world.trainIndex(id) ?: continue
                val train = world.trains[index]
                if (train.execution != null || train.placement == null || train.movementRate <= 0L) continue
                val here = world.stationsStoppedAt(id).firstOrNull() ?: continue
                if (context.dueRunDeparture(world, train, line, memo) != null) continue
                val hasNoRoomIn = line.depots.isEmpty() ||
                    (
                        context.isSpreadOut(world, line, memo) && !DepotEngine.isInDepot(world, train, line) &&
                            line.depots.none { DepotEngine.depotHasRoom(world, it, train, memo, context) }
                        )
                if (!hasNoRoomIn) continue
                val own = context.held(world, train)
                if (needs.none { context.fouls(world, own, it::contains) }) continue
                // As it leaves: empty, so bound for a free berth there.
                val empty = train.copy(isDeadheading = true)
                for (end in endsWithRoom(world, line, here, empty, memo, context)) {
                    val trip = DepotEngine.emptyRun(world, line, empty, listOf(end), memo = memo, context = context) ?: continue
                    val leaving = context.firstDeparture(world, empty, trip, line.stops) ?: continue
                    if (context.reservingDeparture(world, leaving, memo) !is DeadlockDetReserving.Granted) continue
                    return LineMove(index, line, trip)
                }
            }
        }
        return null
    }

    /**
     * Decisions 816 and 1398: the ends of [line] other than [here] with a berth
     * free for [train] beyond one for each train on its way there, the one with
     * the most first (`endsWithRoom(of:besides:for:memo:)`).
     */
    fun endsWithRoom(
        world: DepotEngine.World,
        line: DepotEngine.Line,
        here: Long,
        train: DeadlockDetTrain,
        memo: DepotEngine.Memo,
        context: DepotEngine.Context,
    ): List<Long> {
        if (line.isRing || line.stops.isEmpty() || line.stops.first() == line.stops.last()) return emptyList()
        val ends = ArrayList<Pair<Long, Int>>()
        for (station in listOf(line.stops.first(), line.stops.last())) {
            if (station == here) continue
            val own = context.ownBerths(world, train, station, memo)
            val coming = world.trains.count { other ->
                other.id != train.id && other.execution != null && other.timetable.lastOrNull()?.station == station &&
                    !context.keepsClear(world, other, own, station, memo)
            }
            val room = freeEndBerths(world, station, train, memo, context).size - coming
            if (room > 0) ends += station to room
        }
        if (ends.size == 2 && ends[1].second > ends[0].second) ends.reverse()
        return ends.map { it.first }
    }

    // endregion

    // region Waking

    /**
     * The whole minutes from now until the first minute at which [line] may
     * send a train into or out of a depot, or `null` if none can before
     * something changes (`minutesUntilRunDepotMove(of:memo:)`).
     */
    fun minutesUntilRunDepotMove(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): Long? {
        if (line.depots.isEmpty() || !line.hasRuns) return null
        val now = world.now
        if (now.seconds < 0L) return DepotEngine.minutes(now, GameTime.ZERO)
        if (runDepotMove(world, line, memo, context) != null) return 0L
        var soonest: Long? = null
        fun wake(seconds: Long) {
            if (seconds <= now.seconds) return
            soonest = minOf(soonest ?: Long.MAX_VALUE, DepotEngine.minutes(now, GameTime(seconds)))
        }
        for (station in line.stops.distinct()) {
            for (way in runWays(line)) {
                val starts = pendingRunStarts(world, line, station, way, memo)
                if (starts.isEmpty()) continue
                val lead = runPullOut(world, line, station, way, memo, context)?.trip?.deadhead
                    ?.let { Math.multiplyExact(DepotEngine.lead(it), GameTime.SECONDS_PER_MINUTE) }
                // Decision 1701: and of the trains that turn back on their way
                // there, or have.
                val turning = if (lead == null && way == null) context.turnBackLeads(world, line, station, memo) else emptyList()
                for (start in starts) {
                    for (each in turning) wake(Math.subtractExact(start - EARLIEST_DISPATCH, each))
                    wake(start - RUN_DEPOT_LOOKAHEAD)
                    // Decision 609: a run coming within the hour.
                    if (world.isTrafficControlEnabled && countsSurplus(line, station, way, world.blockSections)) wake(start - RUN_DEPOT_SURPLUS_LOOKAHEAD)
                    wake(start - EARLIEST_DISPATCH - RUN_DEPOT_LOOKAHEAD)
                    if (lead != null) wake(Math.subtractExact(start - EARLIEST_DISPATCH, lead))
                    // Decision 296: once its first departure has passed, a
                    // train waiting for it counts as too late for it.
                    wake(Math.addExact(start, 1L))
                    wake(Math.addExact(start, LATEST_DISPATCH + 1L))
                }
            }
        }
        // Decision 1994: when a train inside a depot is to come forward. One
        // that waits on a headshunt is asked again every minute.
        context.timesToComeForward(world, line, memo).forEach(::wake)
        if (soonest != 1L && context.hasTrainOnAHeadshunt(world, line, memo)) return 1L
        return soonest
    }

    /**
     * The train of [line] to send out of a depot or, with none, forward inside
     * one, into one, or back inside one now, with its empty run
     * (`runDepotMove(of:memo:)`, decisions 221 and 1994).
     */
    fun runDepotMove(world: DepotEngine.World, line: DepotEngine.Line, memo: DepotEngine.Memo, context: DepotEngine.Context): DepotEngine.Move? =
        runTrainLeavingDepot(world, line, memo, context) ?: context.trainComingForward(world, line, memo)
            ?: runTrainEnteringDepot(world, line, memo, context) ?: context.trainPuttingAway(world, line, memo)

    // endregion
}
