package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.NetworkExtremes.Direction
import io.github.a91453.railwaygame.NetworkExtremesEngine.LineInput
import io.github.a91453.railwaygame.NetworkExtremesEngine.StationInput
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2023: the network's records, by the rules of iOS decision 2011. */
class NetworkExtremesEngineTest {
    /** A station [east] and [south] metres from the middle of a blank map. */
    private fun station(id: Long, east: Long, south: Long, isDepot: Boolean = false, isSignal: Boolean = false) =
        StationInput(id, "S$id", 1_000_000 + east * 64, 2_000_000 + south * 64, isDepot = isDepot, isSignal = isSignal)

    /** A station on the Earth, drawn where a map with north up would have it. */
    private fun place(id: Long, latitude: Double?, longitude: Double?, worldX: Long = id * 64, worldY: Long = 0) =
        StationInput(id, "S$id", worldX, worldY, latitude, longitude)

    private fun line(
        id: Long,
        vararg stops: Long,
        metres: Long = 0,
        riders: Long = 0,
        isFreight: Boolean = false,
        isOpenedOrBought: Boolean = true,
    ) = LineInput(id, "L$id", stops.toList(), metres, riders, isFreight, isOpenedOrBought)

    private fun compute(stations: List<StationInput>, vararg lines: LineInput) =
        NetworkExtremesEngine.compute(stations, lines.toList())

    private fun NetworkExtremes.ends() = farthest.mapValues { it.value.stationId }
    private fun NetworkExtremes.spanIds() = span?.let { it.from.stationId to it.to.stationId }

    // Nothing yet

    @Test
    fun anEmptyNetworkHasNoRecords() {
        val records = compute(emptyList())
        assertTrue(records.isEmpty)
        assertEquals(NetworkExtremes(), records)
        // Stations no line calls at, and a line with nowhere to call.
        assertTrue(compute(listOf(station(1, 0, 0), station(2, 1_000, 1_000))).isEmpty)
        assertTrue(compute(emptyList(), line(1)).isEmpty)
        assertTrue(compute(emptyList(), line(1, 7, 8)).isEmpty)
    }

    @Test
    fun oneStationIsNoRecord() {
        assertTrue(compute(listOf(station(1, 0, 0)), line(1, 1)).isEmpty)
        // Called at twice, it is one station still.
        assertTrue(compute(listOf(station(1, 0, 0)), line(1, 1, 1)).isEmpty)
    }

    @Test
    fun anyOneRecordIsNotEmpty() {
        val record = NetworkExtremes.StationRecord(1, "A", null)
        val line = NetworkExtremes.LineRecord(1, "L", 5)
        assertTrue(NetworkExtremes().isEmpty)
        for (records in listOf(
            NetworkExtremes(farthest = mapOf(Direction.EAST to record)),
            NetworkExtremes(longestLine = line),
            NetworkExtremes(mostStations = line),
            NetworkExtremes(busiestLines = listOf(line)),
            NetworkExtremes(span = NetworkExtremes.Span(record, record, 1)),
            NetworkExtremes(hub = NetworkExtremes.Hub(record, 2)),
        )) assertFalse("$records", records.isEmpty)
    }

    // What counts

    @Test
    fun freightAndUnopenedLinesHoldNoRecordNorDoTheirStations() {
        val stations = listOf(station(1, 0, 0), station(2, 1_000, 500), station(3, -9_000, -9_000), station(4, 9_000, 9_000))
        val goods = line(1, 3, 4, 1, 2, metres = 90_000, riders = 900, isFreight = true)
        val planned = line(2, 3, 4, 1, 2, metres = 80_000, riders = 800, isOpenedOrBought = false)
        assertTrue(compute(stations, goods).isEmpty)
        assertTrue(compute(stations, planned).isEmpty)
        assertTrue(compute(stations, goods, planned).isEmpty)

        val records = compute(stations, goods, planned, line(3, 1, 2, metres = 1_200, riders = 7))
        assertEquals(mapOf(Direction.NORTH to 1L, Direction.SOUTH to 2L, Direction.EAST to 2L, Direction.WEST to 1L), records.ends())
        assertEquals(NetworkExtremes.LineRecord(3, "L3", 1_200), records.longestLine)
        assertEquals(NetworkExtremes.LineRecord(3, "L3", 2), records.mostStations)
        assertEquals(listOf(NetworkExtremes.LineRecord(3, "L3", 7)), records.busiestLines)
        assertEquals(1L to 2L, records.spanIds())
        assertNull("neither a freight line nor an unopened one is one to change to", records.hub)
    }

