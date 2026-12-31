package io.github.a91453.railwaygame

import java.util.PriorityQueue

/*
 * Decision 2161 (iOS decisions 400, 428, 438, 487 and 499): the roads, on the
 * land's 64 m grid: those of the city, which grow a cell a month toward the
 * stations, and those the player lays, a line of cells at a time. A 1:1 port of
 * GameCore's `City/RoadGrid.swift`, with the roads' shortest way, which taking
 * one up asks (`busRoadMetres(from:to:)` of `BusRoute.swift`).
 *
 * Pure values and whole numbers: what Swift does to a `GameWorld` in place,
 * [RoadGridEngine] answers as a new [RoadGridWorld]. GameCore stays the one
 * authority for a world, and nothing in the app reads this yet. Swift's `Int` is
 * 64 bits, so rows and columns are `Long`. Change iOS first: the tests read the
 * Swift source.
 */

/** The world's roads: which 64 m cells of the land's grid have one (iOS `RoadGrid`). */
internal data class RoadGrid(
    /** The cells with a road of the city's: grown, or read from the base map. */
    val cells: Set<LandBlockPosition> = emptySet(),
    /** The cells with a road the player built, which they may take up again; a cell may be in [cells] too. */
    val built: Set<LandBlockPosition> = emptySet(),
    /** The middle cells of the towns whose roads grow, in order (a blank map's); none on a real-world map. */
    val towns: List<LandBlockPosition> = emptyList(),
    /** The blocks whose base-map roads have been read, so each is read once. */
    val readBlocks: Set<LandBlock> = emptySet(),
) : MultiRegionEncodable {
    /** Whether [cell] has a road, the city's or the player's. */
    operator fun contains(cell: LandBlockPosition): Boolean = cell in cells || cell in built

    fun hasRoad(row: Long, column: Long): Boolean = contains(LandBlockPosition(row, column))

    /** Every cell with a road, the city's and the player's. */
    val allCells: Set<LandBlockPosition> get() = if (built.isEmpty()) cells else cells + built

    /** The road cell nearest [target] within [reach] cells each way: the least square distance, then the lower row and column. */
    fun nearestRoad(target: LandBlockPosition, reach: Long): LandBlockPosition? {
        if (cells.isEmpty() && built.isEmpty()) return null
        var best: LandBlockPosition? = null
        var least = 0L
        var ring = 0L
        // A cell of ring k is at least k cells away, so once k² passes the best
        // found no farther ring holds a nearer one.
        while (ring <= reach && (best == null || ring * ring <= least)) {
            for (cell in ring(ring, target)) {
                if (cell !in this) continue
                val squared = squared(cell, target)
                val known = best
                if (known == null || squared < least || (squared == least && cell < known)) {
                    best = cell
                    least = squared
                }
            }
            ring += 1L
        }
        return best
    }

    /** Why the roads break a rule in a world of [bounds], or `null`: every cell, town and block in the world. */
    fun problem(bounds: CatalogWorldBounds): String? {
        val rows = 0L until LandBlocksEngine.rows(bounds)
        val columns = 0L until LandBlocksEngine.columns(bounds)
        fun inWorld(cell: LandBlockPosition) = cell.row in rows && cell.column in columns
        if (!cells.all(::inWorld) || !built.all(::inWorld) || !towns.all(::inWorld)) return "A road or a town's middle is outside the world."
        if (!readBlocks.all { LandBlocksEngine.contains(bounds, it) }) return "A block whose roads were read is outside the world."
        return null
    }

    /**
     * `{"cells": [runs], "built": [runs], "towns": [{"row", "column"}],
     * "blocks": [runs]}`, a run being `{"row", "column", "count"}` along a row, by
     * row and then column; each key left out when it has none.
     */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "cells" to runs(cells),
        "built" to runs(built),
        "towns" to if (towns.isEmpty()) {
            null
        } else {
            JsonValue.Array(towns.map { MultiRegionJson.obj("row" to MultiRegionJson.number(it.row), "column" to MultiRegionJson.number(it.column)) })
        },
        "blocks" to if (readBlocks.isEmpty()) null else MultiRegionJson.array(LandBlockRun.runs(readBlocks.sorted())),
    )

    companion object {
        /** How many cells round a town's middle its first roads cover each way: a square of 3 x 3 cells. */
        const val SEED_REACH: Long = 1L

        /** How many days apart the roads grow: once a game month. */
        const val GROWTH_DAYS: Long = 30L

        /** The farthest a station draws a road from, in cells each way: 16 km. */
        const val GROWTH_REACH: Long = 256L

        /** What a station road costs a metre: NT$150. */
        val PRICE_PER_METRE: Money = Money(15_000L)

        /** The longest station road: 512 m, eight cells in a line. */
        const val STATION_ROAD_METRES: Long = 512L

        /** A cell's side, and the way across one corner to corner, in metres. */
        const val STRAIGHT_METRES: Long = 64L
        const val DIAGONAL_METRES: Long = 90L

        /** The most cells the player lays in one go: 16 km. */
        const val LONGEST_BUILT_ROAD: Int = 256

        /** The most cells a search of the roads settles (iOS `BusRoute.searchLimit`). */
        const val SEARCH_LIMIT: Int = 65_536

        /** How long a road is from [a]'s middle to [b]'s, corner to corner while both differ and then straight on. */
        fun metres(a: LandBlockPosition, b: LandBlockPosition): Long {
            val rows = Math.abs(a.row - b.row)
            val columns = Math.abs(a.column - b.column)
            val diagonal = minOf(rows, columns)
            return diagonal * DIAGONAL_METRES + (maxOf(rows, columns) - diagonal) * STRAIGHT_METRES
        }

        /** The cells from [start] toward [end], [start] first, [end] left out: corner to corner while both differ, then straight on. */
        fun path(start: LandBlockPosition, end: LandBlockPosition): List<LandBlockPosition> {
            val path = ArrayList<LandBlockPosition>()
            var cell = start
            while (cell != end) {
                path.add(cell)
                cell = LandBlockPosition(
                    cell.row + java.lang.Long.signum(end.row - cell.row),
                    cell.column + java.lang.Long.signum(end.column - cell.column),
                )
            }
            return path
        }

        /** The square distance between two cells, in cells. */
        fun squared(a: LandBlockPosition, b: LandBlockPosition): Long {
            val rows = a.row - b.row
            val columns = a.column - b.column
            return rows * rows + columns * columns
        }

        /** The cells [k] cells from [middle] along the farther of the row and the column, in no particular order. */
        fun ring(k: Long, middle: LandBlockPosition): List<LandBlockPosition> {
            if (k <= 0L) return listOf(middle)
            val ring = ArrayList<LandBlockPosition>((8L * k).toInt())
            for (offset in -k..k) {
                ring.add(LandBlockPosition(middle.row - k, middle.column + offset))
                ring.add(LandBlockPosition(middle.row + k, middle.column + offset))
            }
            for (offset in (-k + 1L)..(k - 1L)) {
                ring.add(LandBlockPosition(middle.row + offset, middle.column - k))
                ring.add(LandBlockPosition(middle.row + offset, middle.column + k))
            }
            return ring
        }

        private const val WIDEST_SIDE: Long = CatalogWorldBounds.MAXIMUM_SIDE / LandBlocksEngine.CELL_LENGTH
        private const val WIDEST_BLOCKS: Long = CatalogWorldBounds.MAXIMUM_SIDE / LandBlocksEngine.BLOCK_LENGTH

        /**
         * Reads the roads, refusing more than [cellLimit] cells or [blockLimit]
         * blocks before spreading the runs out. [problem] checks they lie in a world.
         */
        fun fromJson(
            json: JsonValue,
            cellLimit: Long = WIDEST_SIDE * WIDEST_SIDE,
            blockLimit: Long = WIDEST_BLOCKS * WIDEST_BLOCKS,
        ): RoadGrid {
            val members = MultiRegionJsonObject(json)
            val cells = cells(members.optional("cells"), cellLimit)
            val built = cells(members.optional("built"), cellLimit)
            val towns = members.optional("towns")?.let { list ->
                MultiRegionJson.list(list) { town -> MultiRegionJsonObject(town).let { LandBlockPosition(it.long("row"), it.long("column")) } }
            } ?: emptyList()
            if (towns.toSet().size != towns.size) throw MultiRegionDecodingException("Each town's cell must be named once.")
            val runs = members.optional("blocks")?.let { MultiRegionJson.list(it, LandBlockRun::fromJson) } ?: emptyList()
            if (!LandBlockRun.holdsAtMost(runs, blockLimit)) {
                throw MultiRegionDecodingException("The blocks whose roads were read are more blocks than the world has.")
            }
            val blocks = LandBlockRun.blocks(runs)
            if (blocks == null || !LandBlocksEngine.isAscending(blocks)) {
                throw MultiRegionDecodingException("The blocks whose roads were read must be in order, once each.")
            }
            return RoadGrid(cells, built, towns, blocks.toSet())
        }

        private fun cells(json: JsonValue?, limit: Long): Set<LandBlockPosition> {
            val runs = json?.let { MultiRegionJson.list(it, LandBlockRun::fromJson) } ?: return emptySet()
            if (!LandBlockRun.holdsAtMost(runs, limit)) throw MultiRegionDecodingException("The roads are more cells than the world has.")
            val cells = LinkedHashSet<LandBlockPosition>()
            // The cell past the last run's end: a run right after it is not apart.
            var last: LandBlockPosition? = null
            for (run in runs) {
                // No cell past the widest world's, so no sum below can overflow.
                if (run.count < 1L || run.row !in 0L until WIDEST_SIDE || run.column !in 0L until WIDEST_SIDE ||
                    run.count > WIDEST_SIDE - run.column || (last != null && last >= LandBlockPosition(run.row, run.column))
                ) {
                    throw MultiRegionDecodingException("Roads must be runs of cells, in order, apart.")
                }
                for (offset in 0L until run.count) cells.add(LandBlockPosition(run.row, run.column + offset))
                last = LandBlockPosition(run.row, run.column + run.count)
            }
            return cells
        }

        /** The runs of [cells] along the rows, by row and then column; `null` for none. */
        private fun runs(cells: Set<LandBlockPosition>): JsonValue? =
            if (cells.isEmpty()) null else MultiRegionJson.array(LandBlockRun.runs(cells.sorted().map { LandBlock(it.row, it.column) }))
    }
}

