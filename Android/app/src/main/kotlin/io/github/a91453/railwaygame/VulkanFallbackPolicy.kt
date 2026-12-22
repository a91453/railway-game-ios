package io.github.a91453.railwaygame

/**
 * Decision 1814 (Duet 188 A2): pure Kotlin policy and startup coordinator for
 * Filament 3D Vulkan native-crash auto-fallback to OpenGL ES 3.0 and safe
 * degradation to 2D when both 3D backends fail to initialize.
 *
 * Kept strictly free of Android and Compose framework imports so every crash
 * recovery rule, stability timer, QA intent override, and fallback path is
 * verified directly by JVM unit tests.
 */
enum class GraphicsBackend3D(val statsLabel: String) {
    VULKAN("Vulkan"),
    OPENGL("GLES 3.0"),
}

/** Gentle, dismissible player notices related to 3D graphics fallback. */
enum class GraphicsFallbackNotice {
    /** Previous launch died with `REASON_CRASH_NATIVE` while probing Vulkan; OpenGL mode enabled automatically. */
    AUTO_SWITCHED_TO_OPENGL,
    /** Both Vulkan and OpenGL ES 3.0 failed to initialize; switched safely to 2D map view. */
    FALLBACK_TO_2D,
}

/** Outcome of inspecting the prior launch's Vulkan startup probe marker. */
enum class VulkanStartupProbeOutcome {
    /** No pending Vulkan startup probe was left from the previous process run. */
    NO_PENDING_PROBE,
    /** Pending Vulkan probe coincided with a `REASON_CRASH_NATIVE` exit; persisted OpenGL compatibility mode. */
    NATIVE_CRASH_FALLBACK_TO_OPENGL,
    /** Pending Vulkan probe existed, but the latest exit was not `REASON_CRASH_NATIVE` (e.g. LMK / user swipe); cleared without changing backend. */
    NON_NATIVE_EXIT_CLEARED,
}

/** Startup backend resolution combining persisted settings, prior crash recovery, and QA intent overrides. */
data class VulkanStartupResolution(
    /** Effective backend choice for this launch (`true` = OpenGL ES 3.0, `false` = Vulkan with GLES fallback). */
    val effectivePreferOpenGL: Boolean,
    /** Persisted user/auto preference after resolving any pending Vulkan startup probe. */
    val persistedPreferOpenGL: Boolean,
    /** True when this launch automatically turned on OpenGL ES 3.0 due to a prior Vulkan native crash. */
    val autoFallbackToOpenGL: Boolean,
    /** Detailed classification of the previous startup probe state. */
    val probeOutcome: VulkanStartupProbeOutcome,
    /** True when the launch intent explicitly supplied `--ez opengl3d`. */
    val intentOverrideApplied: Boolean,
)

/** Result of attempting to create a 3D engine with Vulkan -> OpenGL ES 3.0 fallback. */
sealed interface Engine3DCreationResult<out T> {
    data class Created<T>(
        val engine: T,
        val backend: GraphicsBackend3D,
        /** True when Vulkan was attempted first, threw in JVM/JNI, and OpenGL ES 3.0 succeeded. */
        val fellBackFromVulkanError: Boolean = false,
    ) : Engine3DCreationResult<T>

    data class Unavailable(
        val vulkanError: Throwable?,
        val openGLError: Throwable,
    ) : Engine3DCreationResult<Nothing>
}

/** Persistence boundary for 3D graphics backend preference and Vulkan startup probe marker. */
interface GraphicsBackendPreferenceStore {
    fun loadPreferOpenGL3D(defaultValue: Boolean = false): Boolean
    fun savePreferOpenGL3D(enabled: Boolean)
    fun loadVulkanStartupProbePending(defaultValue: Boolean = false): Boolean
    fun saveVulkanStartupProbePending(pending: Boolean)
}

