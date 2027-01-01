package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DFarGroundEngine as Far
import io.github.a91453.railwaygame.Map3DRoadBedEngine as Bed

/** Decision 2362: [Map3DFarGroundEngine] against `Map3DFarGround.swift` and `Map3DFarDetail.swift` (decision 2348). */
class Map3DFarGroundEngineTest {
    private val home = Bed.ChunkKey(0, 0)
    private val along = Bed.Vec3(1f, 0f, 0f)

    /** An opening from ([west], [north]) to ([east], [south]), metres, its floor [floor] high. */
    private fun opening(west: Double, north: Double, east: Double, south: Double, floor: Float) = Bed.Trenches.TrenchPiece(
        listOf(Bed.Point(west, north), Bed.Point(east, north), Bed.Point(east, south), Bed.Point(west, south)), floor, along,
    )

    private fun terraces(vararg openings: Bed.Trenches.TrenchPiece) = Far.Cuts(terraces = Bed.Trenches.fromCutouts(openings.toList()))

    private fun builder(
        cuts: Far.Cuts = Far.Cuts(),
        triangles: Int = 128,
        tints: Far.GroundTints = Far.GroundTints(),
        originX: Double = 0.0,
        originY: Double = 0.0,
        ground: (Int, Int) -> Float = { _, _ -> 20f },
    ) = Far.Builder(
        originX, originY, rows = -40..40, columns = -40..40,
        indexCounts = (-2..2).flatMap { row -> (-2..2).map { Bed.ChunkKey(it, row) to triangles * 3 } }.toMap(),
        cuts = cuts, tints = tints, groundCorner = ground,
    )

    private fun hills(row: Int, column: Int): Float = 40f + 3.7f * column - 2.3f * row + ((row * 7 + column * 13) % 11)

    /** A road's bed and a cutting across four chunks, a stair and a terrace, each under [hills]. */
    private fun cutHills(): Far.Cuts {
        fun section(x: Float, z: Float, bed: Float, across: Bed.Vec3) = Bed.Trenches.Section(Bed.Vec3(x, bed, z), across, 2.9f, 2.9f, 6f, 6f)
        val south = Bed.Vec3(0f, 0f, 1f)
        val east = Bed.Vec3(-1f, 0f, 0f)
        val track = (0..60).map { section(-480f + 16f * it, 21f + it, 20f + it * 0.6f, south) }
        val bed = (0..60).map { section(37f, -480f + 16f * it, 30f - it * 0.3f, east) }
        return Far.Cuts(
            track = Bed.Trenches.fromRuns(listOf(track), listOf(false to false)),
            roadBed = Bed.Trenches.fromRuns(emptyList(), emptyList(), listOf(bed)),
            stationExits = Bed.Trenches.fromCutouts(listOf(opening(200.0, 300.0, 206.0, 312.0, 10f))),
            terraces = Bed.Trenches.fromCutouts(listOf(opening(-20.0, -20.0, 25.0, 30.0, 33f)), listOf(31f)),
        )
    }

    // region The Swift sources

    @Test
    fun swiftSourceIsTheOnePorted() {
        assertEquals(
            "Map3DFarGround.swift changed: port the change, then these",
            "a6e0bd37feedbf19e451af7ce544a2bdb5ac36ca8d5a9fb6fe6d680c271a1d5c" to "0c2423e870eafd8bbe8297eb13840e85e1cdcd2aba8798a5adabb841187fe1df",
            ElevatedRoadScenes.hashes("Map3DFarGround.swift"),
        )
        val ground = ElevatedRoadScenes.swift("Map3DFarGround.swift")
        assertEquals(ElevatedRoadScenes.constant(ground, "farGroundClearance").toFloat(), Far.CLEARANCE, 0f)
        assertEquals(ElevatedRoadScenes.constant(ground, "farGroundSkirt").toFloat(), Far.SKIRT, 0f)
        val detail = ElevatedRoadScenes.swift("Map3DFarDetail.swift")
        assertEquals(ElevatedRoadScenes.constant(detail, "ranks").toInt(), Far.RANKS)
        assertEquals(ElevatedRoadScenes.constant(detail, "from").toFloat(), Far.FROM, 0f)
        assertEquals(ElevatedRoadScenes.constant(detail, "slope").toFloat(), Far.SLOPE, 0f)
        assertEquals(ElevatedRoadScenes.constant(detail, "atFrom").toFloat(), Far.AT_FROM, 0f)
        assertEquals(ElevatedRoadScenes.constant(detail, "most").toFloat(), Far.MOST, 0f)
        assertEquals(ElevatedRoadScenes.constant(detail, "first").toInt(), Far.FIRST)
        assertEquals(ElevatedRoadScenes.constant(detail, "margin").toFloat(), Far.MARGIN, 0f)
        val bare = detail.replace(Regex("\\s+"), "")
        assertTrue(bare.contains("{from+(sizes[rank]-atFrom)/slope}"))
        assertTrue(bare.contains("end(of:level-1)/margin>=Map3DCamera.leanGoneFrom}??always"))
        assertTrue(bare.contains("distance>from?min(most,atFrom+(distance-from)*slope):0"))
        assertTrue(bare.contains("guarddistance>fromelse{return0}letsize=smallest(distance:distance)returnmax(first,sizes.firstIndex{$0*1.000_01>=size}??always)"))
        assertTrue(bare.contains("guarddistance>fromelse{return0}returnmax(first,min(max(was,level(distance:distance/margin)),level(distance:distance*margin)))"))
        assertTrue(bare.contains("size*1.414_213_5"))
        assertEquals(ElevatedRoadScenes.constant(ElevatedRoadScenes.swift("Map3DCamera.swift"), "leanGoneFrom").toFloat(), Map3DFollowEngine.Camera.LEAN_GONE_FROM, 0f)
    }

