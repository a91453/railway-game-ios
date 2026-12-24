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
import java.io.IOException
import java.io.InputStream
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
    fun trainGain(sounds: MusicSettings): Float {
        val isHeard = inFront && sounds.on && focus != MusicFocus.WAITING && focus != MusicFocus.LOST
        return if (isHeard) TRAIN_GAIN * sounds.volume * (if (focus == MusicFocus.DUCKED) DUCK_GAIN else 1f) else 0f
    }

    val gain: Float get() = MUSIC_GAIN * settings.volume * if (focus == MusicFocus.DUCKED) DUCK_GAIN else 1f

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
 */
class AudioEngine(
    initial: MusicSettings,
    private val save: (MusicSettings) -> Unit,
    private val output: MusicOutput,
    initialTrainSounds: MusicSettings = MusicSettings(),
    private val saveTrainSounds: (MusicSettings) -> Unit = {},
    private val trainOutput: TrainSoundOutput? = null,
    focusSource: ((Int) -> Unit) -> MusicFocusSource,
) {
    private val focus = focusSource { change -> update(state.focusChanged(change)) }
    private var state = MusicState(initial)
    private var released = false
    private val _settings = MutableStateFlow(initial)
    val settings: StateFlow<MusicSettings> = _settings.asStateFlow()

    private val _trainSounds = MutableStateFlow(initialTrainSounds)
    val trainSounds: StateFlow<MusicSettings> = _trainSounds.asStateFlow()
    private var running: RunningAcoustics? = null

    fun setTrainSoundsOn(on: Boolean) = changeTrainSounds(_trainSounds.value.copy(on = on))

    fun setTrainVolume(level: Float) = changeTrainSounds(_trainSounds.value.withVolume(level))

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
    }

    private fun change(settings: MusicSettings) {
        if (settings == state.settings) return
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
        playTrain()
    }

    private fun changeTrainSounds(sounds: MusicSettings) {
        if (released || sounds == _trainSounds.value) return
        _trainSounds.value = sounds
        saveTrainSounds(sounds)
        playTrain()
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
                    open = ::TrainSoundTrack,
                    failed = { Log.w("AudioEngine", "The train's sound stopped", it) },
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
            val got = input!!.read(buffer, at, minOf(left, (buffer.size - at).toLong()).toInt())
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

/** Decision 1972: the device's own way out for [TrainSoundVoice], made, written and closed on the voice's thread. */
private class TrainSoundTrack : TrainSoundSink {
    private val track: AudioTrack

    override val sampleRate: Int

    init {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        val native = AudioTrack.getNativeOutputSampleRate(AudioManager.STREAM_MUSIC)
        // More than the ear hears would only be worked out for nothing.
        sampleRate = if (native in 22_050..48_000) native else 48_000
        val least = AudioTrack.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val bytes = maxOf(least, sampleRate * 2 / 1_000 * BUFFER_MILLIS)
        track = AudioTrack.Builder()
            .setAudioAttributes(gameAttributes(AudioAttributes.CONTENT_TYPE_SONIFICATION))
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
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
