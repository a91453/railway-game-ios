// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.SoundPool
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import androidx.compose.runtime.staticCompositionLocalOf
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import io.github.a91453.railwaygame.CabAnnouncerEngine.Announcement
import io.github.a91453.railwaygame.RailDiscoveryEngine.Region
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.EnumMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
import kotlin.math.abs
import kotlin.math.roundToInt

/** Decision 1868: the player's switch and volume of the music, or of the trains' sounds (decision 1972); kept on the device and never in a save. */
data class MusicSettings(val on: Boolean = true, val volume: Float = 1f) {
    /** [level] in whole hundredths from 0 to 1; not a number is 1, as on iOS (`SoundVolumes`). */
    fun withVolume(level: Float): MusicSettings =
        copy(volume = if (level.isNaN()) 1f else (level.coerceIn(0f, 1f) * 100).roundToInt() / 100f)
}

/** What the system lets the game's music do while other apps make sound too. */
enum class MusicFocus {
    /** Not asked for: the game has nothing to play. */
    NONE,
    HELD,
    /** Something short speaks over the music, which goes on more quietly. */
    DUCKED,
    /** A call or the like: the system says when it is over. */
    WAITING,
    /** Another app plays from now on; asked for again when the player comes back to the game. */
    LOST,
}

/** Whether the music plays, and how loudly. Pure, so the JVM tests walk it with no device. */
data class MusicState(
    val settings: MusicSettings,
    val inFront: Boolean = false,
    val focus: MusicFocus = MusicFocus.NONE,
) {
    /** At no volume the game asks for nothing, so it never stops another app's sound for silence. */
    val wantsToPlay: Boolean get() = inFront && isHeard(settings)

    /** What to ask the system for the sound for, with [effects] set; `null` with nothing to play. */
    fun focusUse(vararg effects: MusicSettings): FocusUse? = when {
        wantsToPlay -> FocusUse.MUSIC
        inFront && effects.any(::isHeard) -> FocusUse.EFFECTS
        else -> null
    }

    private fun isHeard(sounds: MusicSettings): Boolean = sounds.on && sounds.volume > 0f

    val plays: Boolean get() = wantsToPlay && (focus == MusicFocus.HELD || focus == MusicFocus.DUCKED)

    /**
     * Decision 1972: how loudly the trains' sounds play with [sounds] set: 0 away
     * from the game, switched off, or while a call or another app has the sound.
     * With the game's music off they ask for the sound as [FocusUse.EFFECTS]
     * (decision 2615), so that a call silences them too.
     */
    fun trainGain(sounds: MusicSettings): Float = soundGain(sounds, TRAIN_GAIN)

    /**
     * Decision 2027: how loudly the New Year fireworks' booms play, under the
     * trains' own rules. Their place in the mix is the synth's already
     * ([NewYearFireworkBoomSynth]), so this is 1 at full volume.
     */
    fun fireworkGain(sounds: MusicSettings): Float = soundGain(sounds, 1f)

    /**
     * Decision 2478: how audio focus scales short sound effects: 0 away from the
     * game or while a call / another app holds focus, ducked during transient
     * ducking, 1 otherwise.
     */
    fun sfxFocusMultiplier(): Float = when {
        !inFront || focus == MusicFocus.WAITING || focus == MusicFocus.LOST -> 0f
        focus == MusicFocus.DUCKED -> DUCK_GAIN
        else -> 1f
    }

    private fun soundGain(sounds: MusicSettings, place: Float): Float {
        val isHeard = inFront && sounds.on && focus != MusicFocus.WAITING && focus != MusicFocus.LOST
        val volume = SfxCueRouter.clampGain(sounds.volume)
        return if (isHeard) place * volume * (if (focus == MusicFocus.DUCKED) DUCK_GAIN else 1f) else 0f
    }

    val gain: Float get() = MUSIC_GAIN * SfxCueRouter.clampGain(settings.volume) * if (focus == MusicFocus.DUCKED) DUCK_GAIN else 1f

    /** The system's word on [AudioManager]'s focus; one that comes after the game gave it up says nothing. */
    fun focusChanged(change: Int): MusicState = if (focus == MusicFocus.NONE) this else when (change) {
        AudioManager.AUDIOFOCUS_GAIN -> copy(focus = MusicFocus.HELD)
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> copy(focus = MusicFocus.DUCKED)
        AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> copy(focus = MusicFocus.WAITING)
        AudioManager.AUDIOFOCUS_LOSS -> copy(focus = MusicFocus.LOST)
        else -> this
    }

    companion object {
        /** The music's place in the game's mix: iOS's `GameAudio.musicVolume`. */
        const val MUSIC_GAIN = 0.45f
        const val DUCK_GAIN = 0.3f

        /** The trains' place in it: iOS's `GameAudio.speedAcousticVolume`. */
        const val TRAIN_GAIN = 0.35f
    }
}

/** What the game asks the system for the sound for (decision 2615). */
enum class FocusUse {
    /** The game's own music: another app's stops for it. */
    MUSIC,
    /** Only the trains, the effects or the announcements: another app's music goes on under them, more quietly. */
    EFFECTS,
}

/** Asks the system for the sound, and gives it back. */
interface MusicFocusSource {
    fun request(use: FocusUse): MusicFocus
    fun abandon()
}

/** Plays the music from where it was paused. No call waits, and none throws. */
interface MusicOutput {
    fun play()
    fun pause()
    fun setGain(gain: Float)
    fun release()
}

/**
 * Decision 1868: the game's background music. It plays while the game is in
 * front, the switch is on and the system gives it the sound; it stops at once
 * otherwise and goes on from the same place. The activity holds it and tells
 * it about its lifecycle. Main thread only.
 *
 * Decision 1972: and how the followed train sounds ([ride]), under the same
 * rules with a switch and a volume of its own.
 *
 * Decision 2027: and the New Year fireworks' far booms ([playFireworkBoom]),
 * by the trains' switch and volume.
 *
 * Decision 2478: and the interface, station, horn and manual-drive short sound
 * effects ([playSfx]), with a third switch and volume of their own.
 */
