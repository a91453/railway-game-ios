import Foundation
import GameCore

// Decision 1968: what makes 1× sound fast. Four pure models, each a
// function of the train's speed and where it runs, and one small
// synthesizer that turns them into samples:
//
// - the 0.6 s blast of air as an opposing train sweeps past;
// - the beat of 25 m rails, locked to the ground covered, and the silence
//   of welded rail;
// - the wind, growing with the square of the speed, and how a tunnel or a
//   steel bridge rings under the train;
// - how each class of electric train's inverter sings.
//
// Every output is finite and held to its range, whatever goes in. Nothing
// here is part of the world or saved.

// MARK: - Rail joints

/// How the rails under the train are joined.
public enum TrackRailJointKind: String, CaseIterable, Hashable, Sendable {
    /// Standard 25 m rails, bolted end to end: ballasted track of ordinary
    /// lines.
    case jointed25m
    /// Continuously welded rail: high-speed lines, metros, viaducts,
    /// bridges and tunnels. No regular beat at all.
    case weldedCWR
}

/// Which two bogies the listener hears strike a joint.
public enum RailJointBogies: Hashable, Sendable {
    /// The two of one car, their centres 13.8 m apart.
    case withinCar
    /// The rear one of a car and the front one of the next, 6.2 m apart
    /// across the coupler.
    case acrossCoupler

    /// Between the two bogies' centres, in metres.
    public var spacingMetres: Double {
        switch self {
        case .withinCar: 13.8
        case .acrossCoupler: 6.2
        }
    }
}

/// One axle striking a rail joint, or a turnout's or expansion joint's gap.
public struct RailJointPulse: Hashable, Sendable {
    /// Which of the four beats: 0 and 1 the first bogie's axles, 2 and 3
    /// the second's; `nil` for the single dull blow of a marked gap.
    public let beat: Int?
    /// Where the train was, in metres along its way.
    public let distanceMetres: Double
    /// How hard, `0...1`: harder the faster.
    public let strength: Double
    /// How crisp, `0...1`: 0 a dull thud, 1 a sharp crack.
    public let brightness: Double
}

/// Beats out the rail joints a train crosses, locked to the ground it
/// covers rather than to a clock: standing there is no beat, and the same
/// ground gives the same beats whatever steps it is covered in.
public struct RailJointCadenceTracker: Hashable, Sendable {
    /// The length of a rail.
    public static let railMetres = 25.0
    /// Between a bogie's two axles.
    public static let axleSpacingMetres = 2.1
    /// Beats in each rail's length.
    public static let beatsPerRail = 4
    /// Where the first joint is, so that no beat falls on a whole rail's
    /// length, where rounding could move it either way.
    static let firstJointMetres = 4.0
    /// Farther than this in one step the train was moved, not run (another
    /// one is followed, a game was loaded): nothing beats.
    static let longestStepMetres = 200.0

    public let bogies: RailJointBogies
    /// The ground covered so far, in metres; `nil` before the first step.
    public private(set) var distanceMetres: Double?
    /// The number of the next beat, four to a rail.
    private var nextBeat = 0
    private var gapAhead = false

    public init(bogies: RailJointBogies = .withinCar) {
        self.bogies = bogies
    }

    /// The train is about to run over a turnout or an expansion joint: one
    /// dull blow at its next step.
    public mutating func markGap() {
        gapAhead = true
    }

    /// Runs on to `distance` metres at `speedKMH`, telling `strike` each
    /// beat on the way. Makes no array, for the audio thread.
    public mutating func advance(
        to distance: Double, speedKMH: Double, kind: TrackRailJointKind, strike: (RailJointPulse) -> Void
    ) {
        guard distance.isFinite, abs(distance) < 1e12 else { return }
        guard let last = distanceMetres, distance >= last, distance - last <= Self.longestStepMetres else {
            distanceMetres = distance
            nextBeat = firstBeat(after: distance)
            // Decision 1976: a gap marked before the train was moved is not
            // where it is now.
            gapAhead = false
            return
        }
        distanceMetres = distance
        let speed = SpeedAcousticEngine.finite(speedKMH)
        let moves = distance > last && speed > 0
        if gapAhead, moves {
            gapAhead = false
            strike(RailJointPulse(beat: nil, distanceMetres: distance,
                                  strength: 0.8 * Self.strength(atKMH: speed), brightness: 0.15))
        }
        while position(of: nextBeat) <= distance {
            if kind == .jointed25m, moves {
                let beat = ((nextBeat % Self.beatsPerRail) + Self.beatsPerRail) % Self.beatsPerRail
                strike(RailJointPulse(beat: beat, distanceMetres: position(of: nextBeat),
                                      strength: Self.axleShare(beat) * Self.strength(atKMH: speed),
                                      brightness: Self.brightness(atKMH: speed)))
            }
            nextBeat += 1
        }
    }

