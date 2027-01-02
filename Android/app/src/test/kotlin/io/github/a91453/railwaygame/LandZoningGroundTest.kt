package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2144: [GroundEngine], [LandBlocksEngine], [LandLocationEngine] and
 * [ZoningEngine] against GameCore's `Ground.swift`, `LandBlocks.swift`,
 * `LandLocation.swift` and `Zoning.swift`. The rules of their Swift tests with
 * the same numbers, the committed saves read and written back, the constants
 * and texts of the Swift sources, and digests of what the unmodified GameCore,
 * compiled with Swift 6.4.3, answered to the same drawn commands.
 */
class LandZoningGroundTest {
    // region Helpers

    /** 64 by 64 cells, 4 by 4 blocks of land. */
    private val bounds = CatalogWorldBounds(262_144, 262_144)

    /** 32 by 24 cells. */
    private val small = CatalogWorldBounds(131_072, 98_304)

    /** An island's: 512 by 384 blocks. */
    private val large = CatalogWorldBounds(1L shl 25, 3L shl 23)

    private val invalidGround = LandBlockOutcome.Refused(LandBlockError.InvalidGround)
    private val invalidLand = LandBlockOutcome.Refused(LandBlockError.InvalidLand)
    private val invalidTerrain = LandBlockOutcome.Refused(LandBlockError.InvalidTerrain)
    private val invalidZoneArea = LandBlockOutcome.Refused(LandBlockError.InvalidZoneArea)

    private fun <T> done(outcome: LandBlockOutcome<T>): T = (outcome as LandBlockOutcome.Done).value

    private fun at(x: Long, y: Long) = CatalogPlanPoint(x, y)

    private fun ground(row: Long, column: Long, height: (Int, Int) -> Int): GroundBlock =
        GroundBlock.of(LandBlock(row, column), (0 until 17).flatMap { r -> (0 until 17).map { c -> height(r, c).toShort() } })!!

    private fun mapped(vararg blocks: GroundBlock): Ground = done(GroundEngine.setGround(Ground.FLAT, bounds, hasTrack = false, blocks.toList()))

    private fun cell(row: Long, column: Long, residents: Long = 100, jobs: Long = 0, use: LandBlockUse = LandBlockUse.RESIDENTIAL) =
        LandBlockCell(row, column, use, residents, jobs)

