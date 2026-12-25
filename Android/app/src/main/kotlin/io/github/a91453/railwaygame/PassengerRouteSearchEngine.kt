package io.github.a91453.railwaygame

/*
 * Decision 2177 (iOS decisions 470 and 1889): the search for passenger routes
 * on a route graph, and the second and third routes of a pair of stations found
 * with it. A 1:1 port of GameCore's `Passenger/PassengerRouteSearch.swift`,
 * with the order of routes and the allowance of a choice from
 * `PassengerRoutes.swift`.
 *
 * The searches keep what they learn, so they are objects changed by asking them
 * (Swift's are structs with `mutating` methods): one belongs to one thread.
 * What they answer does not depend on what they were asked before. Whole
 * numbers only. GameCore stays the one authority, and nothing in the app reads
 * this yet. Where Swift traps this throws. Change iOS first: the tests read the
 * Swift source.
 */

/** How routes are ranked, and how much slower a choice may be. */
internal object PassengerRouteSearchEngine {
    /**
     * Whole minutes first, then fewer changes, then the seconds before
     * rounding, then the legs' lines and stations; the shorter of two that
     * agree as far as they go comes first (iOS `passengerRoutePrecedes`).
     */
    val routeOrder: Comparator<PaxRoute> = Comparator { a, b ->
        var order = a.totalMinutes.compareTo(b.totalMinutes)
        if (order == 0) order = a.transfers.compareTo(b.transfers)
        if (order == 0) order = a.totalSeconds.compareTo(b.totalSeconds)
        if (order == 0) order = a.legs.zip(b.legs, ::compareLegs).firstOrNull { it != 0 } ?: a.legs.size.compareTo(b.legs.size)
        order
    }

    /**
     * How many minutes more than the [fastest] route, in minutes, a choice may
     * take: five, or half as many again (iOS `PassengerRouteChoice.allowance`).
     */
    fun allowance(fastest: Long): Long = maxOf(5L, fastest / 2L)

    private fun compareLegs(a: PaxRouteLeg, b: PaxRouteLeg): Int = compareValuesBy(a.ride, b.ride, { it.line }, { it.from }, { it.to })
}

/**
 * The legs of a search's label, for exact ties, sharing their prefixes with
 * other labels' (iOS `PassengerRouteOrders.Node`; there `parent` is a place in
 * a list, here the node itself). A label riding on changes only its last leg,
 * so it is a new node beside the old one; a label boarding keeps its node.
 */
internal class PaxRouteOrder private constructor(
    val line: Long,
    val from: Long,
    val to: Long,
    /** The legs before this one; `null` for the first. */
    val parent: PaxRouteOrder?,
    /** How many legs there are in all. */
    val depth: Int,
) {
    companion object {
        /** The legs of [order] after a ride of [line] from [board] to [to]: its last leg gone on, if already [aboard]. */
        fun riding(order: PaxRouteOrder?, aboard: Boolean, line: Long, board: Long, to: Long): PaxRouteOrder =
            if (aboard && order != null) {
                PaxRouteOrder(order.line, order.from, to, order.parent, order.depth)
            } else {
                PaxRouteOrder(line, board, to, order, (order?.depth ?: 0) + 1)
            }

        /**
         * Whether the legs of [a] come before those of [b]: the first leg that
         * differs decides, by its line, its first and its last station; else
         * the shorter comes first.
         */
        fun precedes(a: PaxRouteOrder?, b: PaxRouteOrder?): Boolean {
            if (a === b) return false
            val depthA = a?.depth ?: 0
            val depthB = b?.depth ?: 0
            var left = a
            var right = b
            repeat(depthA - depthB) { left = left?.parent }
            repeat(depthB - depthA) { right = right?.parent }
            // Up from the last position both have: the highest leg that differs
            // is the first difference.
            var first = 0
            while (left !== right) {
                val here = checkNotNull(left)
                val there = checkNotNull(right)
                val order = compareValuesBy(here, there, { it.line }, { it.from }, { it.to })
                if (order != 0) first = order
                left = here.parent
                right = there.parent
            }
            return if (first != 0) first < 0 else depthA < depthB
        }
    }
}

