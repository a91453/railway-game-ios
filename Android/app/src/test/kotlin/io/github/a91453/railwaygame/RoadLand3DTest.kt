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

    /** GameCoreC draws no road on a deck yet; given one, its parapets have the engine's lamps, and it its joints. */
    @Test
    fun aRoadOnADeckHasItsLampsAndJoints() {
        val roads = ElevatedRoadScenes.streets + ElevatedRoadScenes.road(listOf(60.0 to 500.0, 960.0 to 500.0), level = 1)
        val land = Land(emptyList()) { _, _ -> ElevatedRoadScenes.GROUND }
        val laid = land.laid(roads)!!
        val bridges = ElevatedRoadScenes.builder(roads)
        assertEquals(Map3DRoadParapetLampsEngine.Builder(bridges).lamps(roads).size, laid.lampCount)
        assertEquals(bridges.expansionJoints(roads).size, laid.jointCount)
        assertTrue("${laid.lampCount} ${laid.jointCount}", laid.lampCount > 10 && laid.jointCount > 3)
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
        assertEquals(0, laid.jointCount)
        assertTrue(probe.triangles.none { it.surface == Map3DShaderContract.SURF_GLOWING })
        val data = Scene3DMeshData(hilly.vertexCount, hilly.indexCount, hilly.vertices, hilly.indices, 0f, 0f, 0L).also { it.roadIndexCount = hilly.roadIndexCount }
        assertTrue(data.elevatedRoads.isEmpty())
        assertSame("worked out once", data.roadLand, data.roadLand)
        assertEquals(avenues.size, data.roadLand!!.avenues.size)
    }

    // endregion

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