class AudioEngine(
    initial: MusicSettings,
    private val save: (MusicSettings) -> Unit,
    private val output: MusicOutput,
    initialTrainSounds: MusicSettings = MusicSettings(),
    private val saveTrainSounds: (MusicSettings) -> Unit = {},
    private val trainOutput: TrainSoundOutput? = null,
    private val fireworkOutput: FireworkBoomOutput? = null,
    initialSfxSettings: MusicSettings = MusicSettings(on = true, volume = DEFAULT_SFX_VOLUME),
    private val saveSfxSettings: (MusicSettings) -> Unit = {},
    private val sfxOutput: SfxOutput? = null,
    private val sfxRouter: SfxCueRouter = SfxCueRouter(),
    noisySource: ((() -> Unit) -> AutoCloseable)? = null,
    focusSource: ((Int) -> Unit) -> MusicFocusSource,
) {
    private val focus = focusSource { change -> update(state.focusChanged(change)) }
    private var state = MusicState(initial)
    /** What [focus] was last asked for. */
    private var askedFor: FocusUse? = null
    private var released = false
    private val noisy = noisySource?.invoke(::becameNoisy)
    private val _settings = MutableStateFlow(initial)
    val settings: StateFlow<MusicSettings> = _settings.asStateFlow()

    private val _trainSounds = MutableStateFlow(initialTrainSounds)
    val trainSounds: StateFlow<MusicSettings> = _trainSounds.asStateFlow()

    private val _sfxSettings = MutableStateFlow(initialSfxSettings.withVolume(initialSfxSettings.volume))
    val sfxSettings: StateFlow<MusicSettings> = _sfxSettings.asStateFlow()
    private var running: RunningAcoustics? = null

    // Decision 2491: cabin announcer playback & smooth BGM ducking gain multiplier (`1.0f` when idle,
    // smoothly ramping to `-6 dB` during speech and back to `1.0f` on finish / target switch / mute).
    private val duckLock = ReentrantLock()
    @Volatile private var cabPlayer: CabAnnouncerAudioPlayer? = null
    @Volatile private var cabClockMs: () -> Long = { System.nanoTime() / 1_000_000L }
    @Volatile private var duckRampScheduler: PauseScheduler? = null
    @Volatile private var cabManifestLibrary: CabAnnouncerManifestLibrary? = null
    @Volatile private var latestMusicBaseGain: Float = state.gain
    private var duckRampHandle: PauseScheduler.Cancellable? = null

    /** Current smooth BGM ducking gain multiplier (`~0.5012` at `-6 dB` during speech, `1.0f` idle). */
    val bgmDuckGain: Float
        get() = currentBgmDuckGain(cabClockMs())

    /** Attaches [player] for cabin announcements and smooth BGM ducking (decision 2491). */
    internal fun bindCabAnnouncer(
        player: CabAnnouncerAudioPlayer,
        clockMs: () -> Long = { System.nanoTime() / 1_000_000L },
        rampScheduler: PauseScheduler? = null,
        manifestLibrary: CabAnnouncerManifestLibrary? = null,
    ): AudioEngine {
        if (released) return this
        cabPlayer = player
        cabClockMs = clockMs
        duckRampScheduler = rampScheduler
        cabManifestLibrary = manifestLibrary
        syncCabAnnouncerAudibility(allowPauseOnly = !state.inFront)
        if (!state.inFront) {
            player.pause()
        }
        refreshBgmDuckGain(clockMs())
        return this
    }

    /** Updates the resolved station-name manifest library loaded asynchronously off the main thread. */
    internal fun updateCabManifestLibrary(library: CabAnnouncerManifestLibrary) {
        if (released) return
        cabManifestLibrary = library
    }

    /** Current smooth BGM ducking gain multiplier at [nowMs], always finite in `[0f, 1f]` and `1f` when idle/released. */
    internal fun currentBgmDuckGain(nowMs: Long = cabClockMs()): Float {
        if (released) return 1f
        val player = cabPlayer ?: return 1f
        val raw = player.duckGain(nowMs)
        return if (raw.isFinite() && raw > 0f) raw.coerceIn(0f, 1f) else 1f
    }

    /**
     * Speaks a structured [Announcement] through [CabAnnouncerAudioPlayer], skipping cleanly when
     * muted, zero-volume, out of foreground, focus-lost, or released, and ducking BGM smoothly.
     */
    internal fun speakCabAnnouncement(
        announcement: Announcement,
        priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
        bypassCooldown: Boolean = false,
    ): PlayerEnqueueResult {
        val player = cabPlayer ?: return PlayerEnqueueResult.REJECTED_EMPTY
        if (released) return PlayerEnqueueResult.REJECTED_RELEASED
        if (!state.inFront) return if (player.isPaused) PlayerEnqueueResult.REJECTED_PAUSED else PlayerEnqueueResult.REJECTED_MUTED
        val sfx = _sfxSettings.value
        val focusMult = state.sfxFocusMultiplier()
        if (!sfx.on || SfxCueRouter.clampGain(sfx.volume) <= 0f || focusMult <= 0f) {
            return PlayerEnqueueResult.REJECTED_MUTED
        }
        syncCabAnnouncerAudibility(allowPauseOnly = false)
        val library = cabManifestLibrary
        val result = if (library != null && library.loadedRegions.isNotEmpty()) {
            val clips = library.resolveClips(announcement)
            val dedupKey = CabAnnouncerPlaybackQueue.dedupKeyFor(announcement.key)
            player.playClips(
                id = dedupKey,
                clips = clips,
                priority = priority,
                dedupKey = dedupKey,
                followTrainId = announcement.key.trainId.rawValue,
                bypassCooldown = bypassCooldown,
            )
        } else {
            player.speak(announcement, priority = priority, bypassCooldown = bypassCooldown)
        }
        refreshBgmDuckGain(cabClockMs())
        return result
    }

    /** Plays pre-resolved cabin PA clips (e.g. door-closing safety prompt) with BGM ducking. */
    internal fun playCabAnnouncementClips(
        id: String,
        clips: List<CabAnnouncementClip>,
        priority: CabAnnouncementPriority = CabAnnouncementPriority.NORMAL,
        dedupKey: String = id,
        followTrainId: Long? = null,
        bypassCooldown: Boolean = false,
    ): PlayerEnqueueResult {
        val player = cabPlayer ?: return PlayerEnqueueResult.REJECTED_EMPTY
        if (released) return PlayerEnqueueResult.REJECTED_RELEASED
        if (!state.inFront) return if (player.isPaused) PlayerEnqueueResult.REJECTED_PAUSED else PlayerEnqueueResult.REJECTED_MUTED
        val sfx = _sfxSettings.value
        val focusMult = state.sfxFocusMultiplier()
        if (!sfx.on || SfxCueRouter.clampGain(sfx.volume) <= 0f || focusMult <= 0f) {
            return PlayerEnqueueResult.REJECTED_MUTED
        }
        syncCabAnnouncerAudibility(allowPauseOnly = false)
        val result = player.playClips(
            id = id,
            clips = clips,
            priority = priority,
            dedupKey = dedupKey,
            followTrainId = followTrainId,
            bypassCooldown = bypassCooldown,
        )
        refreshBgmDuckGain(cabClockMs())
        return result
    }

    /** Interrupts cabin speech and smoothly restores BGM ducking when the followed train changes or ends. */
    fun onCabFollowTargetChanged(trainId: Long?) {
        if (released) return
        cabPlayer?.onFollowTargetChanged(trainId)
        refreshBgmDuckGain(cabClockMs())
    }

    /** Stops any active cabin announcement immediately and begins smooth BGM duck recovery to `1.0f`. */
    fun stopCabAnnouncement() {
        if (released) return
        cabPlayer?.stop()
        refreshBgmDuckGain(cabClockMs())
    }

    /** Re-evaluates [bgmDuckGain] at [nowMs], updates BGM output volume, and pumps any active fade ramp. */
    internal fun refreshBgmDuckGain(nowMs: Long = cabClockMs()): Float {
        if (released) {
            cancelDuckRamp()
            return 1f
        }
        val player = cabPlayer
        val duck = if (player == null) 1f else {
            val raw = player.duckGain(nowMs)
            if (raw.isFinite() && raw > 0f) raw.coerceIn(0f, 1f) else 1f
        }
        val mixed = SfxCueRouter.clampGain(latestMusicBaseGain * duck)
        output.setGain(mixed)
        if (player != null && state.inFront) {
            val settled = player.duckGain(safeAddMillis(nowMs, DUCK_RAMP_SETTLE_PROBE_MS))
            val stillRamping = settled.isFinite() && abs(settled - duck) > DUCK_RAMP_EPSILON
            if (stillRamping) {
                scheduleNextDuckRampStep()
            } else {
                cancelDuckRamp()
            }
        } else {
            cancelDuckRamp()
        }
        return duck
    }

    /** Callback target invoked by [CabAnnouncerAudioPlayer.onDuckStateChanged] when speech begins or ends. */
    internal fun onCabDuckStateChanged() {
        if (released) return
        refreshBgmDuckGain(cabClockMs())
    }

    private fun scheduleNextDuckRampStep() {
        val scheduler = duckRampScheduler ?: return
        var previous: PauseScheduler.Cancellable? = null
        val handle = scheduler.schedule(DUCK_RAMP_STEP_MS) {
            if (!released) refreshBgmDuckGain(cabClockMs())
        }
        var cancelImmediate = false
        duckLock.withLock {
            if (released || !state.inFront) {
                cancelImmediate = true
            } else {
                previous = duckRampHandle
                duckRampHandle = handle
            }
        }
        previous?.cancel()
        if (cancelImmediate) handle.cancel()
    }

    private fun cancelDuckRamp() {
        val handle = duckLock.withLock {
            val old = duckRampHandle
            duckRampHandle = null
            old
        }
        handle?.cancel()
    }

    private fun syncCabAnnouncerAudibility(allowPauseOnly: Boolean) {
        val player = cabPlayer ?: return
        val sfx = _sfxSettings.value
        val focusMult = state.sfxFocusMultiplier()
        val sfxVol = SfxCueRouter.clampGain(sfx.volume)
        val shouldMute = !sfx.on || sfxVol <= 0f || (!allowPauseOnly && focusMult <= 0f)
        if (allowPauseOnly && !state.inFront && sfx.on && sfxVol > 0f) {
            // Preserve paused clip position across onPause -> onResume without stopping it.
            return
        }
        val level = if (shouldMute || !state.inFront) {
            0f
        } else {
            CabAnnouncerPlaybackQueue.clampGain(
                CabAnnouncerManifest.CAB_ANNOUNCEMENT_BASE_VOLUME * sfxVol * focusMult,
            )
        }
        player.setMuted(shouldMute)
        player.setVolume(level)
    }

    private fun safeAddMillis(baseMs: Long, deltaMs: Long): Long =
        if (deltaMs > 0L && baseMs > Long.MAX_VALUE - deltaMs) Long.MAX_VALUE else baseMs + deltaMs

    fun setTrainSoundsOn(on: Boolean) = changeTrainSounds(_trainSounds.value.copy(on = on))

    fun setTrainVolume(level: Float) = changeTrainSounds(_trainSounds.value.withVolume(level))

    fun setSfxOn(on: Boolean) = changeSfxSettings(_sfxSettings.value.copy(on = on))

    fun setSfxVolume(level: Float) = changeSfxSettings(_sfxSettings.value.withVolume(level))

    /** Plays a short bundled sound effect through [SfxCueRouter] debounce and voice caps (decision 2478). */
    fun playSfx(cue: GameSfxCue, extraGain: Float = 1f) {
        if (released) return
        val current = _sfxSettings.value
        val plan = sfxRouter.plan(
            cue = cue,
            sfxOn = current.on,
            sfxVolume = current.volume,
            inFront = state.inFront,
            focusMultiplier = state.sfxFocusMultiplier(),
            extraGain = extraGain,
        ) ?: return
        sfxOutput?.play(plan.cue, plan.gain)
    }

    /** What the followed train sounds like now; `null` when none is followed, or the map is not seen. */
    fun ride(sound: RideSound?) {
        if (released) return
        running = sound?.running
        playTrain()
        if (sound == null || state.trainGain(_trainSounds.value) <= 0f) return
        sound.blast?.let { trainOutput?.strikeBlast(it) }
        if (sound.portal > 0) trainOutput?.strikePortal(sound.portal)
        if (sound.turnoutGap) trainOutput?.strikeGap()
    }

    /**
     * Decision 2027: a shell has opened over the map; it is heard once its sound
     * has come all the way. `null`: the fireworks are gone from the map, and so
     * is every boom still on its way.
     */
    fun playFireworkBoom(boom: FireworkBoom?) {
        if (released) return
        if (boom == null) fireworkOutput?.silence() else fireworkOutput?.boom(boom)
    }

    fun setMusicOn(on: Boolean) = change(state.settings.copy(on = on))

    fun setVolume(level: Float) = change(state.settings.withVolume(level))

    fun setInFront(inFront: Boolean) = update(state.copy(inFront = inFront))

    /** Gives the sound back and ends the player; nothing plays after it. */
    fun release() {
        if (released) return
        cancelDuckRamp()
        update(state.copy(inFront = false))
        released = true
        noisy?.close()
        cabPlayer?.release()
        output.release()
        trainOutput?.release()
        fireworkOutput?.release()
        sfxOutput?.release()
        sfxRouter.reset()
    }

    /**
     * Decision 2615: the headphones came off, and the sound would go on out of the
     * speaker: everything stops until the player comes back to the game or
     * switches a sound on, as when another app has taken the sound.
     */
    private fun becameNoisy() {
        if (released || state.focus == MusicFocus.NONE) return
        focus.abandon()
        update(state.copy(focus = MusicFocus.LOST))
    }

    private fun change(settings: MusicSettings) {
        if (released || settings == state.settings) return
        _settings.value = settings
        save(settings)
        update(state.copy(settings = settings))
    }

    private fun update(next: MusicState) {
        if (released) return
        val wasInFront = state.inFront
        val use = next.focusUse(_trainSounds.value, _sfxSettings.value)
        val holds = next.focus != MusicFocus.NONE
        state = if (holds == (use != null) && (use == askedFor || use == null)) {
            next
        } else {
            if (holds) focus.abandon()
            next.copy(focus = use?.let(focus::request) ?: MusicFocus.NONE)
        }
        askedFor = use
        latestMusicBaseGain = state.gain
        if (wasInFront && !state.inFront) {
            cancelDuckRamp()
            cabPlayer?.pause()
        } else if (!wasInFront && state.inFront) {
            syncCabAnnouncerAudibility(allowPauseOnly = false)
            cabPlayer?.resume()
        } else if (state.inFront) {
            syncCabAnnouncerAudibility(allowPauseOnly = false)
        }
        refreshBgmDuckGain(cabClockMs())
        if (state.plays) output.play() else output.pause()
        playSounds()
    }

    private fun changeTrainSounds(sounds: MusicSettings) {
        if (released || sounds == _trainSounds.value) return
        _trainSounds.value = sounds
        saveTrainSounds(sounds)
        update(state)
    }

    private fun changeSfxSettings(settings: MusicSettings) {
        if (released || settings == _sfxSettings.value) return
        _sfxSettings.value = settings
        saveSfxSettings(settings)
        update(state)
        syncCabAnnouncerAudibility(allowPauseOnly = !state.inFront)
        if (!settings.on || settings.volume <= 0f) {
            stopActiveSfx()
            cabPlayer?.stop()
        }
        refreshBgmDuckGain(cabClockMs())
    }

    private fun stopActiveSfx() {
        sfxOutput?.stopAll()
        sfxRouter.clearActiveStreams()
    }

    private fun playSounds() {
        playTrain()
        fireworkOutput?.setGain(state.fireworkGain(_trainSounds.value))
        if (state.sfxFocusMultiplier() <= 0f) {
            stopActiveSfx()
            if (state.inFront) {
                cabPlayer?.stop()
                refreshBgmDuckGain(cabClockMs())
            }
        }
    }

    private fun playTrain() {
        val train = trainOutput ?: return
        val gain = state.trainGain(_trainSounds.value)
        val heard = running
        when {
            gain <= 0f -> train.silence()
            heard == null -> train.play(SpeedAcousticMix.SILENT)
            else -> train.play(SpeedAcousticMix.of(heard, gain.toDouble()))
        }
    }

    companion object {
        /** The build makes it from the iOS app's own file (`gameMusic` in build.gradle.kts). */
        const val MUSIC_ASSET = "audio/music-loop.wav"

        /** Smooth BGM ducking ramp step interval (~30 Hz while attacking/releasing; idle = 0 wakeups). */
        internal const val DUCK_RAMP_STEP_MS: Long = 33L

        /** Lookahead probe interval to detect whether [BgmDuckEnvelope] has finished ramping. */
        private const val DUCK_RAMP_SETTLE_PROBE_MS: Long = 1_000L

        private const val DUCK_RAMP_EPSILON: Float = 1e-4f

        fun create(
            context: Context,
            preferences: AppPreferencesStore,
            externalPackRoots: () -> Map<String, File> = { emptyMap() },
        ): AudioEngine {
            val app = context.applicationContext
            var engineRef: AudioEngine? = null
            val mainHandler = Handler(Looper.getMainLooper())
            val rampScheduler = PauseScheduler { delayMs, action ->
                val runnable = Runnable(action)
                mainHandler.postDelayed(runnable, delayMs.coerceAtLeast(0L))
                PauseScheduler.Cancellable { mainHandler.removeCallbacks(runnable) }
            }
            val managedBasemapRoot = RegionalBasemapPackLocator.packRoot(app.filesDir)
            val cabPlayer = CabAnnouncerAudioPlayer.create(
                context = app,
                manifestLibrary = CabAnnouncerManifestLibrary.EMPTY,
                packedBinaryResolver = { assetPath ->
                    resolveOptionalPackedStationBinary(managedBasemapRoot, externalPackRoots, assetPath)
                },
                onDuckStateChanged = { engineRef?.onCabDuckStateChanged() },
            )
            val engine = AudioEngine(
                initial = preferences.loadMusicSettings(),
                save = preferences::saveMusicSettings,
                output = LoopingMusicTrack { app.assets.open(MUSIC_ASSET) },
                initialTrainSounds = preferences.loadTrainSoundSettings(),
                saveTrainSounds = preferences::saveTrainSoundSettings,
                trainOutput = TrainSoundVoice(
                    open = { SynthTrack(channels = 1) },
                    failed = { Log.w("AudioEngine", "The train's sound stopped", it) },
                ),
                fireworkOutput = FireworkBoomVoice(
                    open = { SynthTrack(channels = 2) },
                    failed = { Log.w("AudioEngine", "The fireworks' sound stopped", it) },
                ),
                initialSfxSettings = preferences.loadSfxSettings(),
                saveSfxSettings = preferences::saveSfxSettings,
                sfxOutput = AndroidSoundPoolSfxOutput(
                    context = app,
                    failed = { cue, error -> Log.w("AudioEngine", "Could not load SFX ${cue.fileName}", error) },
                ),
                noisySource = { became -> HeadphonesOff(app, became) },
                focusSource = { changed -> SystemMusicFocus(app, changed) },
            )
            engineRef = engine
            engine.bindCabAnnouncer(
                player = cabPlayer,
                rampScheduler = rampScheduler,
            )
            // Load optional station-name manifests off the main thread when present in APK/PAD packs;
            // the 87 bundled common PA phrases work immediately via CabAnnouncerManifestLibrary.EMPTY.
            Thread(
                {
                    val loaded = loadOptionalCabStationLibrary(app, managedBasemapRoot, externalPackRoots)
                    if (loaded.loadedRegions.isNotEmpty()) {
                        engine.updateCabManifestLibrary(loaded)
                    }
                },
                "CabAnnouncerManifest",
            ).apply { isDaemon = true }.start()
            return engine
        }

        private fun resolveOptionalPackedStationBinary(
            managedBasemapRoot: File,
            externalPackRoots: () -> Map<String, File>,
            binaryAssetPath: String,
        ): File? {
            if (!CabAnnouncerManifest.isSafeRelativePath(binaryAssetPath)) return null
            val parts = binaryAssetPath.split('/')
            val fileName = parts.lastOrNull() ?: return null
            val folder = parts.dropLast(1).lastOrNull() ?: return null
            val external = runCatching { externalPackRoots() }.getOrElse { emptyMap() }
            return RegionalBasemapPackLocator
                .candidates(BasemapPackFolder(folder), fileName, managedBasemapRoot, external)
                .firstOrNull { it.isFile }
        }

        private fun loadOptionalCabStationLibrary(
            app: Context,
            managedBasemapRoot: File,
            externalPackRoots: () -> Map<String, File>,
        ): CabAnnouncerManifestLibrary {
            val manifests = LinkedHashMap<Region, CabAnnouncerManifest.StationManifest>()
            // 1. Optional Taiwan station-name manifest if bundled in APK/install-time pack.
            val twAssetPath = "${CabAnnouncerManifest.STATION_RESOURCE_ROOT}/${CabAnnouncerManifest.TAIWAN_SUBDIRECTORY}/${CabAnnouncerManifest.TAIWAN_MANIFEST_FILE_NAME}"
            runCatching { app.assets.open(twAssetPath).use { it.readBytes() } }
                .getOrNull()
                ?.let(CabAnnouncerManifest::parseManifestOrNull)
                ?.let { manifests[Region.TAIWAN] = it }
            // 2. Optional overseas station-name indices in managed or PAD regional packs.
            val external = runCatching { externalPackRoots() }.getOrElse { emptyMap() }
            for (region in listOf(Region.KYUSHU, Region.KANSAI, Region.HONG_KONG, Region.ROVANIEMI)) {
                val spec = CabAnnouncerManifest.specFor(region)
                val indexFile = RegionalBasemapPackLocator
                    .candidates(BasemapPackFolder(spec.packFolder), spec.manifestFileName, managedBasemapRoot, external)
                    .firstOrNull { it.isFile }
                    ?: continue
                val binFile = RegionalBasemapPackLocator
                    .candidates(BasemapPackFolder(spec.packFolder), CabAnnouncerManifest.OVERSEAS_BINARY_FILE_NAME, managedBasemapRoot, external)
                    .firstOrNull { it.isFile }
                    ?: continue
                if (binFile.length() <= 0L) continue
                runCatching { indexFile.readBytes() }
                    .getOrNull()
                    ?.let(CabAnnouncerManifest::parseManifestOrNull)
                    ?.let { manifests[region] = it }
            }
            return if (manifests.isEmpty()) {
                CabAnnouncerManifestLibrary.EMPTY
            } else {
                CabAnnouncerManifestLibrary.fromManifests(manifests)
            }
        }
    }
}

