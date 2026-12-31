package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sqrt
import io.github.a91453.railwaygame.Map3DHorizonBeacon as Beacon
import io.github.a91453.railwaygame.Map3DHorizonRingsEngine as Rings
import io.github.a91453.railwaygame.Map3DHorizonTriple as Triple3

/**
 * Decision 2363: the real mountains round the 3D map, 3 to 35 km off. The nine
 * made-up maps are `Map3DHorizonRingsTests.swift`'s, and `horizon_rings_ios.txt`
 * is what it writes for them: the file's bytes, the window read from them and
 * every vertex have to come out the same here.
 */
class Map3DHorizonRingsEngineTest {
    /** Middle row and column, height, and how fast it falls. */
    private data class Hill(val row: Int, val column: Int, val height: Int, val fall: Int)

    /** A map of heights worked out in whole numbers, so both platforms make the same bytes. */
    private data class Land(
        val north: Double = 24.0,
        val west: Double = 121.0,
        val cell: Double = 0.005,
        val rows: Int = 240,
        val columns: Int = 240,
        /** Every cell at least this high. */
        val floor: Int = 0,
        val hills: List<Hill> = emptyList(),
        /** Sea from this column on. */
        val seaFrom: Int = Int.MAX_VALUE,
    ) {
        fun height(row: Int, column: Int): Int = if (column >= seaFrom) 0 else hills.fold(floor) { best, hill ->
            val down = row - hill.row
            val across = column - hill.column
            max(best, hill.height - (down * down + across * across) * hill.fall)
        }

        val file: ByteArray get() = heightFile(north, west, cell, List(rows) { row -> List(columns) { height(row, it) } })
    }

    private class Case(
        val name: String,
        val land: Land,
        val eyeY: Double,
        val air: Map3DHorizonAir,
        val latitude: Double = 23.4037,
        val longitude: Double = 121.6021,
        val placeMinimum: Double = Rings.NEAREST_PLACE,
        val strip: Rings.BuiltStrip? = null,
        val beacons: List<Beacon> = emptyList(),
    ) {
        val projection = Map3DHorizonProjection(latitude + 0.031, longitude - 0.047, 8_192.0, 8_192.0)
        val bytes = land.file
        val grid = Map3DHeightFile.of(ByteBuffer.wrap(bytes))
        val x = projection.x(longitude)
        val z = projection.z(latitude)
        val window = checkNotNull(Map3DHorizonWindow.of(grid, projection, x, z))
        val rings = checkNotNull(Rings.build(window, x, eyeY, z, placeMinimum, strip))
        val vertices = rings.vertices(air, beacons)
    }

    private fun made(name: String) = cases.first { it.name == name }

    private fun colour(packed: Int) = Triple3((packed and 0xFF) / 255.0, (packed shr 8 and 0xFF) / 255.0, (packed shr 16 and 0xFF) / 255.0)

    // MARK: - The same as iOS's

    @Test
    fun everyVertexIsTheOneIosWorksOut() {
        val ios = checkNotNull(javaClass.classLoader?.getResource("horizon_rings_ios.txt")).readText().trim().lines().map { it.split(" ") }
        assertEquals(9 * (1 + 16 * 4), ios.size)
        var at = 0
        var worst = 0.0
        for (case in cases) {
            val told = ios[at++]
            val name = case.name
            val (file, size, window, vertices) = told.drop(2)
            assertEquals(listOf("C", name), told.take(2))
            assertEquals("$name: the file's bytes", file, digest(case.bytes.map { it.toLong() and 0xFF }))
            assertEquals("$name: the window", size, "${case.window.rows}x${case.window.columns}")
            assertEquals("$name: the window's heights", window, digest(case.window.maxima.map { it.toLong() }))
            val positions = case.vertices.positions
            for (segment in 0 until 128 step 8) {
                for (ring in 0 until 4) {
                    val row = ios[at++]
                    assertEquals(listOf("V", "$ring", "$segment"), row.take(3))
                    val vertex = (ring * 129 + segment) * 3
                    val here = listOf(positions[vertex * 3], positions[vertex * 3 + 2]) + (0 until 3).map { positions[(vertex + it) * 3 + 1] }
                    for ((mine, his) in here.zip(row.subList(3, 8))) worst = max(worst, abs(mine.toDouble() - his.toDouble()))
                    for (corner in 0 until 3) {
                        val mine = colour(case.vertices.colours[vertex + corner])
                        val his = colour(row[8 + corner].toLong(16).toInt())
                        worst = max(worst, max(abs(mine.x - his.x), max(abs(mine.y - his.y), abs(mine.z - his.z))))
                    }
                }
            }
            // Every one of the 1,548, to a tenth of a millimetre.
            val every = (0 until Rings.VERTEX_COUNT).flatMap { vertex ->
                (0 until 3).map { Math.round(positions[vertex * 3 + it].toDouble() * 10_000) } + (case.vertices.colours[vertex].toLong() and 0xFFFFFFFFL)
            }
            assertEquals("$name: every vertex", vertices, digest(every))
        }
        assertTrue("off iOS's by $worst", worst < 1e-4)
        println("Horizon rings: 9 maps, ${9 * Rings.VERTEX_COUNT} vertices, off iOS's by $worst")
        System.getenv("HORIZON_RINGS_DUMP")?.let { compareEveryVertex(File(it)) }
    }

