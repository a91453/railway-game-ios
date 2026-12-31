package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRoadBedEngine.Bounds
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Point
import io.github.a91453.railwaygame.Map3DRoadBedEngine.RoadKind
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import kotlin.math.abs
import kotlin.math.hypot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2423: the base map's roads as [RealRoadMap3D] reads them, against
 * iOS's `Map3DBaseMap`. `Map3DBaseMapAndroidSweepTests` (Swift) makes the same
 * tiles, reads the same places and locks the same values: change one, change
 * the other.
 */
class RealRoadMap3DTest {
    // Made-up tiles.

    private class Dice(var state: UInt) {
        fun next(count: Int): Int {
            state = state * 1_664_525u + 1_013_904_223u
            return ((state shr 8) % count.toUInt()).toInt()
        }
    }

    /** FNV-1a, 64 bits, of the lines given, each with its line feed. */
    private class Sweep {
        private var hash = 0xcbf29ce484222325uL
        var lines = 0
        fun add(bytes: ByteArray) = bytes.forEach { hash = (hash xor (it.toULong() and 0xFFuL)) * 0x100000001b3uL }
        fun line(text: String) {
            add((text + "\n").encodeToByteArray())
            lines += 1
        }
        val text: String get() = hash.toString(16)
    }

    private class Bytes {
        private val out = ByteArrayOutputStream()

        fun varint(value: Long): Bytes = apply {
            var left = value
            while (left and 0x7FL.inv() != 0L) {
                out.write((left and 0x7F or 0x80).toInt())
                left = left ushr 7
            }
            out.write(left.toInt())
        }

        fun number(field: Int, value: Long): Bytes = varint((field shl 3).toLong()).varint(value)

        fun bytes(field: Int, value: ByteArray): Bytes = apply {
            varint((field shl 3 or 2).toLong()).varint(value.size.toLong())
            out.write(value)
        }

        fun fixed(bits: Long, size: Int): Bytes = apply { for (byte in 0 until size) out.write((bits ushr (8 * byte)).toInt() and 0xFF) }

        /** A tag's value: a [ULong] as `uint`, a [Sint] as `sint`, and the others each as their own kind. */
        fun value(value: Any): Bytes = when (value) {
            is String -> bytes(1, value.encodeToByteArray())
            is Float -> varint(2L shl 3 or 5).fixed(value.toRawBits().toLong(), 4)
            is Double -> varint(3L shl 3 or 1).fixed(value.toRawBits(), 8)
            is Long -> number(4, value)
            is ULong -> number(5, value.toLong())
            is Sint -> number(6, (value.value shl 1) xor (value.value shr 63))
            is Boolean -> number(7, if (value) 1 else 0)
            else -> error("no such value")
        }

        fun toByteArray(): ByteArray = out.toByteArray()
    }

    private class Sint(val value: Long)

    /** A layer of a tile, its features one by one. */
    private class Layer(val name: String, val extent: Int) {
        private val features = ArrayList<ByteArray>()
        private val keys = ArrayList<String>()
        private val values = ArrayList<Any>()

        /** [kind] 2 a line, 3 a polygon, whose [parts] are its rings, as x, y pairs; [loose] is a last tag with no value. */
        fun add(kind: Int, tags: List<Pair<String, Any?>>, parts: List<List<Pair<Int, Int>>>, loose: Boolean = false): Layer = apply {
            val packed = Bytes()
            for ((key, value) in tags) {
                if (value == null) continue
                if (key !in keys) keys.add(key)
                packed.varint(keys.indexOf(key).toLong()).varint(values.size.toLong())
                values.add(value)
            }
            if (loose) packed.varint(0)
            val geometry = Bytes()
            var at = 0 to 0
            fun zigzag(value: Int): Long = ((value shl 1) xor (value shr 31)).toLong() and 0xFFFFFFFFL
            for (part in parts) {
                for ((index, spot) in part.withIndex()) {
                    if (index == 0) geometry.varint(1L shl 3 or 1)
                    if (index == 1) geometry.varint((part.size - 1).toLong() shl 3 or 2)
                    geometry.varint(zigzag(spot.first - at.first)).varint(zigzag(spot.second - at.second))
                    at = spot
                }
                if (kind == 3) geometry.varint(1L shl 3 or 7)
            }
            features.add(Bytes().bytes(2, packed.toByteArray()).number(3, kind.toLong()).bytes(4, geometry.toByteArray()).toByteArray())
        }

        fun toByteArray(): ByteArray {
            val layer = Bytes().number(15, 2).bytes(1, name.encodeToByteArray())
            for (feature in features) layer.bytes(2, feature)
            for (key in keys) layer.bytes(3, key.encodeToByteArray())
            for (value in values) layer.bytes(4, Bytes().value(value).toByteArray())
            return Bytes().bytes(3, layer.number(5, extent.toLong()).toByteArray()).toByteArray()
        }
    }

