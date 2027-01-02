package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import kotlin.math.abs

/**
 * Decision 2255 (Android 1:1 port of `Sources/GamePresentation/Map3DRoadSlope.swift`): how steep a
 * real road may be drawn. Lone peaks and pits of the elevation data are levelled, and the roads'
 * heights, joined at their junctions, are held to their class's grade by cutting and filling.
 *
 * Pure deterministic JVM 17 rules only — no Android/UI dependencies, no `HashMap`/`HashSet`.
 */
internal object Map3DRoadSlopeEngine {
    const val BLOCK: Double = 192.0
    const val BLOCK_MARGIN: Double = 12.0
    const val DEEPEST_CUT: Float = 4.5f
    const val TALLEST_FILL: Float = 2.6f
    const val SURVEYED_CUT: Float = 2.5f
    const val STEEPENING: Float = 1.06f
    const val STEEPENINGS: Int = 48
    const val STEEPENING_EASE: Float = 1.15f
    const val SLOPE_GIVE: Float = 0.01f
    const val LEVEL_GIVE: Float = 0.002f
    const val SPIKE_WIDTH: Double = 20.0
    const val SPIKE_KEPT: Float = 0.4f
    const val CORNER_REACH: Double = 12.0
    const val CORNER_SHARE: Double = 0.3
    const val TUNNEL_LEVEL: Double = 20.0
    const val TUNNEL_EASE: Double = 10.0

    /** One height along a road: where it is, metres in the world, and how low and high it may be drawn. */
    class Node(val x: Double, val z: Double, val height: Float, val low: Float, val high: Float, val rank: Int)

    /** Two heights of one class joined, `length` metres of road between them: at most `climb` metres apart. */
    class Link(val from: Int, val to: Int, val climb: Float, val length: Float)

    /** A height that meets a road of a higher class, `share` of the way from node `first` to `second`. */
    class Meeting(val node: Int, val first: Int, val second: Int, val share: Float)

    class Slope {
        val nodes = ArrayList<Node>()
        val links = ArrayList<Link>()
        val meetings = ArrayList<Meeting>()

        /** Every node's height, its road held to its links' climbs. */
        fun levelled(): List<Float> {
            val steep = links.any { abs(nodes[it.from].height - nodes[it.to].height) > it.climb + 0.005f }
            if (!steep) return nodes.map { it.height }
            val half = BLOCK / 2
            val members = LinkedHashMap<ChunkKey, MutableList<Int>>()
            for ((index, node) in nodes.withIndex()) {
                for (row in squares(node.z)) {
                    for (column in squares(node.x)) members.getOrPut(ChunkKey(column, row)) { mutableListOf() }.add(index)
                }
            }
            val linked = Array(nodes.size) { mutableListOf<Int>() }
            val met = Array(nodes.size) { mutableListOf<Int>() }
            for ((index, link) in links.withIndex()) linked[link.from].add(index)
            for ((index, meeting) in meetings.withIndex()) met[meeting.node].add(index)
            val moved = DoubleArray(nodes.size)
            val local = IntArray(nodes.size) { -1 }
            val order = members.keys.sortedWith(compareBy<ChunkKey> { it.row }.thenBy { it.column })
            for (key in order) {
                val square = members.getValue(key)
                for ((place, index) in square.withIndex()) local[index] = place
                val inside = ArrayList<Int>()
                for (index in square) for (link in linked[index]) if (local[links[link].to] >= 0) inside.add(link)
                // Decision 2611: nothing in it to hold to a grade or to bring level, so nothing moves.
                if (inside.all { keeps(links[it]) }) {
                    for (index in square) local[index] = -1
                    continue
                }
                val heights = levelled(square, local, inside, met)
                for ((place, index) in square.withIndex()) {
                    local[index] = -1
                    val x = 1 - abs(nodes[index].x / half - (key.column + 1).toDouble())
                    val z = 1 - abs(nodes[index].z / half - (key.row + 1).toDouble())
                    if (!(x > 0.0 && z > 0.0)) continue
                    moved[index] += (heights[place] - nodes[index].height).toDouble() * x * z
                }
            }
            return nodes.indices.map { nodes[it].height + moved[it].toFloat() }
        }

        /**
         * Decision 2611: whether the heights `link` joins are left as they are where neither end is
         * moved by another: no steeper than it may be, and already level where it is to be level.
         */
        private fun keeps(link: Link): Boolean {
            val apart = abs(nodes[link.from].height - nodes[link.to].height)
            return if (link.climb == 0f) apart == 0f else apart <= link.climb + 0.005f
        }