/** What a road the player lays costs (iOS `RoadQuote`). */
internal data class RoadGridQuote(
    /** The cells it lays, in order: those of the way with no road yet. */
    val cells: List<LandBlockPosition>,
    val metres: Long,
    val price: Money,
    /** On a real-world map, the cells of the way with only the city's road, in order: they become the player's too, for nothing. */
    val taken: List<LandBlockPosition> = emptyList(),
)

/** What a station road costs (iOS `StationRoadQuote`). */
internal data class RoadGridStationQuote(
    /** The cells the road takes, from the station's own to the one beside the road it joins. */
    val cells: List<LandBlockPosition>,
    /** The road it joins. */
    val joins: LandBlockPosition,
    val metres: Long,
    val price: Money,
)

/** Why a command changed nothing (the cases of iOS `GameError` that the roads throw). */
internal sealed interface RoadGridError {
    data object RoadsEnabled : RoadGridError
    data object RoadsNotEnabled : RoadGridError
    data object InvalidRoads : RoadGridError
    data class OnWater(val row: Long, val column: Long) : RoadGridError
    data class RoadTooSteep(val row: Long, val column: Long) : RoadGridError
    data class NotOwnRoad(val row: Long, val column: Long) : RoadGridError
    data class RoadInUse(val route: Long) : RoadGridError
    data class UnknownStation(val id: Long) : RoadGridError
    data class StationOnRoad(val id: Long) : RoadGridError
    data object RoadTooFar : RoadGridError
    data class InsufficientFunds(val required: Money, val available: Money) : RoadGridError
}

