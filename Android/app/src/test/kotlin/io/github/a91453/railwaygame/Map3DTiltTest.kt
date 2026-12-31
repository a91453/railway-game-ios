package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1918: two fingers lean the 3D map to 80° from straight down, and pinching out takes it back. */
class Map3DTiltTest {
    private val distances = listOf(110.0, 220.0, 580.0, 800.0, 1_200.0, 1_500.0, 1_800.0, 2_100.0, 2_200.0, 2_399.0, 2_400.0, 3_000.0, 5_200.0)
    private val orbits = listOf(12.0, 24.0, 25.0, 27.0, 45.0, 64.0, 80.0)

    /** The view's angle from straight down. */
    private fun Map3DTilt.tiltAt(distance: Double) = 90.0 - pitchDeg(distance)

    private fun leanedFully(orbit: Double, distance: Double) = Map3DTilt(orbit).leaned(-10_000.0, distance)

    // region The camera with no lean

    @Test fun withNoLean_theCameraIsAsItWas_upTo2400Metres() {
        for (orbit in orbits) for (distance in distances.filter { it <= 2_400.0 }) {
            assertEquals(orbit, Map3DTilt(orbit).pitchDeg(distance), 0.0)
            assertEquals(orbit, Map3DTilt(orbit).clearPitchDeg(0.0, 0.0, 0.0, 0.0, distance, hill(400f)), 0.0)
        }
    }

    @Test fun withNoLean_oneFingerTurnsItAsBefore() {
        val random = Random(1918)
        var before = 27.0
        var now = Map3DTilt(27.0)
        repeat(5_000) {
            val degrees = random.nextDouble(-90.0, 90.0) * 0.24
            before = (before + degrees).coerceIn(12.0, 80.0)
            now = now.orbited(degrees, random.nextDouble(110.0, 2_400.0))
            assertEquals(before, now.pitchDeg(580.0), 0.0)
        }
    }

    // endregion
    // region The plan from far out (decision 1973)

    @Test fun pinchedFarOut_theViewRisesEvenlyToThePlan() {
        for (orbit in orbits) for (tilt in listOf(Map3DTilt(orbit), leanedFully(orbit, 800.0))) {
            // The overview preset and everything nearer: the orbit's own angle, to the bit, where no lean shows.
            assertEquals(orbit, tilt.pitchDeg(2_400.0), 0.0)
            var last = orbit
            var distance = 2_400.0
            while (distance <= 3_600.0) {
                val pitch = tilt.pitchDeg(distance)
                assertTrue("$orbit at $distance", pitch >= last - 1e-9)
                assertTrue("no jump at $distance", pitch - last < 1.0)
                last = pitch
                distance += 10.0
            }
            for (far in listOf(3_600.0, 4_400.0, 5_200.0)) assertEquals(Map3DTilt.PLAN_PITCH, tilt.pitchDeg(far), 1e-9)
            // One finger over the plan changes nothing: pinched in again, the angle is where it was.
            assertEquals(tilt.pitchDeg(800.0), tilt.orbited(9.0, 5_200.0).pitchDeg(800.0), 0.0)
        }
        assertEquals(0.0, Map3DTilt.planShare(2_400.0), 0.0)
        assertEquals(0.5, Map3DTilt.planShare(3_000.0), 1e-12)
        assertEquals(1.0, Map3DTilt.planShare(3_600.0), 0.0)
    }

    @Test fun overThePlan_aTurnNoOneSeesIsNotKept() {
        for (orbit in orbits) for (tilt in listOf(Map3DTilt(orbit), Map3DTilt(orbit, 40.0))) for (by in listOf(-40.0, 40.0)) {
            assertEquals(tilt, tilt.orbited(by, 3_600.0))
            assertEquals(tilt, tilt.orbitedFrom(tilt.pitchDeg(5_200.0), by, 5_200.0))
            // Half way there, by half.
            assertEquals((orbit + by / 2).coerceIn(12.0, 80.0), Map3DTilt(orbit).orbited(by, 3_000.0).orbitPitchDeg, 1e-9)
        }
    }

