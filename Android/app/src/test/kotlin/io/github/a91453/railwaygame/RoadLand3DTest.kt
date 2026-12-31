package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DTrafficMixEngine.TrafficArea
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.random.Random

/** Decision 2403: GameCoreC's roads laid in its ground, the ground cut open for them, and which ground is seen from afar. */
class RoadLand3DTest {
    // region A land as GameCoreC makes it

    private class Strip(val ax: Float, val az: Float, val bx: Float, val bz: Float, val half: Float) {
        val length = hypot(bx - ax, bz - az)
        fun x(along: Float, across: Float) = ax + (bx - ax) / length * along - (bz - az) / length * across
        fun z(along: Float, across: Float) = az + (bz - az) / length * along + (bx - ax) / length * across

        /** Whether ([x], [z]) is on it, [room] or more in from its edges. */
        fun holds(x: Float, z: Float, room: Float): Boolean {
            val along = ((x - ax) * (bx - ax) + (z - az) * (bz - az)) / length
            val across = ((z - az) * (bx - ax) - (x - ax) * (bz - az)) / length
            return along > room && along < length - room && abs(across) < half - room
        }
    }

    /** `addTerrain`'s squares, `addBeam`'s roads 0.28 over the ground at their ends, and a wall of a house. */
    private class Land(val roads: List<Strip>, houses: Int = 1, water: (Float, Float) -> Boolean = { _, _ -> false }, val height: (Float, Float) -> Float) {
        val vertices: ByteBuffer
        val vertexCount: Int
        val indices: ByteBuffer
        val indexCount: Int
        val roadIndexCount: Int

        init {
            val mesh = Scene3DMeshWriter()
            val up = Point(0f, 1f, 0f)
            fun ground(x: Float, z: Float) = Point(x, height(x, z), z)
            val step = TerrainHeights3D.CELL_METRES
            for (row in -TerrainHeights3D.HALF_CELLS until TerrainHeights3D.HALF_CELLS) {
                for (column in -TerrainHeights3D.HALF_CELLS until TerrainHeights3D.HALF_CELLS) {
                    val x = column * step
                    val z = row * step
                    val isWater = water(x + step / 2, z + step / 2)
                    mesh.quad(
                        ground(x, z), ground(x, z + step), ground(x + step, z + step), ground(x + step, z), up,
                        if (isWater) WATER else if ((row + column) % 2 == 0) GRASS else PAVED, if (isWater) 1 else 0,
                    )
                }
            }
            for (road in roads) {
                fun corner(along: Float, side: Float, down: Float) =
                    Point(road.x(along, side * road.half), height(road.x(along, 0f), road.z(along, 0f)) + 0.28f - down, road.z(along, side * road.half))
                val end = road.length
                val right = Point(-(road.bz - road.az) / end, 0f, (road.bx - road.ax) / end)
                mesh.quad(corner(0f, -1f, 0f), corner(0f, 1f, 0f), corner(end, 1f, 0f), corner(end, -1f, 0f), up, ASPHALT, 2)
                mesh.quad(corner(0f, 1f, .25f), corner(end, 1f, .25f), corner(end, 1f, 0f), corner(0f, 1f, 0f), right, KERB, 0)
                mesh.quad(corner(end, -1f, .25f), corner(0f, -1f, .25f), corner(0f, -1f, 0f), corner(end, -1f, 0f), -right, KERB, 0)
            }
            repeat(houses) {
                val x = 3_000f + it * 20
                mesh.quad(Point(x, 0f, 3_000f), Point(x + 10, 0f, 3_000f), Point(x + 10, 90f, 3_000f), Point(x, 90f, 3_000f), Point(0f, 0f, 1f), HOUSE, 0)
            }
            val made = mesh.mesh("land")!!
            vertices = made.vertices
            vertexCount = made.vertexCount
            indices = made.indices
            indexCount = made.indexCount
            roadIndexCount = NightStreets3D.moveRoadsLast(vertices, indices, indexCount)
        }

        val terrain: TerrainHeights3D = TerrainHeights3D.of(vertices, vertexCount)!!

        fun laid(elevated: List<Map3DRoadBedEngine.Road> = emptyList()): RoadLand3D? =
            RoadLand3D.of(vertices, vertexCount, indices, indexCount, roadIndexCount, elevated)

        /** All that is drawn of it once [laid]. */
        fun probe(laid: RoadLand3D): SceneMeshProbe = SceneMeshProbe().apply {
            add("land", vertices, laid.landIndices, 0 until laid.landIndexCount)
            for (ground in laid.grounds) add("ground", ground.near)
            add("solids", laid.solids)
            add("roads", laid.roads)
        }
    }

