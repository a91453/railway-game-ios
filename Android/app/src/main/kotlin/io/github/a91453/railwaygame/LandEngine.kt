package io.github.a91453.railwaygame

/*
 * Decision 2161 (iOS decisions 72, 91, 105, 115 and 147): the city the railway
 * serves, as a hidden grid of 64 m cells over the world, each used for one
 * thing and holding its residents and jobs, and the three towns a blank map
 * starts with. A 1:1 port of GameCore's `City/Land.swift`.
 *
 * Pure values and whole numbers: what Swift does to a `GameWorld` in place,
 * [LandEngine] answers as a new [CityLandWorld]. GameCore stays the one
 * authority for a world's land, and nothing in the app reads this yet. A cell
 * is a [LandBlockCell] and its use a [LandBlockUse], already the ports of iOS's
 * `LandCell` and `LandUse`. Swift's `Int` is 64 bits, so rows and columns are
 * `Long`. Where Swift traps on overflow this throws an [ArithmeticException].
 * Change iOS first: the tests read the Swift source.
 */

/** People and jobs added up (iOS `LandTotals`). */
internal data class CityLandTotals(val residents: Long = 0L, val jobs: Long = 0L)

/** A town a blank map starts with: its middle, its radius in cells and its middle cell's residents. */
internal data class CityLandTown(val x: Long, val y: Long, val radius: Long, val peak: Long)

