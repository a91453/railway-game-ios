package io.github.a91453.railwaygame

/*
 * Decision 2136 (Android port of decisions 212, 287 and 1199): the block
 * section rules of `Sources/GameCore/Railway/BlockSections.swift`, rule for
 * rule, over plain values.
 *
 * With block sections on, every edge is cut into blocks of
 * [BlockSectionsEngine.BLOCK_LENGTH] from its `from` node, its ends bounding
 * blocks too, and the authority of a train following others ends at a block's
 * boundary, still [BlockSectionsEngine.FOLLOWING_GAP] short of the track the
 * trains ahead hold. No boundary lies at a junction, near one, or where a
 * train standing there would foul another track.
 *
 * GameCore stays the only authority for a running game. Nothing here reads or
 * changes a world. Which track other trains hold, and which spans of two edges
 * foul each other, GameCore works out from its trains and the drawn shape of
 * the track; both come in as values (`free`, and
 * [BlockSectionsNetwork.foulingSpans]). The Swift file has no signal aspects,
 * so neither has this one.
 */

/** A stretch of an edge's chainage, from [start] to [end], from the edge's `from` node (`TrackSpan`). */
internal data class BlockSectionsSpan(val edge: Long, val start: Long, val end: Long)

/** Where a platform lies along an edge: its ends cut the edge's spans (`TrackPlatform`). */
internal data class BlockSectionsPlatform(val edge: Long, val start: Long, val end: Long)

/**
 * A part of a route on one edge: from [from] to [to], measured from where a
 * train going that way enters the edge (`TrackStretch`).
 */
internal data class BlockSectionsStretch(val traversal: InterlockingTraversal, val from: Long, val to: Long)

/** A train's route ahead of its head and how far from the head each stretch ends (`AuthorityEnvelopes`). */
internal data class BlockSectionsRoute(val stretches: List<BlockSectionsStretch>, val ends: List<Long>) {
    init {
        require(stretches.size == ends.size) { "Every stretch has one end." }
    }

    /** The length of the route. */
    val length: Long get() = ends.lastOrNull() ?: 0

    companion object {
        /** The route along [stretches], each end saturating (`authorityEnvelopes(of:along:)`). */
        fun along(stretches: List<BlockSectionsStretch>): BlockSectionsRoute {
            var end = 0L
            return BlockSectionsRoute(stretches, stretches.map { stretch ->
                end = BlockSectionsEngine.sumOrNull(end, stretch.to - stretch.from) ?: Long.MAX_VALUE
                end
            })
        }
    }
}

/** The track the block rules read: the network, its platforms, and the spans that foul spans of other edges. */
internal data class BlockSectionsNetwork(
    val track: InterlockingNetwork,
    val platforms: List<BlockSectionsPlatform> = emptyList(),
    /** For every span that fouls spans of other edges, those spans (`RailwayNetwork.foulingSpans`). */
    val foulingSpans: Map<BlockSectionsSpan, Set<BlockSectionsSpan>> = emptyMap(),
) {
    private val edgeSpans = track.edges.associate { edge ->
        edge.id to BlockSectionsEngine.spans(edge.id, edge.length, platforms.filter { it.edge == edge.id })
    }

    /** The spans of edge [id], in order along it; none when it is not on the network. */
    fun spans(id: Long): List<BlockSectionsSpan> = edgeSpans[id].orEmpty()
}

/** The rules of decisions 212, 287 and 1199. */
internal object BlockSectionsEngine {
    /** The length of a block section: 1.5 km (`GameWorld.blockLength`). */
    const val BLOCK_LENGTH = 96_000L

    /** How far short of the track the trains ahead hold a following train's authority ends: 400 m (`GameWorld.followingGap`). */
    const val FOLLOWING_GAP = 25_600L

    /** How near a junction no block ends: 16 m (`RailwayNetwork.junctionZone`). */
    const val JUNCTION_ZONE = 1_024L

    /** The longest a span of an edge is: 16 m (`RailwayNetwork.spanLength`). */
    const val SPAN_LENGTH = 1_024L

