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
 * [VulkanStartupProbeTracker], GLES failure 2D fallback, QA intent precedence,
 * and trilingual/wiring invariants.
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
            vulkanStartupProbePending = true,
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
        assertEquals(VulkanStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL, resolution.probeOutcome)
        assertFalse(resolution.intentOverrideApplied)

        // Persisted state: OpenGL enabled permanently and probe cleared.
        assertTrue(store.loadPreferOpenGL3D())
        assertFalse(store.loadVulkanStartupProbePending())

        // Subsequent launch continues on OpenGL without re-triggering the one-time notice.
        val nextLaunch = VulkanFallbackPolicy.resolveStartup(
            store = store,
            exitSummary = exits,
            intentPreferOpenGL = null,
        )
        assertTrue(nextLaunch.effectivePreferOpenGL)
        assertTrue(nextLaunch.persistedPreferOpenGL)
        assertFalse(nextLaunch.autoFallbackToOpenGL)
        assertEquals(VulkanStartupProbeOutcome.NO_PENDING_PROBE, nextLaunch.probeOutcome)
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
                vulkanStartupProbePending = true,
            )
            val resolution = VulkanFallbackPolicy.resolveStartup(
                store = store,
                exitSummary = summary,
                intentPreferOpenGL = null,
            )
            assertFalse("$label must not switch to OpenGL", resolution.effectivePreferOpenGL)
            assertFalse("$label must not persist OpenGL", resolution.persistedPreferOpenGL)
            assertFalse("$label must not set autoFallbackToOpenGL", resolution.autoFallbackToOpenGL)
            assertEquals("$label outcome", VulkanStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, resolution.probeOutcome)
            assertFalse("$label store preferOpenGL3D", store.loadPreferOpenGL3D())
            assertFalse("$label store probe must be cleared", store.loadVulkanStartupProbePending())
        }
    }

    @Test
    fun pendingProbeWithOlderCrashNativeBehindNewerLmkOrUserExit_doesNotMisclassifyAsVulkanCrash() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
            vulkanStartupProbePending = true,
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
        assertEquals(VulkanStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED, resolution.probeOutcome)
        assertFalse(store.loadPreferOpenGL3D())
        assertFalse(store.loadVulkanStartupProbePending())
    }

    // MARK: - Stability Tracker & Post-Stability Immunity

    @Test
    fun probeTracker_clearsOnlyAfterStableFramesAndDuration_andPreventsLaterFalseFallback() {
        val store = InMemoryGraphicsBackendPreferenceStore(
            preferOpenGL3D = false,
            vulkanStartupProbePending = false,
        )
        val tracker = VulkanStartupProbeTracker(
            minStableDurationMs = VulkanFallbackPolicy.STABLE_DURATION_MS,
            minStableFrames = VulkanFallbackPolicy.MIN_STABLE_FRAMES,
        )

        // Arm before Vulkan engine init.
        tracker.beginVulkanProbe()
        store.saveVulkanStartupProbePending(true)
        assertTrue(tracker.isActive)
        assertFalse(tracker.isStabilized)

        // Frame 1 at t = 10,000 ms: anchors window, does not clear.
        assertFalse(tracker.onFrameRendered(10_000L))
        assertTrue(tracker.isActive)
        assertTrue(store.loadVulkanStartupProbePending())

        // Frame 2 at t = 14,999 ms (1 ms short of 5 s): still armed.
        assertFalse(tracker.onFrameRendered(14_999L))
        assertTrue(tracker.isActive)

        // Backwards clock jump re-anchors cleanly without clearing early.
        assertFalse(tracker.onFrameRendered(8_000L))
        assertFalse(tracker.onFrameRendered(12_999L))
        assertTrue(tracker.isActive)

        // Crossing 5,000 ms after re-anchored timestamp clears probe exactly once.
        assertTrue(tracker.onFrameRendered(13_000L))
        store.saveVulkanStartupProbePending(false)
        assertFalse(tracker.isActive)
        assertTrue(tracker.isStabilized)
        assertFalse(store.loadVulkanStartupProbePending())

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
        assertEquals(VulkanStartupProbeOutcome.NO_PENDING_PROBE, nextLaunch.probeOutcome)
        assertFalse(store.loadPreferOpenGL3D())
    }

    @Test
    fun probeTracker_cancelActiveProbeClearsOnlyWhenArmed() {
        val tracker = VulkanStartupProbeTracker()
        assertFalse(tracker.cancelActiveProbe())

        tracker.beginVulkanProbe()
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
            vulkanStartupProbePending = true,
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
        assertFalse(crashStore.loadVulkanStartupProbePending())
    }

    // MARK: - Engine Creation Protection (Vulkan -> GLES -> Safe 2D Fallback)

    @Test
    fun createEngineWithFallback_vulkanSuccessArmsProbeAndSkipsOpenGL() {
        val events = mutableListOf<String>()
        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = false,
            onVulkanProbeStart = { events += "probe-start" },
            onVulkanProbeAborted = { events += "probe-abort" },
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
        assertEquals(listOf("probe-start", "create-vk"), events)
    }

    @Test
    fun createEngineWithFallback_vulkanThrows_abortsProbeAndFallsBackToOpenGL() {
        val events = mutableListOf<String>()
        val vkBoom = IllegalStateException("vkCreateDevice failed")
        var reportedError: Throwable? = null

        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = false,
            onVulkanProbeStart = { events += "probe-start" },
            onVulkanProbeAborted = { events += "probe-abort" },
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
        assertEquals(listOf("probe-start", "create-vk", "probe-abort", "vk-error", "create-gl"), events)
    }

    @Test
    fun createEngineWithFallback_preferOpenGL_skipsVulkanAndNeverArmsProbe() {
        val events = mutableListOf<String>()
        val result = VulkanFallbackPolicy.createEngineWithFallback(
            preferOpenGL = true,
            onVulkanProbeStart = { events += "probe-start" },
            onVulkanProbeAborted = { events += "probe-abort" },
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
        assertEquals(listOf("create-gl"), events)
    }

    @Test
    fun createEngineWithFallback_bothVulkanAndOpenGLFail_returnsUnavailableWithoutThrowing() {
        val vkBoom = RuntimeException("Vulkan init failed")
        val glBoom = IllegalStateException("EGL context failed")
        val events = mutableListOf<String>()

        val result = VulkanFallbackPolicy.createEngineWithFallback<String>(
            preferOpenGL = false,
            onVulkanProbeStart = { events += "probe-start" },
            onVulkanProbeAborted = { events += "probe-abort" },
            onVulkanError = { events += "vk-error" },
            createVulkan = { throw vkBoom },
            createOpenGL = { throw glBoom },
        )

        assertTrue(result is Engine3DCreationResult.Unavailable)
        val unavailable = result as Engine3DCreationResult.Unavailable
        assertSame(vkBoom, unavailable.vulkanError)
        assertSame(glBoom, unavailable.openGLError)
        assertEquals(listOf("probe-start", "probe-abort", "vk-error"), events)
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
        assertTrue(prefs.contains("editor.commit()"))

        // MainActivity resolves startup after initializeFromDevice, keeps --ez opengl3d, and wires callbacks.
        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        val initIdx = activity.indexOf("runtimeGuard.initializeFromDevice(")
        val resolveIdx = activity.indexOf("VulkanFallbackPolicy.resolveStartup(")
        assertTrue("resolveStartup must run after initializeFromDevice", initIdx in 0 until resolveIdx)
        assertTrue(activity.contains("""intent?.hasExtra("opengl3d")"""))
        assertTrue(activity.contains("onPreferOpenGL3DChange = { enabled -> prefsStore.savePreferOpenGL3D(enabled) }"))
        assertTrue(activity.contains("onVulkanProbePendingChange = { pending -> prefsStore.saveVulkanStartupProbePending(pending) }"))
        assertTrue(activity.contains("initialGraphicsNotice = initialGraphicsNotice"))

        // FilamentMap3D uses createEngineWithFallback, safely reports 3D unavailability, keys AndroidView, and clears probe.
        val map3d = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map3d.contains("onVulkanProbePendingChange: (Boolean) -> Unit = {}"))
        assertTrue(map3d.contains("on3DUnavailable: () -> Unit = {}"))
        assertTrue(map3d.contains("VulkanFallbackPolicy.createEngineWithFallback("))
        assertTrue(map3d.contains("key(controller) {"))
        assertTrue(map3d.contains("probeTracker.onFrameRendered(SystemClock.elapsedRealtime())"))
        val destroySection = map3d.substring(map3d.indexOf("fun destroy()"), map3d.indexOf("private fun createEngine("))
        assertTrue(
            "probe must clear only after engine.destroy() finishes cleanly",
            destroySection.indexOf("engine.destroy()") in 0 until destroySection.indexOf("probeTracker.cancelActiveProbe()"),
        )

        // GameScreen cleanly remounts 3D engine on toggle and falls back to MAP_2D on unavailability.
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("onPreferOpenGL3DChange: (Boolean) -> Unit = {}"))
        assertTrue(screen.contains("initialGraphicsNotice: GraphicsFallbackNotice? = null"))
        assertTrue(screen.contains("onVulkanProbePendingChange: (Boolean) -> Unit = {}"))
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