    /** Tile [number] of the sweep, the Swift test's `tile(_:)` step by step: every roll of the dice in its order. */
    private fun tile(number: Int): ByteArray {
        val dice = Dice(2_423u + number.toUInt() * 7_919u)
        val extent = if (number % 10 == 9) 512 else 4_096
        fun scaled(value: Int): Int = value * extent / 4_096
        fun anywhere(): Pair<Int, Int> {
            val x = scaled(dice.next(4_497) - 200)
            return x to scaled(dice.next(4_497) - 200)
        }

        val roads = Layer("transportation", extent)
        val classes = listOf("motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service", "path", null)
        var last = 0 to 0
        repeat(8 + dice.next(8)) {
            val name = classes[dice.next(9)]
            val brunnel = when (dice.next(8)) {
                in 0..3 -> "bridge"
                4 -> "tunnel"
                5 -> "ford"
                else -> null
            }
            val level: Any? = when (dice.next(12)) {
                0 -> 1L
                1 -> 2L
                2 -> 3L
                3 -> Sint(-1)
                4 -> 9uL
                5 -> 2.5f
                6 -> 1.5
                7 -> "3"
                8 -> true
                9 -> Double.POSITIVE_INFINITY
                10 -> 5L
                else -> null
            }
            val ramp: Any? = when (dice.next(6)) {
                0 -> 1L
                1 -> 0L
                2 -> true
                3 -> "yes"
                else -> null
            }
            val oneway: Any? = when (dice.next(6)) {
                0 -> 1L
                1 -> Sint(-1)
                2 -> 0L
                3 -> true
                else -> null
            }
            val parts = ArrayList<List<Pair<Int, Int>>>()
            repeat(if (dice.next(5) == 0) 2 else 1) {
                var at = if (dice.next(4) == 0) last else anywhere()
                if (dice.next(5) == 0) at = at.copy(first = dice.next(2) * extent)
                val part = arrayListOf(at)
                repeat(dice.next(7)) {
                    val way = dice.next(6)
                    if (way == 0) {
                        at = anywhere()
                    } else if (way > 1) {
                        val x = scaled(dice.next(1_201) - 600)
                        val y = scaled(dice.next(1_201) - 600)
                        at = (if (way == 3) at.first else at.first + x) to (if (way == 2) at.second else at.second + y)
                    }
                    part.add(at)
                }
                last = at
                parts.add(part)
            }
            roads.add(2, listOf("class" to name, "brunnel" to brunnel, "layer" to level, "ramp" to ramp, "oneway" to oneway), parts)
        }

        val water = Layer("water", extent)
        val waters = listOf("ocean", "lake", "pond", "river", "swimming_pool", "dock", null)
        repeat(3 + dice.next(3)) {
            val name = waters[dice.next(7)]
            val middle = anywhere()
            val half = scaled(150 + dice.next(900))
            val skew = scaled(dice.next(300))
            val rings = arrayListOf(ring(middle, half, skew))
            if (dice.next(8) == 0) rings[0] = rings[0].reversed()
            if (dice.next(2) == 0) rings.add(ring(middle, half / 2, skew / 2).reversed())
            if (dice.next(3) == 0) rings.add(ring(anywhere(), half / 3, 0))
            if (dice.next(6) == 0) rings.add(0, listOf(middle, middle.first + half to middle.second))
            water.add(3, listOf("class" to name), rings)
        }

        val ways = Layer("waterway", extent)
        val streams = listOf("river", "canal", "stream", null)
        repeat(5) {
            val name = streams[dice.next(4)]
            val inTunnel = dice.next(5) == 0
            val line = arrayListOf(anywhere())
            repeat(1 + dice.next(4)) { line.add(anywhere()) }
            ways.add(2, listOf("class" to name, "brunnel" to if (inTunnel) "tunnel" else null), listOf(line))
        }

        val layers = arrayListOf(roads.toByteArray(), water.toByteArray(), ways.toByteArray())
        if (number % 3 == 1) layers.reverse()
        if (number % 4 == 0) {
            layers.add(1, Layer("building", extent).add(3, listOf("class" to "bridge"), listOf(ring(99 to 99, 9, 0))).toByteArray())
        }
        val whole = layers.reduce(ByteArray::plus)
        return if (number in CUT) whole.copyOf(whole.size - 9) else whole
    }

    private fun ring(middle: Pair<Int, Int>, half: Int, skew: Int): List<Pair<Int, Int>> = middle.let { (x, y) ->
        listOf(x - half to y - half, x + half + skew to y - half, x + half to y + half, x - half to y + half)
    }

    /** A PMTiles v3 archive of [tiles] by their column and row, nothing in it packed. */
    private fun archive(tiles: Map<Pair<Int, Int>, ByteArray>): PmtilesArchive {
        val sorted = tiles.entries.map { (at, bytes) -> PmtilesArchive.tileId(RealRoadMap3D.ZOOM, at.first, at.second) to bytes }.sortedBy { it.first }
        val out = Bytes().varint(sorted.size.toLong())
        sorted.forEachIndexed { index, tile -> out.varint(tile.first - if (index > 0) sorted[index - 1].first else 0) }
        sorted.forEach { _ -> out.varint(1) }
        sorted.forEach { out.varint(it.second.size.toLong()) }
        sorted.indices.forEach { out.varint(if (it == 0) 1 else 0) }
        val root = out.toByteArray()
        val head = ByteBuffer.allocate(127).order(ByteOrder.LITTLE_ENDIAN)
        head.put("PMTiles".encodeToByteArray()).put(3)
        head.putLong(8, 127L).putLong(16, root.size.toLong()).putLong(40, 127L + root.size).putLong(56, 127L + root.size)
        head.put(97, 1).put(98, 1).put(100, 14).put(101, 14)
        val whole = ByteArrayOutputStream()
        whole.write(head.array())
        whole.write(root)
        sorted.forEach { whole.write(it.second) }
        return PmtilesArchive(ByteBuffer.wrap(whole.toByteArray()))
    }

