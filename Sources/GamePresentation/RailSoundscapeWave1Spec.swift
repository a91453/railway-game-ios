// Decision 2264: 48 kHz railway soundscape Wave 1 mixing, distance attenuation,
// cabin interior low-pass filtering, viaduct resonance, tunnel early reflection
// & reverb decay, speed-of-sound propagation delay, and original copyright-free
// pentatonic / chordal arrival chime pitch sequences (`RailSoundscapeWave1`).
//
// Values only: 48 kHz baseline integer constants, four rolling-stock acoustic
// profiles, four camera perspective transmission profiles, original arrival
// chime sequences with an integer 12-TET A440 Hz lookup table, and sixteen
// cross-platform worked cases pinned by FNV-1a 64-bit digests. The pure
// stateless solver lives in `RailSoundscapeWave1Engine.swift`.
//
// Whole integers only (`Int64`, `Int`, `UInt64`): sample rate in Hz, distances
// in whole metres, speeds in whole km/h, ratios in thousandths (`Permille`),
// cut-offs in whole Hz, and times in whole milliseconds or 48 kHz samples. Zero
// floating-point types appear anywhere in this contract. Nothing here touches
// `GameCore`, saves (locked at v131), or any UI screen yet.
//
// Android mirrors this file 1:1 in `RailSoundscapeWave1Spec.kt`: change the
// two together.

// MARK: - Core Enumerations

/// The four rolling-stock acoustic classes modeled by Wave 1 soundscape mixing.
public enum RailSoundscapeVehicleClass: String, CaseIterable, Hashable, Sendable, Codable {
    /// High-speed train on slab viaduct: aerodynamic wind shear and deck resonance dominate at speed.
    case highSpeedViaduct = "high-speed-viaduct"
    /// Heavy freight diesel-electric: strong standstill idle rumble and low-frequency rail-joint impact.
    case freightDiesel = "freight-diesel"
    /// Urban commuter EMU: prominent traction motor/inverter voice with balanced rail roll.
    case commuterEMU = "commuter-emu"
    /// Light rail / tramway: gentle traction, light rolling noise, compact audible radius.
    case lightRail = "light-rail"

    /// Canonical table ordering, 0 to 3.
    public var order: Int {
        switch self {
        case .highSpeedViaduct: 0
        case .freightDiesel: 1
        case .commuterEMU: 2
        case .lightRail: 3
        }
    }
}

/// Camera acoustic listening perspectives.
public enum RailSoundscapeCameraView: String, CaseIterable, Hashable, Sendable, Codable {
    /// Direct exterior trackside microphone: unmuffled direct path with distance rolloff and delay.
    case exteriorTrackside = "exterior-trackside"
    /// Elevated aerial overview: softer high-frequency air blend; muffled when train is inside a tunnel.
    case exteriorAerial = "exterior-aerial"
    /// Inside the driver's cab: carbody low-pass seal, direct 0 ms coupling, clear traction feedback.
    case cabInterior = "cab-interior"
    /// Inside the passenger saloon: deeper acoustic insulation, softer rolling/wind, clear arrival chimes.
    case passengerSaloon = "passenger-saloon"

    /// Canonical table ordering, 0 to 3.
    public var order: Int {
        switch self {
        case .exteriorTrackside: 0
        case .exteriorAerial: 1
        case .cabInterior: 2
        case .passengerSaloon: 3
        }
    }

    /// Whether the listener is seated inside the vehicle body.
    public var isInterior: Bool {
        switch self {
        case .exteriorTrackside, .exteriorAerial: false
        case .cabInterior, .passengerSaloon: true
        }
    }
}

/// Musical interval family for original copyright-free arrival chime sequences.
public enum RailSoundscapeChimeScaleKind: String, CaseIterable, Hashable, Sendable, Codable {
    /// Major pentatonic scale degrees `{0, 2, 4, 7, 9}` mod 12.
    case majorPentatonic = "major-pentatonic"
    /// Major triad chord tones `{0, 4, 7}` mod 12.
    case majorTriad = "major-triad"
    /// Open perfect-fifth bell tones `{0, 7}` mod 12.
    case openFifth = "open-fifth"
    /// Major seventh chord tones `{0, 4, 7, 11}` mod 12.
    case majorSeventhChord = "major-seventh-chord"

    /// Allowed pitch-class offsets (`0...11`) relative to the sequence's root MIDI note.
    public var allowedSemitoneOffsets: [Int64] {
        switch self {
        case .majorPentatonic: [0, 2, 4, 7, 9]
        case .majorTriad: [0, 4, 7]
        case .openFifth: [0, 7]
        case .majorSeventhChord: [0, 4, 7, 11]
        }
    }
}

// MARK: - Profile & Chime Specifications