/** What a command gives: a value, or why it changed nothing. */
internal sealed interface RoadGridOutcome<out T> {
    data class Done<out T>(val value: T) : RoadGridOutcome<T>
    data class Refused(val error: RoadGridError) : RoadGridOutcome<Nothing>
}

/** A bus route, as the roads under it matter: its stops, in order, and the station it feeds, if any. */
internal data class RoadGridBusRoute(val id: Long, val stops: List<LandBlockPosition>, val station: Long? = null)

/** The part of a world [RoadGridEngine] reads and changes. */
internal data class RoadGridWorld(
    val bounds: CatalogWorldBounds,
    /** `null` while the roads are off. */
    val roads: RoadGrid? = null,
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    val land: CityLand = CityLand(),
    /** By ascending ID. */
    val stations: List<LandDemStation> = emptyList(),
    /** By ascending ID. */
    val busRoutes: List<RoadGridBusRoute> = emptyList(),
    /** Whether the map is a real place's (iOS `geoAnchor`). */
    val isRealMap: Boolean = false,
    /** On a map bought tile by tile, the tiles owned, and the seed a blank map's towns are drawn from. */
    val ownedTiles: List<ZoningTile> = emptyList(),
    val townSeed: UInt? = null,
    val rules: WorldRuleModifiers = WorldRuleModifiers(),
    val balance: Money = Money.ZERO,
    val unlimitedFunds: Boolean = false,
)