        private fun squares(metres: Double): IntRange {
            val half = BLOCK / 2
            return (SwiftMath.floorInt((metres - BLOCK_MARGIN) / half) - 1)..SwiftMath.floorInt((metres + BLOCK_MARGIN) / half)
        }

        /** The heights of one square's nodes, class by class. */
        private fun levelled(square: List<Int>, local: IntArray, inside: List<Int>, met: Array<MutableList<Int>>): FloatArray {
            val heights = FloatArray(square.size) { nodes[square[it]].height }
            for (rank in square.map { nodes[it].rank }.distinct().sortedDescending()) {
                val own = square.filter { nodes[it].rank == rank }
                val place = IntArray(square.size) { -1 }
                for ((index, node) in own.withIndex()) place[local[node]] = index
                val wanted = FloatArray(own.size) { nodes[own[it]].height }
                val low = FloatArray(own.size) { nodes[own[it]].low }
                val high = FloatArray(own.size) { nodes[own[it]].high }
                val joined = ArrayList<Int>()
                var isMoved = false
                for ((index, node) in own.withIndex()) {
                    if (!(low[index] < high[index])) continue
                    for (meeting in met[node]) {
                        val one = meetings[meeting]
                        if (local[one.first] < 0 || local[one.second] < 0) continue
                        val first = heights[local[one.first]] - nodes[one.first].height
                        val second = heights[local[one.second]] - nodes[one.second].height
                        wanted[index] += first + (second - first) * one.share
                        low[index] = wanted[index]
                        high[index] = wanted[index]
                        joined.add(index)
                        if (wanted[index] != nodes[node].height) isMoved = true
                        break
                    }
                }
                val owned = inside.map { links[it] }.filter { nodes[it.from].rank == rank }
                // Decision 2611: a class no higher road moves, with nothing steep in it, stays as it is.
                if (!isMoved && owned.all { keeps(it) }) continue
                val web = Web(own.size, owned.map {
                    Link(place[local[it.from]], place[local[it.to]], it.climb, it.length)
                })
                // A junction's level middle goes with the road met there.
                while (joined.isNotEmpty()) {
                    val index = joined.removeAt(joined.size - 1)
                    for (next in web.levelWith(index)) {
                        if (!(low[next] < high[next])) continue
                        wanted[next] = wanted[index]
                        low[next] = wanted[index]
                        high[next] = wanted[index]
                        joined.add(next)
                    }
                }
                for ((index, height) in web.levelled(wanted, low, high).withIndex()) heights[local[own[index]]] = height
            }
            return heights
        }
    }

    /** `levels` without the peaks and pits narrower than [SPIKE_WIDTH]: a steady slope keeps its heights. */
    fun withoutSpikes(levels: List<Float>, along: List<Double>): List<Float> {
        // The first and the last sample within SPIKE_WIDTH of each.
        val from = IntArray(along.size)
        val to = IntArray(along.size)
        var first = 0
        var last = 0
        for (index in along.indices) {
            while (along[index] - along[first] > SPIKE_WIDTH) first += 1
            while (last + 1 < along.size && along[last + 1] - along[index] <= SPIKE_WIDTH) last += 1
            from[index] = first
            to[index] = last
        }
        val own = IntArray(along.size) { it }
        fun opened(values: FloatArray): FloatArray {
            val ahead = least(values, from = own, to = to)
            val behind = least(values, from = from, to = own)
            val negAhead = FloatArray(ahead.size) { -ahead[it] }
            val negBehind = FloatArray(behind.size) { -behind[it] }
            val left = least(negAhead, from = from, to = own)
            val right = least(negBehind, from = own, to = to)
            return FloatArray(values.size) { SwiftMath.max(-left[it], -right[it]) }
        }
        val input = FloatArray(levels.size) { levels[it] }
        val held = opened(input)
        val flat = FloatArray(levels.size) { SwiftMath.min(input[it], held[it] + SPIKE_KEPT) }
        val negFlat = FloatArray(flat.size) { -flat[it] }
        val under = opened(negFlat)
        return List(flat.size) { SwiftMath.max(flat[it], -under[it] - SPIKE_KEPT) }
    }

