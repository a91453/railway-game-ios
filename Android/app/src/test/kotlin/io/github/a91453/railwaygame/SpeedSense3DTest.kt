package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1970: how fast a followed train feels, against iOS decision 1966's numbers. */
class SpeedSense3DTest {
    private fun kmh(value: Float) = value / 3.6f
    private val hsr = SpeedSense3D.REFERENCE_TOP_SPEED
    private val landscape = 2400 to 1080
    private val portrait = 1080 to 2400

    private fun railLens(speedKmh: Float, maxSpeed: Float?, screen: Pair<Int, Int>, reduceMotion: Boolean = false) =
        SpeedSense3D.lens(SpeedSense3D.RAIL_LEVEL_LENS, kmh(speedKmh), maxSpeed, screen.first, screen.second, reduceMotion)

    /** [seconds] of a train running at [speed] (by the second), 60 frames a second; every frame's motion. */
    private fun ride(
        state: SpeedSense3DState,
        seconds: Float,
        maxSpeed: Float? = null,
        clock: Float = 1f,
        railLevel: Boolean = true,
        reduceMotion: Boolean = false,
        curvature: (Float) -> Float? = { 0f },
        speed: (Float) -> Float,
    ): List<SpeedSense3D.Motion> = (0 until (seconds * 60).toInt()).map { frame ->
        val now = frame / 60f
        state.advance(1L, speed(now), maxSpeed, curvature(now), 1f / 60, clock, railLevel, reduceMotion)
    }

    // region How fast it feels

    @Test
    fun aLocalAtItsNinetyIsBrisk_aHighSpeedTrainAtNinetyHasHardlyBegun() {
        val from = SpeedSense3D.LENS_START_SPEED
        val local = SpeedSense3D.blended(kmh(90f), kmh(110f), from)
        val fast = SpeedSense3D.blended(kmh(90f), hsr, from)
        // Decision 1966, section 1: 0.36 and 0.16.
        assertEquals(0.363f, local, 0.002f)
        assertEquals(0.16f, fast, 0.002f)
        assertEquals(1f, SpeedSense3D.blended(kmh(300f), hsr, from), 1e-4f)
        assertEquals(1f, SpeedSense3D.ABSOLUTE_SHARE + SpeedSense3D.RELATIVE_SHARE, 1e-6f)
        // At its own top speed a local still feels slower than a high-speed train at its own.
        assertTrue(SpeedSense3D.blended(kmh(110f), kmh(110f), from) < 0.6f)
    }

    @Test
    fun aTopSpeedNotKnown_is130() {
        assertEquals(36.11f, SpeedSense3D.DEFAULT_TOP_SPEED, 0.01f)
        assertEquals(83.33f, SpeedSense3D.REFERENCE_TOP_SPEED, 0.01f)
        val from = SpeedSense3D.LENS_START_SPEED
        for (unknown in listOf(null, 0f, -1f, Float.NaN)) {
            assertEquals(SpeedSense3D.blended(25f, kmh(130f), from), SpeedSense3D.blended(25f, unknown, from), 1e-6f)
        }
        assertEquals(0f, SpeedSense3D.blended(Float.NaN, null, from), 0f)
    }

    // endregion
    // region The lens

    @Test
    fun upToFifty_theLensDoesNotMoveAtAll() {
        assertEquals(13.889f, SpeedSense3D.LENS_START_SPEED, 0.001f)
        for (screen in listOf(landscape, portrait)) for (top in listOf(null, kmh(110f), hsr)) {
            for (speed in 0..50) assertEquals(68f, railLens(speed.toFloat(), top, screen), 0f)
            assertTrue(railLens(60f, top, screen) > 68f)
            for (base in listOf(42f, 55f, 72f)) {
                assertEquals(base, SpeedSense3D.lens(base, kmh(50f), top, screen.first, screen.second, false), 0f)
            }
        }
    }

    @Test
    fun pastFifty_itOpensInAnSCurve_to84OnItsSide_and90Upright() {
        assertEquals(84f, railLens(300f, hsr, landscape), 0.01f)
        assertEquals(90f, railLens(300f, hsr, portrait), 0.01f)
        assertEquals(84f, railLens(900f, hsr, landscape), 0.01f)
        // A square window counts as on its side.
        assertEquals(84f, railLens(300f, hsr, 1000 to 1000), 0.01f)
        for (screen in listOf(landscape, portrait)) {
            val lens = (50..300).map { railLens(it.toFloat(), hsr, screen) }
            val steps = lens.zipWithNext { a, b -> b - a }
            assertTrue(steps.all { it >= 0f })
            // Flat at both ends, steepest between.
            assertTrue(steps.first() < 0.01f && steps.last() < 0.01f)
            assertTrue(steps.max() > 10 * steps.first())
            assertTrue(steps.max() < 0.2f)
        }
    }

    @Test
    fun theCameraBehindTheTrain_opensByAsMuchAndNeverPastTheWidest() {
        val still = computeAdaptiveVerticalFovDegrees(landscape.first.toDouble() / landscape.second).toFloat()
        assertEquals(still + 16f, SpeedSense3D.lens(still, hsr, hsr, landscape.first, landscape.second, false), 0.01f)
        val upright = computeAdaptiveVerticalFovDegrees(portrait.first.toDouble() / portrait.second).toFloat()
        assertEquals(90f, SpeedSense3D.lens(upright, hsr, hsr, portrait.first, portrait.second, false), 0.01f)
        assertEquals(95f, SpeedSense3D.lens(95f, hsr, hsr, portrait.first, portrait.second, false), 0f)
    }

    // endregion
    // region Drawing away and braking

