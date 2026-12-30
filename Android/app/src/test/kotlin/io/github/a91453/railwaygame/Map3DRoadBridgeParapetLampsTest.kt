package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed
import io.github.a91453.railwaygame.Map3DRoadBridgeBuilderEngine as Bridge
import io.github.a91453.railwaygame.Map3DRoadParapetLampsEngine as Lamps

/**
 * Decision 2447: [Bridge.Builder.bridgeDecks] ends as Swift's `bridgeDecks(of:frame:)` does, with the lights on
 * the decks' parapets (`addRoadParapetLamps(_:)`). It used to give the decks alone.
 */
class Map3DRoadBridgeParapetLampsTest {
    private val streets = ElevatedRoadScenes.streets

    private fun viaduct(level: Int = 1, kind: Bed.RoadKind = Bed.RoadKind.MOTORWAY, link: Boolean = false, oneway: Boolean = false, z: Double = 500.0) =
        ElevatedRoadScenes.road(listOf(60.0 to z, 960.0 to z), level, kind, link, oneway)

    private fun map(roads: List<Bed.Road>) = Bed.BaseMapInput(
        roads = roads,
        groundRoads = roads.filter { it.bridgeLevel == 0 }.map { Bed.GroundRoad(it.kind, it.points, it.isRamp) },
        bridges = roads.filter { it.bridgeLevel > 0 }.map { Bed.BridgeInput(it.kind, it.bridgeLevel, it.points, it.isRamp) },
    )

    private fun builder(region: Bed.StreetRegion = Bed.StreetRegion.TAIWAN, bridges: List<Bridge.SuspensionBridgeInput> = emptyList()) =
        Bridge.Builder(drawnGround = { _, _ -> ElevatedRoadScenes.GROUND }, streetsRegion = region, suspensionBridges = { bridges })

    private fun lights(vararg roads: Bed.Road) = builder().bridgeDecks(map(roads.toList() + streets)).parapetLights

    /** As Swift's own: the call stands at the end, after the decks are the scene's. */
    @Test
    fun swiftLaysThemWhenTheDecksAreDone() {
        val source = ElevatedRoadScenes.swift("Map3DRoadBridgeBuilder.swift").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertTrue(source.contains("spreadRamps(into:&result)joinSideStreets(into:&result)state.roadBridges=resultaddRoadParapetLamps(map.roads)returnresult}"))
    }

    /** Every deck of an expressway or a main road has its lights, each by the rules: one a span, over its pier, from side to side. */
    @Test
    fun aRaisedRoadAlwaysHasItsLights() {
        for (kind in Bed.RoadKind.entries) {
            for (level in 1..5) {
                for (oneway in listOf(true, false)) {
                    val name = "$kind $level $oneway"
                    val road = viaduct(level, kind, oneway = oneway)
                    val builder = builder()
                    val laid = builder.bridgeDecks(map(listOf(road) + streets))
                    val lights = laid.parapetLights
                    if (kind != Bed.RoadKind.MOTORWAY && kind != Bed.RoadKind.TRUNK && kind != Bed.RoadKind.PRIMARY) {
                        assertSame(name, Bridge.ParapetLights.NONE, lights)
                        continue
                    }
                    val edge = kind.width(ramp = false) / 2f + kind.sidewalk() - 0.15f
                    // One in the middle of each 38 m, where its deck stands 5 m or more over the ground.
                    val spots = (0 until 24).filter { number ->
                        val span = (number + 0.5) * 38.0
                        listOf(-1, 1).all { builder.roadRise(Bed.Point(60.0 + span + 3 * it, 500.0), Bed.Dir(1.0, 0.0), onDeck = true, requestedLevel = level).rise > Lamps.LOWEST + 0.2f }
                    }
                    assertTrue(name, spots.size > 15)
                    val found = lights.lamps.associateBy { Bed.SwiftMath.roundHalfAwayLong((it.foot.x - 60.0) / 38.0 - 0.5).toInt() }
                    assertEquals(name, lights.lamps.size, found.size)
                    for (number in spots) {
                        val lamp = checkNotNull(found[number]) { "$name: no light on span $number" }
                        assertEquals(name, 60f + (number + 0.5f) * 38f, lamp.foot.x, 0.001f)
                        // The road runs east: its right is south, z up. Traffic keeps right; a two-way road's lights change sides.
                        val side = if (oneway || number % 2 == 0) 1f else -1f
                        assertEquals(name, 500f + side * edge, lamp.foot.z, 0.001f)
                        assertEquals(name, -side, lamp.inward.z, 1e-6f)
                        val rise = builder.roadRise(Bed.Point(lamp.foot.x.toDouble(), 500.0), Bed.Dir(1.0, 0.0), onDeck = true, requestedLevel = level).rise
                        assertEquals(name, ElevatedRoadScenes.GROUND + kind.lift() + rise + Bed.ElevatedLook.ROAD_BRIDGE.parapet, lamp.foot.y, 0.05f)
                        assertEquals(name, level, lamp.level)
                    }
                    // A pool each, on the deck and not on the ground under it.
                    assertEquals(name, lights.lamps.size, lights.pools.size)
                    for ((lamp, pool) in lights.lamps.zip(lights.pools)) {
                        assertEquals(name, lamp.pool, Bed.Vec3(pool.centre.x, pool.centre.y, pool.centre.z))
                        assertTrue(name, abs(pool.centre.y - lamp.foot.y) < 1.5f && pool.centre.y > ElevatedRoadScenes.GROUND + Lamps.LOWEST)
                        assertEquals(name, lamp.ring.size, pool.ring.size)
                    }
                }
            }
        }
    }