/** A world's land: its cells with someone living or working in them, or a park (iOS `Land`). */
internal data class CityLand(
    /** By ascending row, then column; each cell once. */
    val cells: List<LandBlockCell> = emptyList(),
) : MultiRegionEncodable {
    val isEmpty: Boolean get() = cells.isEmpty()

    /** Everyone and every job on the land. */
    val totals: CityLandTotals
        get() = cells.fold(CityLandTotals()) { sum, cell -> LandEngine.adding(sum, cell) }

    /** The cell at [row], [column], if it is listed. */
    fun cell(row: Long, column: Long): LandBlockCell? =
        cells.getOrNull(firstIndex(row, column))?.takeIf { it.row == row && it.column == column }

    /** The cell [point] lies in, if it is listed. */
    fun cell(point: CatalogPlanPoint): LandBlockCell? {
        if (point.x < 0L || point.y < 0L) return null
        return cell(row = point.y / CELL_LENGTH, column = point.x / CELL_LENGTH)
    }

    /** The residents and jobs of the cells whose middles lie closer than [radius] to [point], compared squared, exactly. */
    fun totals(radius: Long, point: CatalogPlanPoint): CityLandTotals {
        var totals = CityLandTotals()
        forEachCell(radius, point) { index, _ -> totals = LandEngine.adding(totals, cells[index]) }
        return totals
    }

    /**
     * Calls [body] with the index in [cells] of every cell whose middle lies
     * closer than [radius] to [point], and its squared distance, by row and
     * then column. None for a point or a radius beyond a coordinate's limit.
     */
    inline fun forEachCell(radius: Long, point: CatalogPlanPoint, body: (index: Int, squared: Long) -> Unit) {
        if (radius <= 0L || cells.isEmpty() || !WorldCoordPlanPoints.isWithinLimits(point) || radius > WorldCoordinate.LIMIT) return
        val firstRow = maxOf(cells.first().row, LandEngine.cellIndex(point.y - radius))
        val lastRow = minOf(cells.last().row, LandEngine.cellIndex(point.y + radius))
        val firstColumn = maxOf(0L, LandEngine.cellIndex(point.x - radius))
        val lastColumn = LandEngine.cellIndex(point.x + radius)
        if (firstRow > lastRow || firstColumn > lastColumn) return
        val reach = radius * radius
        for (row in firstRow..lastRow) {
            val dy = row * CELL_LENGTH + CELL_LENGTH / 2L - point.y
            var index = firstIndex(row, firstColumn)
            while (index < cells.size && cells[index].row == row && cells[index].column <= lastColumn) {
                val dx = cells[index].column * CELL_LENGTH + CELL_LENGTH / 2L - point.x
                val squared = dx * dx + dy * dy
                if (squared < reach) body(index, squared)
                index += 1
            }
        }
    }

    /** With [cell], which must not be listed yet, in its place. */
    fun inserting(cell: LandBlockCell): CityLand =
        CityLand(cells.toMutableList().also { it.add(firstIndex(cell.row, cell.column), cell) })

    /** The index of the first cell at or after [row], [column]. */
    fun firstIndex(row: Long, column: Long): Int {
        var low = 0
        var high = cells.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (LandBlocksEngine.order(cells[middle].row, cells[middle].column, row, column) < 0) low = middle + 1 else high = middle
        }
        return low
    }

    /** Why the land breaks a rule in a world of [bounds], or `null`: cells in the bounds, each once and in order, with counts in range. */
    fun problem(bounds: CatalogWorldBounds): String? {
        val columns = LandBlocksEngine.columns(bounds)
        val rows = LandBlocksEngine.rows(bounds)
        for (cell in cells) {
            if (!cell.isValid) return "A cell of land is out of range."
            if (cell.row >= rows || cell.column >= columns) return "A cell of land is outside the world."
        }
        return if (isInOrder(cells)) null else "Land must list each cell once, by row and then column."
    }

    /**
     * Cells next to each other in a row with the same use: `{"row", "column",
     * "use", "residents": [n, …], "jobs": [n, …], "coverage": [n, …]}`, the
     * first cell's column and one count a cell. `"jobs"` is left out when they
     * are all 0, and a run's cells all have a coverage or none does.
     */
    override fun toJson(): JsonValue {
        val runs = ArrayList<MutableList<LandBlockCell>>()
        for (cell in cells) {
            val run = runs.lastOrNull()
            val first = run?.first()
            if (run != null && first != null && first.row == cell.row && first.use == cell.use &&
                Math.addExact(first.column, run.size.toLong()) == cell.column && (first.coverage == null) == (cell.coverage == null)
            ) {
                run.add(cell)
            } else {
                runs.add(mutableListOf(cell))
            }
        }
        return JsonValue.Array(
            runs.map { run ->
                val first = run.first()
                MultiRegionJson.obj(
                    "row" to MultiRegionJson.number(first.row),
                    "column" to MultiRegionJson.number(first.column),
                    "use" to first.use.toJson(),
                    "residents" to MultiRegionJson.numbers(run.map { it.residents }),
                    "jobs" to if (run.any { it.jobs != 0L }) MultiRegionJson.numbers(run.map { it.jobs }) else null,
                    "coverage" to if (first.coverage != null) MultiRegionJson.numbers(run.mapNotNull { it.coverage }) else null,
                )
            },
        )
    }

    companion object {
        /** A cell's side: 64 m. */
        const val CELL_LENGTH: Long = LandBlocksEngine.CELL_LENGTH

        /** A cell's ground, in square world units: 4,096 m² (2^24). */
        const val CELL_AREA: Long = CELL_LENGTH * CELL_LENGTH

        /** The most residents, and the most jobs, a cell holds. */
        const val MAXIMUM_PER_CELL: Long = LandBlocksEngine.MAXIMUM_PER_CELL

        /** How far a station's catchment reaches: 800 m. */
        const val CATCHMENT_RADIUS: Long = 51_200L

        /** How many towns a blank map starts with. */
        const val TOWN_COUNT: Int = 3

        /** How many cells beyond a town's radius its farms reach (iOS decision 91). */
        const val FARM_BELT: Long = 3L

        /** The land of [cells], in any order. */
        fun of(cells: List<LandBlockCell>): CityLand =
            CityLand(cells.sortedWith { a, b -> LandBlocksEngine.order(a.row, a.column, b.row, b.column) })

        /** Reads a list of runs. The cells must be in order, each once and in range; [problem] checks they lie in a world. */
        fun fromJson(json: JsonValue): CityLand {
            val cells = ArrayList<LandBlockCell>()
            for (run in MultiRegionJson.list(json, ::Run)) {
                if (run.residents.isEmpty() || (run.jobs != null && run.jobs.size != run.residents.size) ||
                    (run.coverage != null && run.coverage.size != run.residents.size) ||
                    run.column < 0L || run.residents.size > Long.MAX_VALUE - run.column
                ) {
                    throw MultiRegionDecodingException("A run of land has no cells, or its counts do not match.")
                }
                run.residents.forEachIndexed { offset, residents ->
                    cells.add(LandBlockCell(run.row, run.column + offset, run.use, residents, run.jobs?.get(offset) ?: 0L, run.coverage?.get(offset)))
                }
            }
            if (!cells.all { it.isValid } || !isInOrder(cells)) {
                throw MultiRegionDecodingException("Land must list each cell once, in order, with counts in range.")
            }
            return CityLand(cells)
        }

        private fun isInOrder(cells: List<LandBlockCell>): Boolean = (1 until cells.size).all {
            LandBlocksEngine.order(cells[it - 1].row, cells[it - 1].column, cells[it].row, cells[it].column) < 0
        }

        /** A run as a save writes it. */
        private class Run(json: JsonValue) {
            private val members = MultiRegionJsonObject(json)
            val row: Long = members.long("row")
            val column: Long = members.long("column")
            val use: LandBlockUse = members.enum("use")
            val residents: List<Long> = members.longs("residents")
            val jobs: List<Long>? = members.optional("jobs")?.let { MultiRegionJson.list(it, MultiRegionJson::asLong) }
            val coverage: List<Long>? = members.optional("coverage")?.let { MultiRegionJson.list(it, MultiRegionJson::asLong) }
        }
    }
}

