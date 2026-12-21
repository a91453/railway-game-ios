package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1769: pure JVM unit tests for [RuntimeMemoryThermalGuard],
 * [ProcessExitSummary], [PssSampleThrottle], and telemetry formatting.
 */
class RuntimeMemoryThermalGuardTest {

    // MARK: R-A3 — 4 GB Device Tiering & Shadow Cascades

    @Test
    fun deviceTierClassification_alignsWith4800MBThresholdAndLowRamFlag() {
        assertEquals(
            DeviceMemoryTier.LOW_RAM_4GB,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(3_900_000_000L),
        )
        assertEquals(
            DeviceMemoryTier.LOW_RAM_4GB,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(4_799_999_999L),
        )
        assertEquals(
            DeviceMemoryTier.STANDARD,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(4_800_000_000L),
        )
        assertEquals(
            DeviceMemoryTier.STANDARD,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(8_000_000_000L),
        )
        assertEquals(
            DeviceMemoryTier.LOW_RAM_4GB,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(6_000_000_000L, isLowRamDevice = true),
        )
        assertEquals(
            DeviceMemoryTier.UNKNOWN,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(0L, isLowRamDevice = false),
        )
        assertEquals(
            DeviceMemoryTier.UNKNOWN,
            RuntimeMemoryThermalGuard.classifyDeviceMemoryTier(-1L, isLowRamDevice = false),
        )
    }

    @Test
    fun lowRam4GbDevice_downgradesAutoToBalancedAndCapsShadowCascadesTo2() {
        val guard = RuntimeMemoryThermalGuard()
        val snapAuto = guard.configureDevice(totalMemoryBytes = 3_950_000_000L, isLowRamDevice = false)
        assertEquals(DeviceMemoryTier.LOW_RAM_4GB, snapAuto.deviceMemoryTier)
        assertEquals(RenderTier3D.BALANCED, snapAuto.effectiveTier)
        assertEquals(2, snapAuto.shadowCascades)

        val snapBalanced = guard.setRequestedRenderTier(RenderTier3D.BALANCED)
        assertEquals(RenderTier3D.BALANCED, snapBalanced.effectiveTier)
        assertEquals(2, snapBalanced.shadowCascades)

        val snapEco = guard.setRequestedRenderTier(RenderTier3D.LOW_POWER)
        assertEquals(RenderTier3D.LOW_POWER, snapEco.effectiveTier)
        assertEquals(2, snapEco.shadowCascades)
    }

    @Test
    fun standardDevice_preservesAutoTierAndThreeShadowCascades() {
        val guard = RuntimeMemoryThermalGuard()
        val snap = guard.configureDevice(totalMemoryBytes = 8_000_000_000L, isLowRamDevice = false)
        assertEquals(DeviceMemoryTier.STANDARD, snap.deviceMemoryTier)
        assertEquals(RenderTier3D.AUTO, snap.effectiveTier)
        assertEquals(3, snap.shadowCascades)
    }

