package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed

/**
 * Decision 2447: the roads that come onto a landmark bridge (decision 2237), against `bringRoadsToDecks()` and the
 * end wall of `Map3DRoadBed.swift`, and `BridgeDeckEnd` and `Map3DRoadReach` of `Map3DLandmarkBridgeDecks.swift`.
 */
class Map3DRoadBedDeckApproachesTest {
    private val ground = ElevatedRoadScenes.GROUND

    /** A bridge north of z 500, its deck's south end there [level] metres over the sea. */
    private fun south(level: Float, left: Double = -8.0, right: Double = 8.0) =
        Bed.BridgeDeckEnd(Bed.Point(512.0, 500.0), level, out = Bed.Dir(0.0, 1.0), left = left, right = right)

    private fun road(vararg points: Pair<Double, Double>, kind: Bed.RoadKind = Bed.RoadKind.SECONDARY, level: Int = 0) =
        ElevatedRoadScenes.road(points.toList(), level, kind)

    private fun laid(roads: List<Bed.Road>, ends: List<Bed.BridgeDeckEnd>, track: List<Bed.TrackPiece> = emptyList()): Bed.Builder {
        val builder = Bed.Builder(drawnGround = { _, _ -> ground }, trackCover = Bed.TrackCover.fromPieces(track), bridgeDeckEnds = { ends })
        builder.roadBed = builder.buildRoadBed(
            Bed.BaseMapInput(
                roads = roads,
                groundRoads = roads.filter { it.bridgeLevel == 0 }.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
                bridges = roads.filter { it.bridgeLevel > 0 }.map { Bed.BridgeInput(it.kind, it.bridgeLevel, it.points, it.isRamp) },
            ),
        )
        return builder
    }

    /** The surface of road [number], [metres] from its end at z 500. */
    private fun Bed.Builder.surface(number: Int, metres: Double): Float {
        val piece = roadBed.pieces[number]
        val at = if (piece.points.first().z <= piece.points.last().z) metres else piece.distances.last() - metres
        return Bed.level(piece.along, piece.levels, at) + piece.lift
    }

    @Test
    fun theSwiftIsAsItWasPorted() {
        val source = ElevatedRoadScenes.swift("Map3DLandmarkBridgeDecks.swift")
        assertEquals(ElevatedRoadScenes.constant(source, "reach"), Bed.BridgeDeckEnd.REACH, 0.0)
        assertEquals(ElevatedRoadScenes.constant(ElevatedRoadScenes.swift("Map3DRoadBed.swift"), "underDeck").toFloat(), Bed.UNDER_DECK, 0f)
        val code = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        for (part in listOf(
            "abs(dx*out.x+dz*out.z)<=Self.reach&&across.contains(dz*out.x-dx*out.z)&&away.x*out.x+away.z*out.z>0.5",
            "letknown=distance(on:way.road,at:way.at),known<=way.travelled+0.01{continue}",
            "iftravelled<limit{open.append((link.road,link.there,travelled))}",
        )) assertTrue(part, code.contains(part))
    }

    /** `testTheWayAlongTheRoads` of iOS's `Map3DLandmarkBridgeDeckTests`. */
    @Test
    fun theWayAlongTheRoads() {
        fun link(at: Double, road: Int, there: Double) = Bed.RoadReach.Link(at, road, there)
        val links = mapOf(
            0 to listOf(link(50.0, 1, 0.0), link(100.0, 2, 30.0)),
            1 to listOf(link(0.0, 0, 50.0), link(20.0, 2, 0.0)),
            2 to listOf(link(30.0, 0, 100.0), link(0.0, 1, 20.0), link(200.0, 3, 0.0)),
        )
        val reach = Bed.RoadReach(0, 0.0, 200.0, links)
        assertEquals(60.0, reach.distance(0, 60.0)!!, 0.0)
        assertEquals(60.0, reach.distance(1, 10.0)!!, 0.0)
        assertEquals(70.0, reach.distance(2, 0.0)!!, 0.0)
        assertEquals(110.0, reach.distance(2, 40.0)!!, 0.0)
        assertNull(reach.distance(3, 0.0))
        assertEquals("a road joined to none", setOf(7), Bed.RoadReach(7, 5.0, 200.0, links).arrivals.keys)
    }

