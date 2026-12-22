package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 1814 (Duet 188 A2): pure JVM unit tests for [VulkanFallbackPolicy],
 * [GraphicsStartupProbeTracker], GLES failure 2D fallback, QA intent precedence,
 * and trilingual/wiring invariants. Decision 1829: the backend the probe names,
 * the 2D map after an OpenGL ES 3.0 crash, and a scene that fails on Vulkan.
 */
class VulkanFallbackPolicyTest {

    private fun exitSummaryOf(vararg reasonCodes: Int): ProcessExitSummary =
        ProcessExitSummary.analyze(
            reasonCodes.mapIndexed { idx, code ->
                ProcessExitRecord(
                    reasonCode = code,
                    timestampMs = 1_700_000_000_000L - idx * 60_000L,
                )
            },
        )

    private fun strings(folder: String): Map<String, String> {
        val file = File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = document.getElementsByTagName("string")
        val out = LinkedHashMap<String, String>()
        for (index in 0 until nodes.length) {
            val node = nodes.item(index)
            out[node.attributes.getNamedItem("name").nodeValue] = node.textContent
        }
        return out
    }

    // MARK: - Startup Probe + ApplicationExitInfo Recovery

    @Test
    fun pendingProbeWithLatestCrashNative_autoEnablesAndPersistsOpenGL_andClearsProbe() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.VULKAN),
        )
        val exits = exitSummaryOf(
            RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE,
            RuntimeMemoryThermalGuard.EXIT_REASON_USER_REQUESTED,
        )

        val resolution = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = exits,
            intentPreferOpenGL = null,
        )

        assertTrue(resolution.effectivePreferOpenGL)
        assertTrue(resolution.persistedPreferOpenGL)
        assertTrue(resolution.autoFallbackToOpenGL)
        assertEquals(GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL, resolution.probeOutcome)
        assertFalse(resolution.intentOverrideApplied)

        // Persisted state: OpenGL enabled permanently and probe cleared.
        assertTrue(store.loadPreferOpenGL3D())
        assertNull(store.loadStartupProbe())

        // Subsequent launch continues on OpenGL without re-triggering the one-time notice.
        val nextLaunch = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = exits,
            intentPreferOpenGL = null,
        )
        assertTrue(nextLaunch.effectivePreferOpenGL)
        assertTrue(nextLaunch.persistedPreferOpenGL)
        assertFalse(nextLaunch.autoFallbackToOpenGL)
        assertEquals(GraphicsStartupProbeOutcome.NO_PENDING_PROBE, nextLaunch.probeOutcome)
    }

    @Test
    fun pendingProbeWithNonNativeExit_doesNotSwitchToOpenGL_andOnlyClearsProbe() {
        val nonNativeExits = listOf(
            "LOW_MEMORY" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY),
            "USER_REQUESTED" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_USER_REQUESTED),
            "USER_STOPPED" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_USER_STOPPED),
            "JAVA_CRASH" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_CRASH),
            "ANR" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_ANR),
            "EXIT_SELF" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_EXIT_SELF),
            "SIGNALED" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_SIGNALED),
            "EXCESSIVE_RESOURCE" to exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_EXCESSIVE_RESOURCE_USAGE),
            "EMPTY_HISTORY" to ProcessExitSummary.EMPTY,
        )

        for ((label, summary) in nonNativeExits) {
            val store = InMemoryGraphicsBackendPreferenceStore(
                preferOpenGL3D = false,
                startupProbe = GraphicsStartupProbe(GraphicsBackend3D.VULKAN),
            )
            val resolution = VulkanFallbackPolicy.resolveStartup(
                store = store,
                exitSummary = summary,
                intentPreferOpenGL = null,
            )
            assertFalse("$label must not switch to OpenGL", resolution.effectivePreferOpenGL)
            assertFalse("$label must not persist OpenGL", resolution.persistedPreferOpenGL)
            assertFalse("$label must not set autoFallbackToOpenGL", resolution.autoFallbackToOpenGL)
            assertEquals("$label outcome", GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, resolution.probeOutcome)
            assertFalse("$label store preferOpenGL3D", store.loadPreferOpenGL3D())
            assertNull("$label store probe must be cleared", store.loadStartupProbe())
        }
    }

    @Test
    fun pendingProbeWithOlderCrashNativeBehindNewerLmkOrUserExit_doesNotMisclassifyAsVulkanCrash() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.VULKAN),
        )
        // Latest exit is LOW_MEMORY; CRASH_NATIVE is an older historical record.
        val summary = exitSummaryOf(
            RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY,
            RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE,
        )
        assertEquals(1, summary.crashCount)
        assertEquals(RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY, summary.latestReasonCode)

        val resolution = VulkanFallbackPolicy.resolveStartup(store, summary)
        assertFalse(resolution.effectivePreferOpenGL)
        assertFalse(resolution.autoFallbackToOpenGL)
        assertEquals(GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, resolution.probeOutcome)
        assertFalse(store.loadPreferOpenGL3D())
        assertNull(store.loadStartupProbe())
    }

    // MARK: - Stability Tracker & Post-Stability Immunity

    @Test
    fun probeTracker_clearsOnlyAfterStableFramesAndDuration_andPreventsLaterFalseFallback() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
        )
        val tracker = GraphicsStartupProbeTracker(
            minStableDurationMs = VulkanFallbackPolicy.STABLE_DURATION_MS,
            minStableFrames = VulkanFallbackPolicy.MIN_STABLE_FRAMES,
        )

        // Arm before Vulkan engine init.
        tracker.beginProbe()
        store.saveStartupProbe(GraphicsStartupProbe(GraphicsBackend3D.VULKAN))
        assertTrue(tracker.isActive)
        assertFalse(tracker.isStabilized)

        // Frame 1 at t = 10,000 ms: anchors window, does not clear.
        assertFalse(tracker.onFrameRendered(10_000L))
        assertTrue(tracker.isActive)
        assertEquals(GraphicsBackend3D.VULKAN, store.loadStartupProbe()?.backend)

        // Frame 2 at t = 14,999 ms (1 ms short of 5 s): still armed.
        assertFalse(tracker.onFrameRendered(14_999L))
        assertTrue(tracker.isActive)

        // Backwards clock jump re-anchors cleanly without clearing early.
        assertFalse(tracker.onFrameRendered(8_000L))
        assertFalse(tracker.onFrameRendered(12_999L))
        assertTrue(tracker.isActive)

        // Crossing 5,000 ms after re-anchored timestamp clears probe exactly once.
        assertTrue(tracker.onFrameRendered(13_000L))
        store.saveStartupProbe(null)
        assertFalse(tracker.isActive)
        assertTrue(tracker.isStabilized)
        assertNull(store.loadStartupProbe())

        // Subsequent frames never re-fire.
        assertFalse(tracker.onFrameRendered(20_000L))
        assertFalse(tracker.cancelActiveProbe())

        // Even if an unrelated CRASH_NATIVE happens later in that run, next startup stays on Vulkan.
        val nextLaunch = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE),
        )
        assertFalse(nextLaunch.effectivePreferOpenGL)
        assertFalse(nextLaunch.autoFallbackToOpenGL)
        assertEquals(GraphicsStartupProbeOutcome.NO_PENDING_PROBE, nextLaunch.probeOutcome)
        assertFalse(store.loadPreferOpenGL3D())
    }

    @Test
    fun probeTracker_cancelActiveProbeClearsOnlyWhenArmed() {
        val tracker = GraphicsStartupProbeTracker()
        assertFalse(tracker.cancelActiveProbe())

        tracker.beginProbe()
        assertTrue(tracker.isActive)
        assertTrue(tracker.cancelActiveProbe())
        assertFalse(tracker.isActive)
        assertFalse(tracker.cancelActiveProbe())
    }

    // MARK: - Manual Toggle & QA Intent Extra Precedence

    @Test
    fun manualToggleAndQaIntentOverride_preserveExpectedPrecedenceWithoutMutatingPrefs() {
        val store = InMemoryGraphicsBackendPreferenceStore(preferOpenGL3D = false)

        // QA passes `--ez opengl3d true` -> uses OpenGL for this launch, persisted stays false.
        val qaForceGl = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = ProcessExitSummary.EMPTY,
            intentPreferOpenGL = true,
        )
        assertTrue(qaForceGl.effectivePreferOpenGL)
        assertFalse(qaForceGl.persistedPreferOpenGL)
        assertTrue(qaForceGl.intentOverrideApplied)
        assertFalse(store.loadPreferOpenGL3D())

        // Player manually toggles Compatibility Mode ON in Settings.
        store.savePreferOpenGL3D(true)
        val userEnabled = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = ProcessExitSummary.EMPTY,
            intentPreferOpenGL = null,
        )
        assertTrue(userEnabled.effectivePreferOpenGL)
        assertTrue(userEnabled.persistedPreferOpenGL)
        assertFalse(userEnabled.intentOverrideApplied)

        // QA passes `--ez opengl3d false` while user has persisted true -> overrides this launch to Vulkan only.
        val qaForceVulkan = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = ProcessExitSummary.EMPTY,
            intentPreferOpenGL = false,
        )
        assertFalse(qaForceVulkan.effectivePreferOpenGL)
        assertTrue(qaForceVulkan.persistedPreferOpenGL)
        assertTrue(qaForceVulkan.intentOverrideApplied)
        assertTrue(store.loadPreferOpenGL3D())

        // Player manually toggles Compatibility Mode OFF in Settings -> next launch returns to Vulkan.
        store.savePreferOpenGL3D(false)
        val userDisabled = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = ProcessExitSummary.EMPTY,
            intentPreferOpenGL = null,
        )
        assertFalse(userDisabled.effectivePreferOpenGL)
        assertFalse(userDisabled.persistedPreferOpenGL)

        // Even when auto-fallback persists true on CRASH_NATIVE, an explicit QA `--ez opengl3d false` still wins for this run.
        val crashStore = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.VULKAN),
        )
        val crashWithOverride = VulkanFallbackPolicy.resolveStartup(
            store = crashStore,
            exitSummary = exitSummaryOf(RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE),
            intentPreferOpenGL = false,
        )
        assertFalse(crashWithOverride.effectivePreferOpenGL)
        assertTrue(crashWithOverride.persistedPreferOpenGL)
        assertTrue(crashWithOverride.autoFallbackToOpenGL)
        assertTrue(crashWithOverride.intentOverrideApplied)
        assertTrue(crashStore.loadPreferOpenGL3D())
        assertNull(crashStore.loadStartupProbe())
    }

    // MARK: - Engine Creation Protection (Vulkan -> GLES -> Safe 2D Fallback)

    @Test
    fun createEngineWithFallback_vulkanSuccessArmsProbeAndSkipsOpenGL() {
        val events = mutableListOf<String>()
        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = false,
            onProbeStart = { events += "probe-start-${it.storageKey}" },
            onProbeAborted = { events += "probe-abort" },
            onVulkanError = { events += "vk-error" },
            createVulkan = {
                events += "create-vk"
                "vk-engine"
            },
            createOpenGL = {
                events += "create-gl"
                "gl-engine"
            },
        )

        assertEquals(
            Engine3DCreationResult.Created("vk-engine", GraphicsBackend3D.VULKAN, fellBackFromVulkanError = false),
            result,
        )
        assertEquals(listOf("probe-start-vulkan", "create-vk"), events)
    }

    @Test
    fun createEngineWithFallback_vulkanThrows_abortsProbeAndFallsBackToOpenGL() {
        val events = mutableListOf<String>()
        val vkBoom = IllegalStateException("vkCreateDevice failed")
        var reportedError: Throwable? = null

        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = false,
            onProbeStart = { events += "probe-start-${it.storageKey}" },
            onProbeAborted = { events += "probe-abort" },
            onVulkanError = {
                reportedError = it
                events += "vk-error"
            },
            createVulkan = {
                events += "create-vk"
                throw vkBoom
            },
            createOpenGL = {
                events += "create-gl"
                "gl-engine"
            },
        )

        assertEquals(
            Engine3DCreationResult.Created("gl-engine", GraphicsBackend3D.OPENGL, fellBackFromVulkanError = true),
            result,
        )
        assertSame(vkBoom, reportedError)
        assertEquals(
            listOf("probe-start-vulkan", "create-vk", "probe-abort", "vk-error", "probe-start-opengl", "create-gl"),
            events,
        )
    }

    @Test
    fun createEngineWithFallback_preferOpenGL_skipsVulkanAndArmsTheOpenGLProbe() {
        val events = mutableListOf<String>()
        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = true,
            onProbeStart = { events += "probe-start-${it.storageKey}" },
            onProbeAborted = { events += "probe-abort" },
            createVulkan = {
                events += "create-vk"
                "vk-engine"
            },
            createOpenGL = {
                events += "create-gl"
                "gl-engine"
            },
        )

        assertEquals(
            Engine3DCreationResult.Created("gl-engine", GraphicsBackend3D.OPENGL, fellBackFromVulkanError = false),
            result,
        )
        assertEquals(listOf("probe-start-opengl", "create-gl"), events)
    }

    @Test
    fun createEngineWithFallback_bothVulkanAndOpenGLFail_returnsUnavailableWithoutThrowing() {
        val vkBoom = RuntimeException("Vulkan init failed")
        val glBoom = IllegalStateException("EGL context failed")
        val events = mutableListOf<String>()

        val result = VulkanFallbackPolicy.createEngineWithFallback<String>(
            preferOpenGL = false,
            onProbeStart = { events += "probe-start-${it.storageKey}" },
            onProbeAborted = { events += "probe-abort" },
            onVulkanError = { events += "vk-error" },
            createVulkan = { throw vkBoom },
            createOpenGL = { throw glBoom },
        )

        assertTrue(result is Engine3DCreationResult.Unavailable)
        val unavailable = result as Engine3DCreationResult.Unavailable
        assertSame(vkBoom, unavailable.vulkanError)
        assertSame(glBoom, unavailable.openGLError)
        assertEquals(
            listOf("probe-start-vulkan", "probe-abort", "vk-error", "probe-start-opengl", "probe-abort"),
            events,
        )
    }

    @Test
    fun createEngineWithFallback_preferOpenGLAndOpenGLFails_returnsUnavailableWithoutThrowing() {
        val glBoom = UnsatisfiedLinkError("libGLESv3 missing")
        val result = VulkanFallbackPolicy.createEngineWithFallback<String>(
            preferOpenGL = true,
            createVulkan = { error("Vulkan must not be called when preferOpenGL=true") },
            createOpenGL = { throw glBoom },
        )

        assertTrue(result is Engine3DCreationResult.Unavailable)
        val unavailable = result as Engine3DCreationResult.Unavailable
        assertNull(unavailable.vulkanError)
        assertSame(glBoom, unavailable.openGLError)
    }

    // MARK: - Decision 1829 (L3-03): which backend died

    private val nativeCrash = RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE

    /** The latest exit is [reason] of process [pid], over an older native crash. */
    private fun exitOf(pid: Int, reason: Int = nativeCrash): ProcessExitSummary = ProcessExitSummary.analyze(
        listOf(
            ProcessExitRecord(reasonCode = reason, pid = pid),
            ProcessExitRecord(reasonCode = nativeCrash, pid = 1),
        ),
    )

    @Test
    fun openGLNativeCrash_opensIn2D_andStaysThereUntilThePlayerReturnsTo3D() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = true,
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.OPENGL, pid = 40),
        )
        val afterCrash = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40))
        assertEquals(GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_2D, afterCrash.probeOutcome)
        assertTrue(afterCrash.autoFallbackTo2D)
        assertFalse(afterCrash.autoFallbackToOpenGL)
        assertTrue(afterCrash.startIn2D)
        assertEquals(GraphicsFallbackNotice.FALLBACK_TO_2D, afterCrash.notice(opensIn3D = false))
        assertNull(store.loadStartupProbe())

        // The next launches open in 2D too, and say nothing more: no crash every other start.
        repeat(2) {
            val later = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40))
            assertTrue(later.startIn2D)
            assertFalse(later.previousLaunchDiedIn3D)
            assertNull(later.notice(opensIn3D = false))
        }

        // The player goes back to 3D: tried again, and once it runs stably it opens in 3D.
        store.saveStartIn2D(false)
        assertFalse(VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40)).startIn2D)

        // It dies again: 2D again, with the notice.
        store.saveStartupProbe(GraphicsStartupProbe(GraphicsBackend3D.OPENGL, pid = 50))
        val again = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 50))
        assertTrue(again.startIn2D)
        assertEquals(GraphicsFallbackNotice.FALLBACK_TO_2D, again.notice(opensIn3D = false))
    }

    @Test
    fun aDeviceWhereBothBackendsDie_reachesThe2DMapAfterTwoCrashes() {
        val store = InMemoryGraphicsBackendPreferenceStore()
        var exits = ProcessExitSummary.EMPTY
        var crashes = 0
        for (pid in 100..109) {
            val startup = VulkanFallbackPolicy.resolveStartup(store, exits)
            if (startup.startIn2D) break
            val backend = if (startup.effectivePreferOpenGL) GraphicsBackend3D.OPENGL else GraphicsBackend3D.VULKAN
            store.saveStartupProbe(GraphicsStartupProbe(backend, pid))
            exits = exitOf(pid)
            crashes += 1
        }
        assertEquals(2, crashes)
        assertTrue(store.loadPreferOpenGL3D())
        assertTrue(store.loadStartIn2D())
    }

    @Test
    fun openGLProbeWithNonNativeExit_staysIn3D() {
        for (reason in listOf(
            RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY,
            RuntimeMemoryThermalGuard.EXIT_REASON_USER_REQUESTED,
            RuntimeMemoryThermalGuard.EXIT_REASON_CRASH,
        )) {
            val store = InMemoryGraphicsBackendPreferenceStore(
                preferOpenGL3D = true,
                startupProbe = GraphicsStartupProbe(GraphicsBackend3D.OPENGL, pid = 40),
            )
            val startup = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40, reason = reason))
            assertEquals(GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, startup.probeOutcome)
            assertFalse(startup.startIn2D)
            assertNull(startup.notice(opensIn3D = true))
            assertNull(store.loadStartupProbe())
        }
    }

    @Test
    fun anOlderCrashOnRecord_isNotThisProbesCrash() {
        // Vulkan died in process 40; OpenGL was being tried in process 41 when the
        // battery went, which Android keeps no record of.
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = true,
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.OPENGL, pid = 41),
        )
        val startup = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40))
        assertEquals(GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, startup.probeOutcome)
        assertFalse(startup.startIn2D)
    }

    @Test
    fun aVulkanCrashWhereOpenGLIsKnownToDie_keepsThe2DMap() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.VULKAN, pid = 40),
            startIn2D = true,
        )
        val startup = VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40))
        assertTrue(startup.autoFallbackToOpenGL)
        assertTrue(startup.startIn2D)
        assertEquals(GraphicsFallbackNotice.FALLBACK_TO_2D, startup.notice(opensIn3D = false))
        // A launch intent that asks for 3D is not told it is on the 2D map.
        assertNull(startup.notice(opensIn3D = true))
    }

    @Test
    fun resolveStartup_putsTheFallbackOnTheDiskBeforeTheProbeGoes() {
        val events = mutableListOf<String>()
        val memory = InMemoryGraphicsBackendPreferenceStore(
            startupProbe = GraphicsStartupProbe(GraphicsBackend3D.OPENGL, pid = 40),
        )
        val store = object : GraphicsBackendPreferenceStore by memory {
            override fun saveStartIn2D(enabled: Boolean) {
                events += "2d=$enabled"
            }

            override fun saveStartupProbe(probe: GraphicsStartupProbe?, durable: Boolean) {
                events += "probe=$probe durable=$durable"
            }
        }
        VulkanFallbackPolicy.resolveStartup(store, exitOf(pid = 40))
        assertEquals(listOf("2d=true", "probe=null durable=true"), events)
    }

    @Test
    fun theProbeMarker_readsBackWhatWasWritten_andNothingElse() {
        for (backend in GraphicsBackend3D.entries) {
            for (pid in listOf(null, 12_345)) {
                val probe = GraphicsStartupProbe(backend, pid)
                assertEquals(probe, GraphicsStartupProbe.parse(probe.toStorageValue()))
            }
        }
        assertEquals("opengl:7", GraphicsStartupProbe(GraphicsBackend3D.OPENGL, 7).toStorageValue())
        for (raw in listOf(null, "", "metal:7", ":7")) assertNull(GraphicsStartupProbe.parse(raw))
    }

    // MARK: - Decision 1829 (L3-09): the scene fails after the engine was made

    @Test
    fun aSceneThatFailsOnVulkan_isTriedOnceMoreOnOpenGL() {
        val tries = mutableListOf<Boolean>()
        val cause = IllegalStateException("material refused")
        var reported: Throwable? = null
        val scene = VulkanFallbackPolicy.createSceneWithFallback(
            preferOpenGL = false,
            onVulkanSceneError = { reported = it },
        ) { useOpenGL ->
            tries += useOpenGL
            if (!useOpenGL) throw Scene3DInitException(GraphicsBackend3D.VULKAN, cause)
            "gl-scene"
        }
        assertEquals("gl-scene", scene)
        assertEquals(listOf(false, true), tries)
        assertSame(cause, reported?.cause)
    }

    @Test
    fun aSceneThatFailsOnOpenGL_orWithNoEngineAtAll_isNotTriedAgain() {
        // Vulkan had no engine, so the scene already ran on OpenGL; and no engine at all.
        for (failure in listOf(
            Scene3DInitException(GraphicsBackend3D.OPENGL, IllegalStateException("material refused")),
            IllegalStateException("no engine"),
        )) {
            var tries = 0
            val thrown = runCatching {
                VulkanFallbackPolicy.createSceneWithFallback<String>(preferOpenGL = false) {
                    tries += 1
                    throw failure
                }
            }.exceptionOrNull()
            assertSame(failure, thrown)
            assertEquals(1, tries)
        }

        // Both fail: two tries, and the last failure reaches the host, which opens 2D.
        var tries = 0
        val thrown = runCatching {
            VulkanFallbackPolicy.createSceneWithFallback<String>(preferOpenGL = false) { useOpenGL ->
                tries += 1
                throw Scene3DInitException(
                    if (useOpenGL) GraphicsBackend3D.OPENGL else GraphicsBackend3D.VULKAN,
                    IllegalStateException("material refused"),
                )
            }
        }.exceptionOrNull()
        assertEquals(GraphicsBackend3D.OPENGL, (thrown as Scene3DInitException).backend)
        assertEquals(2, tries)
    }

    @Test
    fun aFailedScene_destroysTheEngineBeforeTheProbeGoes() {
        val events = mutableListOf<String>()
        VulkanFallbackPolicy.abandonFailedScene({ events += "destroy" }, { events += "clear" })
        assertEquals(listOf("destroy", "clear"), events)

        // An engine that throws on the way out still lets the probe go: the app lives.
        events.clear()
        VulkanFallbackPolicy.abandonFailedScene({ throw IllegalStateException("half made") }, { events += "clear" })
        assertEquals(listOf("clear"), events)
    }

    // MARK: - Source Wiring, Purity & Trilingual Copy Guards

    @Test
    fun decision1814_policyIsPureKotlin_wiredAcrossApp_andTrilingualStringsAreComplete() {
        // Pure Kotlin policy: zero Android or Compose framework imports.
        val policy = StringsAndWiringTestSources.source("VulkanFallbackPolicy.kt")
        assertFalse(policy.contains("import android"))
        assertFalse(policy.contains("import androidx"))

        // AppPreferencesStore persists both keys and commits synchronously when arming the probe.
        val prefs = StringsAndWiringTestSources.source("AppPreferences.kt")
        assertTrue(prefs.contains("class AppPreferencesStore(context: Context) : GraphicsBackendPreferenceStore"))
        assertTrue(prefs.contains("""const val KEY_PREFER_OPENGL_3D = "prefer_opengl_3d""""))
        assertTrue(prefs.contains("""const val KEY_VULKAN_STARTUP_PROBE_PENDING = "vulkan_startup_probe_pending""""))
        assertTrue(prefs.contains("""const val KEY_3D_STARTUP_PROBE = "startup_probe_3d""""))
        assertTrue(prefs.contains("""const val KEY_START_IN_2D_AFTER_CRASH = "start_in_2d_after_3d_crash""""))
        assertTrue(prefs.contains("editor.commit()"))

        // MainActivity resolves startup after initializeFromDevice, keeps --ez opengl3d, and wires callbacks.
        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        val initIdx = activity.indexOf("runtimeGuard.initializeFromDevice(")
        val resolveIdx = activity.indexOf("VulkanFallbackPolicy.resolveStartup(")
        assertTrue("resolveStartup must run after initializeFromDevice", initIdx in 0 until resolveIdx)
        assertTrue(activity.contains("""intent?.hasExtra("opengl3d")"""))
        assertTrue(activity.contains("onPreferOpenGL3DChange = { enabled -> prefsStore.savePreferOpenGL3D(enabled) }"))
        assertTrue(activity.contains("prefsStore.saveStartupProbe(backend?.let { GraphicsStartupProbe(it, Process.myPid()) })"))
        assertTrue(activity.contains("onReturnTo3D = { prefsStore.saveStartIn2D(false) }"))
        // Decision 1829: the save is cleared of the 3D crash before the session reads one.
        val clearIdx = activity.indexOf("clearSaveSuspicionAfter3DCrash(saveRepository, graphicsStartup)")
        assertTrue(clearIdx in resolveIdx until activity.indexOf("session = GameSession("))
        assertTrue(activity.contains("initialGraphicsNotice = initialGraphicsNotice"))

        // FilamentMap3D uses createEngineWithFallback, safely reports 3D unavailability, keys AndroidView, and clears probe.
        val map3d = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map3d.contains("onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit = {}"))
        assertTrue(map3d.contains("on3DUnavailable: () -> Unit = {}"))
        assertTrue(map3d.contains("VulkanFallbackPolicy.createEngineWithFallback("))
        assertTrue(map3d.contains("VulkanFallbackPolicy.createSceneWithFallback("))
        assertTrue(map3d.contains("VulkanFallbackPolicy.abandonFailedScene("))
        assertTrue(map3d.contains("throw Scene3DInitException(created.backend, t)"))
        assertTrue(map3d.contains("key(controller) {"))
        assertTrue(map3d.contains("probeTracker.onFrameRendered(SystemClock.elapsedRealtime())"))
        val destroySection = map3d.substring(map3d.indexOf("fun destroy()"), map3d.indexOf("private fun createEngine("))
        assertTrue(
            "probe must clear only after engine.destroy() finishes cleanly",
            destroySection.indexOf("engine.destroy()") in 0 until destroySection.indexOf("clearActiveProbe()"),
        )

        // GameScreen cleanly remounts 3D engine on toggle and falls back to MAP_2D on unavailability.
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("onPreferOpenGL3DChange: (Boolean) -> Unit = {}"))
        assertTrue(screen.contains("initialGraphicsNotice: GraphicsFallbackNotice? = null"))
        assertTrue(screen.contains("onGraphicsProbeChange: (GraphicsBackend3D?) -> Unit = {}"))
        assertTrue(screen.contains("if (mode == ViewMode.MAP_3D && initialMode == ViewMode.MAP_2D) onReturnTo3D()"))
        assertTrue(screen.contains("mode = ViewMode.MAP_2D"))
        assertTrue(screen.contains("GraphicsFallbackNotice.FALLBACK_TO_2D"))
        assertTrue(screen.contains("GraphicsFallbackNotice.AUTO_SWITCHED_TO_OPENGL"))
        assertTrue(screen.contains("GraphicsNoticeCard("))
        assertTrue(screen.contains("withFrameNanos"))

        // Settings panel exposes the 3D Compatibility Mode (OpenGL) switch with defaulted parameters.
        val panels = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        assertTrue(panels.contains("preferOpenGL3D: Boolean = false"))
        assertTrue(panels.contains("onPreferOpenGL3DChange: (Boolean) -> Unit = {}"))
        assertTrue(panels.contains("R.string.setting_opengl_compat_title"))
        assertTrue(panels.contains("R.string.setting_opengl_compat_sub"))

        // Trilingual strings: present, non-blank, 0 format args, translated, brand-neutral, no forbidden words.
        val needed = listOf(
            "setting_opengl_compat_title",
            "setting_opengl_compat_sub",
            "notice_3d_switched_to_opengl",
            "notice_3d_unavailable_fallback_2d",
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for (name in needed) {
            val enText = en[name].orEmpty()
            val zhText = zh[name].orEmpty()
            val jaText = ja[name].orEmpty()
            assertTrue("values lacks $name", enText.isNotBlank())
            assertTrue("values-zh-rTW lacks $name", zhText.isNotBlank())
            assertTrue("values-ja lacks $name", jaText.isNotBlank())
            assertFalse("en/$name unexpected format arg", enText.contains('%'))
            assertFalse("zh/$name unexpected format arg", zhText.contains('%'))
            assertFalse("ja/$name unexpected format arg", jaText.contains('%'))
            assertTrue("zh/$name must be localized", zhText != enText)
            assertTrue("ja/$name must be localized", jaText != enText)
            assertFalse("zh/$name must not use forbidden term 真實地圖", zhText.contains("真實地圖"))
            for (text in listOf(enText, zhText, jaText)) {
                val lower = text.lowercase()
                for (jargon in listOf("gamecore", "jni", "sharedpreferences", "sentinel", "filament", "sigsegv")) {
                    assertFalse("$name must not expose internal term '$jargon'", lower.contains(jargon))
                }
            }
        }
        assertEquals("3D Compatibility Mode (OpenGL)", en["setting_opengl_compat_title"])
        assertEquals("3D 相容模式（OpenGL）", zh["setting_opengl_compat_title"])
        assertEquals("3D 互換モード（OpenGL）", ja["setting_opengl_compat_title"])
    }
}