    /** A map's roads, bridges, water under them and tunnels' ends, line by line, its numbers written as [text] does. */
    private fun write(map: RealRoadMap3D, sweep: Sweep, text: (Double) -> String) {
        fun points(line: List<Point>) = line.joinToString("") { " ${text(it.x)} ${text(it.z)}" }
        fun Boolean.digit() = if (this) 1 else 0
        val input = map.input
        sweep.line("M ${input.roads.size} ${input.bridges.size} ${input.groundRoads.size} ${input.tunnelEnds.size}")
        for (road in input.roads) {
            val box = road.bounds
            sweep.line(
                "R ${road.kind.rawValue} ${road.isRamp.digit()} ${road.bridgeLevel} ${road.oneway.digit()} " +
                    "${text(box.minX)} ${text(box.minZ)} ${text(box.maxX)} ${text(box.maxZ)}${points(road.points)}",
            )
        }
        for (bridge in input.bridges) {
            sweep.line("B ${bridge.kind.rawValue} ${bridge.isRamp.digit()} ${bridge.level}${points(bridge.points)}")
            sweep.line("W${points(bridge.wet)}")
        }
        for (road in input.groundRoads) sweep.line("G ${road.kind.rawValue} ${road.isRamp.digit()}${points(road.points)}")
        for (end in input.tunnelEnds) sweep.line("T${points(listOf(end))}")
    }

    /** A new game's world round latitude 0, longitude 0, where neither platform's `cos` and `log` have a last digit to differ in. */
    private val zero = WorldFrame.of(GeoAnchor.create(0, 0)!!, CatalogWorldBounds.STANDARD)

    /** The part of [zero]'s world this many metres from its middle. */
    private fun region(west: Double, north: Double, east: Double, south: Double) =
        WorldRegion(zero.middleX + west * 64, zero.middleY + north * 64, zero.middleX + east * 64, zero.middleY + south * 64)

    private fun atZero(archives: List<PmtilesArchive>, region: WorldRegion, originX: Double = 0.0, originY: Double = 0.0) =
        RealRoadMap3D.read(archives, BaseMapFrame(zero, zero.middleX + originX, zero.middleY + originY), region)

    @Test
    fun madeUpTiles_areReadAsIosReadsThem_bitForBit() {
        val tiles = List(COLUMNS * ROWS, ::tile)
        val made = Sweep()
        tiles.forEach(made::add)
        val archive = archive(tiles.withIndex().associate { (number, bytes) -> (WEST + number % COLUMNS to NORTH + number / COLUMNS) to bytes })
        val sweep = Sweep()
        var wet = 0
        var broken = 0
        for (number in 0..12) {
            var box = doubleArrayOf(-21_900.25, -9_700.5, 21_900.75, 9_700.25)
            var originX = 0.0
            var originY = 0.0
            if (number > 0) {
                val dice = Dice(99u + number.toUInt())
                val x = (dice.next(36_001) - 18_000).toDouble()
                val z = (dice.next(18_001) - 9_000).toDouble()
                val half = (300 + dice.next(1_500)).toDouble()
                box = doubleArrayOf(x - half, z - half, x + half, z + half)
                originX = (dice.next(2_000_001) - 1_000_000).toDouble()
                originY = (dice.next(2_000_001) - 1_000_000).toDouble()
            }
            val map = atZero(listOf(archive), region(box[0], box[1], box[2], box[3]), originX, originY)
            write(map, sweep) { it.toRawBits().toULong().toString(16) }
            wet += map.input.bridges.sumOf { it.wet.size }
            if (number == 0) broken = map.brokenTiles
        }
        assertEquals("the two platforms make other tiles", "9b3a72469537f45c", made.text)
        assertEquals(4_972, sweep.lines)
        assertEquals(23_744, wet)
        assertEquals("change the Swift test with it", "c893d6e295e6bbfc", sweep.text)
        assertEquals(CUT.size, broken)
    }

    // The app's own base maps.

    private class City(val folders: List<String>, val latitude: Long, val longitude: Long, anchor: GeoAnchor, val bounds: CatalogWorldBounds, val lines: Int, val hash: String) {
        val frame = WorldFrame.of(anchor, bounds)
        private val at = frame.worldPosition(latitude / 1e7, longitude / 1e7)

        /** The scene's origin at the city's place, in whole world units. */
        val x = SwiftMath.roundHalfAwayDouble(at.x)
        val y = SwiftMath.roundHalfAwayDouble(at.y)

        fun read(archives: List<PmtilesArchive>, metres: Double = 1_000.0) = RealRoadMap3D.read(
            archives, BaseMapFrame(frame, x, y), WorldRegion(x - metres * 64, y - metres * 64, x + metres * 64, y + metres * 64),
        )
    }

