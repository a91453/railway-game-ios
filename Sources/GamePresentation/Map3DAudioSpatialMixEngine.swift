import Foundation

// Decision 1517 (MAP3D-AUDIO-SPATIAL-MIX-OCCLUSION-SPEC): the integer
// formulas of ``Map3DAudioSpatialMixRegistry``. Every step divides with
// truncation towards zero on non-negative integers, so the same inputs give
// the same permille, hertz and tenths of a decibel on every device and in
// `tools/map3d-preview/audio_spatial_mix_audit.py`, which repeats each
// formula below line for line.

private typealias R = Map3DAudioSpatialMixRegistry

/// Distance, speed and bridge for one source, before the environment.
public struct Map3DAudioSpatialGain: Sendable, Equatable, Codable {
    public let distanceGainPermille: Int
    public let speedFactorPermille: Int
    public let bridgeBoostPermille: Int
    public let spatialGainPermille: Int
}

/// What the environment does to one source as the camera hears it.
public struct Map3DAcousticFilter: Sendable, Equatable, Codable {
    public let lowPassCutoffHz: Int
    public let reverbWetPermille: Int
    /// Factor on the spatial gain (1,000 unless muffled).
    public let gainPermille: Int
}

/// One voice worked out: its rank, every intermediate value and its final gain.
public struct Map3DAudioVoiceResult: Sendable, Equatable, Codable {
    public let input: Map3DAudioVoiceInput
    public let priority: Int
    public let spatial: Map3DAudioSpatialGain
    public let filter: Map3DAcousticFilter
    /// Gain after the environment, before ducking.
    public let finalGainPermille: Int

    public var sourceID: String { input.sourceID }
    public var category: Map3DAudioSourceCategory { input.category }
    public var distanceM: Int { input.distanceM }
}

/// One voice that won a slot, with its gain after ducking.
public struct Map3DAudioActiveVoice: Sendable, Equatable, Codable {
    public let result: Map3DAudioVoiceResult
    public let mixedGainPermille: Int
    public let attenuationDeciDb: Int
}

/// A device's mix of many voices.
public struct Map3DAudioMixResult: Sendable, Equatable, Codable {
    public let tier: Map3DAudioDeviceTier
    public let maxActiveVoices: Int
    public let voiceCount: Int
    /// Audible voices in rank order, the first `maxActiveVoices` of them playing.
    public let active: [Map3DAudioActiveVoice]
    /// Audible voices that lost their slot, in rank order.
    public let culled: [Map3DAudioVoiceResult]
    /// Voices at 0 permille, in rank order; they never take a slot.
    public let silent: [Map3DAudioVoiceResult]
    public let duckingActive: Bool
    /// Factor on the background music: 650 while ducked, 1,000 otherwise.
    public let bgmDuckPermille: Int

    public var audibleCount: Int { active.count + culled.count }
}

public enum Map3DAudioSpatialMixEngine {
    // MARK: 1. Distance, speed and bridge

    /// Full at the reference distance and nearer, 0 beyond the last
    /// audible metre, linear or inverse in between.
    public static func distanceGainPermille(category: Map3DAudioSourceCategory, distanceM: Int) -> Int {
        let profile = R.source(category)
        let distance = max(0, distanceM)
        if distance <= profile.refDistanceM { return R.gainCeilingPermille }
        if distance > profile.maxAudibleDistanceM { return 0 }
        switch profile.rolloff {
        case .linear:
            return R.gainCeilingPermille * (profile.maxAudibleDistanceM - distance) / (profile.maxAudibleDistanceM - profile.refDistanceM)
        case .inverse:
            return R.gainCeilingPermille * profile.refDistanceM / distance
        }
    }

