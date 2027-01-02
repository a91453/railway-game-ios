package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.CabAnnouncerEngine.Key
import io.github.a91453.railwaygame.CabAnnouncerEngine.SpeechLanguage
import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Decision 2487: pure Kotlin cabin announcement clip model, sequential playback
 * scheduler state machine, deduplication/cooldown filter, priority preemption,
 * and click-free BGM ducking envelope (zero `android.*` / `androidx.*` imports).
 *
 * Designed to run 100% deterministically on JVM unit tests without an Android
 * runtime while exposing crisp commands for [CabAnnouncerAudioPlayer].
 */
internal sealed interface CabAnnouncementClip {
    /** Bundled single-file `.m4a` clip under APK assets (common phrases or Taiwan stations). */
    data class AssetAudio(
        val assetPath: String,
        val language: SpeechLanguage,
        val estimatedDurationMs: Long = 0L,
        /** What the system's voice says when the recording is not there (decision 2615). */
        val spoken: String? = null,
    ) : CabAnnouncementClip

    /** Byte slice inside a packed regional `cab_stations.bin` blob (overseas stations). */
    data class PackedAudio(
        val binaryAssetPath: String,
        val relativeFile: String,
        val offsetBytes: Long,
        val lengthBytes: Long,
        val sha256: String,
        val language: SpeechLanguage,
        val estimatedDurationMs: Long = 0L,
        /** As [AssetAudio.spoken]. */
        val spoken: String? = null,
    ) : CabAnnouncementClip

    /** Spoken fallback segment when a station or custom line has no pre-recorded `.m4a`. */
    data class SpokenText(
        val text: String,
        val language: SpeechLanguage,
    ) : CabAnnouncementClip

    /** Deterministic splice silence between clips, in milliseconds. */
    data class Pause(val durationMs: Long) : CabAnnouncementClip
}

/** Scheduling priority of a cabin announcement request. */
internal enum class CabAnnouncementPriority(val rank: Int) {
    /** Regular departure or approaching station announcement. */
    NORMAL(0),

    /** Urgent safety prompt (door closing, mind the gap/step) that preempts normal speech. */
    HIGH(1),
}

/** One complete announcement submitted to [CabAnnouncerPlaybackQueue]. */
internal data class CabAnnouncementRequest(
    val id: String,
    val clips: List<CabAnnouncementClip>,
    val dedupKey: String = id,
    val priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
    val followTrainId: Long? = null,
    val bypassCooldown: Boolean = false,
)

/**
 * Tuning parameters for BGM ducking during cabin announcements.
 *
 * Defaults align with iOS `MusicDuck.swift` (`-6 dB` ≈ `0.5012` target gain and
 * `500 ms` release fade) paired with a `250 ms` smooth fade-down attack so music
 * steps out of the way cleanly without clicks or pumping.
 */
internal data class BgmDuckConfig(
    val duckedGain: Float = DEFAULT_DUCKED_GAIN,
    val attackMs: Long = DEFAULT_ATTACK_MS,
    val releaseMs: Long = DEFAULT_RELEASE_MS,
) {
    val safeDuckedGain: Float = CabAnnouncerPlaybackQueue.clampGain(duckedGain)
    val safeAttackMs: Long = attackMs.coerceAtLeast(0L)
    val safeReleaseMs: Long = releaseMs.coerceAtLeast(0L)

    companion object {
        /** iOS `MusicDuck.swift`: `-6 dB` (`10^(-6/20)`). */
        const val IOS_MUSIC_DUCK_GAIN: Float = 0.50118723f

        /** iOS/Android `Map3DAudioSpatialMixSpec.DUCK_GAIN_PERMILLE`: `650‰`. */
        const val SPATIAL_MIX_DUCK_GAIN: Float = 0.65f

        /** Android `MusicState.DUCK_GAIN` for OS transient ducking. */
        const val SYSTEM_DUCK_GAIN: Float = 0.30f

        const val DEFAULT_DUCKED_GAIN: Float = IOS_MUSIC_DUCK_GAIN
        const val DEFAULT_ATTACK_MS: Long = 250L
        const val DEFAULT_RELEASE_MS: Long = 500L
    }
}

