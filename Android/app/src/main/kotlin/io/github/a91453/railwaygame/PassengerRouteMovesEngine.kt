package io.github.a91453.railwaygame

/*
 * Decision 2177 (iOS decision 1889): what a passenger can do next on a route
 * graph, in flat arrays, and the least seconds between its places. A 1:1 port
 * of GameCore's `Passenger/PassengerRouteMoves.swift`, with the
 * `PassengerRoute` it builds and the `PassengerRouteGraph.Lookup` it reads from
 * `PassengerRoutes.swift`.
 *
 * The graph is decision 2157's [PaxRouteCacheGraph]. The search for routes
 * ([PaxRouteSearch]) and the bounds that keep it near the routes it is after
 * ([PaxRouteSearches]) read the same moves, so a bound is never above what the
 * search would find.
 *
 * Whole numbers only. GameCore stays the one authority, and nothing in the app
 * reads this yet. Where Swift traps this throws. Change iOS first: the tests
 * read the Swift source.
 */

/** One uninterrupted ride in a planned route (iOS `PassengerRouteLeg`). */
internal data class PaxRouteLeg(
    val ride: PaxJourneyLeg,
    /** Running seconds, with the dwells at the stops between. */
    val rideSeconds: Long,
)

/**
 * A route between stations, its costs in whole minutes (iOS `PassengerRoute`).
 * Each leg starts where the one before ends, or a short walk away.
 */
internal data class PaxRoute(
    val legs: List<PaxRouteLeg>,
    val rideMinutes: Long,
    val waitMinutes: Long,
    val transferSeconds: Long,
    val walkSeconds: Long,
) {
    /** The changes' penalties, rounded up. */
    val transferMinutes: Long get() = PassengerRouteMovesEngine.minutesRoundingUp(transferSeconds, GameTime.SECONDS_PER_MINUTE)

    /** The walks between stations, rounded up. */
    val walkMinutes: Long get() = PassengerRouteMovesEngine.minutesRoundingUp(walkSeconds, GameTime.SECONDS_PER_MINUTE)

    val totalMinutes: Long get() = sum(rideMinutes, waitMinutes, transferMinutes, walkMinutes)

    /** The same before rounding, but for the waits. */
    val totalSeconds: Long
        get() = sum(
            legs.fold(0L) { seconds, leg -> Math.addExact(seconds, leg.rideSeconds) },
            Math.multiplyExact(waitMinutes, GameTime.SECONDS_PER_MINUTE), transferSeconds, walkSeconds,
        )

    /** How often it changes: going on along one line from the same station is no change. */
    val transfers: Int get() = legs.zipWithNext().count { (last, next) -> last.ride.line != next.ride.line || last.ride.to != next.ride.from }

    /** The journey of a passenger from [origin] who takes it, or `null` when it makes none. */
    fun journey(origin: Long): PaxJourney? = PaxJourney.of(origin, legs.map { it.ride })
}

/** The rounding every cost of a route shares. */
internal object PassengerRouteMovesEngine {
    /** [value] ÷ [divisor] rounded up; 0 for nothing or less (iOS `passengerMinutesRoundingUp`). */
    fun minutesRoundingUp(value: Long, divisor: Long): Long = if (value > 0L) 1L + (value - 1L) / divisor else 0L
}

private fun sum(a: Long, b: Long, c: Long = 0L, d: Long = 0L): Long = Math.addExact(Math.addExact(Math.addExact(a, b), c), d)

/** Whole numbers one after another, as many as are added. */
internal class PaxRouteInts {
    private var items = IntArray(16)
    var size = 0
        private set

    fun add(item: Int) {
        if (size == items.size) items = items.copyOf(2 * size)
        items[size] = item
        size += 1
    }

    operator fun get(index: Int): Int = items[index]

    fun toList(): List<Int> = items.take(size)
}

/** States by their seconds, least first; equal ones by state (iOS `PassengerRouteQueue`). */
internal class PaxRouteQueue {
    data class Entry(val seconds: Long, val state: Int)

    private val heap = ArrayList<Entry>()

    val isEmpty: Boolean get() = heap.isEmpty()

    private fun precedes(a: Entry, b: Entry): Boolean = if (a.seconds != b.seconds) a.seconds < b.seconds else a.state < b.state

    private fun swap(a: Int, b: Int) {
        val held = heap[a]
        heap[a] = heap[b]
        heap[b] = held
    }

    fun push(seconds: Long, state: Int) {
        heap += Entry(seconds, state)
        var child = heap.lastIndex
        while (child > 0) {
            val parent = (child - 1) / 2
            if (!precedes(heap[child], heap[parent])) break
            swap(child, parent)
            child = parent
        }
    }

