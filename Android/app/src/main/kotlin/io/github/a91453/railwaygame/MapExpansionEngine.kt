package io.github.a91453.railwaygame

/*
 * Decision 2174 (iOS decisions 160, 167, 401 and 969): buying the map, a 1:1
 * port of GameCore's `World/MapExpansion.swift`. A world can be split into
 * tiles the size of a new game's map, 16.384 km a side, of which the company
 * owns some and builds only on those. It buys the others one at a time, each
 * next to one it owns, for a price that rises with how many it bought, once
 * its best day's riders have passed the milestone for one more. A tile bought
 * on a blank map grows towns of its own; on a real place the land is the
 * place's, and the milestone and the price are scaled to its people.
 *
 * A tile is decision 2144's [ZoningTile] and the ground it covers decision
 * 2135's [DistanceDemandTileArea], not declared again. Swift's `Int` is 64
 * bits, so rows, columns and counts are `Long`; where Swift's arithmetic
 * traps, this throws [ArithmeticException].
 *
 * Pure values: a world goes in and a new one comes out. GameCore stays the
 * only authority of a game; nothing in the app reads this yet and no save
 * holds it. Change iOS first: the tests read the Swift source.
 */

/** The tiles a company owns of a map it buys as it grows, its best day's riders, and the seed a bought tile's towns are drawn from. */
@ConsistentCopyVisibility
internal data class MapExpansion private constructor(
    /** The tiles owned, by row and then column, each once. */
    val owned: List<ZoningTile>,
    /** The most riders who paid a fare in one day since it began. */
    val bestDayRiders: Long,
    /** The seed the towns of a tile bought are drawn from (a blank map), or `null` for a map that brings its own land. */
    val townSeed: UInt?,
    /** The riders in a day each tile owned beyond the first needs (decision 167); the price follows it ([nextPrice]). */
    val ridersStep: Long,
    /** Decision 969: how many tiles the company was given as the map began to be bought, which ask no riders and raise no price. */
    val granted: Long,
) : MultiRegionEncodable {
    /** How many tiles the company bought: those owned beyond the ones it was given. */
    val bought: Long get() = maxOf(0L, owned.size - granted)

    /** How many tiles the company may own with its best day: those it was given, and one more for every [ridersStep] riders. */
    val allowance: Long get() = Math.addExact(granted, minOf(bestDayRiders / ridersStep, Int.MAX_VALUE.toLong()))

    /**
     * What the next tile costs: [PRICE_STEP] for every [STANDARD_RIDERS_STEP] riders the milestone asks, for each tile bought and
     * one more.
     */
    val nextPrice: Money
        get() = Money(Math.multiplyExact(Math.multiplyExact(bought + 1L, ridersStep), PRICE_STEP.amount / STANDARD_RIDERS_STEP))

    /** Whether [tile] is owned, looked up where Swift looks: a list read out of order gives the same answers. */
    fun owns(tile: ZoningTile): Boolean {
        var low = 0
        var high = owned.size
        while (low < high) {
            val middle = (low + high) / 2
            if (owned[middle] == tile) return true
            if (tileOrder.compare(owned[middle], tile) < 0) low = middle + 1 else high = middle
        }
        return false
    }

    /** The riders of a day this map's company needs to own [count] tiles. */
    fun ridersNeeded(count: Long): Long = ridersNeeded(count, ridersStep, granted)

    /** With [tile] owned too. */
    fun owning(tile: ZoningTile): MapExpansion = copy(owned = (owned + tile).sortedWith(tileOrder))

    fun withBestDay(riders: Long): MapExpansion = copy(bestDayRiders = riders)

    /** The best day left out at 0, the seed without one, the step at [STANDARD_RIDERS_STEP] and the tiles given at 1. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "owned" to JsonValue.Array(owned.map(::tileToJson)),
        "bestDayRiders" to if (bestDayRiders != 0L) MultiRegionJson.number(bestDayRiders) else null,
        "townSeed" to townSeed?.let { MultiRegionJson.number(it.toLong()) },
        "ridersStep" to if (ridersStep != STANDARD_RIDERS_STEP) MultiRegionJson.number(ridersStep) else null,
        "granted" to if (granted != 1L) MultiRegionJson.number(granted) else null,
    )

    companion object {
        /** A tile's side: 2^20 units, 16.384 km, a new game's map. */
        const val TILE_LENGTH: Long = 1L shl 20

        /** What each tile bought adds to the price of the next on a map with the standard step: NT$15,000,000. */
        val PRICE_STEP = Money(1_500_000_000L)

        /** The riders in a day each tile beyond the first needs, unless the map says otherwise. */
        const val STANDARD_RIDERS_STEP: Long = 100_000L

        /** The most a map's step may be. */
        const val MAXIMUM_RIDERS_STEP: Long = 1L shl 32

        /** By row and then column. */
        val tileOrder: Comparator<ZoningTile> = Comparator { a, b -> LandBlocksEngine.order(a.row, a.column, b.row, b.column) }

        /** The tiles [owned], in any order, with the step and the tiles given brought into range. */
        fun of(
            owned: List<ZoningTile>,
            bestDayRiders: Long = 0L,
            townSeed: UInt?,
            ridersStep: Long = STANDARD_RIDERS_STEP,
            granted: Long = 1L,
        ): MapExpansion = MapExpansion(
            owned.sortedWith(tileOrder), bestDayRiders, townSeed, ridersStep.coerceIn(1L, MAXIMUM_RIDERS_STEP), maxOf(1L, granted),
        )

        /** The riders of a day a company needs to own [count] tiles, [step] for each beyond the [granted] it was given. */
        fun ridersNeeded(count: Long, step: Long = STANDARD_RIDERS_STEP, granted: Long = 1L): Long =
            Math.multiplyExact(maxOf(0L, Math.subtractExact(count, granted)), step)

        /** The seed of the towns of [tile], from the map's [seed]: each tile has towns of its own. */
        fun townSeed(tile: ZoningTile, seed: UInt): UInt = SeedDraw(seed).hash("tile.${tile.row}.${tile.column}")

        /** The four tiles beside [tile], north, west, east and south: some may lie outside the world. */
        fun neighbours(tile: ZoningTile): List<ZoningTile> = listOf(
            ZoningTile(Math.subtractExact(tile.row, 1L), tile.column),
            ZoningTile(tile.row, Math.subtractExact(tile.column, 1L)),
            ZoningTile(tile.row, Math.addExact(tile.column, 1L)),
            ZoningTile(Math.addExact(tile.row, 1L), tile.column),
        )

        /** How many rows of tiles cover [bounds]: the last may reach past its edge. */
        fun rows(bounds: CatalogWorldBounds): Long = (bounds.height + TILE_LENGTH - 1L) / TILE_LENGTH

        fun columns(bounds: CatalogWorldBounds): Long = (bounds.width + TILE_LENGTH - 1L) / TILE_LENGTH

        /** The tile [point] lies in; toward zero, as Swift divides. */
        fun tile(point: CatalogPlanPoint): ZoningTile = ZoningTile(point.y / TILE_LENGTH, point.x / TILE_LENGTH)

        /** The tile the cell of the land at [row], [column] lies in. */
        fun tileOfCell(row: Long, column: Long): ZoningTile {
            val cells = TILE_LENGTH / LandBlocksEngine.CELL_LENGTH
            return ZoningTile(row / cells, column / cells)
        }

        /** A tile as a save writes it: `[row, column]`. */
        fun tileToJson(tile: ZoningTile): JsonValue = MultiRegionJson.numbers(listOf(tile.row, tile.column))

        fun tileFromJson(json: JsonValue): ZoningTile {
            val numbers = MultiRegionJson.list(json, MultiRegionJson::asLong)
            if (numbers.size != 2) throw MultiRegionDecodingException("A tile of the map is [row, column].")
            return ZoningTile(numbers[0], numbers[1])
        }

        /**
         * Reads what [toJson] writes. The world checks the tiles fit it
         * ([MapExpansionEngine.problem]); a step out of range and fewer than one
         * tile given are refused here.
         */
        fun fromJson(json: JsonValue): MapExpansion {
            val members = MultiRegionJsonObject(json)
            fun number(key: String): Long? = members.optional(key)?.let(MultiRegionJson::asLong)
            val seed = number("townSeed")
            if (seed != null && seed !in 0L..UInt.MAX_VALUE.toLong()) throw MultiRegionDecodingException("\"townSeed\" is out of range.")
            val step = number("ridersStep") ?: STANDARD_RIDERS_STEP
            if (step !in 1L..MAXIMUM_RIDERS_STEP) {
                throw MultiRegionDecodingException("The riders each tile needs must be from 1 to $MAXIMUM_RIDERS_STEP.")
            }
            val granted = number("granted") ?: 1L
            if (granted < 1L) throw MultiRegionDecodingException("The company was given at least one tile.")
            return MapExpansion(members.list("owned", ::tileFromJson), number("bestDayRiders") ?: 0L, seed?.toUInt(), step, granted)
        }
    }
}