/// Acoustic profile for one rolling-stock class in the 48 kHz Wave 1 mixer.
public struct RailSoundscapeVehicleProfile: Hashable, Sendable, Codable {
    public let vehicleClass: RailSoundscapeVehicleClass
    /// Speed (km/h) at which moving track gains reach full scale.
    public let referenceSpeedKmh: Int64
    /// Minimum speed (km/h) for wheel/rail impact to be audible.
    public let rollingMinSpeedKmh: Int64
    /// Speed (km/h) above which aerodynamic wind shear begins rising.
    public let windOnsetSpeedKmh: Int64
    /// Propulsion/idle gain permille at 0 km/h.
    public let idlePropulsionPermille: Int64
    /// Propulsion gain permille at `referenceSpeedKmh`.
    public let fullPropulsionPermille: Int64
    /// Rail rolling/impact gain permille just above `rollingMinSpeedKmh`.
    public let rollingFloorPermille: Int64
    /// Rail rolling/impact gain permille at `referenceSpeedKmh`.
    public let rollingFullPermille: Int64
    /// Aerodynamic wind shear gain permille at `referenceSpeedKmh`.
    public let windShearFullPermille: Int64
    /// Elevated viaduct resonance gain permille at `referenceSpeedKmh`.
    public let viaductResonanceFullPermille: Int64
    /// Exterior reference distance (m) within which train distance attenuation stays 1,000 permille.
    public let exteriorReferenceDistanceM: Int64
    /// Exterior distance (m) at and beyond which train tracks drop to 0 permille.
    public let exteriorSilenceDistanceM: Int64
    /// Natural exterior trackside open-air low-pass ceiling (Hz).
    public let baseOpenAirLowPassHz: Int64
    /// Driver cab interior acoustic low-pass cutoff (Hz).
    public let cabLowPassHz: Int64
    /// Passenger saloon interior acoustic low-pass cutoff (Hz).
    public let saloonLowPassHz: Int64
    /// Original arrival chime identifier bound to this rolling-stock class.
    public let defaultChimeID: String

    public init(
        vehicleClass: RailSoundscapeVehicleClass,
        referenceSpeedKmh: Int64,
        rollingMinSpeedKmh: Int64,
        windOnsetSpeedKmh: Int64,
        idlePropulsionPermille: Int64,
        fullPropulsionPermille: Int64,
        rollingFloorPermille: Int64,
        rollingFullPermille: Int64,
        windShearFullPermille: Int64,
        viaductResonanceFullPermille: Int64,
        exteriorReferenceDistanceM: Int64,
        exteriorSilenceDistanceM: Int64,
        baseOpenAirLowPassHz: Int64,
        cabLowPassHz: Int64,
        saloonLowPassHz: Int64,
        defaultChimeID: String
    ) {
        self.vehicleClass = vehicleClass
        self.referenceSpeedKmh = referenceSpeedKmh
        self.rollingMinSpeedKmh = rollingMinSpeedKmh
        self.windOnsetSpeedKmh = windOnsetSpeedKmh
        self.idlePropulsionPermille = idlePropulsionPermille
        self.fullPropulsionPermille = fullPropulsionPermille
        self.rollingFloorPermille = rollingFloorPermille
        self.rollingFullPermille = rollingFullPermille
        self.windShearFullPermille = windShearFullPermille
        self.viaductResonanceFullPermille = viaductResonanceFullPermille
        self.exteriorReferenceDistanceM = exteriorReferenceDistanceM
        self.exteriorSilenceDistanceM = exteriorSilenceDistanceM
        self.baseOpenAirLowPassHz = baseOpenAirLowPassHz
        self.cabLowPassHz = cabLowPassHz
        self.saloonLowPassHz = saloonLowPassHz
        self.defaultChimeID = defaultChimeID
    }
}

/// Per-track acoustic transmission factors (permille) for a camera view.
public struct RailSoundscapeCameraProfile: Hashable, Sendable, Codable {
    public let cameraView: RailSoundscapeCameraView
    public let propulsionTransmissionPermille: Int64
    public let railImpactTransmissionPermille: Int64
    public let windShearTransmissionPermille: Int64
    public let viaductTransmissionPermille: Int64
    public let platformAmbienceTransmissionPermille: Int64
    public let chimeTransmissionPermille: Int64
    public let reverbTransmissionPermille: Int64
    /// Low-pass factor applied to open-air exterior views (1,000 for interior views, which use carbody Hz directly).
    public let exteriorLowPassFactorPermille: Int64

    public init(
        cameraView: RailSoundscapeCameraView,
        propulsionTransmissionPermille: Int64,
        railImpactTransmissionPermille: Int64,
        windShearTransmissionPermille: Int64,
        viaductTransmissionPermille: Int64,
        platformAmbienceTransmissionPermille: Int64,
        chimeTransmissionPermille: Int64,
        reverbTransmissionPermille: Int64,
        exteriorLowPassFactorPermille: Int64
    ) {
        self.cameraView = cameraView
        self.propulsionTransmissionPermille = propulsionTransmissionPermille
        self.railImpactTransmissionPermille = railImpactTransmissionPermille
        self.windShearTransmissionPermille = windShearTransmissionPermille
        self.viaductTransmissionPermille = viaductTransmissionPermille
        self.platformAmbienceTransmissionPermille = platformAmbienceTransmissionPermille
        self.chimeTransmissionPermille = chimeTransmissionPermille
        self.reverbTransmissionPermille = reverbTransmissionPermille
        self.exteriorLowPassFactorPermille = exteriorLowPassFactorPermille
    }
}

/// One note in an original copyright-free arrival chime pitch sequence.
public struct RailSoundscapeChimeNote: Hashable, Sendable, Codable {
    /// Equal-temperament MIDI pitch number (`48...96`, A4 = 69 = 440 Hz).
    public let midiNote: Int64
    /// Start time offset from sequence beginning, in whole milliseconds.
    public let onsetMs: Int64
    /// Tone duration, in whole milliseconds.
    public let durationMs: Int64
    /// Strike velocity in permille (`0...1_000`).
    public let velocityPermille: Int64