    @Test
    fun theyAreTheEnginesOwn() {
        val roads = listOf(viaduct(), viaduct(2, Bed.RoadKind.TRUNK, z = 800.0)) + streets
        for (region in Bed.StreetRegion.entries) {
            val builder = builder(region)
            val laid = builder.bridgeDecks(map(roads))
            assertSame("the decks are the scene's", laid, builder.roadBridges)
            val lamps = Lamps.Builder(builder, region).lamps(roads)
            assertTrue(lamps.size > 30)
            assertEquals("$region", lamps, laid.parapetLights.lamps)
            assertEquals(Lamps.pools(lamps), laid.parapetLights.pools)
            val meshes = Lamps.meshes(lamps)
            assertEquals(meshes.keys.toList(), laid.parapetLights.meshes.keys.toList())
            for ((key, mesh) in meshes) {
                val drawn = laid.parapetLights.meshes.getValue(key)
                assertEquals(mesh.vertices, drawn.vertices)
                assertEquals(mesh.indices, drawn.indices)
                assertTrue(drawn.vertices.any { it.layer == Lamps.VERTEX_GLOWING })
            }
        }
    }

    @Test
    fun noDeckNoLights() {
        for (roads in listOf(emptyList(), streets)) assertSame(Bridge.ParapetLights.NONE, builder().bridgeDecks(map(roads)).parapetLights)
        assertSame("a link road's", Bridge.ParapetLights.NONE, lights(viaduct(link = true)))
        assertSame("under 120 m", Bridge.ParapetLights.NONE, lights(ElevatedRoadScenes.road(listOf(450.0 to 500.0, 560.0 to 500.0), 1)))
        // Laid anew, a builder keeps none of what it laid before.
        val builder = builder()
        assertTrue(builder.bridgeDecks(map(listOf(viaduct()) + streets)).parapetLights.lamps.isNotEmpty())
        assertSame(Bridge.ParapetLights.NONE, builder.bridgeDecks(map(streets)).parapetLights)
    }

    /** From one anchorage to the other a suspension bridge's own lights stand, not these. */
    @Test
    fun noneBetweenASuspensionBridgesAnchorages() {
        val roads = listOf(viaduct()) + streets
        val stretch = Lamps.SuspensionStretch(first = Bed.Vec3(400f, 0f, 500f), along = Bed.Vec3(1f, 0f, 0f), from = -100f, to = 250f)
        val bridge = Bridge.SuspensionBridgeInput(roadClearance = null, span = 150f, hungLower = 0f, hungUpper = 150f, pointAt = { s, a -> Bed.Vec3(400f + s, 0f, 500f + a) }, stretch = stretch)
        val hung = builder(bridges = listOf(bridge)).bridgeDecks(map(roads)).parapetLights.lamps
        val plain = builder().bridgeDecks(map(roads)).parapetLights.lamps
        assertEquals(plain.filter { it.foot.x < 300f || it.foot.x > 650f }.map { it.foot }, hung.map { it.foot })
        assertTrue(hung.size < plain.size)
    }

