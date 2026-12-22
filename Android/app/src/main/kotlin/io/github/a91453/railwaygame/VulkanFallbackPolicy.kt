package io.github.a91453.railwaygame

/**
 * Decision 1814 (Duet 188 A2): pure Kotlin policy and startup coordinator for
 * Filament 3D native-crash recovery and safe degradation to 2D when both 3D
 * backends fail to initialize.
 *
 * Decision 1829: the startup probe names the backend being tried. A native
 * crash on Vulkan opens the next launch on OpenGL ES 3.0; one on OpenGL ES 3.0
 * opens it on the 2D map, until the player goes back to 3D.
 *
 * Kept strictly free of Android and Compose framework imports so every crash
 * recovery rule, stability timer, QA intent override, and fallback path is
 * verified directly by JVM unit tests.
 */
enum class GraphicsBackend3D(val statsLabel: String, val storageKey: String) {
    VULKAN("Vulkan", "vulkan"),
    OPENGL("GLES 3.0", "opengl"),
}

/** Gentle, dismissible player notices related to 3D graphics fallback. */
enum class GraphicsFallbackNotice {
    /** Previous launch died with `REASON_CRASH_NATIVE` while probing Vulkan; OpenGL mode enabled automatically. */
    AUTO_SWITCHED_TO_OPENGL,
    /** 3D could not start (both backends failed to initialize, or OpenGL ES 3.0 died natively); switched safely to 2D map view. */
    FALLBACK_TO_2D,
}

/**
 * Decision 1829: the marker on the disk while a 3D backend is being tried.
 * [pid] is the process that wrote it, compared with the pid of the latest
 * `ApplicationExitInfo`: an older crash still on record (after a power cut, or
 * a second Activity in the same process) is not this probe's crash. `null` for
 * a marker written before decision 1829.
 */
data class GraphicsStartupProbe(val backend: GraphicsBackend3D, val pid: Int? = null) {
    fun toStorageValue(): String = if (pid == null) backend.storageKey else "${backend.storageKey}:$pid"

    companion object {
        /** `null` for no marker, or one that cannot be understood. */
        fun parse(raw: String?): GraphicsStartupProbe? {
            val parts = raw?.split(':', limit = 2) ?: return null
            val backend = GraphicsBackend3D.entries.firstOrNull { it.storageKey == parts[0] } ?: return null
            return GraphicsStartupProbe(backend, parts.getOrNull(1)?.toIntOrNull())
        }
    }
}

/** Outcome of inspecting the prior launch's 3D startup probe marker. */
enum class GraphicsStartupProbeOutcome {
    /** No pending startup probe was left from the previous process run. */
    NO_PENDING_PROBE,
    /** Vulkan was being tried when the process died with `REASON_CRASH_NATIVE`; persisted OpenGL compatibility mode. */
    NATIVE_CRASH_FALLBACK_TO_OPENGL,
    /** OpenGL ES 3.0 was being tried when the process died with `REASON_CRASH_NATIVE`; persisted opening in 2D. */
    NATIVE_CRASH_FALLBACK_TO_2D,
    /** A probe was pending, but its process did not end with `REASON_CRASH_NATIVE` (e.g. LMK / user swipe); cleared without changing backend. */
    NON_NATIVE_EXIT_CLEARED,
}

/** Startup backend resolution combining persisted settings, prior crash recovery, and QA intent overrides. */
data class GraphicsStartupResolution(
    /** Effective backend choice for this launch (`true` = OpenGL ES 3.0, `false` = Vulkan with GLES fallback). */
    val effectivePreferOpenGL: Boolean,
    /** Persisted user/auto preference after resolving any pending startup probe. */
    val persistedPreferOpenGL: Boolean,
    /**
     * Decision 1829: open on the 2D map, OpenGL ES 3.0 having died natively on
     * this device; stays until the player switches back to 3D.
     */
    val startIn2D: Boolean,
    /** Detailed classification of the previous startup probe state. */
    val probeOutcome: GraphicsStartupProbeOutcome,
    /** True when the launch intent explicitly supplied `--ez opengl3d`. */
    val intentOverrideApplied: Boolean,
) {
    /** True when this launch automatically turned on OpenGL ES 3.0 due to a prior Vulkan native crash. */
    val autoFallbackToOpenGL: Boolean
        get() = probeOutcome == GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL

    /** True when this launch automatically opens in 2D due to a prior OpenGL ES 3.0 native crash. */
    val autoFallbackTo2D: Boolean
        get() = probeOutcome == GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_2D

    /** Decision 1829: the 3D backend, not the save that was open, ended the previous launch. */
    val previousLaunchDiedIn3D: Boolean get() = autoFallbackToOpenGL || autoFallbackTo2D

    /**
     * What to tell the player, once, at the launch right after the crash;
     * [opensIn3D] is the view this launch really opens with.
     */
    fun notice(opensIn3D: Boolean): GraphicsFallbackNotice? = when {
        !previousLaunchDiedIn3D -> null
        startIn2D -> if (opensIn3D) null else GraphicsFallbackNotice.FALLBACK_TO_2D
        else -> GraphicsFallbackNotice.AUTO_SWITCHED_TO_OPENGL
    }
}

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