    /// The beats up to `distance`, as a list.
    public mutating func pulses(to distance: Double, speedKMH: Double, kind: TrackRailJointKind) -> [RailJointPulse] {
        var pulses: [RailJointPulse] = []
        advance(to: distance, speedKMH: speedKMH, kind: kind) { pulses.append($0) }
        return pulses
    }

    /// How hard a joint is struck at `kmh`: a quarter as hard just moving,
    /// full at 110 km/h.
    static func strength(atKMH kmh: Double) -> Double {
        kmh > 0 ? 0.25 + 0.75 * min(kmh / 110, 1) : 0
    }

    static func brightness(atKMH kmh: Double) -> Double {
        0.25 + 0.6 * min(max(kmh, 0) / 110, 1)
    }

    /// The far bogie is heard softer, and each bogie's second axle softer
    /// than its first.
    private static func axleShare(_ beat: Int) -> Double {
        switch beat {
        case 0: 1
        case 1: 0.85
        case 2: 0.7
        default: 0.6
        }
    }

    private func position(of number: Int) -> Double {
        let rail = Int((Double(number) / Double(Self.beatsPerRail)).rounded(.down))
        let along: Double = switch number - rail * Self.beatsPerRail {
        case 0: 0
        case 1: Self.axleSpacingMetres
        case 2: bogies.spacingMetres
        default: bogies.spacingMetres + Self.axleSpacingMetres
        }
        return Self.firstJointMetres + Double(rail) * Self.railMetres + along
    }

    private func firstBeat(after distance: Double) -> Int {
        var number = Int(((distance - Self.firstJointMetres) / Self.railMetres).rounded(.down)) * Self.beatsPerRail
        while position(of: number) <= distance { number += 1 }
        return number
    }
}

// MARK: - Traction

/// The classes of electric train by how their inverters sing.
public enum VVVFTractionClass: String, CaseIterable, Hashable, Sendable {
    /// A commuter train: the inverter changing gear, step by step, up to
    /// 45 km/h.
    case commuterEMU
    /// A metro: one clean rise up to 60 km/h.
    case metro
    /// A limited express: a low, full glide up to 90 km/h.
    case express
    /// A high-speed train: smooth and tense up to 140 km/h, then giving
    /// way to the wind.
    case highSpeed
    /// A diesel, a steam train, coaches without motors: nothing.
    case none
}

/// What a class makes of the motors' loops: a factor on their volume and
/// one on their rate.
public struct VVVFModulation: Hashable, Sendable {
    /// `0...1`.
    public let gain: Double
    /// `1` as the loop was made.
    public let pitch: Double

    public static let silent = VVVFModulation(gain: 0, pitch: 1)
}

// MARK: - The structure under the train

/// How the structure under the train colours what is heard. Gains `0...1`
/// but the wheels', which is around 1.
public struct StructureAcousticProfile: Hashable, Sendable {
    /// A tunnel's low resonance.
    public let tunnelResonance: Double
    /// A steel bridge's hollow boom.
    public let bridgeBoom: Double
    /// Where the high notes are cut off, in hertz.
    public let lowPassHz: Double
    /// The factor on the wheels' loop, `1` on ballast in the open.
    public let wheels: Double
}

/// Decision 1968: where and how the followed train runs, for its sound:
/// told to the app with its ``RunningSound``.
public struct RunningAcoustics: Hashable, Sendable {
    /// Its speed to the whole km/h, so the app is told only when it moves
    /// a step.
    public let speedKMH: Int
    public let surface: TrackAcousticSurface
    public let joints: TrackRailJointKind
    public let traction: VVVFTractionClass
    public let motors: VVVFModulation
    /// Whether it is heard from inside, in the cab or at a window.
    public internal(set) var inCab = false
}