    private companion object {
        val GRASS = Scene3DMeshWriter.colour(0xC0DFC8)
        val PAVED = Scene3DMeshWriter.colour(0xE4E3DF)
        val WATER = Scene3DMeshWriter.colour(0x9EC9E8)
        val ASPHALT = Scene3DMeshWriter.colour(0xD5D8E2)
        val KERB = Scene3DMeshWriter.colour(0xDFE3E4)
        val HOUSE = Scene3DMeshWriter.colour(0x102030)

        /** Hills some 30 m high, as steep as 1 in 7. */
        fun hills(x: Float, z: Float): Float = 20f + 12f * sin(x / 210f) + 9f * sin(z / 170f + x / 600f)
    }

    /** As wide as GameCoreC's five, two that cross, one at a slant. */
    private val avenues = listOf(
        Strip(-900f, 215f, 1_500f, 215f, 18f), Strip(560f, -1_100f, 560f, 1_300f, 16f), Strip(-800f, -900f, 300f, 60f, 16f),
    )
    /** Steeper than any road may be, across it too: its carriageways lie at unlike heights. */
    private val steep by lazy { Land(avenues) { x, z -> 1.6f * hills(x + 45, z + 200) } }
    private val hilly by lazy { Land(avenues, height = ::hills) }
    private val laid by lazy { hilly.laid()!! }
    private val probe by lazy { hilly.probe(laid) }

    // endregion

    // region The roads and the ground round them

    @Test
    fun everySquareIsDrawnOnTheSideItsLightFalls() {
        assertTrue(probe.triangles.size > TerrainHeights3D.VERTEX_COUNT / 2)
        assertEquals(emptyList<Any>(), probe.triangles.filter { !(it.front.dot(it.normal) > 0f) })
        // The roads and the ground face up.
        assertTrue(probe.triangles.filter { it.part == "roads" || it.part == "ground" }.all { it.normal.y > 0.9f })
    }

    @Test
    fun aRoadThroughHillsLiesOverAllThatIsUnderItAndIsNoLongerBuried() {
        // As GameCoreC draws them, straight between their ends, the hills lie over them.
        val before = SceneMeshProbe().apply { add("land", hilly.vertices, hilly.indices, 0 until hilly.indexCount) }
        var buried = 0
        var seen = 0
        for (road in avenues) {
            for (along in 5..road.length.toInt() - 5 step 5) for (across in listOf(-0.96f, -0.5f, -0.02f, 0.02f, 0.5f, 0.96f)) {
                val x = road.x(along.toFloat(), across * road.half)
                val z = road.z(along.toFloat(), across * road.half)
                if (before.under(x, z).first().second.surface != Scene3DMeshWriter.SURF_ROAD) buried += 1
                val top = probe.under(x, z).first()
                assertEquals("at $x, $z: ${probe.under(x, z).map { it.second.part to it.first }}", "roads", top.second.part)
                assertEquals(ASPHALT, top.second.colour)
                assertTrue("${top.first} at $x, $z", abs(top.first - hills(x, z)) < 9f)
                seen += 1
            }
        }
        assertTrue("$buried of $seen", buried > seen / 6)
    }

    /** Between two carriageways the surface is lower than the higher one's bed, which is all the engine cuts down to. */
    @Test
    fun noGroundComesUpBetweenTheCarriagewaysOfARoadAcrossASteepSlope() {
        val probe = steep.probe(steep.laid()!!)
        for (road in avenues) {
            for (along in 1 until road.length.toInt() step 2) for (across in -(road.half - 1).toInt()..(road.half - 1).toInt()) {
                val x = road.x(along.toFloat(), across + 0.1f)
                val z = road.z(along.toFloat(), across + 0.1f)
                assertEquals("at $x, $z", "roads", probe.under(x, z).first().second.part)
            }
        }
    }

    @Test
    fun theGroundIsAsItWasButForTheRoadsWithNoHoleInIt() {
        val random = Random(2403)
        val places = List(12_000) { random.nextInt(-1_300, 1_900) + random.nextFloat() to random.nextInt(-1_400, 1_600) + random.nextFloat() } +
            // Along the roads' edges, and on the lines between the chunks.
            avenues.flatMap { road -> List(3_000) { road.length * random.nextFloat() to (random.nextFloat() - 0.5f) * 60f }.map { (along, across) -> road.x(along, across) to road.z(along, across) } } +
            List(2_000) { 512f * random.nextInt(-2, 3) + (random.nextFloat() - 0.5f) * 0.02f to random.nextInt(-1_000, 1_000) + random.nextFloat() }
        for ((x, z) in places) {
            // On the very line two squares meet at.
            if (x % 512f == 0f) continue
            val under = probe.under(x, z)
            assertTrue("a hole at $x, $z", under.isNotEmpty())
            val height = hilly.terrain.heightAt(x.toDouble(), z.toDouble()).toFloat()
            val ground = under.filter { (at, triangle) -> triangle.colour in setOf(GRASS, PAVED) && abs(at - height) < 0.02f }
            assertTrue("twice at $x, $z", ground.size <= 1)
            // Cut only under a road: from its edge out it is all there.
            if (ground.isEmpty()) assertTrue("none at $x, $z", avenues.any { it.holds(x, z, -0.05f) })
        }
        // A road through a hill is open to the sky: the ground over it is gone.
        val cut = avenues.sumOf { road -> (0..road.length.toInt()).count { along -> probe.under(road.x(along.toFloat(), 0f), road.z(along.toFloat(), 0f)).none { it.second.part == "ground" || it.second.part == "land" } } }
        assertTrue("$cut m", cut > 200)
    }

