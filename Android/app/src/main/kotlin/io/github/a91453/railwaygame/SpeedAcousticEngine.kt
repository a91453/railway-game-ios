package io.github.a91453.railwaygame

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/*
 * Decision 1972: what makes 1x sound fast, as iOS's `SpeedAcousticEngine`
 * (decision 1968), its numbers kept: the 0.6 s blast of a passing train, the
 * beat of 25 m rails locked to the ground covered, the wind growing with the
 * square of the speed, how a tunnel or a steel bridge rings, and how each class
 * of train's inverter sings. Models and one synthesizer, no Android in it: the
 * JVM tests hear every sample. [TrainSoundVoice] plays it.
 *
 * Every output is finite and held to its range, whatever goes in.
 */

// region What runs, and on what

/** The five classes a train is heard as. */
enum class TrainAcousticClass {
    /** A Shinkansen or high-speed train: smooth and tense, then giving way to the wind. */
    HIGH_SPEED,

    /** A limited express, tilting ones too: a low, full glide. */
    LIMITED_EXPRESS,

    /** A commuter train, its inverter changing gear step by step; a metro, in one clean rise. */
    COMMUTER,

    /** A mountain railway, light rail or tram: one short rise at low speed. */
    MOUNTAIN_TRAM,

    /** A diesel, a steam train or a freight train: no inverter at all. */
    COMBUSTION,
}

/** How a train sounds: its class, and whether it is a city railway's, on welded rail and in echoing city tunnels. */
data class TrainAcoustics(val kind: TrainAcousticClass, val isMetro: Boolean = false) {
    companion object {
        private val HIGH_SPEED_SCRIPT = listOf("高鐵", "高速鐵路", "新幹線")
        private val HIGH_SPEED_WORDS = listOf("thsr", "hsr", "shinkansen", "high speed")
        private val COMBUSTION_SCRIPT = listOf("柴油", "柴聯", "柴客", "蒸汽", "蒸気", "氣動車", "気動車", "ディーゼル")
        private val COMBUSTION_WORDS = listOf("diesel", "dmu", "steam")
        private val MOUNTAIN_TRAM_SCRIPT = listOf("阿里山", "森林鐵路", "森林鉄道", "登山", "輕軌", "轻轨", "路面電車", "市電")
        private val MOUNTAIN_TRAM_WORDS = listOf("lrt", "light rail", "tram", "forest railway", "mountain railway")

        /**
         * By what the train's [line] is and is called, as [TrainVariantResolver] picks its
         * model; by its length alone when that says nothing. GameCore's C interface does
         * not name a train's own type.
         */
        fun of(line: LineSummary?, cars: Int): TrainAcoustics {
            if (line == null) return ofCars(cars)
            fun says(script: List<String>, latin: List<String>) = TrainVariantResolver.mentions(line.name, line.code, script, latin)
            val isMetro = TrainVariantResolver.isMetro(line.name, line.code)
            return when {
                line.isFreight -> TrainAcoustics(TrainAcousticClass.COMBUSTION)
                line.isHighSpeed || says(HIGH_SPEED_SCRIPT, HIGH_SPEED_WORDS) -> TrainAcoustics(TrainAcousticClass.HIGH_SPEED)
                says(COMBUSTION_SCRIPT, COMBUSTION_WORDS) -> TrainAcoustics(TrainAcousticClass.COMBUSTION)
                says(MOUNTAIN_TRAM_SCRIPT, MOUNTAIN_TRAM_WORDS) -> TrainAcoustics(TrainAcousticClass.MOUNTAIN_TRAM, isMetro)
                isMetro || TrainVariantResolver.isStopping(line.name, line.code) -> TrainAcoustics(TrainAcousticClass.COMMUTER, isMetro)
                else -> when (TrainVariantResolver.fromLine(line)) {
                    TrainModelVariant.INTERCITY, TrainModelVariant.EXPRESS -> TrainAcoustics(TrainAcousticClass.LIMITED_EXPRESS)
                    TrainModelVariant.COMMUTER -> TrainAcoustics(TrainAcousticClass.COMMUTER)
                    null -> ofCars(cars)
                }
            }
        }

        private fun ofCars(cars: Int) = TrainAcoustics(
            if (TrainVariantResolver.fromCars(cars) == TrainModelVariant.INTERCITY) TrainAcousticClass.LIMITED_EXPRESS else TrainAcousticClass.COMMUTER,
        )
    }
}

/** What carries the track under the train's head. */
enum class TrackSection { GROUND, VIADUCT, BRIDGE, TUNNEL }

/** How the rails are joined: 25 m ones bolted end to end, or welded with no regular beat at all. */
enum class RailJointKind { JOINTED_25M, WELDED }

/** The structure under the track as far as its sound goes: iOS decision 1495's table (`TrackAcousticSurface`), per mille and hertz. */
enum class TrackAcousticSurface(
    val isOpenAir: Boolean,
    /** What of the wind is heard there: closer walls, more rush. */
    val windShare: Double,
    val reverbPerMille: Int,
    val lowPassHz: Int,
) {
    BALLAST_OPEN(true, 0.68, 60, 16_000),
    SLAB_VIADUCT(true, 0.72, 90, 14_500),
    STEEL_BRIDGE(true, 0.75, 220, 12_000),
    LONG_TUNNEL(false, 1.0, 920, 6_200),
    METRO_TUNNEL(false, 0.95, 740, 11_500),
    ;

    companion object {
        fun of(section: TrackSection, train: TrainAcoustics): TrackAcousticSurface = when (section) {
            TrackSection.TUNNEL -> if (train.isMetro) METRO_TUNNEL else LONG_TUNNEL
            TrackSection.BRIDGE -> STEEL_BRIDGE
            TrackSection.VIADUCT -> SLAB_VIADUCT
            TrackSection.GROUND -> if (train.kind == TrainAcousticClass.HIGH_SPEED) SLAB_VIADUCT else BALLAST_OPEN
        }
    }
}

/** What the train's motors do. */
enum class TrainDrive { POWERING, HOLDING, COASTING, BRAKING }

/** Where and how the followed train runs, for its sound; the speed in whole km/h. */
data class RunningAcoustics(
    val speedKmh: Int,
    val train: TrainAcoustics,
    val section: TrackSection = TrackSection.GROUND,
    val drive: TrainDrive = TrainDrive.HOLDING,
    /** Heard from the train itself (the rail-level view), whatever the weather. */
    val inCab: Boolean = false,
) {
    val surface: TrackAcousticSurface get() = TrackAcousticSurface.of(section, train)

    /** High-speed trains and metros run on welded rail wherever they are, any other only off the ground. */
    val joints: RailJointKind
        get() = if (section == TrackSection.GROUND && train.kind != TrainAcousticClass.HIGH_SPEED && !train.isMetro) {
            RailJointKind.JOINTED_25M
        } else {
            RailJointKind.WELDED
        }
}

