package io.github.a91453.railwaygame

/*
 * Decision 2178 (Android port of decision 703): the per-train assigned-line
 * and ring-line lookup index of `Sources/GameCore/Railway/TrainLineIndex.swift`,
 * rule for rule.
 *
 * Derived from the lines alone and never saved. Keeps a value snapshot of the
 * lines it was built from and rebuilds automatically whenever the lines
 * change, so every lookup answers identically to linear search across all
 * lines and services.
 *
 * Pure values, exact 64-bit IDs. GameCore stays the one authority for a
 * running game; nothing in the app reads this yet. Change iOS first: the tests
 * lock the Swift source.
 */

/** A service line snapshot as read by [TrainLineIndex] (`ServiceLine`). */
internal data class TrainLineIndexLine(
    val id: Long,
    /** Trains assigned to the base service (service 0). */
    val trains: List<Long> = emptyList(),
    /** Trains assigned to each pattern (services `1..patternTrains.size`). */
    val patternTrains: List<List<Long>> = emptyList(),
    /** Whether the line is a ring line (decision 49). */
    val isRing: Boolean = false,
) {
    /** Total services on the line: base service plus patterns (`ServiceLine.serviceCount`). */
    val serviceCount: Int get() = 1 + patternTrains.size

    /** Trains assigned to [service] (`ServiceLine.trains(ofService:)`). */
    fun trainsOfService(service: Int): List<Long> =
        if (service == 0) trains else patternTrains[service - 1]
}

/**
 * Cached lookup of which line each train is assigned to and whether it belongs
 * to a ring's own trains (`GameWorld.TrainLineIndex`, decision 703).
 */
internal class TrainLineIndex {
    private var lines: List<TrainLineIndexLine> = emptyList()
    private val indices: MutableMap<Long, Int> = HashMap()
    private val ring: MutableSet<Long> = HashSet()

    /**
     * The index in [inLines] of the line train [id] is assigned to (its own
     * service or a pattern): the first line with the ID of the first line that
     * has the train; `null` if it is on none (`TrainLineIndex.index(of:in:)`).
     */
    fun index(of: Long, inLines: List<TrainLineIndexLine>): Int? {
        look(at = inLines)
        return indices[of]
    }

    /**
     * Whether train [id] is one of a ring's own trains in [inLines]
     * (`TrainLineIndex.isOnRing(_:in:)`, decision 49).
     */
    fun isOnRing(id: Long, inLines: List<TrainLineIndexLine>): Boolean {
        look(at = inLines)
        return id in ring
    }

    private fun look(at: List<TrainLineIndexLine>) {
        if (this.lines != at) {
            indices.clear()
            ring.clear()
            val first = HashMap<Long, Int>()
            for ((index, line) in at.withIndex()) {
                val found = first.getOrPut(line.id) { index }
                for (service in 0 until line.serviceCount) {
                    for (train in line.trainsOfService(service)) {
                        if (train !in indices) {
                            indices[train] = found
                        }
                    }
                }
                if (line.isRing) {
                    ring.addAll(line.trains)
                }
            }
            // Value snapshot matching Swift's copy-on-write array semantics.
            this.lines = at.toList()
        }
    }
}

/** World-level helpers for [TrainLineIndex] (`GameWorld.assignedLineIndex` / `assignedLine`). */
internal object TrainLineIndexEngine {
    /** Index in [lines] of the line train [id] is assigned to (`GameWorld.assignedLineIndex(of:known:)`). */
    fun assignedLineIndex(
        of: Long,
        lines: List<TrainLineIndexLine>,
        known: TrainLineIndex,
    ): Int? = known.index(of = of, inLines = lines)

    /** Line in [lines] that train [id] is assigned to (`GameWorld.assignedLine(of:memo:)`). */
    fun assignedLine(
        of: Long,
        lines: List<TrainLineIndexLine>,
        known: TrainLineIndex,
    ): TrainLineIndexLine? = assignedLineIndex(of = of, lines = lines, known = known)?.let { lines[it] }
}
