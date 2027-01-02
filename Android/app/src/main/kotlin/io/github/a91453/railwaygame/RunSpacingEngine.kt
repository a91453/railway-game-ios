package io.github.a91453.railwaygame

/*
 * Decision 2191 (Android 1:1 port of ARCHITECTURE decisions 228, 248, 283, 518,
 * 527, 597, 740, 755, 801 and 805): `Sources/GameCore/Railway/RunSpacing.swift`,
 * rule for rule, over plain values.
 *
 * With traffic control off a train of a line with real runs stops short of a
 * train ahead of it going the same way, waits short of track it shares with one
 * coming the other way, leaving a station lets a faster train behind it pass
 * first, and goes to a free platform where it can. Every other train runs as
 * before.
 *
 * The world is [DepotEngine.World]; the rings of waiting trains are decision
 * 2152's [SpacingRingEngine]. GameCore stays the only authority for a running
 * game, and nothing here changes a world: [assessSpacing] gives the new
 * allowances. Whole numbers only, but for [catches] and
 * [isPassedAtItsNextCall], which compare two times in `Double` as the Swift
 * does, by the same operations in the same order.
 * Where Swift traps on overflow this throws [ArithmeticException]. Change iOS
 * first: the tests lock the Swift source.
 */

/** Keeping the trains of real runs apart without traffic control (`RunSpacing.swift`). */
internal object RunSpacingEngine {
    /** How many edges along their ways, at least, trains are looked at for one coming the other way (`oncomingLookahead`). */
    const val ONCOMING_LOOKAHEAD: Int = 32

    /** Decision 283: how far along its way, at least: 20 km (`oncomingReach`). */
    const val ONCOMING_REACH: Long = 20_000L * WorldCoordinate.UNITS_PER_METRE

    /** How far behind at most a train may be for another to let it pass first: 60 km (`overtakeReach`). */
    const val OVERTAKE_REACH: Long = 60_000L * WorldCoordinate.UNITS_PER_METRE

    /** How far short of its platform a train keeps to its way before it may turn off it: 1 km (`platformApproach`). */
    const val PLATFORM_APPROACH: Long = 1_000L * WorldCoordinate.UNITS_PER_METRE

    /** How long a departure waits at most for its platform to come free: fifteen minutes (`platformHold`). */
    const val PLATFORM_HOLD: Long = 15L * GameTime.SECONDS_PER_MINUTE

    /**
     * The traversals of a train's way, in order, where each begins from its
     * head, those its body is on, and their edges (`SpacingWay`).
     */
    data class Way(
        val order: List<InterlockingTraversal> = emptyList(),
        val starts: Map<InterlockingTraversal, Long> = emptyMap(),
        val body: Set<InterlockingTraversal> = emptySet(),
        val edges: Set<Long> = emptySet(),
    )

    /** A saved [DepotEngine.SpacingAllowance] and its train; [left] is left out when nothing holds it (`SavedSpacingAllowance`). */
    data class SavedAllowance(val train: Long, val left: Long?, val stop: Int, val cycle: Long) {
        constructor(train: Long, allowance: DepotEngine.SpacingAllowance) :
            this(train, allowance.left.takeIf { it != Long.MAX_VALUE }, allowance.stop, allowance.cycle)

        val allowance: DepotEngine.SpacingAllowance get() = DepotEngine.SpacingAllowance(left ?: Long.MAX_VALUE, stop, cycle)
    }

    private fun reversed(traversal: InterlockingTraversal): InterlockingTraversal = EmptyRunPlatNetwork.reverseTraversal(traversal)

    // region How far a train may go on

    /** The edges of [train]'s path ahead it is looked at along for one coming the other way (`lookahead(of:)`). */
    fun lookahead(world: DepotEngine.World, train: DeadlockDetTrain): List<Long> {
        val edges = train.remainingEdges
        if (edges.size <= ONCOMING_LOOKAHEAD) return edges
        var reach = 0L
        var count = 0
        for (edge in edges) {
            if (count >= ONCOMING_LOOKAHEAD && reach >= ONCOMING_REACH) break
            reach = Math.addExact(reach, world.network.edge(edge)?.length ?: 0L)
            count += 1
        }
        return edges.subList(0, count)
    }

    /** `routeLength(of:)`. */
    private fun routeLength(world: DepotEngine.World, train: DeadlockDetTrain): Long =
        world.network.routeLength(train.position, train.remainingEdges, train.movementEnd)

    /** `secondsToScheduledArrival(of:stop:cycle:)`. */
    fun secondsToScheduledArrival(world: DepotEngine.World, train: DeadlockDetTrain, stop: Int, cycle: Long): Long {
        val arrival = DepotEngine.scheduledArrival(train, stop, cycle).seconds
        val now = world.now.seconds
        val left = arrival - now
        val overflow = ((arrival xor now) and (arrival xor left)) < 0L
        return if (overflow) 1L else maxOf(1L, left)
    }

    /**
     * Whether [other], [far] behind where [train], leaving its platform, joins
     * its way [near] ahead of its head, would come up with it before its next
     * call (`catches(_:at:by:from:)`).
     */
    fun catches(world: DepotEngine.World, train: DeadlockDetTrain, near: Long, other: DeadlockDetTrain, far: Long): Boolean {
        if (far > OVERTAKE_REACH) return false
        val (mine, theirs) = timesToNextCall(world, train, near, other, far) ?: return false
        return theirs < mine + GameTime.SECONDS_PER_MINUTE.toDouble()
    }