/** The activity's music, for the settings; `null` in previews. */
val LocalAudioEngine = staticCompositionLocalOf<AudioEngine?> { null }

private val musicAttributes: AudioAttributes get() = gameAttributes(AudioAttributes.CONTENT_TYPE_MUSIC)

private fun gameAttributes(content: Int): AudioAttributes = AudioAttributes.Builder()
    .setUsage(AudioAttributes.USAGE_GAME)
    .setContentType(content)
    .build()

private class SystemMusicFocus(context: Context, changed: (Int) -> Unit) : MusicFocusSource {
    private val manager = context.getSystemService(AudioManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private val listener = AudioManager.OnAudioFocusChangeListener { changed(it) }
    private val music = request(AudioManager.AUDIOFOCUS_GAIN, AudioAttributes.CONTENT_TYPE_MUSIC)
    private val effects = request(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK, AudioAttributes.CONTENT_TYPE_SONIFICATION)
    private var asked: AudioFocusRequest? = null

    private fun request(gain: Int, content: Int): AudioFocusRequest = AudioFocusRequest.Builder(gain)
        .setAudioAttributes(gameAttributes(content))
        // During a call the system gives the sound once the call is over.
        .setAcceptsDelayedFocusGain(true)
        .setOnAudioFocusChangeListener(listener, handler)
        .build()

    override fun request(use: FocusUse): MusicFocus {
        val next = if (use == FocusUse.MUSIC) music else effects
        asked = next
        return when (runCatching { manager?.requestAudioFocus(next) }.getOrNull()) {
            AudioManager.AUDIOFOCUS_REQUEST_GRANTED -> MusicFocus.HELD
            AudioManager.AUDIOFOCUS_REQUEST_DELAYED -> MusicFocus.WAITING
            else -> MusicFocus.LOST
        }
    }

    override fun abandon() {
        asked?.let { manager?.abandonAudioFocusRequest(it) }
        asked = null
    }
}

/** Tells [became] on the main thread, until closed, when the sound is about to go from the headphones to the speaker. */
private class HeadphonesOff(private val context: Context, private val became: () -> Unit) : BroadcastReceiver(), AutoCloseable {
    init {
        context.registerReceiver(this, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) became()
    }