/** Pure JVM in-memory store for unit tests and previews. */
class InMemoryGraphicsBackendPreferenceStore(
    preferOpenGL3D: Boolean = false,
    vulkanStartupProbePending: Boolean = false,
) : GraphicsBackendPreferenceStore {
    private var preferOpenGL: Boolean = preferOpenGL3D
    private var probePending: Boolean = vulkanStartupProbePending

    override fun loadPreferOpenGL3D(defaultValue: Boolean): Boolean = preferOpenGL

    override fun savePreferOpenGL3D(enabled: Boolean) {
        preferOpenGL = enabled
    }

    override fun loadVulkanStartupProbePending(defaultValue: Boolean): Boolean = probePending

    override fun saveVulkanStartupProbePending(pending: Boolean) {
        probePending = pending
    }
}

/**
 * Tracks whether a Vulkan 3D engine session has rendered stably long enough to
 * clear the startup probe marker (following Decision 1421's "clear after stable"
 * pattern). Requires at least [minStableFrames] presented frames and
 * [minStableDurationMs] elapsed on a monotonic clock since the first drawn frame.
 */
class VulkanStartupProbeTracker(
    private val minStableDurationMs: Long = VulkanFallbackPolicy.STABLE_DURATION_MS,
    private val minStableFrames: Int = VulkanFallbackPolicy.MIN_STABLE_FRAMES,
) {
    private var active: Boolean = false
    private var firstFrameMs: Long? = null
    private var renderedFrames: Int = 0
    private var stabilized: Boolean = false

    val isActive: Boolean get() = active
    val isStabilized: Boolean get() = stabilized

    fun beginVulkanProbe() {
        active = true
        firstFrameMs = null
        renderedFrames = 0
        stabilized = false
    }

    /**
     * Records one successfully drawn Vulkan frame at monotonic timestamp [nowMs].
     * Returns `true` exactly once when the stability threshold is reached.
     */
    fun onFrameRendered(nowMs: Long): Boolean {
        if (!active || stabilized) return false
        renderedFrames += 1
        val start = firstFrameMs ?: nowMs.also { firstFrameMs = it }
        if (nowMs < start) {
            // Monotonic clock guard: re-anchor instead of clearing early on a backwards jump.
            firstFrameMs = nowMs
            return false
        }
        if (renderedFrames >= minStableFrames && (nowMs - start) >= minStableDurationMs) {
            stabilized = true
            active = false
            return true
        }
        return false
    }

    /**
     * Clears an active probe when Vulkan was cleanly torn down or aborted before
     * running (for example, immediate Java fallback to GLES or clean switch to 2D).
     * Returns `true` when an active probe was cleared.
     */
    fun cancelActiveProbe(): Boolean {
        if (!active) return false
        active = false
        firstFrameMs = null
        renderedFrames = 0
        return true
    }
}

object VulkanFallbackPolicy {
    /** Duration after the first presented Vulkan frame before clearing the startup probe (aligned with Decision 1421). */
    const val STABLE_DURATION_MS: Long = 5_000L

    /** Minimum presented frames required alongside [STABLE_DURATION_MS] so frame-1 swapchain hangs never clear early. */
    const val MIN_STABLE_FRAMES: Int = 2

