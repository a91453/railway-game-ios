package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLight
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge
import io.github.a91453.railwaygame.Map3DRoadParapetLampsEngine as Lamps

/**
 * Decision 2362: the scenes of iOS's `Map3DRoadParapetLampTests` and `Map3DRoadExpansionJointsTests`: roads
 * on ground 20 m high, 1,024 m square, streets under a bridge so that it stands at its level's height.
 */
internal object ElevatedRoadScenes {
    val BOUNDS = Bed.Bounds(0.0, 0.0, 1_024.0, 1_024.0)
    const val GROUND = 20f

    fun road(
        points: List<Pair<Double, Double>>,
        level: Int = 0,
        kind: Bed.RoadKind = Bed.RoadKind.MOTORWAY,
        link: Boolean = false,
        oneway: Boolean = false,
        bounds: Bed.Bounds = BOUNDS,
    ): Bed.Road = Bed.Road(kind, link, points.map { Bed.Point(it.first, it.second) }, bounds, level, oneway)

    /** Streets under everything between x 100 and 900. */
    val streets: List<Bed.Road> = (100..900 step 100).map { road(listOf(it.toDouble() to 20.0, it.toDouble() to 1_000.0), kind = Bed.RoadKind.MINOR) }

    fun builder(
        roads: List<Bed.Road>,
        track: List<Bed.TrackPiece> = emptyList(),
        arches: List<Bridge.ArchBridgeInput> = emptyList(),
        cables: (Float, Float) -> Boolean = { _, _ -> false },
        originX: Double = 0.0,
        originY: Double = 0.0,
    ): Bridge.Builder {
        val builder = Bridge.Builder(
            originX = originX, originY = originY, drawnGround = { _, _ -> GROUND }, trackCover = Bed.TrackCover.fromPieces(track),
            hangsFromCables = cables,
        )
        val laid = roads.filter { it.points.size >= 2 }
        builder.roadBridges = builder.bridgeDecks(
            Bed.BaseMapInput(
                roads = roads,
                groundRoads = laid.filter { it.bridgeLevel == 0 }.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
                bridges = laid.filter { it.bridgeLevel > 0 }.map { Bed.BridgeInput(it.kind, it.bridgeLevel, it.points, it.isRamp) },
            ),
        )
        if (arches.isEmpty()) return builder
        return Bridge.Builder(
            originX = originX, originY = originY, drawnGround = { _, _ -> GROUND }, trackCover = builder.trackCover,
            roadBridges = builder.roadBridges, archBridges = { arches }, hangsFromCables = cables,
        )
    }

    fun swift(name: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    /** The source's SHA-256, and that of its code alone (no comments or white space). */
    fun hashes(name: String): Pair<String, String> {
        fun sha(text: String) = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }
        val text = swift(name)
        return sha(text) to sha(text.replace(Regex("//.*"), "").replace(Regex("\\s+"), ""))
    }

    fun constant(source: String, name: String): Double =
        checkNotNull(Regex("""static let $name(?:\s*:\s*\w+)?\s*=\s*(-?[\d_]+(?:\.[\d_]+)?)""").find(source)) { "missing static let $name" }
            .groupValues[1].replace("_", "").toDouble()
}

/** Decision 2362: [Map3DRoadParapetLampsEngine] against `Map3DRoadParapetLamps.swift` (decision 2342). */
class Map3DRoadParapetLampsEngineTest {
    private val streets = ElevatedRoadScenes.streets
    private val through = listOf(60.0 to 500.0, 960.0 to 500.0)

    private fun viaduct(level: Int = 1, kind: Bed.RoadKind = Bed.RoadKind.MOTORWAY, link: Boolean = false, oneway: Boolean = false) =
        ElevatedRoadScenes.road(through, level, kind, link, oneway)

    private fun lamps(roads: List<Bed.Road>, region: Bed.StreetRegion = Bed.StreetRegion.TAIWAN, track: List<Bed.TrackPiece> = emptyList()) =
        Lamps.Builder(ElevatedRoadScenes.builder(roads, track), region).lamps(roads).sortedBy { it.foot.x }

    // region The Swift source

    @Test
    fun swiftSourceIsTheOnePorted() {
        assertEquals(
            "Map3DRoadParapetLamps.swift changed: port the change, then these",
            "acd377878a5a6a58e68475c9e08c78b797bd5423306525c92147fab46fbbc605" to "829054ad5dc7b350dc1b5fc5774a9e4d95d50c74119dbc1b747a489f8edb3de2",
            ElevatedRoadScenes.hashes("Map3DRoadParapetLamps.swift"),
        )
    }