    @Test
    fun theGroundsColoursAreSwifts() {
        val palette = ElevatedRoadScenes.swift("Map3DKit/Map3DPalette.swift")
        fun colour(name: String) = Bed.Color.rgb(checkNotNull(Regex("""static let $name = Map3DColor\.rgb\(0x(\w+)\)""").find(palette)).groupValues[1].toUInt(16))
        fun cover(name: String) = Bed.Color.rgb(checkNotNull(Regex("""case \.$name: rgb\(0x(\w+)\)""").find(palette)).groupValues[1].toUInt(16))
        val wanted = mapOf(
            Far.GroundKind.PLAIN to colour("ground"), Far.GroundKind.YARD to colour("yard"), Far.GroundKind.PAVED to colour("paved"),
            Far.GroundKind.FOREST to colour("forestFloor"), Far.GroundKind.FIELD to colour("farm"), Far.GroundKind.MEADOW to cover("grass"),
            Far.GroundKind.BARE_GROUND to colour("paved"), Far.GroundKind.MARSH to cover("wetland"),
        )
        for (kind in Far.GroundKind.entries) assertEquals("$kind", wanted[kind], kind.colour)
        // Four alike are themselves; half and half is the mean, rounded.
        for (kind in Far.GroundKind.entries) assertEquals(kind.colour, Far.mixed(List(4) { kind }))
        assertEquals(Bed.Color.rgb(0xE0EBE8u), Far.mixed(listOf(Far.GroundKind.PLAIN, Far.GroundKind.PLAIN, Far.GroundKind.FOREST, Far.GroundKind.FOREST)))
        assertEquals(Far.GroundKind.PLAIN.colour, Far.mixed(emptyList()))
        // A corner's colour is of the four squares round it.
        val tints = Far.GroundTints(mapOf(Bed.ChunkKey(column = 3, row = 5) to Far.GroundKind.FOREST))
        val one = Far.mixed(listOf(Far.GroundKind.PLAIN, Far.GroundKind.PLAIN, Far.GroundKind.PLAIN, Far.GroundKind.FOREST))
        for (row in 4..7) for (column in 2..5) {
            assertEquals("$row $column", if (row in 5..6 && column in 3..4) one else Far.GroundKind.PLAIN.colour, tints.corner(row, column))
        }
    }

    // endregion

    // region The mesh

    @Test
    fun aChunkIsItsSquaresAndAStripUnderItsEdge() {
        val mesh = checkNotNull(builder(cutHills(), triangles = 2_300, ground = ::hills).mesh(home))
        assertEquals(192 * 3, mesh.indices.size)
        assertEquals(81 + 2 * 32, mesh.vertices.size)
        val top = mesh.vertices.take(81)
        assertEquals((0..8).map { it * 64f }, top.map { it.x }.distinct().sorted())
        assertEquals((0..8).map { it * 64f }, top.map { it.z }.distinct().sorted())
        assertTrue(mesh.vertices.all { v -> listOf(v.x, v.y, v.z, v.nx, v.ny, v.nz).all { it.isFinite() } && v.layer == -1f })
        for (triangle in 0 until 192) {
            val (a, b, c) = (0..2).map { mesh.vertices[mesh.indices[triangle * 3 + it].toInt()] }
            // From above, x east and z south.
            val up = (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z)
            if (triangle < 128) assertEquals("faces up", 64f * 64f, up, 0f) else assertTrue("the strip faces up", up > 0f)
            if (triangle < 128) assertTrue(mesh.indices.subList(triangle * 3, triangle * 3 + 3).all { it < 81u })
        }
        // The strip: 8 m under the edge and 8 m to each side of it.
        for (vertex in mesh.vertices.drop(81)) {
            val near = top.single { abs(it.x - vertex.x) <= 8.01f && abs(it.z - vertex.z) <= 8.01f }
            assertEquals(8f, near.y - vertex.y, 1e-4f)
            assertTrue(near.x == 0f || near.x == 512f || near.z == 0f || near.z == 512f)
            assertEquals(near.color, vertex.color)
        }
        assertEquals(-8f, mesh.vertices.minOf { it.x }, 0f)
        assertEquals(520f, mesh.vertices.maxOf { it.z }, 0f)
    }

