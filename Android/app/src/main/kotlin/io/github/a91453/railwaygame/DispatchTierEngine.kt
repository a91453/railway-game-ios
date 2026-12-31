package io.github.a91453.railwaygame

import kotlin.math.min

/*
 * Decision 2150 (Android port of decisions 1821 and 1911): the dispatch tier,
 * single-track hop and spread-out line rules of
 * `Sources/GameCore/Railway/DispatchTier.swift`, rule for rule, over plain
 * values.
 *
 * A line is classified as SHORT, MID or LONG solely from its geometry,
 * single-track bridges, high-speed performance and morning-peak timetable
 * (07:00–09:00), never from its identity. Nothing is saved; results are cached
 * in [DispatchTierMemo].
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Where Swift traps on integer overflow this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** Which of three kinds of line a line is dispatched as (`DispatchTier`, decision 1821). */
internal enum class DispatchTier {
    /** Stops closer than 2 km on average, or a ring: metros, trams, city railways. */
    SHORT,

    /** Suburban trunk lines, busy branches, or lines whose journey cannot be driven. */
    MID,

    /** High-speed lines, long single-track lines, and sparse lines with stops 5 km+ apart. */
    LONG,
}

/** One-way track summary of a line over all its stops (`GameWorld.DispatchWay`). */
internal data class DispatchTierWay(
    val legs: Long = 0L,
    val length: Long = 0L,
    val single: Long = 0L,
    val longestSingle: Long = 0L,
)

/** One call of a run, in seconds of its service day (`LineRunTime`). */
internal data class DispatchTierRunTime(
    val arrival: Long,
    val departure: Long,
)

/** One run of a line's timetable (`LineRun`, as read by dispatch tier rules). */
internal data class DispatchTierRun(
    val from: Int,
    val to: Int,
    val times: List<DispatchTierRunTime>,
    val days: Int = EVERY_DAY,
) {
    companion object {
        const val EVERY_DAY: Int = 0b111_1111
    }
}

/** Where a zero-length head stands on the network (`TrainPosition.onEdge`). */
internal data class DispatchTierPosition(
    val traversal: InterlockingTraversal,
    val offset: Long,
)

/** A path along track traversals (`TrainPath`). */
internal data class DispatchTierPath(
    val traversals: List<InterlockingTraversal>,
    val end: Long?,
    val distance: Long,
)

/** One leg of a line's journey (`LineLeg`). */
internal data class DispatchTierLeg(
    val path: DispatchTierPath,
)

/** A line's base service journey (`LineJourney`, as read by dispatch tier rules). */
internal data class DispatchTierJourney(
    val isRing: Boolean,
    val start: DispatchTierPosition,
    val legs: List<DispatchTierLeg>,
    val intermediateTurnbacks: Set<Int> = emptySet(),
)

/** An edge of the track network (`TrackEdge`, as read by single-track bridges and leg lengths). */
internal data class DispatchTierEdge(
    val id: Long,
    val from: Long,
    val to: Long,
    val length: Long,
)

/** The track network with Tarjan bridge detection for single-track edges (`RailwayNetwork` + `singleTrack`). */
internal data class DispatchTierNetwork(val edges: List<DispatchTierEdge>) {
    private val edgesById by lazy { edges.associateBy { it.id } }

    fun edge(id: Long): DispatchTierEdge? = edgesById[id]

    /**
     * Bridges of the undirected edge graph: edges that are the only path
     * between track on either side (`GameWorld.singleTrack(memo:)`).
     */
    val singleTrack: Set<Long> by lazy { bridges() }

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
}

/** A line snapshot as read by dispatch tier rules (`ServiceLine`). */
internal data class DispatchTierLine(
    val id: Long,
    val stops: List<Long>,
    val trains: List<Long> = emptyList(),
    val patternTrains: List<List<Long>> = emptyList(),
    val runs: List<DispatchTierRun> = emptyList(),
    val isRing: Boolean = false,
    val isHighSpeed: Boolean = false,
    val peakTargetHeadwayMinutes: Long? = null,
) {
    val hasRuns: Boolean get() = runs.isNotEmpty()
}

/** Cached line shape properties (`PathMemo.LineShape`). */
internal data class DispatchTierLineShape(
    var tier: DispatchTier? = null,
    var singleHops: List<Boolean>? = null,
    var isSpreadOut: Boolean? = null,
)

/** Mutable cache mirroring `GameWorld.PathMemo` + `DirectionMemo` line lookup. */
internal class DispatchTierMemo {
    var singleTrack: Set<Long>? = null
    val lineShapes: MutableMap<Long, DispatchTierLineShape> = HashMap()
}

