package io.github.a91453.railwaygame

/*
 * Decision 2180 (Android port of ARCHITECTURE decision 29, Stage S3, Stage S5
 * and decision 716): deterministic shortest-route search on the railway graph,
 * a 1:1 port of `Sources/GameCore/Railway/TrainRoute.swift`.
 *
 * Three-pass shortest-path kernel (`TrainRoute.shortest`):
 * 1. Dijkstra over a FIFO tie-breaking binary heap, stopping once distance
 *    exceeds the nearest destination;
 * 2. Reverse pass over settled states marking those on a shortest path to a
 *    destination at the optimal distance;
 * 3. Forward lexicographic walk from `start` choosing the first step in
 *    `next`'s order that keeps to the optimal distance.
 *
 * Pure values, whole numbers only: GameCore stays the sole authority for a
 * running game. Change iOS first: the tests lock the Swift source.
 */

/** Network snapshot read by [TrainRouteEngine.route] (`RailwayNetwork` + closures). */
internal data class TrainRouteNetwork(
    val track: InterlockingNetwork,
    val closedEdges: Set<Long> = emptySet(),
    val closingEdges: Set<Long> = emptySet(),
) {
    fun node(id: Long): InterlockingNode? = track.node(id)

    fun edge(id: Long): InterlockingEdge? = track.edge(id)

    fun isClosed(edgeId: Long): Boolean = edgeId in closedEdges

    fun isClosing(edgeId: Long): Boolean = edgeId in closingEdges

    fun endNode(traversal: InterlockingTraversal): Long? =
        track.edge(traversal.edge)?.end(traversal.direction)

    /** Whether [position] is well formed and lies on [track] (`GameWorld.isOnTrack(_:)`). */
    fun isOnTrack(position: TrainPosition): Boolean {
        if (!position.isWellFormed) return false
        return when (position) {
            is TrainPosition.OnEdge -> {
                val edge = track.edge(position.traversal.edge) ?: return false
                position.offset in 0L..edge.length
            }
        }
    }

    /** Traversals a train may enter after [traversal], in exit order (`GameWorld.transitions(after:)`). */
    fun transitions(after: InterlockingTraversal): List<InterlockingTraversal> {
        val nodeId = endNode(after) ?: return emptyList()
        val exits = track.node(nodeId)?.ends?.firstOrNull { it.edge == after.edge }?.exits ?: return emptyList()
        return exits.mapNotNull { exitEdge -> track.edge(exitEdge)?.traversalLeaving(nodeId) }
    }
}

/** Deterministic shortest-route kernel (`TrainRoute`, decision 29). */
internal object TrainRoute {
    /**
     * Shortest route from [start] to a state accepted by [isDestination], as
     * the states after [start] in order; empty when [start] is a destination,
     * `null` when none can be reached (`TrainRoute.shortest`).
     *
     * Among routes of least total length, selects the one whose choices come
     * first in [next]'s order, compared step by step from [start].
     */
    fun <Place> shortest(
        start: Place,
        isDestination: (Place) -> Boolean,
        next: (Place) -> List<Pair<Place, Long>>,
    ): List<Place>? {
        val distance = HashMap<Place, Long>()
        distance[start] = 0L
        val steps = HashMap<Place, List<Pair<Place, Long>>>()
        val settled = ArrayList<Place>()
        val done = HashSet<Place>()
        val queue = SearchQueue<Place>()
        queue.push(start, 0L)
        var bound: Long? = null
        while (true) {
            val popped = queue.pop() ?: break
            val (place, reached) = popped
            if (bound != null && reached > bound) break
            if (reached != distance[place] || !done.add(place)) continue
            settled += place
            if (isDestination(place)) {
                if (bound == null) bound = reached
                continue
            }
            if (bound != null && reached >= bound) continue
            val following = next(place)
            steps[place] = following
            for ((neighbor, length) in following) {
                val through = Math.addExact(reached, length)
                val known = distance[neighbor] ?: Long.MAX_VALUE
                if (through < known) {
                    distance[neighbor] = through
                    queue.push(neighbor, through)
                }
            }
        }
        val optimal = bound ?: return null

        val leads = HashSet<Place>()
        for (index in settled.size - 1 downTo 0) {
            val place = settled[index]
            val reached = distance.getValue(place)
            if (isDestination(place)) {
                if (reached == optimal) leads += place
            } else {
                val outgoing = steps[place].orEmpty()
                if (outgoing.any { (target, length) -> target in leads && distance[target] == Math.addExact(reached, length) }) {
                    leads += place
                }
            }
        }

        val route = ArrayList<Place>()
        var place = start
        while (!isDestination(place)) {
            val reached = distance.getValue(place)
            val step = steps[place].orEmpty().firstOrNull { (target, length) ->
                target in leads && distance[target] == Math.addExact(reached, length)
            } ?: error("the walk keeps to places that lead to a destination")
            route += step.first
            place = step.first
        }
        return route
    }

    /** Binary min-heap ordered by `(distance, insertionOrder)` (`SearchQueue`). */
    private class SearchQueue<Place> {
        private class Entry<Place>(val place: Place, val distance: Long, val order: Int)

        private val heap = ArrayList<Entry<Place>>()
        private var pushed = 0

        fun push(place: Place, distance: Long) {
            heap += Entry(place, distance, pushed)
            pushed = Math.addExact(pushed, 1)
            var child = heap.size - 1
            while (child > 0) {
                val parent = (child - 1) / 2
                if (!precedes(heap[child], heap[parent])) break
                val tmp = heap[child]
                heap[child] = heap[parent]
                heap[parent] = tmp
                child = parent
            }
        }

        fun pop(): Pair<Place, Long>? {
            if (heap.isEmpty()) return null
            val top = heap[0]
            val last = heap.removeAt(heap.size - 1)
            if (heap.isNotEmpty()) {
                heap[0] = last
                var parent = 0
                while (true) {
                    val left = 2 * parent + 1
                    val right = left + 1
                    var smallest = parent
                    if (left < heap.size && precedes(heap[left], heap[smallest])) smallest = left
                    if (right < heap.size && precedes(heap[right], heap[smallest])) smallest = right
                    if (smallest == parent) break
                    val tmp = heap[parent]
                    heap[parent] = heap[smallest]
                    heap[smallest] = tmp
                    parent = smallest
                }
            }
            return top.place to top.distance
        }

        private fun precedes(a: Entry<Place>, b: Entry<Place>): Boolean =
            if (a.distance != b.distance) a.distance < b.distance else a.order < b.order
    }
}

/** Railway graph routing wrapper (`GameWorld.route(from:to:)`). */
internal object TrainRouteEngine {
    /**
     * Shortest route taking a train at [from] to [toNode], respecting closed
     * and closing track rules (decision 716); `null` if [from] is not on track,
     * [toNode] does not exist, or no route exists (`GameWorld.route(from:to:)`).
     */
    fun route(
        network: TrainRouteNetwork,
        from: TrainPosition,
        toNode: Long,
    ): List<InterlockingTraversal>? {
        if (!network.isOnTrack(from) || network.node(toNode) == null) return null
        return when (from) {
            is TrainPosition.OnEdge -> {
                val leaving = network.isClosing(from.traversal.edge)
                TrainRoute.shortest(
                    start = from.traversal,
                    isDestination = { network.endNode(it) == toNode },
                    next = { arrival ->
                        network.transitions(arrival)
                            .filter { !network.isClosed(it.edge) && (leaving || !network.isClosing(it.edge)) }
                            .map { it to requireNotNull(network.edge(it.edge)) { "Unknown edge ${it.edge}" }.length }
                    },
                )
            }
        }
    }
}