// endregion
// region Rail joints

/**
 * Told each beat: which of the four (0 and 1 the first bogie's axles, 2 and 3 the
 * second's, [RailJointCadence.GAP_BEAT] a turnout's), where, how hard and how crisp (0 to 1).
 */
fun interface RailJointListener {
    fun strike(beat: Int, metres: Double, strength: Double, brightness: Double)
}

/**
 * Beats out the rail joints a train crosses, locked to the ground it covers and
 * not to a clock or a frame: standing there is no beat, and the same ground
 * gives the same beats whatever steps it is covered in. Makes nothing new, for
 * the audio thread.
 */
class RailJointCadence {
    /** The ground covered so far, metres; not a number before the first step. */
    var metres = Double.NaN
        private set
    private var nextBeat = 0L
    private var gapAhead = false

    /** The train is about to run over a turnout: one dull blow at its next step, on welded rail too. */
    fun markGap() {
        gapAhead = true
    }

    /** Runs on to [distance] metres at [speedKmh], telling [listener] each beat on the way. */
    fun advance(distance: Double, speedKmh: Double, kind: RailJointKind, listener: RailJointListener) {
        if (!distance.isFinite() || abs(distance) >= 1e12) return
        val last = metres
        metres = distance
        if (last.isNaN() || distance < last || distance - last > LONGEST_STEP_METRES) {
            // Moved, not run (another train followed, a game loaded): nothing beats, and the turnout is left behind.
            gapAhead = false
            nextBeat = floor((distance - FIRST_JOINT_METRES) / RAIL_METRES).toLong() * BEATS_PER_RAIL
            while (placeOf(nextBeat) <= distance) nextBeat += 1
            return
        }
        val speed = SpeedAcousticEngine.finite(speedKmh)
        val moves = distance > last && speed > 0
        if (gapAhead && moves) {
            gapAhead = false
            listener.strike(GAP_BEAT, distance, GAP_SHARE * strengthAt(speed), GAP_BRIGHTNESS)
        }
        val beats = kind == RailJointKind.JOINTED_25M && moves
        while (placeOf(nextBeat) <= distance) {
            if (beats) {
                val beat = Math.floorMod(nextBeat, BEATS_PER_RAIL.toLong()).toInt()
                listener.strike(beat, placeOf(nextBeat), AXLE_SHARE[beat] * strengthAt(speed), brightnessAt(speed))
            }
            nextBeat += 1
        }
    }

    private fun placeOf(number: Long): Double {
        val rail = Math.floorDiv(number, BEATS_PER_RAIL.toLong())
        return FIRST_JOINT_METRES + rail * RAIL_METRES + AXLE_METRES[(number - rail * BEATS_PER_RAIL).toInt()]
    }

    companion object {
        const val RAIL_METRES = 25.0
        const val BEATS_PER_RAIL = 4

        /** The beat told for a turnout's blow, which is none of a rail's four. */
        const val GAP_BEAT = -1
        private const val GAP_SHARE = 0.8
        private const val GAP_BRIGHTNESS = 0.15

        /** Between a bogie's two axles, and between the centres of a car's two bogies. */
        const val AXLE_SPACING_METRES = 2.1
        const val BOGIE_SPACING_METRES = 13.8

        /** Where the first joint is, so that no beat falls on a whole rail's length, where rounding could move it. */
        private const val FIRST_JOINT_METRES = 4.0
        private const val LONGEST_STEP_METRES = 200.0
        private val AXLE_METRES =
            doubleArrayOf(0.0, AXLE_SPACING_METRES, BOGIE_SPACING_METRES, BOGIE_SPACING_METRES + AXLE_SPACING_METRES)

        /** The far bogie is heard softer, and each bogie's second axle softer than its first. */
        private val AXLE_SHARE = doubleArrayOf(1.0, 0.85, 0.7, 0.6)

        /** How hard a joint is struck: a quarter as hard just moving, full at 110 km/h. */
        fun strengthAt(kmh: Double): Double = if (kmh > 0) 0.25 + 0.75 * min(kmh / 110, 1.0) else 0.0

        fun brightnessAt(kmh: Double): Double = 0.25 + 0.6 * min(max(kmh, 0.0) / 110, 1.0)
    }
}

/**
 * Tells when the followed train's crossing of a turnout is heard, by iOS's rule
 * for `turnoutCross`: at 10 km/h or faster, and not within 1.2 s of the last. A
 * crossing that is not heard is not made up for later.
 */
class TurnoutCrossingGate {
    private var trainId: Long? = null
    private var crossed = 0
    private var lastAt = Double.NaN

    /**
     * Whether [trainId], which has crossed [turnoutsCrossed] turnouts so far, is heard
     * crossing one now ([nowSeconds], real seconds). The first look at a train only
     * takes its count, the rest since the last one heard still running; `null` is no train followed.
     */
    fun step(trainId: Long?, turnoutsCrossed: Int, speedKmh: Double, nowSeconds: Double): Boolean {
        if (trainId == null || trainId != this.trainId) {
            this.trainId = trainId
            crossed = turnoutsCrossed
            return false
        }
        val crosses = turnoutsCrossed > crossed
        crossed = turnoutsCrossed
        if (!crosses || !nowSeconds.isFinite() || !(speedKmh >= SLOWEST_KMH)) return false
        if (!lastAt.isNaN() && nowSeconds - lastAt < REST_SECONDS - ROUNDING) return false
        lastAt = nowSeconds
        return true
    }

    companion object {
        const val SLOWEST_KMH = 10.0
        const val REST_SECONDS = 1.2

        /** 11.2 - 10.0 is a hair under 1.2. */
        private const val ROUNDING = 1e-9
    }
}

// endregion
// region The models

/** How the structure under the train colours what is heard: gains 0 to 1, and where the high notes are cut off. */
data class StructureAcoustics(val tunnelResonance: Double, val bridgeBoom: Double, val lowPassHz: Double)

/** What a class makes of its motors' tones: a factor on their volume (0 to 1) and one on their pitch. */
data class TractionModulation(val gain: Double, val pitch: Double) {
    companion object {
        val SILENT = TractionModulation(0.0, 1.0)
    }
}

