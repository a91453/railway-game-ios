// Decision 2264: 48 kHz railway soundscape Wave 1 pure integer & permille
// stateless solver (`RailSoundscapeWave1Engine`).
//
// Whole integers only (`Int64`, `Int`, `UInt64`), truncation toward zero on
// non-negative dividends, zero floating-point types, and zero mutable state.
// Given vehicle speed (km/h), vehicle class, camera view, distance (m), and
// environment flags (tunnel, viaduct, platform), outputs deterministic track
// gains in permille (`0...1_000`), low-pass cutoff (Hz), tunnel/structure
// early reflections and reverb decay (ms and 48 kHz samples), speed-of-sound
// propagation delay (ms and 48 kHz samples), and original arrival chime routing.
//
// Android mirrors this file 1:1 in `RailSoundscapeWave1Engine.kt`: change the
// two together.

public enum RailSoundscapeWave1Engine {
    private typealias S = RailSoundscapeWave1Spec

    // MARK: - Clamping & Distance / Propagation Helpers

    public static func clamp(_ value: Int64, min lower: Int64, max upper: Int64) -> Int64 {
        if value < lower { return lower }
        if value > upper { return upper }
        return value
    }

    /// Train exterior distance attenuation in permille (`0...1_000`):
    /// full (`1_000`) within `exteriorReferenceDistanceM`, inverse-distance
    /// decay in between, and hard silence (`0`) at and beyond `exteriorSilenceDistanceM`.
    public static func distanceAttenuationPermille(
        vehicleClass: RailSoundscapeVehicleClass,
        distanceM: Int64
    ) -> Int64 {
        let profile = S.vehicleProfile(for: vehicleClass)
        let d = clamp(distanceM, min: 0, max: S.maxDistanceM)
        if d <= profile.exteriorReferenceDistanceM { return S.permilleScale }
        if d >= profile.exteriorSilenceDistanceM { return 0 }
        return S.permilleScale * profile.exteriorReferenceDistanceM / d
    }

    /// Station platform ambience & arrival chime exterior distance attenuation in
    /// permille (`0...1_000`): full within `platformReferenceDistanceM`, linear
    /// rolloff to hard silence (`0`) at and beyond `platformSilenceDistanceM`.
    public static func platformDistanceAttenuationPermille(distanceM: Int64) -> Int64 {
        let d = clamp(distanceM, min: 0, max: S.maxDistanceM)
        if d <= S.platformReferenceDistanceM { return S.permilleScale }
        if d >= S.platformSilenceDistanceM { return 0 }
        return (S.platformSilenceDistanceM - d) * S.permilleScale / (S.platformSilenceDistanceM - S.platformReferenceDistanceM)
    }

    /// Acoustic speed-of-sound propagation delay in whole milliseconds (`343 m/s`).
    public static func propagationDelayMs(distanceM: Int64) -> Int64 {
        let d = clamp(distanceM, min: 0, max: S.maxDistanceM)
        return d * S.permilleScale / S.speedOfSoundMps
    }

    /// Acoustic speed-of-sound propagation delay in 48 kHz samples (`distanceM * 48_000 / 343`).
    public static func propagationDelaySamples48k(distanceM: Int64) -> Int64 {
        let d = clamp(distanceM, min: 0, max: S.maxDistanceM)
        return d * S.sampleRateHz / S.speedOfSoundMps
    }

    // MARK: - Stateless Frame Solver

