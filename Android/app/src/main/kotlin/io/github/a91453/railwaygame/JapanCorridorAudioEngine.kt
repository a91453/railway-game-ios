package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min

/*
 * Decision 2094: the Android 1:1 copy of iOS's decision 1495
 * (`Sources/GamePresentation/JapanCorridorAudioEngine.swift`), the mix engine
 * over [JapanCorridorAudioSpec]'s tables. Whole-number arithmetic only, every
 * division rounding down on non-negative integers, so a frame is the same on
 * every device; the rules a frame always keeps:
 *
 * - standing still (0 km/h), no wheels, no structure ringing, no wind;
 * - inside the train (cab or saloon), the low-pass cut-off is strictly lower
 *   than beside the track, the body keeping the high notes out;
 * - in a long tunnel, more reverberation than on any other structure, and no
 *   sound of the city;
 * - the faster the train, the louder (or as loud) its wheels and the wind.
 */

/** Works out the mix of the corridor's sounds, and which sounds give way to which. */
internal object JapanCorridorAudioEngine {
    /** The speed below which a tunnel's portal makes no pulse, km/h. */
    const val TUNNEL_PULSE_ONSET_KMH = 120

    /** How far a sound is turned down under one the given number of steps above it, per-mille: index 0 is no louder sound playing. */
    val duckingTable: List<Int> = listOf(1_000, 500, 300, 150, 60)

    /**
     * The mix of a train running at [speedKmh] over [surface], heard from
     * [cameraPerspective], in weather of [weatherHazardLevel] (per-mille: 0
     * calm, 1000 the worst storm). Speeds below zero are heard as a standstill,
     * above [JapanCorridorAudioSpec.SPEED_CEILING_KMH] as it; the weather is
     * held to `0..1000`, and is not heard underground.
     */
    fun evaluateMix(
        surface: CorridorTrackAcousticSurface,
        speedKmh: Int,
        cameraPerspective: CorridorCameraPerspective,
        weatherHazardLevel: Int,
    ): CorridorAudioMixFrame {
        val profile = surface.profile
        val camera = cameraPerspective.transmission
        val speed = clamp(speedKmh, 0..JapanCorridorAudioSpec.SPEED_CEILING_KMH)
        val weather = if (surface.isOpenAir) clamp(weatherHazardLevel, JapanCorridorAudioSpec.PER_MILLE_RANGE) else 0
        val fraction = speedFractionPerMille(speed = speed, reference = profile.referenceSpeedKmh)

        // The wheels: nothing standing, the floor just above it, rising to the full level at the reference speed.
        val rolling = if (speed == 0) {
            0
        } else {
            profile.rollingFloorPerMille +
                (profile.rollingFullPerMille - profile.rollingFloorPerMille) * fraction / 1_000
        }

        // The motors and auxiliaries hum even standing.
        val motor = profile.motorIdlePerMille +
            (profile.motorFullPerMille - profile.motorIdlePerMille) * fraction / 1_000

        // The structure rings only under a moving train.
        val bridge = if (speed == 0) 0 else profile.bridgeResonanceFullPerMille * fraction / 1_000

        // The wind: none up to its onset speed, then rising to the full rush at the reference speed; a storm adds up to half again.
        val windFraction = if (speed <= profile.windOnsetKmh) {
            0
        } else {
            min(1_000, (speed - profile.windOnsetKmh) * 1_000 / (profile.referenceSpeedKmh - profile.windOnsetKmh))
        }
        val calmWind = profile.windFullPerMille * windFraction / 1_000
        val wind = min(1_000, calmWind * (1_000 + weather / 2) / 1_000)

        // Rain keeps people in and dulls the city, and the high notes.
        val ambient = profile.ambientCityPerMille * (1_000 - weather * 2 / 5) / 1_000
        val lowPass = profile.lowPassCutoffHz * (1_000 - weather * 3 / 20) / 1_000

        return CorridorAudioMixFrame.create(
            rollingNoiseGainPerMille = scaled(rolling, camera.rollingPerMille),
            motorTractionGainPerMille = scaled(motor, camera.motorPerMille),
            bridgeResonancePerMille = scaled(bridge, camera.bridgePerMille),
            tunnelReverbPerMille = scaled(profile.reverbPerMille, camera.reverbPerMille),
            lowPassCutoffHz = clamp(scaled(lowPass, camera.lowPassPerMille), CorridorAudioMixFrame.LOW_PASS_RANGE),
            windRushGainPerMille = scaled(wind, camera.windPerMille),
            ambientCityGainPerMille = scaled(ambient, camera.ambientPerMille),
        ) ?: error("JapanCorridorAudioEngine: $surface made a frame out of range")
    }

