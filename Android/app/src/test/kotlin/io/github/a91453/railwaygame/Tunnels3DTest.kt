package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.hypot

/** Decision 2403: the tunnels GameCoreC tells, the bore drawn in them, and the camera kept inside it. */
class Tunnels3DTest {
    /** East from [x0] to [x1] at [z] and [y], a point every 12 m. */
    private fun line(x0: Float, x1: Float, z: Float = 0f, y: Float = 10f): List<Point> {
        val steps = ((x1 - x0) / 12f).toInt()
        return List(steps + 1) { Point(x0 + (x1 - x0) * it / steps, y, z) }
    }

    private fun numbers(vararg runs: Pair<Int, List<Point>>): FloatArray =
        runs.flatMap { (opens, points) -> listOf(points.size.toFloat(), opens.toFloat()) + points.flatMap { listOf(it.x, it.y, it.z) } }.toFloatArray()

    private class Corner(val p: Point, val normal: Point, val colour: Int, val surface: Int, val beat: Int, val along: Float)

    private fun corners(mesh: PackedMesh3D): List<List<Corner>> {
        val data = mesh.vertices.duplicate().order(ByteOrder.nativeOrder())
        fun short(at: Int) = data.getShort(at) / 32767f
        return List(mesh.vertexCount) { index ->
            val at = index * 36
            val x = short(at + 12)
            val y = short(at + 14)
            val z = short(at + 16)
            val w = short(at + 18)
            val packed = data.getInt(at + 20)
            Corner(
                Point(data.getFloat(at), data.getFloat(at + 4), data.getFloat(at + 8)),
                // The quaternion turning (0, 0, 1).
                Point(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)),
                (packed and 0xFF shl 16) or (packed and 0xFF00) or (packed shr 16 and 0xFF),
                data.get(at + 32).toInt(), data.get(at + 34).toInt(), data.getFloat(at + 24),
            )
        }.chunked(4)
    }

    private fun swift(name: String, module: String = "GamePresentation"): String =
        StringsAndWiringTestSources.repositoryFile("Sources/$module/$name").readText()

    @Test
    fun readsWhatGameCoreTells() {
        val tunnels = Tunnels3D.of(numbers(1 to line(0f, 120f), 2 to line(200f, 320f, z = 4f), 0 to line(400f, 520f)))!!
        assertEquals(3, tunnels.runs.size)
        assertEquals(listOf(Point(0f, 10f, 0f), Point(320f, 10f, 4f)), tunnels.openings)
        assertTrue(tunnels.isInTunnel(Point(60f, 10.4f, 1f)))
        // On the track beside it, over it, and past its mouth.
        assertFalse(tunnels.isInTunnel(Point(60f, 10f, 4f)))
        assertFalse(tunnels.isInTunnel(Point(60f, 18f, 0f)))
        assertFalse(tunnels.isInTunnel(Point(-4f, 10f, 0f)))
    }

    @Test
    fun nothingAndNumbersThatDoNotAddUpAreNoTunnels() {
        assertNull(Tunnels3D.of(null))
        assertNull(Tunnels3D.of(FloatArray(0)))
        assertNull(Tunnels3D.of(floatArrayOf(3f, 0f, 1f, 2f, 3f)))
        assertNull(Tunnels3D.of(floatArrayOf(1f, 0f, 1f, 2f, 3f)))
        assertNull(Tunnels3D.of(numbers(0 to line(0f, 24f)) + floatArrayOf(2f)))
        assertNull(Tunnels3D.of(numbers(0 to line(0f, 24f, y = Float.NaN))))
    }

    @Test
    fun theWorldsOpeningsAreReadThreeNumbersEach() {
        assertEquals(listOf(Point(1f, 2f, 3f), Point(-4f, 5f, -6f)), Tunnels3D.openings(floatArrayOf(1f, 2f, 3f, -4f, 5f, -6f)))
        assertEquals(emptyList<Point>(), Tunnels3D.openings(FloatArray(0)))
        for (bad in listOf(null, floatArrayOf(1f, 2f), floatArrayOf(1f, Float.NaN, 3f))) assertNull(Tunnels3D.openings(bad))
        val runs = numbers(1 to line(0f, 120f))
        // The whole world's, not only those of the land that is drawn.
        assertEquals(listOf(Point(0f, 10f, 0f), Point(9_000f, 4f, 7f)), Tunnels3D.of(runs, floatArrayOf(0f, 10f, 0f, 9_000f, 4f, 7f))!!.openings)
        assertEquals(emptyList<Point>(), Tunnels3D.of(runs, FloatArray(0))!!.openings)
        // Those that cannot be read: the drawn land's own.
        assertEquals(listOf(Point(0f, 10f, 0f)), Tunnels3D.of(runs, floatArrayOf(1f))!!.openings)
        assertNull(Tunnels3D.of(FloatArray(0), floatArrayOf(1f, 2f, 3f)))
    }

    @Test
    fun theBoreBehindThePortalInSightIsTheNearest() {
        val tunnels = Tunnels3D.of(numbers(3 to line(0f, 600f)))!!
        assertEquals(Point(0f, 10f, 0f), tunnels.openingInSight(-200.0, 50.0))
        assertEquals(Point(600f, 10f, 0f), tunnels.openingInSight(400.0, 0.0))
        assertNull(tunnels.openingInSight(-Tunnels3D.SIGHT - 1, 0.0))
        assertNull(Tunnels3D.of(numbers(0 to line(0f, 600f)))!!.openingInSight(0.0, 0.0))
    }

    @Test
    fun theBoreIsSeenFromInsideAndAsBigAsOnIOS() {
        val mesh = Tunnels3D.of(numbers(3 to line(0f, 240f)))!!.boreAround(Point(120f, 10f, 0f))!!
        assertEquals(-Tunnels3D.HALF_WIDTH, mesh.minZ, 1e-4f)
        assertEquals(Tunnels3D.HALF_WIDTH, mesh.maxZ, 1e-4f)
        assertEquals(10f - Tunnels3D.FLOOR, mesh.minY, 1e-4f)
        assertEquals(10f + Tunnels3D.CROWN, mesh.maxY, 1e-4f)
        val order = mesh.indices.duplicate().order(ByteOrder.nativeOrder()).asIntBuffer()
        val all = corners(mesh).flatten()
        for (triangle in 0 until mesh.indexCount / 3) {
            val (a, b, c) = List(3) { all[order.get(triangle * 3 + it)] }
            assertTrue((b.p - a.p).cross(c.p - a.p).dot(a.normal) > 0f)
        }
        val lining = corners(mesh).filter { it[0].colour == Tunnels3D.WALL || it[0].colour == Tunnels3D.LINING }
        assertTrue(lining.size >= 20 * 8)
        for (face in lining) {
            val middle = face.map { it.p }.reduce(Point::plus) * 0.25f
            // Toward the middle of the bore: with the winding above, that side is drawn.
            assertTrue((Point(middle.x, 12.4f, 0f) - middle).dot(face[0].normal) > 0f)
            assertEquals(3, face[0].beat)
            assertEquals(face[0].p.x, face[0].along, 0.01f)
        }
        // One every 12 m, on the two walls in turn, as iOS sets them.
        assertEquals(20, corners(mesh).count { it[0].surface == Map3DShaderContract.SURF_GLOWING } / 5)
        assertTrue(mesh.indices.duplicate().order(ByteOrder.nativeOrder()).asIntBuffer().let { b -> (0 until mesh.indexCount).all { b.get(it) in 0 until mesh.vertexCount } })
    }

    @Test
    fun tracksSideBySideShareABore() {
        val tunnels = Tunnels3D.of(numbers(3 to line(0f, 240f), 3 to line(0f, 240f, z = 4f)))!!
        val faces = corners(tunnels.boreAround(Point(120f, 10f, 0f))!!)
        // No wall stands between them, where the other train runs.
        val between = faces.filter { it[0].colour == Tunnels3D.WALL }.flatten().filter { it.p.z > -1f && it.p.z < 5f }
        assertTrue(between.isEmpty())
        // The roof and the floor meet halfway.
        assertTrue(faces.flatten().any { it.colour == Tunnels3D.LINING && abs(it.p.z - 2f) < 1e-3f })
        // Farther apart than two bores and their covers, each has its own.
        val apart = corners(Tunnels3D.of(numbers(3 to line(0f, 240f), 3 to line(0f, 240f, z = 9f)))!!.boreAround(Point(120f, 10f, 0f))!!)
        assertTrue(apart.flatten().any { it.colour == Tunnels3D.WALL && abs(it.p.z - 3.2f) < 1e-3f })
    }

    @Test
    fun aBoreStopsWhereItIsNoLongerNearAndIsClosedThere() {
        val tunnels = Tunnels3D.of(numbers(3 to line(-3_000f, 3_000f)))!!
        val mesh = tunnels.boreAround(Point(0f, 10f, 0f))!!
        assertTrue(mesh.maxX in Tunnels3D.REACH..Tunnels3D.REACH + 13f)
        val closed = corners(mesh).filter { face -> abs(face[0].normal.x) > 0.99f && face[0].surface == 14 }
        assertEquals(2, closed.size)
        assertTrue(closed.all { it[0].p.x * it[0].normal.x < 0f })
        // Both of its ends come out into the open: neither is closed.
        val short = corners(Tunnels3D.of(numbers(3 to line(0f, 120f)))!!.boreAround(Point(60f, 10f, 0f))!!)
        assertTrue(short.none { face -> abs(face[0].normal.x) > 0.99f && face[0].surface == 14 })
        assertNull(tunnels.boreAround(Point(0f, 10f, 900f)))
    }

    @Test
    fun aCitysWorthOfTunnelsStaysWithinItsVertices() {
        val runs = (0 until 200).map { 0 to line(-3_000f, 3_000f, z = it * 4f - 400f) }.toTypedArray()
        val mesh = Tunnels3D.of(numbers(*runs))!!.boreAround(Point(0f, 10f, 0f))!!
        // The last track added may pass the mark, by itself alone.
        assertTrue(mesh.vertexCount < Tunnels3D.MOST_VERTICES + 8_000)
    }

    @Test
    fun theNumbersAreIOSs() {
        // Decision 2461: the sizes both platforms' Swift reads, and the bore's own.
        val bore = swift("Map3DTunnelLayout.swift", "Map3DTrackLayout") + swift("Map3DTunnels.swift")
        fun number(name: String) = Regex("""static let $name: Float = ([\d.]+)""").findAll(bore).single().groupValues[1].toFloat()
        assertEquals(number("boreHalfWidth"), Tunnels3D.HALF_WIDTH, 0f)
        assertEquals(number("boreSpring"), Tunnels3D.SPRING, 0f)
        assertEquals(number("boreCrown"), Tunnels3D.CROWN, 0f)
        assertEquals(number("boreSlope"), Tunnels3D.SLOPE, 0f)
        assertEquals(number("boreFloor"), Tunnels3D.FLOOR, 0f)
        assertEquals(number("stackedCrown"), Tunnels3D.STACKED_CROWN, 0f)
        assertEquals(number("stackedFloor"), Tunnels3D.STACKED_FLOOR, 0f)
        assertEquals(number("closeStack"), Tunnels3D.CLOSE_STACK, 0f)
        assertEquals(number("coverThickness"), Tunnels3D.COVER, 0f)
        assertEquals(number("lampSpacing"), Tunnels3D.LAMP_SPACING, 0f)
        assertEquals(number("lampHeight"), Tunnels3D.LAMP_HEIGHT, 0f)
        val palette = swift("Map3DKit/Map3DPalette.swift")
        fun colour(name: String) = Regex("""static let $name = Map3DColor.rgb\(0x([0-9A-F]{6})\)""").find(palette)!!.groupValues[1].toInt(16)
        assertEquals(colour("tunnelWall"), Tunnels3D.WALL)
        assertEquals(colour("tunnelLining"), Tunnels3D.LINING)
        assertEquals(colour("tunnelLamp"), Tunnels3D.LAMP)
    }

    // The camera

    /** Follows a train running east at [speed] for [seconds] from x [from], as the 3D view's frames do. */
    private class Drive(val tunnels: Tunnels3D?) {
        val guard = FollowTunnelGuard3D().also { it.tunnels = tunnels }
        val ride = RailLevelRide()
        val eyes = ArrayList<Pair<Double, SpeedSense3D.Eye>>()

        fun open(yawDeg: Double, pitchDeg: Double, distance: Double): SpeedSense3D.Eye {
            val across = distance * kotlin.math.cos(Math.toRadians(pitchDeg))
            return SpeedSense3D.Eye(
                ride.x - across * kotlin.math.sin(Math.toRadians(yawDeg)), ride.y + distance * kotlin.math.sin(Math.toRadians(pitchDeg)),
                ride.z + across * kotlin.math.cos(Math.toRadians(yawDeg)), ride.x, ride.y, ride.z,
            )
        }

        fun frame(id: Long, x: Double, isNewTick: Boolean, speed: Float, isGuarded: Boolean = true, pitchDeg: Double = 27.0, distance: Double = 160.0): SpeedSense3D.Eye {
            ride.advance(id, x, 10.0, 0.0, 0.0, isNewTick, FRAME)
            val open = open(YAW, pitchDeg, distance)
            return guard.step(id, ride, speed, 60.0, open, distance, YAW, pitchDeg, FRAME, isGuarded).also { eyes += ride.x to it }
        }

        fun run(from: Double, seconds: Double, speed: Float) {
            for (frame in 0 until (seconds / FRAME).toInt()) {
                val tick = frame / 6
                frame(7, from + tick * 0.1 * speed, frame % 6 == 0, speed)
            }
        }

        companion object {
            const val FRAME = 1f / 60f
            const val YAW = 60.0
        }
    }

    private fun inBore(eye: SpeedSense3D.Eye) = abs(eye.z) < Tunnels3D.HALF_WIDTH && eye.y > 10.0 && eye.y < 10.0 + Tunnels3D.CROWN

    @Test
    fun theEyeIsInTheBoreAllTheWayAndMovesWithoutACut() {
        val drive = Drive(Tunnels3D.of(numbers(3 to line(0f, 600f))))
        drive.run(from = -300.0, seconds = 60.0, speed = 20f)
        for ((nose, eye) in drive.eyes) {
            // From the train's nose at the mouth until its eye, 8 to 12 m behind, is out again.
            if (nose in 1.0..600.0) assertTrue("at $nose: $eye", inBore(eye))
            if (nose < -60.0 || nose > 700.0) assertEquals(160.0, hypot(hypot(eye.x - nose, eye.y - 10.0), eye.z), 0.5)
        }
        // At 60 frames a second no step is longer than the draw-in's: the whole way in 0.45 s, and the train's own.
        val longest = drive.eyes.zipWithNext { (_, a), (_, b) -> hypot(hypot(a.x - b.x, a.y - b.y), a.z - b.z) }.max()
        assertTrue("$longest m", longest < 160.0 / (0.45 * 60) + 2.0)
    }

    @Test
    fun theEyeMovesInAndOutOverASecondsPartAndALongFrameIsNoCut() {
        val drive = Drive(Tunnels3D.of(numbers(3 to line(0f, 600f))))
        assertNull(drive.guard.share)
        val shares = ArrayList<Float>()
        for (frame in 0 until 45 * 60) {
            drive.frame(7, -200.0 + (frame / 6) * 2.0, frame % 6 == 0, 20f)
            shares += drive.guard.share!!
        }
        val most = Drive.FRAME / Map3DFollowEngine.ENCLOSURE_SECONDS
        assertTrue(shares.zipWithNext { a, b -> abs(b - a) }.max() <= most + 1e-5f)
        assertEquals(0f, shares.first(), 0f)
        assertEquals(1f, shares.max(), 0f)
        assertEquals(0f, shares.last(), 0f)
        // A frame that took a second counts as a tenth of one.
        val guard = FollowTunnelGuard3D().also { it.tunnels = drive.tunnels }
        val ride = RailLevelRide()
        fun step(x: Double, elapsed: Float) {
            ride.advance(7, x, 10.0, 0.0, 0.0, true, elapsed)
            guard.step(7, ride, 20f, 60.0, drive.open(Drive.YAW, 27.0, 160.0), 160.0, Drive.YAW, 27.0, elapsed, isGuarded = true)
        }
        step(-300.0, Drive.FRAME)
        step(300.0, 1f)
        assertEquals(0.1f / Map3DFollowEngine.ENCLOSURE_SECONDS, guard.share!!, 1e-5f)
    }

    @Test
    fun aTrainLetGoOrChangedStartsAnew() {
        val drive = Drive(Tunnels3D.of(numbers(0 to line(0f, 600f))))
        drive.frame(7, 300.0, true, 20f)
        assertEquals(1f, drive.guard.share!!, 0f)
        drive.guard.reset()
        assertNull(drive.guard.share)
        assertFalse(drive.guard.isInside)
        drive.frame(7, 300.0, true, 20f)
        // The rail-level view lets it go too, and the orbit is there at once after it.
        drive.frame(7, 300.0, true, 20f, isGuarded = false)
        assertNull(drive.guard.share)
        drive.frame(7, 300.0, true, 20f)
        assertEquals(1f, drive.guard.share!!, 0f)
        drive.frame(8, -400.0, true, 20f)
        assertEquals(0f, drive.guard.share!!, 0f)
    }

    @Test
    fun theOpenCameraIsNeverTheOneDrawnIn() {
        // The eye drawn in is given back, never kept: out of the tunnel it is the open one itself.
        val drive = Drive(Tunnels3D.of(numbers(3 to line(0f, 300f))))
        drive.run(from = -100.0, seconds = 40.0, speed = 20f)
        assertTrue(drive.eyes.any { inBore(it.second) })
        val open = drive.open(Drive.YAW, 27.0, 160.0)
        assertSame(open, drive.guard.step(7, drive.ride, 20f, 60.0, open, 160.0, Drive.YAW, 27.0, Drive.FRAME, isGuarded = true))
    }

    @Test
    fun tunnelsWithNoOpeningsAreGuardedInsideOnly() {
        val drive = Drive(Tunnels3D.of(numbers(0 to line(0f, 600f)), FloatArray(0)))
        // Up to 20 m before it: beside an opening the eye would be on its way in by now.
        drive.run(from = -100.0, seconds = 4.0, speed = 20f)
        assertEquals(0f, drive.guard.wanted, 0f)
        assertEquals(0f, drive.guard.share!!, 0f)
        assertTrue(inBore(drive.frame(8, 300.0, true, 20f)))
    }

    @Test
    fun onACurveTheEyeStaysInTheBore() {
        // Round 300 m to the right and to the left, a point every 12 m as GameCoreC tells them.
        for (side in listOf(1.0, -1.0)) {
            val radius = 300.0
            fun x(metres: Double) = radius * kotlin.math.sin(metres / radius)
            fun z(metres: Double) = side * radius * (1 - kotlin.math.cos(metres / radius))
            val drive = Drive(Tunnels3D.of(numbers(0 to List(61) { Point(x(it * 12.0).toFloat(), 10f, z(it * 12.0).toFloat()) })))
            for (frame in 0 until 25 * 60) {
                val metres = 60 + (frame / 6) * 2.0
                drive.ride.advance(7, x(metres), 10.0, z(metres), side * metres / radius, frame % 6 == 0, Drive.FRAME)
                val open = drive.open(Drive.YAW, 27.0, 160.0)
                val eye = drive.guard.step(7, drive.ride, 20f, 60.0, open, 160.0, Drive.YAW, 27.0, Drive.FRAME, isGuarded = true)
                // Before the turn is known the eye stands on the straight line behind the nose, still between the walls.
                val off = abs(hypot(eye.x, eye.z - side * radius) - radius)
                assertTrue("$off m off at $metres m", off < Tunnels3D.HALF_WIDTH - 1)
                assertTrue(eye.y > 10.0 && eye.y < 10.0 + Tunnels3D.CROWN)
            }
        }
    }

    @Test
    fun theCameraInTheOpenIsLeftAsItIs() {
        for (tunnels in listOf(null, Tunnels3D.of(numbers(3 to line(2_000f, 2_600f))))) {
            val drive = Drive(tunnels)
            drive.ride.advance(7, 0.0, 10.0, 0.0, 0.0, true, 0f)
            val open = drive.open(30.0, 27.0, 300.0)
            assertSame(open, drive.guard.step(7, drive.ride, 20f, Double.NaN, open, 300.0, 30.0, 27.0, 0.016f, isGuarded = true))
            assertFalse(drive.guard.isInside)
            assertEquals(0f, drive.guard.wanted, 0f)
        }
    }

    @Test
    fun aTrainFollowedInsideIsSeenInsideAtOnce() {
        val drive = Drive(Tunnels3D.of(numbers(0 to line(0f, 600f))))
        assertTrue(inBore(drive.frame(7, 300.0, true, 20f)))
        // Another train, out in the open: at once there too.
        assertEquals(160.0, drive.frame(8, -400.0, true, 20f).let { hypot(hypot(it.x + 400.0, it.y - 10.0), it.z) }, 0.1)
        assertFalse(drive.guard.isInside)
    }

    @Test
    fun seenFromHighOverTheMapTheCameraStays() {
        val drive = Drive(Tunnels3D.of(numbers(0 to line(0f, 600f))))
        val eye = drive.frame(7, 300.0, true, 20f, pitchDeg = 60.0, distance = 900.0)
        assertEquals(900.0, hypot(hypot(eye.x - 300.0, eye.y - 10.0), eye.z), 0.5)
    }

    @Test
    fun fromTheRailsItOnlyAsksForTheBore() {
        val drive = Drive(Tunnels3D.of(numbers(0 to line(0f, 600f))))
        drive.frame(7, 300.0, true, 20f, isGuarded = false)
        assertFalse(drive.guard.isInside)
        assertEquals(1f, drive.guard.wanted, 0f)
        drive.guard.reset()
        assertEquals(0f, drive.guard.wanted, 0f)
    }

    @Test
    fun theBoreIsMadeAnewOnlyAsTheTrainRunsOn() {
        val tunnels = Tunnels3D.of(numbers(0 to line(0f, 600f)))!!
        val keeper = FollowTunnelGuard3D.BoreKeeper()
        assertTrue(keeper.needs(tunnels, 0.0, 0.0))
        assertFalse(keeper.needs(tunnels, 100.0, 0.0))
        assertTrue(keeper.needs(tunnels, 170.0, 0.0))
        assertTrue(keeper.needs(Tunnels3D.of(numbers(0 to line(0f, 600f)))!!, 170.0, 0.0))
        // The end of the last one stays farther off than a lamp is seen down a bore.
        assertTrue(Tunnels3D.REACH - FollowTunnelGuard3D.REMAKE_METRES > 300)
    }

    @Test
    fun theMapReadsTheTunnelsAndGuardsTheCamera() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("tunnelGuard.tunnels = data.tunnels" in map)
        assertTrue("SpeedSense3D.sensed(railLevelEye ?: guarded, speedSense.motion, ride.yaw)" in map)
        assertNotNull(Regex("""placeConsistFromPoses\(tm, consist, poses, isInBore\)""").find(map))
        assertTrue(
            "Tunnels3D.of(GameCoreNative.tunnels3D(world, req.centerX, req.centerZ, req.radius), GameCoreNative.tunnelOpenings(world))" in
                StringsAndWiringTestSources.source("GameSession.kt"),
        )
        // Decision 2461: the rail-level view and the photo mode are not guarded; with no train followed the guard is let go.
        assertTrue("isGuarded = railLevelEye == null && !photoOn" in map)
        assertTrue("tunnelGuard.reset()" in map)
        // A bore made for another place is not stood where the camera is now.
        assertTrue("made.tunnels === tunnels && made.center === boreCenter" in map)
        // Nor is one far away taken for the one round the camera, which is then made at once.
        assertTrue("if (tunnelGuard.isInside && !isRound) {" in map)
    }
}
