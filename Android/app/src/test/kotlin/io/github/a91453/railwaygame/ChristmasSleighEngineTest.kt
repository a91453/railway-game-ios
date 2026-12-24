package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ChristmasSleighEngine.Moment
import io.github.a91453.railwaygame.ChristmasSleighEngine.Season
import java.io.File
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1973: when Santa's sleigh flies, the way it takes, its model, and that it costs nothing the rest of the year. */
class ChristmasSleighEngineTest {
    private val engine = ChristmasSleighEngine
    private val taipei = ZoneId.of("Asia/Taipei")
    private val zones = listOf(taipei, ZoneId.of("Asia/Tokyo"), ZoneId.of("Europe/Helsinki"), ZoneId.of("America/Los_Angeles"), ZoneId.of("Pacific/Kiritimati"))

    private fun at(text: String, zone: ZoneId = taipei): Long = LocalDateTime.parse(text).atZone(zone).toInstant().toEpochMilli()

    private val flat = { _: Double, _: Double -> 6.0 }
    private val show = Moment(0, 0.0, true)

    private fun track(moment: Moment = show, ground: (Double, Double) -> Double = flat) =
        engine.track(moment, 1_000.0, -500.0, 25.04, 121.5, 0.0, ground)!!

    // region When

    @Test fun theSeason_byTheDevicesOwnCalendar() {
        val days = mapOf(
            "2026-12-23T23:59:59" to Season.OFF,
            "2026-12-24T00:00:00" to Season.QUIET,
            "2026-12-24T17:59:59" to Season.QUIET,
            "2026-12-24T18:00:00" to Season.SHOW,
            "2026-12-25T00:00:00" to Season.SHOW,
            "2026-12-25T12:00:00" to Season.SHOW,
            "2026-12-25T23:59:59" to Season.SHOW,
            "2026-12-26T00:00:00" to Season.QUIET,
            "2026-12-31T23:59:59" to Season.QUIET,
            "2027-01-01T00:00:00" to Season.QUIET,
            "2027-01-06T23:59:59" to Season.QUIET,
            "2027-01-07T00:00:00" to Season.OFF,
            "2027-06-24T18:00:00" to Season.OFF,
            "2027-11-25T12:00:00" to Season.OFF,
        )
        for (zone in zones) for ((time, season) in days) assertEquals("$time in $zone", season, engine.season(at(time, zone), zone))
    }

    @Test fun passes_everySixMinutesOfTheShow_andEveryTwentyOnOtherDays() {
        fun moment(time: String) = engine.moment(at(time), taipei, false)
        assertEquals(Moment(0, 0.0, true), moment("2026-12-24T18:00:00"))
        assertEquals(Moment(0, 359.0, true), moment("2026-12-24T18:05:59"))
        assertEquals(Moment(1, 0.0, true), moment("2026-12-24T18:06:00"))
        assertEquals("the 25th goes on from the eve", Moment(60, 0.0, true), moment("2026-12-25T00:00:00"))
        assertEquals(Moment(299, 359.0, true), moment("2026-12-25T23:59:59"))
        assertEquals(Moment(0, 0.0, false), moment("2026-12-26T00:00:00"))
        assertEquals(Moment(36, 90.0, false), moment("2027-01-06T12:01:30"))
        assertNull(moment("2027-01-07T00:00:00"))
        assertNull(moment("2026-12-23T18:00:00"))
    }

    @Test fun withReduceMotion_noneFliesAtAll() {
        for (time in listOf("2026-12-24T18:00:00", "2026-12-25T12:00:00", "2027-01-02T00:00:00")) {
            assertNotNull(engine.moment(at(time), taipei, reduceMotion = false))
            assertNull(engine.moment(at(time), taipei, reduceMotion = true))
        }
    }

    @Test fun theClockIsLookedAtAgain_whenTheNextPassBegins_andSeldomOutOfSeason() {
        fun wait(time: String) = engine.millisUntilNextLook(at(time), taipei)
        assertEquals(1_800_000L, wait("2026-07-01T12:00:00"))
        assertEquals("the season's first midnight", 60_000L, wait("2026-12-23T23:59:00"))
        assertEquals("the show, not the quiet pass at 18:00 of the day", 30_000L, wait("2026-12-24T17:59:30"))
        assertEquals(360_000L, wait("2026-12-24T18:00:00"))
        assertEquals(1_000L, wait("2026-12-25T23:59:59"))
        assertEquals(1_110_000L, wait("2027-01-03T10:01:30"))
        // From any moment, each look comes at the start of a pass, and none is missed.
        for (zone in zones) {
            var now = at("2026-12-23T22:10:00", zone)
            val end = at("2027-01-07T00:00:00", zone)
            var passes = 0
            while (now < end) {
                val moment = engine.moment(now, zone, false)
                if (moment != null) { passes += 1; assertEquals(0.0, moment.seconds, 0.0) }
                val next = now + engine.millisUntilNextLook(now, zone)
                assertTrue(next > now)
                now = next
            }
            // 54 before the show on the 24th, 300 of the show, 72 a day for twelve days.
            assertEquals(zone.id, 54 + 300 + 12 * 72, passes)
        }
    }

