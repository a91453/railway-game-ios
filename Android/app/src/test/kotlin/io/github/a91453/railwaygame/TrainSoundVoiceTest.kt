package io.github.a91453.railwaygame

import android.media.AudioTrack
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/** Decision 2615: a train's sound whose way out dies, as when the phone's audio service restarts. */
class TrainSoundVoiceTest {
    private class Sink(private val lasts: Int, private val written: AtomicInteger) : TrainSoundSink {
        override val sampleRate = 8_000
        private var writes = 0
        override fun write(samples: ShortArray) {
            if (writes >= lasts) throw IOException("AudioTrack.write answered ${AudioTrack.ERROR_DEAD_OBJECT}")
            writes += 1
            written.incrementAndGet()
            Thread.sleep(1)
        }
        override fun close() = Unit
    }

    private val loud = SpeedAcousticMix(speedKmh = 45.0, joints = RailJointKind.JOINTED_25M, volume = 1.0)
    private val opened = AtomicInteger()
    private val written = AtomicInteger()
    private val failures = AtomicInteger()

    private fun voice(firstWaitMillis: Long = 1, lasts: (Int) -> Int) = TrainSoundVoice(
        open = { Sink(lasts(opened.incrementAndGet()), written) },
        failed = { failures.incrementAndGet() },
        firstWaitMillis = firstWaitMillis,
    )

    private fun waitFor(what: String, isSo: () -> Boolean) {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!isSo()) {
            assertTrue(what, System.nanoTime() < until)
            Thread.sleep(2)
        }
    }

    @Test
    fun aDeadOutput_isOpenedAgain_andTheTrainGoesOn_withNoOneAskingAgain() {
        val voice = voice { if (it <= 3) 2 else Int.MAX_VALUE }
        voice.play(loud)
        waitFor("it sounds again") { opened.get() == 4 && written.get() > 50 }
        assertEquals(0, failures.get())
        voice.release()
    }

    @Test
    fun anOutputThatStaysDead_isOpenedThreeTimesMore_andNoOftener() {
        val voice = voice { 0 }
        voice.play(loud)
        waitFor("it gives up") { failures.get() == 1 }
        repeat(20) { voice.play(loud) }
        Thread.sleep(20)
        assertEquals(4, opened.get())
        voice.silence()
        voice.play(loud)
        waitFor("the next silence lets it try again") { failures.get() == 2 }
        voice.release()
    }

    @Test
    fun anOutputThatDiesNowAndThen_isAlwaysOpenedAgain() {
        // A second of sound, a hundred chunks, between one death and the next.
        val voice = voice { if (it <= 6) 101 else Int.MAX_VALUE }
        voice.play(loud)
        waitFor("it still sounds after six") {
            voice.play(loud)
            opened.get() == 7
        }
        assertEquals(0, failures.get())
        voice.release()
    }

    @Test
    fun silencedWhileItWaits_itIsNotOpenedAgain() {
        val voice = voice(firstWaitMillis = 60_000) { 0 }
        voice.play(loud)
        waitFor("it broke") { opened.get() == 1 }
        voice.silence()
        waitFor("its thread ends at once") {
            Thread.getAllStackTraces().keys.none { it.name == TrainSoundVoice.THREAD_NAME && it.isAlive }
        }
        assertEquals(1, opened.get())
        assertEquals(0, failures.get())
    }
}
