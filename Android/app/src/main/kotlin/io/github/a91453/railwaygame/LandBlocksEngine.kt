package io.github.a91453.railwaygame

/*
 * Decision 2144 (iOS decision 88): land read in as it is needed, a 1:1 port of
 * GameCore's `City/LandBlocks.swift`. A map of a whole island holds too many
 * people to spread over the world when the game starts, so its land starts
 * empty and comes in by blocks of 16 by 16 cells (1,024 m) round each station
 * the player builds. The world keeps which blocks it has read, so a block is
 * read once.
 *
 * Also the few values of `City/Land.swift`, `City/Building.swift` and
 * `City/Terrain.swift` the four engines of decision 2144 are written in: a
 * cell of land and its use, a cell's place, water and steep slopes.
 *
 * Pure values and whole numbers: a state goes in and a new one comes out.
 * GameCore stays the only authority of a game's land; nothing in the app reads
 * this yet and no save holds it. Swift's `Int` is 64 bits, so rows, columns
 * and counts are `Long`. Where Swift's arithmetic traps, this throws
 * [ArithmeticException]. Change iOS first: the tests read the Swift sources.
 */

/** Why GameCore refuses a command on the ground, the land or the zones (its `GameError`). */
internal sealed interface LandBlockError {
    data object InvalidGround : LandBlockError
    data object InvalidLand : LandBlockError
    data object InvalidTerrain : LandBlockError
    data object InvalidZoneArea : LandBlockError
    data class MapTileNotOwned(val tile: ZoningTile) : LandBlockError
    data class OnWater(val row: Long, val column: Long) : LandBlockError
    data class OnSteepSlope(val row: Long, val column: Long) : LandBlockError
}

/** What a command makes: its value, or why it changed nothing. */
internal sealed interface LandBlockOutcome<out T> {
    data class Done<out T>(val value: T) : LandBlockOutcome<T>
    data class Refused(val error: LandBlockError) : LandBlockOutcome<Nothing>
}

/** What a cell of land is used for (`LandUse`), in the order Swift's `allCases` gives. */
internal enum class LandBlockUse(override val rawValue: String) : MultiRegionRawValue {
    RESIDENTIAL("residential"),
    COMMERCIAL("commercial"),
    OFFICE("office"),
    INDUSTRIAL("industrial"),
    CIVIC("civic"),
    LEISURE("leisure"),
    AGRICULTURAL("agricultural"),
    PARK("park"),
}

/** A 64 m cell's place in the world, or a square's (`CellPosition`): by row, then column. */
internal data class LandBlockPosition(val row: Long, val column: Long) : Comparable<LandBlockPosition> {
    override fun compareTo(other: LandBlockPosition): Int = LandBlocksEngine.order(row, column, other.row, other.column)
}

/** One cell of land with someone living or working in it, or a park (`LandCell`). */
internal data class LandBlockCell(
    val row: Long,
    val column: Long,
    val use: LandBlockUse,
    val residents: Long,
    val jobs: Long,
    /** How much of it real buildings cover, in whole percent; `null` where it is not known. */
    val coverage: Long? = null,
) {
    val position: LandBlockPosition get() = LandBlockPosition(row, column)

    val isValid: Boolean
        get() = row >= 0 && column >= 0 &&
            residents in 0..LandBlocksEngine.MAXIMUM_PER_CELL && jobs in 0..LandBlocksEngine.MAXIMUM_PER_CELL &&
            (if (use == LandBlockUse.PARK) residents + jobs == 0L else residents + jobs > 0) &&
            (coverage == null || coverage in 0..100)
}

/** Cells of water, or of steep slope, next to each other along a row (`WaterRun`). */
internal data class LandBlockTerrainRun(val row: Long, val column: Long, val count: Long) {
    /** The column after its last cell. */
    val end: Long get() = Math.addExact(column, count)
}