    /**
     * Decision 2354: whether [train], of a high-speed line, which [other]
     * [catches], goes first all the same and is passed at its next call, where
     * it is bound for a loop beside the through track: it would lose more here,
     * waiting for [other] to come those [far], than [other] loses behind it
     * until it turns into that loop (`isPassedAtItsNextCall(_:at:by:from:)`).
     */
    fun isPassedAtItsNextCall(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        near: Long,
        other: DeadlockDetTrain,
        far: Long,
        loops: DepotEngine.PassingLoops,
    ): Boolean {
        val target = train.remainingEdges.lastOrNull() ?: return false
        if (!runsOnAHighSpeedLine(world, train)) return false
        val run = other.times?.run ?: return false
        val (mine, theirs) = timesToNextCall(world, train, near, other, far) ?: return false
        if (!loops.isPassingLoop(world, target)) return false
        val wait = far.toDouble() * run.seconds.toDouble() / run.length.toDouble()
        return mine + GameTime.SECONDS_PER_MINUTE.toDouble() - theirs < wait
    }

    /**
     * The seconds to the next call of [train], which joins its way [near] ahead
     * of its head, and those [other], [far] behind there, takes to come as far
     * (`timesToNextCall(of:at:and:from:)`).
     */
    private fun timesToNextCall(world: DepotEngine.World, train: DeadlockDetTrain, near: Long, other: DeadlockDetTrain, far: Long): Pair<Double, Double>? {
        val execution = train.execution as? EmptyRunPlatExecution.TravellingToStop
        val theirs = other.times?.run
        if (execution == null || theirs == null || theirs.length <= 0L || theirs.seconds <= 0L) return null
        val left = routeLength(world, train).toDouble()
        // Held at its platform, it has no run: the time left to its call.
        var myTime = secondsToScheduledArrival(world, train, execution.stop, execution.cycle).toDouble()
        val mine = train.times?.run
        if (mine != null && mine.length > 0L) myTime = mine.seconds.toDouble() * left / mine.length.toDouble()
        return myTime to (far.toDouble() + left - near.toDouble()) * theirs.seconds.toDouble() / theirs.length.toDouble()
    }

    /** How far [train] may go on, up to [distance], or `null` when nothing is that near (`clearAhead(of:within:near:)`). */
    fun clearAhead(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        distance: Long,
        loops: DepotEngine.PassingLoops,
        index: Map<Long, List<Long>>? = null,
    ): Long? = heldUp(world, train, distance, loops, index)?.clear

    /** Whether traffic control is off and a line has real runs (`spacingApplies`). */
    fun spacingApplies(world: DepotEngine.World): Boolean = !world.isTrafficControlEnabled && world.lines.any { it.runs.isNotEmpty() }

    /** By edge, the trains whose body is on it or whose way leads over it (`spacingIndex()`). */
    fun spacingIndex(world: DepotEngine.World): Map<Long, List<Long>> {
        if (!spacingApplies(world)) return emptyMap()
        val index = LinkedHashMap<Long, MutableList<Long>>()
        for (train in world.trains) {
            val position = train.position ?: continue
            val edges = LinkedHashSet(lookahead(world, train))
            edges += position.traversal.edge
            edges += train.trailEdges
            for (edge in edges) index.getOrPut(edge) { ArrayList() } += train.id
        }
        return index
    }

    /** `ServiceRun.curve(for:)`. */
    fun curve(run: ServiceDwellRun, performance: TrainPerformance): LimitedRunningCurveEngine.RunCurve? =
        LimitedRunningCurveEngine.runCurve(run.length, Math.multiplyExact(run.seconds, 1_000L), performance, run.limits)

    /** `ServiceRun.distance(on:from:to:)`. */
    fun distance(run: ServiceDwellRun, curve: LimitedRunningCurveEngine.RunCurve, from: GameTime, to: GameTime): Long =
        Math.subtractExact(covered(run, curve, to), covered(run, curve, from))

    private fun covered(run: ServiceDwellRun, curve: LimitedRunningCurveEngine.RunCurve, time: GameTime): Long {
        if (time <= run.start) return 0L
        val elapsed = time.seconds - run.start.seconds
        // The start is before the time, so a difference below 0 overflowed.
        return if (elapsed < 0L || elapsed >= run.seconds) run.length else curve.distance(Math.multiplyExact(elapsed, 1_000L))
    }

    /** `GameWorld.saturating(_:plus:)`. */
    private fun saturating(time: GameTime, seconds: Long): GameTime =
        GameTime(EmptyRunPlatNetwork.sumOrNull(time.seconds, seconds) ?: if (seconds < 0L) Long.MIN_VALUE else Long.MAX_VALUE)

    /** How far [train] goes in the [seconds] after [start] (`travelShare(of:from:memo:)`). */
    fun travelShare(train: DeadlockDetTrain, start: GameTime, seconds: Long): Long {
        val run = train.times?.run
        if (train.execution is EmptyRunPlatExecution.TravellingToStop && run != null) {
            val curve = curve(run, train.performance) ?: return 0L
            return distance(run, curve, start, saturating(start, seconds))
        }
        val second = start.secondOfMinute
        return TrainMovementEngine.distance(train.movementRate, second, second + seconds)
    }

