package io.github.a91453.railwaygame

/*
 * Decision 2145 (iOS decisions 74, 75, 91 and 95): the homes, shops and
 * offices the city puts up on its land, one a cell, and how many residents and
 * jobs each holds. A 1:1 port of GameCore's `City/Building.swift`.
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place,
 * [BuildingEngine] answers as a new [CityBuildingWorld]. GameCore stays the one
 * authority for a world's land and buildings, and nothing in the app reads this
 * yet. IDs, rows and columns are `Long`, as Swift's `Int` is 64 bits wide.
 * Where Swift traps on overflow this throws an [ArithmeticException]. Change
 * iOS first: the tests read the Swift source.
 */

/** What a cell of land is used for (iOS `LandUse`), in its order. */
internal enum class CityBuildingUse(override val rawValue: String) : MultiRegionRawValue {
    RESIDENTIAL("residential"),
    COMMERCIAL("commercial"),
    OFFICE("office"),
    INDUSTRIAL("industrial"),
    CIVIC("civic"),
    LEISURE("leisure"),
    AGRICULTURAL("agricultural"),
    PARK("park"),
}

/** A cell of land's place, ordered by row and then column (iOS `CellPosition`). */
internal data class CityBuildingCell(val row: Long, val column: Long) : Comparable<CityBuildingCell> {
    override fun compareTo(other: CityBuildingCell): Int = compareValuesBy(this, other, { it.row }, { it.column })
}

/** The part of a cell of land its building reads (iOS `LandCell`, without its coverage). */
internal data class CityBuildingLandCell(
    val row: Long,
    val column: Long,
    val use: CityBuildingUse,
    val residents: Long,
    val jobs: Long,
) {
    /** Where the cell is. */
    val position: CityBuildingCell get() = CityBuildingCell(row, column)
}

/** What kind of building stands on a cell (iOS `BuildingKind`). */
internal enum class CityBuildingKind(override val rawValue: String) : MultiRegionRawValue {
    /** One of the city's ordinary buildings: its density's table capacity. */
    CITY("city"),

    /**
     * What a cell already held when the city's buildings came, more than D4
     * holds of its main count: it holds what it had (or D4's, if more).
     */
    EXISTING_STOCK("existingStock"),
}

/** How tall a city building is, D1 to D4, saved as 1 to 4 (iOS `BuildingDensity`). */
internal enum class CityBuildingDensity(val rawValue: Long, val floors: Long) : MultiRegionEncodable {
    D1(1L, 2L),
    D2(2L, 6L),
    D3(3L, 18L),
    D4(4L, 40L),
    ;

    /** The next one up, or `null` above D4. */
    val next: CityBuildingDensity? get() = entries.getOrNull(ordinal + 1)

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue)

    companion object {
        fun fromJson(json: JsonValue): CityBuildingDensity {
            val value = MultiRegionJson.asLong(json)
            return entries.firstOrNull { it.rawValue == value }
                ?: throw MultiRegionDecodingException("$value is not a building's density.")
        }
    }
}

/** How many residents and jobs a cell's building holds (iOS `BuildingCapacity`). */
internal data class CityBuildingHeadcount(val residents: Long, val jobs: Long)