    public init(midiNote: Int64, onsetMs: Int64, durationMs: Int64, velocityPermille: Int64) {
        self.midiNote = midiNote
        self.onsetMs = onsetMs
        self.durationMs = durationMs
        self.velocityPermille = velocityPermille
    }
}

/// An original, copyright-free pentatonic or chordal arrival chime motif.
public struct RailSoundscapeChimeSequence: Hashable, Sendable, Codable {
    /// Original identifier prefixed with `orig-w1-`.
    public let id: String
    /// Bound rolling-stock class, or `nil` for shared platform interchange chimes.
    public let vehicleClass: RailSoundscapeVehicleClass?
    public let scaleKind: RailSoundscapeChimeScaleKind
    /// Reference tonic MIDI pitch for scale/chord verification.
    public let rootMidiNote: Int64
    public let notes: [RailSoundscapeChimeNote]

    public init(
        id: String,
        vehicleClass: RailSoundscapeVehicleClass?,
        scaleKind: RailSoundscapeChimeScaleKind,
        rootMidiNote: Int64,
        notes: [RailSoundscapeChimeNote]
    ) {
        self.id = id
        self.vehicleClass = vehicleClass
        self.scaleKind = scaleKind
        self.rootMidiNote = rootMidiNote
        self.notes = notes
    }

    /// Total chime playback duration in milliseconds (`max(onsetMs + durationMs)`).
    public var totalDurationMs: Int64 {
        notes.reduce(0) { max($0, $1.onsetMs + $1.durationMs) }
    }
}

// MARK: - Solver Input / Output & Worked Cases

/// Stateless input parameters for a single 48 kHz Wave 1 soundscape evaluation.
public struct RailSoundscapeFrameInput: Hashable, Sendable, Codable {
    public let speedKmh: Int64
    public let vehicleClass: RailSoundscapeVehicleClass
    public let cameraView: RailSoundscapeCameraView
    public let distanceM: Int64
    public let inTunnel: Bool
    public let onViaduct: Bool
    public let atPlatform: Bool

    public init(
        speedKmh: Int64,
        vehicleClass: RailSoundscapeVehicleClass,
        cameraView: RailSoundscapeCameraView,
        distanceM: Int64,
        inTunnel: Bool = false,
        onViaduct: Bool = false,
        atPlatform: Bool = false
    ) {
        self.speedKmh = speedKmh
        self.vehicleClass = vehicleClass
        self.cameraView = cameraView
        self.distanceM = distanceM
        self.inTunnel = inTunnel
        self.onViaduct = onViaduct
        self.atPlatform = atPlatform
    }
}

/// Deterministic pure-integer output of the Wave 1 48 kHz soundscape solver.
public struct RailSoundscapeMixOutput: Hashable, Sendable, Codable {
    public let vehicleClass: RailSoundscapeVehicleClass
    public let cameraView: RailSoundscapeCameraView
    public let effectiveSpeedKmh: Int64
    public let effectiveDistanceM: Int64
    public let isAudible: Bool

    public let propulsionGainPermille: Int64
    public let railImpactGainPermille: Int64
    public let windShearGainPermille: Int64
    public let viaductResonanceGainPermille: Int64
    public let platformAmbienceGainPermille: Int64
    public let arrivalChimeGainPermille: Int64
    public let masterGainPermille: Int64

    public let distanceAttenuationPermille: Int64
    public let lowPassCutoffHz: Int64
    public let reverbWetPermille: Int64
    public let earlyReflectionDelayMs: Int64
    public let earlyReflectionSamples48k: Int64
    public let reverbDecayMs: Int64
    public let propagationDelayMs: Int64
    public let propagationDelaySamples48k: Int64
    public let activeChimeID: String?

    public init(
        vehicleClass: RailSoundscapeVehicleClass,
        cameraView: RailSoundscapeCameraView,
        effectiveSpeedKmh: Int64,
        effectiveDistanceM: Int64,
        isAudible: Bool,
        propulsionGainPermille: Int64,
        railImpactGainPermille: Int64,
        windShearGainPermille: Int64,
        viaductResonanceGainPermille: Int64,
        platformAmbienceGainPermille: Int64,
        arrivalChimeGainPermille: Int64,
        masterGainPermille: Int64,
        distanceAttenuationPermille: Int64,
        lowPassCutoffHz: Int64,
        reverbWetPermille: Int64,
        earlyReflectionDelayMs: Int64,
        earlyReflectionSamples48k: Int64,
        reverbDecayMs: Int64,
        propagationDelayMs: Int64,
        propagationDelaySamples48k: Int64,
        activeChimeID: String?
    ) {
        self.vehicleClass = vehicleClass
        self.cameraView = cameraView
        self.effectiveSpeedKmh = effectiveSpeedKmh
        self.effectiveDistanceM = effectiveDistanceM
        self.isAudible = isAudible
        self.propulsionGainPermille = propulsionGainPermille
        self.railImpactGainPermille = railImpactGainPermille
        self.windShearGainPermille = windShearGainPermille
        self.viaductResonanceGainPermille = viaductResonanceGainPermille
        self.platformAmbienceGainPermille = platformAmbienceGainPermille
        self.arrivalChimeGainPermille = arrivalChimeGainPermille
        self.masterGainPermille = masterGainPermille
        self.distanceAttenuationPermille = distanceAttenuationPermille
        self.lowPassCutoffHz = lowPassCutoffHz
        self.reverbWetPermille = reverbWetPermille
        self.earlyReflectionDelayMs = earlyReflectionDelayMs
        self.earlyReflectionSamples48k = earlyReflectionSamples48k
        self.reverbDecayMs = reverbDecayMs
        self.propagationDelayMs = propagationDelayMs
        self.propagationDelaySamples48k = propagationDelaySamples48k
        self.activeChimeID = activeChimeID
    }
}