object SpeedAcousticEngine {
    internal fun finite(value: Double): Double = if (value.isFinite()) value else 0.0

    internal fun unit(value: Double): Double = finite(value).coerceIn(0.0, 1.0)

    // The passing blast

    /** How long the blast of a passing train lasts, seconds, and how much of it is its front. */
    const val BLAST_SECONDS = 0.6
    private const val BLAST_FRONT_SHARE = 0.1
    private const val BLAST_DECAY = 4.2

    /**
     * The blast's level [elapsed] seconds after it struck, 0 to 1: the pressure
     * front over the first tenth (0.06 s), then the wind dying away, nothing
     * from [BLAST_SECONDS] on and no step anywhere.
     */
    fun passingBlastEnvelope(elapsed: Double, intensity: Double): Double {
        if (!(elapsed > 0) || elapsed >= BLAST_SECONDS) return 0.0
        val peak = unit(intensity)
        val front = BLAST_SECONDS * BLAST_FRONT_SHARE
        if (elapsed < front) {
            val rise = sin(PI / 2 * elapsed / front)
            return peak * rise * rise
        }
        val share = (elapsed - front) / (BLAST_SECONDS - front)
        return unit(peak * (exp(-BLAST_DECAY * share) - exp(-BLAST_DECAY)) / (1 - exp(-BLAST_DECAY)))
    }

    // Wind

    const val WIND_ONSET_KMH = 60.0
    const val WIND_FULL_KMH = 300.0

    /** What of the wind is heard in the cab, behind the body. */
    const val CAB_WIND_SHARE = 0.6

    /**
     * The wind's rush, 0 to 1: nothing up to 60 km/h, then with the square of
     * the speed over it, full at 300. Rain and storm ([weatherHazard], 0 to 1)
     * add up to a third in the open; the cab keeps the same share out whatever
     * the weather.
     */
    fun windGain(speedKmh: Double, surface: TrackAcousticSurface, inCab: Boolean, weatherHazard: Double = 0.0): Double {
        val over = (finite(speedKmh) - WIND_ONSET_KMH) / (WIND_FULL_KMH - WIND_ONSET_KMH)
        if (over <= 0) return 0.0
        val share = min(over, 1.0)
        val weather = if (surface.isOpenAir) 1 + unit(weatherHazard) / 3 else 1.0
        return unit(share * share * surface.windShare * weather * if (inCab) CAB_WIND_SHARE else 1.0)
    }

    // Structures

    private const val FASTEST_KMH = 360
    private const val CAB_REVERB = 400
    private const val CAB_LOW_PASS = 450
    private const val CAB_BRIDGE = 500
    private const val CAB_TUNNEL_PULSE = 700
    private const val BRIDGE_FULL = 880
    private const val BRIDGE_FULL_KMH = 160

    private fun wholeKmh(speedKmh: Double): Int = finite(speedKmh).coerceIn(0.0, FASTEST_KMH.toDouble()).toInt()

    /** How [surface] colours the sound at [speedKmh]: nothing rings standing still, and every gain rises evenly with the speed. */
    fun structure(surface: TrackAcousticSurface, speedKmh: Double, inCab: Boolean = false): StructureAcoustics {
        val kmh = wholeKmh(speedKmh)
        fun heard(value: Int, cab: Int) = if (inCab) value * cab / 1_000 else value
        // The reverberation is the place's; what fills it is the train.
        val filled = min(kmh / 120.0, 1.0)
        val boom = BRIDGE_FULL * min(1_000, kmh * 1_000 / BRIDGE_FULL_KMH) / 1_000
        return StructureAcoustics(
            tunnelResonance = if (surface.isOpenAir) 0.0 else unit(heard(surface.reverbPerMille, CAB_REVERB) / 1_000.0 * filled),
            bridgeBoom = if (surface == TrackAcousticSurface.STEEL_BRIDGE) unit(heard(boom, CAB_BRIDGE) / 1_000.0) else 0.0,
            lowPassHz = heard(surface.lowPassHz, CAB_LOW_PASS).toDouble(),
        )
    }

    /** Below this a tunnel's portal makes no pulse, km/h, and how much of the pulse going in is felt coming out. */
    const val TUNNEL_PULSE_ONSET_KMH = 120
    const val TUNNEL_EXIT_SHARE = 0.6

    /** How hard the air strikes as the train runs into a tunnel, 0 to 1: nothing up to 120 km/h, full at 300, none in a metro's. */
    fun tunnelPulse(surface: TrackAcousticSurface, speedKmh: Double, inCab: Boolean = false): Double {
        val over = wholeKmh(speedKmh) - TUNNEL_PULSE_ONSET_KMH
        if (surface != TrackAcousticSurface.LONG_TUNNEL || over <= 0) return 0.0
        val pulse = min(1_000, over * 1_000 / (300 - TUNNEL_PULSE_ONSET_KMH))
        return unit((if (inCab) pulse * CAB_TUNNEL_PULSE / 1_000 else pulse) / 1_000.0)
    }

    // Traction

    /** Below this the motors are not heard, km/h. */
    const val MOTOR_QUIET_BELOW_KMH = 1.0

    /** What [train]'s class makes of its motors' tones at [speedKmh]: silent coasting, standing or without motors; in steps of 0.02. */
    fun traction(train: TrainAcoustics, speedKmh: Double, drive: TrainDrive): TractionModulation {
        val kmh = finite(speedKmh)
        if (kmh < MOTOR_QUIET_BELOW_KMH || drive == TrainDrive.COASTING) return TractionModulation.SILENT
        val gain: Double
        val pitch: Double
        when (train.kind) {
            TrainAcousticClass.COMBUSTION -> return TractionModulation.SILENT
            TrainAcousticClass.COMMUTER -> if (train.isMetro) {
                gain = fading(1.0, 0.55, 60.0, 95.0, kmh)
                pitch = 0.96 + 0.12 * min(kmh / 60, 1.0)
            } else {
                gain = fading(1.0, 0.45, 45.0, 90.0, kmh)
                // Five gears, the pitch climbing through each and falling back at the change.
                pitch = if (kmh < 45) 0.95 + 0.12 * (kmh / 9 % 1.0) else 1.0
            }
            TrainAcousticClass.LIMITED_EXPRESS -> {
                gain = fading(0.86, 0.5, 90.0, 130.0, kmh)
                pitch = 0.88 + 0.06 * min(kmh / 90, 1.0)
            }
            TrainAcousticClass.HIGH_SPEED -> {
                gain = fading(0.9, 0.24, 140.0, 240.0, kmh)
                pitch = 0.94 + 0.06 * min(kmh / 140, 1.0)
            }
            // The metro's clean rise, done by 40 km/h.
            TrainAcousticClass.MOUNTAIN_TRAM -> {
                gain = fading(0.9, 0.5, 40.0, 70.0, kmh)
                pitch = 0.98 + 0.1 * min(kmh / 40, 1.0)
            }
        }
        // Braking, the motors give the current back: a little lower.
        val braking = drive == TrainDrive.BRAKING
        fun stepped(value: Double) = (value * 50).roundToInt() / 50.0
        return TractionModulation(
            gain = unit(stepped(gain * min(0.5 + kmh / 10, 1.0) * if (braking) 0.9 else 1.0)),
            pitch = stepped(pitch * if (braking) 0.94 else 1.0),
        )
    }