/** Which cells are water and which are steep (`Terrain`): runs in order, neither overlapping nor touching. */
internal data class LandBlockTerrain(
    val water: List<LandBlockTerrainRun> = emptyList(),
    val steep: List<LandBlockTerrainRun> = emptyList(),
) {
    val isEmpty: Boolean get() = water.isEmpty() && steep.isEmpty()

    fun isWater(row: Long, column: Long): Boolean = contains(water, row, column)

    fun isSteep(row: Long, column: Long): Boolean = contains(steep, row, column)

    /** With [cells], in any order, water too. */
    fun addingWater(cells: List<LandBlockPosition>): LandBlockTerrain =
        if (cells.isEmpty()) this else copy(water = union(water, runs(cells.sorted())))

    /** With [cells], in any order, steep too. */
    fun addingSteep(cells: List<LandBlockPosition>): LandBlockTerrain =
        if (cells.isEmpty()) this else copy(steep = union(steep, runs(cells.sorted())))

    companion object {
        /** The terrain whose water is [water] and steep slopes [steep], in any order; a cell listed twice counts once. */
        fun of(water: List<LandBlockPosition>, steep: List<LandBlockPosition> = emptyList()): LandBlockTerrain =
            LandBlockTerrain(runs(water.sorted()), runs(steep.sorted()))

        private fun contains(runs: List<LandBlockTerrainRun>, row: Long, column: Long): Boolean {
            // The last run starting at or before the cell.
            var low = 0
            var high = runs.size
            while (low < high) {
                val middle = (low + high) / 2
                if (LandBlocksEngine.order(runs[middle].row, runs[middle].column, row, column) <= 0) low = middle + 1 else high = middle
            }
            if (low == 0) return false
            val run = runs[low - 1]
            return run.row == row && column < run.end
        }

        /** The runs of [cells], sorted. */
        private fun runs(cells: List<LandBlockPosition>): List<LandBlockTerrainRun> {
            val runs = ArrayList<LandBlockTerrainRun>()
            for (cell in cells) {
                val last = runs.lastOrNull()
                if (last != null && last.row == cell.row && cell.column <= last.end) {
                    if (cell.column == last.end) runs[runs.size - 1] = last.copy(count = last.count + 1)
                } else {
                    runs.add(LandBlockTerrainRun(cell.row, cell.column, 1))
                }
            }
            return runs
        }

        /** The cells of either [a] or [b], both sorted, as runs. */
        private fun union(a: List<LandBlockTerrainRun>, b: List<LandBlockTerrainRun>): List<LandBlockTerrainRun> {
            val merged = ArrayList<LandBlockTerrainRun>(a.size + b.size)
            var i = 0
            var j = 0
            while (i < a.size || j < b.size) {
                val takesA = j == b.size || (i < a.size && LandBlocksEngine.order(a[i].row, a[i].column, b[j].row, b[j].column) <= 0)
                val next = if (takesA) a[i++] else b[j++]
                val last = merged.lastOrNull()
                if (last != null && last.row == next.row && next.column <= last.end) {
                    merged[merged.size - 1] = last.copy(count = maxOf(last.end, next.end) - last.column)
                } else {
                    merged.add(next)
                }
            }
            return merged
        }
    }
}

/** A block of land: 16 cells a side, 1,024 m, from the world's origin; by row, then column. */
internal data class LandBlock(val row: Long, val column: Long) : Comparable<LandBlock> {
    override fun compareTo(other: LandBlock): Int = LandBlocksEngine.order(row, column, other.row, other.column)

    companion object {
        /** The block the cell at [row], [column] lies in. */
        fun ofCell(row: Long, column: Long): LandBlock = LandBlock(row / LandBlocksEngine.BLOCK_CELLS, column / LandBlocksEngine.BLOCK_CELLS)
    }
}

