package io.github.a91453.railwaygame

/*
 * Decision 2181 (Android port of Phase 4.5 Stages S3 and S5 and Phase 4.6
 * Stage W2a, ARCHITECTURE decisions 29, 31 and 51): how a placed train moves,
 * `Sources/GameCore/Railway/TrainMovement.swift`, rule for rule.
 *
 * A train never chooses a way itself. Each game minute it travels up to its
 * rate, first to the end of the edge it is on, then along the edges its path
 * names, one after another. It stops where the path is used up or the next
 * edge cannot be entered, and the distance it could not use is dropped.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Edges are their
 * numbers, a place on the track is decision 2153's [EmptyRunPlatPosition] (iOS
 * `TrainPosition`). Where Swift stops on a precondition this throws
 * [IllegalArgumentException], on an overflow [ArithmeticException]. Change iOS
 * first: the tests lock the Swift source.
 */

/** A train's rate and the explicit path ahead of it (iOS `TrainMovement`). */
internal data class TrainMovement(
    /** World units a game minute, shared out over its seconds; never negative, 0 stands still and keeps the path. */
    val rate: Long,
    /** How many of [edges] the train has entered; 0 once they are spent, when [edges] is empty. */
    val cursor: Int,
    /** The edges the train enters in order after the one it is on; those before [cursor] have been entered already. */
    val edges: List<Long> = emptyList(),
    /**
     * How far along the last edge of its path the train stops, measured the way
     * it travels it, or `null` to run to the end of that edge.
     */
    val end: Long? = null,
) : MultiRegionEncodable {
    /** The edges not yet entered, in order. */
    val remainingEdges: List<Long>
        get() = if (edges.isEmpty()) emptyList() else edges.subList(cursor, edges.size)

    /** Whether any edge is still to be entered. */
    val hasRemainingPath: Boolean get() = remainingEdges.isNotEmpty()

    /**
     * Whether the fields have a shape any world could hold: a rate of 0 or more,
     * a cursor inside the edges (0 when there are none), edges numbered from 1
     * with none straight after itself, and an end of 0 or more, above 0 while
     * edges are left.
     */
    val isWellFormed: Boolean
        get() {
            if (rate < 0) return false
            if (end != null && end < (if (edges.isEmpty()) 0L else 1L)) return false
            if (if (edges.isEmpty()) cursor != 0 else cursor !in edges.indices) return false
            if (edges.any { it < 1 }) return false
            return (1..edges.lastIndex).none { edges[it] == edges[it - 1] }
        }

    /**
     * Whether this movement fits a train at [position], judged without a map.
     * An unplaced train is idle. Otherwise the last edge entered is the one the
     * train is on, the first left is not, and with none left the path does not
     * end behind the train.
     */
    fun fits(position: EmptyRunPlatPosition?): Boolean {
        if (position == null) return this == IDLE
        if (edges.isEmpty()) return end == null || position.offset <= end
        if (cursor >= 1 && edges[cursor - 1] != position.traversal.edge) return false
        return edges[cursor] != position.traversal.edge
    }

    /** `{"rate", "cursor"}`, with `"edges"` when there are any and `"end"` when the path has one. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "rate" to MultiRegionJson.number(rate),
        "cursor" to MultiRegionJson.number(cursor.toLong()),
        "edges" to if (edges.isEmpty()) null else MultiRegionJson.numbers(edges),
        "end" to end?.let(MultiRegionJson::number),
    )

    companion object {
        /** No rate and no path: every unplaced train, and every newly placed one. */
        val IDLE = TrainMovement(rate = 0, cursor = 0)

        /**
         * Reads what [toJson] writes, refusing a movement that is not well
         * formed and an explicit null. An empty `"continuation"`, the grid's
         * path saves before version 6 wrote, is still read; any other is
         * refused, as the grid is gone.
         */
        fun fromJson(json: JsonValue): TrainMovement {
            val members = MultiRegionJsonObject(json)
            if ("continuation" in members.keys && MultiRegionJson.list(members.value("continuation")) { it }.isNotEmpty()) {
                throw MultiRegionDecodingException(
                    "A path on the grid (\"continuation\") is no longer supported: the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
            }
            val movement = TrainMovement(
                rate = members.long("rate"),
                cursor = members.int("cursor"),
                edges = if ("edges" in members.keys) members.longs("edges") else emptyList(),
                end = if ("end" in members.keys) members.long("end") else null,
            )
            if (!movement.isWellFormed) {
                throw MultiRegionDecodingException(
                    "A train movement needs a non-negative rate, a cursor inside its edges unless they are spent, edges from 1 without an edge straight after itself, and an end that is not negative, and above 0 while edges are left.",
                )
            }
            return movement
        }

        fun fromJson(text: String): TrainMovement = fromJson(MultiRegionJson.parse(text))
    }
}