    private fun fading(high: Double, low: Double, start: Double, end: Double, kmh: Double): Double {
        val share = unit((kmh - start) / (end - start))
        return high + (low - high) * share * share * (3 - 2 * share)
    }

    // Limiting

    /** The loudest sample the synthesizer ever gives. */
    const val CEILING = 0.8

    /** [sample] held under [CEILING]: as it is up to half, then bent smoothly towards it; 0 for what is not a number. */
    fun softLimit(sample: Double): Double {
        if (!sample.isFinite()) return 0.0
        val size = abs(sample)
        if (size <= LIMIT_KNEE) return sample
        val bent = LIMIT_KNEE + (CEILING - LIMIT_KNEE) * tanh((size - LIMIT_KNEE) / (CEILING - LIMIT_KNEE))
        return if (sample < 0) -bent else bent
    }

    private const val LIMIT_KNEE = 0.5
}

// endregion
// region The motors' tones

/** The motors as they sound now: which measured tones, how loud and how much higher than measured. */
data class MotorVoice(val tones: MotorTones, val gain: Double, val rate: Double) {
    companion object {
        private const val QUIETEST_DECIBELS = -12.0
        private const val HOLDING_DECIBELS = -10.0

        /** A high-speed train's motors turn as an ordinary train's at this share of its speed (300 km/h as 120). */
        private const val HIGH_SPEED_SHARE = 0.4

        /**
         * iOS's `MotorSound.of` and the class's own modulation on it: the tones
         * measured nearest this speed, at the pitch this speed gives them, louder
         * with the speed, a light notch while it is only held; `null` for silence.
         */
        fun of(running: RunningAcoustics): MotorVoice? {
            val kmh = running.speedKmh.toDouble()
            val modulation = SpeedAcousticEngine.traction(running.train, kmh, running.drive)
            if (modulation.gain <= 0) return null
            val isHighSpeed = running.train.kind == TrainAcousticClass.HIGH_SPEED
            var decibels = ((1 - min(kmh / (if (isHighSpeed) 300.0 else 120.0), 1.0)) * QUIETEST_DECIBELS).roundToInt().toDouble()
            if (running.drive == TrainDrive.HOLDING) decibels += HOLDING_DECIBELS
            val speed = if (isHighSpeed) kmh * HIGH_SPEED_SHARE else kmh
            val set = if (running.drive == TrainDrive.BRAKING) MotorTones.BRAKE else MotorTones.POWER
            // The nearest by ratio, as pitch goes.
            val tones = set.minBy { abs(ln(speed / it.kmh)) }
            val rate = if (tones.isSteady) 1.0 else (speed / tones.kmh).coerceIn(0.5, 2.0)
            return MotorVoice(tones, 10.0.pow(decibels / 20) * modulation.gain, rate * modulation.pitch)
        }
    }
}

/**
 * A real electric train's motors at [kmh]: `MOTOR_TONES` of
 * `tools/audio/make_game_audio.py` (iOS decisions 664 and 1412), from which iOS's
 * recorded loops are made. Android makes the sound itself and carries no loops.
 * [isSteady]: the inverter's carrier at low speed, which does not follow the speed.
 */
class MotorTones private constructor(val kmh: Int, val isSteady: Boolean, level: Double, vararg tones: Double) {
    /** Each tone, hertz, and how high its wave stands. */
    val hertz = DoubleArray(tones.size / 2) { tones[it * 2] }
    val heights: DoubleArray

    init {
        val power = DoubleArray(hertz.size) { 10.0.pow(tones[it * 2 + 1] / 10) }
        val rms = 10.0.pow((level + LOOP_DECIBELS) / 20)
        val scale = rms / sqrt(power.sum())
        heights = DoubleArray(hertz.size) { sqrt(2 * power[it]) * scale }
    }

    companion object {
        /** From a set's level to its loop's own loudness (`manifest.json`: the wheels' -19.22 dBFS and 6 dB of lift). */
        private const val LOOP_DECIBELS = -13.22

        /** The most tones a set has. */
        const val MOST = 12

        val POWER: List<MotorTones> = listOf(
            MotorTones(4, true, -5.2, 60.0, -23.0, 64.0, -22.0, 134.0, -22.0, 160.0, -18.0, 166.0, -21.0, 220.0, -11.0, 224.0, -11.0, 256.0, -11.0, 360.0, -24.0, 408.0, -23.0, 796.0, -26.0, 938.0, -24.0),
            MotorTones(6, true, -4.0, 142.0, -14.0, 148.0, -5.0, 186.0, -13.0, 218.0, -20.0),
            MotorTones(9, true, -9.0, 64.0, -22.0, 114.0, -20.0, 154.0, -17.0, 222.0, -20.0, 252.0, -22.0, 406.0, -19.0, 430.0, -25.0, 506.0, -17.0, 612.0, -15.0, 972.0, -25.0, 1194.0, -24.0, 1752.0, -26.0),
            MotorTones(14, true, -7.1, 362.0, -21.0, 638.0, -23.0, 690.0, -24.0, 754.0, -19.0, 758.0, -20.0, 818.0, -12.0, 848.0, -18.0, 860.0, -15.0, 866.0, -15.0, 880.0, -23.0, 912.0, -18.0, 1012.0, -23.0),
            MotorTones(20, false, -8.2, 94.0, -25.0, 158.0, -11.0, 218.0, -20.0, 754.0, -25.0, 800.0, -15.0, 882.0, -20.0, 932.0, -18.0),
            MotorTones(30, false, -4.6, 240.0, -8.0, 480.0, -12.0, 600.0, -12.0, 740.0, -2.0),
            MotorTones(45, false, -6.6, 632.0, -6.0, 972.0, -10.0),
            MotorTones(68, false, -12.2, 92.0, -13.0, 690.0, -19.0),
        )

        val BRAKE: List<MotorTones> = listOf(
            MotorTones(4, true, -7.7, 60.0, -18.0, 118.0, -16.0, 126.0, -15.0, 194.0, -19.0, 214.0, -20.0, 276.0, -20.0, 318.0, -18.0, 426.0, -24.0, 1470.0, -23.0, 1476.0, -23.0, 1540.0, -17.0, 1562.0, -18.0),
            MotorTones(6, true, -6.6, 92.0, -20.0, 120.0, -18.0, 148.0, -12.0, 188.0, -14.0, 316.0, -20.0, 692.0, -17.0, 728.0, -13.0, 1486.0, -27.0, 1550.0, -23.0),
            MotorTones(9, false, -6.0, 76.0, -19.0, 102.0, -22.0, 260.0, -8.0, 310.0, -13.0, 966.0, -15.0),
            MotorTones(14, false, -5.6, 160.0, -8.0, 178.0, -15.0, 250.0, -13.0, 794.0, -18.0),
            MotorTones(20, false, -6.2, 100.0, -18.0, 190.0, -8.0, 260.0, -20.0, 380.0, -13.0),
            MotorTones(30, false, -5.4, 428.0, -22.0, 642.0, -20.0, 692.0, -11.0, 830.0, -7.0),
            MotorTones(45, false, -15.5, 62.0, -15.0),
            MotorTones(68, false, -9.7, 94.0, -11.0, 372.0, -15.0, 556.0, -23.0),
        )
    }
}

