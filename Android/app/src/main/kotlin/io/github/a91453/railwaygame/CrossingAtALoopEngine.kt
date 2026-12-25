package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.min

/*
 * Decision 2153 (Android port of decisions 1674, 1752 and 1911): the single-line
 * loop crossing rules of `Sources/GameCore/Railway/CrossingAtALoop.swift`, rule
 * for rule, over plain values.
 *
 * On a single line (more than half of its planned track length is bridge edges
 * in the track graph), a service or depot-bound empty run held on a long leg
 * (> 14 km) sets off for the farthest passing loop ahead whose whole way is
 * free now and where standing conflicts with no train on its way. With block
 * sections on, a single-line service cut off by an opposing follower may also
 * take the loop's other track instead.
 *
 * GameCore stays the only authority for a running game. Mutating Swift methods
 * return an updated value snapshot alongside the moved train ID. All arithmetic
 * uses exact 64-bit integers. Change iOS first: the tests lock the Swift source.
 */

/** A service run curve metadata slice (`ServiceRun`, for `times.run` assignment). */
internal data class LoopCrossingServiceRun(
    val start: GameTime,
    val length: Long,
    val seconds: Long,
)

/** Actual service timing state with optional run (`ServiceTimes`). */
internal data class LoopCrossingServiceTimes(
    val arrival: GameTime,
    val exchangeEnd: GameTime? = null,
    val closing: GameTime? = null,
    val departure: GameTime? = null,
    val run: LoopCrossingServiceRun? = null,
)

/** A line snapshot as read by loop-crossing rules (`ServiceLine`). */
internal data class LoopCrossingLine(
    val id: Long,
    val stops: List<Long>,
    val depots: List<Long> = emptyList(),
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val isRing: Boolean = false,
    val hasRuns: Boolean = false,
    val runDays: List<Long?> = emptyList(),
) {
    val serviceCount: Int get() = 1 + patternTrains.size

    fun trainsOfService(service: Int): List<Long> = if (service == 0) trains else patternTrains[service - 1]
}

/** A train snapshot as read by loop-crossing rules (`Train`). */
internal data class LoopCrossingTrain(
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
    val times: LoopCrossingServiceTimes? = null,
    val isDeadheading: Boolean = false,
    val isStandingAside: Boolean = false,
    val hasTrafficVisits: Boolean = false,
    val reservation: List<LoopCrossingResource> = emptyList(),
) {
    val placement: EmptyRunPlatPlacement?
        get() = position?.let { EmptyRunPlatPlacement(it, trailEdges, length) }

    val remainingEdges: List<Long>
        get() = if (movementEdges.isEmpty()) emptyList() else movementEdges.subList(movementCursor, movementEdges.size)
}

/** Opaque track resource identifier (`TrackResource`: node or span). */
internal sealed interface LoopCrossingResource : Comparable<LoopCrossingResource> {
    data class Node(val node: Long) : LoopCrossingResource
    data class Span(val edge: Long, val start: Long, val end: Long) : LoopCrossingResource

    override fun compareTo(other: LoopCrossingResource): Int = when (this) {
        is Node -> if (other is Node) node.compareTo(other.node) else -1
        is Span -> if (other is Span) compareValuesBy(this, other, Span::edge, Span::start, Span::end) else 1
    }
}

/** Membership test over track resources (`TrackCover`). */
internal fun interface LoopCrossingCover {
    operator fun contains(resource: LoopCrossingResource): Boolean
}

/** Result of reserving or taking a departure (`GameWorld.Reserving`). */
internal sealed interface LoopCrossingReserving {
    data class Granted(val train: LoopCrossingTrain) : LoopCrossingReserving
    data class Held(val by: Long) : LoopCrossingReserving
}

/** Continuation from a passing berth (`passingContinuation(from:to:)`). */
internal data class LoopCrossingContinuation(
    val start: EmptyRunPlatPlacement,
    val path: EmptyRunPlatPath,
)

/** Due run details (`dueRun(of:on:memo:)`). */
internal data class LoopCrossingDueRun(
    val run: Int,
    val day: Long,
    val timetable: List<EmptyRunPlatScheduledStop>,
)

/** Depot entry departure candidate (`runDepotEntry(of:index:memo:)`). */
internal data class LoopCrossingDepotEntry(
    val leaving: LoopCrossingTrain?,
)