/** The part of a world the commands of `Land.swift` read and change. */
internal data class CityLandWorld(
    val bounds: CatalogWorldBounds,
    val land: CityLand = CityLand(),
    /** The blocks read, or `null` when the land is whole (iOS `landBlocks`). */
    val blocks: List<LandBlock>? = null,
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    /** Whether the city's buildings are on, and those standing. */
    val cityBuildings: Boolean = false,
    val buildings: CityBuildings = CityBuildings.EMPTY,
    /** The city's demand valves; `null` while they are off. */
    val cityDemand: CityDemand? = null,
)

/** What `Land.swift` adds to a cell and to `GameWorld`, on values. */
internal object LandEngine {
    /** The world point at the middle of the cell at [row], [column]. */
    fun middle(row: Long, column: Long): CatalogPlanPoint = CatalogPlanPoint(
        x = column * CityLand.CELL_LENGTH + CityLand.CELL_LENGTH / 2L,
        y = row * CityLand.CELL_LENGTH + CityLand.CELL_LENGTH / 2L,
    )

    /** The cell index of a world coordinate, rounded down: negative west or north of the world. */
    fun cellIndex(value: Long): Long = Math.floorDiv(value, CityLand.CELL_LENGTH)

    fun adding(totals: CityLandTotals, cell: LandBlockCell): CityLandTotals =
        CityLandTotals(Math.addExact(totals.residents, cell.residents), Math.addExact(totals.jobs, cell.jobs))

    // region The same use and cell, as the other ports of iOS's `LandUse` and `LandCell` name them

    fun use(of: CityLandUse): LandBlockUse = LandBlockUse.entries[of.ordinal]

    fun cityUse(of: LandBlockUse): CityLandUse = CityLandUse.entries[of.ordinal]

    fun buildingUse(of: LandBlockUse): CityBuildingUse = CityBuildingUse.entries[of.ordinal]