// endregion
// region Passing trains

/** How an opposing train swept past, and so how hard its blast of air strikes (iOS's `TrainPassingBlast`). */
data class PassingBlast(val closingSpeed: Double, val lateralMetres: Double, val inTunnel: Boolean = false) {
    /** How fast, 0 to 1, between 43 km/h, where the detector starts, and 594, two high-speed trains. */
    private val speedShare: Double
        get() = SpeedAcousticEngine.unit((SpeedAcousticEngine.finite(closingSpeed) - SLOWEST) / (FASTEST - SLOWEST))

    /** How hard it strikes, 0.15 to 1: with the closing speed, less with the distance beyond 4 m, 1.35 times as hard in a tunnel. */
    val intensity: Double
        get() {
            val lateral = if (lateralMetres.isFinite()) abs(lateralMetres) else TrainPassingDetector.MOST_LATERAL_METRES
            val struck = (LEAST + (1 - LEAST) * speedShare) * min(FULL_LATERAL_METRES / max(lateral, FULL_LATERAL_METRES), 1.0)
            return (struck * if (inTunnel) TUNNEL_SHARE else 1.0).coerceIn(LEAST, 1.0)
        }

    /** The factor on the blast's low note as it strikes, 0.9 to 1.3: higher the faster. */
    val pitch: Double get() = 0.9 + 0.4 * speedShare

    /** What is left of that note once the train is past, as it goes away: the Doppler fall at this closing speed. */
    val pitchFall: Double
        get() {
            val mach = SpeedAcousticEngine.finite(closingSpeed).coerceIn(0.0, FASTEST) / SOUND_SPEED
            return (1 - mach / 2) / (1 + mach / 2)
        }

    private companion object {
        const val SLOWEST = 12.0
        const val FASTEST = 165.0
        const val FULL_LATERAL_METRES = 4.0
        const val TUNNEL_SHARE = 1.35
        const val LEAST = 0.15
        const val SOUND_SPEED = 340.0
    }
}

/** A train as [TrainPassingDetector] sees it: its nose, scene metres, the way it heads (+x toward +z), and its speed, m/s, when known. */
class PassingTrain(val id: Long, val x: Double, val y: Double, val z: Double, val yaw: Double, val speed: Double? = null)

/** Tells when an opposing train sweeps past the followed one, once a crossing, and never two blasts at once. */
class TrainPassingDetector {
    private class Seen(val x: Double, val z: Double, val ahead: Double?)

    private var seen = HashMap<Long, Seen>()
    private val struckAt = HashMap<Long, Double>()
    private var lastBlast = Double.NEGATIVE_INFINITY
    private var lastGameTime = Double.NaN

    fun reset() {
        seen.clear()
        struckAt.clear()
        lastBlast = Double.NEGATIVE_INFINITY
        lastGameTime = Double.NaN
    }

    /**
     * How the crossing that began this step strikes, the hardest when several
     * did, `null` for none. [gameTime] tells how fast [others] run, [now] (real
     * seconds) when each struck last. A followed train that stands hears none.
     */
    fun step(followed: PassingTrain?, others: List<PassingTrain>, gameTime: Double, now: Double, inTunnel: Boolean = false): PassingBlast? {
        if (followed == null || !gameTime.isFinite() || !now.isFinite()) {
            reset()
            return null
        }
        val elapsed = gameTime - lastGameTime
        lastGameTime = gameTime
        val before = seen
        val after = HashMap<Long, Seen>(others.size * 2)
        val forwardX = cos(followed.yaw)
        val forwardZ = sin(followed.yaw)
        val own = SpeedAcousticEngine.finite(followed.speed ?: 0.0)
        var hardest: PassingBlast? = null
        for (other in others) {
            if (other.id == followed.id) continue
            val dx = other.x - followed.x
            val dz = other.z - followed.z
            val ahead = dx * forwardX + dz * forwardZ
            val lateral = abs(dz * forwardX - dx * forwardZ)
            val last = before[other.id]
            val facing = cos(other.yaw) * forwardX + sin(other.yaw) * forwardZ
            // Not a number is no neighbour.
            val isBeside = lateral <= MOST_LATERAL_METRES && abs(other.y - followed.y) <= MOST_VERTICAL_METRES && facing <= OPPOSITE
            after[other.id] = Seen(other.x, other.z, if (facing <= OPPOSITE) ahead else null)
            if (!isBeside || own < SLOWEST_OWN) continue
            val theirs = other.speed ?: if (last != null && elapsed in SHORTEST_STEP..LONGEST_STEP) {
                hypot(other.x - last.x, other.z - last.z) / elapsed
            } else {
                0.0
            }
            val closing = own - theirs * facing
            if (closing < SLOWEST_CLOSING) continue
            val wasAhead = last?.ahead?.let { it > WINDOW_AHEAD } ?: true
            val rested = struckAt[other.id]?.let { now - it >= REST_SECONDS } ?: true
            // A step may carry it from before the window to beyond it.
            val crosses = if (ahead in -WINDOW_BEHIND..WINDOW_AHEAD) rested || wasAhead else ahead < 0 && last?.ahead != null && wasAhead
            if (!crosses) continue
            struckAt[other.id] = now
            val blast = PassingBlast(closing, lateral, inTunnel)
            if (blast.intensity > (hardest?.intensity ?: 0.0)) hardest = blast
        }
        seen = after
        if (hardest == null || now - lastBlast < SpeedAcousticEngine.BLAST_SECONDS) return null
        lastBlast = now
        return hardest
    }

