import GameCore

// Decision 1495 (JAPAN-CORRIDOR-AUDIO-SCENES-SPEC): the mix engine over
// ``JapanCorridorAudioSpec``'s tables. Whole-number arithmetic only, every
// division rounding down, so a frame is the same on every device; the
// rules a frame always keeps:
//
// - standing still (0 km/h), no wheels, no structure ringing, no wind;
// - inside the train (cab or saloon), the low-pass cut-off is strictly
//   lower than beside the track, the body keeping the high notes out;
// - in a long tunnel, more reverberation than on any other structure, and
//   no sound of the city;
// - the faster the train, the louder (or as loud) its wheels and the wind.

/// Works out the mix of the corridor's sounds, and which sounds give way
/// to which.
public enum JapanCorridorAudioEngine {
    /// The mix of a train running at `speedKmh` over `surface`, heard from
    /// `cameraPerspective`, in weather of `weatherHazardLevel` (per-mille:
    /// 0 calm, 1000 the worst storm). Speeds below zero are heard as a
    /// standstill, above ``JapanCorridorAudioSpec/speedCeilingKmh`` as it;
    /// the weather is held to `0...1000`, and is not heard underground.
    public static func evaluateMix(
        surface: TrackAcousticSurface, speedKmh: Int, cameraPerspective: CorridorCameraPerspective,
        weatherHazardLevel: Int
    ) -> CorridorAudioMixFrame {
        let profile = surface.profile
        let camera = cameraPerspective.transmission
        let speed = clamp(speedKmh, 0...JapanCorridorAudioSpec.speedCeilingKmh)
        let weather = surface.isOpenAir ? clamp(weatherHazardLevel, JapanCorridorAudioSpec.perMilleRange) : 0
        let fraction = speedFractionPerMille(speed: speed, reference: profile.referenceSpeedKmh)

        // The wheels: nothing standing, the floor just above it, rising to
        // the full level at the reference speed.
        let rolling = speed == 0
            ? 0
            : profile.rollingFloorPerMille
                + (profile.rollingFullPerMille - profile.rollingFloorPerMille) * fraction / 1_000

        // The motors and auxiliaries hum even standing.
        let motor = profile.motorIdlePerMille
            + (profile.motorFullPerMille - profile.motorIdlePerMille) * fraction / 1_000

        // The structure rings only under a moving train.
        let bridge = speed == 0 ? 0 : profile.bridgeResonanceFullPerMille * fraction / 1_000

        // The wind: none up to its onset speed, then rising to the full
        // rush at the reference speed; a storm adds up to half again.
        let windFraction = speed <= profile.windOnsetKmh
            ? 0
            : min(1_000, (speed - profile.windOnsetKmh) * 1_000 / (profile.referenceSpeedKmh - profile.windOnsetKmh))
        let calmWind = profile.windFullPerMille * windFraction / 1_000
        let wind = min(1_000, calmWind * (1_000 + weather / 2) / 1_000)

        // Rain keeps people in and dulls the city, and the high notes.
        let ambient = profile.ambientCityPerMille * (1_000 - weather * 2 / 5) / 1_000
        let lowPass = profile.lowPassCutoffHz * (1_000 - weather * 3 / 20) / 1_000

        let mixed = CorridorAudioMixFrame(
            rollingNoiseGainPerMille: scaled(rolling, camera.rollingPerMille),
            motorTractionGainPerMille: scaled(motor, camera.motorPerMille),
            bridgeResonancePerMille: scaled(bridge, camera.bridgePerMille),
            tunnelReverbPerMille: scaled(profile.reverbPerMille, camera.reverbPerMille),
            lowPassCutoffHz: clamp(scaled(lowPass, camera.lowPassPerMille), CorridorAudioMixFrame.lowPassRange),
            windRushGainPerMille: scaled(wind, camera.windPerMille),
            ambientCityGainPerMille: scaled(ambient, camera.ambientPerMille)
        )
        guard let frame = mixed else { preconditionFailure("JapanCorridorAudioEngine: \(surface) made a frame out of range") }
        return frame
    }

    /// How strongly the pressure pulse is felt as a train runs into a long
    /// tunnel at `speedKmh`, per-mille: nothing below 120 km/h or on any
    /// other structure, the full pulse at 300 km/h.
    public static func tunnelEntryPulsePerMille(
        surface: TrackAcousticSurface, speedKmh: Int, cameraPerspective: CorridorCameraPerspective
    ) -> Int {
        guard surface == .longTunnel else { return 0 }
        let speed = clamp(speedKmh, 0...JapanCorridorAudioSpec.speedCeilingKmh)
        guard speed > tunnelPulseOnsetKmh else { return 0 }
        let pulse = min(1_000, (speed - tunnelPulseOnsetKmh) * 1_000 / (300 - tunnelPulseOnsetKmh))
        return scaled(pulse, cameraPerspective.transmission.tunnelPulsePerMille)
    }

    /// The speed below which a tunnel's portal makes no pulse, km/h.
    public static let tunnelPulseOnsetKmh = 120

    /// The beat a structure gives the running sound, milliseconds between
    /// beats: on ballast, the rail joints of 25 m rails (90 000 ÷ km/h);
    /// in the street, the tram's gong at the crossings, quicker as it
    /// speeds up; `nil` standing or on welded and slab track.
    public static func rhythmIntervalMilliseconds(surface: TrackAcousticSurface, speedKmh: Int) -> Int? {
        let speed = clamp(speedKmh, 0...JapanCorridorAudioSpec.speedCeilingKmh)
        guard speed > 0 else { return nil }
        switch surface {
        case .ballastOpen: return 90_000 / speed
        case .streetTramway: return 1_200 - min(speed, 40) * 10
        case .slabViaduct, .steelTrussBridge, .longTunnel, .undergroundMetro: return nil
        }
    }

    // MARK: Ducking

    /// How far a sound is turned down under one the given number of steps
    /// above it, per-mille: index 0 is no louder sound playing.
    public static let duckingTable: [Int] = [1_000, 500, 300, 150, 60]

    /// The gain, per-mille, a sound of `priority` plays at while sounds of
    /// `active` play: full when none is above it, otherwise turned down
    /// by how far above it the loudest-ranked one is. A safety alarm is
    /// never turned down.
    public static func duckingGainPerMille(for priority: CorridorAudioPriority, while active: [CorridorAudioPriority]) -> Int {
        guard let top = active.max(), top > priority else { return duckingTable[0] }
        return duckingTable[min(top.rawValue - priority.rawValue, duckingTable.count - 1)]
    }

    /// `requests` in the order they are mixed, the highest-ranked first,
    /// requests of one rank in the order given.
    public static func mixOrder(_ requests: [CorridorAudioPriority]) -> [CorridorAudioPriority] {
        requests.enumerated()
            .sorted { $0.element != $1.element ? $0.element > $1.element : $0.offset < $1.offset }
            .map(\.element)
    }

    // MARK: Arithmetic

    /// `speed` as a share of `reference`, per-mille, at most 1000.
    static func speedFractionPerMille(speed: Int, reference: Int) -> Int {
        min(1_000, speed * 1_000 / reference)
    }

    /// `value` scaled by `perMille`, rounding down.
    static func scaled(_ value: Int, _ perMille: Int) -> Int {
        value * perMille / 1_000
    }

    static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