    /// 1,000 for a source speed does not scale; otherwise 0 below the
    /// minimum speed, then rising evenly from the stationary floor to
    /// 1,000 at full speed.
    public static func speedFactorPermille(category: Map3DAudioSourceCategory, speedKmh: Int) -> Int {
        let profile = R.source(category)
        let speed = max(0, speedKmh)
        if profile.fullSpeedKmh == 0 { return R.gainCeilingPermille }
        if speed < profile.minSpeedKmh { return 0 }
        let floor = profile.stationaryFloorPermille
        return floor + (R.gainCeilingPermille - floor) * min(speed, profile.fullSpeedKmh) / profile.fullSpeedKmh
    }

    /// Distance times speed, plus the steel bridge's rumble for a train's
    /// motor and rolling sound that is heard at all, capped at 1,000.
    public static func spatialGain(category: Map3DAudioSourceCategory, distanceM: Int, speedKmh: Int, sourceEnvironment: Map3DAcousticEnvironment) -> Map3DAudioSpatialGain {
        let distanceGain = distanceGainPermille(category: category, distanceM: distanceM)
        let speedFactor = speedFactorPermille(category: category, speedKmh: speedKmh)
        let scaled = distanceGain * speedFactor / R.gainCeilingPermille
        let isRollingStock = category == .tractionMotor || category == .railJointRoll
        let boost = sourceEnvironment == .steelBridge && isRollingStock && scaled > 0 ? R.bridgeResonanceBoostPermille : 0
        let spatial = boost > 0 ? min(R.gainCeilingPermille, scaled + boost) : scaled
        return Map3DAudioSpatialGain(distanceGainPermille: distanceGain, speedFactorPermille: speedFactor, bridgeBoostPermille: boost, spatialGainPermille: spatial)
    }

    // MARK: 2. Tunnel, underground and buildings

    /// Both enclosed: reverb and a closed-in cutoff. One enclosed and the
    /// other not: muffled and quieter. Both outside: the cutoff falls
    /// with each building on the line of sight down to its floor, and the
    /// camera's surroundings add their reverb.
    public static func acousticFilter(source: Map3DAcousticEnvironment, listener: Map3DAcousticEnvironment, occludingBuildings: Int) -> Map3DAcousticFilter {
        let sourceEnclosed = R.environment(source).isEnclosed
        let listenerEnclosed = R.environment(listener).isEnclosed
        if sourceEnclosed && listenerEnclosed {
            return Map3DAcousticFilter(lowPassCutoffHz: R.enclosedLowPassHz, reverbWetPermille: R.enclosedReverbWetPermille, gainPermille: R.gainCeilingPermille)
        }
        if sourceEnclosed != listenerEnclosed {
            return Map3DAcousticFilter(lowPassCutoffHz: R.muffledLowPassHz, reverbWetPermille: 0, gainPermille: R.muffledGainPermille)
        }
        let buildings = max(0, occludingBuildings)
        let cutoff = max(R.occlusionFloorHz, R.openAirLowPassHz - R.occlusionStepHz * buildings)
        return Map3DAcousticFilter(lowPassCutoffHz: cutoff, reverbWetPermille: R.environment(listener).openReverbWetPermille, gainPermille: R.gainCeilingPermille)
    }

    // MARK: Decibels

    /// Attenuation of a gain in tenths of a decibel, 0 at full and -600
    /// (-60.0 dB) at 1 permille and below: the whole decibel from
    /// ``Map3DAudioSpatialMixRegistry/decibelTablePpm``, the tenths
    /// interpolated in integers and truncated.
    public static func attenuationDeciDb(gainPermille: Int) -> Int {
        if gainPermille >= R.gainCeilingPermille { return 0 }
        if gainPermille <= 0 { return R.silenceDeciDb }
        let table = R.decibelTablePpm
        let ppm = gainPermille * 1_000
        if ppm <= table[table.count - 1] { return R.silenceDeciDb }
        var step = 0
        while table[step + 1] >= ppm { step += 1 }
        let upper = table[step]
        let lower = table[step + 1]
        return -(10 * step + 10 * (upper - ppm) / (upper - lower))
    }