    @Test fun overThePlan_theMapStillTurnsWithTheHeading_andNorthStaysUp() {
        // Straight down has no up; a hair off it the picture's top is still the way the camera faces.
        for (yaw in listOf(0.0, 90.0, -46.0, 180.0)) {
            val view = CameraOrbitalState(0.0, 0.0, 0.0, yaw, Map3DTilt(27.0).pitchDeg(5_200.0), 5_200.0, 1080, 2400)
            val ahead = projectWorldPointToScreen(500 * sin(Math.toRadians(yaw)), 0.0, -500 * cos(Math.toRadians(yaw)), view)!!
            assertEquals(540f, ahead.x, 1f)
            assertTrue(ahead.y < 1_100f)
        }
    }

    // endregion
    // region The lean

    @Test fun twoFingersLeanTo80_fromAnyAngle_upTo1200Metres() {
        for (orbit in orbits) for (distance in distances.filter { it <= 1_200.0 }) {
            assertEquals("$orbit at $distance", 80.0, leanedFully(orbit, distance).tiltAt(distance), 1e-9)
        }
    }

    @Test fun theLeanFadesEvenly_andIsGoneFrom2400Metres() {
        for (orbit in orbits) {
            val leaned = leanedFully(orbit, 800.0)
            var last = leaned.tiltAt(1_200.0)
            var distance = 1_200.0
            while (distance <= 2_400.0) {
                val tilt = leaned.tiltAt(distance)
                assertTrue(tilt <= last + 1e-9)
                assertTrue("no jump at $distance", last - tilt < 1.0)
                last = tilt
                distance += 10.0
            }
            assertEquals(orbit, leaned.pitchDeg(2_400.0), 0.0)
            // Pinched in again, the lean is where it was.
            assertEquals(80.0, leaned.tiltAt(800.0), 1e-9)
        }
        assertEquals(1.0, Map3DTilt.leanShare(1_200.0), 0.0)
        assertEquals(0.5, Map3DTilt.leanShare(1_800.0), 1e-12)
        assertEquals(0.0, Map3DTilt.leanShare(2_400.0), 0.0)
    }

    @Test fun aSmallDragFarOutIsNoWholeLeanOnceNear_andNothingIsStoredWhereNoneShows() {
        val far = Map3DTilt(80.0).leaned(-20.0, 2_300.0)
        assertEquals(10.0, far.leanDeg, 1e-9)
        assertEquals(20.0, far.tiltAt(800.0), 1e-9)
        assertEquals(Map3DTilt(80.0), Map3DTilt(80.0).leaned(-500.0, 2_400.0))
    }

    @Test fun halfADegreeADp_andBackDownToTheOrbitsOwnAngle() {
        val leaned = Map3DTilt(64.0).leaned(-40.0, 800.0)
        assertEquals(26.0 + 20.0, leaned.tiltAt(800.0), 1e-9)
        assertEquals(26.0, leaned.leaned(500.0, 800.0).tiltAt(800.0), 1e-9)
    }

    @Test fun oneFingerFollowsTheViewUnderALean() {
        for (orbit in orbits) for (distance in listOf(110.0, 800.0, 1_500.0, 1_800.0, 2_300.0)) {
            var tilt = leanedFully(orbit, distance)
            repeat(200) {
                val before = tilt.pitchDeg(distance)
                tilt = tilt.orbited(1.5, distance)
                assertEquals("$orbit at $distance", (before + 1.5).coerceAtMost(80.0), tilt.pitchDeg(distance), 1e-6)
            }
            assertEquals(80.0, tilt.pitchDeg(distance), 1e-6)
            repeat(200) {
                val before = tilt.pitchDeg(distance)
                tilt = tilt.orbited(-1.5, distance)
                assertTrue(tilt.pitchDeg(distance) <= before + 1e-9)
                assertTrue(tilt.pitchDeg(distance) >= 10.0 - 1e-9)
            }
        }
        // Far out, where no lean shows, one finger leaves it for later.
        assertEquals(leanedFully(64.0, 800.0).leanDeg, leanedFully(64.0, 800.0).orbited(5.0, 3_000.0).leanDeg, 0.0)
    }

