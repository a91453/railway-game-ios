package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailSoundscapeWave1Spec as S

/*
 * Decision 2264: 48 kHz railway soundscape Wave 1 pure integer & permille
 * stateless solver, 1:1 mirror of iOS's
 * Sources/GamePresentation/RailSoundscapeWave1Engine.swift.
 *
 * Whole integers only (Long, Int, ULong), truncation toward zero on
 * non-negative dividends, zero floating-point types, and zero mutable state.
 * RailSoundscapeWave1EngineTest verifies bit-for-bit parity against the Swift
 * implementation and pins the Swift source hash.
 */

internal object RailSoundscapeWave1Engine {
    fun clamp(value: Long, min: Long, max: Long): Long {
        if (value < min) return min
        if (value > max) return max
        return value
    }

    /**
     * Train exterior distance attenuation in permille (0..1_000):
     * full (1_000) within exteriorReferenceDistanceM, inverse-distance decay in
     * between, and hard silence (0) at and beyond exteriorSilenceDistanceM.
     */
    fun distanceAttenuationPermille(
        vehicleClass: RailSoundscapeVehicleClass,
        distanceM: Long,
    ): Long {
        val profile = S.vehicleProfile(vehicleClass)
        val d = clamp(distanceM, 0L, S.MAX_DISTANCE_M)
        if (d <= profile.exteriorReferenceDistanceM) return S.PERMILLE_SCALE
        if (d >= profile.exteriorSilenceDistanceM) return 0L
        return S.PERMILLE_SCALE * profile.exteriorReferenceDistanceM / d
    }

    /**
     * Station platform ambience & arrival chime exterior distance attenuation
     * in permille (0..1_000): full within platformReferenceDistanceM, linear
     * rolloff to hard silence (0) at and beyond platformSilenceDistanceM.
     */
    fun platformDistanceAttenuationPermille(distanceM: Long): Long {
        val d = clamp(distanceM, 0L, S.MAX_DISTANCE_M)
        if (d <= S.PLATFORM_REFERENCE_DISTANCE_M) return S.PERMILLE_SCALE
        if (d >= S.PLATFORM_SILENCE_DISTANCE_M) return 0L
        return (S.PLATFORM_SILENCE_DISTANCE_M - d) * S.PERMILLE_SCALE /
            (S.PLATFORM_SILENCE_DISTANCE_M - S.PLATFORM_REFERENCE_DISTANCE_M)
    }

    /** Acoustic speed-of-sound propagation delay in whole milliseconds (343 m/s). */
    fun propagationDelayMs(distanceM: Long): Long {
        val d = clamp(distanceM, 0L, S.MAX_DISTANCE_M)
        return d * S.PERMILLE_SCALE / S.SPEED_OF_SOUND_MPS
    }

    /** Acoustic speed-of-sound propagation delay in 48 kHz samples (distanceM * 48_000 / 343). */
    fun propagationDelaySamples48k(distanceM: Long): Long {
        val d = clamp(distanceM, 0L, S.MAX_DISTANCE_M)
        return d * S.SAMPLE_RATE_HZ / S.SPEED_OF_SOUND_MPS
    }