    private fun city(folders: List<String>, latitude: Long, longitude: Long, anchor: Pair<Long, Long>, bounds: Pair<Long, Long>, lines: Int, hash: String) =
        City(folders, latitude, longitude, GeoAnchor.create(anchor.first, anchor.second)!!, CatalogWorldBounds(bounds.first, bounds.second), lines, hash)

    private fun folders(map: RegionalBasemapMap) = (listOf(map.main!!) + map.parts).map { it.directory }

    /** 臺北車站, 中環, 天神, 梅田, Rovaniemi's station: each on its own map, as a new game lays it over the Earth. */
    private val cities = listOf(
        city(emptyList(), 250_479_308, 1_215_170_046, 236_116_811L to 1_206_500_000L, 18_278_391L to 24_938_704L, 8_139, "a558306a2f12a3ba"),
        city(folders(RegionalBasemapMap.HONG_KONG), 222_819_000, 1_141_582_000, 223_543_496L to 1_141_375_000L, 4_008_773L to 2_909_631L, 6_158, "d4599f197f4508f4"),
        city(folders(RegionalBasemapMap.KYUSHU), 335_914_000, 1_303_989_000, 328_594_971L to 1_307_950_000L, 17_415_075L to 26_505_660L, 5_997, "bcb9a50fd3eff8c3"),
        city(folders(RegionalBasemapMap.KANSAI), 347_025_000, 1_354_959_000, 349_791_555L to 1_357_300_000L, 8_522_739L to 11_755_547L, 8_119, "90841879287a56f"),
        city(folders(RegionalBasemapMap.ROVANIEMI), 664_977_000, 257_066_000, 665_512_574L to 264_000_000L, 6_804_050L to 3_562_176L, 1_298, "b0c535fe3e05983a"),
    )
    private val taipei get() = cities[0]

    private fun open(file: File): PmtilesArchive =
        FileChannel.open(file.toPath(), StandardOpenOption.READ).use { PmtilesArchive(it.map(FileChannel.MapMode.READ_ONLY, 0, it.size())) }

    private fun open(folder: String?): PmtilesArchive = open(
        StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/" + (folder?.let { "MapPacks/$it/basemap.pmtiles" } ?: "BaseMap/taiwan.pmtiles")),
    )

    private fun archives(city: City): List<PmtilesArchive> = city.folders.map(::open).ifEmpty { listOf(open(folder = null)) }

    @Test
    fun fiveCities_areReadAsIosReadsThem_toTheMillimetre() {
        for (city in cities) {
            val map = city.read(archives(city))
            val sweep = Sweep()
            sweep.line("F ${city.frame.anchor.latitude} ${city.frame.anchor.longitude} ${city.bounds.width} ${city.bounds.height} ${city.x.toLong()} ${city.y.toLong()}")
            write(map, sweep) { SwiftMath.roundHalfAwayDouble(it * 1_000.0).toLong().toString() }
            assertEquals("${city.folders}", city.lines, sweep.lines)
            assertEquals("${city.folders}: change the Swift test with it", city.hash, sweep.text)
            assertEquals("${city.folders}", 0, map.brokenTiles)
        }
    }

    /** The app's Taiwan has the sea's square grown (`tools/basemap/sea_box.py`), which moves no road, no bridge and no point over water. */
    @Test
    fun androidsOwnTaiwan_hasTheRoadsOfIoss() {
        val android = open(StringsAndWiringTestSources.repositoryFile("Android/app/build/generated/gameTiles/basemap/taiwan.pmtiles"))
        val ios = open(folder = null)
        assertEquals(taipei.read(listOf(ios)).input, taipei.read(listOf(android)).input)
        // And at 烏坵, the one with the most roads of the tiles whose sea is grown.
        val island = City(emptyList(), 249_960_157, 1_194_543_457, taipei.frame.anchor, taipei.bounds, 0, "")
        val tile = BaseMapFrame(island.frame, island.x, island.y).Projection().let { it.column(0.0) to it.row(0.0) }
        val (here, there) = listOf(ios, android).map { it.tile(RealRoadMap3D.ZOOM, tile.first, tile.second)!! }
        assertFalse("the sea there is not grown: find another tile", here.contentEquals(there))
        val roads = island.read(listOf(ios)).input
        assertTrue(roads.roads.isNotEmpty())
        assertEquals(roads, island.read(listOf(android)).input)
    }

    @Test
    fun theFrameLaysPlaces_whereIosDoes() {
        val swift = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationTests/Map3DBaseMapAndroidSweepTests.swift").readText()
        val places = Regex("""^ {8}\((-?\d+\.\d{7}), (-?\d+\.\d{7})\),$""", RegexOption.MULTILINE).findAll(swift).map { it.groupValues[1].toDouble() to it.groupValues[2].toDouble() }.toList()
        assertEquals(100, places.size)
        for ((number, place) in places.withIndex()) {
            val city = cities[number / 20]
            val dice = Dice(5_000u + number.toUInt())
            val latitude = (city.latitude + dice.next(2_000_001) - 1_000_000) / 1e7
            val longitude = (city.longitude + dice.next(2_000_001) - 1_000_000) / 1e7
            val at = city.frame.worldPosition(latitude, longitude)
            assertEquals("$number", place.first, (at.x - city.x) / 64, 1e-6)
            assertEquals("$number", place.second, (at.y - city.y) / 64, 1e-6)
            // And the tiles are laid by the very same: x east, z south.
            val tiles = BaseMapFrame(city.frame, city.x, city.y).Projection()
            assertEquals("$number", place.first, (BaseMapFrame.mercatorX(longitude) - tiles.anchorX) / tiles.pointsPerMetre + tiles.shiftX, 1e-6)
            assertEquals("$number", place.second, (BaseMapFrame.mercatorY(latitude) - tiles.anchorY) / tiles.pointsPerMetre + tiles.shiftZ, 1e-6)
            assertEquals("$number: north is less z", latitude > city.latitude / 1e7, place.second < 0)
            assertEquals("$number: east is more x", longitude > city.longitude / 1e7, place.first > 0)
        }
    }