/** A world with a road laid; a managed company's caller books the [quote]'s price as capital spending. */
internal data class RoadGridLaid<out Q>(val world: RoadGridWorld, val quote: Q)

/** What `RoadGrid.swift` adds to `GameWorld`, on values. */
internal object RoadGridEngine {
    /** The side of a map tile, in world units: 2^20 (iOS `MapExpansion.tileLength`). */
    private const val TILE_LENGTH: Long = 1L shl 20

    // region Commands

    /**
     * Turns the roads on: a 3 x 3 square of cells round each of [towns], off the
     * water and steep slopes. Any roads the world had are replaced, and points
     * outside the world left out.
     */
    fun enableRoads(world: RoadGridWorld, towns: List<CatalogPlanPoint> = emptyList()): RoadGridWorld =
        world.copy(roads = seedRoads(world, towns, RoadGrid()))

    /** Turns the roads on in a game that started without them, the tiles a blank map's company bought getting their towns' too. */
    fun turnOnRoads(world: RoadGridWorld, towns: List<CatalogPlanPoint>): RoadGridOutcome<RoadGridWorld> =
        if (world.roads != null) refused(RoadGridError.RoadsEnabled) else RoadGridOutcome.Done(seedBoughtTilesRoads(enableRoads(world, towns)))

    /** [grid] with [towns] added; a town outside the world, or in the cell of one it has, is left out. */
    fun seedRoads(world: RoadGridWorld, towns: List<CatalogPlanPoint>, grid: RoadGrid): RoadGrid {
        val middles = grid.towns.toMutableList()
        val cells = grid.cells.toMutableSet()
        for (town in towns) {
            if (town.x < 0L || town.y < 0L) continue
            val middle = roadCell(town)
            // Two towns in one cell are one: its roads grow once a month.
            if (!inWorld(world, middle) || middle in middles) continue
            middles.add(middle)
            for (row in middle.row - RoadGrid.SEED_REACH..middle.row + RoadGrid.SEED_REACH) {
                for (column in middle.column - RoadGrid.SEED_REACH..middle.column + RoadGrid.SEED_REACH) {
                    val cell = LandBlockPosition(row, column)
                    if (canHaveRoad(world, cell)) cells.add(cell)
                }
            }
        }
        return grid.copy(cells = cells, towns = middles)
    }

    /** The middles of the towns a bought [tile] grows on a blank map of [seed]. */
    fun townCentres(tile: ZoningTile, seed: UInt): List<CatalogPlanPoint> =
        LandEngine.townCentres(SeedDraw(seed).hash("tile.${tile.row}.${tile.column}"), CatalogWorldBounds.STANDARD).map {
            CatalogPlanPoint(tile.column * TILE_LENGTH + it.x, tile.row * TILE_LENGTH + it.y)
        }

