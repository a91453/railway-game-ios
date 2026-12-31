// Decision 1986: MapLibre pulls in Timber's lint check, but the app installs no
// Timber tree; Android runtime warnings use android.util.Log directly like AudioEngine.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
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
     * Returns `true` when playback started asynchronously (the backend must then
     * invoke either [onCompleted] or [onFailed] once). Returns `false` synchronously
     * when the asset is absent, unsupported, or cannot be opened; the player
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
        /** Production Android factory backed by [AndroidMediaPlayerClipBackend] and main-looper [Handler]. */
        fun create(
            context: Context,
            manifestLibrary: CabAnnouncerManifestLibrary = CabAnnouncerManifestLibrary.EMPTY,
            queue: CabAnnouncerPlaybackQueue = CabAnnouncerPlaybackQueue(),
            packedBinaryResolver: (String) -> File? = { null },
            onDuckStateChanged: ((Boolean) -> Unit)? = null,
        ): CabAnnouncerAudioPlayer {
            val app = context.applicationContext
            return CabAnnouncerAudioPlayer(
                backend = AndroidMediaPlayerClipBackend(
                    context = app,
                    packedBinaryResolver = packedBinaryResolver,
                ),
                manifestLibrary = manifestLibrary,
                queue = queue,
                pauseScheduler = HandlerPauseScheduler(Handler(Looper.getMainLooper())),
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

/**
 * Default Android runtime [ClipPlaybackBackend] backed by [MediaPlayer] with
 * `USAGE_GAME` + `CONTENT_TYPE_SPEECH`.
 *
 * Opens bundled `.m4a` clips directly via `AssetFileDescriptor` when stored
 * uncompressed, falling back to an atomic cache copy under `cacheDir` when the
 * APK deflates the asset. For overseas packed `cab_stations.bin` slices,
 * verifies SHA-256 integrity before caching and playing (iOS decision 1827).
 */
internal class AndroidMediaPlayerClipBackend(
    context: Context,
    private val packedBinaryResolver: (String) -> File? = { null },
) : ClipPlaybackBackend {
    private val appContext = context.applicationContext
    private val lock = ReentrantLock()
    private val speechAttributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_GAME)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

    private var activePlayer: MediaPlayer? = null
    private var released = false

    override fun start(
        clip: CabAnnouncementClip,
        volume: Float,
        onCompleted: () -> Unit,
        onFailed: (Throwable?) -> Unit,
    ): Boolean {
        val clamped = CabAnnouncerPlaybackQueue.clampGain(volume)
        if (clamped <= 0f) return false

        val previous = lock.withLock {
            if (released) return false
            val old = activePlayer
            activePlayer = null
            old
        }
        releaseMediaPlayer(previous)

        if (clip is CabAnnouncementClip.SpokenText || clip is CabAnnouncementClip.Pause) {
            return false
        }

        val player = MediaPlayer()
        try {
            player.setAudioAttributes(speechAttributes)
            val configured = when (clip) {
                is CabAnnouncementClip.AssetAudio -> configureAssetDataSource(player, clip.assetPath)
                is CabAnnouncementClip.PackedAudio -> configurePackedDataSource(player, clip)
                is CabAnnouncementClip.SpokenText,
                is CabAnnouncementClip.Pause,
                -> false
            }
            if (!configured) {
                releaseMediaPlayer(player)
                return false
            }

            val settled = AtomicBoolean(false)
            player.setVolume(clamped, clamped)
            player.setOnCompletionListener { mp ->
                if (!settled.compareAndSet(false, true)) return@setOnCompletionListener
                detachIfActive(mp)
                releaseMediaPlayer(mp)
                onCompleted()
            }
            player.setOnErrorListener { mp, what, extra ->
                if (settled.compareAndSet(false, true)) {
                    detachIfActive(mp)
                    releaseMediaPlayer(mp)
                    onFailed(IOException("MediaPlayer error what=$what extra=$extra"))
                }
                true
            }
            player.prepare()

            val attached = lock.withLock {
                if (released) {
                    false
                } else {
                    activePlayer = player
                    true
                }
            }
            if (!attached) {
                releaseMediaPlayer(player)
                return false
            }
            player.start()
            return true
        } catch (error: Exception) {
            Log.w(TAG, "Unable to play cabin announcement clip: $clip", error)
            detachIfActive(player)
            releaseMediaPlayer(player)
            return false
        }
    }

    override fun pause() {
        val player = lock.withLock { activePlayer } ?: return
        try {
            if (player.isPlaying) player.pause()
        } catch (error: IllegalStateException) {
            Log.w(TAG, "MediaPlayer pause ignored", error)
        }
    }

    override fun resume() {
        val player = lock.withLock { activePlayer } ?: return
        try {
            if (!player.isPlaying) player.start()
        } catch (error: IllegalStateException) {
            Log.w(TAG, "MediaPlayer resume ignored", error)
        }
    }

    override fun stop() {
        val player = lock.withLock {
            val old = activePlayer
            activePlayer = null
            old
        }
        releaseMediaPlayer(player)
    }

    override fun setVolume(volume: Float) {
        val clamped = CabAnnouncerPlaybackQueue.clampGain(volume)
        val player = lock.withLock { activePlayer } ?: return
        try {
            player.setVolume(clamped, clamped)
        } catch (error: IllegalStateException) {
            Log.w(TAG, "MediaPlayer setVolume ignored", error)
        }
    }

    override fun release() {
        val player = lock.withLock {
            if (released) return
            released = true
            val old = activePlayer
            activePlayer = null
            old
        }
        releaseMediaPlayer(player)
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

    private fun detachIfActive(mp: MediaPlayer) {
        lock.withLock {
            if (activePlayer === mp) activePlayer = null
        }
    }

    private fun releaseMediaPlayer(mp: MediaPlayer?) {
        if (mp == null) return
        try {
            if (mp.isPlaying) mp.stop()
        } catch (_: IllegalStateException) {
            // Already stopped or uninitialized.
        }
        try {
            mp.reset()
        } catch (_: IllegalStateException) {
            // Ignore teardown state races.
        } finally {
            mp.release()
        }
    }

    private companion object {
        const val TAG = "CabAnnouncerAudio"
        const val ASSET_CACHE_FOLDER = "cab_announcer_assets"
        const val PACKED_CACHE_FOLDER = "cab_stations_packed"
    }
}