    // What the tiles may lack.

    private val road = listOf("class" to "primary", "brunnel" to "bridge")

    /** A tile of one bridge straight across it from edge to edge and past, 2,000 units down. */
    private fun across(loose: Boolean = false, extent: Int = 4_096) =
        Layer("transportation", extent).add(2, road, listOf(listOf(-64 to 2_000, 4_160 to 2_000)), loose).toByteArray()

    @Test
    fun aPartNotDownloaded_isBareGround_andNeverTaiwans() {
        // 熊本, in a part of its own.
        val kumamoto = City(emptyList(), 328_000_000, 1_307_100_000, cities[2].frame.anchor, cities[2].bounds, 0, "")
        val parts = cities[2].folders.associateWith(::open)
        val whole = kumamoto.read(parts.values.toList())
        assertTrue(whole.input.bridges.isNotEmpty())
        assertEquals(whole.input, kumamoto.read(listOf(parts.getValue("fukuoka-kumamoto"))).input)
        for (archives in listOf(emptyList(), listOf(parts.getValue("fukuoka")), listOf(open(folder = null)))) {
            val bare = kumamoto.read(archives)
            assertEquals(Map3DRoadBedEngine.BaseMapInput(), bare.input)
            assertEquals("a tile no file has is not broken", 0, bare.brokenTiles)
            assertEquals(0, bare.corridors().size)
        }
    }

    /**
     * Every tile of zoom 14 of the five maps can be read. [VectorTile] throws
     * for a feature with an odd number of tags, where iOS leaves out the last:
     * were one to come with a new base map, its tile would be missing here.
     */
    @Test
    fun theBaseMaps_haveNoTileThatCannotBeRead() {
        val layers = setOf("water", "waterway", "transportation", "landcover", "park", "transportation_name")
        val files = listOf(File("BaseMap/taiwan.pmtiles")) + RegionalBasemapMap.entries.filter { it.main != null }.flatMap(::folders).map { File("MapPacks/$it/basemap.pmtiles") }
        for (path in files) {
            val file = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/$path")
            val archive = open(file)
            // The header's bounds, west, south, east and north, in ten-millionths of a degree.
            val head = file.inputStream().use { ByteBuffer.wrap(it.readNBytes(127)).order(ByteOrder.LITTLE_ENDIAN) }
            val (west, south, east, north) = List(4) { head.getInt(102 + 4 * it) / 1e7 }
            fun tile(points: Double) = (points / BaseMapFrame.TILE_POINTS).toInt()
            // Tiles lie past the bounds too, most of them Taiwan's sea.
            val columns = tile(BaseMapFrame.mercatorX(west)) - 256..tile(BaseMapFrame.mercatorX(east)) + 256
            val read = (tile(BaseMapFrame.mercatorY(north)) - 256..tile(BaseMapFrame.mercatorY(south)) + 256).toList().parallelStream().mapToInt { row ->
                columns.count { column ->
                    val bytes = archive.tile(RealRoadMap3D.ZOOM, column, row) ?: return@count false
                    VectorTile.read(bytes, layers).layers.values.forEach { assertEquals("$path", 4_096, it.extent) }
                    true
                }
            }.sum()
            assertTrue("$path: $read tiles", read > 500)
        }
    }

    @Test
    fun aBrokenTile_costsItselfAlone() {
        val good = across()
        val tiles = mapOf(
            (8_192 to 8_192) to good,
            (8_193 to 8_192) to good.copyOf(good.size - 3),
            (8_194 to 8_192) to across(loose = true),
            (8_195 to 8_192) to across(extent = 0),
            (8_196 to 8_192) to ByteArray(0),
            (8_197 to 8_192) to good,
        )
        // iOS leaves out the last, loose tag of the third and reads it; none of the base maps has one (decision 2423).
        val map = atZero(listOf(archive(tiles)), region(100.0, 1_000.0, 14_000.0, 1_500.0))
        assertEquals(3, map.brokenTiles)
        assertEquals(2, map.input.bridges.size)
        assertTrue(map.corridors().all { it.isFinite() })
    }

    @Test
    fun theMapsEdges_haveNoTilesPastThem() {
        // A world laid over the north-west corner of the map: half of it is past the edge, at columns and rows below 0.
        val corner = WorldFrame.of(GeoAnchor.create(850_511_287, -1_800_000_000)!!, CatalogWorldBounds.STANDARD)
        val frame = BaseMapFrame(corner, corner.middleX, corner.middleY)
        val projection = frame.Projection()
        assertEquals(-1, projection.column(-1.0))
        assertEquals(0, projection.column(1.0))
        assertTrue(projection.row(-600.0) < 0)
        val map = RealRoadMap3D.read(listOf(archive(mapOf((0 to 0) to across()))), frame, WorldRegion(0.0, 0.0, 1_048_576.0, 1_048_576.0))
        assertEquals(1, map.input.bridges.size)
        assertEquals(1, map.input.roads.size)
        assertEquals(0, map.brokenTiles)
    }

