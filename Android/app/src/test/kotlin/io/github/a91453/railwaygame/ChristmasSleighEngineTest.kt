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
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1973: when Santa's sleigh flies, the way it takes, its model, and that it costs nothing the rest of the year. Decision 2021: its clock. */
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
            "2026-11-30T23:59:59" to Season.OFF,
            "2026-12-01T00:00:00" to Season.QUIET,
            "2026-12-23T23:59:59" to Season.QUIET,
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
        assertEquals("the eve before the show's is a quiet day", Moment(54, 0.0, false), moment("2026-12-23T18:00:00"))
        assertEquals(Moment(0, 0.0, false), moment("2026-12-01T00:00:00"))
        assertNull(moment("2026-11-30T23:59:59"))
    }

    @Test fun withReduceMotion_noneFliesAtAll() {
        for (time in listOf("2026-12-24T18:00:00", "2026-12-25T12:00:00", "2027-01-02T00:00:00")) {
            assertNotNull(engine.moment(at(time), taipei, reduceMotion = false))
            assertNull(engine.moment(at(time), taipei, reduceMotion = true))
        }
    }

    @Test fun withTheDecorationsOff_noneFliesAtAll_andTheyAreOnUnlessSaid() {
        for (time in listOf("2026-12-01T00:00:00", "2026-12-24T18:00:00", "2026-12-25T12:00:00", "2027-01-06T23:59:59")) {
            assertNotNull(engine.moment(at(time), taipei, reduceMotion = false, switchedOn = true))
            assertEquals(engine.moment(at(time), taipei, false, switchedOn = true), engine.moment(at(time), taipei, false))
            for (reduce in listOf(false, true)) assertNull(engine.moment(at(time), taipei, reduce, switchedOn = false))
        }
        assertNull("nor does the switch bring one out of season", engine.moment(at("2026-11-30T23:59:59"), taipei, false, switchedOn = true))
    }

    @Test fun theClockIsLookedAtAgain_whenTheNextPassBegins_andSeldomOutOfSeason() {
        fun wait(time: String) = engine.millisUntilNextLook(at(time), taipei)
        assertEquals(1_800_000L, wait("2026-07-01T12:00:00"))
        assertEquals("the season's first midnight", 60_000L, wait("2026-11-30T23:59:00"))
        assertEquals("a quiet day into the eve", 60_000L, wait("2026-12-23T23:59:00"))
        assertEquals("the show, not the quiet pass at 18:00 of the day", 30_000L, wait("2026-12-24T17:59:30"))
        assertEquals(360_000L, wait("2026-12-24T18:00:00"))
        assertEquals(1_000L, wait("2026-12-25T23:59:59"))
        assertEquals(1_110_000L, wait("2027-01-03T10:01:30"))
        // From any moment, each look comes at the start of a pass, and none is missed.
        for (zone in zones) {
            var now = at("2026-11-30T22:10:00", zone)
            val end = at("2027-01-07T00:00:00", zone)
            var passes = 0
            while (now < end) {
                val moment = engine.moment(now, zone, false)
                if (moment != null) { passes += 1; assertEquals(0.0, moment.seconds, 0.0) }
                val next = now + engine.millisUntilNextLook(now, zone)
                assertTrue(next > now)
                now = next
            }
            // 72 a day for 23 days, 54 before the show on the 24th, 300 of the show, 72 a day for twelve days.
            assertEquals(zone.id, 23 * 72 + 54 + 300 + 12 * 72, passes)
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
    // region Decision 2021: the pause and the speed

    private val frame = 20_000_000L
    private val bootNanos = 987_654_321_000_000L

    /** Steps [clock] on over frames 20 ms apart; gives it and the last frame's time. */
    private fun fly(clock: SleighFlightClock, from: Long, frames: Int, speed: Double = 1.0, paused: Boolean = false): Pair<SleighFlightClock, Long> {
        var now = from
        var at = clock
        repeat(frames) {
            now += frame
            at = at.step(now, paused, speed, true)
        }
        return at to now
    }

    /** A clock with its first frame behind it, at [bootNanos]. */
    private fun flying(seconds: Double = 0.0) = SleighFlightClock.start(seconds).step(bootNanos, false, 1.0, true)

    @Test fun atOneTimes_itFliesByTheSecond_andTheFirstFrameAddsNothing() {
        val first = flying()
        assertTrue(first.isFlying)
        assertEquals(0.0, first.elapsedSeconds, 0.0)
        assertEquals(frame / 1e9, fly(first, bootNanos, 1).first.elapsedSeconds, 1e-12)
        val minute = fly(first, bootNanos, 60 * 50).first
        assertEquals(60.0, minute.elapsedSeconds, 1e-9)
        // The same way as by the device's clock.
        val track = track()
        val pose = minute.pose(track)!!
        assertEquals(0.0, hypot(pose.x - track.pose(60.0)!!.x, pose.z - track.pose(60.0)!!.z), 1e-6)
        // A pass joined on its way goes on from there.
        assertEquals(43.0, fly(flying(42.0), bootNanos, 50).first.elapsedSeconds, 1e-9)
    }

    @Test fun whilePaused_itStandsWhereItIs_andIsStillDrawn() {
        val (before, now) = fly(flying(), bootNanos, 500)
        var paused = before
        for (index in 1..3_600) {
            paused = paused.step(now + index * frame, true, 10.0, true)
            assertEquals(before.elapsedSeconds, paused.elapsedSeconds, 0.0)
        }
        assertTrue(paused.isFlying)
        val track = track()
        assertEquals(before.pose(track), paused.pose(track))
        assertNotNull(paused.pose(track))
    }

    @Test fun afterAMinutesPause_itGoesOnFromThere_withNoLeap() {
        val (before, now) = fly(flying(), bootNanos, 500)
        val minute = 60_000_000_000L
        // The map may draw all through the pause, or once and then not at all.
        val drawn = fly(before, now, 3_000, paused = true)
        assertEquals(now + minute, drawn.second)
        val once = before.step(now + frame, true, 1.0, true)
        for (paused in listOf(drawn.first, once)) {
            val resumed = paused.step(now + minute + frame, false, 1.0, true)
            assertEquals("the frame it goes on", before.elapsedSeconds, resumed.elapsedSeconds, 0.0)
            val next = resumed.step(now + minute + 2 * frame, false, 1.0, true)
            assertEquals("and the one after", before.elapsedSeconds + frame / 1e9, next.elapsedSeconds, 1e-12)
        }
    }

    @Test fun aGameThatStandsStillBySpeed_isPausedToo() {
        val (before, now) = fly(flying(), bootNanos, 500)
        for (speed in listOf(0.0, -0.0, -1.0, -10.0, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            assertEquals("$speed", 0.0, SleighFlightClock.flightRate(speed), 0.0)
            val still = before.step(now + frame, false, speed, true)
            assertTrue(still.isFlying)
            assertEquals("$speed", before.elapsedSeconds, still.elapsedSeconds, 0.0)
            val resumed = still.step(now + 60_000_000_000L, false, 1.0, true)
            assertEquals("$speed", before.elapsedSeconds, resumed.elapsedSeconds, 0.0)
        }
    }

    @Test fun fasterGames_flyItFaster_upToTwoAndAHalfTimes() {
        assertEquals(2.5, SleighFlightClock.MAX_SLEIGH_SPEED_MULTIPLIER, 0.0)
        val rates = mapOf(0.5 to 0.5, 1.0 to 1.0, 2.0 to 2.0, 2.49 to 2.49, 2.5 to 2.5, 2.51 to 2.5, 10.0 to 2.5, 60.0 to 2.5, 600.0 to 2.5, Double.MAX_VALUE to 2.5)
        for ((speed, rate) in rates) {
            assertEquals("$speed", rate, SleighFlightClock.flightRate(speed), 0.0)
            assertEquals("$speed", 10 * rate, fly(flying(), bootNanos, 500, speed).first.elapsedSeconds, 1e-9)
        }
        // The game's own speeds, as the chips give them: 1x as it was, the others at the most.
        assertEquals(listOf(0.0, 1.0, 2.5, 2.5, 2.5), Speed.entries.map { SleighFlightClock.flightRate(it.tenthsPerTick.toDouble()) })
        // Changing the speed on the way changes how fast it goes, not where it is.
        val (slow, now) = fly(flying(), bootNanos, 500)
        val fast = slow.step(now + frame, false, 10.0, true)
        assertEquals(slow.elapsedSeconds + 2.5 * frame / 1e9, fast.elapsedSeconds, 1e-12)
    }

    @Test fun aStall_addsAQuarterOfASecondAtMost() {
        assertEquals(0.25, SleighFlightClock.MAX_FRAME_DT_SECONDS, 0.0)
        val clock = flying(10.0)
        fun after(nanos: Long, speed: Double = 1.0) = clock.step(bootNanos + nanos, false, speed, true).elapsedSeconds - 10.0
        assertEquals(0.249, after(249_000_000L), 1e-9)
        assertEquals(0.25, after(250_000_000L), 1e-9)
        assertEquals(0.25, after(251_000_000L), 1e-9)
        assertEquals("five seconds", 0.25, after(5_000_000_000L), 1e-9)
        assertEquals("the speed is on top", 0.625, after(5_000_000_000L, 10.0), 1e-9)
        // The rest of the stall is let go, not owed.
        val stalled = clock.step(bootNanos + 5_000_000_000L, false, 1.0, true)
        assertEquals(10.27, stalled.step(bootNanos + 5_000_000_000L + frame, false, 1.0, true).elapsedSeconds, 1e-9)
    }

    @Test fun timeThatGoesBackOrStandsStill_addsNothing() {
        val clock = flying(10.0)
        assertEquals(10.0, clock.step(bootNanos, false, 1.0, true).elapsedSeconds, 0.0)
        for (back in listOf(1L, frame, 5_000_000_000L, bootNanos, 2 * bootNanos)) {
            val behind = clock.step(bootNanos - back, false, 10.0, true)
            assertTrue(behind.isFlying)
            assertEquals(10.0, behind.elapsedSeconds, 0.0)
            // It goes on at once by the new time.
            assertEquals(10.02, behind.step(bootNanos - back + frame, false, 1.0, true).elapsedSeconds, 1e-9)
        }
        // The two ends of a Long, either way round.
        val lowest = SleighFlightClock.start(10.0).step(Long.MIN_VALUE, false, 1.0, true)
        assertEquals(10.25, lowest.step(Long.MAX_VALUE, false, 1.0, true).elapsedSeconds, 1e-9)
        val highest = SleighFlightClock.start(10.0).step(Long.MAX_VALUE, false, 1.0, true)
        assertEquals(10.0, highest.step(Long.MIN_VALUE, false, 1.0, true).elapsedSeconds, 0.0)
    }

    @Test fun withTheDecorationsOff_itIsGoneAtOnce_andDoesNotComeBackByItself() {
        val (clock, now) = fly(flying(), bootNanos, 500)
        val track = track()
        for (paused in listOf(false, true)) for (speed in listOf(1.0, 0.0, Double.NaN)) {
            val off = clock.step(now + frame, paused, speed, false)
            assertFalse(off.isFlying)
            assertEquals(0.0, off.elapsedSeconds, 0.0)
            assertNull(off.pose(track))
            val on = off.step(now + 2 * frame, false, 1.0, true).step(now + 3 * frame, false, 1.0, true)
            assertFalse(on.isFlying)
            assertEquals(0.0, on.elapsedSeconds, 0.0)
        }
        // A pass already over is set back as well.
        val over = fly(flying(ChristmasSleighEngine.SECONDS - 0.01), bootNanos, 1).first
        assertEquals(0.0, over.step(now, false, 1.0, false).elapsedSeconds, 0.0)
    }

    @Test fun aWholePass_endsByItself_andNeverRunsPastItsEnd() {
        val track = track()
        for ((speed, rate) in listOf(1.0 to 1.0, 10.0 to 2.5)) {
            var clock = flying()
            var now = bootNanos
            var frames = 0
            var before = -1.0
            while (clock.isFlying) {
                assertTrue(clock.elapsedSeconds > before && clock.elapsedSeconds < engine.SECONDS)
                assertNotNull(clock.pose(track))
                before = clock.elapsedSeconds
                now += frame
                clock = clock.step(now, false, speed, true)
                frames += 1
                assertTrue("it ends", frames < 20_000)
            }
            assertEquals(engine.SECONDS / rate, frames * frame / 1e9, 0.021)
            assertEquals(engine.SECONDS, clock.elapsedSeconds, 0.0)
            assertNull(clock.pose(track))
            val later = fly(clock, now, 100, speed).first
            assertFalse(later.isFlying)
            assertEquals(engine.SECONDS, later.elapsedSeconds, 0.0)
        }
        // Landing on the end exactly is the end.
        val last = SleighFlightClock.start(engine.SECONDS - 0.25).step(0L, false, 1.0, true)
        assertFalse(last.step(1_000_000_000L, false, 1.0, true).isFlying)
    }

    @Test fun aPassBegunOutsideItself_orAtNoNumber_isNone() {
        for (bad in listOf(-0.001, engine.SECONDS, engine.SECONDS + 1, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)) {
            val none = SleighFlightClock.start(bad)
            assertFalse("$bad", none.isFlying)
            assertEquals("$bad", 0.0, none.elapsedSeconds, 0.0)
        }
        assertTrue(SleighFlightClock.start(0.0).isFlying)
        assertTrue(SleighFlightClock.start(engine.SECONDS - 0.001).isFlying)
        // Before its first frame it is drawn where it begins.
        assertEquals(track().pose(12.0), SleighFlightClock.start(12.0).pose(track()))
    }

    @Test fun whateverTheFramesAre_theFlightIsTheSameTwice_andStaysInItsPass() {
        fun run(seed: Int): List<Double> {
            val random = java.util.Random(seed.toLong())
            val speeds = listOf(0.0, 1.0, 10.0, 60.0, 600.0, -3.0, Double.NaN, Double.POSITIVE_INFINITY)
            var now = bootNanos
            var clock = SleighFlightClock.start()
            return List(3_000) {
                now += (random.nextInt(900) - 100) * 1_000_000L
                val next = clock.step(now, random.nextInt(4) == 0, speeds[random.nextInt(speeds.size)], true)
                assertTrue(next.elapsedSeconds.isFinite() && next.elapsedSeconds <= engine.SECONDS)
                assertTrue(next.elapsedSeconds - clock.elapsedSeconds in 0.0..0.625 + 1e-9)
                clock = next
                next.elapsedSeconds
            }
        }
        for (seed in 1..20) assertEquals(run(seed), run(seed))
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
            "moment(at date: Date, switchedOn: Bool = true,",
        )) assertTrue(line, ios.contains(line))
        // Decision 2102: the event's own days, and its switch.
        val event = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/WinterEvent.swift").readText()
        for (line in listOf("weekStarts = [${engine.FIRST_DAY}, ", "lastJanuaryDay = ${engine.LAST_DAY}\n")) assertTrue(line, event.contains(line))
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