    private fun swift(name: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$name").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    /** The world of a committed save. */
    private fun world(save: String): JsonValue.Object =
        MiniJson.parseObject(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$save.json").readText())!!.obj("world")!!

    private fun size(world: JsonValue.Object): CatalogWorldBounds = world.obj("bounds")!!.let { CatalogWorldBounds(it.long("width")!!, it.long("height")!!) }

    // endregion

    // region The Swift files

    /** Each file without its comments and spaces. Red: bring the change over to Kotlin, work the digests out again, then update the lock. */
    @Test
    fun theSwiftFilesAreTheOnesPorted() {
        val locks = mapOf(
            "Ground" to "f0ade3fbb60c3b44cc7f36229f3c990123ef43c1338a4f1f2f12d9e460920169",
            "LandBlocks" to "795d90689e2e0783fae4bccb9e58a898180b0bf75121a185debee480314acea0",
            "LandLocation" to "567f727d03729e16a8330c8ae29f4e64e1c2b5377cb56f1ba7b861ce8c89e827",
            "Zoning" to "5d98996fdad2fd88b148125bba7e1fe984cb0dce2fd9d87231fb783e22df9f85",
        )
        for ((name, lock) in locks) {
            assertEquals(name, lock, sha256(swift("City/$name.swift").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")))
        }
    }

    /** The numbers, from the files that are not locked too. */
    @Test
    fun theConstantsAreTheSwiftOnes() {
        fun constant(file: String, name: String): Long {
            val match = Regex("""static let $name(?:: \w+)? = ([0-9_]+)(?: << ([0-9]+))?\n""").find(swift(file))
            assertNotNull("$name was not found", match)
            val (value, shift) = match!!.destructured
            return value.replace("_", "").toLong() shl (shift.toIntOrNull() ?: 0)
        }
        assertEquals(constant("City/Land.swift", "cellLength"), LandBlocksEngine.CELL_LENGTH)
        assertEquals(constant("City/Land.swift", "maximumPerCell"), LandBlocksEngine.MAXIMUM_PER_CELL)
        assertEquals(constant("City/LandBlocks.swift", "blockCells"), LandBlocksEngine.BLOCK_CELLS)
        assertEquals(constant("Geometry/WorldCoordinate.swift", "unitsPerMetre"), LandBlocksEngine.UNITS_PER_METRE)
        assertEquals(constant("Geometry/WorldCoordinate.swift", "limit"), LandBlocksEngine.COORDINATE_LIMIT)
        assertEquals(constant("World/WorldBounds.swift", "maximumSide"), CatalogWorldBounds.MAXIMUM_SIDE)
        assertEquals(constant("City/LandLocation.swift", "squareCells"), LandLocations.SQUARE_CELLS)
        assertEquals(constant("City/LandLocation.swift", "lowest"), LandLocations.LOWEST)
        assertEquals(constant("City/LandLocation.swift", "highest"), LandLocations.HIGHEST)
        assertEquals(constant("City/Zoning.swift", "maximumSide"), Zoning.MAXIMUM_SIDE)
        assertEquals(constant("City/LandDemand.swift", "newCellResidents"), Zoning.NEW_CELL_RESIDENTS)
        assertEquals(65_536L, LandBlocksEngine.BLOCK_LENGTH)
        assertEquals(17, GroundBlock.SIDE)
    }

    @Test
    fun theUsesAndZonesAreTheSwiftOnesInOrder() {
        fun cases(file: String, type: String): List<String> =
            Regex("""\n    case (\w+)""").findAll(swift(file).substringAfter("enum $type:").substringBefore("\n}")).map { it.groupValues[1] }.toList()
        assertEquals(cases("City/Land.swift", "LandUse"), LandBlockUse.entries.map { it.rawValue })
        assertEquals(cases("City/Zoning.swift", "Zone"), ZoningZone.entries.map { it.rawValue })
    }

    @Test
    fun theEnginesAreWholeNumbersAndPlainKotlin() {
        for (name in listOf("GroundEngine", "LandBlocksEngine", "LandLocationEngine", "ZoningEngine")) {
            val code = StringsAndWiringTestSources.source("$name.kt").replace(Regex("(?s)/\\*.*?\\*/"), " ").replace(Regex("//.*"), " ")
            assertTrue(name, code.contains("object $name"))
            assertEquals(name, emptyList<String>(), Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList())
            assertFalse(name, code.contains("\nimport "))
        }
    }

    // endregion

    // region The ground (iOS `GroundTests`)

    @Test
    fun aWorldWithoutGroundIsFlat() {
        assertTrue(Ground.FLAT.isEmpty)
        assertEquals(0L, GroundEngine.height(Ground.FLAT, bounds, at(0, 0)))
        assertEquals(0L, GroundEngine.height(Ground.FLAT, bounds, at(200_000, 100_000)))
        assertNull("outside the world", GroundEngine.height(Ground.FLAT, bounds, at(262_144, 0)))
        assertNull(GroundEngine.height(Ground.FLAT, bounds, at(-1, 0)))
        assertEquals(emptyList<LandBlock>(), GroundEngine.missingBlocks(Ground.FLAT, bounds, listOf(at(0, 0))))
    }

    /** Corner (r, c) is 10 r + c metres: a plane, which the blend gives exactly, (10 y + x) / 64 world units. */
    @Test
    fun theHeightBlendsTheCellsFourCorners() {
        val ground = mapped(ground(0, 0) { r, c -> 10 * r + c })
        fun height(x: Long, y: Long) = GroundEngine.height(ground, bounds, at(x, y))
        assertEquals(0L, height(0, 0))
        assertEquals("a corner of 1 m", 64L, height(4_096, 0))
        assertEquals(640L, height(0, 4_096))
        assertEquals(192L, height(2_048, 1_024))
        assertEquals(10_624L, height(65_535, 61_440))
        assertEquals("31 / 64 rounds down", 0L, height(31, 0))
        assertEquals("a half rounds up", 1L, height(32, 0))
        assertNull("not read", height(65_536, 0))
        assertNull(height(0, 65_536))
        // One high corner in a flat cell: the middle has a quarter of it.
        val peak = mapped(ground(1, 2) { r, c -> if (r == 1 && c == 1) 64 else 0 })
        assertEquals(1_024L, peak.height(at(131_072 + 2_048, 65_536 + 2_048)))
        assertEquals(4_096L, peak.height(at(131_072 + 4_096, 65_536 + 4_096)))
        assertEquals("64 m by 9 / 16", 2_304L, peak.height(at(131_072 + 3_072, 65_536 + 3_072)))
        assertEquals(0L, peak.height(at(131_072 + 8_192, 65_536 + 8_192)))
        // −32 / 64 is −0.5, 0; −33 / 64 is −1.
        val sunk = mapped(ground(0, 0) { r, c -> if (r == 0 && c == 0) -1 else 0 })
        assertEquals(0L, sunk.height(at(4_064, 0)))
        assertEquals(-1L, sunk.height(at(4_063, 0)))
        assertEquals(-64L, sunk.height(at(0, 0)))
    }

    @Test
    fun aBlockHoldsItsOwnEdges() {
        val one = mapped(ground(0, 1) { _, _ -> 5 })
        assertEquals(320L, one.height(at(65_536, 0)))
        assertEquals(320L, one.height(at(131_071, 65_535)))
        assertNull(one.height(at(65_535, 0)))
        val more = done(GroundEngine.setGround(one, bounds, hasTrack = true, listOf(ground(3, 3) { _, _ -> 3_000 }, ground(0, 0) { _, _ -> 0 })))
        assertEquals(0L, more.height(at(65_535, 0)))
        assertEquals(192_000L, more.height(at(262_143, 262_143)))
        assertEquals(listOf(LandBlock(0, 0), LandBlock(0, 1), LandBlock(3, 3)), more.sortedBlocks.map { it.block })
        assertEquals("the ground given is unchanged", 1, one.blocks.size)
        assertEquals(listOf(LandBlock(0, 2), LandBlock(1, 0)), GroundEngine.missingBlocks(more, bounds, listOf(at(3, 65_536), at(131_072, 9), at(131_080, 9), at(0, 0), at(-1, 0))))
    }

    @Test
    fun badGroundIsRefused() {
        val before = mapped(ground(0, 0) { _, _ -> 1 })
        val one = { row: Long, column: Long -> ground(row, column) { _, _ -> 1 } }
        for (bad in listOf(emptyList(), listOf(one(4, 0)), listOf(one(0, 4)), listOf(one(-1, 0)), listOf(one(1, 1), one(1, 1)), listOf(one(1, 1), one(0, 0)))) {
            assertEquals(invalidGround, GroundEngine.setGround(before, bounds, hasTrack = false, bad))
        }
        assertEquals("track on a flat world", invalidGround, GroundEngine.setGround(Ground.FLAT, bounds, hasTrack = true, listOf(one(0, 0))))
        assertEquals(invalidGround, GroundEngine.mapGround(Ground.FLAT, hasTrack = true))
        val empty = done(GroundEngine.mapGround(Ground.FLAT, hasTrack = false))
        assertTrue(empty.isMapped && empty.isEmpty)
        assertNotEquals(Ground.FLAT, empty)
        assertNull("unknown until read", GroundEngine.height(empty, bounds, at(0, 0)))
        assertEquals(invalidGround, GroundEngine.mapGround(empty, hasTrack = false))
        assertNull(GroundBlock.of(LandBlock(0, 0), List(256) { 0 }))
        assertNull(GroundBlock.of(LandBlock(0, 0), List(290) { 0 }))
    }

    // endregion

    // region Land by blocks (iOS `LandBlocksTests`)

    @Test
    fun theBlocksWithinAReachAreThoseAnyPartOfWhichIsCloser() {
        assertEquals(LandBlock(0, 1), LandBlock.ofCell(15, 16))
        assertEquals(384L to 512L, LandBlocksEngine.blockRows(large) to LandBlocksEngine.blockColumns(large))
        assertEquals("the last reaches past the edge", 2L, LandBlocksEngine.blockColumns(CatalogWorldBounds(65_537, 65_536)))
        val length = LandBlocksEngine.BLOCK_LENGTH
        val middle = at(100 * length + length / 2, 50 * length + length / 2)
        assertEquals(listOf(LandBlock(50, 100)), LandBlocksEngine.blocks(length / 2, middle, large))
        assertEquals(3, LandBlocksEngine.blocks(length / 2 + 1, middle, large).size)
        assertEquals(
            listOf(LandBlock(49, 100), LandBlock(50, 99), LandBlock(50, 100), LandBlock(50, 101), LandBlock(51, 100)),
            LandBlocksEngine.blocks(length / 2 + 2, middle, large),
        )
        assertEquals(22, LandBlocksEngine.blocks(128_000, at(20_000_000, 18_000_000), large).size)
        assertEquals(listOf(LandBlock(0, 0)), LandBlocksEngine.blocks(10, at(0, 0), large))
        assertEquals(emptyList<LandBlock>(), LandBlocksEngine.blocks(0, middle, large))
    }

    @Test
    fun readingBlocksInAddsTheirCellsAndBuildings() {
        val start = LandBlocksEngine.setLandOnDemand(LandBlockWorld(large, cells = listOf(cell(9, 9)), cityBuildings = true, nextBuilding = 2))
        assertEquals(LandBlockWorld(large, blocks = emptyList(), cityBuildings = true, nextBuilding = 1), start)
        val blocks = listOf(LandBlock(2, 2))
        val first = done(LandBlocksEngine.expandLand(start, blocks, listOf(cell(40, 41, residents = 50), cell(40, 40, residents = 200))))
        assertEquals(blocks, first.world.blocks)
        assertEquals("by row and then column", listOf(200L, 50L), first.world.cells.map { it.residents })
        assertEquals(listOf(1L, 2L), first.buildings.map { it.id })
        assertEquals(0L, first.residentsBefore)
        // The land grew at (3, 3) before its block was read: it keeps what it has, and stays dry.
        val grown = first.world.copy(cells = LandBlocksEngine.merge(first.world.cells, listOf(cell(3, 3, residents = 7))), nextBuilding = 4)
        val second = done(
            LandBlocksEngine.expandLand(
                grown, listOf(LandBlock(0, 0)), listOf(cell(3, 3, residents = 900), cell(15, 15, residents = 9), cell(15, 14)),
                steep = listOf(LandBlockPosition(3, 3)), isClaimed = { it.column == 14L },
            ),
        )
        assertEquals(listOf(7L, 9L, 200L, 50L), second.world.cells.map { it.residents })
        assertEquals(listOf(LandBlockBuilding(4, cell(15, 15, residents = 9))), second.buildings)
        assertEquals(257L, second.residentsBefore)
        assertEquals(listOf(LandBlock(0, 0), LandBlock(2, 2)), second.world.blocks)
        assertTrue("land may stand on a slope", second.world.terrain.isSteep(3, 3))
        val wet = done(LandBlocksEngine.expandLand(grown, listOf(LandBlock(0, 0)), emptyList(), water = listOf(LandBlockPosition(3, 3), LandBlockPosition(3, 4))))
        assertEquals(listOf(LandBlockTerrainRun(3, 4, 1)), wet.world.terrain.water)
        // The last number is given, and nothing is built after it.
        val last = done(LandBlocksEngine.expandLand(start.copy(nextBuilding = Long.MAX_VALUE), listOf(LandBlock(0, 0)), listOf(cell(1, 1), cell(2, 2))))
        assertEquals(listOf(cell(1, 1)), last.fresh)
        assertNull(last.world.nextBuilding)
    }

    @Test
    fun badBlocksAndCellsAreRefused() {
        val world = done(LandBlocksEngine.expandLand(LandBlockWorld(large, blocks = emptyList()), listOf(LandBlock(2, 2)), listOf(cell(40, 40)))).world
        fun expand(blocks: List<LandBlock>, vararg cells: LandBlockCell) = LandBlocksEngine.expandLand(world, blocks, cells.toList())
        val one = listOf(LandBlock(1, 1))
        for (bad in listOf(listOf(LandBlock(384, 0)), listOf(LandBlock(0, 512)), listOf(LandBlock(-1, 0)), one + one, listOf(LandBlock(2, 2)))) {
            assertEquals("$bad", invalidLand, expand(bad))
        }
        for (bad in listOf(cell(0, 0), cell(20, 20, residents = 0), cell(20, 20, residents = -1), cell(20, 20, residents = 100_001), cell(20, 20, use = LandBlockUse.PARK))) {
            assertEquals("$bad", invalidLand, expand(one, bad))
        }
        assertEquals("a cell twice", invalidLand, expand(one, cell(20, 20), cell(20, 20)))
        assertEquals("coverage", invalidLand, expand(one, cell(20, 20).copy(coverage = 101)))
        assertEquals("whole land", invalidLand, LandBlocksEngine.expandLand(LandBlockWorld(large), one, emptyList()))
        // 16 cells across and 20 down: block row 1 holds rows 16 to 31.
        val ragged = LandBlockWorld(CatalogWorldBounds(16 * 4_096, 20 * 4_096), blocks = emptyList())
        fun edge(row: Long, cells: List<LandBlockCell> = emptyList(), water: LandBlockPosition? = null, steep: LandBlockPosition? = null) =
            LandBlocksEngine.expandLand(ragged, listOf(LandBlock(row, 0)), cells, listOfNotNull(water), listOfNotNull(steep))
        assertEquals(invalidLand, edge(1, listOf(cell(25, 0))))
        assertEquals(invalidTerrain, edge(1, water = LandBlockPosition(25, 0)))
        assertEquals(invalidTerrain, edge(1, steep = LandBlockPosition(25, 0)))
        assertEquals("−1 ÷ 16 is 0", invalidTerrain, edge(0, water = LandBlockPosition(-1, 3)))
        assertEquals(invalidTerrain, edge(0, steep = LandBlockPosition(2, -4)))
        assertEquals("water under land", invalidTerrain, edge(0, listOf(cell(1, 1)), water = LandBlockPosition(1, 1)))
        assertEquals("a slope on water", invalidTerrain, edge(0, water = LandBlockPosition(1, 1), steep = LandBlockPosition(1, 1)))
        done(edge(1, listOf(cell(19, 0)), water = LandBlockPosition(18, 0)))
    }

    @Test
    fun theBlocksSaveAsRuns() {
        val blocks = listOf(LandBlock(3, 4), LandBlock(3, 5), LandBlock(3, 7), LandBlock(4, 0))
        val runs = listOf(LandBlockRun(3, 4, 2), LandBlockRun(3, 7, 1), LandBlockRun(4, 0, 1))
        assertEquals(runs, LandBlockRun.runs(blocks))
        assertEquals(blocks, LandBlockRun.blocks(runs))
        assertEquals("a whole row", 512, LandBlockRun.blocks(listOf(LandBlockRun(0, 0, 512)))!!.size)
        for (bad in listOf(LandBlockRun(0, 0, 0), LandBlockRun(0, 0, 513), LandBlockRun(0, -1, 1), LandBlockRun(0, Long.MAX_VALUE, 1))) {
            assertNull("$bad", LandBlockRun.blocks(listOf(bad)))
        }
        val rows = List(385) { LandBlockRun(it.toLong(), 0, 512) }
        assertFalse(LandBlockRun.holdsAtMost(rows, 512L * 384))
        assertTrue(LandBlockRun.holdsAtMost(rows.dropLast(1), 512L * 384))
        assertFalse("no overflow", LandBlockRun.holdsAtMost(List(3) { LandBlockRun(0, 0, Long.MAX_VALUE) }, Long.MAX_VALUE))
    }

    // endregion

    // region Where land lies (iOS `LandLocationTests`)

    @Test
    fun aSquareKeepsTheFactorItWasGiven() {
        val first = done(LandLocationEngine.setLandLocations(LandLocations.EMPTY, small, listOf(LandLocation(2, 3, 1_800))))
        val both = done(LandLocationEngine.setLandLocations(first, small, listOf(LandLocation(2, 4, 900), LandLocation(2, 3, 900))))
        assertEquals(listOf(LandLocation(2, 3, 1_800), LandLocation(2, 4, 900)), both.all)
        assertEquals(1, first.count)
        assertEquals(1_800L, both.factor(11, 15))
        assertNull(both.factor(11, 11))
        assertNull(both.factor(-1, 0))
        for (bad in listOf(LandLocation(6, 0, 1_000), LandLocation(0, 8, 1_000), LandLocation(-1, 0, 1_000), LandLocation(0, 0, 99), LandLocation(0, 0, 10_001))) {
            assertEquals("$bad", invalidLand, LandLocationEngine.setLandLocations(both, small, listOf(bad)))
        }
        val twice = listOf(LandLocation(0, 0, 1_000), LandLocation(0, 1, 1_000), LandLocation(0, 0, 2_000))
        assertEquals(invalidLand, LandLocationEngine.setLandLocations(both, small, twice))
    }

    // endregion

    // region Zoning (iOS `ZoningTests`)

    @Test
    fun zoningARectangleCountsTheCellsThatChange() {
        var zones = Zoning()
        fun set(zone: ZoningZone?, rows: LongRange, columns: LongRange): Long {
            val change = done(ZoningEngine.setZone(zones, small, zone, rows, columns))
            zones = change.zones
            return change.changed
        }
        assertEquals(6L, set(ZoningZone.COMMERCIAL, 0L..1L, 0L..2L))
        assertEquals("already so", 0L, set(ZoningZone.COMMERCIAL, 0L..1L, 0L..2L))
        assertEquals(2L, set(ZoningZone.OFFICE, 1L..2L, 2L..2L))
        assertEquals(1L, set(null, 0L..0L, 0L..0L))
        assertEquals(0L, set(null, 0L..0L, 0L..0L))
        assertEquals(
            listOf(
                ZoningCell(0, 1, ZoningZone.COMMERCIAL), ZoningCell(0, 2, ZoningZone.COMMERCIAL), ZoningCell(1, 0, ZoningZone.COMMERCIAL),
                ZoningCell(1, 1, ZoningZone.COMMERCIAL), ZoningCell(1, 2, ZoningZone.OFFICE), ZoningCell(2, 2, ZoningZone.OFFICE),
            ),
            zones.cells,
        )
        assertEquals(ZoningZone.OFFICE, zones.zone(1, 2))
        assertNull(zones.zone(0, 0))
        // Cell (0, 1) is water now: it loses its zone, whatever it was.
        val wet = { row: Long, column: Long -> row == 0L && column == 1L }
        val homes = Zoning().setting(ZoningZone.RESIDENTIAL, 0L..0L, 0L..2L).zones.setting(ZoningZone.RESIDENTIAL, 0L..0L, 0L..2L, wet)
        assertEquals(1L to listOf(0L, 2L), homes.changed to homes.zones.cells.map { it.column })
        assertEquals(2L, Zoning().setting(ZoningZone.OFFICE, 0L..0L, 0L..1L).zones.setting(ZoningZone.RESIDENTIAL, 0L..0L, 0L..1L, wet).changed)
    }

    @Test
    fun aRectangleThatMayNotBeZonedIsRefused() {
        fun set(
            rows: LongRange, columns: LongRange, zone: ZoningZone? = ZoningZone.RESERVED, world: CatalogWorldBounds = small,
            terrain: LandBlockTerrain = LandBlockTerrain(), tile: ZoningTile? = null,
        ) = ZoningEngine.setZone(Zoning(), world, zone, rows, columns, terrain) { _, _ -> tile }
        for ((rows, columns) in listOf(-1L..0L to 0L..0L, 0L..0L to -1L..0L, 23L..24L to 0L..0L, 0L..0L to 31L..32L)) {
            assertEquals(invalidZoneArea, set(rows, columns, tile = ZoningTile(0, 0)))
        }
        val wide = CatalogWorldBounds(819_200, 819_200)
        assertEquals(16_384L, done(set(0L..127L, 72L..199L, world = wide)).changed)
        assertEquals(invalidZoneArea, set(0L..128L, 0L..0L, world = wide))
        assertEquals(invalidZoneArea, set(0L..0L, 0L..128L, zone = null, world = wide))
        val terrain = LandBlockTerrain.of(water = listOf(LandBlockPosition(0, 0), LandBlockPosition(0, 1)), steep = listOf(LandBlockPosition(0, 2)))
        assertEquals(LandBlockOutcome.Refused(LandBlockError.MapTileNotOwned(ZoningTile(1, 2))), set(0L..0L, 0L..1L, terrain = terrain, tile = ZoningTile(1, 2)))
        assertEquals(LandBlockOutcome.Refused(LandBlockError.OnWater(0, 0)), set(0L..0L, 0L..2L, terrain = terrain))
        assertEquals(LandBlockOutcome.Refused(LandBlockError.OnSteepSlope(0, 2)), set(0L..0L, 2L..2L, terrain = terrain))
        assertEquals("the rest is zoned", listOf(3L), done(set(0L..0L, 0L..3L, terrain = terrain)).zones.cells.map { it.column })
        assertEquals("clearing asks nothing", 0L, done(set(0L..0L, 0L..1L, zone = null, terrain = terrain)).changed)
        // Where Swift cannot make the range, or traps.
        assertThrows(IllegalArgumentException::class.java) { set(1L..0L, 0L..0L) }
        assertThrows(ArithmeticException::class.java) { Zoning().setting(ZoningZone.OFFICE, 0L..Long.MAX_VALUE, 0L..0L) }
    }

    /** As Swift 6.4.3 printed `Zone.use` and `Zone.newCell`. */
    @Test
    fun eachZoneBuildsItsUse() {
        val expected = listOf(
            "residential residential 4 0", "commercial commercial 1 12", "office office 1 12", "industrial industrial 0 8",
            "civic civic 1 4", "leisure leisure 0 4", "noDevelopment null 0 0", "reserved null 0 0",
        )
        assertEquals(expected, ZoningZone.entries.map { "${it.rawValue} ${it.use?.rawValue} ${it.newCell.residents} ${it.newCell.jobs}" })
        val zones = Zoning(listOf(ZoningCell(0, 0, ZoningZone.NO_DEVELOPMENT), ZoningCell(0, 1, ZoningZone.RESERVED)))
        assertEquals(listOf(false, true, true), (0L..2L).map { ZoningEngine.allowsGrowth(zones, 0, it) })
        assertTrue(ZoningEngine.allowsGrowth(Zoning(), 0, 0))
    }

    // endregion

    // region Saves

    /** The layers of the committed saves lie in their worlds and are written back as they were. */
    @Test
    fun theLayersOfTheSavesAreReadAndWrittenBack() {
        val saves = StringsAndWiringTestSources.repositoryFile("SaveFixtures").listFiles { file -> file.extension == "json" }!!
        val read = mutableMapOf("ground" to 0, "zones" to 0, "landLocations" to 0, "landBlocks" to 0)
        for (file in saves) {
            val text = file.readText()
            if (read.keys.none { "\"$it\"" in text }) continue
            val world = MiniJson.parseObject(text)?.obj("world") ?: continue
            val bounds = world.obj("bounds")?.let { size(world) } ?: continue
            fun check(key: String, body: (JsonValue) -> Pair<JsonValue, String?>) {
                val json = world.members[key] ?: return
                val (written, problem) = body(json)
                assertEquals("${file.name} $key", MultiRegionJson.encode(json), MultiRegionJson.encode(written))
                assertNull("${file.name} $key", problem)
                read[key] = read.getValue(key) + 1
            }
            check("ground") { json -> Ground.fromJson(json).let { it.toJson() to it.problem(bounds) } }
            check("zones") { json -> Zoning.fromJson(json).let { it.toJson() to it.problem(bounds) } }
            check("landLocations") { json -> LandLocations.fromJson(json).let { it.toJson() to it.problem(bounds) } }
            check("landBlocks") { json ->
                val runs = MultiRegionJson.list(json, LandBlockRun::fromJson)
                val blocks = LandBlockRun.blocks(runs)!!
                assertTrue(LandBlockRun.holdsAtMost(runs, LandBlocksEngine.blockRows(bounds) * LandBlocksEngine.blockColumns(bounds)))
                MultiRegionJson.array(LandBlockRun.runs(blocks)) to LandBlocksEngine.problem(blocks, bounds)
            }
        }
        for ((key, least) in mapOf("ground" to 7, "zones" to 7, "landLocations" to 1, "landBlocks" to 6)) {
            assertTrue("$key: ${read[key]}", read.getValue(key) >= least)
        }
    }

    @Test
    fun theSaveOfVersionTwentySevenKeepsItsGround() {
        val world = world("v27-ground-height")
        val ground = Ground.fromJson(world.members.getValue("ground"))
        assertEquals(3, ground.blocks.size)
        // Block (1, 0)'s corner (2, 3) stands 105 m high: 6,720 units.
        assertEquals(6_720L, GroundEngine.height(ground, size(world), at(3 * 4_096, 65_536 + 2 * 4_096)))
        assertNull("block (1, 1) is not read", GroundEngine.height(ground, size(world), at(70_000, 70_000)))
    }

    /** What Swift 6.4.3's `JSONDecoder` made of each: written back, or refused with its text where the four files give one. */
    @Test
    fun jsonIsReadAndRefusedAsSwiftDoes() {
        val zeros = List(289) { 0 }.joinToString(",", "[", "]")
        val max = Long.MAX_VALUE
        fun check(read: (JsonValue) -> MultiRegionEncodable, vararg cases: Pair<String, String>) {
            for ((text, expected) in cases) {
                val json = MultiRegionJson.parse(text.replace("FLAT", zeros))
                val answer = try {
                    MultiRegionJson.encode(read(json)).replace(zeros, "FLAT")
                } catch (refused: MultiRegionDecodingException) {
                    if (expected == "!") "!" else "! ${refused.message}"
                }
                assertEquals(text, expected, answer)
            }
        }
        val outside = "! A ground block lies in the world and has 289 heights."
        val groundOrder = "! Ground lists its blocks in order, none twice."
        check(
            Ground::fromJson,
            """{"blocks":[]}""" to """{"blocks":[]}""",
            "null" to "!",
            "[]" to "!",
            "{}" to "!",
            """{"blocks":null}""" to "!",
            """{"blocks":[{"row":3,"column":3,"heights":FLAT}],"more":1}""" to """{"blocks":[{"column":3,"heights":FLAT,"row":3}]}""",
            """{"blocks":[{"row":-1,"column":0,"heights":FLAT}]}""" to outside,
            """{"blocks":[{"row":0,"column":-1,"heights":FLAT}]}""" to outside,
            """{"blocks":[{"row":0,"column":0,"heights":[0]}]}""" to outside,
            """{"blocks":[{"row":0,"heights":FLAT}]}""" to "!",
            """{"blocks":[{"row":0,"column":0,"heights":${zeros.replaceFirst("0", "32768")}}]}""" to "!",
            """{"blocks":[{"row":1,"column":0,"heights":FLAT},{"row":0,"column":0,"heights":FLAT}]}""" to groundOrder,
            """{"blocks":[{"row":0,"column":0,"heights":FLAT},{"row":0,"column":0,"heights":FLAT}]}""" to groundOrder,
            """{"blocks":[{"row":0,"column":1,"heights":FLAT},{"row":1,"column":0,"heights":FLAT}]}""" to
                """{"blocks":[{"column":1,"heights":FLAT,"row":0},{"column":0,"heights":FLAT,"row":1}]}""",
        )
        val noSquares = "! A run of land locations has no squares."
        val badFactor = "! A land location is listed twice or out of range."
        check(
            LandLocations::fromJson,
            "[]" to "[]",
            "null" to "!",
            "{}" to "!",
            """[{"row":1,"column":2,"factors":[1200,1300]},{"row":0,"column":0,"factors":[100]}]""" to
                """[{"column":0,"factors":[100],"row":0},{"column":2,"factors":[1200,1300],"row":1}]""",
            """[{"row":1,"column":2,"factors":[1200]},{"row":1,"column":3,"factors":[10000]}]""" to
                """[{"column":2,"factors":[1200,10000],"row":1}]""",
            """[{"row":0,"column":0,"factors":[]}]""" to noSquares,
            """[{"row":-1,"column":0,"factors":[500]}]""" to noSquares,
            """[{"row":0,"column":-1,"factors":[500]}]""" to noSquares,
            """[{"row":0,"column":0,"factors":[99]}]""" to badFactor,
            """[{"row":0,"column":0,"factors":[10001]}]""" to badFactor,
            """[{"row":0,"column":0,"factors":[1000,1000]},{"row":0,"column":1,"factors":[1000]}]""" to badFactor,
            """[{"row":0,"column":$max,"factors":[1000]}]""" to noSquares,
            """[{"row":0,"column":${max - 1},"factors":[1000]}]""" to """[{"column":${max - 1},"factors":[1000],"row":0}]""",
            """[{"row":0,"column":${max - 1},"factors":[1000,1000]}]""" to noSquares,
            """[{"row":0,"column":0}]""" to "!",
        )
        val emptyRun = "! A run of zones is empty or out of range."
        val zoneOrder = "! Zones must list each cell once, in order."
        check(
            Zoning::fromJson,
            "[]" to "[]",
            "null" to "!",
            """[{"row":0,"column":0,"zone":"office","count":2},{"row":0,"column":2,"zone":"office","count":1},{"row":0,"column":3,"zone":"reserved","count":1}]""" to
                """[{"column":0,"count":3,"row":0,"zone":"office"},{"column":3,"count":1,"row":0,"zone":"reserved"}]""",
            """[{"row":0,"column":0,"zone":"park","count":1}]""" to "!",
            """[{"row":0,"column":0,"zone":"office","count":0}]""" to emptyRun,
            """[{"row":0,"column":0,"zone":"office"}]""" to "!",
            """[{"row":-1,"column":0,"zone":"office","count":1}]""" to emptyRun,
            """[{"row":0,"column":-1,"zone":"office","count":1}]""" to emptyRun,
            """[{"row":0,"column":$max,"zone":"office","count":1}]""" to emptyRun,
            """[{"row":0,"column":${max - 1},"zone":"office","count":1}]""" to """[{"column":${max - 1},"count":1,"row":0,"zone":"office"}]""",
            """[{"row":0,"column":0,"zone":"office","count":67108865}]""" to emptyRun,
            """[{"row":0,"column":0,"zone":"office","count":1},{"row":1,"column":0,"zone":"office","count":67108864}]""" to emptyRun,
            """[{"row":0,"column":0,"zone":"office","count":2},{"row":0,"column":1,"zone":"office","count":1}]""" to zoneOrder,
            """[{"row":1,"column":0,"zone":"office","count":1},{"row":0,"column":0,"zone":"office","count":1}]""" to zoneOrder,
        )
        // Decision 2606: for a world of 24 by 32 cells, as GameCore's `testARunWiderThanTheWorldIsRefusedBeforeItIsSpreadOut`.
        val bomb = """[{"row":0,"column":0,"zone":"office","count":67108864}]"""
        assertTrue(bomb.length <= 60)
        val full = (0 until 24).joinToString(",") { """{"column":0,"count":32,"row":$it,"zone":"office"}""" }
        check(
            { Zoning.fromJson(it, rows = 24L, columns = 32L, cellLimit = 768L) },
            bomb to emptyRun,
            """[{"row":0,"column":0,"zone":"office","count":33}]""" to emptyRun,
            """[{"row":0,"column":1,"zone":"office","count":32}]""" to emptyRun,
            """[{"row":24,"column":0,"zone":"office","count":1}]""" to emptyRun,
            """[{"row":0,"column":32,"zone":"office","count":1}]""" to emptyRun,
            "[$full]" to "[$full]",
            """[$full,{"column":0,"count":32,"row":0,"zone":"office"}]""" to emptyRun,
        )
        val codable = StringsAndWiringTestSources.source("GameWorldCodableEngine.kt")
        assertTrue("a save's zones are read for its world", "cellLimit = Math.multiplyExact(LandBlocksEngine.rows(bounds), LandBlocksEngine.columns(bounds)),\n            )\n        } else {\n            Zoning()" in codable)
        check(
            LandBlockRun::fromJson,
            """{"row":-3,"column":4,"count":-2}""" to """{"column":4,"count":-2,"row":-3}""",
            """{"row":3,"column":4}""" to "!",
            "null" to "!",
        )
    }

    // endregion

    // region What the unmodified GameCore answers to the same drawn commands

    /** The numbers both sides draw their commands from. */
    private class Lcg(private var state: ULong) {
        fun r(below: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % below.toULong()).toLong()
        }

        fun r(below: Int): Int = r(below.toLong()).toInt()
    }

    /** One line an answer, as the Swift program wrote them. */
    private fun assertAnswers(count: Int, digest: String, lines: List<String>) {
        assertEquals(count, lines.size)
        assertEquals(digest, sha256(lines.joinToString("\n")))
    }

    private fun name(error: LandBlockError): String = when (error) {
        LandBlockError.InvalidGround -> "invalidGround"
        LandBlockError.InvalidLand -> "invalidLand"
        LandBlockError.InvalidTerrain -> "invalidTerrain"
        LandBlockError.InvalidZoneArea -> "invalidZoneArea"
        is LandBlockError.MapTileNotOwned -> "mapTileNotOwned ${error.tile.row},${error.tile.column}"
        is LandBlockError.OnWater -> "onWater ${error.row},${error.column}"
        is LandBlockError.OnSteepSlope -> "onSteepSlope ${error.row},${error.column}"
    }

    /** [outcome]'s value to [keep] and what it says, or the error's name. */
    private fun <T> told(outcome: LandBlockOutcome<T>, keep: (T) -> String): String = when (outcome) {
        is LandBlockOutcome.Done -> keep(outcome.value)
        is LandBlockOutcome.Refused -> name(outcome.error)
    }

    private fun text(blocks: List<LandBlock>): String = blocks.joinToString(";") { "${it.row},${it.column}" }

    @Test
    fun threeThousandReachesFindTheBlocksSwiftFinds() {
        val g = Lcg(2_144uL)
        fun side(): Long = when (g.r(4)) {
            0 -> 1 + g.r(1L shl 25)
            1 -> (1 + g.r(40L)) * 65_536
            2 -> (1 + g.r(40L)) * 65_536 + 1
            else -> 1 + g.r(300_000L)
        }
        val lines = List(3_000) {
            val w = side()
            val h = side()
            val bounds = CatalogWorldBounds(w, h)
            var x = g.r(2 * w + 1) - w / 2
            val y = g.r(2 * h + 1) - h / 2
            if (g.r(10) == 0) x = (1L shl 29) + g.r(3L) - 1
            val radius = when (g.r(8)) {
                0 -> g.r(3L) - 1
                1 -> g.r(100L)
                2 -> if (w < 1L shl 22 && h < 1L shl 22) (1L shl 29) + g.r(3L) - 1 else 32_768
                else -> g.r(200_000L)
            }
            val blocks = LandBlocksEngine.blocks(radius, at(x, y), bounds)
            val mix = blocks.fold(7L) { mix, block -> mix * 31 + block.row * 1_009 + block.column }
            "${LandBlocksEngine.rows(bounds)} ${LandBlocksEngine.columns(bounds)} ${LandBlocksEngine.blockRows(bounds)} " +
                "${LandBlocksEngine.blockColumns(bounds)} ${LandLocations.squareRows(bounds)} ${LandLocations.squareColumns(bounds)} ${blocks.size} $mix"
        }
        assertAnswers(3_000, "28be9cceaf015f75e56578e7f5f7b58222a4dfda5bb1c2fda42a293eed17709a", lines)
    }

    @Test
    fun theGroundOfFortyWorldsIsSwifts() {
        val g = Lcg(124uL)
        val lines = ArrayList<String>()
        repeat(40) {
            val w = (1 + g.r(6L)) * 65_536 - g.r(3L) * 1_000
            val h = (1 + g.r(6L)) * 65_536 - g.r(3L) * 1_000
            val bounds = CatalogWorldBounds(w, h)
            var ground = Ground.FLAT
            val hasTrack = g.r(4) == 0
            val keep = { new: Ground ->
                ground = new
                "done"
            }
            repeat(60) {
                when (g.r(10)) {
                    0 -> lines += "map " + told(GroundEngine.mapGround(ground, hasTrack), keep)
                    1, 2, 3 -> {
                        val list = List(g.r(4)) {
                            val row = g.r(LandBlocksEngine.blockRows(bounds) + 1) - (if (g.r(12) == 0) 1 else 0)
                            val column = g.r(LandBlocksEngine.blockColumns(bounds)) + (if (g.r(12) == 0) 1 else 0)
                            val style = g.r(3)
                            val base = g.r(6_000) - 1_000
                            val heights = List(289) { i ->
                                when (style) {
                                    0 -> base
                                    1 -> base + 3 * (i / 17) - 2 * (i % 17) + g.r(5)
                                    else -> g.r(65_536) - 32_768
                                }.toShort()
                            }
                            GroundBlock.of(LandBlock(row, column), heights)!!
                        }
                        lines += "set ${text(list.map { it.block })} " + told(GroundEngine.setGround(ground, bounds, hasTrack, list), keep)
                    }
                    9 -> {
                        val points = List(g.r(6)) { at(g.r(w + 4) - 2, g.r(h + 4) - 2) }
                        lines += "missing ${text(GroundEngine.missingBlocks(ground, bounds, points))}"
                    }
                    else -> {
                        val point = at(g.r(w + 4) - 2, g.r(h + 4) - 2)
                        lines += "height ${point.x} ${point.y} ${GroundEngine.height(ground, bounds, point) ?: "nil"} ${ground.height(point) ?: "nil"}"
                    }
                }
            }
            lines += "${ground.isMapped} ${ground.isEmpty} ${MultiRegionJson.encode(ground)}"
            lines += ground.problem(CatalogWorldBounds(w, 1 + h / 2)) ?: "fine"
        }
        assertAnswers(2_480, "4230fba8c66b21ced45c260c0a609dc794816dcefd6a00a2490a416dd5cd2292", lines)
    }

    private fun landText(world: LandBlockWorld): String {
        fun runs(runs: List<LandBlockTerrainRun>) = runs.joinToString(";") { "${it.row},${it.column},${it.count}" }
        val cells = world.cells.joinToString(";") { "${it.row},${it.column},${it.use.rawValue},${it.residents},${it.jobs},${it.coverage ?: "nil"}" }
        val blocks = world.blocks?.let { MultiRegionJson.encode(LandBlockRun.runs(it)) } ?: "nil"
        return "$cells | ${runs(world.terrain.water)} | ${runs(world.terrain.steep)} | $blocks | ${world.nextBuilding ?: "nil"}"
    }

    @Test
    fun theLandOfEightyWorldsIsReadInAsSwiftDoes() {
        val g = Lcg(88uL)
        val lines = ArrayList<String>()
        var claimed = 0
        repeat(80) {
            val w = (1 + g.r(5L)) * 65_536 + (g.r(3L) - 1) * 5_000
            val h = (1 + g.r(5L)) * 65_536 + (g.r(3L) - 1) * 5_000
            val on = g.r(2) == 0
            // The company's buildings, a house or an amusement park: `CompanyBuildings.swift`'s `claims`,
            // a city building's 40 m square within the clearance of 2 m of theirs.
            class Box(val side: Long, val x: Long, val y: Long)
            val boxes = List(g.r(3)) { Box(if (g.r(2) == 0) 1_024 else 7_168, g.r(w), g.r(h)) }
            val isClaimed = { cell: LandBlockCell ->
                val x = cell.column * 4_096 + (4_096 - 2_560) / 2
                val y = cell.row * 4_096 + (4_096 - 2_560) / 2
                boxes.any {
                    val minX = it.x - it.side / 2
                    val minY = it.y - it.side / 2
                    minX - 128 < x + 2_560 && x < minX + it.side + 128 && minY - 128 < y + 2_560 && y < minY + it.side + 128
                }.also { if (it) claimed++ }
            }
            var world = LandBlockWorld(CatalogWorldBounds(w, h), cityBuildings = on)
            if (g.r(15) != 0) world = LandBlocksEngine.setLandOnDemand(world)
            if (on && g.r(4) == 0) world = world.copy(nextBuilding = g.r(12L).let { if (it == 0L) null else Long.MAX_VALUE - it + 1 })
            val rows = LandBlocksEngine.blockRows(world.bounds)
            val columns = LandBlocksEngine.blockColumns(world.bounds)
            repeat(25) {
                val op = g.r(8)
                if (op == 0) {
                    val row = g.r(rows * 16)
                    val column = g.r(columns * 16)
                    val isFree = row < LandBlocksEngine.rows(world.bounds) && column < LandBlocksEngine.columns(world.bounds) &&
                        LandBlocksEngine.cell(world.cells, row, column) == null && !world.terrain.isWater(row, column)
                    val id = world.nextBuilding
                    if (isFree && (!on || id != null)) {
                        world = world.copy(
                            cells = LandBlocksEngine.merge(world.cells, listOf(cell(row, column, residents = 4))),
                            nextBuilding = if (!on) id else if (id == Long.MAX_VALUE) null else id!! + 1,
                        )
                    }
                    lines += "grow ${landText(world)}"
                } else if (op == 1) {
                    if (g.r(6) == 0) world = LandBlocksEngine.setLandOnDemand(world)
                    lines += "again ${landText(world)}"
                } else {
                    val blocks = List(1 + g.r(3)) {
                        val row = g.r(rows) + (if (g.r(40) == 0) rows else 0)
                        LandBlock(row, g.r(columns) - (if (g.r(40) == 0) columns else 0))
                    }
                    fun place(): LandBlockPosition {
                        val block = blocks[g.r(blocks.size)]
                        val row = block.row * 16 + g.r(16) + (if (g.r(120) == 0) 16 else 0)
                        return LandBlockPosition(row, block.column * 16 + g.r(16) - (if (g.r(120) == 0) 16 else 0))
                    }
                    val cells = List(g.r(12)) {
                        val place = place()
                        val use = LandBlockUse.entries[g.r(8)]
                        var residents = g.r(500L)
                        var jobs = g.r(3L) * 100
                        if (use == LandBlockUse.PARK) {
                            residents = 0
                            jobs = 0
                        }
                        if (g.r(150) == 0) residents = 100_001
                        LandBlockCell(place.row, place.column, use, residents, jobs, coverage = if (g.r(3) == 0) g.r(101L) else null)
                    }
                    val water = List(g.r(10)) { place() }
                    val steep = List(g.r(10)) { place() }
                    var new = emptyList<LandBlockBuilding>()
                    val result = told(LandBlocksEngine.expandLand(world, blocks, cells, water, steep, isClaimed)) {
                        world = it.world
                        new = it.buildings
                        "done"
                    }
                    lines += "expand $result ${new.joinToString(";") { "${it.id}:${it.cell.row},${it.cell.column}" }} ${landText(world)}"
                }
            }
            lines += LandBlocksEngine.problem(world.blocks, world.bounds) ?: "fine"
        }
        assertAnswers(2_080, "233ac879bb5f1186e7f3b7d94c0863cf412fdb6f9e5972bd51a31f46558b2ae1", lines)
        assertTrue("some cells are the company's", claimed > 0)
    }

    @Test
    fun theLocationsOfSixtyWorldsAreSwifts() {
        val g = Lcg(1_025uL)
        val lines = ArrayList<String>()
        repeat(60) {
            val w = 1 + g.r(300_000L)
            val h = 1 + g.r(300_000L)
            val bounds = CatalogWorldBounds(w, h)
            val rows = LandLocations.squareRows(bounds)
            val columns = LandLocations.squareColumns(bounds)
            var known = LandLocations.EMPTY
            repeat(30) {
                val list = List(g.r(6)) {
                    val row = g.r(rows) + (if (g.r(30) == 0) rows else 0)
                    val column = g.r(columns) - (if (g.r(30) == 0) columns else 0)
                    LandLocation(row, column, if (g.r(30) == 0) listOf(99L, 10_001L)[g.r(2)] else 100 + g.r(9_901L))
                }
                val result = told(LandLocationEngine.setLandLocations(known, bounds, list)) {
                    known = it
                    "done"
                }
                val row = g.r(rows * 4 + 6) - 3
                val column = g.r(columns * 4 + 6) - 3
                lines += "$result ${known.count} $row $column ${known.factor(row, column) ?: "nil"} ${MultiRegionJson.encode(known)}"
            }
            lines += known.problem(CatalogWorldBounds(w, 1 + h / 2)) ?: "fine"
        }
        assertAnswers(1_860, "dfccda3494349f1e60a84bb135406331046c884a171d7f9d745dd09a20cb3ff8", lines)
    }

    @Test
    fun theZonesOfSixtyWorldsAreSwifts() {
        val g = Lcg(98uL)
        val lines = ArrayList<String>()
        repeat(60) {
            val w = 1 + g.r(2_500_000L)
            val h = 1 + g.r(2_500_000L)
            val bounds = CatalogWorldBounds(w, h)
            var owned: Set<ZoningTile>? = null
            if (g.r(2) == 0) {
                owned = buildSet {
                    add(ZoningTile(0, 0))
                    if (g.r(2) == 0) add(ZoningTile(0, 1))
                    if (g.r(2) == 0) add(ZoningTile(1, 0))
                }
            }
            // `MapExpansion.swift`'s `firstTileNotOwned`: tiles of 256 cells a side.
            val firstTileNotOwned = { rows: LongRange, columns: LongRange ->
                (rows.first / 256..rows.last / 256).flatMap { row -> (columns.first / 256..columns.last / 256).map { ZoningTile(row, it) } }
                    .firstOrNull { tile -> owned?.let { tile !in it } ?: false }
            }
            var zones = Zoning()
            var terrain = LandBlockTerrain()
            repeat(50) {
                if (g.r(8) == 0) {
                    fun blob(): List<LandBlockPosition> = List(g.r(4)) {
                        val row = g.r(24L)
                        val column = g.r(24L)
                        val high = 1 + g.r(8L)
                        val wide = 1 + g.r(8L)
                        (row until row + high).flatMap { r -> (column until column + wide).map { LandBlockPosition(r, it) } }
                    }.flatten()
                    val water = blob()
                    terrain = LandBlockTerrain.of(water, blob())
                }
                fun span(count: Long): LongRange {
                    val first = if (g.r(5) == 0) g.r(count + 2) - 1 else g.r(28L)
                    return first..first + g.r(if (g.r(6) == 0) 140L else 10L)
                }
                val rows = span(LandBlocksEngine.rows(bounds))
                val columns = span(LandBlocksEngine.columns(bounds))
                val zone = ZoningZone.entries.getOrNull(g.r(9))
                val result = told(ZoningEngine.setZone(zones, bounds, zone, rows, columns, terrain, firstTileNotOwned)) {
                    zones = it.zones
                    "${it.changed}"
                }
                val row = g.r(30L)
                val column = g.r(30L)
                val high = g.r(6L)
                val wide = g.r(6L)
                lines += "$result ${zones.zone(row, column)?.rawValue ?: "nil"} ${ZoningEngine.allowsGrowth(zones, row, column)} " +
                    "${zones.hasZone(row..row + high, column..column + wide)} ${MultiRegionJson.encode(zones)}"
            }
            lines += zones.problem(CatalogWorldBounds(w, 1 + h / 2)) ?: "fine"
        }
        assertAnswers(3_060, "d3319aec0005364e921214d05a5c20b54b085044e97f1db58f3926e08e37a050", lines)
    }

    @Test
    fun threeThousandListsAreJudgedAsSwiftJudgesThem() {
        val g = Lcg(105uL)
        val world = CatalogWorldBounds(4 * 65_536, 3 * 65_536)
        val small = CatalogWorldBounds(4 * 4_096, 3 * 4_096)
        val lines = List(3_000) {
            val pairs = List(g.r(5)) { i ->
                val row = g.r(4L) - (if (g.r(20) == 0) 1 else 0)
                row to minOf(i + g.r(3L), 4L)
            }
            val blocks = pairs.map { LandBlock(it.first, it.second) }
            val zones = Zoning(pairs.map { ZoningCell(it.first, it.second, if (it.second % 2 == 0L) ZoningZone.OFFICE else ZoningZone.CIVIC) })
            val runs = pairs.map { LandBlockRun(it.first, it.second - 1, g.r(516L) - 2) }
            val limit = g.r(1_500L)
            val spread = LandBlockRun.blocks(runs)?.let { "${it.size} ${text(it.takeLast(2))}" } ?: "nil"
            "${LandBlocksEngine.problem(blocks, world) ?: "fine"} | ${zones.problem(small) ?: "fine"} | ${MultiRegionJson.encode(zones)} | " +
                "${MultiRegionJson.encode(LandBlockRun.runs(blocks))} | ${LandBlockRun.holdsAtMost(runs, limit)} $spread"
        }
        assertAnswers(3_000, "dd8499d76c9cc61ae2e3ad3ec09e886f028bc4323f2fae83d78491310af11ff6", lines)
    }

    // endregion
}
