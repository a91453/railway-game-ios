// Decision 1986: MapLibre pulls in Timber's lint check, but the app installs no
// Timber tree; Android runtime warnings use android.util.Log directly like AudioEngine.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.util.Locale
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Decision 2487: thin injectable backend boundary abstracting Android
 * [MediaPlayer] / `AssetFileDescriptor` clip playback so [CabAnnouncerAudioPlayer]
 * can be verified end-to-end on the JVM with zero Android framework dependency.
 */
internal interface ClipPlaybackBackend {
    /**
     * Starts playing [clip] at [volume] (finite in `(0f, 1f]`).
     *
     * Returns `true` when the backend has taken it on (it must then invoke either
     * [onCompleted] or [onFailed] once, unless stopped first), before it has been
     * opened. Returns `false` synchronously for a clip it never plays; the player
     * immediately skips to the next clip without stalling the queue.
     */
    fun start(
        clip: CabAnnouncementClip,
        volume: Float,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ): Boolean

    fun pause()
    fun resume()
    fun stop()
    fun setVolume(volume: Float)
    fun release()
}

/** Injectable delayed-task scheduler for inter-phrase splice pauses. */
internal fun interface PauseScheduler {
    fun schedule(delayMs: Long, action: () -> Unit): Cancellable

    fun interface Cancellable {
        fun cancel()
    }
}

/** Outcome returned by [CabAnnouncerAudioPlayer] submission methods. */
internal enum class PlayerEnqueueResult {
    STARTED,
    QUEUED,
    PREEMPTED_AND_STARTED,
    REJECTED_EMPTY,
    REJECTED_DUPLICATE,
    REJECTED_MUTED,
    REJECTED_PAUSED,
    REJECTED_RELEASED,
}

/**
 * Decision 2487: Android cabin announcer playback coordinator uniting
 * [CabAnnouncerManifestLibrary], [CabAnnouncerPlaybackQueue], and an injectable
 * [ClipPlaybackBackend] + [PauseScheduler].
 *
 * Guarantees:
 * - Zero volume, mute, disabled, paused, or released states never start audio
 *   or duck BGM.
 * - Missing or corrupt clips (synchronous `false` or asynchronous `onFailed`)
 *   are skipped iteratively with zero recursion and zero queue stalls.
 * - Stale backend or timer callbacks from superseded/stopped clips are ignored
 *   via [CabAnnouncerPlaybackQueue.activeToken].
 * - `pause()` / `resume()` preserves remaining inter-clip pause time and resumes
 *   active audio cleanly; `release()` is idempotent and leaks no timers or players.
 */