/** An edge a train may enter: the way it travels it, and its length. */
internal data class TrainMovementEntry(val traversal: InterlockingTraversal, val length: Long)

/** Where a train ends up after travelling, and the cursor it ends with. */
internal data class TrainMovementTravel(val position: EmptyRunPlatPosition, val cursor: Int)

/** The movement rules of `TrainMovement.swift` that belong to no one movement. */
internal object TrainMovementEngine {
    /**
     * The units a train with [rate] units a minute may travel from second
     * [start] to second [end] of a minute: `⌊rate·end/60⌋ − ⌊rate·start/60⌋`, so
     * a minute's seconds add up to exactly [rate].
     */
    fun distance(rate: Long, start: Long, end: Long): Long {
        require(rate >= 0 && start in 0..end && end <= GameTime.SECONDS_PER_MINUTE) {
            "distance needs a rate of 0 or more and seconds within a minute"
        }
        // ⌊rate·s/60⌋ = q·s + ⌊r·s/60⌋ for rate = 60q + r: no overflow.
        fun covered(second: Long): Long =
            rate / GameTime.SECONDS_PER_MINUTE * second + rate % GameTime.SECONDS_PER_MINUTE * second / GameTime.SECONDS_PER_MINUTE
        return covered(end) - covered(start)
    }

    /**
     * Where a train ends up after travelling up to [distance] units from
     * [offset] along [traversal], an edge [length] long, and then [edges] from
     * entry [cursor] on.
     *
     * - Reaching the end of an edge exactly stops there and never looks at the
     *   next entry.
     * - With distance left there, the train enters the next entry only if
     *   [enter] gives it; otherwise it stops at the end of its edge, the entry
     *   stays unconsumed and the rest of [distance] is unused.
     * - On the last edge of the path a path that ends at [end] stops the train
     *   there.
     */
    fun travel(
        traversal: InterlockingTraversal,
        offset: Long,
        length: Long,
        distance: Long,
        edges: List<Long>,
        cursor: Int,
        end: Long? = null,
        enter: (InterlockingTraversal, Long) -> TrainMovementEntry?,
    ): TrainMovementTravel {
        require(distance >= 0) { "travel needs a distance of 0 or more" }
        var budget = distance
        var next = cursor
        var current = traversal
        var at = offset
        var edgeLength = length
        while (true) {
            if (next == edges.size && end != null) {
                require(at <= end) { "travel needs the train not to be past the end of its path" }
                val left = Math.subtractExact(end, at)
                return TrainMovementTravel(EmptyRunPlatPosition(current, if (budget >= left) end else at + budget), next)
            }
            val toEnd = Math.subtractExact(edgeLength, at)
            if (budget <= toEnd) return TrainMovementTravel(EmptyRunPlatPosition(current, at + budget), next)
            budget = Math.subtractExact(budget, toEnd)
            val entry = if (next < edges.size) enter(current, edges[next]) else null
            if (entry == null) return TrainMovementTravel(EmptyRunPlatPosition(current, edgeLength), next)
            next += 1
            current = entry.traversal
            at = 0
            edgeLength = entry.length
        }
    }
}