/**
 * Dijkstra over service calls and boarding state ([PaxRouteMoves]), from one
 * origin with some rides banned (iOS `PassengerRouteSearch`). Each state keeps
 * the labels no other dominates in seconds and line changes, since rounding to
 * whole minutes can favour a later arrival with fewer changes. Exact ties keep
 * the lower line and stop order of the whole route.
 *
 * Nothing but where it stops depends on the destination, so one search answers
 * every destination and is resumed where it stopped for the next. A search for
 * one destination may be held to a bound: it makes no label from which that
 * station is out of reach in the time, and finds the same route as without, if
 * one arrives in the time.
 */
internal class PaxRouteSearch(private val moves: PaxRouteMoves) {
    private class Label(
        /** In the order they were made. */
        val index: Int,
        val total: Long,
        val changes: Int,
        val state: Int,
        /** Its legs for exact ties; `null` for none. */
        val order: PaxRouteOrder?,
        val previous: Label?,
        /** The move that made it, -1 for a journey's first boarding. */
        val move: Int,
    ) {
        /** [total] in whole minutes, rounded up. */
        val minutes = PassengerRouteMovesEngine.minutesRoundingUp(total, GameTime.SECONDS_PER_MINUTE)

        /** Whether no label dominates it, and the next such label at its state. */
        var active = true
        var next: Label? = null

        /** Whether it is popped before [other]: a strict total order. */
        fun precedes(other: Label): Boolean {
            if (minutes != other.minutes) return minutes < other.minutes
            if (changes != other.changes) return changes < other.changes
            if (total != other.total) return total < other.total
            if (PaxRouteOrder.precedes(order, other.order)) return true
            if (PaxRouteOrder.precedes(other.order, order)) return false
            // By path, stop, and waiting before aboard.
            if (state != other.state) return state < other.state
            return index < other.index
        }

        /** Whether it takes no longer than [other], with no more changes, and comes no later where both are the same. */
        fun dominates(other: Label): Boolean =
            total <= other.total && changes <= other.changes &&
                (total < other.total || changes < other.changes || !PaxRouteOrder.precedes(other.order, order))
    }

    /** The calls whose ride to the next call is banned. */
    private var banned: List<Int> = emptyList()

    /** Each state's labels no other dominates, by [Label.next], in no order that matters. */
    private val frontier = arrayOfNulls<Label>(moves.states)

    /** A binary heap: its order is strict and total, so it pops exactly the label a full sort would put first. */
    private val open = ArrayList<Label>()

    /** The first label to arrive at each station slot aboard. */
    private val arrived = arrayOfNulls<Label>(moves.callsAt.size)

    /** The least seconds from each state to the station searched for; `null` for a search with no bound. */
    private var toward: LongArray? = null
    private var bound = Long.MAX_VALUE

    /** The least seconds of a route by a label the bound left out; `null` when it left none out. */
    var beyondBound: Long? = null
        private set

    /** How many labels it has made. */
    var size = 0
        private set

    /**
     * Starts afresh from station slot [origin], with the rides from the calls
     * [banned] banned. With [toward] ([PaxRouteMoves.secondsToward] of one
     * station, with no ride banned), only routes that arrive there within
     * [bound] seconds are looked for.
     */
    fun restart(origin: Int, banned: List<Int> = emptyList(), toward: LongArray? = null, bound: Long = Long.MAX_VALUE) {
        frontier.fill(null)
        arrived.fill(null)
        open.clear()
        size = 0
        this.banned = banned
        this.toward = toward
        this.bound = bound
        beyondBound = null
        if (moves.closed[origin]) return
        for (call in moves.callsAt[origin]) offer(moves.wait[call], changes = 0, 2 * call, order = null, previous = null, move = -1)
    }

