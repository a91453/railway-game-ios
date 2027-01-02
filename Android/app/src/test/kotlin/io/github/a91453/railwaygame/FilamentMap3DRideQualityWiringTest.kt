package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRideAdaptiveQuality.Motion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2018: what the 3D map tells Filament while a train is followed
 * ([Map3DFilamentLook]), driven as the map drives it: by the guard's own
 * snapshots, the train's own state and half seconds of frames.
 */
class FilamentMap3DRideQualityWiringTest {
    private val week = Map3DRideAdaptiveQuality.RETEST_MILLIS
    private val began = 1_800_000_000_000L
    private val phoneMemory = 8_000_000_000L

    /** The map without its Filament: what it holds, and when it works the look out. */
    private inner class MapModel(
        val store: InMemoryMap3DRideQualityStore = InMemoryMap3DRideQualityStore(),
        base: Map3DRideTier = Map3DRideTier.STANDARD,
        chosen: RenderTier3D = RenderTier3D.AUTO,
        memory: Long = phoneMemory,
        val density: Float = 3f,
    ) {
        val guard = RuntimeMemoryThermalGuard().apply {
            configureDevice(memory)
            setRequestedRenderTier(chosen)
        }
        var wall = began
        private var uptime = 0L
        val ride = Map3DRideAdaptiveQuality(base, chosen, store, "phone/1")
        private val window = Map3DRideWindow()

        fun look(): Map3DFilamentLook {
            val snap = guard.snapshot()
            return Map3DFilamentLook.of(ride, snap.requestedTier, snap.effectiveTier, snap.shadowCascades, snap.thermalLevel, density)
        }

        /** A frame with train 7 followed (`null`: none), standing at a station or not. */
        fun frame(waiting: Boolean?): Map3DFilamentLook {
            val id = if (waiting == null) null else 7L
            ride.move(Map3DRideAdaptiveQuality.rideMotion(id != null, id, waiting?.let { train(it) }), wall)
            return look()
        }

        fun heat(level: ThermalLevel): Map3DFilamentLook {
            guard.onThermalStatusChanged(level.code, uptime)
            return look()
        }

        fun choose(tier: RenderTier3D): Map3DFilamentLook {
            guard.setRequestedRenderTier(tier)
            return look()
        }

        /** [count] half seconds, each with [frames] drawn that took the GPU [gpuMillis]. */
        fun halfSeconds(count: Int, frames: Int = 30, gpuMillis: Long = 6, target: Int = 60): Map3DFilamentLook {
            repeat(count) {
                uptime += 500
                guard.tick(uptime)
                window.aimed(target)
                ride.record(
                    window.load(frames, 500_000_000L, gpuMillis * 1_000_000L, hasLand = true),
                    guard.snapshot().thermalLevel, powerSave = false, nowMillis = wall,
                )
                window.restart()
            }
            return look()
        }
    }

    private fun train(waiting: Boolean, speedKmh: Double = 0.0) = TrainFollowState(
        trainId = 7, sceneX = 0.0, sceneY = 0.0, sceneZ = 0.0, yawRadians = 0.0, bearingDegrees = 0.0,
        speedKmh = speedKmh, state = 0, lineIndex = 0, currentStationIndex = 0, nextStationIndex = 1,
        nextArrivalSeconds = -1, latenessSeconds = 0, cars = 6, carPitchMetres = 20.0, isWaitingAtStation = waiting,
    )

    private val Map3DFilamentLook.shadowMap: Int? get() = sun?.mapSize

    // MARK: Shadows wait for a station

    @Test
    fun aStepDownOnTheWay_keepsTheShadows_untilTheTrainStandsAtAStation() {
        val map = MapModel()
        assertEquals(2_048, map.frame(waiting = false).shadowMap)
        val lowered = map.halfSeconds(6, frames = 10, gpuMillis = 50)
        assertEquals(Map3DRideTier.LIGHT, map.ride.tier)
        assertEquals("what no one sees jump changes at once", 0.75f, lowered.resolutionScale, 1e-6f)
        assertEquals("the shadows do not", 2_048, lowered.shadowMap)
        repeat(100) { assertEquals(2_048, map.frame(waiting = false).shadowMap) }
        assertEquals(1_024, map.frame(waiting = true).shadowMap)
        assertEquals("and it leaves with them", 1_024, map.frame(waiting = false).shadowMap)
        assertNull(map.ride.pendingLighting)
    }