    @Test
    fun constantsAreSwifts() {
        val source = ElevatedRoadScenes.swift("Map3DRoadParapetLamps.swift")
        fun constant(name: String) = ElevatedRoadScenes.constant(source, name)
        assertTrue(source.contains("static let spacing = Double(Map3DElevatedLook.roadBridge.pierSpacing)"))
        assertEquals(38.0, Lamps.SPACING, 0.0)
        assertEquals(constant("lowest").toFloat(), Lamps.LOWEST, 0f)
        assertEquals(constant("shortest"), Lamps.SHORTEST, 0.0)
        assertEquals(constant("clearRun"), Lamps.CLEAR_RUN, 0.0)
        assertEquals(constant("apart"), Lamps.APART, 0.0)
        assertEquals(constant("mast").toFloat(), Lamps.MAST, 0f)
        assertEquals(constant("reach").toFloat(), Lamps.REACH, 0f)
        assertEquals(constant("headroom").toFloat(), Lamps.HEADROOM, 0f)
        val scene = ElevatedRoadScenes.swift("Map3DSceneBuilder.swift")
        assertEquals(ElevatedRoadScenes.constant(scene, "deckWidth").toFloat(), Lamps.TRACK_DECK_WIDTH, 0f)
        assertEquals(ElevatedRoadScenes.constant(ElevatedRoadScenes.swift("Map3DKit/Map3DGeometry.swift"), "glowing").toFloat(), Lamps.VERTEX_GLOWING, 0f)
        val bridge = ElevatedRoadScenes.swift("Map3DSuspensionBridge.swift")
        assertEquals(ElevatedRoadScenes.constant(bridge, "corridor").toFloat(), Bridge.SUSPENSION_CORRIDOR, 0f)
    }

    // endregion

    // region Where they stand

    @Test
    fun oneStandsOverEachPierOnTheParapetsTop() {
        val found = lamps(listOf(viaduct(oneway = true)) + streets)
        assertTrue(found.size > 15)
        for (lamp in found) {
            // Over a pier: the middle of a 38 m spacing from the road's first point.
            val way = (lamp.foot.x - 60f) / 38f - 0.5f
            assertEquals(way.toDouble(), Math.rint(way.toDouble()), 1e-4)
            // Eastward, keeping right: on the south side, in the parapet's middle.
            assertEquals(506.35f, lamp.foot.z, 1e-3f)
            assertEquals(-1f, lamp.inward.z, 0f)
            assertEquals(1f, lamp.along.x, 0f)
        }
        // Where the deck stands at its level's 9 m: the bed 0.275 m, the parapet 1 m.
        val middle = found.filter { it.foot.x in 200f..800f }
        for (lamp in middle) assertEquals(20f + 9f + 0.275f + 1f, lamp.foot.y, 1e-3f)
        for ((a, b) in found.zipWithNext()) assertEquals(38f, b.foot.x - a.foot.x, 0.01f)
    }

    @Test
    fun onATwoWayRoadTheyStandByTurns() {
        val found = lamps(listOf(viaduct()) + streets)
        assertTrue(found.size > 15)
        for ((a, b) in found.zipWithNext()) {
            assertEquals(38f, b.foot.x - a.foot.x, 0.01f)
            assertTrue((a.foot.z > 500f) != (b.foot.z > 500f))
        }
    }

    @Test
    fun trafficThatKeepsLeftHasThemOnTheLeft() {
        for (region in Bed.StreetRegion.entries) {
            val found = lamps(listOf(viaduct(oneway = true)) + streets, region)
            assertTrue(found.size > 15)
            assertTrue("$region", found.all { (it.foot.z > 500f) == !region.keepsLeft })
        }
    }

    @Test
    fun aRoadDrawnTheOtherWayHasThemOnItsOwnOuterSide() {
        val found = lamps(listOf(ElevatedRoadScenes.road(through.reversed(), 1, oneway = true)) + streets)
        assertTrue(found.size > 15)
        assertTrue(found.all { it.foot.z < 500f && it.along.x == -1f && it.inward.z == 1f })
    }