    /// `-12.3` for -123, `0.0` for 0.
    public static func formatDeciDb(_ value: Int) -> String {
        if value == 0 { return "0.0" }
        let magnitude = value < 0 ? -value : value
        return (value < 0 ? "-" : "") + "\(magnitude / 10).\(magnitude % 10)"
    }

    // MARK: One voice

    public static func priority(category: Map3DAudioSourceCategory, isFollowedTrain: Bool) -> Int {
        let base = R.source(category).priority
        return isFollowedTrain ? max(base, R.followedTrainPriority) : base
    }

    public static func evaluate(_ voice: Map3DAudioVoiceInput) -> Map3DAudioVoiceResult {
        let spatial = spatialGain(category: voice.category, distanceM: voice.distanceM, speedKmh: voice.speedKmh, sourceEnvironment: voice.sourceEnvironment)
        let filter = acousticFilter(source: voice.sourceEnvironment, listener: voice.listenerEnvironment, occludingBuildings: voice.occludingBuildings)
        let final = spatial.spatialGainPermille * filter.gainPermille / R.gainCeilingPermille
        return Map3DAudioVoiceResult(input: voice, priority: priority(category: voice.category, isFollowedTrain: voice.isFollowedTrain), spatial: spatial, filter: filter, finalGainPermille: final)
    }

    // MARK: 3. Voice pool and ducking