    @Test
    fun aHotPhone_drawsLessAtOnce_butTheShadowsGoAndComeBackOnlyAtStations() {
        val map = MapModel()
        map.frame(waiting = false)
        val hot = map.heat(ThermalLevel.SEVERE)
        assertEquals(RenderTier3D.LOW_POWER, hot.tier)
        assertEquals(0.72f, hot.resolutionScale, 0f)
        assertNotNull("not on the way", hot.sun)
        assertNull("at the station", map.frame(waiting = true).sun)
        assertNull(map.frame(waiting = false).sun)

        map.heat(ThermalLevel.NONE)
        val cool = map.halfSeconds(100)
        assertEquals("the guard's 45 seconds are over", RenderTier3D.AUTO, cool.tier)
        assertEquals(1f, cool.resolutionScale, 0f)
        assertNull("back only at the next station", cool.sun)
        assertEquals(2_048, map.frame(waiting = true).shadowMap)
    }

    @Test
    fun heatThatPassesBeforeTheStation_changesNoShadowAtAll() {
        val map = MapModel()
        val first = map.frame(waiting = false)
        map.heat(ThermalLevel.SEVERE)
        assertNotNull(map.ride.pendingLighting)
        map.heat(ThermalLevel.NONE)
        assertEquals(first.sun, map.halfSeconds(100).sun)
        assertNull(map.ride.pendingLighting)
        assertEquals(first.sun, map.frame(waiting = true).sun)
    }

    @Test
    fun aCriticallyHotPhone_doesNotWait() {
        val map = MapModel()
        map.frame(waiting = false)
        assertNotNull(map.heat(ThermalLevel.SEVERE).sun)
        assertNull("the tier is the same, the heat is not", map.heat(ThermalLevel.CRITICAL).sun)
    }

    @Test
    fun memoryRunningShort_waitsForAStationToo() {
        val map = MapModel()
        map.frame(waiting = false)
        map.guard.updateMemoryPressure(100, lowMemory = true, nowMs = 0)
        assertEquals(RenderTier3D.LOW_POWER, map.look().tier)
        assertNotNull(map.look().sun)
        assertNull(map.frame(waiting = true).sun)
    }

    @Test
    fun aTrainHeldAtASignal_isStillOnItsWay() {
        val held = train(waiting = false, speedKmh = 0.0)
        assertEquals(Motion.MOVING, Map3DRideAdaptiveQuality.rideMotion(true, 7, held))
        assertEquals(Motion.STOPPED_AT_STATION, Map3DRideAdaptiveQuality.rideMotion(true, 7, held.copy(isWaitingAtStation = true)))
    }

    // MARK: The four tiers

    @Test
    fun whatFilamentIsTold_onEachTier() {
        fun lookOn(tier: Map3DRideTier, density: Float): Map3DFilamentLook {
            val store = InMemoryMap3DRideQualityStore()
            if (tier < Map3DRideTier.ULTRA) store.save(Map3DRideRecord(Map3DRideTier.ULTRA, tier, began, "phone/1").encode())
            return MapModel(store, base = Map3DRideTier.ULTRA, density = density).frame(waiting = false)
        }
        val full = Map3DSunShadowPlan(2_048, 3, 0.0, 1, false)
        val light = Map3DSunShadowPlan(1_024, 3, 1.0, 1, false)
        for (density in listOf(2f, 3f, 3.5f)) {
            assertEquals(Map3DFilamentLook(RenderTier3D.AUTO, 1f, 0f, full), lookOn(Map3DRideTier.ULTRA, density))
            assertEquals(Map3DFilamentLook(RenderTier3D.AUTO, 1f, 1f, full), lookOn(Map3DRideTier.HIGH, density))
            assertEquals(Map3DFilamentLook(RenderTier3D.AUTO, 1f, 1.5f, full), lookOn(Map3DRideTier.STANDARD, density))
            assertEquals(Map3DFilamentLook(RenderTier3D.AUTO, 0.75f, 3f, light), lookOn(Map3DRideTier.LIGHT, density))
        }
        assertEquals("a coarse screen has no pixels to spare", 1f, lookOn(Map3DRideTier.LIGHT, 1.5f).resolutionScale, 0f)
        assertEquals("a density that cannot be", 1f, lookOn(Map3DRideTier.LIGHT, Float.NaN).resolutionScale, 0f)
    }