    private class Sweep(val train: DeadlockDetTrain, val traversals: Set<InterlockingTraversal>)

    /**
     * How far each train of a line with real runs may go on, at most, until the
     * minute [start] is in ends: the world's allowances as they stand after
     * (`assessSpacing(from:memo:)`, decisions 248, 527 and 805).
     */
    fun assessSpacing(world: DepotEngine.World, start: GameTime, loops: DepotEngine.PassingLoops): Map<Long, DepotEngine.SpacingAllowance> {
        if (!spacingApplies(world)) return emptyMap()
        val minuteEnd = GameTime.SECONDS_PER_MINUTE - start.secondOfMinute
        val (real, others) = world.trains.filter { it.position != null && it.movementRate > 0L }
            .partition { it.execution is EmptyRunPlatExecution.TravellingToStop && world.followsRealTimetable(it) }
        // An allowance holds while its train goes on for the same call.
        val allowances = LinkedHashMap<Long, DepotEngine.SpacingAllowance>()
        for ((id, allowance) in world.spacingAllowances) {
            val execution = real.firstOrNull { it.id == id }?.execution as? EmptyRunPlatExecution.TravellingToStop ?: continue
            if (execution.stop == allowance.stop && execution.cycle == allowance.cycle) allowances[id] = allowance
        }
        val candidates = real.filter { it.id !in allowances }
        if (candidates.isEmpty()) return allowances
        val index = spacingIndex(world)
        val ways = HashMap<Long, Way>()
        // Where each train may be in the rest of the minute: the traversals its
        // body is on, and those ahead of it it may reach.
        fun sweep(train: DeadlockDetTrain, left: Long): Set<InterlockingTraversal> {
            val mine = ways.getOrPut(train.id) { way(world, train) }
            val reach = minOf(left, travelShare(train, start, minuteEnd))
            val swept = LinkedHashSet(mine.body)
            for (traversal in mine.order) {
                if (traversal in mine.body) continue
                val at = mine.starts[traversal]
                if (at == null || at >= reach) break
                swept += traversal
            }
            return swept
        }
        val sweeps = ArrayList<Sweep>()
        for (train in others) sweeps += Sweep(train, sweep(train, Long.MAX_VALUE))
        for (train in real) allowances[train.id]?.let { sweeps += Sweep(train, sweep(train, it.left)) }
        // Decision 805: as a minute begins, of the trains that wait for each
        // other in a ring one goes first.
        var waived = emptyMap<Long, Long>()
        if (start.isWholeMinute && candidates.size > 1) {
            val rings = SpacingRingWorld(world.isTrafficControlEnabled, world.lines.any { it.runs.isNotEmpty() }, world.trains.map(::ringTrain))
            val ops = object : SpacingRingOps {
                override fun heldUp(train: SpacingRingTrain, within: Long, waiving: Long?): SpacingRingHeldUp? =
                    heldUp(world, requireNotNull(world.train(train.id)), within, loops, index, ways, waiving = waiving)
            }
            waived = SpacingRingEngine.releasesFromRings(rings, SpacingRingEngine.spacingStands(rings, ops), ops) {
                travelShare(requireNotNull(world.train(it.id)), start, minuteEnd)
            }
        }
        for (train in candidates.sortedBy { it.id }) {
            val execution = train.execution as EmptyRunPlatExecution.TravellingToStop
            val reach = travelShare(train, start, minuteEnd)
            var left = if (reach > 0L) heldUp(world, train, reach, loops, index, ways, waiving = waived[train.id])?.clear ?: Long.MAX_VALUE else Long.MAX_VALUE
            val mine = ways.getOrPut(train.id) { way(world, train) }
            ahead@ for (traversal in mine.order) {
                if (traversal in mine.body) continue
                val at = mine.starts[traversal]
                if (at == null || at >= minOf(reach, left)) break
                for (other in sweeps) {
                    val theirs = ways.getOrPut(other.train.id) { way(world, other.train) }
                    // Decision 2606: not for a train standing without a
                    // service, which would never clear it, as [heldUp] lets
                    // it through: it stood here for good.
                    if (other.train.execution != null && reversed(traversal) in other.traversals) {
                        // Short of all the track its way shares with that
                        // one's, the other way round.
                        val shared = mine.order.firstOrNull { theirs.starts[reversed(it)] != null }
                        // Decision 527: on that track already, it goes on.
                        if (shared != null && shared in mine.body) continue
                        val near = shared?.let { mine.starts[it] } ?: at
                        left = minOf(left, maxOf(0L, near))
                        break@ahead
                    }
                    // Ahead of it on its way, it stops short of that one's
                    // tail; from another way, that one may get there first.
                    if (traversal in other.traversals && mine.order.none { it in theirs.body }) {
                        left = minOf(left, maxOf(0L, at))
                        break@ahead
                    }
                }
            }
            allowances[train.id] = DepotEngine.SpacingAllowance(left, execution.stop, execution.cycle)
            sweeps += Sweep(train, sweep(train, left))
        }
        return allowances
    }

    private fun ringTrain(train: DeadlockDetTrain): SpacingRingTrain = SpacingRingTrain(
        id = train.id,
        isPlaced = train.position != null,
        movementRate = train.movementRate,
        execution = when (val execution = train.execution) {
            null -> null
            is EmptyRunPlatExecution.WaitingAtStop -> SpacingRingExecution.WaitingAtStop(execution.stop, execution.cycle)
            is EmptyRunPlatExecution.TravellingToStop -> SpacingRingExecution.TravellingToStop(execution.stop, execution.cycle)
        },
    )