    @Test
    fun drawingAwayPushesTheEyeBackAndUp_brakingForwardAndDown_withinTheirLimits() {
        val away = SpeedSense3D.push(1.2f, 20f)
        assertEquals(-0.10f, away.forward, 1e-4f)
        assertTrue(away.lift > 0f && away.lift <= 0.4f)
        val hardest = SpeedSense3D.push(9f, 20f)
        assertEquals(-0.12f, hardest.forward, 1e-4f)
        assertEquals(0.4f, hardest.lift, 1e-4f)
        assertTrue(-SpeedSense3D.push(0.75f, 20f).forward in 0.06f..0.12f)
        val braking = SpeedSense3D.push(-9f, 20f)
        assertEquals(0.08f, braking.forward, 1e-4f)
        assertEquals(-0.4f, braking.lift, 1e-4f)
        for (a in listOf(-3f, -1f, 0f, 1f, Float.NaN)) assertEquals(SpeedSense3D.Motion.STILL, SpeedSense3D.push(a, 0f))
    }

    @Test
    fun speedReadOnceASecond_isASteadyPush_notAJerkEachSecond() {
        val state = SpeedSense3DState()
        // 1 m/s² from 10 m/s, told once a second.
        ride(state, 3f) { 10f + it.toInt() }
        val felt = ArrayList<Float>()
        repeat(120) { frame ->
            state.advance(1L, 13f + (frame / 60), null, 0f, 1f / 60, 1f, true, false)
            felt.add(state.acceleration)
        }
        assertTrue("$felt", felt.all { abs(it - 1f) < 0.06f })
        // At ten times the clock the same train tells it ten times a second: the same push, in the game's own time.
        val fast = SpeedSense3DState()
        ride(fast, 2f, clock = 10f) { 10f + (it * 10 + 0.01f).toInt() }
        assertEquals(1f, fast.acceleration, 0.1f)
    }

    @Test
    fun atAStand_nothingMoves() {
        val state = SpeedSense3DState()
        ride(state, 4f, curvature = { 0.003f }) { 20f }
        val stopped = ride(state, 2f, curvature = { 0.003f }) { 0f }
        assertTrue(stopped.all { it == SpeedSense3D.Motion.STILL })
        assertEquals(0f, state.speed, 0f)
    }

    // endregion
    // region The tremble

    @Test
    fun theTremble_isMillimetres_andNoneAtAStand() {
        var up = 0f
        var across = 0f
        for (step in 0 until 60 * 240) {
            val seconds = step / 60.0
            val motion = SpeedSense3D.tremble(seconds, seconds * 83.3, 1f)
            up = maxOf(up, abs(motion.up))
            across = maxOf(across, abs(motion.right))
            assertTrue(abs(motion.lift) <= 0.12f && abs(motion.roll) <= 0.12f)
        }
        assertTrue("$up", up in 0.004f..0.008f && up * SpeedSense3D.RAIL_LEVEL_TREMBLE in 0.004f..0.008f)
        assertTrue("$across", across in 0.002f..0.005f && across * SpeedSense3D.RAIL_LEVEL_TREMBLE in 0.002f..0.005f)
        assertEquals(SpeedSense3D.Motion.STILL, SpeedSense3D.tremble(3.0, 50.0, 0f))
        assertEquals(0f, SpeedSense3D.strength(3f, null, SpeedSense3D.TREMBLE_START_SPEED), 0f)
        assertTrue(SpeedSense3D.strength(3.5f, null, SpeedSense3D.TREMBLE_START_SPEED) > 0f)
    }

    @Test
    fun fromBehindTheTrain_onlyTheEyeTrembles_notTheWholePicture() {
        val near = ride(SpeedSense3DState(), 5f, hsr, railLevel = true) { 80f }.drop(60)
        val behind = ride(SpeedSense3DState(), 5f, hsr, railLevel = false) { 80f }.drop(60)
        assertTrue(near.any { it.lift != 0f } && near.any { it.roll != 0f })
        assertTrue(behind.all { it.lift == 0f && it.roll == 0f })
        assertTrue(behind.any { it.up != 0f })
    }

    // endregion
    // region Over the points and through a curve

    @Test
    fun theKnock_isAMomentOfTenMillimetres_dyingAway() {
        val ages = (0..240).map { it / 1000f }
        assertEquals(1f, ages.maxOf { SpeedSense3D.knock(it) }, 0.01f)
        assertTrue(ages.filter { it >= 0.2f }.all { SpeedSense3D.knock(it) == 0f })
        assertTrue(ages.filter { it > 0.12f }.all { abs(SpeedSense3D.knock(it)) < 0.2f })
        assertEquals(0f, SpeedSense3D.knock(-1f), 0f)
        assertTrue(SpeedSense3D.KNOCK_UP in 0.008f..0.010f)
        assertEquals(0.2f, SpeedSense3D.KNOCK_SECONDS, 0f)
    }

    /** How many knocks there are when the track's curvature is [curvature]: the leans that a knock alone gives. */
    private fun knocks(seconds: Float, speed: Float, curvature: (Float) -> Float): List<Float> {
        val state = SpeedSense3DState()
        val still = SpeedSense3DState()
        val with = ride(state, seconds, curvature = curvature) { speed }
        val without = ride(still, seconds) { speed }
        val hits = with.zip(without) { a, b -> abs(a.up - b.up) > 0.004f }
        return hits.indices.filter { hits[it] && (maxOf(0, it - 12) until it).none { before -> hits[before] } }.map { it / 60f }
    }

    @Test
    fun aSuddenTurnOfTheTrack_knocks_andNotAgainWithin1point2Seconds() {
        assertEquals(1, knocks(4f, 15f) { if (it < 1f) 0f else 1f / 300 }.size)
        // On and off three times a second.
        val many = knocks(8f, 15f) { if ((it * 6).toInt() % 2 == 0) 0f else 1f / 200 }
        assertTrue("$many", many.size >= 3)
        assertTrue("$many", many.zipWithNext { a, b -> b - a }.all { it >= 1.2f - 0.05f })
        // A curve eased into over 100 m, and a train at a walk, do not.
        assertEquals(0, knocks(8f, 20f) { (it / 5f).coerceAtMost(1f) / 500 }.size)
        assertEquals(0, knocks(4f, 3f) { if (it < 1f) 0f else 1f / 300 }.size)
    }