/**
 * Smooth S-curve (`smoothstep`) BGM ducking envelope that smoothly lowers music
 * gain while announcements are active and smoothly restores it to `1.0f` when
 * playback ends or is interrupted.
 *
 * Edge-case guarantees:
 * - Idempotent [setDucking]: repeated `stop()` calls never restart the release
 *   ramp or trap music at low volume.
 * - Mid-ramp reversals begin from the exact instantaneous gain with proportional
 *   duration so there is never an abrupt gain jump (zero audio click/pop).
 * - Abnormal negative or backwards timestamps when idle/releasing fail open to
 *   `1.0f` so BGM can never stay stuck ducked.
 */
internal class BgmDuckEnvelope(config: BgmDuckConfig = BgmDuckConfig()) {
    private val duckedGain: Float = config.safeDuckedGain
    private val attackMs: Long = config.safeAttackMs
    private val releaseMs: Long = config.safeReleaseMs

    var isDucking: Boolean = false
        private set

    private var startGain: Float = 1.0f
    private var targetGain: Float = 1.0f
    private var transitionStartMs: Long = 0L
    private var transitionDurationMs: Long = 0L
    private var hasTransition: Boolean = false

    /** Switches target ducking state at [nowMs]. Idempotent when [active] equals [isDucking]. */
    fun setDucking(active: Boolean, nowMs: Long) {
        if (active == isDucking) return
        val current = gainAt(nowMs)
        val nextTarget = if (active) duckedGain else 1.0f
        val fullSpan = (1.0f - duckedGain).coerceAtLeast(1e-6f)
        val baseDuration = if (active) attackMs else releaseMs
        val fraction = (abs(nextTarget - current) / fullSpan).coerceIn(0f, 1f)
        val scaledDuration = if (baseDuration <= 0L) 0L else (baseDuration * fraction.toDouble()).roundToLong()

        isDucking = active
        startGain = current
        targetGain = nextTarget
        transitionStartMs = nowMs
        transitionDurationMs = scaledDuration
        hasTransition = true
    }

    /** Instantaneous BGM gain multiplier in `[duckedGain, 1.0f]` at [nowMs]. */
    fun gainAt(nowMs: Long): Float {
        if (!hasTransition) return 1.0f
        if (transitionDurationMs <= 0L) return targetGain.coerceIn(duckedGain, 1.0f)

        // Guard against backwards clock jumps or abnormal negative timestamps.
        if (nowMs < transitionStartMs) {
            return if (!isDucking) {
                // Fail open to full volume when releasing so BGM never sticks quiet.
                1.0f
            } else {
                startGain.coerceIn(duckedGain, 1.0f)
            }
        }

        // Overflow-safe elapsed calculation (`nowMs >= transitionStartMs` holds here).
        val elapsed = nowMs - transitionStartMs
        if (elapsed < 0L || elapsed >= transitionDurationMs) {
            return targetGain.coerceIn(duckedGain, 1.0f)
        }

        val t = (elapsed.toDouble() / transitionDurationMs.toDouble()).coerceIn(0.0, 1.0)
        // Cubic smoothstep: zero slope at t = 0 and t = 1 for click-free fade edges.
        val smooth = t * t * (3.0 - 2.0 * t)
        val interpolated = startGain.toDouble() + (targetGain.toDouble() - startGain.toDouble()) * smooth
        return if (interpolated.isFinite()) interpolated.toFloat().coerceIn(duckedGain, 1.0f) else 1.0f
    }

    /** Immediately restores envelope to unducked full gain (`1.0f`). */
    fun reset() {
        isDucking = false
        startGain = 1.0f
        targetGain = 1.0f
        transitionStartMs = 0L
        transitionDurationMs = 0L
        hasTransition = false
    }
}

/** Result of submitting a [CabAnnouncementRequest] to [CabAnnouncerPlaybackQueue]. */
internal enum class EnqueueStatus {
    STARTED,
    QUEUED,
    PREEMPTED_AND_STARTED,
    REJECTED_EMPTY,
    REJECTED_DUPLICATE,
}

/** Coarse playback state of [CabAnnouncerPlaybackQueue]. */
internal enum class PlaybackPhase {
    IDLE,
    PLAYING_CLIP,
    WAITING_PAUSE,
}