    /// Higher rank first, then nearer, then the smaller id by its UTF-8 bytes.
    public static func precedes(_ lhs: Map3DAudioVoiceResult, _ rhs: Map3DAudioVoiceResult) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        if lhs.distanceM != rhs.distanceM { return lhs.distanceM < rhs.distanceM }
        return lhs.sourceID.utf8.lexicographicallyPrecedes(rhs.sourceID.utf8)
    }

    /// A chime, announcement or horn at 500 permille or louder ducks the bed.
    public static func isDuckTrigger(category: Map3DAudioSourceCategory, gainPermille: Int) -> Bool {
        return (category == .stationChimeTTS || category == .hornWhistle) && gainPermille >= R.duckTriggerPermille
    }

    /// Ranks the audible voices, keeps the device's quota, and ducks the
    /// ambience and the music when a kept chime, announcement or horn is
    /// loud enough.
    public static func mix(_ voices: [Map3DAudioVoiceInput], tier: Map3DAudioDeviceTier) -> Map3DAudioMixResult {
        let results = voices.map(evaluate)
        let audible = results.filter { $0.finalGainPermille > 0 }.sorted(by: precedes)
        let silent = results.filter { $0.finalGainPermille <= 0 }.sorted(by: precedes)
        let limit = R.maxActiveVoices(tier)
        let kept = Array(audible.prefix(limit))
        let culled = Array(audible.dropFirst(limit))
        let duck = kept.contains { isDuckTrigger(category: $0.category, gainPermille: $0.finalGainPermille) }
        let active = kept.map { result -> Map3DAudioActiveVoice in
            let mixed = duck && result.category == .ambientCityNature ? result.finalGainPermille * R.duckGainPermille / R.gainCeilingPermille : result.finalGainPermille
            return Map3DAudioActiveVoice(result: result, mixedGainPermille: mixed, attenuationDeciDb: attenuationDeciDb(gainPermille: mixed))
        }
        return Map3DAudioMixResult(tier: tier, maxActiveVoices: limit, voiceCount: results.count, active: active, culled: culled, silent: silent, duckingActive: duck, bgmDuckPermille: duck ? R.duckGainPermille : R.gainCeilingPermille)
    }

    // MARK: 4. Verification text

    public static func line(for result: Map3DAudioVoiceResult) -> String {
        let voice = result.input
        let spatial = result.spatial
        let filter = result.filter
        return "voice \(voice.sourceID) \(voice.category.rawValue) p=\(result.priority) d=\(voice.distanceM)m v=\(voice.speedKmh)kmh "
            + "env=\(voice.sourceEnvironment.rawValue)>\(voice.listenerEnvironment.rawValue) occ=\(voice.occludingBuildings) "
            + "dist=\(spatial.distanceGainPermille)‰ speed=\(spatial.speedFactorPermille)‰ bridge=+\(spatial.bridgeBoostPermille)‰ "
            + "spatial=\(spatial.spatialGainPermille)‰ lp=\(filter.lowPassCutoffHz)Hz wet=\(filter.reverbWetPermille)‰ "
            + "occl=\(filter.gainPermille)‰ gain=\(result.finalGainPermille)‰ att=\(formatDeciDb(attenuationDeciDb(gainPermille: result.finalGainPermille)))dB"
    }

    public static func lines(for mix: Map3DAudioMixResult) -> [String] {
        var lines = [
            "mix tier=\(mix.tier.rawValue) max=\(mix.maxActiveVoices) voices=\(mix.voiceCount) audible=\(mix.audibleCount) "
                + "silent=\(mix.silent.count) active=\(mix.active.count) culled=\(mix.culled.count) "
                + "duck=\(mix.duckingActive ? "on" : "off") bgm=\(mix.bgmDuckPermille)‰",
        ]
        for (index, voice) in mix.active.enumerated() {
            let number = index + 1 < 10 ? "0\(index + 1)" : "\(index + 1)"
            let result = voice.result
            lines.append("#\(number) p=\(result.priority) \(result.sourceID) \(result.category.rawValue) d=\(result.distanceM)m "
                + "gain=\(voice.mixedGainPermille)‰ att=\(formatDeciDb(voice.attenuationDeciDb))dB "
                + "lp=\(result.filter.lowPassCutoffHz)Hz wet=\(result.filter.reverbWetPermille)‰")
        }
        let culled = mix.culled.map(\.sourceID).joined(separator: ",")
        let silent = mix.silent.map(\.sourceID).joined(separator: ",")
        lines.append("culled=" + (culled.isEmpty ? "-" : culled))
        lines.append("silent=" + (silent.isEmpty ? "-" : silent))
        return lines
    }

    /// The text a verification case prints, or nil when one of its voices
    /// cannot be read or a mix case names no device.
    public static func lines(for verificationCase: Map3DAudioVerificationCase) -> [String]? {
        var voices: [Map3DAudioVoiceInput] = []
        for spec in verificationCase.voices {
            guard let voice = Map3DAudioVoiceInput(spec: spec) else { return nil }
            voices.append(voice)
        }
        switch verificationCase.kind {
        case .voice:
            return voices.map { line(for: evaluate($0)) }
        case .mix:
            guard let tier = verificationCase.deviceTier else { return nil }
            return lines(for: mix(voices, tier: tier))
        }
    }

    /// Every case whose printed text differs from the registry's, as
    /// `id: reason`; empty when the engine and the registry agree.
    public static func verifyAllCases(_ cases: [Map3DAudioVerificationCase] = Map3DAudioSpatialMixRegistry.verificationCases) -> [String] {
        var problems: [String] = []
        for verificationCase in cases {
            guard let got = lines(for: verificationCase) else {
                problems.append("\(verificationCase.id): cannot be read")
                continue
            }
            if got != verificationCase.expected {
                let index = zip(got, verificationCase.expected).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(got.count, verificationCase.expected.count)
                problems.append("\(verificationCase.id): differs at line \(index + 1)")
            }
        }
        return problems
    }

    /// FNV-1a 64 of every expected line, each followed by a newline; the
    /// audit script pins the same number.
    public static func caseTextDigest(_ cases: [Map3DAudioVerificationCase] = Map3DAudioSpatialMixRegistry.verificationCases) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for verificationCase in cases {
            for text in verificationCase.expected {
                for byte in text.utf8 {
                    value ^= UInt64(byte)
                    value = value &* 0x0000_0100_0000_01B3
                }
                value ^= 0x0A
                value = value &* 0x0000_0100_0000_01B3
            }
        }
        return value
    }
}