    override fun close() = context.unregisterReceiver(this)
}

/**
 * A 16-bit stereo WAV's samples round and round: the first sample follows the
 * last in the same read, so a loop has no gap.
 */
class LoopingWav(private val open: () -> InputStream) : AutoCloseable {
    private var input: InputStream? = null
    private var left = 0L
    var sampleRate = 0
        private set

    init {
        start()
    }

    /** Fills [buffer] to its end. */
    fun read(buffer: ByteArray) {
        var at = 0
        while (at < buffer.size) {
            if (left == 0L) start()
            val stream = input ?: throw IOException("The music stream is closed")
            val got = stream.read(buffer, at, minOf(left, (buffer.size - at).toLong()).toInt())
            if (got <= 0) throw EOFException("The music is shorter than it says")
            at += got
            left -= got
        }
    }

    override fun close() {
        input?.close()
        input = null
    }

    private fun start() {
        close()
        val stream = open()
        input = stream
        try {
            val header = ByteArray(HEADER_BYTES)
            DataInputStream(stream).readFully(header)
            fun text(at: Int) = String(header, at, 4, Charsets.US_ASCII)
            fun number(at: Int, bytes: Int) =
                (bytes - 1 downTo 0).fold(0L) { sum, byte -> sum shl 8 or (header[at + byte].toLong() and 0xFF) }
            // The build writes exactly this header (Android/audio/caf_to_wav.py).
            val plain = text(0) == "RIFF" && text(8) == "WAVE" && text(12) == "fmt " && text(36) == "data" &&
                number(20, 2) == 1L && number(22, 2) == 2L && number(34, 2) == 16L
            left = number(40, 4)
            sampleRate = number(24, 4).toInt()
            if (!plain || left <= 0 || left % FRAME_BYTES != 0L) throw IOException("The music is not 16-bit stereo WAV")
        } catch (error: Exception) {
            close()
            throw error
        }
    }