    // endregion
    // region Where

    @Test fun aPassGoesOnceRoundThePlace_atItsRadius_andIsGoneBeforeTheNext() {
        assertTrue(engine.SECONDS < engine.SHOW_EVERY)
        for (pass in 0..1) {
            val track = track(Moment(pass, 0.0, true))
            assertNull(track.pose(-0.01))
            assertNull(track.pose(Double.NaN))
            assertNull(track.pose(engine.SECONDS + 0.01))
            val first = track.pose(0.0)!!
            val last = track.pose(engine.SECONDS)!!
            assertTrue(hypot(first.x - 1_000.0, first.z + 500.0) > engine.REACH)
            assertTrue(hypot(last.x - 1_000.0, last.z + 500.0) > engine.REACH)
            // Whole circle, and out the way it came in.
            assertEquals(2 * PI, abs(last.bearing - first.bearing), 1e-9)
            var angle = 0.0
            var before: Double? = null
            var second = (engine.REACH + engine.EASE) / engine.SPEED
            val until = (engine.REACH + engine.ROUND - engine.EASE) / engine.SPEED
            while (second <= until) {
                val at = track.pose(second)!!
                assertEquals(engine.RADIUS, hypot(at.x - 1_000.0, at.z + 500.0), 0.5)
                val now = Math.atan2(at.z + 500.0, at.x - 1_000.0)
                before?.let { angle += Math.IEEEremainder(now - it, 2 * PI) }
                before = now
                second += 0.25
            }
            // To the right on even passes, to the left on odd; the eased ends are the rest of the round.
            assertTrue(if (pass == 0) angle > 5.5 else angle < -5.5)
        }
    }

    @Test fun theFlightIsSmooth_atOneSpeed_andNeverBanksPastItsMost() {
        for (moment in listOf(show, Moment(3, 0.0, true), Moment(5, 0.0, false))) {
            val track = track(moment)
            var before = track.pose(0.0)!!
            var most = 0.0
            val step = 1.0 / 30
            for (frame in 1 until (engine.SECONDS * 30).toInt()) {
                val now = track.pose(frame * step)!!
                assertEquals("frame $frame", engine.SPEED * step, hypot(now.x - before.x, now.z - before.z), 0.01)
                assertTrue(abs(now.bearing - before.bearing) < Math.toRadians(0.15))
                assertTrue(abs(now.bank - before.bank) < Math.toRadians(0.1))
                assertEquals(before.y, now.y, 0.0)
                // It faces the way it goes, and leans into the turn.
                val ahead = (now.x - before.x) * Math.sin(now.bearing) - (now.z - before.z) * Math.cos(now.bearing)
                assertEquals(engine.SPEED * step, ahead, 0.01)
                if (abs(now.bearing - before.bearing) > 1e-6) assertTrue(now.bank * (now.bearing - before.bearing) > 0)
                most = maxOf(most, abs(now.bank))
                before = now
            }
            assertEquals(13.1, Math.toDegrees(most), 0.1)
            assertTrue(Math.toDegrees(most) <= engine.MOST_BANK)
        }
    }

    @Test fun itKeepsClearOfTheGround() {
        assertEquals(6.0 + engine.CRUISE, track().height, 0.0)
        // A ridge under the way in lifts the whole way, 55 m over it.
        val ridge = track { x, z -> if (hypot(x - 1_000.0, z + 500.0) > 2_000.0) 400.0 else 6.0 }
        assertEquals(400.0 + engine.CLEARANCE, ridge.height, 0.0)
        // Ground not known holds nothing up; the place's own height stands in.
        val unknown = engine.track(show, 0.0, 0.0, 25.0, 121.5, 30.0) { _, _ -> Double.NaN }!!
        assertEquals(30.0 + engine.CRUISE, unknown.height, 0.0)
        assertEquals(engine.CRUISE, engine.track(show, 0.0, 0.0, 25.0, 121.5, Double.NaN) { _, _ -> Double.NaN }!!.height, 0.0)
    }