    companion object {
        const val MOST_LATERAL_METRES = 14.0
        private const val MOST_VERTICAL_METRES = 6.0
        private const val OPPOSITE = -0.5
        private const val SLOWEST_CLOSING = 12.0
        private const val SLOWEST_OWN = 2.0
        private const val WINDOW_AHEAD = 22.0
        private const val WINDOW_BEHIND = 6.0
        private const val REST_SECONDS = 6.0
        private const val SHORTEST_STEP = 0.005
        private const val LONGEST_STEP = 10.0
    }
}

// endregion
// region The ride

/** What the followed train sounds like from here on ([running]; `null` for silence) and what struck just now. */
data class RideSound(
    val running: RunningAcoustics?,
    val blast: PassingBlast? = null,
    val portal: Double = 0.0,
    /** Decision 1984: it runs over a turnout. */
    val turnoutGap: Boolean = false,
)

/**
 * Decision 1972: works out [RideSound] from each of GameCore's frames, which come
 * ten times a second: what its motors do from how its speed changes, the tunnel's
 * two ends, the trains it meets, and the turnouts it crosses (decision 1984).
 */
class RideSoundTracker {
    private val passing = TrainPassingDetector()

    /** Never made anew: the rest between two blows runs on whichever train is followed. */
    private val turnouts = TurnoutCrossingGate()
    private var trainId: Long? = null
    private var gameTime = Double.NaN
    private var lastSpeed = 0.0
    private var sinceChange = 0.0
    private var changeLasted = 0.0
    private var drive = TrainDrive.HOLDING
    private var wasInTunnel: Boolean? = null
    private var isCarInTunnel = false

    fun reset() {
        passing.reset()
        // No train: its count is forgotten, when the last blow was heard is not.
        turnouts.step(null, 0, 0.0, Double.NaN)
        trainId = null
        gameTime = Double.NaN
        lastSpeed = 0.0
        sinceChange = 0.0
        changeLasted = 0.0
        drive = TrainDrive.HOLDING
        wasInTunnel = null
        isCarInTunnel = false
    }

    /**
     * Whether the train's nose is in a tunnel, by how much of its first car one
     * conceals: a car partly in was wholly out before, and its nose went first;
     * or the other way round.
     */
    fun isNoseInTunnel(firstCar: TunnelVisibility?): Boolean {
        if (firstCar == TunnelVisibility.PARTIAL) return !isCarInTunnel
        isCarInTunnel = firstCar == TunnelVisibility.HIDDEN
        return isCarInTunnel
    }

    /**
     * The followed train [me] at [dayTime] (game seconds since midnight) and
     * [now] (real seconds). [tenthsPerTick]: the game's clock; paused, or past
     * 60 times, one train cannot be heard. [turnoutsCrossed]: how many turnouts
     * it has crossed so far ([TrainFollowState.turnoutsCrossed]).
     */
    fun step(
        me: PassingTrain?,
        train: TrainAcoustics,
        section: TrackSection,
        others: List<PassingTrain>,
        inCab: Boolean,
        tenthsPerTick: Int,
        dayTime: Double,
        now: Double,
        turnoutsCrossed: Int = 0,
    ): RideSound? {
        if (me == null || tenthsPerTick !in 1..FASTEST_TENTHS) {
            reset()
            return null
        }
        if (trainId != me.id) {
            reset()
            trainId = me.id
        }
        val speed = SpeedAcousticEngine.finite(me.speed ?: 0.0).coerceIn(0.0, FASTEST_SPEED)
        readDrive(speed, dayTime)
        val running = RunningAcoustics((speed * 3.6).roundToInt(), train, section, drive, inCab)

        val inTunnel = section == TrackSection.TUNNEL
        val pulse = if (wasInTunnel == null || wasInTunnel == inTunnel) {
            0.0
        } else {
            val tunnel = TrackAcousticSurface.of(TrackSection.TUNNEL, train)
            SpeedAcousticEngine.tunnelPulse(tunnel, speed * 3.6, inCab) * if (inTunnel) 1.0 else SpeedAcousticEngine.TUNNEL_EXIT_SHARE
        }
        wasInTunnel = inTunnel
        val turnoutGap = turnouts.step(me.id, turnoutsCrossed, speed * 3.6, now)
        return RideSound(running, passing.step(me, others, dayTime, now, inTunnel), pulse, turnoutGap)
    }

    /** GameCore tells a new speed once a game second: the change over the time it took says what the motors do until the next. */
    private fun readDrive(speed: Double, dayTime: Double) {
        val elapsed = dayTime - gameTime
        gameTime = dayTime
        if (!(elapsed > 0 && elapsed <= LONGEST_STEP)) {
            // The first frame, midnight, or the clock moved.
            lastSpeed = speed
            sinceChange = 0.0
            return
        }
        sinceChange += elapsed
        val change = speed - lastSpeed
        if (abs(change) > 0.001) {
            val acceleration = change / min(sinceChange, max(elapsed, 2.0))
            drive = when {
                acceleration > 0 -> TrainDrive.POWERING
                acceleration > -COASTING -> TrainDrive.COASTING
                else -> TrainDrive.BRAKING
            }
            lastSpeed = speed
            changeLasted = sinceChange
            sinceChange = 0.0
        } else if (sinceChange > max(changeLasted, 1.0) * 1.5) {
            drive = TrainDrive.HOLDING
        }
    }

    companion object {
        /** The fastest clock at which one train is heard: 60 times. */
        const val FASTEST_TENTHS = 60

        /** Slowing more gently than this, m/s², it rolls with its motors off. */
        const val COASTING = 0.2
        private const val LONGEST_STEP = 20.0
        private const val FASTEST_SPEED = 180.0
    }
}

// endregion
// region The synthesizer