    /**
     * How strongly the pressure pulse is felt as a train runs into a long
     * tunnel at [speedKmh], per-mille: nothing below 120 km/h or on any other
     * structure, the full pulse at 300 km/h.
     */
    fun tunnelEntryPulsePerMille(
        surface: CorridorTrackAcousticSurface,
        speedKmh: Int,
        cameraPerspective: CorridorCameraPerspective,
    ): Int {
        if (surface != CorridorTrackAcousticSurface.LONG_TUNNEL) return 0
        val speed = clamp(speedKmh, 0..JapanCorridorAudioSpec.SPEED_CEILING_KMH)
        if (speed <= TUNNEL_PULSE_ONSET_KMH) return 0
        val pulse = min(1_000, (speed - TUNNEL_PULSE_ONSET_KMH) * 1_000 / (300 - TUNNEL_PULSE_ONSET_KMH))
        return scaled(pulse, cameraPerspective.transmission.tunnelPulsePerMille)
    }

    /**
     * The beat a structure gives the running sound, milliseconds between beats:
     * on ballast, the rail joints of 25 m rails (`90_000 / km/h`); in the street,
     * the tram's gong at the crossings, quicker as it speeds up; `null` standing
     * or on welded and slab track.
     */
    fun rhythmIntervalMilliseconds(surface: CorridorTrackAcousticSurface, speedKmh: Int): Int? {
        val speed = clamp(speedKmh, 0..JapanCorridorAudioSpec.SPEED_CEILING_KMH)
        if (speed <= 0) return null
        return when (surface) {
            CorridorTrackAcousticSurface.BALLAST_OPEN -> 90_000 / speed
            CorridorTrackAcousticSurface.STREET_TRAMWAY -> 1_200 - min(speed, 40) * 10
            CorridorTrackAcousticSurface.SLAB_VIADUCT,
            CorridorTrackAcousticSurface.STEEL_TRUSS_BRIDGE,
            CorridorTrackAcousticSurface.LONG_TUNNEL,
            CorridorTrackAcousticSurface.UNDERGROUND_METRO,
            -> null
        }
    }

    // region Ducking

    /**
     * The gain, per-mille, a sound of [priority] plays at while sounds of
     * [active] play: full when none is above it, otherwise turned down by how
     * far above it the loudest-ranked one is. A safety alarm is never turned down.
     */
    fun duckingGainPerMille(priority: CorridorAudioPriority, active: List<CorridorAudioPriority>): Int {
        val top = active.maxOrNull() ?: return duckingTable[0]
        if (top <= priority) return duckingTable[0]
        return duckingTable[min(top.rawValue - priority.rawValue, duckingTable.size - 1)]
    }

    /** [requests] in the order they are mixed, the highest-ranked first, requests of one rank in the order given. */
    fun mixOrder(requests: List<CorridorAudioPriority>): List<CorridorAudioPriority> =
        requests.withIndex()
            .sortedWith(compareByDescending<IndexedValue<CorridorAudioPriority>> { it.value.rawValue }.thenBy { it.index })
            .map { it.value }

    // endregion

    // region Arithmetic

    /** [speed] as a share of [reference], per-mille, at most 1000. */
    internal fun speedFractionPerMille(speed: Int, reference: Int): Int =
        min(1_000, speed * 1_000 / reference)

    /** [value] scaled by [perMille], rounding down. */
    internal fun scaled(value: Int, perMille: Int): Int =
        value * perMille / 1_000

    internal fun clamp(value: Int, range: IntRange): Int =
        min(max(value, range.first), range.last)

    // endregion
}