    /** Evaluates one deterministic 48 kHz Wave 1 soundscape parameter frame. */
    fun solve(input: RailSoundscapeFrameInput): RailSoundscapeMixOutput {
        val profile = S.vehicleProfile(input.vehicleClass)
        val camera = S.cameraProfile(input.cameraView)

        val speed = clamp(input.speedKmh, 0L, S.MAX_SPEED_KMH)
        val rawDistance = clamp(input.distanceM, 0L, S.MAX_DISTANCE_M)
        val effectiveDistance = if (input.cameraView.isInterior) 0L else rawDistance
        val effectiveViaduct = input.onViaduct && !input.inTunnel

        val trainAtten = if (input.cameraView.isInterior) {
            S.PERMILLE_SCALE
        } else {
            distanceAttenuationPermille(input.vehicleClass, effectiveDistance)
        }
        val platformAtten = if (input.cameraView.isInterior) {
            S.PERMILLE_SCALE
        } else {
            platformDistanceAttenuationPermille(effectiveDistance)
        }

        val speedFraction = minOf(S.PERMILLE_SCALE, speed * S.PERMILLE_SCALE / profile.referenceSpeedKmh)

        // 1. Propulsion (VVVF traction or diesel idle/throttle).
        val rawPropulsion = profile.idlePropulsionPermille +
            (profile.fullPropulsionPermille - profile.idlePropulsionPermille) * speedFraction / S.PERMILLE_SCALE

        // 2. Rail rolling & low-frequency steel joint impact.
        var rawRailImpact = 0L
        if (speed >= profile.rollingMinSpeedKmh) {
            rawRailImpact = profile.rollingFloorPermille +
                (profile.rollingFullPermille - profile.rollingFloorPermille) * speedFraction / S.PERMILLE_SCALE
            if (input.inTunnel) {
                rawRailImpact = minOf(S.PERMILLE_SCALE, rawRailImpact * S.TUNNEL_ROLLING_BOOST_PERMILLE / S.PERMILLE_SCALE)
            }
        }

        // 3. Aerodynamic wind shear.
        var rawWindShear = 0L
        if (speed > profile.windOnsetSpeedKmh) {
            val denom = maxOf(1L, profile.referenceSpeedKmh - profile.windOnsetSpeedKmh)
            val windFraction = minOf(S.PERMILLE_SCALE, (speed - profile.windOnsetSpeedKmh) * S.PERMILLE_SCALE / denom)
            rawWindShear = profile.windShearFullPermille * windFraction / S.PERMILLE_SCALE
            if (input.inTunnel) {
                rawWindShear = minOf(S.PERMILLE_SCALE, rawWindShear * S.TUNNEL_WIND_BOOST_PERMILLE / S.PERMILLE_SCALE)
            }
        }

        // 4. Elevated viaduct / deck resonance (suppressed when standing or inside a tunnel).
        val rawViaduct = if (effectiveViaduct && speed >= profile.rollingMinSpeedKmh) {
            profile.viaductResonanceFullPermille * speedFraction / S.PERMILLE_SCALE
        } else {
            0L
        }

        // 5. Platform concourse ambience and original arrival chime.
        val rawPlatformAmbience = if (input.atPlatform) S.PLATFORM_AMBIENCE_BASE_PERMILLE else 0L
        val rawChime = when {
            !input.atPlatform || speed >= S.CHIME_FADE_OUT_SPEED_KMH -> 0L
            speed <= S.CHIME_FULL_MAX_SPEED_KMH -> S.CHIME_BASE_GAIN_PERMILLE
            else -> S.CHIME_BASE_GAIN_PERMILLE * (S.CHIME_FADE_OUT_SPEED_KMH - speed) /
                (S.CHIME_FADE_OUT_SPEED_KMH - S.CHIME_FULL_MAX_SPEED_KMH)
        }

        // 6. Camera transmission, spatial attenuation, aerial tunnel muffling, and silence floor gate.
        val muffle = if (input.inTunnel && input.cameraView == RailSoundscapeCameraView.EXTERIOR_AERIAL) {
            S.TUNNEL_AERIAL_MUFFLE_GAIN_PERMILLE
        } else {
            S.PERMILLE_SCALE
        }

        val propulsion = finalizeTrack(rawPropulsion, camera.propulsionTransmissionPermille, trainAtten, muffle)
        val railImpact = finalizeTrack(rawRailImpact, camera.railImpactTransmissionPermille, trainAtten, muffle)
        val windShear = finalizeTrack(rawWindShear, camera.windShearTransmissionPermille, trainAtten, muffle)
        val viaductResonance = finalizeTrack(rawViaduct, camera.viaductTransmissionPermille, trainAtten, muffle)
        val platformAmbience = finalizeTrack(rawPlatformAmbience, camera.platformAmbienceTransmissionPermille, platformAtten, muffle)
        val arrivalChime = finalizeTrack(rawChime, camera.chimeTransmissionPermille, platformAtten, muffle)

        val tracks = longArrayOf(propulsion, railImpact, windShear, viaductResonance, platformAmbience, arrivalChime)
        var peak = 0L
        var sum = 0L
        for (gain in tracks) {
            if (gain > peak) peak = gain
            sum += gain
        }
        val master = if (peak == 0L) 0L else minOf(S.PERMILLE_SCALE, peak + (sum - peak) / 4L)
        val isAudible = master > 0L
        val activeChimeID = if (arrivalChime > 0L) profile.defaultChimeID else null

        // 7. View-dependent low-pass filter cutoff (Hz).
        val rawLowPass = when {
            input.cameraView.isInterior -> {
                val baseInterior = if (input.cameraView == RailSoundscapeCameraView.CAB_INTERIOR) {
                    profile.cabLowPassHz
                } else {
                    profile.saloonLowPassHz
                }
                if (input.inTunnel) {
                    baseInterior * S.TUNNEL_INTERIOR_LOW_PASS_FACTOR_PERMILLE / S.PERMILLE_SCALE
                } else {
                    baseInterior
                }
            }
            input.inTunnel -> {
                if (input.cameraView == RailSoundscapeCameraView.EXTERIOR_AERIAL) {
                    S.TUNNEL_AERIAL_MUFFLE_LOW_PASS_HZ
                } else {
                    minOf(profile.baseOpenAirLowPassHz, S.TUNNEL_TRACKSIDE_LOW_PASS_HZ)
                }
            }
            else -> {
                val scaledBase = profile.baseOpenAirLowPassHz * camera.exteriorLowPassFactorPermille / S.PERMILLE_SCALE
                val extraMeters = maxOf(0L, effectiveDistance - profile.exteriorReferenceDistanceM)
                val airLoss = extraMeters * S.AIR_ABSORPTION_HZ_PER_METER
                maxOf(S.AIR_ABSORPTION_MIN_LOW_PASS_HZ, scaledBase - airLoss)
            }
        }
        val lowPassCutoffHz = clamp(rawLowPass, S.LOW_PASS_MIN_HZ, S.LOW_PASS_MAX_HZ)

        // 8. Early reflections (ms / 48 kHz samples), reverb wet (permille), and reverb decay (ms).
        val rawReverbWet: Long
        val earlyReflectionDelayMs: Long
        val reverbDecayMs: Long
        when {
            input.inTunnel && input.cameraView == RailSoundscapeCameraView.EXTERIOR_AERIAL -> {
                rawReverbWet = S.TUNNEL_AERIAL_REVERB_WET_PERMILLE
                earlyReflectionDelayMs = S.TUNNEL_AERIAL_EARLY_REFLECTION_MS
                reverbDecayMs = S.TUNNEL_AERIAL_REVERB_DECAY_MS
            }
            input.inTunnel && input.atPlatform -> {
                rawReverbWet = S.UNDERGROUND_PLATFORM_REVERB_WET_PERMILLE * camera.reverbTransmissionPermille / S.PERMILLE_SCALE
                earlyReflectionDelayMs = S.UNDERGROUND_PLATFORM_EARLY_REFLECTION_MS
                reverbDecayMs = S.UNDERGROUND_PLATFORM_REVERB_DECAY_MS
            }
            input.inTunnel -> {
                rawReverbWet = S.TUNNEL_TRACKSIDE_REVERB_WET_PERMILLE * camera.reverbTransmissionPermille / S.PERMILLE_SCALE
                earlyReflectionDelayMs = S.TUNNEL_EARLY_REFLECTION_MS
                reverbDecayMs = S.TUNNEL_REVERB_DECAY_MS
            }
            input.atPlatform -> {
                val baseWet = if (effectiveViaduct) {
                    S.PLATFORM_REVERB_WET_PERMILLE + S.VIADUCT_REVERB_WET_PERMILLE / 2L
                } else {
                    S.PLATFORM_REVERB_WET_PERMILLE
                }
                rawReverbWet = baseWet * camera.reverbTransmissionPermille / S.PERMILLE_SCALE
                earlyReflectionDelayMs = S.PLATFORM_EARLY_REFLECTION_MS
                reverbDecayMs = S.PLATFORM_REVERB_DECAY_MS
            }
            effectiveViaduct -> {
                rawReverbWet = S.VIADUCT_REVERB_WET_PERMILLE * camera.reverbTransmissionPermille / S.PERMILLE_SCALE
                earlyReflectionDelayMs = S.VIADUCT_EARLY_REFLECTION_MS
                reverbDecayMs = S.VIADUCT_REVERB_DECAY_MS
            }
            else -> {
                rawReverbWet = 0L
                earlyReflectionDelayMs = 0L
                reverbDecayMs = 0L
            }
        }
        val reverbWetPermille = clamp(rawReverbWet, 0L, S.PERMILLE_SCALE)
        val earlyReflectionSamples48k = earlyReflectionDelayMs * S.SAMPLES_PER_MS

        // 9. Speed-of-sound propagation delay (0 ms inside train, distance-coupled outside).
        val delayMs = propagationDelayMs(effectiveDistance)
        val delaySamples48k = propagationDelaySamples48k(effectiveDistance)

        return RailSoundscapeMixOutput(
            vehicleClass = input.vehicleClass,
            cameraView = input.cameraView,
            effectiveSpeedKmh = speed,
            effectiveDistanceM = effectiveDistance,
            isAudible = isAudible,
            propulsionGainPermille = propulsion,
            railImpactGainPermille = railImpact,
            windShearGainPermille = windShear,
            viaductResonanceGainPermille = viaductResonance,
            platformAmbienceGainPermille = platformAmbience,
            arrivalChimeGainPermille = arrivalChime,
            masterGainPermille = master,
            distanceAttenuationPermille = trainAtten,
            lowPassCutoffHz = lowPassCutoffHz,
            reverbWetPermille = reverbWetPermille,
            earlyReflectionDelayMs = earlyReflectionDelayMs,
            earlyReflectionSamples48k = earlyReflectionSamples48k,
            reverbDecayMs = reverbDecayMs,
            propagationDelayMs = delayMs,
            propagationDelaySamples48k = delaySamples48k,
            activeChimeID = activeChimeID,
        )
    }