    fun pop(): Entry? {
        val first = heap.firstOrNull() ?: return null
        val last = heap.removeAt(heap.lastIndex)
        if (heap.isEmpty()) return first
        heap[0] = last
        var parent = 0
        while (true) {
            val left = 2 * parent + 1
            if (left >= heap.size) break
            val best = if (left + 1 < heap.size && precedes(heap[left + 1], heap[left])) left + 1 else left
            if (!precedes(heap[best], heap[parent])) break
            swap(best, parent)
            parent = best
        }
        return first
    }
}

/**
 * Every move on a route graph (iOS `PassengerRouteMoves`). A passenger is at a
 * call, waiting for its train or aboard it: a state is the call's number (its
 * path's first call's plus its stop, in the paths' order), twice, plus one
 * aboard. The moves from a state are in the order a search offers them.
 *
 * Never changed once made, so several searches can share one.
 */
internal class PaxRouteMoves(graph: PaxRouteCacheGraph) {
    /** A way through the graph: the call it boards at first, and its moves. */
    data class Way(val boarding: Int, val taken: List<Int>)

    /**
     * The least seconds to each state of a journey from a station, the state
     * before each on such a way (-1 for its first), and the states reached,
     * each after the one before it.
     */
    class Reach(val seconds: LongArray, val before: IntArray, val order: PaxRouteInts)

    private class Move(val from: Int, val to: Int, val ride: Long, val wait: Long, val transfer: Long, val walk: Long, val changes: Int)

    private class Walk(val seconds: Long, val penalty: Long, val slot: Int)

    val paths: List<PaxRouteCacheSearchedPath> = graph.paths.map { it.searched }

    /** The number of each path's first call. */
    val firstCall: IntArray = IntArray(paths.size)

    /** The served stations' slots, numbered in the order the paths first call at them. */
    val slotOf: Map<Long, Int>

    /** Each call's path, station slot, and the wait for its train. */
    val path: IntArray
    val slot: IntArray
    val wait: LongArray

    /** Each call's line and station, as [PaxRouteOrder] compares them. */
    val line: LongArray
    val station: LongArray

    /** The calls at each station slot, and the slots where nobody boards or alights. */
    val callsAt: List<IntArray>
    val closed: BooleanArray

    val calls: Int
    val states: Int get() = 2 * calls

    /** The moves from state `s` are `first[s]..<first[s + 1]`. */
    val first: IntArray

    /** The state each move leaves, and the one it leads to. */
    val from: IntArray
    val to: IntArray

    /** Each move's ride, wait, penalty and walk together; and the last three alone. */
    val seconds: LongArray
    val moveWait: LongArray
    val moveTransfer: LongArray
    val moveWalk: LongArray
    val changes: IntArray

    /** The moves by the state they lead to: those into state `s` are `into[firstInto[s]..<firstInto[s + 1]]`. */
    val firstInto: IntArray
    val into: IntArray

    init {
        val slots = LinkedHashMap<Long, Int>()
        val stopping = ArrayList<PaxRouteInts>()
        val callPath = PaxRouteInts()
        val callSlot = PaxRouteInts()
        val platforms = ArrayList<PlatTransferPlatform?>()
        graph.paths.forEachIndexed { index, service ->
            firstCall[index] = callPath.size
            service.searched.stations.forEachIndexed { stop, station ->
                val at = slots.getOrPut(station) { slots.size }
                if (at == stopping.size) stopping += PaxRouteInts()
                stopping[at].add(callPath.size)
                callPath.add(index)
                callSlot.add(at)
                platforms += service.searched.platforms.getOrNull(stop)
            }
        }
        slotOf = slots
        calls = callPath.size
        path = IntArray(calls) { callPath[it] }
        slot = IntArray(calls) { callSlot[it] }
        callsAt = stopping.map { stops -> IntArray(stops.size) { stops[it] } }
        closed = BooleanArray(slots.size)
        for ((station, at) in slots) closed[at] = station in graph.closed
        line = LongArray(calls) { paths[path[it]].line }
        station = LongArray(calls) { paths[path[it]].stations[stop(it)] }
        val waits = LongArray(paths.size) {
            Math.multiplyExact(maxOf(1L, PassengerRouteMovesEngine.minutesRoundingUp(paths[it].headway, 2L)), GameTime.SECONDS_PER_MINUTE)
        }
        wait = LongArray(calls) { waits[path[it]] }
        val walks = slots.keys.map { station ->
            graph.walks[station].orEmpty().mapNotNull { walk -> slots[walk.to]?.let { Walk(walk.seconds, walk.tier.penaltySeconds, it) } }
        }

        val moves = ArrayList<Move>()
        first = IntArray(2 * calls + 1)
        for (call in 0..<calls) {
            for (aboard in listOf(false, true)) {
                val state = 2 * call + if (aboard) 1 else 0
                addMoves(state, platforms, walks[slot[call]], graph.platformChanges, moves)
                first[state + 1] = moves.size
            }
        }
        from = IntArray(moves.size) { moves[it].from }
        to = IntArray(moves.size) { moves[it].to }
        moveWait = LongArray(moves.size) { moves[it].wait }
        moveTransfer = LongArray(moves.size) { moves[it].transfer }
        moveWalk = LongArray(moves.size) { moves[it].walk }
        seconds = LongArray(moves.size) { sum(moves[it].ride, moveWait[it], moveTransfer[it], moveWalk[it]) }
        changes = IntArray(moves.size) { moves[it].changes }

        firstInto = IntArray(2 * calls + 1)
        for (state in to) firstInto[state + 1] += 1
        for (state in 0..<2 * calls) firstInto[state + 1] += firstInto[state]
        val next = firstInto.copyOf()
        into = IntArray(to.size)
        to.forEachIndexed { move, state ->
            into[next[state]] = move
            next[state] += 1
        }
    }