    fun buildingCell(cell: LandBlockCell): CityBuildingLandCell =
        CityBuildingLandCell(cell.row, cell.column, buildingUse(cell.use), cell.residents, cell.jobs)

    /** The mix of [cells] (iOS `CityMix(of:)`), or `null` with no one living on them. */
    fun mix(cells: List<LandBlockCell>): CityMix? = CityMix.of(
        // Only what is added up counts, and an `Int` may not hold a place.
        cells.map { CityLandCell(row = 0, column = 0, use = cityUse(it.use), residents = it.residents, jobs = it.jobs) },
    )

    // endregion

    // region Towns

    /**
     * The land of the towns a blank map of [bounds] starts with, drawn from
     * [seed]. A cell `d` cells from its town's middle, closer than the radius
     * `r`, holds `peak × (r² − d²) / r²` residents, rounded down in thousandths
     * of the peak. The core, `9d² < r²`, is shops or offices, with a quarter of
     * them and three times as many jobs; the rest is homes, but for a school, a
     * sight or a park in the inner ring (`4d² < r²`), one cell in twenty each,
     * and factories in the outer, two in twenty. Farms lie round it, one cell in
     * six of the [CityLand.FARM_BELT] beyond the radius.
     */
    fun towns(seed: UInt, bounds: CatalogWorldBounds): CityLand {
        val draw = SeedDraw(seed)
        val rows = 0L until LandBlocksEngine.rows(bounds)
        val columns = 0L until LandBlocksEngine.columns(bounds)
        val cells = ArrayList<LandBlockCell>()
        sites(seed, bounds).forEachIndexed { number, town ->
            val middleRow = cellIndex(town.y)
            val middleColumn = cellIndex(town.x)
            val squared = town.radius * town.radius
            val belt = town.radius + CityLand.FARM_BELT
            for (dr in -belt..belt) {
                for (dc in -belt..belt) {
                    val distance = dr * dr + dc * dc
                    val row = middleRow + dr
                    val column = middleColumn + dc
                    if (distance >= belt * belt || row !in rows || column !in columns) continue
                    if (distance >= squared) {
                        if (draw.roll("town.$number.farm.$dr.$dc", 0L..5L) == 0L) {
                            cells.add(LandBlockCell(row, column, LandBlockUse.AGRICULTURAL, residents = 3L, jobs = 8L))
                        }
                        continue
                    }
                    val share = (squared - distance) * 1_000L / squared
                    val people = town.peak * share / 1_000L
                    val cell = if (9L * distance < squared) {
                        val use = if (draw.roll("town.$number.cell.$dr.$dc", 0L..1L) == 0L) LandBlockUse.OFFICE else LandBlockUse.COMMERCIAL
                        LandBlockCell(row, column, use, residents = people / 4L, jobs = 3L * people)
                    } else {
                        val inner = 4L * distance < squared
                        val district = draw.roll("town.$number.district.$dr.$dc", 0L..19L)
                        when {
                            inner && district == 0L -> LandBlockCell(row, column, LandBlockUse.CIVIC, residents = people / 4L, jobs = people)
                            inner && district == 1L -> LandBlockCell(row, column, LandBlockUse.LEISURE, residents = 0L, jobs = people)
                            inner && district == 2L -> LandBlockCell(row, column, LandBlockUse.PARK, residents = 0L, jobs = 0L)
                            !inner && district <= 1L -> LandBlockCell(row, column, LandBlockUse.INDUSTRIAL, residents = 0L, jobs = 2L * people)
                            else -> LandBlockCell(row, column, LandBlockUse.RESIDENTIAL, residents = people, jobs = 0L)
                        }
                    }
                    if (cell.residents + cell.jobs > 0L || cell.use == LandBlockUse.PARK) cells.add(cell)
                }
            }
        }
        return CityLand.of(cells)
    }

    /** The middles of the towns [towns] draws from [seed], in its order: the middle of the world first. */
    fun townCentres(seed: UInt, bounds: CatalogWorldBounds): List<CatalogPlanPoint> =
        sites(seed, bounds).map { CatalogPlanPoint(it.x, it.y) }