    @Test
    fun wallsStandAlongTheRoadsAndAcrossTheirEndsButNoneInTheWay() {
        val walls = probe.triangles.filter { it.part == "solids" && it.surface == Scene3DMeshWriter.SURF_CONCRETE }
        assertTrue("${walls.size}", walls.size > 400)
        for (wall in walls) {
            val x = (wall.a.x + wall.b.x + wall.c.x) / 3
            val z = (wall.a.z + wall.b.z + wall.c.z) / 3
            assertTrue("at $x, $z", avenues.none { it.holds(x, z, 0.5f) })
            assertTrue("at $x, $z", avenues.any { it.holds(x, z, -0.5f) })
        }
    }

    @Test
    fun aRoadThatEndsInAHillsideIsClosedByAWall() {
        val random = Random(5)
        var closed = 0
        repeat(12) {
            val steep = 1.5f + random.nextFloat() * 2
            val east = random.nextFloat() * 1_000
            val south = random.nextFloat() * 1_000
            val road = Strip(-900f, 215f, 0f, 215f + random.nextInt(-300, 300), 16f)
            val land = Land(listOf(road)) { x, z -> steep * hills(x + east, z + south) }
            val laid = land.laid()!!
            val triangles = land.probe(laid).triangles
            for ((end, inward) in listOf(0f to 1f, road.length to -1f)) {
                val x = road.x(end, 0f)
                val z = road.z(end, 0f)
                val ground = land.terrain.heightAt(x.toDouble(), z.toDouble()).toFloat()
                val surface = laid.avenues.single().heightAt(end)
                if (ground < surface + 1f) continue
                val way = Point((road.bx - road.ax) / road.length * inward, 0f, (road.bz - road.az) / road.length * inward)
                // Facing whoever comes along the road, all the way from under it to over the ground.
                val wall = triangles.filter { each -> each.normal.dot(way) > 0.99f && listOf(each.a, each.b, each.c).all { abs((it - Point(x, it.y, z)).dot(way)) < 0.02f } }
                    .flatMap { listOf(it.a, it.b, it.c) }
                assertTrue(wall.minOf { it.y } < surface && wall.filter { hypot(it.x - x, it.z - z) < 4.1f }.maxOf { it.y } > ground - 0.5f)
                val across = wall.map { (it.z - z) * way.x - (it.x - x) * way.z }
                assertTrue("${across.min()} ${across.max()}", across.max() > 0f && across.min() < 0f && across.max() - across.min() in 16f..32.1f)
                closed += 1
            }
        }
        assertTrue("$closed", closed >= 3)
    }

    @Test
    fun aLandWhoseRoadsLieWellIsDrawnAsItWas() {
        assertNull("flat", Land(avenues) { _, _ -> 6f }.laid())
        assertNull("no road", Land(emptyList(), height = ::hills).laid())
        // A slope as even as the road.
        assertNull(Land(listOf(Strip(-900f, 215f, 1_500f, 215f, 18f))) { x, _ -> x / 40 }.laid())
        // One that runs on past the land.
        assertNull(Land(listOf(Strip(-900f, 215f, 5_400f, 215f, 18f))) { _, _ -> 6f }.laid())
        assertNotNull("a hump of a metre", Land(avenues) { x, z -> if (abs(x) < 1f && abs(z - 240f) < 1f) 7f else 6f }.laid())
        assertNull("no land to read", RoadLand3D.of(hilly.vertices, 100, hilly.indices, hilly.indexCount, hilly.roadIndexCount))
    }

    @Test
    fun aRoadOnFlatGroundBesideHillsHasNoWalls() {
        // Hills from x = 1,800 on; the second road is nowhere near them.
        val far = Strip(-2_000f, -600f, -800f, -600f, 16f)
        val land = Land(listOf(Strip(1_000f, 215f, 3_400f, 215f, 18f), far)) { x, z -> if (x < 1_800f) 6f else 6f + hills(x, z) - 20f }
        val probe = land.probe(land.laid()!!)
        val near = probe.triangles.filter { far.holds((it.a.x + it.b.x + it.c.x) / 3, (it.a.z + it.b.z + it.c.z) / 3, -3f) }
        assertTrue(near.any { it.part == "roads" })
        assertTrue(near.none { it.surface == Scene3DMeshWriter.SURF_CONCRETE })
    }

