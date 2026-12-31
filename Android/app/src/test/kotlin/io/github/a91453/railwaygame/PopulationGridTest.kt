package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import kotlin.math.PI
import kotlin.math.abs

/** Decision 1950: the packed population grids, their tiles, and who is near a station. */
class PopulationGridTest {
    private fun packed(region: String): ByteArray {
        val folder = listOf(File("build/generated/population"), File("app/build/generated/population"))
            .firstOrNull { it.isDirectory } ?: error("populationGrids has not run")
        return File(folder, PopulationGrid.assetPath(region)).readBytes()
    }

    private fun grid(region: String) = PopulationGrid.read(ByteArrayInputStream(packed(region)))

    private fun region(latitude: Double, longitude: Double) = WorldRegionInfo(
        regionId = "taiwan",
        isJapan = false,
        isOpenForGameplay = true,
        boundsWidth = 1,
        boundsHeight = 1,
        anchorLatitudeE7 = (latitude * 1e7).toLong(),
        anchorLongitudeE7 = (longitude * 1e7).toLong(),
        portalCount = 0,
        neighbourCount = 0,
    )

    /** Rows of (column to people, jobs), 0.01 degrees a cell, from 0.1 N 0 E: a frame a metre in Mercator there is a metre. */
    private fun small(vararg rows: List<Triple<Int, Int, Int>>): PopulationGrid {
        val starts = IntArray(rows.size + 1)
        rows.forEachIndexed { i, row -> starts[i + 1] = starts[i] + row.size }
        val all = rows.flatMap { it }
        return PopulationGrid(
            north = 0.1, west = 0.0, cellDegrees = 0.01, columnCount = 1 + (all.maxOfOrNull { it.first } ?: -1),
            cells = PopulationLevel(
                1, starts, all.map { it.first }.toIntArray(), all.map { it.second }.toIntArray(), all.map { it.third }.toIntArray(),
            ),
        )
    }

    private val equator = SceneGeoFrame.of(region(0.1, 0.0001), emptyList())!!

    @Test
    fun everyLaunchMapHasItsGrid_withEveryoneInIt() {
        // Each file's own sums, people and jobs of the four kinds.
        val expected = mapOf(
            "taiwan" to (23_715_666L to 6_040_193L + 2_444_011 + 1_020_603 + 151_026),
            "hongKong" to (7_411_945L to 1_132_890L + 935_430 + 415_940 + 118_230),
            "fukuoka" to (13_983_664L to 2_802_605L + 1_724_940 + 1_802_997 + 230_455),
            "jp-kansai" to (18_574_711L to 4_132_614L + 2_489_482 + 2_167_247 + 310_058),
            "rovaniemi" to (69_768L to 10_222L + 4_368 + 12_564 + 1_380),
        )
        assertEquals(LaunchRegions.IDS.toSet(), expected.keys)
        for ((region, sums) in expected) {
            val grid = grid(region)
            for (level in grid.levels) {
                assertEquals("$region: people in blocks of ${level.size}", sums.first, level.people.sumOf { it.toLong() })
                assertEquals("$region: jobs in blocks of ${level.size}", sums.second, level.jobs.sumOf { it.toLong() })
            }
            assertEquals(region, 16.0, grid.cellsPerThirtySeconds, 1e-3)
            // The widest view of the whole map keeps to a few thousand tiles.
            assertTrue(region, grid.levels.last().columns.size <= 4)
        }
    }

    @Test
    fun aFileCutShortOrOfAnotherKind_isRefused() {
        val whole = packed("rovaniemi")
        for (bad in listOf(ByteArray(0), whole.copyOf(whole.size - 1), whole.copyOf().also { it[0] = 0 }, whole.copyOf().also { it[5] = 9 })) {
            assertTrue(runCatching { PopulationGrid.read(ByteArrayInputStream(bad)) }.isFailure)
        }
    }

