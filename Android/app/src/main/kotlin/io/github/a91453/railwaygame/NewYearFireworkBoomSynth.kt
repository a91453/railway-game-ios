package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tanh

/*
 * Decision 2017: the far, soft boom of the New Year fireworks, made sample by
 * sample: no sound file, nothing borrowed. A low note sinks from about 120 Hz to
 * 50, and the air rolls on after it; the farther off, the softer, duller and
 * slower it comes. The light is seen first: a boom waits until its sound has
 * come all the way.
 *
 * Plain Kotlin with no Android in it, so the JVM tests hear every sample. It
 * only makes them: nothing plays it yet.
 */

/** How a shell sounds as it opens. */
internal enum class FireworkBoomStyle(
    /** Where the note begins and where it sinks to, Hz: both within [NewYearFireworkBoomSynth.LOW_BAND]. */
    val fromHz: Double,
    val toHz: Double,
    /** How long the note and the air after it take to fall to about a third, seconds. */
    val noteFall: Double,
    val airFall: Double,
    /** How strong each of its blows is, and how much air there is to it. */
    val blow: Double,
    val air: Double,
    /** When each blow falls, seconds from the first. */
    vararg val blows: Double,
) {
    /** A great round ball: one deep thud. Rings sound the same. */
    PEONY(122.0, 52.0, 0.24, 0.50, 1.0, 1.0, 0.0),

    /** A willow: gentler and lower, and long in dying away. */
    WILLOW(98.0, 47.0, 0.32, 0.70, 0.75, 1.2, 0.0),

    /** Small shells one after another, not quite evenly. */
    RAPID(134.0, 66.0, 0.12, 0.35, 0.55, 0.8, 0.0, 0.17, 0.31, 0.52, 0.66),

    /** The jets of a tower's sides, floor by floor: a soft roll. */
    TOWER_CASCADE(108.0, 54.0, 0.16, 0.65, 0.35, 1.1, 0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7),
}

/**
 * Makes the booms' samples: 44.1 kHz, two channels in turn (left, right). It
 * allocates nothing once made and takes no lock: one thread owns it, as with
 * [SpeedAcousticSynth]. Every sample is finite and within [CEILING], whatever
 * goes in.
 *
 * [enqueueCue]'s times and [render]'s are seconds of one clock that never goes back.
 */
internal class NewYearFireworkBoomSynth(sampleRate: Int = SAMPLE_RATE) {
    private val rate = if (sampleRate >= 8_000) sampleRate.toDouble() else SAMPLE_RATE.toDouble()

    /** The player's "Festive Decorations" switch. Off, nothing sounds and nothing waits. */
    var isEnabled = true

    /** 0 to 1; 0 while muted or away from the game: as when switched off. */
    var volume = 1.0
        set(value) {
            field = SpeedAcousticEngine.unit(value)
        }

    private val isHeard: Boolean get() = isEnabled && volume > 0.0

    /** A boom on its way, or an empty place in the queue. */
    private class Cue {
        var arrival = 0.0
        var distance = 0.0
        var pan = 0.0
        var intensity = 0.0
        var style = FireworkBoomStyle.PEONY

        fun set(arrival: Double, distance: Double, pan: Double, intensity: Double, style: FireworkBoomStyle) {
            this.arrival = arrival
            this.distance = distance
            this.pan = pan
            this.intensity = intensity
            this.style = style
        }
    }

