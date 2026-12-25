package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/** Decision 2017: the far boom of the New Year fireworks, listened to sample by sample. */
class NewYearFireworkBoomSynthTest {
    private val rate = NewYearFireworkBoomSynth.SAMPLE_RATE
    private val wild = listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.MAX_VALUE, -Double.MAX_VALUE, -1.0, 0.0, 1e300)

    /** [seconds] from [from] on, as the audio thread asks for them: a hundredth of a second at a time. */
    private fun NewYearFireworkBoomSynth.listen(from: Double, seconds: Double, chunk: Int = rate / 100): FloatArray {
        val frames = (seconds * rate).toInt()
        val heard = FloatArray(2 * frames)
        var at = 0
        while (at < frames) {
            val count = minOf(chunk, frames - at)
            val buffer = FloatArray(2 * count)
            render(buffer, from + at.toDouble() / rate)
            buffer.copyInto(heard, 2 * at)
            at += count
        }
        return heard
    }

    private fun boom(
        distance: Double, pan: Double = 0.0, intensity: Double = 1.0, style: FireworkBoomStyle = FireworkBoomStyle.PEONY, seconds: Double = 6.0,
    ): FloatArray {
        val synth = NewYearFireworkBoomSynth()
        val opened = 100.0
        assertTrue(synth.enqueueCue(opened, distance, pan, intensity, style))
        // From just before it is heard.
        return synth.listen(NewYearFireworkBoomSynth.arrivalSeconds(opened, distance) - 0.01, seconds)
    }

    private fun channel(samples: FloatArray, side: Int) = FloatArray(samples.size / 2) { samples[2 * it + side] }
    private fun peak(samples: FloatArray) = samples.maxOf { abs(it) }
    private fun loudness(samples: FloatArray) = sqrt(samples.sumOf { it.toDouble() * it } / samples.size)

    /** The loudest [seconds] of it. */
    private fun loudest(samples: FloatArray, seconds: Double = 0.4): Double {
        val window = (seconds * rate).toInt() * 2
        return (0..samples.size - window step window / 4).maxOf { loudness(samples.copyOfRange(it, it + window)) }
    }

    /** The energy of [samples] at each whole multiple of [step] Hz, by a Fourier transform. */
    private fun spectrum(samples: FloatArray): Pair<Double, DoubleArray> {
        var size = 1
        while (size < samples.size) size *= 2
        val re = DoubleArray(size) { if (it < samples.size) samples[it].toDouble() else 0.0 }
        val im = DoubleArray(size)
        var to = 0
        for (index in 1 until size) {
            var bit = size shr 1
            while (to and bit != 0) {
                to = to xor bit
                bit = bit shr 1
            }
            to = to or bit
            if (index < to) re[index] = re[to].also { re[to] = re[index] }
        }
        var length = 2
        while (length <= size) {
            for (k in 0 until length / 2) {
                val c = cos(-2 * PI * k / length)
                val s = sin(-2 * PI * k / length)
                for (start in k until size step length) {
                    val other = start + length / 2
                    val x = re[other] * c - im[other] * s
                    val y = re[other] * s + im[other] * c
                    re[other] = re[start] - x
                    im[other] = im[start] - y
                    re[start] += x
                    im[start] += y
                }
            }
            length *= 2
        }
        return rate.toDouble() / size to DoubleArray(size / 2) { re[it] * re[it] + im[it] * im[it] }
    }

    /** How much of its energy lies from [from] to [to] Hz. */
    private fun share(spectrum: Pair<Double, DoubleArray>, from: Double, to: Double): Double {
        val (step, energy) = spectrum
        return energy.filterIndexed { index, _ -> index * step in from..to }.sum() / energy.sum()
    }

    // region The distance

    @Test
    fun theFartherOff_theSofter_andNothingFromSixKilometres() {
        val gains = (0..6_000 step 50).map { NewYearFireworkBoomSynth.distanceGain(it.toDouble()) }
        assertEquals(1.0, gains.first(), 0.0)
        assertEquals(0.5, NewYearFireworkBoomSynth.distanceGain(1_200.0), 1e-9)
        assertTrue(gains.zipWithNext().all { (near, far) -> near > far })
        assertEquals(0.0, gains.last(), 0.0)
        for (metres in listOf(6_000.0, 6_000.1, 50_000.0, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertEquals(0.0, NewYearFireworkBoomSynth.distanceGain(metres), 0.0)
        }

        val heard = listOf(100.0, 800.0, 2_000.0, 4_000.0, 5_500.0).map { loudest(boom(it)) }
        assertTrue("$heard", heard.zipWithNext().all { (near, far) -> far < near * 0.8 })
        assertTrue("$heard", heard.last() > 0)

        val synth = NewYearFireworkBoomSynth()
        assertFalse(synth.enqueueCue(0.0, 6_000.0, 0.0, 1.0))
        assertFalse(synth.enqueueCue(0.0, 6_001.0, 0.0, 1.0))
        assertEquals(0, synth.waiting)
        assertTrue(synth.listen(16.0, 4.0).all { it == 0f })
    }

    @Test
    fun theFartherOff_theDullerAndSlower() {
        val near = boom(100.0)
        val far = boom(4_500.0)
        fun risen(samples: FloatArray): Int {
            val threshold = 0.5f * peak(samples)
            return samples.indexOfFirst { abs(it) > threshold }
        }
        val nearRise = risen(near)
        val farRise = risen(far)
        assertTrue("$nearRise then $farRise", farRise > nearRise)
        fun bright(samples: FloatArray) = share(spectrum(channel(samples, 0)), 200.0, 20_000.0)
        val nearBright = bright(near)
        val farBright = bright(far)
        assertTrue("$nearBright then $farBright", farBright < nearBright)
        val cuts = (0..6_000 step 500).map { NewYearFireworkBoomSynth.airHz(it.toDouble()) }
        assertTrue(cuts.zipWithNext().all { (a, b) -> a > b })
    }

    @Test
    fun aStrongerShellIsLouder() {
        val heard = listOf(0.25, 0.5, 1.0).map { loudest(boom(1_000.0, intensity = it)) }
        assertEquals(heard[2] / 2, heard[1], heard[2] * 0.01)
        assertEquals(heard[2] / 4, heard[0], heard[2] * 0.01)
    }

    // endregion
    // region Light first, then the sound

    @Test
    fun aBoomIsHeardOnceItsSoundHasCome_atThreeHundredAndFortyThreeMetresASecond() {
        assertEquals(110.0, NewYearFireworkBoomSynth.arrivalSeconds(100.0, 3_430.0), 1e-9)
        for ((distance, chunk) in listOf(343.0 to 441, 1_715.0 to 1_024, 3_000.0 to 97)) {
            val synth = NewYearFireworkBoomSynth()
            assertTrue(synth.enqueueCue(50.0, distance, 0.0, 1.0))
            val heard = synth.listen(50.0, distance / 343 + 1, chunk)
            val first = heard.indexOfFirst { it != 0f } / 2 / rate.toDouble()
            assertTrue("$distance m: heard after $first s", first >= distance / 343 && first < distance / 343 + 0.002)
            assertEquals(0, synth.waiting)
        }
    }

    @Test
    fun boomsAreHeardInTheOrderTheyArrive_notTheOrderTheyOpen() {
        val synth = NewYearFireworkBoomSynth()
        assertTrue(synth.enqueueCue(10.0, 3_430.0, -1.0, 1.0))
        assertTrue(synth.enqueueCue(12.0, 343.0, 1.0, 1.0))
        assertTrue(synth.enqueueCue(11.0, 1_715.0, 0.0, 1.0))
        assertEquals(3, synth.waiting)
        val waiting = listOf(12.99 to 3, 13.01 to 2, 15.99 to 2, 16.01 to 1, 19.99 to 1, 20.01 to 0)
        for ((now, left) in waiting) {
            synth.render(FloatArray(2), now)
            assertEquals("at $now s", left, synth.waiting)
        }
    }

    @Test
    fun oneJustMissedIsHeardAtOnce_oneLongPastIsNot() {
        val late = NewYearFireworkBoomSynth()
        assertTrue(late.enqueueCue(9.7, 0.0, 0.0, 1.0))
        assertTrue(peak(late.listen(10.0, 0.2)) > 0.05f)
        val past = NewYearFireworkBoomSynth()
        assertTrue(past.enqueueCue(9.0, 0.0, 0.0, 1.0))
        assertTrue(past.listen(10.0, 0.2).all { it == 0f })
        assertTrue(past.isSilent)
    }

    @Test
    fun theQueueIsBounded_andTheLastToComeGivesWay() {
        val synth = NewYearFireworkBoomSynth()
        val most = NewYearFireworkBoomSynth.MOST_WAITING
        repeat(most) { assertTrue(synth.enqueueCue(100.0 + it, 100.0, 0.0, 1.0)) }
        assertFalse("later than all of them", synth.enqueueCue(500.0, 100.0, 0.0, 1.0))
        assertTrue("sooner than some", synth.enqueueCue(50.0, 100.0, 0.0, 1.0))
        assertEquals(most, synth.waiting)
        repeat(10_000) { synth.enqueueCue(20.0 + it % 7, 100.0, 0.0, 1.0) }
        assertEquals(most, synth.waiting)
        val heard = synth.listen(19.0, 9.0)
        assertTrue(peak(heard) > 0.1f && peak(heard) <= NewYearFireworkBoomSynth.CEILING)
        assertEquals(0, synth.waiting)
    }

    @Test
    fun aClockThatJumps_forgetsWhatWasOnItsWay() {
        fun waitingAfter(now: Double): Int {
            val synth = NewYearFireworkBoomSynth()
            synth.render(FloatArray(882), 100.0)
            assertTrue(synth.enqueueCue(100.0, 5_800.0, 0.0, 1.0))
            synth.render(FloatArray(882), now)
            return synth.waiting
        }
        assertEquals("the next chunk", 1, waitingAfter(100.01))
        assertEquals("the same moment again", 1, waitingAfter(100.0))
        assertEquals("ten seconds on", 1, waitingAfter(110.0))
        assertEquals("more than ten seconds on", 0, waitingAfter(110.1))
        assertEquals("back", 0, waitingAfter(99.9))
        assertEquals("far back", 0, waitingAfter(-1e9))

        // And nothing of it is heard later.
        val synth = NewYearFireworkBoomSynth()
        synth.render(FloatArray(882), 100.0)
        assertTrue(synth.enqueueCue(100.0, 3_430.0, 0.0, 1.0))
        assertTrue(synth.listen(90.0, 25.0).all { it == 0f })
        // The queue goes on working by the new clock.
        assertTrue(synth.enqueueCue(115.0, 343.0, 0.0, 1.0))
        assertTrue(peak(synth.listen(115.0, 2.0)) > 0.05f)
    }

    // endregion
    // region Left and right

    @Test
    fun aBoomComesFromItsSide_equallyStrongWhereverItIs() {
        fun sides(pan: Double) = boom(500.0, pan).let { loudness(channel(it, 0)) to loudness(channel(it, 1)) }
        val (left, right) = sides(0.0)
        assertEquals(left, right, left * 1e-6)
        val (leftOfLeft, rightOfLeft) = sides(-1.0)
        val (leftOfRight, rightOfRight) = sides(1.0)
        assertTrue("$leftOfLeft, $rightOfLeft", leftOfLeft > 3 * rightOfLeft)
        assertEquals("a mirror", leftOfLeft, rightOfRight, left * 1e-6)
        assertEquals(rightOfLeft, leftOfRight, left * 1e-6)
        assertTrue("never in one ear alone", rightOfLeft > 0.05 * leftOfLeft)
        val shares = (-10..10).map { sides(it / 10.0) }
        assertTrue(shares.zipWithNext().all { (a, b) -> b.first < a.first && b.second > a.second })
        for ((l, r) in shares) assertEquals("equal power", 2 * left * left, l * l + r * r, left * left * 1e-3)
        // Out of range is the edge; no number is the middle.
        assertArrayEquals(boom(500.0, -1.0), boom(500.0, -7.0), 0f)
        assertArrayEquals(boom(500.0, 0.0), boom(500.0, Double.NaN), 0f)
    }

    // endregion
    // region Never too loud, never harsh

    @Test
    fun manyAtOnce_neverPassTheCeiling() {
        val synth = NewYearFireworkBoomSynth()
        repeat(NewYearFireworkBoomSynth.MOST_WAITING) {
            assertTrue(synth.enqueueCue(10.0, 0.0, -1.0, 1.0, FireworkBoomStyle.entries[it % 4]))
        }
        val heard = synth.listen(10.0, 8.0)
        assertTrue("${peak(heard)}", peak(heard) > 0.45f && peak(heard) <= 0.75f)
        assertTrue("it ends", synth.isSilent)
        assertTrue(synth.listen(18.0, 0.5).all { it == 0f })

        assertEquals(0.4f, NewYearFireworkBoomSynth.softLimit(0.4), 0f)
        val bent = (-300..300).map { NewYearFireworkBoomSynth.softLimit(it / 100.0) }
        assertTrue(bent.zipWithNext().all { (a, b) -> a <= b })
        for (value in wild) assertTrue(abs(NewYearFireworkBoomSynth.softLimit(value)) <= 0.75f)
    }

    /** The loudest 0.4 s of [samples]' left ear as an ear hears it: A-weighted (IEC 61672), which hardly hears the lowest notes. */
    private fun heardAs(samples: FloatArray): Double {
        val ear = channel(samples, 0)
        val window = (0.4 * rate).toInt()
        return (0..ear.size - window step window / 2).maxOf { from ->
            val (step, energy) = spectrum(ear.copyOfRange(from, from + window))
            val weighed = energy.withIndex().sumOf { (index, value) ->
                val f = index * step * index * step
                val a = 1.2589 * 12_194.0 * 12_194 * f * f /
                    ((f + 20.6 * 20.6) * sqrt((f + 107.7 * 107.7) * (f + 737.9 * 737.9)) * (f + 12_194.0 * 12_194))
                value * a * a
            }
            sqrt(2 * weighed / (2 * energy.size) / window)
        }
    }

    @Test
    fun aBoomStaysUnderTheTrain() {
        // The followed train at 90 km/h, as loud as the game plays it; its one channel goes to both ears.
        val train = SpeedAcousticSynth(rate)
        train.mix = SpeedAcousticMix.of(
            RunningAcoustics(90, TrainAcoustics(TrainAcousticClass.COMMUTER), TrackSection.GROUND, TrainDrive.POWERING, inCab = false),
            MusicState.TRAIN_GAIN.toDouble(),
        )
        train.render(FloatArray(2 * rate))
        val mono = FloatArray(4 * rate).also(train::render)
        val running = heardAs(FloatArray(2 * mono.size) { mono[it / 2] })
        for (style in FireworkBoomStyle.entries) {
            val near = boom(0.0, style = style, seconds = 3.0)
            val level = heardAs(near)
            assertTrue("$style: $level, the train $running", level < running / 2)
            assertTrue("$style", peak(near) < MusicState.TRAIN_GAIN / 2)
        }
    }

    @Test
    fun itsEnergyIsLow_withNoCrackle() {
        for (style in FireworkBoomStyle.entries) {
            assertTrue(style.fromHz in NewYearFireworkBoomSynth.LOW_BAND && style.toHz in NewYearFireworkBoomSynth.LOW_BAND)
            for (distance in listOf(50.0, 1_500.0, 5_000.0)) {
                val heard = spectrum(channel(boom(distance, style = style), 0))
                assertTrue("$style at $distance m", share(heard, 45.0, 140.0) > 0.97)
                assertTrue("$style at $distance m", share(heard, 300.0, 22_050.0) < 0.01)
                assertTrue("$style at $distance m", share(heard, 2_000.0, 22_050.0) < 0.0001)
            }
        }
    }

    @Test
    fun itNeverJumps_notEvenAsItBeginsOrEnds() {
        for (style in FireworkBoomStyle.entries) {
            val heard = channel(boom(0.0, style = style, seconds = 9.0), 0)
            val steepest = heard.toList().zipWithNext { a, b -> abs(b - a) }.max()
            assertTrue("$style: $steepest", steepest < 0.003f)
            assertEquals("it ends", 0f, heard.last(), 0f)
        }
    }

    @Test
    fun theStylesSoundTheirOwnWay() {
        fun blows(style: FireworkBoomStyle) = style.blows.toList().zipWithNext { a, b -> b - a }
        assertTrue(FireworkBoomStyle.entries.all { it.blows.first() == 0.0 && blows(it).all { gap -> gap > 0 } })
        /** How long it stays within a tenth of its loudest. */
        fun lasts(style: FireworkBoomStyle): Int {
            val heard = channel(boom(300.0, style = style), 0)
            val threshold = peak(heard) / 10
            return heard.indexOfLast { abs(it) > threshold }
        }
        val peony = lasts(FireworkBoomStyle.PEONY)
        assertTrue(lasts(FireworkBoomStyle.WILLOW) > peony)
        assertTrue(lasts(FireworkBoomStyle.TOWER_CASCADE) > peony)
        assertTrue(lasts(FireworkBoomStyle.RAPID) > peony)
        assertEquals(FireworkBoomStyle.entries.size, FireworkBoomStyle.entries.map { boom(300.0, style = it).contentHashCode() }.toSet().size)
    }

    // endregion
    // region Switched off, muted, and no numbers

    @Test
    fun switchedOffOrMuted_nothingSounds_andNothingIsCaughtUpLater() {
        val ways: List<Pair<String, (NewYearFireworkBoomSynth, Boolean) -> Unit>> = listOf(
            "the switch" to { synth, on -> synth.isEnabled = on },
            "the volume" to { synth, on -> synth.volume = if (on) 1.0 else 0.0 },
        )
        for ((name, turn) in ways) {
            val synth = NewYearFireworkBoomSynth()
            assertTrue(synth.enqueueCue(10.0, 0.0, 0.0, 1.0))
            assertTrue(synth.enqueueCue(10.0, 1_715.0, 0.0, 1.0))
            assertTrue(name, peak(synth.listen(10.0, 0.3)) > 0.05f)
            turn(synth, false)
            assertFalse(name, synth.enqueueCue(10.3, 100.0, 0.0, 1.0))
            assertTrue(name, synth.listen(10.3, 0.5).all { it == 0f })
            assertTrue(name, synth.isSilent)
            turn(synth, true)
            assertTrue(name, synth.listen(10.8, 6.0).all { it == 0f })
            assertTrue(name, synth.enqueueCue(16.8, 100.0, 0.0, 1.0))
            assertTrue(name, peak(synth.listen(16.8, 1.0)) > 0.05f)
        }
    }

    @Test
    fun theVolumeScalesIt_andGlidesToANewOne() {
        fun at(volume: Double) = NewYearFireworkBoomSynth().run {
            this.volume = volume
            enqueueCue(0.0, 0.0, 0.0, 1.0)
            loudest(listen(0.0, 2.0))
        }
        assertEquals(at(1.0) / 2, at(0.5), at(1.0) * 1e-3)

        val synth = NewYearFireworkBoomSynth()
        synth.enqueueCue(0.0, 0.0, 0.0, 1.0)
        val before = synth.listen(0.0, 0.1)
        synth.volume = 0.3
        val heard = channel(before + synth.listen(0.1, 0.1), 0)
        assertTrue(heard.toList().zipWithNext { a, b -> abs(b - a) }.max() < 0.003f)
        for (value in listOf(Double.NaN, Double.POSITIVE_INFINITY, -3.0)) {
            synth.volume = value
            assertEquals(0.0, synth.volume, 0.0)
        }
        synth.volume = 9.0
        assertEquals(1.0, synth.volume, 0.0)
    }

    @Test
    fun whateverGoesIn_everySampleIsFiniteAndWithinTheCeiling() {
        val synth = NewYearFireworkBoomSynth(-1)
        val buffer = FloatArray(882)
        fun check() = assertTrue(buffer.all { it.isFinite() && abs(it) <= NewYearFireworkBoomSynth.CEILING })
        for (time in wild) for (distance in wild) for (pan in wild) for (intensity in wild) {
            synth.enqueueCue(time, distance, pan, intensity)
            assertTrue(synth.waiting <= NewYearFireworkBoomSynth.MOST_WAITING)
        }
        for (now in wild + wild.reversed()) {
            synth.enqueueCue(now, 0.0, Double.NaN, 1.0)
            buffer.fill(Float.NaN)
            synth.render(buffer, now)
            check()
        }
        for (cue in listOf(Double.NaN, Double.POSITIVE_INFINITY)) {
            val fresh = NewYearFireworkBoomSynth()
            assertFalse(fresh.enqueueCue(cue, 100.0, 0.0, 1.0))
            assertFalse(fresh.enqueueCue(0.0, cue, 0.0, 1.0))
            assertFalse(fresh.enqueueCue(0.0, 100.0, 0.0, cue))
            assertFalse(fresh.enqueueCue(0.0, 100.0, 0.0, 0.0))
        }

        // Asked at no time, it is silent and forgets nothing.
        val kept = NewYearFireworkBoomSynth()
        assertTrue(kept.enqueueCue(0.0, 0.0, 0.0, 1.0))
        kept.render(buffer, Double.NaN)
        assertTrue(buffer.all { it == 0f })
        assertEquals(1, kept.waiting)
    }

    @Test
    fun onlyTheFramesAskedForAreWritten() {
        val synth = NewYearFireworkBoomSynth()
        val buffer = FloatArray(101) { 9f }
        synth.render(buffer, 0.0, frames = 20)
        assertTrue((0 until 40).all { buffer[it] == 0f } && (40 until 101).all { buffer[it] == 9f })
        synth.render(buffer, 0.0, frames = 5_000)
        assertTrue("an odd one is left over", (0 until 100).all { buffer[it] == 0f } && buffer[100] == 9f)
        synth.render(buffer, 0.0, frames = -3)
        synth.render(FloatArray(0), 0.0)
    }

    @Test
    fun theSameCues_giveTheSameSamples() {
        for (style in FireworkBoomStyle.entries) {
            assertArrayEquals(boom(900.0, 0.3, 0.8, style), boom(900.0, 0.3, 0.8, style), 0f)
        }
        // However the time is cut into chunks, too: within a sample's time.
        fun whole(chunk: Int) = NewYearFireworkBoomSynth().run {
            enqueueCue(0.0, 0.0, 0.0, 1.0)
            listen(0.0, 2.0, chunk)
        }
        assertArrayEquals(whole(441), whole(100), max(peak(whole(441)) * 1e-3f, 1e-5f))
    }

    // endregion
}