    /// Evaluates one deterministic 48 kHz Wave 1 soundscape parameter frame.
    public static func solve(_ input: RailSoundscapeFrameInput) -> RailSoundscapeMixOutput {
        let profile = S.vehicleProfile(for: input.vehicleClass)
        let camera = S.cameraProfile(for: input.cameraView)

        let speed = clamp(input.speedKmh, min: 0, max: S.maxSpeedKmh)
        let rawDistance = clamp(input.distanceM, min: 0, max: S.maxDistanceM)
        let effectiveDistance: Int64 = input.cameraView.isInterior ? 0 : rawDistance
        let effectiveViaduct = input.onViaduct && !input.inTunnel

        let trainAtten: Int64 = input.cameraView.isInterior
            ? S.permilleScale
            : distanceAttenuationPermille(vehicleClass: input.vehicleClass, distanceM: effectiveDistance)
        let platformAtten: Int64 = input.cameraView.isInterior
            ? S.permilleScale
            : platformDistanceAttenuationPermille(distanceM: effectiveDistance)

        let speedFraction = min(S.permilleScale, speed * S.permilleScale / profile.referenceSpeedKmh)

        // 1. Propulsion (VVVF traction or diesel idle/throttle).
        let rawPropulsion = profile.idlePropulsionPermille
            + (profile.fullPropulsionPermille - profile.idlePropulsionPermille) * speedFraction / S.permilleScale

        // 2. Rail rolling & low-frequency steel joint impact.
        var rawRailImpact: Int64 = 0
        if speed >= profile.rollingMinSpeedKmh {
            rawRailImpact = profile.rollingFloorPermille
                + (profile.rollingFullPermille - profile.rollingFloorPermille) * speedFraction / S.permilleScale
            if input.inTunnel {
                rawRailImpact = min(S.permilleScale, rawRailImpact * S.tunnelRollingBoostPermille / S.permilleScale)
            }
        }

        // 3. Aerodynamic wind shear.
        var rawWindShear: Int64 = 0
        if speed > profile.windOnsetSpeedKmh {
            let denom = max(1, profile.referenceSpeedKmh - profile.windOnsetSpeedKmh)
            let windFraction = min(S.permilleScale, (speed - profile.windOnsetSpeedKmh) * S.permilleScale / denom)
            rawWindShear = profile.windShearFullPermille * windFraction / S.permilleScale
            if input.inTunnel {
                rawWindShear = min(S.permilleScale, rawWindShear * S.tunnelWindBoostPermille / S.permilleScale)
            }
        }

        // 4. Elevated viaduct / deck resonance (suppressed when standing or inside a tunnel).
        let rawViaduct: Int64 = (effectiveViaduct && speed >= profile.rollingMinSpeedKmh)
            ? profile.viaductResonanceFullPermille * speedFraction / S.permilleScale
            : 0

        // 5. Platform concourse ambience and original arrival chime.
        let rawPlatformAmbience: Int64 = input.atPlatform ? S.platformAmbienceBasePermille : 0
        let rawChime: Int64
        if !input.atPlatform || speed >= S.chimeFadeOutSpeedKmh {
            rawChime = 0
        } else if speed <= S.chimeFullMaxSpeedKmh {
            rawChime = S.chimeBaseGainPermille
        } else {
            rawChime = S.chimeBaseGainPermille * (S.chimeFadeOutSpeedKmh - speed) / (S.chimeFadeOutSpeedKmh - S.chimeFullMaxSpeedKmh)
        }

        // 6. Camera transmission, spatial attenuation, aerial tunnel muffling, and silence floor gate.
        let muffle: Int64 = (input.inTunnel && input.cameraView == .exteriorAerial)
            ? S.tunnelAerialMuffleGainPermille
            : S.permilleScale

        let propulsion = finalizeTrack(raw: rawPropulsion, transmission: camera.propulsionTransmissionPermille, attenuation: trainAtten, muffle: muffle)
        let railImpact = finalizeTrack(raw: rawRailImpact, transmission: camera.railImpactTransmissionPermille, attenuation: trainAtten, muffle: muffle)
        let windShear = finalizeTrack(raw: rawWindShear, transmission: camera.windShearTransmissionPermille, attenuation: trainAtten, muffle: muffle)
        let viaductResonance = finalizeTrack(raw: rawViaduct, transmission: camera.viaductTransmissionPermille, attenuation: trainAtten, muffle: muffle)
        let platformAmbience = finalizeTrack(raw: rawPlatformAmbience, transmission: camera.platformAmbienceTransmissionPermille, attenuation: platformAtten, muffle: muffle)
        let arrivalChime = finalizeTrack(raw: rawChime, transmission: camera.chimeTransmissionPermille, attenuation: platformAtten, muffle: muffle)

        let tracks = [propulsion, railImpact, windShear, viaductResonance, platformAmbience, arrivalChime]
        var peak: Int64 = 0
        var sum: Int64 = 0
        for gain in tracks {
            if gain > peak { peak = gain }
            sum += gain
        }
        let master: Int64 = peak == 0 ? 0 : min(S.permilleScale, peak + (sum - peak) / 4)
        let isAudible = master > 0
        let activeChimeID: String? = arrivalChime > 0 ? profile.defaultChimeID : nil

        // 7. View-dependent low-pass filter cutoff (Hz).
        let rawLowPass: Int64
        if input.cameraView.isInterior {
            let baseInterior = input.cameraView == .cabInterior ? profile.cabLowPassHz : profile.saloonLowPassHz
            rawLowPass = input.inTunnel
                ? baseInterior * S.tunnelInteriorLowPassFactorPermille / S.permilleScale
                : baseInterior
        } else if input.inTunnel {
            rawLowPass = input.cameraView == .exteriorAerial
                ? S.tunnelAerialMuffleLowPassHz
                : min(profile.baseOpenAirLowPassHz, S.tunnelTracksideLowPassHz)
        } else {
            let scaledBase = profile.baseOpenAirLowPassHz * camera.exteriorLowPassFactorPermille / S.permilleScale
            let extraMeters = max(0, effectiveDistance - profile.exteriorReferenceDistanceM)
            let airLoss = extraMeters * S.airAbsorptionHzPerMeter
            rawLowPass = max(S.airAbsorptionMinLowPassHz, scaledBase - airLoss)
        }
        let lowPassCutoffHz = clamp(rawLowPass, min: S.lowPassMinHz, max: S.lowPassMaxHz)

        // 8. Early reflections (ms / 48 kHz samples), reverb wet (permille), and reverb decay (ms).
        let rawReverbWet: Int64
        let earlyReflectionDelayMs: Int64
        let reverbDecayMs: Int64
        if input.inTunnel && input.cameraView == .exteriorAerial {
            rawReverbWet = S.tunnelAerialReverbWetPermille
            earlyReflectionDelayMs = S.tunnelAerialEarlyReflectionMs
            reverbDecayMs = S.tunnelAerialReverbDecayMs
        } else if input.inTunnel && input.atPlatform {
            rawReverbWet = S.undergroundPlatformReverbWetPermille * camera.reverbTransmissionPermille / S.permilleScale
            earlyReflectionDelayMs = S.undergroundPlatformEarlyReflectionMs
            reverbDecayMs = S.undergroundPlatformReverbDecayMs
        } else if input.inTunnel {
            rawReverbWet = S.tunnelTracksideReverbWetPermille * camera.reverbTransmissionPermille / S.permilleScale
            earlyReflectionDelayMs = S.tunnelEarlyReflectionMs
            reverbDecayMs = S.tunnelReverbDecayMs
        } else if input.atPlatform {
            let baseWet = effectiveViaduct
                ? (S.platformReverbWetPermille + S.viaductReverbWetPermille / 2)
                : S.platformReverbWetPermille
            rawReverbWet = baseWet * camera.reverbTransmissionPermille / S.permilleScale
            earlyReflectionDelayMs = S.platformEarlyReflectionMs
            reverbDecayMs = S.platformReverbDecayMs
        } else if effectiveViaduct {
            rawReverbWet = S.viaductReverbWetPermille * camera.reverbTransmissionPermille / S.permilleScale
            earlyReflectionDelayMs = S.viaductEarlyReflectionMs
            reverbDecayMs = S.viaductReverbDecayMs
        } else {
            rawReverbWet = 0
            earlyReflectionDelayMs = 0
            reverbDecayMs = 0
        }
        let reverbWetPermille = clamp(rawReverbWet, min: 0, max: S.permilleScale)
        let earlyReflectionSamples48k = earlyReflectionDelayMs * S.samplesPerMs

        // 9. Speed-of-sound propagation delay (0 ms inside train, distance-coupled outside).
        let delayMs = propagationDelayMs(distanceM: effectiveDistance)
        let delaySamples48k = propagationDelaySamples48k(distanceM: effectiveDistance)

        return RailSoundscapeMixOutput(
            vehicleClass: input.vehicleClass,
            cameraView: input.cameraView,
            effectiveSpeedKmh: speed,
            effectiveDistanceM: effectiveDistance,
            isAudible: isAudible,
            propulsionGainPermille: propulsion,
            railImpactGainPermille: railImpact,
            windShearGainPermille: windShear,
            viaductResonanceGainPermille: viaductResonance,
            platformAmbienceGainPermille: platformAmbience,
            arrivalChimeGainPermille: arrivalChime,
            masterGainPermille: master,
            distanceAttenuationPermille: trainAtten,
            lowPassCutoffHz: lowPassCutoffHz,
            reverbWetPermille: reverbWetPermille,
            earlyReflectionDelayMs: earlyReflectionDelayMs,
            earlyReflectionSamples48k: earlyReflectionSamples48k,
            reverbDecayMs: reverbDecayMs,
            propagationDelayMs: delayMs,
            propagationDelaySamples48k: delaySamples48k,
            activeChimeID: activeChimeID
        )
    }