/** Imperative command emitted by [CabAnnouncerPlaybackQueue] for the audio player to execute. */
internal sealed interface PlaybackCommand {
    data object None : PlaybackCommand

    data class PlayClip(
        val token: Long,
        val clip: CabAnnouncementClip,
        val requestId: String,
        val clipIndex: Int,
    ) : PlaybackCommand

    data class WaitPause(
        val token: Long,
        val durationMs: Long,
        val requestId: String,
        val clipIndex: Int,
    ) : PlaybackCommand
}

/** Combined outcome of [CabAnnouncerPlaybackQueue.enqueue]. */
internal data class EnqueueOutcome(
    val status: EnqueueStatus,
    val stopActive: Boolean,
    val command: PlaybackCommand,
)

/**
 * Pure state-machine scheduler for sequential cabin PA clip playback.
 *
 * Responsibilities:
 * - Plays an announcement's [CabAnnouncementClip] sequence in exact order,
 *   including explicit inter-phrase pauses (`50 ms` / `200 ms` / `320 ms`) and
 *   optional default gaps between consecutive audio clips.
 * - Deduplicates repeated station/event announcements within [cooldownMs] with
 *   bounded history and backwards-clock protection.
 * - Preempts active normal playback on [CabAnnouncementPriority.HIGH] alerts or
 *   follow-train switches, bumping [activeToken] so stale backend callbacks are
 *   always ignored.
 * - Drives [BgmDuckEnvelope] so BGM smoothly ducks across the entire sequence
 *   and reliably recovers to `1.0f` on finish, skip-all, or repeated stops.
 */