// MARK: - The models

public enum SpeedAcousticEngine {
    /// `value`, or 0 when it is not a finite number.
    static func finite(_ value: Double) -> Double { value.isFinite ? value : 0 }

    static func unit(_ value: Double) -> Double { min(max(finite(value), 0), 1) }

    // MARK: The passing blast

    /// How long the blast of a passing train lasts, in seconds, and how
    /// much of it is its front.
    public static let passingBlastSeconds = 0.6
    static let blastFrontShare = 0.1

    /// The blast's level `elapsed` seconds after it struck, `0...1`: the
    /// pressure front over the first tenth (0.06 s), then the wind dying
    /// away exponentially, nothing from `duration` on.
    public static func passingBlastEnvelope(
        elapsed: Double, duration: Double = passingBlastSeconds, intensity: Double
    ) -> Double {
        guard elapsed.isFinite, duration.isFinite, duration > 0, elapsed > 0, elapsed < duration else { return 0 }
        let peak = unit(intensity)
        let front = duration * blastFrontShare
        if elapsed < front {
            let rise = sin(.pi / 2 * elapsed / front)
            return peak * rise * rise
        }
        // Shifted so that it reaches nothing at the end, without a step.
        let decay = 4.2
        let share = (elapsed - front) / (duration - front)
        return unit(peak * (exp(-decay * share) - exp(-decay)) / (1 - exp(-decay)))
    }

    // MARK: Wind

    /// The speed the wind starts at, and the one it is full at.
    public static let windOnsetKMH = 60.0
    public static let windFullKMH = 300.0
    /// What of the wind is heard in the cab, behind the body.
    static let cabWindShare = 0.6

    /// The wind's rush, `0...1`: nothing up to 60 km/h, then with the
    /// square of the speed over it, full at 300 km/h. Rain and storm
    /// (`weatherHazard`, `0...1`) add up to a third in the open.
    public static func aerodynamicWindGain(
        speedKMH: Double, surface: TrackAcousticSurface, inCab: Bool, weatherHazard: Double
    ) -> Double {
        let over = (finite(speedKMH) - windOnsetKMH) / (windFullKMH - windOnsetKMH)
        guard over > 0 else { return 0 }
        let share = min(over, 1)
        // Closer walls, more rush; a third is kept for the weather.
        let place: Double = switch surface {
        case .longTunnel: 1
        case .undergroundMetro: 0.95
        case .steelTrussBridge: 0.75
        case .slabViaduct: 0.72
        case .ballastOpen: 0.68
        case .streetTramway: 0.6
        }
        let weather = surface.isOpenAir ? 1 + unit(weatherHazard) / 3 : 1
        return unit(share * share * place * weather * (inCab ? cabWindShare : 1))
    }

    // MARK: Structures

    /// How `surface` colours the sound at `speedKMH`, from the corridor's
    /// tables (``JapanCorridorAudioEngine``): nothing rings standing still,
    /// and every gain rises evenly with the speed.
    public static func structureProfile(
        surface: TrackAcousticSurface, speedKMH: Double, inCab: Bool = false
    ) -> StructureAcousticProfile {
        let kmh = Int(min(max(finite(speedKMH), 0), Double(JapanCorridorAudioSpec.speedCeilingKmh)))
        let frame = JapanCorridorAudioEngine.evaluateMix(
            surface: surface, speedKmh: kmh, cameraPerspective: inCab ? .cabInterior : .exteriorTrackside, weatherHazardLevel: 0
        )
        // The reverberation is the place's; what fills it is the train.
        let filled = min(Double(kmh) / 120, 1)
        return StructureAcousticProfile(
            tunnelResonance: surface.isOpenAir ? 0 : unit(Double(frame.tunnelReverbPerMille) / 1000 * filled),
            bridgeBoom: surface == .steelTrussBridge ? unit(Double(frame.bridgeResonancePerMille) / 1000) : 0,
            lowPassHz: Double(frame.lowPassCutoffHz),
            wheels: Double(surface.profile.rollingFullPerMille) / Double(TrackAcousticSurface.ballastOpen.profile.rollingFullPerMille)
        )
    }

