package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.security.MessageDigest

/**
 * Decision 2174: the Android ports of six files of GameCore's `World/`.
 *
 * - `GeoAnchor.swift` -> [GeoAnchorEngine] (with decision 2119's [GeoAnchor])
 * - `WorldBounds.swift` -> [WorldBoundsEngine] (with decision 2126's [CatalogWorldBounds])
 * - `MapGrowth.swift` -> [MapGrowthEngine]
 * - `MapExpansion.swift` -> [MapExpansion] and [MapExpansionEngine]
 * - `SeamlessTunnelTransitionState.swift` -> [SeamlessTunnelTransitionState]
 * - `GameError.swift` -> [GameError]
 *
 * 1. The six Swift files are locked (comments and whitespace stripped), and
 *    constants, cases and enums are read from the Swift sources directly;
 * 2. Hand-worked cases of each rule, with its limits;
 * 3. Swift 6.4.4 golden sweeps: the whole unmodified GameCore was run on seeded
 *    random values, the worlds being its own `GameWorld`; the same seeds here
 *    must give the same lines, all of them (their count and SHA-256).
 *
 * Decision 2183 mended the map opened whole and split into tiles and the
 * tunnel's two edges; the map's sweep was worked out again from the mended
 * source, which gives the tunnel's as it was.
 */
class WorldRulesEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun refused(block: () -> Unit) {
        assertThrows(MultiRegionDecodingException::class.java) { block() }
    }

    private fun overflows(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    private fun <T> GameErrorOutcome<T>.done(): T = (this as GameErrorOutcome.Done<T>).value

    private fun GameErrorOutcome<*>.error(): GameError = (this as GameErrorOutcome.Refused).error

    // region 1. Source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "GeoAnchor" to "83f9748606c5d3f9c36868c1486b1899bfbfac81aecf7ba35d8690ae9a311dcc",
            "WorldBounds" to "7243677d9c1bea6991718658fab15eef1f03b38d9ae4934e685f86f590c9e181",
            "MapGrowth" to "10900b32e286abb0a0a33658b993af85466865422a5c475c6216c67460daa12c",
            "MapExpansion" to "739460c8c8b161f8d69c7d27de31253e9d96e84631022a7a08570dc401d61225",
            "SeamlessTunnelTransitionState" to "eae0792eb4071e8e3ccf4f77873ea57f03895ef6337a2ba90b62284208d354bc",
            "GameError" to "c5749f5a6869672afd3ce385e1b8ccd233ccbd0e8d61674ca0024baa9f6faae1",
        )
        for ((name, expected) in locks) {
            assertEquals("$name.swift changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare(swift("World/$name.swift"))))
        }
    }

    /** The stretch of Terrain.swift a growing map forgets its cut blocks with, which no other port has. */
    @Test
    fun forgettingBlocksReadsWhatSwiftReads() {
        val stretch = swift("City/Terrain.swift").substringAfter("mutating func forget(in blocks").substringBefore("return kept")
        assertEquals("430b4eedc9b03bc9b6721eba09ab562cfa1c1cef10a656686ef7dd99fd9ea478", sha256(bare(stretch)))
    }

    @Test
    fun constantsMatchSwift() {
        val anchor = swift("World/GeoAnchor.swift")
        assertTrue(anchor.contains("maximumLatitude: Int64 = 900_000_000\n") && anchor.contains("longitudeLimit: Int64 = 1_800_000_000\n"))
        assertEquals(900_000_000L to 1_800_000_000L, GeoAnchor.MAXIMUM_LATITUDE to GeoAnchor.LONGITUDE_LIMIT)
        assertTrue(swift("World/WorldBounds.swift").contains("maximumSide: Int64 = 1 << 25\n"))
        assertEquals(1L shl 25, CatalogWorldBounds.MAXIMUM_SIDE)

        val map = swift("World/MapExpansion.swift")
        assertTrue(map.contains("tileLength: Int64 = 1 << 20\n") && map.contains("priceStep: Money = 1_500_000_000\n"))
        assertTrue(map.contains("standardRidersStep: Int64 = 100_000\n") && map.contains("maximumRidersStep: Int64 = 1 << 32\n"))
        assertEquals(1L shl 20, MapExpansion.TILE_LENGTH)
        assertEquals(Money(1_500_000_000L), MapExpansion.PRICE_STEP)
        assertEquals(100_000L to (1L shl 32), MapExpansion.STANDARD_RIDERS_STEP to MapExpansion.MAXIMUM_RIDERS_STEP)

        val tunnel = swift("World/SeamlessTunnelTransitionState.swift")
        fun cases(header: String): List<String> = Regex("""^\s*case (\w+)$""", RegexOption.MULTILINE)
            .findAll(tunnel.substringAfter(header).substringBefore("\n    }\n")).map { it.groupValues[1] }.toList()
        assertEquals(cases("public enum Phase: String"), SeamlessTunnelTransitionState.Phase.entries.map { it.rawValue })
        assertEquals(cases("public enum AbortReason: String"), SeamlessTunnelTransitionState.AbortReason.entries.map { it.rawValue })
        assertTrue(tunnel.contains("standard = Budget(unchecked: 2, 8, 60)"))
        assertEquals(SeamlessTunnelTransitionState.Budget.of(2L, 8L, 60L), SeamlessTunnelTransitionState.Budget.STANDARD)
    }

    /** Every case of Swift's, in its order, with as many parts under the labels Swift gives them; and none of our own. */
    @Test
    fun everyGameErrorIsHere() {
        val swiftCases = Regex("""^ {4}case (\w+)(?:\((.*)\))?$""", RegexOption.MULTILINE).findAll(swift("World/GameError.swift"))
            .associate { it.groupValues[1].replaceFirstChar(Char::uppercaseChar) to it.groupValues[2] }
        assertEquals(152, swiftCases.size)
        val ours = (gameErrors + undergroundErrors).groupBy { it.javaClass.simpleName }
        assertEquals(swiftCases.keys.toList(), ours.keys.toList())
        assertEquals(swiftCases.keys, GameError::class.java.declaredClasses.map { it.simpleName }.toSet())
        for ((name, payload) in swiftCases) {
            val parts = if (payload.isEmpty()) emptyList() else payload.split(", ")
            val text = ours.getValue(name).first().toString()
            assertEquals(name, parts.isEmpty(), text == name)
            val fields = ours.getValue(name).first().javaClass.declaredFields.filterNot { Modifier.isStatic(it.modifiers) }
            assertEquals(name, parts.size, fields.size)
            for (part in parts.filter { ": " in it }) assertTrue("$name: $part in $text", text.contains("${part.substringBefore(":")}="))
        }
    }

    // endregion

    // region 2. Where the map lies, and how large it is

    @Test
    fun anAnchorIsAPlaceOnTheEarth() {
        val pole = GeoAnchorEngine.fromJson(MultiRegionJson.parse("""{"latitude":900000000,"longitude":-1800000000}"""))
        assertEquals(GeoAnchor.create(900_000_000L, -1_800_000_000L), pole)
        assertEquals("""{"latitude":900000000,"longitude":-1800000000}""", MultiRegionJson.encode(GeoAnchorEngine.toJson(pole)))
        refused { GeoAnchorEngine.fromJson(MultiRegionJson.parse("""{"latitude":900000001,"longitude":0}""")) }
        refused { GeoAnchorEngine.fromJson(MultiRegionJson.parse("""{"latitude":0,"longitude":1800000000}""")) }
        refused { GeoAnchorEngine.fromJson(MultiRegionJson.parse("""{"latitude":0}""")) }
    }

    @Test
    fun aWorldsSideIsOneToTheMost() {
        val most = CatalogWorldBounds.MAXIMUM_SIDE
        assertEquals(WorldBoundsEngine.MAXIMUM, WorldBoundsEngine.create(most, most).done())
        assertEquals(CatalogWorldBounds(1L, 1L), WorldBoundsEngine.create(1L, 1L).done())
        assertEquals(GameError.InvalidMapSize(most + 1L, 1L), WorldBoundsEngine.create(most + 1L, 1L).error())
        assertEquals(GameError.InvalidMapSize(5L, 0L), WorldBoundsEngine.create(5L, 0L).error())
        refused { WorldBoundsEngine.fromJson(MultiRegionJson.parse("""{"width":0,"height":5}""")) }
        assertEquals("""{"height":6,"width":5}""", MultiRegionJson.encode(WorldBoundsEngine.toJson(CatalogWorldBounds(5L, 6L))))

        val world = CatalogWorldBounds(10L, 20L)
        assertTrue(WorldBoundsEngine.contains(world, CatalogPlanPoint(0L, 0L)) && WorldBoundsEngine.contains(world, CatalogPlanPoint(9L, 19L)))
        assertFalse(WorldBoundsEngine.contains(world, CatalogPlanPoint(10L, 0L)) || WorldBoundsEngine.contains(world, CatalogPlanPoint(0L, 20L)))
        assertFalse(WorldBoundsEngine.contains(world, CatalogPlanPoint(-1L, 0L)))
    }

    // endregion

    // region 2. The map grows

    private val taipei = checkNotNull(GeoAnchor.create(250_330_000L, 1_215_654_000L))

    private val tile = MapExpansion.TILE_LENGTH

    @Test
    fun aMapGrownTwiceKeepsTheAnchorItBeganWith() {
        val began = MapRulesWorld(CatalogWorldBounds.STANDARD, geoAnchor = taipei)
        val once = MapGrowthEngine.growMap(began, CatalogWorldBounds(2L * tile, tile)).done()
        val twice = MapGrowthEngine.growMap(once, CatalogWorldBounds(2L * tile, 3L * tile)).done()
        assertEquals(CatalogWorldBounds.STANDARD, twice.geoAnchorBounds)
        assertNull(MapGrowthEngine.problem(twice))
        assertEquals(twice, MapGrowthEngine.growMap(twice, twice.bounds).done())
        assertNull("a new anchor is the whole world's", GeoAnchorEngine.setGeoAnchor(twice, taipei).geoAnchorBounds)
        assertNull("a blank map has none", MapGrowthEngine.growMap(MapRulesWorld(began.bounds), once.bounds).done().geoAnchorBounds)
        assertEquals(GameError.InvalidMapSize(2L * tile, tile - 1L), MapGrowthEngine.growMap(once, CatalogWorldBounds(2L * tile, tile - 1L)).error())
    }

    @Test
    fun theBlocksTheOldEdgesCutAreReadAgain() {
        val block = LandBlocksEngine.BLOCK_LENGTH
        val old = CatalogWorldBounds(2L * block + 1L, 2L * block)
        assertEquals(
            "only where it was cut, and only the way it grew",
            setOf(LandBlock(0L, 2L), LandBlock(1L, 2L)), MapGrowthEngine.blocksCut(old, CatalogWorldBounds(3L * block, 3L * block)),
        )
        assertTrue(MapGrowthEngine.blocksCut(old, CatalogWorldBounds(old.width, 9L * block)).isEmpty())

        val all = (0L..1L).flatMap { row -> (0L..2L).map { LandBlock(row, it) } }
        // A river along row 3, from the first block through the cut one.
        val terrain = LandBlockTerrain(water = listOf(LandBlockTerrainRun(3L, 10L, 30L)), steep = listOf(LandBlockTerrainRun(20L, 33L, 2L)))
        val world = MapRulesWorld(old, landBlocks = all, terrain = terrain, roads = RoadGrid(readBlocks = all.toSet()))
        val grown = MapGrowthEngine.growMap(world, CatalogWorldBounds(3L * block, 2L * block)).done()
        assertEquals(all.filter { it.column < 2L }, grown.landBlocks)
        assertEquals(LandBlockTerrain(water = listOf(LandBlockTerrainRun(3L, 10L, 22L))), grown.terrain)
        assertEquals(all.filter { it.column < 2L }.toSet(), grown.roads?.readBlocks)

        val whole = MapGrowthEngine.growMap(world.copy(landBlocks = null), grown.bounds).done()
        assertEquals("land that is whole is not read again", terrain, whole.terrain)
        assertNull(whole.landBlocks)
    }

    @Test
    fun aTilesRecordIsNumberedByTheTilesInARow() {
        fun record(kind: BuildingSaleAssetKind, owner: Long) = AssetRecord(kind, owner, acquired = GameTime.ZERO, cost = Money(1L))
        val assets = listOf(record(BuildingSaleAssetKind.MAP_TILE, 5L), record(BuildingSaleAssetKind.TRACK, 5L))
        val world = MapRulesWorld(CatalogWorldBounds(2L * tile, 3L * tile), accounts = AssetsAccounts(assets = assets))
        fun owners(larger: CatalogWorldBounds) = MapGrowthEngine.growMap(world, larger).done().accounts.assets.map { it.owner }
        assertEquals("row 2, column 1, of four", listOf(9L, 5L), owners(CatalogWorldBounds(3L * tile + 1L, 3L * tile)))
        assertEquals("longer only", listOf(5L, 5L), owners(CatalogWorldBounds(2L * tile, 9L * tile)))
    }

    /** Decision 2183: nor is one opened whole split into tiles, whose save would not be read again. */
    @Test
    fun aMapOpenedWholeIsNotBoughtTileByTile() {
        val open = MapGrowthEngine.openWholeMap(MapRulesWorld(CatalogWorldBounds.STANDARD)).done()
        assertNull(MapGrowthEngine.problem(open))
        assertEquals(GameError.MapExpansionEnabled, MapExpansionEngine.enableMapExpansion(open, ZoningTile(0L, 0L), townSeed = null).error())
        assertEquals(
            "before the step and the tiles are looked at",
            GameError.MapExpansionEnabled, MapExpansionEngine.enableMapExpansion(open, emptyList(), townSeed = null, ridersStep = 0L).error(),
        )
        val bought = MapExpansionEngine.enableMapExpansion(MapRulesWorld(CatalogWorldBounds.STANDARD), ZoningTile(0L, 0L), townSeed = null).done()
        assertEquals(GameError.MapExpansionEnabled, MapGrowthEngine.openWholeMap(bought).error())
        assertEquals("A map opened whole is not bought tile by tile.", MapGrowthEngine.problem(bought.copy(wholeMapOpen = true)))
    }

    @Test
    fun theAnchorsPartLiesInTheWorld() {
        val world = MapRulesWorld(CatalogWorldBounds(10L, 10L), geoAnchor = taipei, geoAnchorBounds = CatalogWorldBounds(10L, 9L))
        assertNull(MapGrowthEngine.problem(world))
        assertTrue(MapGrowthEngine.problem(world.copy(geoAnchor = null))!!.startsWith("Only a map laid over the Earth"))
        for (part in listOf(CatalogWorldBounds(10L, 10L), CatalogWorldBounds(11L, 1L), CatalogWorldBounds(1L, 11L))) {
            assertTrue(MapGrowthEngine.problem(world.copy(geoAnchorBounds = part))!!.startsWith("The part of the world"))
        }
    }

    // endregion

    // region 2. Buying the map

    private fun at(row: Long, column: Long) = ZoningTile(row, column)

    private val wide = CatalogWorldBounds(3L * tile, 3L * tile)

    @Test
    fun theNextTileCostsAStepMoreForEachBought() {
        val first = MapExpansion.of(listOf(at(1L, 1L)), townSeed = null)
        assertEquals(Money(1_500_000_000L), first.nextPrice)
        assertEquals(Money(3_000_000_000L), first.owning(at(0L, 1L)).nextPrice)
        assertEquals(listOf(at(0L, 1L), at(1L, 1L)), first.owning(at(0L, 1L)).owned)
        val given = MapExpansion.of(listOf(at(0L, 0L), at(0L, 1L), at(0L, 2L)), townSeed = null, ridersStep = 7_000L, granted = 3L)
        assertEquals("those given count as the one a new game owns", Money(105_000_000L), given.nextPrice)
        assertEquals(7_000L, given.ridersNeeded(4L))
        assertEquals(0L, given.ridersNeeded(2L))
        assertEquals(listOf(3L, 3L, 4L), listOf(0L, 6_999L, 7_000L).map { given.withBestDay(it).allowance })
        overflows { MapExpansion.ridersNeeded(Long.MAX_VALUE) }
    }

    @Test
    fun anExpansionBringsItsNumbersIntoRangeAndASaveMayNot() {
        val low = MapExpansion.of(listOf(at(1L, 0L), at(0L, 5L)), townSeed = 7u, ridersStep = 0L, granted = -2L)
        assertEquals(listOf(at(0L, 5L), at(1L, 0L)), low.owned)
        assertEquals(1L to 1L, low.ridersStep to low.granted)
        assertEquals(1L shl 32, MapExpansion.of(emptyList(), townSeed = null, ridersStep = Long.MAX_VALUE).ridersStep)
        assertEquals("""{"owned":[[0,5],[1,0]],"ridersStep":1,"townSeed":7}""", MultiRegionJson.encode(low))
        fun read(text: String) = MapExpansion.fromJson(MultiRegionJson.parse(text))
        assertEquals(low, read(MultiRegionJson.encode(low)))
        assertEquals("left as they are listed", listOf(at(1L, 0L), at(0L, 0L)), read("""{"owned":[[1,0],[0,0]]}""").owned)
        for (more in listOf("\"ridersStep\":0", "\"ridersStep\":4294967297", "\"granted\":0", "\"townSeed\":4294967296", "\"townSeed\":-1")) {
            refused { read("""{"owned":[[0,0]],$more}""") }
        }
        refused { read("""{"owned":[[0,0,0]]}""") }
        refused { read("{}") }
    }

    @Test
    fun aTileIsRefusedInSwiftsOrder() {
        val rich = GameEconomy(Money(1_500_000_000L))
        val plain = MapRulesWorld(wide, economy = rich)
        fun buy(world: MapRulesWorld, tile: ZoningTile, passing: Boolean = false) = MapExpansionEngine.buyMapTile(world, tile, passing)
        assertEquals(GameError.MapExpansionNotEnabled, buy(plain, at(9L, 9L)).error())
        val world = MapExpansionEngine.enableMapExpansion(plain, at(0L, 0L), townSeed = null).done()
        assertEquals(GameError.InvalidMapTile, buy(world, at(3L, 0L)).error())
        assertEquals(GameError.InvalidMapTile, buy(world, at(-1L, 0L)).error())
        assertEquals(GameError.MapTileOwned, buy(world, at(0L, 0L)).error())
        assertEquals(GameError.MapTileNotAdjacent, buy(world, at(1L, 1L)).error())
        assertEquals(GameError.MapExpansionLocked(100_000L), buy(world, at(0L, 1L)).error())
        val poor = world.copy(economy = GameEconomy(Money(1_499_999_999L)))
        assertEquals(GameError.InsufficientFunds(Money(1_500_000_000L), Money(1_499_999_999L)), buy(poor, at(0L, 1L), passing = true).error())

        val bought = buy(world, at(1L, 0L), passing = true).done()
        assertEquals(Money.ZERO, bought.economy.balance)
        assertEquals(listOf(at(0L, 0L), at(1L, 0L)), bought.mapExpansion?.owned)
        val record = bought.accounts.assets.single()
        assertEquals(BuildingSaleAssetKind.MAP_TILE to 3L, record.kind to record.owner)
        val free = buy(world.copy(accounts = AssetsAccounts(managed = false)), at(1L, 0L)).done()
        assertTrue("free play pays, with no milestone and no record", free.economy.balance == Money.ZERO && free.accounts.assets.isEmpty())
    }

    @Test
    fun theMapIsSplitOnceOverWhatStands() {
        val world = MapRulesWorld(wide, stations = listOf(DistanceDemandStation(1L, CatalogPlanPoint(tile, tile - 1L))))
        fun enable(vararg tiles: ZoningTile, step: Long = 1L) = MapExpansionEngine.enableMapExpansion(world, tiles.toList(), null, step)
        assertEquals(GameError.InvalidRidersStep, enable(step = 0L).error())
        assertEquals(GameError.InvalidRidersStep, enable(at(0L, 1L), step = (1L shl 32) + 1L).error())
        for (tiles in listOf(arrayOf(), arrayOf(at(0L, 0L)), arrayOf(at(0L, 1L), at(0L, 1L)), arrayOf(at(0L, 3L)), arrayOf(at(0L, 1L), at(1L, 0L)))) {
            assertEquals(GameError.InvalidMapTile, enable(*tiles).error())
        }
        val split = enable(at(0L, 2L), at(0L, 1L)).done()
        assertEquals(2L, split.mapExpansion?.granted)
        assertEquals(GameError.MapExpansionEnabled, MapExpansionEngine.enableMapExpansion(split, at(0L, 0L), null, 0L).error())
        assertEquals(listOf(at(0L, 0L), at(1L, 1L), at(1L, 2L)), MapExpansionEngine.mapTilesForSale(split))
        assertTrue(MapExpansionEngine.mapTilesForSale(world).isEmpty())
    }

    @Test
    fun everythingTheCompanyBuiltStandsOnItsTiles() {
        val home = MapExpansion.of(listOf(at(0L, 0L)), townSeed = null)
        val world = MapRulesWorld(wide, mapExpansion = home)
        assertNull(MapExpansionEngine.problem(world))
        assertNull(MapExpansionEngine.problem(world.copy(mapExpansion = null)))
        val outside = CatalogPlanPoint(tile, 0L)
        val inside = CatalogPlanPoint(tile - 1L, 0L)
        val railway = "The company's railway stands on a tile of the map it does not own."
        assertNull(MapExpansionEngine.problem(world.copy(trackNodes = listOf(inside), trackLines = listOf(listOf(inside, CatalogPlanPoint(0L, 0L))))))
        assertEquals(railway, MapExpansionEngine.problem(world.copy(trackNodes = listOf(outside))))
        assertEquals(railway, MapExpansionEngine.problem(world.copy(trackLines = listOf(listOf(inside, outside)))))
        assertEquals("an edge with no geometry fits no tile", railway, MapExpansionEngine.problem(world.copy(trackLines = listOf(null))))
        // A house 1,024 units across: its last unit is the tile's last, or one past it.
        fun house(x: Long) = listOf(BuildingSalePlacedBuilding(1L, CityPlacedBuildingKind.HOUSE, CityPlanPoint(x, 9_000L)))
        assertNull(MapExpansionEngine.problem(world.copy(placedBuildings = house(tile - 512L))))
        assertTrue(MapExpansionEngine.problem(world.copy(placedBuildings = house(tile - 511L)))!!.startsWith("One of the company's buildings"))
        fun zone(column: Long) = Zoning(listOf(ZoningCell(0L, column, ZoningZone.OFFICE)))
        assertNull(MapExpansionEngine.problem(world.copy(zones = zone(255L))))
        assertTrue(MapExpansionEngine.problem(world.copy(zones = zone(256L)))!!.startsWith("A zone lies"))
        assertEquals("The best day's riders must not be below zero.", MapExpansionEngine.problem(world, home.withBestDay(-1L)))
        assertTrue(MapExpansionEngine.problem(world, MapExpansion.of(home.owned, townSeed = null, granted = 2L))!!.startsWith("The tiles the company was given"))
    }

    @Test
    fun aLineIsFollowedAcrossTheTiles() {
        val corner = MapExpansion.of(listOf(at(0L, 0L), at(0L, 1L), at(1L, 1L)), townSeed = null)
        val world = MapRulesWorld(wide, mapExpansion = corner)
        fun along(vararg points: Pair<Long, Long>) = MapExpansionEngine.firstTileNotOwned(world, points.map { CatalogPlanPoint(it.first, it.second) })
        assertNull("round the corner", along(0L to tile - 1L, tile to tile - 1L, tile to tile + 5L))
        assertEquals("across the tile between", at(1L, 0L), along(0L to tile - 1L, tile to tile + 9_000L))
        assertNull(along())
        assertEquals(at(2L, 2L), along(0L to 0L, 2L * tile to 2L * tile))
        assertNull(MapExpansionEngine.firstTileNotOwned(world, 0L, 0L, 2L * tile, tile))
        assertEquals(at(1L, 0L), MapExpansionEngine.firstTileNotOwned(world, 0L, 0L, 2L * tile, tile + 1L))
        assertNull("no ground at all", MapExpansionEngine.firstTileNotOwned(world, 5L * tile, 0L, 5L * tile, 9L))
        assertEquals(at(0L, 2L), MapExpansionEngine.firstTileNotOwned(world, rows = 0L..0L, columns = 500L..512L))
        assertNull(MapExpansionEngine.firstTileNotOwned(world, rows = 255L..255L, columns = 0L..511L))
    }

    @Test
    fun aTileBeyondAnOutsideConnectionMakesItAnOrdinaryStation() {
        val stations = listOf(
            DistanceDemandStation(4L, CatalogPlanPoint(tile - 64_000L, tile / 2L)), DistanceDemandStation(6L, CatalogPlanPoint(tile - 64_001L, tile / 2L)),
        )
        val world = MapRulesWorld(
            wide, mapExpansion = MapExpansion.of(listOf(at(0L, 0L)), bestDayRiders = 99_999L, townSeed = null), stations = stations,
            outsideConnections = true, ruleModifiers = WorldRuleModifiers(constructionCostMultiplierPermille = 500L),
        )
        val quote = MapExpansionEngine.mapTileQuote(world, at(0L, 1L))!!
        assertEquals(MapTileQuote(at(0L, 1L), Money(750_000_000L), 100_000L, 99_999L, listOf(4L)), quote)
        assertFalse(quote.isUnlocked)
        assertTrue(MapExpansionEngine.mapTileQuote(world, at(1L, 0L))!!.outsideConnectionsLost.isEmpty())
        assertNull("not for sale", MapExpansionEngine.mapTileQuote(world, at(1L, 1L)))
        assertTrue(MapExpansionEngine.mapTileQuote(world.copy(accounts = AssetsAccounts(managed = false)), at(0L, 1L))!!.isUnlocked)
    }

    @Test
    fun theBestDayOnlyRises() {
        val world = MapRulesWorld(
            wide, mapExpansion = MapExpansion.of(listOf(at(0L, 0L)), bestDayRiders = 50L, townSeed = null),
            days = listOf(GameGoalDay(3L, 50L), GameGoalDay(4L, 51L)),
        )
        assertEquals(listOf(50L, 50L, 51L), listOf(2L, 3L, 4L).map { MapExpansionEngine.recordBestDay(world, it).mapExpansion?.bestDayRiders })
        assertNull(MapExpansionEngine.recordBestDay(world.copy(mapExpansion = null), 4L).mapExpansion)
    }

    @Test
    fun aTileBoughtOnABlankMapGrowsItsTowns() {
        val blank = MapRulesWorld(
            wide, economy = GameEconomy(Money.ZERO, unlimitedFunds = true), accounts = AssetsAccounts(managed = false), cityBuildings = true,
            roads = RoadGrid(), mapExpansion = MapExpansion.of(listOf(at(0L, 0L)), townSeed = 160u),
        )
        val towns = LandEngine.towns(MapExpansion.townSeed(at(0L, 1L), 160u), CatalogWorldBounds.STANDARD).cells
        val bought = MapExpansionEngine.buyMapTile(blank, at(0L, 1L)).done()
        assertEquals(towns.map { it.copy(column = it.column + 256L) }, bought.land.cells)
        assertEquals((1L..towns.size).toList(), bought.buildings.all.map { it.id })
        assertEquals(3, bought.roads?.towns?.size)
        val dry = towns.first()
        val wet = blank.copy(terrain = LandBlockTerrain(water = listOf(LandBlockTerrainRun(dry.row, dry.column + 256L, 1L))))
        assertEquals("not on water", bought.land.cells.drop(1), MapExpansionEngine.buyMapTile(wet, at(0L, 1L)).done().land.cells)
        val real = blank.copy(mapExpansion = MapExpansion.of(listOf(at(0L, 0L)), townSeed = null))
        assertTrue("a real place brings its own", MapExpansionEngine.buyMapTile(real, at(0L, 1L)).done().land.isEmpty)
    }

    // endregion

    // region 2. The tunnel

    private val kanmon = LedgerBorderPortalCatalog.ALL.first()

    private fun handover(token: String? = "cam", speed: Long? = null, power: Int? = null, portal: LedgerBorderPortalSpec = kanmon) = checkNotNull(
        PortalHandover.of(
            portalID = portal.id, fromRegion = portal.fromRegion, toRegion = portal.toRegion, direction = PortalHandover.Direction.UP,
            trainNumber = "Nozomi 1", serviceTier = "nozomi", rollingStockID = "N700S", carCount = 16, crossingTimeSeconds = 5L, delaySeconds = 0L,
            aboardPassengers = PortalHandover.AboardPassengers.EMPTY, cameraFollowToken = token, manualDriveThrottle = power, speedKmh = speed,
        ),
    )

    private fun SeamlessTunnelStep.taken(): SeamlessTunnelTransitionState = (this as SeamlessTunnelStep.Taken).state

    private fun SeamlessTunnelStep.refusal(): SeamlessTunnelTransitionState.Refusal = (this as SeamlessTunnelStep.Refused).refusal

    @Test
    fun theOldRegionIsGoneBeforeTheNextOneLoads() {
        val inside = SeamlessTunnelTransitionState().begin(handover(speed = 300L, power = 2), kanmon, 10L).taken().enterTunnel(12L).taken()
        assertEquals(listOf(RegionID.FUKUOKA), inside.residentRegions)
        assertEquals(SeamlessTunnelTransitionState.Refusal.OldRegionStillResident, inside.beginLoadingTarget(13L).refusal())
        val gone = inside.confirmOldRegionReleased(17L).taken()
        assertTrue(gone.residentRegions.isEmpty() && !gone.mayLoadTargetRegion)
        val loading = gone.beginLoadingTarget(17L).taken()
        assertTrue(loading.mayLoadTargetRegion)
        assertEquals("three seconds over the two", 3L, loading.extendedCruiseSeconds)
        assertEquals(SeamlessTunnelTransitionState.Refusal.TargetRegionNotLoaded, loading.beginExit(18L).refusal())
        val slow = loading.observe(17L + 8L + 58L).taken()
        assertEquals(61L to true, slow.extendedCruiseSeconds to slow.isPastHardLimit)
        assertFalse(loading.observe(17L + 8L + 57L).taken().isPastHardLimit)
        assertEquals(300L, slow.cruiseSpeedKmh)
        val out = slow.confirmTargetRegionLoaded(90L).taken().beginExit(90L).taken()
        val follow = checkNotNull(out.crossing).follow
        val slower = SeamlessTunnelTransitionState.FollowState.of("cam", PortalHandover.Direction.UP, 299L, 2L)!!
        assertEquals(SeamlessTunnelTransitionState.Refusal.FollowStateChanged, out.complete(slower, 95L).refusal())
        val done = out.complete(follow, 95L).taken()
        assertTrue(done.isTerminal)
        assertEquals(listOf(RegionID.JP_SANYO), done.residentRegions)
        assertEquals(68L, done.extendedCruiseSeconds)
        assertEquals(SeamlessTunnelTransitionState(), done.reset().taken())
    }

    @Test
    fun aChangeBeginsOnlyForAFollowedTrainThroughItsPortal() {
        val idle = SeamlessTunnelTransitionState()
        fun refusal(handover: PortalHandover, second: Long = 0L) = idle.begin(handover, kanmon, second).refusal()
        assertEquals(SeamlessTunnelTransitionState.Refusal.NotFollowed, refusal(handover(token = null)))
        assertEquals(SeamlessTunnelTransitionState.Refusal.OverPortalSpeed(300L), refusal(handover(speed = 301L)))
        assertEquals(
            SeamlessTunnelTransitionState.Refusal.HandoverDoesNotCrossPortal, refusal(handover(portal = LedgerBorderPortalCatalog.ALL.last())),
        )
        assertEquals(SeamlessTunnelTransitionState.Refusal.TimeWentBackwards, refusal(handover(), second = -1L))
        assertEquals(SeamlessTunnelTransitionState.Refusal.IllegalTransition(SeamlessTunnelTransitionState.Phase.IDLE), idle.reset().refusal())
        assertEquals(
            SeamlessTunnelTransitionState.Refusal.IllegalTransition(SeamlessTunnelTransitionState.Phase.IDLE),
            idle.abort(SeamlessTunnelTransitionState.AbortReason.LOAD_FAILED, 0L).refusal(),
        )
        val begun = idle.begin(handover(), kanmon, 9L).taken()
        assertEquals(SeamlessTunnelTransitionState.Refusal.TimeWentBackwards, begun.enterTunnel(8L).refusal())
    }

    /** Decision 2183: a state told the time while idle refuses to begin at an earlier one, as every other step does. */
    @Test
    fun anIdleStateDoesNotBeginBeforeTheLastTimeItWasTold() {
        val told = SeamlessTunnelTransitionState().observe(100L).taken()
        for (second in listOf(99L, 50L, -1L)) {
            assertEquals(SeamlessTunnelTransitionState.Refusal.TimeWentBackwards, told.begin(handover(), kanmon, second).refusal())
        }
        assertEquals(100L, told.begin(handover(), kanmon, 100L).taken().lastObservedSeconds)
    }

    @Test
    fun aChangeGivenUpSaysWhichRegionIsLeft() {
        val reason = SeamlessTunnelTransitionState.AbortReason.MEMORY_PRESSURE
        val inside = SeamlessTunnelTransitionState().begin(handover(), kanmon, 0L).taken().enterTunnel(0L).taken()
        assertEquals(listOf(RegionID.FUKUOKA), inside.abort(reason, 0L).taken().residentRegions)
        val gone = inside.confirmOldRegionReleased(1L).taken()
        assertTrue(gone.abort(reason, 1L).taken().residentRegions.isEmpty())
        val aborted = gone.beginLoadingTarget(1L).taken().abort(reason, 1L).taken()
        assertEquals(listOf(RegionID.JP_SANYO), aborted.residentRegions)
        assertEquals(SeamlessTunnelTransitionState.Phase.INSIDE_TUNNEL_LOADING_TARGET, aborted.abortedFrom)
        assertEquals(aborted, SeamlessTunnelTransitionState.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(aborted))))
    }

    /** Swift compares text canonically: the same token written with a composed or a combining mark is the same. */
    @Test
    fun aTokenIsTheSameHoweverItsMarksAreWritten() {
        fun follow(token: String) = SeamlessTunnelTransitionState.FollowState.of(token, PortalHandover.Direction.UP)!!
        assertEquals(follow("\u304C"), follow("\u304B\u3099"))
        assertEquals(follow("\u304C").hashCode(), follow("\u304B\u3099").hashCode())
        assertNotEquals(follow("\u304C"), follow("\u304B"))
        fun crossing(train: String) = SeamlessTunnelTransitionState.Crossing.of("p", RegionID.TAIWAN, RegionID.FUKUOKA, train, follow("c"))!!
        assertEquals(crossing("\u304C"), crossing("\u304B\u3099"))
        assertEquals(crossing("\u304C").hashCode(), crossing("\u304B\u3099").hashCode())
    }

    /** Decision 2183: a state read with the most extra seconds there are stays at the most. */
    @Test
    fun theExtraSecondsStopAtTheMost() {
        val inside = SeamlessTunnelTransitionState().begin(handover(), kanmon, 0L).taken().enterTunnel(0L).taken()
        val text = MultiRegionJson.encode(inside).replace("\"settledExtensionSeconds\":0", "\"settledExtensionSeconds\":${Long.MAX_VALUE}")
        val read = SeamlessTunnelTransitionState.fromJson(MultiRegionJson.parse(text))
        assertEquals(Long.MAX_VALUE, read.extendedCruiseSeconds)
        assertEquals(Long.MAX_VALUE, read.observe(3L).taken().extendedCruiseSeconds)
        val loading = read.confirmOldRegionReleased(3L).taken().beginLoadingTarget(3L).taken()
        assertEquals(Long.MAX_VALUE, loading.settledExtensionSeconds)
        assertTrue(loading.observe(50L).taken().isPastHardLimit)
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun bool(): Boolean = (next() and 1uL) == 1uL

        fun <T> pick(from: List<T>): T = from[int(from.size.toLong()).toInt()]
    }

    private class Digest {
        private val sha = MessageDigest.getInstance("SHA-256")
        private var count = 0

        fun add(line: String) {
            sha.update("$line\n".encodeToByteArray())
            count += 1
        }

        val result: String get() = "$count " + sha.digest().joinToString("") { "%02x".format(it) }
    }

    private fun json(value: JsonValue): String = MultiRegionJson.encode(value)

    private fun read(text: String, decode: (JsonValue) -> JsonValue): String =
        try {
            json(decode(MultiRegionJson.parse(text)))
        } catch (_: MultiRegionDecodingException) {
            "refused"
        }

    private fun size(bounds: CatalogWorldBounds?): String = bounds?.let { "${it.width}x${it.height}" } ?: "nil"

    private fun place(tile: ZoningTile?): String = tile?.let { "${it.row},${it.column}" } ?: "nil"

    /** A refusal with its values alone, as the Swift side writes it. */
    private fun text(error: GameError): String {
        val name = error.javaClass.simpleName
        return name + error.toString().removePrefix(name).replace(Regex("""\w+="""), "").replace(Regex("""\b[A-Z]\w*\("""), "(")
    }

    private fun <T> text(outcome: GameErrorOutcome<T>, done: (T) -> Unit): String = when (outcome) {
        is GameErrorOutcome.Done -> "done".also { done(outcome.value) }
        is GameErrorOutcome.Refused -> text(outcome.error)
    }

    /** Two of each case with a payload, one of each without, each with numbers of its own, in Swift's order. */
    private val gameErrors: List<GameError> = listOf(
        GameError.InvalidMapSize(1L, 2L),
        GameError.InvalidMapSize(3L, 4L),
        GameError.OutOfBounds(CatalogPlanPoint(5L, -5L)),
        GameError.OutOfBounds(CatalogPlanPoint(6L, -6L)),
        GameError.InvalidName,
        GameError.InsufficientFunds(Money(7L), Money(8L)),
        GameError.InsufficientFunds(Money(9L), Money(10L)),
        GameError.UnknownTrain(11L),
        GameError.UnknownTrain(12L),
        GameError.TrainAlreadyPlaced(13L),
        GameError.TrainAlreadyPlaced(14L),
        GameError.TrainNotPlaced(15L),
        GameError.TrainNotPlaced(16L),
        GameError.InvalidTrainPosition,
        GameError.InvalidMovementRate,
        GameError.InvalidContinuation,
        GameError.ClockOverflow,
        GameError.IdsExhausted,
        GameError.InvalidTimetable,
        GameError.UnknownStation(17L),
        GameError.UnknownStation(18L),
        GameError.TrainServiceActive(19L),
        GameError.TrainServiceActive(20L),
        GameError.TrainServiceNotActive(21L),
        GameError.TrainServiceNotActive(22L),
        GameError.NoTimetable(23L),
        GameError.NoTimetable(24L),
        GameError.TrainNotAtFirstStop(25L),
        GameError.TrainNotAtFirstStop(26L),
        GameError.UnknownLine(27L),
        GameError.UnknownLine(28L),
        GameError.InvalidLineStops,
        GameError.InvalidTrainPerformance,
        GameError.InvalidLineDwell,
        GameError.InvalidDispatchPattern,
        GameError.InvalidServiceWindow,
        GameError.InvalidTrainsInService,
        GameError.InvalidServiceDay,
        GameError.InvalidHeadway,
        GameError.TrainOnLine(29L),
        GameError.TrainOnLine(30L),
        GameError.TrainNotOnLine(31L),
        GameError.TrainNotOnLine(32L),
        GameError.InvalidLinePattern,
        GameError.InvalidLineRoutePreference,
        GameError.InvalidLineRuns,
        GameError.UnknownLinePattern(33L),
        GameError.UnknownLinePattern(34L),
        GameError.InvalidTrainLength,
        GameError.UnknownTrackNode(35L),
        GameError.UnknownTrackNode(36L),
        GameError.UnknownTrackEdge(37L),
        GameError.UnknownTrackEdge(38L),
        GameError.InvalidTrackGeometry,
        GameError.TrackNodeInUse(39L),
        GameError.TrackNodeInUse(40L),
        GameError.TrackEdgeInUse(41L),
        GameError.TrackEdgeInUse(42L),
        GameError.TrackTooSteep,
        GameError.TurnoutTooSteep,
        GameError.InvalidTrackStructure,
        GameError.TrackConflict(43L),
        GameError.TrackConflict(44L),
        GameError.TrackTooClose(45L),
        GameError.TrackTooClose(46L),
        GameError.TracksWouldBeTooClose(47L, 48L),
        GameError.TracksWouldBeTooClose(49L, 50L),
        GameError.TrackEdgeHasPlatform(51L),
        GameError.TrackEdgeHasPlatform(52L),
        GameError.TrackEdgeInLineRoute(53L),
        GameError.TrackEdgeInLineRoute(54L),
        GameError.InvalidPlatform,
        GameError.TrackReserved(55L),
        GameError.TrackReserved(56L),
        GameError.TrackClosed(57L),
        GameError.TrackClosed(58L),
        GameError.TrainsShareTrack(59L, 60L),
        GameError.TrainsShareTrack(61L, 62L),
        GameError.InvalidStationDemand,
        GameError.InvalidModeShift,
        GameError.InvalidFareRules,
        GameError.InvalidLoanAmount,
        GameError.LoanNeedsManagement,
        GameError.LoanNeedsLimitedFunds,
        GameError.InvalidTermLoan,
        GameError.InvalidLand,
        GameError.StationDemandFromLand,
        GameError.InvalidTransferGroup,
        GameError.InvalidScenario,
        GameError.TrainTypeUnavailable("ALISHAN"),
        GameError.TrainTypeUnavailable(null),
        GameError.TrainInService(65L),
        GameError.TrainInService(66L),
        GameError.BuildingOverlaps(67L),
        GameError.BuildingOverlaps(68L),
        GameError.BuildingOnTrack(69L),
        GameError.BuildingOnTrack(70L),
        GameError.BuildingOnStation(71L),
        GameError.BuildingOnStation(72L),
        GameError.UnknownPlacedBuilding(73L),
        GameError.UnknownPlacedBuilding(74L),
        GameError.InvalidZoneArea,
        GameError.InvalidTerrain,
        GameError.OnWater(75L, 76L),
        GameError.OnWater(77L, 78L),
        GameError.NeedsShore,
        GameError.InvalidBuildingLook,
        GameError.MuseumAlreadyBuilt(79L),
        GameError.MuseumAlreadyBuilt(80L),
        GameError.SightNeedsTourism,
        GameError.InvalidDrivenRun,
        GameError.OnSteepSlope(81L, 82L),
        GameError.OnSteepSlope(83L, 84L),
        GameError.InvalidGround,
        GameError.GroundNotLoaded,
        GameError.TrackOverWater,
        GameError.StructureTooHigh,
        GameError.FreightNotEnabled,
        GameError.FreightFacilityExists(85L),
        GameError.FreightFacilityExists(86L),
        GameError.NoFreightFacility(87L),
        GameError.NoFreightFacility(88L),
        GameError.BuildingMaterialsNotEnabled,
        GameError.MapExpansionNotEnabled,
        GameError.MapExpansionEnabled,
        GameError.InvalidMapTile,
        GameError.InvalidRidersStep,
        GameError.MapTileOwned,
        GameError.MapTileNotAdjacent,
        GameError.MapExpansionLocked(89L),
        GameError.MapExpansionLocked(90L),
        GameError.MapTileNotOwned(ZoningTile(91L, 3L)),
        GameError.MapTileNotOwned(ZoningTile(92L, 3L)),
        GameError.TourismNotEnabled,
        GameError.UnknownAttraction(93L),
        GameError.UnknownAttraction(94L),
        GameError.AttractionMaxedOut,
        GameError.CityRequestsNotEnabled,
        GameError.UnknownCityRequest(95L),
        GameError.UnknownCityRequest(96L),
        GameError.CityRequestLimitReached(97L),
        GameError.CityRequestLimitReached(98L),
        GameError.DepotIsLineStop(99L),
        GameError.DepotIsLineStop(100L),
        GameError.NotADepot(101L),
        GameError.NotADepot(102L),
        GameError.DepotInUse(103L),
        GameError.DepotInUse(104L),
        GameError.DepotListedTwice(105L),
        GameError.DepotListedTwice(106L),
        GameError.DepotBlocksLine(107L),
        GameError.DepotBlocksLine(108L),
        GameError.StationIsDepot(109L),
        GameError.StationIsDepot(110L),
        GameError.StationIsSignal(111L),
        GameError.StationIsSignal(112L),
        GameError.StationHasCommerce(113L),
        GameError.StationHasCommerce(114L),
        GameError.StationCommerceMaxedOut,
        GameError.NoStationCommerce(115L),
        GameError.NoStationCommerce(116L),
        GameError.StationIsExpanded(117L),
        GameError.StationIsExpanded(118L),
        GameError.StationExpansionMaxedOut,
        GameError.StationTooQuietToExpand(119L),
        GameError.StationTooQuietToExpand(120L),
        GameError.StationNotFullToExpand,
        GameError.LineAlreadyAcquired,
        GameError.InvalidAcquisition,
        GameError.RoadsNotEnabled,
        GameError.RoadsEnabled,
        GameError.InvalidRoads,
        GameError.StationOnRoad(121L),
        GameError.StationOnRoad(122L),
        GameError.RoadTooFar,
        GameError.UnknownBusRoute(123L),
        GameError.UnknownBusRoute(124L),
        GameError.InvalidBusRoute,
        GameError.BusStopOffRoad,
        GameError.BusStopsNotConnected(125L),
        GameError.BusStopsNotConnected(126L),
        GameError.RoadTooSteep(127L, 128L),
        GameError.RoadTooSteep(129L, 130L),
        GameError.NotOwnRoad(131L, 132L),
        GameError.NotOwnRoad(133L, 134L),
        GameError.RoadInUse(135L),
        GameError.RoadInUse(136L),
        GameError.TrainCannotClimb(137L),
        GameError.TrainCannotClimb(138L),
        GameError.TrackSystemMismatch(139L),
        GameError.TrackSystemMismatch(140L),
        GameError.TrainTrackMismatch(141L),
        GameError.TrainTrackMismatch(142L),
        GameError.TrainGaugeMismatch(143L),
        GameError.TrainGaugeMismatch(144L),
        GameError.UnknownCableway(145L),
        GameError.UnknownCableway(146L),
        GameError.InvalidCableway,
        GameError.UnknownFerryRoute(147L),
        GameError.UnknownFerryRoute(148L),
        GameError.InvalidFerryRoute,
        GameError.PierNotBesideWater(149L, 150L),
        GameError.PierNotBesideWater(151L, 152L),
        GameError.UnknownAirRoute(153L),
        GameError.UnknownAirRoute(154L),
        GameError.InvalidAirRoute,
        GameError.AirRouteAlreadyBought,
        GameError.RunwayTooShort(155L, ApronAircraftSize.entries[156 % 4]),
        GameError.RunwayTooShort(157L, ApronAircraftSize.entries[158 % 4]),
        GameError.InvalidMelody,
        GameError.TooManyMelodies,
        GameError.UnknownPlayerMelody(159L),
        GameError.UnknownPlayerMelody(160L),
    )

    /** Those of decision 1854: not in [gameErrors], whose sweep's digest was worked out in Swift before them. */
    private val undergroundErrors: List<GameError> = listOf(
        GameError.InvalidUndergroundMall,
        GameError.UndergroundMallOverlaps(161L),
        GameError.UndergroundMallNearTunnel(162L),
        GameError.StationHasNoUndergroundAccess(163L),
        GameError.UnknownUndergroundMall(164L),
        GameError.InvalidVerticalLink,
        GameError.StationLevelMissing(165L, StationLevelKind.B2),
        GameError.VerticalLinkLimitReached(166L),
        GameError.StationHasUnderground(167L),
    )

    @Test
    fun placeAndErrorSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2174_01uL)
        val numbers = listOf(
            Long.MIN_VALUE, -1_800_000_001L, -1_800_000_000L, -900_000_001L, -900_000_000L, -1L, 0L, 1L, 250_330_000L, 899_999_999L, 900_000_000L,
            900_000_001L, 1_799_999_999L, 1_800_000_000L, 1_800_000_001L, Long.MAX_VALUE,
        )
        fun readAnchor(text: String) = read(text) { GeoAnchorEngine.toJson(GeoAnchorEngine.fromJson(it)) }
        fun anchor(a: Long, o: Long) {
            val made = GeoAnchor.create(a, o)?.let { json(GeoAnchorEngine.toJson(it)) } ?: "nil"
            digest.add("a $a $o $made " + readAnchor("{\"latitude\":$a,\"longitude\":$o}"))
        }
        for (a in numbers) for (o in numbers) anchor(a, o)
        repeat(20_000) {
            val a = rng.int(2_000_000_001L) - 1_000_000_000L
            anchor(a, rng.int(4_000_000_001L) - 2_000_000_000L)
        }
        for (s in listOf(
            "{}", "[]", "{\"latitude\":1}", "{\"longitude\":1}", "{\"latitude\":null,\"longitude\":1}", "{\"latitude\":\"1\",\"longitude\":1}",
            "{\"latitude\":1,\"longitude\":2,\"height\":3}",
        )) {
            digest.add("j " + readAnchor(s))
        }

        val most = CatalogWorldBounds.MAXIMUM_SIDE
        digest.add("b ${size(WorldBoundsEngine.MAXIMUM)} ${size(CatalogWorldBounds.STANDARD)} $most")
        fun readBounds(text: String) = read(text) { WorldBoundsEngine.toJson(WorldBoundsEngine.fromJson(it)) }
        fun bounds(w: Long, h: Long) {
            var made = ""
            val how = text(WorldBoundsEngine.create(w, h)) { made = json(WorldBoundsEngine.toJson(it)) }
            digest.add("w ${WorldBoundsEngine.isValidSide(w)} $how $made " + readBounds("{\"width\":$w,\"height\":$h}"))
        }
        val sides = listOf(Long.MIN_VALUE, -1L, 0L, 1L, 2L, 4_096L, 1L shl 20, most - 1L, most, most + 1L, Long.MAX_VALUE)
        for (w in sides) for (h in sides) bounds(w, h)
        repeat(20_000) {
            val w = rng.int(most + most / 4L) - most / 8L
            bounds(w, rng.int(most + most / 4L) - most / 8L)
        }
        for (s in listOf("{}", "{\"width\":5}", "{\"height\":5}", "{\"width\":5,\"height\":null}", "{\"width\":5,\"height\":[6]}")) {
            digest.add("j " + readBounds(s))
        }
        repeat(20_000) {
            val w = 1L + rng.int(most)
            val h = 1L + rng.int(most)
            val xs = listOf(-1L, 0L, w - 1L, w, rng.int(w), Long.MIN_VALUE, Long.MAX_VALUE)
            val ys = listOf(-1L, 0L, h - 1L, h, rng.int(h), Long.MIN_VALUE, Long.MAX_VALUE)
            val x = rng.pick(xs)
            val y = rng.pick(ys)
            digest.add("c $x $y ${WorldBoundsEngine.contains(CatalogWorldBounds(w, h), CatalogPlanPoint(x, y))}")
        }

        for (error in gameErrors) digest.add("e " + text(error))
        gameErrors.forEachIndexed { i, a -> gameErrors.forEachIndexed { j, c -> if ((a == c) != (i == j)) digest.add("same $i $j") } }
        digest.add("n ${gameErrors.toSet().size}")
        assertEquals("60604 e8198d340ab2651eebb57c945b13f1da3129f3e3f5514ce746582ca86d4e4034", digest.result)
    }

    private fun fold(items: List<List<Long>>): String {
        var hash = 14_695_981_039_346_656_037uL
        for (item in items) for (value in item) hash = (hash xor value.toULong()) * 1_099_511_628_211uL
        return "${items.size}:$hash"
    }

    private fun runs(runs: List<LandBlockTerrainRun>) = fold(runs.map { listOf(it.row, it.column, it.count) })

    private fun cells(cells: List<LandBlockPosition>) = fold(cells.map { listOf(it.row, it.column) })

    private fun blocks(blocks: List<LandBlock>) = fold(blocks.map { listOf(it.row, it.column) })

    private fun dump(w: MapRulesWorld): String {
        val land = fold(w.land.cells.map { listOf(it.row, it.column, it.use.ordinal.toLong(), it.residents, it.jobs) })
        val city = fold(
            w.buildings.all.map {
                val cell = it.cells.first()
                listOf(it.id, cell.row, cell.column, it.use.ordinal.toLong(), it.density.rawValue, if (it.kind == CityBuildingKind.CITY) 0L else 1L)
            },
        )
        val mix = w.cityDemand?.baseline?.let { "${it.shopJobs}/${it.workJobs}" } ?: "nil"
        val roads = w.roads?.let { "${cells(it.cells.sorted())} ${cells(it.towns)} ${blocks(it.readBlocks.sorted())}" } ?: "nil"
        val sale = MapExpansionEngine.mapTilesForSale(w).joinToString(";") { place(it) }
        return "${size(w.bounds)} ${w.geoAnchor?.let { json(GeoAnchorEngine.toJson(it)) } ?: "nil"} ${size(w.geoAnchorBounds)} ${w.wholeMapOpen} " +
            "${w.mapExpansion?.let { json(it.toJson()) } ?: "nil"} ${w.economy.balance.amount} ${MultiRegionJson.encode(w.accounts.assets)} " +
            "${MultiRegionJson.encode(w.accounts.capitalDays)} ${w.landBlocks?.let(::blocks) ?: "nil"} ${runs(w.terrain.water)} ${runs(w.terrain.steep)} " +
            "$roads $land $city $mix [$sale] ${MapGrowthEngine.problem(w) ?: "ok"} | ${MapExpansionEngine.problem(w) ?: "ok"}"
    }

    private fun genSide(rng: SplitMix64): Long = when (rng.int(3L)) {
        0L -> (1L + rng.int(4L)) * tile
        1L -> 65_536L * (4L + rng.int(60L))
        else -> 200_000L + rng.int(4L * tile)
    }

    private fun genBounds(rng: SplitMix64): CatalogWorldBounds {
        val width = genSide(rng)
        return CatalogWorldBounds(width, genSide(rng))
    }

    private fun genPoint(rng: SplitMix64, area: DistanceDemandTileArea): CatalogPlanPoint {
        val x = area.minX + rng.int(area.maxX - area.minX)
        return CatalogPlanPoint(x, area.minY + rng.int(area.maxY - area.minY))
    }

    private fun genTile(rng: SplitMix64, world: MapRulesWorld): ZoningTile {
        val row = rng.int(MapExpansionEngine.mapTileRows(world))
        return ZoningTile(row, rng.int(MapExpansionEngine.mapTileColumns(world)))
    }

    private fun genWorld(rng: SplitMix64): Pair<MapRulesWorld, ZoningTile> {
        val bounds = genBounds(rng)
        val bare = MapRulesWorld(bounds, clock = GameTime(rng.int(90_000_000L)))
        val home = genTile(rng, bare)
        fun somewhere() = if (rng.int(12L) == 0L) genTile(rng, bare) else home
        val stations = (1L..rng.int(5L)).map { DistanceDemandStation(it, genPoint(rng, MapExpansionEngine.mapArea(bare, somewhere()))) }
        val lines = (1L..rng.int(3L)).map {
            val p = genPoint(rng, MapExpansionEngine.mapArea(bare, somewhere()))
            val length = 2_000L + rng.int(60_000L)
            val q = if (rng.bool()) {
                CatalogPlanPoint(if (p.x + length < bounds.width) p.x + length else p.x - length, p.y)
            } else {
                CatalogPlanPoint(p.x, if (p.y + length < bounds.height) p.y + length else p.y - length)
            }
            listOf(p, q)
        }
        val balance = if (rng.int(3L) == 0L) rng.int(5_000_000_000L) else 1_000_000_000_000L + rng.int(1L shl 40)
        val economy = GameEconomy(Money(balance), unlimitedFunds = rng.int(8L) == 0L)
        val managed = rng.int(4L) != 0L
        val modifiers = when {
            rng.int(5L) != 0L -> WorldRuleModifiers.STANDARD
            rng.bool() -> WorldRuleModifiers.SANDBOX
            else -> WorldRuleModifiers(constructionCostMultiplierPermille = 1_337L)
        }
        val assets = (1L..rng.int(4L)).map {
            val track = rng.int(3L) == 0L
            val owner = rng.int(30L)
            AssetRecord(
                if (track) BuildingSaleAssetKind.TRACK else BuildingSaleAssetKind.MAP_TILE, owner, acquired = GameTime.ZERO, cost = Money(rng.int(1_000L)),
            )
        }
        val outside = rng.bool()
        val land = if (rng.bool()) LandEngine.towns(rng.next().toUInt(), bounds) else CityLand()
        val cityBuildings = rng.bool()
        val demand = if (rng.bool()) CityDemand(LandEngine.mix(land.cells)) else null
        val footprints = rng.bool()
        val areaBuyOut = rng.int(3L) == 0L
        fun rectangles(): List<LandBlockPosition> {
            val found = ArrayList<LandBlockPosition>()
            repeat(rng.int(8L).toInt()) {
                val at = genTile(rng, bare)
                val row = rng.int(200L) + at.row * 256L + 28L
                val column = rng.int(200L) + at.column * 256L + 28L
                val height = 1L + rng.int(12L)
                val width = 1L + rng.int(50L)
                for (i in 0L until height) for (j in 0L until width) found.add(LandBlockPosition(row + i, column + j))
            }
            return found
        }
        val water = rectangles()
        val terrain = LandBlockTerrain.of(water, rectangles())
        var roads = if (rng.bool()) RoadGrid() else null
        var read: List<LandBlock>? = null
        if (rng.bool()) {
            val rows = LandBlocksEngine.blockRows(bounds)
            val columns = LandBlocksEngine.blockColumns(bounds)
            read = (0L until rows).flatMap { row ->
                (0L until columns).filter { rng.int(3L) == 0L || row == rows - 1L || it == columns - 1L }.map { LandBlock(row, it) }
            }
            roads = roads?.copy(readBlocks = read.filter { (it.row + it.column) % 2L == 0L }.toSet())
        }
        var zones = Zoning()
        if (rng.int(3L) == 0L) {
            val at = somewhere()
            val row = minOf(at.row * 256L + 7L, LandBlocksEngine.rows(bounds) - 1L)
            zones = Zoning((0L until 3L).map { ZoningCell(row, at.column * 256L + it, ZoningZone.RESIDENTIAL) })
        }
        return bare.copy(
            economy = economy, accounts = AssetsAccounts(managed = managed, assets = assets), ruleModifiers = modifiers, land = land, landBlocks = read,
            terrain = terrain, roads = roads, cityBuildings = cityBuildings,
            buildings = if (cityBuildings) CityBuildings.fitting(land.cells.map(LandEngine::buildingCell)) else CityBuildings.EMPTY,
            cityDemand = demand, stations = stations, outsideConnections = outside, trackNodes = lines.flatten(), trackLines = lines,
            cityFootprints = footprints, areaBuyOut = areaBuyOut, zones = zones,
        ) to home
    }

    private fun genBuilding(rng: SplitMix64, world: MapRulesWorld): BuildingSalePlacedBuilding {
        val area = MapExpansionEngine.mapArea(world, genTile(rng, world))
        val kind = rng.pick(CityPlacedBuildingKind.entries)
        val x = minOf(area.maxX - 9_000L, area.minX + tile / 2L + rng.int(100_000L) - 50_000L)
        val y = minOf(area.maxY - 9_000L, area.minY + tile / 2L + rng.int(100_000L) - 50_000L)
        return BuildingSalePlacedBuilding(world.placedBuildings.size + 1L, kind, CityPlanPoint(x, y))
    }

    private fun genExpansion(rng: SplitMix64, rows: Long, columns: Long): MapExpansion {
        val owned = ArrayList<ZoningTile>()
        for (row in 0L until rows) for (column in 0L until columns) if (rng.int(4L) != 0L) owned.add(ZoningTile(row, column))
        if (rng.int(6L) == 0L) {
            val row = rng.int(rows + 2L) - 1L
            owned.add(ZoningTile(row, rng.int(columns)))
        }
        val raw = rng.int(5L) == 0L
        val best = if (rng.int(10L) == 0L) -rng.int(300_000L) else rng.int(3_000_000L)
        val seed = if (rng.bool()) rng.next().toUInt() else null
        val step = rng.pick(listOf(1L, 46_000L, 100_000L, 1L shl 32, 0L, -5L, (1L shl 32) + 1L))
        val granted = rng.int(4L)
        if (!raw) return MapExpansion.of(owned, best, seed, step, granted)
        val list = owned.reversed().joinToString(",") { "[${it.row},${it.column}]" }
        return MapExpansion.fromJson(MultiRegionJson.parse("{\"owned\":[$list],\"bestDayRiders\":$best,\"granted\":${granted + 1L}}"))
    }

    @Test
    fun mapSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2174_02uL)
        repeat(8_000) {
            val rows = 1L + rng.int(3L)
            val e = genExpansion(rng, rows, 1L + rng.int(3L))
            val row = rng.int(5L) - 1L
            val at = ZoningTile(row, rng.int(5L) - 1L)
            val count = rng.int(12L)
            digest.add(
                "e ${json(e.toJson())} ${e.bought} ${e.allowance} ${e.nextPrice.amount} ${e.owns(at)} ${e.ridersNeeded(count)} " +
                    MapExpansion.neighbours(at).joinToString(";") { place(it) } + " ${MapExpansion.townSeed(at, rng.next().toUInt())}",
            )
        }
        val fields = listOf(
            "\"owned\":[]", "\"owned\":[[0,1],[0,0]]", "\"owned\":[[1]]", "\"owned\":[[1,2,3]]", "\"owned\":null", "\"owned\":[[2,-3]]",
        )
        val extras = listOf("") + listOf(
            "bestDayRiders" to "null", "bestDayRiders" to "0", "bestDayRiders" to "-4", "townSeed" to "null", "townSeed" to "0",
            "townSeed" to "4294967295", "townSeed" to "4294967296", "townSeed" to "-1", "ridersStep" to "0", "ridersStep" to "1",
            "ridersStep" to "100000", "ridersStep" to "4294967296", "ridersStep" to "4294967297", "granted" to "0", "granted" to "1",
            "granted" to "9", "granted" to "null",
        ).map { (key, value) -> ",\"$key\":$value" }
        for (owned in fields) for (more in extras) digest.add("j " + read("{$owned$more}") { MapExpansion.fromJson(it).toJson() })
        repeat(20_000) {
            val old = genBounds(rng)
            val width = old.width + rng.int(3L) * rng.int(200_000L)
            val larger = CatalogWorldBounds(width, old.height + rng.int(3L) * rng.int(200_000L))
            val x = rng.int(3L * tile) - tile / 2L
            val y = rng.int(3L * tile) - tile / 2L
            val row = rng.int(2_000L)
            val column = rng.int(2_000L)
            digest.add(
                "c ${MapExpansion.rows(old)} ${MapExpansion.columns(old)} ${place(MapExpansion.tile(CatalogPlanPoint(x, y)))} " +
                    "${place(MapExpansion.tileOfCell(row, column))} ${blocks(MapGrowthEngine.blocksCut(old, larger).sorted())}",
            )
            fun near(): CatalogPlanPoint = (rng.int(40L) - 5L).let { CatalogPlanPoint(it, rng.int(40L) - 5L) }
            val p = near()
            val q = near()
            digest.add("t ${MapExpansionEngine.segmentTouches(p, q, minX = 10L, minY = 8L, maxX = 10L + rng.int(12L), maxY = 20L)}")
        }
        for (n in 0 until 700) {
            var (w, home) = genWorld(rng)
            digest.add("w $n ${dump(w)}")
            for (i in 0 until 14) {
                val drawn = rng.int(16L)
                val op = if (i == 0) 3L else drawn
                var note = ""
                val rows = MapExpansionEngine.mapTileRows(w)
                val columns = MapExpansionEngine.mapTileColumns(w)
                when (op) {
                    0L -> {
                        val dw = if (rng.int(4L) == 0L) -1L else rng.int(3L) * rng.int(700_000L)
                        val dh = rng.int(3L) * rng.int(700_000L)
                        note = text(MapGrowthEngine.growMap(w, CatalogWorldBounds(w.bounds.width + dw, w.bounds.height + dh))) { w = it }
                    }
                    1L -> {
                        val latitude = rng.int(1_800_000_001L) - 900_000_000L
                        w = GeoAnchorEngine.setGeoAnchor(w, if (rng.int(4L) == 0L) null else GeoAnchor.create(latitude, 1_214_000_000L))
                    }
                    2L -> if (rng.int(3L) == 0L) note = text(MapGrowthEngine.openWholeMap(w)) { w = it }
                    3L -> {
                        var tiles = listOf(home)
                        if (rng.int(3L) == 0L) tiles = tiles + MapExpansion.neighbours(home).filter { rng.bool() }
                        if (rng.int(12L) == 0L) tiles = tiles + home
                        if (rng.int(20L) == 0L) tiles = emptyList()
                        val seed = if (rng.int(3L) != 0L) rng.next().toUInt() else null
                        val step = if (rng.int(4L) == 0L) rng.pick(listOf(0L, 1L, 5_000L, 1L shl 32, (1L shl 32) + 1L)) else 100_000L
                        note = text(MapExpansionEngine.enableMapExpansion(w, tiles, seed, step)) { w = it }
                    }
                    in 4L..8L -> {
                        val sale = MapExpansionEngine.mapTilesForSale(w)
                        val at = if (sale.isEmpty() || rng.int(4L) == 0L) {
                            val row = rng.int(rows + 2L) - 1L
                            ZoningTile(row, rng.int(columns))
                        } else {
                            rng.pick(sale)
                        }
                        val quote = MapExpansionEngine.mapTileQuote(w, at)?.let {
                            "${place(it.tile)} ${it.price.amount} ${it.ridersNeeded} ${it.bestDayRiders} ${it.outsideConnectionsLost} ${it.isUnlocked}"
                        } ?: "nil"
                        val passing = rng.bool()
                        note = "${place(at)} $quote ${MapExpansionEngine.isOnMap(w, at)} ${MapExpansionEngine.ownsMapTile(w, at)} " +
                            text(MapExpansionEngine.buyMapTile(w, at, passing)) { w = it }
                    }
                    9L, 10L -> {
                        val day = rng.int(40L)
                        if (rng.int(4L) != 0L) w = w.copy(days = w.days + GameGoalDay(day, rng.int(1_500_000L)))
                        w = MapExpansionEngine.recordBestDay(w, day)
                    }
                    11L -> w = w.copy(placedBuildings = w.placedBuildings + genBuilding(rng, w))
                    12L -> w = w.copy(placedBuildings = w.placedBuildings.dropLast(1))
                    13L -> note = MapExpansionEngine.problem(w, genExpansion(rng, rows, columns)) ?: "ok"
                    else -> {
                        val world = w
                        fun any(): CatalogPlanPoint = rng.int(world.bounds.width).let { CatalogPlanPoint(it, rng.int(world.bounds.height)) }
                        val line = (1L..rng.int(4L)).map { any() }
                        val e = genExpansion(rng, rows, columns)
                        val p = any()
                        val q = any()
                        val cellRows = p.y / 4_096L..maxOf(p.y, q.y) / 4_096L
                        val cellColumns = p.x / 4_096L..maxOf(p.x, q.x) / 4_096L
                        note = "${place(MapExpansionEngine.firstTileNotOwned(w, line))} ${place(MapExpansionEngine.firstTileNotOwned(w, line, e))} " +
                            "${MapExpansionEngine.ownsGround(w, p)} ${place(MapExpansionEngine.firstTileNotOwned(w, p.x, p.y, q.x, q.y))} " +
                            place(MapExpansionEngine.firstTileNotOwned(w, cellRows, cellColumns))
                    }
                }
                digest.add("o $n $i $op $note ${dump(w)}")
            }
        }
        val plain = MapRulesWorld(CatalogWorldBounds(5L * tile - 77L, 4L * tile))
        repeat(20_000) {
            val e = genExpansion(rng, 4L, 5L)
            val line = e.owned.filter { MapExpansionEngine.isOnMap(plain, it) }.take(2).map { genPoint(rng, MapExpansionEngine.mapArea(plain, it)) }
            digest.add("l ${place(MapExpansionEngine.firstTileNotOwned(plain, line, e))}")
        }
        assertEquals("78608 c17a3839276981120108b20ec21b0e79bddb66b239d2e55a783007c726ec74f0", digest.result)
    }

    private fun text(refusal: SeamlessTunnelTransitionState.Refusal): String = when (refusal) {
        is SeamlessTunnelTransitionState.Refusal.IllegalTransition -> "illegal ${refusal.from.rawValue}"
        SeamlessTunnelTransitionState.Refusal.OldRegionStillResident -> "resident"
        SeamlessTunnelTransitionState.Refusal.TargetRegionNotLoaded -> "notLoaded"
        SeamlessTunnelTransitionState.Refusal.HandoverDoesNotCrossPortal -> "portal"
        SeamlessTunnelTransitionState.Refusal.NotFollowed -> "notFollowed"
        is SeamlessTunnelTransitionState.Refusal.OverPortalSpeed -> "speed ${refusal.limitKmh}"
        SeamlessTunnelTransitionState.Refusal.FollowStateChanged -> "changed"
        SeamlessTunnelTransitionState.Refusal.TimeWentBackwards -> "backwards"
    }

    private fun dump(s: SeamlessTunnelTransitionState): String =
        "${json(s.toJson())} ${s.isTerminal} ${s.mayLoadTargetRegion} ${s.residentRegions.map { "\"${it.rawValue}\"" }} ${s.cruiseSpeedKmh ?: "nil"} " +
            "${s.extendedCruiseSeconds} ${s.isCruiseExtended} ${s.isPastHardLimit}"

    private fun genFollow(rng: SplitMix64): SeamlessTunnelTransitionState.FollowState? {
        val token = rng.pick(listOf(null, "cam-1", "\u304C/\u00E9", "\u304B\u3099/e\u0301", "", "\u5217\u8ECA\"7\""))
        val way = if (rng.bool()) PortalHandover.Direction.UP else PortalHandover.Direction.DOWN
        val speed = rng.pick(listOf(null, 0L, 260L, 285L, 300L, 301L, 2_000L, 2_001L, -1L))
        val notches = listOf(null, 0L, 1L, 7L, -1L)
        val power = rng.pick(notches)
        return SeamlessTunnelTransitionState.FollowState.of(token, way, speed, power, rng.pick(notches))
    }

    @Test
    fun tunnelSweepMatchesSwift() {
        val digest = Digest()
        val rng = SplitMix64(2174_03uL)
        val phases = SeamlessTunnelTransitionState.Phase.entries
        val reasons = SeamlessTunnelTransitionState.AbortReason.entries
        for (phase in phases) digest.add("p ${phase.rawValue}")
        for (reason in reasons) digest.add("p ${reason.rawValue}")
        repeat(20_000) {
            val f = genFollow(rng)
            val g = genFollow(rng)
            digest.add("f " + (f?.let { json(it.toJson()) + " ${it.isFollowed}" } ?: "nil") + " ${f == g}")
            if (f == null) return@repeat
            val from = rng.pick(RegionID.entries)
            val to = rng.pick(RegionID.entries)
            val id = rng.pick(listOf("", "portal-kanmon", "\u304C"))
            val train = rng.pick(listOf("", "\u306E\u305E\u307F1", "\u304B\u3099"))
            digest.add("x " + (SeamlessTunnelTransitionState.Crossing.of(id, from, to, train, f)?.let { json(it.toJson()) } ?: "nil"))
            val c = rng.int(4L) - 1L
            val e = rng.int(4L) - 1L
            digest.add("g " + (SeamlessTunnelTransitionState.Budget.of(c, e, rng.int(6L) - 1L)?.let { json(it.toJson()) } ?: "nil"))
        }
        for (n in 0 until 3_000) {
            var s = SeamlessTunnelTransitionState(
                if (rng.bool()) {
                    SeamlessTunnelTransitionState.Budget.STANDARD
                } else {
                    val release = rng.int(5L)
                    val load = rng.int(20L)
                    SeamlessTunnelTransitionState.Budget.of(release, load, rng.int(30L))!!
                },
            )
            var now = if (rng.int(8L) == 0L) Long.MAX_VALUE - 400L else rng.int(1_000L)
            for (i in 0 until 16) {
                if (rng.int(12L) == 0L) {
                    now -= rng.int(9L)
                } else {
                    now += rng.int(if (rng.int(6L) == 0L) 90L else 9L)
                    if (now < 0L) now = Long.MAX_VALUE
                }
                var op = rng.int(12L)
                if (op >= 5L) {
                    op = when (s.phase) {
                        SeamlessTunnelTransitionState.Phase.IDLE -> 0L
                        SeamlessTunnelTransitionState.Phase.PRELOADING -> 1L
                        SeamlessTunnelTransitionState.Phase.INSIDE_TUNNEL_RELEASING_OLD -> if (s.oldRegionReleased) 3L else 2L
                        SeamlessTunnelTransitionState.Phase.INSIDE_TUNNEL_LOADING_TARGET -> if (s.targetRegionLoaded) 12L else 4L
                        SeamlessTunnelTransitionState.Phase.EXITING_TUNNEL -> 13L
                        SeamlessTunnelTransitionState.Phase.COMPLETED, SeamlessTunnelTransitionState.Phase.ABORTED ->
                            if (rng.int(3L) == 0L) 16L else 14L
                    }
                } else if (op == 4L && rng.bool()) {
                    op = 15L
                }
                val step = when (op) {
                    0L -> {
                        val p = rng.pick(LedgerBorderPortalCatalog.ALL)
                        val q = if (rng.int(8L) == 0L) rng.pick(LedgerBorderPortalCatalog.ALL) else p
                        val back = rng.bool()
                        val token = rng.pick(listOf("cam", null, "\u304C"))
                        val speed = rng.pick(listOf(null, 200L, 270L, 290L, 320L))
                        val power = rng.pick(listOf(null, 0, 3))
                        val handover = PortalHandover.of(
                            portalID = p.id, fromRegion = if (back) p.toRegion else p.fromRegion, toRegion = if (back) p.fromRegion else p.toRegion,
                            direction = if (rng.bool()) PortalHandover.Direction.UP else PortalHandover.Direction.DOWN,
                            trainNumber = "\u306E\u305E\u307F$n", serviceTier = "nozomi", rollingStockID = "N700S", carCount = 16,
                            crossingTimeSeconds = 5L, delaySeconds = 0L, aboardPassengers = PortalHandover.AboardPassengers.EMPTY,
                            cameraFollowToken = token, manualDriveThrottle = power, speedKmh = speed,
                        )!!
                        s.begin(handover, q, if (rng.int(20L) == 0L) -1L else now)
                    }
                    1L -> s.enterTunnel(now)
                    2L -> s.confirmOldRegionReleased(now)
                    3L -> s.beginLoadingTarget(now)
                    4L -> s.confirmTargetRegionLoaded(now)
                    12L -> s.beginExit(now)
                    13L -> {
                        var arriving = s.crossing!!.follow
                        if (arriving.cameraFollowToken == "\u304C") {
                            arriving = SeamlessTunnelTransitionState.FollowState.of(
                                "\u304B\u3099", arriving.direction, arriving.speedKmh, arriving.manualDriveThrottle,
                            )!!
                        }
                        if (rng.int(4L) == 0L) arriving = genFollow(rng) ?: arriving
                        s.complete(arriving, now)
                    }
                    14L -> s.observe(now)
                    15L -> s.abort(rng.pick(reasons), now)
                    else -> s.reset()
                }
                val how = when (step) {
                    is SeamlessTunnelStep.Taken -> "done".also { s = step.state }
                    is SeamlessTunnelStep.Refused -> text(step.refusal)
                }
                digest.add("s $n $i $op $now $how ${dump(s)}")
            }
        }
        val names = phases.map { it.rawValue } + "parked"
        val crossing = "{\"portalID\":\"p\",\"fromRegion\":\"taiwan\",\"toRegion\":\"jp-sanyo\",\"trainNumber\":\"1\"," +
            "\"follow\":{\"direction\":\"up\",\"speedKmh\":90}}"
        val crossings = List(5) { crossing } + listOf("null", crossing.replace("jp-sanyo", "taiwan"), crossing.replace("90", "-1"), "{}")
        val budgets = listOf(
            "null", "{\"releaseSeconds\":1,\"loadSeconds\":2,\"hardLimitSeconds\":3}", "{\"releaseSeconds\":-1,\"loadSeconds\":2,\"hardLimitSeconds\":3}",
            "{\"releaseSeconds\":1}",
        )
        repeat(60_000) {
            val parts = arrayListOf("\"phase\":\"${rng.pick(names)}\"")
            if (rng.int(6L) != 0L) parts.add("\"crossing\":" + rng.pick(crossings))
            if (rng.bool()) parts.add("\"budget\":" + rng.pick(budgets.take(if (rng.int(8L) == 0L) 4 else 2)))
            for (key in listOf("oldRegionReleased", "targetRegionLoaded")) {
                if (rng.int(4L) == 0L) continue
                val value = when {
                    rng.int(40L) == 0L -> "1"
                    rng.int(20L) == 0L -> "null"
                    else -> "${rng.int(3L) != 0L}"
                }
                parts.add("\"$key\":$value")
            }
            if (rng.bool()) parts.add("\"phaseEnteredAtSeconds\":${rng.int(12L) - 1L}")
            if (rng.int(4L) != 0L) parts.add("\"lastObservedSeconds\":${rng.int(60L) - 1L}")
            if (rng.int(3L) == 0L) parts.add("\"settledExtensionSeconds\":${rng.int(5L) - 1L}")
            if (rng.bool()) parts.add("\"abortReason\":\"${if (rng.int(20L) == 0L) "bored" else rng.pick(reasons).rawValue}\"")
            if (rng.bool()) parts.add("\"abortedFrom\":\"${rng.pick(names)}\"")
            val read = try {
                SeamlessTunnelTransitionState.fromJson(MultiRegionJson.parse(parts.joinToString(",", "{", "}")))
            } catch (_: MultiRegionDecodingException) {
                null
            }
            digest.add("j ${read?.let(::dump) ?: "refused"}")
        }
        assertEquals("140343 777b175ff4af7ca5abf2450579e996c08662ffc022a8f605e81d55995c71c690", digest.result)
    }

    /** Decision 2183's edges, where the source before it stopped the program: the time told while idle, and nearly the most extra seconds. */
    @Test
    fun tunnelEdgesMatchSwift() {
        val digest = Digest()
        val rng = SplitMix64(2183_02uL)
        val portal = LedgerBorderPortalCatalog.ALL[0]
        val handover = PortalHandover.of(
            portalID = portal.id, fromRegion = portal.fromRegion, toRegion = portal.toRegion, direction = PortalHandover.Direction.UP,
            trainNumber = "1", serviceTier = "nozomi", rollingStockID = "N700S", carCount = 16, crossingTimeSeconds = 5L, delaySeconds = 0L,
            aboardPassengers = PortalHandover.AboardPassengers.EMPTY, cameraFollowToken = "cam",
        )!!
        for (n in 0 until 4_000) {
            var s = SeamlessTunnelTransitionState()
            val told = rng.int(200L)
            for (k in 0L until rng.int(3L)) s = s.observe(told + k).taken()
            val at = rng.int(400L) - 100L
            val begun = s.begin(handover, portal, at)
            val how = when (begun) {
                is SeamlessTunnelStep.Taken -> "done".also { s = begun.state }
                is SeamlessTunnelStep.Refused -> text(begun.refusal)
            }
            digest.add("b $n $at $how ${dump(s)}")
            if (how != "done") continue
            s = s.enterTunnel(at).taken()
            val kept = rng.pick(listOf(Long.MAX_VALUE, Long.MAX_VALUE - 1L, Long.MAX_VALUE - 9L, Long.MAX_VALUE - 40L, 0L))
            val said = json(s.toJson()).replace("\"settledExtensionSeconds\":0", "\"settledExtensionSeconds\":$kept")
            s = SeamlessTunnelTransitionState.fromJson(MultiRegionJson.parse(said))
            var now = at
            for (step in 0 until 4) {
                now += rng.int(30L)
                if (rng.int(5L) == 0L) s = s.observe(now).taken()
                s = when (step) {
                    0 -> s.confirmOldRegionReleased(now)
                    1 -> s.beginLoadingTarget(now)
                    2 -> s.confirmTargetRegionLoaded(now)
                    else -> s.beginExit(now)
                }.taken()
                digest.add("s $n $step $now ${dump(s)}")
            }
        }
        assertEquals("13072 676871956bc123dd6718ff914bd1b541e44c201b4b75b96f06c75b4834c77799", digest.result)
    }

    // endregion
}
