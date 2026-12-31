package io.github.a91453.railwaygame

/*
 * Decision 2174 (iOS decisions 969 and 992): the map grows, a 1:1 port of
 * GameCore's `World/MapGrowth.swift`. A world laid over a real place reaches
 * farther to the south and the east than it did, so a game begun on a city's
 * map goes on when the map takes in the next city. The world keeps its
 * north-west corner, which everything in it is measured from, so nothing in it
 * moves or is numbered again but the tiles' asset records, numbered row by
 * row. Where it lies on the Earth stays too: the world remembers which part of
 * it the anchor is the middle of ([MapRulesWorld.geoAnchorBounds]).
 *
 * The blocks of land the old east and south edges cut were read in part: they
 * are to be read again, whole.
 *
 * Pure values: a world goes in and a new one comes out. GameCore stays the
 * only authority of a game; nothing in the app reads this yet. Change iOS
 * first: the tests read the Swift source.
 */
internal object MapGrowthEngine {
    // region Commands

    /**
     * [world] grown to [larger], its north-west corner where it was. The first
     * time only, the part it was becomes the anchor's; [larger] the size it has
     * changes nothing. Free.
     *
     * The blocks of land the old east and south edges cut are no longer read,
     * and their water and steep slopes are forgotten until they are read again;
     * a world whose land is whole has none beyond its old edges, as before.
     * Tiles owned stay owned. The caller makes the passengers' plan and the
     * ridership from the land anew, as GameCore does after it.
     *
     * Refused with [GameError.InvalidMapSize] when [larger] is narrower or
     * shorter than the world.
     */
    fun growMap(world: MapRulesWorld, larger: CatalogWorldBounds): GameErrorOutcome<MapRulesWorld> {
        val old = world.bounds
        if (larger.width < old.width || larger.height < old.height) {
            return GameErrorOutcome.Refused(GameError.InvalidMapSize(larger.width, larger.height))
        }
        if (larger == old) return GameErrorOutcome.Done(world)
        val cut = blocksCut(old, larger)
        val read = world.landBlocks
        val rereads = read != null && cut.isNotEmpty()
        return GameErrorOutcome.Done(
            world.copy(
                bounds = larger,
                geoAnchorBounds = if (world.geoAnchor != null && world.geoAnchorBounds == null) old else world.geoAnchorBounds,
                accounts = renumbered(world.accounts, MapExpansion.columns(old), MapExpansion.columns(larger)),
                landBlocks = if (rereads) read.filterNot { it in cut } else read,
                terrain = if (rereads) forget(world.terrain, cut) else world.terrain,
                roads = world.roads?.let { it.copy(readBlocks = it.readBlocks - cut) },
            ),
        )
    }

    /**
     * Decision 992: [world]'s map opened whole at the player's choice. Refused
     * with [GameError.MapExpansionEnabled] on a map bought tile by tile, whose
     * land is not all open.
     */
    fun openWholeMap(world: MapRulesWorld): GameErrorOutcome<MapRulesWorld> =
        if (world.mapExpansion != null) {
            GameErrorOutcome.Refused(GameError.MapExpansionEnabled)
        } else {
            GameErrorOutcome.Done(world.copy(wholeMapOpen = true))
        }

    /** A tile's record is numbered by the tiles in a row: those of [accounts] from [oldColumns] a row to [columns]. */
    private fun renumbered(accounts: AssetsAccounts, oldColumns: Long, columns: Long): AssetsAccounts {
        if (columns == oldColumns || accounts.assets.none { it.kind == BuildingSaleAssetKind.MAP_TILE }) return accounts
        return accounts.copy(
            assets = accounts.assets.map { record ->
                if (record.kind != BuildingSaleAssetKind.MAP_TILE) return@map record
                val row = Math.multiplyExact(record.owner / oldColumns, columns)
                record.copy(owner = Math.addExact(row, record.owner % oldColumns))
            },
        )
    }

    // endregion

    // region Queries

    /**
     * The blocks of land a world of [old] bounds held in part and one of
     * [larger] bounds holds more of: those its east edge cut, where the world
     * grew wider, and its south edge, where it grew longer.
     */
    fun blocksCut(old: CatalogWorldBounds, larger: CatalogWorldBounds): Set<LandBlock> {
        val side = LandBlocksEngine.BLOCK_LENGTH
        val rows = LandBlocksEngine.blockRows(old)
        val columns = LandBlocksEngine.blockColumns(old)
        val cut = HashSet<LandBlock>()
        if (larger.width > old.width && old.width % side != 0L) {
            for (row in 0L until rows) cut.add(LandBlock(row, columns - 1L))
        }
        if (larger.height > old.height && old.height % side != 0L) {
            for (column in 0L until columns) cut.add(LandBlock(rows - 1L, column))
        }
        return cut
    }

    /** [terrain] without the water and the steep slopes in [blocks], which are to be read again (`Terrain.forget(in:)`). */
    fun forget(terrain: LandBlockTerrain, blocks: Set<LandBlock>): LandBlockTerrain =
        if (blocks.isEmpty()) terrain else LandBlockTerrain(outside(terrain.water, blocks), outside(terrain.steep, blocks))

    /** The parts of [runs] outside [blocks]. */
    private fun outside(runs: List<LandBlockTerrainRun>, blocks: Set<LandBlock>): List<LandBlockTerrainRun> {
        val side = LandBlocksEngine.BLOCK_CELLS
        val kept = ArrayList<LandBlockTerrainRun>(runs.size)
        for (run in runs) {
            var column = run.column
            while (column < run.end) {
                val stop = minOf(run.end, (column / side + 1L) * side)
                if (LandBlock.ofCell(run.row, column) !in blocks) {
                    val last = kept.lastOrNull()
                    if (last != null && last.row == run.row && last.end == column) {
                        kept[kept.size - 1] = last.copy(count = stop - last.column)
                    } else {
                        kept.add(LandBlockTerrainRun(run.row, column, stop - column))
                    }
                }
                column = stop
            }
        }
        return kept
    }

    // endregion

    /**
     * Why the part of [world] its anchor is the middle of breaks a rule, or
     * `null`: only a world with an anchor has one, it lies in the world, and it
     * is not the whole world (which `null` says).
     */
    fun problem(world: MapRulesWorld): String? {
        if (world.wholeMapOpen && world.mapExpansion != null) return "A map opened whole is not bought tile by tile."
        val part = world.geoAnchorBounds ?: return null
        if (world.geoAnchor == null) return "Only a map laid over the Earth says which part of it its anchor is the middle of."
        if (part.width > world.bounds.width || part.height > world.bounds.height || part == world.bounds) {
            return "The part of the world its anchor is the middle of must lie in the world, and not be the whole of it."
        }
        return null
    }
}