    /** z runs south: across a deck whose way out is south, east is its left, so negative. */
    @Test
    fun anEndTakesTheRoadsBeforeItAlone() {
        val end = south(23f, left = -8.0, right = 1.0)
        val off = Bed.Dir(0.0, 1.0)
        assertTrue(end.takes(Bed.Point(520.0, 500.0), off))
        assertFalse(end.takes(Bed.Point(520.1, 500.0), off))
        assertTrue(end.takes(Bed.Point(511.0, 500.0), off))
        assertFalse(end.takes(Bed.Point(510.9, 500.0), off))
        for (z in listOf(494.0, 506.0)) assertTrue(end.takes(Bed.Point(512.0, z), off))
        for (z in listOf(493.9, 506.1)) assertFalse(end.takes(Bed.Point(512.0, z), off))
        assertFalse("the way onto it", end.takes(end.point, Bed.Dir(0.0, -1.0)))
        assertFalse("across it", end.takes(end.point, Bed.Dir(1.0, 0.0)))
        assertFalse("60° off", end.takes(end.point, Bed.Dir(0.8660254037844386, 0.5)))
    }

    /** Up or down to the deck, no step at it, no steeper than the road's grade, and level again farther on; drawn either way. */
    @Test
    fun aRoadMeetsTheDeckSmoothly() {
        for (level in listOf(23f, 21f, 18.5f)) {
            for (kind in listOf(Bed.RoadKind.PRIMARY, Bed.RoadKind.SECONDARY, Bed.RoadKind.TERTIARY, Bed.RoadKind.MINOR)) {
                val name = "$kind to $level"
                val out = laid(listOf(road(512.0 to 500.0, 512.0 to 800.0, kind = kind)), listOf(south(level)))
                val back = laid(listOf(road(512.0 to 800.0, 512.0 to 500.0, kind = kind)), listOf(south(level)))
                assertEquals(name, listOf(Bed.Point(512.0, 500.0)), out.roadBed.deckEnds)
                assertEquals(name, listOf(Bed.Point(512.0, 500.0)), back.roadBed.deckEnds)
                assertEquals(name, level - Bed.UNDER_DECK, out.surface(0, 0.0), 0.001f)
                val far = ground + out.roadBed.pieces[0].lift
                assertEquals(name, far, out.surface(0, 250.0), 0.01f)
                val most = Bed.transitionGrade(kind, false).toFloat()
                for (metres in 0..290 step 2) {
                    val here = out.surface(0, metres.toDouble())
                    val next = out.surface(0, metres + 2.0)
                    assertTrue("$name at $metres: $here, $next", abs(next - here) <= 2 * most + 0.005f)
                    assertTrue("$name at $metres: $here, $next", (next - here) * (far - level) >= -0.001f)
                    assertEquals("$name at $metres", here, back.surface(0, metres.toDouble()), 0.002f)
                }
            }
        }
    }

    /** A road that goes on as another, and a street from its side, come up with it where they meet. */
    @Test
    fun theRoadsJoinedToItComeWithIt() {
        val roads = listOf(
            road(512.0 to 500.0, 512.0 to 520.0),
            road(512.0 to 520.0, 512.0 to 800.0),
            road(512.0 to 530.0, 700.0 to 530.0, kind = Bed.RoadKind.MINOR),
        )
        val builder = laid(roads, listOf(south(23f)))
        val bed = builder.roadBed
        assertEquals(1, bed.deckEnds.size)
        val first = bed.pieces[0].levels.last()
        assertEquals(first, bed.pieces[1].levels.first(), 0.05f)
        assertTrue("$first", first > ground + 1.5f)
        val there = Bed.level(bed.pieces[1].along, bed.pieces[1].levels, 10.0)
        assertEquals(there, bed.pieces[2].levels.first(), 0.3f)
        assertTrue(there > ground + 1f)
        assertEquals(ground, bed.pieces[1].levels.last(), 0.001f)
        assertEquals(ground, bed.pieces[2].levels.last(), 0.001f)
        // Two onto one deck stand at one height.
        val pair = laid(listOf(road(509.0 to 500.0, 509.0 to 800.0), road(515.0 to 500.0, 515.0 to 800.0)), listOf(south(23f)))
        assertEquals(2, pair.roadBed.deckEnds.size)
        for (number in 0..1) assertEquals(23f - Bed.UNDER_DECK, pair.surface(number, 0.0), 0.001f)
    }

