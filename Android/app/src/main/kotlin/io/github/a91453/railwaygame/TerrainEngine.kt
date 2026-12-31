package io.github.a91453.railwaygame

/*
 * Decision 2182 (iOS decisions 105, 111, 115 and 969): the world's terrain,
 * water and steep slopes as a layer of 64 m cells kept as sorted, non-touching
 * runs along each row. A 1:1 port of GameCore's `City/Terrain.swift`.
 *
 * The cell, run and terrain value types ([LandBlockPosition],
 * [LandBlockTerrainRun], [LandBlockTerrain]) were introduced in decision 2144
 * (`LandBlocksEngine.kt`), and forgetting runs in cut blocks in decision 2174
 * (`MapGrowthEngine.kt`); they are reused here without duplicate declarations.
 * This file completes every remaining rule of `Terrain.swift`: cell counts,
 * rectangle and near-water queries, set/add/union/forget helpers, building
 * footprint checks (water, steep, shore), world commands with [GameError],
 * full validation messages, and strict JSON encoding/decoding.
 *
 * Pure values and whole numbers only. GameCore remains the one authority for a
 * world; nothing in the app reads this yet. Where Swift's arithmetic traps,
 * this throws [ArithmeticException]. Change iOS first: the tests read the
 * Swift source.
 */

/** The slice of a world the commands and checks of `Terrain.swift` read and change. */
internal data class TerrainWorld(
    val bounds: CatalogWorldBounds,
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    val land: CityLand = CityLand(),
    /** The blocks of land read, or `null` when the world's land is whole (iOS `landBlocks`). */
    val landBlocks: List<LandBlock>? = null,
)

/** The rules of `City/Terrain.swift`, on values. */
internal object TerrainEngine {
    // region Terrain queries and operations

    /** The terrain whose water is [water] and steep slopes [steep], in any order; a cell listed twice counts once. */
    fun create(water: List<LandBlockPosition>, steep: List<LandBlockPosition> = emptyList()): LandBlockTerrain =
        LandBlockTerrain.of(water, steep)

    /** How many cells are water. */
    fun waterCellCount(terrain: LandBlockTerrain): Long =
        terrain.water.fold(0L) { sum, run -> Math.addExact(sum, run.count) }

    /** How many cells are steep (iOS decision 115). */
    fun steepCellCount(terrain: LandBlockTerrain): Long =
        terrain.steep.fold(0L) { sum, run -> Math.addExact(sum, run.count) }

    /** Whether the cell at [row], [column] is water. */
    fun isWater(terrain: LandBlockTerrain, row: Long, column: Long): Boolean = terrain.isWater(row, column)

    /** Whether the cell at [row], [column] is steep (iOS decision 115). */
    fun isSteep(terrain: LandBlockTerrain, row: Long, column: Long): Boolean = terrain.isSteep(row, column)

    /** Whether [runs] (sorted, apart) hold the cell at [row], [column]. */
    fun contains(runs: List<LandBlockTerrainRun>, row: Long, column: Long): Boolean {
        var low = 0
        var high = runs.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (LandBlocksEngine.order(runs[middle].row, runs[middle].column, row, column) <= 0) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        if (low == 0) return false
        val run = runs[low - 1]
        return run.row == row && column < run.end
    }

    /** Whether any cell of [rows] × [columns] is water. */
    fun hasWater(terrain: LandBlockTerrain, rows: LongRange, columns: LongRange): Boolean {
        if (terrain.water.isEmpty()) return false
        for (row in rows) {
            for (column in columns) {
                if (terrain.isWater(row, column)) return true
            }
        }
        return false
    }

    /**
     * Whether a cell of water's middle lies within [LandValueRules.WATER_REACH]
     * of the middle of the cell at [row], [column] (the cell itself included):
     * the rows within reach, and in each the run nearest the column.
     */
    fun isNearWater(terrain: LandBlockTerrain, row: Long, column: Long): Boolean {
        val water = terrain.water
        if (water.isEmpty()) return false
        val length = CityLand.CELL_LENGTH
        val reach = LandValueRules.WATER_REACH
        val reachSquared = reach * reach
        val rows = reach / length
        for (dr in -rows..rows) {
            val target = Math.addExact(row, dr)
            val from = Math.subtractExact(column, rows)
            val to = Math.addExact(column, rows)
            // The first run of that row ending after the column reach.
            var low = 0
            var high = water.size
            while (low < high) {
                val middle = (low + high) ushr 1
                if (LandBlocksEngine.order(water[middle].row, water[middle].end, target, from) <= 0) {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            var index = low
            while (index < water.size && water[index].row == target && water[index].column <= to) {
                val run = water[index]
                val nearest = minOf(maxOf(column, run.column), Math.subtractExact(run.end, 1L))
                val dx = Math.multiplyExact(Math.subtractExact(nearest, column), length)
                val dy = Math.multiplyExact(dr, length)
                if (Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)) < reachSquared) return true
                index += 1
            }
        }
        return false
    }