    @Test fun badNumbersNeverReachTheCamera() {
        val leaned = leanedFully(27.0, 800.0)
        for (bad in listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            assertEquals(leaned, leaned.leaned(bad, 800.0))
            assertEquals(leaned, leaned.orbited(bad, 800.0))
            assertTrue(leaned.pitchDeg(bad).isFinite())
            assertEquals(27.0, Map3DTilt(27.0, bad).pitchDeg(2_400.0), 0.0)
            // Decision 1973: nor from an orbit's angle that is none, or a distance below nothing.
            for (distance in listOf(bad, -bad, -1.0, 0.0, 800.0, 3_000.0, 5_200.0)) {
                assertTrue(Map3DTilt(bad, 20.0).pitchDeg(distance).isFinite())
                assertTrue(Map3DTilt(27.0, bad).pitchDeg(distance) in 10.0..88.0)
                assertTrue(Map3DTilt.leanShare(distance) in 0.0..1.0 && Map3DTilt.planShare(distance) in 0.0..1.0)
            }
        }
        for (below in listOf(-0.001, -500.0, Double.NEGATIVE_INFINITY)) {
            assertEquals(0.0, Map3DTilt.leanShare(below), 0.0)
            assertEquals(27.0, leaned.pitchDeg(below), 0.0)
        }
    }

    // endregion
    // region What 80° meets: the planes, the shadows, the ground

    private fun camera(tilt: Map3DTilt, distance: Double, width: Int = 1080, height: Int = 2400) = CameraOrbitalState(
        targetX = 300_000.0, targetY = 24.0, targetZ = -200_000.0, yawDeg = -46.0,
        pitchDeg = tilt.pitchDeg(distance), distance = distance, viewportWidth = width, viewportHeight = height,
    )

    @Test fun at80_theTargetStaysInTheMiddle_betweenThePlanesAndWithinTheShadows() {
        for ((width, height) in listOf(1080 to 2400, 2400 to 1080)) for (distance in distances) {
            val view = camera(leanedFully(27.0, distance), distance, width, height)
            val at = projectWorldPointToScreen(view.targetX, view.targetY, view.targetZ, view)!!
            assertEquals(width / 2f, at.x, 0.5f)
            assertEquals(height / 2f, at.y, 0.5f)
            assertTrue(at.depth > Map3DShaderContract.CAMERA_NEAR && at.depth < Map3DShaderContract.CAMERA_FAR)
            // Filament fits the shadows to the view from the near plane to SHADOW_FAR, however it leans:
            // wherever a lean shows, what is looked at and the land round it are within them.
            if (Map3DTilt.leanShare(distance) > 0.0) assertTrue(at.depth < Map3DShaderContract.SHADOW_FAR)
            if (distance <= Map3DTilt.LEAN_HOLDS_TO) assertTrue(at.depth * 2 < Map3DShaderContract.SHADOW_FAR)
            assertNotNull(MiniMapCameraPose.fromOrbit(view))
            assertTrue(trainDrawRangeMetres(distance, view.pitchDeg).isFinite())
        }
    }

    @Test fun theFarPlaneLiesPastTheLandsEdge() {
        // The land has turned the sky's colour before the plane cuts it: its far corner, from the farthest lean.
        val corner = Map3DEdgeFade.BUILT_REACH * Math.sqrt(2.0) + 2_500.0 + Map3DTilt.LEAN_GONE_FROM
        assertTrue(corner < Map3DShaderContract.CAMERA_FAR)
    }

    /** Ground 6 m high, with a ridge [top] metres high along z from 300 to 900 m south of the middle. */
    private fun hill(top: Float) = TerrainHeights3D.of(mesh { _, z -> if (z in 300f..900f) top else 6f }, VERTICES)!!

    @Test fun levelGroundNeverTakesTheLeanAway() {
        for (distance in listOf(110.0, 220.0, 800.0, 1_200.0)) {
            val leaned = leanedFully(27.0, distance)
            assertEquals(leaned.pitchDeg(distance), leaned.clearPitchDeg(0.0, 12.0, 0.0, 0.0, distance, hill(6f)), 0.0)
        }
    }

    @Test fun aHillBehindTheCameraHoldsItUp_andOnlyWhileItIsThere() {
        val leaned = leanedFully(64.0, 580.0)
        val pitch = leaned.clearPitchDeg(0.0, 12.0, 0.0, 0.0, 580.0, hill(250f))
        assertTrue(pitch > leaned.pitchDeg(580.0) && pitch < 64.0)
        val radians = Math.toRadians(pitch)
        val under = hill(250f).heightAt(0.0, 580.0 * cos(radians))
        assertTrue(12.0 + 580.0 * sin(radians) >= under + Map3DTilt.CLEARANCE - 1e-6)
        // Turned to look from the other side, the whole lean is back.
        assertEquals(leaned.pitchDeg(580.0), leaned.clearPitchDeg(0.0, 12.0, 0.0, 180.0, 580.0, hill(250f)), 0.0)
        // A mountain no lean clears leaves the orbit's own angle, as before this decision.
        assertEquals(64.0, leaned.clearPitchDeg(0.0, 12.0, 100.0, 0.0, 580.0, hill(3_000f)), 0.0)
        // No ground known, or none there: nothing is held back.
        assertEquals(leaned.pitchDeg(580.0), leaned.clearPitchDeg(0.0, 12.0, 0.0, 0.0, 580.0, null), 0.0)
        assertEquals(leaned.pitchDeg(580.0), leaned.clearPitchDeg(50_000.0, 12.0, 0.0, 0.0, 580.0, hill(250f)), 0.0)
    }

