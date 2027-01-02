package io.github.a91453.railwaygame

/*
 * Decision 2144 (iOS decision 98): zoning, a 1:1 port of GameCore's
 * `City/Zoning.swift`. The player marks 64 m cells of the world for a use,
 * which a growing town builds on before it spreads anywhere else, or marks
 * them so the city keeps off: no development, or reserved for the player.
 * Zones are a layer of their own, not cells of land with no one in them.
 *
 * Pure values and whole numbers. GameCore stays the only authority of a game's
 * zones; nothing in the app reads this yet and no save holds it. A Swift
 * `ClosedRange` is a `LongRange`, never an empty one. Change iOS first: the
 * tests read the Swift sources.
 */

/** Who a new cell of a zone holds. */
internal data class ZoningNewCell(val residents: Long, val jobs: Long)

/** What a cell of the world is zoned for (`Zone`), in the order Swift's `allCases` gives. */
internal enum class ZoningZone(
    override val rawValue: String,
    /** The use the city puts up on an empty cell of this zone, or `null` for the two that keep it off. */
    val use: LandBlockUse?,
) : MultiRegionRawValue {
    RESIDENTIAL("residential", LandBlockUse.RESIDENTIAL),
    COMMERCIAL("commercial", LandBlockUse.COMMERCIAL),
    OFFICE("office", LandBlockUse.OFFICE),
    INDUSTRIAL("industrial", LandBlockUse.INDUSTRIAL),
    CIVIC("civic", LandBlockUse.CIVIC),
    LEISURE("leisure", LandBlockUse.LEISURE),

    /** Nothing new here, and what stands here neither grows nor is raised. */
    NO_DEVELOPMENT("noDevelopment", null),

    /** Nothing new here; what stands here grows as before. */
    RESERVED("reserved", null),
    ;

    /** Who a new cell of this zone holds: the shares of a new home's residents a blank map's towns give each use. */
    val newCell: ZoningNewCell
        get() {
            val base = Zoning.NEW_CELL_RESIDENTS
            return when (this) {
                RESIDENTIAL -> ZoningNewCell(base, 0)
                COMMERCIAL, OFFICE -> ZoningNewCell(base / 4, 3 * base)
                CIVIC -> ZoningNewCell(base / 4, base)
                LEISURE -> ZoningNewCell(0, base)
                INDUSTRIAL -> ZoningNewCell(0, 2 * base)
                NO_DEVELOPMENT, RESERVED -> ZoningNewCell(0, 0)
            }
        }
}

/** One cell of the world and its zone (`ZonedCell`). */
internal data class ZoningCell(val row: Long, val column: Long, val zone: ZoningZone) {
    val position: LandBlockPosition get() = LandBlockPosition(row, column)
}

/** A tile of the map the company buys (`MapTile`). */
internal data class ZoningTile(val row: Long, val column: Long)

/** The zones after a command, and how many cells it changed. */
internal data class ZoningChange(val zones: Zoning, val changed: Long)

/** The zones of a world: the cells the player zoned, by row and then column, each once. */
internal data class Zoning(val cells: List<ZoningCell> = emptyList()) : MultiRegionEncodable {
    val isEmpty: Boolean get() = cells.isEmpty()

    /** The zone of the cell at [row], [column], or `null` when it has none. */
    fun zone(row: Long, column: Long): ZoningZone? =
        cells.getOrNull(firstIndex(row, column))?.takeIf { it.row == row && it.column == column }?.zone

    /** Whether a zone lies in [rows] and [columns]. */
    fun hasZone(rows: LongRange, columns: LongRange): Boolean {
        requireRanges(rows, columns)
        return rows.any { row ->
            val cell = cells.getOrNull(firstIndex(row, columns.first))
            cell != null && cell.row == row && cell.column <= columns.last
        }
    }