    @Test
    fun thePictureLeansIntoTheCurve_byTwoDegreesAtMost() {
        assertTrue(SpeedSense3D.curveLean(1f / 500, 25f) > 0f)
        assertEquals(-SpeedSense3D.curveLean(1f / 500, 25f), SpeedSense3D.curveLean(-1f / 500, 25f), 1e-6f)
        assertTrue(SpeedSense3D.curveLean(1f / 100, 80f) <= 2f)
        assertEquals(0f, SpeedSense3D.curveLean(1f / 100, 2f), 0f)
        assertEquals(0f, SpeedSense3D.curveLean(Float.NaN, 30f), 0f)

        // To the right: the picture's up tips toward its right hand, seen along the train; the other way from in front; not from beside.
        val lean = SpeedSense3D.Motion(roll = 2f)
        fun upAcross(lookX: Double, lookZ: Double): Double {
            val seen = SpeedSense3D.sensed(SpeedSense3D.Eye(0.0, 0.0, 0.0, lookX, 0.0, lookZ), lean, yaw = 0.0)
            return seen.upX * -lookZ + seen.upZ * lookX
        }
        assertTrue(upAcross(1.0, 0.0) > 0.03)
        assertTrue(upAcross(-1.0, 0.0) < -0.03)
        assertEquals(0.0, upAcross(0.0, 1.0), 1e-9)
    }

    // endregion
    // region Reduced motion, the clock and another train

    @Test
    fun withReducedMotion_everythingIsExactlyStill() {
        for (screen in listOf(landscape, portrait)) for (speed in 0..350 step 10) {
            assertEquals(68f, railLens(speed.toFloat(), hsr, screen, reduceMotion = true), 0f)
            assertEquals(42f, SpeedSense3D.lens(42f, kmh(speed.toFloat()), hsr, screen.first, screen.second, true), 0f)
        }
        for (railLevel in listOf(true, false)) {
            val state = SpeedSense3DState()
            ride(state, 2f, hsr, railLevel = railLevel) { 60f }
            val still = ride(
                state, 6f, hsr, railLevel = railLevel, reduceMotion = true, curvature = { if (it.toInt() % 2 == 0) 0f else 0.004f },
            ) { 20f + 10 * it.toInt() }
            assertTrue(still.all { it == SpeedSense3D.Motion.STILL })
            assertEquals(0f, state.speed, 0f)
            assertEquals(0f, state.acceleration, 0f)
        }
        val eye = SpeedSense3D.railLevelEye(1.0, 2.0, 3.0, 0.7)
        assertEquals(eye, SpeedSense3D.sensed(eye, SpeedSense3D.Motion.STILL, 0.7))
    }

    @Test
    fun paused_thePictureStaysAsItIs_andPastTenTimesTheClockNothingIsFelt() {
        val state = SpeedSense3DState()
        val last = ride(state, 3f, hsr) { 60f }.last()
        val speed = state.speed
        assertTrue(ride(state, 2f, hsr, clock = 0f) { 60f }.all { it == last })
        assertEquals(speed, state.speed, 0f)
        for (clock in listOf(60f, 600f)) {
            val fast = ride(SpeedSense3DState(), 3f, hsr, clock = clock) { if ((it * 10).toInt() % 2 == 0) 0f else 80f }
            assertTrue(fast.all { it == SpeedSense3D.Motion.STILL })
        }
    }

    @Test
    fun anotherTrain_orABreakInTheFrames_startsFromItsOwnSpeedWithNoPush() {
        val state = SpeedSense3DState()
        ride(state, 2f) { 5f }
        assertEquals(SpeedSense3D.Motion.STILL, state.advance(2L, 30f, null, 0f, 1f / 60, 1f, true, false))
        assertEquals(30f, state.speed, 0f)
        assertEquals(0f, state.acceleration, 0f)
        state.advance(2L, 10f, null, 0f, 3f, 1f, true, false)
        assertEquals(10f, state.speed, 0f)
        assertEquals(0f, state.acceleration, 0f)
        state.advance(null, 10f, null, 0f, 1f / 60, 1f, true, false)
        assertEquals(0f, state.speed, 0f)
    }

    // endregion
    // region The rail-level view

    @Test
    fun theRailLevelEye_standsAMetreOverTheRails_beforeTheNose_lookingAhead() {
        assertTrue(SpeedSense3D.RAIL_LEVEL_EYE_HEIGHT in 0.98f..1.10f)
        for (yaw in listOf(0.0, 0.8, PI / 2, -2.5)) {
            val eye = SpeedSense3D.railLevelEye(100.0, 20.0, -50.0, yaw)
            assertEquals(1.04, eye.y - 20.0, 1e-6)
            assertEquals(2.0, (eye.x - 100) * cos(yaw) + (eye.z + 50) * sin(yaw), 1e-9)
            val along = (eye.targetX - eye.x) * cos(yaw) + (eye.targetZ - eye.z) * sin(yaw)
            assertTrue(along > 219)
            assertTrue(eye.targetY < eye.y)
            // Even trembling, knocked and pushed at once it stays within a hand of its height.
            val most = SpeedSense3D.Motion(up = 0.0068f * 1.15f + 0.01f)
            assertTrue(SpeedSense3D.sensed(eye, most, yaw).y - 20 in 0.98..1.10)
        }
        // The ground at the bottom of the widest picture is past the near plane.
        val halfWidest = Math.toRadians(45.0 + SpeedSense3D.RAIL_LEVEL_LOOK_DOWN + 0.6)
        assertTrue(cos(halfWidest) * SpeedSense3D.RAIL_LEVEL_EYE_HEIGHT / sin(halfWidest) > SpeedSense3D.RAIL_LEVEL_NEAR)
    }