    /// How hard the air strikes as the train runs into a tunnel, `0...1`:
    /// nothing up to 120 km/h, nor in a metro's.
    public static func tunnelEntryPulse(surface: TrackAcousticSurface, speedKMH: Double, inCab: Bool = false) -> Double {
        let kmh = Int(min(max(finite(speedKMH), 0), Double(JapanCorridorAudioSpec.speedCeilingKmh)))
        return unit(Double(JapanCorridorAudioEngine.tunnelEntryPulsePerMille(
            surface: surface, speedKmh: kmh, cameraPerspective: inCab ? .cabInterior : .exteriorTrackside
        )) / 1000)
    }

    // MARK: Traction

    /// What `traction` makes of the motors' loops at `speedKMH` in `drive`:
    /// silent while coasting, standing or without motors. Both factors
    /// move in steps of 0.02.
    static func tractionModulation(
        _ traction: VVVFTractionClass, speedKMH: Double, drive: GameWorld.TrainDrive?
    ) -> VVVFModulation {
        let kmh = finite(speedKMH)
        guard kmh >= MotorSound.quietBelowKMH, let drive, drive != .coasting else { return .silent }
        let gain: Double, pitch: Double
        switch traction {
        case .none: return .silent
        case .commuterEMU:
            gain = fading(from: 1, to: 0.45, between: 45, and: 90, at: kmh)
            // Five gears, the pitch climbing through each and falling back
            // at the change.
            pitch = kmh < 45 ? 0.95 + 0.12 * (kmh / 9).truncatingRemainder(dividingBy: 1) : 1
        case .metro:
            gain = fading(from: 1, to: 0.55, between: 60, and: 95, at: kmh)
            pitch = 0.96 + 0.12 * min(kmh / 60, 1)
        case .express:
            gain = fading(from: 0.86, to: 0.5, between: 90, and: 130, at: kmh)
            pitch = 0.88 + 0.06 * min(kmh / 90, 1)
        case .highSpeed:
            gain = fading(from: 0.9, to: 0.24, between: 140, and: 240, at: kmh)
            pitch = 0.94 + 0.06 * min(kmh / 140, 1)
        }
        // Braking, the motors give the current back: a little lower.
        let braking = drive == .braking
        func stepped(_ value: Double) -> Double { (value * 50).rounded() / 50 }
        return VVVFModulation(
            gain: unit(stepped(gain * min(0.5 + kmh / 10, 1) * (braking ? 0.9 : 1))),
            pitch: stepped(pitch * (braking ? 0.94 : 1))
        )
    }

    private static func fading(from high: Double, to low: Double, between start: Double, and end: Double, at kmh: Double) -> Double {
        let share = unit((kmh - start) / (end - start))
        return high + (low - high) * share * share * (3 - 2 * share)
    }

    // MARK: Limiting

    /// The loudest sample the synthesizer ever gives.
    public static let ceiling = 0.8

    /// `sample` held under ``ceiling``: as it is up to half, then bent
    /// smoothly towards the ceiling; 0 for what is not a number.
    public static func softLimit(_ sample: Double) -> Double {
        guard sample.isFinite else { return 0 }
        let knee = 0.5, size = abs(sample)
        guard size > knee else { return sample }
        let bent = knee + (ceiling - knee) * tanh((size - knee) / (ceiling - knee))
        return sample < 0 ? -bent : bent
    }

    // MARK: The recorded joints