    @Test
    fun followingATrain_changesNothingOfThePictureOnAPhoneThatKeepsUp() {
        val map = MapModel()
        val free = map.frame(waiting = null)
        val following = map.frame(waiting = false)
        assertEquals(free, following.copy(leastLandmarkDp = 0f))
        assertEquals(following, map.halfSeconds(2_000))
        assertNull(map.store.raw)
    }

    @Test
    fun aDeviceWithLittleMemory_keepsItsOwnTwoCascades1024ShadowsAndFewerPixels() {
        val map = MapModel(memory = 4_000_000_000L)
        val free = map.frame(waiting = null)
        assertEquals(RenderTier3D.BALANCED, free.tier)
        assertEquals(0.85f, free.resolutionScale, 0f)
        assertEquals(2, free.sun?.cascades)
        assertEquals("4 GB device lowers shadow map to 1024 even before following", 1_024, free.shadowMap)

        val look = map.frame(waiting = false)
        assertEquals(RenderTier3D.BALANCED, look.tier)
        assertEquals(0.85f, look.resolutionScale, 0f)
        assertEquals(2, look.sun?.cascades)
        assertEquals(1_024, look.shadowMap)
        assertEquals("AUTO was chosen, so it is adapted", 0.75f, map.halfSeconds(6, frames = 10, gpuMillis = 50).resolutionScale, 1e-6f)
        assertEquals("stepping down to LIGHT never grows shadows", 1_024, map.frame(waiting = true).shadowMap)
    }

    @Test
    fun sixGbAndEightGbDevices_keep2048Shadows_whileLowRamDevicesUse1024() {
        for (highRam in listOf(6_000_000_000L, 8_000_000_000L)) {
            val map = MapModel(memory = highRam)
            val free = map.frame(waiting = null)
            assertEquals("highRam=$highRam", 3, free.sun?.cascades)
            assertEquals("highRam=$highRam", 2_048, free.shadowMap)
            assertEquals("highRam=$highRam", 2_048, map.frame(waiting = false).shadowMap)
        }
        val lowRamFlagged = MapModel(memory = 6_000_000_000L).apply {
            guard.configureDevice(totalMemoryBytes = 6_000_000_000L, isLowRamDevice = true)
        }
        val lowLook = lowRamFlagged.frame(waiting = null)
        assertEquals(2, lowLook.sun?.cascades)
        assertEquals(1_024, lowLook.shadowMap)
        assertNull("LOW_POWER still disables shadows on 4 GB", MapModel(memory = 4_000_000_000L, chosen = RenderTier3D.LOW_POWER).frame(waiting = null).sun)
    }

    // MARK: Leaving, and trying again

    @Test
    fun leavingTheTrain_givesTheMapItsOwnLookBack() {
        val map = MapModel()
        val own = map.frame(waiting = null)
        map.frame(waiting = false)
        map.halfSeconds(6, frames = 10, gpuMillis = 50)
        map.frame(waiting = true)
        assertEquals(1_024, map.frame(waiting = false).shadowMap)
        assertEquals(own, map.frame(waiting = null))
        assertEquals("the free map is never judged", own, map.halfSeconds(100, frames = 10, gpuMillis = 50))
        assertEquals("the next ride begins on the tier kept", 1_024, map.frame(waiting = false).shadowMap)
    }

    @Test
    fun leavingTheTrain_doesWhatWaited() {
        val map = MapModel()
        map.frame(waiting = false)
        assertNotNull(map.heat(ThermalLevel.SEVERE).sun)
        assertNull(map.frame(waiting = null).sun)
    }

    @Test
    fun aWeekLater_theNextRideIsBackOnTheBase() {
        val map = MapModel()
        map.frame(waiting = false)
        map.halfSeconds(6, frames = 10, gpuMillis = 50)
        map.wall = began + week
        map.frame(waiting = false)
        assertEquals("not on the way", Map3DRideTier.LIGHT, map.ride.tier)
        map.frame(waiting = null)
        val look = map.frame(waiting = false)
        assertEquals(Map3DRideTier.STANDARD, map.ride.tier)
        assertEquals(1f, look.resolutionScale, 0f)
        assertEquals(2_048, look.shadowMap)
        assertNull(map.store.raw)
    }

    @Test
    fun theStepDown_isKeptForTheNextTimeTheMapOpens() {
        val store = InMemoryMap3DRideQualityStore()
        MapModel(store).apply { frame(waiting = false) }.halfSeconds(6, frames = 10, gpuMillis = 50)
        assertEquals(1_024, MapModel(store).frame(waiting = false).shadowMap)
    }