    /** The view as the map draws it, over [ground] from a target at the middle. */
    private fun Map3DTilt.seen(ground: TerrainHeights3D, distance: Double = 580.0) =
        clearPitchDeg(0.0, 12.0, 0.0, 0.0, distance, ground)

    @Test fun drawnDownBeforeAHill_theViewRisesAtOnce_withNoSlack() {
        val ridge = hill(250f)
        val leaned = leanedFully(64.0, 580.0)
        val held = leaned.seen(ridge)
        assertTrue(held > leaned.pitchDeg(580.0) + 5.0)
        // 2 dp down is one degree up, from what was seen and not from the 80° asked for.
        assertEquals(held + 1.0, leaned.leanedFrom(held, 2.0, 580.0).seen(ridge), 0.05)
        assertEquals(held + 1.0, leaned.orbitedFrom(held, 1.0, 580.0).seen(ridge), 0.05)
        // Where the lean fades, by the share of it that shows.
        val far = leanedFully(64.0, 1_800.0)
        val high = TerrainHeights3D.of(mesh { _, z -> if (z > 600f) 1_300f else 6f }, VERTICES)!!
        val farHeld = far.seen(high, 1_800.0)
        assertTrue(farHeld > far.pitchDeg(1_800.0) + 1.0 && farHeld < 64.0)
        assertEquals(farHeld + 0.5, far.leanedFrom(farHeld, 2.0, 1_800.0).pitchDeg(1_800.0), 0.05)
    }

    @Test fun pushedUpBeforeAHill_theLeanIsKeptForPastIt() {
        val ridge = hill(250f)
        var tilt = Map3DTilt(64.0)
        repeat(40) { tilt = tilt.leanedFrom(tilt.seen(ridge), -4.0, 580.0) }
        assertTrue(tilt.seen(ridge) > 20.0)
        assertEquals(10.0, tilt.seen(hill(6f)), 1e-9)
        // One finger toward the horizon does not sink the orbit's own angle into the hill.
        assertEquals(tilt, tilt.orbitedFrom(tilt.seen(ridge), -20.0, 580.0))
        assertEquals(tilt, tilt.orbitedFrom(tilt.seen(ridge), Double.NaN, 580.0))
    }

    @Test fun whereNothingHoldsTheView_bothGesturesAreAsTheyWere() {
        for (orbit in orbits) for (distance in distances) for (by in listOf(-30.0, -1.0, 0.0, 1.0, 30.0)) {
            for (tilt in listOf(Map3DTilt(orbit), Map3DTilt(orbit, 20.0), Map3DTilt(orbit, 80.0))) {
                val seen = tilt.pitchDeg(distance)
                assertEquals(tilt.leaned(by, distance), tilt.leanedFrom(seen, by, distance))
                assertEquals(tilt.orbited(by, distance), tilt.orbitedFrom(seen, by, distance))
            }
        }
    }

    @Test fun leanedTo80OverHills_theEyeNeverGoesUnder_howeverItMoves() {
        // Hills 0 to 240 m high, the camera's target on the ground as at a station or a train.
        val ground = TerrainHeights3D.of(
            mesh { x, z -> (120.0 + 70.0 * sin(x / 310.0) + 50.0 * cos(z / 230.0)).toFloat() }, VERTICES,
        )!!
        var tilt = Map3DTilt(64.0)
        var held = 0
        for (frame in 0 until 3_000) {
            val x = -1_500.0 + frame
            val z = 600.0 * sin(frame / 200.0)
            val yaw = frame * 0.7
            val distance = 110.0 + 1_090.0 * (0.5 + 0.5 * sin(frame / 170.0))
            val y = ground.heightAt(x, z)
            val seen = tilt.clearPitchDeg(x, y, z, yaw, distance, ground)
            if (seen > tilt.pitchDeg(distance)) held += 1
            val pitch = Math.toRadians(seen)
            val back = distance * cos(pitch)
            val under = ground.heightAt(x - back * sin(Math.toRadians(yaw)), z + back * cos(Math.toRadians(yaw)))
            assertTrue("frame $frame", y + distance * sin(pitch) >= under + Map3DTilt.CLEARANCE - 1e-6)
            tilt = tilt.leanedFrom(seen, -6.0, distance)
        }
        assertTrue("the hills held the view in $held frames", held > 300)
    }