/// Sample-accurate 48 kHz schedule entry for one original arrival chime note.
public struct RailSoundscapeChimeEvent48k: Hashable, Sendable, Codable {
    public let midiNote: Int64
    public let frequencyHz: Int64
    public let startSample48k: Int64
    public let durationSamples48k: Int64
    public let velocityPermille: Int64

    public init(
        midiNote: Int64,
        frequencyHz: Int64,
        startSample48k: Int64,
        durationSamples48k: Int64,
        velocityPermille: Int64
    ) {
        self.midiNote = midiNote
        self.frequencyHz = frequencyHz
        self.startSample48k = startSample48k
        self.durationSamples48k = durationSamples48k
        self.velocityPermille = velocityPermille
    }
}

/// One of the sixteen cross-platform verification cases pinned by FNV-1a 64.
public struct RailSoundscapeStandardCase: Hashable, Sendable, Codable {
    public let id: String
    public let input: RailSoundscapeFrameInput
    public let expected: String
    public let digest: UInt64

    public init(
        id: String,
        input: RailSoundscapeFrameInput,
        expected: String,
        digest: UInt64
    ) {
        self.id = id
        self.input = input
        self.expected = expected
        self.digest = digest
    }
}

// MARK: - Specification Registry

/// All Wave 1 48 kHz soundscape constants, profiles, original chimes, and pinned verification cases.
public enum RailSoundscapeWave1Spec {
    // MARK: 48 kHz Baseline & Acoustic Constants

    public static let contractVersion: Int64 = 1
    public static let sampleRateHz: Int64 = 48_000
    public static let nyquistHz: Int64 = 24_000
    public static let samplesPerMs: Int64 = 48
    public static let frameBlockSamples: Int64 = 480
    public static let frameBlockDurationMs: Int64 = 10
    public static let permilleScale: Int64 = 1_000
    public static let speedOfSoundMps: Int64 = 343
    public static let maxSpeedKmh: Int64 = 400
    public static let maxDistanceM: Int64 = 5_000
    public static let silenceGainFloorPermille: Int64 = 15
    public static let lowPassMinHz: Int64 = 800
    public static let lowPassMaxHz: Int64 = 20_000
    public static let airAbsorptionHzPerMeter: Int64 = 6
    public static let airAbsorptionMinLowPassHz: Int64 = 6_500

    public static let viaductReverbWetPermille: Int64 = 80
    public static let viaductEarlyReflectionMs: Int64 = 8
    public static let viaductReverbDecayMs: Int64 = 180

    public static let platformAmbienceBasePermille: Int64 = 520
    public static let platformReferenceDistanceM: Int64 = 20
    public static let platformSilenceDistanceM: Int64 = 250
    public static let platformReverbWetPermille: Int64 = 180
    public static let platformEarlyReflectionMs: Int64 = 12
    public static let platformReverbDecayMs: Int64 = 420

    public static let tunnelTracksideLowPassHz: Int64 = 6_200
    public static let tunnelTracksideReverbWetPermille: Int64 = 680
    public static let tunnelEarlyReflectionMs: Int64 = 18
    public static let tunnelReverbDecayMs: Int64 = 1_450

    public static let undergroundPlatformEarlyReflectionMs: Int64 = 24
    public static let undergroundPlatformReverbDecayMs: Int64 = 1_800
    public static let undergroundPlatformReverbWetPermille: Int64 = 740

    public static let tunnelInteriorLowPassFactorPermille: Int64 = 850
    public static let tunnelRollingBoostPermille: Int64 = 1_180
    public static let tunnelWindBoostPermille: Int64 = 1_250

    public static let tunnelAerialMuffleGainPermille: Int64 = 320
    public static let tunnelAerialMuffleLowPassHz: Int64 = 1_200
    public static let tunnelAerialReverbWetPermille: Int64 = 120
    public static let tunnelAerialEarlyReflectionMs: Int64 = 28
    public static let tunnelAerialReverbDecayMs: Int64 = 900

    public static let chimeFullMaxSpeedKmh: Int64 = 40
    public static let chimeFadeOutSpeedKmh: Int64 = 60
    public static let chimeBaseGainPermille: Int64 = 820
    public static let maxChimeDurationMs: Int64 = 2_500

    public static let midiMinNote: Int64 = 48
    public static let midiMaxNote: Int64 = 96

    public static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3
    public static let standardCasesCorpusDigest: UInt64 = 0x5ed5_20b9_29c7_f525

    // MARK: 12-TET A440 Integer Frequency Table (MIDI 48 ... 96)