    /// The running loops' own joints (every 1.6 s, four blows) patched
    /// over, so that the only beat is the one locked to the ground: each
    /// blow is replaced by the loop as it sounds just over 2 s later, where
    /// it has none. That is 68 turns of the diesel's engine, so its note
    /// runs on unbroken. `frames` as they are when they are no such loop.
    public static func withoutRecordedJoints(_ frames: [Float], sampleRate: Double, firstJoint: Double) -> [Float] {
        let count = frames.count
        let cycle = 1.6
        guard sampleRate.isFinite, sampleRate >= 8000, firstJoint.isFinite, firstJoint >= 0 else { return frames }
        let cycles = Int((Double(count) / sampleRate / cycle).rounded())
        guard cycles >= 2, abs(Double(cycles) * cycle * sampleRate - Double(count)) < 1 else { return frames }
        let shift = Int((68 / 33.75 * sampleRate).rounded())
        let before = Int(0.012 * sampleRate), length = Int(0.104 * sampleRate), fade = Int(0.008 * sampleRate)
        var patched = frames
        for number in 0..<cycles {
            for blow in [0, 0.126, 0.84, 0.966] {
                let start = Int(((firstJoint + Double(number) * cycle + blow) * sampleRate).rounded()) - before
                for step in 0..<length {
                    let at = (((start + step) % count) + count) % count
                    let share = Float(min(Double(min(step, length - 1 - step)) / Double(fade), 1))
                    patched[at] = frames[at] * (1 - share) + frames[(at + shift) % count] * share
                }
            }
        }
        return patched
    }

    /// `frames` as a 16-bit WAV file of one channel at `sampleRate`.
    public static func wav(_ frames: [Float], sampleRate: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(44 + 2 * frames.count)
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { bytes += $0 } }
        let size = UInt32(2 * frames.count)
        bytes += Array("RIFF".utf8); add(36 + size); bytes += Array("WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(sampleRate)); add(UInt32(sampleRate * 2)); add(UInt16(2)); add(UInt16(16))
        bytes += Array("data".utf8); add(size)
        for frame in frames { add(Int16(max(-32_767, min(32_767, (frame.isFinite ? frame * 32_767 : 0).rounded())))) }
        return bytes
    }
}

// MARK: - The synthesizer

/// What the synthesizer is asked to sound like now.
public struct SpeedAcousticMix: Hashable, Sendable {
    public var speedKMH = 0.0
    public var joints = TrackRailJointKind.weldedCWR
    public var wind = 0.0
    public var tunnel = 0.0
    public var bridge = 0.0
    public var lowPassHz = 16_000.0
    /// The factor on everything: the player's volume.
    public var volume = 0.0

    /// Silence.
    public init() {}

    /// What a train running as `acoustics` says is heard as.
    public init(_ acoustics: RunningAcoustics, weatherHazard: Double, volume: Double) {
        let speed = Double(acoustics.speedKMH)
        let structure = SpeedAcousticEngine.structureProfile(surface: acoustics.surface, speedKMH: speed, inCab: acoustics.inCab)
        speedKMH = speed
        joints = acoustics.joints
        wind = SpeedAcousticEngine.aerodynamicWindGain(
            speedKMH: speed, surface: acoustics.surface, inCab: acoustics.inCab, weatherHazard: weatherHazard
        )
        tunnel = structure.tunnelResonance
        bridge = structure.bridgeBoom
        lowPassHz = structure.lowPassHz
        self.volume = SpeedAcousticEngine.unit(volume)
    }
}

/// Makes the samples of the joints, the wind, the tunnel, the bridge and
/// the blasts. Allocates nothing once made and takes no lock: the audio
/// thread renders it. Every change glides, and everything passes
/// ``SpeedAcousticEngine/softLimit(_:)``.
public struct SpeedAcousticSynth: Sendable {
    /// Two poles ringing at one pitch.
    private struct Resonator: Sendable {
        let a1: Double, a2: Double, strike: Double, noise: Double
        var y1 = 0.0, y2 = 0.0

        /// Rings at `hz`, dying away by `decay` a second.
        init(hz: Double, decay: Double, rate: Double) {
            let r = exp(-decay / rate), w = 2 * Double.pi * hz / rate
            a1 = 2 * r * cos(w)
            a2 = -r * r
            // A blow of 1 rings at 1; noise of 1 at about 1.
            strike = sin(w)
            let power = (1 + r * r) / ((1 - r * r) * (1 + pow(r, 4) - 2 * r * r * cos(2 * w)))
            noise = 1 / power.squareRoot()
        }

        mutating func step(_ x: Double) -> Double {
            let y = a1 * y1 + a2 * y2 + x
            y2 = y1
            y1 = abs(y) < 1e-12 ? 0 : y
            return y
        }
    }