/** Selected loop crossing path and total distance through the loop (`crossingPlace` return value). */
internal data class LoopCrossingPlace(
    val path: EmptyRunPlatPath,
    val distance: Long,
)

/** Departure accounting event emitted when a waiting service sets off to cross (`serve(departureOf:from:distance:)`). */
internal data class LoopCrossingServedDeparture(
    val trainId: Long,
    val fromStop: Int,
    val distance: Long,
)

/** Pure result of [CrossingAtALoopEngine.settingOffToCross]. */
internal data class LoopCrossingSetOffResult(
    val world: LoopCrossingWorld,
    val trainId: Long?,
    val loggedArrivalIndex: Int? = null,
    val servedDeparture: LoopCrossingServedDeparture? = null,
)

/** Pure result of [CrossingAtALoopEngine.emptyRunSettingOffForALoop]. */
internal data class LoopCrossingEmptyRunResult(
    val world: LoopCrossingWorld,
    val sent: Boolean,
    val loggedArrivalIndex: Int? = null,
    val servedDeparture: LoopCrossingServedDeparture? = null,
)

/** World snapshot read and transformed by loop-crossing rules. */
internal data class LoopCrossingWorld(
    val network: EmptyRunPlatNetwork,
    val stationIsDepot: Map<Long, Boolean>,
    val lines: List<LoopCrossingLine>,
    val trains: List<LoopCrossingTrain>,
    val now: GameTime,
    val isTrafficControlEnabled: Boolean,
    val blockSections: Boolean = false,
) {
    private val trainIndicesById: Map<Long, Int> by lazy {
        val map = HashMap<Long, Int>(trains.size)
        for (i in trains.indices) map.putIfAbsent(trains[i].id, i)
        map
    }

    fun trainById(id: Long): LoopCrossingTrain? = trainIndicesById[id]?.let { trains[it] }
}

internal data class LoopCrossingLineLengthKey(val line: Long, val length: Long)

/** Mutable per-step cache mirroring `PathMemo` single-track & line lookup caches. */
internal class LoopCrossingMemo {
    var singleTrack: Set<Long>? = null
    val singleLines: MutableMap<LoopCrossingLineLengthKey, Boolean> = HashMap()
    private var cachedLines: List<LoopCrossingLine>? = null
    private val trainLineIndices: MutableMap<Long, Int> = HashMap()