internal class CabAnnouncerAudioPlayer(
    private val backend: ClipPlaybackBackend,
    private val manifestLibrary: CabAnnouncerManifestLibrary = CabAnnouncerManifestLibrary.EMPTY,
    private val queue: CabAnnouncerPlaybackQueue = CabAnnouncerPlaybackQueue(),
    private val pauseScheduler: PauseScheduler,
    private val clockMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val onDuckStateChanged: ((Boolean) -> Unit)? = null,
) {
    private val lock = ReentrantLock()

    private var enabledState: Boolean = true
    private var mutedState: Boolean = false
    private var volumeState: Float = CabAnnouncerManifest.CAB_ANNOUNCEMENT_BASE_VOLUME
    private var pausedState: Boolean = false
    private var releasedState: Boolean = false

    private var pendingPauseHandle: PauseScheduler.Cancellable? = null
    private var pendingPauseToken: Long = 0L
    private var pendingPauseEndsAtMs: Long = 0L
    private var savedRemainingPauseMs: Long? = null
    private var deferredClipWhilePaused: PlaybackCommand.PlayClip? = null
    private var lastReportedDucking: Boolean = false

    val isEnabled: Boolean get() = lock.withLock { enabledState }
    val isMuted: Boolean get() = lock.withLock { mutedState }
    val volume: Float get() = lock.withLock { volumeState }
    val isPaused: Boolean get() = lock.withLock { pausedState }
    val isReleased: Boolean get() = lock.withLock { releasedState }
    val isPlaying: Boolean get() = lock.withLock { !releasedState && queue.isActive }
    val isDucking: Boolean get() = lock.withLock { queue.isDucking }

    /** Current smooth BGM ducking gain multiplier in `[duckedGain, 1.0f]` at [nowMs]. */
    fun duckGain(nowMs: Long = clockMs()): Float = lock.withLock { queue.duckGain(nowMs) }

    /** Resolves an iOS-parity [Announcement] through [manifestLibrary] and submits it for playback. */
    fun speak(
        announcement: Announcement,
        priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
        bypassCooldown: Boolean = false,
    ): PlayerEnqueueResult {
        val clips = manifestLibrary.resolveClips(announcement)
        val request = CabAnnouncementRequest(
            id = CabAnnouncerPlaybackQueue.dedupKeyFor(announcement.key),
            dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor(announcement.key),
            clips = clips,
            priority = priority,
            followTrainId = announcement.key.trainId.rawValue,
            bypassCooldown = bypassCooldown,
        )
        return enqueue(request)
    }

    /** Convenience overload to submit an already-resolved clip sequence directly. */
    fun playClips(
        id: String,
        clips: List<CabAnnouncementClip>,
        priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
        dedupKey: String = id,
        followTrainId: Long? = null,
        bypassCooldown: Boolean = false,
    ): PlayerEnqueueResult = enqueue(
        CabAnnouncementRequest(
            id = id,
            clips = clips,
            dedupKey = dedupKey,
            priority = priority,
            followTrainId = followTrainId,
            bypassCooldown = bypassCooldown,
        ),
    )

    /** Submits [request] through mute/lifecycle guards and the playback queue. */
    fun enqueue(request: CabAnnouncementRequest): PlayerEnqueueResult {
        var cancelHandle: PauseScheduler.Cancellable? = null
        var stopPrevious = false
        var commandToRun: PlaybackCommand = PlaybackCommand.None
        var duckChange: Boolean? = null

        val result = lock.withLock {
            if (releasedState) return PlayerEnqueueResult.REJECTED_RELEASED
            if (!isAudibleLocked()) return PlayerEnqueueResult.REJECTED_MUTED
            if (pausedState) return PlayerEnqueueResult.REJECTED_PAUSED

            val outcome = queue.enqueue(request, clockMs())
            stopPrevious = outcome.stopActive
            if (stopPrevious) {
                cancelHandle = detachPauseHandleLocked()
                savedRemainingPauseMs = null
                deferredClipWhilePaused = null
            }
            commandToRun = outcome.command
            duckChange = consumeDuckTransitionLocked()
            outcome.status.toPlayerResult()
        }

        cancelHandle?.cancel()
        if (stopPrevious) safeBackendCall { backend.stop() }
        notifyDuckChange(duckChange)
        if (commandToRun !is PlaybackCommand.None) {
            driveCommandLoop(commandToRun)
        }
        return result
    }

    /** Enables or disables announcements; disabling immediately stops active playback. */
    fun setEnabled(enabled: Boolean) {
        var shouldStop = false
        lock.withLock {
            if (releasedState || enabledState == enabled) return
            enabledState = enabled
            shouldStop = !enabled
        }
        if (shouldStop) stop()
    }

    /** Mutes or unmutes announcements; muting immediately stops active playback. */
    fun setMuted(muted: Boolean) {
        var shouldStop = false
        lock.withLock {
            if (releasedState || mutedState == muted) return
            mutedState = muted
            shouldStop = muted
        }
        if (shouldStop) stop()
    }

    /** Updates playback volume (finite `0f..1f`); `0f` / `NaN` / negative stops active playback cleanly. */
    fun setVolume(level: Float) {
        val clamped = CabAnnouncerPlaybackQueue.clampGain(level)
        var shouldStop = false
        var updateLiveVolume: Float? = null
        lock.withLock {
            if (releasedState || volumeState == clamped) return
            volumeState = clamped
            if (clamped <= 0f) {
                shouldStop = true
            } else if (queue.phase == PlaybackPhase.PLAYING_CLIP && !pausedState) {
                updateLiveVolume = clamped
            }
        }
        if (shouldStop) {
            stop()
        } else if (updateLiveVolume != null) {
            safeBackendCall { backend.setVolume(updateLiveVolume) }
        }
    }

    /** Pauses active audio or saves remaining inter-clip pause time without leaking timers. */
    fun pause() {
        var pauseAudio = false
        var cancelHandle: PauseScheduler.Cancellable? = null
        lock.withLock {
            if (releasedState || pausedState) return
            pausedState = true
            when (queue.phase) {
                PlaybackPhase.PLAYING_CLIP -> pauseAudio = true
                PlaybackPhase.WAITING_PAUSE -> {
                    val now = clockMs()
                    savedRemainingPauseMs = (pendingPauseEndsAtMs - now).coerceAtLeast(0L)
                    cancelHandle = detachPauseHandleLocked()
                }
                PlaybackPhase.IDLE -> Unit
            }
        }
        cancelHandle?.cancel()
        if (pauseAudio) safeBackendCall { backend.pause() }
    }

    /** Resumes active audio or reschedules remaining inter-clip pause time after [pause]. */
    fun resume() {
        var resumeAudio = false
        var deferredToStart: PlaybackCommand.PlayClip? = null
        var pauseToSchedule: Pair<Long, Long>? = null
        var immediateAdvanceToken: Long? = null
        var shouldStopBecauseMuted = false

        lock.withLock {
            if (releasedState || !pausedState) return
            pausedState = false
            if (!isAudibleLocked()) {
                deferredClipWhilePaused = null
                shouldStopBecauseMuted = queue.isActive
            } else {
                val deferred = deferredClipWhilePaused
                deferredClipWhilePaused = null
                when {
                    deferred != null && deferred.token == queue.activeToken && queue.phase == PlaybackPhase.PLAYING_CLIP -> {
                        deferredToStart = deferred
                    }
                    queue.phase == PlaybackPhase.PLAYING_CLIP -> resumeAudio = true
                    queue.phase == PlaybackPhase.WAITING_PAUSE -> {
                        val remaining = savedRemainingPauseMs ?: 0L
                        savedRemainingPauseMs = null
                        val token = queue.activeToken
                        if (remaining <= 0L) {
                            immediateAdvanceToken = token
                        } else {
                            pendingPauseToken = token
                            pendingPauseEndsAtMs = safeAddMillis(clockMs(), remaining)
                            pauseToSchedule = token to remaining
                        }
                    }
                    else -> savedRemainingPauseMs = null
                }
            }
        }

        if (shouldStopBecauseMuted) {
            stop()
            return
        }
        val deferred = deferredToStart
        if (deferred != null) {
            driveCommandLoop(deferred)
            return
        }
        if (resumeAudio) safeBackendCall { backend.resume() }
        val scheduled = pauseToSchedule
        if (scheduled != null) {
            schedulePauseHandle(scheduled.first, scheduled.second)
        } else if (immediateAdvanceToken != null) {
            handlePauseElapsed(immediateAdvanceToken)
        }
    }

    /** Immediately stops active playback, clears queued announcements, and releases BGM ducking. */
    fun stop() {
        var cancelHandle: PauseScheduler.Cancellable? = null
        var wasActive = false
        var duckChange: Boolean? = null

        lock.withLock {
            if (releasedState) return
            cancelHandle = detachPauseHandleLocked()
            savedRemainingPauseMs = null
            deferredClipWhilePaused = null
            wasActive = queue.interruptAll(clockMs())
            duckChange = consumeDuckTransitionLocked()
        }

        cancelHandle?.cancel()
        if (wasActive) safeBackendCall { backend.stop() }
        notifyDuckChange(duckChange)
    }

    /** Interrupts active speech and resets deduplication history when the followed train changes. */
    fun onFollowTargetChanged(trainId: Long?) {
        var cancelHandle: PauseScheduler.Cancellable? = null
        var wasActive = false
        var duckChange: Boolean? = null

        lock.withLock {
            if (releasedState) return
            wasActive = queue.onFollowTargetChanged(trainId, clockMs())
            if (wasActive) {
                cancelHandle = detachPauseHandleLocked()
                savedRemainingPauseMs = null
                deferredClipWhilePaused = null
            }
            duckChange = consumeDuckTransitionLocked()
        }

        cancelHandle?.cancel()
        if (wasActive) safeBackendCall { backend.stop() }
        notifyDuckChange(duckChange)
    }

    /** Idempotent final teardown: stops audio, cancels pending timers, releases backend once. */
    fun release() {
        var cancelHandle: PauseScheduler.Cancellable? = null
        var duckChange: Boolean? = null

        lock.withLock {
            if (releasedState) return
            releasedState = true
            pausedState = false
            cancelHandle = detachPauseHandleLocked()
            savedRemainingPauseMs = null
            deferredClipWhilePaused = null
            queue.reset(clockMs())
            duckChange = consumeDuckTransitionLocked()
        }

        cancelHandle?.cancel()
        safeBackendCall { backend.stop() }
        safeBackendCall { backend.release() }
        notifyDuckChange(duckChange)
    }

    private fun driveCommandLoop(initial: PlaybackCommand) {
        var command = initial
        while (command !is PlaybackCommand.None) {
            when (command) {
                is PlaybackCommand.None -> return
                is PlaybackCommand.WaitPause -> {
                    val token = command.token
                    val delayMs = command.durationMs
                    val shouldSchedule = lock.withLock {
                        if (releasedState || !isAudibleLocked() || queue.activeToken != token) {
                            false
                        } else if (pausedState) {
                            savedRemainingPauseMs = delayMs
                            false
                        } else {
                            pendingPauseToken = token
                            pendingPauseEndsAtMs = safeAddMillis(clockMs(), delayMs)
                            true
                        }
                    }
                    if (shouldSchedule) {
                        schedulePauseHandle(token, delayMs)
                    }
                    return
                }
                is PlaybackCommand.PlayClip -> {
                    val token = command.token
                    val clip = command.clip
                    val playVolume = lock.withLock {
                        if (releasedState || !isAudibleLocked() || queue.activeToken != token) {
                            null
                        } else if (pausedState) {
                            deferredClipWhilePaused = command
                            null
                        } else {
                            volumeState
                        }
                    } ?: return

                    val callbackConsumed = AtomicBoolean(false)
                    val started = try {
                        backend.start(
                            clip = clip,
                            volume = playVolume,
                            onCompleted = {
                                if (callbackConsumed.compareAndSet(false, true)) {
                                    handleClipFinished(token, failed = false)
                                }
                            },
                            onFailed = {
                                if (callbackConsumed.compareAndSet(false, true)) {
                                    handleClipFinished(token, failed = true)
                                }
                            },
                        )
                    } catch (_: Throwable) {
                        false
                    }

                    if (started) {
                        return
                    }
                    // Synchronous failure / missing asset: skip immediately in this loop (no recursion).
                    var duckChange: Boolean? = null
                    command = lock.withLock {
                        if (releasedState || queue.activeToken != token) {
                            PlaybackCommand.None
                        } else {
                            val next = queue.onClipFailedOrSkipped(token, clockMs())
                            duckChange = consumeDuckTransitionLocked()
                            next
                        }
                    }
                    notifyDuckChange(duckChange)
                }
            }
        }
    }

    private fun handleClipFinished(token: Long, failed: Boolean) {
        var duckChange: Boolean? = null
        val nextCommand = lock.withLock {
            if (releasedState || queue.activeToken != token) {
                PlaybackCommand.None
            } else {
                val next = if (failed) {
                    queue.onClipFailedOrSkipped(token, clockMs())
                } else {
                    queue.onClipCompleted(token, clockMs())
                }
                duckChange = consumeDuckTransitionLocked()
                next
            }
        }
        notifyDuckChange(duckChange)
        if (nextCommand !is PlaybackCommand.None) {
            driveCommandLoop(nextCommand)
        }
    }

    private fun handlePauseElapsed(token: Long) {
        var duckChange: Boolean? = null
        val nextCommand = lock.withLock {
            if (pendingPauseToken == token) {
                pendingPauseHandle = null
                pendingPauseToken = 0L
                pendingPauseEndsAtMs = 0L
            }
            if (releasedState || pausedState || queue.activeToken != token) {
                PlaybackCommand.None
            } else {
                val next = queue.onPauseCompleted(token, clockMs())
                duckChange = consumeDuckTransitionLocked()
                next
            }
        }
        notifyDuckChange(duckChange)
        if (nextCommand !is PlaybackCommand.None) {
            driveCommandLoop(nextCommand)
        }
    }

    private fun schedulePauseHandle(token: Long, delayMs: Long) {
        val handle = pauseScheduler.schedule(delayMs) { handlePauseElapsed(token) }
        var cancelImmediately = false
        var previousHandle: PauseScheduler.Cancellable? = null
        lock.withLock {
            if (releasedState || pausedState || queue.activeToken != token || queue.phase != PlaybackPhase.WAITING_PAUSE) {
                cancelImmediately = true
            } else {
                previousHandle = pendingPauseHandle
                pendingPauseHandle = handle
            }
        }
        previousHandle?.cancel()
        if (cancelImmediately) handle.cancel()
    }

    private fun detachPauseHandleLocked(): PauseScheduler.Cancellable? {
        val handle = pendingPauseHandle
        pendingPauseHandle = null
        pendingPauseToken = 0L
        pendingPauseEndsAtMs = 0L
        return handle
    }

    private fun isAudibleLocked(): Boolean = enabledState && !mutedState && volumeState > 0f

    private fun consumeDuckTransitionLocked(): Boolean? {
        val nowDucking = queue.isDucking
        if (nowDucking == lastReportedDucking) return null
        lastReportedDucking = nowDucking
        return nowDucking
    }

    private fun notifyDuckChange(ducking: Boolean?) {
        if (ducking != null) {
            onDuckStateChanged?.invoke(ducking)
        }
    }

    private fun EnqueueStatus.toPlayerResult(): PlayerEnqueueResult = when (this) {
        EnqueueStatus.STARTED -> PlayerEnqueueResult.STARTED
        EnqueueStatus.QUEUED -> PlayerEnqueueResult.QUEUED
        EnqueueStatus.PREEMPTED_AND_STARTED -> PlayerEnqueueResult.PREEMPTED_AND_STARTED
        EnqueueStatus.REJECTED_EMPTY -> PlayerEnqueueResult.REJECTED_EMPTY
        EnqueueStatus.REJECTED_DUPLICATE -> PlayerEnqueueResult.REJECTED_DUPLICATE
    }

    private inline fun safeBackendCall(block: () -> Unit) {
        try {
            block()
        } catch (_: Throwable) {
            // Backend lifecycle calls never crash gameplay or stall audio teardown.
        }
    }

    private fun safeAddMillis(baseMs: Long, deltaMs: Long): Long =
        if (deltaMs > 0L && baseMs > Long.MAX_VALUE - deltaMs) Long.MAX_VALUE else baseMs + deltaMs

    companion object {
        /** Production Android factory backed by [WorkerClipBackend], whose answers come on the main looper's [Handler]. */
        fun create(
            context: Context,
            manifestLibrary: CabAnnouncerManifestLibrary = CabAnnouncerManifestLibrary.EMPTY,
            queue: CabAnnouncerPlaybackQueue = CabAnnouncerPlaybackQueue(),
            packedBinaryResolver: (String) -> File? = { null },
            onDuckStateChanged: ((Boolean) -> Unit)? = null,
        ): CabAnnouncerAudioPlayer {
            val app = context.applicationContext
            val main = Handler(Looper.getMainLooper())
            val worker = HandlerClipWorker()
            return CabAnnouncerAudioPlayer(
                backend = WorkerClipBackend(
                    worker = worker,
                    recorded = MediaPlayerClipSource(app, packedBinaryResolver),
                    speech = SystemSpeechSource(app, worker),
                    deliver = { answer -> main.post(answer) },
                ),
                manifestLibrary = manifestLibrary,
                queue = queue,
                pauseScheduler = HandlerPauseScheduler(main),
                onDuckStateChanged = onDuckStateChanged,
            )
        }
    }
}

