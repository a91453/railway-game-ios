package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin

/**
 * Decision 1883: the 3D map draws less often while nothing on it moves, while
 * a panel covers it and while the phone is hot or saving power, and is back at
 * the full rate at the first refresh after a touch.
 */
class Map3DFramePacerTest {
    /** A display of [hz] refreshes, and what the map tells the pacer at each. */
    private class Display(val hz: Float) {
        val pacer = Map3DFramePacer()
        var following = false
        var paused = false
        var covered = false
        var saving = false
        var lowPowerTier = false
        var x = 0.0
        var yaw = -32.0
        var now = 5_000_000_000L
        private var refresh = 0L

        /** One refresh; whether it was drawn. */
        fun refresh(): Boolean {
            refresh += 1
            now = 5_000_000_000L + (refresh * 1_000_000_000.0 / hz).toLong()
            pacer.observeCamera(now, x, 24.0, 125.0, yaw, 27.0, 580.0)
            return pacer.isFrameDue(now, hz, following, paused, covered, saving, lowPowerTier)
        }

        /** On to the next refresh that is drawn. */
        fun runToAFrame() {
            var drawn = false
            while (!drawn) drawn = refresh()
        }

        /** Frames drawn in [seconds]. */
        fun run(seconds: Double): Int = (0 until (seconds * hz).toInt()).count { refresh() }
    }

    private fun fps(
        touched: Boolean = false, moving: Boolean = false, paused: Boolean = false,
        covered: Boolean = false, saving: Boolean = false, lowPower: Boolean = false, following: Boolean = false,
    ) = Map3DFrameRates.targetFps(touched, moving, following, paused, covered, saving, lowPower)

    // MARK: The rates

    @Test
    fun theFullRate_whileTheCameraMoves_followsATrain_orTheMapIsTouched() {
        assertEquals(60, fps(moving = true))
        assertEquals(60, fps(touched = true))
        assertEquals(60, fps(following = true))
        assertEquals(60, fps(moving = true, paused = true))
        assertEquals(60, fps(touched = true, paused = true))
    }

    @Test
    fun aRunningGameUnderACameraAtRest_is30() {
        assertEquals(30, fps())
        // Following does not lift what a panel, the heat or the low-power tier holds down.
        assertEquals(30, fps(following = true, covered = true))
        assertEquals(30, fps(following = true, saving = true))
        assertEquals(30, fps(following = true, lowPower = true))
    }

    @Test
    fun pausedAndAtRest_is20_and15BehindAPanel() {
        assertEquals("a followed train stands still too", 20, fps(paused = true, following = true))
        assertEquals(20, fps(paused = true))
        assertEquals(20, fps(paused = true, saving = true))
        assertEquals(20, fps(paused = true, lowPower = true))
        assertEquals(15, fps(paused = true, covered = true))
        assertEquals(15, fps(paused = true, covered = true, saving = true, lowPower = true))
    }

    @Test
    fun coveredOrSavingPower_is30_butATouchIsStillAnsweredAt60() {
        for ((covered, saving) in listOf(true to false, false to true, true to true)) {
            assertEquals(30, fps(covered = covered, saving = saving))
            assertEquals(30, fps(moving = true, covered = covered, saving = saving))
            assertEquals(60, fps(touched = true, covered = covered, saving = saving))
            assertEquals(60, fps(touched = true, paused = true, covered = covered, saving = saving))
        }
    }

    @Test
    fun theLowPowerTier_neverGoesOver30_asBefore() {
        for (touched in listOf(false, true)) for (moving in listOf(false, true)) for (paused in listOf(false, true)) {
            assertTrue(fps(touched = touched, moving = moving, paused = paused, lowPower = true) <= 30)
        }
        assertEquals(30, fps(touched = true, lowPower = true))
    }

    @Test
    fun savingPower_isThePowerSaver_orModerateHeatAndWorse() {
        assertFalse(Map3DFrameRates.isSavingPower(false, ThermalLevel.NONE))
        assertFalse(Map3DFrameRates.isSavingPower(false, ThermalLevel.LIGHT))
        for (level in ThermalLevel.entries.filter { it.code >= 2 }) {
            assertTrue(level.name, Map3DFrameRates.isSavingPower(false, level))
        }
        assertTrue(Map3DFrameRates.isSavingPower(true, ThermalLevel.NONE))
    }

    // MARK: The refreshes drawn

    @Test
    fun framesAreEvenlySpaced_andNeverFewerThanAskedFor_onEveryDisplay() {
        // Hz to how many refreshes a frame takes at 60, 30, 20 and 15 frames a second.
        val expected = mapOf(
            60f to listOf(1, 2, 3, 4),
            59.94f to listOf(1, 2, 3, 4),
            90f to listOf(1, 3, 4, 6),
            120f to listOf(2, 4, 6, 8),
            144f to listOf(2, 4, 7, 9),
        )
        for ((hz, spacings) in expected) {
            for ((target, spacing) in listOf(60, 30, 20, 15).zip(spacings)) {
                val interval = Map3DFrameRates.frameIntervalNanos(target, hz)
                val period = 1_000_000_000.0 / hz
                assertTrue("$target on $hz Hz", (spacing - 1) * period < interval && interval < spacing * period)
                assertTrue("$target on $hz Hz draws too few", hz / spacing >= target * 0.99f)
            }
        }
        // A display that does not say, or says nonsense, is taken for 60 Hz.
        for (hz in listOf(0f, -1f, Float.NaN, Float.POSITIVE_INFINITY)) {
            assertEquals(Map3DFrameRates.frameIntervalNanos(20, 60f), Map3DFrameRates.frameIntervalNanos(20, hz))
        }
    }