    fun assignedLineIndex(trainId: Long, lines: List<LoopCrossingLine>): Int? {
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

/** World-derived traffic, reservation and routing callbacks for [CrossingAtALoopEngine]. */
internal interface LoopCrossingContext {
    /** Opposing planned traversal sets (`opposingParts(for:memo:).directions`). */
    fun opposingDirections(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): List<Set<InterlockingTraversal>>

    /** Edges used by [line]'s planned services (`plannedEdges(of:length:)`). */
    fun plannedEdges(line: LoopCrossingLine, length: Long): Set<Long>

    /** Opaque blocked-track token for [pathToBerth] (`blockedTrack(except:holders:)`). */
    fun blockedTrack(except: Long, memo: LoopCrossingMemo): Any

    /** Opposing service traversals to avoid (`opposingServiceTraversals(for:memo:)`). */
    fun opposingServiceTraversals(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): Set<InterlockingTraversal>

    /** Route to [berth] at [toStation] avoiding [blocked] and [forbidden]. */
    fun pathToBerth(
        from: EmptyRunPlatPosition,
        toStation: Long,
        length: Long,
        blocked: Any,
        forbidden: Set<InterlockingTraversal>,
        only: EmptyRunPlatBerth,
    ): EmptyRunPlatPath?

    fun passingContinuation(from: EmptyRunPlatPlacement, toStation: Long): LoopCrossingContinuation?

    fun reserving(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving

    fun occupied(standing: LoopCrossingTrain): List<LoopCrossingResource>

    fun envelopeCover(other: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingCover

    fun dueRun(train: LoopCrossingTrain, line: LoopCrossingLine, memo: LoopCrossingMemo): LoopCrossingDueRun? = null

    fun sentOut(train: LoopCrossingTrain, timetable: List<EmptyRunPlatScheduledStop>, memo: LoopCrossingMemo): LoopCrossingTrain? = null

    fun takingDeparture(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving = LoopCrossingReserving.Held(0L)

    fun departureRequest(train: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingTrain? = null

    fun fastestRun(aside: LoopCrossingTrain, distance: Long): LoopCrossingServiceRun? = null

    /** Applies `setOff(index, as: granted)` to [world] and returns the updated world. */
    fun setOff(world: LoopCrossingWorld, index: Int, granted: LoopCrossingTrain): LoopCrossingWorld {
        val updated = world.trains.toMutableList()
        updated[index] = granted
        return world.copy(trains = updated)
    }

    fun runDepotEntryCandidates(line: LoopCrossingLine, memo: LoopCrossingMemo): List<Int> = emptyList()

    fun runDepotEntry(line: LoopCrossingLine, index: Int, memo: LoopCrossingMemo): LoopCrossingDepotEntry? = null

    fun reservingDeparture(leaving: LoopCrossingTrain, memo: LoopCrossingMemo): LoopCrossingReserving = LoopCrossingReserving.Held(0L)

    fun pendingRunStarts(line: LoopCrossingLine, station: Long, memo: LoopCrossingMemo): List<Long> = emptyList()

    fun lateness(trainId: Long): Long? = null

    fun followerCutOff(candidate: LoopCrossingTrain, memo: LoopCrossingMemo): Long? = null

    /** Following train cover by train index (`followingIndex(memo:).entries`). */
    fun followingCovers(memo: LoopCrossingMemo): Map<Int, LoopCrossingCover> = emptyMap()

    fun goesOn(candidate: LoopCrossingTrain, along: EmptyRunPlatPath, stop: Int, memo: LoopCrossingMemo): Boolean = true

    fun rerouted(candidate: LoopCrossingTrain, along: EmptyRunPlatPath, stop: Int, cycle: Long): LoopCrossingTrain =
        CrossingAtALoopEngine.follow(along, candidate)

    /** `resources(covering: stretches) + foulingNodes(covering: stretches)`. */
    fun routeResourcesAndFoulingNodes(stretches: List<EmptyRunPlatStretch>): List<LoopCrossingResource> = emptyList()
}

/** The single-line loop crossing rules of decisions 1674, 1752 and 1911 (`CrossingAtALoop.swift`). */
internal object CrossingAtALoopEngine {
    /** Long-leg approach reach: 14 km (`GameWorld.approachReach`). */
    const val APPROACH_REACH: Long = 896_000L

    /** Long-leg approach hold: 4 km (`GameWorld.approachHold`). */
    const val APPROACH_HOLD: Long = 256_000L

    /** Shared opposing track threshold for single-track crossing: 4 km (`GameWorld.crossingSharedTrack`). */
    const val CROSSING_SHARED_TRACK: Long = APPROACH_HOLD

    /** Maximum detour over default route length: 400 m (`GameWorld.detourAllowance`). */
    const val DETOUR_ALLOWANCE: Long = 25_600L

    /**
     * Whether strictly more than [CROSSING_SHARED_TRACK] of [stretches] is
     * shared in the opposite direction and [candidate]'s line is a single line
     * (`GameWorld.runsOnSingleTrack(_:along:memo:)`).
     */
    fun runsOnSingleTrack(
        world: LoopCrossingWorld,
        candidate: LoopCrossingTrain,
        stretches: List<EmptyRunPlatStretch>,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): Boolean {
        val directions = context.opposingDirections(candidate, memo)
        var shared = 0L
        for (stretch in stretches) {
            if (stretch.to <= stretch.from) continue
            val reverse = EmptyRunPlatNetwork.reverseTraversal(stretch.traversal)
            if (directions.none { reverse in it }) continue
            shared = Math.addExact(shared, stretch.to - stretch.from)
            if (shared <= CROSSING_SHARED_TRACK) continue
            val lineIndex = memo.assignedLineIndex(candidate.id, world.lines) ?: return false
            return isSingleLine(world, world.lines[lineIndex], candidate.length, memo, context)
        }
        return false
    }

    /**
     * Whether strictly more than half of [line]'s planned track length is
     * single-track bridge edges (`GameWorld.isSingleLine(_:length:memo:)`).
     */
    fun isSingleLine(
        world: LoopCrossingWorld,
        line: LoopCrossingLine,
        length: Long,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): Boolean {
        val key = LoopCrossingLineLengthKey(line.id, length)
        memo.singleLines[key]?.let { return it }
        val single = singleTrack(world.network, memo)
        var alone = 0L
        var all = 0L
        for (edge in context.plannedEdges(line, length)) {
            val track = world.network.edge(edge)?.length ?: 0L
            all = Math.addExact(all, track)
            if (edge in single) alone = Math.addExact(alone, track)
        }
        val answer = alone > all - alone
        memo.singleLines[key] = answer
        return answer
    }

    private class TarjanFrame(val node: Long, val by: Long?) {
        var tried: Int = 0
    }

    /**
     * Single-track edges of [network]: the bridges of the undirected edge-node
     * graph, found in one iterative Tarjan pass (`GameWorld.singleTrack(memo:)`).
     */
    fun singleTrack(network: EmptyRunPlatNetwork, memo: LoopCrossingMemo = LoopCrossingMemo()): Set<Long> {
        memo.singleTrack?.let { return it }
        val ways = HashMap<Long, MutableList<Pair<Long, Long>>>()
        for (edge in network.track.edges) {
            ways.getOrPut(edge.from) { mutableListOf() }.add(edge.id to edge.to)
            ways.getOrPut(edge.to) { mutableListOf() }.add(edge.id to edge.from)
        }
        val met = HashMap<Long, Int>()
        val lowest = HashMap<Long, Int>()
        val single = HashSet<Long>()
        var count = 0
        for (start in ways.keys) {
            if (start in met) continue
            val stack = ArrayDeque<TarjanFrame>()
            stack.addLast(TarjanFrame(start, null))
            met[start] = count
            lowest[start] = count
            count += 1
            while (stack.isNotEmpty()) {
                val top = stack.last()
                val from = ways[top.node].orEmpty()
                if (top.tried < from.size) {
                    val (edgeId, toNode) = from[top.tried]
                    top.tried += 1
                    if (edgeId == top.by) continue
                    val seen = met[toNode]
                    if (seen != null) {
                        lowest[top.node] = min(lowest[top.node] ?: seen, seen)
                    } else {
                        met[toNode] = count
                        lowest[toNode] = count
                        count += 1
                        stack.addLast(TarjanFrame(toNode, edgeId))
                    }
                } else {
                    stack.removeLast()
                    val parent = stack.lastOrNull() ?: continue
                    val by = top.by ?: continue
                    val low = lowest[top.node] ?: 0
                    lowest[parent.node] = min(lowest[parent.node] ?: low, low)
                    if (low > (met[parent.node] ?: 0)) single.add(by)
                }
            }
        }
        memo.singleTrack = single
        return single
    }

    /**
     * Farthest passing loop between [standingAt] and [candidate]'s next call on
     * single-track [line] where [candidate] can reserve the whole way now and
     * stand clear of every train on its way (`GameWorld.crossingPlace(for:standingAt:on:memo:)`).
     */
    fun crossingPlace(
        world: LoopCrossingWorld,
        candidate: LoopCrossingTrain,
        standingAt: Long,
        line: LoopCrossingLine,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): LoopCrossingPlace? {
        val exec = candidate.execution as? EmptyRunPlatExecution.TravellingToStop ?: return null
        val start = candidate.placement ?: return null
        val call = candidate.timetable[exec.stop].station
        val from = line.stops.indexOf(standingAt)
        if (from < 0) return null
        val to = line.stops.indexOf(call).takeIf { it >= 0 }
            ?: stopPast(world.network, from, candidate.movementEdges, line)
            ?: return null
        if (abs(to - from) <= 1) return null
        val route = world.network.routeStretches(candidate.position, candidate.remainingEdges, candidate.movementEnd)
        if (!route.moves) return null
        val length = route.stretches.fold(0L) { acc, stretch -> Math.addExact(acc, stretch.to - stretch.from) }
        if (length <= APPROACH_REACH || !runsOnSingleTrack(world, candidate, route.stretches, memo, context)) return null
        val onTheirWay = world.trains.filter { other ->
            other.id != candidate.id && other.position != null && other.execution is EmptyRunPlatExecution.TravellingToStop
        }
        val blocked = context.blockedTrack(candidate.id, memo)
        val forbidden = context.opposingServiceTraversals(candidate, memo)
        val step = if (to > from) -1 else 1
        var place = to + step
        while (place != from) {
            val station = line.stops[place]
            place += step
            if (world.stationIsDepot[station] != false) continue
            val berths = world.network.berths(station, candidate.length)
            if (berths.map { it.traversal.edge }.toSet().size < 2) continue
            var best: LoopCrossingPlace? = null
            for (berth in berths) {
                val way = context.pathToBerth(start.position, station, candidate.length, blocked, forbidden, berth) ?: continue
                if (way.distance <= 0L) continue
                val there = world.network.placementAfter(start, way)
                val next = context.passingContinuation(there, call) ?: continue
                if (next.start != there || !next.path.traversals.all { it !in forbidden }) continue
                val distance = EmptyRunPlatNetwork.sumOrNull(way.distance, next.path.distance) ?: continue
                if (distance > Math.addExact(length, DETOUR_ALLOWANCE) || distance >= (best?.distance ?: Long.MAX_VALUE)) continue
                val routed = follow(way, candidate)
                if (context.reserving(routed, memo) !is LoopCrossingReserving.Granted) continue
                val standing = candidate.copy(
                    position = there.position,
                    trailEdges = there.trailEdges,
                    movementEdges = emptyList(),
                    movementCursor = 0,
                    movementEnd = way.end,
                    reservation = emptyList(),
                )
                val stands = context.occupied(standing)
                if (onTheirWay.any { other ->
                        val cover = context.envelopeCover(other, memo)
                        stands.any { it in cover }
                    }
                ) {
                    continue
                }
                best = LoopCrossingPlace(way, distance)
            }
            if (best != null) return best
        }
        return null
    }

    /**
     * Dispatcher phase once a minute: moves at most one train to a passing loop
     * or puts an idle train on its due run (`GameWorld.settingOffToCross(memo:)`,
     * decisions 1674 and 1911).
     */
    fun settingOffToCross(
        world: LoopCrossingWorld,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): LoopCrossingSetOffResult {
        if (!world.isTrafficControlEnabled) return LoopCrossingSetOffResult(world, null)
        for (index in world.trains.indices) {
            val train = world.trains[index]
            if (train.position == null || train.movementRate <= 0L || !crossesAtLoops(world, train)) continue
            val lineIndex = memo.assignedLineIndex(train.id, world.lines) ?: continue
            val line = world.lines[lineIndex]
            if (!line.hasRuns) continue
            val here = world.network.stationsStoppedAt(train.position, train.remainingEdges, train.movementEnd).firstOrNull() ?: continue
            if (train.execution == null) {
                val due = context.dueRun(train, line, memo)
                val candidate = due?.let { context.sentOut(train, it.timetable, memo) }
                if (due == null || candidate == null) {
                    if (everyTrackIsTaken(world, here, line) && aTrainComesInBeforeOneLeaves(world, here, line, memo, context)) {
                        val emptyResult = emptyRunSettingOffForALoop(world, index, line, here, memo, context)
                        if (emptyResult.sent) {
                            return LoopCrossingSetOffResult(
                                world = emptyResult.world,
                                trainId = train.id,
                                loggedArrivalIndex = emptyResult.loggedArrivalIndex,
                                servedDeparture = emptyResult.servedDeparture,
                            )
                        }
                    }
                    continue
                }
                if (context.takingDeparture(candidate, memo) !is LoopCrossingReserving.Held) continue
                if (crossingPlace(world, candidate, here, line, memo, context) == null) continue
                val updatedTrains = world.trains.toMutableList()
                updatedTrains[index] = train.copy(
                    hasTrafficVisits = false,
                    timetable = due.timetable,
                    timetablePeriod = null,
                    execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
                    isStandingAside = false,
                    times = LoopCrossingServiceTimes(arrival = world.now),
                )
                val updatedLines = world.lines.toMutableList()
                val updatedRunDays = line.runDays.toMutableList()
                while (updatedRunDays.size <= due.run) updatedRunDays.add(null)
                updatedRunDays[due.run] = due.day
                updatedLines[lineIndex] = line.copy(runDays = updatedRunDays)
                return LoopCrossingSetOffResult(
                    world = world.copy(trains = updatedTrains, lines = updatedLines),
                    trainId = train.id,
                    loggedArrivalIndex = index,
                )
            }
            val candidate = context.departureRequest(train, memo) ?: continue
            if (context.takingDeparture(candidate, memo) !is LoopCrossingReserving.Held) continue
            val crossing = crossingPlace(world, candidate, here, line, memo, context) ?: continue
            val followed = follow(crossing.path, candidate)
            val fastest = context.fastestRun(followed, crossing.path.distance)
            val aside = followed.copy(times = followed.times?.copy(run = fastest))
            val granted = (context.reserving(aside, memo) as? LoopCrossingReserving.Granted)?.train ?: continue
            val left = (train.execution as? EmptyRunPlatExecution.WaitingAtStop)?.stop
            val updatedWorld = context.setOff(world, index, granted)
            return LoopCrossingSetOffResult(
                world = updatedWorld,
                trainId = train.id,
                servedDeparture = left?.let { LoopCrossingServedDeparture(train.id, it, crossing.distance) },
            )
        }
        return LoopCrossingSetOffResult(world, null)
    }

    /** Whether [train] is a service or an empty run into a depot (`GameWorld.crossesAtLoops(_:)`). */
    fun crossesAtLoops(world: LoopCrossingWorld, train: LoopCrossingTrain): Boolean =
        !train.isDeadheading ||
            (train.execution != null && train.timetable.lastOrNull()?.let { world.stationIsDepot[it.station] == true } == true)

    /**
     * Sets an idle train at [here] off empty for a loop on its way to a depot
     * (`GameWorld.emptyRunSettingOffForALoop(_:of:from:memo:)`).
     */
    fun emptyRunSettingOffForALoop(
        world: LoopCrossingWorld,
        index: Int,
        line: LoopCrossingLine,
        here: Long,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): LoopCrossingEmptyRunResult {
        val train = world.trains[index]
        val inDepot = line.depots.isNotEmpty() && train.execution == null &&
            line.depots.any { world.network.isStopped(train.position, train.remainingEdges, train.movementEnd, it) }
        if (line.depots.isEmpty() || inDepot) return LoopCrossingEmptyRunResult(world, sent = false)
        if (index !in context.runDepotEntryCandidates(line, memo)) return LoopCrossingEmptyRunResult(world, sent = false)
        val entry = context.runDepotEntry(line, index, memo) ?: return LoopCrossingEmptyRunResult(world, sent = false)
        val rawLeaving = entry.leaving ?: return LoopCrossingEmptyRunResult(world, sent = false)
        if (context.reservingDeparture(rawLeaving, memo) !is LoopCrossingReserving.Held) {
            return LoopCrossingEmptyRunResult(world, sent = false)
        }
        val leaving = rawLeaving.copy(isDeadheading = true)
        val crossing = crossingPlace(world, leaving, here, line, memo, context)
            ?: return LoopCrossingEmptyRunResult(world, sent = false)
        val followed = follow(crossing.path, leaving)
        val fastest = context.fastestRun(followed, crossing.path.distance)
        val aside = followed.copy(times = followed.times?.copy(run = fastest))
        val granted = (context.reserving(aside, memo) as? LoopCrossingReserving.Granted)?.train
            ?: return LoopCrossingEmptyRunResult(world, sent = false)
        val updatedTrains = world.trains.toMutableList()
        updatedTrains[index] = train.copy(
            hasTrafficVisits = false,
            timetable = leaving.timetable,
            timetablePeriod = null,
            execution = EmptyRunPlatExecution.WaitingAtStop(0, 0L),
            isDeadheading = true,
            isStandingAside = false,
            times = LoopCrossingServiceTimes(arrival = world.now),
        )
        val arrivedWorld = world.copy(trains = updatedTrains)
        val finalWorld = context.setOff(arrivedWorld, index, granted)
        return LoopCrossingEmptyRunResult(
            world = finalWorld,
            sent = true,
            loggedArrivalIndex = index,
            servedDeparture = LoopCrossingServedDeparture(granted.id, 0, crossing.distance),
        )
    }

    /**
     * Whether [station], an end of non-ring [line], has a train body on every
     * one of its platform edges (`GameWorld.everyTrackIsTaken(at:of:)`).
     */
    fun everyTrackIsTaken(world: LoopCrossingWorld, station: Long, line: LoopCrossingLine): Boolean {
        if (line.isRing || (station != line.stops.firstOrNull() && station != line.stops.lastOrNull())) return false
        val tracks = world.network.platformsOf(station).map { it.edge }.toSet()
        if (tracks.isEmpty()) return false
        val taken = HashSet<Long>()
        for (other in world.trains) {
            if (other.position == null) continue
            for (stretch in world.network.bodyStretches(other.position, other.trailEdges, other.length)) {
                taken.add(stretch.traversal.edge)
            }
        }
        return tracks.all { it in taken }
    }

    /**
     * Whether an inbound train of [line] is due to end at [station] before the
     * next pending run leaves (or no run is left) (`GameWorld.aTrainComesInBeforeOneLeaves(_:of:memo:)`,
     * decision 1752).
     */
    fun aTrainComesInBeforeOneLeaves(
        world: LoopCrossingWorld,
        station: Long,
        line: LoopCrossingLine,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): Boolean {
        val leaves = context.pendingRunStarts(line, station, memo).minOrNull() ?: return true
        for (id in line.trains) {
            val train = world.trainById(id) ?: continue
            if (train.execution == null || train.position == null) continue
            val last = train.timetable.lastOrNull() ?: continue
            if (last.station != station) continue
            var arrival = last.arrival.seconds
            val late = context.lateness(id)
            if (late != null && late > 0L) {
                arrival = EmptyRunPlatNetwork.saturatingAdd(arrival, late)
            }
            if (arrival <= leaves) return true
        }
        return false
    }

    /**
     * Diverts a single-line block-section service cut off by an opposing
     * follower onto another berth of its stop (`GameWorld.takingTheLoopsOtherTrack(_:stop:cycle:memo:)`,
     * decision 1752).
     */
    fun takingTheLoopsOtherTrack(
        world: LoopCrossingWorld,
        candidate: LoopCrossingTrain,
        stop: Int,
        cycle: Long,
        memo: LoopCrossingMemo,
        context: LoopCrossingContext,
    ): LoopCrossingTrain? {
        if (!world.isTrafficControlEnabled || !world.blockSections) return null
        val position = candidate.position ?: return null
        val lineIndex = memo.assignedLineIndex(candidate.id, world.lines) ?: return null
        val line = world.lines[lineIndex]
        if (!line.hasRuns || !isSingleLine(world, line, candidate.length, memo, context)) return null
        if (context.followerCutOff(candidate, memo) == null) return null
        val station = candidate.timetable[stop].station
        val own = world.network.routeLength(candidate.position, candidate.remainingEdges, candidate.movementEnd)
        val limit = EmptyRunPlatNetwork.sumOrNull(own, DETOUR_ALLOWANCE)
        val blocked = context.blockedTrack(candidate.id, memo)
        val forbidden = context.opposingServiceTraversals(candidate, memo)
        val following = context.followingCovers(memo)
        var bestTrain: LoopCrossingTrain? = null
        var bestDistance = Long.MAX_VALUE
        for (berth in world.network.berths(station, candidate.length)) {
            val way = context.pathToBerth(position, station, candidate.length, blocked, forbidden, berth) ?: continue
            if (way.distance <= 0L || (limit != null && way.distance > limit) || way.distance >= bestDistance) continue
            if (!context.goesOn(candidate, way, stop, memo)) continue
            val other = context.rerouted(candidate, way, stop, cycle)
            val stretches = world.network.routeStretches(other.position, other.remainingEdges, other.movementEnd).stretches
            val track = context.routeResourcesAndFoulingNodes(stretches)
            val clashesFollowing = world.trains.indices.any { place ->
                if (world.trains[place].id == candidate.id) return@any false
                val cover = following[place] ?: return@any false
                track.any { it in cover }
            }
            if (clashesFollowing) continue
            val granted = (context.reserving(other, memo) as? LoopCrossingReserving.Granted)?.train ?: continue
            bestTrain = granted
            bestDistance = way.distance
        }
        return bestTrain
    }

    /**
     * Index in [line]'s stops just past the last stop whose platforms [edges]
     * runs through starting from [from], or `null` (`GameWorld.stopPast(_:along:on:)`).
     */
    fun stopPast(network: EmptyRunPlatNetwork, from: Int, edges: List<Long>, line: LoopCrossingLine): Int? {
        val way = edges.toSet()
        for (step in intArrayOf(1, -1)) {
            var next = from + step
            var last: Int? = null
            while (next in line.stops.indices && network.platformsOf(line.stops[next]).any { it.edge in way }) {
                last = next
                next += step
            }
            if (last != null) return last + step
        }
        return null
    }

    /** Gives [train] [path] as its path from cursor 0 (`GameWorld.follow(_:_:)`). */
    fun follow(path: EmptyRunPlatPath, train: LoopCrossingTrain): LoopCrossingTrain =
        train.copy(
            movementEdges = path.traversals.map { it.edge },
            movementEnd = path.end,
            movementCursor = 0,
        )
}