    @Test
    fun theOrbitThatStandsForIt_projectsAsItLooks() {
        val yaw = 0.6
        val eye = SpeedSense3D.railLevelEye(10.0, 5.0, 7.0, yaw)
        val orbit = SpeedSense3D.orbitOf(eye, yaw, 80f, 2400, 1080)
        val pitch = Math.toRadians(orbit.pitchDeg)
        val turn = Math.toRadians(orbit.yawDeg)
        assertEquals(eye.x, orbit.targetX - orbit.distance * cos(pitch) * sin(turn), 1e-3)
        assertEquals(eye.y, orbit.targetY + orbit.distance * sin(pitch), 1e-3)
        assertEquals(eye.z, orbit.targetZ + orbit.distance * cos(pitch) * cos(turn), 1e-3)
        val middle = projectWorldPointToScreen(eye.targetX, eye.targetY, eye.targetZ, orbit)!!
        assertEquals(1200f, middle.x, 0.5f)
        assertEquals(540f, middle.y, 0.5f)
        // A wider lens draws the same place nearer the middle.
        fun off(lens: Double) = projectWorldPointToScreen(eye.targetX, eye.targetY + 30, eye.targetZ, orbit.copy(verticalFovDeg = lens))!!
        assertTrue(540 - off(84.0).y < 540 - off(68.0).y)
        assertTrue(
            MiniMapCameraPose.fromOrbit(orbit)!!.horizontalFieldOfView >
                MiniMapCameraPose.fromOrbit(orbit.copy(verticalFovDeg = 68.0))!!.horizontalFieldOfView,
        )
    }

    @Test
    fun betweenTicks_theNoseRunsOnEvenly() {
        val ride = RailLevelRide()
        val speed = 83.33
        val places = ArrayList<Double>()
        for (frame in 0 until 300) {
            val tick = frame / 6
            ride.advance(7L, tick * speed * 0.1, 3.0, 0.0, 0.0, isNewTick = frame % 6 == 0, elapsed = 1f / 60)
            places.add(ride.x)
            // Never so far behind that the eye before it is in the train.
            if (frame > 60) assertTrue(tick * speed * 0.1 - ride.x < SpeedSense3D.RAIL_LEVEL_LEAD)
        }
        val steps = places.drop(60).zipWithNext { a, b -> b - a }
        assertTrue("${steps.min()}..${steps.max()}", steps.all { abs(it - speed / 60) < 0.25 })
        // It stops with the train, and does not run on when the ticks stop coming.
        val last = 49 * speed * 0.1
        repeat(240) { ride.advance(7L, last, 3.0, 0.0, 0.0, isNewTick = false, elapsed = 1f / 60) }
        assertEquals(last, ride.x, 0.01)
        ride.advance(8L, 5_000.0, 3.0, 9.0, 1.0, isNewTick = true, elapsed = 1f / 60)
        assertEquals(5_000.0, ride.x, 0.0)
        assertEquals(1.0, ride.yaw, 0.0)
        assertNull(ride.curvature)
    }

    @Test
    fun theTracksTurning_isReadFromWhereTheTrainHeads() {
        for (side in listOf(1, -1)) {
            val ride = RailLevelRide()
            val radius = 400.0
            for (frame in 0 until 600) {
                // Across half a turn, where the angle's sign changes.
                val turned = (frame / 6) * 2.0 / radius
                val heading = PI - 0.1 + side * turned
                ride.advance(
                    7L, side * radius * (sin(heading) - sin(PI - 0.1)), 0.0, side * -radius * (cos(heading) - cos(PI - 0.1)),
                    if (heading > PI) heading - 2 * PI else heading, isNewTick = frame % 6 == 0, elapsed = 1f / 60,
                )
            }
            assertNotNull(ride.curvature)
            assertEquals(side / radius, ride.curvature!!.toDouble(), 1e-4)
        }
    }

    @Test
    fun theMovedEye_movesAlongAndAcrossTheTrain_andLooksUp() {
        val yaw = 1.1
        val eye = SpeedSense3D.railLevelEye(0.0, 0.0, 0.0, yaw)
        val seen = SpeedSense3D.sensed(eye, SpeedSense3D.Motion(forward = 0.08f, right = 0.005f, up = 0.01f, lift = 0.4f), yaw)
        val dx = seen.x - eye.x
        val dz = seen.z - eye.z
        assertEquals(0.08, dx * cos(yaw) + dz * sin(yaw), 1e-6)
        assertEquals(0.005, -dx * sin(yaw) + dz * cos(yaw), 1e-6)
        assertEquals(0.01, seen.y - eye.y, 1e-6)
        fun up(e: SpeedSense3D.Eye) = Math.toDegrees(kotlin.math.atan2(e.targetY - e.y, hypot(e.targetX - e.x, e.targetZ - e.z)))
        assertEquals(0.4, up(seen) - up(eye), 1e-3)
        assertEquals(1.0, sqrt(seen.upX * seen.upX + seen.upY * seen.upY + seen.upZ * seen.upZ), 1e-9)
    }

    @Test
    fun aHighSpeedLinesTrain_runsAt300_anyOtherIsNotKnown() {
        val table = TrainVariantTable()
        table.setLines(listOf(bridgeLine(0, 10L), bridgeLine(1, 11L, highSpeed = true)))
        table.setTrainLines(mapOf(5L to 0, 6L to 1))
        assertNull(table.topSpeedOf(5L, null))
        assertEquals(SpeedSense3D.REFERENCE_TOP_SPEED, table.topSpeedOf(6L, null)!!, 0f)
        assertNull(table.topSpeedOf(7L, null))
    }

