package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import java.util.zip.GZIPOutputStream
import kotlin.math.pow
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2012: the real place under the network overview, read from made-up tiles and from the app's own base maps. */
class NetworkOverviewBackdropTest {
    // Tiles made here.

    private class Bytes {
        val out = ByteArrayOutputStream()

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

        fun toByteArray(): ByteArray = out.toByteArray()
    }

    private class Shape(val kind: VectorTile.Kind, val properties: Map<String, Any>, vararg val parts: List<Int>)

    private fun line(properties: Map<String, Any>, vararg points: Int) = Shape(VectorTile.Kind.LINE, properties, points.toList())

    private fun polygon(properties: Map<String, Any>, vararg rings: List<Int>) = Shape(VectorTile.Kind.POLYGON, properties, *rings)

    private fun place(properties: Map<String, Any>, x: Int, y: Int) = Shape(VectorTile.Kind.POINT, properties, listOf(x, y))

    private fun zigzag(value: Int): Long = ((value shl 1) xor (value shr 31)).toLong() and 0xFFFFFFFFL

    private fun layer(name: String, vararg shapes: Shape): ByteArray {
        val keys = shapes.flatMap { it.properties.keys }.distinct()
        val values = shapes.flatMap { it.properties.values }.distinct()
        val layer = Bytes().number(15, 2).bytes(1, name.toByteArray())
        for (shape in shapes) {
            val tags = Bytes()
            for ((key, value) in shape.properties) tags.varint(keys.indexOf(key).toLong()).varint(values.indexOf(value).toLong())
            val geometry = Bytes()
            var x = 0
            var y = 0
            for (part in shape.parts) {
                fun go(at: Int) {
                    geometry.varint(zigzag(part[at] - x)).varint(zigzag(part[at + 1] - y))
                    x = part[at]
                    y = part[at + 1]
                }
                geometry.varint(1L shl 3 or 1)
                go(0)
                if (part.size > 2) geometry.varint((part.size / 2 - 1).toLong() shl 3 or 2)
                for (at in 2 until part.size step 2) go(at)
                if (shape.kind == VectorTile.Kind.POLYGON) geometry.varint(1L shl 3 or 7)
            }
            layer.bytes(2, Bytes().bytes(2, tags.toByteArray()).number(3, shape.kind.ordinal.toLong()).bytes(4, geometry.toByteArray()).toByteArray())
        }
        for (key in keys) layer.bytes(3, key.toByteArray())
        for (value in values) {
            layer.bytes(
                4,
                when (value) {
                    is String -> Bytes().bytes(1, value.toByteArray())
                    is Int -> Bytes().number(4, value.toLong())
                    else -> error("no such value here")
                }.toByteArray(),
            )
        }
        return Bytes().bytes(3, layer.number(5, 4096).toByteArray()).toByteArray()
    }