/** The blocks read as runs along a row, as a save writes them: `{"row", "column", "count"}`. */
internal data class LandBlockRun(val row: Long, val column: Long, val count: Long) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "row" to MultiRegionJson.number(row),
        "column" to MultiRegionJson.number(column),
        "count" to MultiRegionJson.number(count),
    )

    companion object {
        fun fromJson(json: JsonValue): LandBlockRun = MultiRegionJsonObject(json).let { LandBlockRun(it.long("row"), it.long("column"), it.long("count")) }

        fun runs(blocks: List<LandBlock>): List<LandBlockRun> {
            val runs = ArrayList<LandBlockRun>()
            for (block in blocks) {
                val last = runs.lastOrNull()
                if (last != null && last.row == block.row && Math.addExact(last.column, last.count) == block.column) {
                    runs[runs.size - 1] = last.copy(count = last.count + 1)
                } else {
                    runs.add(LandBlockRun(block.row, block.column, 1))
                }
            }
            return runs
        }

        /** Whether [runs] hold at most [limit] blocks in all (runs of no blocks or fewer count none), without spreading them out. */
        fun holdsAtMost(runs: List<LandBlockRun>, limit: Long): Boolean {
            var total = 0L
            for (run in runs) {
                if (run.count <= 0) continue
                if (run.count > Math.subtractExact(limit, total)) return false
                total += run.count
            }
            return true
        }

        /**
         * The blocks of [runs], or `null` for a run of no blocks, of more than
         * the widest world has in a row, or past the largest column.
         */
        fun blocks(runs: List<LandBlockRun>): List<LandBlock>? {
            val blocks = ArrayList<LandBlock>()
            for (run in runs) {
                if (run.count !in 1..CatalogWorldBounds.MAXIMUM_SIDE / LandBlocksEngine.BLOCK_LENGTH || run.column < 0 ||
                    run.count > Long.MAX_VALUE - run.column
                ) {
                    return null
                }
                for (offset in 0 until run.count) blocks.add(LandBlock(run.row, run.column + offset))
            }
            return blocks
        }
    }
}

/** What reading land in needs of a world. */
internal data class LandBlockWorld(
    val bounds: CatalogWorldBounds,
    /** The land, by row and then column, each cell once. */
    val cells: List<LandBlockCell> = emptyList(),
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    /** The blocks read, in order; `null` when the land is whole. */
    val blocks: List<LandBlock>? = null,
    /** Whether the city's buildings are on: each new cell gets one. */
    val cityBuildings: Boolean = false,
    /** The number the city's next building takes; `null` when none is left. */
    val nextBuilding: Long? = 1,
)

/** A cell read in and the number its building takes. */
internal data class LandBlockBuilding(val id: Long, val cell: LandBlockCell)

/**
 * The world with blocks read in. The caller puts up [buildings], keeps the
 * city's mix with [fresh] over [residentsBefore] (iOS decision 139) and works
 * the ridership out again, as GameCore does after it.
 */
internal data class LandBlockExpansion(
    val world: LandBlockWorld,
    val fresh: List<LandBlockCell>,
    val buildings: List<LandBlockBuilding>,
    val residentsBefore: Long,
)

/** The rules of `LandBlocks.swift`, and the sizes of `Land` they need. */
internal object LandBlocksEngine {
    /** A cell's side, in world units: 64 m (`Land.cellLength`). */
    const val CELL_LENGTH = 4_096L

    /** The most residents, and the most jobs, a cell holds (`Land.maximumPerCell`). */
    const val MAXIMUM_PER_CELL = 100_000L

    /** World units in a metre (`WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE = 64L

    /** The largest magnitude a coordinate may have (`WorldCoordinate.limit`). */
    const val COORDINATE_LIMIT = 1L shl 29

    /** A block's side, in cells: 16, 1,024 m. */
    const val BLOCK_CELLS = 16L

    /** A block's side, in world units. */
    const val BLOCK_LENGTH = CELL_LENGTH * BLOCK_CELLS

    /** Swift's order of two (row, column) pairs. */
    fun order(row: Long, column: Long, otherRow: Long, otherColumn: Long): Int =
        if (row != otherRow) row.compareTo(otherRow) else column.compareTo(otherColumn)

    /** Whether each of [items] comes before the next: in order, none twice. */
    fun <T : Comparable<T>> isAscending(items: List<T>): Boolean = (1 until items.size).all { items[it - 1] < items[it] }

    /** Whether [point] lies in the world. */
    fun contains(bounds: CatalogWorldBounds, point: CatalogPlanPoint): Boolean =
        point.x in 0 until bounds.width && point.y in 0 until bounds.height