    @Test
    fun allElseOfTheLandStaysAndItsOwnRoadsGo() {
        val order = laid.landIndices.duplicate().order(ByteOrder.nativeOrder()).asIntBuffer()
        assertEquals(laid.landIndexCount, order.remaining())
        val probe = SceneMeshProbe().apply { add("land", hilly.vertices, laid.landIndices, 0 until laid.landIndexCount) }
        assertEquals(2, probe.triangles.count { it.colour == HOUSE })
        assertTrue(probe.triangles.none { it.colour == ASPHALT || it.colour == KERB })
        // The mesh it is made of is left alone.
        assertEquals(avenues.size * 2 * 3, hilly.roadIndexCount)
    }

    /** Something built on the same land: the roads, slow to lay, are the last ones. */
    @Test
    fun aLandBuiltOnKeepsItsRoads() {
        val first = Land(avenues, height = ::hills).laid()!!
        val built = Land(avenues, houses = 7, height = ::hills)
        val second = built.laid()!!
        assertSame(first.roads, second.roads)
        assertSame(first.solids, second.solids)
        assertSame(first.grounds, second.grounds)
        assertEquals(first.landIndexCount + 6 * 6, second.landIndexCount)
        val probe = SceneMeshProbe().apply { add("land", built.vertices, second.landIndices, 0 until second.landIndexCount) }
        assertEquals(14, probe.triangles.count { it.colour == HOUSE })
        assertTrue(probe.triangles.none { it.colour == ASPHALT || it.colour == KERB })
        assertNotSame("other ground", first.roads, Land(avenues) { x, z -> hills(x, z) + if (x > 4_000f) 1f else 0f }.laid()!!.roads)
        assertNotSame("other roads", first.roads, Land(avenues.dropLast(1), height = ::hills).laid()!!.roads)
    }

    // endregion

    // region The ground from afar

    private fun packed(triangles: Int) = Scene3DMeshWriter().apply {
        repeat(triangles) {
            val first = vertexCount
            for ((x, z) in listOf(0f to 0f, 0f to 512f, 512f to 512f)) vertex(x, 10f, z, SantaSleighMesh.tangent(0f, 1f, 0f), GRASS, x, z, 0)
            triangle(first, first + 1, first + 2)
        }
    }.mesh("ground")!!

    private fun over(height: Double, x: Double = 256.0) = SpeedSense3D.Eye(x, 10.0 + height, 256.0, x, 10.0, 255.9)

    @Test
    fun fromAfarTheSimpleGroundIsDrawnAndNotBackAndForth() {
        val swap = RoadLand3D.Swap(RoadLand3D.Ground(Map3DRoadBedEngine.ChunkKey(0, 0), packed(600), packed(192)))
        val lens = 35f
        // Out over it and back, looking down: swapped once each way, farther out than back.
        val out = (300..6_000 step 5).filter { swap.step(over(it.toDouble()), it.toFloat(), lens) }
        assertTrue(swap.isFar)
        val back = (6_000 downTo 300 step 5).filter { swap.step(over(it.toDouble()), it.toFloat(), lens) }
        assertFalse(swap.isFar)
        assertEquals(1, out.size)
        assertEquals(1, back.size)
        assertTrue("$out $back", back[0] >= Map3DTilt.LEAN_GONE_FROM && out[0] > back[0] + 50)
        // At rest where it changed nothing goes on changing.
        repeat(5) { swap.step(over(out[0].toDouble()), out[0].toFloat(), lens) }
        assertTrue((0 until 20).none { swap.step(over(out[0] + it % 2 * 10.0), out[0] + it % 2 * 10f, lens) })
    }

    @Test
    fun aCameraThatFollowsATrainSeesEveryGroundAsItIs() {
        val swap = RoadLand3D.Swap(RoadLand3D.Ground(Map3DRoadBedEngine.ChunkKey(0, 0), packed(600), packed(192)))
        // 160 m behind a train 5 km off, looking this way.
        assertFalse(swap.step(SpeedSense3D.Eye(5_160.0, 60.0, 256.0, 5_000.0, 10.0, 256.0), 160f, 35f))
        assertFalse(swap.isFar)
        // One with no simple ground never changes, however far.
        val only = RoadLand3D.Swap(RoadLand3D.Ground(Map3DRoadBedEngine.ChunkKey(0, 0), packed(100), null))
        assertFalse(only.step(over(9_000.0), 9_000f, 35f))
    }