    private static func finalizeTrack(
        raw: Int64,
        transmission: Int64,
        attenuation: Int64,
        muffle: Int64
    ) -> Int64 {
        let afterCamera = raw * transmission / S.permilleScale
        let afterDistance = afterCamera * attenuation / S.permilleScale
        let afterMuffle = afterDistance * muffle / S.permilleScale
        let clamped = clamp(afterMuffle, min: 0, max: S.permilleScale)
        return clamped < S.silenceGainFloorPermille ? 0 : clamped
    }

    // MARK: - 48 kHz Original Chime Schedule Expansion

    /// Expands an original chime sequence into sample-accurate 48 kHz note events,
    /// returning `nil` if `chimeID` is unknown or contains an out-of-range MIDI pitch.
    public static func chimeSchedule48k(chimeID: String) -> [RailSoundscapeChimeEvent48k]? {
        guard let sequence = S.chimeSequence(id: chimeID) else { return nil }
        var events: [RailSoundscapeChimeEvent48k] = []
        events.reserveCapacity(sequence.notes.count)
        for note in sequence.notes {
            guard let freqHz = S.midiFrequencyHz(for: note.midiNote) else { return nil }
            events.append(RailSoundscapeChimeEvent48k(
                midiNote: note.midiNote,
                frequencyHz: freqHz,
                startSample48k: max(0, note.onsetMs) * S.samplesPerMs,
                durationSamples48k: max(0, note.durationMs) * S.samplesPerMs,
                velocityPermille: clamp(note.velocityPermille, min: 0, max: S.permilleScale)
            ))
        }
        return events
    }