    @Test
    fun followingATrain_isDrawnAt60_withoutATouch_evenWhileItStandsAtAStation() {
        // The camera never moves here, as at a long stop.
        assertEquals(600, Display(60f).apply { following = true }.run(10.0))
        assertEquals(600, Display(120f).apply { following = true }.run(10.0))
    }

    @Test
    fun aRunningGame_goesDownTo30_onlyAfterTheCameraRested() {
        for (hz in listOf(60f, 120f)) {
            val display = Display(hz)
            // The full rate for the 0.8 s after the last movement, then 30 a second.
            assertEquals(48, display.run(0.8))
            assertEquals(300, display.run(10.0))
            assertEquals(30, display.pacer.targetFps)
            // Let go of the map: 60 for the rest of the 0.8 s, and only then 30 again.
            display.pacer.noteTouch(display.now)
            assertTrue("$hz Hz", display.run(0.75) in 44..46)
            assertEquals(60, display.pacer.targetFps)
            display.run(0.1)
            assertEquals(30, display.pacer.targetFps)
            // Following starts: 60 from the next refresh on.
            display.following = true
            assertEquals(60, display.run(1.0))
        }
    }

    @Test
    fun aPausedGame_slowsDownOnlyAfterTheCameraRested() {
        val display = Display(60f).apply { paused = true }
        // The map just opened: 0.8 s at the full rate, then 20 a second.
        assertEquals(48, display.run(0.8))
        assertEquals(200, display.run(10.0))
        assertEquals(20, display.pacer.targetFps)
        // The game goes on, the camera still at rest.
        display.paused = false
        assertEquals(30, display.run(1.0))
    }

    @Test
    fun aTouch_isDrawnAtTheVeryNextRefresh_wheneverItComes() {
        for (hz in listOf(60f, 90f, 120f)) {
            for (wait in 0 until 20) {
                // Half of them paused behind a panel, half with the game running.
                val display = Display(hz).apply { paused = wait % 2 == 0; covered = paused }
                display.run(3.0)
                display.runToAFrame()
                repeat(wait) { display.refresh() }
                display.pacer.noteTouch(display.now + 1_000_000L)
                // Two refreshes at 120 Hz: one frame of the full rate.
                val most = if (hz == 120f) 2 else 1
                val waited = generateSequence { display.refresh() }.takeWhile { !it }.count() + 1
                assertTrue("$hz Hz, touched $wait refreshes after a frame: drawn after $waited", waited <= most)
                assertEquals(60, display.pacer.targetFps)
            }
        }
    }

    @Test
    fun aHeldFinger_keepsTheFullRate_andLettingGoGivesItBackAfterARest() {
        val display = Display(60f).apply { paused = true }
        display.run(3.0)
        var drawn = 0
        repeat(300) {
            display.pacer.noteTouch(display.now)
            if (display.refresh()) drawn += 1
        }
        assertEquals(300, drawn)
        display.run(1.0)
        assertEquals(20, display.pacer.targetFps)
    }

    @Test
    fun whateverMovesTheCamera_bringsTheFullRateBack() {
        val display = Display(60f).apply { paused = true }
        display.run(3.0)
        display.runToAFrame()
        display.x += 40.0
        assertTrue(display.refresh())
        display.run(3.0)
        display.runToAFrame()
        display.yaw += 1.0
        assertTrue(display.refresh())
        // A slow drift is movement too, however little each refresh.
        display.run(3.0)
        var drawn = 0
        repeat(120) {
            display.yaw += 0.004
            if (display.refresh()) drawn += 1
        }
        assertTrue("$drawn of 120", drawn >= 115)
        // A size change or the map opening asks for it without the camera moving.
        display.run(3.0)
        display.runToAFrame()
        display.pacer.noteMotion(display.now)
        assertTrue(display.refresh())
    }

    @Test
    fun theFramesSaved_overAMinute() {
        fun minute(set: Display.() -> Unit): Int {
            val display = Display(60f).apply(set)
            display.run(1.0)
            return display.run(60.0)
        }
        assertEquals(3_600, minute { following = true })
        assertEquals(1_800, minute { })
        assertEquals(1_800, minute { covered = true })
        assertEquals(1_800, minute { saving = true })
        assertEquals(1_200, minute { paused = true })
        assertEquals(900, minute { paused = true; covered = true })
    }