/** What buying a tile would cost and change, for the screen that offers it (iOS `MapTileQuote`). */
internal data class MapTileQuote(
    val tile: ZoningTile,
    val price: Money,
    /** The riders of a day the company needs to buy it, and its best day. */
    val ridersNeeded: Long,
    val bestDayRiders: Long,
    /** The outside connections that would become ordinary stations, by their IDs. */
    val outsideConnectionsLost: List<Long>,
) {
    /** Whether its best day has passed the milestone. */
    val isUnlocked: Boolean get() = bestDayRiders >= ridersNeeded
}

/** The part of a world the rules of the map's place, growth and tiles read and change. */
internal data class MapRulesWorld(
    val bounds: CatalogWorldBounds,
    /** Where the map lies on the Earth; `null` for a blank map. */
    val geoAnchor: GeoAnchor? = null,
    /** The part of the world [geoAnchor] is the middle of; `null` when it is the whole. */
    val geoAnchorBounds: CatalogWorldBounds? = null,
    /** Decision 992: the player opened the whole map. */
    val wholeMapOpen: Boolean = false,
    /** `null` while the map is not bought. */
    val mapExpansion: MapExpansion? = null,
    val economy: GameEconomy = GameEconomy(Money.ZERO),
    val accounts: AssetsAccounts = AssetsAccounts(),
    /** The riders of the days the ledger keeps. */
    val days: List<GameGoalDay> = emptyList(),
    val clock: GameTime = GameTime.ZERO,
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val land: CityLand = CityLand(),
    /** The blocks of land read, in order, or `null` when the land is whole. */
    val landBlocks: List<LandBlock>? = null,
    val terrain: LandBlockTerrain = LandBlockTerrain(),
    /** `null` while the roads are off. */
    val roads: RoadGrid? = null,
    /** Whether the city's buildings are on, and those standing. */
    val cityBuildings: Boolean = false,
    val buildings: CityBuildings = CityBuildings.EMPTY,
    val cityDemand: CityDemand? = null,
    /** By ascending ID. */
    val stations: List<DistanceDemandStation> = emptyList(),
    val outsideConnections: Boolean = false,
    /** The track's nodes, seen from above. */
    val trackNodes: List<CatalogPlanPoint> = emptyList(),
    /** Each track edge's centre line, seen from above; `null` for an edge with no geometry, which fits no tile. */
    val trackLines: List<List<CatalogPlanPoint>?> = emptyList(),
    /** The company's buildings. */
    val placedBuildings: List<BuildingSalePlacedBuilding> = emptyList(),
    /** Decision 142: a city building's square is its density's. */
    val cityFootprints: Boolean = false,
    /** Decision 146: buying out by area. */
    val areaBuyOut: Boolean = false,
    val zones: Zoning = Zoning(),
)