    // endregion
    // region Posts along the way (decision 1972)

    private fun posts(x: Double, z: Double = 7.0, yaw: Double = 0.0, reduceMotion: Boolean = false) =
        SpeedSense3D.opticalFlowAnchors(x, 12.0, z, yaw, speed = 40f, reduceMotion = reduceMotion)

    private fun FlowAnchor.place() = listOf(x, y, z)

    @Test
    fun postsArePairs_every45Metres_within300_andAtMostSixteen() {
        for (yaw in listOf(0.0, 0.7, PI, -2.0)) for (x in 0..90) {
            val posts = posts(1_000.0 + x, yaw = yaw)
            assertTrue(posts.size in 12..SpeedSense3D.MOST_FLOW_ANCHORS && posts.size % 2 == 0)
            for ((left, right) in posts.chunked(2)) {
                assertEquals(5.4, hypot(left.x - right.x, left.z - right.z), 1e-6)
                assertEquals(left.metresAhead, right.metresAhead, 0.0)
                assertTrue(left.metresAhead in 0.0..300.0)
            }
            for ((near, far) in posts.chunked(2).zipWithNext()) assertEquals(45.0, far[0].metresAhead - near[0].metresAhead, 1e-6)
        }
    }

    @Test
    fun tenMetresOn_noPostHasMoved_onlyComeNearer() {
        val before = posts(1_001.0)
        val after = posts(1_011.0).associateBy { it.place() }
        val kept = before.filter { it.metresAhead >= 10 }
        assertEquals(before.size, kept.size)
        for (post in kept) assertEquals(post.metresAhead - 10, after.getValue(post.place()).metresAhead, 1e-9)

        // And so for one that lays them as it goes, frame by frame.
        val flow = OpticalFlow3D()
        val seen = HashMap<Long, Set<List<Double>>>()
        for (frame in 0..3_000) {
            val x = 1_000.0 + frame * 0.37
            for (post in flow.step(TrackPoint(x, 12.0, 7.0, 0.0), 40f, false, StraightWay)) {
                assertEquals("on the world's own grid", 0.0, abs(Math.IEEEremainder(post.x, 45.0)), 1e-6)
                seen.merge(Math.round(post.x), setOf(post.place())) { a, b -> a + b }
            }
        }
        assertTrue(seen.size > 25)
        assertTrue("two places for one pair", seen.values.all { it.size == 2 })
    }

    @Test
    fun aPost_growsOutOfTheDistance_andIsGoneAt300() {
        assertEquals(1f, SpeedSense3D.flowStrength(0.0, 0f), 0f)
        assertEquals(1f, SpeedSense3D.flowStrength(210.0, 0f), 0f)
        assertEquals(0.5f, SpeedSense3D.flowStrength(255.0, 0f), 1e-5f)
        for (gone in listOf(300.0, 400.0, -1.0, Double.NaN)) assertEquals(0f, SpeedSense3D.flowStrength(gone, 0f), 0f)
        for (metres in 0..299) {
            assertTrue(SpeedSense3D.flowStrength(metres + 1.0, 40f) <= SpeedSense3D.flowStrength(metres.toDouble(), 40f))
        }
        assertTrue(posts(0.0).all { it.strength > 0f })
    }

    /** How much of a near post shows beside a train at [speedKmh] with the game's clock at [clock]. */
    private fun postAt(speedKmh: Float, clock: Speed) =
        SpeedSense3D.flowStrength(50.0, SpeedSense3D.drawnSpeed(kmh(speedKmh), clock.tenthsPerTick.toFloat()))

    @Test
    fun postsAreWholeAtOneTimesTheClock_andSinkSmoothlyAtTen_asOnIos() {
        // Decision 2092. iOS's Map3DSpeedSense.flowStrength: the shutter's share of 45 m, 1/45 s.
        for (speed in listOf(0f, 90f, 130f, 200f, 300f)) {
            assertTrue("$speed km/h at 1x", postAt(speed, Speed.X1) > 0.99f)
            assertEquals("$speed km/h paused", 1f, postAt(speed, Speed.PAUSED), 0f)
        }
        // At ten times the formula lowers them, but not to nothing below some 486 km/h.
        val atTen = mapOf(130f to 0.94851f, 200f to 0.88071f, 250f to 0.81747f, 300f to 0.74380f, 360f to 0.57621f, 450f to 0.06418f)
        for ((speed, share) in atTen) assertEquals("$speed km/h at 10x", share, postAt(speed, Speed.X10), 2e-5f)
        var last = 1f
        for (speed in 0..600) {
            val share = postAt(speed.toFloat(), Speed.X10)
            assertTrue("$speed km/h", share in 0f..last + 1e-6f && last - share < 0.01f)
            last = share
        }
        for (gone in listOf(487f, 500f, 600f)) assertEquals("$gone km/h at 10x", 0f, postAt(gone, Speed.X10), 0f)
        assertEquals("the clock running fast", 0f, postAt(300f, Speed.X60), 0f)
        for (odd in listOf(Float.NaN, Float.POSITIVE_INFINITY)) assertEquals(0f, SpeedSense3D.flowStrength(50.0, odd), 0f)
    }

    @Test
    fun thePostsPutUp_takeTheSpeedTheyAreDrawnAt_andStayWhereTheyStand() {
        val flow = OpticalFlow3D()
        val nose = TrackPoint(1.0, 0.0, 0.0, 0.0)
        fun at(speed: Float) = flow.step(nose, speed, false, StraightWay)
        val slow = at(kmh(300f))
        val fast = at(kmh(300f) * 10)
        assertEquals(slow.map { it.place() }, fast.map { it.place() })
        for ((a, b) in slow.zip(fast)) assertEquals(0.74380f / 0.99722f, b.strength / a.strength, 1e-4f)
        assertTrue("so fast that none shows", at(kmh(500f) * 10).isEmpty())
        assertEquals("slower again, the same ones", slow, at(kmh(300f)))
    }