    /** Neither an expressway nor a bridge is brought, nor a road that ends elsewhere; and with no deck nothing changes. */
    @Test
    fun theOthersStayAsTheyAre() {
        val roads = listOf(
            road(512.0 to 500.0, 512.0 to 800.0, kind = Bed.RoadKind.MOTORWAY),
            road(511.0 to 500.0, 511.0 to 800.0, level = 1),
            road(512.0 to 507.0, 600.0 to 807.0),
            road(700.0 to 500.0, 700.0 to 800.0),
        )
        val with = laid(roads, listOf(south(23f)))
        val without = laid(roads, emptyList())
        assertTrue(with.roadBed.deckEnds.isEmpty() && without.roadBed.deckEnds.isEmpty())
        assertEquals(without.roadBed.pieces, with.roadBed.pieces)
        assertTrue(laid(emptyList(), listOf(south(23f))).roadBed.isEmpty)
    }

    /** Over a level crossing the road stays at the rails, however near the bridge is. */
    @Test
    fun aLevelCrossingStaysAtItsRails() {
        val rail = ground + 0.85f
        val track = (400 until 640 step 16).map { Bed.TrackPiece(Bed.Vec3(it.toFloat(), rail, 530f), Bed.Vec3(it + 16f, rail, 530f), ground, ground) }
        val builder = laid(listOf(road(512.0 to 500.0, 512.0 to 800.0)), listOf(south(21f)), track)
        val piece = builder.roadBed.pieces[0]
        assertEquals(21f - Bed.UNDER_DECK, builder.surface(0, 0.0), 0.001f)
        assertEquals(ground, Bed.level(piece.along, piece.levels, 30.0), 0.02f)
        assertTrue(Bed.level(piece.along, piece.levels, 10.0) > ground + 0.1f)
    }

    /** Where there is no room for its grade the road is steep: it neither leaves the deck nor the rails. */
    @Test
    fun aRoadStaysAtTheDeckHoweverNearWhatItMeets() {
        val rail = ground + 0.85f
        fun track(from: Bed.Vec3, by: Bed.Vec3) = List(16) { Bed.TrackPiece(from + by * it.toFloat(), from + by * (it + 1f), ground, ground) }
        // A level crossing 9 m from it.
        val crossing = laid(listOf(road(512.0 to 500.0, 512.0 to 800.0)), listOf(south(23f)), track(Bed.Vec3(400f, rail, 509f), Bed.Vec3(16f, 0f, 0f)))
        assertEquals(23f - Bed.UNDER_DECK, crossing.surface(0, 0.0), 0.001f)
        // A main road 12 m from it, itself held at the rails it crosses beside the junction.
        val roads = listOf(road(512.0 to 500.0, 512.0 to 800.0, kind = Bed.RoadKind.MINOR), road(400.0 to 512.0, 640.0 to 512.0, kind = Bed.RoadKind.PRIMARY))
        val junction = laid(roads, listOf(south(23f)), track(Bed.Vec3(517f, rail, 400f), Bed.Vec3(0f, 0f, 16f)))
        assertEquals(23f - Bed.UNDER_DECK, junction.surface(0, 0.0), 0.001f)
        val main = junction.roadBed.pieces[1]
        assertEquals(ground, Bed.level(main.along, main.levels, 117.0), 0.02f)
    }