    /**
     * Each town's middle, radius and peak: the first in the middle of the
     * world, the second 2 to 5 km east or west and 2 to 5 km north or south of
     * it, in a quarter drawn from the seed, the third in the opposite one.
     */
    fun sites(seed: UInt, bounds: CatalogWorldBounds): List<CityLandTown> {
        val draw = SeedDraw(seed)
        val middleX = bounds.width / 2L
        val middleY = bounds.height / 2L
        // 0 north-east, 1 south-east, 2 south-west, 3 north-west.
        val quarter = draw.roll("town.quarter", 0L..3L)
        return listOf(CityLandTown(middleX, middleY, radius = 12L, peak = 260L)) +
            listOf(1 to quarter, 2 to (quarter + 2L) % 4L).map { (number, side) ->
                val east = if (side == 0L || side == 1L) 1L else -1L
                val south = if (side == 1L || side == 2L) 1L else -1L
                CityLandTown(
                    x = middleX + east * draw.roll("town.$number.east", 2_000L..5_000L) * WorldCoordinate.UNITS_PER_METRE,
                    y = middleY + south * draw.roll("town.$number.south", 2_000L..5_000L) * WorldCoordinate.UNITS_PER_METRE,
                    radius = draw.roll("town.$number.radius", 7L..10L),
                    peak = draw.roll("town.$number.peak", 160L..240L),
                )
            }
    }

    // endregion

    // region Commands

    /**
     * Replaces the world's land with [cells], in any order, the whole of it: an
     * empty list clears it. With the city's buildings on each cell gets its
     * building, but for those [isClaimed] by the company's buildings, which stay
     * empty. The city keeps the new land's mix. The caller works the ridership
     * out again (iOS `refreshLandDemand`).
     *
     * Refused with [LandBlockError.InvalidLand] for a cell outside the world,
     * listed twice, out of range or on water.
     */
    fun setLand(
        world: CityLandWorld,
        cells: List<LandBlockCell>,
        isClaimed: (LandBlockCell) -> Boolean = { false },
    ): LandBlockOutcome<CityLandWorld> {
        val land = CityLand.of(cells)
        if (land.problem(world.bounds) != null || land.cells.any { world.terrain.isWater(it.row, it.column) }) {
            return LandBlockOutcome.Refused(LandBlockError.InvalidLand)
        }
        return LandBlockOutcome.Done(replaced(world, land, isClaimed))
    }

    /**
     * Replaces the world's land with the towns drawn from [seed], their cells on
     * water and on steep slopes left out. As [setLand], the caller works the
     * ridership out again.
     */
    fun foundTowns(world: CityLandWorld, seed: UInt, isClaimed: (LandBlockCell) -> Boolean = { false }): CityLandWorld {
        val towns = towns(seed, world.bounds)
        val dry = towns.cells.filterNot { world.terrain.isWater(it.row, it.column) || world.terrain.isSteep(it.row, it.column) }
        return replaced(world, CityLand(dry), isClaimed)
    }

    private fun replaced(world: CityLandWorld, land: CityLand, isClaimed: (LandBlockCell) -> Boolean): CityLandWorld {
        val free = land.cells.filterNot(isClaimed)
        return world.copy(
            land = CityLand(free),
            blocks = null,
            buildings = if (world.cityBuildings) CityBuildings.fitting(free.map(::buildingCell)) else world.buildings,
            cityDemand = world.cityDemand?.copy(baseline = mix(free)),
        )
    }

    // endregion

    /** The residents and jobs of the catchment of the station at [station], or `null` for one that does not exist. */
    fun landCatchment(land: CityLand, station: CatalogPlanPoint?): CityLandTotals? =
        station?.let { land.totals(CityLand.CATCHMENT_RADIUS, it) }
}
