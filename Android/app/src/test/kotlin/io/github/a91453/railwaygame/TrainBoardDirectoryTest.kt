package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrainDestination.Service
import io.github.a91453.railwaygame.RealLineDepotEngine.Geo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Decision 2376: where a train goes, from the stations it is between. */
class TrainBoardDirectoryTest {
    private val stations = List(6) { StationPlace("S$it", 121.0 + it, 25.0, isDepot = false, index = it) }
    private val route = intArrayOf(1, 2, 3, 4)
    private val asked = ArrayList<Int>()

    private fun line(index: Int, isRing: Boolean = false, isFreight: Boolean = false, isHighSpeed: Boolean = false) = LineSummary(
        index = index, id = 100L + index, name = "L", code = "L", colorRgb = 0, isRing = isRing, isFreight = isFreight, isHighSpeed = isHighSpeed,
        hasRuns = true, isOpenNow = true, stopCount = 4, assignedTrains = 1, activeTrains = 1, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0, recordedPunctualityPermille = 0, runCount = 1,
        serviceLevel = ServiceLevelKind.fromCode(0),
    )

    private fun train(id: Long, line: Int, current: Int, next: Int, state: Int = 0) =
        TrainFollowState(id, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, state, line, current, next, -1, -1, 4, 20.0, false)

    private fun TrainBoardDirectory.read(vararg trains: TrainFollowState, lines: List<LineSummary>, region: RegionalBasemapMap? = RegionalBasemapMap.TAIWAN) = read(
        trains.map { it.trainId.toInt() }.toIntArray() + 99, region, lines, stations, null,
        trainOf = { id -> trains.firstOrNull { it.trainId == id } },
        stopsOf = { index ->
            asked += index
            LongArray(route.size * GameCoreNative.LINE_STOP_STRIDE).also { raw -> route.forEachIndexed { n, station -> raw[n * GameCoreNative.LINE_STOP_STRIDE] = station.toLong() } }
        },
    )

    @Test
    fun aTrainGoesToTheEndAheadOfIt() {
        fun end(current: Int, next: Int) = TrainBoardDirectory.end(route, current, next)
        assertEquals(4, end(1, 2))
        assertEquals(1, end(3, 2))
        assertEquals("past stations it does not call at", 4, end(1, 3))
        assertEquals(1, end(4, 1))
        assertEquals("turning back", 4, end(1, 1))
        assertEquals(1, end(4, 4))
        assertEquals("not at a station yet", 4, end(-1, 4))
        assertEquals(1, end(-1, 1))
        for ((current, next) in listOf(-1 to 2, 2 to -1, 2 to 2, 2 to 5, -1 to -1)) assertNull("$current $next", end(current, next))
        assertNull(TrainBoardDirectory.end(intArrayOf(), 1, 2))
        assertNull(TrainBoardDirectory.end(intArrayOf(1), 1, 1))
        // A line that calls twice at one station.
        assertNull("both ways", TrainBoardDirectory.end(intArrayOf(1, 2, 3, 2, 5), 3, 2))
        assertEquals(5, TrainBoardDirectory.end(intArrayOf(1, 2, 3, 2, 5), 2, 5))
        assertEquals(1, TrainBoardDirectory.end(intArrayOf(1, 2, 3, 2, 5), 5, 2))
    }

    @Test
    fun whatASignSaysOfItsTrain() {
        val lines = listOf(line(0), line(1, isRing = true), line(2, isFreight = true), line(3, isHighSpeed = true))
        val says = TrainBoardDirectory().read(
            train(1, 0, 2, 3), train(2, 1, 2, 3), train(3, 2, 2, 3), train(4, 3, 3, 2), train(5, 0, 2, 3, state = 2), train(6, -1, 2, 3), lines = lines,
        )
        assertEquals(setOf(1L, 2L, 4L, 5L), says.keys)
        assertEquals("S4", says.getValue(1).names!!.own)
        assertNull(says.getValue(1).service)
        assertEquals(TrainBoardSays(Service.LOOP, null, RegionalBasemapMap.TAIWAN), says[2])
        assertEquals(Service.HIGH_SPEED to "S1", says.getValue(4).let { it.service to it.names!!.own })
        assertEquals(TrainBoardSays(Service.EMPTY, null, RegionalBasemapMap.TAIWAN), says[5])
        assertEquals(Service.SHINKANSEN, TrainBoardDirectory().read(train(4, 3, 3, 2), lines = lines, region = RegionalBasemapMap.KYUSHU).getValue(4).service)
    }

    @Test
    fun itKeepsItsWayWhileNobodySaysAndForgetsItWithTheWorld() {
        val directory = TrainBoardDirectory()
        val lines = listOf(line(0), line(1))
        val told = directory.read(train(1, 0, 2, 3), lines = lines)
        assertEquals(told, directory.read(train(1, 0, 2, -1), lines = lines))
        assertEquals("on another line it is another's", emptyMap<Long, TrainBoardSays>(), directory.read(train(1, 1, 2, -1), lines = lines))
        directory.read(train(1, 0, 2, 3), lines = lines)
        directory.clear()
        assertEquals(emptyMap<Long, TrainBoardSays>(), directory.read(train(1, 0, 2, -1), lines = lines))
        asked.clear()
        repeat(20) { directory.read(train(1, 0, 2, 3), train(2, 0, 3, 2), lines = lines) }
        assertEquals("a line's stops are not asked for every second", true, asked.size <= 2)
    }

    @Test
    fun aRealStationsNamesAreItsOwn() {
        val real = RealStationIndex(listOf(RealRailwayData.Station("x", "臺中", "Tai_chung", null, Geo(24.137, 120.685))))
        val names = TrainBoardDirectory.names(StationPlace("臺中", 120.685, 24.137, isDepot = false), real)
        assertEquals(Map3DTrainDestination.Names("臺中", "臺中", null, "Tai (chung)"), names)
        assertEquals("the same name far off is another place", Map3DTrainDestination.Names("臺中"), TrainBoardDirectory.names(StationPlace("臺中", 121.0, 25.0, isDepot = false), real))
    }
}