    @Test
    fun aRoadIsWhole_aBridgeIsCutAtItsTile_andTheTilesRoundTheRegionGiveBridgesAlone() {
        val tiles = archive(mapOf((8_192 to 8_192) to across(), (8_193 to 8_192) to across(), (8_194 to 8_192) to across()))
        val side = 2_445.984905125641
        // The region ends 300 m short of the second tile: that is within reach, the third is not.
        val input = atZero(listOf(tiles), region(200.0, 100.0, side - 300, 2_000.0)).input
        assertEquals(2, input.bridges.size)
        val (first, second) = input.bridges
        assertEquals(2, first.points.size)
        assertEquals(0.0, first.points.first().x, 1e-6)
        assertEquals(side, first.points.last().x, 1e-6)
        assertTrue("they meet at the tiles' edge", hypot(first.points.last().x - second.points.first().x, first.points.last().z - second.points.first().z) < 1e-6)
        val road = input.roads.single()
        assertEquals(-64 * side / 4_096, road.points.first().x, 1e-6)
        assertEquals(4_160 * side / 4_096, road.points.last().x, 1e-6)
        // Kept to the region by its bounds.
        assertEquals(side - 300, road.bounds.maxX, 1e-6)
        assertEquals(listOf(200.0, 100.0, 2_000.0), listOf(road.bounds.minX, road.bounds.minZ, road.bounds.maxZ))
    }

    // The rules one by one.

    private fun feature(vararg properties: Pair<String, Any>) = VectorTile.Feature(VectorTile.Kind.LINE, mapOf(*properties), emptyList())

    @Test
    fun aBridgesLevel_isItsLayer_from1To5() {
        assertEquals(0, RealRoadMap3D.bridgeLevel(feature("layer" to 3.0)))
        assertEquals(0, RealRoadMap3D.bridgeLevel(feature("brunnel" to "tunnel", "layer" to 3.0)))
        val levels = listOf(null to 1, 0.0 to 1, -2.0 to 1, 1.0 to 1, 1.49 to 1, 1.5 to 2, 2.5 to 3, 4.0 to 4, 5.0 to 5, 9.0 to 5, 1e300 to 5, Double.NaN to 1, "3" to 1, true to 1)
        for ((layer, level) in levels) {
            val bridge = if (layer == null) feature("brunnel" to "bridge") else feature("brunnel" to "bridge", "layer" to layer)
            assertEquals("$layer", level, RealRoadMap3D.bridgeLevel(bridge))
        }
    }

    @Test
    fun aLineIsCutToTheRunsInTheBox() {
        val box = Bounds(0.0, 0.0, 100.0, 100.0)
        fun parts(vararg points: Pair<Int, Int>) =
            RealRoadMap3D.parts(points.map { Point(it.first.toDouble(), it.second.toDouble()) }, box).map { run -> run.map { it.x.toInt() to it.z.toInt() } }
        assertEquals(emptyList<Any>(), parts())
        assertEquals(emptyList<Any>(), parts(5 to 5))
        assertEquals(emptyList<Any>(), parts(5 to 5, 5 to 5).filter { it.size > 2 })
        assertEquals(listOf(listOf(0 to 50, 40 to 50, 40 to 100)), parts(-20 to 50, 40 to 50, 40 to 130))
        // Out over the edge and in again: two.
        assertEquals(listOf(listOf(50 to 50, 100 to 50), listOf(100 to 60, 50 to 60)), parts(50 to 50, 150 to 50, 150 to 60, 50 to 60))
    }

    @Test
    fun waterIsLookedForEveryTenMetres_roundTheBends() {
        fun line(vararg points: Pair<Double, Double>) = points.map { Point(it.first, it.second) }
        val sea = listOf(line(-1.0 to -1.0, 200.0 to -1.0, 200.0 to 200.0, -1.0 to 200.0))
        // 13 m east, then 15 m south: 0 and 10 on the first, 20 (7 m on) on the second.
        val bent = line(0.0 to 0.0, 13.0 to 0.0, 13.0 to 15.0)
        assertEquals(line(0.0 to 0.0, 10.0 to 0.0, 13.0 to 7.0), RealRoadMap3D.wetPoints(bent, listOf(sea), emptyList()))
        // An island in it, and no water at all.
        val island = sea + listOf(line(5.0 to -0.5, 5.0 to 3.0, 12.0 to 3.0, 12.0 to -0.5))
        assertEquals(line(0.0 to 0.0, 13.0 to 7.0), RealRoadMap3D.wetPoints(bent, listOf(island), emptyList()))
        assertEquals(emptyList<Point>(), RealRoadMap3D.wetPoints(bent, emptyList(), emptyList()))
        assertEquals(emptyList<Point>(), RealRoadMap3D.wetPoints(bent.take(1), listOf(sea), emptyList()))
        // A river reaches 7 m from its line, a canal 4.5 m, a stream nowhere.
        val north = line(0.0 to 0.0, 0.0 to 100.0)
        fun wet(kind: Map3DRealGroundEngine.WaterwayKind, z: Double): List<Double> {
            val way = listOf(-50.0, 50.0).map { Map3DRealGroundEngine.Point2D(it, z) }
            return RealRoadMap3D.wetPoints(north, emptyList(), listOf(Map3DRealGroundEngine.Waterway(kind, way, Map3DRealGroundEngine.Bounds(-50.0, 0.0, 50.0, 100.0)))).map { it.z }
        }
        assertEquals(listOf(40.0, 50.0), wet(Map3DRealGroundEngine.WaterwayKind.RIVER, 46.0))
        assertEquals(listOf(50.0), wet(Map3DRealGroundEngine.WaterwayKind.CANAL, 46.0))
        assertEquals(emptyList<Double>(), wet(Map3DRealGroundEngine.WaterwayKind.STREAM, 50.0))
    }