    /** A boom sounding. */
    private inner class Boom {
        var isSounding = false
            private set
        private var style = FireworkBoomStyle.PEONY
        private var wait = 0
        private var frame = 0
        private var nextBlow = 0
        private var left = 0.0
        private var right = 0.0

        // The note: what a blow gives, what is heard of it, and where its pitch is.
        private var struck = 0.0
        private var level = 0.0
        private var sink = 0.0
        private var phase = 0.0

        // The air after it: noise through two low-pass filters, less its deepest part.
        private var stirred = 0.0
        private var rush = 0.0
        private var low = 0.0
        private var lower = 0.0
        private var deep = 0.0
        private var seed = 1L

        private var rise = 0.0
        private var airRise = 0.0
        private var noteFade = 0.0
        private var airFade = 0.0
        private var airCut = 0.0

        fun start(cue: Cue, wait: Int, seed: Long) {
            isSounding = true
            style = cue.style
            this.wait = wait
            this.seed = seed
            frame = 0
            nextBlow = 0
            struck = 0.0; level = 0.0; sink = 0.0; phase = 0.0
            stirred = 0.0; rush = 0.0; low = 0.0; lower = 0.0; deep = 0.0
            val gain = LEVEL * cue.intensity * distanceGain(cue.distance)
            // Equal power, and never in one ear alone: it is far away.
            val angle = (1 + WIDTH * cue.pan) * PI / 4
            left = gain * cos(angle)
            right = gain * sin(angle)
            // The way through the air rounds the blow off and keeps the higher part of it.
            val far = cue.distance / RANGE_METRES
            rise = cut(1 / (2 * PI * (0.012 + 0.03 * far)))
            airRise = cut(1 / (2 * PI * (0.05 + 0.08 * far)))
            noteFade = exp(-1 / (style.noteFall * rate))
            airFade = exp(-1 / (style.airFall * (1 + 0.4 * far) * rate))
            airCut = cut(airHz(cue.distance))
        }

        fun stop() {
            isSounding = false
        }

        /** Adds its next [count] frames to [buffer]. */
        fun add(buffer: DoubleArray, count: Int) {
            for (index in 0 until count) {
                if (wait > 0) {
                    wait--
                    continue
                }
                if (nextBlow < style.blows.size && frame >= style.blows[nextBlow] * rate) {
                    struck = min(struck + style.blow, 1.0)
                    stirred = min(stirred + style.blow, 1.0)
                    sink = 1.0
                    nextBlow++
                }
                frame++
                level += rise * (struck - level)
                rush += airRise * (stirred - rush)
                struck *= noteFade
                stirred *= airFade
                sink *= sinkFade
                phase = (phase + (style.toHz + (style.fromHz - style.toHz) * sink) / rate) % 1.0

                low += airCut * (noise() - low)
                lower += airCut * (low - lower)
                deep += deepCut * (lower - deep)

                val sample = level * sin(2 * PI * phase) + AIR * style.air * rush * (lower - deep)
                buffer[2 * index] += left * sample
                buffer[2 * index + 1] += right * sample
                if (nextBlow == style.blows.size && level < FAINTEST && rush < FAINTEST && frame > rate / 4) {
                    isSounding = false
                    return
                }
            }
        }

        /** White noise, -1 to 1 (xorshift: the same every run). */
        private fun noise(): Double {
            seed = seed xor (seed shl 13)
            seed = seed xor (seed ushr 7)
            seed = seed xor (seed shl 17)
            return seed.toDouble() / Long.MAX_VALUE.toDouble()
        }
    }

    private val sinkFade = exp(-1 / (SINK_SECONDS * rate))
    private val deepCut = cut(DEEPEST_HZ)

    /** The first [waiting] of them are on their way, the soonest first. */
    private val queue = Array(MOST_WAITING) { Cue() }
    private val booms = Array(MOST_SOUNDING) { Boom() }
    private val mixed = DoubleArray(2 * STRIDE)
    private var lastSeconds = Double.NaN
    private var volumeNow = 0.0
    private var started = 0L

    /** How many booms are still on their way. */
    var waiting = 0
        private set

    /** Nothing sounds and nothing is on its way. */
    val isSilent: Boolean get() = waiting == 0 && booms.none { it.isSounding }

    /**
     * A shell opened at [triggerTimeSec], [distanceMetres] from the ear; it is
     * heard once its sound has come that far ([arrivalSeconds]). [pan]: -1 left
     * to 1 right. [intensity]: 0 to 1, the shell's own, before the distance.
     *
     * Gives whether it will be heard: not when out of range, without strength,
     * switched off or muted, nor for what is not a number. When the queue is
     * full, the one that would come last gives way.
     */
    fun enqueueCue(
        triggerTimeSec: Double,
        distanceMetres: Double,
        pan: Double,
        intensity: Double,
        style: FireworkBoomStyle = FireworkBoomStyle.PEONY,
    ): Boolean {
        val strength = SpeedAcousticEngine.unit(intensity)
        if (!isHeard || !triggerTimeSec.isFinite() || strength * distanceGain(distanceMetres) <= 0.0) return false
        val distance = distanceMetres.coerceAtLeast(0.0)
        val arrival = arrivalSeconds(triggerTimeSec, distance)
        if (waiting == MOST_WAITING) {
            if (arrival >= queue[waiting - 1].arrival) return false
            waiting--
        }
        val cue = queue[waiting]
        var at = waiting
        while (at > 0 && queue[at - 1].arrival > arrival) {
            queue[at] = queue[at - 1]
            at--
        }
        queue[at] = cue
        cue.set(arrival, distance, SpeedAcousticEngine.finite(pan).coerceIn(-1.0, 1.0), strength, style)
        waiting++
        return true
    }

    /** Forgets every boom, sounding or on its way. */
    fun clear() {
        waiting = 0
        for (boom in booms) boom.stop()
    }