    /** How many rows of cells cover [bounds]: the last may reach past its edge. */
    fun rows(bounds: CatalogWorldBounds): Long = (bounds.height + CELL_LENGTH - 1) / CELL_LENGTH

    fun columns(bounds: CatalogWorldBounds): Long = (bounds.width + CELL_LENGTH - 1) / CELL_LENGTH

    /** How many rows of blocks cover [bounds]: the last may reach past its edge. */
    fun blockRows(bounds: CatalogWorldBounds): Long = (rows(bounds) + BLOCK_CELLS - 1) / BLOCK_CELLS

    fun blockColumns(bounds: CatalogWorldBounds): Long = (columns(bounds) + BLOCK_CELLS - 1) / BLOCK_CELLS

    /** Whether [block] lies in a world of [bounds]. */
    fun contains(bounds: CatalogWorldBounds, block: LandBlock): Boolean =
        block.row in 0 until blockRows(bounds) && block.column in 0 until blockColumns(bounds)

    /**
     * The blocks of a world of [bounds] some part of which lies closer than
     * [radius] to [point], compared squared, exactly; by row and then column.
     */
    fun blocks(radius: Long, point: CatalogPlanPoint, bounds: CatalogWorldBounds): List<LandBlock> {
        val limits = -COORDINATE_LIMIT..COORDINATE_LIMIT
        if (radius <= 0 || point.x !in limits || point.y !in limits || radius > COORDINATE_LIMIT) return emptyList()
        // How far a value lies outside the block's span from `start`.
        fun gap(value: Long, start: Long): Long = maxOf(0L, start - value, value - (start + BLOCK_LENGTH - 1))
        val rows = maxOf(0L, Math.floorDiv(point.y - radius, BLOCK_LENGTH))..
            minOf(blockRows(bounds) - 1, Math.floorDiv(point.y + radius, BLOCK_LENGTH))
        val columns = maxOf(0L, Math.floorDiv(point.x - radius, BLOCK_LENGTH))..
            minOf(blockColumns(bounds) - 1, Math.floorDiv(point.x + radius, BLOCK_LENGTH))
        val found = ArrayList<LandBlock>()
        for (row in rows) {
            val dy = gap(point.y, row * BLOCK_LENGTH)
            for (column in columns) {
                val dx = gap(point.x, column * BLOCK_LENGTH)
                if (dx * dx + dy * dy < radius * radius) found.add(LandBlock(row, column))
            }
        }
        return found
    }

    /** The cell of [cells], in order, at [row], [column], or `null`. */
    fun cell(cells: List<LandBlockCell>, row: Long, column: Long): LandBlockCell? {
        var low = 0
        var high = cells.size
        while (low < high) {
            val middle = (low + high) / 2
            if (order(cells[middle].row, cells[middle].column, row, column) < 0) low = middle + 1 else high = middle
        }
        return cells.getOrNull(low)?.takeIf { it.row == row && it.column == column }
    }

    /** [cells] with [fresh], in order and none listed yet, in their places. */
    fun merge(cells: List<LandBlockCell>, fresh: List<LandBlockCell>): List<LandBlockCell> {
        if (fresh.isEmpty()) return cells
        val merged = ArrayList<LandBlockCell>(cells.size + fresh.size)
        var i = 0
        var j = 0
        while (i < cells.size || j < fresh.size) {
            if (j == fresh.size || (i < cells.size && order(cells[i].row, cells[i].column, fresh[j].row, fresh[j].column) < 0)) {
                merged.add(cells[i++])
            } else {
                merged.add(fresh[j++])
            }
        }
        return merged
    }

    /** Whether [a] and [b], both sorted, share a cell. */
    fun intersect(a: List<LandBlockPosition>, b: List<LandBlockPosition>): Boolean {
        var i = 0
        var j = 0
        while (i < a.size && j < b.size) {
            if (a[i] == b[j]) return true
            if (a[i] < b[j]) i++ else j++
        }
        return false
    }