    /// Nearest whole-hertz frequency for MIDI pitches `48` (C3) through `96` (C7) at A4 = 440 Hz.
    public static let midiFrequenciesHz: [Int64] = [
        131, 139, 147, 156, 165, 175, 185, 196, 208, 220, 233, 247,
        262, 277, 294, 311, 330, 349, 370, 392, 415, 440, 466, 494,
        523, 554, 587, 622, 659, 698, 740, 784, 831, 880, 932, 988,
        1_047, 1_109, 1_175, 1_245, 1_319, 1_397, 1_480, 1_568, 1_661, 1_760, 1_865, 1_976,
        2_093,
    ]

    /// Resolves a MIDI pitch in `48...96` to its pinned integer frequency in Hz, or `nil` outside range.
    public static func midiFrequencyHz(for midiNote: Int64) -> Int64? {
        guard midiNote >= midiMinNote && midiNote <= midiMaxNote else { return nil }
        return midiFrequenciesHz[Int(midiNote - midiMinNote)]
    }

    // MARK: Rolling-Stock Acoustic Profiles

    public static let vehicleProfiles: [RailSoundscapeVehicleProfile] = [
        RailSoundscapeVehicleProfile(
            vehicleClass: .highSpeedViaduct,
            referenceSpeedKmh: 300,
            rollingMinSpeedKmh: 5,
            windOnsetSpeedKmh: 80,
            idlePropulsionPermille: 80,
            fullPropulsionPermille: 620,
            rollingFloorPermille: 110,
            rollingFullPermille: 680,
            windShearFullPermille: 960,
            viaductResonanceFullPermille: 880,
            exteriorReferenceDistanceM: 25,
            exteriorSilenceDistanceM: 1_200,
            baseOpenAirLowPassHz: 18_000,
            cabLowPassHz: 3_200,
            saloonLowPassHz: 2_600,
            defaultChimeID: "orig-w1-hsr-pentatonic-ascend"
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass: .freightDiesel,
            referenceSpeedKmh: 100,
            rollingMinSpeedKmh: 2,
            windOnsetSpeedKmh: 50,
            idlePropulsionPermille: 460,
            fullPropulsionPermille: 920,
            rollingFloorPermille: 280,
            rollingFullPermille: 960,
            windShearFullPermille: 320,
            viaductResonanceFullPermille: 760,
            exteriorReferenceDistanceM: 30,
            exteriorSilenceDistanceM: 1_000,
            baseOpenAirLowPassHz: 12_500,
            cabLowPassHz: 2_600,
            saloonLowPassHz: 2_200,
            defaultChimeID: "orig-w1-freight-yard-fifth-chime"
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass: .commuterEMU,
            referenceSpeedKmh: 120,
            rollingMinSpeedKmh: 3,
            windOnsetSpeedKmh: 60,
            idlePropulsionPermille: 140,
            fullPropulsionPermille: 940,
            rollingFloorPermille: 180,
            rollingFullPermille: 780,
            windShearFullPermille: 520,
            viaductResonanceFullPermille: 640,
            exteriorReferenceDistanceM: 20,
            exteriorSilenceDistanceM: 750,
            baseOpenAirLowPassHz: 16_500,
            cabLowPassHz: 4_200,
            saloonLowPassHz: 3_400,
            defaultChimeID: "orig-w1-commuter-pentatonic-wave"
        ),
        RailSoundscapeVehicleProfile(
            vehicleClass: .lightRail,
            referenceSpeedKmh: 60,
            rollingMinSpeedKmh: 2,
            windOnsetSpeedKmh: 40,
            idlePropulsionPermille: 110,
            fullPropulsionPermille: 680,
            rollingFloorPermille: 140,
            rollingFullPermille: 560,
            windShearFullPermille: 220,
            viaductResonanceFullPermille: 420,
            exteriorReferenceDistanceM: 15,
            exteriorSilenceDistanceM: 450,
            baseOpenAirLowPassHz: 15_500,
            cabLowPassHz: 5_000,
            saloonLowPassHz: 4_200,
            defaultChimeID: "orig-w1-lightrail-triad-bloom"
        ),
    ]

    public static func vehicleProfile(for vehicleClass: RailSoundscapeVehicleClass) -> RailSoundscapeVehicleProfile {
        vehicleProfiles[vehicleClass.order]
    }

    // MARK: Camera View Transmission Profiles

    public static let cameraProfiles: [RailSoundscapeCameraProfile] = [
        RailSoundscapeCameraProfile(
            cameraView: .exteriorTrackside,
            propulsionTransmissionPermille: 1_000,
            railImpactTransmissionPermille: 1_000,
            windShearTransmissionPermille: 1_000,
            viaductTransmissionPermille: 1_000,
            platformAmbienceTransmissionPermille: 1_000,
            chimeTransmissionPermille: 1_000,
            reverbTransmissionPermille: 1_000,
            exteriorLowPassFactorPermille: 1_000
        ),
        RailSoundscapeCameraProfile(
            cameraView: .exteriorAerial,
            propulsionTransmissionPermille: 620,
            railImpactTransmissionPermille: 680,
            windShearTransmissionPermille: 580,
            viaductTransmissionPermille: 780,
            platformAmbienceTransmissionPermille: 720,
            chimeTransmissionPermille: 650,
            reverbTransmissionPermille: 650,
            exteriorLowPassFactorPermille: 820
        ),
        RailSoundscapeCameraProfile(
            cameraView: .cabInterior,
            propulsionTransmissionPermille: 880,
            railImpactTransmissionPermille: 460,
            windShearTransmissionPermille: 380,
            viaductTransmissionPermille: 520,
            platformAmbienceTransmissionPermille: 280,
            chimeTransmissionPermille: 620,
            reverbTransmissionPermille: 680,
            exteriorLowPassFactorPermille: 1_000
        ),
        RailSoundscapeCameraProfile(
            cameraView: .passengerSaloon,
            propulsionTransmissionPermille: 540,
            railImpactTransmissionPermille: 340,
            windShearTransmissionPermille: 220,
            viaductTransmissionPermille: 400,
            platformAmbienceTransmissionPermille: 360,
            chimeTransmissionPermille: 740,
            reverbTransmissionPermille: 560,
            exteriorLowPassFactorPermille: 1_000
        ),
    ]