    // MARK: The player's own choice

    @Test
    fun lowPower_neverDrawsShadowsOrMorePixels_whateverTheRideDoes() {
        val map = MapModel(base = Map3DRideTier.ULTRA, chosen = RenderTier3D.LOW_POWER)
        val own = map.frame(waiting = null)
        assertEquals(Map3DFilamentLook(RenderTier3D.LOW_POWER, 0.72f, 0f, null), own)
        for (waiting in listOf(false, true, false, null, false)) assertEquals(own, map.frame(waiting))
        assertEquals(own, map.halfSeconds(100, frames = 10, gpuMillis = 50))
        assertEquals(own, map.heat(ThermalLevel.CRITICAL))
        map.heat(ThermalLevel.NONE)
        assertEquals(own, map.halfSeconds(100))
        assertNull(map.store.raw)
    }

    @Test
    fun lowPowerChosenOnTheWay_showsAtOnce_andSoDoesAutoAgain() {
        val map = MapModel()
        map.frame(waiting = false)
        map.halfSeconds(6, frames = 10, gpuMillis = 50)
        assertNotNull(map.store.raw)
        assertEquals(Map3DFilamentLook(RenderTier3D.LOW_POWER, 0.72f, 0f, null), map.choose(RenderTier3D.LOW_POWER))
        assertNull("the step down is forgotten", map.store.raw)
        val auto = map.choose(RenderTier3D.AUTO)
        assertEquals(2_048, auto.shadowMap)
        assertEquals(1f, auto.resolutionScale, 0f)
    }

    @Test
    fun theHeatsOwnLowPower_isNotTakenForThePlayersChoice() {
        val map = MapModel()
        map.frame(waiting = false)
        map.halfSeconds(6, frames = 10, gpuMillis = 50)
        val kept = map.store.raw
        assertEquals(RenderTier3D.LOW_POWER, map.heat(ThermalLevel.SEVERE).tier)
        assertEquals(RenderTier3D.AUTO, map.ride.quality)
        assertEquals(kept, map.store.raw)
        assertEquals("the fewer of the two", 0.72f, map.look().resolutionScale, 0f)
    }

    @Test
    fun balanced_isNotAdapted_butItsShadowsStillWait() {
        val map = MapModel(chosen = RenderTier3D.BALANCED)
        val own = map.frame(waiting = false)
        assertEquals(own, map.halfSeconds(100, frames = 10, gpuMillis = 50))
        assertNotNull(map.heat(ThermalLevel.SEVERE).sun)
        assertNull(map.frame(waiting = true).sun)
    }

    // MARK: The half seconds measured

    @Test
    fun aHalfSecondAtTwoRates_orWithNoLand_saysNothing() {
        val window = Map3DRideWindow()
        assertNull("no refresh yet", window.load(30, 500_000_000L, 6_000_000L, hasLand = true))
        window.aimed(60)
        assertNull(window.load(30, 500_000_000L, 6_000_000L, hasLand = false))
        assertNull(window.load(30, 0L, 6_000_000L, hasLand = true))
        assertEquals(Map3DRideLoad(60.0, 60, 6.0), window.load(30, 500_000_000L, 6_000_000L, hasLand = true))
        window.aimed(30)
        window.aimed(60)
        assertNull("held back for a part of it", window.load(20, 500_000_000L, 25_000_000L, hasLand = true))
        window.restart()
        window.aimed(60)
        assertEquals(Map3DRideLoad(39.0, 60, 0.0), window.load(39, 1_000_000_000L, -1L, hasLand = true))
    }

    @Test
    fun framesHeldBack_orLateForTheCpu_stepNothingDown() {
        val map = MapModel()
        map.frame(waiting = false)
        map.halfSeconds(100, frames = 10, gpuMillis = 50, target = 30)
        assertEquals(Map3DRideTier.STANDARD, map.ride.tier)
        map.halfSeconds(100, frames = 10, gpuMillis = 6)
        assertEquals(Map3DRideTier.STANDARD, map.ride.tier)
    }

