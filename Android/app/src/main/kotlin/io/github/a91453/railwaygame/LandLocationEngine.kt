package io.github.a91453.railwaygame

/*
 * Decision 2144 (iOS decision 1025): where land lies, a 1:1 port of GameCore's
 * `City/LandLocation.swift`. Each square of 4 by 4 cells (256 m) the map has
 * read can hold a factor in thousandths: how dear a real place's land is
 * against the rest of the country. A square without one is worth what it was.
 *
 * Pure values and whole numbers. GameCore stays the only authority of a game's
 * land; nothing in the app reads this yet and no save holds it. Change iOS
 * first: the tests read the Swift sources.
 */

/** A square of land, by its row and column of squares, and its factor in thousandths. */
internal data class LandLocation(val row: Long, val column: Long, val factor: Long)

/** The factors of the squares a map has read. */
internal class LandLocations private constructor(private val factors: Map<LandBlockPosition, Long>) : MultiRegionEncodable {
    val isEmpty: Boolean get() = factors.isEmpty()
    val count: Int get() = factors.size

    /** The factor of the square the cell at [row], [column] lies in, or `null` where none is known. */
    fun factor(row: Long, column: Long): Long? = if (row >= 0 && column >= 0) factors[square(row, column)] else null

    /** Every square with a factor, by row and then column. */
    val all: List<LandLocation>
        get() = factors.entries.sortedBy { it.key }.map { (square, factor) -> LandLocation(square.row, square.column, factor) }

    /** Why these factors cannot be a world of [bounds]'s, or `null`. */
    fun problem(bounds: CatalogWorldBounds): String? =
        if (all.all { isValid(it, bounds) }) null else "A land location lies outside the world or its factor is out of range."

    /** With the factors of [locations], those already known kept. */
    fun merging(locations: List<LandLocation>): LandLocations {
        val merged = HashMap(factors)
        for (location in locations) {
            val square = LandBlockPosition(location.row, location.column)
            if (square !in merged) merged[square] = location.factor
        }
        return LandLocations(merged)
    }

    override fun equals(other: Any?): Boolean = other is LandLocations && factors == other.factors

    override fun hashCode(): Int = factors.hashCode()

    override fun toString(): String = "LandLocations($all)"

    /** Squares next to each other in a row: `{"row", "column", "factors": [n, …]}`, one factor a square. */
    override fun toJson(): JsonValue {
        class Run(val row: Long, val column: Long, val factors: MutableList<Long>)
        val runs = ArrayList<Run>()
        for (location in all) {
            val last = runs.lastOrNull()
            if (last != null && last.row == location.row && Math.addExact(last.column, last.factors.size.toLong()) == location.column) {
                last.factors.add(location.factor)
            } else {
                runs.add(Run(location.row, location.column, mutableListOf(location.factor)))
            }
        }
        return JsonValue.Array(
            runs.map {
                MultiRegionJson.obj(
                    "row" to MultiRegionJson.number(it.row),
                    "column" to MultiRegionJson.number(it.column),
                    "factors" to MultiRegionJson.numbers(it.factors),
                )
            },
        )
    }

    companion object {
        /** A square's side, in cells: 4, 256 m. */
        const val SQUARE_CELLS = 4L

        /** A factor's bounds, in thousandths: a tenth to ten times the country's median of the same zone. */
        const val LOWEST = 100L
        const val HIGHEST = 10_000L

        val EMPTY = LandLocations(emptyMap())

        /** The square the cell at [row], [column] lies in. */
        fun square(row: Long, column: Long): LandBlockPosition = LandBlockPosition(row / SQUARE_CELLS, column / SQUARE_CELLS)

        /** The rows of squares a world of [bounds] has. */
        fun squareRows(bounds: CatalogWorldBounds): Long = (LandBlocksEngine.rows(bounds) + SQUARE_CELLS - 1) / SQUARE_CELLS

        fun squareColumns(bounds: CatalogWorldBounds): Long = (LandBlocksEngine.columns(bounds) + SQUARE_CELLS - 1) / SQUARE_CELLS

        fun isValid(location: LandLocation, bounds: CatalogWorldBounds): Boolean =
            location.row in 0 until squareRows(bounds) && location.column in 0 until squareColumns(bounds) && location.factor in LOWEST..HIGHEST

        /** Reads the runs [toJson] writes; whether they lie in the world is [problem]'s to say. */
        fun fromJson(json: JsonValue): LandLocations {
            val factors = HashMap<LandBlockPosition, Long>()
            for (run in MultiRegionJson.list(json, ::MultiRegionJsonObject)) {
                val row = run.long("row")
                val column = run.long("column")
                val list = run.longs("factors")
                if (list.isEmpty() || row < 0 || column < 0 || list.size > Long.MAX_VALUE - column) {
                    throw MultiRegionDecodingException("A run of land locations has no squares.")
                }
                list.forEachIndexed { offset, factor ->
                    if (factor !in LOWEST..HIGHEST || factors.put(LandBlockPosition(row, column + offset), factor) != null) {
                        throw MultiRegionDecodingException("A land location is listed twice or out of range.")
                    }
                }
            }
            return LandLocations(factors)
        }
    }
}

/** What `LandLocation.swift` adds to a world, over the values it needs. */
internal object LandLocationEngine {
    /**
     * [known] with the factors of [locations]: a square that has one keeps it.
     * Refused with [LandBlockError.InvalidLand] for a square outside the
     * world, a factor out of range, or a square listed twice.
     */
    fun setLandLocations(known: LandLocations, bounds: CatalogWorldBounds, locations: List<LandLocation>): LandBlockOutcome<LandLocations> {
        val isValid = locations.all { LandLocations.isValid(it, bounds) } &&
            locations.mapTo(HashSet()) { LandBlockPosition(it.row, it.column) }.size == locations.size
        return if (isValid) LandBlockOutcome.Done(known.merging(locations)) else LandBlockOutcome.Refused(LandBlockError.InvalidLand)
    }
}