    /**
     * How far a following train's authority may reach along [route] when the
     * track as far as [free] is clear: [FOLLOWING_GAP] short of it and, with
     * [blockSections], back to the boundary of a block at or before that.
     */
    fun followingAuthority(network: BlockSectionsNetwork, route: BlockSectionsRoute, free: Long, blockSections: Boolean): Long {
        val authority = Math.subtractExact(free, FOLLOWING_GAP)
        return if (blockSections) blockBoundaryAtOrBefore(network, route, authority) else authority
    }

    /**
     * How far clear a following train's track must be for its authority to
     * reach beyond [held]: one past [FOLLOWING_GAP] beyond it, or, with
     * [blockSections], [FOLLOWING_GAP] beyond the next block's boundary;
     * `null` when only its whole route will do.
     */
    fun reachToExtend(network: BlockSectionsNetwork, route: BlockSectionsRoute, held: Long, blockSections: Boolean): Long? {
        if (!blockSections) return sumOrNull(held, FOLLOWING_GAP + 1)
        val boundary = blockBoundaryAfter(network, route, held) ?: return null
        return sumOrNull(boundary, FOLLOWING_GAP)
    }

    /**
     * The farthest block boundary along [route], measured from the head, at or
     * before [distance]; 0 when there is none beyond the head.
     */
    fun blockBoundaryAtOrBefore(network: BlockSectionsNetwork, route: BlockSectionsRoute, distance: Long): Long {
        if (distance <= 0 || route.stretches.isEmpty()) return 0
        val last = route.ends.indexOfFirst { distance <= it }.takeIf { it >= 0 } ?: route.stretches.lastIndex
        val within = minOf(distance, route.length)
        for (index in last downTo 0) {
            val start = if (index == 0) 0L else route.ends[index - 1]
            val limit = if (index == last) within - start else route.ends[index] - start
            lastBoundary(network, route.stretches[index], limit)?.let { return start + it }
        }
        return 0
    }

    /** The nearest block boundary along [route] beyond [distance], or `null` when there is none before its end. */
    fun blockBoundaryAfter(network: BlockSectionsNetwork, route: BlockSectionsRoute, distance: Long): Long? {
        val beyond = maxOf(distance, 0L)
        val first = route.ends.indexOfFirst { beyond < it }
        if (first < 0) return null
        for (index in first..route.stretches.lastIndex) {
            val start = if (index == 0) 0L else route.ends[index - 1]
            firstBoundary(network, route.stretches[index], beyond - start)?.let { return start + it }
        }
        return null
    }

    /**
     * Whether [chainage] along [edge], measured from its `from` node, bounds a
     * block: an end of the edge or a whole number of [BLOCK_LENGTH], never
     * within [JUNCTION_ZONE] of a junction, nor where a train standing there
     * would foul another track (decision 287).
     */
    fun isBlockBoundary(network: BlockSectionsNetwork, edge: InterlockingEdge, chainage: Long): Boolean {
        if (isJunction(network, edge.from) && chainage < JUNCTION_ZONE) return false
        if (isJunction(network, edge.to) && edge.length - chainage < JUNCTION_ZONE) return false
        if (chainage != 0L && chainage != edge.length && chainage % BLOCK_LENGTH != 0L) return false
        return isClear(network, edge.id, chainage)
    }

    /**
     * Whether a train whose head stands at [chainage] along edge [edge] is
     * clear of every other track: no span that reaches the point (on a span's
     * end, both) fouls a span of another edge.
     */
    fun isClear(network: BlockSectionsNetwork, edge: Long, chainage: Long): Boolean {
        val spans = network.spans(edge)
        // The first span ending at or after the point, then each that starts by it.
        var low = 0
        var high = spans.size
        while (low < high) {
            val middle = (low + high) / 2
            if (spans[middle].end < chainage) low = middle + 1 else high = middle
        }
        while (low < spans.size && spans[low].start <= chainage) {
            if (!network.foulingSpans[spans[low]].isNullOrEmpty()) return false
            low += 1
        }
        return true
    }

    /** Whether more than two edges end at [node]. */
    fun isJunction(network: BlockSectionsNetwork, node: Long): Boolean =
        (network.track.node(node)?.ends?.size ?: 0) > 2