    @Test
    fun onlyTheMainRoadsElevatedDecksHaveThem() {
        for (kind in Bed.RoadKind.entries) {
            val main = kind == Bed.RoadKind.MOTORWAY || kind == Bed.RoadKind.TRUNK || kind == Bed.RoadKind.PRIMARY
            assertEquals("$kind", main, lamps(listOf(viaduct(kind = kind)) + streets).isNotEmpty())
            assertEquals("$kind link", 0, lamps(listOf(viaduct(kind = kind, link = true)) + streets).size)
        }
        assertEquals("on the ground", 0, lamps(listOf(viaduct(level = 0)) + streets).size)
        assertEquals("over nothing", 0, lamps(listOf(viaduct())).size)
    }

    @Test
    fun aShortOverpassHasNone() {
        val street = ElevatedRoadScenes.road(listOf(500.0 to 20.0, 500.0 to 1_000.0), kind = Bed.RoadKind.MINOR)
        fun over(length: Double) = lamps(listOf(ElevatedRoadScenes.road(listOf(500 - length / 2 to 500.0, 500 + length / 2 to 500.0), 1), street))
        assertEquals(0, over(100.0).size)
        assertEquals(0, over(119.9).size)
        assertTrue(over(120.0).isNotEmpty())
        assertTrue(over(200.0).isNotEmpty())
    }

    @Test
    fun theLengthIsTheWholeDecksNotOneRoadsOfIt() {
        // The map cuts it in pieces of 90 m, each shorter than the least.
        val cuts = (0..10).map { 60.0 + 90 * it }
        val roads = cuts.zipWithNext { a, b -> ElevatedRoadScenes.road(listOf(a to 500.0, b to 500.0), 1, oneway = true) }
        assertTrue(lamps(roads + streets).size > 10)
    }

    @Test
    fun noneStandsOnARampComingDown() {
        val low = viaduct()
        val builder = ElevatedRoadScenes.builder(listOf(low) + streets.take(3))
        val found = Lamps.Builder(builder).lamps(listOf(low))
        assertTrue(found.isNotEmpty())
        var bare = 0
        for (number in 0 until 23) {
            val x = 60 + 38 * (number + 0.5)
            val rise = builder.roadRise(Bed.Point(x, 500.0), Bed.Dir(1.0, 0.0), onDeck = true, requestedLevel = 1).rise
            val stands = found.any { abs(it.foot.x - x) < 0.1 }
            if (rise < 4.8f) {
                assertFalse("$rise m up at $x", stands)
                bare += 1
            } else if (rise > 5.2f) {
                assertTrue("$rise m up at $x", stands)
            }
        }
        assertTrue("the deck comes down past its streets", bare > 3)
    }

    @Test
    fun noneStandsWhereNoParapetDoes() {
        val north = ElevatedRoadScenes.road(listOf(960.0 to 494.0, 60.0 to 494.0), 1, oneway = true)
        val south = ElevatedRoadScenes.road(listOf(60.0 to 506.0, 960.0 to 506.0), 1, oneway = true)
        val pair = lamps(listOf(north, south) + streets)
        assertTrue(pair.size > 30)
        assertTrue("none between the carriageways", pair.all { it.foot.z < 490f || it.foot.z > 510f })
        val link = ElevatedRoadScenes.road(listOf(400.0 to 506.0, 640.0 to 530.0), 1, link = true)
        val joined = lamps(listOf(north, south, link) + streets)
        assertTrue(joined.any { it.foot.x > 640f && it.foot.z > 510f })
        assertFalse("none in the gap the link leaves by", joined.any { it.foot.x in 410f..470f && it.foot.z > 510f })
    }

    @Test
    fun theParapetGoesOnSixMetresEachWay() {
        // A link lies beside the road's south side from x 385 to 609. The lights at 383 and 611 have a parapet
        // there themselves, but none 6 m on (or back): they stand on the north side, as those between do.
        val main = viaduct(oneway = true)
        val roads = listOf(main, ElevatedRoadScenes.road(listOf(385.0 to 510.0, 609.0 to 510.0), 1, link = true)) + streets
        val builder = ElevatedRoadScenes.builder(roads)
        val found = Lamps.Builder(builder).lamps(roads).sortedBy { it.foot.x }
        fun south(x: Double) = found.first { abs(it.foot.x - x) < 0.1 }.foot.z > 500f
        fun open(x: Double): Boolean {
            val top = 20f + builder.roadRise(Bed.Point(x, 500.0), Bed.Dir(1.0, 0.0), onDeck = true, requestedLevel = 1).rise + 0.275f
            return !builder.roadBeside(Bed.Point(x, 508.0), Bed.Point(x, 500.0), top, 1f)
        }
        assertTrue("open at the lights", open(383.0) && open(611.0))
        assertFalse("closed 6 m on", open(389.0) || open(605.0))
        for (x in listOf(383.0, 421.0, 573.0, 611.0)) assertFalse("$x", south(x))
        for (x in listOf(307.0, 345.0, 649.0, 687.0)) assertTrue("$x", south(x))
    }