    /**
     * How far [train] may go on, up to [distance], the train it stops short of
     * and why; `null` when nothing is that near or the rule does not apply
     * (`heldUp(_:within:near:ways:yielding:waiving:)`, decisions 228, 283, 801
     * and 805).
     *
     * [ways] keeps each train's way; with [yielding] off it does not let a
     * faster train behind pass first; [waiving] is a train whose turn before
     * this one is waived.
     */
    fun heldUp(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        distance: Long,
        loops: DepotEngine.PassingLoops,
        index: Map<Long, List<Long>>? = null,
        ways: MutableMap<Long, Way> = HashMap(),
        yielding: Boolean = true,
        waiving: Long? = null,
    ): SpacingRingHeldUp? {
        val position = train.position
        if (world.isTrafficControlEnabled || distance <= 0L || position == null || world.network.edge(position.traversal.edge) == null ||
            !world.followsRealTimetable(train)
        ) {
            return null
        }
        val (traversal, offset) = position
        // Nothing to do when no other train is near its way.
        if (index != null) {
            fun others(edge: Long): Boolean = index[edge]?.any { it != train.id } == true
            if (!others(traversal.edge) && train.trailEdges.none(::others) && lookahead(world, train).none(::others)) return null
        }
        val mine = ways.getOrPut(train.id) { way(world, train) }
        val starts = mine.starts
        // Whether it is still leaving the platform of its last call.
        var leaving = false
        val execution = train.execution
        if (execution is EmptyRunPlatExecution.TravellingToStop) {
            DepotEngine.callBefore(execution.stop, execution.cycle, train)?.let { (stop, _) ->
                val platforms = world.network.platformsOf(train.timetable[stop].station).mapTo(HashSet()) { it.edge }
                leaving = mine.body.any { it.edge in platforms }
            }
        }
        var held: SpacingRingHeldUp? = null
        fun hold(clear: Long, by: Long, why: SpacingRingHold) {
            if (clear < (held?.clear ?: Long.MAX_VALUE)) held = SpacingRingHeldUp(clear, by, why)
        }
        val near = index?.let { found -> mine.edges.flatMapTo(HashSet()) { found[it].orEmpty() } }
        for (other in world.trains) {
            if (other.id == train.id || (near != null && other.id !in near)) continue
            // Only a train on or bound for one of its edges.
            val head = other.position?.traversal ?: continue
            if (head.edge !in mine.edges && other.trailEdges.none { it in mine.edges } && lookahead(world, other).none { it in mine.edges }) continue
            // Behind a train going the same way.
            val body = world.bodyStretches(other)
            for (part in body) {
                // Ahead of its head: on its own traversal, only what reaches
                // beyond it; not on the track its body is on behind it.
                val start = starts[part.traversal] ?: continue
                if (part.traversal != traversal && part.traversal in mine.body) continue
                if (part.traversal == traversal && part.to <= offset) continue
                val gap = maxOf(0L, Math.addExact(start, part.from))
                if (gap < distance) hold(gap, other.id, SpacingRingHold.BEHIND)
            }
            // The rest needs its way where it meets this one's within
            // [distance].
            val reach = mine.order.takeWhile { (starts[it] ?: Long.MAX_VALUE) < distance }
            if (reach.isEmpty()) continue
            val theirEdges = HashSet(other.trailEdges)
            theirEdges += head.edge
            theirEdges += lookahead(world, other)
            for (part in body) theirEdges += part.traversal.edge
            if (reach.none { it.edge in theirEdges }) continue
            val theirs = ways.getOrPut(other.id) { way(world, other) }
            // Still leaving its platform: short of where it joins the way of a
            // train coming up behind it, to let it pass first. Decision 801:
            // not for one that stands held by a third train.
            if (yielding && other.id != waiving && leaving && other.execution is EmptyRunPlatExecution.TravellingToStop &&
                other.movementRate > 0L && mine.body.none { theirs.starts[it] != null }
            ) {
                val joins = mine.order.firstOrNull { it !in mine.body && (theirs.starts[it] ?: -1L) > 0L }
                val at = joins?.let { starts[it] }
                val far = joins?.let { theirs.starts[it] }
                if (at != null && far != null && at < distance && catches(world, train, at, other, far) &&
                    !isPassedAtItsNextCall(world, train, at, other, far, loops) &&
                    (world.passesHeldTrains || !standsHeld(world, other, distance, loops, index, ways, train.id))
                ) {
                    hold(at, other.id, SpacingRingHold.PASSING)
                    continue
                }
            }
            // Short of the track it shares with a train coming towards it,
            // unless it is on that track already.
            if (other.execution == null) continue
            val shared = mine.order.firstOrNull { theirs.starts[reversed(it)] != null } ?: continue
            if (shared in mine.body) continue
            val at = starts[shared] ?: continue
            if (at >= distance) continue
            val meeting = theirs.order.filter { starts[reversed(it)] != null }
            val onTrack = meeting.any { it in theirs.body }
            if (!onTrack) {
                // Decision 805: its turn waived, this one goes first.
                if (other.id == waiving) continue
                // Not on it yet: it lets one nearer go first.
                val far = meeting.mapNotNull { theirs.starts[it] }.minOrNull() ?: continue
                if (far > at || (far == at && other.id >= train.id)) continue
            }
            hold(at, other.id, if (onTrack) SpacingRingHold.ONCOMING_ON_TRACK else SpacingRingHold.ONCOMING_NEARER)
        }
        return held
    }