private class HandlerPauseScheduler(private val handler: Handler) : PauseScheduler {
    override fun schedule(delayMs: Long, action: () -> Unit): PauseScheduler.Cancellable {
        val runnable = Runnable(action)
        handler.postDelayed(runnable, delayMs.coerceAtLeast(0L))
        return PauseScheduler.Cancellable { handler.removeCallbacks(runnable) }
    }
}

/** One clip ready to be heard (decision 2615). Only the [ClipWorker] touches it. */
internal interface ClipVoice {
    /** Begins, or goes on after [pause]. */
    fun play()
    fun pause()
    fun setVolume(volume: Float)
    fun release()
}

/** Makes [ClipVoice]s on the [ClipWorker], where opening files and waiting for a player is allowed. */
internal interface ClipVoiceSource {
    /**
     * [clip], not sounding yet; `null` when this source cannot play it. A voice it
     * gives ends with one of [onCompleted] and [onFailed], on the worker.
     */
    fun open(clip: CabAnnouncementClip, volume: Float, onCompleted: () -> Unit, onFailed: (Throwable?) -> Unit): ClipVoice?
    fun close()
}

/** The one thread the cabin announcer's players live on. Work runs in the order given. */
internal interface ClipWorker {
    fun run(work: () -> Unit)
    fun runLater(delayMs: Long, work: () -> Unit)