    /** Gives each tile owned with none of the roads' towns in it its towns' roads; run again it changes nothing. */
    fun seedBoughtTilesRoads(world: RoadGridWorld): RoadGridWorld {
        var grid = world.roads ?: return world
        val seed = world.townSeed ?: return world
        val side = TILE_LENGTH / LandBlocksEngine.CELL_LENGTH
        for (tile in world.ownedTiles) {
            if (grid.towns.any { ZoningTile(it.row / side, it.column / side) == tile }) continue
            grid = seedRoads(world, townCentres(tile, seed), grid)
        }
        return world.copy(roads = grid)
    }

    /**
     * Gives the cells of [blocks] the base map's roads: each of [cells] has one
     * from now on, and the blocks are read. Refused for a block outside the world
     * or a cell outside the blocks.
     */
    fun setRoads(world: RoadGridWorld, cells: List<LandBlockPosition>, blocks: List<LandBlock>): RoadGridOutcome<RoadGridWorld> {
        val grid = world.roads ?: return refused(RoadGridError.RoadsNotEnabled)
        val wanted = blocks.toSet()
        if (!wanted.all { LandBlocksEngine.contains(world.bounds, it) } ||
            !cells.all { inWorld(world, it) && LandBlock.ofCell(it.row, it.column) in wanted }
        ) {
            return refused(RoadGridError.InvalidRoads)
        }
        return RoadGridOutcome.Done(world.copy(roads = grid.copy(cells = grid.cells + cells, readBlocks = grid.readBlocks + wanted)))
    }

    /** Builds the player's road from station [id] to the nearest road and pays for it. */
    fun buildStationRoad(world: RoadGridWorld, id: Long): RoadGridOutcome<RoadGridLaid<RoadGridStationQuote>> =
        when (val quoted = stationRoadQuote(world, id)) {
            is RoadGridOutcome.Refused -> quoted
            is RoadGridOutcome.Done -> laid(world, quoted.value, quoted.value.price, quoted.value.cells)
        }

    /** Lays the player's road along [cells] and pays for it. */
    fun buildRoad(world: RoadGridWorld, cells: List<LandBlockPosition>): RoadGridOutcome<RoadGridLaid<RoadGridQuote>> =
        when (val quoted = roadQuote(world, cells)) {
            is RoadGridOutcome.Refused -> quoted
            is RoadGridOutcome.Done -> laid(world, quoted.value, quoted.value.price, quoted.value.cells + quoted.value.taken)
        }

    private fun <Q> laid(world: RoadGridWorld, quote: Q, price: Money, cells: List<LandBlockPosition>): RoadGridOutcome<RoadGridLaid<Q>> {
        val grid = world.roads ?: return refused(RoadGridError.RoadsNotEnabled)
        if (!world.unlimitedFunds && price > Money.ZERO && price > world.balance) {
            return refused(RoadGridError.InsufficientFunds(price, world.balance))
        }
        val after = world.copy(
            roads = grid.copy(built = grid.built + cells),
            balance = if (world.unlimitedFunds) world.balance else world.balance - price,
        )
        return RoadGridOutcome.Done(RoadGridLaid(after, quote))
    }

    /**
     * Takes up the player's roads in [cells], for nothing back. Refused for the
     * first cell that is not the player's road, then for the first bus route whose
     * way between two of its stops, or to its station, would change.
     */
    fun removeRoads(world: RoadGridWorld, cells: List<LandBlockPosition>): RoadGridOutcome<RoadGridWorld> {
        val grid = world.roads ?: return refused(RoadGridError.RoadsNotEnabled)
        cells.firstOrNull { it !in grid.built }?.let { return refused(RoadGridError.NotOwnRoad(it.row, it.column)) }
        val left = grid.copy(built = grid.built - cells.toSet())
        for (route in world.busRoutes) {
            val station = world.stations.firstOrNull { it.id == route.station }
            val ends = route.stops + listOfNotNull(station?.let { roadCell(it.point) })
            for (index in 1 until ends.size) {
                if (roadMetres(left, ends[index - 1], ends[index]) != roadMetres(grid, ends[index - 1], ends[index])) {
                    return refused(RoadGridError.RoadInUse(route.id))
                }
            }
        }
        return RoadGridOutcome.Done(world.copy(roads = left))
    }