    /** Adds the moves from [state] to [moves], in the order a search offers them. */
    private fun addMoves(
        state: Int,
        platforms: List<PlatTransferPlatform?>,
        walks: List<Walk>,
        changes: Map<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>,
        moves: MutableList<Move>,
    ) {
        fun board(call: Int, changed: Int, transfer: Long = 0L, walk: Long = 0L) {
            moves += Move(state, 2 * call, ride = 0L, wait[call], transfer, walk, changed)
        }
        val call = state / 2
        val aboard = state and 1 == 1
        val service = paths[path[call]]
        val stop = stop(call)
        if (stop + 1 < service.stations.size) {
            // A passenger already aboard stays through this stop's dwell. One
            // boarding here has waited for departure already.
            val ride = Math.addExact(service.runSeconds[stop], if (aboard) service.dwellSeconds else 0L)
            moves += Move(state, 2 * (call + 1) + 1, ride, wait = 0L, transfer = 0L, walk = 0L, changes = 0)
        }
        // Nobody gets off, changes or walks at a closed station: trains run
        // through it.
        if (closed[slot[call]]) return
        // The final call of a ring is the starting station, but it ends this
        // train's lap: crossing to the next lap takes a new wait.
        if (service.isRing && stop == service.stations.lastIndex) board(call - stop, changed = 0)
        for (other in callsAt[slot[call]]) {
            if (path[other] == path[call]) continue
            if (line[other] == line[call]) {
                board(other, changed = 0)
                continue
            }
            // Same-platform, unless both lines name the platforms the
            // passenger gets off and on at (iOS decision 912).
            val here = platforms[call].takeIf { aboard }
            val there = platforms[other]
            val change = if (here != null && there != null) changes[here to there] else null
            board(other, changed = 1, transfer = change?.penaltySeconds ?: PlatTransferTier.SAME_PLATFORM.penaltySeconds)
        }
        // A passenger who has just got off may walk to a station near by and
        // wait there for another ride: never at the start of a journey, nor
        // twice in a row.
        if (!aboard) return
        for (walk in walks) {
            for (other in callsAt[walk.slot]) board(other, changed = 1, transfer = walk.penalty, walk = walk.seconds)
        }
    }

    /** The stop of call [call] on its path. */
    fun stop(call: Int): Int = call - firstCall[path[call]]

    /** The calls the rides of [way] leave. */
    fun rides(way: Way): List<Int> = way.taken.filter { to[it] and 1 == 1 }.map { from[it] / 2 }

    /** The route of [way]. */
    fun route(way: Way): PaxRoute {
        val legs = ArrayList<PaxRouteLeg>()
        var ride = 0L
        var waited = wait[way.boarding]
        var transfer = 0L
        var walk = 0L
        var newBoarding = true
        for (move in way.taken) {
            if (to[move] and 1 == 0) {
                waited = Math.addExact(waited, moveWait[move])
                transfer = Math.addExact(transfer, moveTransfer[move])
                walk = Math.addExact(walk, moveWalk[move])
                newBoarding = true
                continue
            }
            val call = from[move] / 2
            val service = paths[path[call]]
            val stop = stop(call)
            ride = Math.addExact(ride, seconds[move])
            val next = PaxJourneyLeg(service.line, service.pattern, service.direction, service.stations[stop], service.stations[stop + 1])
            val last = legs.lastOrNull()
            if (!newBoarding && last != null && last.ride.copy(from = next.from, to = next.to) == next && last.ride.to == next.from) {
                legs[legs.lastIndex] = PaxRouteLeg(last.ride.copy(to = next.to), Math.addExact(last.rideSeconds, seconds[move]))
            } else {
                legs += PaxRouteLeg(next, seconds[move])
            }
            newBoarding = false
        }
        return PaxRoute(
            legs,
            rideMinutes = PassengerRouteMovesEngine.minutesRoundingUp(ride, GameTime.SECONDS_PER_MINUTE),
            waitMinutes = waited / GameTime.SECONDS_PER_MINUTE,
            transferSeconds = transfer,
            walkSeconds = walk,
        )
    }