    companion object {
        const val HEADER_BYTES = 44
        const val FRAME_BYTES = 4
    }
}

/** Where the music goes: two channels, 16 bits. Only the music's own thread touches it. */
internal interface MusicSink : AutoCloseable {
    fun play()
    fun pause()
    fun setVolume(level: Float)

    /** Takes what there is room for of [size] bytes of [bytes] from [from], without waiting; less than 0 is an error. */
    fun write(bytes: ByteArray, from: Int, size: Int): Int
}

/** The device's own way out for [LoopingMusicTrack], which holds [bufferBytes]. */
private class MusicTrackSink(sampleRate: Int, bufferBytes: Int) : MusicSink {
    private val track = AudioTrack.Builder()
        .setAudioAttributes(musicAttributes)
        .setAudioFormat(
            AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                .build(),
        )
        .setBufferSizeInBytes(bufferBytes)
        .setTransferMode(AudioTrack.MODE_STREAM)
        .build()

    override fun play() = track.play()
    override fun pause() = track.pause()
    override fun setVolume(level: Float) {
        track.setVolume(level)
    }

    override fun write(bytes: ByteArray, from: Int, size: Int): Int =
        track.write(bytes, from, size, AudioTrack.WRITE_NON_BLOCKING)

    override fun close() = track.release()
}

/**
 * Plays [LoopingWav] on a thread of its own, the only one that touches the
 * [MusicSink], so neither the game's screen nor its closing waits for the
 * audio system. A sink that breaks is opened again as [AudioRebuild] says
 * (decision 2615), and the music goes on from where it was. With no music file
 * or no way to play it the game is silent, and the next [play] tries again.
 */
internal class LoopingMusicTrack(
    private val firstWaitMillis: Long = AudioRebuild.FIRST_WAIT_MILLIS,
    private val failed: (Exception) -> Unit = { Log.w("AudioEngine", "The music stopped", it) },
    private val openSink: (sampleRate: Int, bufferBytes: Int) -> MusicSink = ::MusicTrackSink,
    private val open: () -> InputStream,
) : MusicOutput {
    private val lock = ReentrantLock()
    private val told = lock.newCondition()
    // All four under [lock].
    private var playing = false
    private var released = false
    private var gain = 0f
    private var thread: Thread? = null

    override fun play() = tell {
        playing = true
        if (thread == null && !released) thread = Thread(::run, "GameMusic").apply { start() }
    }

    override fun pause() = tell { playing = false }

    override fun setGain(gain: Float) = tell { this.gain = gain }

    override fun release() = tell { released = true }

    private fun tell(change: () -> Unit) = lock.withLock {
        change()
        told.signalAll()
    }

    private fun run() {
        try {
            LoopingWav(open).use(::playOn)
        } catch (error: Exception) {
            failed(error)
        } finally {
            lock.withLock { thread = null }
        }
    }

    /** Opens the sink again each time it breaks, until [AudioRebuild] says it has been tried enough. */
    private fun playOn(music: LoopingWav) {
        val rebuild = AudioRebuild(firstWaitMillis)
        while (true) {
            try {
                return stream(music, rebuild)
            } catch (error: Exception) {
                val wait = rebuild.waitAfterFailure() ?: throw error
                val isOver = lock.withLock {
                    told.awaitWhile(wait) { !released }
                    released
                }
                if (isOver) return
            }
        }
    }

    private fun stream(music: LoopingWav, rebuild: AudioRebuild) {
        val bytesPerSecond = music.sampleRate * LoopingWav.FRAME_BYTES
        openSink(music.sampleRate, bytesPerSecond).use { track ->
            val buffer = ByteArray(bytesPerSecond / 4)
            var from = buffer.size
            var sounding = false
            while (true) {
                val level = lock.withLock {
                    while (!playing && !released) {
                        if (sounding) track.pause()
                        sounding = false
                        told.await()
                    }
                    if (released) return
                    gain
                }
                track.setVolume(level)
                if (!sounding) track.play()
                sounding = true
                if (from == buffer.size) {
                    music.read(buffer)
                    from = 0
                }
                val wrote = track.write(buffer, from, buffer.size - from)
                if (wrote < 0) throw IOException("AudioTrack.write answered $wrote")
                from += wrote
                rebuild.played(wrote.toDouble() / bytesPerSecond)
                // Full: a second is waiting to be heard. A pause or a new volume wakes it sooner.
                if (from < buffer.size) lock.withLock {
                    if (playing && !released && gain == level) told.await(REFILL_MILLIS, TimeUnit.MILLISECONDS)
                }
            }
        }
    }

    private companion object {
        const val REFILL_MILLIS = 200L
    }
}

/**
 * Decision 2027: a New Year shell that has just opened, for the ear.
 * [triggerTimeSec] is when it opened, by [clockSeconds]; [distanceMetres] how far
 * from the camera; [pan] the side it is on, -1 left to 1 right; [intensity] the
 * shell's own strength, 0 to 1, before the distance takes any off.
 */
class FireworkBoom internal constructor(
    internal val style: FireworkBoomStyle,
    val triggerTimeSec: Double,
    val distanceMetres: Double,
    val pan: Float,
    val intensity: Double = 1.0,
) {
    companion object {
        /** The one clock, never going back, that a shell is timed and its boom made by. */
        fun clockSeconds(): Double = System.nanoTime() / 1e9
    }
}

/** Plays the New Year fireworks' booms (decision 2027). No call waits, and none throws. */
interface FireworkBoomOutput {
    fun boom(boom: FireworkBoom)