    // endregion

    // region Queries

    /**
     * A road along [cells], each beside the last (corner to corner too). The cells
     * with no road yet are laid, each for the way into it from the cell before (the
     * first a side); those with a road cost nothing, and on a real-world map those
     * with only the city's are taken as the player's too.
     */
    fun roadQuote(world: RoadGridWorld, cells: List<LandBlockPosition>): RoadGridOutcome<RoadGridQuote> {
        val grid = world.roads ?: return refused(RoadGridError.RoadsNotEnabled)
        if (cells.size !in 1..RoadGrid.LONGEST_BUILT_ROAD || !cells.all { inWorld(world, it) } ||
            !(1 until cells.size).all { RoadGrid.squared(cells[it - 1], cells[it]) in 1L..2L }
        ) {
            return refused(RoadGridError.InvalidRoads)
        }
        val laid = ArrayList<LandBlockPosition>()
        val taken = ArrayList<LandBlockPosition>()
        val seen = HashSet<LandBlockPosition>()
        var metres = 0L
        cells.forEachIndexed { index, cell ->
            if (cell in grid.built || !seen.add(cell)) return@forEachIndexed
            if (cell in grid.cells) {
                if (world.isRealMap) taken.add(cell)
                return@forEachIndexed
            }
            if (world.terrain.isWater(cell.row, cell.column)) return refused(RoadGridError.OnWater(cell.row, cell.column))
            if (world.terrain.isSteep(cell.row, cell.column)) return refused(RoadGridError.RoadTooSteep(cell.row, cell.column))
            laid.add(cell)
            metres += if (index == 0) RoadGrid.STRAIGHT_METRES else RoadGrid.metres(cells[index - 1], cell)
        }
        return RoadGridOutcome.Done(RoadGridQuote(laid, metres, price(world, metres), taken))
    }

    /** The road from station [id] to the nearest road cell: the least metres, then the lower row and column. */
    fun stationRoadQuote(world: RoadGridWorld, id: Long): RoadGridOutcome<RoadGridStationQuote> {
        val grid = world.roads ?: return refused(RoadGridError.RoadsNotEnabled)
        val station = world.stations.firstOrNull { it.id == id } ?: return refused(RoadGridError.UnknownStation(id))
        val start = roadCell(station.point)
        if (start in grid) return refused(RoadGridError.StationOnRoad(id))
        val reach = RoadGrid.STATION_ROAD_METRES / RoadGrid.STRAIGHT_METRES
        var joins: LandBlockPosition? = null
        var least = 0L
        for (row in start.row - reach..start.row + reach) {
            for (column in start.column - reach..start.column + reach) {
                val cell = LandBlockPosition(row, column)
                if (cell !in grid) continue
                val metres = RoadGrid.metres(start, cell)
                // By row and then column, so a tie keeps the first.
                if (metres <= RoadGrid.STATION_ROAD_METRES && (joins == null || metres < least)) {
                    joins = cell
                    least = metres
                }
            }
        }
        if (joins == null) return refused(RoadGridError.RoadTooFar)
        val path = RoadGrid.path(start, joins)
        path.firstOrNull { world.terrain.isWater(it.row, it.column) }?.let { return refused(RoadGridError.OnWater(it.row, it.column)) }
        return RoadGridOutcome.Done(RoadGridStationQuote(path, joins, least, price(world, least)))
    }

    private fun price(world: RoadGridWorld, metres: Long): Money =
        world.rules.constructionCost(Money(Math.multiplyExact(metres, RoadGrid.PRICE_PER_METRE.amount)))

    /** The cell of the road grid [point] lies in. */
    fun roadCell(point: CatalogPlanPoint): LandBlockPosition =
        LandBlockPosition(row = point.y / LandBlocksEngine.CELL_LENGTH, column = point.x / LandBlocksEngine.CELL_LENGTH)