    private fun gzip(bytes: ByteArray) = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(bytes) } }.toByteArray()

    /** A PMTiles v3 archive of [tiles]; with [isLeafed] through a directory under the root. */
    private fun archive(tiles: Map<MapTileId, ByteArray>, zooms: IntRange, isLeafed: Boolean = false): ByteArray {
        val packed = tiles.entries.map { PmtilesArchive.tileId(it.key.zoom, it.key.x, it.key.y) to gzip(it.value) }.sortedBy { it.first }
        fun directory(entries: List<Triple<Long, Long, Int>>, run: Int): ByteArray {
            val out = Bytes().varint(entries.size.toLong())
            entries.forEachIndexed { i, entry -> out.varint(entry.first - if (i > 0) entries[i - 1].first else 0) }
            entries.forEach { _ -> out.varint(run.toLong()) }
            entries.forEach { out.varint(it.third.toLong()) }
            entries.forEachIndexed { i, entry -> out.varint(if (i > 0) 0 else entry.second + 1) }
            return gzip(out.toByteArray())
        }
        var at = 0L
        val entries = packed.map { (id, bytes) -> Triple(id, at, bytes.size).also { at += bytes.size } }
        val leaf = if (isLeafed) directory(entries, run = 1) else ByteArray(0)
        val root = if (isLeafed) directory(listOf(Triple(0L, 0L, leaf.size)), run = 0) else directory(entries, run = 1)
        val head = ByteBuffer.allocate(127).order(ByteOrder.LITTLE_ENDIAN)
        head.put("PMTiles".toByteArray()).put(3)
        head.putLong(8, 127L).putLong(16, root.size.toLong())
        head.putLong(40, 127L + root.size).putLong(48, leaf.size.toLong())
        head.putLong(56, 127L + root.size + leaf.size).putLong(64, at)
        head.put(97, 2).put(98, 2).put(100, zooms.first.toByte()).put(101, zooms.last.toByte())
        return head.array() + root + leaf + packed.map { it.second }.fold(ByteArray(0), ByteArray::plus)
    }

    private fun read(bytes: ByteArray) = PmtilesArchive(ByteBuffer.wrap(bytes))

    // A small world round a place in the sea off Taichung.

    private fun info(longitude: Double, latitude: Double, kilometres: Long, id: String = "taiwan") = WorldRegionInfo(
        id, false, true, kilometres * 64_000, kilometres * 64_000, (latitude * 1e7).toLong(), (longitude * 1e7).toLong(), 0, 0,
    )

    private val world = info(120.5, 24.0, kilometres = 60)
    private val geo = SceneGeoFrame.of(world, emptyList())!!
    private val region = MiniMapBounds(-30_000.0, -30_000.0, 30_000.0, 30_000.0)

    /** The tile of [zoom] the world's middle lies in. */
    private fun middle(zoom: Int): MapTileId {
        val side = (geo.sceneX(180.0) - geo.sceneX(-180.0)) / (1 shl zoom)
        val x = ((0.0 - geo.sceneX(-180.0)) / side).toInt()
        val y = ((0.0 - geo.sceneZ(0.0)) / side + (1 shl zoom) / 2.0).toInt()
        return MapTileId(zoom, x, y)
    }

    private fun open(bytes: ByteArray, isJapan: Boolean = false, people: (MiniMapPoint) -> Long = { 0L }) =
        NetworkOverviewBackdrop.open(listOf(read(bytes)), geo, region, isJapan, people)

    private fun square(low: Int, high: Int) = listOf(low, low, high, low, high, high, low, high)

    private fun view(scale: Double, bounds: MiniMapBounds = region, size: MiniMapSize = MiniMapSize(400.0, 700.0)) =
        NetworkOverviewViewport.fit(bounds, size).let { it.copy(zoom = scale / it.fitScale) }

    // Reading.

    @Test
    fun anArchiveGivesItsTiles_throughItsDirectories_andNothingElse() {
        val here = middle(9)
        val tile = layer("water", polygon(mapOf("class" to "ocean"), square(0, 4096)))
        val other = layer("place", place(mapOf("class" to "city", "name" to "A"), 5, 6))
        for (isLeafed in listOf(false, true)) {
            val archive = read(archive(mapOf(here to tile, here.copy(x = here.x + 1) to other), 9..9, isLeafed))
            assertArrayEquals(tile, archive.tile(9, here.x, here.y))
            assertArrayEquals(other, archive.tile(9, here.x + 1, here.y))
            assertNull(archive.tile(9, here.x + 2, here.y))
            assertNull(archive.tile(8, here.x, here.y))
            assertNull(archive.tile(9, -1, here.y))
            assertNull(archive.tile(9, 512, here.y))
        }
        // The specification's own numbers along the curve.
        assertEquals(listOf(0L, 1L, 2L, 3L, 4L, 5L), listOf(Triple(0, 0, 0), Triple(1, 0, 0), Triple(1, 0, 1), Triple(1, 1, 1), Triple(1, 1, 0), Triple(2, 0, 0)).map { (z, x, y) -> PmtilesArchive.tileId(z, x, y) })
        assertEquals(19_078_479L, PmtilesArchive.tileId(12, 3423, 1763))
    }

    @Test
    fun aTileGivesTheLayersAskedFor() {
        val bytes = layer("water", polygon(mapOf("class" to "lake", "rank" to -3), square(-10, 90), listOf(20, 20, 20, 40, 40, 40))) +
            layer("building", polygon(emptyMap(), square(0, 9)))
        val layers = VectorTile.read(bytes, setOf("water")).layers
        assertEquals(setOf("water"), layers.keys)
        val lake = layers.getValue("water").features.single()
        assertEquals(VectorTile.Kind.POLYGON, lake.kind)
        assertEquals("lake", lake.string("class"))
        assertEquals(2, lake.parts.size)
        assertArrayEquals(intArrayOf(-10, -10, 90, -10, 90, 90, -10, 90), lake.parts[0])
        assertArrayEquals(intArrayOf(20, 20, 20, 40, 40, 40), lake.parts[1])
    }

    @Test
    fun whatIsDamaged_isToldByAnException_neverByACrashOrABlankAnswer() {
        val good = archive(mapOf(middle(9) to layer("water", polygon(emptyMap(), square(0, 4096)))), 9..9)
        val bad = listOf(
            ByteArray(0),
            good.copyOf(126),
            good.copyOf().also { it[0] = 'X'.code.toByte() },
            good.copyOf().also { it[7] = 2 },
            good.copyOf().also { it[97] = 4 },
            good.copyOf().also { it[98] = 0 },
            good.copyOf().also { it[100] = 10 },
        )
        for ((index, bytes) in bad.withIndex()) assertThrows("$index", BrokenTilesException::class.java) { read(bytes) }
        // Its head whole and the rest not: the tile says so, and the backdrop is none.
        val cut = listOf(good.copyOf(127), good.copyOf(140), good.copyOf(good.size - 10), good.copyOf().also { java.util.Arrays.fill(it, 127, it.size, 0x5A) })
        for ((index, bytes) in cut.withIndex()) {
            assertThrows("$index", IOException::class.java) { read(bytes).tile(9, middle(9).x, middle(9).y) }
            assertNull("$index", open(bytes))
        }
        // Places in the head past every file.
        for (at in listOf(8, 16, 56)) for (value in listOf(-1L, Long.MAX_VALUE, Int.MAX_VALUE + 9L)) {
            val far = good.copyOf().also { ByteBuffer.wrap(it).order(ByteOrder.LITTLE_ENDIAN).putLong(at, value) }
            assertThrows("$at $value", IOException::class.java) { read(far).tile(9, middle(9).x, middle(9).y) }
            assertNull(open(far))
        }
    }

    @Test
    fun anyByteOfATileWrong_neverBreaksMoreThanTheTile() {
        val tile = layer(
            "water", polygon(mapOf("class" to "ocean"), square(-64, 4160), listOf(100, 100, 100, 900, 900, 900)),
        ) + layer("transportation", line(mapOf("class" to "motorway", "ramp" to 1), 0, 0, 500, 700, 4096, 4096)) +
            layer("place", place(mapOf("class" to "city", "name" to "大阪市"), 5, 6))
        val layers = setOf("water", "transportation", "place")
        val random = java.util.Random(2012)
        repeat(4_000) {
            val bytes = tile.copyOf(if (it % 4 == 0) random.nextInt(tile.size) else tile.size)
            if (it % 4 != 0) repeat(1 + it % 3) { bytes[random.nextInt(bytes.size)] = random.nextInt().toByte() }
            try {
                VectorTile.read(bytes, layers)
            } catch (_: IOException) {
                // Said to be damaged: all that is asked.
            }
            // And whatever is read of it, the backdrop takes or leaves without a word.
            if (it % 8 == 1) open(archive(mapOf(middle(9) to bytes), 9..9))?.read(middle(9))
        }
    }

    // What is taken of a tile.

    @Test
    fun aCoastIsTheSeasEdge_withoutWhereTheTileCutsIt() {
        val here = middle(9)
        // Sea over the west half, cut past the tile's edges; a pool and a drain that are no use; a pond too small.
        val water = layer(
            "water",
            polygon(mapOf("class" to "ocean"), listOf(-64, -64, 2000, -64, 2000, 4160, -64, 4160)),
            polygon(mapOf("class" to "swimming_pool"), square(3000, 3500)),
            polygon(mapOf("class" to "river", "brunnel" to "tunnel"), square(3000, 3500)),
            polygon(mapOf("class" to "lake"), square(3000, 3020)),
        )
        val tile = open(archive(mapOf(here to water), 9..9))!!.read(here)
        assertEquals(1, tile.water.size)
        assertArrayEquals(floatArrayOf(-64f, -64f, 2000f, -64f, 2000f, 4160f, -64f, 4160f, -64f, -64f), tile.water.single(), 0f)
        assertEquals(1, tile.coast.size)
        assertArrayEquals(floatArrayOf(2000f, -64f, 2000f, 4160f), tile.coast.single(), 0f)
        assertTrue(tile.isWhole)
        assertEquals(7, tile.pointCount)
        // A ring that comes in twice has two edges.
        val twice = floatArrayOf(-50f, 10f, 50f, 10f, 50f, -50f, 80f, -50f, 80f, 90f, -50f, 90f, -50f, 10f)
        val edges = NetworkOverviewBackdrop.edges(twice, 0f, 0f, 100f)
        assertEquals(listOf(6, 6), edges.map { it.size })
        assertArrayEquals(floatArrayOf(80f, -50f, 80f, 90f, -50f, 90f), edges[1], 0f)
    }

    @Test
    fun roadsAndRiversGrowWithTheZoom() {
        val expected = mapOf(
            "motorway" to 0, "trunk" to 10, "primary" to 11, "secondary" to 12, "tertiary" to 13, "minor" to 14,
        )
        for ((name, from) in expected) for (zoom in 5..14) {
            assertEquals("$name $zoom", zoom >= from, OverviewRoad.of(name, zoom, hasMotorways = true) != null)
        }
        // Where there is no motorway, the trunk roads are the largest.
        assertEquals(OverviewRoad.MOTORWAY, OverviewRoad.of("trunk", 6, hasMotorways = false))
        assertNull(OverviewRoad.of("path", 14, true))
        assertNull(OverviewRoad.of(null, 14, true))

        fun tile(zoom: Int, trunkOnly: Boolean = false): NetworkOverviewBackdrop.Tile {
            val here = middle(zoom)
            val roads = layer(
                "transportation",
                line(mapOf("class" to if (trunkOnly) "path" else "motorway"), 0, 0, 1000, 0),
                line(mapOf("class" to "motorway", "ramp" to 1), 0, 900, 1000, 900),
                line(mapOf("class" to "trunk"), 0, 2000, 1000, 2000),
            )
            val rivers = layer(
                "waterway",
                line(mapOf("class" to "river", "name" to "long"), 100, 100, 400, 100),
                line(mapOf("class" to "river", "name" to "long"), 700, 100, 400, 100),
                line(mapOf("class" to "river", "name" to "short"), 100, 500, 400, 500),
                line(mapOf("class" to "river", "name" to "leaves"), 3950, 500, 4100, 500),
                line(mapOf("class" to "stream", "name" to "stream"), 100, 900, 4000, 900),
                line(mapOf("class" to "river", "brunnel" to "tunnel"), 100, 1500, 4000, 1500),
            )
            return open(archive(mapOf(here to if (trunkOnly) layer("transportation", line(mapOf("class" to "trunk"), 0, 2000, 1000, 2000)) else roads + rivers), zoom..zoom))!!.read(here)
        }
        val far = tile(9)
        assertEquals(setOf(OverviewRoad.MOTORWAY), far.roads.keys)
        assertEquals(1, far.roads.getValue(OverviewRoad.MOTORWAY).size)
        // One river of two lines end to end, and what is seen of the one that leaves.
        assertEquals(2, far.rivers.size)
        assertArrayEquals(floatArrayOf(100f, 100f, 700f, 100f), far.rivers[0], 0f)
        val close = tile(13)
        assertEquals(3, close.roads.getValue(OverviewRoad.MOTORWAY).size)
        assertEquals(3, close.rivers.size)
        assertEquals(1, tile(9, trunkOnly = true).roads.getValue(OverviewRoad.MOTORWAY).size)
    }

    @Test
    fun linesThatMeetAreOne_butNotAtAJunction_andStraightOnesAreTwoPoints() {
        val a = floatArrayOf(0f, 0f, 10f, 40f)
        val b = floatArrayOf(90f, 0f, 10f, 40f)
        val c = floatArrayOf(-50f, 70f, 0f, 0f)
        val joined = NetworkOverviewBackdrop.joined(listOf(a, b, c, floatArrayOf(1f, 1f)))
        assertEquals(1, joined.size)
        assertArrayEquals(floatArrayOf(-50f, 70f, 0f, 0f, 10f, 40f, 90f, 0f), joined.single(), 0f)
        assertEquals(3, NetworkOverviewBackdrop.joined(listOf(a, b, floatArrayOf(10f, 40f, 10f, 400f))).size)
        // A ring of two halves ends; -0 is 0.
        assertEquals(1, NetworkOverviewBackdrop.joined(listOf(floatArrayOf(0f, 0f, 50f, 50f), floatArrayOf(50f, 50f, 90f, 0f, -0f, 0f))).size)
        val straight = floatArrayOf(0f, 0f, 10f, 1f, 20f, -1f, 30f, 0f)
        assertArrayEquals(floatArrayOf(0f, 0f, 30f, 0f), NetworkOverviewBackdrop.simplified(straight), 0f)
        val bent = floatArrayOf(0f, 0f, 10f, 9f, 20f, 0f)
        assertArrayEquals(bent, NetworkOverviewBackdrop.simplified(bent), 0f)
    }

    @Test
    fun aTileTheMapHasNot_isPutTogetherFromSmallerOnes() {
        val whole = middle(9)
        val part = MapTileId(10, whole.x * 2 + 1, whole.y * 2)
        val backdrop = open(archive(mapOf(part to layer("transportation", line(mapOf("class" to "motorway"), 0, 0, 4096, 2048))), 9..10))!!
        val tile = backdrop.read(whole)
        assertFalse(tile.isEmpty)
        assertFalse(tile.isWhole)
        assertArrayEquals(floatArrayOf(2048f, 0f, 2048f), tile.squares.single(), 0f)
        assertArrayEquals(floatArrayOf(2048f, 0f, 4096f, 1024f), tile.roads.getValue(OverviewRoad.MOTORWAY).single(), 0f)
        assertTrue(backdrop.read(whole.copy(x = whole.x + 40)).isEmpty)
    }

    // Which tiles.

    @Test
    fun aTileLiesWhereTheScenePutsIt_andTheViewAsksForFew() {
        val here = middle(9)
        val backdrop = open(archive((7..14).associate { middle(it) to layer("water", polygon(emptyMap(), square(0, 4096))) }, 7..14))!!
        val area = backdrop.area(here)
        assertEquals(here.x / 512.0 * 360 - 180, geo.longitude(area.minX), 1e-9)
        val n = Math.PI * (1 - 2 * here.y / 512.0)
        assertEquals(Math.toDegrees(kotlin.math.atan(kotlin.math.sinh(n))), geo.latitude(area.minY), 1e-9)
        assertTrue(0.0 in area.minX..area.maxX && 0.0 in area.minY..area.maxY)
        for (step in 0..24) {
            val scale = 700.0 / region.height * 2.0.pow(step / 3.0)
            val view = view(scale)
            val tiles = backdrop.tiles(view)
            assertTrue("$step: ${tiles.size}", tiles.size in 1..20)
            val side = backdrop.area(tiles.first()).width * view.scale
            if (tiles.first().zoom in 8..13) assertTrue("$step: $side", side in 319.9..640.1)
            // All there is to see lies on them.
            val seen = view.visible
            for (x in listOf(seen.minX, seen.maxX)) for (y in listOf(seen.minY, seen.maxY)) {
                if (x !in region.minX..region.maxX || y !in region.minY..region.maxY) continue
                assertTrue("$step", tiles.map(backdrop::area).any { x in it.minX..it.maxX && y in it.minY..it.maxY })
            }
        }
        assertTrue(backdrop.wholeMap.size <= 4)
        // Past where the map is known no tile is asked for, and it is known that something else must be drawn there.
        assertFalse(backdrop.holds(view(700.0 / region.height / 2)))
        assertTrue(backdrop.holds(view(1_400.0 / region.width)))
        assertEquals(emptyList<MapTileId>(), backdrop.tiles(view(1.0).copy(centerX = region.maxX * 9)))
        assertEquals(emptyList<MapTileId>(), backdrop.tiles(view(1.0).copy(centerX = Double.NaN)))
    }

    @Test
    fun aMapWithNoPlaceOrNoTiles_hasNoBackdrop() {
        assertNull(NetworkOverviewBackdrop.open(emptyList(), geo, region, isJapan = false))
        // Tiles of somewhere else.
        val elsewhere = archive(mapOf(MapTileId(9, 3, 3) to layer("water", polygon(emptyMap(), square(0, 4096)))), 9..9)
        assertNull(open(elsewhere))
        assertNull(NetworkOverviewBackdrop.open(listOf(read(elsewhere)), geo, MiniMapBounds(Double.NaN, 0.0, 1.0, 1.0), isJapan = false))
    }

    // The tiles kept.

    private fun tile(id: MapTileId, points: Int, vararg squares: FloatArray = arrayOf(floatArrayOf(0f, 0f, 4096f))) =
        NetworkOverviewBackdrop.Tile(id).apply {
            this.squares += squares
            rivers += FloatArray(points * 2)
        }

    @Test
    fun untilATileIsRead_theLargerOneStandsIn() {
        val whole = MapTileId(5, 10, 10)
        val children = listOf(MapTileId(6, 20, 20), MapTileId(6, 21, 20))
        val tiles = NetworkOverviewBackdropTiles<String>(listOf(whole))
        assertEquals(emptyList<Any>(), tiles.pieces(children))
        assertFalse(tiles.covers(children))
        tiles.keep(tile(whole, 10), "whole", children)
        assertEquals(listOf(NetworkOverviewBackdropTiles.Piece(whole, "whole", children)), tiles.pieces(children))
        assertTrue(tiles.covers(children))
        tiles.keep(tile(children[0], 10), "west", children)
        assertEquals(
            listOf(NetworkOverviewBackdropTiles.Piece(whole, "whole", listOf(children[1])), NetworkOverviewBackdropTiles.Piece(children[0], "west")),
            tiles.pieces(children),
        )
        // One the base map has half of lies over the larger; one it has nothing of leaves it bare.
        tiles.keep(tile(children[1], 10, floatArrayOf(0f, 0f, 2048f)), "half", children)
        assertEquals(listOf("whole", "west", "half"), tiles.pieces(children).map { it.drawing })
        tiles.keep(tile(children[1], 0, squares = emptyArray()), "none", children)
        assertEquals(listOf("whole", "west"), tiles.pieces(children).map { it.drawing })
        // With no larger one to stand in, the ground there is said to be bare.
        val alone = NetworkOverviewBackdropTiles<String>()
        alone.keep(tile(children[1], 10, floatArrayOf(0f, 0f, 2048f)), "half", children)
        assertFalse(alone.covers(listOf(children[1])))
        assertEquals(listOf("half"), alone.pieces(children).map { it.drawing })
    }

    @Test
    fun onlySoManyPointsAreKept_andNeverThoseShownLetGo() {
        val whole = MapTileId(5, 10, 10)
        val tiles = NetworkOverviewBackdropTiles<Int>(listOf(whole))
        tiles.keep(tile(whole, 20_000), 0, emptyList())
        val ids = (0..15).map { MapTileId(9, it, 0) }
        for ((index, id) in ids.withIndex()) {
            tiles.keep(tile(id, 20_000), index, shown = ids.subList(maxOf(0, index - 2), index + 1))
            assertTrue(tiles.pointCount <= NetworkOverviewBackdropTiles.MOST_POINTS)
        }
        assertTrue(tiles.has(whole))
        assertEquals(ids.takeLast(9), ids.filter(tiles::has))
        // Read again, a tile counts once.
        tiles.keep(tile(ids.last(), 20_000), 1, listOf(ids.last()))
        assertEquals(200_000, tiles.pointCount)
        // Shown, they stay, however many.
        val many = (0..14).map { MapTileId(9, it, 1) }
        for (id in many) tiles.keep(tile(id, 20_000), 0, many)
        assertTrue(many.all(tiles::has))
    }

    // Names.

    private fun place(kind: NetworkOverviewPlace.Kind, x: Double, y: Double, weight: Long = 0, name: String = "地名") =
        NetworkOverviewPlace(kind, MiniMapPoint(x, y), weight, CreditLanguage.entries.associateWith { name })

    @Test
    fun aPlaceIsSaidInThePlayersLanguage_andTheUselessOnesAreLeftOut() {
        val here = middle(9)
        val osaka = mapOf("class" to "city", "name" to "大阪市", "name:en" to "Osaka", "name:latin" to "Oosaka", "name:ja" to "大阪", "name:zh" to "大坂")
        val bytes = layer(
            "place",
            place(osaka, 1024, 2048),
            place(mapOf("class" to "city", "name" to "堺市", "name:latin" to "Sakai"), 1000, 2048),
            place(mapOf("class" to "county", "name" to "三島郡"), 10, 10),
            place(mapOf("class" to "island", "name" to "岩12"), 10, 10),
            place(mapOf("class" to "hamlet", "name" to "里"), 10, 10),
            place(mapOf("class" to "city"), 10, 10),
            place(mapOf("class" to "town", "name" to "next tile's"), 4096, 10),
        )
        val asked = ArrayList<MiniMapPoint>()
        val backdrop = open(archive(mapOf(here to bytes), 9..9)) { asked += it; 77L }!!
        asked.clear()
        val (seat, city) = backdrop.read(here).places.also { assertEquals(2, it.size) }
        assertEquals(NetworkOverviewPlace.Kind.SEAT to NetworkOverviewPlace.Kind.CITY, seat.kind to city.kind)
        assertEquals(listOf("Osaka", "大坂", "大阪"), CreditLanguage.entries.map(seat::name))
        assertEquals(listOf("Sakai", "堺市", "Sakai"), CreditLanguage.entries.map(city::name))
        assertEquals(77L, city.weight)
        assertEquals("a seat has its place in the list", listOf(city.point), asked)
        val area = backdrop.area(here)
        assertEquals(area.minX + area.width / 4, seat.point.x, 1e-6)
        assertEquals(area.minY + area.height / 2, seat.point.y, 1e-6)
        // Decision 2186: on a map of Japan the local names are Japanese, and only the Japanese interface's change.
        val (_, inJapan) = open(archive(mapOf(here to bytes), 9..9), isJapan = true)!!.read(here).places
        assertEquals(listOf("Sakai", "堺市", "堺市"), CreditLanguage.entries.map(inJapan::name))
    }

    @Test
    fun theLargerPlacesAreNamedFirst_eachOnce_andAStandInOnlyWhereItStandsIn() {
        val here = middle(9)
        val backdrop = open(archive(mapOf(here to layer("water", polygon(emptyMap(), square(0, 4096)))), 9..10))!!
        val west = MapTileId(10, here.x * 2, here.y * 2)
        val inWest = backdrop.area(west).let { MiniMapPoint(it.minX + 10, it.minY + 10) }
        val inEast = MiniMapPoint(backdrop.area(west).maxX + 10, inWest.y)
        val town = place(NetworkOverviewPlace.Kind.TOWN, 0.0, 0.0, weight = 9_000)
        val small = place(NetworkOverviewPlace.Kind.CITY, 1.0, 0.0, weight = 5)
        val large = place(NetworkOverviewPlace.Kind.CITY, 2.0, 0.0, weight = 50)
        val stand = listOf(place(NetworkOverviewPlace.Kind.CITY, inWest.x, inWest.y), place(NetworkOverviewPlace.Kind.CITY, inEast.x, inEast.y))
        val pieces = listOf(
            NetworkOverviewBackdropTiles.Piece(here, stand, within = listOf(west)),
            NetworkOverviewBackdropTiles.Piece(west, listOf(town, small, large, small)),
        )
        assertEquals(listOf(large, small, stand[0], town), NetworkOverviewPlaceNames.ranked(pieces, backdrop) { it })
    }

    private fun box(label: NetworkOverviewPlaceNames.Label, room: Double = 0.0): MiniMapBounds {
        val halfX = NetworkOverviewPlaceNames.width(label.name, label.size) / 2 + room
        val halfY = label.size * 0.7 + room
        return MiniMapBounds(label.point.x - halfX, label.point.y - halfY, label.point.x + halfX, label.point.y + halfY)
    }

    private fun meet(a: MiniMapBounds, b: MiniMapBounds) = a.minX < b.maxX && a.maxX > b.minX && a.minY < b.maxY && a.maxY > b.minY

    @Test
    fun namesKeepClearOfEachOther_ofTheDotsAndOfOtherText() {
        val square = MiniMapBounds(-20_000.0, -20_000.0, 20_000.0, 20_000.0)
        val view = NetworkOverviewViewport.fit(square, MiniMapSize(400.0, 400.0))
        fun labels(
            places: List<NetworkOverviewPlace>, stations: List<NetworkOverviewStation> = emptyList(), quiet: Boolean = false,
            at: NetworkOverviewViewport = view, scale: Double = 1.0, taken: List<MiniMapBounds> = emptyList(),
        ) = NetworkOverviewPlaceNames.labels(places, stations, at, quiet, CreditLanguage.CHINESE, scale, taken)

        val random = java.util.Random(7)
        val crowd = List(300) { place(NetworkOverviewPlace.Kind.CITY, random.nextInt(40_000) - 20_000.0, random.nextInt(40_000) - 20_000.0, name = "城市$it".take(2 + it % 3)) }
        for (scale in listOf(1.0, 2.0)) {
            val shown = labels(crowd, scale = scale)
            assertTrue(shown.size in 5..NetworkOverviewPlaceNames.MOST)
            for ((i, a) in shown.withIndex()) for (b in shown.drop(i + 1)) {
                assertFalse("${a.name} ${b.name}", meet(box(a, NetworkOverviewPlaceNames.ROOM - 0.001), box(b)))
            }
            assertEquals(13.0 * scale, shown.first().size, 1e-9)
        }
        assertEquals(NetworkOverviewPlaceNames.MOST, labels(List(40) { place(NetworkOverviewPlace.Kind.CITY, -19_000.0 + (it % 4) * 12_000, -19_000.0 + it / 4 * 4_000) }).size)

        // On the place; beside it with a station there; nowhere under other text.
        val city = place(NetworkOverviewPlace.Kind.CITY, 0.0, 0.0)
        assertEquals(MiniMapPoint(200.0, 200.0), labels(listOf(city)).single().point)
        val beside = labels(listOf(city), listOf(NetworkOverviewStation(0, 0.0, 0.0))).single()
        assertEquals(200.0, beside.point.x, 0.0)
        assertTrue(beside.point.y < 190)
        assertEquals(emptyList<Any>(), labels(listOf(city), taken = listOf(MiniMapBounds(0.0, 0.0, 400.0, 400.0))))
        // By how close the look is, 10 dp a kilometre here, and under a layer only cities.
        val kinds = NetworkOverviewPlace.Kind.entries.mapIndexed { i, kind -> place(kind, 0.0, -18_000.0 + i * 6_000) }
        assertEquals(NetworkOverviewPlace.Kind.entries.take(5), labels(kinds).map { it.kind })
        assertEquals(NetworkOverviewPlace.Kind.entries.take(3), labels(kinds, quiet = true).map { it.kind })
        assertEquals(1, labels(listOf(place(NetworkOverviewPlace.Kind.VILLAGE, 0.0, 0.0)), at = view.zoomed(4.0)).size)
        assertEquals(0, labels(listOf(place(NetworkOverviewPlace.Kind.CITY, 30_000.0, 0.0), place(NetworkOverviewPlace.Kind.CITY, 0.0, 0.0, name = ""))).size)
    }

    // The colours.

    private fun luminance(rgb: Int): Double = listOf(16 to 0.2126, 8 to 0.7152, 0 to 0.0722).sumOf { (shift, share) ->
        val c = (rgb shr shift and 0xFF) / 255.0
        share * if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
    }

    private fun contrast(a: Int, b: Int): Double {
        val (dark, light) = listOf(luminance(a), luminance(b)).sorted()
        return (light + 0.05) / (dark + 0.05)
    }

    @Test
    fun theGroundStaysFaint_itsNamesAreRead_andAStrongCoastIsSeen() {
        for (isDark in listOf(false, true)) for (isQuiet in listOf(false, true)) for (isStrong in listOf(false, true)) {
            val style = NetworkOverviewBackdropStyle(isDark, isQuiet, isStrong)
            assertTrue(contrast(style.name, style.land) >= 4.5 && contrast(style.name, style.water) >= 4.5)
            for (road in OverviewRoad.entries) assertTrue("$road", contrast(style.color(road), style.land) < 2)
            if (isStrong) assertTrue(contrast(style.coast, style.land) >= 3 && style.coastWidthDp == 1.5)
            val plain = NetworkOverviewBackdropStyle(isDark)
            if (isQuiet) assertTrue(contrast(style.water, style.land) < contrast(plain.water, plain.land))
        }
        assertEquals(listOf(0xF3F2EE, 0xCBD9EC, 0x525B7E), NetworkOverviewBackdropStyle(false).let { listOf(it.land, it.water, it.name) })
        assertEquals(listOf(0x262C57, 0x171B3E, 0xAEB5DB), NetworkOverviewBackdropStyle(true).let { listOf(it.land, it.water, it.name) })
        for (road in OverviewRoad.entries) assertTrue(NetworkOverviewBackdropStyle.widthDp(road, 14) > NetworkOverviewBackdropStyle.widthDp(road, 7))
        assertEquals(listOf(0.6, 3.0), listOf(5, 20).map(NetworkOverviewBackdropStyle::riverWidthDp))
        assertEquals(listOf(false, false, true, true), listOf(-1f, 0f, 0.5f, 1f).map(NetworkOverviewBackdropStyle::isStrong))
    }

    @Test
    fun theTilesAreCreditedWhereTheyAreDrawn() {
        for (language in CreditLanguage.entries) for (id in listOf("taiwan", "hongKong", null)) {
            val plain = DataSourceCreditsCatalog.map3DCorner(id, language)
            assertEquals(plain, DataSourceCreditsCatalog.networkOverviewCorner(id, language, hasBaseMap = false))
            assertTrue(DataSourceCreditsCatalog.networkOverviewCorner(id, language, hasBaseMap = true).startsWith("© OpenMapTiles © OpenStreetMap"))
        }
    }

    // The app's own base maps.

    private class RealMap(val name: String, val longitude: Double, val latitude: Double, val city: Pair<Double, Double>, val folders: List<String>) {
        val isJapan = name == "fukuoka" || name == "jp-kansai"
    }

    /** Each with a place on land in its largest city. */
    private val realMaps = listOf(
        RealMap("taiwan", 121.0, 23.7, 121.517 to 25.048, emptyList()),
        RealMap("hongKong", 114.15, 22.35, 114.170 to 22.316, listOf("hongkong")),
        RealMap("fukuoka", 131.0, 32.8, 130.420 to 33.590, RegionalBasemapMap.KYUSHU.let { listOf(it.main!!) + it.parts }.map { it.directory }),
        RealMap("jp-kansai", 135.6, 34.8, 135.496 to 34.702, RegionalBasemapMap.KANSAI.let { listOf(it.main!!) + it.parts }.map { it.directory }),
        RealMap("rovaniemi", 25.73, 66.5, 25.72 to 66.50, listOf("rovaniemi")),
    )

    private fun archives(map: RealMap): List<PmtilesArchive> {
        val resources = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources")
        val files = map.folders.map { File(resources, "MapPacks/$it/basemap.pmtiles") }.ifEmpty { listOf(File(resources, "BaseMap/taiwan.pmtiles")) }
        return files.map { file ->
            FileChannel.open(file.toPath(), StandardOpenOption.READ).use { PmtilesArchive(it.map(FileChannel.MapMode.READ_ONLY, 0, it.size())) }
        }
    }

    private fun NetworkOverviewBackdrop.Tile.isWater(x: Double, y: Double): Boolean {
        var winding = 0
        for (ring in water) for (i in 0 until ring.size - 2 step 2) {
            val side = (ring[i + 2] - ring[i]) * (y - ring[i + 1]) - (x - ring[i]) * (ring[i + 3] - ring[i + 1])
            if (ring[i + 1] <= y && ring[i + 3] > y && side > 0) winding += 1
            if (ring[i + 1] > y && ring[i + 3] <= y && side < 0) winding -= 1
        }
        return winding != 0
    }

    @Test
    fun theAppsOwnMaps_haveTheirSeaRoadsAndTowns_andNeverTooMuchToDraw() {
        val water = File(StringsAndWiringTestSources.mainDir(), "assets/$NETWORK_OVERVIEW_WATER_ASSET").readLines()
        for (map in realMaps) {
            val land = NetworkOverviewWater.at(map.longitude, map.latitude, water.asSequence())!!
            val info = info(map.longitude, map.latitude, 500, map.name)
            val frame = SceneGeoFrame.of(info, emptyList())!!
            val bounds = MiniMapBounds(frame.sceneX(land.west), frame.sceneZ(land.north), frame.sceneX(land.east), frame.sceneZ(land.south))
            val backdrop = NetworkOverviewBackdrop.open(archives(map), frame, bounds, map.isJapan)
            assertNotNull(map.name, backdrop)
            val whole = backdrop!!.wholeMap.map(backdrop::read)
            assertTrue(map.name, whole.size <= 4 && whole.any { it.water.isNotEmpty() } && whole.any { it.roads.isNotEmpty() })
            assertTrue(map.name, whole.any { it.places.isNotEmpty() })

            val kept = NetworkOverviewBackdropTiles<NetworkOverviewBackdrop.Tile>(backdrop.wholeMap)
            whole.forEach { kept.keep(it, it, backdrop.wholeMap) }
            val city = MiniMapPoint(frame.sceneX(map.city.first), frame.sceneZ(map.city.second))
            var view = NetworkOverviewViewport.fit(bounds, MiniMapSize(400.0, 700.0))
            val levels = HashSet<Int>()
            while (true) {
                val wanted = backdrop.tiles(view)
                levels += wanted.first().zoom
                wanted.filterNot(kept::has).forEach { id -> backdrop.read(id).let { kept.keep(it, it, wanted) } }
                val pieces = kept.pieces(wanted)
                val points = pieces.sumOf { it.drawing.pointCount }
                assertTrue("${map.name} at ${wanted.first().zoom}: $points points", points <= MOST_DRAWN)
                assertTrue(wanted.size <= 24)
                // The city's middle is on land at every level.
                val here = pieces.last { piece -> backdrop.area(piece.id).let { city.x in it.minX..it.maxX && city.y in it.minY..it.maxY } }
                val area = backdrop.area(here.id)
                val side = NetworkOverviewBackdrop.Tile.SIDE
                assertFalse(
                    "${map.name} at ${here.id}",
                    here.drawing.isWater((city.x - area.minX) / area.width * side, (city.y - area.minY) / area.height * side),
                )
                val names = NetworkOverviewPlaceNames.labels(
                    NetworkOverviewPlaceNames.ranked(pieces, backdrop) { it.places }, emptyList(), view, false, CreditLanguage.CHINESE,
                )
                assertTrue(names.size <= NetworkOverviewPlaceNames.MOST)
                if (view.zoom >= view.maxZoom) break
                view = view.copy(zoom = view.zoom * 2, centerX = city.x, centerY = city.y).zoomed(1.0)
            }
            assertTrue("${map.name}: $levels", levels.size >= 4)
        }
    }

    /** The first look at the whole of [map], with [archives] of it. */
    private fun firstLook(map: RealMap, archives: List<PmtilesArchive>): Pair<NetworkOverviewBackdrop, List<NetworkOverviewBackdrop.Tile>> {
        val water = File(StringsAndWiringTestSources.mainDir(), "assets/$NETWORK_OVERVIEW_WATER_ASSET").readLines()
        val land = NetworkOverviewWater.at(map.longitude, map.latitude, water.asSequence())!!
        val frame = SceneGeoFrame.of(info(map.longitude, map.latitude, 500, map.name), emptyList())!!
        val bounds = MiniMapBounds(frame.sceneX(land.west), frame.sceneZ(land.north), frame.sceneX(land.east), frame.sceneZ(land.south))
        val backdrop = NetworkOverviewBackdrop.open(archives, frame, bounds, map.isJapan)!!
        return backdrop to backdrop.tiles(NetworkOverviewViewport.fit(bounds, MiniMapSize(400.0, 700.0))).map(backdrop::read)
    }

    @Test
    fun theFirstDownloadAlone_hasAllOfJapansMapsFromFarOut_andNoTileIsInTwoParts() {
        for (map in realMaps.filter { it.isJapan }) {
            val archives = archives(map)
            assertEquals(map.name, map.folders.size, archives.size)
            assertEquals(listOf(0) + List(archives.size - 1) { 9 }, archives.map { it.minimumZoom })
            val (whole, all) = firstLook(map, archives)
            val (alone, tiles) = firstLook(map, archives.take(1))
            assertTrue(map.name, tiles.all { it.isWhole && it.water.isNotEmpty() })
            assertEquals(map.name, all.flatMap { it.places }.toSet(), tiles.flatMap { it.places }.toSet())
            assertEquals(map.name, all.map { it.pointCount }, tiles.map { it.pointCount })
            var ids = whole.wholeMap
            while (ids.first().zoom <= 11) {
                for (id in ids) {
                    val holders = archives.indices.filter { archives[it].tile(id.zoom, id.x, id.y) != null }
                    assertEquals("${map.name} $id", 1, holders.size)
                    if (id.zoom <= 8) assertEquals("${map.name} $id", 0, holders.single())
                    if (id.zoom <= 8) assertTrue("${map.name} $id", alone.read(id).isWhole)
                }
                ids = ids.flatMap { id -> (0..3).map { MapTileId(id.zoom + 1, id.x * 2 + it % 2, id.y * 2 + it / 2) } }
                    .filter { id -> whole.area(id).let { it.minX < whole.region.maxX && it.maxX > whole.region.minX && it.minY < whole.region.maxY && it.maxY > whole.region.minY } }
            }
        }
    }

    @Test
    fun aJapaneseInterface_namesJapansPlacesInJapanese_andTheOthersAsBefore() {
        val expected = mapOf(
            "jp-kansai" to listOf(listOf("Osaka", "Kyoto", "Kobe"), listOf("大阪市", "京都市", "神戶市"), listOf("大阪市", "京都市", "神戸市")),
            "fukuoka" to listOf(listOf("Fukuoka", "Kagoshima"), listOf("福岡市", "鹿兒島市"), listOf("福岡市", "鹿児島市")),
            "taiwan" to listOf(listOf("Taipei"), listOf("臺北市"), listOf("Taipei")),
            "hongKong" to listOf(listOf("Hong Kong"), emptyList(), listOf("Hong Kong")),
            "rovaniemi" to listOf(listOf("Rovaniemi"), emptyList(), listOf("Rovaniemi")),
        )
        for (map in realMaps) {
            val places = firstLook(map, archives(map)).second.flatMap { it.places }
            for ((language, names) in CreditLanguage.entries.zip(expected.getValue(map.name))) {
                val shown = places.map { it.name(language) }.toSet()
                assertTrue("${map.name} $language $shown", shown.containsAll(names))
            }
            val japanese = places.map { it.name(CreditLanguage.JAPANESE) }
            if (map.isJapan) assertFalse(map.name, japanese.any { it in expected.getValue(map.name)[0] })
            else assertEquals(map.name, places.map { it.name(CreditLanguage.ENGLISH) }, japanese)
        }
    }

    @Test
    fun seaAndLandOfTheAppsOwnMaps_areToldApart() {
        val sea = listOf(Triple("taiwan", 119.8, 24.0), Triple("hongKong", 114.1628, 22.2895), Triple("jp-kansai", 135.25, 34.55), Triple("fukuoka", 130.35, 33.62))
        for ((name, longitude, latitude) in sea) {
            val map = realMaps.first { it.name == name }
            val frame = SceneGeoFrame.of(info(map.longitude, map.latitude, 500), emptyList())!!
            val at = MiniMapPoint(frame.sceneX(longitude), frame.sceneZ(latitude))
            val around = MiniMapBounds(at.x - 3_000, at.y - 3_000, at.x + 3_000, at.y + 3_000)
            val backdrop = NetworkOverviewBackdrop.open(archives(map), frame, around, map.isJapan)!!
            val view = NetworkOverviewViewport.fit(around, MiniMapSize(300.0, 300.0))
            val id = backdrop.tiles(view).first { id -> backdrop.area(id).let { at.x in it.minX..it.maxX && at.y in it.minY..it.maxY } }
            val area = backdrop.area(id)
            val side = NetworkOverviewBackdrop.Tile.SIDE
            assertTrue(name, backdrop.read(id).isWater((at.x - area.minX) / area.width * side, (at.y - area.minY) / area.height * side))
        }
    }

    // How it is wired.

    @Test
    fun theBackdropIsUnderEverything_readOffTheMainThread_andOnlyWhileTheMapIsSeen() {
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkOverviewPanel.kt")
        val map = panel.substring(panel.indexOf("private fun NetworkMapView("), panel.indexOf("private fun FocusedLineChips("))
        val order = listOf("NetworkGroundLayer(", "NetworkTileLayer(", "NetworkPlaceNamesLayer(", "NetworkStillLayer(", "NetworkLiveLayer(").map(map::indexOf)
        assertTrue(order.all { it > 0 })
        assertEquals(order.sorted(), order)
        assertTrue(map.contains("isQuiet = layer != null"))
        assertTrue(map.contains("hasBaseMap = backdrop != null"))
        assertTrue(map.indexOf("backdrop.read(backdrop.backdrop.wholeMap)") in 1 until map.indexOf("snapshotFlow { backdrop.backdrop.tiles(shown.value) }"))
        assertTrue(panel.contains("withContext(NonCancellable + Dispatchers.Default) { backdrop.read(id)"))
        // The app's own outline of the map stays for what the tiles do not cover.
        assertTrue(panel.contains("if (tiles?.isWhole != true) {"))
        assertTrue(panel.indexOf("clipRect((from.x * density)") in 1 until panel.indexOf("drawTiles(tiles.pieces, backdrop, style, view)"))
        // Opened again for other files alone, not for every map's download.
        val open = panel.substring(panel.indexOf("private fun rememberBackdrop("), panel.indexOf("private fun File.mapArchive("))
        assertTrue(open.contains("produceState<BackdropFiles?>(null, region?.regionId, packRoot, reloadToken)"))
        assertTrue(open.contains("remember(people, files) {"))
        assertTrue(open.contains("addresses = found.map(RegionalBasemapPackLocator::pmtilesVersionUrl)"))
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val props = screen.substring(screen.indexOf("NetworkOverviewProps(\n"), screen.indexOf("CompositionLocalProvider(\n                    LocalLiveAdvisorTelemetry"))
        assertTrue(props.contains("basemapPackRoot = basemapPackRoot,") && props.contains("basemapReloadToken = basemapReloadToken,"))
        // Nothing of Android and nothing of the net in what reads and decides.
        for (file in listOf("NetworkOverviewBackdrop.kt", "PmtilesArchive.kt", "VectorTile.kt")) {
            val text = StringsAndWiringTestSources.source(file)
            for (word in listOf("import android", "java.net", "HttpURLConnection")) assertFalse("$file: $word", text.contains(word))
        }
    }

    private companion object {
        /** iOS's own limit for one view. */
        const val MOST_DRAWN = 40_000
    }
}
