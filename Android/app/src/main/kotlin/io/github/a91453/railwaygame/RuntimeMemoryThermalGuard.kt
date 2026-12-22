package io.github.a91453.railwaygame

/**
 * Decision 1769: pure Kotlin runtime memory, thermal, 4 GB device-tier, and
 * historical exit-reason guard for Android 3D/2D rendering stability.
 *
 * Kept strictly free of Android and Compose framework imports so every state
 * transition, cooldown window, and trim rule is verified directly by JVM tests.
 */
enum class DeviceMemoryTier {
    LOW_RAM_4GB,
    STANDARD,
    UNKNOWN,
}

/** Mirrors `PowerManager.THERMAL_STATUS_*` codes (API 29+, native in minSdk 33). */
enum class ThermalLevel(val code: Int, val shortLabel: String) {
    NONE(0, "NONE"),
    LIGHT(1, "LIGHT"),
    MODERATE(2, "MOD"),
    SEVERE(3, "SEVERE"),
    CRITICAL(4, "CRIT"),
    EMERGENCY(5, "EMERG"),
    SHUTDOWN(6, "SHUTDOWN"),
    ;

    fun isSevereOrWorse(): Boolean = code >= RuntimeMemoryThermalGuard.THERMAL_STATUS_SEVERE

    companion object {
        fun fromCode(code: Int): ThermalLevel = when {
            code <= NONE.code -> NONE
            code == LIGHT.code -> LIGHT
            code == MODERATE.code -> MODERATE
            code == SEVERE.code -> SEVERE
            code == CRITICAL.code -> CRITICAL
            code == EMERGENCY.code -> EMERGENCY
            else -> SHUTDOWN
        }
    }
}

/** Classification of a `ComponentCallbacks2.onTrimMemory(level)` signal. */
data class TrimMemoryAction(
    val releaseFilamentCaches: Boolean,
    val notifyMapLibreLowMemory: Boolean,
    val triggerMemoryDegradation: Boolean,
    val recorded: Boolean,
)

/** Framework-independent view of an `ApplicationExitInfo` historical exit entry. */
data class ProcessExitRecord(
    val reasonCode: Int,
    val timestampMs: Long = 0L,
    val pssKb: Long = 0L,
    val rssKb: Long = 0L,
    val description: String? = null,
    /** Decision 1829: the process that ended, to match the 3D startup probe it left. */
    val pid: Int? = null,
)