    /**
     * Fills the first [frames] of [buffer], left and right in turn, with what is
     * heard from [nowSec] on. When the clock went back, or on by more than
     * [LONGEST_JUMP] seconds since the last call, what was on its way is
     * forgotten; what already sounds dies away.
     */
    fun render(buffer: FloatArray, nowSec: Double, frames: Int = buffer.size / 2) {
        val count = frames.coerceIn(0, buffer.size / 2)
        buffer.fill(0f, 0, 2 * count)
        if (!nowSec.isFinite()) return
        val passed = nowSec - lastSeconds
        if (passed < 0 || passed > LONGEST_JUMP) waiting = 0
        lastSeconds = nowSec
        if (!isHeard) {
            clear()
            volumeNow = 0.0
            return
        }
        // Nothing sounded that a new volume could make jump.
        if (booms.none { it.isSounding }) volumeNow = volume
        begin(nowSec, count)

        val from = volumeNow
        var start = 0
        while (start < count) {
            val stride = min(STRIDE, count - start)
            mixed.fill(0.0, 0, 2 * stride)
            for (boom in booms) if (boom.isSounding) boom.add(mixed, stride)
            for (index in 0 until stride) {
                val level = from + (volume - from) * (start + index + 1) / count
                buffer[2 * (start + index)] = softLimit(mixed[2 * index] * level)
                buffer[2 * (start + index) + 1] = softLimit(mixed[2 * index + 1] * level)
            }
            start += stride
        }
        if (count > 0) volumeNow = volume
    }

    /** Starts the booms that arrive within the next [count] frames, each on its own frame. */
    private fun begin(now: Double, count: Int) {
        var due = 0
        while (due < waiting) {
            val cue = queue[due]
            // Rounded up: never before its time.
            val wait = ceil((cue.arrival - now) * rate)
            if (wait >= count) break
            due++
            if (now - cue.arrival > LATEST) continue
            // With every voice sounding, one more would not be told apart; cutting one off would click.
            val boom = booms.firstOrNull { !it.isSounding } ?: continue
            started++
            boom.start(cue, wait.toInt().coerceAtLeast(0), SEED + started * SEED_STEP)
        }
        if (due == 0) return
        // The ones begun go behind the rest, to be used again.
        for (index in due until waiting) {
            val gone = queue[index - due]
            queue[index - due] = queue[index]
            queue[index] = gone
        }
        waiting -= due
    }

    /** A one-pole low-pass filter's step for a cut-off at [hz]. */
    private fun cut(hz: Double): Double = 1 - exp(-2 * PI * hz / rate)

    companion object {
        const val SAMPLE_RATE = 44_100

        /** Metres a second. */
        const val SPEED_OF_SOUND = 343.0

        /** Nothing is heard from farther off, metres: as far as the fireworks are seen. */
        const val RANGE_METRES = 6_000.0

        /** The loudest sample it ever gives. */
        const val CEILING = 0.75f

        /** Where the notes lie, Hz. */
        val LOW_BAND = 45.0..140.0

        /** The most booms on their way, and the most sounding at once. */
        const val MOST_WAITING = 32
        const val MOST_SOUNDING = 12

        /** Seconds the clock may go on between two calls before the booms on their way are forgotten. */
        const val LONGEST_JUMP = 10.0

        /** One that should have been heard longer ago than this, seconds, is left out. */
        const val LATEST = 0.5

        /** The booms' place in the game's mix: one, near and strong, stays under the trains ([MusicState.TRAIN_GAIN]). */
        private const val LEVEL = 0.16
        private const val LIMIT_KNEE = 0.45
        private const val WIDTH = 0.8
        private const val SINK_SECONDS = 0.09
        private const val AIR = 1.6
        private const val DEEPEST_HZ = 40.0
        private const val FAINTEST = 1e-3
        private const val STRIDE = 128
        private const val SEED = 0x2017_2D5E_ED0A_C057L
        private const val SEED_STEP = 0x1E37_79B9_7F4A_7C15L

        /** When a sound made at [triggerTimeSec] is heard [distanceMetres] off. */
        fun arrivalSeconds(triggerTimeSec: Double, distanceMetres: Double): Double =
            triggerTimeSec + distanceMetres / SPEED_OF_SOUND

        /** How much of a boom is left [metres] off: 1 close by, half at 1,200 m, none from [RANGE_METRES] on, and 0 for no number. */
        fun distanceGain(metres: Double): Double {
            if (!metres.isFinite() || metres >= RANGE_METRES) return 0.0
            val near = metres.coerceAtLeast(0.0)
            // The last quarter fades to nothing, so that none is cut off at the edge.
            val edge = min((RANGE_METRES - near) / (RANGE_METRES / 4), 1.0)
            return edge * edge * (3 - 2 * edge) / (1 + near / 1_200)
        }

        /** How high the air after the blow still sounds, Hz: the way takes the higher part first. */
        internal fun airHz(metres: Double): Double =
            90 + 130 * exp(-SpeedAcousticEngine.finite(metres).coerceIn(0.0, RANGE_METRES) / 2_000)

        /** [sample] held within [CEILING]: as it is up to [LIMIT_KNEE], then bent smoothly; 0 for what is not a number. */
        internal fun softLimit(sample: Double): Float {
            if (!sample.isFinite()) return 0f
            val size = abs(sample)
            if (size <= LIMIT_KNEE) return sample.toFloat()
            val room = CEILING - LIMIT_KNEE
            val bent = min(LIMIT_KNEE + room * tanh((size - LIMIT_KNEE) / room), CEILING.toDouble())
            return (if (sample < 0) -bent else bent).toFloat()
        }
    }
}