    /**
     * Every cell of [rows] by [columns] zoned [zone], but those [skipping]
     * (water, steep slopes), which hold none, or cleared for `null`. A cell
     * skipped now that had a zone loses it, which is a change.
     */
    fun setting(
        zone: ZoningZone?,
        rows: LongRange,
        columns: LongRange,
        skipping: (row: Long, column: Long) -> Boolean = { _, _ -> false },
    ): ZoningChange {
        requireRanges(rows, columns)
        val kept = ArrayList<ZoningCell>(cells.size)
        var changed = 0L
        var unchanged = 0L
        for (cell in cells) {
            if (cell.row !in rows || cell.column !in columns) {
                kept.add(cell)
            } else if (zone == null || skipping(cell.row, cell.column)) {
                changed++
            } else if (cell.zone == zone) {
                unchanged++
            }
        }
        if (zone == null) return ZoningChange(Zoning(kept), changed)
        // Swift reserves room for them all, and traps on too many.
        Math.multiplyExact(count(rows), count(columns))
        val added = ArrayList<ZoningCell>()
        for (row in rows) {
            for (column in columns) {
                if (!skipping(row, column)) added.add(ZoningCell(row, column, zone))
            }
        }
        // Both in order: merge them.
        val merged = ArrayList<ZoningCell>(kept.size + added.size)
        var i = 0
        var j = 0
        while (i < kept.size || j < added.size) {
            if (j == added.size || (i < kept.size && LandBlocksEngine.order(kept[i].row, kept[i].column, added[j].row, added[j].column) < 0)) {
                merged.add(kept[i++])
            } else {
                merged.add(added[j++])
            }
        }
        return ZoningChange(Zoning(merged), added.size - unchanged + changed)
    }

    /** The index of the first cell at or after [row], [column]. */
    fun firstIndex(row: Long, column: Long): Int {
        var low = 0
        var high = cells.size
        while (low < high) {
            val middle = (low + high) / 2
            if (LandBlocksEngine.order(cells[middle].row, cells[middle].column, row, column) < 0) low = middle + 1 else high = middle
        }
        return low
    }

    /** Why the zones break a rule in a world of [bounds], or `null`: each cell in the world, once and in order. */
    fun problem(bounds: CatalogWorldBounds): String? {
        val rows = 0 until LandBlocksEngine.rows(bounds)
        val columns = 0 until LandBlocksEngine.columns(bounds)
        return when {
            !cells.all { it.row in rows && it.column in columns } -> "A zoned cell is outside the world."
            !isInOrder(cells) -> "Zones must list each cell once, by row and then column."
            else -> null
        }
    }

    /** Cells next to each other in a row with the same zone: `{"row", "column", "zone", "count"}`. */
    override fun toJson(): JsonValue {
        class Run(val first: ZoningCell, var count: Long)
        val runs = ArrayList<Run>()
        for (cell in cells) {
            val last = runs.lastOrNull()
            if (last != null && last.first.row == cell.row && last.first.zone == cell.zone &&
                Math.addExact(last.first.column, last.count) == cell.column
            ) {
                last.count++
            } else {
                runs.add(Run(cell, 1))
            }
        }
        return JsonValue.Array(
            runs.map {
                MultiRegionJson.obj(
                    "row" to MultiRegionJson.number(it.first.row),
                    "column" to MultiRegionJson.number(it.first.column),
                    "zone" to it.first.zone.toJson(),
                    "count" to MultiRegionJson.number(it.count),
                )
            },
        )
    }

