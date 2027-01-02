package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRideAdaptiveQuality.Lighting
import io.github.a91453.railwaygame.Map3DRideAdaptiveQuality.Motion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2009: the four looks of the views that follow something, and the
 * light of the picture that only changes with the train at a station. The
 * numbers are iOS's (decision 2001).
 */
class Map3DRideAdaptiveQualityTest {
    private val day = 24L * 60 * 60 * 1_000
    private val began = 1_800_000_000_000L
    private val system = "maker/phone/phone:16/BP1A/1:user/release-keys"

    /** 60 asked for, 40 drawn, the GPU at 25 ms. */
    private val behind = Map3DRideLoad(40.0, 60, 25.0)

    /** 60 asked for, 20 drawn, the GPU at 50 ms. */
    private val farBehind = Map3DRideLoad(20.0, 60, 50.0)
    private val smooth = Map3DRideLoad(60.0, 60, 6.0)

    private val fullSun = Map3DSunShadowPlan(mapSize = 2_048, cascades = 3, intervalSeconds = 0.25, taps = 4, streetFurnitureCasts = true)
    private val full = Lighting(fullSun, drawsGlows = true, trainMirror = 1f)

    /** What the map asks for on a hot phone or in the system's battery saver. */
    private val saving = Lighting(null, drawsGlows = false, trainMirror = 0f)

    private fun parked(
        base: Map3DRideTier = Map3DRideTier.STANDARD,
        quality: RenderTier3D = RenderTier3D.AUTO,
        store: Map3DRideQualityStore = InMemoryMap3DRideQualityStore(),
        system: String = this.system,
    ) = Map3DRideAdaptiveQuality(base, quality, store, system)

    private fun riding(
        base: Map3DRideTier = Map3DRideTier.STANDARD,
        store: Map3DRideQualityStore = InMemoryMap3DRideQualityStore(),
        system: String = this.system,
        at: Long = began,
    ) = parked(base, store = store, system = system).apply { move(Motion.MOVING, at) }

    /** Takes [load] until the tier changes; how many half seconds it took, `null` for never. */
    private fun Map3DRideAdaptiveQuality.windowsUntilStep(
        load: Map3DRideLoad?,
        thermal: ThermalLevel = ThermalLevel.NONE,
        powerSave: Boolean = false,
    ): Int? = (1..500).firstOrNull { record(load, thermal, powerSave, began) }

    private fun follow(trainId: Long, waiting: Boolean, state: Int = 0, speedKmh: Double = 0.0) = TrainFollowState(
        trainId = trainId, sceneX = 0.0, sceneY = 0.0, sceneZ = 0.0, yawRadians = 0.0, bearingDegrees = 0.0,
        speedKmh = speedKmh, state = state, lineIndex = 0, currentStationIndex = 0, nextStationIndex = 1,
        nextArrivalSeconds = -1, latenessSeconds = 0, cars = 6, carPitchMetres = 20.0, isWaitingAtStation = waiting,
    )

    // MARK: Where it starts

    @Test
    fun aPhoneStartsOnStandard_andStrongerDevicesHigher() {
        assertEquals(Map3DRideTier.STANDARD, Map3DRideTier.base(null, isTablet = false))
        assertEquals(Map3DRideTier.STANDARD, Map3DRideTier.base(Map3DDeviceTier.LOWER, isTablet = false))
        assertEquals(Map3DRideTier.STANDARD, Map3DRideTier.base(Map3DDeviceTier.STANDARD, isTablet = false))
        assertEquals(Map3DRideTier.HIGH, Map3DRideTier.base(Map3DDeviceTier.HIGHER, isTablet = false))
        assertEquals(Map3DRideTier.STANDARD, Map3DRideTier.base(null, isTablet = true))
        assertEquals(Map3DRideTier.STANDARD, Map3DRideTier.base(Map3DDeviceTier.LOWER, isTablet = true))
        assertEquals(Map3DRideTier.HIGH, Map3DRideTier.base(Map3DDeviceTier.STANDARD, isTablet = true))
        assertEquals(Map3DRideTier.ULTRA, Map3DRideTier.base(Map3DDeviceTier.HIGHER, isTablet = true))
    }

