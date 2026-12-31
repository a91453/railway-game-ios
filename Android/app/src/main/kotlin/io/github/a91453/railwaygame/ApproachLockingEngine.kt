package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2139 (iOS decisions 294, 849, 890, 1071, 1125, 1129, 1145, 1156,
 * 1249, 1674, 1822 and 1911): approach locking, how far along its route a train
 * may hold the track now. A real railway sets the route into a station only as
 * the train comes near it, so a train far from its stop leaves the station's
 * turnouts to the trains that need them meanwhile. A 1:1 port of GameCore's
 * `Railway/ApproachLocking.swift`, with the parts of `BlockSections.swift`,
 * `RouteFollowing.swift`, `RouteResources.swift`, `RouteNeeds.swift`,
 * `CrossingAtALoop.swift` and `RailwayNetwork.swift` it reads.
 *
 * Pure values: a question is asked of an [ApproachLockingWorld] and answered
 * without changing it. What Swift works out from the whole world is given by
 * the caller: a line's shape ([ApproachLockingLine.isSpreadOut] and
 * [ApproachLockingLine.singleHops]), the spans that foul each other, and who
 * holds the track ([ApproachLockingTraffic]). GameCore stays the one authority
 * for every train, and nothing in the app reads this yet. Lengths are `Long`
 * world units, 64 to a metre. A sum past a `Long` throws where it traps in
 * Swift. Change iOS first: the tests read the Swift source.
 */

// region Track

/** Which way along an edge: from its `from` node to its `to` node, or back. */
internal enum class ApproachLockingDirection {
    FORWARD,
    BACKWARD,
    ;

    val reversed: ApproachLockingDirection get() = if (this == FORWARD) BACKWARD else FORWARD
}

/** An edge travelled one way. */
internal data class ApproachLockingTraversal(val edge: Long, val direction: ApproachLockingDirection)

/**
 * A stretch of one edge that a train covers: from [from] to [to], both measured
 * the way it is travelled from its start (`0 <= from <= to <=` its length).
 */
internal data class ApproachLockingStretch(val traversal: ApproachLockingTraversal, val from: Long, val to: Long)

/** A piece of track a train can hold: nodes before spans, each kind in its own order. */
internal sealed interface ApproachLockingResource : Comparable<ApproachLockingResource> {
    data class Node(val node: Long) : ApproachLockingResource

    /** A part of edge [edge], from [start] to [end], measured from the edge's `from` node. */
    data class Span(val edge: Long, val start: Long, val end: Long) : ApproachLockingResource

    override fun compareTo(other: ApproachLockingResource): Int = when (this) {
        is Node -> if (other is Node) node.compareTo(other.node) else -1
        is Span -> if (other is Span) compareValuesBy(this, other, Span::edge, Span::start, Span::end) else 1
    }
}

/** An edge's end at a node, and the edges a train arriving along it may leave by. */
internal data class ApproachLockingNodeEnd(val edge: Long, val exits: List<Long>)

/** A node of the track network, with the ends of the edges that meet there. */
internal data class ApproachLockingNode(val id: Long, val ends: List<ApproachLockingNodeEnd>)

/** An edge of the track network. */
internal data class ApproachLockingEdge(
    val id: Long,
    val from: Long,
    val to: Long,
    val length: Long,
    /** Where the platforms on it start and end, in order along it: its spans are cut there too. */
    val platformEnds: List<Long> = emptyList(),
) {
    /** The node a train going [direction] starts from. */
    fun start(direction: ApproachLockingDirection): Long = if (direction == ApproachLockingDirection.FORWARD) from else to
}