    @Test
    fun noneReachesIntoTheRoadOverIt() {
        val high = ElevatedRoadScenes.road(listOf(300.0 to 100.0, 300.0 to 900.0), 2)
        val found = lamps(listOf(viaduct(), high) + streets)
        assertFalse(found.any { it.level == 1 && abs(it.foot.x - 300f) < 8f })
        assertTrue(found.any { it.level == 1 && abs(it.foot.x - 300f) > 30f })
        assertTrue(found.any { it.level == 2 })
    }

    @Test
    fun noneReachesIntoATrackOnAViaductOverIt() {
        val under = lamps(listOf(viaduct(oneway = true)) + streets)
        val at = under[under.size / 2].foot.x
        fun track(height: Float, isViaduct: Boolean) = listOf(
            Bed.TrackPiece(a = Bed.Vec3(at, height, 440f), b = Bed.Vec3(at, height, 560f), groundA = 20f, groundB = 20f, isViaduct = isViaduct),
        )
        fun stands(height: Float, isViaduct: Boolean = true): Boolean {
            // The track alone over the lights, the deck as it was laid without it.
            val roads = listOf(viaduct(oneway = true)) + streets
            val laid = ElevatedRoadScenes.builder(roads)
            val builder = Bridge.Builder(
                drawnGround = { _, _ -> 20f }, trackCover = Bed.TrackCover.fromPieces(track(height, isViaduct)), roadBridges = laid.roadBridges,
            )
            return Lamps.Builder(builder).lamps(roads).any { abs(it.foot.x - at) < 0.1f }
        }
        // Its foot 30.275 m up, its top and the room over it 39.375, a girder 1.8 m deep under a bed 0.35 m.
        assertFalse(stands(38f))
        assertFalse(stands(41.5f))
        assertTrue("over its head", stands(41.6f))
        assertTrue("under its deck", stands(29f))
        assertTrue("on the ground", stands(38f, isViaduct = false))
    }

    @Test
    fun noneOnALandmarksOrASuspensionBridge() {
        val roads = listOf(viaduct(oneway = true)) + streets
        val arch = Bridge.ArchBridgeInput(half = 100f, top = 60f, middle = Bed.Vec3(400f, 0f, 500f), pointAt = { Bed.Vec3(400f + it, 0f, 500f) }, covers = { x, _ -> abs(x - 400f) <= 100f })
        val onArch = Lamps.Builder(ElevatedRoadScenes.builder(roads, arches = listOf(arch))).lamps(roads)
        assertTrue(onArch.isNotEmpty())
        assertFalse(onArch.any { abs(it.foot.x - 400f) <= 100f })
        val builder = ElevatedRoadScenes.builder(roads)
        val hung = Lamps.SuspensionStretch(first = Bed.Vec3(400f, 0f, 510f), along = Bed.Vec3(1f, 0f, 0f), from = -100f, to = 250f)
        val onHung = Lamps.Builder(builder, suspension = listOf(hung)).lamps(roads)
        assertTrue(onHung.any { it.foot.x < 300f } && onHung.any { it.foot.x > 650f })
        assertFalse(onHung.any { it.foot.x in 300f..650f })
        // 31 m to its side is another road.
        val aside = Lamps.Builder(builder, suspension = listOf(hung.copy(first = Bed.Vec3(400f, 0f, 531f)))).lamps(roads)
        assertEquals(Lamps.Builder(builder).lamps(roads).size, aside.size)
    }

    // endregion

    // region Two too near each other

    @Test
    fun noTwoCrowdWhereTheMapCutsAViaduct() {
        val cuts = listOf(60.0, 200.0, 290.0, 415.0, 560.0, 602.0, 750.0, 960.0)
        val roads = cuts.zipWithNext { a, b -> ElevatedRoadScenes.road(listOf(a to 500.0, b to 500.0), 1, oneway = true) }
        val found = lamps(roads + streets)
        assertTrue(found.size > 12)
        for ((a, b) in found.zipWithNext()) {
            assertTrue(b.foot.x - a.foot.x >= Lamps.APART.toFloat())
            assertTrue(b.foot.x - a.foot.x < 100f)
        }
        // However the roads are given.
        val whole = ElevatedRoadScenes.builder(roads + streets)
        val turned = Lamps.Builder(whole).lamps((roads + streets).reversed()).sortedBy { it.foot.x }
        assertEquals(found.map { it.place }, turned.map { it.place })
    }