    @Test
    fun depotsSignalStationsAndUnservedStationsAreNotStations() {
        val stations = listOf(
            station(1, 0, 0),
            station(2, 1_000, 1_000),
            station(3, -5_000, -5_000, isDepot = true),
            station(4, 5_000, 5_000, isSignal = true),
            station(5, 7_000, -7_000),
        )
        // The line with the most stops has the fewest stations; all three meet at the depot and the signal.
        val records = compute(stations, line(1, 3, 1, 4), line(2, 1, 2, 3, 4), line(3, 3, 4))
        assertEquals(mapOf(Direction.NORTH to 1L, Direction.SOUTH to 2L, Direction.EAST to 2L, Direction.WEST to 1L), records.ends())
        assertEquals(NetworkExtremes.LineRecord(2, "L2", 2), records.mostStations)
        assertEquals(1L to 2L, records.spanIds())
        assertEquals(1L, records.hub?.station?.stationId)
        assertEquals(2, records.hub?.lines)
    }

    // Farthest each way

    @Test
    fun theStationsFarthestEachWay() {
        val stations = listOf(
            station(1, 0, 0),
            station(2, 100, -2_000),
            station(3, -100, 1_500),
            station(4, 2_500, 10),
            station(5, -1_800, 20),
        )
        val records = compute(stations, line(1, 2, 1, 3), line(2, 5, 1, 4))
        assertEquals(mapOf(Direction.NORTH to 2L, Direction.SOUTH to 3L, Direction.EAST to 4L, Direction.WEST to 5L), records.ends())
        assertEquals(
            "read out north, south, east, west",
            listOf(Direction.NORTH, Direction.SOUTH, Direction.EAST, Direction.WEST),
            records.farthest.keys.toList(),
        )
        assertEquals(NetworkExtremes.StationRecord(2, "S2", null), records.farthest[Direction.NORTH])
    }

    @Test
    fun aWayTheStationsDoNotDifferInIsLeftOut() {
        val row = compute(listOf(station(1, 0, 0), station(2, 1_000, 0), station(3, 500, 0)), line(1, 1, 3, 2))
        assertEquals(mapOf(Direction.EAST to 2L, Direction.WEST to 1L), row.ends())
        val column = compute(listOf(station(1, 0, 0), station(2, 0, 1_000)), line(1, 1, 2))
        assertEquals(mapOf(Direction.NORTH to 1L, Direction.SOUTH to 2L), column.ends())
        val stacked = compute(listOf(station(1, 0, 0), station(2, 0, 0)), line(1, 1, 2))
        assertTrue(stacked.farthest.isEmpty())
        assertNull("two stations at one place are not apart", stacked.span)
        assertNotNull(stacked.mostStations)
    }

    /** One world unit is enough to be farther. */
    @Test
    fun theLeastDifferenceIsOne() {
        val records = compute(listOf(StationInput(1, "A", 5, 5), StationInput(2, "B", 6, 6)), line(1, 1, 2))
        assertEquals(mapOf(Direction.NORTH to 1L, Direction.SOUTH to 2L, Direction.EAST to 2L, Direction.WEST to 1L), records.ends())
        assertNull("less than half a metre is no distance to tell", records.span)
    }

    /** North is up the map, whatever the coordinates beside it say. */
    @Test
    fun theWaysAreTheMaps() {
        val records = compute(listOf(place(1, 10.0, 20.0, 0, 100), place(2, 5.0, 15.0, 100, 0)), line(1, 1, 2))
        assertEquals(mapOf(Direction.NORTH to 2L, Direction.SOUTH to 1L, Direction.EAST to 2L, Direction.WEST to 1L), records.ends())
        assertEquals(NetworkExtremes.Coordinate.of(5.0, 15.0), records.farthest[Direction.NORTH]?.coordinate)
    }

    // Of two as good, the one built first