/** A building of the city: the cells it stands on, with the use of their land (iOS `Building`). */
internal data class CityBuilding(
    val id: Long,
    val kind: CityBuildingKind,
    val use: CityBuildingUse,
    /** Its density; D4 for existing stock. */
    val density: CityBuildingDensity,
    /** The cells it stands on, by row and then column: one in this version. */
    val cells: List<CityBuildingCell>,
) {
    /**
     * What it holds on a cell of its land with [cell]'s residents and jobs. A
     * city building holds its table's main count, and of the other the table's
     * or the cell's, whichever is more; existing stock holds the cell's or D4's
     * of each, whichever is more.
     */
    fun capacity(cell: CityBuildingLandCell): CityBuildingHeadcount {
        val table = tableCapacity(use, density)
        val residents = maxOf(table.residents, cell.residents)
        val jobs = maxOf(table.jobs, cell.jobs)
        return when {
            kind == CityBuildingKind.EXISTING_STOCK -> CityBuildingHeadcount(residents, jobs)
            use == CityBuildingUse.RESIDENTIAL -> CityBuildingHeadcount(table.residents, jobs)
            else -> CityBuildingHeadcount(residents, table.jobs)
        }
    }

    companion object {
        /** The floor a storey of a cell holds, in m². */
        const val FLOOR_AREA: Long = 1_536L

        /** The floor a resident needs, and a job, in m². */
        const val AREA_PER_RESIDENT: Long = 48L
        const val AREA_PER_JOB: Long = 32L

        /** The eighths of a building's floor that are homes; the rest is jobs. */
        fun homeEighths(use: CityBuildingUse): Long = when (use) {
            CityBuildingUse.RESIDENTIAL -> 7L
            CityBuildingUse.COMMERCIAL, CityBuildingUse.AGRICULTURAL -> 2L
            CityBuildingUse.OFFICE, CityBuildingUse.CIVIC, CityBuildingUse.LEISURE -> 1L
            CityBuildingUse.INDUSTRIAL, CityBuildingUse.PARK -> 0L
        }

        /** What a city building of [use] and [density] holds on a cell; a park holds no one. */
        fun tableCapacity(use: CityBuildingUse, density: CityBuildingDensity): CityBuildingHeadcount {
            if (use == CityBuildingUse.PARK) return CityBuildingHeadcount(0L, 0L)
            val floor = FLOOR_AREA * density.floors
            val homes = homeEighths(use)
            return CityBuildingHeadcount(
                residents = floor * homes / 8L / AREA_PER_RESIDENT,
                jobs = floor * (8L - homes) / 8L / AREA_PER_JOB,
            )
        }

        /** What a cell of [use] mainly holds: residents for homes, jobs for every other use. */
        fun mainCount(use: CityBuildingUse, residents: Long, jobs: Long): Long =
            if (use == CityBuildingUse.RESIDENTIAL) residents else jobs

        /**
         * The building the city puts up on [cell], numbered [id]: a city
         * building of the lowest density whose table holds the cell's main
         * count, or existing stock when not even D4's does.
         */
        fun fitting(cell: CityBuildingLandCell, id: Long): CityBuilding {
            val main = mainCount(cell.use, cell.residents, cell.jobs)
            val density = CityBuildingDensity.entries.firstOrNull {
                val table = tableCapacity(cell.use, it)
                mainCount(cell.use, table.residents, table.jobs) >= main
            }
            return CityBuilding(
                id = id,
                kind = if (density == null) CityBuildingKind.EXISTING_STOCK else CityBuildingKind.CITY,
                use = cell.use,
                density = density ?: CityBuildingDensity.D4,
                cells = listOf(cell.position),
            )
        }
    }
}

/**
 * The city's buildings: by ascending number, each cell under at most one (iOS
 * `CityBuildings`). A change answers new buildings.
 */