    /**
     * 64 cameras and chunks of a fixed seed through GamePresentation's `Map3DFarDetail` (Swift 6.4.4): the camera's
     * distance, heading, tilt and lens (degrees; 0 the map's own) and what it looks at, the chunk's place and its
     * heights, then how far out it is seen from and whether its ground is simple, one frame after another.
     */
    @Test
    fun aChunkIsAsFarOffAsSwiftHasIt() {
        val rows = (
            "705 91 57 0 -3299 1139 -3 3 16 53 2165.7 0;460 278 10 0 -2075 -293 -7 3 8 66 519.7 0;2860 139 14 0 965 -1255 5 -1 23 67 3193.5 1;1468 329 63 0 -2259 2031 7 7 16 54 1468.0 0;" +
            "1886 9 48 30 -1398 -2165 -6 6 33 64 1886.0 0;1347 225 25 74 -946 -3419 6 -3 20 42 1347.0 0;2715 40 73 0 1071 -3659 2 -8 25 29 2715.0 1;860 337 19 24 -1741 -965 -4 -6 4 14 881.9 0;" +
            "3740 239 68 0 2350 3760 5 -7 34 63 3740.0 1;3609 310 30 34 -787 -3502 -2 4 36 41 3609.0 1;117 109 9 74 -2642 131 -6 -6 10 31 117.0 0;103 125 60 73 -372 2801 5 5 2 12 4839.8 0;" +
            "2040 275 3 0 -3046 3171 -1 -4 19 23 2040.0 0;118 32 74 0 -3441 822 -8 -7 18 23 2955.1 0;123 62 33 0 2446 -2312 0 5 28 60 123.0 0;510 236 19 0 -3637 -1974 4 3 0 60 510.0 0;" +
            "2049 213 66 0 2314 1941 3 0 6 64 2049.0 0;1222 170 63 38 -2302 49 3 -1 18 49 1426.1 0;2910 223 2 29 3404 442 0 -2 13 55 2910.0 1;3840 118 43 0 1743 -1420 4 5 7 42 5274.6 1;" +
            "60 101 28 0 2698 -2532 -2 -4 22 23 60.0 0;1590 144 46 0 2220 -2579 0 7 28 37 4219.2 0;148 289 45 0 -1638 2556 0 -8 34 41 148.0 0;3004 14 40 0 3105 66 -7 -1 7 11 3004.0 1;" +
            "988 94 60 0 2306 315 -7 0 31 89 988.0 0;1512 334 12 0 -68 3427 -7 -6 20 36 2879.1 0;636 228 8 78 2927 -344 6 -7 1 29 636.0 0;4016 135 71 0 -1341 -3548 6 6 10 47 11380.4 1;" +
            "2941 62 43 0 -2175 2810 -2 -8 37 80 5630.1 1;1404 290 43 0 1914 -3300 7 -7 26 47 1404.0 0;1236 132 64 39 2421 -3478 7 -7 8 38 2175.2 0;852 321 34 35 -1523 -3544 -4 -5 15 31 852.0 0;" +
            "3162 163 43 0 -3639 -3347 -8 4 18 21 6581.4 1;1365 155 60 75 1991 -3007 -8 -6 10 28 1365.0 0;930 217 58 58 -1833 -3594 -5 -5 24 73 3000.4 0;2175 80 64 0 668 -940 -1 -2 1 61 2175.0 0;" +
            "536 111 29 35 2953 3674 -8 -5 10 50 536.0 0;1923 265 42 52 -3041 3782 5 0 26 83 1923.0 0;171 308 5 0 -3640 -2452 -6 3 16 72 171.0 0;5028 261 63 0 -1413 996 3 4 36 52 5028.0 1;" +
            "3538 356 60 27 -1826 3383 0 7 6 57 3538.0 1;303 209 59 38 -2894 -3715 7 0 21 26 303.0 0;4449 286 68 46 -415 -1038 5 -6 35 49 4449.0 1;543 47 53 51 -2343 1299 5 1 6 56 5338.4 0;" +
            "800 145 9 0 3070 3654 3 3 1 7 800.0 0;195 255 31 0 2647 -3323 -6 -2 19 34 3071.3 0;2188 44 63 0 -85 -3779 2 3 32 83 2188.0 0;60 110 23 0 -2305 -2431 -7 1 20 47 60.0 0;" +
            "2199 196 23 0 185 3121 2 7 12 30 2209.0 0;390 182 32 33 1676 3792 -5 -4 33 69 390.0 0;3965 177 24 0 -1529 2568 -1 -2 11 15 3965.0 1;522 91 13 31 140 1034 -5 -7 8 27 522.0 0;" +
            "4955 77 78 0 -475 3302 4 6 31 52 7288.8 1;70 198 77 78 -3929 -2397 4 -2 37 71 70.0 0;828 356 24 0 2852 2688 6 -2 22 76 2045.3 0;555 267 24 44 3765 -20 -4 -4 10 40 3379.8 0;" +
            "1325 294 8 0 -2970 -829 -1 7 28 64 1325.0 0;2236 77 21 0 -1412 -2979 1 6 37 47 2344.2 0;1048 306 68 0 3225 1208 2 -5 4 15 4087.5 0;1903 104 51 0 1568 -2590 2 -1 14 68 1903.0 0;" +
            "2844 262 61 65 -196 -1898 5 -6 13 31 2844.0 1;2931 124 37 51 -499 -1422 -8 -1 12 70 2931.0 1;2500 317 44 47 3901 2801 4 -8 15 40 8767.4 1;3228 95 31 0 -2156 -3078 -8 7 11 59 3228.0 1"
            ).split(";").map { row -> row.split(" ") }
        assertEquals(64, rows.size)
        var level = 0
        for (row in rows) {
            val (distance, heading, tilt, lens) = row.map { it.toFloat() }
            val (x, z, column, line) = row.drop(4).map { it.toFloat() }
            val (low, high, seen, simple) = row.drop(8).map { it.toFloat() }
            val radians = Math.PI.toFloat() / 180f
            val camera = Map3DFollowEngine.Camera(
                target = Point(x, 10f, z), distance = distance, heading = heading * radians, viewport = Map3DFollowEngine.Viewport(390f, 844f), pitch = tilt * radians,
            )
            val eye = camera.eye
            val box = Scene3DMeshWriter().apply {
                for (corner in 0..2) vertex((column + corner % 2) * 512f, if (corner == 0) low else high, (line + corner / 2) * 512f, ShortArray(4), GRASS, 0f, 0f, 0)
                triangle(0, 1, 2)
            }.mesh("box")!!
            val swap = RoadLand3D.Swap(RoadLand3D.Ground(Map3DRoadBedEngine.ChunkKey(column.toInt(), line.toInt()), box, null))
            val from = swap.seenFrom(
                SpeedSense3D.Eye(eye.x.toDouble(), eye.y.toDouble(), eye.z.toDouble(), x.toDouble(), 10.0, z.toDouble()), distance, if (lens > 0f) lens else 35f,
            )
            assertEquals(row.joinToString(" "), seen, from, 0.2f)
            level = Map3DFarGroundEngine.level(from, level)
            assertEquals(row.joinToString(" "), simple > 0f, Map3DFarGroundEngine.drawn(level, distance, base = 600, ground = 600, simple = 192).farGround > 0)
        }
        assertEquals(19, rows.count { it.last() == "1" })
    }