    @Test
    fun onACurve_thePostsKeepToTheTrack_andAJumpLaysThemAnew() {
        // A circle of 600 m round (0, 600): the way turns as it goes.
        val circle = object : TrackWay {
            override fun ahead(from: TrackPoint, metres: Double) = at(from.yaw + metres / 600)
            override fun postsAt(place: TrackPoint) = FlowPosts.GROUND
            fun at(yaw: Double) = TrackPoint(600 * sin(yaw), 0.0, 600 - 600 * cos(yaw), yaw)
        }
        val flow = OpticalFlow3D()
        val places = HashSet<List<Long>>()
        for (metre in 0..900) {
            val posts = flow.step(circle.at(metre / 600.0), 40f, false, circle)
            assertTrue(posts.size in 10..16)
            for (post in posts) {
                assertEquals(2.7, abs(hypot(post.x, post.z - 600) - 600), 1e-6)
                places += listOf(post.x, post.z).map { Math.round(it * 1_000) }
            }
        }
        assertTrue("each stays where it was laid: ${places.size}", places.size <= 2 * (900 + 300) / 45 + 2)
        val far = flow.step(TrackPoint(90_000.0, 0.0, 0.0, 0.0), 40f, false, StraightWay)
        assertTrue(far.size >= 12 && far.all { it.x > 90_000 })
    }

    @Test
    fun postsEndWhereTheWayDoes_andAreNoneBesideAPlatform() {
        val short = object : TrackWay by StraightWay {
            override fun ahead(from: TrackPoint, metres: Double) = StraightWay.ahead(from, metres).takeIf { it.x < 150 }
            override fun postsAt(place: TrackPoint) = if (place.x < 60) null else FlowPosts.GROUND
        }
        val posts = OpticalFlow3D().step(TrackPoint(1.0, 0.0, 0.0, 0.0), 40f, false, short)
        assertEquals(listOf(90.0, 135.0), posts.map { it.x }.distinct())
        assertEquals(emptyList<FlowAnchor>(), OpticalFlow3D().step(TrackPoint(200.0, 0.0, 0.0, 0.0), 40f, false, short))
        assertEquals(emptyList<FlowAnchor>(), OpticalFlow3D().step(TrackPoint(Double.NaN, 0.0, 0.0, 0.0), 40f, false, StraightWay))
    }

    // endregion
    // region Lines of air (decision 1972)

    private val airLines = FloatArray(SpeedSense3D.AIR_LINES * SpeedSense3D.AIR_LINE_FLOATS)

    @Test
    fun upTo120_thereIsNoAirAtAll_andNeverMoreThan14Percent() {
        for (speed in listOf(0f, 60f, 119.9f, 120f)) assertEquals(0f, SpeedSense3D.airStrength(kmh(speed), true, false), 0f)
        assertEquals(0f, SpeedSense3D.airStrength(33.33f, true, false), 0f)
        assertTrue(SpeedSense3D.airStrength(kmh(140f), true, false) > 0f)
        var last = 0f
        for (speed in 120..400) {
            val now = SpeedSense3D.airStrength(kmh(speed.toFloat()), true, false)
            assertTrue(now >= last && now <= 0.14f)
            last = now
        }
        assertEquals(0.14f, SpeedSense3D.airStrength(kmh(300f), true, false), 1e-6f)
        for (wrong in listOf(Float.NaN, Float.POSITIVE_INFINITY, -90f)) assertEquals(0f, SpeedSense3D.airStrength(wrong, true, false), 0f)
        // Only from the train itself.
        assertEquals(0f, SpeedSense3D.airStrength(kmh(300f), false, false), 0f)
        for (metres in 0..200) assertEquals(0, SpeedSense3D.airLines(0f, metres.toDouble(), 0f, 0f, airLines))
    }

    @Test
    fun theMiddle72PercentIsClear_whereverThePictureIsMoved() {
        for (radius in listOf(0f, 0.5f, 0.71f, 0.72f, Float.NaN)) assertEquals(0f, SpeedSense3D.airAlpha(0.14f, radius), 0f)
        assertEquals(0.14f, SpeedSense3D.airAlpha(0.14f, 1.2f), 0f)
        assertEquals(0.14f, SpeedSense3D.airAlpha(9f, 1.2f), 0f)
        var most = 0
        for ((x, y) in listOf(0f to 0f, 0f to 0.02f, 0.3f to 0f, -0.2f to 0.3f)) for (step in 0..400) {
            val count = SpeedSense3D.airLines(0.14f, step * 0.7, x, y, airLines)
            most = maxOf(most, count)
            for (line in 0 until count) {
                val (x0, y0, x1, y1, alpha) = airLines.drop(line * 5).take(5)
                assertTrue(alpha > 0f && alpha <= 0.14f)
                for (share in 0..20) {
                    val px = x0 + (x1 - x0) * share / 20
                    val py = y0 + (y1 - y0) * share / 20
                    assertTrue(hypot(px, py) >= 0.72f && hypot(px - x, py - y) >= 0.72f)
                }
            }
        }
        assertTrue("some are seen: $most", most in 8..SpeedSense3D.AIR_LINES)
        assertEquals("the way vanishes out of the middle", 0, SpeedSense3D.airLines(0.14f, 5.0, 0.8f, 0f, airLines))
        assertEquals(0, SpeedSense3D.airLines(0.14f, Double.NaN, 0f, 0f, airLines))
    }