    @Test
    fun theSmallerIdHoldsEveryRecordHoweverTheInputIsOrdered() {
        // The four corners of a square, each corner twice; both diagonals are as long.
        val stations = listOf(
            station(11, 0, 0), station(12, 1_000, 0), station(13, 0, 1_000), station(14, 1_000, 1_000),
            station(21, 0, 0), station(22, 1_000, 0), station(23, 0, 1_000), station(24, 1_000, 1_000),
        )
        val all = stations.map { it.id }.toLongArray()
        val lines = (1L..5L).map { line(it, *all, metres = 4_000, riders = 50) }
        val expected = NetworkExtremesEngine.compute(stations, lines)
        assertEquals(mapOf(Direction.NORTH to 11L, Direction.SOUTH to 13L, Direction.EAST to 12L, Direction.WEST to 11L), expected.ends())
        assertEquals(1L, expected.longestLine?.lineId)
        assertEquals(1L, expected.mostStations?.lineId)
        assertEquals(listOf(1L, 2L, 3L), expected.busiestLines.map { it.lineId })
        assertEquals(11L to 14L, expected.spanIds())
        assertEquals(1_414L, expected.span?.metres)
        assertEquals(11L, expected.hub?.station?.stationId)
        assertEquals(5, expected.hub?.lines)

        assertEquals(expected, NetworkExtremesEngine.compute(stations.reversed(), lines.reversed()))
        val random = java.util.Random(2023)
        repeat(50) {
            assertEquals(expected, NetworkExtremesEngine.compute(stations.shuffled(random), lines.shuffled(random)))
        }
    }

    // Lines

    @Test
    fun theLongestLine() {
        val stations = listOf(station(1, 0, 0), station(2, 1_000, 0))
        fun longest(vararg metres: Long) =
            compute(stations, *metres.mapIndexed { i, m -> line(i + 1L, 1, 2, metres = m) }.toTypedArray()).longestLine
        assertEquals(NetworkExtremes.LineRecord(2, "L2", 3_000), longest(1_000, 3_000, 2_000))
        assertEquals(NetworkExtremes.LineRecord(2, "L2", 1), longest(0, 1, -5))
        assertNull("a line with no track to run on has no length", longest(0, 0))
        assertNull(longest(-1, -9_000, Long.MIN_VALUE))
    }

    @Test
    fun theLineWithTheMostDifferentStations() {
        val stations = (1L..5L).map { station(it, it * 1_000, 0) }
        // Out and back over three stations is fewer than four once; 99 is no station at all.
        val records = compute(stations, line(1, 1, 2, 3, 2, 1), line(2, 1, 2, 3, 4), line(3, 5, 99, 98, 97, 96))
        assertEquals(NetworkExtremes.LineRecord(2, "L2", 4), records.mostStations)
        assertNull("one station is no line of them", compute(stations, line(1, 5, 99)).mostStations)
        assertEquals(2L, compute(stations, line(1, 4, 5)).mostStations?.figure)
    }

    @Test
    fun yesterdaysThreeBusiestLines() {
        val stations = listOf(station(1, 0, 0), station(2, 1_000, 0))
        fun busiest(vararg riders: Long) =
            compute(stations, *riders.mapIndexed { i, r -> line(i + 1L, 1, 2, riders = r) }.toTypedArray())
                .busiestLines.map { it.lineId to it.figure }
        assertEquals(emptyList<Pair<Long, Long>>(), busiest(0, 0, -3))
        assertEquals("a line nobody rode is not one", listOf(3L to 30L, 1L to 1L), busiest(1, 0, 30))
        assertEquals("of two as busy the one built first", listOf(3L to 30L, 2L to 20L, 4L to 20L), busiest(10, 20, 30, 20, 5))
        assertEquals(NetworkExtremes.LineRecord(1, "L1", 4), compute(stations, line(1, 1, 2, riders = 4)).busiestLines.single())
    }

    // Two farthest apart

    @Test
    fun theSpanOfABlankMapIsAcrossIt() {
        val records = compute(listOf(station(1, 0, 0), station(2, 3_000, 4_000), station(3, 100, 100)), line(1, 1, 2, 3))
        assertEquals(1L to 2L, records.spanIds())
        assertEquals("64 world units are a metre", 5_000L, records.span?.metres)
        assertEquals("S1" to "S2", records.span?.let { it.from.name to it.to.name })
        // Rounded to the nearest metre: 1,000.5 m.
        val half = compute(listOf(StationInput(1, "A", 0, 0), StationInput(2, "B", 64_032, 0)), line(1, 1, 2))
        assertEquals(1_001L, half.span?.metres)
        assertEquals("the smallest span told", 1L, compute(listOf(StationInput(1, "A", 0, 0), StationInput(2, "B", 0, 32)), line(1, 1, 2)).span?.metres)
    }