    public static func cameraProfile(for cameraView: RailSoundscapeCameraView) -> RailSoundscapeCameraProfile {
        cameraProfiles[cameraView.order]
    }

    // MARK: Original Copyright-Free Arrival Chime Sequences

    /// Five original copyright-free pentatonic and chordal arrival chime motifs.
    /// No real railway departure melody is copied or transcribed.
    public static let chimeSequences: [RailSoundscapeChimeSequence] = [
        RailSoundscapeChimeSequence(
            id: "orig-w1-hsr-pentatonic-ascend",
            vehicleClass: .highSpeedViaduct,
            scaleKind: .majorPentatonic,
            rootMidiNote: 72,
            notes: [
                RailSoundscapeChimeNote(midiNote: 72, onsetMs: 0, durationMs: 260, velocityPermille: 780),
                RailSoundscapeChimeNote(midiNote: 74, onsetMs: 240, durationMs: 260, velocityPermille: 820),
                RailSoundscapeChimeNote(midiNote: 76, onsetMs: 480, durationMs: 260, velocityPermille: 860),
                RailSoundscapeChimeNote(midiNote: 79, onsetMs: 720, durationMs: 300, velocityPermille: 900),
                RailSoundscapeChimeNote(midiNote: 84, onsetMs: 1_020, durationMs: 660, velocityPermille: 940),
            ]
        ),
        RailSoundscapeChimeSequence(
            id: "orig-w1-freight-yard-fifth-chime",
            vehicleClass: .freightDiesel,
            scaleKind: .openFifth,
            rootMidiNote: 62,
            notes: [
                RailSoundscapeChimeNote(midiNote: 62, onsetMs: 0, durationMs: 320, velocityPermille: 760),
                RailSoundscapeChimeNote(midiNote: 69, onsetMs: 320, durationMs: 320, velocityPermille: 840),
                RailSoundscapeChimeNote(midiNote: 74, onsetMs: 640, durationMs: 360, velocityPermille: 880),
                RailSoundscapeChimeNote(midiNote: 69, onsetMs: 1_000, durationMs: 440, velocityPermille: 720),
            ]
        ),
        RailSoundscapeChimeSequence(
            id: "orig-w1-commuter-pentatonic-wave",
            vehicleClass: .commuterEMU,
            scaleKind: .majorPentatonic,
            rootMidiNote: 72,
            notes: [
                RailSoundscapeChimeNote(midiNote: 67, onsetMs: 0, durationMs: 240, velocityPermille: 740),
                RailSoundscapeChimeNote(midiNote: 72, onsetMs: 240, durationMs: 240, velocityPermille: 820),
                RailSoundscapeChimeNote(midiNote: 74, onsetMs: 480, durationMs: 240, velocityPermille: 860),
                RailSoundscapeChimeNote(midiNote: 76, onsetMs: 720, durationMs: 280, velocityPermille: 900),
                RailSoundscapeChimeNote(midiNote: 72, onsetMs: 1_000, durationMs: 520, velocityPermille: 840),
            ]
        ),
        RailSoundscapeChimeSequence(
            id: "orig-w1-lightrail-triad-bloom",
            vehicleClass: .lightRail,
            scaleKind: .majorTriad,
            rootMidiNote: 65,
            notes: [
                RailSoundscapeChimeNote(midiNote: 65, onsetMs: 0, durationMs: 240, velocityPermille: 720),
                RailSoundscapeChimeNote(midiNote: 69, onsetMs: 240, durationMs: 240, velocityPermille: 800),
                RailSoundscapeChimeNote(midiNote: 72, onsetMs: 480, durationMs: 280, velocityPermille: 860),
                RailSoundscapeChimeNote(midiNote: 77, onsetMs: 760, durationMs: 520, velocityPermille: 900),
            ]
        ),
        RailSoundscapeChimeSequence(
            id: "orig-w1-interchange-chord-cadence",
            vehicleClass: nil,
            scaleKind: .majorSeventhChord,
            rootMidiNote: 60,
            notes: [
                RailSoundscapeChimeNote(midiNote: 60, onsetMs: 0, durationMs: 240, velocityPermille: 700),
                RailSoundscapeChimeNote(midiNote: 64, onsetMs: 240, durationMs: 240, velocityPermille: 760),
                RailSoundscapeChimeNote(midiNote: 67, onsetMs: 480, durationMs: 240, velocityPermille: 820),
                RailSoundscapeChimeNote(midiNote: 71, onsetMs: 720, durationMs: 280, velocityPermille: 860),
                RailSoundscapeChimeNote(midiNote: 72, onsetMs: 1_000, durationMs: 600, velocityPermille: 920),
            ]
        ),
    ]