    /**
     * [world] with its land read in as it is needed: no land, buildings, water
     * or steep slopes yet, and no block read. The caller settles the city's
     * mix and the ridership, as GameCore does.
     */
    fun setLandOnDemand(world: LandBlockWorld): LandBlockWorld = world.copy(
        cells = emptyList(),
        terrain = LandBlockTerrain(),
        blocks = emptyList(),
        nextBuilding = if (world.cityBuildings) 1 else world.nextBuilding,
    )

    /**
     * Reads in [blocks] with [cells], [water] and [steep], in any order. A cell
     * of land already listed keeps what it has and stays land; one
     * [isClaimed] by a building of the company stays empty. With the city's
     * buildings on each new cell takes the next number, and none is added once
     * no number is left.
     *
     * Refused with [LandBlockError.InvalidLand] for whole land, a block
     * outside the world, listed twice or already read, or a cell out of range,
     * outside the world or the blocks, or listed twice; with
     * [LandBlockError.InvalidTerrain] for water or a slope outside the world or
     * the blocks or listed twice, water under one of [cells], or a slope on
     * water.
     */
    fun expandLand(
        world: LandBlockWorld,
        blocks: List<LandBlock>,
        cells: List<LandBlockCell>,
        water: List<LandBlockPosition> = emptyList(),
        steep: List<LandBlockPosition> = emptyList(),
        isClaimed: (LandBlockCell) -> Boolean = { false },
    ): LandBlockOutcome<LandBlockExpansion> {
        val invalidLand = LandBlockOutcome.Refused(LandBlockError.InvalidLand)
        val invalidTerrain = LandBlockOutcome.Refused(LandBlockError.InvalidTerrain)
        val read = world.blocks ?: return invalidLand
        val new = blocks.toSet()
        if (new.size != blocks.size || !blocks.all { contains(world.bounds, it) } || read.any { it in new }) return invalidLand
        // The last blocks may reach past the world's edge: what they hold must
        // still lie in it. Nor north or west of it, which the first blocks'
        // divisions would take for theirs.
        val cellRows = 0 until rows(world.bounds)
        val cellColumns = 0 until columns(world.bounds)
        fun isRead(at: LandBlockPosition) = at.row in cellRows && at.column in cellColumns && LandBlock.ofCell(at.row, at.column) in new
        val sorted = cells.sortedBy { it.position }
        val places = sorted.map { it.position }
        if (!sorted.all { it.isValid && isRead(it.position) } || !isAscending(places)) return invalidLand
        val wet = water.sorted()
        if (!wet.all(::isRead) || !isAscending(wet) || intersect(places, wet)) return invalidTerrain
        val slopes = steep.sorted()
        if (!slopes.all(::isRead) || !isAscending(slopes) || intersect(slopes, wet)) return invalidTerrain

        val fresh = ArrayList<LandBlockCell>()
        val buildings = ArrayList<LandBlockBuilding>()
        var nextBuilding = world.nextBuilding
        for (cell in sorted) {
            if (cell(world.cells, cell.row, cell.column) != null || isClaimed(cell)) continue
            if (world.cityBuildings) {
                val id = nextBuilding ?: break
                buildings.add(LandBlockBuilding(id, cell))
                nextBuilding = if (id == Long.MAX_VALUE) null else id + 1
            }
            fresh.add(cell)
        }
        val land = merge(world.cells, fresh)
        val terrain = world.terrain
            .addingWater(wet.filter { cell(land, it.row, it.column) == null })
            .addingSteep(slopes)
        return LandBlockOutcome.Done(
            LandBlockExpansion(
                world = world.copy(cells = land, terrain = terrain, blocks = (read + blocks).sorted(), nextBuilding = nextBuilding),
                fresh = fresh,
                buildings = buildings,
                residentsBefore = world.cells.fold(0L) { sum, cell -> Math.addExact(sum, cell.residents) },
            ),
        )
    }

    /** Why the [blocks] read break a rule in a world of [bounds], or `null`: in the world, each once and in order. */
    fun problem(blocks: List<LandBlock>?, bounds: CatalogWorldBounds): String? = when {
        blocks == null -> null
        !blocks.all { contains(bounds, it) } -> "A block of land read is outside the world."
        !isAscending(blocks) -> "The blocks of land read must be listed once each, by row and then column."
        else -> null
    }
}