    // MARK: - Canonical Verification Text & Corpus Digest

    public static func canonicalSummary(for output: RailSoundscapeMixOutput) -> String {
        "v=\(output.vehicleClass.rawValue)|cam=\(output.cameraView.rawValue)|spd=\(output.effectiveSpeedKmh)|d=\(output.effectiveDistanceM)|aud=\(output.isAudible ? "true" : "false")"
            + "|prop=\(output.propulsionGainPermille)|rail=\(output.railImpactGainPermille)|wind=\(output.windShearGainPermille)|viad=\(output.viaductResonanceGainPermille)|plat=\(output.platformAmbienceGainPermille)|chime=\(output.arrivalChimeGainPermille)|mst=\(output.masterGainPermille)"
            + "|atten=\(output.distanceAttenuationPermille)|lp=\(output.lowPassCutoffHz)|wet=\(output.reverbWetPermille)|er=\(output.earlyReflectionDelayMs):\(output.earlyReflectionSamples48k)|dec=\(output.reverbDecayMs)"
            + "|del=\(output.propagationDelayMs):\(output.propagationDelaySamples48k)|cid=\(output.activeChimeID ?? "-")"
    }

    public static func answer(_ worked: RailSoundscapeStandardCase) -> String {
        canonicalSummary(for: solve(worked.input))
    }

    /// Evaluates every standard case and returns any mismatch descriptions; empty means all match.
    public static func verifyAllCases(_ cases: [RailSoundscapeStandardCase] = RailSoundscapeWave1Spec.cases) -> [String] {
        var mismatches: [String] = []
        for worked in cases {
            let actual = answer(worked)
            if actual != worked.expected {
                mismatches.append("\(worked.id): text mismatch")
            } else if S.fnv1a64(actual) != worked.digest {
                mismatches.append("\(worked.id): digest mismatch")
            }
        }
        return mismatches
    }

    /// FNV-1a 64 digest across all cases' canonical summaries, each terminated by `\n`.
    public static func casesCorpusDigest(_ cases: [RailSoundscapeStandardCase] = RailSoundscapeWave1Spec.cases) -> UInt64 {
        var buffer = ""
        for worked in cases {
            buffer += answer(worked)
            buffer += "\n"
        }
        return S.fnv1a64(buffer)
    }
}