internal class CityBuildings private constructor(
    /** By ascending ID. */
    val all: List<CityBuilding>,
    /** The index in [all] of the building on each cell; derived. */
    private val onCell: Map<CityBuildingCell, Int>,
) : MultiRegionEncodable {
    val isEmpty: Boolean get() = all.isEmpty()

    /** The building on the cell at [row], [column], if one stands there. */
    fun building(row: Long, column: Long): CityBuilding? = onCell[CityBuildingCell(row, column)]?.let { all[it] }

    /** The number the next building takes, or `null` when there is none. */
    val nextID: Long?
        get() {
            val last = all.lastOrNull() ?: return 1L
            return if (last.id == Long.MAX_VALUE) null else last.id + 1L
        }

    /**
     * With the city building on [cell] raised one density: its number, kind,
     * use and cells stay. Only a city building below D4 is raised.
     */
    fun raise(cell: CityBuildingCell): CityBuildings {
        val index = onCell[cell] ?: return this
        val building = all[index]
        if (building.kind != CityBuildingKind.CITY) return this
        val density = building.density.next ?: return this
        return CityBuildings(all.toMutableList().also { it[index] = building.copy(density = density) }, onCell)
    }

    /** Without the buildings standing on any of [cells]; the others keep their numbers. */
    fun remove(cells: Set<CityBuildingCell>): CityBuildings {
        val kept = all.filter { building -> building.cells.none { it in cells } }
        return if (kept.size == all.size) this else of(kept)
    }

    /** With [building] added, numbered after every other and on free cells. */
    fun append(building: CityBuilding): CityBuildings =
        CityBuildings(all + building, onCell + building.cells.associateWith { all.size })

    /**
     * Why the buildings break a rule for [land], or `null`: a building on each
     * cell of the land and on no other cell, of its use.
     */
    fun problem(land: List<CityBuildingLandCell>): String? {
        if (onCell.size != land.size) return ONE_A_CELL
        for (cell in land) {
            val index = onCell[cell.position] ?: return ONE_A_CELL
            if (all[index].use != cell.use) return "A building's use must be its land's."
        }
        return null
    }

    override fun equals(other: Any?): Boolean = other is CityBuildings && all == other.all

    override fun hashCode(): Int = all.hashCode()

    override fun toString(): String = "CityBuildings($all)"

    /**
     * One-cell buildings next to each other in a row, numbered one after
     * another, of the same use and kind: `{"id", "row", "column", "use",
     * "density": [d, …], "kind"}`, the first building's number and cell, one
     * density a building, `"kind"` left out for city buildings.
     */
    private class Run(
        val id: Long,
        val row: Long,
        val column: Long,
        val use: CityBuildingUse,
        val density: MutableList<CityBuildingDensity>,
        val kind: CityBuildingKind?,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.number(id),
            "row" to MultiRegionJson.number(row),
            "column" to MultiRegionJson.number(column),
            "use" to use.toJson(),
            "density" to MultiRegionJson.array(density),
            "kind" to kind?.toJson(),
        )
    }

    override fun toJson(): JsonValue {
        val runs = ArrayList<Run>()
        for (building in all) {
            // One cell in this version (the decoder makes no other).
            val cell = building.cells[0]
            val kind = building.kind.takeIf { it != CityBuildingKind.CITY }
            val last = runs.lastOrNull()
            if (last != null && last.row == cell.row && last.use == building.use && last.kind == kind &&
                Math.addExact(last.column, last.density.size.toLong()) == cell.column &&
                Math.addExact(last.id, last.density.size.toLong()) == building.id
            ) {
                last.density.add(building.density)
            } else {
                runs.add(Run(building.id, cell.row, cell.column, building.use, mutableListOf(building.density), kind))
            }
        }
        return MultiRegionJson.array(runs)
    }

    companion object {
        private const val ONE_A_CELL = "Every cell of land must have one building, and only those cells."

        val EMPTY = CityBuildings(emptyList(), emptyMap())

        /** [buildings] added one after another (iOS `append`, each in turn). */
        fun of(buildings: List<CityBuilding>): CityBuildings {
            val onCell = HashMap<CityBuildingCell, Int>()
            buildings.forEachIndexed { index, building -> building.cells.forEach { onCell[it] = index } }
            return CityBuildings(buildings.toList(), onCell)
        }

        /** The buildings the city puts up on [land], one a cell, numbered from 1 in its order. */
        fun fitting(land: List<CityBuildingLandCell>): CityBuildings =
            of(land.mapIndexed { index, cell -> CityBuilding.fitting(cell, index + 1L) })

        /**
         * Reads a list of runs. Numbers must rise, each cell must be under one
         * building, and existing stock is D4; [BuildingEngine.buildingProblem]
         * checks the buildings stand on their land.
         */
        fun fromJson(json: JsonValue): CityBuildings {
            val runs = MultiRegionJson.list(json) { item ->
                val members = MultiRegionJsonObject(item)
                Run(
                    id = members.long("id"),
                    row = members.long("row"),
                    column = members.long("column"),
                    use = members.enum("use"),
                    density = members.list("density", CityBuildingDensity::fromJson).toMutableList(),
                    kind = members.optional("kind")?.let { MultiRegionJson.asEnum<CityBuildingKind>(it) },
                )
            }
            val all = ArrayList<CityBuilding>()
            val taken = HashSet<CityBuildingCell>()
            for (run in runs) {
                val kind = run.kind ?: CityBuildingKind.CITY
                val further = run.density.size - 1L
                if (run.density.isEmpty() || run.id <= (all.lastOrNull()?.id ?: 0L) || run.row < 0L || run.column < 0L ||
                    further > Long.MAX_VALUE - run.id || further > Long.MAX_VALUE - run.column ||
                    (kind != CityBuildingKind.CITY && run.density.any { it != CityBuildingDensity.D4 })
                ) {
                    throw MultiRegionDecodingException(
                        "A run of buildings is empty, out of order or out of range, or has existing stock below D4.",
                    )
                }
                run.density.forEachIndexed { offset, density ->
                    val cell = CityBuildingCell(run.row, run.column + offset)
                    if (!taken.add(cell)) throw MultiRegionDecodingException("Two buildings stand on one cell.")
                    all.add(CityBuilding(run.id + offset, kind, run.use, density, listOf(cell)))
                }
            }
            return of(all)
        }
    }
}