    /** Against every vertex iOS's test wrote to [dump] (`HORIZON_RINGS_DUMP`), not only every eighth column's. */
    private fun compareEveryVertex(dump: File) {
        val rows = dump.readLines().map { it.split(" ") }
        assertEquals(9 * Rings.VERTEX_COUNT, rows.size)
        var worst = 0.0
        var colours = 0
        for ((index, row) in rows.withIndex()) {
            val case = cases[index / Rings.VERTEX_COUNT]
            val vertex = index % Rings.VERTEX_COUNT
            assertEquals(case.name, row[0])
            for (axis in 0 until 3) worst = max(worst, abs(case.vertices.positions[vertex * 3 + axis].toDouble() - row[1 + axis].toFloat()))
            if (case.vertices.colours[vertex] != row[4].toUInt().toInt()) colours += 1
        }
        println("Horizon rings, every vertex: ${rows.size}, places off by at most $worst m, $colours colours differ")
        assertTrue(worst < 1e-4 && colours == 0)
    }

    // MARK: - The file and the window

    /** Each square is the highest of its cells, the squares at the end of the file of the one to three cells left there, and none past it. */
    @Test
    fun aSquareIsTheHighestOfItsCells() {
        val rows = List(10) { row -> List(11) { column -> (row * 37 + column * 53) % 97 - 20 } }
        val grid = Map3DHeightFile.of(ByteBuffer.wrap(heightFile(24.0, 121.0, 0.25, rows)))
        val squares = grid.blockMaxima(0..3, 0..3)
        for (down in 0..3) {
            for (across in 0..3) {
                val cells = (0 until 10).filter { it / 4 == down }.flatMap { row -> (0 until 11).filter { it / 4 == across }.map { rows[row][it] } }
                assertEquals("$down, $across", cells.maxOrNull() ?: 0, squares[down * 4 + across].toInt())
            }
        }
        assertEquals(listOf(squares[5], squares[6], squares[9], squares[10]), grid.blockMaxima(1..2, 1..2).toList())
        assertEquals(0, grid.blockMaxima(IntRange.EMPTY, 0..2).size)
        // All under the sea stays under it; a row that does not decode is 0.
        assertEquals(listOf<Short>(-7), one(listOf(-9, -7, -8, -9)).blockMaxima(0..0, 0..0).toList())
        val broken = heightFile(24.0, 121.0, 0.25, listOf(listOf(40, 50, 60, 70)))
        broken[broken.size - 1] = (broken.last().toInt() or 0x80).toByte()
        assertEquals(listOf<Short>(0), Map3DHeightFile.of(ByteBuffer.wrap(broken)).blockMaxima(0..0, 0..0).toList())
    }

    private fun one(row: List<Int>) = Map3DHeightFile.of(ByteBuffer.wrap(heightFile(24.0, 121.0, 0.25, listOf(row))))