    @Test
    fun aPolygonsRings_areOuterOrHoleByTheirTurn() {
        fun ring(x: Int, half: Int) = intArrayOf(x - half, -half, x + half, -half, x + half, half, x - half, half)
        fun hole(x: Int, half: Int) = intArrayOf(x - half, -half, x - half, half, x + half, half, x + half, -half)
        val flat = intArrayOf(0, 0, 5, 0, 9, 0)
        val parts = listOf(flat, ring(0, 50), hole(0, 9), hole(20, 9), intArrayOf(1, 1, 2, 2), ring(200, 50), flat, hole(200, 9))
        val polygons = RealRoadMap3D.polygons(VectorTile.Feature(VectorTile.Kind.POLYGON, emptyMap(), parts))
        assertEquals(listOf(listOf(1, 2, 3), listOf(5, 7)), polygons.map { rings -> rings.map(parts::indexOf) })
        // The first is an outer ring whichever way it turns.
        assertEquals(listOf(2), RealRoadMap3D.polygons(VectorTile.Feature(VectorTile.Kind.POLYGON, emptyMap(), listOf(hole(0, 50), hole(0, 9)))).map { it.size })
    }

    // Where no building may stand.

    private fun corridors(map: RealRoadMap3D): List<List<Float>> = map.corridors().toList().chunked(RealRoadMap3D.CORRIDOR_STRIDE)

    @Test
    fun corridors_areTheBridges_and180MetresOfTheRoadsTheyComeDownOnto() {
        // Units of the tile: 0.597 m. A bridge of 1,000 units; at its east end 200 units (119.4 m) and then a long street on; at its west end nothing.
        val tile = Layer("transportation", 4_096)
            .add(2, listOf("class" to "trunk", "brunnel" to "bridge"), listOf(listOf(500 to 2_000, 1_500 to 2_000)))
            .add(2, listOf("class" to "trunk"), listOf(listOf(1_500 to 2_000, 1_700 to 2_000)))
            .add(2, listOf("class" to "minor"), listOf(listOf(3_500 to 2_000, 1_700 to 2_000)))
            // A street across its foot, and one that is not joined to it.
            .add(2, listOf("class" to "minor"), listOf(listOf(1_500 to 2_000, 1_500 to 2_900)))
            .add(2, listOf("class" to "minor"), listOf(listOf(1_500 to 2_050, 2_500 to 2_050)))
            // The link road's bridge that goes on as another is one bridge: no way down between them.
            .add(2, listOf("class" to "motorway", "brunnel" to "bridge", "ramp" to 1L), listOf(listOf(500 to 3_000, 900 to 3_000)))
            .add(2, listOf("class" to "motorway", "brunnel" to "bridge", "ramp" to 1L), listOf(listOf(900 to 3_000, 1_300 to 3_000)))
        val map = atZero(listOf(archive(mapOf((8_192 to 8_192) to tile.toByteArray()))), region(100.0, 100.0, 2_000.0, 2_000.0))
        val unit = 2_445.984905125641 / 4_096
        fun at(x: Double, y: Double) = listOf((x * unit).toFloat(), (y * unit).toFloat())
        val found = corridors(map)
        val expected = listOf(
            at(500.0, 2_000.0) + at(1_500.0, 2_000.0) + (11f / 2 + 3),
            at(500.0, 3_000.0) + at(900.0, 3_000.0) + 3.5f,
            at(900.0, 3_000.0) + at(1_300.0, 3_000.0) + 3.5f,
            at(1_500.0, 2_000.0) + at(1_700.0, 2_000.0) + (11f / 2 + 3),
            // The street, drawn toward the bridge: its last stretch, 180 m from the bridge's end.
            at(1_500.0 + 180 / unit, 2_000.0) + at(1_700.0, 2_000.0) + 2.5f,
        )
        assertEquals(expected.size, found.size)
        for ((want, got) in expected.zip(found)) for ((a, b) in want.zip(got)) assertEquals("$want $got", a, b, 0.001f)
    }

    @Test
    fun corridors_ofTheFiveCities_areFiniteAndInReach() {
        for (city in cities) {
            val map = city.read(archives(city))
            val all = corridors(map)
            assertTrue("${city.folders}", all.size >= map.input.bridges.sumOf { it.points.size - 1 })
            for (one in all) {
                // The outermost tile read reaches at most a tile (2.4 km) past the 510 m round the square.
                assertTrue("$one", one.all { it.isFinite() } && one.take(4).all { abs(it) < 4_100f })
                assertTrue("$one", one[4] in 0.5f..30f)
            }
        }
    }