    /** Decision 1938: a square is drawn as two triangles, cut from north-west to south-east. */
    @Test fun theGroundIsTheTrianglesDrawn_notTheirCornersAveraged() {
        fun inSquare(x: Float, z: Float, column: Int, row: Int) = x == column * 120f && z == row * 120f
        // Only the square's north-west and south-east corners are high: the cut between them is a ridge.
        val ridge = TerrainHeights3D.of(mesh { x, z -> if (inSquare(x, z, 0, 0) || inSquare(x, z, 1, 1)) 100f else 0f }, VERTICES)!!
        assertEquals(100.0, ridge.heightAt(60.0, 60.0), 1e-3)
        assertEquals(50.0, ridge.heightAt(30.0, 90.0), 1e-3)
        assertEquals(50.0, ridge.heightAt(90.0, 30.0), 1e-3)
        // The corners are themselves, and squares meet without a step.
        assertEquals(100.0, ridge.heightAt(0.0, 0.0), 1e-3)
        assertEquals(0.0, ridge.heightAt(120.0, 0.0), 1e-3)
        assertEquals(ridge.heightAt(120.0 - 1e-6, 70.0), ridge.heightAt(120.0 + 1e-6, 70.0), 1e-3)
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        assertTrue(
            Regex(
                "indices\\.append\\(base\\)\\s+indices\\.append\\(base \\+ 1\\)\\s+indices\\.append\\(base \\+ 2\\)\\s+" +
                    "indices\\.append\\(base\\)\\s+indices\\.append\\(base \\+ 2\\)\\s+indices\\.append\\(base \\+ 3\\)",
            ).containsMatchIn(scene),
        )
    }

    @Test fun theGroundIsReadFromTheMeshGameCoreMade() {
        val slope = TerrainHeights3D.of(mesh { x, z -> x / 10 + z / 20 }, VERTICES)!!
        assertEquals(100.0 / 10 + 250.0 / 20, slope.heightAt(100.0, 250.0), 1e-3)
        assertEquals(-5_000.0 / 10 + 5_039.0 / 20, slope.heightAt(-5_000.0, 5_039.0), 1e-3)
        assertTrue(slope.heightAt(5_041.0, 0.0).isNaN())
        assertTrue(slope.heightAt(Double.NaN, 0.0).isNaN())
        // Any other mesh gives none.
        assertNull(TerrainHeights3D.of(mesh { _, _ -> 0f }, VERTICES - 1))
        assertNull(TerrainHeights3D.of(ByteBuffer.allocate(VERTICES * 36), VERTICES))
        assertNull(TerrainHeights3D.of(mesh { _, _ -> Float.NaN }, VERTICES))
        // The grid is still the one GameCoreC lays first.
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        assertTrue(scene.contains("let step: Float = 120.0\n        let halfCells = 42\n"))
        assertTrue(scene.contains("x0, h00, z0,\n                    x0, h01, z1,\n                    x1, h11, z1,\n                    x1, h10, z0,"))
        val build = scene.substring(scene.indexOf("public static func build("), scene.indexOf("private static func addTerrain("))
        assertTrue(build.indexOf("addTerrain(") < build.indexOf("addTaipeiAvenues("))
    }

    private fun mesh(height: (Float, Float) -> Float): ByteBuffer {
        val out = ByteBuffer.allocate(VERTICES * 36).order(ByteOrder.nativeOrder())
        var at = 0
        for (row in 0 until 84) for (column in 0 until 84) {
            for ((c, r) in listOf(0 to 0, 0 to 1, 1 to 1, 1 to 0)) {
                val x = -5_040f + (column + c) * 120f
                val z = -5_040f + (row + r) * 120f
                out.putFloat(at, x).putFloat(at + 4, height(x, z)).putFloat(at + 8, z)
                at += 36
            }
        }
        return out
    }

    // endregion
    // region The gesture