    @Test
    fun ofTwoTooNearTheFurtherSouthEastGoesWhateverTheOrder() {
        val found = lamps(listOf(viaduct(oneway = true)) + streets)
        fun moved(by: Float) = found.map {
            it.copy(foot = it.foot + Bed.Vec3(by, 0f, 0f), place = Lamps.Place(it.place.x + (2 * by).toInt(), it.place.z))
        }
        val both = found + moved(1f)
        assertEquals(found.map { it.place }.toSet(), Lamps.spaced(both).map { it.place }.toSet())
        assertEquals(found.map { it.place }.toSet(), Lamps.spaced(both.reversed()).map { it.place }.toSet())
        // 23.5 m is too near, 24 is not; another level or the other parapet is another's.
        val one = listOf(found[5])
        assertEquals(1, Lamps.spaced(one + moved(23.5f)[5]).size)
        assertEquals(2, Lamps.spaced(one + moved(24f)[5]).size)
        assertEquals(2, Lamps.spaced(one + moved(1f)[5].copy(level = 2)).size)
        assertEquals(2, Lamps.spaced(one + found[5].let { it.copy(foot = it.foot + it.inward * 12.7f, inward = it.inward * -1f) }).size)
        assertEquals(emptyList<Lamps.Lamp>(), Lamps.spaced(emptyList()))
    }

    // endregion

    // region Their light

    @Test
    fun theirLightIsTheRegions() {
        // The five places iOS's test asks for: Taipei, Fukuoka, Osaka, Hong Kong, Rovaniemi.
        for ((region, main) in listOf(
            Bed.StreetRegion.TAIWAN to LampLight.WARM_LED, Bed.StreetRegion.JAPAN to LampLight.COOL_LED, Bed.StreetRegion.JAPAN to LampLight.COOL_LED,
            Bed.StreetRegion.HONG_KONG to LampLight.WARM_LED, Bed.StreetRegion.FINLAND to LampLight.WARM_LED,
        )) {
            for (lamp in lamps(listOf(viaduct(oneway = true)) + streets, region)) {
                assertTrue(lamp.light == main || lamp.light == LampLight.SODIUM && region != Bed.StreetRegion.FINLAND)
                assertEquals(Lamps.lampLight(region, Bed.RoadKind.MOTORWAY, lamp.place), lamp.light)
            }
            // Over the map, a stretch of 128 m at a time.
            fun share(kind: Bed.RoadKind): Double {
                var sodium = 0
                for (x in 0 until 100) for (z in 0 until 100) if (Lamps.lampLight(region, kind, Lamps.Place(x * 256, z * 256)) == LampLight.SODIUM) sodium += 1
                return sodium / 10_000.0
            }
            for (kind in listOf(Bed.RoadKind.MOTORWAY, Bed.RoadKind.TRUNK, Bed.RoadKind.PRIMARY)) {
                val wanted = when {
                    region == Bed.StreetRegion.FINLAND -> 0.0
                    region == Bed.StreetRegion.JAPAN && kind == Bed.RoadKind.PRIMARY -> 0.04
                    else -> 0.10
                }
                assertEquals("$region $kind", wanted, share(kind), if (wanted == 0.0) 0.0 else 0.012)
            }
        }
    }

    @Test
    fun theirLightStaysOnTheDeckAndIsSeenFromAbove() {
        for (oneway in listOf(true, false)) {
            val found = lamps(listOf(viaduct(oneway = oneway)) + streets)
            for (lamp in found) {
                assertEquals(10, lamp.ring.size)
                val deck = lamp.foot.y - 1f
                for (p in lamp.ring + lamp.pool) {
                    assertTrue(p.x.isFinite() && p.y.isFinite() && p.z.isFinite())
                    assertTrue(abs(p.z - 500f) <= 6.5f - 0.3f + 0.001f)
                    assertEquals(deck + 0.4f, p.y, 9 * 0.05f + 0.02f)
                }
                for (i in lamp.ring.indices) {
                    val a = lamp.ring[i]
                    val b = lamp.ring[(i + 1) % lamp.ring.size]
                    assertTrue((a.x - lamp.pool.x) * (b.z - lamp.pool.z) - (a.z - lamp.pool.z) * (b.x - lamp.pool.x) >= -0.001f)
                }
            }
            for ((lamp, pool) in found.zip(Lamps.pools(found))) {
                assertEquals(36f, pool.size, 0f)
                assertEquals(0.55f, pool.strength, 0f)
                assertEquals(lamp.light.colour, pool.colour)
                assertEquals(10, pool.ring.size)
            }
        }
    }