    @Test
    fun itsCornersAreTheGroundsWhereNothingIsCut() {
        val tints = Far.GroundTints(mapOf(Bed.ChunkKey(2, 2) to Far.GroundKind.FOREST))
        val built = builder(triangles = 193, tints = tints, ground = ::hills)
        val mesh = checkNotNull(built.mesh(home))
        for ((index, vertex) in mesh.vertices.take(81).withIndex()) {
            val row = index / 9
            val column = index % 9
            assertEquals(hills(row, column).toRawBits(), vertex.y.toRawBits())
            assertEquals(tints.corner(row, column), vertex.color)
            val normal = built.cornerNormal(row, column)
            assertEquals(normal, Bed.Vec3(vertex.nx, vertex.ny, vertex.nz))
            assertEquals(1f, normal.length, 1e-6f)
        }
        // Ground rising to the east is lit from the west, and to the south from the north.
        val slope = builder(ground = { row, column -> 6.4f * column + 12.8f * row }).cornerNormal(3, 3)
        assertEquals(-0.1f, slope.x / slope.y, 1e-6f)
        assertEquals(-0.2f, slope.z / slope.y, 1e-6f)
    }

    @Test
    fun aCutPutsTheCornersRoundItThirtyCentimetresUnderItsFloor() {
        // In the south-west triangle of square (3, 2) alone, its floor 5 m down.
        val built = builder(terraces(opening(2 * 64 + 5.0, 3 * 64 + 40.0, 2 * 64 + 15.0, 3 * 64 + 50.0, 15f)))
        assertEquals(20f - 15f + 0.3f, built.drop(3, 2).southWest, 0f)
        assertEquals(0f, built.drop(3, 2).northEast, 0f)
        val lowered = setOf(3 to 2, 4 to 2, 4 to 3)
        for (row in 0..8) for (column in 0..8) {
            assertEquals("$row $column", if (row to column in lowered) 14.7f else 20f, built.corner(row, column), 1e-5f)
        }
        // In the north-east one: the corners it has.
        val other = builder(terraces(opening(2 * 64 + 40.0, 3 * 64 + 5.0, 2 * 64 + 50.0, 3 * 64 + 15.0, 15f)))
        for (row in 0..8) for (column in 0..8) {
            assertEquals("$row $column", if (row to column in setOf(3 to 2, 3 to 3, 4 to 3)) 14.7f else 20f, other.corner(row, column), 1e-5f)
        }
        // The few triangles more a cut makes do not matter: one lowered corner is enough.
        assertNotNull(built.mesh(home))
        // A floor over the ground leaves it be.
        assertEquals(20f, builder(terraces(opening(133.0, 232.0, 143.0, 242.0, 21f))).corner(3, 2), 0f)
    }

    @Test
    fun theDeepestCutCountsAndTheLowestThingDrawnInIt() {
        val shallow = opening(133.0, 232.0, 143.0, 242.0, 18f)
        val deep = opening(134.0, 233.0, 136.0, 235.0, 11f)
        assertEquals(10.7f, builder(terraces(shallow, deep)).corner(3, 2), 1e-5f)
        assertEquals(10.7f, builder(Far.Cuts(roadGrade = Bed.Trenches.fromCutouts(listOf(deep)), stationExits = Bed.Trenches.fromCutouts(listOf(shallow)))).corner(3, 2), 1e-5f)
        // A terrace whose bed is lower than its floor (`lowFloors`).
        val terrace = Bed.Trenches.fromCutouts(listOf(shallow), listOf(12.5f))
        assertEquals(12.2f, builder(Far.Cuts(terraces = terrace)).corner(3, 2), 1e-5f)
    }