    /// A blast still sounding.
    private struct Blast: Sendable {
        var elapsed = SpeedAcousticEngine.passingBlastSeconds
        var intensity = 0.0
        var hz = 50.0
        var phase = 0.0
        var level = 0.0
    }

    /// The samples between two looks at the speed: 0.7 ms at 48 kHz.
    private static let stride = 32

    private let rate: Double
    /// What it glides towards.
    public var mix = SpeedAcousticMix()
    private var now = SpeedAcousticMix()
    private var cadence = RailJointCadenceTracker()
    private var odometer = 0.0
    private var seed: UInt64 = 0x1968_2D5E_ED0A_C057

    private var clack: Resonator, ring: Resonator
    private var tunnelLow: Resonator, tunnelHigh: Resonator
    private var bridgeLow: Resonator, bridgeHigh: Resonator
    private var blast = Blast(), portal = Blast()
    private var grit = 0.0, gritLevel = 0.0, gritTone = 0.0, gritCut = 0.3
    private var windLow = 0.0, windDeep = 0.0, blastTone = 0.0, bright = 0.0
    private var gust = 0.0

    public init(sampleRate: Double) {
        rate = sampleRate.isFinite && sampleRate >= 8000 ? sampleRate : 48_000
        clack = Resonator(hz: 180, decay: 50, rate: rate)
        ring = Resonator(hz: 640, decay: 75, rate: rate)
        tunnelLow = Resonator(hz: 72, decay: 90, rate: rate)
        tunnelHigh = Resonator(hz: 148, decay: 130, rate: rate)
        bridgeLow = Resonator(hz: 96, decay: 60, rate: rate)
        bridgeHigh = Resonator(hz: 214, decay: 90, rate: rate)
        cadence.advance(to: 0, speedKMH: 0, kind: .weldedCWR) { _ in }
    }

    /// An opposing train sweeps past.
    public mutating func strikeBlast(_ passing: TrainPassingBlast) {
        blast.elapsed = 0
        blast.intensity = SpeedAcousticEngine.unit(passing.intensity)
        blast.hz = 44 * passing.pitch
    }

    /// The train runs into a tunnel, `strength` `0...1`.
    public mutating func strikePortal(_ strength: Double) {
        guard strength > 0 else { return }
        portal.elapsed = 0
        portal.intensity = SpeedAcousticEngine.unit(strength)
        portal.hz = 52
    }

    /// The train runs over a turnout or an expansion joint.
    public mutating func strikeGap() {
        cadence.markGap()
    }

    /// Fills `buffer` with the next samples, one channel.
    public mutating func render(into buffer: UnsafeMutableBufferPointer<Float>) {
        var start = 0
        while start < buffer.count {
            let end = min(start + Self.stride, buffer.count)
            renderStep(buffer, start..<end)
            start = end
        }
    }