internal class CabAnnouncerPlaybackQueue(
    private val cooldownMs: Long = DEFAULT_COOLDOWN_MS,
    private val interClipPauseMs: Long = 0L,
    private val maxPendingAnnouncements: Int = DEFAULT_MAX_PENDING,
    duckConfig: BgmDuckConfig = BgmDuckConfig(),
) {
    private data class QueuedAnnouncement(
        val id: String,
        val priority: CabAnnouncementPriority,
        val followTrainId: Long?,
        val clips: List<CabAnnouncementClip>,
    )

    private val safeCooldownMs: Long = cooldownMs.coerceAtLeast(0L)
    private val safeInterClipPauseMs: Long = interClipPauseMs.coerceAtLeast(0L)
    private val safeMaxPending: Int = maxPendingAnnouncements.coerceAtLeast(0)
    private val duckEnvelope = BgmDuckEnvelope(duckConfig)

    private var activeAnnouncement: QueuedAnnouncement? = null
    private var activeClipIndex: Int = -1
    private var pauseResumeAtMs: Long = 0L
    private val pending = ArrayDeque<QueuedAnnouncement>()
    private val recentDedupAtMs = LinkedHashMap<String, Long>()

    var phase: PlaybackPhase = PlaybackPhase.IDLE
        private set

    /** Monotonically increasing callback guard; stale callbacks with an older token are ignored. */
    var activeToken: Long = 0L
        private set

    var activeFollowTrainId: Long? = null
        private set

    val isActive: Boolean get() = phase != PlaybackPhase.IDLE
    val activeRequestId: String? get() = activeAnnouncement?.id
    val pendingCount: Int get() = pending.size
    val isDucking: Boolean get() = duckEnvelope.isDucking

    /**
     * Submits [request] at [nowMs].
     *
     * Returns whether it started immediately, preempted an active broadcast,
     * queued behind it, or was rejected (empty clip sequence or duplicate inside
     * the cooldown window).
     */
    fun enqueue(request: CabAnnouncementRequest, nowMs: Long): EnqueueOutcome {
        val normalizedClips = normalizeClips(request.clips, safeInterClipPauseMs)
        if (normalizedClips.none(::isPlayableClip)) {
            return EnqueueOutcome(EnqueueStatus.REJECTED_EMPTY, stopActive = false, command = PlaybackCommand.None)
        }

        // Switching to a different followed train preempts any previous train's speech and cooldowns.
        var switchedTrain = false
        val targetTrain = request.followTrainId
        if (targetTrain != null && activeFollowTrainId != null && targetTrain != activeFollowTrainId) {
            switchedTrain = interruptActiveInternal(nowMs, updateDuck = false)
            recentDedupAtMs.clear()
        }
        if (targetTrain != null) {
            activeFollowTrainId = targetTrain
        }

        val cleanDedup = request.dedupKey.trim()
        if (!request.bypassCooldown && cleanDedup.isNotEmpty() && safeCooldownMs > 0L) {
            val previousAt = recentDedupAtMs[cleanDedup]
            if (previousAt != null) {
                val elapsed = nowMs - previousAt
                if (elapsed in 0L until safeCooldownMs) {
                    if (switchedTrain) duckEnvelope.setDucking(active = false, nowMs = nowMs)
                    return EnqueueOutcome(
                        status = EnqueueStatus.REJECTED_DUPLICATE,
                        stopActive = switchedTrain,
                        command = PlaybackCommand.None,
                    )
                }
            }
        }

        recordDedup(cleanDedup, nowMs)
        val item = QueuedAnnouncement(
            id = request.id,
            priority = request.priority,
            followTrainId = targetTrain,
            clips = normalizedClips,
        )

        val current = activeAnnouncement
        if (current == null) {
            val command = startAnnouncement(item, nowMs)
            val status = if (switchedTrain) EnqueueStatus.PREEMPTED_AND_STARTED else EnqueueStatus.STARTED
            return EnqueueOutcome(status = status, stopActive = switchedTrain, command = command)
        }

        // High-priority event preempts lower-priority active playback and clears lower-priority backlog.
        if (item.priority.rank > current.priority.rank) {
            val stopped = interruptActiveInternal(nowMs, updateDuck = false)
            val command = startAnnouncement(item, nowMs)
            return EnqueueOutcome(
                status = EnqueueStatus.PREEMPTED_AND_STARTED,
                stopActive = stopped || switchedTrain,
                command = command,
            )
        }

        // Otherwise append to bounded pending queue.
        if (safeMaxPending == 0) {
            val stopped = interruptActiveInternal(nowMs, updateDuck = false)
            val command = startAnnouncement(item, nowMs)
            return EnqueueOutcome(
                status = EnqueueStatus.PREEMPTED_AND_STARTED,
                stopActive = stopped || switchedTrain,
                command = command,
            )
        }
        while (pending.size >= safeMaxPending) {
            pending.removeFirst()
        }
        pending.addLast(item)
        return EnqueueOutcome(status = EnqueueStatus.QUEUED, stopActive = switchedTrain, command = PlaybackCommand.None)
    }

    /** Advances to the next clip after [token] finished playing normally. Stale tokens are ignored. */
    fun onClipCompleted(token: Long, nowMs: Long): PlaybackCommand {
        if (token != activeToken || phase != PlaybackPhase.PLAYING_CLIP) return PlaybackCommand.None
        return advanceFromCurrent(nowMs)
    }

    /** Advances to the next clip after [token] failed or was missing, never stalling the queue. */
    fun onClipFailedOrSkipped(token: Long, nowMs: Long): PlaybackCommand {
        if (token != activeToken || phase != PlaybackPhase.PLAYING_CLIP) return PlaybackCommand.None
        return advanceFromCurrent(nowMs)
    }

    /** Advances after an explicit scheduled pause [token] elapses. Stale tokens are ignored. */
    fun onPauseCompleted(token: Long, nowMs: Long): PlaybackCommand {
        if (token != activeToken || phase != PlaybackPhase.WAITING_PAUSE) return PlaybackCommand.None
        return advanceFromCurrent(nowMs)
    }

    /**
     * Poll-friendly clock step for callers driving pauses via [tick] instead of
     * [onPauseCompleted]. Emits the next command once a pending pause has elapsed.
     */
    fun tick(nowMs: Long): PlaybackCommand {
        if (phase != PlaybackPhase.WAITING_PAUSE) return PlaybackCommand.None
        return if (nowMs >= pauseResumeAtMs) {
            advanceFromCurrent(nowMs)
        } else {
            PlaybackCommand.None
        }
    }

    /**
     * Immediately interrupts active playback, clears all pending announcements,
     * bumps [activeToken], and begins smooth BGM duck recovery (idempotent).
     *
     * Returns `true` if active playback or a pause was interrupted.
     */
    fun interruptAll(nowMs: Long): Boolean = interruptActiveInternal(nowMs, updateDuck = true)

    /**
     * Handles switching the followed train (or unfollowing with `null`): stops
     * the old train's announcement, clears queued items and deduplication keys,
     * and releases BGM ducking.
     */
    fun onFollowTargetChanged(trainId: Long?, nowMs: Long): Boolean {
        if (trainId == activeFollowTrainId) return false
        activeFollowTrainId = trainId
        recentDedupAtMs.clear()
        return interruptActiveInternal(nowMs, updateDuck = true)
    }

    /** Current smooth BGM ducking gain multiplier in `[duckedGain, 1.0f]` at [nowMs]. */
    fun duckGain(nowMs: Long): Float = duckEnvelope.gainAt(nowMs)

    /** Clears cooldown deduplication timestamps without interrupting active speech. */
    fun clearCooldownHistory() {
        recentDedupAtMs.clear()
    }

    /** Full reset (stops active playback, clears queue/cooldowns/target, releases BGM duck). */
    fun reset(nowMs: Long) {
        activeFollowTrainId = null
        recentDedupAtMs.clear()
        interruptActiveInternal(nowMs, updateDuck = true)
    }

    private fun startAnnouncement(item: QueuedAnnouncement, nowMs: Long): PlaybackCommand {
        activeAnnouncement = item
        activeClipIndex = -1
        duckEnvelope.setDucking(active = true, nowMs = nowMs)
        return advanceFromCurrent(nowMs)
    }

    private fun advanceFromCurrent(nowMs: Long): PlaybackCommand {
        while (true) {
            val current = activeAnnouncement
            if (current == null) {
                if (pending.isEmpty()) {
                    finishToIdle(nowMs)
                    return PlaybackCommand.None
                }
                activeAnnouncement = pending.removeFirst()
                activeClipIndex = -1
                continue
            }

            val nextIndex = activeClipIndex + 1
            if (nextIndex >= current.clips.size) {
                activeAnnouncement = null
                activeClipIndex = -1
                continue
            }

            activeClipIndex = nextIndex
            val clip = current.clips[nextIndex]
            activeToken += 1L
            return when (clip) {
                is CabAnnouncementClip.Pause -> {
                    val waitMs = clip.durationMs.coerceAtLeast(0L)
                    if (waitMs == 0L) continue
                    phase = PlaybackPhase.WAITING_PAUSE
                    pauseResumeAtMs = safeAddMillis(nowMs, waitMs)
                    PlaybackCommand.WaitPause(
                        token = activeToken,
                        durationMs = waitMs,
                        requestId = current.id,
                        clipIndex = nextIndex,
                    )
                }
                is CabAnnouncementClip.AssetAudio,
                is CabAnnouncementClip.PackedAudio,
                is CabAnnouncementClip.SpokenText,
                -> {
                    phase = PlaybackPhase.PLAYING_CLIP
                    PlaybackCommand.PlayClip(
                        token = activeToken,
                        clip = clip,
                        requestId = current.id,
                        clipIndex = nextIndex,
                    )
                }
            }
        }
    }

    private fun finishToIdle(nowMs: Long) {
        activeAnnouncement = null
        activeClipIndex = -1
        pauseResumeAtMs = 0L
        phase = PlaybackPhase.IDLE
        duckEnvelope.setDucking(active = false, nowMs = nowMs)
    }

    private fun interruptActiveInternal(nowMs: Long, updateDuck: Boolean): Boolean {
        val wasActive = isActive
        activeToken += 1L
        activeAnnouncement = null
        activeClipIndex = -1
        pauseResumeAtMs = 0L
        pending.clear()
        phase = PlaybackPhase.IDLE
        if (updateDuck) {
            duckEnvelope.setDucking(active = false, nowMs = nowMs)
        }
        return wasActive
    }

    private fun recordDedup(key: String, nowMs: Long) {
        if (key.isEmpty() || safeCooldownMs <= 0L) return
        recentDedupAtMs.remove(key)
        recentDedupAtMs[key] = nowMs
        while (recentDedupAtMs.size > MAX_DEDUP_HISTORY) {
            val oldestKey = recentDedupAtMs.keys.firstOrNull() ?: break
            recentDedupAtMs.remove(oldestKey)
        }
    }

    companion object {
        /** Default duplicate-suppression window for the same station/event key (15 s). */
        const val DEFAULT_COOLDOWN_MS: Long = 15_000L

        /** Default maximum queued normal-priority announcements behind the active one. */
        const val DEFAULT_MAX_PENDING: Int = 2

        /** Bounded deduplication map size matching iOS's bounded ride history. */
        const val MAX_DEDUP_HISTORY: Int = 64

        /** Upper bound on a single coalesced pause duration (10 s) to guard malformed inputs. */
        const val MAX_SINGLE_PAUSE_MS: Long = 10_000L

        /** Builds a deterministic deduplication key from [CabAnnouncerEngine.Key]. */
        fun dedupKeyFor(key: Key): String =
            "train:${key.trainId.rawValue}:c${key.cycle}:s${key.stopIndex}:${key.phase.rawValue}"

        /** Builds a deterministic deduplication key for a station/event pair. */
        fun dedupKeyFor(stationName: String, eventTag: String): String =
            "station:${stationName.trim()}:${eventTag.trim()}"

        /** Clamps any gain/volume into finite `0f..1f` (`NaN` / `-Infinity` fail safe to `0f`). */
        fun clampGain(value: Float): Float = when {
            value.isNaN() -> 0f
            value == Float.POSITIVE_INFINITY -> 1f
            value == Float.NEGATIVE_INFINITY -> 0f
            else -> value.coerceIn(0f, 1f)
        }

        private fun isPlayableClip(clip: CabAnnouncementClip): Boolean = when (clip) {
            is CabAnnouncementClip.AssetAudio -> CabAnnouncerManifest.isSafeRelativePath(clip.assetPath)
            is CabAnnouncementClip.PackedAudio ->
                CabAnnouncerManifest.isSafeRelativePath(clip.binaryAssetPath) &&
                    CabAnnouncerManifest.isSafeRelativePath(clip.relativeFile) &&
                    clip.offsetBytes >= 0L &&
                    clip.lengthBytes > 0L &&
                    clip.offsetBytes <= Long.MAX_VALUE - clip.lengthBytes
            is CabAnnouncementClip.SpokenText -> clip.text.isNotBlank()
            is CabAnnouncementClip.Pause -> false
        }

        private fun normalizeClips(
            rawClips: List<CabAnnouncementClip>,
            interClipPauseMs: Long,
        ): List<CabAnnouncementClip> {
            val cleaned = ArrayList<CabAnnouncementClip>(rawClips.size)
            for (clip in rawClips) {
                when (clip) {
                    is CabAnnouncementClip.Pause -> {
                        val ms = clip.durationMs.coerceIn(0L, MAX_SINGLE_PAUSE_MS)
                        if (ms <= 0L) continue
                        val prev = cleaned.lastOrNull()
                        if (prev is CabAnnouncementClip.Pause) {
                            cleaned[cleaned.lastIndex] = CabAnnouncementClip.Pause(
                                (prev.durationMs + ms).coerceAtMost(MAX_SINGLE_PAUSE_MS),
                            )
                        } else if (cleaned.isNotEmpty()) {
                            cleaned += CabAnnouncementClip.Pause(ms)
                        }
                    }
                    else -> {
                        if (!isPlayableClip(clip)) continue
                        if (interClipPauseMs > 0L && cleaned.isNotEmpty() && cleaned.last() !is CabAnnouncementClip.Pause) {
                            cleaned += CabAnnouncementClip.Pause(interClipPauseMs.coerceAtMost(MAX_SINGLE_PAUSE_MS))
                        }
                        cleaned += clip
                    }
                }
            }
            while (cleaned.isNotEmpty() && cleaned.last() is CabAnnouncementClip.Pause) {
                cleaned.removeAt(cleaned.lastIndex)
            }
            return cleaned
        }

        private fun safeAddMillis(baseMs: Long, deltaMs: Long): Long =
            if (deltaMs > 0L && baseMs > Long.MAX_VALUE - deltaMs) Long.MAX_VALUE else baseMs + deltaMs
    }
}