    companion object {
        /** The most cells a side of the rectangle one command zones: 128, 8 km. */
        const val MAXIMUM_SIDE = 128L

        /** The residents of a new home (`LandDemand.newCellResidents`). */
        const val NEW_CELL_RESIDENTS = 4L

        /** The most cells a list of runs may spread out to. */
        const val MAXIMUM_DECODED_CELLS = 1L shl 26

        /** How many numbers [range] holds, as Swift's `ClosedRange.count`: traps when they do not fit. */
        fun count(range: LongRange): Long = Math.addExact(Math.subtractExact(range.last, range.first), 1L)

        /**
         * Reads the runs [toJson] writes: in order, each cell once. Whether they lie in the world is [problem]'s to say;
         * but for a world of [rows] by [columns] cells, [cellLimit] in all, a run outside it, or more cells than it has,
         * is refused before the runs are spread out (decision 2606).
         */
        fun fromJson(json: JsonValue, rows: Long = Long.MAX_VALUE, columns: Long = Long.MAX_VALUE, cellLimit: Long = MAXIMUM_DECODED_CELLS): Zoning {
            val limit = minOf(cellLimit, MAXIMUM_DECODED_CELLS)
            val cells = ArrayList<ZoningCell>()
            for (run in MultiRegionJson.list(json, ::MultiRegionJsonObject)) {
                val row = run.long("row")
                val column = run.long("column")
                val zone = run.enum<ZoningZone>("zone")
                val count = run.long("count")
                if (row < 0 || row >= rows || column < 0 || count <= 0 || count > columns - column || count > limit - cells.size) {
                    throw MultiRegionDecodingException("A run of zones is empty or out of range.")
                }
                for (offset in 0 until count) cells.add(ZoningCell(row, column + offset, zone))
            }
            if (!isInOrder(cells)) throw MultiRegionDecodingException("Zones must list each cell once, in order.")
            return Zoning(cells)
        }

        private fun isInOrder(cells: List<ZoningCell>): Boolean = (1 until cells.size).all {
            LandBlocksEngine.order(cells[it - 1].row, cells[it - 1].column, cells[it].row, cells[it].column) < 0
        }

        private fun requireRanges(rows: LongRange, columns: LongRange) =
            require(!rows.isEmpty() && !columns.isEmpty()) { "A rectangle has at least one cell." }
    }
}

/** What `Zoning.swift` adds to a world, over the values it needs. */
internal object ZoningEngine {
    /**
     * Zones every cell of [rows] by [columns] [zone], or clears their zones for
     * `null`. Water and steep slopes are left without a zone, and the rest
     * zoned.
     *
     * Refused, in this order: a rectangle reaching outside the world or more
     * than [Zoning.MAXIMUM_SIDE] cells a side; one reaching into a tile of the
     * map the company does not own, the first [firstTileNotOwned] gives; one
     * to be zoned with no cell that may be, naming its first cell as water or
     * else as a steep slope.
     */
    fun setZone(
        zones: Zoning,
        bounds: CatalogWorldBounds,
        zone: ZoningZone?,
        rows: LongRange,
        columns: LongRange,
        terrain: LandBlockTerrain = LandBlockTerrain(),
        firstTileNotOwned: (rows: LongRange, columns: LongRange) -> ZoningTile? = { _, _ -> null },
    ): LandBlockOutcome<ZoningChange> {
        require(!rows.isEmpty() && !columns.isEmpty()) { "A rectangle has at least one cell." }
        if (rows.first < 0 || columns.first < 0 ||
            rows.last >= LandBlocksEngine.rows(bounds) || columns.last >= LandBlocksEngine.columns(bounds) ||
            Zoning.count(rows) > Zoning.MAXIMUM_SIDE || Zoning.count(columns) > Zoning.MAXIMUM_SIDE
        ) {
            return LandBlockOutcome.Refused(LandBlockError.InvalidZoneArea)
        }
        firstTileNotOwned(rows, columns)?.let { return LandBlockOutcome.Refused(LandBlockError.MapTileNotOwned(it)) }
        if (zone == null || terrain.isEmpty) return LandBlockOutcome.Done(zones.setting(zone, rows, columns))
        fun isBarred(row: Long, column: Long) = terrain.isWater(row, column) || terrain.isSteep(row, column)
        if (rows.all { row -> columns.all { isBarred(row, it) } }) {
            return LandBlockOutcome.Refused(
                if (terrain.isWater(rows.first, columns.first)) {
                    LandBlockError.OnWater(rows.first, columns.first)
                } else {
                    LandBlockError.OnSteepSlope(rows.first, columns.first)
                },
            )
        }
        return LandBlockOutcome.Done(zones.setting(zone, rows, columns, ::isBarred))
    }

    /** Whether the city may grow or raise what stands on the cell at [row], [column]: not where it is zoned no development. */
    fun allowsGrowth(zones: Zoning, row: Long, column: Long): Boolean =
        zones.isEmpty || zones.zone(row, column) != ZoningZone.NO_DEVELOPMENT
}
