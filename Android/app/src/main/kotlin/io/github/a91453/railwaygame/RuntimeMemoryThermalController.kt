// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.app.ActivityManager
import android.content.Context
import android.os.Debug
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Cached Android memory sample produced at most once every 5 seconds. */
data class MemoryTelemetrySample(
    val pssMb: Int = -1,
    val nativeHeapMb: Int = -1,
    val availMb: Int = -1,
    val lowMemory: Boolean = false,
)

/**
 * Decision 1769: Android lifecycle host around [RuntimeMemoryThermalGuard].
 *
 * Reads `ActivityManager.MemoryInfo` and `getHistoricalProcessExitReasons` on
 * startup, listens to `PowerManager.OnThermalStatusChangedListener` between
 * `onStart` and `onStop`, forwards `onTrimMemory` / `onLowMemory` signals to
 * both 2D MapLibre and 3D Filament via [state], and rate-limits
 * `Debug.getMemoryInfo()` PSS polling to at least 5 seconds per sample.
 */
class RuntimeMemoryThermalController(
    private val guard: RuntimeMemoryThermalGuard = RuntimeMemoryThermalGuard(),
    private val pssThrottle: PssSampleThrottle = PssSampleThrottle(),
) {
    private val _state = MutableStateFlow(guard.snapshot())
    val state: StateFlow<GuardSnapshot> = _state.asStateFlow()

    fun currentSnapshot(): GuardSnapshot = guard.snapshot()

    @Volatile
    private var cachedSample = MemoryTelemetrySample()

    private val thermalListener = PowerManager.OnThermalStatusChangedListener { status ->
        onThermalStatusChanged(status)
    }
    private var thermalRegistered = false

    fun initializeFromDevice(
        context: Context,
        initialTier: RenderTier3D,
        intentTierOverride: Boolean,
        nowMs: Long = SystemClock.elapsedRealtime(),
    ) {
        val appContext = context.applicationContext
        val am = runCatching { appContext.getSystemService(ActivityManager::class.java) }.getOrNull()
        var totalMem = 0L
        var availMb = -1
        var lowMem = false
        var isLowRam = false
        if (am != null) {
            runCatching {
                val memInfo = ActivityManager.MemoryInfo()
                am.getMemoryInfo(memInfo)
                totalMem = memInfo.totalMem
                availMb = (memInfo.availMem / BYTES_PER_MIB).toInt().coerceAtLeast(0)
                lowMem = memInfo.lowMemory
                isLowRam = am.isLowRamDevice
            }.onFailure { e ->
                Log.w(TAG, "Unable to read ActivityManager.MemoryInfo", e)
            }
        }
        val exits = readHistoricalExits(appContext, am)
        guard.configureDevice(
            totalMemoryBytes = totalMem,
            isLowRamDevice = isLowRam,
            exitSummary = exits,
            nowMs = nowMs,
        )
        guard.setRequestedRenderTier(
            tier = initialTier,
            intentOverride = intentTierOverride,
            nowMs = nowMs,
        )
        if (availMb >= 0 || lowMem) {
            guard.updateMemoryPressure(availMb, lowMem, nowMs)
            cachedSample = cachedSample.copy(availMb = availMb, lowMemory = lowMem)
        }
        val snap = guard.snapshot(nowMs)
        _state.value = snap
        Log.i(
            TAG,
            "Device memory tier=${snap.deviceMemoryTier} total=${formatStorageBytes(snap.totalMemoryBytes)} " +
                "lowRam=$isLowRam reqTier=${snap.requestedTier} effTier=${snap.effectiveTier} " +
                "cascades=${snap.shadowCascades} exits=[${exits.diagnosticLine}]",
        )
    }

    fun startThermalMonitoring(context: Context, nowMs: Long = SystemClock.elapsedRealtime()) {
        if (thermalRegistered) return
        val appContext = context.applicationContext
        val pm = runCatching { appContext.getSystemService(PowerManager::class.java) }.getOrNull() ?: return
        runCatching {
            val current = pm.currentThermalStatus
            publish(guard.onThermalStatusChanged(current, nowMs))
            pm.addThermalStatusListener(appContext.mainExecutor, thermalListener)
            thermalRegistered = true
        }.onFailure { e ->
            Log.w(TAG, "PowerManager thermal listener unavailable", e)
        }
    }

    fun stopThermalMonitoring(context: Context) {
        if (!thermalRegistered) return
        val appContext = context.applicationContext
        val pm = runCatching { appContext.getSystemService(PowerManager::class.java) }.getOrNull()
        if (pm != null) {
            runCatching { pm.removeThermalStatusListener(thermalListener) }
                .onFailure { e -> Log.w(TAG, "Failed to remove thermal listener", e) }
        }
        thermalRegistered = false
    }

    fun setRequestedRenderTier(
        tier: RenderTier3D,
        fromIntentOverride: Boolean = false,
        nowMs: Long = SystemClock.elapsedRealtime(),
    ) {
        val snap = guard.setRequestedRenderTier(tier, intentOverride = fromIntentOverride, nowMs = nowMs)
        publish(snap)
    }

    fun onTrimMemory(level: Int, nowMs: Long = SystemClock.elapsedRealtime()) {
        val outcome = guard.onTrimMemory(level, nowMs)
        publish(outcome.snapshot)
        Log.i(
            TAG,
            "onTrimMemory(level=$level) trimCount=${outcome.snapshot.trimCount} " +
                "release3D=${outcome.action.releaseFilamentCaches} map2DLowMem=${outcome.action.notifyMapLibreLowMemory} " +
                "effTier=${outcome.snapshot.effectiveTier}",
        )
    }

    fun onLowMemory(nowMs: Long = SystemClock.elapsedRealtime()) {
        val outcome = guard.onLowMemory(nowMs)
        cachedSample = cachedSample.copy(lowMemory = true)
        publish(outcome.snapshot)
        Log.i(
            TAG,
            "onLowMemory() trimCount=${outcome.snapshot.trimCount} effTier=${outcome.snapshot.effectiveTier}",
        )
    }

    fun onThermalStatusChanged(status: Int, nowMs: Long = SystemClock.elapsedRealtime()) {
        val previous = _state.value
        val next = guard.onThermalStatusChanged(status, nowMs)
        publish(next)
        if (previous.thermalLevel != next.thermalLevel || previous.thermalThrottled != next.thermalThrottled) {
            Log.i(
                TAG,
                "thermal=${next.thermalLevel}(code=$status) throttled=${next.thermalThrottled} " +
                    "cooldownMs=${next.thermalCooldownRemainingMs} effTier=${next.effectiveTier}",
            )
        }
    }

    /**
     * Advances thermal/memory cooldowns on every stats tick, and samples
     * `Debug.getMemoryInfo()` + `ActivityManager.getMemoryInfo()` at most once
     * every 5 seconds to keep per-frame overhead negligible.
     */
    fun sampleMemoryIfDue(
        context: Context,
        nowMs: Long = SystemClock.elapsedRealtime(),
    ): MemoryTelemetrySample {
        if (pssThrottle.shouldSample(nowMs)) {
            pssThrottle.markSampled(nowMs)
            val appContext = context.applicationContext
            val pssMb = runCatching {
                val info = Debug.MemoryInfo()
                Debug.getMemoryInfo(info)
                (info.totalPss / 1024).coerceAtLeast(0)
            }.getOrDefault(cachedSample.pssMb)
            val nativeHeapMb = runCatching {
                (Debug.getNativeHeapAllocatedSize() / BYTES_PER_MIB).toInt().coerceAtLeast(0)
            }.getOrDefault(cachedSample.nativeHeapMb)
            var availMb = cachedSample.availMb
            var lowMem = cachedSample.lowMemory
            try {
                val am = appContext.getSystemService(ActivityManager::class.java)
                if (am != null) {
                    val memInfo = ActivityManager.MemoryInfo()
                    am.getMemoryInfo(memInfo)
                    availMb = (memInfo.availMem / BYTES_PER_MIB).toInt().coerceAtLeast(0)
                    lowMem = memInfo.lowMemory
                }
            } catch (_: Throwable) {
                // Keep cached availability if ActivityManager cannot be queried.
            }
            val nextSample = MemoryTelemetrySample(
                pssMb = pssMb,
                nativeHeapMb = nativeHeapMb,
                availMb = availMb,
                lowMemory = lowMem,
            )
            cachedSample = nextSample
            publish(guard.updateMemoryPressure(availMb, lowMem, nowMs))
            return nextSample
        }
        publish(guard.tick(nowMs))
        return cachedSample
    }

    private fun readHistoricalExits(context: Context, am: ActivityManager?): ProcessExitSummary {
        if (am == null) return ProcessExitSummary.EMPTY
        val records = runCatching {
            am.getHistoricalProcessExitReasons(context.packageName, 0, MAX_EXIT_REASONS)
                .map { info ->
                    ProcessExitRecord(
                        reasonCode = info.reason,
                        timestampMs = info.timestamp,
                        pssKb = info.pss,
                        rssKb = info.rss,
                        description = info.description,
                        pid = info.pid,
                    )
                }
        }.onFailure { e ->
            Log.w(TAG, "Unable to read historical process exit reasons", e)
        }.getOrElse { emptyList() }
        return ProcessExitSummary.analyze(records)
    }

    private fun publish(next: GuardSnapshot) {
        if (_state.value != next) {
            _state.value = next
        }
    }

    private companion object {
        const val TAG = "RuntimeMemThermal"
        const val MAX_EXIT_REASONS = 5
        const val BYTES_PER_MIB = 1024L * 1024L
    }
}