    private fun finalizeTrack(
        raw: Long,
        transmission: Long,
        attenuation: Long,
        muffle: Long,
    ): Long {
        val afterCamera = raw * transmission / S.PERMILLE_SCALE
        val afterDistance = afterCamera * attenuation / S.PERMILLE_SCALE
        val afterMuffle = afterDistance * muffle / S.PERMILLE_SCALE
        val clamped = clamp(afterMuffle, 0L, S.PERMILLE_SCALE)
        return if (clamped < S.SILENCE_GAIN_FLOOR_PERMILLE) 0L else clamped
    }

    /** Expands an original chime sequence into sample-accurate 48 kHz note events. */
    fun chimeSchedule48k(chimeID: String): List<RailSoundscapeChimeEvent48k>? {
        val sequence = S.chimeSequence(chimeID) ?: return null
        return sequence.notes.map { note ->
            val freqHz = S.midiFrequencyHz(note.midiNote) ?: return null
            RailSoundscapeChimeEvent48k(
                midiNote = note.midiNote,
                frequencyHz = freqHz,
                startSample48k = maxOf(0L, note.onsetMs) * S.SAMPLES_PER_MS,
                durationSamples48k = maxOf(0L, note.durationMs) * S.SAMPLES_PER_MS,
                velocityPermille = clamp(note.velocityPermille, 0L, S.PERMILLE_SCALE),
            )
        }
    }