    @Test
    fun aFloorIsReadAlongItNotAtItsMiddle() {
        fun section(x: Float, bed: Float) = Bed.Trenches.Section(Bed.Vec3(x, bed, 32f), Bed.Vec3(0f, 0f, 1f), 2.9f, 2.9f, 4f, 4f)
        val run = listOf(section(0f, 18f), section(64f, 10f))
        val trenches = Bed.Trenches.fromRuns(listOf(run), listOf(false to false))
        assertEquals(1, trenches.floors.size)
        assertEquals(18f - 0.65f, trenches.floors[0].height(0f, 32f), 1e-5f)
        assertEquals(14f - 0.65f, trenches.floors[0].height(32f, 99f), 1e-5f)
        assertEquals("level past its end", 10f - 0.65f, trenches.floors[0].height(500f, 32f), 1e-5f)
        // The square's east side is over its deepest place.
        assertEquals(10f - 0.65f - 0.3f, builder(Far.Cuts(track = trenches)).corner(1, 1), 1e-4f)
    }

    @Test
    fun aTunnelsBankIsNoCutButARoadsBedIs() {
        val run = listOf(0f, 64f).map { Bed.Trenches.Section(Bed.Vec3(it, 10f, 32f), Bed.Vec3(0f, 0f, 1f), 2.9f, 2.9f, 4f, 4f) }
        // Both are kept as bores; only the track's are under a bank.
        val bores = Bed.Trenches.fromRuns(emptyList(), emptyList(), listOf(run))
        assertEquals(0..0, bores.borePieces)
        assertNull(builder(Far.Cuts(track = bores)).mesh(home))
        assertNotNull(builder(Far.Cuts(roadBed = bores)).mesh(home))
        // The track's own open cuttings beside a bore still count.
        val open = Bed.Trenches.fromRuns(listOf(run), listOf(false to false), listOf(run))
        assertEquals(1..1, open.borePieces)
        assertEquals(2, open.floors.size)
        assertNotNull(builder(Far.Cuts(track = open)).mesh(home))
    }

    @Test
    fun itPassesUnderEveryFloor() {
        val cuts = cutHills()
        val mesh = checkNotNull(builder(cuts, triangles = 2_300, ground = ::hills).mesh(home))
        fun height(x: Double, z: Double): Float {
            val column = minOf((x / 64).toInt(), 7)
            val row = minOf((z / 64).toInt(), 7)
            val fx = (x / 64 - column).toFloat()
            val fy = (z / 64 - row).toFloat()
            fun y(r: Int, c: Int) = mesh.vertices[r * 9 + c].y
            val a = y(row, column)
            val b = y(row + 1, column)
            val c = y(row + 1, column + 1)
            val d = y(row, column + 1)
            return if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
        }
        var checked = 0
        for (trenches in listOf(cuts.track, cuts.roadBed, cuts.stationExits, cuts.terraces)) {
            for ((piece, floor) in trenches.pieces.zip(trenches.floors)) {
                val middle = Bed.Point(piece.ring.sumOf { it.x } / piece.ring.size, piece.ring.sumOf { it.z } / piece.ring.size)
                for (corner in piece.ring) for (share in listOf(0.0, 0.3, 0.7, 1.0)) {
                    val p = Bed.Point(middle.x + (corner.x - middle.x) * share, middle.z + (corner.z - middle.z) * share)
                    if (p.x < 0 || p.x > 512 || p.z < 0 || p.z > 512) continue
                    checked += 1
                    val under = floor.height(p.x.toFloat(), p.z.toFloat()) - height(p.x, p.z)
                    assertTrue("$under m under the floor at $p", under >= 0.3f - 1e-3f)
                }
            }
        }
        assertTrue(checked > 500)
    }

    @Test
    fun neighboursBuiltApartMeetBitForBit() {
        val tints = Far.GroundTints((-9..9).associate { Bed.ChunkKey(it, (it * 5) % 7) to Far.GroundKind.entries[abs(it) % 8] })
        for ((originX, originY) in listOf(0.0 to 0.0, 123_456.7 to -98_765.4)) {
            val edges = LinkedHashMap<Pair<Int, Int>, MutableList<Bed.Vertex>>()
            for (column in -1..0) for (row in -1..0) {
                // Each by a builder of its own, as a chunk streamed in is.
                val mesh = checkNotNull(builder(cutHills(), 2_300, tints, originX, originY, ::hills).mesh(Bed.ChunkKey(column, row)))
                assertEquals(192 * 3, mesh.indices.size)
                val top = mesh.vertices.take(81)
                for ((index, vertex) in top.withIndex()) {
                    if (index / 9 in listOf(0, 8) || index % 9 in listOf(0, 8)) edges.getOrPut(vertex.x.toRawBits() to vertex.z.toRawBits()) { mutableListOf() }.add(vertex)
                }
            }
            val shared = edges.values.filter { it.size > 1 }
            assertEquals("two lines of 17 points, crossing", 33, shared.size)
            assertTrue(shared.any { meeting -> meeting[0].y != hillsAt(meeting[0], originX, originY) })
            for (meeting in shared) for (vertex in meeting) {
                assertEquals(meeting[0].y.toRawBits(), vertex.y.toRawBits())
                assertEquals(meeting[0], vertex)
            }
        }
    }

