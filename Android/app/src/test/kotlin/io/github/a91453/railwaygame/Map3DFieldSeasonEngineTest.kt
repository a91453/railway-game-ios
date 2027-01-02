package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFarGroundEngine.GroundKind
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.HalfMonth
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.Region
import io.github.a91453.railwaygame.Map3DFieldSeasonEngine.TaiwanSubZone
import io.github.a91453.railwaygame.Map3DStreetLightEngine.NorthernGroundSeason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2582 (H3 + H2 + H10): 1:1 parity and 5-point bug-hunt audit for
 * [Map3DFieldSeasonEngine] and Rovaniemi seasonal weather in [NightStreets3D],
 * held directly against `Map3DFieldSeason.swift` and `Map3DNorthernMap.swift`.
 */
class Map3DFieldSeasonEngineTest {
    private val fieldSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DFieldSeason.swift").readText()
    }
    private val northernSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DNorthernMap.swift").readText()
    }

    private fun gameSecond(month: Int, day: Int): Long {
        // Year 1 (2026, non-leap): day 0 = Jan 1.
        val starts = intArrayOf(0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)
        val gameDay = (starts[month - 1] + day - 1).toLong()
        return gameDay * GameTime.SECONDS_PER_DAY + 43_200L
    }

    private fun worldInfo(lat: Double, lon: Double) = WorldRegionInfo(
        "test", isJapan = false, isOpenForGameplay = true, boundsWidth = 1, boundsHeight = 1,
        anchorLatitudeE7 = (lat * 1e7).toLong(), anchorLongitudeE7 = (lon * 1e7).toLong(),
        portalCount = 0, neighbourCount = 0,
    )

    @Test fun swiftConstantsAndPaletteHexesMatchKotlin() {
        assertTrue("public static let stageWeight = ${Map3DFieldSeasonEngine.STAGE_WEIGHT}" in fieldSwift)
        assertTrue("public static let baseWeight = ${Map3DFieldSeasonEngine.BASE_WEIGHT}" in fieldSwift)
        assertTrue("public static let hashSalt: Int32 = 2_582" in fieldSwift)
        assertTrue("public static let northMinLatitude = ${TaiwanSubZone.NORTH_MIN_LATITUDE}" in fieldSwift)
        assertTrue("public static let eastRiftMinLongitude = ${TaiwanSubZone.EAST_RIFT_MIN_LONGITUDE}" in fieldSwift)

        val expectedHexes = listOf(
            "nordicSummerGround" to Map3DFieldSeasonEngine.NORDIC_SUMMER_GROUND,
            "nordicSummerGrass" to Map3DFieldSeasonEngine.NORDIC_SUMMER_GRASS,
            "nordicSummerPark" to Map3DFieldSeasonEngine.NORDIC_SUMMER_PARK,
            "nordicSummerYard" to Map3DFieldSeasonEngine.NORDIC_SUMMER_YARD,
            "nordicSummerForestFloor" to Map3DFieldSeasonEngine.NORDIC_SUMMER_FOREST_FLOOR,
            "nordicSummerWood" to Map3DFieldSeasonEngine.NORDIC_SUMMER_WOOD,
            "nordicSummerWetland" to Map3DFieldSeasonEngine.NORDIC_SUMMER_WETLAND,
            "nordicRuskaGround" to Map3DFieldSeasonEngine.NORDIC_RUSKA_GROUND,
            "nordicRuskaGrass" to Map3DFieldSeasonEngine.NORDIC_RUSKA_GRASS,
            "nordicRuskaPark" to Map3DFieldSeasonEngine.NORDIC_RUSKA_PARK,
            "nordicRuskaYard" to Map3DFieldSeasonEngine.NORDIC_RUSKA_YARD,
            "nordicRuskaForestFloor" to Map3DFieldSeasonEngine.NORDIC_RUSKA_FOREST_FLOOR,
            "nordicRuskaWood" to Map3DFieldSeasonEngine.NORDIC_RUSKA_WOOD,
            "nordicRuskaWetland" to Map3DFieldSeasonEngine.NORDIC_RUSKA_WETLAND,
            "nordicRuskaEmbankment" to Map3DFieldSeasonEngine.NORDIC_RUSKA_EMBANKMENT,
            "nordicRuskaBirch" to Map3DFieldSeasonEngine.NORDIC_RUSKA_BIRCH,
            "nordicRuskaBerry" to Map3DFieldSeasonEngine.NORDIC_RUSKA_BERRY,
        )
        for ((name, packed) in expectedHexes) {
            val match = Regex("public static let $name = Map3DColor\\.rgb\\(0x([0-9A-Fa-f]{6})\\)").find(northernSwift)
            assertTrue("Missing Swift palette slot $name", match != null)
            val hex = match?.groupValues?.get(1)?.toUInt(16) ?: 0u
            assertEquals(name, Map3DRealGroundEngine.rgb(hex), packed)
        }
    }

    @Test fun regionalRiceCalendarsAndTaiwanWinterFlowerSea() {
        assertEquals(24, Map3DFieldSeasonEngine.taiwanNorthCalendar.size)
        assertEquals(24, Map3DFieldSeasonEngine.taiwanLanyangCalendar.size)
        assertEquals(24, Map3DFieldSeasonEngine.taiwanCentralSouthCalendar.size)
        assertEquals(24, Map3DFieldSeasonEngine.taiwanEastRiftCalendar.size)
        assertEquals(24, Map3DFieldSeasonEngine.kyushuCalendar.size)
        assertEquals(24, Map3DFieldSeasonEngine.kansaiCalendar.size)

        // Taiwan: June golden harvest, August water mirror across 2-crop sub-zones.
        for (zone in listOf(TaiwanSubZone.NORTH, TaiwanSubZone.CENTRAL_SOUTH, TaiwanSubZone.EAST_RIFT)) {
            assertEquals(TaiwanFarmlandSeasonStage.GOLDEN_HARVEST, Map3DFieldSeasonEngine.taiwanStage(zone, HalfMonth.ofDay(6, 15)))
            assertEquals(TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT, Map3DFieldSeasonEngine.taiwanStage(zone, HalfMonth.ofDay(8, 15)))
        }
        // Taiwan winter flower sea: exact #E8E3A4 on ~1/4 of 64 m cells.
        assertEquals(Map3DRealGroundEngine.rgb(0xE8E3A4u), Map3DFieldSeasonEngine.TAIWAN_WINTER_FLOWER_COLOR)
        var flowers = 0
        val total = 32 * 32
        val jan = HalfMonth.ofDay(1, 10)
        for (r in 0 until 32) for (c in 0 until 32) {
            val col = Map3DFieldSeasonEngine.cellColor(Region.TAIWAN, jan, TaiwanSubZone.CENTRAL_SOUTH, c, r)
            if (col.packed == Map3DFieldSeasonEngine.TAIWAN_WINTER_FLOWER_COLOR) flowers += 1
        }
        assertTrue("Expected ~25% flower cells, got $flowers/$total", flowers in 200..312)

        // Kyushu: mid-June water mirror, Jul-Sep growing, Oct golden, Nov-early Jun fallow.
        assertEquals(TaiwanFarmlandSeasonStage.TILLED_FALLOW, Map3DFieldSeasonEngine.kyushuStage(HalfMonth.ofDay(5, 20)))
        assertEquals(TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT, Map3DFieldSeasonEngine.kyushuStage(HalfMonth.ofDay(6, 15)))
        assertEquals(TaiwanFarmlandSeasonStage.GROWING_GREEN, Map3DFieldSeasonEngine.kyushuStage(HalfMonth.ofDay(8, 10)))
        assertEquals(TaiwanFarmlandSeasonStage.GOLDEN_HARVEST, Map3DFieldSeasonEngine.kyushuStage(HalfMonth.ofDay(10, 15)))

        // Kansai: mid-May water mirror, Jun-Aug growing, Sep golden, Oct-early May fallow.
        assertEquals(TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT, Map3DFieldSeasonEngine.kansaiStage(HalfMonth.ofDay(5, 15)))
        assertEquals(TaiwanFarmlandSeasonStage.GROWING_GREEN, Map3DFieldSeasonEngine.kansaiStage(HalfMonth.ofDay(6, 15)))
        assertEquals(TaiwanFarmlandSeasonStage.GOLDEN_HARVEST, Map3DFieldSeasonEngine.kansaiStage(HalfMonth.ofDay(9, 15)))
        assertEquals(TaiwanFarmlandSeasonStage.TILLED_FALLOW, Map3DFieldSeasonEngine.kansaiStage(HalfMonth.ofDay(10, 15)))
    }

    @Test fun bugHuntAuditCoordinatesClampingAndRegionExclusions() {
        // 1. Y-south coordinate sign & negative floor rounding (no truncation toward zero).
        assertEquals(0, Map3DFieldSeasonEngine.cellCoordinate(0f, 0.0))
        assertEquals(-1, Map3DFieldSeasonEngine.cellCoordinate(-0.1f, 0.0))
        assertEquals(1, Map3DFieldSeasonEngine.cellCoordinate(64f, 0.0))
        assertEquals(2, Map3DFieldSeasonEngine.cellCoordinate(64f, 4_096.0))

        // 2. Clamping and cross-region boundary audit.
        assertEquals(HalfMonth(1, false), HalfMonth.ofDay(0, 0))
        assertEquals(HalfMonth(12, true), HalfMonth.ofDay(99, 99))
        assertEquals(Region.TAIWAN, Map3DFieldSeasonEngine.region(250_478_000L, 1_215_170_000L))
        assertEquals(Region.KYUSHU, Map3DFieldSeasonEngine.region(335_900_000L, 1_304_200_000L))
        assertEquals(Region.KANSAI, Map3DFieldSeasonEngine.region(347_000_000L, 1_355_000_000L))
        assertNull("Hong Kong excluded", Map3DFieldSeasonEngine.region(223_000_000L, 1_141_700_000L))
        assertNull("Rovaniemi excluded", Map3DFieldSeasonEngine.region(665_000_000L, 257_300_000L))
        assertEquals(TaiwanSubZone.LANYANG, TaiwanSubZone.classify(24.75, 121.75))
        assertEquals(TaiwanSubZone.NORTH, TaiwanSubZone.classify(25.04, 121.52))
        assertEquals(TaiwanSubZone.CENTRAL_SOUTH, TaiwanSubZone.classify(23.46, 120.32))
        assertEquals(TaiwanSubZone.EAST_RIFT, TaiwanSubZone.classify(23.12, 121.22))

        // 3. Overflow-safe cell hashing and non-farmland ground preservation.
        for (coord in listOf(Int.MIN_VALUE, -100_000, -1, 0, 1, 100_000, Int.MAX_VALUE)) {
            assertTrue(Map3DFieldSeasonEngine.toneIndex(coord, coord) in 0..3)
        }
        val jun = HalfMonth.ofDay(6, 20)
        assertEquals(
            Map3DRealGroundEngine.COLOR_FARM,
            Map3DFieldSeasonEngine.restyleColor(Map3DRealGroundEngine.COLOR_FARM, null, jun, cellColumn = 3, cellRow = 4),
        )
        assertEquals(
            Map3DRealGroundEngine.COLOR_ROAD_ARTERIAL,
            Map3DFieldSeasonEngine.restyleColor(Map3DRealGroundEngine.COLOR_ROAD_ARTERIAL, Region.TAIWAN, jun, cellColumn = 3, cellRow = 4),
        )

        // 4. groundMixes blend corner recolouring and keepsFields stability.
        val corner = Map3DFarGroundEngine.mixed(listOf(GroundKind.PLAIN, GroundKind.PLAIN, GroundKind.FIELD, GroundKind.FIELD))
        val recoloured = Map3DFieldSeasonEngine.restyleColor(corner, Region.TAIWAN, jun, TaiwanSubZone.CENTRAL_SOUTH, 2, 3)
        assertNotEquals(corner, recoloured)
        assertTrue(Map3DFieldSeasonEngine.keepsFields(
            Map3DFieldSeasonEngine.signature(Region.KYUSHU, HalfMonth.ofDay(7, 1)),
            Map3DFieldSeasonEngine.signature(Region.KYUSHU, HalfMonth.ofDay(9, 25)),
        ))
        assertFalse(Map3DFieldSeasonEngine.keepsFields(
            Map3DFieldSeasonEngine.signature(Region.KYUSHU, HalfMonth.ofDay(9, 25)),
            Map3DFieldSeasonEngine.signature(Region.KYUSHU, HalfMonth.ofDay(10, 5)),
        ))
    }

    @Test fun rovaniemiSeasonalGroundAndAndroidNightStreetsRainFix() {
        for (month in listOf(10, 11, 12, 1, 2, 3, 4, 5)) {
            assertEquals(NorthernGroundSeason.SNOW, NorthernGroundSeason.forMonth(month))
            assertTrue(Map3DStreetLightEngine.hasSnowAt(665_000_000L, gameSecond(month, 15)))
        }
        for (month in 6..8) {
            assertEquals(NorthernGroundSeason.SUMMER, NorthernGroundSeason.forMonth(month))
            assertFalse(Map3DStreetLightEngine.hasSnowAt(665_000_000L, gameSecond(month, 15)))
        }
        assertEquals(NorthernGroundSeason.RUSKA, NorthernGroundSeason.forMonth(9))
        assertFalse(Map3DStreetLightEngine.hasSnowAt(665_000_000L, gameSecond(9, 15)))

        // Ground palettes differ cleanly between snow, summer, and ruska.
        val snowFarm = Map3DFieldSeasonEngine.northernGroundColor(Map3DRealGroundEngine.COLOR_FARM, NorthernGroundSeason.SNOW)
        val summerFarm = Map3DFieldSeasonEngine.northernGroundColor(Map3DRealGroundEngine.COLOR_FARM, NorthernGroundSeason.SUMMER)
        val ruskaFarm = Map3DFieldSeasonEngine.northernGroundColor(Map3DRealGroundEngine.COLOR_FARM, NorthernGroundSeason.RUSKA)
        assertEquals(Map3DFieldSeasonEngine.SNOW_FIELD, snowFarm)
        assertEquals(Map3DFieldSeasonEngine.NORDIC_SUMMER_GRASS, summerFarm)
        assertEquals(Map3DFieldSeasonEngine.NORDIC_RUSKA_GRASS, ruskaFarm)

        // Android NightStreets3D bug fix: Rovaniemi July/September rain wets roads instead of snowing!
        val janStreets = NightStreets3D().apply {
            lookAt(worldInfo(66.5, 25.73))
            step(falls = true, second = gameSecond(1, 15), isPaused = false, elapsed = 0.016f)
        }
        val julStreets = NightStreets3D().apply {
            lookAt(worldInfo(66.5, 25.73))
            step(falls = true, second = gameSecond(7, 15), isPaused = false, elapsed = 0.016f)
        }
        val sepStreets = NightStreets3D().apply {
            lookAt(worldInfo(66.5, 25.73))
            step(falls = true, second = gameSecond(9, 15), isPaused = false, elapsed = 0.016f)
        }
        assertEquals("January Rovaniemi snow has no wet sheen", NightStreets3D.DRY_ROUGHNESS, janStreets.roads(1f, 1f, 1f).roughness, 0f)
        assertEquals("July Rovaniemi rain gives wet asphalt sheen", NightStreets3D.WET_ROUGHNESS, julStreets.roads(1f, 1f, 1f).roughness, 1e-4f)
        assertEquals("September Ruska rain gives wet asphalt sheen", NightStreets3D.WET_ROUGHNESS, sepStreets.roads(1f, 1f, 1f).roughness, 1e-4f)
        assertEquals(Map3DSkylineBeaconsEngine.SNOW_FOG_FAR, janStreets.fogFar(1f), 1e-5f)
        assertEquals(Map3DSkylineBeaconsEngine.RAIN_FOG_FAR, julStreets.fogFar(1f), 1e-5f)
        assertEquals(Map3DSkylineBeaconsEngine.RAIN_FOG_FAR, sepStreets.fogFar(1f), 1e-5f)
    }
}