    /** Decision 801: whether [other] stands held by a train other than [train]. */
    private fun standsHeld(
        world: DepotEngine.World,
        other: DeadlockDetTrain,
        distance: Long,
        loops: DepotEngine.PassingLoops,
        index: Map<Long, List<Long>>?,
        ways: MutableMap<Long, Way>,
        train: Long,
    ): Boolean = heldUp(world, other, distance, loops, index, ways, yielding = false)?.let { it.clear == 0L && it.by != train } ?: false

    /**
     * The traversals of [train]'s way, in order, and where each begins from its
     * head, up to its [lookahead]; those its body is on; and their edges
     * (`way(of:)`).
     */
    fun way(world: DepotEngine.World, train: DeadlockDetTrain): Way {
        val (traversal, offset) = train.position ?: return Way()
        val length = world.network.edge(traversal.edge)?.length ?: return Way()
        val order = ArrayList<InterlockingTraversal>()
        val starts = LinkedHashMap<InterlockingTraversal, Long>()
        for (part in world.bodyStretches(train)) {
            if (part.traversal in starts) continue
            starts[part.traversal] = part.from - part.to
            order += part.traversal
        }
        val body = order.toSet()
        starts[traversal] = -offset
        var arrival = traversal
        var reach = length - offset
        for (edge in lookahead(world, train)) {
            val (entry, entered) = world.network.networkEntry(arrival, edge) ?: break
            if (entry !in starts) {
                starts[entry] = reach
                order += entry
            }
            reach = Math.addExact(reach, entered)
            arrival = entry
        }
        return Way(order, starts, body, starts.keys.mapTo(LinkedHashSet()) { it.edge })
    }

    // endregion

    // region Free platforms

    /** How far along a path the way to another platform turns off it. */
    private data class Cut(val index: Int, val traversal: InterlockingTraversal, val distance: Long)

    /** The next call and the way on to it a platform's own way on must join. */
    private data class Rejoining(val next: Long, val way: Set<InterlockingTraversal>)

    private data class Onward(val traversal: InterlockingTraversal, val start: Long)

    /**
     * [path], the way [train] (leaving for its timetable entry [stop] of
     * [cycle] at station [id]) would go from [start], changed to end at another
     * of the station's platforms when another train is due on its own; `null`
     * when it may stay as it is, or no better platform is reached
     * (`freePlatformPath(_:from:toStation:for:next:among:memo:)`, decisions 228,
     * 283, 518 and 740).
     */
    fun freePlatformPath(
        world: DepotEngine.World,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        id: Long,
        train: DeadlockDetTrain,
        stop: Int,
        cycle: Long,
        among: Set<Long>? = null,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): EmptyRunPlatPath? {
        val network = world.network
        val (first, offset) = start
        val found = DepotEngine.platformWaits(world, id, train, DepotEngine.platformTimes(world, train, stop, cycle, memo, paths), memo, paths) ?: return null
        val waits = LinkedHashMap(found)
        val target = (path.traversals.lastOrNull() ?: first).edge
        // Decision 283: taken while another train comes out along its track
        // towards this one, until a while after now.
        if (trainLeavingTowards(world, train, listOf(first) + path.traversals, memo) != null) {
            val until = EmptyRunPlatNetwork.sumOrNull(world.now.seconds, DepotEngine.PLATFORM_CLEARANCE) ?: Long.MAX_VALUE
            waits[target] = maxOf(waits[target] ?: 0L, until)
        }
        val own = waits[target] ?: 0L
        // Decision 518: a train that goes on from the call keeps off the track
        // a train passing the station takes, and stands beside it.
        val after = train.callAfter(stop, cycle)
        val calling = if (after != null) callingPlatforms(world, id) else emptySet()
        if (own <= 0L && (after == null || target in calling)) return null
        // The last node of [path] at least [PLATFORM_APPROACH] short of its end.
        var reached = (network.edge(first.edge)?.length ?: 0L) - offset
        var cut: Cut? = null
        if (path.distance - reached >= PLATFORM_APPROACH) cut = Cut(-1, first, reached)
        for ((index, traversal) in path.traversals.dropLast(1).withIndex()) {
            val length = network.edge(traversal.edge)?.length ?: return null
            reached = Math.addExact(reached, length)
            if (path.distance - reached < PLATFORM_APPROACH) break
            cut = Cut(index, traversal, reached)
        }
        // Decision 740: of a leg's list of platforms, when it names one.
        val all = network.berths(id, train.length).filter { among == null || it.traversal.edge in among }
        if (after == null) return freestPath(world, path, start, id, train, all, waits, own, cut, null, null, null, memo, paths)
        // Decision 518: the through track is the platform the shortest way from
        // there reaches.
        val turning = cut?.let { place -> network.edge(place.traversal.edge)?.let { EmptyRunPlatPosition(place.traversal, it.length) } } ?: start
        val straightPath = throughPath(world, turning, id, train, all.toSet(), memo, paths)
        val straight = straightPath?.let { (it.traversals.lastOrNull() ?: turning.traversal).edge }
        if (own <= 0L && target != straight) return null
        val beside = all.filter { it.traversal.edge != straight || it.traversal.edge in calling }
        // Beside it only where the way on from there joins the through track's
        // way on, as a loop does.
        var rejoining: Rejoining? = null
        if (straightPath != null && stop in train.timetable.indices && !train.timetable[stop].reverses && after.first in train.timetable.indices) {
            val next = train.timetable[after.first].station
            onwardWay(world, straightPath, turning.traversal, next, train.length, memo, paths)
                ?.let { way -> rejoining = Rejoining(next, way.mapTo(HashSet()) { it.traversal }) }
        }
        // Decision 2576: on double track (where the approach before the branch
        // or the rejoin onward is one-way), a train continuing through an
        // intermediate station keeps off track its line plans only the other
        // way (`against`) — including trying its own through track before
        // borrowing the opposing track. On a high-speed line it never borrows
        // the opposing track; on a conventional line it falls back to an
        // opposing platform only when every same-direction platform is taken.
        var against: Set<InterlockingTraversal>? = null
        if (rejoining != null) {
            val line = world.lines.firstOrNull { train.id in it.trains }
            if (line != null) {
                val key = DepotEngine.LineAgainstQuery(line.id, train.length)
                val known = memo.against.getOrPut(key) { paths.oneWayAgainst(world, line, train.length) }
                if (known.isNotEmpty() && path.traversals.none { it in known }) against = known
            }
        }
        freestPath(world, path, start, id, train, beside, waits, maxOf(own, 1L), cut, straight, rejoining, against, memo, paths)?.let { return it }
        if (own <= 1L) return null
        freestPath(world, path, start, id, train, all, waits, own, cut, null, rejoining, against, memo, paths)?.let { return it }
        if (against == null || runsOnAHighSpeedLine(world, train)) return null
        return freestPath(world, path, start, id, train, all, waits, own, cut, null, rejoining, null, memo, paths)
    }