    @Test
    fun theDeviceTier_isKnownFromItsMemoryAndPerformanceClass() {
        val standard = DeviceMemoryTier.STANDARD
        assertEquals(Map3DDeviceTier.STANDARD, Map3DDeviceTier.of(standard, 0))
        assertEquals(Map3DDeviceTier.STANDARD, Map3DDeviceTier.of(standard, 33))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.of(standard, 34))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.of(standard, 36))
        assertEquals("little memory decides", Map3DDeviceTier.LOWER, Map3DDeviceTier.of(DeviceMemoryTier.LOW_RAM_4GB, 36))
        assertNull(Map3DDeviceTier.of(DeviceMemoryTier.UNKNOWN, 0))
        assertEquals(Map3DDeviceTier.HIGHER, Map3DDeviceTier.of(DeviceMemoryTier.UNKNOWN, 34))
    }

    @Test
    fun aTablet_isWideTheShorterWay_andNeverAFoldable() {
        assertFalse(Map3DDeviceTier.isTablet(599, hasHinge = false))
        assertTrue(Map3DDeviceTier.isTablet(600, hasHinge = false))
        assertFalse("open", Map3DDeviceTier.isTablet(700, hasHinge = true))
        assertFalse("shut", Map3DDeviceTier.isTablet(380, hasHinge = true))
    }

    @Test
    fun aColdStart_isOnTheBase_andOnlyWhileFollowing() {
        val store = InMemoryMap3DRideQualityStore()
        val ride = parked(store = store)
        assertEquals(Motion.FREE, ride.motion)
        assertNull("the map's own look while nothing is followed", ride.tier)
        assertTrue(ride.move(Motion.MOVING, began))
        assertFalse("nothing new", ride.move(Motion.MOVING, began))
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
        assertTrue(ride.move(Motion.STOPPED_AT_STATION, began))
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
        assertTrue(ride.move(Motion.FREE, began))
        assertNull(ride.tier)
        assertNull(store.raw)
    }

    // MARK: What a tier draws

    @Test
    fun thePixelsOfEachTier() {
        assertEquals(
            listOf(1.5f, 2f, 2f, 2f),
            listOf(Map3DRideTier.LIGHT, Map3DRideTier.STANDARD, Map3DRideTier.HIGH, Map3DRideTier.ULTRA).map { it.mostPixelsPerDp },
        )
    }

    @Test
    fun theShareOfTheScreenDrawn_isNeverMoreThanTheMapsOwn() {
        for (tier in listOf(Map3DRideTier.STANDARD, Map3DRideTier.HIGH, Map3DRideTier.ULTRA)) {
            assertEquals(2f / 3f, tier.resolutionScale(3f), 1e-6f)
            assertEquals("no more than the screen has", 1f, tier.resolutionScale(1.5f), 0f)
        }
        assertEquals(0.5f, Map3DRideTier.LIGHT.resolutionScale(3f), 1e-6f)
        assertEquals(1f, Map3DRideTier.LIGHT.resolutionScale(1f), 0f)
        assertEquals("already fewer", 0.4f, Map3DRideTier.LIGHT.resolutionScale(3f, own = 0.4f), 0f)
        assertEquals(0.5f, Map3DRideTier.LIGHT.resolutionScale(3f, own = 0.72f), 1e-6f)
    }

    @Test
    fun theTreesAndShrubsOfEachTier_turnSimpleNearer() {
        val trees = mapOf(Map3DRideTier.ULTRA to 380f, Map3DRideTier.HIGH to 323f, Map3DRideTier.STANDARD to 266f, Map3DRideTier.LIGHT to 171f)
        for ((tier, metres) in trees) assertEquals("$tier", metres, tier.treeDetailMetres, 0.01f)
        val shrubs = mapOf(Map3DRideTier.ULTRA to 200f, Map3DRideTier.HIGH to 170f, Map3DRideTier.STANDARD to 140f, Map3DRideTier.LIGHT to 90f)
        for ((tier, metres) in shrubs) assertEquals("$tier", metres, tier.shrubDetailMetres, 0.01f)
    }

    @Test
    fun theSunsShadowsOfEachTier() {
        assertEquals(fullSun, Map3DRideTier.ULTRA.sunPlan(fullSun))
        assertEquals(fullSun, Map3DRideTier.HIGH.sunPlan(fullSun))
        assertEquals(Map3DSunShadowPlan(2_048, 3, 0.25, 4, false), Map3DRideTier.STANDARD.sunPlan(fullSun))
        assertEquals(Map3DSunShadowPlan(1_024, 3, 1.0, 1, false), Map3DRideTier.LIGHT.sunPlan(fullSun))
    }

    @Test
    fun aTierNeverAddsToTheShadows() {
        for (tier in Map3DRideTier.entries) assertNull("$tier", tier.sunPlan(null))
        val less = Map3DSunShadowPlan(mapSize = 512, cascades = 2, intervalSeconds = 2.0, taps = 0, streetFurnitureCasts = false)
        for (tier in Map3DRideTier.entries) assertEquals("$tier", less, tier.sunPlan(less))
    }

    @Test
    fun shadowMapSize_dropsTo1024OnLowRam4Gb_andStays2048OnStandardDevices() {
        assertEquals(1_024, Map3DFilamentLook.LOW_RAM_SHADOW_MAP_SIZE)
        assertEquals(2_048, Map3DFilamentLook.SHADOW_MAP_SIZE)
        assertEquals(1_024, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.LOW_RAM_4GB, 3))
        assertEquals(1_024, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.LOW_RAM_4GB, 2))
        assertEquals(2_048, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.STANDARD, 3))
        assertEquals(2_048, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.STANDARD, 2))
        assertEquals(2_048, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.UNKNOWN, 3))
        assertEquals(1_024, Map3DFilamentLook.shadowMapSize(DeviceMemoryTier.UNKNOWN, 2))

        val lowRamLook = Map3DFilamentLook.of(
            ride = parked(),
            chosen = RenderTier3D.AUTO,
            effective = RenderTier3D.BALANCED,
            cascades = 3,
            thermal = ThermalLevel.NONE,
            density = 3f,
            memory = DeviceMemoryTier.LOW_RAM_4GB,
        )
        assertEquals(1_024, lowRamLook.sun?.mapSize)

        val standardLook = Map3DFilamentLook.of(
            ride = parked(),
            chosen = RenderTier3D.AUTO,
            effective = RenderTier3D.AUTO,
            cascades = 3,
            thermal = ThermalLevel.NONE,
            density = 3f,
            memory = DeviceMemoryTier.STANDARD,
        )
        assertEquals(2_048, standardLook.sun?.mapSize)
    }

    // MARK: Stepping down

    @Test
    fun framesBehindForTenSeconds_stepDownOneTier() {
        val ride = riding(Map3DRideTier.ULTRA)
        assertEquals(20, ride.windowsUntilStep(behind))
        assertEquals(Map3DRideTier.HIGH, ride.tier)
        assertEquals("counted anew for the next", 20, ride.windowsUntilStep(behind))
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
        assertEquals(20, ride.windowsUntilStep(behind))
        assertEquals(Map3DRideTier.LIGHT, ride.tier)
        assertNull("nothing below", ride.windowsUntilStep(behind))
    }

    @Test
    fun oneSmoothHalfSecond_beginsTheTenSecondsAgain() {
        val ride = riding()
        repeat(19) { assertFalse(ride.record(behind, ThermalLevel.NONE, false, began)) }
        assertFalse(ride.record(smooth, ThermalLevel.NONE, false, began))
        assertEquals(20, ride.windowsUntilStep(behind))
    }

    @Test
    fun framesFarBehindForThreeSeconds_dropStraightToLight() {
        for (base in listOf(Map3DRideTier.ULTRA, Map3DRideTier.HIGH, Map3DRideTier.STANDARD)) {
            val ride = riding(base)
            assertEquals(6, ride.windowsUntilStep(farBehind))
            assertEquals(Map3DRideTier.LIGHT, ride.tier)
            assertNull("nothing below", ride.windowsUntilStep(farBehind))
        }
    }

    @Test
    fun aHalfSecondOnlyBehind_beginsTheThreeSecondsAgain_butNotTheTen() {
        val ride = riding(Map3DRideTier.ULTRA)
        repeat(5) { assertFalse(ride.record(farBehind, ThermalLevel.NONE, false, began)) }
        assertFalse(ride.record(behind, ThermalLevel.NONE, false, began))
        assertEquals(6, ride.windowsUntilStep(farBehind))

        val mixed = riding(Map3DRideTier.ULTRA)
        repeat(5) { assertFalse(mixed.record(farBehind, ThermalLevel.NONE, false, began)) }
        assertEquals("the five count toward the ten seconds", 15, mixed.windowsUntilStep(behind))
        assertEquals(Map3DRideTier.HIGH, mixed.tier)
    }

    @Test
    fun theFramesThatCount_areUnderThreeQuarters_andUnderHalf() {
        fun windows(fps: Double) = riding(Map3DRideTier.ULTRA).windowsUntilStep(Map3DRideLoad(fps, 60, 25.0))
        assertNull(windows(45.0))
        assertEquals(20, windows(44.9))
        assertEquals(20, windows(30.0))
        assertEquals(6, windows(29.9))
    }

    @Test
    fun aHotPhone_stepsDown_andACriticalOneDropsToLight() {
        for (level in listOf(ThermalLevel.NONE, ThermalLevel.LIGHT, ThermalLevel.MODERATE)) {
            assertNull("$level", riding(Map3DRideTier.HIGH).windowsUntilStep(null, level))
        }
        val hot = riding(Map3DRideTier.HIGH)
        assertEquals("the frames held back, the heat still counts", 20, hot.windowsUntilStep(null, ThermalLevel.SEVERE))
        assertEquals(Map3DRideTier.STANDARD, hot.tier)
        for (level in listOf(ThermalLevel.CRITICAL, ThermalLevel.EMERGENCY, ThermalLevel.SHUTDOWN)) {
            val critical = riding(Map3DRideTier.ULTRA)
            assertEquals("$level", 6, critical.windowsUntilStep(null, level))
            assertEquals(Map3DRideTier.LIGHT, critical.tier)
        }
    }

    @Test
    fun aHotPhoneFarBehind_isJudgedByTheWorse() {
        assertEquals(6, riding(Map3DRideTier.ULTRA).windowsUntilStep(farBehind, ThermalLevel.SEVERE))
        assertEquals(6, riding(Map3DRideTier.ULTRA).windowsUntilStep(smooth, ThermalLevel.CRITICAL))
        assertEquals(20, riding(Map3DRideTier.ULTRA).windowsUntilStep(smooth, ThermalLevel.SEVERE))
    }

    /** At a high speed the game's own work holds the frames up, not the GPU. */
    @Test
    fun framesHeldUpByTheCpu_doNotCount() {
        val ride = riding()
        assertNull(ride.windowsUntilStep(Map3DRideLoad(15.0, 60, 6.0)))
        assertNull("the GPU's time not known", ride.windowsUntilStep(Map3DRideLoad(15.0, 60, 0.0)))
        assertNull("exactly the budget", ride.windowsUntilStep(Map3DRideLoad(15.0, 60, 10.0)))
        assertNull(ride.windowsUntilStep(null))
        assertEquals(6, ride.windowsUntilStep(Map3DRideLoad(15.0, 60, 10.1)))
    }

    @Test
    fun aBusyGpuThatKeepsUp_doesNotCount() {
        assertNull(riding().windowsUntilStep(Map3DRideLoad(60.0, 60, 15.0)))
    }

    @Test
    fun framesHeldBackOnPurpose_sayNothing_andAnUnknownGpuTimeIsNone() {
        assertNull(Map3DRideLoad.measured(28.0, Map3DFrameRates.REDUCED_FPS, 30_000_000L))
        assertNull(Map3DRideLoad.measured(18.0, Map3DFrameRates.IDLE_FPS, 30_000_000L))
        assertEquals(Map3DRideLoad(40.0, 60, 25.0), Map3DRideLoad.measured(40.0, Map3DFrameRates.FULL_FPS, 25_000_000L))
        // Filament's INVALID and PENDING.
        for (unknown in listOf(-1L, -2L)) assertEquals(0.0, Map3DRideLoad.measured(40.0, 60, unknown)!!.gpuMilliseconds, 0.0)
    }

    @Test
    fun thePacersOwnRate_isWhatTheFramesAreJudgedBy() {
        val pacer = Map3DFramePacer()
        fun aim(savingPower: Boolean): Int {
            pacer.isFrameDue(began, 120f, following = true, gamePaused = false, covered = false, savingPower = savingPower, lowPowerTier = false)
            return pacer.targetFps
        }
        assertNotNull(Map3DRideLoad.measured(40.0, aim(savingPower = false), 25_000_000L))
        assertNull(Map3DRideLoad.measured(28.0, aim(savingPower = true), 25_000_000L))
    }

    @Test
    fun nothingIsLearned_inBatterySaver() {
        val store = InMemoryMap3DRideQualityStore()
        val ride = riding(store = store)
        assertNull(ride.windowsUntilStep(farBehind, ThermalLevel.CRITICAL, powerSave = true))
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
        assertNull("nothing kept on the device", store.raw)

        repeat(5) { ride.record(farBehind, ThermalLevel.NONE, false, began) }
        ride.record(farBehind, ThermalLevel.NONE, true, began)
        assertEquals("and the count begins again after it", 6, ride.windowsUntilStep(farBehind))
    }

    @Test
    fun nothingIsLearned_offTheTrain() {
        val ride = parked()
        assertNull(ride.windowsUntilStep(farBehind, ThermalLevel.CRITICAL))
        assertEquals(Map3DRideTier.STANDARD, ride.kept)
    }

    @Test
    fun aStationBeginsTheCountAgain() {
        val ride = riding(Map3DRideTier.HIGH)
        repeat(5) { ride.record(farBehind, ThermalLevel.NONE, false, began) }
        ride.move(Motion.STOPPED_AT_STATION, began)
        assertEquals(6, ride.windowsUntilStep(farBehind))
        val slow = riding(Map3DRideTier.HIGH)
        repeat(19) { slow.record(behind, ThermalLevel.NONE, false, began) }
        slow.move(Motion.STOPPED_AT_STATION, began)
        assertEquals("measured at the station too", 20, slow.windowsUntilStep(behind))
    }

    @Test
    fun aRideNeverStepsUp() {
        val ride = riding(Map3DRideTier.ULTRA)
        ride.windowsUntilStep(behind)
        assertNull(ride.windowsUntilStep(smooth))
        for (motion in listOf(Motion.STOPPED_AT_STATION, Motion.MOVING, Motion.FREE, Motion.MOVING)) ride.move(motion, began + day)
        assertNull(ride.windowsUntilStep(smooth))
        assertEquals(Map3DRideTier.HIGH, ride.tier)
    }

    // MARK: The player's own choice

    @Test
    fun aChosenLook_isNeverAdapted() {
        for (quality in listOf(RenderTier3D.BALANCED, RenderTier3D.LOW_POWER)) {
            val store = InMemoryMap3DRideQualityStore()
            val ride = parked(Map3DRideTier.HIGH, quality, store)
            ride.move(Motion.MOVING, began)
            assertNull(ride.tier)
            assertNull(ride.windowsUntilStep(farBehind, ThermalLevel.CRITICAL))
            assertEquals(full, ride.settle(full, ThermalLevel.NONE))
            assertNull(store.raw)
        }
    }

    @Test
    fun choosingALook_forgetsTheStepDown() {
        val store = InMemoryMap3DRideQualityStore()
        val ride = riding(store = store)
        ride.windowsUntilStep(farBehind)
        assertNotNull(store.raw)
        ride.choose(RenderTier3D.AUTO)
        assertEquals("the same look: nothing new", Map3DRideTier.LIGHT, ride.tier)
        assertNotNull(store.raw)

        ride.choose(RenderTier3D.LOW_POWER)
        assertEquals(RenderTier3D.LOW_POWER, ride.quality)
        assertNull(ride.tier)
        assertNull(store.raw)
        ride.choose(RenderTier3D.AUTO)
        assertEquals("handed back to the game: from the base again", Map3DRideTier.STANDARD, ride.tier)
        ride.move(Motion.FREE, began)
        ride.move(Motion.MOVING, began + 1)
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
    }

    @Test
    fun choosingALook_beginsTheCountAgain() {
        val ride = riding(Map3DRideTier.HIGH)
        repeat(5) { ride.record(farBehind, ThermalLevel.NONE, false, began) }
        ride.choose(RenderTier3D.BALANCED)
        ride.choose(RenderTier3D.AUTO)
        assertEquals(6, ride.windowsUntilStep(farBehind))
    }

    @Test
    fun aLookChosenWhileNoMapWasThere_forgetsTheStepDownToo() {
        val store = InMemoryMap3DRideQualityStore("1|0|$began|$system")
        val ride = parked(quality = RenderTier3D.BALANCED, store = store)
        assertNull(store.raw)
        ride.choose(RenderTier3D.AUTO)
        ride.move(Motion.MOVING, began)
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
    }

    @Test
    fun aLookChosenOnTheWay_showsAtOnce() {
        val ride = riding()
        ride.settle(full, ThermalLevel.NONE)
        assertEquals(standard, ride.settle(saving, ThermalLevel.NONE))
        assertNotNull(ride.pendingLighting)
        ride.choose(RenderTier3D.LOW_POWER)
        assertEquals(saving, ride.settle(saving, ThermalLevel.NONE))
        assertNull(ride.pendingLighting)
    }

    // MARK: What waits for a station

    /** What [Map3DRideTier.STANDARD], a phone's base, makes of [full]. */
    private val standard = full.copy(sun = Map3DRideTier.STANDARD.sunPlan(fullSun))
    private val light = full.copy(sun = Map3DRideTier.LIGHT.sunPlan(fullSun))

    @Test
    fun aStepDownOnTheWay_changesThePixelsAtOnce_andTheShadowsAtTheStation() {
        val ride = riding()
        assertEquals(standard, ride.settle(full, ThermalLevel.NONE))
        assertNotNull(ride.windowsUntilStep(farBehind))
        assertEquals("at once", 1.5f, ride.tier!!.mostPixelsPerDp, 0f)
        assertEquals("at once", 171f, ride.tier!!.treeDetailMetres, 0.01f)

        repeat(100) { assertEquals("still on the way", standard, ride.settle(full, ThermalLevel.NONE)) }
        assertEquals(light, ride.pendingLighting)

        ride.move(Motion.STOPPED_AT_STATION, began)
        assertEquals(light, ride.settle(full, ThermalLevel.NONE))
        assertNull(ride.pendingLighting)
        ride.move(Motion.MOVING, began)
        assertEquals("and stays on the way to the next", light, ride.settle(full, ThermalLevel.NONE))
        assertNull(ride.pendingLighting)
    }

    @Test
    fun theShadows_theGlowsAndTheMirroring_eachWaitForTheStation() {
        val changes = mapOf(
            "shadows" to full.copy(sun = null),
            "glows" to full.copy(drawsGlows = false),
            "mirroring" to full.copy(trainMirror = 0f),
        )
        for ((name, wanted) in changes) {
            val ride = riding(Map3DRideTier.ULTRA)
            ride.settle(full, ThermalLevel.NONE)
            assertEquals(name, full, ride.settle(wanted, ThermalLevel.SEVERE))
            assertEquals(name, wanted, ride.pendingLighting)
            ride.move(Motion.STOPPED_AT_STATION, began)
            assertEquals(name, wanted, ride.settle(wanted, ThermalLevel.SEVERE))
            assertNull(name, ride.pendingLighting)
        }
    }

    @Test
    fun theNewestLightingWaits_andNoneOnceTheOldOneIsAskedForAgain() {
        val ride = riding(Map3DRideTier.ULTRA)
        val fewer = full.copy(trainMirror = 0f)
        ride.settle(full, ThermalLevel.NONE)
        ride.settle(fewer, ThermalLevel.MODERATE)
        assertEquals(fewer, ride.pendingLighting)
        ride.settle(saving, ThermalLevel.SEVERE)
        assertEquals(saving, ride.pendingLighting)
        assertEquals(full, ride.settle(full, ThermalLevel.LIGHT))
        assertNull("cool again before the station", ride.pendingLighting)
    }

    @Test
    fun leavingTheTrain_appliesWhatWaits() {
        val ride = riding()
        ride.settle(full, ThermalLevel.NONE)
        assertEquals(standard, ride.settle(saving, ThermalLevel.SEVERE))
        ride.move(Motion.FREE, began)
        assertEquals(saving, ride.settle(saving, ThermalLevel.SEVERE))
        assertNull(ride.pendingLighting)
        assertEquals("nothing waits on the map itself, nor is lowered", full, ride.settle(full, ThermalLevel.NONE))
    }

    @Test
    fun aCriticallyHotPhone_doesNotWait() {
        for (level in ThermalLevel.entries) {
            val ride = riding()
            ride.settle(full, ThermalLevel.NONE)
            val drawn = ride.settle(saving, level)
            if (level.code >= RuntimeMemoryThermalGuard.THERMAL_STATUS_CRITICAL) {
                assertEquals("$level", saving, drawn)
                assertNull("$level", ride.pendingLighting)
            } else {
                assertEquals("$level", standard, drawn)
                assertEquals("$level", saving, ride.pendingLighting)
            }
        }
    }

    @Test
    fun aRideBeginsInItsOwnLight() {
        val ride = parked(store = InMemoryMap3DRideQualityStore("1|0|$began|$system"))
        assertEquals("the map itself is not lowered", full, ride.settle(full, ThermalLevel.NONE))
        ride.move(Motion.MOVING, began + day)
        assertEquals("as the camera goes to the train", light, ride.settle(full, ThermalLevel.NONE))
        assertNull(ride.pendingLighting)
        assertEquals("then it waits", light, ride.settle(saving, ThermalLevel.NONE))
    }

    // MARK: A week later

    @Test
    fun aStepDown_isKeptOnTheDevice() {
        val store = InMemoryMap3DRideQualityStore()
        val first = riding(Map3DRideTier.HIGH, store)
        assertNull(store.raw)
        first.windowsUntilStep(behind)
        assertEquals("2|1|$began|$system", store.raw)
        assertEquals(Map3DRideTier.STANDARD, riding(Map3DRideTier.HIGH, store, at = began + day).tier)
        assertEquals("map3DRideTier.v1", Map3DRideQualityStore.KEY)
    }

    @Test
    fun afterSevenDays_theBaseIsTriedAgain() {
        val kept = "1|0|$began|$system"
        assertEquals(Map3DRideTier.LIGHT, riding(store = InMemoryMap3DRideQualityStore(kept), at = began).tier)
        assertEquals(Map3DRideTier.LIGHT, riding(store = InMemoryMap3DRideQualityStore(kept), at = began + 7 * day - 1).tier)
        val store = InMemoryMap3DRideQualityStore(kept)
        val again = riding(store = store, at = began + 7 * day)
        assertEquals(Map3DRideTier.STANDARD, again.tier)
        assertNull("nothing kept any more", store.raw)
        assertEquals("and stepped down again if it still cannot", 6, again.windowsUntilStep(farBehind))
        assertNotNull(store.raw)
    }

    @Test
    fun theDevice_isWrittenToOnlyWhenTheStepDownChanges() {
        val memory = InMemoryMap3DRideQualityStore()
        var writes = 0
        val store = object : Map3DRideQualityStore by memory {
            override fun save(record: String?) {
                writes += 1
                memory.save(record)
            }
        }
        val ride = riding(store = store)
        assertNull(ride.windowsUntilStep(smooth))
        assertEquals(0, writes)
        ride.windowsUntilStep(farBehind)
        assertEquals("the step down", 1, writes)
        for (ridden in 1..3) {
            ride.move(Motion.FREE, began + 8 * day)
            ride.move(Motion.MOVING, began + 8 * day)
            assertEquals("a week later, once", 2, writes)
        }
    }

    @Test
    fun theWeek_isLookedAtOnlyAsARideBegins() {
        val ride = riding()
        ride.windowsUntilStep(farBehind)
        ride.move(Motion.STOPPED_AT_STATION, began + 8 * day)
        ride.move(Motion.MOVING, began + 8 * day)
        assertEquals("the picture does not change in the middle of a ride", Map3DRideTier.LIGHT, ride.tier)
        ride.move(Motion.FREE, began + 8 * day)
        ride.move(Motion.MOVING, began + 8 * day)
        assertEquals(Map3DRideTier.STANDARD, ride.tier)
    }

    @Test
    fun aClockSetBack_doesNotKeepTheStepDownForLonger() {
        val store = InMemoryMap3DRideQualityStore("1|0|$began|$system")
        assertEquals(Map3DRideTier.STANDARD, riding(store = store, at = began - 1).tier)
        assertNull(store.raw)
    }

    @Test
    fun anotherDeviceOrSystem_startsOnItsBase() {
        fun tier(kept: String) = riding(Map3DRideTier.HIGH, InMemoryMap3DRideQualityStore(kept)).tier
        assertEquals(Map3DRideTier.STANDARD, tier("2|1|$began|$system"))
        assertEquals("a system update", Map3DRideTier.HIGH, tier("2|1|$began|${system.replace(":16", ":17")}"))
        assertEquals("another phone", Map3DRideTier.HIGH, tier("2|1|$began|${system.replace("phone", "other")}"))
        assertEquals("a device that starts elsewhere", Map3DRideTier.HIGH, tier("3|1|$began|$system"))
        assertEquals("not below the base", Map3DRideTier.HIGH, tier("2|2|$began|$system"))
        assertEquals("not below the base", Map3DRideTier.HIGH, tier("2|3|$began|$system"))
    }

    @Test
    fun textThatIsNoRecord_isNotRead() {
        val broken = listOf(
            "", "|||", "2|1|$system", "2|1|$began", "2|9|$began|$system", "2|-1|$began|$system", "9|1|$began|$system", "x|1|$began|$system",
            "2|1|NaN|$system", "2|1|1.8E12|$system", "2|1|0|$system", "2|1|${Long.MIN_VALUE}|$system",
        )
        for (text in broken) {
            assertNull(text, Map3DRideRecord.decode(text))
            assertEquals(text, Map3DRideTier.HIGH, riding(Map3DRideTier.HIGH, InMemoryMap3DRideQualityStore(text)).tier)
        }
        assertNull(Map3DRideRecord.decode(null))
        val odd = Map3DRideRecord(Map3DRideTier.HIGH, Map3DRideTier.LIGHT, began, "a|b")
        assertEquals(odd, Map3DRideRecord.decode(odd.encode()))
    }

    // MARK: What is followed

    @Test
    fun aTrainWaitingAtAStop_standsAtAStation() {
        fun motion(train: TrainFollowState?) = Map3DRideAdaptiveQuality.rideMotion(isFollowing = true, trainId = 7L, train = train)
        assertEquals(Motion.STOPPED_AT_STATION, motion(follow(7, waiting = true)))
        assertEquals(Motion.MOVING, motion(follow(7, waiting = false, state = 1, speedKmh = 80.0)))
        assertEquals("held at a signal", Motion.MOVING, motion(follow(7, waiting = false, state = 1, speedKmh = 0.0)))
        assertEquals("no service of a timetable", Motion.MOVING, motion(follow(7, waiting = false, state = 0)))
        assertEquals("another train's state, not read anew yet", Motion.MOVING, motion(follow(8, waiting = true)))
        assertEquals("not read yet", Motion.MOVING, motion(null))
    }

    @Test
    fun aBus_aFerryOrAPlane_isOnItsWayUntilItIsLeft() {
        val rideMotion = Map3DRideAdaptiveQuality.Companion::rideMotion
        assertEquals(Motion.MOVING, rideMotion(true, null, null))
        assertEquals("the train followed before it", Motion.MOVING, rideMotion(true, null, follow(7, waiting = true)))
        assertEquals(Motion.FREE, rideMotion(false, null, null))
        assertEquals(Motion.FREE, rideMotion(false, 7L, follow(7, waiting = true)))

        val ride = parked()
        ride.move(rideMotion(true, null, null), began)
        ride.settle(full, ThermalLevel.NONE)
        repeat(100) { assertEquals(standard, ride.settle(saving, ThermalLevel.NONE)) }
        ride.move(rideMotion(false, null, null), began)
        assertEquals(saving, ride.settle(saving, ThermalLevel.NONE))
    }
}