    /** Replaces the water with [cells], already sorted and each once. */
    fun setWaterRuns(terrain: LandBlockTerrain, cells: List<LandBlockPosition>): LandBlockTerrain =
        terrain.copy(water = runs(cells))

    /** Replaces the steep slopes with [cells], already sorted and each once. */
    fun setSteepRuns(terrain: LandBlockTerrain, cells: List<LandBlockPosition>): LandBlockTerrain =
        terrain.copy(steep = runs(cells))

    /** Adds [cells], in any order, to the water. */
    fun addWater(terrain: LandBlockTerrain, cells: List<LandBlockPosition>): LandBlockTerrain = terrain.addingWater(cells)

    /** Adds [cells], in any order, to the steep slopes (iOS decision 115). */
    fun addSteep(terrain: LandBlockTerrain, cells: List<LandBlockPosition>): LandBlockTerrain = terrain.addingSteep(cells)

    /** Forgets the water and the steep slopes in [blocks], which are to be read again (iOS decision 969). */
    fun forget(terrain: LandBlockTerrain, blocks: Set<LandBlock>): LandBlockTerrain = MapGrowthEngine.forget(terrain, blocks)

    /** The parts of [runs] outside [blocks]. */
    fun runsOutside(runs: List<LandBlockTerrainRun>, blocks: Set<LandBlock>): List<LandBlockTerrainRun> {
        val side = LandBlocksEngine.BLOCK_CELLS
        val kept = ArrayList<LandBlockTerrainRun>(runs.size)
        for (run in runs) {
            var column = run.column
            while (column < run.end) {
                val stop = minOf(run.end, Math.multiplyExact(column / side + 1L, side))
                if (LandBlock.ofCell(run.row, column) !in blocks) {
                    val last = kept.lastOrNull()
                    if (last != null && last.row == run.row && last.end == column) {
                        kept[kept.size - 1] = LandBlockTerrainRun(run.row, last.column, stop - last.column)
                    } else {
                        kept.add(LandBlockTerrainRun(run.row, column, stop - column))
                    }
                }
                column = stop
            }
        }
        return kept
    }

    /** The runs of [cells], sorted (a cell listed twice counts once). */
    fun runs(cells: List<LandBlockPosition>): List<LandBlockTerrainRun> {
        val runs = ArrayList<LandBlockTerrainRun>()
        for (cell in cells) {
            val last = runs.lastOrNull()
            if (last != null && last.row == cell.row && cell.column <= last.end) {
                if (cell.column == last.end) {
                    runs[runs.size - 1] = LandBlockTerrainRun(last.row, last.column, Math.addExact(last.count, 1L))
                }
            } else {
                runs.add(LandBlockTerrainRun(cell.row, cell.column, 1L))
            }
        }
        return runs
    }

    /** The cells of either [a] or [b], both sorted, as runs. */
    fun union(a: List<LandBlockTerrainRun>, b: List<LandBlockTerrainRun>): List<LandBlockTerrainRun> {
        val merged = ArrayList<LandBlockTerrainRun>(a.size + b.size)
        var i = 0
        var j = 0
        while (i < a.size || j < b.size) {
            val takesA = j == b.size || (i < a.size && LandBlocksEngine.order(a[i].row, a[i].column, b[j].row, b[j].column) <= 0)
            val next = if (takesA) a[i++] else b[j++]
            val last = merged.lastOrNull()
            if (last != null && last.row == next.row && next.column <= last.end) {
                merged[merged.size - 1] = LandBlockTerrainRun(last.row, last.column, maxOf(last.end, next.end) - last.column)
            } else {
                merged.add(next)
            }
        }
        return merged
    }