    /**
     * The way from [start] along the through track of station [id]: the
     * shortest to one of [berths]; for a train of a high-speed line (decision
     * 2354), the shortest to one that is not on a passing loop, where the
     * station has one (`throughPath(from:toStation:for:among:memo:)`).
     */
    private fun throughPath(
        world: DepotEngine.World,
        start: EmptyRunPlatPosition,
        id: Long,
        train: DeadlockDetTrain,
        berths: Set<EmptyRunPlatBerth>,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): EmptyRunPlatPath? {
        val shortest = paths.path(world, start, id, train.length, berths, keepingLeft = true, memo = memo)
        val last = shortest?.traversals?.lastOrNull() ?: return shortest
        if (!runsOnAHighSpeedLine(world, train) || !isPassingLoop(world, last.edge, memo, paths)) return shortest
        val through = berths.filterTo(LinkedHashSet()) { !isPassingLoop(world, it.traversal.edge, memo, paths) }
        if (through.isEmpty()) return shortest
        return paths.path(world, start, id, train.length, through, keepingLeft = true, memo = memo) ?: shortest
    }

    /**
     * Decision 2354: whether [train], bound for [target] to call there and go
     * on, is to take the through track at a station of a high-speed line,
     * though it has loops: one may have come free since it was sent there
     * (`isKeptOffItsLoop(_:boundFor:stop:cycle:memo:)`).
     */
    private fun isKeptOffItsLoop(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        target: Long,
        execution: EmptyRunPlatExecution.TravellingToStop,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): Boolean = runsOnAHighSpeedLine(world, train) && train.callAfter(execution.stop, execution.cycle) != null &&
        !isPassingLoop(world, target, memo, paths) && target !in callingPlatforms(world, train.timetable[execution.stop].station)

    /** Whether [train] serves a high-speed line (decision 168, `runsOnAHighSpeedLine(_:)`). */
    private fun runsOnAHighSpeedLine(world: DepotEngine.World, train: DeadlockDetTrain): Boolean =
        world.lines.any { it.isHighSpeed && train.id in it.trains }

    /** `isPassingLoop(edge:)`, kept in [memo]. */
    private fun isPassingLoop(world: DepotEngine.World, edge: Long, memo: DepotEngine.Memo, paths: DepotEngine.Paths): Boolean =
        memo.passingLoops.getOrPut(edge) { paths.isPassingLoop(world, edge) }