/** World snapshot read by dispatch tier rules. */
internal data class DispatchTierWorld(
    val network: DispatchTierNetwork,
    val lines: List<DispatchTierLine>,
    /** Base-service journey (`journey(of: line, service: 0)`) keyed by line ID. */
    val journeys: Map<Long, DispatchTierJourney?> = emptyMap(),
) {
    /**
     * Line train [trainId] is assigned to (its own service or a pattern): the
     * first line with the ID of the first line listing [trainId]
     * (`GameWorld.assignedLine(of:memo:)`).
     */
    fun assignedLine(trainId: Long): DispatchTierLine? {
        val firstIndexById = HashMap<Long, Int>()
        for ((index, line) in lines.withIndex()) {
            val found = firstIndexById.getOrPut(line.id) { index }
            if (trainId in line.trains || line.patternTrains.any { trainId in it }) {
                return lines[found]
            }
        }
        return null
    }
}

/** The dispatch tier and spread-out rules of decisions 1821 and 1911 (`DispatchTier.swift`). */
internal object DispatchTierEngine {
    /** World units in a metre (`WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE: Long = 64L

    /** Average stop spacing strictly below this makes a SHORT line: 2 km (`DispatchTier.shortStopSpacing`). */
    const val SHORT_STOP_SPACING: Long = 2_000L * UNITS_PER_METRE

    /** Average stop spacing at or above this (with sparse peak) makes a LONG line: 5 km (`DispatchTier.longStopSpacing`). */
    const val LONG_STOP_SPACING: Long = 5_000L * UNITS_PER_METRE

    /** Morning-peak median headway at or above this is sparse: 10 minutes (`DispatchTier.sparseHeadway`). */
    const val SPARSE_HEADWAY: Long = 10L * GameTime.SECONDS_PER_MINUTE

    /** Continuous single track of at least this length (and [SINGLE_PER_MILLE] share) makes a LONG line: 3 km. */
    const val SINGLE_STRETCH: Long = 3_000L * UNITS_PER_METRE

    /** Minimum share of single track in thousandths for single-track LONG classification: 100 (10%). */
    const val SINGLE_PER_MILLE: Long = 100L

    /** Morning peak departure window in seconds of the day: 07:00..<09:00 (`DispatchTier.peak`). */
    val PEAK: LongRange = (7L * GameTime.SECONDS_PER_HOUR) until (9L * GameTime.SECONDS_PER_HOUR)

    /** Single track strictly above this between two stops makes the hop single: 1 km (`GameWorld.singleHopTrack`). */
    const val SINGLE_HOP_TRACK: Long = 1_000L * UNITS_PER_METRE

    /** Cached dispatch tier of [line] (`GameWorld.dispatchTier(of:memo:)`). */
    fun dispatchTier(world: DispatchTierWorld, line: DispatchTierLine, memo: DispatchTierMemo = DispatchTierMemo()): DispatchTier {
        memo.lineShapes[line.id]?.tier?.let { return it }
        val tier = workedOutDispatchTier(world, line, memo)
        memo.lineShapes.getOrPut(line.id) { DispatchTierLineShape() }.tier = tier
        return tier
    }

    /**
     * Between each stop of [line] and the next, whether strictly more than
     * [SINGLE_HOP_TRACK] of `leg.path.traversals` is single track
     * (`GameWorld.singleHops(of:memo:)`).
     */
    fun singleHops(world: DispatchTierWorld, line: DispatchTierLine, memo: DispatchTierMemo = DispatchTierMemo()): List<Boolean> {
        memo.lineShapes[line.id]?.singleHops?.let { return it }
        val count = maxOf(0, line.stops.size - 1)
        val hops = MutableList(count) { false }
        val journey = world.journeys[line.id]
        if (journey != null) {
            val singles = singleTrack(world, memo)
            for ((hop, leg) in journey.legs.take(count).withIndex()) {
                var alone = 0L
                for (traversal in leg.path.traversals) {
                    if (traversal.edge in singles) {
                        alone = Math.addExact(alone, world.network.edge(traversal.edge)?.length ?: 0L)
                    }
                }
                hops[hop] = alone > SINGLE_HOP_TRACK
            }
        }
        val result = hops.toList()
        memo.lineShapes.getOrPut(line.id) { DispatchTierLineShape() }.singleHops = result
        return result
    }

    /**
     * Whether [line]'s trains run far enough apart for decision 1911's double-track
     * rules (`GameWorld.isSpreadOut(_:memo:)`).
     */
    fun isSpreadOut(world: DispatchTierWorld, line: DispatchTierLine, memo: DispatchTierMemo = DispatchTierMemo()): Boolean {
        memo.lineShapes[line.id]?.isSpreadOut?.let { return it }
        val spread = line.hasRuns && !line.isRing && !line.isHighSpeed &&
            (dispatchTier(world, line, memo) == DispatchTier.LONG || isSparseAtPeak(line))
        memo.lineShapes.getOrPut(line.id) { DispatchTierLineShape() }.isSpreadOut = spread
        return spread
    }

    /** Whether train [trainId] belongs to a spread-out line (`GameWorld.isOnASpreadOutLine(_:memo:)`). */
    fun isOnASpreadOutLine(world: DispatchTierWorld, trainId: Long, memo: DispatchTierMemo = DispatchTierMemo()): Boolean {
        val line = world.assignedLine(trainId) ?: return false
        return isSpreadOut(world, line, memo)
    }