/** Summary of recent process exits (LMK / OOM / crash / ANR) for startup diagnostics. */
data class ProcessExitSummary(
    val totalInspected: Int,
    val lmkExitCount: Int,
    val oomExitCount: Int,
    val lowMemoryExitCount: Int,
    val crashCount: Int,
    val anrCount: Int,
    val latestReasonCode: Int?,
    val latestReasonLabel: String,
    val latestLowMemoryPssMb: Int?,
    val latestLowMemoryTimestampMs: Long?,
    val diagnosticLine: String,
    /** Decision 1829: the pid of the latest exit, `null` when there is none on record. */
    val latestPid: Int? = null,
) {
    companion object {
        val EMPTY = ProcessExitSummary(
            totalInspected = 0,
            lmkExitCount = 0,
            oomExitCount = 0,
            lowMemoryExitCount = 0,
            crashCount = 0,
            anrCount = 0,
            latestReasonCode = null,
            latestReasonLabel = "NONE",
            latestLowMemoryPssMb = null,
            latestLowMemoryTimestampMs = null,
            diagnosticLine = "none",
        )

        fun reasonLabel(reasonCode: Int): String = when (reasonCode) {
            RuntimeMemoryThermalGuard.EXIT_REASON_UNKNOWN -> "UNKNOWN"
            RuntimeMemoryThermalGuard.EXIT_REASON_EXIT_SELF -> "EXIT_SELF"
            RuntimeMemoryThermalGuard.EXIT_REASON_SIGNALED -> "SIGNALED"
            RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY -> "LOW_MEMORY"
            RuntimeMemoryThermalGuard.EXIT_REASON_CRASH -> "CRASH"
            RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE -> "CRASH_NATIVE"
            RuntimeMemoryThermalGuard.EXIT_REASON_ANR -> "ANR"
            RuntimeMemoryThermalGuard.EXIT_REASON_INITIALIZATION_FAILURE -> "INIT_FAILURE"
            RuntimeMemoryThermalGuard.EXIT_REASON_PERMISSION_CHANGE -> "PERMISSION_CHANGE"
            RuntimeMemoryThermalGuard.EXIT_REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE"
            RuntimeMemoryThermalGuard.EXIT_REASON_USER_REQUESTED -> "USER_REQUESTED"
            RuntimeMemoryThermalGuard.EXIT_REASON_USER_STOPPED -> "USER_STOPPED"
            RuntimeMemoryThermalGuard.EXIT_REASON_DEPENDENCY_DIED -> "DEPENDENCY_DIED"
            RuntimeMemoryThermalGuard.EXIT_REASON_OTHER -> "OTHER"
            RuntimeMemoryThermalGuard.EXIT_REASON_FREEZER -> "FREEZER"
            RuntimeMemoryThermalGuard.EXIT_REASON_PACKAGE_STATE_CHANGE -> "PACKAGE_STATE_CHANGE"
            RuntimeMemoryThermalGuard.EXIT_REASON_PACKAGE_UPDATED -> "PACKAGE_UPDATED"
            else -> "REASON_$reasonCode"
        }

        fun isOomDescription(reasonCode: Int, description: String?): Boolean {
            val lower = description?.lowercase() ?: return false
            if (lower.contains("outofmemory") || lower.contains("lowmemorykiller")) return true
            if (Regex("""\b(oom|lmk)\b""").containsMatchIn(lower)) return true
            if (reasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_EXCESSIVE_RESOURCE_USAGE &&
                (lower.contains("memory") || lower.contains("rss") || lower.contains("pss"))
            ) {
                return true
            }
            return false
        }

        fun analyze(records: List<ProcessExitRecord>): ProcessExitSummary {
            if (records.isEmpty()) return EMPTY
            var lmkCount = 0
            var oomCount = 0
            var crashCount = 0
            var anrCount = 0
            var latestLowMem: ProcessExitRecord? = null

            for (record in records) {
                val isLmk = record.reasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_LOW_MEMORY
                val isOom = !isLmk && isOomDescription(record.reasonCode, record.description)
                if (isLmk) {
                    lmkCount += 1
                    if (latestLowMem == null) latestLowMem = record
                } else if (isOom) {
                    oomCount += 1
                    if (latestLowMem == null) latestLowMem = record
                }
                if (record.reasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_CRASH ||
                    record.reasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_CRASH_NATIVE
                ) {
                    crashCount += 1
                }
                if (record.reasonCode == RuntimeMemoryThermalGuard.EXIT_REASON_ANR) {
                    anrCount += 1
                }
            }

            val latest = records.first()
            val latestLabel = reasonLabel(latest.reasonCode)
            val lowMemTotal = lmkCount + oomCount
            val latestLowMemPssMb = latestLowMem?.pssKb?.takeIf { it > 0L }?.let { (it / 1024L).toInt() }
            val pssSuffix = latestLowMemPssMb?.let { " pss=${it}MB" } ?: ""
            val summary = "lmk=$lowMemTotal/${records.size} last=$latestLabel$pssSuffix"

            return ProcessExitSummary(
                totalInspected = records.size,
                lmkExitCount = lmkCount,
                oomExitCount = oomCount,
                lowMemoryExitCount = lowMemTotal,
                crashCount = crashCount,
                anrCount = anrCount,
                latestReasonCode = latest.reasonCode,
                latestReasonLabel = latestLabel,
                latestLowMemoryPssMb = latestLowMemPssMb,
                latestLowMemoryTimestampMs = latestLowMem?.timestampMs?.takeIf { it > 0L },
                diagnosticLine = summary,
                latestPid = latest.pid,
            )
        }
    }
}