    /** The way to the one of [berths] free soonest, sooner than [own] (the private `freePlatformPath(_:from:toStation:for:among:waits:below:cut:across:rejoining:memo:)`). */
    private fun freestPath(
        world: DepotEngine.World,
        path: EmptyRunPlatPath,
        start: EmptyRunPlatPosition,
        id: Long,
        train: DeadlockDetTrain,
        berths: List<EmptyRunPlatBerth>,
        waits: Map<Long, Long>,
        own: Long,
        cut: Cut?,
        across: Long?,
        rejoining: Rejoining?,
        against: Set<InterlockingTraversal>?,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): EmptyRunPlatPath? {
        val first = start.traversal
        val length = cut?.let { world.network.edge(it.traversal.edge)?.length }
        for (limit in waits.values.toSortedSet()) {
            if (limit >= own) break
            var eligible = berths.filterTo(LinkedHashSet()) { (waits[it.traversal.edge] ?: Long.MAX_VALUE) <= limit }.toSet()
            // Decision 283: nor one another train is coming out of towards it.
            while (eligible.isNotEmpty()) {
                val found = if (cut != null && length != null) {
                    val rest = paths.path(world, EmptyRunPlatPosition(cut.traversal, length), id, train.length, eligible, keepingLeft = true, memo = memo) ?: break
                    EmptyRunPlatPath(path.traversals.take(cut.index + 1) + rest.traversals, rest.end, Math.addExact(cut.distance, rest.distance))
                } else {
                    paths.path(world, start, id, train.length, eligible, keepingLeft = true, memo = memo) ?: break
                }
                val along = listOf(first) + found.traversals
                val crosses = across != null && along.dropLast(1).any { it.edge == across }
                val rejoined = rejoining?.let { rejoinedTraversal(world, found, first, it, train.length, memo, paths) }
                val strays = rejoining != null && rejoined == null
                val wrongWay = if (against != null && found.traversals.any { it in against }) {
                    // On a single-track passing loop, both the approach before
                    // the branch and the exit where it rejoins are two-way
                    // (neither reversed is in [against]), so both platforms
                    // serve the same single-track corridor.
                    val branch = (listOf(first) + path.traversals).zip(along).takeWhile { (a, b) -> a == b }.lastOrNull()?.first
                    (branch != null && reversed(branch) in against) ||
                        (rejoined != null && reversed(rejoined) in against)
                } else {
                    false
                }
                if (!crosses && !strays && !wrongWay && trainLeavingTowards(world, train, along, memo) == null) return found
                val reached = along.last().edge
                eligible = eligible.filterTo(LinkedHashSet()) { it.traversal.edge != reached }
            }
        }
        return null
    }

    private fun rejoinedTraversal(
        world: DepotEngine.World,
        found: EmptyRunPlatPath,
        first: InterlockingTraversal,
        rejoining: Rejoining,
        length: Long,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): InterlockingTraversal? {
        val way = onwardWay(world, found, first, rejoining.next, length, memo, paths) ?: return null
        return way.firstOrNull { it.start <= PLATFORM_APPROACH && it.traversal in rejoining.way }?.traversal
    }

    /** The way a train standing where [path] ends goes on to station [next], and how far each traversal begins (`onwardWay(after:from:to:length:memo:)`). */
    private fun onwardWay(
        world: DepotEngine.World,
        path: EmptyRunPlatPath,
        first: InterlockingTraversal,
        next: Long,
        length: Long,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): List<Onward>? {
        val standing = path.traversals.lastOrNull() ?: first
        val edge = world.network.edge(standing.edge) ?: return null
        val offset = path.end ?: edge.length
        val onward = paths.path(world, EmptyRunPlatPosition(standing, offset), next, length, memo = memo) ?: return null
        var start = edge.length - offset
        return onward.traversals.map { traversal ->
            Onward(traversal, start).also { start = EmptyRunPlatNetwork.sumOrNull(start, world.network.edge(traversal.edge)?.length ?: 0L) ?: Long.MAX_VALUE }
        }
    }

    /** Decisions 518 and 755: the edges of station [id]'s platforms that the lines of real runs name for their calls there (`callingPlatforms(of:)`). */
    fun callingPlatforms(world: DepotEngine.World, id: Long): Set<Long> {
        val edges = LinkedHashSet<Long>()
        for (line in world.lines) {
            if (line.runs.isEmpty()) continue
            for (preference in line.service.routePreferences) {
                if (preference.platform.station != id) continue
                (preference.platformList ?: listOf(preference.platform)).forEach { edges += it.edge }
            }
        }
        return edges
    }

    private fun bodyEdges(world: DepotEngine.World, travelling: Boolean): Set<Long> {
        val edges = LinkedHashSet<Long>()
        if (!spacingApplies(world)) return edges
        for (train in world.trains) {
            if ((train.execution is EmptyRunPlatExecution.TravellingToStop) == travelling) edges += world.bodyEdges(train)
        }
        return edges
    }

    /** The edges trains stand on, or are on without travelling to a call (`standingEdges()`). */
    fun standingEdges(world: DepotEngine.World): Set<Long> = bodyEdges(world, travelling = false)

    /** The edges trains travelling to a call are on (`movingEdges()`). */
    fun movingEdges(world: DepotEngine.World): Set<Long> = bodyEdges(world, travelling = true)