/**
 * Decision 1829: the engine was made on [backend], and what the scene needs
 * (materials, textures, lights, models) then failed. The engine is destroyed
 * already ([VulkanFallbackPolicy.abandonFailedScene]).
 */
class Scene3DInitException(
    val backend: GraphicsBackend3D,
    cause: Throwable,
) : IllegalStateException("3D scene initialization failed on ${backend.statsLabel}", cause)

/** Persistence boundary for 3D graphics backend preference and the 3D startup probe marker. */
interface GraphicsBackendPreferenceStore {
    fun loadPreferOpenGL3D(defaultValue: Boolean = false): Boolean
    fun savePreferOpenGL3D(enabled: Boolean)
    /** Decision 1829: whether the game opens on the 2D map after OpenGL ES 3.0 died natively. */
    fun loadStartIn2D(): Boolean
    fun saveStartIn2D(enabled: Boolean)
    fun loadStartupProbe(): GraphicsStartupProbe?
    /**
     * Writes [probe], or takes the marker away for `null`. With [durable] it,
     * and every change saved before it, is on the disk before this returns.
     */
    fun saveStartupProbe(probe: GraphicsStartupProbe?, durable: Boolean = probe != null)
}

/** Pure JVM in-memory store for unit tests and previews. */
class InMemoryGraphicsBackendPreferenceStore(
    private var preferOpenGL3D: Boolean = false,
    private var startupProbe: GraphicsStartupProbe? = null,
    private var startIn2D: Boolean = false,
) : GraphicsBackendPreferenceStore {
    override fun loadPreferOpenGL3D(defaultValue: Boolean): Boolean = preferOpenGL3D

    override fun savePreferOpenGL3D(enabled: Boolean) {
        preferOpenGL3D = enabled
    }

    override fun loadStartIn2D(): Boolean = startIn2D

    override fun saveStartIn2D(enabled: Boolean) {
        startIn2D = enabled
    }

    override fun loadStartupProbe(): GraphicsStartupProbe? = startupProbe

    override fun saveStartupProbe(probe: GraphicsStartupProbe?, durable: Boolean) {
        startupProbe = probe
    }
}

/**
 * Tracks whether a 3D engine session has rendered stably long enough to clear
 * the startup probe marker (following Decision 1421's "clear after stable"
 * pattern). Requires at least [minStableFrames] presented frames and
 * [minStableDurationMs] elapsed on a monotonic clock since the first drawn frame.
 */