    @Test
    fun theSpanOfARealWorldMapIsOverTheEarth() {
        // Taipei and Kaohsiung main stations; the map would have them 10 km apart.
        val stations = listOf(
            place(1, 25.0478, 121.5170, 0, 0),
            place(2, 22.6394, 120.3020, 640_000, 0),
            place(3, 24.1369, 120.6850, 9_999_999, 9_999_999),
        )
        val span = compute(stations, line(1, 1, 2, 3)).span
        assertEquals(294_931L, span?.metres)
        assertEquals(1L to 2L, span?.let { it.from.stationId to it.to.stationId })
        assertEquals(NetworkExtremes.Coordinate.of(22.6394, 120.3020), span?.to?.coordinate)

        fun metres(aLat: Double, aLon: Double, bLat: Double, bLon: Double) =
            compute(listOf(place(1, aLat, aLon), place(2, bLat, bLon)), line(1, 1, 2)).span?.metres
        assertEquals("a degree of longitude at 60° N is half as long", 55_597L, metres(60.0, 0.0, 60.0, 1.0))
        assertEquals(111_195L, metres(0.0, 0.0, 1.0, 0.0))
        assertEquals(1_086_205L, metres(60.17, 24.94, 69.9, 27.03))
        assertEquals("the short way over the 180th meridian", 111_195L, metres(0.0, 179.5, 0.0, -179.5))
        assertEquals("half around the Earth", 20_015_087L, metres(0.0, 0.0, 0.0, 180.0))
        assertNull("one place, however far apart on the map", metres(10.0, 10.0, 10.0, 10.0))
    }

    /** Where rounding can bring the haversine a hair past 1. */
    @Test
    fun oppositeEndsOfTheEarthAreHalfAroundIt() {
        for (tenth in 0..900) {
            val latitude = tenth / 10.0
            for (longitude in listOf(0.0, 24.94, 77.7, 121.5)) {
                val records = compute(listOf(place(1, latitude, longitude), place(2, -latitude, longitude - 180)), line(1, 1, 2))
                assertEquals("$latitude, $longitude", 20_015_087L, records.span?.metres)
            }
        }
    }

    /** 0.2 m farther is the same distance as told, so the smaller ID keeps it. */
    @Test
    fun pairsAsFarInWholeMetresAreEven() {
        val earth = compute(listOf(place(1, 0.0, 0.0), place(2, 0.0, 1.0), place(3, 0.0, 1.000002)), line(1, 1, 2, 3))
        assertEquals(1L to 2L, earth.spanIds())
        val blank = compute(
            listOf(StationInput(1, "A", 0, 0), StationInput(2, "B", 64_000, 0), StationInput(3, "C", 64_001, 0)),
            line(1, 1, 2, 3),
        )
        assertEquals(1L to 2L, blank.spanIds())
    }

    @Test
    fun aCoordinateThatIsNoPlaceFallsBackToTheMap() {
        val bad = listOf(
            null to 121.5, 25.0 to null, null to null,
            Double.NaN to 121.5, 25.0 to Double.NaN,
            Double.POSITIVE_INFINITY to 121.5, Double.NEGATIVE_INFINITY to 121.5,
            25.0 to Double.POSITIVE_INFINITY, 25.0 to Double.NEGATIVE_INFINITY,
            90.01 to 0.0, -90.01 to 0.0, 0.0 to 180.01, 0.0 to -180.01,
        )
        for ((latitude, longitude) in bad) {
            assertNull(NetworkExtremes.Coordinate.of(latitude, longitude))
            assertNull(NetworkExtremesEngine.coordinateText(latitude, longitude, AdvisorLanguage.ENGLISH))
            for (stations in listOf(
                listOf(place(1, latitude, longitude, 0, 0), place(2, 25.0, 121.0, 64_000, 0)),
                listOf(place(1, 25.0, 121.0, 0, 0), place(2, latitude, longitude, 64_000, 0)),
            )) {
                val span = compute(stations, line(1, 1, 2)).span
                assertEquals("$latitude, $longitude", 1_000L, span?.metres)
                assertEquals(1, listOf(span?.from?.coordinate, span?.to?.coordinate).count { it == null })
            }
        }
        for ((latitude, longitude) in listOf(90.0 to 180.0, -90.0 to -180.0)) {
            assertNotNull(NetworkExtremes.Coordinate.of(latitude, longitude))
        }
    }

    @Test
    fun theFarEndsOfTheWorldDoNotOverflow() {
        val records = compute(
            listOf(StationInput(1, "A", Long.MIN_VALUE, Long.MAX_VALUE), StationInput(2, "B", Long.MAX_VALUE, Long.MIN_VALUE)),
            line(1, 1, 2, metres = Long.MAX_VALUE, riders = Long.MAX_VALUE),
        )
        assertEquals(mapOf(Direction.NORTH to 2L, Direction.SOUTH to 1L, Direction.EAST to 2L, Direction.WEST to 1L), records.ends())
        // √2 × 2^64 ÷ 64.
        assertEquals(4.0761e17, records.span!!.metres.toDouble(), 1e13)
        assertEquals(Long.MAX_VALUE, records.longestLine?.figure)
    }