    /** Ends once the work already given has run. */
    fun quit()
}

/**
 * Decision 2615: plays clips on [worker], so that the caller, the game's main
 * thread, never waits for a file, a checksum or a player. A recorded clip that is
 * not on the device, or that does not play, is spoken by [speech] when it has
 * words ([CabAnnouncementClip.spokenFallback]); only when that fails too is
 * [ClipPlaybackBackend.start]'s `onFailed` told. Its answers go through [deliver].
 */
internal class WorkerClipBackend(
    private val worker: ClipWorker,
    private val recorded: ClipVoiceSource,
    private val speech: ClipVoiceSource,
    private val deliver: (() -> Unit) -> Unit,
) : ClipPlaybackBackend {
    /** One [start]; of two, only the newer is heard. */
    private class Play(var volume: Float) {
        @Volatile var isOver = false
        var isPaused = false
        /** The worker's alone. */
        var voice: ClipVoice? = null
    }

    private val lock = ReentrantLock()
    // Both under [lock].
    private var current: Play? = null
    private var released = false

    override fun start(
        clip: CabAnnouncementClip,
        volume: Float,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ): Boolean {
        val level = CabAnnouncerPlaybackQueue.clampGain(volume)
        if (level <= 0f || clip is CabAnnouncementClip.Pause) return false
        val play = Play(level)
        lock.withLock {
            if (released) return false
            end(current)
            current = play
        }
        worker.run { open(play, clip, onCompleted, onFailed) }
        return true
    }

    override fun pause() = tell { play ->
        play.isPaused = true
        play.voice?.pause()
    }

    override fun resume() = tell { play ->
        play.isPaused = false
        play.voice?.play()
    }

    override fun stop() = lock.withLock {
        end(current)
        current = null
    }

    override fun setVolume(volume: Float) {
        val level = CabAnnouncerPlaybackQueue.clampGain(volume)
        tell { play ->
            play.volume = level
            play.voice?.setVolume(level)
        }
    }

    override fun release() {
        lock.withLock {
            if (released) return
            released = true
            end(current)
            current = null
        }
        worker.run {
            recorded.close()
            speech.close()
        }
        worker.quit()
    }

    private fun tell(change: (Play) -> Unit) {
        val play = lock.withLock { current } ?: return
        worker.run { if (!play.isOver) change(play) }
    }

    private fun end(play: Play?) {
        if (play == null) return
        play.isOver = true
        worker.run { drop(play) }
    }

    // All below on the worker.

    private fun drop(play: Play) {
        play.voice?.release()
        play.voice = null
    }

    private fun open(play: Play, clip: CabAnnouncementClip, onCompleted: () -> Unit, onFailed: (Throwable?) -> Unit) {
        val completes = { deliver(onCompleted) }
        val fails = { error: Throwable? -> deliver { onFailed(error) } }
        if (clip is CabAnnouncementClip.SpokenText) return sound(play, speech, clip, completes, fails)
        val words = clip.spokenFallback
        sound(play, recorded, clip, completes) { error ->
            if (words == null) fails(error) else sound(play, speech, words, completes, fails)
        }
    }

    /** Plays [clip] from [source], and tells one of [onCompleted] and [onFailed], once, unless [play] is over first. */
    private fun sound(
        play: Play,
        source: ClipVoiceSource,
        clip: CabAnnouncementClip,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ) {
        if (play.isOver) return
        val settled = AtomicBoolean(false)
        fun settle(answer: () -> Unit) {
            if (!settled.compareAndSet(false, true)) return
            worker.run {
                if (play.isOver) return@run
                drop(play)
                answer()
            }
        }
        val fails = { error: Throwable? -> settle { onFailed(error) } }
        val voice = try {
            source.open(clip, play.volume, { settle(onCompleted) }, fails)
        } catch (error: Exception) {
            return fails(error)
        } ?: return fails(null)
        play.voice = voice
        // Stopped while the file was being read: the next thing the worker does is drop it.
        if (!play.isOver && !play.isPaused) voice.play()
    }
}