    private mutating func renderStep(_ buffer: UnsafeMutableBufferPointer<Float>, _ range: Range<Int>) {
        let seconds = Double(range.count) / rate
        let fromVolume = now.volume, fromBlast = blast.level, fromPortal = portal.level
        glide(seconds)
        odometer += now.speedKMH / 3.6 * seconds
        // Struck outside the closure: it may not touch the synthesizer.
        var struck = 0.0, crisp = 0.0
        cadence.advance(to: odometer, speedKMH: now.speedKMH, kind: mix.joints) { pulse in
            struck += pulse.strength
            crisp = max(crisp, pulse.brightness)
        }
        if struck > 0 {
            struck = min(struck, 1)
            grit = min(grit + struck, 1)
            gritCut = 0.1 + 0.4 * crisp
        }
        Self.step(&blast, seconds)
        Self.step(&portal, seconds)
        if now.volume == 0, fromVolume == 0 {
            for index in range { buffer[index] = 0 }
            return
        }

        gust = (gust + 0.23 * seconds).truncatingRemainder(dividingBy: 1)
        let wind = now.wind * (0.92 + 0.08 * sin(2 * .pi * gust)) * 2.6
        let windCut = cut(500 + 1100 * now.wind), deepCut = cut(130), blastCut = cut(260)
        let brightCut = cut(now.lowPassHz)
        let gritFade = exp(-70 / rate), count = Double(range.count)
        for index in range {
            let share = Double(index - range.lowerBound + 1) / count
            let white = noise()

            // A joint: the rail's thud and ring, and the grit of the blow.
            let blow = index == range.lowerBound ? struck : 0
            gritLevel += 0.06 * (grit - gritLevel)
            grit *= gritFade
            gritTone += gritCut * (white * gritLevel - gritTone)
            let joint = 0.42 * clack.step(blow * clack.strike) + 0.14 * ring.step(blow * crisp * ring.strike) + 0.55 * gritTone

            windLow += windCut * (white - windLow)
            windDeep += deepCut * (windLow - windDeep)
            let rush = (windLow - windDeep) * wind

            // The high notes a tunnel or the cab keeps out.
            bright += brightCut * (joint + rush - bright)

            let tunnel = now.tunnel * 0.16 * (tunnelLow.step(white * tunnelLow.noise) + 0.6 * tunnelHigh.step(white * tunnelHigh.noise))
            let bridge = now.bridge * 0.14 * (bridgeLow.step(white * bridgeLow.noise) + 0.7 * bridgeHigh.step(white * bridgeHigh.noise))

            blastTone += blastCut * (white - blastTone)
            let blastLevel = fromBlast + (blast.level - fromBlast) * share
            let portalLevel = fromPortal + (portal.level - fromPortal) * share
            var air = 0.0
            if blastLevel > 0 { air += blastLevel * (0.5 * Self.tone(&blast, rate: rate) + 2.4 * blastTone) }
            if portalLevel > 0 { air += portalLevel * (0.6 * Self.tone(&portal, rate: rate) + 1.2 * blastTone) }

            let volume = fromVolume + (now.volume - fromVolume) * share
            buffer[index] = Float(SpeedAcousticEngine.softLimit((bright + tunnel + bridge + air) * volume))
        }
    }

    /// The blast's low note and the octave over it, which a phone's
    /// speaker can give.
    private static func tone(_ blast: inout Blast, rate: Double) -> Double {
        blast.phase = (blast.phase + blast.hz / rate).truncatingRemainder(dividingBy: 1)
        return 0.6 * sin(2 * .pi * blast.phase) + 0.4 * sin(4 * .pi * blast.phase)
    }

    private static func step(_ blast: inout Blast, _ seconds: Double) {
        blast.elapsed = min(blast.elapsed + seconds, SpeedAcousticEngine.passingBlastSeconds)
        blast.level = SpeedAcousticEngine.passingBlastEnvelope(elapsed: blast.elapsed, intensity: blast.intensity)
    }

    /// Moves what is heard towards what is asked for: the speed over a
    /// quarter of a second, the rest over less than half.
    private mutating func glide(_ seconds: Double) {
        func moved(_ from: Double, _ to: Double, over time: Double, snap: Double) -> Double {
            let to = SpeedAcousticEngine.finite(to)
            let next = from + (to - from) * (1 - exp(-seconds / time))
            return abs(next - to) < snap ? to : next
        }
        now.speedKMH = moved(now.speedKMH, max(mix.speedKMH, 0), over: 0.25, snap: 0.05)
        now.wind = moved(now.wind, SpeedAcousticEngine.unit(mix.wind), over: 0.4, snap: 1e-5)
        now.tunnel = moved(now.tunnel, SpeedAcousticEngine.unit(mix.tunnel), over: 0.3, snap: 1e-5)
        now.bridge = moved(now.bridge, SpeedAcousticEngine.unit(mix.bridge), over: 0.3, snap: 1e-5)
        now.lowPassHz = moved(now.lowPassHz, min(max(mix.lowPassHz, 200), 20_000), over: 0.2, snap: 1)
        now.volume = moved(now.volume, SpeedAcousticEngine.unit(mix.volume), over: 0.08, snap: 1e-5)
    }

    /// A one-pole low-pass filter's step for a cut-off at `hz`.
    private func cut(_ hz: Double) -> Double { 1 - exp(-2 * .pi * hz / rate) }

    /// White noise, -1 to 1 (xorshift: the same every run).
    private mutating func noise() -> Double {
        seed ^= seed << 13
        seed ^= seed >> 7
        seed ^= seed << 17
        return Double(Int64(bitPattern: seed)) / Double(Int64.max)
    }
}