    @Test
    fun aFileOutOfShapeIsRefused() {
        val whole = heightFile(24.0, 121.0, 0.25, listOf(listOf(1, 2, 3), listOf(4, 4, 4)))
        Map3DHeightFile.of(ByteBuffer.wrap(whole))
        // A part of a larger buffer, whatever its byte order.
        val padded = ByteBuffer.wrap(ByteArray(7) + whole + ByteArray(5))
        padded.position(7).limit(7 + whole.size)
        assertEquals(listOf<Short>(4), Map3DHeightFile.of(padded).blockMaxima(0..0, 0..0).toList())
        for (bad in listOf(
            ByteArray(0), whole.copyOf(20), whole.copyOf(whole.size - 1), whole + 0, whole.clone().also { it[0] = 'X'.code.toByte() },
            whole.clone().also { it[4] = 2 },
        )) {
            assertThrows(IllegalArgumentException::class.java) { Map3DHeightFile.of(ByteBuffer.wrap(bad)) }
        }
    }

    /** The ground sinks to the sea over the file's last 2 km, and off the file there is none. */
    @Test
    fun theGroundSinksToTheSeaAtTheFilesEdge() {
        val made = made("edge")
        val x = made.projection.x(121.8)
        val north = made.projection.z(24.0)
        assertEquals(0.0, made.window.height(x, north - 1), 0.0)
        assertEquals(0.0, made.window.height(x, north), 0.0)
        assertEquals(150.0, made.window.height(x, north + 1_000), 0.01)
        assertEquals(300.0, made.window.height(x, north + 2_001), 0.0)
        val east = made.projection.x(121 + 197 * 0.005)
        val z = made.projection.z(23.7)
        val atEdge = checkNotNull(Map3DHorizonWindow.of(made.grid, made.projection, east, z))
        assertEquals(0.0, atEdge.height(east + 0.01, z), 0.0)
        assertEquals(150.0, atEdge.height(east - 1_000, z), 0.01)
    }

    @Test
    fun noHeightsNoRings() {
        val made = made("plain")
        assertNull(Map3DHorizonWindow.of(made.grid, made.projection, 400_000.0, 0.0))
        assertNull(Map3DHorizonWindow.of(made.grid, made.projection, Double.NaN, 0.0))
        assertNull(Rings.build(made.window, 0.0, Double.POSITIVE_INFINITY, 0.0))
        val sea = Map3DHeightFile.of(ByteBuffer.wrap(Land().file))
        val window = checkNotNull(Map3DHorizonWindow.of(sea, made.projection, 0.0, 0.0))
        val rings = checkNotNull(Rings.build(window, 0.0, 50.0, 0.0))
        assertFalse(rings.hasLand)
        assertTrue(made.rings.hasLand)
        assertEquals(1, rings.vertices(made.air, made("night").beacons).colours.toSet().size)
    }

    // MARK: - The rings