/**
 * Rate limiter ensuring `Debug.getMemoryInfo()` (which parses `/proc/self/smaps`)
 * runs at most once per [minIntervalMs] (default 5 seconds) to avoid frame hitches.
 */
class PssSampleThrottle(
    private val minIntervalMs: Long = RuntimeMemoryThermalGuard.PSS_SAMPLE_MIN_INTERVAL_MS,
) {
    private var lastSampleMs: Long? = null

    @Synchronized
    fun shouldSample(nowMs: Long): Boolean {
        val last = lastSampleMs ?: return true
        if (nowMs < last) {
            lastSampleMs = nowMs
            return false
        }
        return (nowMs - last) >= minIntervalMs
    }

    @Synchronized
    fun markSampled(nowMs: Long) {
        lastSampleMs = nowMs
    }

    @Synchronized
    fun reset() {
        lastSampleMs = null
    }
}

/** Immutable snapshot of the runtime memory/thermal guard state. */
data class GuardSnapshot(
    val totalMemoryBytes: Long = 0L,
    val isLowRamDevice: Boolean = false,
    val deviceMemoryTier: DeviceMemoryTier = DeviceMemoryTier.UNKNOWN,
    val requestedTier: RenderTier3D = RenderTier3D.AUTO,
    val intentTierOverride: Boolean = false,
    val effectiveTier: RenderTier3D = RenderTier3D.AUTO,
    val shadowCascades: Int = RuntimeMemoryThermalGuard.SHADOW_CASCADES_STANDARD,
    val thermalLevel: ThermalLevel = ThermalLevel.NONE,
    val thermalThrottled: Boolean = false,
    val thermalCooldownRemainingMs: Long = 0L,
    val memoryDegraded: Boolean = false,
    val memoryCooldownRemainingMs: Long = 0L,
    val systemLowMemory: Boolean = false,
    val availableMemoryMb: Int = -1,
    val trimCount: Int = 0,
    val lastTrimLevel: Int? = null,
    val filamentCacheReleaseSeq: Long = 0L,
    val mapLibreLowMemorySeq: Long = 0L,
    val exitSummary: ProcessExitSummary = ProcessExitSummary.EMPTY,
)

/** Result of processing an `onTrimMemory` / `onLowMemory` callback. */
data class TrimMemoryOutcome(
    val action: TrimMemoryAction,
    val snapshot: GuardSnapshot,
)

/**
 * Pure Kotlin state machine implementing:
 * - R-A3: 4 GB device memory classification (`totalMemoryBytes < 4.8 GB` or `isLowRamDevice`)
 *   clamping `AUTO` -> `BALANCED` and capping shadow cascades from 3 to 2 (respecting
 *   explicit launch intent overrides for test harnesses).
 * - R-A2: Thermal throttling on `>= SEVERE (3)` immediately forcing `LOW_POWER`, with a
 *   sustained 45-second cooldown at `<= MODERATE (2)` before releasing throttle.
 * - R-A1: `ComponentCallbacks2.TRIM_MEMORY_*` classification releasing Filament rebuildable
 *   caches on `UI_HIDDEN`/`>= BACKGROUND`/`RUNNING_LOW`, degrading to `LOW_POWER` and
 *   signaling MapLibre `onLowMemory()` on memory-pressure trim levels, with sustained clear
 *   or explicit recovery once memory pressure subsides.
 */