    @Test
    fun aClockThatGoesBack_drawsRatherThanWaits() {
        val pacer = Map3DFramePacer()
        fun due(now: Long) = pacer.isFrameDue(now, 60f, following = false, gamePaused = true, covered = false, savingPower = false, lowPowerTier = false)
        assertTrue(due(10_000_000_000L))
        assertFalse(due(10_010_000_000L))
        assertTrue(due(1_000_000_000L))
    }

    // MARK: The sun

    /** The sun [minutes] after a start, turning 0.25° a minute. */
    private fun sun(minutes: Double): FloatArray {
        val angle = (40.0 + 0.25 * minutes) * PI / 180.0
        return floatArrayOf(cos(angle).toFloat(), sin(angle).toFloat(), 0f)
    }

    private fun degreesBetween(hold: SunDirectionHold, to: FloatArray): Double =
        acos((hold.x.toDouble() * to[0] + hold.y * to[1] + hold.z * to[2]).coerceIn(-1.0, 1.0)) * 180.0 / PI

    @Test
    fun theSunTurnsAboutOnceAGameMinute_andIsNeverFurtherBehind() {
        val hold = SunDirectionHold()
        var turns = 0
        // An hour at ten game seconds a second, a tick each game second.
        for (second in 0 until 3_600) {
            val now = sun(second / 60.0)
            if (hold.update(now[0], now[1], now[2], 0.0, 0.0)) turns += 1
            assertTrue(degreesBetween(hold, now) <= SunDirectionHold.TURN_DEGREES + 0.02)
        }
        assertTrue("$turns turns in an hour", turns in 55..61)
    }

    @Test
    fun aStillSun_isSetOnce_evenWhenTheCameraGoesFar() {
        val hold = SunDirectionHold()
        assertTrue(hold.update(0f, 1f, 0f, 0.0, 0.0))
        repeat(100) { assertFalse(hold.update(0f, 1f, 0f, it * 900.0, 0.0)) }
    }

    @Test
    fun aFarCameraJump_bringsTheSunUpToDate_andANearOneDoesNot() {
        val hold = SunDirectionHold()
        val first = sun(0.0)
        val later = sun(0.4)
        assertTrue(hold.update(first[0], first[1], first[2], 0.0, 0.0))
        assertFalse(hold.update(later[0], later[1], later[2], 1_500.0, 0.0))
        assertEquals(first[0], hold.x, 0f)
        assertTrue(hold.update(later[0], later[1], later[2], 1_500.0, 1_500.0))
        assertEquals(later[0], hold.x, 0f)
        // From there on, distance counts from the new place.
        val last = sun(0.8)
        assertFalse(hold.update(last[0], last[1], last[2], 1_600.0, 1_500.0))
    }

    @Test
    fun aBigTurn_isTakenAtOnce_andADirectionThatIsNotANumberNever() {
        val hold = SunDirectionHold()
        assertTrue(hold.update(0f, 1f, 0f, 0.0, 0.0))
        assertFalse(hold.update(Float.NaN, 1f, 0f, 9_000.0, 0.0))
        assertEquals(1f, hold.y, 0f)
        assertTrue(hold.update(1f, 0f, 0f, 0.0, 0.0))
        assertEquals(1f, hold.x, 0f)
    }

    // MARK: The map uses them

    @Test
    fun theMap_drawsOnlyTheRefreshesDue_andTurnsTheLightOnlyWhenTheSunDoes() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("if (isFrameDue(frameTimeNanos)) renderFrame(frameTimeNanos)"))
        // Asked for again before it is decided: a refresh skipped never stops the next.
        assertTrue(map.indexOf("choreographer.postFrameCallback(this)") < map.indexOf("if (isFrameDue(frameTimeNanos)) renderFrame("))
        assertTrue(map.contains("following = currentPreset == CameraPreset3D.LIVE_TRAIN && trackedTrainId != null,"))
        assertTrue(map.contains("gamePaused = latestFrame?.tenthsPerTick == 0,"))
        assertTrue(map.contains("covered = shiftX != 0f || shiftY != 0f || !surfaceView.hasWindowFocus(),"))
        assertTrue(map.contains("lowPowerTier = lowPowerMode,"))
        // Every touch is told before what it does.
        val touch = map.substring(map.indexOf("surfaceView.setOnTouchListener"), map.indexOf("MotionEvent.ACTION_DOWN ->"))
        assertTrue(touch.contains("framePacer.noteTouch(System.nanoTime())"))
        val controller = map.substring(map.indexOf("private class FilamentTaipeiController("))
        for (moved in listOf("fun panByDp(", "fun zoomByFactor(factor: Double) {", "fun focusKeepingOrbit(", "MotionEvent.ACTION_SCROLL ->")) {
            val at = controller.substring(controller.indexOf(moved)).lines().take(4).joinToString("\n")
            assertTrue(moved, at.contains("framePacer.noteTouch(System.nanoTime())"))
        }
        assertEquals(1, Regex("""lm\.setDirection\(""").findAll(map).count())
        assertTrue(map.contains("if (sunTurned) lm.setDirection(li, -sunDirX, -sunDirY, -sunDirZ)"))
        assertTrue(map.contains("inst.setParameter(\"sunDir\", sunDirX, sunDirY, sunDirZ)"))
    }
}