    /** A plain full of bridges: 36,000 stretches on 3,600 bridges, each deck as if it were alone. */
    @Test
    fun aPlainOfBridgesIsLaidWhole() {
        val side = 60
        val roads = ArrayList<Bed.Road>()
        for (row in 0 until side) for (column in 0 until side) {
            val x = column * 400.0
            val z = row * 256.0
            val everywhere = Bed.Bounds(-1e6, -1e6, 1e6, 1e6)
            roads += ElevatedRoadScenes.road((0..10).map { x + it * 20 to z }, 1, bounds = everywhere)
            roads += ElevatedRoadScenes.road(listOf(x + 100 to z - 60, x + 100 to z + 60), kind = Bed.RoadKind.MINOR, bounds = everywhere)
        }
        val builder = builder()
        val laid = builder.bridgeDecks(map(roads))
        assertEquals(side * side, laid.pieces.size)
        assertEquals(36_000, laid.pieces.sumOf { it.points.size - 1 })
        val each = laid.parapetLights.lamps.groupBy { (it.foot.x / 400f).toInt() to ((it.foot.z + 128f) / 256f).toInt() }
        assertEquals(side * side, each.size)
        val first = each.getValue(0 to 0)
        assertTrue(first.isNotEmpty())
        for ((at, lamps) in each) {
            assertEquals("$at", first.size, lamps.size)
            for ((lamp, wanted) in lamps.zip(first)) {
                assertEquals("$at", wanted.foot.x + at.first * 400f, lamp.foot.x, 0.01f)
                assertEquals("$at", wanted.foot.y, lamp.foot.y, 0.001f)
                assertEquals("$at", wanted.foot.z + at.second * 256f, lamp.foot.z, 0.01f)
            }
        }
        assertEquals(laid.parapetLights.lamps.size, laid.parapetLights.pools.size)
    }

    /**
     * Decision 2458: Swift 6.4.4 cross-language bit-exact golden sweep of `bridgeDecks(of:frame:)`
     * calling `addRoadParapetLamps(_:)` across flat + sloped terrain × all four street regions
     * (Taiwan, Hong Kong, Finland, Japan), viaduct track clearance, parallel link road, upper-level
     * crossing, segmented viaduct cuts, short overpass (< 120 m), and secondary road exclusion:
     * 85,076 lines of IEEE-754 decimal bit patterns (`lamps`, `meshes`, and `pools` chunk counts),
     * UTF-8 + LF SHA-256.
     */
    @Test
    fun swiftGoldenSweepBridgeDecksParapetLights() {
        fun fBits(v: Float): UInt = v.toRawBits().toUInt()
        fun sha256(text: String): String = MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }
        fun makeDrawnGround(height: (col: Int, row: Int) -> Int): (Float, Float) -> Float {
            val side = 17
            val heights = IntArray(side * side) { idx -> height(idx % side, idx / side) }
            fun corner(row: Int, col: Int): Float = heights[row.coerceIn(0, side - 1) * side + col.coerceIn(0, side - 1)].toFloat()
            return { x, z ->
                val cell = Bed.LAND_CELL_LENGTH
                val wx = x.toDouble() * Bed.METRE
                val wy = z.toDouble() * Bed.METRE
                val col = Bed.SwiftMath.floorInt(wx / cell)
                val row = Bed.SwiftMath.floorInt(wy / cell)
                val fx = (wx / cell - col.toDouble()).toFloat()
                val fy = (wy / cell - row.toDouble()).toFloat()
                val a = corner(row, col)
                val b = corner(row + 1, col)
                val c = corner(row + 1, col + 1)
                val d = corner(row, col + 1)
                if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
            }
        }

        val regions = listOf(
            "tw" to Bed.StreetRegion.TAIWAN,
            "hk" to Bed.StreetRegion.HONG_KONG,
            "fi" to Bed.StreetRegion.FINLAND,
            "jp" to Bed.StreetRegion.JAPAN,
        )
        val grounds = listOf(
            "flat" to { _: Int, _: Int -> 20 },
            "slope" to { col: Int, _: Int -> 20 + col },
        )
        val roads = streets + listOf(
            ElevatedRoadScenes.road(listOf(60.0 to 260.0, 960.0 to 260.0), level = 1, kind = Bed.RoadKind.MOTORWAY, oneway = true),
            ElevatedRoadScenes.road(listOf(60.0 to 420.0, 480.0 to 420.0, 940.0 to 520.0), level = 2, kind = Bed.RoadKind.TRUNK, oneway = false),
            ElevatedRoadScenes.road(listOf(60.0 to 680.0, 960.0 to 680.0), level = 1, kind = Bed.RoadKind.PRIMARY, oneway = true),
            ElevatedRoadScenes.road(listOf(380.0 to 690.0, 620.0 to 690.0), level = 1, kind = Bed.RoadKind.PRIMARY, link = true, oneway = false),
            ElevatedRoadScenes.road(listOf(300.0 to 100.0, 300.0 to 900.0), level = 2, kind = Bed.RoadKind.MOTORWAY, oneway = false),
            ElevatedRoadScenes.road(listOf(60.0 to 820.0, 415.0 to 820.0), level = 1, kind = Bed.RoadKind.TRUNK, oneway = true),
            ElevatedRoadScenes.road(listOf(415.0 to 820.0, 960.0 to 820.0), level = 1, kind = Bed.RoadKind.TRUNK, oneway = true),
            ElevatedRoadScenes.road(listOf(700.0 to 140.0, 800.0 to 140.0), level = 1, kind = Bed.RoadKind.MOTORWAY, oneway = true),
            ElevatedRoadScenes.road(listOf(60.0 to 920.0, 960.0 to 920.0), level = 1, kind = Bed.RoadKind.SECONDARY, oneway = true),
        )