    /**
     * [line]'s one-way path out from its first stop to its last, or once round
     * a ring, or `null` when its base journey cannot be driven
     * (`GameWorld.dispatchWay(of:memo:)`).
     */
    fun dispatchWay(world: DispatchTierWorld, line: DispatchTierLine, memo: DispatchTierMemo = DispatchTierMemo()): DispatchTierWay? {
        val journey = world.journeys[line.id] ?: return null
        val legs = if (journey.isRing) journey.legs else journey.legs.take(maxOf(0, line.stops.size - 1))
        if (legs.isEmpty()) return null
        val singles = singleTrack(world, memo)
        var length = 0L
        var single = 0L
        var longestSingle = 0L
        var piece = 0L
        var place = journey.start
        for ((index, leg) in legs.withIndex()) {
            if (index in journey.intermediateTurnbacks) {
                val edgeLength = world.network.edge(place.traversal.edge)?.length ?: return null
                place = DispatchTierPosition(
                    traversal = InterlockingTraversal(place.traversal.edge, reverse(place.traversal.direction)),
                    offset = Math.subtractExact(edgeLength, place.offset),
                )
            }
            val first = place.traversal
            val offset = place.offset
            var left = leg.path.distance
            for ((step, traversal) in (listOf(first) + leg.path.traversals).withIndex()) {
                if (left <= 0L) break
                val edge = world.network.edge(traversal.edge) ?: return null
                val run = minOf(left, if (step == 0) Math.subtractExact(edge.length, offset) else edge.length)
                left = Math.subtractExact(left, run)
                length = Math.addExact(length, run)
                if (traversal.edge in singles) {
                    single = Math.addExact(single, run)
                    piece = Math.addExact(piece, run)
                    longestSingle = maxOf(longestSingle, piece)
                } else if (run > 0L) {
                    piece = 0L
                }
            }
            val last = leg.path.traversals.lastOrNull() ?: first
            val end = leg.path.end ?: (world.network.edge(last.edge)?.length ?: return null)
            place = DispatchTierPosition(traversal = last, offset = end)
        }
        return DispatchTierWay(
            legs = legs.size.toLong(),
            length = length,
            single = single,
            longestSingle = longestSingle,
        )
    }

    /**
     * Whether [line]'s trains leave its ends at least [SPARSE_HEADWAY] apart at
     * the morning peak (`GameWorld.isSparseAtPeak(_:)`).
     */
    fun isSparseAtPeak(line: DispatchTierLine): Boolean {
        if (!line.hasRuns) {
            return Math.multiplyExact(line.peakTargetHeadwayMinutes ?: 0L, GameTime.SECONDS_PER_MINUTE) >= SPARSE_HEADWAY
        }
        for (end in listOf(0, line.stops.size - 1)) {
            val leaving = line.runs.filter { run ->
                run.from == end && run.times.firstOrNull()?.let { it.departure in PEAK } == true
            }
            for (weekday in 0 until 7) {
                val departures = leaving
                    .filter { (it.days and (1 shl weekday)) != 0 }
                    .mapNotNull { it.times.firstOrNull()?.departure }
                    .sorted()
                val gaps = departures.zipWithNext { a, b -> Math.subtractExact(b, a) }.sorted()
                if (gaps.isEmpty()) continue
                val twiceMedian = Math.addExact(gaps[(gaps.size - 1) / 2], gaps[gaps.size / 2])
                if (twiceMedian < 2L * SPARSE_HEADWAY) return false
            }
        }
        return true
    }

    private fun workedOutDispatchTier(world: DispatchTierWorld, line: DispatchTierLine, memo: DispatchTierMemo): DispatchTier {
        if (line.isHighSpeed) return DispatchTier.LONG
        val way = dispatchWay(world, line, memo) ?: return DispatchTier.MID
        if (way.longestSingle >= SINGLE_STRETCH &&
            Math.multiplyExact(way.single, 1_000L) >= Math.multiplyExact(way.length, SINGLE_PER_MILLE)
        ) {
            return DispatchTier.LONG
        }
        if (way.length >= Math.multiplyExact(LONG_STOP_SPACING, way.legs) && isSparseAtPeak(line)) {
            return DispatchTier.LONG
        }
        if (line.isRing || way.length < Math.multiplyExact(SHORT_STOP_SPACING, way.legs)) {
            return DispatchTier.SHORT
        }
        return DispatchTier.MID
    }

    private fun singleTrack(world: DispatchTierWorld, memo: DispatchTierMemo): Set<Long> =
        memo.singleTrack ?: world.network.singleTrack.also { memo.singleTrack = it }

    private fun reverse(direction: InterlockingDirection): InterlockingDirection = when (direction) {
        InterlockingDirection.FORWARD -> InterlockingDirection.BACKWARD
        InterlockingDirection.BACKWARD -> InterlockingDirection.FORWARD
    }
}
