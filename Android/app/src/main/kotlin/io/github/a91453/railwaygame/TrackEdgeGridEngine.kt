package io.github.a91453.railwaygame

/*
 * Decision 2148 (Android port of decision 1896): where each edge of the
 * network lies, by squares of the plan, as
 * `Sources/GameCore/Geometry/TrackEdgeGrid.swift` keeps it. What a new edge
 * is checked against, and what fouls it, is found among the edges near it
 * rather than by going through every edge of the network.
 *
 * The grid only says which edges to ask; the answer is still each rule's own
 * test on the edge, so it is the same as asking all of them. Edges are their
 * whole-number ids (iOS `TrackEdgeID`), nodes likewise (`TrackNodeID`). Where
 * Swift traps on an overflow this throws [ArithmeticException]; where it
 * stops on a precondition, [IllegalArgumentException].
 */

/** An edge's box in plan, corners in order (the plan part of iOS `PlanBox`). */
internal data class TrackEdgeGridBox(val minimum: CatalogPlanPoint, val maximum: CatalogPlanPoint)

/**
 * The network's edges by the squares of the plan their boxes touch (iOS
 * `TrackEdgeGrid`). Derived from the edges and where their nodes stand,
 * never saved. A value type in Swift: [copy] gives an independent grid.
 * Two grids are always equal, as in Swift: the order edges were noted in is
 * not part of a network.
 */
internal class TrackEdgeGrid private constructor(private val squares: LinkedHashMap<TrackEdgeGridSquare, MutableList<Long>>) {
    constructor() : this(LinkedHashMap())

    /** Notes edge [id], which it does not have, lying in [box]. */
    fun insert(id: Long, box: TrackEdgeGridBox) {
        val cover = TrackEdgeGridCover(box)
        if (cover.count > MOST_SQUARES) {
            squares.getOrPut(TrackEdgeGridSquare.WIDE) { mutableListOf() }.add(id)
            return
        }
        cover.forEach { squares.getOrPut(it) { mutableListOf() }.add(id) }
    }

    /** Forgets edge [id], which was noted lying in [box]. */
    fun remove(id: Long, box: TrackEdgeGridBox) {
        val cover = TrackEdgeGridCover(box)
        if (cover.count > MOST_SQUARES) {
            forget(id, TrackEdgeGridSquare.WIDE)
            return
        }
        cover.forEach { forget(id, it) }
    }

    private fun forget(id: Long, square: TrackEdgeGridSquare) {
        val edges = squares[square] ?: return
        edges.removeAll { it == id }
        if (edges.isEmpty()) squares.remove(square)
    }

    /**
     * Every edge whose box, widened by [margin] in plan, meets [box], edges
     * included, and some that lie near it without; each once, in ascending
     * order.
     */
    fun edgesNear(box: TrackEdgeGridBox, margin: Long): List<Long> {
        val found = ArrayList<Long>(squares[TrackEdgeGridSquare.WIDE] ?: emptyList())
        val cover = TrackEdgeGridCover(box, margin)
        if (cover.count <= squares.size.toLong()) {
            cover.forEach { square -> squares[square]?.let(found::addAll) }
        } else {
            // A box over most of the map: fewer squares hold track.
            for ((square, edges) in squares) {
                if (square.column in cover.columns && square.row in cover.rows) found.addAll(edges)
            }
        }
        found.sort()
        val unique = ArrayList<Long>(found.size)
        for (id in found) if (unique.isEmpty() || unique.last() != id) unique.add(id)
        return unique
    }

    /** An independent grid holding the same edges, as a Swift copy is. */
    fun copy(): TrackEdgeGrid = TrackEdgeGrid(LinkedHashMap(squares.mapValues { (_, edges) -> edges.toMutableList() }))

    override fun equals(other: Any?): Boolean = other is TrackEdgeGrid

    override fun hashCode(): Int = 0

    companion object {
        /** A square's side is 2 to this many units: 16,384 units, 256 m. */
        const val SIDE_SHIFT: Long = 14

        /** An edge whose box touches more squares than this is kept apart and is near everything. */
        const val MOST_SQUARES: Long = 64
    }
}

/** A square of the plan, by column and row; [WIDE] holds the edges over too many squares. */
internal data class TrackEdgeGridSquare(val column: Long, val row: Long) {
    companion object {
        /** Not a square of the plan: no box reaches it. */
        val WIDE = TrackEdgeGridSquare(Long.MIN_VALUE, Long.MIN_VALUE)
    }
}

/** The squares a box touches, widened by a margin (Swift's private `Cover`). */
internal class TrackEdgeGridCover(box: TrackEdgeGridBox, margin: Long = 0) {
    val columns: LongRange
    val rows: LongRange

    init {
        val shift = TrackEdgeGrid.SIDE_SHIFT.toInt()
        val firstColumn = Math.subtractExact(box.minimum.x, margin) shr shift
        val lastColumn = Math.addExact(box.maximum.x, margin) shr shift
        val firstRow = Math.subtractExact(box.minimum.y, margin) shr shift
        val lastRow = Math.addExact(box.maximum.y, margin) shr shift
        require(firstColumn <= lastColumn && firstRow <= lastRow) { "Range requires lowerBound <= upperBound" }
        columns = firstColumn..lastColumn
        rows = firstRow..lastRow
    }

    /** How many squares there are. */
    val count: Long
        get() = Math.multiplyExact(
            Math.addExact(Math.subtractExact(columns.last, columns.first), 1L),
            Math.addExact(Math.subtractExact(rows.last, rows.first), 1L),
        )

    fun forEach(body: (TrackEdgeGridSquare) -> Unit) {
        for (column in columns) {
            for (row in rows) body(TrackEdgeGridSquare(column, row))
        }
    }
}

internal object TrackEdgeGridEngine {
    /**
     * The edges ending at any of [nodes], read from the nodes' own ends
     * (iOS `RailwayNetwork.edges(endingAt:)`): [nodeEnds] maps each node of
     * the network to the edges of its ends; a node it lacks has none.
     */
    fun edgesEndingAt(nodeEnds: Map<Long, List<Long>>, nodes: Iterable<Long>): Set<Long> {
        val found = LinkedHashSet<Long>()
        for (node in nodes) {
            val ends = nodeEnds[node] ?: continue
            for (edge in ends) found.add(edge)
        }
        return found
    }
}