    private fun inWorld(world: RoadGridWorld, cell: LandBlockPosition): Boolean =
        cell.row in 0L until LandBlocksEngine.rows(world.bounds) && cell.column in 0L until LandBlocksEngine.columns(world.bounds)

    /** Whether a road may grow into [cell]: in the world, off the water and steep slopes. */
    fun canHaveRoad(world: RoadGridWorld, cell: LandBlockPosition): Boolean =
        inWorld(world, cell) && !world.terrain.isWater(cell.row, cell.column) && !world.terrain.isSteep(cell.row, cell.column)

    /**
     * The shortest way along [roads] from [start] to [end], in metres, or `null`
     * when no road joins them within [RoadGrid.SEARCH_LIMIT] cells (iOS
     * `busRoadMetres(from:to:)`): the nearest first, then by row and column.
     */
    fun roadMetres(roads: RoadGrid, start: LandBlockPosition, end: LandBlockPosition): Long? {
        if (start !in roads || end !in roads) return null
        if (start == end) return 0L
        val best = hashMapOf(start to 0L)
        val heap = PriorityQueue(compareBy<Pair<Long, LandBlockPosition>>({ it.first }, { it.second }))
        heap.add(0L to start)
        var settled = 0
        while (true) {
            val (metres, cell) = heap.poll() ?: return null
            if (metres != best[cell]) continue
            if (cell == end) return metres
            settled += 1
            if (settled > RoadGrid.SEARCH_LIMIT) return null
            for (dr in -1L..1L) {
                for (dc in -1L..1L) {
                    val next = LandBlockPosition(cell.row + dr, cell.column + dc)
                    if (next == cell || next !in roads) continue
                    val way = metres + if (dr != 0L && dc != 0L) RoadGrid.DIAGONAL_METRES else RoadGrid.STRAIGHT_METRES
                    val known = best[next]
                    if (known == null || way < known) {
                        best[next] = way
                        heap.add(way to next)
                    }
                }
            }
        }
    }

    // endregion

    /**
     * The roads grow, at the midnight that begins every [RoadGrid.GROWTH_DAYS]-th
     * day. Each town in turn, toward the station nearest its middle (the lower ID
     * of equally near ones), and then each other station in turn; on a map with no
     * towns, each station in turn, toward itself. From the road cell nearest the
     * station's cell one cell, into one of its eight neighbours nearer the station:
     * a cell where someone lives or works first, then the nearest, then the lower
     * row and column. None toward a station whose cell has a road, or with no road
     * within [RoadGrid.GROWTH_REACH].
     */
    fun growRoads(world: RoadGridWorld): RoadGridWorld {
        val before = world.roads ?: return world
        if (world.stations.isEmpty()) return world
        val stations = world.stations.map { it.id to roadCell(it.point) }
        val drawn = before.towns.map { town ->
            stations.minWith(compareBy({ RoadGrid.squared(it.second, town) }, { it.first })).second
        }
        val targets = drawn + stations.map { it.second }.filterNot { it in drawn }
        var grid = before
        for (target in targets) {
            if (target in grid) continue
            val from = grid.nearestRoad(target, RoadGrid.GROWTH_REACH) ?: continue
            val here = RoadGrid.squared(from, target)
            // By row and then column, so a tie keeps the first.
            val next = (-1L..1L).flatMap { dr -> (-1L..1L).map { dc -> LandBlockPosition(from.row + dr, from.column + dc) } }
                .filter { RoadGrid.squared(it, target) < here && it !in grid && canHaveRoad(world, it) }
                .minWithOrNull(compareBy({ if (isPeopled(world.land, it)) 0 else 1 }, { RoadGrid.squared(it, target) }))
            if (next != null) grid = grid.copy(cells = grid.cells + next)
        }
        return world.copy(roads = grid)
    }

    private fun isPeopled(land: CityLand, cell: LandBlockPosition): Boolean =
        land.cell(cell.row, cell.column)?.let { it.residents + it.jobs > 0L } == true

    private fun refused(error: RoadGridError): RoadGridOutcome.Refused = RoadGridOutcome.Refused(error)
}