    /** A town's worth of roads in one chunk: there the simple ground has fewer triangles. */
    @Test
    fun aChunkCutInManyPiecesHasASimpleGroundUnderItsRoads() {
        val streets = (0..5).flatMap { listOf(Strip(20f + it * 90, -300f, 20f + it * 90, 900f, 8f), Strip(-300f, 20f + it * 90, 900f, 20f + it * 90, 8f)) }
        val land = Land(streets, water = { x, _ -> x > 630f }, height = ::hills)
        val laid = land.laid()!!
        val simple = laid.grounds.filter { it.far != null }
        assertTrue("${laid.grounds.map { it.near.indexCount / 3 }}", simple.any { it.key == Map3DRoadBedEngine.ChunkKey(0, 0) })
        assertTrue(simple.all { it.far!!.indexCount < it.near.indexCount })
        assertTrue("water stays as it is", laid.grounds.any { it.key.column == 1 } && simple.none { it.key.column == 1 })
        val ground = simple.single { it.key == Map3DRoadBedEngine.ChunkKey(0, 0) }
        val far = SceneMeshProbe().apply { add("far", ground.far) }
        assertTrue(far.triangles.all { it.front.dot(it.normal) > 0f })
        val roads = SceneMeshProbe().apply { add("roads", laid.roads) }
        var checked = 0
        for (x in 1..511 step 3) for (z in 1..511 step 3) {
            val top = far.under(x.toFloat(), z.toFloat()).first().first
            val road = roads.under(x.toFloat(), z.toFloat()).firstOrNull()?.first ?: continue
            assertTrue("at $x, $z: $top over $road", top < road)
            checked += 1
        }
        assertTrue("$checked", checked > 3_000)
    }

    // endregion

    // region What goes on the roads