/** The track network, as far as the approach reads it. */
internal data class ApproachLockingNetwork(
    val nodes: List<ApproachLockingNode>,
    val edges: List<ApproachLockingEdge>,
    /** For every span that fouls spans of other edges (tracks too close side by side), those spans. */
    val foulingSpans: Map<ApproachLockingResource.Span, Set<ApproachLockingResource.Span>> = emptyMap(),
) {
    private val nodesById by lazy { nodes.associateBy { it.id } }
    private val edgesById by lazy { edges.associateBy { it.id } }
    private val spansByEdge by lazy { edges.associate { it.id to cutSpans(it) } }

    fun node(id: Long): ApproachLockingNode? = nodesById[id]

    fun edge(id: Long): ApproachLockingEdge? = edgesById[id]

    /** The spans of edge [id], from its `from` node; none when it does not exist. */
    fun spans(id: Long): List<ApproachLockingResource.Span> = spansByEdge[id].orEmpty()

    /**
     * The network's single track: the edges that are the only way between the
     * track on either side of them. Two tracks side by side joined at both ends
     * are each a way round the other and neither is single. The bridges of the
     * graph, found in one walk (Tarjan), whatever order the edges are met in.
     */
    val singleTrack: Set<Long> by lazy { bridges() }

    /**
     * The fewest equal parts no longer than [SPAN_LENGTH] (with `n` parts the
     * `k`-th boundary is at `⌊k × length ÷ n⌋`), cut again at the platforms' ends.
     */
    private fun cutSpans(edge: ApproachLockingEdge): List<ApproachLockingResource.Span> {
        require(edge.length > 0L) { "An edge needs a length" }
        val count = (edge.length + SPAN_LENGTH - 1L) / SPAN_LENGTH
        val boundaries = (0L..count).map { Math.multiplyExact(it, edge.length) / count } + edge.platformEnds
        return boundaries.distinct().sorted().zipWithNext { start, end -> ApproachLockingResource.Span(edge.id, start, end) }
    }

    private class Step(val node: Long, val by: Long?) {
        var tried = 0
    }

    private fun bridges(): Set<Long> {
        val ways = HashMap<Long, MutableList<Pair<Long, Long>>>()
        for (edge in edges) {
            ways.getOrPut(edge.from) { mutableListOf() } += edge.id to edge.to
            ways.getOrPut(edge.to) { mutableListOf() } += edge.id to edge.from
        }
        val met = HashMap<Long, Int>()
        val lowest = HashMap<Long, Int>()
        val single = HashSet<Long>()
        for (start in ways.keys) {
            if (start in met) continue
            lowest[start] = met.size
            met[start] = met.size
            val stack = ArrayDeque(listOf(Step(start, null)))
            while (stack.isNotEmpty()) {
                val top = stack.last()
                val from = ways.getValue(top.node)
                if (top.tried < from.size) {
                    val (edge, to) = from[top.tried]
                    top.tried += 1
                    if (edge == top.by) continue
                    val seen = met[to]
                    if (seen != null) {
                        lowest[top.node] = min(lowest.getValue(top.node), seen)
                    } else {
                        lowest[to] = met.size
                        met[to] = met.size
                        stack.addLast(Step(to, edge))
                    }
                } else {
                    stack.removeLast()
                    val parent = stack.lastOrNull() ?: continue
                    val by = top.by ?: continue
                    val low = lowest.getValue(top.node)
                    lowest[parent.node] = min(lowest.getValue(parent.node), low)
                    if (low > met.getValue(parent.node)) single += by
                }
            }
        }
        return single
    }

    companion object {
        /** The longest a span of an edge is: 16 m. */
        const val SPAN_LENGTH = 1_024L

        /** How far from a node two edges that end there may lie side by side: 16 m. */
        const val JUNCTION_ZONE = 1_024L
    }
}

/**
 * The track some stretches cover, kept as the stretches are: by edge, the
 * parts of it they cover, from its `from` node.
 */
internal data class ApproachLockingCover(
    /** Where stretches reach an end of their edge, and the junctions they foul. */
    val nodes: Set<Long>,
    val windows: Map<Long, List<LongRange>>,
    private val network: ApproachLockingNetwork,
) {
    private fun covers(edge: ApproachLockingEdge, span: ApproachLockingResource.Span): Boolean =
        windows[edge.id].orEmpty().any { window ->
            val a = max(window.first, span.start)
            val b = min(window.last, span.end)
            // Some point of both, strictly between the edge's ends.
            a < b || (a == b && a > 0L && a < edge.length)
        }

    operator fun contains(resource: ApproachLockingResource): Boolean = when (resource) {
        is ApproachLockingResource.Node -> resource.node in nodes
        is ApproachLockingResource.Span -> {
            val edge = network.edge(resource.edge)
            edge != null && covers(edge, resource) && network.spans(edge.id).binarySearch(resource) >= 0
        }
    }

    /** Everything it covers. */
    val resources: Set<ApproachLockingResource>
        get() {
            val resources = HashSet<ApproachLockingResource>()
            nodes.mapTo(resources) { ApproachLockingResource.Node(it) }
            for (id in windows.keys) {
                val edge = network.edge(id) ?: continue
                network.spans(id).filterTo(resources) { covers(edge, it) }
            }
            return resources
        }
}

// endregion

// region Trains and lines

/** Where a train's head is: on an edge, [offset] from where the traversal starts. */
internal data class ApproachLockingPosition(val traversal: ApproachLockingTraversal, val offset: Long)

/** One entry of a train's timetable, as far as the approach reads it. */
internal data class ApproachLockingStop(
    val station: Long,
    /** The game second it is scheduled to leave, in the timetable's first cycle. */
    val departure: Long,
    /** Whether the train turns round as it leaves. */
    val reverses: Boolean = false,
)

/** A timetable entry, by its index, in one cycle of the timetable. */
internal data class ApproachLockingCall(val stop: Int, val cycle: Long = 0L)

/** A train, as far as the approach reads it. */
internal data class ApproachLockingTrain(
    val id: Long,
    /** From its head to its tail. */
    val length: Long,
    /** `null` for an unplaced train. */
    val position: ApproachLockingPosition?,
    /** The edges its body lies on behind the head's, nearest first. */
    val trailEdges: List<Long> = emptyList(),
    /** The edges of its path after the one it left on; it is on the [cursor]-th of them (0: still on the one it left on). */
    val edges: List<Long> = emptyList(),
    val cursor: Int = 0,
    val timetable: List<ApproachLockingStop> = emptyList(),
    /** How often the timetable repeats, in seconds; `null` when it runs once. */
    val timetablePeriod: Long? = null,
    /** The call it is travelling to; `null` when it waits at a stop or runs no service. */
    val travellingTo: ApproachLockingCall? = null,
    /** Whether it runs empty. */
    val isDeadheading: Boolean = false,
    /** The track it has reserved, in resource order. */
    val reservation: List<ApproachLockingResource> = emptyList(),
) {
    /**
     * The call it makes after [call]: the next entry of the same cycle, or the
     * first of the next while its times fit; otherwise `null`: it is complete.
     */
    fun callAfter(call: ApproachLockingCall): ApproachLockingCall? {
        if (call.stop + 1 < timetable.size) return ApproachLockingCall(call.stop + 1, call.cycle)
        val period = timetablePeriod ?: return null
        val lastCycle = Math.subtractExact(Long.MAX_VALUE, timetable.last().departure) / period
        return if (call.cycle < lastCycle) ApproachLockingCall(0, call.cycle + 1L) else null
    }
}