    /** 0 to 1. At 0 nothing more is heard, not even what is on its way. */
    fun setGain(gain: Float)

    /** Forgets every boom, sounding or on its way. */
    fun silence()
    fun release()
}

/**
 * Decision 2027: [NewYearFireworkBoomSynth] played on a thread of its own, as
 * [TrainSoundVoice] plays the trains: it begins with the first boom, waits for
 * its sound to come, and ends a second after the last has died away, when
 * silenced, or when it cannot be played even after [AudioRebuild] has opened it
 * again ([failed] is then told, and the next silence lets it try again). [open] gives the device's own way out, which
 * takes left and right in turn; a test's in the tests.
 */
internal class FireworkBoomVoice(
    private val open: () -> TrainSoundSink,
    private val failed: (Exception) -> Unit = {},
    private val clockSeconds: () -> Double = FireworkBoom::clockSeconds,
    private val firstWaitMillis: Long = AudioRebuild.FIRST_WAIT_MILLIS,
) : FireworkBoomOutput {
    /** One thread's life. */
    private class Turn {
        var isOver = false
    }

    private val lock = ReentrantLock()
    private val ended = lock.newCondition()
    // All under [lock].
    private var turn: Turn? = null
    private var broken = false
    private var gain = 0f
    /** Told and not yet taken by the thread, which alone touches the synth. */
    private val told = ArrayDeque<FireworkBoom>()

    override fun boom(boom: FireworkBoom): Unit = lock.withLock {
        if (gain <= 0f || broken || told.size >= NewYearFireworkBoomSynth.MOST_WAITING) return
        told += boom
        if (turn != null) return
        val next = Turn()
        turn = next
        Thread({ run(next) }, THREAD_NAME).apply { isDaemon = true }.start()
    }

    override fun setGain(gain: Float) = lock.withLock {
        this.gain = if (gain.isFinite() && gain > 0f) gain.coerceAtMost(1f) else 0f
        if (this.gain == 0f) stop(isBroken = false)
    }

    override fun silence() = lock.withLock { stop(isBroken = false) }

    override fun release() = lock.withLock { stop(isBroken = true) }

    private fun stop(isBroken: Boolean) {
        told.clear()
        turn?.isOver = true
        turn = null
        broken = isBroken
        ended.signalAll()
    }

    private fun run(mine: Turn) {
        val rebuild = AudioRebuild(firstWaitMillis)
        try {
            while (true) {
                try {
                    open().use { stream(mine, it, rebuild) }
                    return
                } catch (error: Exception) {
                    val wait = rebuild.waitAfterFailure()
                    val isMine = lock.withLock {
                        if (wait != null) ended.awaitWhile(wait) { !mine.isOver }
                        (turn === mine).also { if (it && wait == null) stop(isBroken = true) }
                    }
                    if (!isMine) return
                    if (wait == null) {
                        failed(error)
                        return
                    }
                }
            }
        } finally {
            lock.withLock { if (turn === mine) turn = null }
        }
    }

    private fun stream(mine: Turn, sink: TrainSoundSink, rebuild: AudioRebuild) {
        val synth = NewYearFireworkBoomSynth(sink.sampleRate)
        val heard = FloatArray(2 * (sink.sampleRate / TrainSoundVoice.CHUNKS_PER_SECOND))
        val samples = ShortArray(heard.size)
        var silentChunks = 0
        while (true) {
            lock.withLock {
                if (mine.isOver) return
                synth.volume = gain.toDouble()
                while (told.isNotEmpty()) {
                    val boom = told.removeFirst()
                    synth.enqueueCue(boom.triggerTimeSec, boom.distanceMetres, boom.pan.toDouble(), boom.intensity, boom.style)
                }
                silentChunks = if (synth.isSilent) silentChunks + 1 else 0
                if (silentChunks > TrainSoundVoice.CHUNKS_PER_SECOND) {
                    // Given up under the lock, so that the next boom starts another.
                    turn = null
                    return
                }
            }
            synth.render(heard, clockSeconds())
            for (index in samples.indices) {
                val sample = heard[index]
                val clamped = if (sample.isFinite()) sample.coerceIn(-1f, 1f) else 0f
                samples[index] = (clamped * Short.MAX_VALUE).toInt().toShort()
            }
            sink.write(samples)
            rebuild.played(1.0 / TrainSoundVoice.CHUNKS_PER_SECOND)
        }
    }

    companion object {
        const val THREAD_NAME = "FireworkSound"
    }
}

/**
 * Decision 1972: the device's own way out for [TrainSoundVoice] (one channel) and
 * [FireworkBoomVoice] (two), made, written and closed on the voice's thread.
 */
private class SynthTrack(channels: Int) : TrainSoundSink {
    private val track: AudioTrack