    /**
     * Pure startup decision:
     * - Automatically enables OpenGL ES 3.0 ONLY when a prior Vulkan startup probe
     *   was left pending AND the most recent `ApplicationExitInfo` reason is
     *   `REASON_CRASH_NATIVE`.
     * - Non-native exits (LMK, user swipe, Java crash, ANR, or absent exit info)
     *   clear the stale probe without switching away from the default backend.
     * - Explicit launch intent extra (`--ez opengl3d true/false`) overrides the
     *   effective backend for this launch without mutating the persisted choice.
     */
    fun evaluateStartup(
        persistedPreferOpenGL: Boolean,
        vulkanStartupProbePending: Boolean,
        exitSummary: ProcessExitSummary,
        intentPreferOpenGL: Boolean? = null,
    ): VulkanStartupResolution {
        val latestWasNativeCrash =
            exitSummary.latestReasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE
        val probeOutcome: VulkanStartupProbeOutcome
        val nextPersisted: Boolean
        val autoFallback: Boolean

        if (vulkanStartupProbePending) {
            if (latestWasNativeCrash) {
                probeOutcome = VulkanStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL
                nextPersisted = true
                autoFallback = true
            } else {
                probeOutcome = VulkanStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED
                nextPersisted = persistedPreferOpenGL
                autoFallback = false
            }
        } else {
            probeOutcome = VulkanStartupProbeOutcome.NO_PENDING_PROBE
            nextPersisted = persistedPreferOpenGL
            autoFallback = false
        }

        val effective = intentPreferOpenGL ?: nextPersisted
        return VulkanStartupResolution(
            effectivePreferOpenGL = effective,
            persistedPreferOpenGL = nextPersisted,
            autoFallbackToOpenGL = autoFallback,
            probeOutcome = probeOutcome,
            intentOverrideApplied = intentPreferOpenGL != null,
        )
    }

    /**
     * Evaluates startup fallback against [store] and persists any required update
     * (enabling `preferOpenGL3D` on Vulkan native crash and clearing any stale probe).
     */
    fun resolveStartup(
        store: GraphicsBackendPreferenceStore,
        exitSummary: ProcessExitSummary,
        intentPreferOpenGL: Boolean? = null,
    ): VulkanStartupResolution {
        val persisted = store.loadPreferOpenGL3D()
        val probePending = store.loadVulkanStartupProbePending()
        val resolution = evaluateStartup(
            persistedPreferOpenGL = persisted,
            vulkanStartupProbePending = probePending,
            exitSummary = exitSummary,
            intentPreferOpenGL = intentPreferOpenGL,
        )
        when (resolution.probeOutcome) {
            VulkanStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL -> {
                store.savePreferOpenGL3D(true)
                store.saveVulkanStartupProbePending(false)
            }
            VulkanStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED -> {
                store.saveVulkanStartupProbePending(false)
            }
            VulkanStartupProbeOutcome.NO_PENDING_PROBE -> Unit
        }
        return resolution
    }

    /**
     * Attempts to build a 3D engine with Vulkan -> OpenGL ES 3.0 -> Unavailable fallback:
     * - When [preferOpenGL] is `false`, arms [onVulkanProbeStart] synchronously before
     *   calling [createVulkan]. On any thrown [Throwable], clears the probe via
     *   [onVulkanProbeAborted], notifies [onVulkanError], and tries [createOpenGL].
     * - Wraps [createOpenGL] in `try/catch (Throwable)` so a broken GLES driver never
     *   crashes the app; instead returns [Engine3DCreationResult.Unavailable] so the UI
     *   can safely drop to 2D map mode (`ViewMode.MAP_2D`).
     */
    fun <T> createEngineWithFallback(
        preferOpenGL: Boolean,
        onVulkanProbeStart: () -> Unit = {},
        onVulkanProbeAborted: () -> Unit = {},
        onVulkanError: (Throwable) -> Unit = {},
        createVulkan: () -> T,
        createOpenGL: () -> T,
    ): Engine3DCreationResult<T> {
        var vulkanError: Throwable? = null
        if (!preferOpenGL) {
            onVulkanProbeStart()
            try {
                return Engine3DCreationResult.Created(
                    engine = createVulkan(),
                    backend = GraphicsBackend3D.VULKAN,
                    fellBackFromVulkanError = false,
                )
            } catch (t: Throwable) {
                vulkanError = t
                onVulkanProbeAborted()
                onVulkanError(t)
            }
        }
        return try {
            Engine3DCreationResult.Created(
                engine = createOpenGL(),
                backend = GraphicsBackend3D.OPENGL,
                fellBackFromVulkanError = vulkanError != null,
            )
        } catch (t: Throwable) {
            Engine3DCreationResult.Unavailable(
                vulkanError = vulkanError,
                openGLError = t,
            )
        }
    }
}