class RuntimeMemoryThermalGuard(
    private val thermalCooldownMs: Long = THERMAL_COOLDOWN_MS,
    private val memoryRecoveryCooldownMs: Long = MEMORY_RECOVERY_COOLDOWN_MS,
) {
    private var totalMemoryBytes: Long = 0L
    private var isLowRamDevice: Boolean = false
    private var deviceMemoryTier: DeviceMemoryTier = DeviceMemoryTier.UNKNOWN
    private var requestedTier: RenderTier3D = RenderTier3D.AUTO
    private var intentTierOverride: Boolean = false
    private var thermalLevel: ThermalLevel = ThermalLevel.NONE
    private var thermalThrottled: Boolean = false
    private var thermalCooldownStartMs: Long? = null
    private var memoryDegraded: Boolean = false
    private var memoryRecoveryStartMs: Long? = null
    private var systemLowMemory: Boolean = false
    private var availableMemoryMb: Int = -1
    private var trimCount: Int = 0
    private var lastTrimLevel: Int? = null
    private var filamentCacheReleaseSeq: Long = 0L
    private var mapLibreLowMemorySeq: Long = 0L
    private var exitSummary: ProcessExitSummary = ProcessExitSummary.EMPTY
    private var lastClockMs: Long = 0L

    @Synchronized
    fun configureDevice(
        totalMemoryBytes: Long,
        isLowRamDevice: Boolean = false,
        exitSummary: ProcessExitSummary = this.exitSummary,
        nowMs: Long = lastClockMs,
    ): GuardSnapshot {
        this.totalMemoryBytes = totalMemoryBytes.coerceAtLeast(0L)
        this.isLowRamDevice = isLowRamDevice
        this.deviceMemoryTier = classifyDeviceMemoryTier(this.totalMemoryBytes, isLowRamDevice)
        this.exitSummary = exitSummary
        advanceCooldownsLocked(nowMs)
        return buildSnapshotLocked(nowMs)
    }

    @Synchronized
    fun setRequestedRenderTier(
        tier: RenderTier3D,
        intentOverride: Boolean = false,
        nowMs: Long = lastClockMs,
    ): GuardSnapshot {
        this.requestedTier = tier
        this.intentTierOverride = intentOverride
        advanceCooldownsLocked(nowMs)
        return buildSnapshotLocked(nowMs)
    }

    @Synchronized
    fun onThermalStatusChanged(thermalStatus: Int, nowMs: Long): GuardSnapshot {
        val next = ThermalLevel.fromCode(thermalStatus)
        thermalLevel = next
        if (next.isSevereOrWorse()) {
            thermalThrottled = true
            thermalCooldownStartMs = null
        } else if (thermalThrottled) {
            if (thermalCooldownStartMs == null) {
                thermalCooldownStartMs = nowMs
            } else {
                advanceThermalCooldownLocked(nowMs)
            }
        }
        advanceMemoryCooldownLocked(nowMs)
        lastClockMs = maxOf(lastClockMs, nowMs)
        return buildSnapshotLocked(nowMs)
    }

    @Synchronized
    fun onTrimMemory(level: Int, nowMs: Long): TrimMemoryOutcome {
        val action = classifyTrimMemoryLevel(level)
        if (action.recorded) {
            trimCount += 1
            lastTrimLevel = level
        }
        if (action.releaseFilamentCaches) {
            filamentCacheReleaseSeq += 1L
        }
        if (action.notifyMapLibreLowMemory) {
            mapLibreLowMemorySeq += 1L
        }
        if (action.triggerMemoryDegradation) {
            memoryDegraded = true
            memoryRecoveryStartMs = if (systemLowMemory) null else nowMs
        }
        advanceThermalCooldownLocked(nowMs)
        lastClockMs = maxOf(lastClockMs, nowMs)
        return TrimMemoryOutcome(action = action, snapshot = buildSnapshotLocked(nowMs))
    }

    @Synchronized
    fun onLowMemory(nowMs: Long): TrimMemoryOutcome {
        systemLowMemory = true
        return onTrimMemory(TRIM_MEMORY_COMPLETE, nowMs)
    }

    @Synchronized
    fun updateMemoryPressure(
        availableMemoryMb: Int,
        lowMemory: Boolean,
        nowMs: Long,
    ): GuardSnapshot {
        if (availableMemoryMb >= 0) {
            this.availableMemoryMb = availableMemoryMb
        }
        systemLowMemory = lowMemory
        if (lowMemory) {
            memoryDegraded = true
            memoryRecoveryStartMs = null
        } else if (memoryDegraded) {
            if (memoryRecoveryStartMs == null) {
                memoryRecoveryStartMs = nowMs
            } else {
                advanceMemoryCooldownLocked(nowMs)
            }
        }
        advanceThermalCooldownLocked(nowMs)
        lastClockMs = maxOf(lastClockMs, nowMs)
        return buildSnapshotLocked(nowMs)
    }

    /**
     * Explicit recovery hook when memory pressure has cleared (for example,
     * after returning to foreground with ample memory). Ignored when the OS
     * still reports [systemLowMemory] unless [force] is true.
     */
    @Synchronized
    fun clearMemoryDegradation(force: Boolean = false, nowMs: Long = lastClockMs): GuardSnapshot {
        if (force || !systemLowMemory) {
            memoryDegraded = false
            memoryRecoveryStartMs = null
            if (force) systemLowMemory = false
        }
        advanceThermalCooldownLocked(nowMs)
        return buildSnapshotLocked(nowMs)
    }

    /** Advances active thermal and memory cooldown timers on monotonic clock ticks. */
    @Synchronized
    fun tick(nowMs: Long): GuardSnapshot {
        advanceCooldownsLocked(nowMs)
        lastClockMs = maxOf(lastClockMs, nowMs)
        return buildSnapshotLocked(nowMs)
    }

    @Synchronized
    fun snapshot(nowMs: Long = lastClockMs): GuardSnapshot {
        advanceCooldownsLocked(nowMs)
        return buildSnapshotLocked(nowMs)
    }

    private fun advanceCooldownsLocked(nowMs: Long) {
        advanceThermalCooldownLocked(nowMs)
        advanceMemoryCooldownLocked(nowMs)
    }

    private fun advanceThermalCooldownLocked(nowMs: Long) {
        if (!thermalThrottled || thermalLevel.isSevereOrWorse()) return
        val start = thermalCooldownStartMs
        if (start == null) {
            thermalCooldownStartMs = nowMs
            return
        }
        if (nowMs < start) {
            // Monotonic clock guard: never unlock early on backwards clock jump.
            thermalCooldownStartMs = nowMs
            return
        }
        if ((nowMs - start) >= thermalCooldownMs) {
            thermalThrottled = false
            thermalCooldownStartMs = null
        }
    }

    private fun advanceMemoryCooldownLocked(nowMs: Long) {
        if (!memoryDegraded || systemLowMemory) return
        val start = memoryRecoveryStartMs
        if (start == null) {
            memoryRecoveryStartMs = nowMs
            return
        }
        if (nowMs < start) {
            memoryRecoveryStartMs = nowMs
            return
        }
        if ((nowMs - start) >= memoryRecoveryCooldownMs) {
            memoryDegraded = false
            memoryRecoveryStartMs = null
        }
    }

    private fun resolveEffectiveTierLocked(): RenderTier3D {
        if (requestedTier == RenderTier3D.LOW_POWER) return RenderTier3D.LOW_POWER
        if (thermalThrottled || memoryDegraded) return RenderTier3D.LOW_POWER
        if (requestedTier == RenderTier3D.AUTO &&
            deviceMemoryTier == DeviceMemoryTier.LOW_RAM_4GB &&
            !intentTierOverride
        ) {
            return RenderTier3D.BALANCED
        }
        return requestedTier
    }

    private fun resolveShadowCascadesLocked(): Int =
        if (deviceMemoryTier == DeviceMemoryTier.LOW_RAM_4GB) SHADOW_CASCADES_LOW_RAM
        else SHADOW_CASCADES_STANDARD

    private fun buildSnapshotLocked(nowMs: Long): GuardSnapshot {
        val thermalRemaining = if (thermalThrottled && !thermalLevel.isSevereOrWorse()) {
            val start = thermalCooldownStartMs
            if (start == null) thermalCooldownMs
            else (thermalCooldownMs - (nowMs - start).coerceAtLeast(0L)).coerceAtLeast(0L)
        } else {
            0L
        }
        val memoryRemaining = if (memoryDegraded && !systemLowMemory) {
            val start = memoryRecoveryStartMs
            if (start == null) memoryRecoveryCooldownMs
            else (memoryRecoveryCooldownMs - (nowMs - start).coerceAtLeast(0L)).coerceAtLeast(0L)
        } else {
            0L
        }
        return GuardSnapshot(
            totalMemoryBytes = totalMemoryBytes,
            isLowRamDevice = isLowRamDevice,
            deviceMemoryTier = deviceMemoryTier,
            requestedTier = requestedTier,
            intentTierOverride = intentTierOverride,
            effectiveTier = resolveEffectiveTierLocked(),
            shadowCascades = resolveShadowCascadesLocked(),
            thermalLevel = thermalLevel,
            thermalThrottled = thermalThrottled,
            thermalCooldownRemainingMs = thermalRemaining,
            memoryDegraded = memoryDegraded,
            memoryCooldownRemainingMs = memoryRemaining,
            systemLowMemory = systemLowMemory,
            availableMemoryMb = availableMemoryMb,
            trimCount = trimCount,
            lastTrimLevel = lastTrimLevel,
            filamentCacheReleaseSeq = filamentCacheReleaseSeq,
            mapLibreLowMemorySeq = mapLibreLowMemorySeq,
            exitSummary = exitSummary,
        )
    }

    companion object {
        /** 4.8 GB threshold aligned with the 4 GB Android device memory bucket (R-A3). */
        const val LOW_RAM_4GB_THRESHOLD_BYTES: Long = 4_800_000_000L

        /** 45-second sustained <= MODERATE cooldown before releasing thermal throttle (R-A2). */
        const val THERMAL_COOLDOWN_MS: Long = 45_000L

        /** 45-second sustained clear window before releasing memory-trim degradation (R-A1). */
        const val MEMORY_RECOVERY_COOLDOWN_MS: Long = 45_000L

        /** Minimum 5-second interval between `Debug.getMemoryInfo()` PSS samples. */
        const val PSS_SAMPLE_MIN_INTERVAL_MS: Long = 5_000L

        const val SHADOW_CASCADES_STANDARD: Int = 3
        const val SHADOW_CASCADES_LOW_RAM: Int = 2

        // ComponentCallbacks2.TRIM_MEMORY_* integer values
        const val TRIM_MEMORY_RUNNING_MODERATE: Int = 5
        const val TRIM_MEMORY_RUNNING_LOW: Int = 10
        const val TRIM_MEMORY_RUNNING_CRITICAL: Int = 15
        const val TRIM_MEMORY_UI_HIDDEN: Int = 20
        const val TRIM_MEMORY_BACKGROUND: Int = 40
        const val TRIM_MEMORY_MODERATE: Int = 60
        const val TRIM_MEMORY_COMPLETE: Int = 80

        // PowerManager.THERMAL_STATUS_* integer values
        const val THERMAL_STATUS_NONE: Int = 0
        const val THERMAL_STATUS_LIGHT: Int = 1
        const val THERMAL_STATUS_MODERATE: Int = 2
        const val THERMAL_STATUS_SEVERE: Int = 3
        const val THERMAL_STATUS_CRITICAL: Int = 4
        const val THERMAL_STATUS_EMERGENCY: Int = 5
        const val THERMAL_STATUS_SHUTDOWN: Int = 6

        // ApplicationExitInfo.REASON_* integer values
        const val EXIT_REASON_UNKNOWN: Int = 0
        const val EXIT_REASON_EXIT_SELF: Int = 1
        const val EXIT_REASON_SIGNALED: Int = 2
        const val EXIT_REASON_LOW_MEMORY: Int = 3
        const val EXIT_REASON_CRASH: Int = 4
        const val EXIT_REASON_CRASH_NATIVE: Int = 5
        const val EXIT_REASON_ANR: Int = 6
        const val EXIT_REASON_INITIALIZATION_FAILURE: Int = 7
        const val EXIT_REASON_PERMISSION_CHANGE: Int = 8
        const val EXIT_REASON_EXCESSIVE_RESOURCE_USAGE: Int = 9
        const val EXIT_REASON_USER_REQUESTED: Int = 10
        const val EXIT_REASON_USER_STOPPED: Int = 11
        const val EXIT_REASON_DEPENDENCY_DIED: Int = 12
        const val EXIT_REASON_OTHER: Int = 13
        const val EXIT_REASON_FREEZER: Int = 14
        const val EXIT_REASON_PACKAGE_STATE_CHANGE: Int = 15
        const val EXIT_REASON_PACKAGE_UPDATED: Int = 16

        fun classifyDeviceMemoryTier(
            totalMemoryBytes: Long,
            isLowRamDevice: Boolean = false,
        ): DeviceMemoryTier = when {
            isLowRamDevice -> DeviceMemoryTier.LOW_RAM_4GB
            totalMemoryBytes <= 0L -> DeviceMemoryTier.UNKNOWN
            totalMemoryBytes < LOW_RAM_4GB_THRESHOLD_BYTES -> DeviceMemoryTier.LOW_RAM_4GB
            else -> DeviceMemoryTier.STANDARD
        }

        fun classifyTrimMemoryLevel(level: Int): TrimMemoryAction = when {
            level < TRIM_MEMORY_RUNNING_MODERATE -> TrimMemoryAction(
                releaseFilamentCaches = false,
                notifyMapLibreLowMemory = false,
                triggerMemoryDegradation = false,
                recorded = false,
            )
            level < TRIM_MEMORY_RUNNING_LOW -> TrimMemoryAction(
                releaseFilamentCaches = false,
                notifyMapLibreLowMemory = false,
                triggerMemoryDegradation = false,
                recorded = true,
            )
            level < TRIM_MEMORY_UI_HIDDEN -> TrimMemoryAction(
                releaseFilamentCaches = true,
                notifyMapLibreLowMemory = true,
                triggerMemoryDegradation = true,
                recorded = true,
            )
            level < TRIM_MEMORY_BACKGROUND -> TrimMemoryAction(
                releaseFilamentCaches = true,
                notifyMapLibreLowMemory = false,
                triggerMemoryDegradation = false,
                recorded = true,
            )
            else -> TrimMemoryAction(
                releaseFilamentCaches = true,
                notifyMapLibreLowMemory = true,
                triggerMemoryDegradation = true,
                recorded = true,
            )
        }

        fun shortTierTag(tier: RenderTier3D): String = when (tier) {
            RenderTier3D.AUTO -> "AUTO"
            RenderTier3D.BALANCED -> "BAL"
            RenderTier3D.LOW_POWER -> "ECO"
        }

        /** Compact single-line memory/thermal summary for the developer telemetry overlay. */
        fun formatDevMemoryThermalLine(
            pssMb: Int,
            nativeHeapMb: Int,
            availMb: Int,
            lowMemory: Boolean,
            thermalStatus: Int,
            trimCount: Int,
            effectiveTier: RenderTier3D,
        ): String {
            val parts = ArrayList<String>(7)
            if (pssMb >= 0) parts.add("PSS ${pssMb}M")
            if (nativeHeapMb >= 0) parts.add("Nat ${nativeHeapMb}M")
            if (availMb >= 0) parts.add("Avail ${availMb}M")
            parts.add("T:${ThermalLevel.fromCode(thermalStatus).shortLabel}")
            parts.add("Trim $trimCount")
            parts.add(shortTierTag(effectiveTier))
            if (lowMemory) parts.add("LOW")
            return parts.joinToString(" · ")
        }
    }
}