    @Test
    fun everyRingHasTheSameShape() {
        assertEquals(1_548, Rings.VERTEX_COUNT)
        assertEquals(2_048, Rings.TRIANGLE_COUNT)
        assertEquals(6_144, Rings.INDICES.size)
        assertEquals((0 until 1_548).toSet(), Rings.INDICES.map { it.toInt() }.toSet())
        for (made in cases) {
            val positions = made.vertices.positions
            assertEquals(1_548 * 3, positions.size)
            assertEquals(1_548, made.vertices.colours.size)
            assertTrue(positions.all { it.isFinite() })
            assertTrue(made.vertices.colours.all { it ushr 24 == 253 })
            for (triangle in 0 until Rings.TRIANGLE_COUNT) {
                val (p, q, r) = (0 until 3).map { corner ->
                    val vertex = Rings.INDICES[triangle * 3 + corner].toInt()
                    DoubleArray(3) { positions[vertex * 3 + it].toDouble() }
                }
                val a = DoubleArray(3) { q[it] - p[it] }
                val b = DoubleArray(3) { r[it] - p[it] }
                val normal = doubleArrayOf(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
                assertTrue("${made.name} $triangle: no area", sqrt(normal.sumOf { it * it }) > 100)
                assertTrue("${made.name} $triangle: faces away from the eye", normal[0] * p[0] + normal[2] * p[2] < 0)
            }
            // The last column is the first one again.
            for (ring in 0 until 4) {
                val first = ring * 387
                val last = first + 128 * 3
                assertEquals(positions.slice(first * 3 until first * 3 + 9), positions.slice(last * 3 until last * 3 + 9))
                assertEquals(made.vertices.colours.slice(first until first + 3), made.vertices.colours.slice(last until last + 3))
            }
        }
    }

    /** North is -z, east +x: a hill north of the eye stands in segment 0, one to the east in segment 32. */
    @Test
    fun theRingsFaceTheWayTheMapDoes() {
        for ((row, column, segment) in listOf(Triple(100, 120, 0), Triple(120, 140, 32), Triple(140, 120, 64), Triple(120, 100, 96))) {
            val grid = Map3DHeightFile.of(ByteBuffer.wrap(Land(hills = listOf(Hill(row, column, 900, 20))).file))
            val window = checkNotNull(Map3DHorizonWindow.of(grid, Map3DHorizonProjection(23.3975, 121.6025, 0.0, 0.0), 0.0, 0.0))
            val rings = checkNotNull(Rings.build(window, 0.0, 10.0, 0.0))
            val highest = rings.columns.indices.maxBy { rings.columns[it].rawElevation }
            val apart = (highest % 128 - segment + 128) % 128
            assertTrue("$segment: ${highest % 128}", apart <= 3 || apart >= 125)
        }
    }

    @Test
    fun theRidges() {
        for (made in cases) {
            for ((index, column) in made.rings.columns.withIndex()) {
                assertTrue(column.place >= made.placeMinimum && column.place >= column.distance)
                assertTrue(column.foot <= column.ridge - 30 + 1e-9)
                assertTrue(hypot(made.vertices.positions[(index / 128 * 129 + index % 128) * 9], made.vertices.positions[(index / 128 * 129 + index % 128) * 9 + 2]) < Rings.FAR_PLANE)
                if (index >= 128) assertTrue(column.place > made.rings.columns[index - 128].place)
                if (column.isSea) {
                    assertEquals(-Rings.drop(column.place), column.ridge, 1e-9)
                } else {
                    assertTrue(column.elevation >= column.rawElevation - 0.15 * abs(column.rawElevation) - 1e-12)
                }
            }
        }
        assertEquals(9_800.0, made("pushed").rings.columns[14].place, 20.0)
        assertEquals(7_200.0, made("pushed").rings.columns[60].place, 1e-9)
    }

    @Test
    fun whenToWorkItOutAgain() {
        assertFalse(Rings.shouldRebuildRing(800.0, -200.0))
        assertTrue(Rings.shouldRebuildRing(801.0, 0.0))
        assertTrue(Rings.shouldRebuildRing(0.0, -201.0))
        assertFalse(Rings.shouldRebuildWindow(10_000.0))
        assertTrue(Rings.shouldRebuildWindow(10_001.0))
        assertTrue(Rings.shouldDraw(-2.0))
        assertFalse(Rings.shouldDraw(-2.01))
        assertEquals(3_300.0, Rings.placeMinimum(200.0, 2_000.0), 0.0)
        assertEquals(7_200.0, Rings.placeMinimum(1_400.0, 5_500.0), 0.0)
    }

    /** The mountain behind a landmark of nearly its brightness moves off to 0.06, all of what is drawn behind it on one side of it. */
    @Test
    fun aMountainStandsOffFromTheLandmarkBeforeIt() {
        val made = made("night")
        val before = made.rings.vertices(made.air).colours
        for (segment in listOf(0, 40, 127)) {
            for (offset in listOf(0.008, -0.008, 0.0, 0.055, -0.055)) {
                val mountain = Rings.luma(made.rings.colours(made.air)[128 + segment][0])
                val beacon = Beacon((segment + 0.5) / 128 * 2 * PI, 5_000.0, mountain - offset)
                val after = made.rings.vertices(made.air, listOf(beacon)).colours
                val sides = mutableSetOf<Boolean>()
                for (ring in 0 until 4) {
                    for (column in listOf(segment + 127, segment, segment + 1).map { it % 128 }) {
                        for (row in 0 until 3) {
                            val vertex = (ring * 129 + column) * 3 + row
                            if (made.rings.columns[ring * 128 + column].distance <= beacon.distance) {
                                assertEquals(before[vertex], after[vertex])
                                continue
                            }
                            val now = Rings.luma(colour(after[vertex]))
                            assertTrue(abs(now - beacon.luma) >= 0.06 - 1e-6)
                            assertTrue(abs(now - Rings.luma(colour(before[vertex]))) <= 0.12 + 0.006)
                            if (ring == 1) sides.add(now > beacon.luma)
                        }
                    }
                }
                assertEquals(1, sides.size)
                if (offset != 0.0) assertEquals(setOf(offset > 0), sides)
            }
        }
        assertEquals(made.vertices.colours.toList(), made.rings.vertices(made.air, made.beacons.reversed()).colours.toList())
    }

    @Test
    fun whoseMountains() {
        assertEquals(Rings.Region.TAIWAN, Rings.Region.of(25.05, 121.52))
        assertEquals(Rings.Region.HONG_KONG, Rings.Region.of(22.29, 114.17))
        assertEquals(Rings.Region.KANSAI, Rings.Region.of(34.99, 135.76))
        assertEquals(Rings.Region.KYUSHU, Rings.Region.of(31.58, 130.54))
        assertEquals(Rings.Region.LAPLAND, Rings.Region.of(66.5, 25.73))
    }

    /** The scene's origin and the world's frame put a place where the game's own frame does. */
    @Test
    fun theProjectionIsTheWorldsOwn() {
        val anchor = checkNotNull(GeoAnchor.create(250_478_000, 1_215_170_000))
        val frame = RealTrainMotionEngine.WorldFrame(anchor, 524_288.0, 700_000.0)
        val projection = Map3DHorizonProjection.of(frame, 65_536.0, 128_000.0)
        for ((latitude, longitude) in listOf(25.0478 to 121.517, 25.4 to 121.1, 24.7 to 121.9)) {
            val world = frame.worldPosition(latitude, longitude)
            assertEquals((world.x - 65_536) / 64, projection.x(longitude), 1e-3)
            assertEquals((world.y - 128_000) / 64, projection.z(latitude), 1e-3)
            assertEquals(latitude, projection.latitude(projection.z(latitude)), 1e-11)
            assertEquals(longitude, projection.longitude(projection.x(longitude)), 1e-11)
        }
    }

    /** The game's own heights, read as Android reads them: Mount Qixing from the Grand Hotel, and Sakurajima from Kagoshima. */
    @Test
    fun theRealMountainsStandWhereTheyDo() {
        val resources = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "RailwayGameApp/Resources") }.firstOrNull { it.isDirectory } ?: return
        for ((file, place, least) in listOf(
            Triple("RealWorld/taiwan_heights.dat", doubleArrayOf(25.0785629, 121.5262637, 14.0, 80.0), 900.0),
            Triple("MapPacks/fukuoka/heights.dat", doubleArrayOf(31.5838, 130.5413, 91.0, 35.0), 900.0),
            Triple("MapPacks/hongkong/heights.dat", doubleArrayOf(22.2932198, 114.168548, 230.0, 35.0), 450.0),
        )) {
            val bytes = File(resources, file).takeIf { it.isFile }?.readBytes() ?: continue
            val start = System.nanoTime()
            val projection = Map3DHorizonProjection(place[0], place[1], 0.0, 0.0)
            val window = checkNotNull(Map3DHorizonWindow.of(Map3DHeightFile.of(ByteBuffer.wrap(bytes)), projection, 0.0, 0.0))
            val rings = checkNotNull(Rings.build(window, 0.0, place[3], 0.0))
            val summit = rings.columns.filter { abs(it.azimuth * 180 / PI - place[2]) < 12 && it.distance < 14_000 }.maxOf { it.ground }
            assertTrue("$file: $summit", summit > least)
            println("Horizon $file: $summit m, ${(System.nanoTime() - start) / 1_000_000} ms")
        }
    }

    private companion object {
        fun air(
            region: Rings.Region = Rings.Region.TAIWAN,
            fog: Triple3 = Triple3(0.87, 0.9, 0.91),
            fogFar: Double = 1.0,
            night: Double = 0.0,
            sun: Map3DHorizonAir.Sun? = null,
        ) = Map3DHorizonAir(fog, fogFar, Rings.ridgeColour(region, night), sun)

        /** `Map3DHorizonRingsTests.swift` has the same nine. */
        val cases: List<Case> by lazy {
            listOf(
                Case("plain", Land(floor = 30), 60.0, air()),
                Case("cone", Land(floor = 5, hills = listOf(Hill(100, 120, 1_000, 6))), 60.0, air()),
                Case(
                    "range", Land(floor = 40, hills = listOf(Hill(80, 60, 1_500, 5), Hill(75, 105, 2_600, 3), Hill(84, 150, 1_900, 9), Hill(160, 130, 700, 2))),
                    420.0, air(Rings.Region.KANSAI),
                ),
                Case("island", Land(hills = listOf(Hill(118, 134, 480, 40), Hill(60, 60, 900, 7)), seaFrom = 170), 90.0, air(Rings.Region.HONG_KONG)),
                Case(
                    "edge", Land(rows = 199, columns = 197, floor = 300, hills = listOf(Hill(3, 100, 1_200, 4))), 330.0, air(Rings.Region.KYUSHU),
                    latitude = 23.9037, longitude = 121.4521,
                ),
                Case(
                    "night", Land(floor = 8, hills = listOf(Hill(105, 122, 950, 9), Hill(140, 170, 1_700, 3))), 45.0,
                    air(fog = Triple3(0.118, 0.247, 0.294), night = 1.0),
                    beacons = listOf(Beacon(0.02, 4_100.0, 0.185), Beacon(6.27, 5_000.0, 0.16), Beacon(2.0, 9_000.0, 0.205), Beacon(-1.2, 3_600.0, 0.02)),
                ),
                Case(
                    "rain", Land(north = 67.0, west = 25.0, rows = 200, columns = 320, floor = 90, hills = listOf(Hill(70, 160, 480, 1), Hill(120, 230, 390, 2))),
                    140.0, air(Rings.Region.LAPLAND, fogFar = 0.76), latitude = 66.5039, longitude = 25.7294,
                ),
                Case(
                    "lowSun", Land(floor = 60, hills = listOf(Hill(118, 80, 1_100, 4), Hill(128, 40, 1_800, 2))), 85.0,
                    air(
                        Rings.Region.KYUSHU, fog = Triple3(0.96, 0.73, 0.55), fogFar = 0.84, night = 0.12,
                        sun = Map3DHorizonAir.Sun(Triple3(-0.95, 0.09, 0.3), Triple3(1.0, 0.7, 0.46)),
                    ),
                ),
                Case(
                    "pushed", Land(floor = 20, hills = listOf(Hill(112, 126, 800, 14), Hill(90, 150, 1_400, 5))), 800.0, air(),
                    placeMinimum = Rings.placeMinimum(1_400.0, 5_500.0), strip = Rings.BuiltStrip(0.7, 9_500.0, 1_500.0),
                ),
            )
        }

        /** The bytes of a `TWHG` v1 file. */
        fun heightFile(north: Double, west: Double, cell: Double, rows: List<List<Int>>): ByteArray {
            val body = ByteArrayOutputStream()
            fun varint(number: Int) {
                var value = number
                while (value >= 0x80) {
                    body.write(value and 0x7F or 0x80)
                    value = value shr 7
                }
                body.write(value)
            }
            val offsets = mutableListOf(0)
            for (row in rows) {
                var last = 0
                var column = 0
                while (column < row.size) {
                    val now = row[column]
                    if (now == last) {
                        var end = column
                        while (end < row.size && row[end] == last) end += 1
                        body.write(0)
                        varint(end - column)
                        column = end
                    } else {
                        varint(((now - last) shl 1) xor ((now - last) shr 31))
                        last = now
                        column += 1
                    }
                }
                offsets.add(body.size())
            }
            val out = ByteBuffer.allocate(40 + 4 * offsets.size + body.size()).order(ByteOrder.LITTLE_ENDIAN)
            out.put("TWHG".toByteArray()).putShort(1).putShort(0).putDouble(north).putDouble(west).putDouble(cell).putInt(rows.size).putInt(rows[0].size)
            offsets.forEach { out.putInt(it) }
            return out.put(body.toByteArray()).array()
        }

        /** FNV-1a over 64-bit numbers. */
        fun digest(values: List<Long>): String {
            var hash = -0x340d631b7bdddcdbL
            for (value in values) for (byte in 0 until 8) hash = (hash xor (value ushr (8 * byte) and 0xFF)) * 0x100000001B3L
            return "%016x".format(hash)
        }
    }
}