    fun canonicalSummary(output: RailSoundscapeMixOutput): String =
        "v=${output.vehicleClass.rawValue}|cam=${output.cameraView.rawValue}|spd=${output.effectiveSpeedKmh}|d=${output.effectiveDistanceM}|aud=${if (output.isAudible) "true" else "false"}" +
            "|prop=${output.propulsionGainPermille}|rail=${output.railImpactGainPermille}|wind=${output.windShearGainPermille}|viad=${output.viaductResonanceGainPermille}|plat=${output.platformAmbienceGainPermille}|chime=${output.arrivalChimeGainPermille}|mst=${output.masterGainPermille}" +
            "|atten=${output.distanceAttenuationPermille}|lp=${output.lowPassCutoffHz}|wet=${output.reverbWetPermille}|er=${output.earlyReflectionDelayMs}:${output.earlyReflectionSamples48k}|dec=${output.reverbDecayMs}" +
            "|del=${output.propagationDelayMs}:${output.propagationDelaySamples48k}|cid=${output.activeChimeID ?: "-"}"

    fun answer(worked: RailSoundscapeStandardCase): String = canonicalSummary(solve(worked.input))

    fun verifyAllCases(cases: List<RailSoundscapeStandardCase> = S.cases): List<String> {
        val mismatches = mutableListOf<String>()
        for (worked in cases) {
            val actual = answer(worked)
            if (actual != worked.expected) {
                mismatches += "${worked.id}: text mismatch"
            } else if (S.fnv1a64(actual) != worked.digest) {
                mismatches += "${worked.id}: digest mismatch"
            }
        }
        return mismatches
    }

    fun casesCorpusDigest(cases: List<RailSoundscapeStandardCase> = S.cases): ULong {
        val buffer = buildString {
            for (worked in cases) {
                append(answer(worked)).append('\n')
            }
        }
        return S.fnv1a64(buffer)
    }
}