    /**
     * The way that arrives first at station slot [target], searching on from
     * where the last question stopped if it has not been reached yet. With
     * [resuming] false the search stops at once when it arrives and cannot be
     * asked again.
     */
    fun way(target: Int, resuming: Boolean = true): PaxRouteMoves.Way? {
        if (moves.closed[target]) return null
        while (arrived[target] == null) {
            val label = popFirst() ?: return null
            if (!label.active) continue
            // Only a ride arrives: a walk ends where another ride starts.
            if (label.state and 1 == 1) {
                val slot = moves.slot[label.state / 2]
                if (arrived[slot] == null) arrived[slot] = label
                if (slot == target && !resuming) break
            }
            // A search for this destination alone would stop here, after
            // arriving; another goes on from this label.
            expand(label)
        }
        val taken = ArrayList<Int>()
        var label = checkNotNull(arrived[target])
        while (true) {
            val previous = label.previous ?: break
            taken += label.move
            label = previous
        }
        return PaxRouteMoves.Way(boarding = label.state / 2, taken = taken.asReversed().toList())
    }

    private fun push(label: Label) {
        open += label
        var child = open.lastIndex
        while (child > 0) {
            val parent = (child - 1) / 2
            if (!label.precedes(open[parent])) break
            open[child] = open[parent]
            child = parent
        }
        open[child] = label
    }

    private fun popFirst(): Label? {
        val first = open.firstOrNull() ?: return null
        val last = open.removeAt(open.lastIndex)
        if (open.isEmpty()) return first
        var parent = 0
        while (true) {
            val left = 2 * parent + 1
            if (left >= open.size) break
            val best = if (left + 1 < open.size && open[left + 1].precedes(open[left])) left + 1 else left
            if (!open[best].precedes(last)) break
            open[parent] = open[best]
            parent = best
        }
        open[parent] = last
        return first
    }

    /** Keeps the label unless the bound leaves it out or a label at its state dominates it. */
    private fun offer(total: Long, changes: Int, state: Int, order: PaxRouteOrder?, previous: Label?, move: Int) {
        toward?.let {
            val least = Math.addExact(total, it[state])
            if (least > bound) {
                beyondBound = minOf(beyondBound ?: Long.MAX_VALUE, least)
                return
            }
        }
        val label = Label(size, total, changes, state, order, previous, move)
        var cursor = frontier[state]
        while (cursor != null) {
            if (cursor.dominates(label)) return
            cursor = cursor.next
        }
        // Those it dominates leave the list.
        var kept: Label? = null
        cursor = frontier[state]
        while (cursor != null) {
            if (label.dominates(cursor)) {
                cursor.active = false
                if (kept == null) frontier[state] = cursor.next else kept.next = cursor.next
            } else {
                kept = cursor
            }
            cursor = cursor.next
        }
        size += 1
        label.next = frontier[state]
        frontier[state] = label
        push(label)
    }

    /** Offers every label one move on from [label]. */
    private fun expand(label: Label) {
        val call = label.state / 2
        for (move in moves.first[label.state]..<moves.first[label.state + 1]) {
            val to = moves.to[move]
            val total = Math.addExact(label.total, moves.seconds[move])
            if (to and 1 == 0) {
                offer(total, label.changes + moves.changes[move], to, label.order, label, move)
            } else if (call !in banned) {
                val order = PaxRouteOrder.riding(
                    label.order, aboard = label.state and 1 == 1, moves.line[call], board = moves.station[call], to = moves.station[call + 1],
                )
                offer(total, label.changes, to, order, label, move)
            }
        }
    }
}

/**
 * The searches of one plan on one graph, and what they learn of it that the
 * next pair of stations reads too (iOS `PassengerRouteSearches`): the search
 * from the origin last asked with no ride banned (a plan asks its pairs origin
 * by origin), and the least seconds toward each destination. The searches with
 * rides banned are for one pair, held to the time a route that matters can
 * take, and a ban that cannot give one is not searched at all.
 */