    /** The least of [values] over each window `from[i]..to[i]` in linear time (monotonic deque). */
    private fun least(values: FloatArray, from: IntArray, to: IntArray): FloatArray {
        val waiting = IntArray(values.size)
        var head = 0
        var tail = 0
        var next = 0
        return FloatArray(values.size) { index ->
            while (next <= to[index]) {
                while (tail > head && values[waiting[tail - 1]] > values[next]) tail -= 1
                waiting[tail++] = next
                next += 1
            }
            while (waiting[head] < from[index]) head += 1
            values[waiting[head]]
        }
    }

    /** One class's nodes in a square, each with the nodes it is joined to. */
    private class Web(private val starts: IntArray, private val tos: IntArray, private val climbs: FloatArray, private val lengths: FloatArray) {
        /** The nodes joined to `node` that are to be at its height. */
        fun levelWith(node: Int): List<Int> = (starts[node] until starts[node + 1]).filter { climbs[it] == 0f }.map { tos[it] }

        private fun under(heights: FloatArray): FloatArray {
            val lowest = heights.copyOf()
            val heap = Heap()
            fun spread(node: Int) {
                for (index in starts[node] until starts[node + 1]) {
                    val height = lowest[node] + climbs[index]
                    if (height < lowest[tos[index]] - 1e-4f) {
                        lowest[tos[index]] = height
                        heap.push(Heap.Item(height, tos[index]))
                    }
                }
            }
            for (node in heights.indices) spread(node)
            while (true) {
                val next = heap.pop() ?: break
                if (next.height == lowest[next.node]) spread(next.node)
            }
            return lowest
        }

        private fun over(heights: FloatArray): FloatArray = negated(under(negated(heights)))

        private fun negated(heights: FloatArray): FloatArray = FloatArray(heights.size) { -heights[it] }

        fun levelled(heights: FloatArray, low: FloatArray, high: FloatArray): FloatArray {
            val steep = heights.indices.any { node ->
                (starts[node] until starts[node + 1]).any { abs(heights[node] - heights[tos[it]]) > climbs[it] + 0.005f }
            }
            if (!steep) return heights
            // Decision 2611: roads not joined to each other have no say in each other's heights,
            // so each is tried steeper only as often as it needs, and one that is nowhere near
            // its grade is not worked out at all.
            val levelled = heights.copyOf()
            val place = IntArray(heights.size) { -1 }
            for (road in roads()) {
                if (isAtRest(road, heights, low, high)) continue
                fun own(values: FloatArray) = FloatArray(road.size) { values[road[it]] }
                val found = part(road, place).held(own(heights), own(low), own(high))
                for ((index, node) in road.withIndex()) levelled[node] = found[index]
            }
            return levelled
        }

        /** The nodes joined to each other, each such set in ascending order. */
        private fun roads(): List<IntArray> {
            val seen = BooleanArray(starts.size - 1)
            val roads = ArrayList<IntArray>()
            for (first in seen.indices) {
                if (seen[first]) continue
                seen[first] = true
                val road = arrayListOf(first)
                var next = 0
                while (next < road.size) {
                    for (index in starts[road[next]] until starts[road[next] + 1]) {
                        if (seen[tos[index]]) continue
                        seen[tos[index]] = true
                        road.add(tos[index])
                    }
                    next += 1
                }
                road.sort()
                roads.add(road.toIntArray())
            }
            return roads
        }

        /**
         * Whether `road`'s heights are all within what they may be and each link clear of its
         * climb by more than a height's rounding: held to them, they are what they were.
         */
        private fun isAtRest(road: IntArray, heights: FloatArray, low: FloatArray, high: FloatArray): Boolean = road.all { node ->
            low[node] <= heights[node] && heights[node] <= high[node] && (starts[node] until starts[node + 1]).all {
                val apart = abs(heights[node] - heights[tos[it]])
                apart == 0f || apart + 0.001f <= climbs[it]
            }
        }

        /** `road`, all the nodes joined to each other, as a web of its own. `place` is all -1, and left so. */
        private fun part(road: IntArray, place: IntArray): Web {
            if (road.size == place.size) return this
            for ((index, node) in road.withIndex()) place[node] = index
            val begins = IntArray(road.size + 1)
            for ((index, node) in road.withIndex()) begins[index + 1] = begins[index] + starts[node + 1] - starts[node]
            val ends = IntArray(begins[road.size])
            val climb = FloatArray(ends.size)
            val length = FloatArray(ends.size)
            for ((index, node) in road.withIndex()) {
                for (offset in 0 until starts[node + 1] - starts[node]) {
                    ends[begins[index] + offset] = place[tos[starts[node] + offset]]
                    climb[begins[index] + offset] = climbs[starts[node] + offset]
                    length[begins[index] + offset] = lengths[starts[node] + offset]
                }
            }
            for (node in road) place[node] = -1
            return Web(begins, ends, climb, length)
        }