/** What the system's voice says in place of a clip that does not play; `null` when there is nothing to say. */
internal val CabAnnouncementClip.spokenFallback: CabAnnouncementClip.SpokenText?
    get() = when (this) {
        is CabAnnouncementClip.AssetAudio -> spoken?.let { CabAnnouncementClip.SpokenText(it, language) }
        is CabAnnouncementClip.PackedAudio -> spoken?.let { CabAnnouncementClip.SpokenText(it, language) }
        is CabAnnouncementClip.SpokenText, is CabAnnouncementClip.Pause -> null
    }

/** [ClipWorker] on a [HandlerThread] of its own. */
private class HandlerClipWorker : ClipWorker {
    private val thread = HandlerThread("CabAnnouncerAudio").apply { start() }
    private val handler = Handler(thread.looper)

    override fun run(work: () -> Unit) {
        handler.post(guarded(work))
    }

    override fun runLater(delayMs: Long, work: () -> Unit) {
        handler.postDelayed(guarded(work), delayMs)
    }

    override fun quit() {
        thread.quitSafely()
    }

    private fun guarded(work: () -> Unit) = Runnable {
        try {
            work()
        } catch (error: RuntimeException) {
            Log.w("CabAnnouncerAudio", "The cabin announcer's player refused", error)
        }
    }
}