internal class PaxRouteSearches(val graph: PaxRouteCacheGraph) {
    private val moves = PaxRouteMoves(graph)
    private var origin: Int? = null
    private val unbanned = PaxRouteSearch(moves)
    private val bounded = PaxRouteSearch(moves)

    /** From [origin], with no ride banned; worked out when asked. */
    private var reach: PaxRouteMoves.Reach? = null

    /** Each destination's [PaxRouteMoves.secondsToward], by station slot; worked out when asked. */
    private val toward = arrayOfNulls<LongArray>(moves.callsAt.size)

    /** Each call's place in the route whose rides are banned, or -1. */
    private val place = IntArray(moves.calls) { -1 }

    /** Each state's part ([bounds]). */
    private val part = IntArray(moves.states)

    /** How many searches held to a bound have been made, and the labels they made: the work, counted. */
    var boundedSearches = 0
        private set
    var boundedLabels = 0
        private set

    /** The cheapest way between two station slots. */
    private fun first(origin: Int, destination: Int): PaxRouteMoves.Way? {
        if (origin != this.origin) {
            this.origin = origin
            unbanned.restart(origin)
            reach = null
        }
        return unbanned.way(destination)
    }

    /** The cheapest route from station [origin] to [destination]. */
    fun route(origin: Long, destination: Long): PaxRoute? {
        val from = moves.slotOf[origin] ?: return null
        val to = moves.slotOf[destination] ?: return null
        return first(from, to)?.let(moves::route)
    }

    private class Found(
        val route: PaxRoute,
        val way: PaxRouteMoves.Way,
        /** The rides banned to find it, by the calls they leave. */
        val bans: List<Int>,
        /** Which of the rides of the route before it was banned last. */
        val place: Int,
    )

    /**
     * Up to [limit] (at most 3) distinct routes from station [origin] to
     * [destination]: the cheapest; the first of those found with one of its
     * rides banned; and the first of the rest of those and the ones found with
     * one of the second's rides banned as well (by
     * [PassengerRouteSearchEngine.routeOrder]).
     *
     * With [choicesOnly], a route that costs more than a choice may
     * ([PassengerRouteSearchEngine.allowance]) can be left out, or another such
     * route given in its place; all that cost no more are the same.
     *
     * Not every ban is searched. [bounds] gives the least time a route avoiding
     * each ride takes, so once enough routes are found, a ride whose bound is
     * above the last of them that matters needs no search. And rides one after
     * another that every route in the time takes all or none of ([gaps]) find
     * the same route: one search answers for them all. A limit below 1 asks for
     * none (decision 2183).
     */
    fun routes(origin: Long, destination: Long, limit: Int, choicesOnly: Boolean): List<PaxRoute> {
        if (limit < 1) return emptyList()
        val from = moves.slotOf[origin] ?: return emptyList()
        val to = moves.slotOf[destination] ?: return emptyList()
        val cheapest = first(from, to) ?: return emptyList()
        var chosen = Found(moves.route(cheapest), cheapest, emptyList(), 0)
        val selected = mutableListOf(chosen.route)
        if (limit == 1) return selected
        val toward = this.toward[to] ?: moves.secondsToward(to).also { this.toward[to] = it }
        var known = reach ?: moves.reach(from).also { reach = it }
        // A route's parts are each rounded up to whole minutes, so it costs at
        // most two minutes more than its seconds together. Past the allowance
        // by that, a route is no choice, nor is any found by banning one of its
        // rides too.
        val fastest = chosen.route.totalMinutes
        val ceiling = if (choicesOnly) {
            Math.addExact(Math.addExact(fastest, PassengerRouteSearchEngine.allowance(fastest)), 2L)
        } else {
            Long.MAX_VALUE
        }
        var candidates = emptyList<Found>()
        while (true) {
            // The routes still to take: this one, and any after it.
            val needed = limit - selected.size
            var most = last(needed, candidates, ceiling)
            val ban = chosen.bans.lastOrNull()
            if (ban != null) known = moves.reach(known, ban, chosen.place, part, toward, seconds(most))
            val rides = moves.rides(chosen.way)
            val bounds = bounds(rides, to, toward, ban, known, seconds(most))
            val gaps = gaps(chosen.way, known, toward)
            val answered = BooleanArray(rides.size)
            val found = ArrayList<Found>()
            for (place in rides.indices.sortedBy { bounds[it] }) {
                if (answered[place]) continue
                if (bounds[place] >= PaxRouteMoves.UNREACHABLE || minutes(bounds[place]) > most) break
                val (way, held) = way(from, to, toward, chosen.bans + rides[place], bounds[place], most)
                // The rides beside it that this search answers for.
                var first = place
                var last = place
                while (first > 0 && gaps[first - 1] > seconds(held)) first -= 1
                while (last + 1 < rides.size && gaps[last] > seconds(held)) last += 1
                for (same in first..last) answered[same] = true
                if (way == null) continue
                val route = moves.route(way)
                if (route in selected || candidates.any { it.route == route }) continue
                // Found by several bans, it is the first one's.
                val here = Found(route, way, chosen.bans + rides[first], first)
                val same = found.indexOfFirst { it.route == route }
                if (same >= 0) {
                    if (first < found[same].place) found[same] = here
                    continue
                }
                found += here
                most = last(needed, candidates + found, ceiling)
            }
            candidates = (candidates + found.sortedBy { it.place }).sortedWith(compareBy(PassengerRouteSearchEngine.routeOrder) { it.route })
            chosen = candidates.firstOrNull() ?: break
            candidates = candidates.drop(1)
            selected += chosen.route
            if (selected.size == limit) break
        }
        return selected
    }

