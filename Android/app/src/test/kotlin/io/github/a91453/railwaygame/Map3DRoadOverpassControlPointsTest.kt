package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge
import io.github.a91453.railwaygame.Map3DRoadOverpassControlPoints as Controls
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import java.util.Base64
import kotlin.math.abs

/**
 * Decision 2338: the reference deck points of elevated roads against `Map3DRoadOverpassControlPoints.swift`
 * (its text, and what the unmodified file answered when compiled with Swift 6.4.4), and the bridges
 * [Map3DRoadBridgeBuilderEngine] holds up by them, as `Map3DRoadOverpassControlTests.swift` has them.
 */
class Map3DRoadOverpassControlPointsTest {
    private val swift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DRoadOverpassControlPoints.swift").readText()
    }

    private fun sha256(text: String): String = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

    /** Every point's IEEE-754 bit patterns, a line each. */
    private fun bits(points: List<Controls.Point>): String = sha256(
        points.joinToString("\n") { "${it.latitude.toRawBits()} ${it.longitude.toRawBits()} ${it.rise.toRawBits()}" } + "\n",
    )

    private fun all(): List<Controls.Point> = Controls.points(21.8..25.4, 119.9..122.1)

    // region The table

    @Test
    fun theTableIsTheSameTextAsSwifts() {
        fun table(source: String, opening: String): List<String> {
            assertEquals("one table in $opening", 2, source.split(opening).size)
            return source.substringAfter(opening).substringBefore("\"\"\"").trim().lines().map { it.trim() }
        }
        val kotlin = StringsAndWiringTestSources.source("Map3DRoadOverpassControlPoints.kt")
        val theirs = table(swift, "private static let taiwan = \"\"\"")
        val ours = table(kotlin, "private const val TAIWAN = \"\"\"")
        assertEquals(54_444, theirs.sumOf { it.length })
        assertEquals(theirs, ours)
        assertEquals(40_833, Base64.getDecoder().decode(theirs.joinToString("")).size)
    }

    /** A second region or another way to read the bytes on iOS has to come here too. */
    @Test
    fun theRegionsAndTheirBytesAreSwifts() {
        val rules = swift.replace(Regex("//.*"), "").replace(Regex("\\s+"), " ")
        for (rule in listOf(
            "static let regions = [ Region(latitude: 2_180, longitude: 11_990, encoded: taiwan), " +
                overseas.joinToString(" ") { "Region(latitude: ${grouped(it.latitude)}, longitude: ${grouped(it.longitude)}, encoded: ${it.swift})," } + " ]",
            "squares[(Int(bytes[at]) | Int(bytes[at + 1]) << 8) << 8 | Int(bytes[at + 2])] = (at + 4, count)",
            "Double((corner.latitude + row) * 1_000 + (packed >> 14) * 2) / 100_000",
            "Double((corner.longitude + column) * 1_000 + (packed >> 5 & 511) * 2) / 100_000",
            "rise: Float(packed & 31)",
            "static let lastRow = 400, lastColumn = 255",
            "if rawHighRow < 0 || rawLowRow > Self.lastRow || rawHighCol < 0 || rawLowCol > Self.lastColumn { return [] }",
        )) {
            assertTrue("Swift no longer has: $rule", rules.contains(rule))
        }
        assertEquals(
            listOf(2_180 to 11_990) + overseas.map { it.latitude to it.longitude },
            Controls.regions.map { it.cornerLatitude to it.cornerLongitude },
        )
    }

    private fun grouped(value: Int): String = "${value / 1_000}_${(value % 1_000).toString().padStart(3, '0')}"

    /** Decision 2359's tables: where Swift has them, and the sizes and bits `tools/road-overpass` and iOS have too. */
    private class Overseas(
        val file: String, val swift: String, val latitude: Int, val longitude: Int,
        val latitudes: ClosedRange<Double>, val longitudes: ClosedRange<Double>,
        val count: Int, val squares: Int, val bits: String,
    )

    private val overseas = listOf(
        Overseas("Kansai", "kansai", 3_330, 13_410, 33.3..35.8, 134.1..136.5, 15_795, 816, "c93c9df28f7b9a4092e1076084face71dd6d99662a365fa15bcc1d70a5ca3df8"),
        Overseas("Kyushu", "kyushuWest", 3_090, 12_940, 30.9..34.5, 129.4..131.09999, 6_847, 581, "21c7dff4a1c7cd7a392ea3f3b81e64b5b039250a1971318a179a3a0c2085b35a"),
        Overseas("Kyushu", "kyushuEastYamaguchi", 3_090, 13_110, 30.9..34.5, 131.1..132.5, 3_638, 429, "0476cd695fd3a126214efc5606c3b4adfca71f419322bbb5593fa2b1051ae7e6"),
        Overseas("HongKong", "hongKong", 2_210, 11_380, 22.1..22.7, 113.8..114.5, 5_277, 239, "63264215922ee287b7d1f8ead4517acb62be2977ec703903fa72fc837c8418a3"),
        Overseas("Rovaniemi", "rovaniemi", 6_630, 2_540, 66.3..66.7, 25.4..26.2, 44, 5, "c6c8a702fe46cb895cc31e5d41986f743cc8e96a57eba792b80ae7b2f691e99c"),
    )

    private fun every(region: Controls.Region): List<Controls.Point> =
        (0..400).flatMap { row -> (0..255).flatMap { column -> region.points(row, column) } }

    /** Decision 2359: each overseas table is Swift's text, so every point is Swift's to the bit. */
    @Test
    fun theOverseasTablesAreSwiftsToTheBit() {
        assertEquals(1 + overseas.size, Controls.regions.size)
        for ((expected, region) in overseas.zip(Controls.regions.drop(1))) {
            val name = expected.swift
            val source = StringsAndWiringTestSources
                .repositoryFile("Sources/GamePresentation/Map3DRoadOverpassControlPoints+${expected.file}.swift").readText()
            val opening = "static let $name = \"\"\"\n"
            assertEquals("one table $name", 2, source.split(opening).size)
            val theirs = Controls.Region(expected.latitude, expected.longitude, source.substringAfter(opening).substringBefore("\"\"\""))
            val points = every(region)
            assertEquals(name, expected.count, region.count)
            assertEquals(name, expected.squares, region.squareCount)
            assertEquals(name, expected.bits, bits(points))
            assertEquals(name, bits(every(theirs)), bits(points))
            // The whole range finds the table and nothing of the others'.
            assertEquals(name, points, Controls.points(expected.latitudes, expected.longitudes))
            assertTrue(name, points.all { it.rise in 5f..27f && it.latitude in expected.latitudes && it.longitude in expected.longitudes })
            assertEquals("$name: no point twice", points.size, points.map { it.latitude to it.longitude }.toSet().size)
            for (row in 0..400) for (column in listOf(0, 255)) assertTrue("$name $row $column", region.points(row, column).isEmpty())
            for (column in 0..255) for (row in listOf(0, 400)) assertTrue("$name $row $column", region.points(row, column).isEmpty())
        }
    }

    /** Decision 2359: a city finds its own table's points; the border between Kyushu's two gives none twice. */
    @Test
    fun aPlaceFindsOnlyItsOwnTable() {
        fun table(latitudes: ClosedRange<Double>, longitudes: ClosedRange<Double>): List<Int> =
            Controls.regions.indices.filter { Controls.points(latitudes, longitudes, listOf(Controls.regions[it])).isNotEmpty() }
        assertEquals("臺北", listOf(0), table(25.03..25.06, 121.50..121.54))
        assertEquals("大阪", listOf(1), table(34.66..34.72, 135.47..135.53))
        assertEquals("博多", listOf(2), table(33.57..33.62, 130.38..130.44))
        assertEquals("新山口", listOf(3), table(34.05..34.13, 131.35..131.45))
        assertEquals("香港", listOf(4), table(22.27..22.34, 114.14..114.22))
        assertEquals("羅瓦涅米", listOf(5), table(66.47..66.53, 25.66..25.80))
        val border = Controls.points(30.9..34.5, 130.9..131.3)
        assertEquals("131.10° E", border.size, border.toSet().size)
        assertEquals(border.size, Controls.points(30.9..34.5, 130.9..131.09999).size + Controls.points(30.9..34.5, 131.1..131.3).size)
        for ((latitudes, longitudes) in listOf(35.6..35.7 to 139.7..139.8, 22.2..22.5 to 113.0..113.79, 66.71..67.0 to 25.4..26.2, 29.0..30.89 to 129.0..133.0)) {
            assertTrue("$latitudes $longitudes", Controls.points(latitudes, longitudes).isEmpty())
        }
    }

    @Test
    fun theTableIsWholeAndInTaiwan() {
        val region = Controls.regions.first()
        assertEquals(12_391, region.count)
        assertEquals(915, region.squareCount)
        val all = all()
        assertEquals(12_391, all.size)
        assertTrue(all.all { it.rise in 5f..27f && it.latitude in 21.8..25.4 && it.longitude in 119.9..122.1 })
        assertEquals("no point twice", all.size, all.map { it.latitude to it.longitude }.toSet().size)
    }

    @Test
    fun everyPointAndSquareIsSwiftsToTheBit() {
        assertEquals("d0dc19889b0ea43535fea947397c37046f0709345c544a79e0877472c90ca45d", bits(all()))
        val region = Controls.regions.first()
        val squares = (0..400).flatMap { row ->
            (0..255).mapNotNull { column -> region.points(row, column).size.takeIf { it > 0 }?.let { "$row $column $it" } }
        }
        assertEquals(915, squares.size)
        assertEquals("43 90 3", squares.first())
        assertEquals("338 151 3", squares.last())
        assertEquals("17ebe237f4deee42b291b093906dd6aff00d137be5def83c77fb1abaf17cae51", sha256(squares.joinToString("\n") + "\n"))
    }

    // endregion

    // region Looking up

    private class Area(
        val name: String,
        val latitudes: ClosedRange<Double>,
        val longitudes: ClosedRange<Double>,
        /** What Swift gives: the points, those strictly in the range, and [bits]. */
        val count: Int,
        val inside: Int,
        val bits: String,
        /** Where Swift lays the first point, world units, in a new game's world with its middle in the area's. */
        val x: Double,
        val y: Double,
    )

    private val areas = listOf(
        Area(
            "圓山", 25.065..25.085, 121.515..121.535, 137, 83,
            "86ce2009f3c7dc6e03274cd5145751651d09fbfe632b26258b7d0926e9c52a38", 437430.6826049222, 610347.0805421551,
        ),
        Area(
            "建國／市民", 25.04..25.05, 121.53..121.54, 41, 28,
            "499f15c3a5ec5a689441f9cb806b7e8527f7332e1d217bd898e81d79aab13053", 536551.6932664068, 540104.1300826562,
        ),
        Area(
            "板橋台 64", 25.005..25.035, 121.445..121.475, 102, 54,
            "e7a7a4b78ee2fa05cfa5b8793a2257167862d95224e2a94305ac772f263c6ae5", 473415.580784015, 658217.358666715,
        ),
        Area(
            "高雄中正", 22.62..22.64, 120.30..120.34, 40, 38,
            "d6165b2cff2ec7a0879875c5c3410b73d0d89a88978334bc84087d9b4fc3664c", 634895.1120306763, 590258.1609931769,
        ),
        Area(
            "新竹", 24.78..24.82, 120.96..121.03, 247, 174,
            "e7cdeba828a903086853260605913ae122620aed3119237794fb761e1e88296c", 585081.6813211332, 658502.3958840094,
        ),
    )

    private fun degrees(value: Double): Long = Bed.SwiftMath.roundHalfAwayDouble(value * 1e7).toLong()

    /** A frame with its middle at [latitude] and [longitude], in a world of [side] units. */
    private fun frame(latitude: Double, longitude: Double, side: Double): WorldFrame =
        WorldFrame(requireNotNull(GeoAnchor.create(degrees(latitude), degrees(longitude))), middleX = side / 2, middleY = side / 2)

    @Test
    fun theAreasGiveSwiftsPoints() {
        for (area in areas) {
            val points = Controls.points(area.latitudes, area.longitudes)
            assertEquals(area.name, area.count, points.size)
            assertEquals(area.name, area.inside, points.count { it.latitude in area.latitudes && it.longitude in area.longitudes })
            assertEquals(area.name, area.bits, bits(points))
            // None missed: whatever of the whole table lies in the range is there.
            val inside = all().filter { it.latitude in area.latitudes && it.longitude in area.longitudes }
            assertTrue(area.name, points.containsAll(inside))
        }
    }

    @Test
    fun theAreasLieWhereSwiftLaysThem() {
        for (area in areas) {
            val middle = frame(
                (area.latitudes.start + area.latitudes.endInclusive) / 2, (area.longitudes.start + area.longitudes.endInclusive) / 2, 1_048_576.0,
            )
            val first = Controls.points(area.latitudes, area.longitudes).first()
            val at = middle.worldPosition(latitude = first.latitude, longitude = first.longitude)
            assertEquals(area.name, area.x, at.x, 1e-6)
            assertEquals(area.name, area.y, at.y, 1e-6)
        }
    }

    @Test
    fun aRangeTakesWholeSquaresAndNothingBeyondThem() {
        val region = Controls.regions.first()
        // One place takes its whole square, wherever in it.
        val square = region.points(row = 324, column = 163)
        assertTrue(square.isNotEmpty())
        assertEquals(square, Controls.points(25.045..25.045, 121.535..121.535))
        assertEquals(square, Controls.points(25.0401..25.0499, 121.5301..121.5399))
        assertEquals(square + region.points(324, 164), Controls.points(25.045..25.045, 121.535..121.545))
        assertEquals(square + region.points(325, 163), Controls.points(25.045..25.055, 121.535..121.535))
        // The sea, Hong Kong, Tokyo, and the wrong way round.
        assertTrue(Controls.points(23.0..23.01, 119.95..119.96).isEmpty())
        assertTrue(Controls.points(22.2..22.5, 113.9..114.3, listOf(region)).isEmpty())
        assertTrue(Controls.points(35.6..35.7, 139.7..139.8).isEmpty())
        assertTrue(Controls.points(25.05..25.04, 121.54..121.53).isEmpty())
        assertTrue(region.points(row = -1, column = 163).isEmpty())
        assertTrue(region.points(row = 324, column = -1).isEmpty())
        assertTrue(region.points(row = 324, column = 256).isEmpty())
    }

    /** A table for another country is one more region: each keeps to its own corner. */
    @Test
    fun moreRegionsAreLookedUpSideBySide() {
        fun encoded(row: Int, column: Int, rise: Int, east: Int, north: Int): String {
            val packed = rise or (east shl 5) or (north shl 14)
            val bytes = listOf(row, row shr 8, column, 1, packed, packed shr 8, packed shr 16)
            return Base64.getEncoder().encodeToString(ByteArray(bytes.size) { bytes[it].toByte() })
        }
        val tokyo = Controls.Region(3_500, 13_900, encoded(row = 65, column = 75, rise = 12, east = 499, north = 250))
        // In its very corner, where a range beside the region must not find it.
        val helsinki = Controls.Region(6_000, 2_400, encoded(row = 0, column = 0, rise = 31, east = 0, north = 0))
        val regions = listOf(Controls.regions.first(), tokyo, helsinki)

        assertEquals(listOf(Controls.Point(35.655, 139.75998, 12f)), Controls.points(35.6..35.7, 139.7..139.8, regions))
        assertEquals(listOf(Controls.Point(60.0, 24.0, 31f)), Controls.points(60.0..60.1, 24.0..24.1, regions))
        assertEquals(all(), Controls.points(21.8..25.4, 119.9..122.1, regions))
        assertEquals("every region, in order", 12_393, Controls.points(20.0..61.0, 23.0..141.0, regions).size)
        assertTrue(Controls.points(59.0..59.5, 23.0..23.5, regions).isEmpty())
    }

    /** Decision 2346: a range wholly beside a table finds nothing in it, even with points in every edge square and corner. */
    @Test
    fun aRangeBesideATableDoesNotFindItsEdgeSquares() {
        // A point in the middle of squares 0, 200 and 400 north by 0, 100 and 255 east, but not the middle
        // one (the same table on iOS).
        val region = Controls.Region(
            3_000, 13_000, "AAAAAUmfPgAAZAFJnz4AAP8BSZ8+yAAAAUmfPsgA/wFJnz6QAQABSZ8+kAFkAUmfPpAB/wFJnz4=",
        )
        fun count(latitudes: ClosedRange<Double>, longitudes: ClosedRange<Double>) =
            Controls.points(latitudes, longitudes, listOf(region)).size
        assertEquals(8, region.count)
        for ((side, latitudes, longitudes) in listOf(
            Triple("south", 29.0..29.995, 129.0..134.0), Triple("north", 34.015..35.0, 129.0..134.0),
            Triple("west", 29.0..35.0, 129.0..129.995), Triple("east", 29.0..35.0, 132.565..134.0),
            Triple("south-west", 29.0..29.5, 129.0..129.5), Triple("north-east", 34.5..35.0, 133.0..134.0),
            Triple("far", 66.4..66.6, 25.6..25.8),
        )) {
            assertEquals(side, 0, count(latitudes, longitudes))
        }
        // The edges themselves are still looked up, and the whole table is.
        assertEquals("row 0", 3, count(29.0..30.005, 129.0..134.0))
        assertEquals("row 400", 3, count(34.005..35.0, 129.0..134.0))
        assertEquals("column 0", 3, count(29.0..35.0, 129.0..130.005))
        assertEquals("column 255", 3, count(29.0..35.0, 132.555..134.0))
        assertEquals(8, count(29.0..35.0, 129.0..134.0))
    }

    /**
     * Two tables side by side, Kyushu's west and east of 131.10° E: each answers for its own side, and a range
     * over both finds every point once. The bits are what `tools/road-overpass` and iOS have too.
     */
    @Test
    fun tablesSideBySideKeepToTheirOwnSides() {
        val west = Controls.Region(3_090, 12_940, "DwGoAbVVYRABqQJuPhfpxj4=")
        val east = Controls.Region(3_090, 13_110, "EAEAAg8AF2qhaBEBAQH7DSc=")
        fun bits(regions: List<Controls.Region>, longitudes: ClosedRange<Double>): List<List<Long>> =
            Controls.points(33.6..33.65, longitudes, regions)
                .map { listOf(it.latitude.toRawBits(), it.longitude.toRawBits(), it.rise.toRawBits().toLong()) }
        val western = listOf(
            listOf(0x4040_cf13_6a40_0fbb, 0x4060_62ab_b44e_50c6, 0x41a8_0000L),
            listOf(0x4040_cf98_73ff_ac1d, 0x4060_6333_0941_c821, 0x4160_0000L),
            listOf(0x4040_d000_a7c5_ac47, 0x4060_62ea_4a8c_154d, 0x4110_0000L),
        )
        val eastern = listOf(
            listOf(0x4040_cf98_73ff_ac1d, 0x4060_6333_3333_3333, 0x4170_0000L),
            listOf(0x4040_d06e_19b9_0eaa, 0x4060_635e_f1fd_debe, 0x4120_0000L),
            listOf(0x4040_d10a_137f_38c5, 0x4060_6397_4e65_bea1, 0x41d8_0000L),
        )
        assertEquals(western, bits(listOf(west, east), 131.0..131.095))
        assertEquals(eastern, bits(listOf(west, east), 131.105..131.2))
        assertEquals(western + eastern, bits(listOf(west, east), 131.0..131.2))
        assertEquals("in the tables' order", eastern + western, bits(listOf(east, west), 131.0..131.2))
        // Taiwan's table beside them neither gives nor takes any.
        assertEquals(western + eastern, bits(listOf(Controls.regions.first(), west, east), 131.0..131.2))
        assertEquals(all(), Controls.points(21.8..25.4, 119.9..122.1, listOf(Controls.regions.first(), west, east)))
    }

    /** A table cut short keeps its whole squares; one that is no table has none. */
    @Test
    fun aBrokenTableIsNotReadPastItsEnd() {
        val whole = byteArrayOf(1, 0, 2, 1, 9, 0, 0)
        val cut = whole + byteArrayOf(2, 0, 2, 3, 9, 0, 0)
        val region = Controls.Region(0, 0, Base64.getEncoder().encodeToString(cut))
        assertEquals(1, region.count)
        assertEquals(listOf(Controls.Point(0.01, 0.02, 9f)), region.points(1, 2))
        assertEquals(0, Controls.Region(0, 0, "").count)
        assertEquals(0, Controls.Region(0, 0, "A").count)
    }

    // endregion

    // region On the bridges: a world 1,024 m square on ground 20 m high

    private val side = 65_536.0
    private val bed = 32f + 0.85f - Bed.BED_DROP - 20f

    /** The highest point by 建國／市民, and a frame that lays it in the middle of the world. */
    private val control = Controls.points(25.04..25.05, 121.53..121.54).maxBy { it.rise }
    private val here = frame(control.latitude, control.longitude, side)

    private fun bridge(vararg points: Pair<Double, Double>, level: Int, link: Boolean = false): Bed.BridgeInput =
        Bed.BridgeInput(Bed.RoadKind.MOTORWAY, level, points.map { Bed.Point(it.first, it.second) }, isRamp = link)

    /** A builder, with a viaduct 12 m over the ground from west to east at z = 512 when [track]. */
    private fun builder(track: Boolean = false, originX: Double = 0.0, originY: Double = 0.0): Bridge.Builder {
        val pieces = if (!track) {
            emptyList()
        } else {
            (0 until 56).map { index ->
                Bed.TrackPiece(
                    a = Bed.Vec3(64f + index * 16f, 32.85f, 512f), b = Bed.Vec3(80f + index * 16f, 32.85f, 512f),
                    groundA = 20f, groundB = 20f, opensBefore = index == 0, opensAfter = index == 55,
                    isTunnel = false, isViaduct = true, girderDepth = 1.8f, isEmbedded = false,
                )
            }
        }
        return Bridge.Builder(originX, originY, drawnGround = { _, _ -> 20f }, trackCover = Bed.TrackCover.fromPieces(pieces))
    }

    private fun map(vararg bridges: Bed.BridgeInput) = Bed.BaseMapInput(bridges = bridges.toList())

    @Test
    fun theReferencesAreThePointsInTheScenesMetres() {
        val map = map(bridge(112.0 to 512.0, 912.0 to 512.0, level = 1))
        val references = Controls.references(map, here, originX = 0.0, originY = 0.0)
        val at = references.single { abs(it.point.x - 512) < 1e-6 && abs(it.point.z - 512) < 1e-6 }
        assertEquals(control.rise, at.rise, 0f)
        // The squares the bridge runs through, and in the table's order.
        val reach = requireNotNull(Controls.reach(map.bridges.map { it.points }, here, 0.0, 0.0))
        assertTrue(control.latitude in reach.latitudes.start - 1e-9..reach.latitudes.endInclusive + 1e-9)
        assertTrue(control.longitude in reach.longitudes)
        assertEquals(Controls.points(reach.latitudes, reach.longitudes).map { it.rise }, references.map { it.rise })
        // The same place in a scene that starts elsewhere in the world.
        val moved = Controls.references(map(bridge(12.0 to 412.0, 812.0 to 412.0, level = 1)), here, originX = 6_400.0, originY = 6_400.0)
        assertTrue(moved.any { abs(it.point.x - 412) < 1e-6 && abs(it.point.z - 412) < 1e-6 && it.rise == control.rise })
        // Nothing with no bridge, or only a point of one.
        assertNull(Controls.reach(emptyList(), here, 0.0, 0.0))
        assertTrue(Controls.references(map(), here, 0.0, 0.0).isEmpty())
        assertTrue(Controls.references(map(bridge(512.0 to 512.0, level = 1)), here, 0.0, 0.0).isEmpty())
    }

    /** A viaduct crossing nothing lay on the ground; the reference holds it up, smoothly, at most at its own level. */
    @Test
    fun theReferenceHoldsUpAViaductThatCrossesNothing() {
        assertTrue(control.rise > 9f)
        val middle = Bed.Point(512.0, 512.0)
        for (level in 1..2) {
            val map = map(bridge(112.0 to 512.0, 912.0 to 512.0, level = level))
            val builder = builder()
            assertEquals("on the ground without a place", 0f, builder.pieceRise(Controls.bridgeDecks(builder, map, null), 0, middle), 0f)
            val held = Controls.bridgeDecks(builder, map, here)
            val expected = minOf(Bridge.rise(level), control.rise)
            assertEquals("level $level", expected, builder.pieceRise(held, 0, middle), 0.01f)
            var before: Float? = null
            for (x in 112..912 step 4) {
                val rise = builder.pieceRise(held, 0, Bed.Point(x.toDouble(), 512.0))
                assertTrue("level $level over its own height at $x", rise <= Bridge.rise(level) + 0.01f)
                before?.let { assertTrue("level $level a step at $x", abs(rise - it) <= 4 * 0.05f + 0.01f) }
                before = rise
            }
        }
    }

    /** A link road is left alone, and so is a viaduct where the table has nothing. */
    @Test
    fun theReferenceLeavesLinksAndOtherPlacesAlone() {
        val line = arrayOf(112.0 to 512.0, 912.0 to 512.0)
        val link = Controls.bridgeDecks(builder(), map(bridge(*line, level = 1, link = true)), here)
        assertTrue(link.decks.all { it.controls.isEmpty() })
        val main = map(bridge(*line, level = 1))
        assertFalse(Controls.bridgeDecks(builder(), main, here).decks.all { it.controls.isEmpty() })
        val tokyo = Controls.bridgeDecks(builder(), main, frame(35.68, 139.76, side))
        assertTrue(tokyo.decks.all { it.controls.isEmpty() })
    }

    /** The reference never outweighs the track: under a viaduct the road keeps under its girder, over it, over its trains. */
    @Test
    fun theReferenceGivesWayToTheTrack() {
        val middle = Bed.Point(512.0, 512.0)
        val builder = builder(track = true)
        val under = Controls.bridgeDecks(builder, map(bridge(512.0 to 112.0, 512.0 to 912.0, level = 1)), here)
        assertFalse(under.decks[0].controls.isEmpty())
        assertTrue(builder.pieceRise(under, 0, middle) <= bed - Bridge.UNDER_VIADUCT + 0.05f)
        val over = Controls.bridgeDecks(builder, map(bridge(512.0 to 112.0, 512.0 to 912.0, level = 3)), here)
        assertFalse(over.decks[0].controls.isEmpty())
        assertTrue(builder.pieceRise(over, 0, middle) >= bed + Bridge.OVER_TRACK - 0.05f)
    }

    // endregion
}