private val speechAttributes: AudioAttributes
    get() = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_GAME)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

/**
 * Decision 2615: station names and lines with no recording, and the words of a
 * recording that is not there, in the device's own voice, when it has one for the
 * language. It is started with the first words, which wait for it.
 */
private class SystemSpeechSource(
    private val context: Context,
    private val worker: ClipWorker,
) : ClipVoiceSource {
    private var engine: TextToSpeech? = null
    /** `null` until the engine has said whether it started. */
    private var isReady: Boolean? = null
    private var speaking: Utterance? = null
    private var lastId = 0

    override fun open(
        clip: CabAnnouncementClip,
        volume: Float,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ): ClipVoice? {
        if (clip !is CabAnnouncementClip.SpokenText) return null
        if (engine == null) {
            isReady = null
            engine = TextToSpeech(context) { status -> worker.run { started(status == TextToSpeech.SUCCESS) } }
        }
        return Utterance(clip, volume, onCompleted, onFailed)
    }

    override fun close() {
        speaking = null
        engine?.shutdown()
        engine = null
    }

    private fun started(isSuccess: Boolean) {
        val engine = engine ?: return
        isReady = isSuccess
        if (isSuccess) {
            engine.setAudioAttributes(speechAttributes)
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) = Unit
                override fun onDone(utteranceId: String?) = worker.run { speaking?.ended(utteranceId, isDone = true) }

                @Deprecated("The system still asks for it")
                override fun onError(utteranceId: String?) = worker.run { speaking?.ended(utteranceId, isDone = false) }
            })
        }
        speaking?.takeIf { it.isWaiting }?.say()
    }

    private inner class Utterance(
        private val words: CabAnnouncementClip.SpokenText,
        private var volume: Float,
        private val onCompleted: () -> Unit,
        private val onFailed: (Throwable?) -> Unit,
    ) : ClipVoice {
        /** Of what it waits for, or is saying; `null` when paused or at its end. */
        private var id: String? = null
        val isWaiting: Boolean get() = id != null

        /** From its first word again after a pause: the system's voice cannot go on from the middle. */
        override fun play() {
            speaking = this
            if (isReady == null) {
                val waited = "start ${++lastId}".also { id = it }
                worker.runLater(START_MILLIS) { if (id == waited && isReady == null) giveUp("The system's voice did not start") }
            } else {
                say()
            }
        }

        fun say() {
            val engine = engine
            if (engine == null || isReady != true) return giveUp("The device has no voice")
            if (engine.setLanguage(Locale.forLanguageTag(words.language.bcp47)) < TextToSpeech.LANG_AVAILABLE) {
                return giveUp("The device has no voice for ${words.language.bcp47}")
            }
            val next = "say ${++lastId}".also { id = it }
            val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, volume) }
            if (engine.speak(words.text, TextToSpeech.QUEUE_FLUSH, params, next) != TextToSpeech.SUCCESS) {
                return giveUp("The system's voice refused")
            }
            // A voice that never says it has finished must not hold up the next announcement.
            worker.runLater(LEAST_MILLIS + MILLIS_PER_LETTER * words.text.length) {
                if (id == next) giveUp("The system's voice did not finish")
            }
        }

        fun ended(utteranceId: String?, isDone: Boolean) {
            if (id == null || utteranceId != id) return
            if (isDone) {
                id = null
                onCompleted()
            } else {
                giveUp("The system's voice failed")
            }
        }

        private fun giveUp(why: String) {
            id = null
            onFailed(IOException(why))
        }

        override fun pause() {
            id = null
            engine?.stop()
        }

        /** Heard from the next words on: the system's voice has no volume to turn while it speaks. */
        override fun setVolume(volume: Float) {
            this.volume = volume
        }

        override fun release() {
            if (speaking !== this) return
            speaking = null
            pause()
        }
    }

    private companion object {
        const val START_MILLIS = 5_000L
        const val LEAST_MILLIS = 5_000L
        const val MILLIS_PER_LETTER = 500L
    }
}