    public static func chimeSequence(id: String) -> RailSoundscapeChimeSequence? {
        chimeSequences.first { $0.id == id }
    }

    public static func isOriginalChimeID(_ id: String) -> Bool {
        guard id.hasPrefix("orig-w1-"), id.count > 8 else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (97...122).contains(v) || (48...57).contains(v) || v == 45
        }
    }

    // MARK: FNV-1a 64-bit Digest

    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash = fnvOffsetBasis
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* fnvPrime
        }
        return hash
    }

    // MARK: 16 Cross-Platform Standard Cases

    public static let cases: [RailSoundscapeStandardCase] = [
        RailSoundscapeStandardCase(
            id: "C01",
            input: RailSoundscapeFrameInput(speedKmh: 300, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside, distanceM: 25, inTunnel: false, onViaduct: true, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=exterior-trackside|spd=300|d=25|aud=true|prop=620|rail=680|wind=960|viad=880|plat=0|chime=0|mst=1000|atten=1000|lp=18000|wet=80|er=8:384|dec=180|del=72:3498|cid=-",
            digest: 0xb715_95b3_a315_6438
        ),
        RailSoundscapeStandardCase(
            id: "C02",
            input: RailSoundscapeFrameInput(speedKmh: 300, vehicleClass: .highSpeedViaduct, cameraView: .cabInterior, distanceM: 80, inTunnel: false, onViaduct: true, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=cab-interior|spd=300|d=0|aud=true|prop=545|rail=312|wind=364|viad=457|plat=0|chime=0|mst=828|atten=1000|lp=3200|wet=54|er=8:384|dec=180|del=0:0|cid=-",
            digest: 0x975f_b8da_708d_f0aa
        ),
        RailSoundscapeStandardCase(
            id: "C03",
            input: RailSoundscapeFrameInput(speedKmh: 300, vehicleClass: .highSpeedViaduct, cameraView: .passengerSaloon, distanceM: 80, inTunnel: false, onViaduct: true, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=passenger-saloon|spd=300|d=0|aud=true|prop=334|rail=231|wind=211|viad=352|plat=0|chime=0|mst=546|atten=1000|lp=2600|wet=44|er=8:384|dec=180|del=0:0|cid=-",
            digest: 0x7bd3_aba6_d9d1_a512
        ),
        RailSoundscapeStandardCase(
            id: "C04",
            input: RailSoundscapeFrameInput(speedKmh: 260, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside, distanceM: 40, inTunnel: true, onViaduct: true, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=exterior-trackside|spd=260|d=40|aud=true|prop=341|rail=444|wind=613|viad=0|plat=0|chime=0|mst=809|atten=625|lp=6200|wet=680|er=18:864|dec=1450|del=116:5597|cid=-",
            digest: 0xe783_bcb3_fbf9_1ee2
        ),
        RailSoundscapeStandardCase(
            id: "C05",
            input: RailSoundscapeFrameInput(speedKmh: 260, vehicleClass: .highSpeedViaduct, cameraView: .exteriorAerial, distanceM: 180, inTunnel: true, onViaduct: false, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=exterior-aerial|spd=260|d=180|aud=true|prop=0|rail=21|wind=24|viad=0|plat=0|chime=0|mst=29|atten=138|lp=1200|wet=120|er=28:1344|dec=900|del=524:25189|cid=-",
            digest: 0x89f6_b6a1_aa8a_4123
        ),
        RailSoundscapeStandardCase(
            id: "C06",
            input: RailSoundscapeFrameInput(speedKmh: 0, vehicleClass: .freightDiesel, cameraView: .exteriorTrackside, distanceM: 30, inTunnel: false, onViaduct: false, atPlatform: false),
            expected: "v=freight-diesel|cam=exterior-trackside|spd=0|d=30|aud=true|prop=460|rail=0|wind=0|viad=0|plat=0|chime=0|mst=460|atten=1000|lp=12500|wet=0|er=0:0|dec=0|del=87:4198|cid=-",
            digest: 0xbd60_b6de_3a3d_add5
        ),
        RailSoundscapeStandardCase(
            id: "C07",
            input: RailSoundscapeFrameInput(speedKmh: 85, vehicleClass: .freightDiesel, cameraView: .exteriorTrackside, distanceM: 50, inTunnel: false, onViaduct: false, atPlatform: false),
            expected: "v=freight-diesel|cam=exterior-trackside|spd=85|d=50|aud=true|prop=510|rail=514|wind=134|viad=0|plat=0|chime=0|mst=675|atten=600|lp=12380|wet=0|er=0:0|dec=0|del=145:6997|cid=-",
            digest: 0xd1d1_1263_cc24_768f
        ),
        RailSoundscapeStandardCase(
            id: "C08",
            input: RailSoundscapeFrameInput(speedKmh: 70, vehicleClass: .freightDiesel, cameraView: .cabInterior, distanceM: 10, inTunnel: false, onViaduct: true, atPlatform: false),
            expected: "v=freight-diesel|cam=cab-interior|spd=70|d=0|aud=true|prop=688|rail=347|wind=48|viad=276|plat=0|chime=0|mst=855|atten=1000|lp=2600|wet=54|er=8:384|dec=180|del=0:0|cid=-",
            digest: 0xafd3_0f56_738d_8aea
        ),
        RailSoundscapeStandardCase(
            id: "C09",
            input: RailSoundscapeFrameInput(speedKmh: 90, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 40, inTunnel: false, onViaduct: false, atPlatform: false),
            expected: "v=commuter-emu|cam=exterior-trackside|spd=90|d=40|aud=true|prop=370|rail=315|wind=130|viad=0|plat=0|chime=0|mst=481|atten=500|lp=16380|wet=0|er=0:0|dec=0|del=116:5597|cid=-",
            digest: 0xc251_ad87_f1d6_9c2e
        ),
        RailSoundscapeStandardCase(
            id: "C10",
            input: RailSoundscapeFrameInput(speedKmh: 25, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20, inTunnel: false, onViaduct: false, atPlatform: true),
            expected: "v=commuter-emu|cam=exterior-trackside|spd=25|d=20|aud=true|prop=306|rail=304|wind=0|viad=0|plat=520|chime=820|mst=1000|atten=1000|lp=16500|wet=180|er=12:576|dec=420|del=58:2798|cid=orig-w1-commuter-pentatonic-wave",
            digest: 0x5fda_bdb6_08ec_6559
        ),
        RailSoundscapeStandardCase(
            id: "C11",
            input: RailSoundscapeFrameInput(speedKmh: 50, vehicleClass: .commuterEMU, cameraView: .passengerSaloon, distanceM: 15, inTunnel: false, onViaduct: false, atPlatform: true),
            expected: "v=commuter-emu|cam=passenger-saloon|spd=50|d=0|aud=true|prop=254|rail=145|wind=0|viad=0|plat=187|chime=303|mst=449|atten=1000|lp=3400|wet=100|er=12:576|dec=420|del=0:0|cid=orig-w1-commuter-pentatonic-wave",
            digest: 0x5134_bb26_4a5a_d43d
        ),
        RailSoundscapeStandardCase(
            id: "C12",
            input: RailSoundscapeFrameInput(speedKmh: 30, vehicleClass: .commuterEMU, cameraView: .cabInterior, distanceM: 5, inTunnel: true, onViaduct: false, atPlatform: true),
            expected: "v=commuter-emu|cam=cab-interior|spd=30|d=0|aud=true|prop=299|rail=178|wind=0|viad=0|plat=145|chime=508|mst=663|atten=1000|lp=3570|wet=503|er=24:1152|dec=1800|del=0:0|cid=orig-w1-commuter-pentatonic-wave",
            digest: 0x7b0f_1fb5_801f_8045
        ),
        RailSoundscapeStandardCase(
            id: "C13",
            input: RailSoundscapeFrameInput(speedKmh: 45, vehicleClass: .lightRail, cameraView: .exteriorTrackside, distanceM: 15, inTunnel: false, onViaduct: false, atPlatform: false),
            expected: "v=light-rail|cam=exterior-trackside|spd=45|d=15|aud=true|prop=537|rail=455|wind=55|viad=0|plat=0|chime=0|mst=664|atten=1000|lp=15500|wet=0|er=0:0|dec=0|del=43:2099|cid=-",
            digest: 0x859f_d750_2c39_6e30
        ),
        RailSoundscapeStandardCase(
            id: "C14",
            input: RailSoundscapeFrameInput(speedKmh: 0, vehicleClass: .lightRail, cameraView: .exteriorTrackside, distanceM: 35, inTunnel: false, onViaduct: true, atPlatform: true),
            expected: "v=light-rail|cam=exterior-trackside|spd=0|d=35|aud=true|prop=47|rail=0|wind=0|viad=0|plat=485|chime=765|mst=898|atten=428|lp=15380|wet=220|er=12:576|dec=420|del=102:4897|cid=orig-w1-lightrail-triad-bloom",
            digest: 0x3b43_4acf_7502_3536
        ),
        RailSoundscapeStandardCase(
            id: "C15",
            input: RailSoundscapeFrameInput(speedKmh: 300, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside, distanceM: 1_199, inTunnel: false, onViaduct: true, atPlatform: false),
            expected: "v=high-speed-viaduct|cam=exterior-trackside|spd=300|d=1199|aud=true|prop=0|rail=0|wind=19|viad=17|plat=0|chime=0|mst=23|atten=20|lp=10956|wet=80|er=8:384|dec=180|del=3495:167790|cid=-",
            digest: 0x17b2_0c22_78eb_e39b
        ),
        RailSoundscapeStandardCase(
            id: "C16",
            input: RailSoundscapeFrameInput(speedKmh: 999, vehicleClass: .highSpeedViaduct, cameraView: .exteriorAerial, distanceM: 9_999, inTunnel: true, onViaduct: true, atPlatform: true),
            expected: "v=high-speed-viaduct|cam=exterior-aerial|spd=400|d=5000|aud=false|prop=0|rail=0|wind=0|viad=0|plat=0|chime=0|mst=0|atten=0|lp=1200|wet=120|er=28:1344|dec=900|del=14577:699708|cid=-",
            digest: 0x55ff_891d_4217_3501
        ),
    ]
}