    private fun verdict(first: Pair<Float, Float>, second: Pair<Float, Float>, by0: Pair<Float, Float>, by1: Pair<Float, Float>) =
        TwoFingerTilt(first.first, first.second, second.first, second.second).move(
            first.first + by0.first, first.second + by0.second, second.first + by1.first, second.second + by1.second,
        )

    @Test fun twoFingersSideBySideUpOrDownLean_andAllElseMovesAndZooms() {
        val left = 100f to 400f
        val right = 220f to 420f
        assertEquals(TwoFingerTilt.Verdict.LEANS, verdict(left, right, 0f to -12f, 1f to -11f))
        assertEquals(TwoFingerTilt.Verdict.LEANS, verdict(right, left, 2f to 12f, 1f to 13f))
        assertEquals(TwoFingerTilt.Verdict.UNDECIDED, verdict(left, right, 0f to -6f, 0f to -6f))
        val other = TwoFingerTilt.Verdict.OTHER
        assertEquals("across", other, verdict(left, right, 12f to 0f, 12f to 0f))
        assertEquals("slanting", other, verdict(left, right, 10f to 10f, 10f to 10f))
        assertEquals("pinch", other, verdict(left, right, -12f to 0f, 12f to 0f))
        assertEquals("turn", other, verdict(left, right, 0f to -12f, 0f to 12f))
        // Thumb and finger, one well above the other: up the screen still moves the map.
        assertEquals("one above the other", other, verdict(100f to 400f, 200f to 460f, 0f to -12f, 0f to -12f))
        assertEquals(TwoFingerTilt.Verdict.UNDECIDED, verdict(left, right, Float.NaN to 0f, 0f to 0f))
    }

    @Test fun onceDecidedItStays_andTheDropIsTheirAverage() {
        val drag = TwoFingerTilt(100f, 400f, 220f, 400f)
        drag.move(100f, 380f, 220f, 380f)
        assertEquals(TwoFingerTilt.Verdict.LEANS, drag.move(40f, 380f, 400f, 380f))
        assertEquals(-25f, drag.drop(380f, 370f), 0f)
    }

    @Test fun theMapIsWiredToIt() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        // Every angle comes through the lean and the ground under the eye, in one place beside where it is declared.
        // Decision 2325: the photo mode holds an angle of its own there, clear of the same ground.
        assertEquals(3, Regex("""\bpitchDeg = (?!pitchDeg,)""").findAll(map).count())
        assertTrue(map.contains("pitchDeg = PhotoCamera3D.clearPitch(photoPitchDeg, targetX, targetY, targetZ, yawDeg, distance)"))
        assertTrue(map.contains("pitchDeg = tilt.clearPitchDeg(targetX, targetY, targetZ, yawDeg, distance, ground)"))
        assertTrue(map.contains("        refreshPitch()\n        framePacer.observeCamera("))
        assertTrue(map.contains("        refreshPitch()\n        val yawRad = Math.toRadians(yawDeg)"))
        // Decision 1938: both gestures go on from the angle seen, asked of the ground as it is now.
        // Decision 2325: and the photo mode's own angle from the same, leaving the map's lean as it was.
        for ((held, leant) in listOf(
            "PhotoCamera3D.heldPitch(pitchDeg + dy * 0.24 * reach)" to "tilt.orbitedFrom(pitchDeg, dy * 0.24, distance)",
            "PhotoCamera3D.heldPitch(pitchDeg + (drop - tiltDragLastDp) * Map3DTilt.LEAN_DEGREES_PER_DP * lensReach())" to
                "tilt.leanedFrom(pitchDeg, (drop - tiltDragLastDp).toDouble(), distance)",
        )) {
            val gesture = Regex("""refreshPitch\(\)\s+if \(photoOn\) \{\s+photoPitchDeg = """ + Regex.escape(held) + """\s+\} else \{\s+tilt = """ + Regex.escape(leant))
            assertTrue(leant, gesture.containsMatchIn(map))
        }
        assertTrue(map.contains("if (!leansWithTwoFingers(ev, density) && pointerCount >= 2) {"))
        assertTrue(map.contains("shadowFar = Map3DShaderContract.SHADOW_FAR"))
        assertTrue(map.contains("ground = TerrainHeights3D.of(data.vertices, data.vertexCount)"))
        assertFalse(map.contains("18_000.0, Camera.Fov"))
    }

    // endregion

    private companion object {
        const val VERTICES = 84 * 84 * 4
    }
}