    /** Decision 2447: twice the most any place has (the Saga plain, 16,271), and past 32,768: none is left out or moved. */
    @Test
    fun corridors_ofMoreThan32768Stretches_areAllThere() {
        val tile = Layer("transportation", 4_096)
        val lines = List(40) { row -> List(1_001) { 100 + it * 3 to 100 + row * 90 + it % 2 } }
        for (line in lines) {
            tile.add(2, listOf("class" to "secondary", "brunnel" to "bridge"), listOf(line))
            // 100 units, 59.7 m, on from its east end.
            tile.add(2, listOf("class" to "secondary"), listOf(listOf(line.last(), line.last().first + 100 to line.last().second)))
        }
        val map = atZero(listOf(archive(mapOf((8_192 to 8_192) to tile.toByteArray()))), region(100.0, 100.0, 2_000.0, 2_000.0))
        val unit = 2_445.984905125641 / 4_096
        val found = corridors(map)
        val stretches = lines.flatMap { it.zipWithNext() }
        assertEquals(40_000, stretches.size)
        assertEquals(40_040, found.size)
        for ((number, one) in found.withIndex()) {
            val (a, b) = if (number < 40_000) stretches[number] else lines[number - 40_000].last().let { it to (it.first + 100 to it.second) }
            val wanted = listOf(a.first, a.second, b.first, b.second).map { (it * unit).toFloat() }
            for ((want, got) in wanted.zip(one)) assertEquals("$number", want, got, 0.001f)
            assertTrue(one[4] in 0.5f..30f)
        }
    }

    // The Swift this is a port of.

    @Test
    fun theSwiftSources_areThoseItWasPortedFrom() {
        fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        val locks = mapOf(
            "Map3DBaseMap" to listOf("b65ed42e02c0aa4cf37d66ebda2cc7edffc0a4418f76c5623ac5fda7b5c73c02", "3022061567b715b2ea25e73fbb5fb6f88e9fd046abceecbac167635e6962ff39"),
            "VectorTile" to listOf("2cccc67807f4f7880e5258ccb2a13868f1404b509240e4fe8c4e1117539c6b58", "205a17dec950d144df09ef2bca55d04219abeb201a28e327d5992c01e7661778"),
        )
        for ((name, expected) in locks) {
            val raw = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readBytes()
            val bare = raw.decodeToString().replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$name.swift changed: look at RealRoadMap3D.kt", expected, listOf(sha256(raw), sha256(bare.encodeToByteArray())))
        }
    }

    @Test
    fun theNumbers_areSwifts() {
        fun swift(file: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file.swift").readText()
        fun number(source: String, name: String) = Regex("""static let $name(?:: \w+)? = ([\d_.]+)\n""").findAll(source).single().groupValues[1].replace("_", "").toDouble()
        val base = swift("Map3DBaseMap")
        assertEquals(number(base, "zoom"), RealRoadMap3D.ZOOM.toDouble(), 0.0)
        assertEquals(number(base, "bridgeReach"), RealRoadMap3D.BRIDGE_REACH, 0.0)
        assertEquals(number(base, "wetSpacing"), RealRoadMap3D.WET_SPACING, 0.0)
        assertEquals(RealRoadMap3D.WET_SPACING, Map3DRoadBridgeBuilderEngine.WET_SPACING, 0.0)
        val world = swift("RealWorldDemo")
        assertEquals(number(world, "worldPoints") / 16_384, BaseMapFrame.TILE_POINTS, 0.0)
        assertEquals(number(world, "earthRadius"), RealTrainMotionEngine.EARTH_RADIUS_METRES, 0.0)
        assertEquals(WorldCoordinate.UNITS_PER_METRE.toDouble(), BaseMapFrame.METRE, 0.0)
        // The first level's height at a motorway's grade.
        assertEquals(RealRoadMap3D.APPROACH, (Map3DRoadBridgeBuilderEngine.FIRST_LEVEL / Map3DRoadBridgeBuilderEngine.grade(RoadKind.MOTORWAY)).toDouble(), 1e-4)
        // The widths, by the `case` of each kind.
        val widths = base.substringAfter("extension Map3DBaseMap.RoadKind {")
        for (kind in RoadKind.entries) {
            val width = Regex("""case \.${kind.name.lowercase()}: width = ([\d.]+)""").find(widths)!!.groupValues[1].toFloat()
            assertEquals(kind.name, width, kind.width(ramp = false), 0f)
        }
        for (kind in Map3DRealGroundEngine.WaterwayKind.entries) {
            val width = Regex("""case \.${kind.name.lowercase()}: ([\d.]+)\n""").findAll(widths).last().groupValues[1].toFloat()
            assertEquals(kind.name, width, kind.width, 0f)
        }
    }

    private companion object {
        const val COLUMNS = 20
        const val ROWS = 10
        const val WEST = 8_182
        const val NORTH = 8_187

        /** The tiles cut short, which nothing is read of. */
        val CUT = setOf(57, 141)
    }
}