/** What the synthesizer is asked to sound like now; [volume] is the factor on everything. */
data class SpeedAcousticMix(
    val speedKmh: Double = 0.0,
    val joints: RailJointKind = RailJointKind.WELDED,
    val wind: Double = 0.0,
    val tunnel: Double = 0.0,
    val bridge: Double = 0.0,
    val lowPassHz: Double = 16_000.0,
    val motor: MotorVoice? = null,
    val volume: Double = 0.0,
) {
    companion object {
        val SILENT = SpeedAcousticMix()

        fun of(running: RunningAcoustics, volume: Double, weatherHazard: Double = 0.0): SpeedAcousticMix {
            val speed = running.speedKmh.toDouble()
            val structure = SpeedAcousticEngine.structure(running.surface, speed, running.inCab)
            return SpeedAcousticMix(
                speedKmh = speed,
                joints = running.joints,
                wind = SpeedAcousticEngine.windGain(speed, running.surface, running.inCab, weatherHazard),
                tunnel = structure.tunnelResonance,
                bridge = structure.bridgeBoom,
                lowPassHz = structure.lowPassHz,
                motor = MotorVoice.of(running),
                volume = SpeedAcousticEngine.unit(volume),
            )
        }
    }
}

/**
 * Makes the samples, one channel: the joints, the wind, the tunnel, the bridge,
 * the motors and the blasts. Allocates nothing once made and takes no lock, for
 * the audio thread that owns it. Every change glides, and everything passes
 * [SpeedAcousticEngine.softLimit].
 */
class SpeedAcousticSynth(sampleRate: Int) {
    private val rate = if (sampleRate >= 8_000) sampleRate.toDouble() else 48_000.0

    /** What it glides towards. */
    var mix = SpeedAcousticMix.SILENT

    /** Two poles ringing at [hz], dying away by [decay] a second. */
    private inner class Resonator(hz: Double, decay: Double) {
        private val r = exp(-decay / rate)
        private val w = 2 * PI * hz / rate
        private val a1 = 2 * r * cos(w)
        private val a2 = -r * r

        /** A blow of 1 rings at 1; noise of 1 at about 1. */
        val strike = sin(w)
        val noise = sqrt((1 - r * r) * (1 + r.pow(4) - 2 * r * r * cos(2 * w)) / (1 + r * r))
        private var y1 = 0.0
        private var y2 = 0.0

        fun step(x: Double): Double {
            val y = a1 * y1 + a2 * y2 + x
            y2 = y1
            y1 = if (abs(y) < 1e-12) 0.0 else y
            return y
        }
    }

    /** A blast still sounding: a low note and the octave over it, which a phone's speaker can give. */
    private inner class Blast {
        private var elapsed = SpeedAcousticEngine.BLAST_SECONDS
        private var intensity = 0.0
        private var hz = 50.0
        private var fall = 1.0
        private var phase = 0.0
        var from = 0.0
            private set
        var level = 0.0
            private set
        val isOver: Boolean get() = elapsed >= SpeedAcousticEngine.BLAST_SECONDS && level == 0.0 && from == 0.0

        fun strike(intensity: Double, hz: Double, fall: Double) {
            // One still sounding is left to end: cut off it would click.
            if (elapsed < SpeedAcousticEngine.BLAST_SECONDS) return
            elapsed = 0.0
            this.intensity = SpeedAcousticEngine.unit(intensity)
            this.hz = hz
            this.fall = fall
        }

        fun step(seconds: Double) {
            from = level
            elapsed = min(elapsed + seconds, SpeedAcousticEngine.BLAST_SECONDS)
            level = SpeedAcousticEngine.passingBlastEnvelope(elapsed, intensity)
        }

        fun tone(): Double {
            val gone = elapsed / SpeedAcousticEngine.BLAST_SECONDS
            phase = (phase + hz * (1 + (fall - 1) * gone) / rate) % 1.0
            return 0.6 * sine(phase) + 0.4 * sine(phase * 2 % 1.0)
        }
    }

    /** One set of the motors' tones sounding; two of them, so that one fades out under the next. */
    private inner class Motor {
        var tones: MotorTones? = null
            private set
        private val phases = DoubleArray(MotorTones.MOST) { it * 0.381966 % 1.0 }
        private var pitch = 1.0
        private var from = 0.0
        private var level = 0.0
        val isSilent: Boolean get() = level == 0.0 && from == 0.0

        fun begin(tones: MotorTones, pitch: Double) {
            this.tones = tones
            this.pitch = pitch
        }

        /** GameCore tells a new speed once a second: the pitch takes most of one to follow, and climbs instead of stepping. */
        fun step(seconds: Double, gain: Double, pitch: Double) {
            from = level
            level = moved(level, gain, seconds, 0.06, 1e-4)
            this.pitch = moved(this.pitch, pitch, seconds, 0.4, 1e-5)
        }

        fun sample(share: Double): Double {
            val tones = tones ?: return 0.0
            if (isSilent) return 0.0
            var sum = 0.0
            for (index in tones.hertz.indices) {
                phases[index] = (phases[index] + tones.hertz[index] * pitch / rate) % 1.0
                sum += tones.heights[index] * sine(phases[index])
            }
            return sum * (from + (level - from) * share)
        }
    }

    // What sounds now, gliding after [mix].
    private var speed = 0.0
    private var windNow = 0.0
    private var tunnelNow = 0.0
    private var bridgeNow = 0.0
    private var lowPassNow = 16_000.0
    private var volumeNow = 0.0

    private val cadence = RailJointCadence()
    private var odometer = 0.0
    private var struck = 0.0
    private var crisp = 0.0
    private val onJoint = RailJointListener { _, _, strength, brightness ->
        struck += strength
        crisp = max(crisp, brightness)
    }
    private var seed = 0x1968_2D5E_ED0A_C057L

    private val clack = Resonator(180.0, 50.0)
    private val ring = Resonator(640.0, 75.0)
    private val tunnelLow = Resonator(72.0, 90.0)
    private val tunnelHigh = Resonator(148.0, 130.0)
    private val bridgeLow = Resonator(96.0, 60.0)
    private val bridgeHigh = Resonator(214.0, 90.0)
    private val blast = Blast()
    private val portal = Blast()
    private var motor = Motor()
    private var fadingMotor = Motor()
    private val gritFade = exp(-70 / rate)
    private var grit = 0.0
    private var gritLevel = 0.0
    private var gritTone = 0.0
    private var gritCut = 0.3
    private var windLow = 0.0
    private var windDeep = 0.0
    private var blastTone = 0.0
    private var bright = 0.0
    private var gust = 0.0

    init {
        cadence.advance(0.0, 0.0, RailJointKind.WELDED, onJoint)
    }

    /** Nothing sounds, and nothing will until it is asked to. */
    val isSilent: Boolean get() = volumeNow == 0.0 && mix.volume <= 0.0

    /** An opposing train sweeps past. */
    fun strikeBlast(passing: PassingBlast) = blast.strike(passing.intensity, 44 * passing.pitch, passing.pitchFall)