    // The end wall.

    /** What the deck's end adds to the walls of [builder]'s [roads]. */
    private fun endWall(builder: Bed.Builder, roads: List<Bed.Road>): List<Bed.Vertex> {
        fun walls(): Bed.Mesh? {
            builder.meshes.clear()
            builder.addRoadBedWalls(roads)
            return builder.meshes[Bed.ChunkKey(1, 0)] ?: builder.meshes[Bed.ChunkKey(0, 0)]
        }
        fun faces(mesh: Bed.Mesh?) = mesh?.let { m -> m.indices.chunked(3).map { face -> face.map { m.vertices[it.toInt()] } } }.orEmpty()
        val with = faces(walls())
        builder.roadBed.deckEnds.clear()
        val without = faces(walls()).toMutableList()
        val own = with.filterNot(without::remove)
        assertTrue("it takes none away", without.isEmpty())
        return own.flatten()
    }

    /** Across the whole of a filled road's end, 0.3 m under its surface, into the road and facing the bridge; drawn either way. */
    @Test
    fun aFilledRoadsEndIsClosed() {
        // x 740: its middle well inside a chunk.
        val end = Bed.BridgeDeckEnd(Bed.Point(740.0, 200.0), 23f, Bed.Dir(0.0, 1.0), -8.0, 8.0)
        for (points in listOf(listOf(740.0 to 200.0, 740.0 to 500.0), listOf(740.0 to 500.0, 740.0 to 200.0))) {
            val roads = listOf(road(*points.toTypedArray()))
            val builder = laid(roads, listOf(end))
            val piece = builder.roadBed.pieces[0]
            val wall = endWall(builder, roads)
            assertTrue("$points", wall.isNotEmpty())
            assertEquals(740f - piece.half.toFloat(), wall.minOf { it.x }, 0.001f)
            assertEquals(740f + piece.half.toFloat(), wall.maxOf { it.x }, 0.001f)
            assertEquals("its face at the road's end", 200f, wall.minOf { it.z }, 0.001f)
            assertEquals("behind it the road", 200f + Bed.WALL_THICKNESS, wall.maxOf { it.z }, 0.001f)
            val surface = 23f - Bed.UNDER_DECK - piece.lift + Bed.SIDEWALK_LIFT - 0.02f
            assertEquals(surface - Bed.WALL_FOOT + Bed.COPING, wall.maxOf { it.y }, 0.002f)
            assertEquals(ground - Bed.WALL_FOOT, wall.minOf { it.y }, 0.001f)
            // The way it is wound is the way it looks: to the bridge, north.
            val front = wall.chunked(3).filter { face -> face.all { abs(it.z - 200f) < 0.001f } }
            assertTrue(front.isNotEmpty())
            for ((a, b, c) in front) {
                val normal = (b.position - a.position).cross(c.position - a.position)
                assertTrue("$points", normal.z < 0f && a.nz < -0.99f)
            }
        }
    }

    @Test
    fun noWallWhereNothingIsFilled() {
        val roads = listOf(road(740.0 to 200.0, 740.0 to 500.0))
        for (level in listOf(20.4f, 18.5f)) {
            val builder = laid(roads, listOf(Bed.BridgeDeckEnd(Bed.Point(740.0, 200.0), level, Bed.Dir(0.0, 1.0), -8.0, 8.0)))
            assertEquals(1, builder.roadBed.deckEnds.size)
            assertTrue("$level", endWall(builder, roads).isEmpty())
        }
        // Another tile's: the road is drawn there.
        val end = Bed.BridgeDeckEnd(Bed.Point(740.0, 200.0), 23f, Bed.Dir(0.0, 1.0), -8.0, 8.0)
        val tile = listOf(roads[0].copy(bounds = Bed.Bounds(0.0, 300.0, 1_024.0, 1_024.0)))
        assertTrue(endWall(laid(tile, listOf(end)), tile).isEmpty())
    }
}