/** One call of a run, in seconds of its service day. */
internal data class ApproachLockingRunTime(val arrival: Long, val departure: Long)

/** One train of a line's timetable, from stop [from] to stop [to] (indices into the line's stops). */
internal data class ApproachLockingRun(
    val from: Int,
    val to: Int,
    val times: List<ApproachLockingRunTime>,
    /** The stops it runs through without calling. */
    val passes: List<Int> = emptyList(),
    /** Whether it goes a way round a ring (Swift's `way` is not `nil`). */
    val goesRound: Boolean = false,
) {
    /** Whether it runs the whole of [line], end to end (decision 849). */
    fun isWhole(line: ApproachLockingLine): Boolean = !goesRound && min(from, to) == 0 && max(from, to) == line.stops.size - 1
}

/** A line, as far as the approach reads it. */
internal data class ApproachLockingLine(
    val stops: List<Long>,
    val trains: List<Long>,
    val runs: List<ApproachLockingRun> = emptyList(),
    val isHighSpeed: Boolean = false,
    /** GameCore's `isSpreadOut(_:memo:)`: whether its trains run far enough apart for decision 1911's rules. */
    val isSpreadOut: Boolean = false,
    /** GameCore's `singleHops(of:memo:)`: between each stop and the next, whether the way is single track. */
    val singleHops: List<Boolean> = emptyList(),
) {
    /** Whether it runs a timetable rather than a headway. */
    val hasRuns: Boolean get() = runs.isNotEmpty()

    /**
     * Decision 890: whether every run that does not run the whole length only
     * takes a train out of a station between the ends before the first whole
     * run the same way calls there, or into one after the last; never a short
     * run turning back there in the day.
     */
    val shortRunsOnlyAtDayEdges: Boolean
        get() {
            val last = stops.size - 1
            if (last < 2) return false
            // The first and last whole run each way: `true` up the line.
            val first = HashMap<Boolean, ApproachLockingRun>()
            val final = HashMap<Boolean, ApproachLockingRun>()
            for (run in runs) {
                if (!run.isWhole(this) || run.times.size != stops.size) continue
                val up = run.from < run.to
                val departure = run.times[0].departure
                if (first[up]?.let { departure < it.times[0].departure } != false) first[up] = run
                if (final[up]?.let { departure > it.times[0].departure } != false) final[up] = run
            }
            // When `run`, whole, calls at stop `stop`.
            fun call(run: ApproachLockingRun, stop: Int) = run.times[if (run.from < run.to) stop else last - stop]
            return runs.all { run ->
                if (run.isWhole(this)) return@all true
                if (run.goesRound || run.from == run.to) return@all false
                val earliest = first[run.from < run.to] ?: return@all false
                val latest = final[run.from < run.to] ?: return@all false
                val leaving = run.times.firstOrNull() ?: return@all false
                val arriving = run.times.last()
                val outOk = run.from == 0 || run.from == last || leaving.departure <= call(earliest, run.from).departure
                val inOk = run.to == 0 || run.to == last || arriving.arrival >= call(latest, run.to).arrival
                outOk && inOk
            }
        }
}

/** The parts of a world the approach reads. */
internal data class ApproachLockingWorld(
    val network: ApproachLockingNetwork,
    val lines: List<ApproachLockingLine>,
    /** Every station, and whether it is a depot. */
    val stations: Map<Long, Boolean>,
    val isTrafficControlEnabled: Boolean,
    val blockSections: Boolean,
) {
    /** The line with runs that has train [id]. */
    fun lineWithRuns(id: Long): ApproachLockingLine? = lines.firstOrNull { it.hasRuns && id in it.trains }
}

// endregion

// region Routes

/** A train's route from its head, and what the track to any distance along it adds to. */
internal data class ApproachLockingEnvelopes(
    /** The route's stretches, from the head on. */
    val stretches: List<ApproachLockingStretch>,
    /** What the train stands on and the junctions its body fouls. */
    val base: Set<ApproachLockingResource>,
) {
    /** How far from the head each stretch ends (saturating). */
    val ends: List<Long> = buildList {
        var end = 0L
        for (stretch in stretches) {
            val run = stretch.to - stretch.from
            end = if (end > Long.MAX_VALUE - run) Long.MAX_VALUE else end + run
            add(end)
        }
    }

    /** The length of the route. */
    val length: Long get() = ends.lastOrNull() ?: 0L

    /** How far from the head stretch [index] starts. */
    fun start(index: Int): Long = if (index == 0) 0L else ends[index - 1]
}

/** How far a train following another holds its route, [left] from its head (GameCore's `authority(of:)`). */
internal data class ApproachLockingAuthority(val left: Long, val envelopes: ApproachLockingEnvelopes)

/** What the other trains do with the track a train needs: GameCore's answers, given by the caller. */
internal interface ApproachLockingTraffic {
    /** The lowest numbered train other than [except] that holds, fouls or waits for track of [cover]. */
    fun holder(cover: ApproachLockingCover, except: Long): Long?