    /** The train runs into a tunnel, or out of it: [strength] 0 to 1. */
    fun strikePortal(strength: Double) {
        if (strength > 0) portal.strike(strength, 52.0, 1.0)
    }

    /** The train runs over a turnout. */
    fun strikeGap() = cadence.markGap()

    /** Fills the first [count] of [buffer] with the next samples. */
    fun render(buffer: FloatArray, count: Int = buffer.size) {
        var start = 0
        while (start < count) {
            val end = min(start + STRIDE, count)
            renderStep(buffer, start, end)
            start = end
        }
    }

    private fun renderStep(buffer: FloatArray, start: Int, end: Int) {
        val count = end - start
        val seconds = count / rate
        val fromVolume = volumeNow
        glide(seconds)
        odometer += speed / 3.6 * seconds
        struck = 0.0
        crisp = 0.0
        cadence.advance(odometer, speed, mix.joints, onJoint)
        if (struck > 0) {
            struck = min(struck, 1.0)
            grit = min(grit + struck, 1.0)
            gritCut = 0.1 + 0.4 * crisp
        }
        blast.step(seconds)
        portal.step(seconds)
        stepMotors(seconds)
        if (volumeNow == 0.0 && fromVolume == 0.0) {
            buffer.fill(0f, start, end)
            return
        }

        gust = (gust + 0.23 * seconds) % 1.0
        val wind = windNow * (0.92 + 0.08 * sine(gust)) * 2.6
        val windCut = cut(500 + 1100 * windNow)
        val deepCut = cut(130.0)
        val blastCut = cut(260.0)
        val brightCut = cut(lowPassNow)
        for (index in start until end) {
            val share = (index - start + 1).toDouble() / count
            val white = noise()

            // A joint: the rail's thud and ring, and the grit of the blow.
            val blow = if (index == start) struck else 0.0
            gritLevel += 0.06 * (grit - gritLevel)
            grit *= gritFade
            gritTone += gritCut * (white * gritLevel - gritTone)
            val joint = 0.42 * clack.step(blow * clack.strike) + 0.14 * ring.step(blow * crisp * ring.strike) + 0.55 * gritTone

            windLow += windCut * (white - windLow)
            windDeep += deepCut * (windLow - windDeep)
            val rush = (windLow - windDeep) * wind
            val motors = motor.sample(share) + fadingMotor.sample(share)

            // The high notes a tunnel or the cab keeps out.
            bright += brightCut * (joint + rush + motors - bright)

            val tunnel = tunnelNow * 0.16 *
                (tunnelLow.step(white * tunnelLow.noise) + 0.6 * tunnelHigh.step(white * tunnelHigh.noise))
            val bridge = bridgeNow * 0.14 *
                (bridgeLow.step(white * bridgeLow.noise) + 0.7 * bridgeHigh.step(white * bridgeHigh.noise))

            blastTone += blastCut * (white - blastTone)
            var air = 0.0
            if (!blast.isOver) air += (blast.from + (blast.level - blast.from) * share) * (0.5 * blast.tone() + 2.4 * blastTone)
            if (!portal.isOver) air += (portal.from + (portal.level - portal.from) * share) * (0.6 * portal.tone() + 1.2 * blastTone)

            val volume = fromVolume + (volumeNow - fromVolume) * share
            buffer[index] = SpeedAcousticEngine.softLimit((bright + tunnel + bridge + air) * volume).toFloat()
        }
    }

    private fun stepMotors(seconds: Double) {
        val asked = mix.motor
        if (asked != null && asked.tones !== motor.tones && fadingMotor.isSilent) {
            // The next tones come in as the last go: never a jump of pitch.
            val last = motor
            motor = fadingMotor
            fadingMotor = last
            motor.begin(asked.tones, SpeedAcousticEngine.finite(asked.rate))
        }
        val isHeard = asked != null && asked.tones === motor.tones
        motor.step(seconds, if (isHeard) SpeedAcousticEngine.unit(asked.gain) else 0.0, if (isHeard) SpeedAcousticEngine.finite(asked.rate).coerceIn(0.0, 3.0) else 1.0)
        fadingMotor.step(seconds, 0.0, 1.0)
    }

    /** Moves what is heard towards what is asked for: the speed over a quarter of a second, the rest over less than half. */
    private fun glide(seconds: Double) {
        speed = moved(speed, SpeedAcousticEngine.finite(mix.speedKmh).coerceIn(0.0, 1_000.0), seconds, 0.25, 0.05)
        windNow = moved(windNow, SpeedAcousticEngine.unit(mix.wind), seconds, 0.4, 1e-5)
        tunnelNow = moved(tunnelNow, SpeedAcousticEngine.unit(mix.tunnel), seconds, 0.3, 1e-5)
        bridgeNow = moved(bridgeNow, SpeedAcousticEngine.unit(mix.bridge), seconds, 0.3, 1e-5)
        lowPassNow = moved(lowPassNow, SpeedAcousticEngine.finite(mix.lowPassHz).coerceIn(200.0, 20_000.0), seconds, 0.2, 1.0)
        volumeNow = moved(volumeNow, SpeedAcousticEngine.unit(mix.volume), seconds, 0.08, 1e-5)
    }

    private fun moved(from: Double, to: Double, seconds: Double, over: Double, snap: Double): Double {
        val next = from + (to - from) * (1 - exp(-seconds / over))
        return if (abs(next - to) < snap) to else next
    }

    /** A one-pole low-pass filter's step for a cut-off at [hz]. */
    private fun cut(hz: Double): Double = 1 - exp(-2 * PI * hz / rate)

    /** White noise, -1 to 1 (xorshift: the same every run). */
    private fun noise(): Double {
        seed = seed xor (seed shl 13)
        seed = seed xor (seed ushr 7)
        seed = seed xor (seed shl 17)
        return seed.toDouble() / Long.MAX_VALUE.toDouble()
    }

    private companion object {
        /** The samples between two looks at the speed: 0.7 ms at 48 kHz. */
        const val STRIDE = 32

        private const val SINES = 1024
        private val SINE = DoubleArray(SINES + 1) { sin(2 * PI * it / SINES) }

        /** The sine of [phase] whole turns, 0 until 1: two dozen a sample, so from a table. */
        fun sine(phase: Double): Double {
            val at = phase * SINES
            val index = at.toInt().coerceIn(0, SINES - 1)
            return SINE[index] + (SINE[index + 1] - SINE[index]) * (at - index)
        }
    }
}

// endregion
