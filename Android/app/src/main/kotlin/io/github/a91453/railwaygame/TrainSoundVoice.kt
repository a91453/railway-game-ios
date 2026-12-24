package io.github.a91453.railwaygame

import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/** Plays the followed train's own sounds (decision 1972). No call waits, and none throws. */
interface TrainSoundOutput {
    /** Sounds like [mix] from now on, gliding there. */
    fun play(mix: SpeedAcousticMix)
    fun strikeBlast(blast: PassingBlast)
    fun strikePortal(strength: Double)

    /** Decision 1984: the train runs over a turnout. */
    fun strikeGap()

    /** Nothing more is heard, not even what was about to be. */
    fun silence()
    fun release()
}

/** Where the samples go: one channel, 16 bits. Only the voice's own thread touches it. */
interface TrainSoundSink : AutoCloseable {
    val sampleRate: Int

    /** Waits until there is room for [samples]. */
    fun write(samples: ShortArray)
}

/**
 * Decision 1972: [SpeedAcousticSynth] played on a thread of its own, which lives
 * only while there is something to hear: it ends when silenced, a second after
 * the sound has faded out, or when it cannot be played ([failed] is then told,
 * and only the next silence lets it try again). Plain Kotlin: [open] gives the
 * device's own way out, a test's in the tests.
 */
class TrainSoundVoice(
    private val open: () -> TrainSoundSink,
    private val failed: (Exception) -> Unit = {},
    private val nanoTime: () -> Long = System::nanoTime,
) : TrainSoundOutput {
    /** One thread's life; what it is asked for is read and written under [lock]. */
    private class Turn(var mix: SpeedAcousticMix, var askedAt: Long) {
        var isOver = false
        var blast: PassingBlast? = null
        var portal = 0.0
        var gap = false
    }

    private val lock = ReentrantLock()
    // Both under [lock].
    private var turn: Turn? = null
    private var broken = false

    override fun play(mix: SpeedAcousticMix) = lock.withLock {
        val now = nanoTime()
        val current = turn
        if (current != null) {
            current.mix = mix
            current.askedAt = now
        } else if (mix.volume > 0 && !broken) {
            val next = Turn(mix, now)
            turn = next
            Thread({ run(next) }, THREAD_NAME).apply { isDaemon = true }.start()
        }
    }

    override fun strikeBlast(blast: PassingBlast) = lock.withLock { turn?.blast = blast }

    override fun strikePortal(strength: Double) = lock.withLock { turn?.portal = strength }

    override fun strikeGap() = lock.withLock { turn?.gap = true }

    override fun silence() = lock.withLock {
        turn?.isOver = true
        turn = null
        broken = false
    }

    override fun release() = lock.withLock {
        turn?.isOver = true
        turn = null
        broken = true
    }

    private fun run(mine: Turn) {
        try {
            open().use { stream(mine, it) }
        } catch (error: Exception) {
            val isMine = lock.withLock { (turn === mine).also { if (it) broken = true } }
            if (isMine) failed(error)
        } finally {
            lock.withLock { if (turn === mine) turn = null }
        }
    }

    private fun stream(mine: Turn, sink: TrainSoundSink) {
        val synth = SpeedAcousticSynth(sink.sampleRate)
        val heard = FloatArray(sink.sampleRate / CHUNKS_PER_SECOND)
        val samples = ShortArray(heard.size)
        var silentChunks = 0
        while (true) {
            lock.withLock {
                if (mine.isOver) return
                // The game stopped telling (it hangs, or its frames stopped): the train is not left sounding.
                val isStale = nanoTime() - mine.askedAt > STALE_NANOS
                synth.mix = if (isStale) mine.mix.copy(volume = 0.0) else mine.mix
                mine.blast?.let(synth::strikeBlast)
                synth.strikePortal(mine.portal)
                if (mine.gap) synth.strikeGap()
                mine.blast = null
                mine.portal = 0.0
                mine.gap = false
                silentChunks = if (synth.isSilent) silentChunks + 1 else 0
                if (silentChunks > CHUNKS_PER_SECOND) {
                    // Given up under the lock, so that the next play starts another.
                    turn = null
                    return
                }
            }
            synth.render(heard)
            for (index in samples.indices) samples[index] = (heard[index] * Short.MAX_VALUE).toInt().toShort()
            sink.write(samples)
        }
    }

    companion object {
        const val THREAD_NAME = "TrainSound"

        /** A hundredth of a second is written at a time, so a silence is heard that soon. */
        const val CHUNKS_PER_SECOND = 100
        private const val STALE_NANOS = 2_000_000_000L
    }
}