/** The part of a world [BuildingEngine] reads and changes. */
internal data class CityBuildingWorld(
    /** Whether the city's buildings are on (iOS `GameWorld.cityBuildings`). */
    val enabled: Boolean = false,
    /** By ascending row, then column; each cell once (iOS `Land.cells`). */
    val land: List<CityBuildingLandCell> = emptyList(),
    val buildings: CityBuildings = CityBuildings.EMPTY,
)

/** What `Building.swift` adds to `GameWorld`, on values. */
internal object BuildingEngine {
    /** A cell's side, in world units: 64 m (iOS `Land.cellLength`). */
    const val CELL_LENGTH: Long = 4_096L

    /** How far a station's catchment reaches, in world units: 800 m (iOS `Land.catchmentRadius`). */
    const val CATCHMENT_RADIUS: Long = 51_200L

    /** The largest magnitude of a coordinate in a world (iOS `WorldCoordinate.limit`). */
    const val COORDINATE_LIMIT: Long = 1L shl 29

    // region Commands

    /**
     * Turns the city's buildings on or off. On, every cell of land gets the
     * building that holds it, numbered from 1 by row and then column; off, the
     * buildings are gone. Nothing changes when they already are.
     */
    fun setCityBuildings(world: CityBuildingWorld, enabled: Boolean): CityBuildingWorld {
        if (enabled == world.enabled) return world
        return world.copy(enabled = enabled, buildings = if (enabled) CityBuildings.fitting(world.land) else CityBuildings.EMPTY)
    }

    // endregion

    // region Queries

    /** What the building on the cell at [row], [column] holds: `null` where no building stands. */
    fun buildingCapacity(world: CityBuildingWorld, row: Long, column: Long): CityBuildingHeadcount? {
        val building = world.buildings.building(row, column) ?: return null
        val cell = landCell(world.land, row, column) ?: return null
        return building.capacity(cell)
    }

    /** What the building on the cell [point] lies in holds. */
    fun buildingCapacity(world: CityBuildingWorld, point: CatalogPlanPoint): CityBuildingHeadcount? {
        if (point.x < 0L || point.y < 0L) return null
        return buildingCapacity(world, row = point.y / CELL_LENGTH, column = point.x / CELL_LENGTH)
    }

    /**
     * The buildings on the cells whose middles lie closer than
     * [CATCHMENT_RADIUS] to the station at [station], by row and then column:
     * `null` for a station that does not exist.
     */
    fun catchmentBuildings(world: CityBuildingWorld, station: CatalogPlanPoint?): List<CityBuilding>? {
        if (station == null) return null
        return cellsNear(world.land, station).mapNotNull { world.buildings.building(it.row, it.column) }
    }

    // endregion

    // region Land

