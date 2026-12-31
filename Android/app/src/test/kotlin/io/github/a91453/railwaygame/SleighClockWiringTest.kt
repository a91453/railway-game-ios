package io.github.a91453.railwaygame

import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.hypot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2032: the 3D map's sleigh goes by the game's pause and speed (decision 2021's clock), not the device's. */
class SleighClockWiringTest {
    private val engine = ChristmasSleighEngine
    private val taipei = ZoneId.of("Asia/Taipei")
    private fun at(text: String): Long = LocalDateTime.parse(text).atZone(taipei).toInstant().toEpochMilli()

    /** The show's own hours: a pass every six minutes from here on. */
    private val evening = at("2026-12-25T20:00:00")
    private val paused = Speed.PAUSED.tenthsPerTick
    private val one = Speed.X1.tenthsPerTick
    private val ten = Speed.X10.tenthsPerTick

    /**
     * The map without its Filament: [look] is what its coroutine asks when a
     * pass begins or the map comes back, [frames] what it draws. The device's
     * clock [now] runs all the while.
     */
    private inner class MapModel(var now: Long = evening) {
        val flight = SleighMapFlight()
        var track: ChristmasSleighEngine.Track? = null
        var pose: ChristmasSleighEngine.Pose? = null
        var tenths = one
        var festive = true
        var reduceMotion = false
        var begun = 0

        fun look() {
            val moment = engine.moment(now, taipei, reduceMotion) ?: return
            if (!flight.mayBegin(now, moment, tenths)) return
            track = engine.track(moment, 1_000.0, -500.0, 25.04, 121.5, 0.0) { _, _ -> 6.0 }!!
            flight.begin(now, moment, tenths)
            begun += 1
        }

        fun heldBack() = flight.isHeldBack(now, engine.moment(now, taipei, reduceMotion)!!, tenths)

        /** One frame, [millis] after the last. */
        fun frame(millis: Long = 20): ChristmasSleighEngine.Pose? {
            now += millis
            val way = track ?: return null
            pose = flight.step(way, now * 1_000_000L, tenths, festive, reduceMotion)
            if (pose == null) {
                track = null
                flight.end()
            }
            return pose
        }

        fun frames(seconds: Int) = repeat(seconds * 50) { frame() }

        /** A sleigh [seconds] into its pass at 1x, its first frame behind it. */
        fun flying(seconds: Int): MapModel {
            look()
            frame()
            frames(seconds)
            assertNotNull(pose)
            return this
        }
    }

    private fun apart(a: ChristmasSleighEngine.Pose, b: ChristmasSleighEngine.Pose) = hypot(a.x - b.x, a.z - b.z)

    // region The pause

    @Test
    fun whilePaused_itStandsWhereItIs_andIsStillDrawn() {
        val map = MapModel().flying(30)
        val before = map.pose!!
        map.tenths = paused
        repeat(3_000) { assertEquals(before, map.frame()) }
        assertTrue(map.flight.isFlying)
    }

    @Test
    fun afterAMinutesPause_itGoesOnFromThere_withNoLeap() {
        // Drawn all through the pause, once and then not at all, or not even once.
        for (drawn in listOf(3_000, 1, 0)) {
            val map = MapModel().flying(30)
            val before = map.pose!!
            map.tenths = paused
            repeat(drawn) { map.frame() }
            map.now += 60_000L - drawn * 20L
            map.tenths = one
            val resumed = map.frame()!!
            if (drawn > 0) {
                assertEquals("the frame it goes on only sets the time", before, resumed)
                assertEquals("and the next flies on", engine.SPEED * 0.02, apart(resumed, map.frame()!!), 1e-6)
            } else {
                assertEquals("a gap no frame saw is a stall", engine.SPEED * SleighFlightClock.MAX_FRAME_DT_SECONDS, apart(before, resumed), 1e-6)
            }
        }
    }

    @Test
    fun pausedAgainAndAgain_itFliesOnlyTheTimeTheGameRan() {
        val still = MapModel().flying(20)
        val map = MapModel().flying(10)
        repeat(10) {
            map.tenths = paused
            map.frames(7)
            map.tenths = one
            map.frame()
            map.frames(1)
        }
        assertEquals(0.0, apart(still.pose!!, map.pose!!), 1e-6)
    }

    // endregion
    // region The device's clock does not move it

    @Test
    fun lookedAtAgainOnTheSamePass_itKeepsItsPlace() {
        for (speed in listOf(one, ten)) {
            val map = MapModel().flying(20)
            map.tenths = paused
            map.frames(40)
            map.tenths = speed
            map.frame()
            val before = map.pose!!
            // The map left for half a minute and opened again: its coroutine looks at once.
            map.now += 30_000L
            map.look()
            assertEquals("no new start", 1, map.begun)
            val back = map.frame()!!
            assertTrue("a stall's worth at most", apart(before, back) <= engine.SPEED * SleighFlightClock.MAX_FRAME_DT_SECONDS * 2.5 + 1e-6)
        }
    }

    @Test
    fun aPassFlownFast_isNotFlownAgainInItsOwnSixMinutes() {
        val map = MapModel().flying(1)
        map.tenths = ten
        map.frames(130)
        assertNull("over in two minutes", map.pose)
        assertTrue("its own time is not", engine.moment(map.now, taipei, false)!!.seconds < engine.SECONDS)
        map.look()
        assertEquals(1, map.begun)
        assertFalse(map.flight.isFlying)
        // The next one is.
        map.now = evening + engine.SHOW_EVERY * 1_000L
        map.look()
        assertEquals(2, map.begun)
    }

    @Test
    fun thePassOfTheSameNumberOnAnotherDay_isAnother() {
        val map = MapModel(at("2026-12-28T20:00:00")).flying(1)
        map.tenths = ten
        map.frames(130)
        map.now = at("2026-12-29T20:00:00")
        map.look()
        assertEquals(2, map.begun)
    }

    @Test
    fun aMapOpenedDuringAPass_findsItOnItsWay() {
        val map = MapModel(evening + 100_500L)
        map.look()
        val pose = map.frame()!!
        assertEquals(0.0, apart(map.track!!.pose(100.5)!!, pose), 1e-6)
        // Not once it has gone: the last seconds of the six minutes have none.
        val late = MapModel(evening + 305_000L)
        late.look()
        assertEquals(0, late.begun)
    }

    // endregion
    // region The speed

    @Test
    fun fasterGames_flyItFaster_upToTwoAndAHalfTimes() {
        fun flown(tenths: Int): Double {
            val map = MapModel().flying(5)
            val before = map.pose!!
            map.tenths = tenths
            map.frames(10) // Still on the straight way in, so as the crow flies.
            return apart(before, map.pose!!)
        }
        assertEquals("1x as it was", 400.0, flown(one), 1e-6)
        assertEquals(800.0, flown(2), 1e-6)
        for (speed in listOf(Speed.X10, Speed.X60, Speed.X600)) assertEquals("$speed", 1_000.0, flown(speed.tenthsPerTick), 1e-6)
        assertEquals(0.0, flown(paused), 0.0)
        // Changing it changes how fast it goes, not where it is.
        val map = MapModel().flying(5)
        val before = map.pose!!
        map.tenths = ten
        assertEquals(engine.SPEED * 0.02 * 2.5, apart(before, map.frame()!!), 1e-6)
    }

    // endregion
    // region When none sets off

    @Test
    fun whileOneIsOnItsWay_theNextDoesNotTakeItsPlace() {
        val map = MapModel().flying(100)
        val way = map.track
        val before = map.pose!!
        map.tenths = paused
        map.frames(270)
        assertEquals("the next pass's time has come", 1, engine.moment(map.now, taipei, false)!!.pass - engine.moment(evening, taipei, false)!!.pass)
        map.look()
        map.tenths = one
        map.frame()
        map.look()
        assertEquals(1, map.begun)
        assertTrue(way === map.track)
        assertEquals(before, map.pose)
        assertFalse("nor is one waited for", map.heldBack())
    }

    @Test
    fun inAPausedGame_noneSetsOff_andThePassIsStillThereOnceItRuns() {
        val map = MapModel()
        map.tenths = paused
        map.look()
        assertEquals(0, map.begun)
        assertFalse(map.flight.isFlying)
        assertTrue("so it is looked at again soon", map.heldBack())
        map.now += 20_000L
        map.tenths = one
        assertFalse(map.heldBack())
        map.look()
        assertEquals(1, map.begun)
        // begin() asks for itself too.
        val flight = SleighMapFlight()
        flight.begin(evening, engine.moment(evening, taipei, false)!!, paused)
        assertFalse(flight.isFlying)
    }

    @Test
    fun pausedWithNothingLeftToFly_nothingIsWaitedFor() {
        val late = MapModel(evening + 305_000L)
        late.tenths = paused
        assertFalse("the pass has gone", late.heldBack())
        val flown = MapModel().flying(1)
        flown.festive = false
        flown.frame()
        flown.tenths = paused
        assertFalse("the pass was flown", flown.heldBack())
    }

    // endregion
    // region The switch and Reduce Motion

    @Test
    fun withTheDecorationsOffOrLessMotion_itIsGoneAtOnce_andBackAtNought() {
        for (reduce in listOf(false, true)) for (still in listOf(false, true)) {
            val map = MapModel().flying(30)
            if (still) map.tenths = paused
            if (reduce) map.reduceMotion = true else map.festive = false
            assertNull(map.frame())
            assertFalse(map.flight.isFlying)
            // On again: not this pass from where it was, but the next from its beginning.
            map.reduceMotion = false
            map.festive = true
            map.tenths = one
            map.look()
            assertEquals("reduce $reduce, still $still", 1, map.begun)
            map.now = evening + engine.SHOW_EVERY * 1_000L
            map.look()
            assertEquals(0.0, apart(map.track!!.pose(0.0)!!, map.frame()!!), 1e-6)
        }
    }

    @Test
    fun endedWithNoFrameDrawn_itIsGoneToo() {
        val map = MapModel().flying(30)
        map.flight.end()
        assertFalse(map.flight.isFlying)
        assertNull(map.frame())
    }

    @Test
    fun aWholeEvening_neverLeapsWhateverThePlayerPresses() {
        val map = MapModel()
        val speeds = Speed.entries.map { it.tenthsPerTick }
        var last: ChristmasSleighEngine.Pose? = null
        var way: ChristmasSleighEngine.Track? = null
        var seen = 0
        for (index in 0 until 3_600 * 10) {
            if (index % 170 == 0) map.tenths = speeds[(index / 170 * 7) % speeds.size]
            if (index % 20 == 0) map.look()
            val pose = map.frame(100)
            if (pose != null && last != null && way === map.track) {
                assertTrue("frame $index", apart(last, pose) <= engine.SPEED * 0.1 * 2.5 + 1e-6)
                assertTrue(abs(pose.y - last.y) == 0.0)
                seen += 1
            }
            last = pose
            way = map.track
        }
        assertTrue("$seen", seen > 10_000)
        assertTrue("${map.begun}", map.begun >= 3)
    }

    // endregion
    // region What only a device can run, held by its source

    private val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
    private fun body(from: String): String {
        assertTrue(from, map.contains(from))
        return map.substringAfter(from).substringBefore("\n    }\n")
    }

    @Test
    fun eachFrame_stepsTheClock_byTheWorldsOwnSpeed() {
        val move = body("private fun moveSleigh(")
        for (part in listOf(
            "sleighFlight.step(", "track, frameTimeNanos, sleighTenthsPerTick,",
            "festiveDecorationsEnabled = festiveDecorations, reduceMotion = !ValueAnimator.areAnimatorsEnabled(),",
        )) assertTrue(part, move.contains(part))
        assertEquals("once a frame", 1, Regex("""[^n] moveSleigh\(frameTimeNanos\)""").findAll(map).count())
        assertTrue(map.contains("private val sleighTenthsPerTick: Int get() = latestFrame?.tenthsPerTick ?: Speed.PAUSED.tenthsPerTick"))
        assertTrue(map.contains("LaunchedEffect(controller, frameFlow) {\n        frameFlow.collect { controller.updateFrame(it) }"))
        // And that is the player's own: the pause button and the speed chips.
        assertTrue(StringsAndWiringTestSources.source("GameScreen.kt").contains("frameFlow = session.frame,"))
        assertTrue(StringsAndWiringTestSources.source("GameSession.kt").contains("tenthsPerTick = speed.tenthsPerTick,"))
    }

    @Test
    fun theDevicesClock_neverSetsWhereItIs() {
        val sleigh = map.substring(map.indexOf("fun loadSleigh("), map.indexOf("private fun setupSurface()"))
        for (clock in listOf("nanoTime", "currentTimeMillis", "elapsedRealtime", "track.pose(")) assertFalse(clock, sleigh.contains(clock))
        assertFalse(map.contains("sleighStartNanos"))
        assertFalse(map.contains("sleighMoment"))
    }

    @Test
    fun aPass_setsOffOnlyWhenItMay_andIsWaitedForInAPause() {
        val fly = body("    fun flySleigh(")
        val asked = fly.indexOf("if (!sleighFlight.mayBegin(epochMillis, moment, sleighTenthsPerTick)) return")
        val track = fly.indexOf("sleighTrack = ChristmasSleighEngine.track(")
        val begun = fly.indexOf("sleighFlight.begin(epochMillis, moment, sleighTenthsPerTick)")
        assertNotEquals(-1, asked)
        assertTrue("$asked, $track, $begun", asked < track && track < begun && begun < fly.indexOf("scene.addEntity(sleighEntity)"))
        assertTrue(map.contains("!destroyed && sleighFlight.isHeldBack(epochMillis, moment, sleighTenthsPerTick)"))

        val effect = map.substringAfter("// Decision 1973: Santa's sleigh over Christmas.").substringBefore("LaunchedEffect(controller, renderTier, runtimeGuard)")
        val held = effect.indexOf("if (controller.isSleighHeldBack(now, moment)) {")
        assertTrue("only when it may fly at all", held > effect.indexOf("moment != null && controller.mayFlySleigh()"))
        val wait = effect.substring(held).substringBefore("}")
        assertTrue(wait, wait.contains("delay(2_000L)") && wait.contains("continue"))
        assertTrue("before anything is loaded", held < effect.indexOf("assets.open(SantaSleighMesh.ASSET)"))
        assertTrue(effect.contains("controller.flySleigh(now, moment, "))
    }

    @Test
    fun whateverEndsIt_setsTheClockBack() {
        val end = body("private fun endSleigh(")
        for (gone in listOf("sleighTrack = null", "sleighFlight.end()", "scene.remove(sleighEntity)")) assertTrue(gone, end.contains(gone))
        for (from in listOf("fun setFestiveDecorations(", "fun keepSleighOver(", "private fun moveSleigh(")) {
            assertTrue(from, body(from).contains("endSleigh()"))
        }
    }

    // endregion
}