    @Test
    fun intentTierOverride_respectsExplicitAutoOn4GbDeviceUntilUserChanges_whileKeepingThermalSafety() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 3_800_000_000L)

        // Explicit QA/benchmark intent override `--es renderTier auto` stays AUTO on 4 GB hardware.
        val overrideSnap = guard.setRequestedRenderTier(RenderTier3D.AUTO, intentOverride = true, nowMs = 1_000L)
        assertTrue(overrideSnap.intentTierOverride)
        assertEquals(RenderTier3D.AUTO, overrideSnap.effectiveTier)
        assertEquals(2, overrideSnap.shadowCascades)

        // Severe thermal event still forces LOW_POWER for device safety.
        val hotSnap = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 2_000L)
        assertEquals(RenderTier3D.LOW_POWER, hotSnap.effectiveTier)

        // After cooling down for 45 seconds, returns to intent-overridden AUTO.
        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE, nowMs = 10_000L)
        val cooledSnap = guard.tick(nowMs = 55_000L)
        assertFalse(cooledSnap.thermalThrottled)
        assertEquals(RenderTier3D.AUTO, cooledSnap.effectiveTier)

        // Once the user manually chooses AUTO in Settings, normal 4 GB -> BALANCED policy resumes.
        val userSnap = guard.setRequestedRenderTier(RenderTier3D.AUTO, intentOverride = false, nowMs = 60_000L)
        assertFalse(userSnap.intentTierOverride)
        assertEquals(RenderTier3D.BALANCED, userSnap.effectiveTier)
    }

    // MARK: R-A2 — Thermal Throttling & 45-Second Sustained Cooldown

    @Test
    fun thermalBelowSevere_neverThrottles() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)

        for (status in listOf(
            RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE,
            RuntimeMemoryThermalGuard.THERMAL_STATUS_LIGHT,
            RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE,
        )) {
            val snap = guard.onThermalStatusChanged(status, nowMs = 1_000L)
            assertFalse("status=$status must not throttle", snap.thermalThrottled)
            assertEquals(RenderTier3D.AUTO, snap.effectiveTier)
            assertEquals(0L, snap.thermalCooldownRemainingMs)
        }
    }

    @Test
    fun thermalSevereAndAbove_immediatelyThrottleAutoAndBalanced_andRequireFull45sCooldown() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)
        guard.setRequestedRenderTier(RenderTier3D.BALANCED, nowMs = 0L)

        // SEVERE immediately degrades BALANCED -> LOW_POWER.
        val severe = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 10_000L)
        assertTrue(severe.thermalThrottled)
        assertEquals(ThermalLevel.SEVERE, severe.thermalLevel)
        assertEquals(RenderTier3D.LOW_POWER, severe.effectiveTier)

        // CRITICAL / EMERGENCY / SHUTDOWN stay throttled.
        val critical = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_CRITICAL, nowMs = 12_000L)
        assertTrue(critical.thermalThrottled)
        assertEquals(ThermalLevel.CRITICAL, critical.thermalLevel)
        assertEquals(RenderTier3D.LOW_POWER, critical.effectiveTier)

        // Dropping to MODERATE starts the 45,000 ms cooldown timer.
        val moderate = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE, nowMs = 20_000L)
        assertTrue(moderate.thermalThrottled)
        assertEquals(45_000L, moderate.thermalCooldownRemainingMs)
        assertEquals(RenderTier3D.LOW_POWER, moderate.effectiveTier)

        // Transitioning MODERATE -> LIGHT -> NONE preserves the continuous cooldown start at 20,000 ms.
        val light = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_LIGHT, nowMs = 40_000L)
        assertTrue(light.thermalThrottled)
        assertEquals(25_000L, light.thermalCooldownRemainingMs)

        // 1 ms before 45 s elapsed: still throttled.
        val almostDone = guard.tick(nowMs = 64_999L)
        assertTrue(almostDone.thermalThrottled)
        assertEquals(1L, almostDone.thermalCooldownRemainingMs)
        assertEquals(RenderTier3D.LOW_POWER, almostDone.effectiveTier)

        // Exactly 45,000 ms elapsed (via tick alone, without needing another OS callback): restored!
        val restored = guard.tick(nowMs = 65_000L)
        assertFalse(restored.thermalThrottled)
        assertEquals(0L, restored.thermalCooldownRemainingMs)
        assertEquals(RenderTier3D.BALANCED, restored.effectiveTier)
    }

    @Test
    fun thermalReEnteringSevereDuringCooldown_resets45SecondTimer() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)

        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 0L)
        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE, nowMs = 10_000L)

        // 30 seconds into cooldown, device spikes back to SEVERE -> timer resets!
        val spike = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 40_000L)
        assertTrue(spike.thermalThrottled)
        assertEquals(0L, spike.thermalCooldownRemainingMs)

        // Drops to MODERATE at 50,000 ms -> must now wait until 95,000 ms.
        val dropAgain = guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE, nowMs = 50_000L)
        assertTrue(dropAgain.thermalThrottled)
        assertEquals(45_000L, dropAgain.thermalCooldownRemainingMs)

        assertTrue(guard.tick(nowMs = 55_000L).thermalThrottled)
        assertTrue(guard.tick(nowMs = 94_999L).thermalThrottled)

        val unlocked = guard.tick(nowMs = 95_000L)
        assertFalse(unlocked.thermalThrottled)
        assertEquals(RenderTier3D.AUTO, unlocked.effectiveTier)
    }

    @Test
    fun thermalCooldown_handlesBackwardsClockSafelyWithoutEarlyUnlock() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)
        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 100_000L)
        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE, nowMs = 110_000L)

        // Backwards clock re-anchors without unlocking early.
        val skewed = guard.tick(nowMs = 90_000L)
        assertTrue(skewed.thermalThrottled)
        assertEquals(RenderTier3D.LOW_POWER, skewed.effectiveTier)

        assertTrue(guard.tick(nowMs = 134_999L).thermalThrottled)
        assertFalse(guard.tick(nowMs = 135_000L).thermalThrottled)
    }

    @Test
    fun thermalRecoveryOn4GbDevice_restoresToBalancedNotAuto() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 3_900_000_000L)
        guard.setRequestedRenderTier(RenderTier3D.AUTO)

        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_EMERGENCY, nowMs = 0L)
        assertEquals(RenderTier3D.LOW_POWER, guard.snapshot(0L).effectiveTier)

        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE, nowMs = 5_000L)
        val restored = guard.tick(nowMs = 50_000L)
        assertFalse(restored.thermalThrottled)
        assertEquals(RenderTier3D.BALANCED, restored.effectiveTier)
    }

    // MARK: R-A1 — ComponentCallbacks2 Trim Classification & Recovery

    @Test
    fun trimMemoryClassification_handlesEveryTrimLevelCorrectly() {
        // Invalid / zero level ignored.
        val zero = RuntimeMemoryThermalGuard.classifyTrimMemoryLevel(0)
        assertFalse(zero.recorded)
        assertFalse(zero.releaseFilamentCaches)
        assertFalse(zero.notifyMapLibreLowMemory)
        assertFalse(zero.triggerMemoryDegradation)

        // RUNNING_MODERATE (5): recorded only, no cache drop or tier degradation.
        val mod = RuntimeMemoryThermalGuard.classifyTrimMemoryLevel(RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_MODERATE)
        assertTrue(mod.recorded)
        assertFalse(mod.releaseFilamentCaches)
        assertFalse(mod.notifyMapLibreLowMemory)
        assertFalse(mod.triggerMemoryDegradation)

        // UI_HIDDEN (20): releases Filament rebuildable caches, does NOT lock user into LOW_POWER.
        val uiHidden = RuntimeMemoryThermalGuard.classifyTrimMemoryLevel(RuntimeMemoryThermalGuard.TRIM_MEMORY_UI_HIDDEN)
        assertTrue(uiHidden.recorded)
        assertTrue(uiHidden.releaseFilamentCaches)
        assertFalse(uiHidden.notifyMapLibreLowMemory)
        assertFalse(uiHidden.triggerMemoryDegradation)

        // RUNNING_LOW (10), RUNNING_CRITICAL (15), BACKGROUND (40), MODERATE (60), COMPLETE (80):
        // all trigger Filament cache release, MapLibre onLowMemory, and LOW_POWER degradation.
        for (level in listOf(
            RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_LOW,
            RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_CRITICAL,
            RuntimeMemoryThermalGuard.TRIM_MEMORY_BACKGROUND,
            RuntimeMemoryThermalGuard.TRIM_MEMORY_MODERATE,
            RuntimeMemoryThermalGuard.TRIM_MEMORY_COMPLETE,
        )) {
            val action = RuntimeMemoryThermalGuard.classifyTrimMemoryLevel(level)
            assertTrue("level=$level recorded", action.recorded)
            assertTrue("level=$level releaseFilamentCaches", action.releaseFilamentCaches)
            assertTrue("level=$level notifyMapLibreLowMemory", action.notifyMapLibreLowMemory)
            assertTrue("level=$level triggerMemoryDegradation", action.triggerMemoryDegradation)
        }
    }

    @Test
    fun trimUiHidden_incrementsFilamentReleaseSeqWithoutDegradingRenderTier() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)

        val outcome = guard.onTrimMemory(RuntimeMemoryThermalGuard.TRIM_MEMORY_UI_HIDDEN, nowMs = 5_000L)
        assertTrue(outcome.action.releaseFilamentCaches)
        assertFalse(outcome.action.notifyMapLibreLowMemory)
        assertFalse(outcome.snapshot.memoryDegraded)
        assertEquals(RenderTier3D.AUTO, outcome.snapshot.effectiveTier)
        assertEquals(1, outcome.snapshot.trimCount)
        assertEquals(RuntimeMemoryThermalGuard.TRIM_MEMORY_UI_HIDDEN, outcome.snapshot.lastTrimLevel)
        assertEquals(1L, outcome.snapshot.filamentCacheReleaseSeq)
        assertEquals(0L, outcome.snapshot.mapLibreLowMemorySeq)
    }

    @Test
    fun trimRunningLowAndOnLowMemory_degradeTierNotifyMapLibreAndRecoverAfterClearCooldown() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)

        val lowOutcome = guard.onTrimMemory(RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_LOW, nowMs = 1_000L)
        assertTrue(lowOutcome.snapshot.memoryDegraded)
        assertEquals(RenderTier3D.LOW_POWER, lowOutcome.snapshot.effectiveTier)
        assertEquals(1, lowOutcome.snapshot.trimCount)
        assertEquals(RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_LOW, lowOutcome.snapshot.lastTrimLevel)
        assertEquals(1L, lowOutcome.snapshot.filamentCacheReleaseSeq)
        assertEquals(1L, lowOutcome.snapshot.mapLibreLowMemorySeq)

        // OS also flags systemLowMemory via onLowMemory -> stays degraded even past 45s while lowMemory=true.
        val oomOutcome = guard.onLowMemory(nowMs = 5_000L)
        assertTrue(oomOutcome.snapshot.systemLowMemory)
        assertEquals(2, oomOutcome.snapshot.trimCount)
        assertEquals(RuntimeMemoryThermalGuard.TRIM_MEMORY_COMPLETE, oomOutcome.snapshot.lastTrimLevel)
        assertEquals(2L, oomOutcome.snapshot.filamentCacheReleaseSeq)
        assertEquals(2L, oomOutcome.snapshot.mapLibreLowMemorySeq)

        // Non-forced explicit clear refuses while OS still reports lowMemory=true.
        assertTrue(guard.clearMemoryDegradation(force = false, nowMs = 60_000L).memoryDegraded)
        assertTrue(guard.tick(nowMs = 100_000L).memoryDegraded)

        // Once ActivityManager reports lowMemory=false, 45s cooldown starts from 110,000 ms.
        val clearedFlag = guard.updateMemoryPressure(availableMemoryMb = 1_800, lowMemory = false, nowMs = 110_000L)
        assertFalse(clearedFlag.systemLowMemory)
        assertTrue(clearedFlag.memoryDegraded)
        assertEquals(1_800, clearedFlag.availableMemoryMb)
        assertEquals(45_000L, clearedFlag.memoryCooldownRemainingMs)

        assertTrue(guard.tick(nowMs = 154_999L).memoryDegraded)
        val recovered = guard.tick(nowMs = 155_000L)
        assertFalse(recovered.memoryDegraded)
        assertEquals(0L, recovered.memoryCooldownRemainingMs)
        assertEquals(RenderTier3D.AUTO, recovered.effectiveTier)
    }

    @Test
    fun explicitMemoryClear_recoversImmediatelyWhenNotInSystemLowMemory() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)
        guard.onTrimMemory(RuntimeMemoryThermalGuard.TRIM_MEMORY_BACKGROUND, nowMs = 1_000L)
        assertTrue(guard.snapshot(1_000L).memoryDegraded)

        val cleared = guard.clearMemoryDegradation(force = false, nowMs = 2_000L)
        assertFalse(cleared.memoryDegraded)
        assertEquals(RenderTier3D.AUTO, cleared.effectiveTier)
    }

    @Test
    fun combinedThermalAndMemoryThrottle_keepsLowPowerUntilBothRecover() {
        val guard = RuntimeMemoryThermalGuard()
        guard.configureDevice(totalMemoryBytes = 8_000_000_000L)

        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE, nowMs = 0L)
        guard.onThermalStatusChanged(RuntimeMemoryThermalGuard.THERMAL_STATUS_NONE, nowMs = 10_000L)
        guard.onTrimMemory(RuntimeMemoryThermalGuard.TRIM_MEMORY_RUNNING_CRITICAL, nowMs = 20_000L)

        // At t = 55,000 ms: thermal cooled down (45 s since 10s), but memory trim was at 20s (needs until 65s).
        val thermalDone = guard.tick(nowMs = 55_000L)
        assertFalse(thermalDone.thermalThrottled)
        assertTrue(thermalDone.memoryDegraded)
        assertEquals(RenderTier3D.LOW_POWER, thermalDone.effectiveTier)

        // At t = 65,000 ms: memory also recovered -> back to AUTO!
        val bothDone = guard.tick(nowMs = 65_000L)
        assertFalse(bothDone.thermalThrottled)
        assertFalse(bothDone.memoryDegraded)
        assertEquals(RenderTier3D.AUTO, bothDone.effectiveTier)
    }

    // MARK: Historical Process Exit Reasons (LMK / OOM Diagnostics)

    @Test
    fun processExitSummary_handlesEmptyAndMixedExitRecords() {
        assertEquals(ProcessExitSummary.EMPTY, ProcessExitSummary.analyze(emptyList()))
        assertEquals(0, ProcessExitSummary.EMPTY.lowMemoryExitCount)
        assertEquals("NONE", ProcessExitSummary.EMPTY.latestReasonLabel)
        assertNull(ProcessExitSummary.EMPTY.latestLowMemoryPssMb)

        val records = listOf(
            ProcessExitRecord(
                reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY,
                timestampMs = 1_700_000_500_000L,
                pssKb = 421_888L, // 412 MB
                rssKb = 512_000L,
                description = "lmk kill",
            ),
            ProcessExitRecord(
                reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_CRASH,
                timestampMs = 1_700_000_400_000L,
                pssKb = 380_000L,
                description = "java.lang.OutOfMemoryError: Failed to allocate",
            ),
            ProcessExitRecord(
                reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_ANR,
                timestampMs = 1_700_000_300_000L,
                description = "Input dispatching timed out",
            ),
            ProcessExitRecord(
                reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_USER_REQUESTED,
                timestampMs = 1_700_000_200_000L,
                description = "remove task",
            ),
            ProcessExitRecord(
                reasonCode = RuntimeMemoryThermalGuard.EXIT_REASON_EXCESSIVE_RESOURCE_USAGE,
                timestampMs = 1_700_000_100_000L,
                description = "excessive memory RSS limit",
            ),
        )
        val summary = ProcessExitSummary.analyze(records)
        assertEquals(5, summary.totalInspected)
        assertEquals(1, summary.lmkExitCount)
        assertEquals(2, summary.oomExitCount)
        assertEquals(3, summary.lowMemoryExitCount)
        assertEquals(1, summary.crashCount)
        assertEquals(1, summary.anrCount)
        assertEquals(RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY, summary.latestReasonCode)
        assertEquals("LOW_MEMORY", summary.latestReasonLabel)
        assertEquals(412, summary.latestLowMemoryPssMb)
        assertEquals(1_700_000_500_000L, summary.latestLowMemoryTimestampMs)
        assertEquals("lmk=3/5 last=LOW_MEMORY pss=412MB", summary.diagnosticLine)
    }

    // MARK: PSS 5-Second Sampling Throttle & Dev Telemetry Formatting

    @Test
    fun pssSampleThrottle_enforcesFiveSecondMinimumInterval() {
        val throttle = PssSampleThrottle(minIntervalMs = RuntimeMemoryThermalGuard.PSS_SAMPLE_MIN_INTERVAL_MS)
        assertTrue(throttle.shouldSample(nowMs = 1_000L))
        throttle.markSampled(nowMs = 1_000L)

        assertFalse(throttle.shouldSample(nowMs = 1_500L))
        assertFalse(throttle.shouldSample(nowMs = 5_999L))
        assertTrue(throttle.shouldSample(nowMs = 6_000L))

        throttle.markSampled(nowMs = 6_000L)
        // Backwards clock resets anchor without allowing immediate burst.
        assertFalse(throttle.shouldSample(nowMs = 2_000L))
        assertFalse(throttle.shouldSample(nowMs = 6_999L))
        assertTrue(throttle.shouldSample(nowMs = 7_000L))
    }

    @Test
    fun devMemoryThermalLine_formatsCompactlyWithAndWithoutMemoryMetrics() {
        val full = RuntimeMemoryThermalGuard.formatDevMemoryThermalLine(
            pssMb = 248,
            nativeHeapMb = 112,
            availMb = 1840,
            lowMemory = false,
            thermalStatus = RuntimeMemoryThermalGuard.THERMAL_STATUS_MODERATE,
            trimCount = 2,
            effectiveTier = RenderTier3D.BALANCED,
        )
        assertEquals("PSS 248M · Nat 112M · Avail 1840M · T:MOD · Trim 2 · BAL", full)

        val lowHot = RuntimeMemoryThermalGuard.formatDevMemoryThermalLine(
            pssMb = -1,
            nativeHeapMb = -1,
            availMb = 180,
            lowMemory = true,
            thermalStatus = RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE,
            trimCount = 4,
            effectiveTier = RenderTier3D.LOW_POWER,
        )
        assertEquals("Avail 180M · T:SEVERE · Trim 4 · ECO · LOW", lowHot)
    }
}
