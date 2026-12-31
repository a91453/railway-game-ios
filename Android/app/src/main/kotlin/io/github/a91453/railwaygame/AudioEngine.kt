// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.Context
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
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.EnumMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock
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
    val wantsToPlay: Boolean get() = inFront && settings.on && settings.volume > 0f

    val plays: Boolean get() = wantsToPlay && (focus == MusicFocus.HELD || focus == MusicFocus.DUCKED)

    /**
     * Decision 1972: how loudly the trains' sounds play with [sounds] set: 0 away
     * from the game, switched off, or while a call or another app has the sound.
     * They never ask for the sound themselves: with the game's music off, the
     * player's own goes on under them.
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

/** Asks the system for the sound, and gives it back. */
interface MusicFocusSource {
    fun request(): MusicFocus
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
    focusSource: ((Int) -> Unit) -> MusicFocusSource,
) {
    private val focus = focusSource { change -> update(state.focusChanged(change)) }
    private var state = MusicState(initial)
    private var released = false
    private val _settings = MutableStateFlow(initial)
    val settings: StateFlow<MusicSettings> = _settings.asStateFlow()

    private val _trainSounds = MutableStateFlow(initialTrainSounds)
    val trainSounds: StateFlow<MusicSettings> = _trainSounds.asStateFlow()

    private val _sfxSettings = MutableStateFlow(initialSfxSettings.withVolume(initialSfxSettings.volume))
    val sfxSettings: StateFlow<MusicSettings> = _sfxSettings.asStateFlow()
    private var running: RunningAcoustics? = null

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
        update(state.copy(inFront = false))
        released = true
        output.release()
        trainOutput?.release()
        fireworkOutput?.release()
        sfxOutput?.release()
        sfxRouter.reset()
    }

    private fun change(settings: MusicSettings) {
        if (released || settings == state.settings) return
        _settings.value = settings
        save(settings)
        update(state.copy(settings = settings))
    }

    private fun update(next: MusicState) {
        if (released) return
        state = when {
            next.wantsToPlay && next.focus == MusicFocus.NONE -> next.copy(focus = focus.request())
            !next.wantsToPlay && next.focus != MusicFocus.NONE -> {
                focus.abandon()
                next.copy(focus = MusicFocus.NONE)
            }
            else -> next
        }
        output.setGain(state.gain)
        if (state.plays) output.play() else output.pause()
        playSounds()
    }

    private fun changeTrainSounds(sounds: MusicSettings) {
        if (released || sounds == _trainSounds.value) return
        _trainSounds.value = sounds
        saveTrainSounds(sounds)
        playSounds()
    }

    private fun changeSfxSettings(settings: MusicSettings) {
        if (released || settings == _sfxSettings.value) return
        _sfxSettings.value = settings
        saveSfxSettings(settings)
        if (!settings.on || settings.volume <= 0f) {
            stopActiveSfx()
        }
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

        fun create(context: Context, preferences: AppPreferencesStore): AudioEngine {
            val app = context.applicationContext
            return AudioEngine(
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
                focusSource = { changed -> SystemMusicFocus(app, changed) },
            )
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
    private val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(musicAttributes)
        // During a call the system gives the sound once the call is over.
        .setAcceptsDelayedFocusGain(true)
        .setOnAudioFocusChangeListener({ changed(it) }, Handler(Looper.getMainLooper()))
        .build()

    override fun request(): MusicFocus = when (runCatching { manager?.requestAudioFocus(request) }.getOrNull()) {
        AudioManager.AUDIOFOCUS_REQUEST_GRANTED -> MusicFocus.HELD
        AudioManager.AUDIOFOCUS_REQUEST_DELAYED -> MusicFocus.WAITING
        else -> MusicFocus.LOST
    }

    override fun abandon() {
        manager?.abandonAudioFocusRequest(request)
    }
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

/**
 * Plays [LoopingWav] on a thread of its own, the only one that touches the
 * [AudioTrack], so neither the game's screen nor its closing waits for the
 * audio system. With no music file or no way to play it the game is silent,
 * and the next [play] tries again.
 */
private class LoopingMusicTrack(private val open: () -> InputStream) : MusicOutput {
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
            LoopingWav(open).use(::stream)
        } catch (error: Exception) {
            Log.w(TAG, "The music stopped", error)
        } finally {
            lock.withLock { thread = null }
        }
    }

    private fun stream(music: LoopingWav) {
        val bytesPerSecond = music.sampleRate * LoopingWav.FRAME_BYTES
        val track = track(music.sampleRate, bytesPerSecond)
        try {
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
                val wrote = track.write(buffer, from, buffer.size - from, AudioTrack.WRITE_NON_BLOCKING)
                if (wrote < 0) throw IOException("AudioTrack.write answered $wrote")
                from += wrote
                // Full: a second is waiting to be heard. A pause or a new volume wakes it sooner.
                if (from < buffer.size) lock.withLock {
                    if (playing && !released && gain == level) told.await(REFILL_MILLIS, TimeUnit.MILLISECONDS)
                }
            }
        } finally {
            track.release()
        }
    }

    private fun track(sampleRate: Int, bufferBytes: Int): AudioTrack = AudioTrack.Builder()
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

    private companion object {
        const val TAG = "AudioEngine"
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
 * silenced, or when it cannot be played ([failed] is then told, and only the
 * next silence lets it try again). [open] gives the device's own way out, which
 * takes left and right in turn; a test's in the tests.
 */
internal class FireworkBoomVoice(
    private val open: () -> TrainSoundSink,
    private val failed: (Exception) -> Unit = {},
    private val clockSeconds: () -> Double = FireworkBoom::clockSeconds,
) : FireworkBoomOutput {
    /** One thread's life. */
    private class Turn {
        var isOver = false
    }

    private val lock = ReentrantLock()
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
    }

    private fun run(mine: Turn) {
        try {
            open().use { stream(mine, it) }
        } catch (error: Exception) {
            val isMine = lock.withLock { (turn === mine).also { if (it) stop(isBroken = true) } }
            if (isMine) failed(error)
        } finally {
            lock.withLock { if (turn === mine) turn = null }
        }
    }

    private fun stream(mine: Turn, sink: TrainSoundSink) {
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