/**
 * The recordings, through [MediaPlayer] with `USAGE_GAME` + `CONTENT_TYPE_SPEECH`.
 *
 * Opens bundled `.m4a` clips directly via `AssetFileDescriptor` when stored
 * uncompressed, falling back to an atomic cache copy under `cacheDir` when the
 * APK deflates the asset. For overseas packed `cab_stations.bin` slices,
 * verifies SHA-256 integrity before caching and playing (iOS decision 1827).
 */
private class MediaPlayerClipSource(
    private val appContext: Context,
    private val packedBinaryResolver: (String) -> File?,
) : ClipVoiceSource {
    override fun open(
        clip: CabAnnouncementClip,
        volume: Float,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ): ClipVoice? {
        // Made on the worker, whose looper it then tells its end on.
        val player = MediaPlayer()
        var isReady = false
        try {
            player.setAudioAttributes(speechAttributes)
            val configured = when (clip) {
                is CabAnnouncementClip.AssetAudio -> configureAssetDataSource(player, clip.assetPath)
                is CabAnnouncementClip.PackedAudio -> configurePackedDataSource(player, clip)
                is CabAnnouncementClip.SpokenText,
                is CabAnnouncementClip.Pause,
                -> false
            }
            if (!configured) return null
            player.setVolume(volume, volume)
            player.setOnCompletionListener { onCompleted() }
            player.setOnErrorListener { _, what, extra ->
                onFailed(IOException("MediaPlayer error what=$what extra=$extra"))
                true
            }
            player.prepare()
            isReady = true
            return PlayerVoice(player)
        } catch (error: Exception) {
            Log.w(TAG, "Unable to play cabin announcement clip: $clip", error)
            return null
        } finally {
            if (!isReady) player.release()
        }
    }

    override fun close() = Unit

    private class PlayerVoice(private val player: MediaPlayer) : ClipVoice {
        override fun play() {
            if (!player.isPlaying) player.start()
        }

        override fun pause() {
            if (player.isPlaying) player.pause()
        }

        override fun setVolume(volume: Float) = player.setVolume(volume, volume)
        override fun release() = player.release()
    }

    private fun configureAssetDataSource(player: MediaPlayer, assetPath: String): Boolean {
        if (!CabAnnouncerManifest.isSafeRelativePath(assetPath)) return false
        return try {
            appContext.assets.openFd(assetPath).use { afd ->
                player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            }
            true
        } catch (_: IOException) {
            // Fallback when the APK compresses `.m4a` assets so openFd cannot map them directly.
            val cached = materializeCompressedAsset(assetPath) ?: return false
            player.setDataSource(cached.path)
            true
        }
    }

    private fun configurePackedDataSource(player: MediaPlayer, clip: CabAnnouncementClip.PackedAudio): Boolean {
        val binaryFile = packedBinaryResolver(clip.binaryAssetPath) ?: return false
        val extracted = extractPackedSliceIfValid(binaryFile, clip) ?: return false
        player.setDataSource(extracted.path)
        return true
    }

    private fun materializeCompressedAsset(assetPath: String): File? {
        val cacheRoot = File(appContext.cacheDir, ASSET_CACHE_FOLDER)
        val target = File(cacheRoot, assetPath)
        if (target.isFile && target.length() > 0L) return target
        val parent = target.parentFile ?: return null
        if (!parent.exists() && !parent.mkdirs()) return null
        val staging = File(parent, ".${UUID.randomUUID()}.tmp")
        return try {
            appContext.assets.open(assetPath).use { input ->
                staging.outputStream().use { output -> input.copyTo(output) }
            }
            if (staging.length() <= 0L) {
                staging.delete()
                return null
            }
            if (target.exists()) target.delete()
            if (staging.renameTo(target)) target else {
                staging.delete()
                null
            }
        } catch (_: IOException) {
            staging.delete()
            null
        }
    }

    private fun extractPackedSliceIfValid(binaryFile: File, clip: CabAnnouncementClip.PackedAudio): File? {
        if (!binaryFile.isFile || clip.offsetBytes < 0L || clip.lengthBytes <= 0L) return null
        val lengthInt = if (clip.lengthBytes <= Int.MAX_VALUE) clip.lengthBytes.toInt() else return null
        val fileSize = binaryFile.length()
        if (clip.offsetBytes > fileSize || clip.lengthBytes > fileSize - clip.offsetBytes) return null

        val regionBucket = clip.binaryAssetPath.split('/')
            .dropLast(1)
            .lastOrNull()
            ?.takeIf { it.isNotBlank() && it != "." && it != ".." }
            ?: "default"
        val cacheRoot = File(File(appContext.cacheDir, PACKED_CACHE_FOLDER), regionBucket)
        val target = File(cacheRoot, clip.relativeFile)
        if (target.isFile && target.length() == clip.lengthBytes) {
            val cachedBytes = runCatching { target.readBytes() }.getOrNull()
            if (cachedBytes != null && hashMatches(cachedBytes, clip.sha256)) {
                return target
            }
        }

        val parent = target.parentFile ?: return null
        if (!parent.exists() && !parent.mkdirs()) return null
        val slice = ByteArray(lengthInt)
        try {
            RandomAccessFile(binaryFile, "r").use { raf ->
                raf.seek(clip.offsetBytes)
                raf.readFully(slice)
            }
        } catch (_: IOException) {
            return null
        }

        if (!hashMatches(slice, clip.sha256)) return null

        val staging = File(parent, ".${UUID.randomUUID()}.tmp")
        return try {
            staging.writeBytes(slice)
            if (target.exists()) target.delete()
            if (staging.renameTo(target)) target else {
                staging.delete()
                null
            }
        } catch (_: IOException) {
            staging.delete()
            null
        }
    }

    private fun hashMatches(bytes: ByteArray, expectedSha256: String): Boolean {
        val cleanExpected = expectedSha256.trim().lowercase()
        if (cleanExpected.length != 64) return false
        return CabAnnouncerManifest.sha256Hex(bytes) == cleanExpected
    }

    private companion object {
        const val TAG = "CabAnnouncerAudio"
        const val ASSET_CACHE_FOLDER = "cab_announcer_assets"
        const val PACKED_CACHE_FOLDER = "cab_stations_packed"
    }
}