    override val sampleRate: Int

    init {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        val native = AudioTrack.getNativeOutputSampleRate(AudioManager.STREAM_MUSIC)
        // More than the ear hears would only be worked out for nothing.
        sampleRate = if (native in 22_050..48_000) native else 48_000
        val mask = if (channels == 2) AudioFormat.CHANNEL_OUT_STEREO else AudioFormat.CHANNEL_OUT_MONO
        val least = AudioTrack.getMinBufferSize(sampleRate, mask, AudioFormat.ENCODING_PCM_16BIT)
        val bytes = maxOf(least, sampleRate * 2 * channels / 1_000 * BUFFER_MILLIS)
        track = AudioTrack.Builder()
            .setAudioAttributes(gameAttributes(AudioAttributes.CONTENT_TYPE_SONIFICATION))
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(mask)
                    .build(),
            )
            .setBufferSizeInBytes(bytes)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        try {
            track.play()
        } catch (error: RuntimeException) {
            track.release()
            throw error
        }
    }

    override fun write(samples: ShortArray) {
        val wrote = track.write(samples, 0, samples.size)
        if (wrote < 0) throw IOException("AudioTrack.write answered $wrote")
    }

    override fun close() {
        // What still waits in the buffer is thrown away, not played out.
        try {
            track.pause()
            track.flush()
        } finally {
            track.release()
        }
    }