    /** The most minutes a route may take to be among the first [count] of [candidates] and itself, at most [ceiling]. */
    private fun last(count: Int, candidates: List<Found>, ceiling: Long): Long =
        if (candidates.size < count) ceiling else minOf(ceiling, candidates.map { it.route.totalMinutes }.sorted()[count - 1])

    private fun minutes(seconds: Long): Long = PassengerRouteMovesEngine.minutesRoundingUp(seconds, GameTime.SECONDS_PER_MINUTE)

    private fun seconds(minutes: Long): Long =
        if (minutes < PaxRouteMoves.UNREACHABLE / GameTime.SECONDS_PER_MINUTE) minutes * GameTime.SECONDS_PER_MINUTE else PaxRouteMoves.UNREACHABLE - 1L

    /**
     * The cheapest way from station slot [origin] to [target] with the rides
     * from [bans] banned, if it takes no more than [most] minutes, and the
     * minutes the search that answered was held to. It takes at least [least]
     * seconds: the search is held to that many minutes first, and to the least
     * a label it left out may take next.
     */
    private fun way(origin: Int, target: Int, toward: LongArray, bans: List<Int>, least: Long, most: Long): Pair<PaxRouteMoves.Way?, Long> {
        var minutes = minutes(least)
        while (minutes <= most) {
            boundedSearches += 1
            bounded.restart(origin, bans, toward, seconds(minutes))
            val way = bounded.way(target, resuming = false)
            boundedLabels += bounded.size
            if (way != null) return way to minutes
            val beyond = bounded.beyondBound
            if (beyond == null || beyond >= PaxRouteMoves.UNREACHABLE) break
            minutes = minutes(beyond)
        }
        return null to most
    }