    @Test
    fun theGpuTime_isTheMiddleOneOfThoseKnown() {
        assertEquals(-1L, Map3DRideLoad.medianGpuNanos(LongArray(0)))
        assertEquals(-1L, Map3DRideLoad.medianGpuNanos(longArrayOf(-1, -2, 0)))
        assertEquals(7L, Map3DRideLoad.medianGpuNanos(longArrayOf(-2, -2, 90, 7, 5, -1)))
        assertEquals(8L, Map3DRideLoad.medianGpuNanos(longArrayOf(8)))
    }

    // MARK: Far landmarks

    /** A phone on its side: 1080 pixels high, 3 a dp, 45° up and down. */
    private val seen = Map3DFarLandmark.dpPerRadian(1_080, 3f, 45f)

    @Test
    fun aFarLandmark_isLeftOut_onlyWhenItIsTooSmallToBeSeen() {
        assertEquals(434.6f, seen, 0.1f)
        fun farthest(tier: Map3DRideTier, metres: Float) =
            (1..20_000).last { Map3DFarLandmark.isDrawn(true, metres, it.toDouble(), seen, tier.leastLandmarkDp) }
        // A gate 10 m across; the land reaches 5 km.
        assertEquals(20_000, farthest(Map3DRideTier.ULTRA, 10f))
        assertEquals(4_345, farthest(Map3DRideTier.HIGH, 10f))
        assertEquals(2_897, farthest(Map3DRideTier.STANDARD, 10f))
        assertEquals(1_448, farthest(Map3DRideTier.LIGHT, 10f))
        // A castle 60 m across is never left out on that land.
        for (tier in Map3DRideTier.entries) assertTrue("$tier", farthest(tier, 60f) > 5_040 * 1.4)
    }

    @Test
    fun aLandmarkLeftOut_comesBackALittleNearer() {
        val least = Map3DRideTier.LIGHT.leastLandmarkDp
        assertFalse(Map3DFarLandmark.isDrawn(true, 10f, 1_449.0, seen, least))
        assertFalse("no flicker at the edge", Map3DFarLandmark.isDrawn(false, 10f, 1_447.0, seen, least))
        assertTrue(Map3DFarLandmark.isDrawn(false, 10f, 1_316.0, seen, least))
        assertTrue("the train is left", Map3DFarLandmark.isDrawn(false, 10f, 9_000.0, seen, 0f))
    }

    @Test
    fun aLandmark_isDrawnWhenItsSizeCannotBeTold() {
        assertTrue(Map3DFarLandmark.isDrawn(false, 10f, 0.0, seen, 3f))
        assertTrue(Map3DFarLandmark.isDrawn(false, 10f, Double.NaN, seen, 3f))
        assertTrue("no lens yet", Map3DFarLandmark.isDrawn(false, 10f, 9_000.0, Map3DFarLandmark.dpPerRadian(1_080, 3f, 0f), 3f))
    }

    // MARK: The map uses them

    /** What only a device can run, held by its source. */
    @Test
    fun theMap_changesItsShadows_onlyThroughTheRidesLook() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        fun body(from: String, to: String) = map.substring(map.indexOf(from), map.indexOf(to, map.indexOf(from)))
        assertTrue(map.contains("store = SharedPreferencesMap3DRideQualityStore(context)"))
        assertTrue("the player's own choice, not the guard's tier", map.contains("chosen = guard?.requestedTier ?: hostTier,"))
        // On when the scene is made, then only here.
        assertEquals(2, Regex("""view\.isShadowingEnabled = """).findAll(map).count())
        assertEquals(1, Regex("""lm\.setShadowOptions\(""").findAll(map).count())
        val shadows = body("private fun applySunShadows(", "private fun showFarLandmarks()")
        assertTrue(shadows.contains("view.isShadowingEnabled = sun != null"))
        assertTrue(shadows.contains("lm.setShadowOptions("))
        assertEquals("one call", 1, Regex("""[^n] applySunShadows\(""").findAll(map).count())
        assertTrue(body("fun applyLook() {", "private fun applySunShadows(").contains("applySunShadows(look.sun)"))
        assertTrue(body("private fun updateRideMotion()", "/** [shot]").contains("train = followedTrain)"))
        val frame = body("private fun renderFrame(", "private fun updateTrainsAndCamera(")
        assertTrue(frame.indexOf("updateRideMotion()") in 0 until frame.indexOf("renderer.beginFrame("))
        assertTrue(frame.indexOf("rideQuality.record(") in 0 until frame.indexOf("applyLook()"))
        assertTrue(map.contains("Array(GPU_FRAMES_READ) { Renderer.FrameInfo() }"))
    }
}