    /**
     * Puts [land] in place with its buildings, when the city's buildings are
     * on, but for the cells the company's buildings claim ([isClaimed], iOS
     * `isClaimedByPlacedBuilding`, which the caller answers).
     */
    fun replaceLand(
        world: CityBuildingWorld,
        land: List<CityBuildingLandCell>,
        isClaimed: (CityBuildingLandCell) -> Boolean = { false },
    ): CityBuildingWorld {
        val free = land.filterNot(isClaimed)
        return world.copy(land = free, buildings = if (world.enabled) CityBuildings.fitting(free) else world.buildings)
    }

    /** Without the cells of land at [cells], and the city's buildings on them. */
    fun removeLand(world: CityBuildingWorld, cells: Set<CityBuildingCell>): CityBuildingWorld =
        world.copy(land = world.land.filterNot { it.position in cells }, buildings = world.buildings.remove(cells))

    /**
     * With [cell], which is not listed yet, and the building that holds it when
     * the city's buildings are on; neither when no number is left for the
     * building.
     */
    fun addLand(world: CityBuildingWorld, cell: CityBuildingLandCell): CityBuildingWorld {
        val buildings = if (world.enabled) {
            val id = world.buildings.nextID ?: return world
            world.buildings.append(CityBuilding.fitting(cell, id))
        } else {
            world.buildings
        }
        val index = firstIndex(world.land, cell.row, cell.column)
        return world.copy(land = world.land.toMutableList().also { it.add(index, cell) }, buildings = buildings)
    }

    /**
     * Why the buildings break a rule, or `null`: none while they are off, one
     * on each cell of land while they are on.
     */
    fun buildingProblem(world: CityBuildingWorld): String? = when {
        world.enabled -> world.buildings.problem(world.land)
        world.buildings.isEmpty -> null
        else -> "Buildings need the city's buildings on."
    }

    // endregion

    // region Looking up land (iOS `Land`)

    private fun landCell(land: List<CityBuildingLandCell>, row: Long, column: Long): CityBuildingLandCell? =
        land.getOrNull(firstIndex(land, row, column))?.takeIf { it.row == row && it.column == column }

    /** The index of the first cell at or after [row], [column]. */
    private fun firstIndex(land: List<CityBuildingLandCell>, row: Long, column: Long): Int {
        val sought = CityBuildingCell(row, column)
        var low = 0
        var high = land.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (land[middle].position < sought) low = middle + 1 else high = middle
        }
        return low
    }

    /** iOS `Land.forEachCell(within:of:)` at [CATCHMENT_RADIUS]: nothing for a point outside any world. */
    private fun cellsNear(land: List<CityBuildingLandCell>, point: CatalogPlanPoint): List<CityBuildingLandCell> {
        val limits = -COORDINATE_LIMIT..COORDINATE_LIMIT
        if (land.isEmpty() || point.x !in limits || point.y !in limits) return emptyList()
        val rows = maxOf(land.first().row, cellIndex(point.y - CATCHMENT_RADIUS))..
            minOf(land.last().row, cellIndex(point.y + CATCHMENT_RADIUS))
        val firstColumn = maxOf(0L, cellIndex(point.x - CATCHMENT_RADIUS))
        val lastColumn = cellIndex(point.x + CATCHMENT_RADIUS)
        val near = ArrayList<CityBuildingLandCell>()
        for (row in rows) {
            val dy = row * CELL_LENGTH + CELL_LENGTH / 2L - point.y
            var index = firstIndex(land, row, firstColumn)
            while (index < land.size && land[index].row == row && land[index].column <= lastColumn) {
                val dx = land[index].column * CELL_LENGTH + CELL_LENGTH / 2L - point.x
                if (dx * dx + dy * dy < CATCHMENT_RADIUS * CATCHMENT_RADIUS) near.add(land[index])
                index += 1
            }
        }
        return near
    }

    /** The cell index of a coordinate, rounded down. */
    private fun cellIndex(value: Long): Long = Math.floorDiv(value, CELL_LENGTH)

    // endregion
}
