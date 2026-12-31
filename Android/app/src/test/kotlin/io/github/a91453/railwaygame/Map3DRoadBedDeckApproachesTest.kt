package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.abs
import kotlin.math.sqrt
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

    /**
     * Decision 2458: z runs south in scene coordinates — verify `BridgeDeckEnd.takes` across all four
     * cardinal directions plus a SE diagonal, as well as inverted `left > right` and zero `out` guards.
     */
    @Test
    fun anEndTakesAllFourDirectionsAndDiagonalWithSouthPositiveZ() {
        val invSqrt2 = 1.0 / sqrt(2.0)
        data class DirCase(val name: String, val out: Bed.Dir, val leftVec: Pair<Double, Double>, val rightVec: Pair<Double, Double>)
        // Across = dz * out.x - dx * out.z: left (-1) has (dx, dz) = (out.z, -out.x); right (+1) has (-out.z, out.x).
        val cases = listOf(
            DirCase("south", Bed.Dir(0.0, 1.0), 1.0 to 0.0, -1.0 to 0.0),
            DirCase("north", Bed.Dir(0.0, -1.0), -1.0 to 0.0, 1.0 to 0.0),
            DirCase("east", Bed.Dir(1.0, 0.0), 0.0 to -1.0, 0.0 to 1.0),
            DirCase("west", Bed.Dir(-1.0, 0.0), 0.0 to 1.0, 0.0 to -1.0),
            DirCase("south-east", Bed.Dir(invSqrt2, invSqrt2), invSqrt2 to -invSqrt2, -invSqrt2 to invSqrt2),
        )
        val anchor = Bed.Point(512.0, 500.0)
        for (c in cases) {
            val end = Bed.BridgeDeckEnd(anchor, 23f, c.out, left = -6.0, right = 2.0)
            // Cardinal vectors are exact; diagonal `invSqrt2^2` rounds +1 ULP above 0.5, so allow 1e-3 margin on diagonal.
            val eps = if (c.name == "south-east") 1e-3 else 0.0
            // Left limit (-6 m) accepted, past left (-6.1 m) rejected.
            assertTrue(c.name, end.takes(Bed.Point(anchor.x + c.leftVec.first * (6.0 - eps), anchor.z + c.leftVec.second * (6.0 - eps)), c.out))
            assertFalse(c.name, end.takes(Bed.Point(anchor.x + c.leftVec.first * 6.1, anchor.z + c.leftVec.second * 6.1), c.out))
            // Right limit (+2 m) accepted, past right (+2.1 m) rejected.
            assertTrue(c.name, end.takes(Bed.Point(anchor.x + c.rightVec.first * (2.0 - eps), anchor.z + c.rightVec.second * (2.0 - eps)), c.out))
            assertFalse(c.name, end.takes(Bed.Point(anchor.x + c.rightVec.first * 2.1, anchor.z + c.rightVec.second * 2.1), c.out))
            // Opposite heading rejected.
            assertFalse(c.name, end.takes(anchor, Bed.Dir(-c.out.x, -c.out.z)))
        }
        // Inverted range and zero-direction boundary: never accepts anything.
        val inverted = Bed.BridgeDeckEnd(anchor, 23f, Bed.Dir(0.0, 1.0), left = 4.0, right = -4.0)
        assertFalse(inverted.takes(anchor, Bed.Dir(0.0, 1.0)))
        val zeroOut = Bed.BridgeDeckEnd(anchor, 23f, Bed.Dir(0.0, 0.0), left = -8.0, right = 8.0)
        assertFalse(zeroOut.takes(anchor, Bed.Dir(0.0, 1.0)))
    }

    /**
     * Decision 2458: asymmetric end-wall height boundary on a cross-sloped hillside — the downhill side is
     * filled (`edge.foot < top.y`) while the uphill side rises above the road surface, clamping `foot` to
     * `min(top.y - 0.01f, ground - WALL_FOOT)` without inverting faces or skipping the wall.
     */
    @Test
    fun aSlopedHillsideEndWallClampsUphillSideCleanly() {
        val slopeGround: (Float, Float) -> Float = { x, _ -> 20f + (x - 740f) * 0.55f }
        val roads = listOf(road(740.0 to 200.0, 740.0 to 500.0))
        val end = Bed.BridgeDeckEnd(Bed.Point(740.0, 200.0), 21.5f, Bed.Dir(0.0, 1.0), -8.0, 8.0)
        val builder = Bed.Builder(drawnGround = slopeGround, bridgeDeckEnds = { listOf(end) })
        builder.roadBed = builder.buildRoadBed(
            Bed.BaseMapInput(
                roads = roads,
                groundRoads = roads.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
                bridges = emptyList(),
            ),
        )
        val piece = builder.roadBed.pieces[0]
        // At x = 740 - 7 = 733: ground = 16.15 (downhill, > 5 m fill); at x = 740 + 7 = 747: ground = 23.85 (uphill, cut).
        assertTrue(slopeGround(740f - piece.half.toFloat(), 200f) < 17f)
        assertTrue(slopeGround(740f + piece.half.toFloat(), 200f) > 23f)
        val wall = endWall(builder, roads)
        assertTrue("asymmetric hillside still closes the downhill fill", wall.isNotEmpty())
        val surface = 21.5f - Bed.UNDER_DECK - piece.lift + Bed.SIDEWALK_LIFT - 0.02f
        val topY = surface - Bed.WALL_FOOT
        assertEquals(topY + Bed.COPING, wall.maxOf { it.y }, 0.002f)
        assertEquals(slopeGround(740f - piece.half.toFloat(), 200f) - Bed.WALL_FOOT, wall.minOf { it.y }, 0.01f)
        // Front face vertices on the uphill corner must clamp foot <= top.y - 0.01f so no quad folds upside down.
        val front = wall.chunked(3).filter { face -> face.all { abs(it.z - 200f) < 0.001f } }
        assertTrue(front.isNotEmpty())
        for ((a, b, c) in front) {
            val normal = (b.position - a.position).cross(c.position - a.position)
            assertTrue("front face winding stays outward north: $normal", normal.z < 0f && a.nz < -0.99f)
        }
    }

    /**
     * Decision 2458: cross-block / shifted-region boundary clamp parity — a road approach laid inside a
     * side block shifted east/south (within `REACH = 250 m`) matches the whole-scene profile at the deck
     * and across the block boundary.
     */
    @Test
    fun aShiftedRegionBesideADeckLaysItsApproachAlike() {
        val slopeGround: (Float, Float) -> Float = { x, z -> 20f + (x - 512f) * 0.01f + (z - 500f) * 0.005f }
        val roads = listOf(
            road(512.0 to 500.0, 512.0 to 650.0),
            road(512.0 to 650.0, 512.0 to 900.0),
        )
        val end = Bed.BridgeDeckEnd(Bed.Point(512.0, 500.0), 23.5f, Bed.Dir(0.0, 1.0), -8.0, 8.0)
        val map = Bed.BaseMapInput(
            roads = roads,
            groundRoads = roads.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
            bridges = emptyList(),
        )
        val whole = Bed.Builder(
            originX = 0.0,
            originY = 0.0,
            region = Bed.WorldRegion(0.0, 0.0, 65_536.0, 65_536.0),
            drawnGround = slopeGround,
            bridgeDeckEnds = { listOf(end) },
        )
        whole.roadBed = whole.buildRoadBed(map)

        // Side block whose north edge sits at z = 620 m (120 m south of the deck, well inside REACH = 250 m).
        val block = Bed.Builder(
            originX = 0.0,
            originY = 0.0,
            region = Bed.WorldRegion(0.0, 620.0 * Bed.METRE, 65_536.0, 65_536.0),
            drawnGround = slopeGround,
            bridgeDeckEnds = { listOf(end) },
        )
        block.roadBed = block.buildRoadBed(map)
        assertEquals(whole.roadBed.deckEnds, block.roadBed.deckEnds)
        assertEquals(whole.roadBed.pieces.size, block.roadBed.pieces.size)
        for (i in whole.roadBed.pieces.indices) {
            val w = whole.roadBed.pieces[i]
            val b = block.roadBed.pieces[i]
            for (sample in listOf(0.0, 30.0, 80.0, 140.0)) {
                if (sample <= w.distances.last()) {
                    assertEquals("piece $i at $sample", Bed.level(w.along, w.levels, sample), Bed.level(b.along, b.levels, sample), 0.002f)
                }
            }
        }
    }

    /**
     * Decision 2458: a short connector road meeting decks at BOTH ends, plus degenerate road inputs
     * (empty, single point, zero-length segment) with non-empty deck ends.
     */
    @Test
    fun aShortConnectorBetweenTwoDecksAndDegenerateInputs() {
        val northDeck = Bed.BridgeDeckEnd(Bed.Point(512.0, 500.0), 23f, Bed.Dir(0.0, 1.0), -8.0, 8.0)
        val southDeck = Bed.BridgeDeckEnd(Bed.Point(512.0, 560.0), 21.5f, Bed.Dir(0.0, -1.0), -8.0, 8.0)
        val connector = laid(listOf(road(512.0 to 500.0, 512.0 to 560.0)), listOf(northDeck, southDeck))
        assertEquals(2, connector.roadBed.deckEnds.size)
        assertEquals(23f - Bed.UNDER_DECK, connector.surface(0, 0.0), 0.001f)
        assertEquals(21.5f - Bed.UNDER_DECK, connector.surface(0, 60.0), 0.001f)

        val degenerate = listOf(
            ElevatedRoadScenes.road(emptyList(), level = 0, kind = Bed.RoadKind.SECONDARY),
            ElevatedRoadScenes.road(listOf(512.0 to 500.0), level = 0, kind = Bed.RoadKind.SECONDARY),
            road(512.0 to 500.0, 512.0 to 500.0),
        )
        val emptyBuilder = laid(degenerate, listOf(northDeck, southDeck))
        assertTrue(emptyBuilder.roadBed.deckEnds.isEmpty())
        emptyBuilder.addRoadBedWalls(degenerate)
        assertTrue(emptyBuilder.meshes.isEmpty())
    }

    /**
     * Decision 2458: Swift 6.4.4 cross-language bit-exact golden sweep of `bringRoadsToDecks()` and
     * `addRoadBedWalls()` end walls using Kyoto Togetsukyo's exact `BridgeDeckEnd` geometry on flat,
     * sloped, and hilly ground (oblique azimuth, collinear continuation, T-junction, reversed road,
     * parallel carriageway, motorway exclusion, out-of-reach road, and surface rail crossing):
     * 9,361 lines of IEEE-754 decimal bit patterns, UTF-8 + LF SHA-256.
     */
    @Test
    fun swiftGoldenSweepBringRoadsToDecksAndEndWalls() {
        fun fBits(v: Float): UInt = v.toRawBits().toUInt()
        fun dBits(v: Double): ULong = v.toRawBits().toULong()
        fun sha256(text: String): String = MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

        val originX = Double.fromBits(4692187861766635520L)
        val originY = Double.fromBits(4692187861766635520L)
        val baseCol = 120
        val baseRow = 120
        fun makeDrawnGround(gFn: (col: Int, row: Int) -> Int): (Float, Float) -> Float {
            fun corner(row: Int, col: Int): Float = gFn(col.coerceIn(0, 16), row.coerceIn(0, 16)).toFloat()
            return { x, z ->
                val cell = Bed.LAND_CELL_LENGTH
                val wx = originX + x.toDouble() * Bed.METRE
                val wy = originY + z.toDouble() * Bed.METRE
                val col = Bed.SwiftMath.floorInt(wx / cell)
                val row = Bed.SwiftMath.floorInt(wy / cell)
                val fx = (wx / cell - col.toDouble()).toFloat()
                val fy = (wy / cell - row.toDouble()).toFloat()
                val a = corner(row - baseRow, col - baseCol)
                val b = corner(row + 1 - baseRow, col - baseCol)
                val c = corner(row + 1 - baseRow, col + 1 - baseCol)
                val d = corner(row - baseRow, col + 1 - baseCol)
                if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
            }
        }

        val pt0 = Bed.Point(Double.fromBits(4647834266539917312L), Double.fromBits(4646378513144741888L))
        val out0 = Bed.Dir(Double.fromBits(4595508655853762129L), Double.fromBits(13830413874115139711UL.toLong()))
        val pt1 = Bed.Point(Double.fromBits(4647475913796091904L), Double.fromBits(4648382966865592320L))
        val out1 = Bed.Dir(Double.fromBits(13818880692708537937UL.toLong()), Double.fromBits(4607041837260363903L))
        val acrossLeft = Double.fromBits(13846524734815565632UL.toLong())
        val acrossRight = Double.fromBits(4623152697960789823L)

        fun pt(base: Bed.Point, out: Bed.Dir, along: Double, across: Double = 0.0): Pair<Double, Double> =
            (base.x + out.x * along - out.z * across) to (base.z + out.z * along + out.x * across)

        data class SweepCase(val tag: String, val deckLevelBits: Int, val gFn: (Int, Int) -> Int)
        val cases = listOf(
            SweepCase("flat", 1101004800) { _, _ -> 20 },
            SweepCase("slope", 1110441984) { col, row -> 20 + 2 * col + row },
            SweepCase("hilly", 1109272248) { col, row -> 20 + ((abs(col * 5 + row * 3) % 7) * 3) + col },
        )

        val lines = ArrayList<String>(10_000)
        val region = Bed.WorldRegion(originX, originY, originX + 65_536.0, originY + 65_536.0)
        for (c in cases) {
            val drawnGround = makeDrawnGround(c.gFn)
            val level = Float.fromBits(c.deckLevelBits)
            val d0 = Bed.BridgeDeckEnd(pt0, level, out0, acrossLeft, acrossRight)
            val d1 = Bed.BridgeDeckEnd(pt1, level, out1, acrossLeft, acrossRight)
            val roads = listOf(
                road(pt(d0.point, d0.out, 0.0), pt(d0.point, d0.out, 120.0), kind = Bed.RoadKind.SECONDARY),
                road(pt(d0.point, d0.out, 120.0), pt(d0.point, d0.out, 300.0), kind = Bed.RoadKind.SECONDARY),
                road(pt(d0.point, d0.out, 40.0), pt(d0.point, d0.out, 40.0, 180.0), kind = Bed.RoadKind.MINOR),
                road(pt(d1.point, d1.out, 260.0), pt(d1.point, d1.out, 0.0), kind = Bed.RoadKind.SECONDARY),
                road(pt(d1.point, d1.out, 0.0, 3.0), pt(d1.point, d1.out, 260.0, 3.0), kind = Bed.RoadKind.PRIMARY),
                road(pt(d0.point, d0.out, 0.0, -2.0), pt(d0.point, d0.out, 200.0, -2.0), kind = Bed.RoadKind.MOTORWAY),
                road(pt(d0.point, d0.out, 10.0, 30.0), pt(d0.point, d0.out, 200.0, 30.0), kind = Bed.RoadKind.SECONDARY),
            )
            val ta = pt(d0.point, d0.out, 35.0, -40.0)
            val tb = pt(d0.point, d0.out, 35.0, 40.0)
            val railSteps = 5
            val trackPieces = (0 until railSteps).map { k ->
                val t0 = k.toDouble() / railSteps
                val t1 = (k + 1).toDouble() / railSteps
                val ax = (ta.first + (tb.first - ta.first) * t0).toFloat()
                val az = (ta.second + (tb.second - ta.second) * t0).toFloat()
                val bx = (ta.first + (tb.first - ta.first) * t1).toFloat()
                val bz = (ta.second + (tb.second - ta.second) * t1).toFloat()
                val ga = drawnGround(ax, az)
                val gb = drawnGround(bx, bz)
                Bed.TrackPiece(
                    a = Bed.Vec3(ax, ga + 0.85f, az),
                    b = Bed.Vec3(bx, gb + 0.85f, bz),
                    groundA = ga,
                    groundB = gb,
                    opensBefore = k == 0,
                    opensAfter = k == railSteps - 1,
                    isTunnel = false,
                    isViaduct = false,
                    girderDepth = 1.8f,
                    isEmbedded = false,
                )
            }
            val builder = Bed.Builder(
                originX = originX,
                originY = originY,
                region = region,
                streetsRegion = Bed.StreetRegion.JAPAN,
                drawnGround = drawnGround,
                trackCover = Bed.TrackCover.fromPieces(trackPieces),
                bridgeDeckEnds = { listOf(d0, d1) },
            )
            val map = Bed.BaseMapInput(
                roads = roads,
                groundRoads = roads.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
                bridges = emptyList(),
            )
            val bed = builder.buildRoadBed(map)
            builder.roadBed = bed
            builder.addRoadBedWalls(roads)

            lines.add("DB|META ${c.tag} ${bed.pieces.size} ${bed.deckEnds.size} ${builder.meshes.size}")
            for (e in bed.deckEnds) {
                lines.add("DB|DE ${c.tag} ${dBits(e.x)} ${dBits(e.z)}")
            }
            for ((pi, p) in bed.pieces.withIndex()) {
                val alongStr = p.along.joinToString(",") { dBits(it).toString() }
                val levelStr = p.levels.joinToString(",") { fBits(it).toString() }
                val bentStr = p.bent.joinToString("") { if (it) "1" else "0" }
                lines.add("DB|P ${c.tag} $pi $alongStr $levelStr $bentStr")
            }
            for (key in builder.meshes.keys.sorted()) {
                val m = builder.meshes.getValue(key)
                lines.add("DB|M ${c.tag} ${key.column} ${key.row} ${m.vertices.size} ${m.indices.size}")
                for (v in m.vertices) {
                    lines.add(
                        "DB|V ${fBits(v.x)} ${fBits(v.y)} ${fBits(v.z)} ${fBits(v.nx)} ${fBits(v.ny)} ${fBits(v.nz)} " +
                            "${v.color} ${fBits(v.u)} ${fBits(v.v)} ${fBits(v.layer)}",
                    )
                }
                lines.add("DB|I ${m.indices.joinToString(",")}")
            }
        }
        assertEquals("DeckBed sweep lines", 9_361, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("e97f7a2e78d56c9a593da43da6086622b852ab5b64bd2124769f285e055cf0ec", sha256(payload))
    }
}