class GraphicsStartupProbeTracker(
    private val minStableDurationMs: Long = VulkanFallbackPolicy.STABLE_DURATION_MS,
    private val minStableFrames: Int = VulkanFallbackPolicy.MIN_STABLE_FRAMES,
) {
    private var active: Boolean = false
    private var firstFrameMs: Long? = null
    private var renderedFrames: Int = 0
    private var stabilized: Boolean = false

    val isActive: Boolean get() = active
    val isStabilized: Boolean get() = stabilized

    fun beginProbe() {
        active = true
        firstFrameMs = null
        renderedFrames = 0
        stabilized = false
    }

    /**
     * Records one successfully drawn frame at monotonic timestamp [nowMs].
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
     * Clears an active probe when the engine was cleanly torn down or aborted
     * before running (for example, immediate Java fallback to GLES or clean
     * switch to 2D). Returns `true` when an active probe was cleared.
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
    /** Duration after the first presented frame before clearing the startup probe (aligned with Decision 1421). */
    const val STABLE_DURATION_MS: Long = 5_000L

    /** Minimum presented frames required alongside [STABLE_DURATION_MS] so frame-1 swapchain hangs never clear early. */
    const val MIN_STABLE_FRAMES: Int = 2

    /**
     * Pure startup decision:
     * - Falls back ONLY when a prior startup probe was left pending AND the most
     *   recent `ApplicationExitInfo` is that process's `REASON_CRASH_NATIVE`:
     *   from Vulkan to OpenGL ES 3.0, from OpenGL ES 3.0 to the 2D map
     *   (decision 1829).
     * - Non-native exits (LMK, user swipe, Java crash, ANR, or absent exit info)
     *   clear the stale probe without switching away from the default backend.
     * - Explicit launch intent extra (`--ez opengl3d true/false`) overrides the
     *   effective backend for this launch without mutating the persisted choice.
     *
     * [persistedStartIn2D] outlives a later Vulkan crash: OpenGL ES 3.0 is
     * known to die on this device, so the 2D map opens rather than it.
     */
    fun evaluateStartup(
        persistedPreferOpenGL: Boolean,
        startupProbe: GraphicsStartupProbe?,
        exitSummary: ProcessExitSummary,
        intentPreferOpenGL: Boolean? = null,
        persistedStartIn2D: Boolean = false,
    ): GraphicsStartupResolution {
        val probeDiedNatively = startupProbe != null &&
            exitSummary.latestReasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE &&
            (startupProbe.pid == null || exitSummary.latestPid == null || startupProbe.pid == exitSummary.latestPid)
        val probeOutcome = when {
            startupProbe == null -> GraphicsStartupProbeOutcome.NO_PENDING_PROBE
            !probeDiedNatively -> GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED
            startupProbe.backend == GraphicsBackend3D.VULKAN -> GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL
            else -> GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_2D
        }
        val nextPersisted =
            persistedPreferOpenGL || probeOutcome == GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL
        return GraphicsStartupResolution(
            effectivePreferOpenGL = intentPreferOpenGL ?: nextPersisted,
            persistedPreferOpenGL = nextPersisted,
            startIn2D = persistedStartIn2D || probeOutcome == GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_2D,
            probeOutcome = probeOutcome,
            intentOverrideApplied = intentPreferOpenGL != null,
        )
    }

    /**
     * Evaluates startup fallback against [store] and persists any required update
     * (`preferOpenGL3D` after a Vulkan native crash, opening in 2D after an
     * OpenGL ES 3.0 one), clearing any stale probe. All of it is on the disk
     * before this returns, so a launch that dies while it reads a save is never
     * taken for a second crash of the same probe.
     */
    fun resolveStartup(
        store: GraphicsBackendPreferenceStore,
        exitSummary: ProcessExitSummary,
        intentPreferOpenGL: Boolean? = null,
    ): GraphicsStartupResolution {
        val resolution = evaluateStartup(
            persistedPreferOpenGL = store.loadPreferOpenGL3D(),
            startupProbe = store.loadStartupProbe(),
            exitSummary = exitSummary,
            intentPreferOpenGL = intentPreferOpenGL,
            persistedStartIn2D = store.loadStartIn2D(),
        )
        if (resolution.autoFallbackToOpenGL) store.savePreferOpenGL3D(true)
        if (resolution.autoFallbackTo2D) store.saveStartIn2D(true)
        if (resolution.probeOutcome != GraphicsStartupProbeOutcome.NO_PENDING_PROBE) {
            store.saveStartupProbe(null, durable = true)
        }
        return resolution
    }

    /**
     * Attempts to build a 3D engine with Vulkan -> OpenGL ES 3.0 -> Unavailable fallback:
     * - Arms [onProbeStart] synchronously with the backend right before
     *   [createVulkan] or [createOpenGL] is called. On any thrown [Throwable],
     *   clears the probe via [onProbeAborted]; after a Vulkan one it notifies
     *   [onVulkanError] and tries [createOpenGL].
     * - Wraps [createOpenGL] in `try/catch (Throwable)` so a broken GLES driver never
     *   crashes the app; instead returns [Engine3DCreationResult.Unavailable] so the UI
     *   can safely drop to 2D map mode (`ViewMode.MAP_2D`).
     */
    fun <T> createEngineWithFallback(
        preferOpenGL: Boolean,
        onProbeStart: (GraphicsBackend3D) -> Unit = {},
        onProbeAborted: () -> Unit = {},
        onVulkanError: (Throwable) -> Unit = {},
        createVulkan: () -> T,
        createOpenGL: () -> T,
    ): Engine3DCreationResult<T> {
        var vulkanError: Throwable? = null
        if (!preferOpenGL) {
            onProbeStart(GraphicsBackend3D.VULKAN)
            try {
                return Engine3DCreationResult.Created(
                    engine = createVulkan(),
                    backend = GraphicsBackend3D.VULKAN,
                    fellBackFromVulkanError = false,
                )
            } catch (t: Throwable) {
                vulkanError = t
                onProbeAborted()
                onVulkanError(t)
            }
        }
        onProbeStart(GraphicsBackend3D.OPENGL)
        return try {
            Engine3DCreationResult.Created(
                engine = createOpenGL(),
                backend = GraphicsBackend3D.OPENGL,
                fellBackFromVulkanError = vulkanError != null,
            )
        } catch (t: Throwable) {
            onProbeAborted()
            Engine3DCreationResult.Unavailable(
                vulkanError = vulkanError,
                openGLError = t,
            )
        }
    }

    /**
     * Decision 1829: builds the whole 3D scene, and once more on OpenGL ES 3.0
     * when the Vulkan engine was made but the scene on it was not
     * ([Scene3DInitException]). Any other failure is thrown on, and so is one of
     * the second try: the host then opens the 2D map.
     */
    fun <T> createSceneWithFallback(
        preferOpenGL: Boolean,
        onVulkanSceneError: (Throwable) -> Unit = {},
        createScene: (preferOpenGL: Boolean) -> T,
    ): T = try {
        createScene(preferOpenGL)
    } catch (failure: Scene3DInitException) {
        if (failure.backend != GraphicsBackend3D.VULKAN) throw failure
        onVulkanSceneError(failure)
        createScene(true)
    }

    /**
     * Decision 1829: gives up a scene that failed half made, in the order a
     * running one closes: the engine first, the probe after. A driver that dies
     * while the engine is destroyed leaves the probe for the next launch; an
     * engine that only throws does not.
     */
    fun abandonFailedScene(destroyEngine: () -> Unit, clearProbe: () -> Unit) {
        try {
            destroyEngine()
        } catch (_: Throwable) {
            // Best effort: the scene is given up either way.
        }
        clearProbe()
    }
}