    private fun hillsAt(vertex: Bed.Vertex, originX: Double, originY: Double): Float =
        hills(Math.rint((vertex.z * 64.0 + originY) / 4_096).toInt(), Math.rint((vertex.x * 64.0 + originX) / 4_096).toInt())

    @Test
    fun groundThatIsSimpleAlreadyIsLeftAsItIs() {
        assertNull("not cut", builder().mesh(home))
        assertNull("no more triangles than the simple ground", builder(triangles = 192).mesh(home))
        assertNotNull("one more", builder(triangles = 193).mesh(home))
        assertNull("no such chunk", builder(triangles = 2_300).mesh(Bed.ChunkKey(9, 9)))
        assertNull("nothing laid in it", builder(triangles = 0, cuts = cutHills()).mesh(home))
        val counts = mapOf(home to 6_900)
        assertNull("a made-up map", Far.Builder(rows = null, columns = null, indexCounts = counts) { _, _ -> 20f }.mesh(home))
        assertNull("laid elsewhere", Far.Builder(rows = 20..30, columns = 20..30, indexCounts = counts) { _, _ -> 20f }.mesh(home))
        // At the map's edge, the squares there are.
        val edge = checkNotNull(Far.Builder(rows = 0..2, columns = 0..0, indexCounts = counts) { _, _ -> 20f }.mesh(home))
        assertEquals(3 * 2 + 2 * 2 * (1 + 3), edge.indices.size / 3)
        assertEquals(2 * 4 + 2 * 8, edge.vertices.size)
    }

    // endregion

    // region The distance

    @Test
    fun noCameraNearerThan2400MetresDrawsTheGroundSimple() {
        assertEquals(3, Far.GROUND_SWAP_LEVEL)
        assertEquals(2, Far.level(2_450f))
        assertEquals("level 2 is held nearer than 2,400 m", 2, Far.level(2_380f, was = 2))
        assertEquals(Far.FIRST, Far.level(2_001f))
        for (was in 0 until Far.RANKS) assertEquals(0, Far.level(2_000f, was))
        assertEquals(0, Far.level(1_000f))
        assertEquals("from the farthest, things from 32 m", 10, Far.level(Float.MAX_VALUE))
        var level = 0
        var out: Int? = null
        var back: Int? = null
        for (distance in 1_000..12_000) {
            level = Far.level(distance.toFloat(), level)
            if (level >= Far.GROUND_SWAP_LEVEL && out == null) out = distance
        }
        assertEquals(10, level)
        for (distance in 12_000 downTo 1_000) {
            level = Far.level(distance.toFloat(), level)
            if (level < Far.GROUND_SWAP_LEVEL && back == null) back = distance
            if (distance < 2_400) assertTrue("$distance m", level < Far.GROUND_SWAP_LEVEL)
        }
        assertEquals(2_560.0, checkNotNull(out).toDouble(), 2.0)
        assertEquals(2_414.0, checkNotNull(back).toDouble(), 2.0)
        assertFalse("the two are apart", out == back)
    }

    @Test
    fun aCameraNearerKeepsTheGroundOfTheChunksFarOff() {
        val far = Far.drawn(level = 3, distance = 2_400f, base = 300, ground = 240, simple = 60)
        assertEquals(Far.Counts(300, 240, 60), far)
        assertEquals(240 until 300, far.baseRange)
        assertEquals(40, far.baseTriangles)
        for (asCut in listOf(
            Far.drawn(3, 2_399f, 300, 240, 60), Far.drawn(2, 2_500f, 300, 240, 60), Far.drawn(9, 12_000f, 300, 240, 0),
        )) {
            assertEquals(Far.Counts(300), asCut)
            assertEquals(0 until 300, asCut.baseRange)
            assertEquals(100, asCut.baseTriangles)
        }
    }

    // endregion
}