        val lines = ArrayList<String>(86_000)
        for ((gTag, gFn) in grounds) {
            val drawnGround = makeDrawnGround(gFn)
            val trackPieces = (0 until 8).map { k ->
                val z0 = (200 + k * 16).toFloat()
                val z1 = (200 + (k + 1) * 16).toFloat()
                Bed.TrackPiece(
                    a = Bed.Vec3(500f, 38f, z0),
                    b = Bed.Vec3(500f, 38f, z1),
                    groundA = drawnGround(500f, z0),
                    groundB = drawnGround(500f, z1),
                    opensBefore = k == 0,
                    opensAfter = k == 7,
                    isTunnel = false,
                    isViaduct = true,
                    girderDepth = 1.8f,
                    isEmbedded = false,
                )
            }
            val trackCover = Bed.TrackCover.fromPieces(trackPieces)
            for ((rTag, region) in regions) {
                val builder = Bridge.Builder(
                    originX = 0.0,
                    originY = 0.0,
                    drawnGround = drawnGround,
                    trackCover = trackCover,
                    streetsRegion = region,
                )
                val laid = builder.bridgeDecks(map(roads))
                val lights = laid.parapetLights
                val poolsByChunk = lights.pools.groupBy { Bed.ChunkKey(it.key.column, it.key.row) }
                assertEquals("$gTag $rTag pool count", lights.lamps.size, lights.pools.size)
                for ((lamp, pool) in lights.lamps.zip(lights.pools)) {
                    assertEquals(4f * Map3DRealGroundEngine.LAMP_POOL_RADIUS, pool.size, 0f)
                    assertEquals(Map3DRealGroundEngine.LAMP_POOL_STRENGTH, pool.strength, 0f)
                    assertEquals(lamp.light.colour, pool.colour)
                    assertEquals(lamp.pool, Bed.Vec3(pool.centre.x, pool.centre.y, pool.centre.z))
                    assertEquals(lamp.ring.map { Map3DFollowEngine.Point(it.x, it.y, it.z) }, pool.ring)
                }
                lines.add("PL|META $gTag $rTag ${lights.lamps.size} ${lights.meshes.size} ${poolsByChunk.size}")
                for ((i, lamp) in lights.lamps.withIndex()) {
                    val ringStr = lamp.ring.joinToString(",") { "${fBits(it.x)}:${fBits(it.y)}:${fBits(it.z)}" }
                    lines.add(
                        "PL|L $gTag $rTag $i ${fBits(lamp.foot.x)} ${fBits(lamp.foot.y)} ${fBits(lamp.foot.z)} " +
                            "${fBits(lamp.along.x)} ${fBits(lamp.along.z)} ${fBits(lamp.inward.x)} ${fBits(lamp.inward.z)} " +
                            "${fBits(lamp.pool.x)} ${fBits(lamp.pool.y)} ${fBits(lamp.pool.z)} $ringStr " +
                            "${lamp.light.colour} ${lamp.light.head} ${lamp.level} ${lamp.place.x} ${lamp.place.z}",
                    )
                }
                for (key in lights.meshes.keys.sorted()) {
                    val mesh = lights.meshes.getValue(key)
                    lines.add("PL|M $gTag $rTag ${key.column} ${key.row} ${mesh.vertices.size} ${mesh.indices.size}")
                    for (v in mesh.vertices) {
                        lines.add(
                            "PL|V ${fBits(v.x)} ${fBits(v.y)} ${fBits(v.z)} ${fBits(v.nx)} ${fBits(v.ny)} ${fBits(v.nz)} " +
                                "${v.color} ${fBits(v.u)} ${fBits(v.v)} ${fBits(v.layer)}",
                        )
                    }
                    lines.add("PL|I ${mesh.indices.joinToString(",")}")
                }
                for (key in poolsByChunk.keys.sorted()) {
                    val chunkPools = poolsByChunk.getValue(key)
                    val vCount = chunkPools.sumOf { 1 + it.ring.size }
                    val iCount = chunkPools.sumOf { it.ring.size * 3 }
                    lines.add("PL|S $gTag $rTag ${key.column} ${key.row} $vCount $iCount")
                }
            }
        }
        assertEquals("ParapetLights sweep lines", 85_076, lines.size)
        val payload = lines.joinToString("\n") + "\n"
        assertEquals("32f9d857abd91295b330f669fc3128c101d8e89070b5c9581ce38246f926e1d6", sha256(payload))
    }
}