    /**
     * The least seconds a route to station slot [target] avoiding each of
     * [rides] (the calls the rides of one route leave, in its order) takes, if
     * at most [limit]; [PaxRouteMoves.UNREACHABLE] otherwise. [reach] is from
     * the origin with [ban] banned.
     *
     * Every state is given a part: how many of [rides] the way [reach] takes
     * there has behind it (as many as there are, at the target). A route
     * avoiding ride `i` begins in a part up to `i` and ends in a later one, so
     * it makes some move from one to the other that is not that ride; and a
     * route making a move takes at least the seconds to where it starts, its
     * own, and those from where it ends to the target.
     */
    private fun bounds(rides: List<Int>, target: Int, toward: LongArray, ban: Int?, reach: PaxRouteMoves.Reach, limit: Long): LongArray {
        val bounds = LongArray(rides.size) { PaxRouteMoves.UNREACHABLE }
        rides.forEachIndexed { index, call -> place[call] = index }
        for (index in 0..<reach.order.size) {
            val state = reach.order[index]
            if (Math.addExact(reach.seconds[state], toward[state]) > limit) continue
            val before = reach.before[state]
            part[state] = when {
                state and 1 == 1 && moves.slot[state / 2] == target -> rides.size
                before < 0 -> 0
                // Only the ride from the call before leads to a state aboard.
                state and 1 == 1 && place[before / 2] >= 0 -> maxOf(part[before], place[before / 2] + 1)
                else -> part[before]
            }
        }
        for (position in 0..<reach.order.size) {
            val state = reach.order[position]
            val seconds = reach.seconds[state]
            if (Math.addExact(seconds, toward[state]) > limit) continue
            val from = part[state]
            if (from >= rides.size) continue
            for (move in moves.first[state]..<moves.first[state + 1]) {
                val next = moves.to[move]
                val total = Math.addExact(Math.addExact(seconds, moves.seconds[move]), toward[next])
                if (total > limit || part[next] <= from) continue
                var own = -1
                if (next and 1 == 1) {
                    if (state / 2 == ban) continue
                    own = place[state / 2]
                }
                for (index in from..<part[next]) {
                    if (index != own && total < bounds[index]) bounds[index] = total
                }
            }
        }
        for (call in rides) place[call] = -1
        return bounds
    }

    /**
     * Between each two rides of [way] one after the other, the least seconds a
     * route to the station [toward] is of takes that has one of them and not
     * the other.
     *
     * A route with the first and not the second leaves the way somewhere
     * between them; one with the second and not the first joins it there, or
     * takes the second's train from the other side of its doors. So within
     * fewer seconds than that, every route has both or neither, and banning
     * either bans the same routes.
     */
    private fun gaps(way: PaxRouteMoves.Way, reach: PaxRouteMoves.Reach, toward: LongArray): List<Long> {
        val gaps = ArrayList<Long>()
        // The least so far since the last ride; not before the first.
        var least = PaxRouteMoves.UNREACHABLE
        var ridden = false
        var state = 2 * way.boarding
        fun through(from: Int, move: Int) {
            least = minOf(least, Math.addExact(Math.addExact(reach.seconds[from], moves.seconds[move]), toward[moves.to[move]]))
        }
        for (move in way.taken) {
            val next = moves.to[move]
            // Leaving the way here.
            if (ridden) for (other in moves.first[state]..<moves.first[state + 1]) if (other != move) through(state, other)
            if (next and 1 == 1) {
                if (ridden) {
                    // The ride taken aboard, not boarded here; or boarded. It is
                    // the first move of either state, and leads to `next`.
                    through(state xor 1, moves.first[state xor 1])
                    gaps += least
                }
                ridden = true
                least = PaxRouteMoves.UNREACHABLE
            } else if (ridden) {
                // Joining the way there.
                if (reach.before[next] < 0) least = minOf(least, Math.addExact(reach.seconds[next], toward[next]))
                for (index in moves.firstInto[next]..<moves.firstInto[next + 1]) {
                    val other = moves.into[index]
                    if (other != move) through(moves.from[other], other)
                }
            }
            state = next
        }
        return gaps
    }
}