    /**
     * Why the water or the steep slopes break a rule in a world of [bounds], or
     * `null`: each run in the world, not empty, in order, neither overlapping
     * nor touching the one before; no steep cell on water.
     */
    fun problem(terrain: LandBlockTerrain, bounds: CatalogWorldBounds): String? {
        val rows = LandBlocksEngine.rows(bounds)
        val columns = LandBlocksEngine.columns(bounds)
        for (runs in listOf(terrain.water, terrain.steep)) {
            if (!runs.all { it.row in 0L until rows && it.column >= 0L && it.count > 0L && it.count <= columns - it.column }) {
                return "A run of terrain is empty or outside the world."
            }
            if (!runs.zipWithNext().all { (a, b) -> a.row < b.row || (a.row == b.row && a.end < b.column) }) {
                return "Terrain must list its runs in order, apart from each other."
            }
        }
        if (terrain.steep.isNotEmpty() && terrain.water.isNotEmpty()) {
            for (run in terrain.steep) {
                for (column in run.column until run.end) {
                    if (terrain.isWater(run.row, column)) return "A steep slope lies on water."
                }
            }
        }
        return null
    }

    // endregion

    // region GameWorld commands and queries

    /**
     * Replaces [world]'s water with [cells], in any order (iOS decision 105).
     * An empty list clears it. Refused with [GameError.InvalidTerrain] for a
     * world whose land is read as it is needed, a cell outside the world,
     * listed twice, or where there is land or a steep slope.
     */
    fun setWater(world: TerrainWorld, cells: List<LandBlockPosition>): GameErrorOutcome<TerrainWorld> {
        if (world.landBlocks != null) return GameErrorOutcome.Refused(GameError.InvalidTerrain)
        val sorted = cells.sorted()
        val rows = LandBlocksEngine.rows(world.bounds)
        val columns = LandBlocksEngine.columns(world.bounds)
        val valid = sorted.all {
            it.row in 0L until rows && it.column in 0L until columns &&
                world.land.cell(it.row, it.column) == null &&
                !world.terrain.isSteep(it.row, it.column)
        } && LandBlocksEngine.isAscending(sorted)
        if (!valid) return GameErrorOutcome.Refused(GameError.InvalidTerrain)
        return GameErrorOutcome.Done(world.copy(terrain = setWaterRuns(world.terrain, sorted)))
    }

    /**
     * Replaces [world]'s steep slopes with [cells], in any order (iOS decision
     * 115). An empty list clears them. Land may stand on them. Refused with
     * [GameError.InvalidTerrain] for a world whose land is read as it is
     * needed, a cell outside the world, listed twice, or on water.
     */
    fun setSteep(world: TerrainWorld, cells: List<LandBlockPosition>): GameErrorOutcome<TerrainWorld> {
        if (world.landBlocks != null) return GameErrorOutcome.Refused(GameError.InvalidTerrain)
        val sorted = cells.sorted()
        val rows = LandBlocksEngine.rows(world.bounds)
        val columns = LandBlocksEngine.columns(world.bounds)
        val valid = sorted.all {
            it.row in 0L until rows && it.column in 0L until columns &&
                !world.terrain.isWater(it.row, it.column)
        } && LandBlocksEngine.isAscending(sorted)
        if (!valid) return GameErrorOutcome.Refused(GameError.InvalidTerrain)
        return GameErrorOutcome.Done(world.copy(terrain = setSteepRuns(world.terrain, sorted)))
    }

    /** The steep cell under any part of [building]'s square (iOS decision 115), the first by row and then column, or `null`. */
    fun steepUnder(terrain: LandBlockTerrain, building: PlacedBldg): LandBlockPosition? =
        steepUnder(terrain, building.minX, building.minY, building.maxX, building.maxY)