    @Test
    fun blocksAddUpTheirCells() {
        val grid = small(
            listOf(Triple(0, 1, 10), Triple(3, 2, 0)),
            listOf(Triple(1, 4, 20)),
            listOf(Triple(3, 8, 0)),
        )
        val two = grid.levels[1]
        assertEquals(2, two.size)
        assertEquals(listOf(0, 2, 3), two.rowStart.toList())
        assertEquals(listOf(0, 1, 1), two.columns.toList())
        assertEquals(listOf(5, 2, 8), two.people.toList())
        assertEquals(listOf(30, 0, 0), two.jobs.toList())
        assertEquals(listOf(15), grid.levels.last().people.toList())
    }

    @Test
    fun aTileIsAtLeastSixDpWide_andAsSmallAsThatAllows() {
        val placed = PlacedPopulation(small(listOf(Triple(0, 1, 0), Triple(40, 1, 0))), equator)
        val cell = placed.cellWidth
        assertEquals(1113.2, cell, 0.1)
        assertEquals(1, placed.level(6.0 / cell).size)
        assertEquals(2, placed.level(5.9 / cell).size)
        assertEquals(4, placed.level(2.0 / cell).size)
        assertEquals("nothing wider", placed.grid.levels.last().size, placed.level(1e-9).size)
    }

    @Test
    fun onlyTilesInView_areDrawn_whereTheyAre() {
        val placed = PlacedPopulation(
            small(List(6) { Triple(it, it + 1, 0) }, emptyList(), listOf(Triple(2, 50, 0))),
            equator,
        )
        val cells = placed.grid.levels.first()
        fun seen(bounds: MiniMapBounds): List<Int> = buildList {
            placed.forEachTile(cells, bounds) { index, minX, minY, maxX, maxY ->
                assertTrue(minX < maxX && minY < maxY)
                add(cells.people[index])
            }
        }
        val whole = MiniMapBounds(-1e7, -1e7, 1e7, 1e7)
        assertEquals(listOf(1, 2, 3, 4, 5, 6, 50), seen(whole))
        val inside = MiniMapBounds(placed.x(2) + 1, placed.y(0) + 1, placed.x(4) - 1, placed.y(1) - 1)
        assertEquals(listOf(3, 4), seen(inside))
        assertEquals(emptyList<Int>(), seen(MiniMapBounds(-9e6, -9e6, -8e6, -8e6)))
        assertEquals(emptyList<Int>(), seen(MiniMapBounds(8e6, 8e6, 9e6, 9e6)))
        // West of the grid but reaching its first column.
        assertEquals(listOf(1), seen(MiniMapBounds(-5e4, placed.y(0) + 1, placed.x(1) - 1, placed.y(1) - 1)))
    }

    @Test
    fun aStationReachesACircleOf800Metres_andTwoNearOneAnotherCountOnce() {
        val grid = small(List(20) { Triple(it, 1_000_000, 1_000_000) }, List(20) { Triple(it, 1_000_000, 1_000_000) })
        val placed = PlacedPopulation(grid, equator)
        assertEquals(CoverageShare(80_000_000, 0), placed.coverageShare(emptyList()))
        // Well inside one 1,113 m wide row pair: the disc's own area over a cell's.
        val station = MiniMapPoint(placed.x(5), placed.y(1))
        val one = placed.coverageShare(listOf(station))
        val expected = PI * 800 * 800 / (placed.cellWidth * placed.cellWidth) * 2_000_000
        assertTrue("${one.covered} of about $expected", abs(one.covered - expected) < expected * 0.12)
        assertEquals(one, placed.coverageShare(listOf(station, station)))
        val beside = placed.coverageShare(listOf(station, MiniMapPoint(station.x + 100, station.y)))
        assertTrue(beside.covered >= one.covered && beside.covered < one.covered * 1.4)
        assertEquals(one, placed.coverageShare(listOf(station, MiniMapPoint(Double.NaN, 0.0))))
    }

    @Test
    fun taipeiMainStation_reachesSomeButFarFromAll() {
        val geo = SceneGeoFrame.of(region(23.75, 121.0), emptyList())
        assertNotNull(geo)
        val placed = PlacedPopulation(grid("taiwan"), geo!!)
        val share = placed.coverageShare(listOf(MiniMapPoint(geo.sceneX(121.517), geo.sceneZ(25.0478))))
        assertTrue("$share", share.covered in 50_000L..250_000L)
        assertEquals(0, share.percent)
        assertTrue(share.isUnderOnePercent)
    }
}