        /** [levelled] of nodes all joined to each other. */
        private fun held(heights: FloatArray, lows: FloatArray, high: FloatArray): FloatArray {
            var web = this
            val low = lows.copyOf()
            val needed = FloatArray(heights.size) { 1f }
            fun steepened(eased: Boolean): Web {
                val steeper = climbs.copyOf()
                for (node in heights.indices) {
                    for (index in starts[node] until starts[node + 1]) {
                        var more = SwiftMath.max(needed[node], needed[tos[index]])
                        if (!(more > 1f)) continue
                        if (eased) more *= STEEPENING_EASE
                        steeper[index] = climbs[index] * more
                        if (eased) {
                            val give = if (climbs[index] > 0f) SLOPE_GIVE else LEVEL_GIVE
                            steeper[index] += give * lengths[index] * (more - 1f)
                        }
                    }
                }
                return Web(starts, tos, steeper, lengths)
            }
            var ceiling = under(high)
            var floor = over(low)
            var isEased = true
            for (attempt in 0 until STEEPENINGS) {
                val stuck = heights.indices.filter { floor[it] > ceiling[it] + 0.01f }
                if (stuck.isEmpty()) break
                for (node in stuck) {
                    needed[node] *= STEEPENING
                    low[node] = SwiftMath.max(low[node], heights[node] - TALLEST_FILL)
                }
                web = steepened(eased = false)
                ceiling = web.under(high)
                floor = web.over(low)
                isEased = false
            }
            if (!isEased) {
                web = steepened(eased = true)
                ceiling = web.under(high)
                floor = web.over(low)
            }
            val up = web.over(FloatArray(heights.size) { SwiftMath.min(heights[it], ceiling[it]) })
            val down = web.under(FloatArray(heights.size) { SwiftMath.max(heights[it], floor[it]) })
            return FloatArray(heights.size) { node ->
                val road = if (floor[node] <= ceiling[node]) (up[node] + down[node]) * 0.5f else (floor[node] + ceiling[node]) * 0.5f
                SwiftMath.max(low[node], SwiftMath.min(high[node], road))
            }
        }

        companion object {
            operator fun invoke(count: Int, links: List<Link>): Web {
                val starts = IntArray(count + 1)
                for (link in links) {
                    starts[link.from + 1] += 1
                    starts[link.to + 1] += 1
                }
                for (index in 0 until count) starts[index + 1] += starts[index]
                val next = starts.copyOf()
                val tos = IntArray(links.size * 2)
                val climbs = FloatArray(links.size * 2)
                val lengths = FloatArray(links.size * 2)
                for (link in links) {
                    for ((here, there) in listOf(link.from to link.to, link.to to link.from)) {
                        tos[next[here]] = there
                        climbs[next[here]] = link.climb
                        lengths[next[here]] = link.length
                        next[here] += 1
                    }
                }
                return Web(starts, tos, climbs, lengths)
            }
        }
    }

    /** The least height first. */
    private class Heap {
        class Item(val height: Float, val node: Int)

        private val items = ArrayList<Item>()

        private fun before(a: Item, b: Item): Boolean = if (a.height != b.height) a.height < b.height else a.node < b.node

        private fun swap(a: Int, b: Int) {
            val kept = items[a]
            items[a] = items[b]
            items[b] = kept
        }

        fun push(item: Item) {
            items.add(item)
            var child = items.size - 1
            while (child > 0) {
                val parent = (child - 1) / 2
                if (!before(items[child], items[parent])) return
                swap(child, parent)
                child = parent
            }
        }

        fun pop(): Item? {
            if (items.isEmpty()) return null
            val first = items[0]
            val last = items.removeAt(items.size - 1)
            if (items.isEmpty()) return first
            items[0] = last
            var parent = 0
            while (true) {
                var least = parent
                for (child in intArrayOf(parent * 2 + 1, parent * 2 + 2)) {
                    if (child < items.size && before(items[child], items[least])) least = child
                }
                if (least == parent) return first
                swap(parent, least)
                parent = least
            }
        }
    }
}