    /** Whether [candidate]'s way along [stretches] is a single line's track, run the other way too. */
    fun runsOnSingleTrack(candidate: ApproachLockingTrain, stretches: List<ApproachLockingStretch>): Boolean

    /** [candidate] following the trains that hold track of [route], no farther than [limit]; `null` if it may not. */
    fun following(
        candidate: ApproachLockingTrain,
        route: ApproachLockingCover,
        limit: Long,
        envelopes: ApproachLockingEnvelopes,
        advancingBehindStanding: Boolean,
    ): ApproachLockingTrain?
}

/** A train with the reservation traffic control gives it, or the train that holds track it needs. */
internal sealed interface ApproachLockingReserving {
    data class Granted(val train: ApproachLockingTrain) : ApproachLockingReserving

    data class Held(val by: Long) : ApproachLockingReserving
}

// endregion

/** How far along its route a train may hold the track, and what it claims beyond. */
internal object ApproachLockingEngine {
    /** How near its stop a service of a line with runs comes before it takes the rest of its route: 14 km. */
    const val APPROACH_REACH = 896_000L

    /** How much of its route at least such a service leaves untaken while it is farther than that: 4 km. */
    const val APPROACH_HOLD = 256_000L

    /** How far ahead of its head a service on a long leg holds its route (decision 1125). */
    const val APPROACH_AHEAD = APPROACH_REACH

    /** How little of its route ahead such a train holds before it takes more: 7 km (decision 1125). */
    const val APPROACH_REFILL = APPROACH_AHEAD / 2L

    /** How far ahead of a train setting off on a long leg of double track its way must be free: 28 km (decision 1911). */
    const val SET_OFF_REACH = 2L * APPROACH_AHEAD

    /** How near its home signal a service comes before it takes the rest of its route, at most: 1 km (decision 849). */
    const val HOME_REACH = 64_000L

    /** The shortest way to the first junction before a stop that still has a home signal: 750 m (decision 1129). */
    const val SHORTEST_HOME_LEG = 48_000L

    /** How far before its stop a junction counts as the station's throat: 1 km (decision 849). */
    const val THROAT_REACH = 64_000L

    /** The length of a block section: 1.5 km (decision 212). */
    const val BLOCK_LENGTH = 96_000L

    /** Single track in one piece at least this long is single track, not a terminal's own: 3 km. */
    const val SINGLE_STRETCH = 192_000L

    // region The approach (decision 294)