/** What `MapExpansion.swift` adds to `GameWorld`, on values. */
internal object MapExpansionEngine {
    // region Commands

    /** [enableMapExpansion] with one tile, a new game's. */
    fun enableMapExpansion(
        world: MapRulesWorld,
        tile: ZoningTile,
        townSeed: UInt?,
        ridersStep: Long = MapExpansion.STANDARD_RIDERS_STEP,
    ): GameErrorOutcome<MapRulesWorld> = enableMapExpansion(world, listOf(tile), townSeed, ridersStep)

    /**
     * [world] split into tiles of which the company owns only [tiles], given to
     * it: it builds only there until it buys more. A tile bought grows towns
     * drawn from [townSeed] (a blank map), or none with `null`. Free, and once:
     * again, it would forget the tiles bought. The caller makes the passengers'
     * plan and the ridership from the land anew, as GameCore does after it.
     *
     * Refused, in this order, with [GameError.MapExpansionEnabled] when it is on
     * already or the map was opened whole ([MapGrowthEngine.openWholeMap]; a save
     * that says both is not read, decision 2183);
     * [GameError.InvalidRidersStep] for a step out of range;
     * [GameError.InvalidMapTile] for no tile, one listed twice or outside the
     * world, tiles not each beside another, or when something the company built
     * lies outside them.
     */
    fun enableMapExpansion(
        world: MapRulesWorld,
        tiles: List<ZoningTile>,
        townSeed: UInt?,
        ridersStep: Long = MapExpansion.STANDARD_RIDERS_STEP,
    ): GameErrorOutcome<MapRulesWorld> {
        if (world.mapExpansion != null || world.wholeMapOpen) return refused(GameError.MapExpansionEnabled)
        if (ridersStep !in 1L..MapExpansion.MAXIMUM_RIDERS_STEP) return refused(GameError.InvalidRidersStep)
        val expansion = MapExpansion.of(tiles, townSeed = townSeed, ridersStep = ridersStep, granted = tiles.size.toLong())
        if (tiles.isEmpty() || problem(world, expansion) != null) return refused(GameError.InvalidMapTile)
        return GameErrorOutcome.Done(world.copy(mapExpansion = expansion))
    }