    @Test
    fun trafficRunsOnTheRoadsAsTheyAreLaid() {
        val solid = StreetRoads3D.Solid(hilly.vertices, hilly.vertexCount, laid.landIndices, laid.landIndexCount)
        val lanes = StreetRoads3D.of(solid, hilly.terrain, laid.avenues).lanes(emptyList(), TrafficArea.TAIPEI)
        val before = StreetRoads3D.of(StreetRoads3D.Solid(hilly.vertices, hilly.vertexCount, hilly.indices, hilly.indexCount), hilly.terrain)
            .lanes(emptyList(), TrafficArea.TAIPEI)
        // The cut ground is in no one's way: each road is driven from end to end.
        assertEquals(avenues.map { it.length }, lanes.map { it.half to it.path.length }.map { it.second }.map { length -> avenues.map { it.length }.minBy { abs(it - length) } })
        for ((lane, road) in lanes.zip(avenues)) assertEquals(road.length, lane.path.length, 2f)
        assertTrue(before.sumOf { it.path.length.toDouble() } < lanes.sumOf { it.path.length.toDouble() } * 0.8)
        val at = FloatArray(5)
        for (lane in lanes) {
            for (metres in 1 until lane.path.length.toInt() step 3) {
                lane.path.at(metres.toFloat(), at)
                val road = probe.under(at[0], at[2]).first { it.second.part == "roads" }.first
                // Two roads that cross are each as even as a road is: no more than a kerb from one another.
                val room = if (avenues.count { it.holds(at[0], at[2], -6f) } > 1) 0.3f else 0.06f
                assertTrue("$metres m: ${at[1]} on $road", at[1] > road - room && at[1] < road + 0.2f)
            }
        }
        // Where two cross they meet on one level, with signals.
        assertTrue(lanes[0].stops.isNotEmpty() && lanes[1].stops.isNotEmpty())
        val (one, other) = laid.avenues
        assertEquals(one.heightAt(560f + 900f), other.heightAt(215f + 1_100f), 0.15f)
    }

    /** GameCoreC draws no road on a deck yet; given one, its parapets have the engine's lamps, night pools, and joints. */
    @Test
    fun aRoadOnADeckHasItsLampsAndJoints() {
        val roads = ElevatedRoadScenes.streets + ElevatedRoadScenes.road(listOf(60.0 to 500.0, 960.0 to 500.0), level = 1)
        val land = Land(emptyList()) { _, _ -> ElevatedRoadScenes.GROUND }
        val laid = land.laid(roads)!!
        val bridges = ElevatedRoadScenes.builder(roads)
        val expectedLights = bridges.roadBridges.parapetLights
        assertEquals(expectedLights.lamps.size, laid.lampCount)
        assertEquals(expectedLights.pools, laid.lampPools)
        assertEquals(laid.lampCount, laid.lampPools.size)
        assertEquals(bridges.expansionJoints(roads).size, laid.jointCount)
        assertTrue("${laid.lampCount} ${laid.jointCount}", laid.lampCount > 10 && laid.jointCount > 3)
        assertTrue(laid.lampPools.all { it.centre.y > ElevatedRoadScenes.GROUND + Map3DRoadParapetLampsEngine.LOWEST })
        assertTrue(laid.lampPools.all { it.strength == Map3DRealGroundEngine.LAMP_POOL_STRENGTH })
        assertTrue(laid.lampPools.all { it.size == 4f * Map3DRealGroundEngine.LAMP_POOL_RADIUS })
        // Cache hit keeps lampPools intact too.
        val rebuilt = Land(emptyList(), houses = 3) { _, _ -> ElevatedRoadScenes.GROUND }.laid(roads)!!
        assertSame(laid.lampPools, rebuilt.lampPools)
        val probe = SceneMeshProbe().apply { add("solids", laid.solids) }
        val glowing = probe.triangles.filter { it.surface == Map3DShaderContract.SURF_GLOWING }
        assertTrue(glowing.isNotEmpty() && glowing.size % laid.lampCount == 0)
        assertTrue(glowing.all { it.a.y > ElevatedRoadScenes.GROUND + 12f && abs(it.a.z - 500f) < 20f })
        val joints = probe.triangles.filter { it.colour == Map3DRoadBridgeBuilderEngine.JOINT_COLOUR.toInt() && it.normal.y > 0.99f }
        assertEquals(laid.jointCount * 2, joints.size)
        assertTrue(probe.triangles.all { it.front.dot(it.normal) > 0f })
    }

    @Test
    fun noDeckHasNoLampsAndTheGameHasNoDecksYet() {
        assertEquals(0, laid.lampCount)
        assertTrue(laid.lampPools.isEmpty())
        assertEquals(0, laid.jointCount)
        assertTrue(probe.triangles.none { it.surface == Map3DShaderContract.SURF_GLOWING })
        val data = Scene3DMeshData(hilly.vertexCount, hilly.indexCount, hilly.vertices, hilly.indices, 0f, 0f, 0L).also { it.roadIndexCount = hilly.roadIndexCount }
        assertTrue(data.elevatedRoads.isEmpty())
        assertSame("worked out once", data.roadLand, data.roadLand)
        assertEquals(avenues.size, data.roadLand!!.avenues.size)
    }