    // endregion

    // region What is drawn

    @Test
    fun theModelStandsOnItsFootAndReachesTwoMetresOverTheRoad() {
        val found = lamps(listOf(viaduct(oneway = true)) + streets)
        val lamp = found[8]
        val mesh = Bed.Mesh().also { Lamps.addParapetLamp(it, lamp) }
        assertTrue(mesh.indices.size / 3 <= 50)
        assertTrue(mesh.vertices.all { v -> listOf(v.x, v.y, v.z, v.nx, v.ny, v.nz).all { it.isFinite() } })
        assertEquals(lamp.foot.y, mesh.vertices.minOf { it.y }, 1e-4f)
        val lit = mesh.vertices.filter { it.layer == Lamps.VERTEX_GLOWING }
        assertTrue(lit.isNotEmpty() && lit.all { it.color == lamp.light.head })
        // Its lit head 8.6 m over the road, less its own depth, its middle 2 m in from the mast.
        assertEquals(lamp.foot.y - 1f + 8.6f, lit.maxOf { it.y }, 1e-3f)
        assertEquals(lamp.foot.z - 2f, (lit.minOf { it.z } + lit.maxOf { it.z }) / 2f, 1e-3f)
        // Its underside faces down, and every other face away from the light's own middle.
        assertTrue(lit.any { it.ny < -0.99f })
        // Every face is wound as its normal looks.
        for (at in mesh.indices.indices step 3) {
            val (a, b, c) = (0..2).map { mesh.vertices[mesh.indices[at + it].toInt()] }
            val normal = checkNotNull((b.position - a.position).cross(c.position - a.position).normalized)
            assertTrue(normal.dot(Bed.Vec3(a.nx, a.ny, a.nz)) > 0.99f)
        }
        val meshes = Lamps.meshes(found)
        assertEquals(found.map { (it.foot.x / 512f).toInt() }.toSet(), meshes.keys.map { it.column }.toSet())
        assertEquals(found.size * mesh.vertices.size, meshes.values.sumOf { it.vertices.size })
    }

    // endregion

    // region Edges

    @Test
    fun nothingMakesNothing() {
        assertEquals(0, lamps(emptyList()).size)
        assertEquals(0, lamps(streets).size)
        assertEquals(0, lamps(listOf(ElevatedRoadScenes.road(emptyList(), 1), ElevatedRoadScenes.road(listOf(5.0 to 5.0), 1))).size)
        assertEquals(0, lamps(listOf(ElevatedRoadScenes.road(listOf(500.0 to 500.0, 500.0 to 500.0), 1)) + streets).size)
        assertTrue(Lamps.meshes(emptyList()).isEmpty() && Lamps.pools(emptyList()).isEmpty())
    }

    @Test
    fun aLightStandsInOneTileAlone() {
        // The road runs on past its tile on both sides; each tile draws its own.
        fun tile(from: Double, to: Double) = ElevatedRoadScenes.road(through, 1, oneway = true, bounds = Bed.Bounds(from, 0.0, to, 1_024.0))
        val whole = lamps(listOf(viaduct(oneway = true)) + streets)
        val builder = ElevatedRoadScenes.builder(listOf(viaduct(oneway = true)) + streets)
        val west = Lamps.Builder(builder).lamps(listOf(tile(0.0, 512.0)))
        val east = Lamps.Builder(builder).lamps(listOf(tile(512.0, 1_024.0)))
        assertTrue(west.isNotEmpty() && east.isNotEmpty())
        assertEquals(whole.map { it.place }, (west + east).map { it.place })
        assertNotNull(west.lastOrNull())
    }

    @Test
    fun aLightsPlaceIsTheMapsNotTheScenes() {
        val roads = listOf(viaduct(oneway = true)) + streets
        val at = Lamps.Builder(ElevatedRoadScenes.builder(roads, originX = 6_400_000.0, originY = -640_000.0)).lamps(roads)
        val plain = Lamps.Builder(ElevatedRoadScenes.builder(roads)).lamps(roads)
        assertEquals(plain.map { Lamps.Place(it.place.x + 200_000, it.place.z - 20_000) }, at.map { it.place })
    }

    // endregion
}