    /**
     * The least seconds from each state to a train's arrival at station slot
     * [target], aboard; [UNREACHABLE] where there is no way.
     */
    fun secondsToward(target: Int): LongArray {
        val least = LongArray(states) { UNREACHABLE }
        val queue = PaxRouteQueue()
        for (call in callsAt[target]) {
            least[2 * call + 1] = 0L
            queue.push(0L, 2 * call + 1)
        }
        while (true) {
            val (reached, state) = queue.pop() ?: break
            if (reached != least[state]) continue
            for (index in firstInto[state]..<firstInto[state + 1]) {
                val move = into[index]
                val before = from[move]
                val total = Math.addExact(reached, seconds[move])
                if (total < least[before]) {
                    least[before] = total
                    queue.push(total, before)
                }
            }
        }
        return least
    }

    /** The least seconds to each state from station slot [origin]. */
    fun reach(origin: Int): Reach {
        val reach = Reach(LongArray(states) { UNREACHABLE }, IntArray(states) { -1 }, PaxRouteInts())
        if (closed[origin]) return reach
        val queue = PaxRouteQueue()
        for (call in callsAt[origin]) {
            reach.seconds[2 * call] = wait[call]
            queue.push(wait[call], 2 * call)
        }
        while (true) {
            val (least, state) = queue.pop() ?: break
            if (least != reach.seconds[state]) continue
            // A state is queued again only for fewer seconds.
            reach.order.add(state)
            for (move in first[state]..<first[state + 1]) {
                val next = to[move]
                val total = Math.addExact(least, seconds[move])
                if (total < reach.seconds[next]) {
                    reach.seconds[next] = total
                    reach.before[next] = state
                    queue.push(total, next)
                }
            }
        }
        return reach
    }

    /**
     * [reach] with the ride from call [ban] banned as well, for the states on a
     * way of at most [limit] seconds to the station [toward] is of. [parts] say
     * of each state on such a way how many of the rides of one route the way
     * [reach] takes there has behind it, at most ([PaxRouteSearches]), and [ban]
     * is the ride after [place] of them: only a way to a state in a later part
     * can have it behind it, so only those are worked out again.
     */
    fun reach(reach: Reach, ban: Int, place: Int, parts: IntArray, toward: LongArray, limit: Long): Reach {
        val next = Reach(reach.seconds.copyOf(), reach.before.copyOf(), PaxRouteInts())
        val again = PaxRouteInts()
        for (index in 0..<reach.order.size) {
            val state = reach.order[index]
            if (Math.addExact(reach.seconds[state], toward[state]) > limit) continue
            if (parts[state] <= place) {
                next.order.add(state)
            } else {
                next.seconds[state] = UNREACHABLE
                again.add(state)
            }
        }
        val queue = PaxRouteQueue()
        for (position in 0..<again.size) {
            val state = again[position]
            for (index in firstInto[state]..<firstInto[state + 1]) {
                val move = into[index]
                val before = from[move]
                val total = Math.addExact(reach.seconds[before], seconds[move])
                if (Math.addExact(total, toward[state]) > limit || total >= next.seconds[state] || parts[before] > place) continue
                if (state and 1 == 1 && before / 2 == ban) continue
                next.seconds[state] = total
                next.before[state] = before
            }
            if (next.seconds[state] < UNREACHABLE) queue.push(next.seconds[state], state)
        }
        while (true) {
            val (least, state) = queue.pop() ?: break
            if (least != next.seconds[state]) continue
            next.order.add(state)
            for (move in first[state]..<first[state + 1]) {
                val after = to[move]
                val total = Math.addExact(least, seconds[move])
                if (total >= next.seconds[after] || Math.addExact(total, toward[after]) > limit) continue
                if (after and 1 == 1 && state / 2 == ban) continue
                next.seconds[after] = total
                next.before[after] = state
                queue.push(total, after)
            }
        }
        return next
    }

    companion object {
        /** No way there. */
        const val UNREACHABLE: Long = Long.MAX_VALUE / 4L
    }
}