    @Test
    fun theAir_runsOutward_andStandsWhenTheTrainDoes() {
        fun ends(metres: Double): Map<Int, Float> {
            val count = SpeedSense3D.airLines(0.14f, metres, 0f, 0f, airLines)
            return (0 until count).associate { line ->
                val at = line * 5
                Math.round(Math.toDegrees(kotlin.math.atan2(airLines[at + 3], airLines[at + 2]).toDouble()) * 10).toInt() to
                    hypot(airLines[at + 2], airLines[at + 3])
            }
        }
        val before = ends(100.0)
        val after = ends(101.0)
        assertEquals(before, ends(100.0))
        val both = before.keys.intersect(after.keys)
        assertTrue(both.size >= 6)
        for (line in both) assertTrue(after.getValue(line) > before.getValue(line))
    }

    // endregion
    // region The track's rhythm (decision 1982)

    @Test
    fun theShutter_smearsWhatRunsPast_asOnIos() {
        // Scene3DTrackBeatTests holds iOS's Map3DSpeedSense.shutterShare to the same table.
        val periods = listOf(Map3DShaderContract.TRACK_BEAT_SLEEPERS, Map3DShaderContract.TRACK_BEAT_SLABS, Map3DShaderContract.TRACK_BEAT_RINGS)
        val table = mapOf(
            0f to listOf(1f, 1f, 1f),
            30f to listOf(0.85051f, 0.99775f, 0.99843f),
            65f to listOf(0f, 0.98944f, 0.99266f),
            120f to listOf(0f, 0.96429f, 0.97512f),
            300f to listOf(0f, 0.78915f, 0.85051f),
        )
        for ((speed, shares) in table) for ((period, share) in periods.zip(shares)) {
            assertEquals("$speed km/h, every $period m", share, SpeedSense3D.shutterShare(kmh(speed), period), 2e-5f)
        }
        var last = 1f
        for (step in 1..180) {
            val share = SpeedSense3D.shutterShare(step / 2f, periods[0])
            assertTrue("never turned over", share >= 0f && share <= last + 1e-6f)
            last = share
        }
        assertEquals(0f, SpeedSense3D.shutterShare(Float.NaN, 5f), 0f)
        assertEquals(0f, SpeedSense3D.shutterShare(10f, 0f), 0f)
    }

    private fun row(
        view: SpeedSense3D.TrackView? = SpeedSense3D.TrackView.RAIL_LEVEL, speed: Float = 20f, clock: Float = 1f,
        clay: Boolean = false, reduceMotion: Boolean = false,
    ) = SpeedSense3D.trackRow(view, speed, clock, clay, reduceMotion).toList()

    @Test
    fun theTracksRow_isWholeFromTheTrain_lessFromAround_andNothingOtherwise() {
        val none = listOf(0f, 0f, 0f, 0f)
        val shutter = 1f / 45f
        assertEquals(listOf(20f, shutter, 1f, 0.25f), row())
        assertEquals(listOf(20f, shutter, 1f, 0f), row(SpeedSense3D.TrackView.CHASE))
        assertEquals(listOf(20f, shutter, 0.6f, 0f), row(SpeedSense3D.TrackView.AROUND))
        assertEquals("at a stand the sleepers are there, still", listOf(0f, shutter, 1f, 0.25f), row(speed = -1f))
        assertEquals("paused, the picture stays", row(), row(clock = 0f))
        assertEquals(row(), row(clock = SpeedSense3D.FASTEST_CLOCK))
        assertEquals(none, row(view = null))
        assertEquals(none, row(clay = true))
        assertEquals(none, row(reduceMotion = true))
        assertEquals(none, row(clock = 10.5f))
        assertEquals(none, row(clock = 60f))
        assertEquals(none, row(speed = Float.NaN))
    }

    @Test
    fun theOrbitCamera_chasesOnlyFromLowBehind() {
        fun view(pitch: Double, yaw: Double, train: Double) = SpeedSense3D.orbitTrackView(pitch, yaw, train)
        // Looking east (90°) behind a train heading east (0), and north (0°) behind one heading north (-PI/2).
        assertEquals(SpeedSense3D.TrackView.CHASE, view(5.0, 90.0, 0.0))
        assertEquals(SpeedSense3D.TrackView.CHASE, view(5.0, 0.0, -PI / 2))
        assertEquals(SpeedSense3D.TrackView.AROUND, view(5.0, -90.0, 0.0))
        assertEquals(SpeedSense3D.TrackView.AROUND, view(5.0, 0.0, 0.0))
        assertEquals(SpeedSense3D.TrackView.AROUND, view(30.0, 90.0, 0.0))
    }