    /**
     * The spans of edge [edge], [length] long: the fewest equal parts no longer
     * than [SPAN_LENGTH] (the `k`-th of `n` boundaries at `k * length / n`), cut
     * again at the ends of every one of [platforms], the platforms on it.
     */
    fun spans(edge: Long, length: Long, platforms: List<BlockSectionsPlatform> = emptyList()): List<BlockSectionsSpan> {
        require(length > 0) { "An edge's spans need a length." }
        val count = (length + SPAN_LENGTH - 1) / SPAN_LENGTH
        val boundaries = (0..count).map { Math.multiplyExact(it, length) / count } +
            platforms.flatMap { listOf(it.start, it.end) }.filter { it <= length }
        return boundaries.distinct().sorted().zipWithNext { start, end -> BlockSectionsSpan(edge, start, end) }
    }

    /** [a] and [b] together, or `null` when that does not fit. */
    fun sumOrNull(a: Long, b: Long): Long? {
        val sum = a + b
        return if ((a xor sum) and (b xor sum) < 0) null else sum
    }

    /**
     * The largest block boundary on [stretch] up to [limit] from where it
     * starts, looked for from the far end back without gathering a list
     * (decision 1199).
     */
    private fun lastBoundary(network: BlockSectionsNetwork, stretch: BlockSectionsStretch, limit: Long): Long? {
        val edge = network.track.edge(stretch.traversal.edge) ?: return null
        val forward = stretch.traversal.direction == InterlockingDirection.FORWARD
        val low = stretch.from
        val high = if (limit >= stretch.to - low) stretch.to else low + limit
        if (low > high) return null
        val length = edge.length
        val farthest = if (stretch.to == length) high else minOf(high, stretch.to - 1)
        val nearest = if (low == 0L) 0L else low + 1
        if (nearest > farthest) return null

        fun bounds(point: Long) = isBlockBoundary(network, edge, if (forward) point else length - point)

        if (farthest == length && bounds(length)) return length - low
        if (forward) {
            var point = minOf(farthest, length - 1) / BLOCK_LENGTH * BLOCK_LENGTH
            while (point >= maxOf(nearest, BLOCK_LENGTH)) {
                if (bounds(point)) return point - low
                point -= BLOCK_LENGTH
            }
        } else {
            // The points are `length - block`: farther along is a smaller block.
            var block = (maxOf(1L, length - farthest) + BLOCK_LENGTH - 1) / BLOCK_LENGTH * BLOCK_LENGTH
            val largest = minOf(length - 1, length - nearest)
            while (block <= largest) {
                val point = length - block
                if (bounds(point)) return point - low
                block += BLOCK_LENGTH
            }
        }
        if (nearest == 0L && bounds(0)) return -low
        return null
    }

    /**
     * The smallest block boundary on [stretch] strictly past [after] from where
     * it starts, looked for from the near end on without gathering a list
     * (decision 1199).
     */
    private fun firstBoundary(network: BlockSectionsNetwork, stretch: BlockSectionsStretch, after: Long): Long? {
        val edge = network.track.edge(stretch.traversal.edge) ?: return null
        val forward = stretch.traversal.direction == InterlockingDirection.FORWARD
        val low = stretch.from
        val high = stretch.to
        if (low > high) return null
        val length = edge.length
        val farthest = if (stretch.to == length) high else stretch.to - 1
        val start = if (low == 0L) 0L else low + 1
        if (after >= farthest - low) return null
        val nearest = if (after >= 0) maxOf(start, low + after + 1) else start
        if (nearest > farthest) return null

        fun bounds(point: Long) = isBlockBoundary(network, edge, if (forward) point else length - point)

        if (nearest == 0L && bounds(0)) return -low
        if (forward) {
            var point = (maxOf(nearest, BLOCK_LENGTH) + BLOCK_LENGTH - 1) / BLOCK_LENGTH * BLOCK_LENGTH
            val last = minOf(farthest, length - 1)
            while (point <= last) {
                if (bounds(point)) return point - low
                point += BLOCK_LENGTH
            }
        } else {
            // The points are `length - block`: farther along is a smaller block.
            val smallest = maxOf(1L, length - farthest)
            var block = minOf(length - 1, length - nearest) / BLOCK_LENGTH * BLOCK_LENGTH
            while (block >= smallest && block > 0) {
                val point = length - block
                if (bounds(point)) return point - low
                block -= BLOCK_LENGTH
            }
        }
        if (farthest == length && bounds(length)) return length - low
        return null
    }
}