    /** Decision 2458: RoadLand3D reads parapet lamps and pools from bridgeDecks directly without recomputing them. */
    @Test
    fun roadLandReadsParapetLightsFromBridgeDecksDirectly() {
        val source = StringsAndWiringTestSources.source("RoadLand3D.kt")
        assertTrue("bridges.bridgeDecks(map).parapetLights" in source)
        assertFalse("RoadLand3D must not re-run Map3DRoadParapetLampsEngine.Builder", "Map3DRoadParapetLampsEngine.Builder(" in source)
        assertFalse("RoadLand3D must not re-run Map3DRoadParapetLampsEngine.meshes", "Map3DRoadParapetLampsEngine.meshes(" in source)
        assertFalse("RoadLand3D must not use unordered HashSet", Regex("""(?<!Linked)\bHashSet\b""").containsMatchIn(source))
    }

    // endregion

    /** Decision 2512: GameCoreC's ground faces its own way at each corner; what is left of a cut square faces as the whole did there. */
    @Test
    fun theCutGroundIsLitAsTheWholeSquaresWere() {
        val land = Land(avenues, height = ::hills)
        // The way up at a corner, by the slope there.
        fun way(x: Float, z: Float): Point {
            val east = (hills(x + 1, z) - hills(x - 1, z)) / 2
            val south = (hills(x, z + 1) - hills(x, z - 1)) / 2
            return Point(-east, 1f, -south).normalized!!
        }
        for (corner in 0 until TerrainHeights3D.VERTEX_COUNT) {
            val at = corner * 36
            val up = way(land.vertices.getFloat(at), land.vertices.getFloat(at + 8))
            SantaSleighMesh.tangent(up.x, up.y, up.z).forEachIndexed { part, value -> land.vertices.putShort(at + 12 + part * 2, value) }
        }
        val step = TerrainHeights3D.CELL_METRES
        var looked = 0
        for (ground in land.laid()!!.grounds) {
            val data = ground.near.vertices.duplicate().order(ByteOrder.nativeOrder())
            for (vertex in 0 until ground.near.vertexCount) {
                val at = vertex * 36
                val x = data.getFloat(at)
                val z = data.getFloat(at + 8)
                val west = kotlin.math.floor(x / step) * step
                val north = kotlin.math.floor(z / step) * step
                val u = (x - west) / step
                val v = (z - north) / step
                if (listOf(u, v).any { it < 1e-3f || it > 0.999f } || abs(u - v) < 1e-3f) continue
                val a = way(west, north)
                val c = way(west + step, north + step)
                val b = if (v > u) way(west, north + step) else way(west + step, north)
                val wanted = (if (v > u) a + (b - a) * v + (c - b) * u else a + (b - a) * u + (c - b) * v).normalized!!
                val (qx, qy, qz, qw) = List(4) { data.getShort(at + 12 + it * 2) / 32767f }
                val drawn = Point(2 * (qx * qz + qw * qy), 2 * (qy * qz - qw * qx), 1 - 2 * (qx * qx + qy * qy))
                assertTrue("$x, $z: $drawn, not $wanted", (drawn - wanted).let { it.dot(it) } < 4e-6f)
                looked += 1
            }
        }
        assertTrue("$looked", looked > 400)
    }

    /** What the roads are read by, against `Scene3D.swift`; `Scene3DRoadLayoutTests` holds how it lays them. */
    @Test
    fun theSurfacesAndTheDeepestUncutGroundAreSwifts() {
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        val codes = mapOf("plain" to Scene3DMeshWriter.SURF_PLAIN, "road" to Scene3DMeshWriter.SURF_ROAD, "nightLit" to Scene3DMeshWriter.SURF_NIGHT_LIT, "concrete" to Scene3DMeshWriter.SURF_CONCRETE, "glowing" to Map3DShaderContract.SURF_GLOWING, "roadMarking" to Map3DShaderContract.SURF_ROAD_MARKING)
        for ((name, code) in codes) assertTrue(name, Regex("""case $name = $code\b""").containsMatchIn(scene))
        assertTrue("let yLift: Float = 0.28" in scene)
        // The road's surface is over all the bed's engine leaves standing.
        assertTrue("edgeLift + 0.05" in StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DRoadBed.swift").readText())
    }

    @Test
    fun theMapDrawsItAndChangesItsGround() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("withContext(Dispatchers.Default) { sceneMesh.roadLand }" in map)
        assertTrue("val indices = laid?.landIndices ?: data.indices" in map)
        assertTrue("laid?.let(::standRoadLand)" in map)
        assertTrue("laid.roads?.let { roadParts += roadLandPart(it, matRoad) }" in map)
        assertTrue("if (!cut.swap.step(eye, distance.toFloat(), lensDegrees)) continue" in map)
        // Each frame, before the camera is set.
        assertTrue(Regex("""showCutGrounds\(\)\s+showBore\(""").containsMatchIn(map))
        // Its buffers go with the land's, and with the map.
        assertEquals(3, Regex("""\bdropRoadLand\(\)""").findAll(map).count())
    }
}