    // Where the most lines meet

    @Test
    fun theHubIsWhereTheMostDifferentLinesCall() {
        val stations = (1L..4L).map { station(it, it * 1_000, 0) }
        assertNull("one line is nothing to change to", compute(stations, line(1, 1, 2, 3)).hub)
        assertNull("nor is one that calls twice", compute(stations, line(1, 1, 2, 1)).hub)
        assertNull("nor two that do not meet", compute(stations, line(1, 1, 2), line(2, 3, 4)).hub)

        val two = compute(stations, line(1, 1, 2), line(2, 2, 3)).hub
        assertEquals(NetworkExtremes.Hub(NetworkExtremes.StationRecord(2, "S2", null), 2), two)
        val three = compute(stations, line(1, 1, 2), line(2, 2, 3), line(3, 3, 4), line(4, 3, 1)).hub
        assertEquals(3L to 3, three?.let { it.station.stationId to it.lines })
    }

    // What the card says

    @Test
    fun placesInTheFourQuarters() {
        fun texts(latitude: Double, longitude: Double) =
            AdvisorLanguage.entries.map { NetworkExtremesEngine.coordinateText(latitude, longitude, it) }
        assertEquals(listOf("25.13° N, 121.74° E", "北緯 25.13°、東經 121.74°", "北緯25.13°、東経121.74°"), texts(25.13, 121.74))
        assertEquals(listOf("40.71° N, 74.01° W", "北緯 40.71°、西經 74.01°", "北緯40.71°、西経74.01°"), texts(40.7128, -74.006))
        assertEquals(listOf("33.87° S, 151.21° E", "南緯 33.87°、東經 151.21°", "南緯33.87°、東経151.21°"), texts(-33.8688, 151.2093))
        assertEquals(listOf("33.87° S, 70.50° W", "南緯 33.87°、西經 70.50°", "南緯33.87°、西経70.50°"), texts(-33.8651, -70.5))
        assertEquals("0.00° N, 0.00° E", texts(0.0, 0.0).first())
        // As iOS's `%.2f`: the number nearest 1.015 is a little under it, and 0.125 is exactly half way.
        assertEquals("1.01° N, 0.12° E", texts(1.015, 0.125).first())
    }

    /** A phone set to Arabic or German reads the same digits and point. */
    @Test
    fun theTextDoesNotFollowThePhonesLocale() {
        val before = java.util.Locale.getDefault()
        try {
            for (tag in listOf("ar-EG", "de-DE", "fa-IR")) {
                java.util.Locale.setDefault(java.util.Locale.forLanguageTag(tag))
                assertEquals("25.13° N, 121.74° E", NetworkExtremesEngine.coordinateText(25.13, 121.74, AdvisorLanguage.ENGLISH))
                assertEquals("6.4 km", NetworkExtremesEngine.distanceText(6_400, AdvisorLanguage.ENGLISH))
            }
        } finally {
            java.util.Locale.setDefault(before)
        }
    }

    @Test
    fun distancesToATenthOfAKilometre() {
        fun texts(metres: Long) = AdvisorLanguage.entries.map { NetworkExtremesEngine.distanceText(metres, it) }
        assertEquals(listOf("6.4 km", "6.4 公里", "6.4 km"), texts(6_403))
        assertEquals("0.0 km", texts(49).first())
        assertEquals("0.1 km", texts(50).first())
        assertEquals("1.0 km", texts(950).first())
        assertEquals("294.9 km", texts(294_931).first())
        assertEquals("0.0 km", texts(0).first())
        assertEquals("0.0 km", texts(-9_000).first())
        assertEquals("9223372036854775.8 km", texts(Long.MAX_VALUE).first())
    }

    /** Eight hundred stations, the most a player is likely to build, in one go. */
    @Test
    fun aLargeNetwork() {
        val stations = (1L..800L).map { place(it, 22.0 + it * 0.004, 120.0 + (it % 40) * 0.05, it, -it) }
        val lines = (1L..80L).map { l -> line(l, *LongArray(20) { (l * 10 + it) % 800 + 1 }, metres = l * 100, riders = l) }
        val records = NetworkExtremesEngine.compute(stations, lines)
        assertEquals(Direction.entries.size, records.farthest.size)
        assertEquals(listOf(80L, 79L, 78L), records.busiestLines.map { it.lineId })
        assertEquals(80L, records.longestLine?.lineId)
        assertEquals(2, records.hub?.lines)
    }
}