    /**
     * The way to another of its call's platforms for [train], on its way, when
     * another train stands on the one it is bound for or is coming out of it
     * towards this one, and a better one is free, or (decision 2354) it is bound
     * for the through track of a high-speed line's station and one of its loops
     * has come free; `null` when it keeps its way
     * (`freePlatformOnTheWay(of:standing:moving:memo:)`).
     */
    fun freePlatformOnTheWay(
        world: DepotEngine.World,
        train: DeadlockDetTrain,
        standing: Set<Long>,
        moving: Set<Long>,
        memo: DepotEngine.Memo,
        paths: DepotEngine.Paths,
    ): EmptyRunPlatPath? {
        val execution = train.execution as? EmptyRunPlatExecution.TravellingToStop
        val position = train.position
        if (world.isTrafficControlEnabled || execution == null || position == null) return null
        val (traversal, offset) = position
        val remaining = train.remainingEdges
        val target = remaining.lastOrNull() ?: traversal.edge
        val length = world.network.edge(traversal.edge)?.length ?: return null
        if (!world.followsRealTimetable(train)) return null
        val standsThere = target in standing && world.trains.any { other ->
            other.id != train.id && other.execution !is EmptyRunPlatExecution.TravellingToStop && target in world.bodyEdges(other)
        }
        val keptOffItsLoop = !standsThere && isKeptOffItsLoop(world, train, target, execution, memo, paths)
        if (!standsThere && !keptOffItsLoop && platformTrack(world, target, memo).none { it in moving }) return null
        // Its way as it stands.
        val ahead = world.pathAhead(train)
        if (ahead.size != remaining.size) return null
        if (!standsThere && !keptOffItsLoop && trainLeavingTowards(world, train, listOf(traversal) + ahead, memo) == null) return null
        val lastLength = ahead.lastOrNull()?.let { world.network.edge(it.edge)?.length }
        var distance: Long
        if (lastLength != null) {
            distance = length - offset
            for (part in ahead.dropLast(1)) distance = Math.addExact(distance, world.network.edge(part.edge)?.length ?: 0L)
            distance = Math.addExact(distance, train.movementEnd ?: lastLength)
        } else {
            distance = (train.movementEnd ?: length) - offset
        }
        if (distance <= 0L) return null
        return freePlatformPath(
            world, EmptyRunPlatPath(ahead, train.movementEnd, distance), position, train.timetable[execution.stop].station,
            train, execution.stop, execution.cycle, memo = memo, paths = paths,
        )
    }

    /** Whether [train], just set off, should wait where it is for its platform to come free (`waitsForPlatform(_:)`). */
    fun waitsForPlatform(world: DepotEngine.World, train: DeadlockDetTrain, memo: DepotEngine.Memo, yards: DepotEngine.Yards): Boolean {
        val execution = train.execution as? EmptyRunPlatExecution.TravellingToStop
        val position = train.position
        if (world.isTrafficControlEnabled || execution == null || position == null) return false
        val target = train.remainingEdges.lastOrNull() ?: position.traversal.edge
        val times = DepotEngine.platformTimes(world, train, execution.stop, execution.cycle, memo, yards)
        val wait = DepotEngine.platformWaits(world, train.timetable[execution.stop].station, train, times, memo, yards)?.get(target) ?: return false
        if (wait <= 1L || wait == Long.MAX_VALUE) return false
        // Decision 2606: nor one whose train should have left longer ago than that.
        val left = Math.subtractExact(wait, world.now.seconds)
        return left <= PLATFORM_HOLD && left > -PLATFORM_HOLD
    }

    /**
     * How much later [run] would have to have set off for a train that has
     * covered [covered] of it to be where its curve has it at [end], or `null`
     * (`runDelay(_:curve:covered:at:)`).
     */
    fun runDelay(run: ServiceDwellRun, curve: LimitedRunningCurveEngine.RunCurve, covered: Long, end: GameTime): Long? {
        if (end <= run.start) return null
        // The latest second by which the curve has come no farther.
        var low = run.start.seconds
        var high = minOf(end.seconds, saturating(run.start, run.seconds).seconds)
        if (distance(run, curve, run.start, GameTime(low)) > covered) return null
        while (low < high) {
            val middle = low + Math.addExact(Math.subtractExact(high, low), 1L) / 2L
            if (distance(run, curve, run.start, GameTime(middle)) <= covered) low = middle else high = middle - 1L
        }
        return Math.subtractExact(end.seconds, low).takeIf { it > 0L }
    }

    /**
     * Decision 283: the edges of the track a platform on [edge] lies on, up to
     * the first turnout or dead end either way (`platformTrack(of:)`).
     */
    fun platformTrack(world: DepotEngine.World, edge: Long): Set<Long> {
        val track = linkedSetOf(edge)
        val first = world.network.edge(edge) ?: return track
        for (start in longArrayOf(first.from, first.to)) {
            var node = start
            var from = edge
            while (true) {
                val ends = world.network.node(node)?.ends ?: break
                if (ends.size != 2) break
                val next = ends.firstOrNull { it.edge != from }?.edge ?: break
                if (!track.add(next)) break
                val nextEdge = world.network.edge(next) ?: break
                node = if (nextEdge.from == node) nextEdge.to else nextEdge.from
                from = next
            }
        }
        return track
    }

    /** [platformTrack], kept in [memo] (`platformTrack(of:memo:)`, decision 597). */
    fun platformTrack(world: DepotEngine.World, edge: Long, memo: DepotEngine.Memo): Set<Long> =
        memo.platformTracks.getOrPut(edge) { platformTrack(world, edge) }

    /**
     * Decision 283: another train, travelling to a call, on the track of the
     * platform [way] ends at, running along it the other way round, or `null`
     * (`trainLeavingTowards(_:along:memo:)`).
     */
    fun trainLeavingTowards(world: DepotEngine.World, train: DeadlockDetTrain, way: List<InterlockingTraversal>, memo: DepotEngine.Memo): Long? {
        val last = way.lastOrNull() ?: return null
        val track = platformTrack(world, last.edge, memo)
        val into = way.filterTo(HashSet()) { it.edge in track }
        val edges = into.mapTo(HashSet()) { it.edge }
        return world.trains.firstOrNull { other ->
            other.id != train.id && other.execution is EmptyRunPlatExecution.TravellingToStop && world.bodyMayTouch(edges, other) &&
                world.bodyStretches(other).any { reversed(it.traversal) in into }
        }?.id
    }

    // endregion
}