    /**
     * [world] with [tile] bought: the company may build there from now on. It
     * pays [MapExpansion.nextPrice], recorded as land that is not written down;
     * free play needs no milestone and keeps no record, but pays. On a blank map
     * the tile grows its towns and their buildings and, with the roads on, each
     * town's first square of roads. The caller makes the passengers' plan and
     * the ridership from the land anew, as GameCore does after it.
     *
     * Refused, in this order, with [GameError.MapExpansionNotEnabled];
     * [GameError.InvalidMapTile] for a tile outside the world;
     * [GameError.MapTileOwned]; [GameError.MapTileNotAdjacent] unless it is
     * beside one owned; [GameError.MapExpansionLocked] for a managed company
     * whose best day has not passed the milestone, unless [passingMilestone]
     * (decision 401: a tile under a real line bought with it);
     * [GameError.InsufficientFunds].
     */
    fun buyMapTile(world: MapRulesWorld, tile: ZoningTile, passingMilestone: Boolean = false): GameErrorOutcome<MapRulesWorld> {
        val expansion = world.mapExpansion ?: return refused(GameError.MapExpansionNotEnabled)
        if (!isOnMap(world, tile)) return refused(GameError.InvalidMapTile)
        if (expansion.owns(tile)) return refused(GameError.MapTileOwned)
        if (MapExpansion.neighbours(tile).none(expansion::owns)) return refused(GameError.MapTileNotAdjacent)
        if (world.accounts.managed && !passingMilestone && expansion.owned.size >= expansion.allowance) {
            return refused(GameError.MapExpansionLocked(expansion.ridersNeeded(expansion.owned.size + 1L)))
        }
        val price = world.ruleModifiers.constructionCost(expansion.nextPrice)
        val economy = when (val spent = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> spent.economy
            is GameEconSpendOutcome.InsufficientFunds -> return refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        val recorded = AssetsEngine.acquireAsset(
            AssetsWorld(economy = economy, accounts = world.accounts, clock = world.clock),
            BuildingSaleAssetKind.MAP_TILE, owner = mapTileNumber(world, tile), cost = price,
        )
        val bought = world.copy(economy = economy, accounts = recorded.accounts, mapExpansion = expansion.owning(tile))
        val seed = expansion.townSeed ?: return GameErrorOutcome.Done(bought)
        return GameErrorOutcome.Done(seededRoads(foundTowns(bought, tile, MapExpansion.townSeed(tile, seed)), tile, seed))
    }

    // endregion

    // region Queries

    /** The rows and columns of tiles the world is split into. */
    fun mapTileRows(world: MapRulesWorld): Long = MapExpansion.rows(world.bounds)

    fun mapTileColumns(world: MapRulesWorld): Long = MapExpansion.columns(world.bounds)

    /** Whether [tile] lies in the world. */
    fun isOnMap(world: MapRulesWorld, tile: ZoningTile): Boolean =
        tile.row in 0L until mapTileRows(world) && tile.column in 0L until mapTileColumns(world)

    /** The ground [tile] covers, cut at the world's edge. */
    fun mapArea(world: MapRulesWorld, tile: ZoningTile): DistanceDemandTileArea {
        fun edge(index: Long): Long = Math.multiplyExact(index, MapExpansion.TILE_LENGTH)
        return DistanceDemandTileArea(
            minX = edge(tile.column),
            minY = edge(tile.row),
            maxX = minOf(world.bounds.width, edge(Math.addExact(tile.column, 1L))),
            maxY = minOf(world.bounds.height, edge(Math.addExact(tile.row, 1L))),
        )
    }

    /**
     * Whether the company may build at [point]: in a tile it owns, or anywhere while the map is not bought. Not whether it is in
     * the world.
     */
    fun ownsGround(world: MapRulesWorld, point: CatalogPlanPoint): Boolean = world.mapExpansion?.owns(MapExpansion.tile(point)) ?: true

    /** Whether [tile] is owned: every tile in the world is, while the map is not bought. */
    fun ownsMapTile(world: MapRulesWorld, tile: ZoningTile): Boolean = isOnMap(world, tile) && world.mapExpansion?.owns(tile) ?: true

    /** The tiles the company could buy next: beside one it owns, not owned, in the world; by row and then column. */
    fun mapTilesForSale(world: MapRulesWorld): List<ZoningTile> {
        val expansion = world.mapExpansion ?: return emptyList()
        return expansion.owned.flatMap(MapExpansion::neighbours)
            .filterTo(HashSet()) { isOnMap(world, it) && !expansion.owns(it) }
            .sortedWith(MapExpansion.tileOrder)
    }

    /** What buying [tile] would cost and change, or `null` for one not for sale ([mapTilesForSale]). Free play needs no riders. */
    fun mapTileQuote(world: MapRulesWorld, tile: ZoningTile): MapTileQuote? {
        val expansion = world.mapExpansion ?: return null
        if (tile !in mapTilesForSale(world)) return null
        val after = expansion.owning(tile)
        return MapTileQuote(
            tile = tile,
            price = world.ruleModifiers.constructionCost(expansion.nextPrice),
            ridersNeeded = if (world.accounts.managed) expansion.ridersNeeded(expansion.owned.size + 1L) else 0L,
            bestDayRiders = expansion.bestDayRiders,
            outsideConnectionsLost = world.stations
                .filter { isOutsideConnection(world, it, expansion) && !isOutsideConnection(world, it, after) }
                .map { it.id },
        )
    }

    /**
     * The first tile the company does not own that [points], a line from each to
     * the next, pass over; `null` when they keep to its tiles (or the map is not
     * bought), by [expansion]'s tiles when given. A line that only grazes a
     * tile's last unit counts.
     */
    fun firstTileNotOwned(world: MapRulesWorld, points: List<CatalogPlanPoint>, expansion: MapExpansion? = null): ZoningTile? {
        val tiles = expansion ?: world.mapExpansion ?: return null
        points.map(MapExpansion::tile).firstOrNull { !tiles.owns(it) }?.let { return it }
        for ((a, b) in points.zipWithNext()) {
            val low = MapExpansion.tile(CatalogPlanPoint(minOf(a.x, b.x), minOf(a.y, b.y)))
            val high = MapExpansion.tile(CatalogPlanPoint(maxOf(a.x, b.x), maxOf(a.y, b.y)))
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    val tile = ZoningTile(row, column)
                    if (tiles.owns(tile)) continue
                    val area = mapArea(world, tile)
                    if (segmentTouches(a, b, area.minX, area.minY, area.maxX - 1L, area.maxY - 1L)) return tile
                }
            }
        }
        return null
    }

    /**
     * The first tile the company does not own that the rectangle [minX] until
     * [maxX] by [minY] until [maxY] covers part of, by row and then column;
     * `null` when it keeps to its tiles (or the map is not bought).
     */
    fun firstTileNotOwned(world: MapRulesWorld, minX: Long, minY: Long, maxX: Long, maxY: Long): ZoningTile? {
        val expansion = world.mapExpansion ?: return null
        if (minX >= maxX || minY >= maxY) return null
        val low = MapExpansion.tile(CatalogPlanPoint(minX, minY))
        val high = MapExpansion.tile(CatalogPlanPoint(maxX - 1L, maxY - 1L))
        for (row in low.row..high.row) {
            for (column in low.column..high.column) {
                val tile = ZoningTile(row, column)
                if (!expansion.owns(tile)) return tile
            }
        }
        return null
    }

    /** The first tile the company does not own that the cells [rows] × [columns] of the land lie in part of, or `null`. */
    fun firstTileNotOwned(world: MapRulesWorld, rows: LongRange, columns: LongRange): ZoningTile? {
        fun edge(cell: Long): Long = Math.multiplyExact(cell, LandBlocksEngine.CELL_LENGTH)
        return firstTileNotOwned(
            world, edge(columns.first), edge(rows.first), edge(Math.addExact(columns.last, 1L)), edge(Math.addExact(rows.last, 1L)),
        )
    }

    /**
     * Whether the straight line from [a] to [b] meets the rectangle [minX] to
     * [maxX] by [minY] to [maxY], edges included: their boxes overlap, and the
     * rectangle's corners are not all on one side of the line. Exact.
     */
    fun segmentTouches(a: CatalogPlanPoint, b: CatalogPlanPoint, minX: Long, minY: Long, maxX: Long, maxY: Long): Boolean {
        if (maxOf(a.x, b.x) < minX || minOf(a.x, b.x) > maxX || maxOf(a.y, b.y) < minY || minOf(a.y, b.y) > maxY) return false
        val line = WorldCoordPlanPoints.vector(b, from = a)
        fun side(x: Long, y: Long): Long = line.cross(WorldCoordPlanPoints.vector(CatalogPlanPoint(x, y), from = a))
        val sides = listOf(side(minX, minY), side(maxX, minY), side(minX, maxY), side(maxX, maxY))
        return !(sides.all { it > 0L } || sides.all { it < 0L })
    }

    /** The tile's number for its asset record: row by row from the north west. */
    fun mapTileNumber(world: MapRulesWorld, tile: ZoningTile): Long =
        Math.addExact(Math.multiplyExact(tile.row, mapTileColumns(world)), tile.column)

    private fun isOutsideConnection(world: MapRulesWorld, station: DistanceDemandStation, expansion: MapExpansion): Boolean =
        DistanceDemandEngine.isOutsideConnectionSite(
            station.point, world.outsideConnections, world.bounds,
            DistanceDemandMapExpansion(
                expansion.owned.mapTo(HashSet()) { DistanceDemandTile(Math.toIntExact(it.row), Math.toIntExact(it.column)) },
            ),
        )

    // endregion

    // region Recording

    /** [world] with [day]'s riders kept as the best day, if it is, once the day is settled. */
    fun recordBestDay(world: MapRulesWorld, day: Long): MapRulesWorld {
        val expansion = world.mapExpansion ?: return world
        val riders = world.days.firstOrNull { it.day == day }?.fareTrips ?: 0L
        return if (riders > expansion.bestDayRiders) world.copy(mapExpansion = expansion.withBestDay(riders)) else world
    }

    /**
     * Grows [tile]'s towns, drawn from [seed] as a new game's map draws them and
     * laid in the tile, with their buildings: not on a cell with land already,
     * one the company's buildings claim, water or a steep slope. What is read in
     * is not growth: the city's mix keeps it.
     */
    private fun foundTowns(world: MapRulesWorld, tile: ZoningTile, seed: UInt): MapRulesWorld {
        val cells = MapExpansion.TILE_LENGTH / LandBlocksEngine.CELL_LENGTH
        val cellRows = LandBlocksEngine.rows(world.bounds)
        val cellColumns = LandBlocksEngine.columns(world.bounds)
        val company = LandValWorld(
            bounds = world.bounds, placedBuildings = world.placedBuildings, cityFootprints = world.cityFootprints,
            areaBuyOut = world.areaBuyOut,
        )
        val fresh = ArrayList<LandBlockCell>()
        val buildings = ArrayList<CityBuilding>()
        var nextBuilding = world.buildings.nextID
        for (cell in LandEngine.towns(seed, CatalogWorldBounds.STANDARD).cells) {
            val row = cell.row + tile.row * cells
            val column = cell.column + tile.column * cells
            if (row >= cellRows || column >= cellColumns || world.land.cell(row, column) != null ||
                world.terrain.isWater(row, column) || world.terrain.isSteep(row, column)
            ) {
                continue
            }
            val placed = LandBlockCell(row, column, cell.use, cell.residents, cell.jobs)
            val square = CompanyBuildingsEngine.cityBuildingSide(company, cityCell(placed))
            if (CompanyBuildingsEngine.isClaimedByPlacedBuilding(company, row.toInt(), column.toInt(), square)) continue
            if (world.cityBuildings) {
                val id = nextBuilding ?: break
                buildings.add(CityBuilding.fitting(LandEngine.buildingCell(placed), id))
                nextBuilding = if (id == Long.MAX_VALUE) null else id + 1L
            }
            fresh.add(placed)
        }
        return world.copy(
            buildings = if (buildings.isEmpty()) world.buildings else CityBuildings.of(world.buildings.all + buildings),
            cityDemand = CityDemandEngine.keepCityMix(world.cityDemand, fresh.map(::cityCell), world.land.totals.residents),
            land = CityLand(LandBlocksEngine.merge(world.land.cells, fresh)),
        )
    }

    /** Decision 400's sequel: [tile]'s towns' first roads, as a new game's towns get, with the roads on. */
    private fun seededRoads(world: MapRulesWorld, tile: ZoningTile, seed: UInt): MapRulesWorld {
        val grid = world.roads ?: return world
        val seen = RoadGridWorld(bounds = world.bounds, roads = grid, terrain = world.terrain, land = world.land)
        return world.copy(roads = RoadGridEngine.seedRoads(seen, RoadGridEngine.townCentres(tile, seed), grid))
    }

    private fun cityCell(cell: LandBlockCell): CityLandCell =
        CityLandCell(cell.row.toInt(), cell.column.toInt(), LandEngine.cityUse(cell.use), cell.residents, cell.jobs)

    // endregion

    /**
     * Why [expansion] ([world]'s own by default) does not fit the world, or
     * `null`: its tiles in the world, listed once each in order, joined to each
     * other; everything the company built on them; its best day not below zero.
     */
    fun problem(world: MapRulesWorld, expansion: MapExpansion? = null): String? {
        val tiles = expansion ?: world.mapExpansion ?: return null
        val owned = tiles.owned
        val unordered = owned.zipWithNext().any { (a, b) -> MapExpansion.tileOrder.compare(a, b) >= 0 }
        if (owned.isEmpty() || !owned.all { isOnMap(world, it) } || unordered) {
            return "The tiles of the map owned must be in the world, listed once each, by row and then column."
        }
        val reached = hashSetOf(owned[0])
        val frontier = arrayListOf(owned[0])
        while (frontier.isNotEmpty()) {
            for (next in MapExpansion.neighbours(frontier.removeAt(frontier.size - 1))) {
                if (tiles.owns(next) && reached.add(next)) frontier.add(next)
            }
        }
        if (reached.size != owned.size) return "The tiles of the map owned must each be beside another."
        if (tiles.bestDayRiders < 0L) return "The best day's riders must not be below zero."
        if (tiles.ridersStep !in 1L..MapExpansion.MAXIMUM_RIDERS_STEP) {
            return "The riders each tile needs must be from 1 to ${MapExpansion.MAXIMUM_RIDERS_STEP}."
        }
        if (tiles.granted !in 1L..owned.size) return "The tiles the company was given must be from 1 to those it owns."
        fun owns(point: CatalogPlanPoint): Boolean = tiles.owns(MapExpansion.tile(point))
        // A curve's control points may lie beyond the tiles its centre line keeps to.
        if (!world.stations.all { owns(it.point) } || !world.trackNodes.all(::owns) ||
            !world.trackLines.all { line -> line != null && firstTileNotOwned(world, line, tiles) == null }
        ) {
            return "The company's railway stands on a tile of the map it does not own."
        }
        val corners = world.placedBuildings.flatMap { building ->
            listOf(building.minX, building.maxX - 1L).flatMap { x ->
                listOf(building.minY, building.maxY - 1L).map { y -> CatalogPlanPoint(x, y) }
            }
        }
        if (!corners.all(::owns)) return "One of the company's buildings stands on a tile of the map it does not own."
        if (!world.zones.cells.all { tiles.owns(MapExpansion.tileOfCell(it.row, it.column)) }) {
            return "A zone lies on a tile of the map the company does not own."
        }
        return null
    }

    private fun refused(error: GameError): GameErrorOutcome.Refused = GameErrorOutcome.Refused(error)
}