    fun steepUnder(terrain: LandBlockTerrain, minX: Long, minY: Long, maxX: Long, maxY: Long): LandBlockPosition? {
        if (terrain.steep.isEmpty()) return null
        val firstRow = LandEngine.cellIndex(minY)
        val lastRow = LandEngine.cellIndex(Math.subtractExact(maxY, 1L))
        val firstColumn = LandEngine.cellIndex(minX)
        val lastColumn = LandEngine.cellIndex(Math.subtractExact(maxX, 1L))
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                if (terrain.isSteep(row, column)) return LandBlockPosition(row, column)
            }
        }
        return null
    }

    /** Whether [building]'s square has both water and land under it: it stands on the shore (iOS decision 111). */
    fun straddlesShore(terrain: LandBlockTerrain, building: PlacedBldg): Boolean =
        straddlesShore(terrain, building.minX, building.minY, building.maxX, building.maxY)

    fun straddlesShore(terrain: LandBlockTerrain, minX: Long, minY: Long, maxX: Long, maxY: Long): Boolean {
        val firstRow = LandEngine.cellIndex(minY)
        val lastRow = LandEngine.cellIndex(Math.subtractExact(maxY, 1L))
        val firstColumn = LandEngine.cellIndex(minX)
        val lastColumn = LandEngine.cellIndex(Math.subtractExact(maxX, 1L))
        var wet = false
        var dry = false
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                if (terrain.isWater(row, column)) wet = true else dry = true
            }
        }
        return wet && dry
    }

    /** The water cell under any part of [building]'s square, the first by row and then column, or `null`. */
    fun waterUnder(terrain: LandBlockTerrain, building: PlacedBldg): LandBlockPosition? =
        waterUnder(terrain, building.minX, building.minY, building.maxX, building.maxY)

    fun waterUnder(terrain: LandBlockTerrain, minX: Long, minY: Long, maxX: Long, maxY: Long): LandBlockPosition? {
        if (terrain.isEmpty) return null
        val firstRow = LandEngine.cellIndex(minY)
        val lastRow = LandEngine.cellIndex(Math.subtractExact(maxY, 1L))
        val firstColumn = LandEngine.cellIndex(minX)
        val lastColumn = LandEngine.cellIndex(Math.subtractExact(maxX, 1L))
        for (row in firstRow..lastRow) {
            for (column in firstColumn..lastColumn) {
                if (terrain.isWater(row, column)) return LandBlockPosition(row, column)
            }
        }
        return null
    }

    /**
     * Why [world]'s terrain breaks a rule, or `null`: its runs in the world and
     * in order, no land on water, and, for land read as it is needed, water and
     * steep slopes only in the blocks read.
     */
    fun terrainProblem(world: TerrainWorld): String? {
        problem(world.terrain, world.bounds)?.let { return it }
        if (world.terrain.isEmpty) return null
        if (world.land.cells.any { world.terrain.isWater(it.row, it.column) }) {
            return "Land lies on water."
        }
        val landBlocks = world.landBlocks
        if (landBlocks != null) {
            val read = landBlocks.toHashSet()
            for (run in world.terrain.water + world.terrain.steep) {
                val first = LandBlock.ofCell(run.row, run.column)
                val last = LandBlock.ofCell(run.row, Math.subtractExact(run.end, 1L))
                for (column in first.column..last.column) {
                    if (LandBlock(first.row, column) !in read) {
                        return "Terrain lies outside the blocks of land read."
                    }
                }
            }
        }
        return null
    }

    // endregion

    // region JSON (Swift `WaterRun: Codable` and `Terrain: Codable`)

    /** `{"row", "column", "count"}`. */
    fun runToJson(run: LandBlockTerrainRun): JsonValue = MultiRegionJson.obj(
        "row" to MultiRegionJson.number(run.row),
        "column" to MultiRegionJson.number(run.column),
        "count" to MultiRegionJson.number(run.count),
    )

    fun runFromJson(json: JsonValue): LandBlockTerrainRun = MultiRegionJsonObject(json).let {
        LandBlockTerrainRun(row = it.long("row"), column = it.long("column"), count = it.long("count"))
    }

    /** `{"water": […], "steep": […]}` with each left out when empty. */
    fun toJson(terrain: LandBlockTerrain): JsonValue = MultiRegionJson.obj(
        "water" to if (terrain.water.isEmpty()) null else JsonValue.Array(terrain.water.map(::runToJson)),
        "steep" to if (terrain.steep.isEmpty()) null else JsonValue.Array(terrain.steep.map(::runToJson)),
    )

    /**
     * Reads a terrain, refusing runs that are empty, negative, overflowing,
     * out of order, overlapping, or touching. Bounds and steep-on-water checks
     * are [problem]'s.
     */
    fun fromJson(json: JsonValue): LandBlockTerrain {
        val members = MultiRegionJsonObject(json)
        fun readRuns(key: String): List<LandBlockTerrainRun> {
            val runs = members.optional(key)?.let { MultiRegionJson.list(it, ::runFromJson) }.orEmpty()
            val valid = runs.all { it.row >= 0L && it.column >= 0L && it.count > 0L && it.count <= Long.MAX_VALUE - it.column } &&
                runs.zipWithNext().all { (a, b) -> a.row < b.row || (a.row == b.row && a.end < b.column) }
            if (!valid) {
                throw MultiRegionDecodingException("Terrain must list its runs in order, apart and not empty.")
            }
            return runs
        }
        return LandBlockTerrain(water = readRuns("water"), steep = readRuns("steep"))
    }

    // endregion
}