    @Test fun theShowComesFromRovaniemi_andOtherDaysFlyHome() {
        // From Taipei the great circle to Rovaniemi sets out to the north-west.
        val home = Math.toDegrees(engine.bearing(25.04, 121.5, engine.HOME_LATITUDE, engine.HOME_LONGITUDE))
        assertTrue("$home", home in -45.0..-20.0)
        val out = track(show)
        val back = track(Moment(0, 0.0, false))
        assertEquals(PI, out.bearing - back.bearing, 1e-9)
        val start = out.pose(0.0)!!
        assertTrue("it comes from the north-west", start.x < 1_000.0 && start.z < -500.0)
        assertEquals(0.0, engine.bearing(10.0, 25.0, 60.0, 25.0), 1e-12)
        assertEquals(PI / 2, engine.bearing(0.0, 0.0, 0.0, 10.0), 1e-12)
    }

    @Test fun theSameMomentGivesTheSameSleigh_andBadNumbersNone() {
        for (second in 0..300 step 7) assertEquals(track().pose(second.toDouble()), track().pose(second.toDouble()))
        assertNull("a blank map", engine.track(show, 0.0, 0.0, 0.0, 0.0, 0.0, flat))
        for (bad in listOf(Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(engine.track(show, bad, 0.0, 25.0, 121.5, 0.0, flat))
            assertNull(engine.track(show, 0.0, bad, 25.0, 121.5, 0.0, flat))
            assertNull(engine.track(show, 0.0, 0.0, bad, 121.5, 0.0, flat))
            assertNull(engine.track(show, 0.0, 0.0, 25.0, bad, 0.0, flat))
        }
    }

    @Test fun theMatrixIsARotation_aheadUpAndRight() {
        val matrix = FloatArray(16)
        for (second in listOf(0.0, 95.0, 120.0, 150.0, 200.0, 290.0)) {
            val pose = track().pose(second)!!
            pose.matrix(matrix)
            fun column(index: Int) = FloatArray(3) { matrix[index * 4 + it] }
            fun dot(a: FloatArray, b: FloatArray) = a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
            for (a in 0..2) for (b in 0..2) assertEquals(if (a == b) 1f else 0f, dot(column(a), column(b)), 1e-5f)
            val (ahead, up, right) = listOf(column(0), column(1), column(2))
            val cross = floatArrayOf(ahead[1] * up[2] - ahead[2] * up[1], ahead[2] * up[0] - ahead[0] * up[2], ahead[0] * up[1] - ahead[1] * up[0])
            assertEquals("right-handed", 1f, dot(cross, right), 1e-5f)
            assertEquals(pose.x.toFloat(), matrix[12], 0f)
            assertEquals(pose.y.toFloat(), matrix[13], 0f)
            assertEquals(pose.z.toFloat(), matrix[14], 0f)
        }
        // Turning right, its right side is the lower.
        track().pose(150.0)!!.matrix(matrix)
        assertTrue(matrix[9] < -0.2f)
    }

    // endregion
    // region The same as iOS, the model, the wiring

    @Test fun theNumbersAreIosOwn() {
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/SantaFlight.swift").readText()
        for (line in listOf(
            "firstHour = ${engine.SHOW_HOUR}",
            "every: Double = ${engine.SHOW_EVERY}\n",
            "homeEvery: Double = 1_200",
            "speed: Float = ${engine.SPEED.toInt()}\n",
            "cruise: Float = ${engine.CRUISE.toInt()}\n",
            "clearance: Float = ${engine.CLEARANCE.toInt()}\n",
            "reach: Float = 3_600",
            "(latitude: 66.575540, longitude: 25.850844)",
        )) assertTrue(line, ios.contains(line))
        assertEquals(1_200L, engine.QUIET_EVERY)
        assertEquals(3_600.0, engine.REACH, 0.0)
        assertEquals(66.575540, engine.HOME_LATITUDE, 0.0)
        assertEquals(25.850844, engine.HOME_LONGITUDE, 0.0)
    }

    private val packed: ByteArray by lazy {
        File(StringsAndWiringTestSources.mainDir().parentFile!!.parentFile, "build/generated/santaSleigh/${SantaSleighMesh.ASSET}").readBytes()
    }

    @Test fun theModelIsTheStudiosSleigh_facingAhead_standingOnItsRunners() {
        val mesh = SantaSleighMesh.decode(packed)!!
        assertEquals(7_812 * 3, mesh.vertexCount)
        assertEquals(mesh.vertexCount, mesh.indexCount)
        assertEquals(16.66f, mesh.maxX - mesh.minX, 0.01f)
        assertEquals(0f, mesh.minY, 0.001f)
        assertEquals(2.68f, mesh.maxY, 0.01f)
        assertEquals(0.98f, mesh.maxZ, 0.001f)
        // Each face's normal, as the shader takes it from the quaternion, is its corners' own.
        val vertices = mesh.vertices
        var noseX = Float.NEGATIVE_INFINITY
        var lanternZ = 0f
        for (face in 0 until mesh.vertexCount step 3) {
            fun float(corner: Int, axis: Int) = vertices.getFloat((face + corner) * 36 + axis * 4)
            val a = FloatArray(3) { float(1, it) - float(0, it) }
            val b = FloatArray(3) { float(2, it) - float(0, it) }
            val n = floatArrayOf(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
            val size = sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
            val q = FloatArray(4) { vertices.getShort(face * 36 + 12 + it * 2) / 32_767f }
            val seen = floatArrayOf(2 * (q[0] * q[2] + q[3] * q[1]), 2 * (q[1] * q[2] - q[3] * q[0]), 1 - 2 * (q[0] * q[0] + q[1] * q[1]))
            assertEquals(1f, (seen[0] * n[0] + seen[1] * n[1] + seen[2] * n[2]) / size, 1e-3f)
            if (vertices.getInt(face * 36 + 32) == 4) {
                noseX = maxOf(noseX, float(0, 0))
                if (float(0, 0) < 0) lanternZ = float(0, 2)
            }
        }
        // iOS's `Model.nose` (8.28 ahead) and `Model.lantern` (0.64 to the left).
        assertEquals(8.28f, noseX, 0.15f)
        assertEquals(-0.64f, lanternZ, 0.2f)
    }

    @Test fun bytesThatAreNoSleigh_giveNone() {
        assertNull(SantaSleighMesh.decode(ByteArray(0)))
        assertNull(SantaSleighMesh.decode(ByteArray(3)))
        assertNull(SantaSleighMesh.decode(ByteArray(64) { -1 }))
        assertNull(SantaSleighMesh.decode(packed.copyOf(packed.size - 1)))
        assertNull(SantaSleighMesh.decode(packed.copyOf().also { it[it.size - 1] = 99 }))
        assertNull(SantaSleighMesh.decode(packed.copyOf().also { it[it.size - 2] = -1; it[it.size - 3] = -1 }))
    }

    @Test fun thePaintsAreIosSleighs() {
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DReindeer.swift").readText()
        val names = Regex("static let meshPalette: \\[UInt32] = \\[(.*?)]", RegexOption.DOT_MATCHES_ALL).find(ios)!!.groupValues[1]
            .split(',').map { it.trim().removePrefix("Map3DPalette.") }.filter { it.isNotEmpty() }
        assertEquals(
            listOf("arcade", "terrazzo", "trunk", "antler", "dark", "mtrRed", "platformEdge", "sidewalk", "plaza", "timber", "canopy", "lantern", "tunnelLamp"),
            names,
        )
        assertTrue(ios.contains("palette[0] = Map3DPalette.trunk") && ios.contains("palette[2] = antler"))
        assertEquals(names.size, SantaSleighMesh.PALETTE.size)
    }

    @Test fun itIsWiredIn_soThatTheRestOfTheYearCostsNothing() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        // The clock is read in a coroutine that sleeps, only while the map shows; a frame without a sleigh stops at once.
        val effect = map.substring(map.indexOf("// Decision 1973: Santa's sleigh over Christmas."), map.indexOf("LaunchedEffect(controller, renderTier, runtimeGuard)"))
        assertTrue(effect.contains("repeatOnLifecycle(Lifecycle.State.STARTED)"))
        assertTrue(effect.contains("ChristmasSleighEngine.moment(now, zone, !ValueAnimator.areAnimatorsEnabled())"))
        assertTrue(effect.contains("delay(ChristmasSleighEngine.millisUntilNextLook("))
        assertTrue(effect.indexOf("moment != null && controller.mayFlySleigh()") < effect.indexOf("assets.open(SantaSleighMesh.ASSET)"))
        val move = map.substring(map.indexOf("private fun moveSleigh("), map.indexOf("private fun setupSurface()"))
        assertTrue(move.contains("{\n        val track = sleighTrack ?: return\n"))
        assertTrue(move.contains("if (pose == null) return endSleigh()"))
        assertTrue(map.contains("if (!destroyed) scene.remove(sleighEntity)"))
        assertTrue("another map ends it", map.contains("controller.keepSleighOver(it)"))
        val may = map.substring(map.indexOf("fun mayFlySleigh()"), map.indexOf("fun loadSleigh("))
        for (guard in listOf("lowPowerMode", "memoryDegraded", "isSavingPower(powerSaveMode")) assertTrue(guard, may.contains(guard))
        // It asks for no more frames than the map draws anyway, takes no touch, and goes with the map.
        assertEquals(-1, map.substring(map.indexOf("fun mayFlySleigh()"), map.indexOf("private fun setupSurface()")).indexOf("framePacer"))
        assertTrue(map.contains("destroyEntityIfAlive(sleighEntity)"))
        assertNotEquals(-1, map.indexOf("moveSleigh(frameTimeNanos)"))
    }

    // endregion
}