    @Test
    fun theMapGivesTheShaderTheEasedSpeed_everyFrame_andNothingWhenItStopsFollowing() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("setParameter(\"trackSpeed\", 0f, 0f, 0f, 0f)"))
        assertTrue(map.contains("SpeedSense3D.trackRow(view, speedSense.speed, clock, clayOverview = clayMode != 0f, reduceMotion = motionReduced)"))
        assertTrue(map.contains("showTrackBeat(view, frame.tenthsPerTick.toFloat())"))
        assertTrue(map.substringAfter("speedSense.reset()").substringBefore("return").contains("showTrackBeat(null, 0f)"))
    }

    // endregion
    // region The cab's window frame (decision 1972)

    private fun frame(
        speed: Float = 30f, acceleration: Float = 0f, lean: Float = 0f, strength: Float = 0f, seconds: Double = 0.0,
        inCab: Boolean = true, lowCab: Boolean = false, reduceMotion: Boolean = false,
    ) = SpeedSense3D.cabFrameParallax(speed, acceleration, lean, strength, seconds, inCab, lowCab, reduceMotion)

    @Test
    fun theFrame_swaysUnderSixMillimetres_theRightWay_andNotAtAllAtAStand() {
        val still = SpeedSense3D.Motion.STILL
        assertEquals(still, frame(speed = 0f, acceleration = 1.5f, lean = 2f, strength = 1f, seconds = 3.3))
        assertEquals(still, frame(inCab = false, acceleration = 1f))
        assertEquals(still, frame(lowCab = true, acceleration = 1f))
        assertEquals(still, frame(speed = Float.NaN))
        assertEquals(still, frame(acceleration = Float.NaN))
        assertTrue("drawing away it comes back and sits down", frame(acceleration = 1f).let { it.forward < 0 && it.up < 0 })
        assertTrue("braking the other way", frame(acceleration = -1f).let { it.forward > 0 && it.up > 0 })
        assertTrue("a curve to the right throws it left", frame(lean = 1f).right < 0)
        for (a in listOf(-9f, -1f, 0f, 1f, 9f)) for (lean in listOf(-5f, -1f, 0f, 2f)) for (tick in 0..200) {
            val sway = frame(acceleration = a, lean = lean, strength = 1f, seconds = tick / 60.0)
            assertTrue(sqrt(sway.forward * sway.forward + sway.right * sway.right + sway.up * sway.up) <= 0.006f)
            assertTrue(abs(sway.roll) <= 0.15f && sway.lift == 0f)
        }
    }

    @Test
    fun withReducedMotion_noneOfItIsThere() {
        assertEquals(emptyList<FlowAnchor>(), posts(0.0, reduceMotion = true))
        assertEquals(0f, SpeedSense3D.airStrength(kmh(300f), true, true), 0f)
        assertEquals(SpeedSense3D.Motion.STILL, frame(acceleration = 1.5f, lean = 2f, strength = 1f, seconds = 1.0, reduceMotion = true))
        val flow = OpticalFlow3D()
        assertTrue(flow.step(TrackPoint(0.0, 0.0, 0.0, 0.0), 40f, false, StraightWay).isNotEmpty())
        assertTrue(flow.step(TrackPoint(1.0, 0.0, 0.0, 0.0), 40f, true, StraightWay).isEmpty())
    }

    @Test
    fun theLinesLieOverTheMap_underTheHud_andTakeNoTouch() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val map = screen.indexOf("FilamentMap3D(\n")
        val lines = screen.indexOf("SpeedLinesOverlay(speedLines, Modifier.fillMaxSize())")
        assertTrue(map in 1 until lines && lines < screen.indexOf("LeaderPins3DHudSlot(\n", map))
        val overlay = StringsAndWiringTestSources.source("ui/components/SpeedLinesOverlay.kt")
        for (touch in listOf("pointerInput", "clickable", "semantics {")) assertFalse(touch, overlay.contains(touch))
        val controller = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(controller.contains("opticalFlow.step(TrackPoint(ride.x, ride.y, ride.z, ride.yaw), drawnSpeed, motionReduced, tracks)"))
        assertTrue(controller.contains("SpeedSense3D.drawnSpeed(speedSense.speed, frame.tenthsPerTick.toFloat())"))
        assertTrue(controller.contains("SpeedSense3D.airStrength(speedSense.speed, inCab, motionReduced)"))
        assertTrue(controller.substringAfter("    fun pause() {").substringBefore("\n    }\n").contains("speedLines?.clear()"))
    }

    // endregion

    @Test
    fun theMapAndTheFollowCard_useThem() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("val reduceMotion = !ValueAnimator.areAnimatorsEnabled()"))
        assertTrue(map.contains("clock = frame.tenthsPerTick.toFloat(),"))
        assertTrue(map.contains("camera.lookAt(seen.x, seen.y, seen.z,"))
        assertEquals(1, Regex("""camera\.setProjection\(""").findAll(map).count())
        assertTrue(map.contains("if (abs(lensDegrees - appliedLens) < 0.01f && near == appliedNear && far == appliedFar) return"))
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("railLevelView = railLevelView && isFollowingTrain,"))
        // Leaving the train, and any camera chosen, puts it away.
        val chosen = screen.substring(screen.indexOf("val selectPreset:"), screen.indexOf("val followTrainById:"))
        assertTrue(chosen.contains("railLevelView = false"))
        val left = screen.substring(screen.indexOf("LaunchedEffect(isFollowingTrain)"), screen.indexOf("val stopFollow:"))
        assertTrue(left.contains("railLevelView = false"))
        val card = screen.substring(screen.indexOf("private fun TrainFollowMiniCardLeaf("), screen.indexOf("private fun RailLevelToggle("))
        assertTrue(card.contains("RailLevelToggle(on = railLevelView, onChange = onRailLevelViewChange"))
        val toggle = screen.substring(screen.indexOf("private fun RailLevelToggle("), screen.indexOf("private fun PanelBody("))
        assertTrue(toggle.contains("AlongTouchTargetBox("))
        assertTrue(toggle.contains("selected = on"))
        assertTrue(toggle.contains("stateDescription = state"))
        val core = StringsAndWiringTestSources.source("SpeedSense3D.kt")
        assertFalse(core.contains("import android") || core.contains("import com.google"))
    }
}

/** A line for the tests of this decision; what is not said here is nothing. */
internal fun bridgeLine(index: Int, id: Long, stops: Int = 3, highSpeed: Boolean = false, name: String = "Line $id") = LineSummary(
    index = index, id = id, name = name, code = "", colorRgb = 0x123456, isRing = false, isFreight = false, isHighSpeed = highSpeed,
    hasRuns = true, isOpenNow = true, stopCount = stops, assignedTrains = 0, activeTrains = 0, lateTrains = 0,
    maxLatenessSeconds = 0, headwayMinutes = 0, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0,
    todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0, recordedPunctualityPermille = -1,
    runCount = 0, serviceLevel = ServiceLevelKind.CLOSED,
)