    /**
     * How far along its route [train] may hold now, or `null` when it may hold
     * all of it. With block sections, a service of a line with runs travelling
     * to a stop more than [APPROACH_REACH] away holds it only to the last block
     * boundary [APPROACH_HOLD] or more short of the stop, and no more than
     * [APPROACH_AHEAD] ahead; nearer, or without block sections, to its home
     * signal ([homeLimit]) or, on a high-speed or spread out line's long leg,
     * [longLegLimit].
     */
    fun approachLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (!world.isTrafficControlEnabled || train.travellingTo == null || envelopes.length == Long.MAX_VALUE) return null
        if (!world.blockSections) return longLegLimit(world, train, envelopes) ?: homeLimit(world, train, envelopes)
        if (!followsRealTimetable(world, train)) return null
        if (envelopes.length <= APPROACH_REACH) return homeLimit(world, train, envelopes)
        val end = approachEnd(world, train, envelopes) ?: return null
        val ahead = blockBoundary(world.network, envelopes, APPROACH_AHEAD)
        return if (ahead >= 1L) min(ahead, end) else end
    }

    /**
     * Where the approach of a long leg's stop begins: the last block boundary
     * [APPROACH_HOLD] or more short of it. `null` for a train with no long leg,
     * or without such a boundary beyond its head.
     */
    fun approachEnd(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (!world.isTrafficControlEnabled || !world.blockSections || train.travellingTo == null || envelopes.length == Long.MAX_VALUE ||
            !followsRealTimetable(world, train) || envelopes.length <= APPROACH_REACH
        ) {
            return null
        }
        return blockBoundary(world.network, envelopes, envelopes.length - APPROACH_HOLD).takeIf { it >= 1L }
    }

    /**
     * The approach limit that keeps [train], holding [held] of its route along
     * [envelopes], now: a long leg's any (where it takes more only once it holds
     * less than [APPROACH_REFILL]), a home signal's without block sections only
     * one it holds as far as already.
     */
    fun approachLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, held: Long, envelopes: ApproachLockingEnvelopes): Long? {
        if (world.isTrafficControlEnabled) {
            longLegLimit(world, train, envelopes)?.let { return if (held in APPROACH_REFILL..<it) held else it }
        }
        val limit = approachLimit(world, train, envelopes) ?: return null
        if (world.blockSections && held in APPROACH_REFILL..<limit) {
            val end = approachEnd(world, train, envelopes)
            if (end != null && limit < end) return held
        }
        return limit.takeIf { world.blockSections || held >= it }
    }

    /**
     * [candidate], about to set off, with its route held only to [taking] when
     * it is free as far as [limit]; or, [following], as far as the trains ahead
     * leave it short of that; or the train holding track it needs. Over single
     * track it follows none (decision 1674). On a spread out line with no single
     * track ahead its way must be free no farther than [SET_OFF_REACH]
     * (decision 1911).
     */
    fun reservingApproach(
        world: ApproachLockingWorld,
        candidate: ApproachLockingTrain,
        envelopes: ApproachLockingEnvelopes,
        limit: Long,
        taking: Long,
        following: Boolean,
        traffic: ApproachLockingTraffic,
        advancingBehindStanding: Boolean = false,
    ): ApproachLockingReserving {
        var reach = limit
        if (reach > SET_OFF_REACH && isOnASpreadOutLine(world, candidate) && !singleTrackAhead(world.network, envelopes)) {
            val near = blockBoundary(world.network, envelopes, SET_OFF_REACH)
            if (near >= 1L) reach = max(taking, min(reach, near))
        }
        val stretches = approachStretches(world.network, candidate, envelopes, reach)
        val approach = cover(world.network, stretches)
        val holder = traffic.holder(approach, candidate.id)
        if (holder == null) {
            val resources = if (taking < reach) authorityEnvelope(world.network, envelopes, taking) else approach.resources
            return ApproachLockingReserving.Granted(candidate.copy(reservation = resources.sorted()))
        }
        if (following && !traffic.runsOnSingleTrack(candidate, stretches)) {
            traffic.following(candidate, approach, if (advancingBehindStanding) taking else reach, envelopes, advancingBehindStanding)
                ?.let { return ApproachLockingReserving.Granted(it) }
        }
        return ApproachLockingReserving.Held(holder)
    }

    /** What [train] covers from its tail to [distance] along [envelopes]: its body, then its route as far as that. */
    fun approachStretches(
        network: ApproachLockingNetwork,
        train: ApproachLockingTrain,
        envelopes: ApproachLockingEnvelopes,
        distance: Long,
    ): List<ApproachLockingStretch> = bodyStretches(network, train) + stretchesTo(envelopes, distance)

    // endregion

    // region The home signal (decision 849)

    /**
     * How near its home signal a train that left [distance] before it comes,
     * without block sections, before it takes the rest of its route:
     * [HOME_REACH], or a third of [distance] when that is less (decision 1129).
     */
    fun homeReach(distance: Long): Long = min(HOME_REACH, distance / 3L)

    /**
     * How far along its route [train] may hold now, or `null` when it may hold
     * all of it: short of the station's throat, while that is more than its
     * reach away. Only a service turning back or ending at the stop, on a line
     * whose runs all call at every stop and run its whole length, or run short
     * only at the day's edges (decision 890); and with block sections an empty
     * run to a station that is no depot (decision 1249).
     */
    fun homeLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (train.isDeadheading) return pullOutHomeLimit(world, train, envelopes)
        val call = train.travellingTo ?: return null
        val stop = train.timetable[call.stop]
        if (!stop.reverses && train.callAfter(call) != null) return null
        if (world.blockSections && startedBeyondApproachReach(world.network, train, envelopes.length)) return null
        val line = world.lineWithRuns(train.id) ?: return null
        if (line.runs.any { it.passes.isNotEmpty() }) return null
        if (!line.runs.all { it.isWhole(line) }) {
            val atAnEnd = line.stops.firstOrNull() == stop.station || line.stops.lastOrNull() == stop.station
            if (!atAnEnd || !line.shortRunsOnlyAtDayEdges) return null
        }
        // With block sections the fixed kilometre stays (decision 1129).
        if (world.blockSections) return throatLimit(world.network, envelopes)
        val limit = throat(world.network, envelopes) ?: return null
        val distance = Math.addExact(limit, travelledOnLeg(world.network, train, Long.MAX_VALUE))
        return limit.takeIf { distance > SHORTEST_HOME_LEG && it > homeReach(distance) }
    }

    /** [homeLimit] of an empty run to a station that is no depot, with block sections (decision 1249). */
    private fun pullOutHomeLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (!world.blockSections) return null
        val call = train.travellingTo ?: return null
        if (train.callAfter(call) != null) return null
        if (world.stations[train.timetable[call.stop].station] != false) return null
        if (startedBeyondApproachReach(world.network, train, envelopes.length)) return null
        val line = world.lineWithRuns(train.id) ?: return null
        if (line.runs.any { it.passes.isNotEmpty() }) return null
        return throatLimit(world.network, envelopes)
    }

    /** The station's throat when it lies farther than [HOME_REACH] ahead (with block sections). */
    private fun throatLimit(network: ApproachLockingNetwork, envelopes: ApproachLockingEnvelopes): Long? {
        if (envelopes.length <= HOME_REACH + ApproachLockingNetwork.JUNCTION_ZONE) return null
        return throat(network, envelopes)?.takeIf { it > HOME_REACH }
    }

    /**
     * The first junction or crossing along [envelopes] within [THROAT_REACH] of
     * the stop: how far ahead a train must stop to stand clear of it.
     */
    private fun throat(network: ApproachLockingNetwork, envelopes: ApproachLockingEnvelopes): Long? {
        val length = envelopes.length
        val window = length - THROAT_REACH
        val first = envelopes.ends.indexOfFirst { it > window }
        if (first < 0) return null
        for (index in first..envelopes.stretches.lastIndex) {
            val along = throatPoint(network, envelopes.stretches[index], envelopes.stretches.getOrNull(index + 1)) ?: continue
            val at = Math.addExact(envelopes.start(index), along)
            if (at in window..<length) return at
        }
        return null
    }

    /** How far [train] has come along its current leg, from the start of the edge it left on, counted no farther than [cap]. */
    private fun travelledOnLeg(network: ApproachLockingNetwork, train: ApproachLockingTrain, cap: Long): Long {
        val position = train.position ?: return 0L
        val length = network.edge(position.traversal.edge)?.length ?: return 0L
        // As Swift counts it: on an edge travelled backward, what is left of it rather than what is behind.
        var total = if (position.traversal.direction == ApproachLockingDirection.FORWARD) position.offset else length - position.offset
        // The edge before the cursor is the one the train is on already.
        for (edge in train.edges.take(max(0, train.cursor - 1))) {
            if (total > cap) break
            total = Math.addExact(total, network.edge(edge)?.length ?: 0L)
        }
        return total
    }

    /** Whether [train]'s current leg started farther than [APPROACH_REACH] from its stop, [remaining] ahead. */
    private fun startedBeyondApproachReach(network: ApproachLockingNetwork, train: ApproachLockingTrain, remaining: Long): Boolean {
        if (train.position == null) return false
        return Math.addExact(remaining, travelledOnLeg(network, train, APPROACH_REACH - remaining)) > APPROACH_REACH
    }

    /**
     * The farthest a train may go along [stretch], from its start, without
     * fouling a junction or crossing on it: short of the first span that fouls
     * another edge's, or [ApproachLockingNetwork.JUNCTION_ZONE] short of its end
     * where that is a node it, or [next], fouls; `null` when it fouls neither.
     */
    private fun throatPoint(network: ApproachLockingNetwork, stretch: ApproachLockingStretch, next: ApproachLockingStretch?): Long? {
        val edge = network.edge(stretch.traversal.edge) ?: return null
        val forward = stretch.traversal.direction == ApproachLockingDirection.FORWARD
        var point: Long? = null
        if (network.foulingSpans.isNotEmpty()) {
            for (span in network.spans(edge.id)) {
                if (span !in network.foulingSpans) continue
                // The span the way the train travels it.
                val low = if (forward) span.start else edge.length - span.end
                val high = if (forward) span.end else edge.length - span.start
                if (high <= stretch.from || low > stretch.to) continue
                point = min(point ?: Long.MAX_VALUE, max(low, stretch.from) - stretch.from - 1L)
            }
        }
        if (stretch.to == edge.length) {
            val node = if (forward) edge.to else edge.from
            if (isFoulingEnd(network, edge.id, node) || (next != null && isFoulingEnd(network, next.traversal.edge, node))) {
                point = min(point ?: Long.MAX_VALUE, stretch.to - stretch.from - ApproachLockingNetwork.JUNCTION_ZONE)
            }
        }
        return point
    }

    /** [homeLimit] of [train] when it holds its route that far. */
    fun homeLimitHeld(world: ApproachLockingWorld, train: ApproachLockingTrain, held: Long, envelopes: ApproachLockingEnvelopes): Long? =
        homeLimit(world, train, envelopes)?.takeIf { held >= it }

    /**
     * Whether [train] holds its route as far as its approach limit lets it, and
     * so waits for nothing but its nearing its stop. [authority] is `null` for a
     * train that holds its whole route.
     */
    fun holdsToItsApproach(world: ApproachLockingWorld, train: ApproachLockingTrain, authority: ApproachLockingAuthority?): Boolean {
        if (world.blockSections || authority == null) return false
        val (left, envelopes) = authority
        if (longLegLimit(world, train, envelopes) == null) return approachLimit(world, train, left, envelopes) != null
        return !singleTrackAhead(world.network, envelopes) || homeLimitHeld(world, train, left, envelopes) != null
    }

    /**
     * What [train], holding [authority] short of its route's end, claims without
     * block sections: its whole route, for which this is `null`; or, held at its
     * home signal, only its route as far as that and the berth it will stand at.
     * So too an empty train following another into a depot while it is still far
     * from the throat (decisions 1071 and 1145), but on a line with runs that
     * pass stations (decision 1156).
     */
    fun claimCover(world: ApproachLockingWorld, train: ApproachLockingTrain, authority: ApproachLockingAuthority): ApproachLockingCover? {
        val (left, envelopes) = authority
        val signal = if (longLegLimit(world, train, envelopes) == null) {
            approachLimit(world, train, left, envelopes)
        } else {
            homeLimitHeld(world, train, left, envelopes)
        }
        val limit = signal ?: depotThroat(world, train, envelopes) ?: return null
        val berth = bodyStretches(world.network, arrived(train, envelopes))
        return cover(world.network, approachStretches(world.network, train, envelopes, limit) + berth)
    }

    /** The throat of the depot empty [train] is bound for, without block sections, while it is farther than its reach. */
    private fun depotThroat(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (world.blockSections || !train.isDeadheading) return null
        val call = train.travellingTo ?: return null
        if (world.stations[train.timetable[call.stop].station] != true || runsPassStations(world, train)) return null
        val limit = throat(world.network, envelopes) ?: return null
        return limit.takeIf { it > homeReach(Math.addExact(it, travelledOnLeg(world.network, train, Long.MAX_VALUE))) }
    }

    // endregion

    // region Long legs without block sections (decisions 1822 and 1911)

    /**
     * How far along its route [train] may hold it now, and claim it when it
     * follows others, without block sections: a service of a high-speed line,
     * or of a spread out one with no single track between its stops, its stop
     * more than [APPROACH_REACH] away, to the last block boundary within that
     * reach. `null` for any other train.
     */
    fun longLegLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): Long? {
        if (world.blockSections || envelopes.length <= APPROACH_REACH || envelopes.length == Long.MAX_VALUE || train.travellingTo == null) {
            return null
        }
        val line = world.lineWithRuns(train.id) ?: return null
        if (!line.isHighSpeed && (!line.isSpreadOut || true in line.singleHops)) return null
        return blockBoundary(world.network, envelopes, APPROACH_REACH).takeIf { it >= 1L }
    }

    /**
     * How far along its route [train], holding [authority] short of its end,
     * claims it: as far as [longLegLimit], or what it holds already when that is
     * more. `null` for a train that does not bind, and with single track ahead,
     * where the whole claim keeps trains from meeting head-on.
     */
    fun claimLimit(world: ApproachLockingWorld, train: ApproachLockingTrain, authority: ApproachLockingAuthority): Long? {
        val limit = longLegLimit(world, train, authority.envelopes) ?: return null
        if (singleTrackAhead(world.network, authority.envelopes)) return null
        return max(limit, authority.left)
    }

    /** Whether the route runs over single track in one piece of [SINGLE_STRETCH] or more. */
    fun singleTrackAhead(network: ApproachLockingNetwork, envelopes: ApproachLockingEnvelopes): Boolean {
        val singles = network.singleTrack
        if (singles.isEmpty()) return false
        var piece = 0L
        for (stretch in envelopes.stretches) {
            piece = if (stretch.traversal.edge in singles) Math.addExact(piece, stretch.to - stretch.from) else 0L
            if (piece >= SINGLE_STRETCH) return true
        }
        return false
    }

    /** Whether [train] is of a line with runs, some of which pass stations (decision 1156). */
    fun runsPassStations(world: ApproachLockingWorld, train: ApproachLockingTrain): Boolean =
        world.lineWithRuns(train.id)?.runs.orEmpty().any { it.passes.isNotEmpty() }

    private fun followsRealTimetable(world: ApproachLockingWorld, train: ApproachLockingTrain): Boolean =
        world.lineWithRuns(train.id) != null

    private fun isOnASpreadOutLine(world: ApproachLockingWorld, train: ApproachLockingTrain): Boolean =
        world.lines.firstOrNull { train.id in it.trains }?.isSpreadOut == true

    // endregion

    // region Blocks (decision 212)

    /**
     * The farthest block boundary along the route, measured from the head, at
     * or before [distance]; 0 when there is none beyond the head.
     */
    fun blockBoundary(network: ApproachLockingNetwork, envelopes: ApproachLockingEnvelopes, distance: Long): Long {
        if (distance <= 0L || envelopes.stretches.isEmpty()) return 0L
        val last = endIndex(envelopes, distance)
        val reach = min(distance, envelopes.length)
        for (index in last downTo 0) {
            val start = envelopes.start(index)
            val limit = (if (index == last) reach else envelopes.ends[index]) - start
            lastBoundary(network, envelopes.stretches[index], limit)?.let { return Math.addExact(start, it) }
        }
        return 0L
    }

    /** The largest block boundary on [stretch] up to [limit] from its start. */
    private fun lastBoundary(network: ApproachLockingNetwork, stretch: ApproachLockingStretch, limit: Long): Long? {
        val edge = network.edge(stretch.traversal.edge) ?: return null
        val forward = stretch.traversal.direction == ApproachLockingDirection.FORWARD
        val length = edge.length
        val low = stretch.from
        val high = if (limit >= stretch.to - low) stretch.to else low + limit
        if (low > high) return null
        // A stretch's own ends bound a block only where its edge ends too.
        val most = if (stretch.to == length) high else min(high, stretch.to - 1L)
        val least = if (low == 0L) 0L else low + 1L
        if (least > most) return null

        fun bounds(point: Long) = isBlockBoundary(network, edge, if (forward) point else length - point)

        if (most == length && bounds(length)) return length - low
        if (forward) {
            var point = min(most, length - 1L) / BLOCK_LENGTH * BLOCK_LENGTH
            while (point >= max(least, BLOCK_LENGTH)) {
                if (bounds(point)) return point - low
                point -= BLOCK_LENGTH
            }
        } else {
            // Blocks are counted from the edge's `from` node: `block` before its end this way.
            var block = (max(1L, length - most) + BLOCK_LENGTH - 1L) / BLOCK_LENGTH * BLOCK_LENGTH
            while (block <= min(length - 1L, length - least)) {
                if (bounds(length - block)) return length - block - low
                block += BLOCK_LENGTH
            }
        }
        return if (least == 0L && bounds(0L)) 0L - low else null
    }

    /**
     * Whether [chainage] along [edge], from its `from` node, bounds a block: an
     * end of the edge or a whole number of [BLOCK_LENGTH], never at a junction
     * or close to one, nor where a train standing there would foul another track.
     */
    private fun isBlockBoundary(network: ApproachLockingNetwork, edge: ApproachLockingEdge, chainage: Long): Boolean {
        fun isJunction(node: Long) = (network.node(node)?.ends?.size ?: 0) > 2
        if (isJunction(edge.from) && chainage < ApproachLockingNetwork.JUNCTION_ZONE) return false
        if (isJunction(edge.to) && edge.length - chainage < ApproachLockingNetwork.JUNCTION_ZONE) return false
        if (chainage != 0L && chainage != edge.length && chainage % BLOCK_LENGTH != 0L) return false
        if (network.foulingSpans.isEmpty()) return true
        return network.spans(edge.id).none { it.start <= chainage && chainage <= it.end && !network.foulingSpans[it].isNullOrEmpty() }
    }

    // endregion

    // region The track of a route

    /** [train]'s route along [stretches], with what its body holds. */
    fun envelopes(network: ApproachLockingNetwork, train: ApproachLockingTrain, stretches: List<ApproachLockingStretch>) =
        ApproachLockingEnvelopes(stretches, cover(network, bodyStretches(network, train)).resources)

    /** The track a train needs to go on [distance] along [envelopes]: what it stands on, and its route as far as that. */
    fun authorityEnvelope(network: ApproachLockingNetwork, envelopes: ApproachLockingEnvelopes, distance: Long): Set<ApproachLockingResource> =
        envelopes.base + cover(network, stretchesTo(envelopes, distance)).resources

    /** The track [stretches] cover, with the junctions they come close enough to foul. */
    fun cover(network: ApproachLockingNetwork, stretches: List<ApproachLockingStretch>): ApproachLockingCover {
        val nodes = HashSet<Long>()
        val windows = HashMap<Long, MutableList<LongRange>>()
        for (stretch in stretches) {
            val edge = network.edge(stretch.traversal.edge) ?: continue
            val forward = stretch.traversal.direction == ApproachLockingDirection.FORWARD
            val low = if (forward) stretch.from else edge.length - stretch.to
            val high = if (forward) stretch.to else edge.length - stretch.from
            if (low == 0L || (low < ApproachLockingNetwork.JUNCTION_ZONE && isFoulingEnd(network, edge.id, edge.from))) nodes += edge.from
            if (high == edge.length || (edge.length - high < ApproachLockingNetwork.JUNCTION_ZONE && isFoulingEnd(network, edge.id, edge.to))) {
                nodes += edge.to
            }
            windows.getOrPut(edge.id) { mutableListOf() } += low..high
        }
        return ApproachLockingCover(nodes, windows, network)
    }

    /**
     * The stretches [train] covers from its head back to its tail: the head's
     * edge, then its body's, nearest first. Only the head's when its trail does
     * not lead back from there.
     */
    fun bodyStretches(network: ApproachLockingNetwork, train: ApproachLockingTrain): List<ApproachLockingStretch> {
        val (head, offset) = train.position ?: return emptyList()
        val headEdge = network.edge(head.edge) ?: return emptyList()
        val first = ApproachLockingStretch(head, max(0L, offset - train.length), offset)
        val behind = mutableListOf<ApproachLockingStretch>()
        var remaining = train.length - offset
        var node = headEdge.start(head.direction)
        for (id in train.trailEdges) {
            val edge = network.edge(id) ?: return listOf(first)
            // The way that ends at `node`: the reverse of the one leaving it, `from` first.
            val direction = when (node) {
                edge.from -> ApproachLockingDirection.BACKWARD
                edge.to -> ApproachLockingDirection.FORWARD
                else -> return listOf(first)
            }
            node = edge.start(direction)
            if (remaining <= 0L) continue
            behind += ApproachLockingStretch(ApproachLockingTraversal(id, direction), max(0L, edge.length - remaining), edge.length)
            remaining -= edge.length
        }
        return listOf(first) + behind
    }

    /** [train] with its head where its route ends. Its trail stays as it was, as in Swift. */
    private fun arrived(train: ApproachLockingTrain, envelopes: ApproachLockingEnvelopes): ApproachLockingTrain {
        val last = envelopes.stretches.lastOrNull() ?: return train
        return train.copy(position = ApproachLockingPosition(last.traversal, last.to))
    }

    /** The stretch [distance] ends in: the first always, even for no distance. */
    private fun endIndex(envelopes: ApproachLockingEnvelopes, distance: Long): Int =
        envelopes.ends.indexOfFirst { distance <= it }.let { if (it < 0) envelopes.stretches.lastIndex else it }

    /** The route's stretches as far as [distance], the last as far as it goes. */
    private fun stretchesTo(envelopes: ApproachLockingEnvelopes, distance: Long): List<ApproachLockingStretch> {
        if (envelopes.stretches.isEmpty()) return emptyList()
        val index = endIndex(envelopes, distance)
        val stretch = envelopes.stretches[index]
        val along = min(stretch.to - stretch.from, max(distance - envelopes.start(index), 0L))
        return envelopes.stretches.take(index) + stretch.copy(to = stretch.from + along)
    }

    /**
     * Whether edge [edge]'s end at node [node] is a fouling end: another edge
     * ends there that it does not join, as a turnout's branches or a crossing's
     * lines do. A plain node, a dead end and a turnout's stem are not.
     */
    private fun isFoulingEnd(network: ApproachLockingNetwork, edge: Long, node: Long): Boolean {
        val ends = network.node(node)?.ends ?: return false
        val exits = ends.firstOrNull { it.edge == edge }?.exits ?: return false
        return ends.any { it.edge != edge && it.edge !in exits }
    }

    // endregion
}