    private companion object {
        const val BUFFER_MILLIS = 80
    }
}

/**
 * Decision 2478: plays short bundled WAV sound effects through [SoundPool]
 * (`AudioAttributes.USAGE_GAME`). Assets are preloaded asynchronously off the
 * main thread with per-cue fault isolation, readiness gating via
 * [SoundPool.OnLoadCompleteListener], and idempotent [release].
 */
private class AndroidSoundPoolSfxOutput(
    context: Context,
    private val failed: (GameSfxCue, Exception) -> Unit = { _, _ -> },
) : SfxOutput {
    private val appContext = context.applicationContext
    private val lock = ReentrantLock()
    private val soundIds = EnumMap<GameSfxCue, Int>(GameSfxCue::class.java)
    private val loadedIds = HashSet<Int>()
    private val activeStreams = ArrayDeque<Int>()
    private var released = false
    private val pool: SoundPool = SoundPool.Builder()
        .setMaxStreams(SfxCueRouter.MAX_GLOBAL_CONCURRENT)
        .setAudioAttributes(gameAttributes(AudioAttributes.CONTENT_TYPE_SONIFICATION))
        .build()

    init {
        pool.setOnLoadCompleteListener { _, sampleId, status ->
            if (status != 0) return@setOnLoadCompleteListener
            lock.withLock {
                if (!released) loadedIds.add(sampleId)
            }
        }
        Thread(::preloadAll, THREAD_NAME).apply { isDaemon = true }.start()
    }

    private fun preloadAll() {
        val assets = appContext.assets
        for (cue in GameSfxCue.entries) {
            if (lock.withLock { released }) return
            try {
                val id = loadCueAsset(assets, cue)
                if (id > 0) {
                    lock.withLock {
                        if (!released) soundIds[cue] = id
                    }
                }
            } catch (error: Exception) {
                if (!lock.withLock { released }) failed(cue, error)
            }
        }
    }

    private fun loadCueAsset(assets: android.content.res.AssetManager, cue: GameSfxCue): Int {
        return try {
            assets.openFd(cue.assetPath).use { afd -> pool.load(afd, 1) }
        } catch (_: IOException) {
            // Fallback when a build variant deflates WAV assets in the APK.
            val cacheDir = File(appContext.cacheDir, CACHE_FOLDER).apply { mkdirs() }
            val cached = File(cacheDir, cue.fileName)
            assets.open(cue.assetPath).use { input ->
                cached.outputStream().use { output -> input.copyTo(output) }
            }
            pool.load(cached.path, 1)
        }
    }

    override fun play(cue: GameSfxCue, gain: Float) {
        val level = SfxCueRouter.clampGain(gain)
        if (level <= 0f) return
        val soundId = lock.withLock {
            if (released) return
            val id = soundIds[cue] ?: return
            if (id !in loadedIds) return
            id
        }
        val streamId = try {
            pool.play(soundId, level, level, cue.priority, 0, 1f)
        } catch (_: RuntimeException) {
            0
        }
        if (streamId != 0) {
            var stopAfterUnlock = false
            lock.withLock {
                if (released) {
                    stopAfterUnlock = true
                } else {
                    if (activeStreams.size >= MAX_TRACKED_STREAMS) activeStreams.removeFirst()
                    activeStreams.addLast(streamId)
                }
            }
            if (stopAfterUnlock) {
                try {
                    pool.stop(streamId)
                } catch (_: RuntimeException) {
                    // Already released; nothing left to stop.
                }
            }
        }
    }

    override fun stopAll() {
        val streams = lock.withLock {
            if (released) return
            val snapshot = activeStreams.toList()
            activeStreams.clear()
            snapshot
        }
        for (streamId in streams) {
            try {
                pool.stop(streamId)
            } catch (_: RuntimeException) {
                // Stream already ended or pool released.
            }
        }
        try {
            pool.autoPause()
        } catch (_: RuntimeException) {
            // Pool already released.
        }
    }

    override fun release() {
        val shouldRelease = lock.withLock {
            if (released) {
                false
            } else {
                released = true
                soundIds.clear()
                loadedIds.clear()
                activeStreams.clear()
                true
            }
        }
        if (shouldRelease) {
            try {
                pool.release()
            } catch (_: RuntimeException) {
                // Pool already torn down by the audio service.
            }
        }
    }

    private companion object {
        const val THREAD_NAME = "GameSfxLoad"
        const val CACHE_FOLDER = "game_sfx"
        const val MAX_TRACKED_STREAMS = 16
    }
}
