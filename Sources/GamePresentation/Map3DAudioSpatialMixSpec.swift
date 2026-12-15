import Foundation

// Decision 1517 (MAP3D-AUDIO-SPATIAL-MIX-OCCLUSION-SPEC): how loud each
// sound of the 3D map is at a distance and a speed, how a tunnel, an
// underground station, a steel bridge or the buildings between the sound
// and the camera colour it, and which sounds keep a voice when a device
// cannot play them all. Presentation only: GameCore and saved games never
// read or store it, and every value is an integer — metres (m), kilometres
// per hour (kmh), hertz (Hz), permille (0 ... 1_000) and tenths of a
// decibel (deciDb, -120 = -12.0 dB). The formulas are in
// ``Map3DAudioSpatialMixEngine``; `tools/map3d-preview/audio_spatial_mix_audit.py`
// recomputes every verification case from this file.

/// The six kinds of sound the 3D map places in space.
public enum Map3DAudioSourceCategory: String, CaseIterable, Sendable, Equatable, Codable {
    /// The traction motor and its inverter whine, louder with speed.
    case tractionMotor
    /// Wheels over rail joints and the rolling roar; silent at a standstill.
    case railJointRoll
    /// A level crossing's warning bell (the gate of decision 941).
    case crossingBell
    /// A platform's departure melody or an arrival announcement.
    case stationChimeTTS
    /// A train's horn or whistle.
    case hornWhistle
    /// The city, sea wind or river bed under everything else.
    case ambientCityNature
}

/// How a source fades between its reference distance and its last audible metre.
public enum Map3DAudioRolloff: String, CaseIterable, Sendable, Equatable, Codable {
    /// Straight down from full at the reference distance to nothing at the last audible metre.
    case linear
    /// Reference distance over distance (the clamped inverse-distance law), cut at the last audible metre.
    case inverse
}

/// Where a source or the camera is.
public enum Map3DAcousticEnvironment: String, CaseIterable, Sendable, Equatable, Codable {
    case openAir
    case insideTunnel
    case steelBridge
    case undergroundStation
    case urbanCanyon
}

/// The four device classes by memory, each with its own voice budget.
public enum Map3DAudioDeviceTier: String, CaseIterable, Sendable, Equatable, Codable {
    case gb4
    case gb6
    case gb8
    case gb12Plus
}

/// Whether a value follows from arithmetic or is the game's own choice
/// still waiting for listening on devices.
public enum Map3DAudioValueBasis: String, CaseIterable, Sendable, Equatable, Codable {
    case exactMath
    case gameDefault
}

/// One kind of sound: how far it carries, how it fades, how speed scales
/// it, and how much it matters when voices run short.
public struct Map3DAudioSourceProfile: Sendable, Equatable, Codable {
    public let category: Map3DAudioSourceCategory
    /// Full loudness at this distance and nearer.
    public let refDistanceM: Int
    /// Silent beyond this distance.
    public let maxAudibleDistanceM: Int
    /// Below this speed a speed-scaled source is silent.
    public let minSpeedKmh: Int
    /// The speed at which a speed-scaled source is at full loudness;
    /// 0 for a source speed does not scale.
    public let fullSpeedKmh: Int
    /// What a speed-scaled source keeps at `minSpeedKmh` (a stopped
    /// train's auxiliary power for the motor).
    public let stationaryFloorPermille: Int
    public let rolloff: Map3DAudioRolloff
    public let priority: Int

    public init(category: Map3DAudioSourceCategory, refDistanceM: Int, maxAudibleDistanceM: Int, minSpeedKmh: Int, fullSpeedKmh: Int, stationaryFloorPermille: Int, rolloff: Map3DAudioRolloff, priority: Int) {
        self.category = category
        self.refDistanceM = refDistanceM
        self.maxAudibleDistanceM = maxAudibleDistanceM
        self.minSpeedKmh = minSpeedKmh
        self.fullSpeedKmh = fullSpeedKmh
        self.stationaryFloorPermille = stationaryFloorPermille
        self.rolloff = rolloff
        self.priority = priority
    }
}

/// One acoustic environment: whether it closes a sound in, and the
/// reverb a camera standing in it hears when source and camera are both
/// outside.
public struct Map3DAcousticEnvironmentProfile: Sendable, Equatable, Codable {
    public let environment: Map3DAcousticEnvironment
    public let isEnclosed: Bool
    public let openReverbWetPermille: Int

    public init(environment: Map3DAcousticEnvironment, isEnclosed: Bool, openReverbWetPermille: Int) {
        self.environment = environment
        self.isEnclosed = isEnclosed
        self.openReverbWetPermille = openReverbWetPermille
    }
}

/// A device class's hard limit of spatial voices playing at once.
public struct Map3DAudioDeviceQuota: Sendable, Equatable, Codable {
    public let tier: Map3DAudioDeviceTier
    public let maxActiveVoices: Int

    public init(tier: Map3DAudioDeviceTier, maxActiveVoices: Int) {
        self.tier = tier
        self.maxActiveVoices = maxActiveVoices
    }
}

/// One named value of the contract, with its unit and basis; the
/// `gameDefault` ones are the pending list.
public struct Map3DAudioTunable: Sendable, Equatable, Codable {
    public let key: String
    public let value: Int
    public let unit: String
    public let basis: Map3DAudioValueBasis
    public let note: String

    public init(key: String, value: Int, unit: String, basis: Map3DAudioValueBasis, note: String) {
        self.key = key
        self.value = value
        self.unit = unit
        self.basis = basis
        self.note = note
    }
}

/// One sound placed in the world for the mixer to weigh.
public struct Map3DAudioVoiceInput: Sendable, Equatable, Codable {
    public let sourceID: String
    public let category: Map3DAudioSourceCategory
    public let distanceM: Int
    public let speedKmh: Int
    public let sourceEnvironment: Map3DAcousticEnvironment
    public let listenerEnvironment: Map3DAcousticEnvironment
    /// Buildings on the line of sight from the camera to the source.
    public let occludingBuildings: Int
    /// The source belongs to the train the camera follows.
    public let isFollowedTrain: Bool

    public init(sourceID: String, category: Map3DAudioSourceCategory, distanceM: Int, speedKmh: Int, sourceEnvironment: Map3DAcousticEnvironment, listenerEnvironment: Map3DAcousticEnvironment, occludingBuildings: Int, isFollowedTrain: Bool) {
        self.sourceID = sourceID
        self.category = category
        self.distanceM = distanceM
        self.speedKmh = speedKmh
        self.sourceEnvironment = sourceEnvironment
        self.listenerEnvironment = listenerEnvironment
        self.occludingBuildings = occludingBuildings
        self.isFollowedTrain = isFollowedTrain
    }

    /// A voice written as `id|category|distanceM|speedKmh|sourceEnv|listenerEnv|occluders|followed(0/1)`,
    /// the form the verification cases use; nil when a field is missing,
    /// unknown or negative, or the id is empty or not ASCII.
    public init?(spec: String) {
        let fields = spec.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 8,
              !fields[0].isEmpty, fields[0].utf8.allSatisfy({ $0 < 128 }),
              let category = Map3DAudioSourceCategory(rawValue: fields[1]),
              let distance = Int(fields[2]), distance >= 0,
              let speed = Int(fields[3]), speed >= 0,
              let source = Map3DAcousticEnvironment(rawValue: fields[4]),
              let listener = Map3DAcousticEnvironment(rawValue: fields[5]),
              let occluders = Int(fields[6]), occluders >= 0,
              fields[7] == "0" || fields[7] == "1"
        else { return nil }
        self.init(sourceID: fields[0], category: category, distanceM: distance, speedKmh: speed, sourceEnvironment: source, listenerEnvironment: listener, occludingBuildings: occluders, isFollowedTrain: fields[7] == "1")
    }
}

/// One real place the contract is checked against.
public struct Map3DAudioScenario: Sendable, Equatable, Codable {
    public let id: String
    public let region: String
    public let title: String
    public let summary: String

    public init(id: String, region: String, title: String, summary: String) {
        self.id = id
        self.region = region
        self.title = title
        self.summary = summary
    }
}

/// Whether a case weighs each voice alone or mixes them on one device.
public enum Map3DAudioCaseKind: String, CaseIterable, Sendable, Equatable, Codable {
    case voice
    case mix
}

/// One verification case: its voices and the exact text the engine prints for them.
public struct Map3DAudioVerificationCase: Sendable, Equatable, Codable {
    public let id: String
    public let scenarioID: String
    public let kind: Map3DAudioCaseKind
    /// The device of a `mix` case; nil for a `voice` case.
    public let deviceTier: Map3DAudioDeviceTier?
    public let voices: [String]
    public let expected: [String]

    public init(id: String, scenarioID: String, kind: Map3DAudioCaseKind, deviceTier: Map3DAudioDeviceTier?, voices: [String], expected: [String]) {
        self.id = id
        self.scenarioID = scenarioID
        self.kind = kind
        self.deviceTier = deviceTier
        self.voices = voices
        self.expected = expected
    }
}

/// The contract's values, scenarios and verification cases.
public enum Map3DAudioSpatialMixRegistry {
    // MARK: Constants

    /// Full loudness; every gain is capped here.
    public static let gainCeilingPermille = 1_000
    /// -60.0 dB: the attenuation reported for silence.
    public static let silenceDeciDb = -600
    /// Added to a train's motor and rolling sound on a steel bridge.
    public static let bridgeResonanceBoostPermille = 200
    /// Low-pass cutoff in the open with nothing in the way.
    public static let openAirLowPassHz = 18_000
    /// Taken off the cutoff by each building on the line of sight.
    public static let occlusionStepHz = 2_500
    /// The lowest cutoff buildings can bring.
    public static let occlusionFloorHz = 2_200
    /// Cutoff when one of source and camera is in a tunnel or underground and the other is not.
    public static let muffledLowPassHz = 1_200
    /// Gain factor for the same case.
    public static let muffledGainPermille = 350
    /// Cutoff when source and camera are both in a tunnel or an underground station.
    public static let enclosedLowPassHz = 6_500
    /// Reverb when source and camera are both enclosed.
    public static let enclosedReverbWetPermille = 450
    /// The followed train's motor and rolling sound rank here.
    public static let followedTrainPriority = 75
    /// A chime, announcement or horn this loud ducks the ambience and the music.
    public static let duckTriggerPermille = 500
    /// What the ambience and the music are multiplied by while ducked.
    public static let duckGainPermille = 650

    // MARK: Tables

    public static let sources: [Map3DAudioSourceProfile] = [
        Map3DAudioSourceProfile(category: .tractionMotor, refDistanceM: 20, maxAudibleDistanceM: 600, minSpeedKmh: 0, fullSpeedKmh: 160, stationaryFloorPermille: 150, rolloff: .inverse, priority: 55),
        Map3DAudioSourceProfile(category: .railJointRoll, refDistanceM: 15, maxAudibleDistanceM: 500, minSpeedKmh: 3, fullSpeedKmh: 130, stationaryFloorPermille: 0, rolloff: .inverse, priority: 45),
        Map3DAudioSourceProfile(category: .crossingBell, refDistanceM: 10, maxAudibleDistanceM: 250, minSpeedKmh: 0, fullSpeedKmh: 0, stationaryFloorPermille: 0, rolloff: .linear, priority: 80),
        Map3DAudioSourceProfile(category: .stationChimeTTS, refDistanceM: 30, maxAudibleDistanceM: 200, minSpeedKmh: 0, fullSpeedKmh: 0, stationaryFloorPermille: 0, rolloff: .linear, priority: 90),
        Map3DAudioSourceProfile(category: .hornWhistle, refDistanceM: 50, maxAudibleDistanceM: 2_000, minSpeedKmh: 0, fullSpeedKmh: 0, stationaryFloorPermille: 0, rolloff: .inverse, priority: 100),
        Map3DAudioSourceProfile(category: .ambientCityNature, refDistanceM: 100, maxAudibleDistanceM: 800, minSpeedKmh: 0, fullSpeedKmh: 0, stationaryFloorPermille: 0, rolloff: .linear, priority: 20),
    ]

    public static let environments: [Map3DAcousticEnvironmentProfile] = [
        Map3DAcousticEnvironmentProfile(environment: .openAir, isEnclosed: false, openReverbWetPermille: 0),
        Map3DAcousticEnvironmentProfile(environment: .insideTunnel, isEnclosed: true, openReverbWetPermille: 0),
        Map3DAcousticEnvironmentProfile(environment: .steelBridge, isEnclosed: false, openReverbWetPermille: 0),
        Map3DAcousticEnvironmentProfile(environment: .undergroundStation, isEnclosed: true, openReverbWetPermille: 0),
        Map3DAcousticEnvironmentProfile(environment: .urbanCanyon, isEnclosed: false, openReverbWetPermille: 150),
    ]

    public static let deviceQuotas: [Map3DAudioDeviceQuota] = [
        Map3DAudioDeviceQuota(tier: .gb4, maxActiveVoices: 12),
        Map3DAudioDeviceQuota(tier: .gb6, maxActiveVoices: 18),
        Map3DAudioDeviceQuota(tier: .gb8, maxActiveVoices: 24),
        Map3DAudioDeviceQuota(tier: .gb12Plus, maxActiveVoices: 32),
    ]

    /// round(1_000_000 × 10^(−k/20)) for k = 0 ... 60 dB: gain in parts per
    /// million at each whole decibel. The engine looks gains up here and
    /// interpolates tenths of a decibel in integers.
    public static let decibelTablePpm: [Int] = [
        1_000_000, 891_251, 794_328, 707_946, 630_957, 562_341, 501_187, 446_684, 398_107, 354_813,
        316_228, 281_838, 251_189, 223_872, 199_526, 177_828, 158_489, 141_254, 125_893, 112_202,
        100_000, 89_125, 79_433, 70_795, 63_096, 56_234, 50_119, 44_668, 39_811, 35_481,
        31_623, 28_184, 25_119, 22_387, 19_953, 17_783, 15_849, 14_125, 12_589, 11_220,
        10_000, 8_913, 7_943, 7_079, 6_310, 5_623, 5_012, 4_467, 3_981, 3_548,
        3_162, 2_818, 2_512, 2_239, 1_995, 1_778, 1_585, 1_413, 1_259, 1_122,
        1_000,
    ]

    // MARK: Named values

    public static let tunables: [Map3DAudioTunable] = [
        Map3DAudioTunable(key: "gainCeilingPermille", value: 1_000, unit: "permille", basis: .exactMath, note: "Full scale of every gain."),
        Map3DAudioTunable(key: "silenceDeciDb", value: -600, unit: "deciDb", basis: .exactMath, note: "Bottom of the 0 to 60 dB table, reported for silence."),
        Map3DAudioTunable(key: "tractionMotor.refDistanceM", value: 20, unit: "m", basis: .gameDefault, note: "Motor at full loudness within one car length."),
        Map3DAudioTunable(key: "tractionMotor.maxAudibleDistanceM", value: 600, unit: "m", basis: .gameDefault, note: "Motor whine gone beyond 600 m."),
        Map3DAudioTunable(key: "tractionMotor.minSpeedKmh", value: 0, unit: "kmh", basis: .gameDefault, note: "The motor never goes fully quiet: auxiliary power at rest."),
        Map3DAudioTunable(key: "tractionMotor.fullSpeedKmh", value: 160, unit: "kmh", basis: .gameDefault, note: "Motor at full loudness from 160 km/h."),
        Map3DAudioTunable(key: "tractionMotor.stationaryFloorPermille", value: 150, unit: "permille", basis: .gameDefault, note: "Auxiliary power and compressor hum of a stopped train."),
        Map3DAudioTunable(key: "tractionMotor.priority", value: 55, unit: "rank", basis: .gameDefault, note: "Other trains' motors."),
        Map3DAudioTunable(key: "railJointRoll.refDistanceM", value: 15, unit: "m", basis: .gameDefault, note: "Wheel and joint sound at full loudness beside the track."),
        Map3DAudioTunable(key: "railJointRoll.maxAudibleDistanceM", value: 500, unit: "m", basis: .gameDefault, note: "Rolling sound gone beyond 500 m."),
        Map3DAudioTunable(key: "railJointRoll.minSpeedKmh", value: 3, unit: "kmh", basis: .gameDefault, note: "No rolling sound below walking pace."),
        Map3DAudioTunable(key: "railJointRoll.fullSpeedKmh", value: 130, unit: "kmh", basis: .gameDefault, note: "Rolling sound at full loudness from 130 km/h."),
        Map3DAudioTunable(key: "railJointRoll.stationaryFloorPermille", value: 0, unit: "permille", basis: .gameDefault, note: "Nothing rolls at rest."),
        Map3DAudioTunable(key: "railJointRoll.priority", value: 45, unit: "rank", basis: .gameDefault, note: "Other trains' rolling sound."),
        Map3DAudioTunable(key: "crossingBell.refDistanceM", value: 10, unit: "m", basis: .gameDefault, note: "Bell at full loudness at the gate."),
        Map3DAudioTunable(key: "crossingBell.maxAudibleDistanceM", value: 250, unit: "m", basis: .gameDefault, note: "Bell gone beyond 250 m."),
        Map3DAudioTunable(key: "crossingBell.priority", value: 80, unit: "rank", basis: .gameDefault, note: "Safety sound, above any train."),
        Map3DAudioTunable(key: "stationChimeTTS.refDistanceM", value: 30, unit: "m", basis: .gameDefault, note: "Melody or announcement at full loudness on the platform."),
        Map3DAudioTunable(key: "stationChimeTTS.maxAudibleDistanceM", value: 200, unit: "m", basis: .gameDefault, note: "Platform speakers gone beyond 200 m."),
        Map3DAudioTunable(key: "stationChimeTTS.priority", value: 90, unit: "rank", basis: .gameDefault, note: "Platform melody and announcement."),
        Map3DAudioTunable(key: "hornWhistle.refDistanceM", value: 50, unit: "m", basis: .gameDefault, note: "Horn at full loudness within 50 m."),
        Map3DAudioTunable(key: "hornWhistle.maxAudibleDistanceM", value: 2_000, unit: "m", basis: .gameDefault, note: "Horn gone beyond 2 km."),
        Map3DAudioTunable(key: "hornWhistle.priority", value: 100, unit: "rank", basis: .gameDefault, note: "Highest: a horn is never dropped for another sound."),
        Map3DAudioTunable(key: "ambientCityNature.refDistanceM", value: 100, unit: "m", basis: .gameDefault, note: "Ambience bed at full loudness within 100 m."),
        Map3DAudioTunable(key: "ambientCityNature.maxAudibleDistanceM", value: 800, unit: "m", basis: .gameDefault, note: "Ambience bed gone beyond 800 m."),
        Map3DAudioTunable(key: "ambientCityNature.priority", value: 20, unit: "rank", basis: .gameDefault, note: "Lowest: dropped first."),
        Map3DAudioTunable(key: "followedTrainPriority", value: 75, unit: "rank", basis: .gameDefault, note: "The followed train's motor and rolling sound."),
        Map3DAudioTunable(key: "bridgeResonanceBoostPermille", value: 200, unit: "permille", basis: .gameDefault, note: "Steel bridge rumble added to motor and rolling sound."),
        Map3DAudioTunable(key: "openAirLowPassHz", value: 18_000, unit: "Hz", basis: .gameDefault, note: "Nothing in the way."),
        Map3DAudioTunable(key: "occlusionStepHz", value: 2_500, unit: "Hz", basis: .gameDefault, note: "Each building on the line of sight."),
        Map3DAudioTunable(key: "occlusionFloorHz", value: 2_200, unit: "Hz", basis: .gameDefault, note: "Buildings never bring the cutoff lower."),
        Map3DAudioTunable(key: "muffledLowPassHz", value: 1_200, unit: "Hz", basis: .gameDefault, note: "A train in a tunnel heard from outside, or the reverse."),
        Map3DAudioTunable(key: "muffledGainPermille", value: 350, unit: "permille", basis: .gameDefault, note: "The same case's loss of loudness."),
        Map3DAudioTunable(key: "enclosedLowPassHz", value: 6_500, unit: "Hz", basis: .gameDefault, note: "Train and camera in the same tunnel or underground station."),
        Map3DAudioTunable(key: "enclosedReverbWetPermille", value: 450, unit: "permille", basis: .gameDefault, note: "The same case's reverb."),
        Map3DAudioTunable(key: "urbanCanyon.openReverbWetPermille", value: 150, unit: "permille", basis: .gameDefault, note: "Reflections between high-rises."),
        Map3DAudioTunable(key: "duckTriggerPermille", value: 500, unit: "permille", basis: .gameDefault, note: "A chime, announcement or horn this loud ducks the bed."),
        Map3DAudioTunable(key: "duckGainPermille", value: 650, unit: "permille", basis: .gameDefault, note: "Ambience and music at 650 permille while ducked."),
        Map3DAudioTunable(key: "maxActiveVoices.gb4", value: 12, unit: "voices", basis: .gameDefault, note: "4 GB devices."),
        Map3DAudioTunable(key: "maxActiveVoices.gb6", value: 18, unit: "voices", basis: .gameDefault, note: "6 GB devices."),
        Map3DAudioTunable(key: "maxActiveVoices.gb8", value: 24, unit: "voices", basis: .gameDefault, note: "8 GB devices."),
        Map3DAudioTunable(key: "maxActiveVoices.gb12Plus", value: 32, unit: "voices", basis: .gameDefault, note: "12 GB and larger devices."),
    ]

    // MARK: Scenarios

    public static let scenarios: [Map3DAudioScenario] = [
        Map3DAudioScenario(id: "tokyo-shinjuku-rush", region: "jp-tokyo", title: "東京新宿尖峰：36 個聲源搶 4 GB 舊機的 12 聲道", summary: "Departure melody, the followed train and the nearest crossing keep their voices; distant rolling sound and the city bed are dropped."),
        Map3DAudioScenario(id: "taitung-sanli-tunnel", region: "taiwan", title: "臺東線山里隧道：列車進洞、鏡頭在洞外", summary: "The train is muffled to 1,200 Hz and 350 permille while the camera waits at the portal."),
        Map3DAudioScenario(id: "taipei-metro-underground", region: "taiwan", title: "台北捷運板南線地下月台", summary: "Train and camera share the underground platform: 450 permille reverb, 6,500 Hz."),
        Map3DAudioScenario(id: "osaka-subway-underground", region: "jp-kansai", title: "大阪地下鐵御堂筋線地下月台的發車旋律", summary: "The platform melody rings in the underground hall with the same reverb."),
        Map3DAudioScenario(id: "river-steel-truss-bridge", region: "taiwan", title: "跨河鋼桁橋：輪軌與馬達轟鳴", summary: "Rolling and motor sound gain 200 permille on the steel bridge, capped at 1,000; a bell on the bridge does not."),
        Map3DAudioScenario(id: "taiwan-level-crossing-wait", region: "taiwan", title: "平交道停等警鈴", summary: "The bell fades straight down from the gate and is silent at its last audible metre."),
        Map3DAudioScenario(id: "taiwan-station-stopped-train", region: "taiwan", title: "站內靜止列車 0 km/h", summary: "Wheels are silent at rest; the motor keeps its 150 permille auxiliary hum."),
        Map3DAudioScenario(id: "hongkong-urban-canyon", region: "hongkong", title: "香港旺角高樓峽谷：東鐵線隔著大樓", summary: "Three buildings bring the cutoff to 10,500 Hz; eight or more reach the 2,200 Hz floor."),
        Map3DAudioScenario(id: "taipei-main-tts-duck", region: "taiwan", title: "台北車站地下月台到站廣播觸發閃避", summary: "An announcement at 500 permille ducks the hall ambience and the music to 650 permille."),
        Map3DAudioScenario(id: "fukuoka-seaside-chime", region: "fukuoka", title: "香椎線海之中道：海風與遠處旋律", summary: "A melody and a horn just under 500 permille leave the sea wind and the music untouched."),
        Map3DAudioScenario(id: "rovaniemi-snowfield-horn", region: "rovaniemi", title: "羅瓦涅米雪原：兩公里外的鳴笛", summary: "A horn is still heard at 2,000 m and silent one metre further."),
        Map3DAudioScenario(id: "kansai-gb6-junction", region: "jp-kansai", title: "京都近郊平交道群：6 GB 裝置的同級破平", summary: "Four bells at the same distance and the followed train's two sounds are ordered by id when voices run out."),
    ]

    // MARK: Verification cases

    public static let verificationCases: [Map3DAudioVerificationCase] = [
        Map3DAudioVerificationCase(
            id: "C01-shinjuku-gb4-36-voices",
            scenarioID: "tokyo-shinjuku-rush",
            kind: .mix,
            deviceTier: .gb4,
            voices: [
                "chime-shinjuku-p14|stationChimeTTS|20|0|openAir|urbanCanyon|0|0",
                "follow-e235-motor|tractionMotor|18|35|openAir|urbanCanyon|0|1",
                "follow-e235-rail|railJointRoll|18|35|openAir|urbanCanyon|0|1",
                "xing-okubo-1|crossingBell|90|0|openAir|urbanCanyon|1|0",
                "xing-far-2|crossingBell|320|0|openAir|urbanCanyon|2|0",
                "xing-far-3|crossingBell|410|0|openAir|urbanCanyon|2|0",
                "chuo-rapid-01-motor|tractionMotor|40|45|openAir|urbanCanyon|0|0",
                "chuo-rapid-02-motor|tractionMotor|55|30|openAir|urbanCanyon|0|0",
                "sobu-local-03-motor|tractionMotor|70|60|openAir|urbanCanyon|0|0",
                "yamanote-05-motor|tractionMotor|70|60|openAir|urbanCanyon|0|0",
                "yamanote-04-motor|tractionMotor|95|25|openAir|urbanCanyon|0|0",
                "saikyo-06-motor|tractionMotor|130|70|openAir|urbanCanyon|1|0",
                "shonan-07-motor|tractionMotor|180|40|openAir|urbanCanyon|1|0",
                "odakyu-08-motor|tractionMotor|240|80|openAir|urbanCanyon|1|0",
                "keio-09-motor|tractionMotor|330|90|openAir|urbanCanyon|1|0",
                "marunouchi-10-motor|tractionMotor|450|65|openAir|urbanCanyon|1|0",
                "chuo-rapid-01-rail|railJointRoll|30|45|openAir|urbanCanyon|0|0",
                "chuo-rapid-02-rail|railJointRoll|45|30|openAir|urbanCanyon|0|0",
                "sobu-local-03-rail|railJointRoll|60|60|openAir|urbanCanyon|0|0",
                "yamanote-05-rail|railJointRoll|85|60|openAir|urbanCanyon|0|0",
                "yamanote-04-rail|railJointRoll|110|25|openAir|urbanCanyon|1|0",
                "saikyo-06-rail|railJointRoll|150|70|openAir|urbanCanyon|1|0",
                "shonan-07-rail|railJointRoll|210|40|openAir|urbanCanyon|1|0",
                "odakyu-08-rail|railJointRoll|280|80|openAir|urbanCanyon|1|0",
                "keio-09-rail|railJointRoll|360|90|openAir|urbanCanyon|1|0",
                "marunouchi-10-rail|railJointRoll|480|65|openAir|urbanCanyon|1|0",
                "ambient-shinjuku-01|ambientCityNature|120|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-02|ambientCityNature|160|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-03|ambientCityNature|200|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-04|ambientCityNature|260|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-05|ambientCityNature|320|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-06|ambientCityNature|400|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-07|ambientCityNature|480|0|urbanCanyon|urbanCanyon|1|0",
                "ambient-shinjuku-08|ambientCityNature|560|0|urbanCanyon|urbanCanyon|2|0",
                "ambient-shinjuku-09|ambientCityNature|640|0|urbanCanyon|urbanCanyon|0|0",
                "ambient-shinjuku-10|ambientCityNature|720|0|urbanCanyon|urbanCanyon|1|0",
            ],
            expected: [
                "mix tier=gb4 max=12 voices=36 audible=34 silent=2 active=12 culled=22 duck=on bgm=650‰",
                "#01 p=90 chime-shinjuku-p14 stationChimeTTS d=20m gain=1000‰ att=0.0dB lp=18000Hz wet=150‰",
                "#02 p=80 xing-okubo-1 crossingBell d=90m gain=666‰ att=-3.5dB lp=15500Hz wet=150‰",
                "#03 p=75 follow-e235-motor tractionMotor d=18m gain=335‰ att=-9.5dB lp=18000Hz wet=150‰",
                "#04 p=75 follow-e235-rail railJointRoll d=18m gain=224‰ att=-12.9dB lp=18000Hz wet=150‰",
                "#05 p=55 chuo-rapid-01-motor tractionMotor d=40m gain=194‰ att=-14.2dB lp=18000Hz wet=150‰",
                "#06 p=55 chuo-rapid-02-motor tractionMotor d=55m gain=112‰ att=-19.0dB lp=18000Hz wet=150‰",
                "#07 p=55 sobu-local-03-motor tractionMotor d=70m gain=133‰ att=-17.5dB lp=18000Hz wet=150‰",
                "#08 p=55 yamanote-05-motor tractionMotor d=70m gain=133‰ att=-17.5dB lp=18000Hz wet=150‰",
                "#09 p=55 yamanote-04-motor tractionMotor d=95m gain=59‰ att=-24.5dB lp=18000Hz wet=150‰",
                "#10 p=55 saikyo-06-motor tractionMotor d=130m gain=79‰ att=-22.0dB lp=15500Hz wet=150‰",
                "#11 p=55 shonan-07-motor tractionMotor d=180m gain=40‰ att=-27.9dB lp=15500Hz wet=150‰",
                "#12 p=55 odakyu-08-motor tractionMotor d=240m gain=47‰ att=-26.5dB lp=15500Hz wet=150‰",
                "culled=keio-09-motor,marunouchi-10-motor,chuo-rapid-01-rail,chuo-rapid-02-rail,sobu-local-03-rail,yamanote-05-rail,yamanote-04-rail,saikyo-06-rail,shonan-07-rail,odakyu-08-rail,keio-09-rail,marunouchi-10-rail,ambient-shinjuku-01,ambient-shinjuku-02,ambient-shinjuku-03,ambient-shinjuku-04,ambient-shinjuku-05,ambient-shinjuku-06,ambient-shinjuku-07,ambient-shinjuku-08,ambient-shinjuku-09,ambient-shinjuku-10",
                "silent=xing-far-2,xing-far-3",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C02-sanli-tunnel-muffled",
            scenarioID: "taitung-sanli-tunnel",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "sanli-train-motor|tractionMotor|80|90|insideTunnel|openAir|0|0",
                "sanli-train-rail|railJointRoll|80|90|insideTunnel|openAir|0|0",
            ],
            expected: [
                "voice sanli-train-motor tractionMotor p=55 d=80m v=90kmh env=insideTunnel>openAir occ=0 dist=250‰ speed=628‰ bridge=+0‰ spatial=157‰ lp=1200Hz wet=0‰ occl=350‰ gain=54‰ att=-25.3dB",
                "voice sanli-train-rail railJointRoll p=45 d=80m v=90kmh env=insideTunnel>openAir occ=0 dist=187‰ speed=692‰ bridge=+0‰ spatial=129‰ lp=1200Hz wet=0‰ occl=350‰ gain=45‰ att=-26.9dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C03-taipei-metro-platform-reverb",
            scenarioID: "taipei-metro-underground",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "bannan-train-motor|tractionMotor|40|35|undergroundStation|undergroundStation|0|0",
                "bannan-train-rail|railJointRoll|40|35|undergroundStation|undergroundStation|0|0",
            ],
            expected: [
                "voice bannan-train-motor tractionMotor p=55 d=40m v=35kmh env=undergroundStation>undergroundStation occ=0 dist=500‰ speed=335‰ bridge=+0‰ spatial=167‰ lp=6500Hz wet=450‰ occl=1000‰ gain=167‰ att=-15.5dB",
                "voice bannan-train-rail railJointRoll p=45 d=40m v=35kmh env=undergroundStation>undergroundStation occ=0 dist=375‰ speed=269‰ bridge=+0‰ spatial=100‰ lp=6500Hz wet=450‰ occl=1000‰ gain=100‰ att=-20.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C04-osaka-subway-chime-reverb",
            scenarioID: "osaka-subway-underground",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "midosuji-chime|stationChimeTTS|35|0|undergroundStation|undergroundStation|0|0",
            ],
            expected: [
                "voice midosuji-chime stationChimeTTS p=90 d=35m v=0kmh env=undergroundStation>undergroundStation occ=0 dist=970‰ speed=1000‰ bridge=+0‰ spatial=970‰ lp=6500Hz wet=450‰ occl=1000‰ gain=970‰ att=-0.2dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C05-steel-bridge-capped",
            scenarioID: "river-steel-truss-bridge",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "bridge-near-rail|railJointRoll|10|130|steelBridge|openAir|0|0",
                "bridge-near-motor|tractionMotor|10|130|steelBridge|openAir|0|0",
            ],
            expected: [
                "voice bridge-near-rail railJointRoll p=45 d=10m v=130kmh env=steelBridge>openAir occ=0 dist=1000‰ speed=1000‰ bridge=+200‰ spatial=1000‰ lp=18000Hz wet=0‰ occl=1000‰ gain=1000‰ att=0.0dB",
                "voice bridge-near-motor tractionMotor p=55 d=10m v=130kmh env=steelBridge>openAir occ=0 dist=1000‰ speed=840‰ bridge=+200‰ spatial=1000‰ lp=18000Hz wet=0‰ occl=1000‰ gain=1000‰ att=0.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C06-steel-bridge-boost",
            scenarioID: "river-steel-truss-bridge",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "bridge-far-rail|railJointRoll|60|100|steelBridge|openAir|0|0",
                "bridge-bell|crossingBell|60|0|steelBridge|openAir|0|0",
            ],
            expected: [
                "voice bridge-far-rail railJointRoll p=45 d=60m v=100kmh env=steelBridge>openAir occ=0 dist=250‰ speed=769‰ bridge=+200‰ spatial=392‰ lp=18000Hz wet=0‰ occl=1000‰ gain=392‰ att=-8.1dB",
                "voice bridge-bell crossingBell p=80 d=60m v=0kmh env=steelBridge>openAir occ=0 dist=791‰ speed=1000‰ bridge=+0‰ spatial=791‰ lp=18000Hz wet=0‰ occl=1000‰ gain=791‰ att=-2.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C07-level-crossing-wait",
            scenarioID: "taiwan-level-crossing-wait",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "xing-wait-bell|crossingBell|40|0|openAir|openAir|0|0",
                "xing-edge-bell|crossingBell|250|0|openAir|openAir|0|0",
            ],
            expected: [
                "voice xing-wait-bell crossingBell p=80 d=40m v=0kmh env=openAir>openAir occ=0 dist=875‰ speed=1000‰ bridge=+0‰ spatial=875‰ lp=18000Hz wet=0‰ occl=1000‰ gain=875‰ att=-1.1dB",
                "voice xing-edge-bell crossingBell p=80 d=250m v=0kmh env=openAir>openAir occ=0 dist=0‰ speed=1000‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C08-stopped-train-rail-zero",
            scenarioID: "taiwan-station-stopped-train",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "stopped-emu-rail|railJointRoll|12|0|openAir|openAir|0|0",
            ],
            expected: [
                "voice stopped-emu-rail railJointRoll p=45 d=12m v=0kmh env=openAir>openAir occ=0 dist=1000‰ speed=0‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C09-stopped-train-motor-aux",
            scenarioID: "taiwan-station-stopped-train",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "stopped-emu-motor|tractionMotor|12|0|openAir|openAir|0|0",
            ],
            expected: [
                "voice stopped-emu-motor tractionMotor p=55 d=12m v=0kmh env=openAir>openAir occ=0 dist=1000‰ speed=150‰ bridge=+0‰ spatial=150‰ lp=18000Hz wet=0‰ occl=1000‰ gain=150‰ att=-16.4dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C10-hongkong-canyon-3-buildings",
            scenarioID: "hongkong-urban-canyon",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "hk-eastrail-motor|tractionMotor|120|60|openAir|urbanCanyon|3|0",
            ],
            expected: [
                "voice hk-eastrail-motor tractionMotor p=55 d=120m v=60kmh env=openAir>urbanCanyon occ=3 dist=166‰ speed=468‰ bridge=+0‰ spatial=77‰ lp=10500Hz wet=150‰ occl=1000‰ gain=77‰ att=-22.2dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C11-hongkong-canyon-floor",
            scenarioID: "hongkong-urban-canyon",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "hk-eastrail-horn|hornWhistle|400|0|openAir|urbanCanyon|8|0",
            ],
            expected: [
                "voice hk-eastrail-horn hornWhistle p=100 d=400m v=0kmh env=openAir>urbanCanyon occ=8 dist=125‰ speed=1000‰ bridge=+0‰ spatial=125‰ lp=2200Hz wet=150‰ occl=1000‰ gain=125‰ att=-18.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C12-taipei-tts-duck-on",
            scenarioID: "taipei-main-tts-duck",
            kind: .mix,
            deviceTier: .gb4,
            voices: [
                "tts-taipei-b1|stationChimeTTS|115|0|undergroundStation|undergroundStation|0|0",
                "ambient-taipei-hall|ambientCityNature|300|0|undergroundStation|undergroundStation|0|0",
                "tra-emu-motor|tractionMotor|60|0|undergroundStation|undergroundStation|0|0",
                "tra-emu-rail|railJointRoll|60|0|undergroundStation|undergroundStation|0|0",
            ],
            expected: [
                "mix tier=gb4 max=12 voices=4 audible=3 silent=1 active=3 culled=0 duck=on bgm=650‰",
                "#01 p=90 tts-taipei-b1 stationChimeTTS d=115m gain=500‰ att=-6.0dB lp=6500Hz wet=450‰",
                "#02 p=55 tra-emu-motor tractionMotor d=60m gain=49‰ att=-26.2dB lp=6500Hz wet=450‰",
                "#03 p=20 ambient-taipei-hall ambientCityNature d=300m gain=464‰ att=-6.6dB lp=6500Hz wet=450‰",
                "culled=-",
                "silent=tra-emu-rail",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C13-fukuoka-seaside-duck-off",
            scenarioID: "fukuoka-seaside-chime",
            kind: .mix,
            deviceTier: .gb6,
            voices: [
                "chime-uminonakamichi|stationChimeTTS|116|0|openAir|openAir|0|0",
                "horn-kashii-dmu|hornWhistle|101|0|openAir|openAir|0|0",
                "ambient-sea-breeze|ambientCityNature|250|0|openAir|openAir|0|0",
            ],
            expected: [
                "mix tier=gb6 max=18 voices=3 audible=3 silent=0 active=3 culled=0 duck=off bgm=1000‰",
                "#01 p=100 horn-kashii-dmu hornWhistle d=101m gain=495‰ att=-6.1dB lp=18000Hz wet=0‰",
                "#02 p=90 chime-uminonakamichi stationChimeTTS d=116m gain=494‰ att=-6.1dB lp=18000Hz wet=0‰",
                "#03 p=20 ambient-sea-breeze ambientCityNature d=250m gain=785‰ att=-2.1dB lp=18000Hz wet=0‰",
                "culled=-",
                "silent=-",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C14-rovaniemi-horn-far",
            scenarioID: "rovaniemi-snowfield-horn",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "rovaniemi-ic-horn|hornWhistle|1800|0|openAir|openAir|0|0",
                "rovaniemi-snow-wind|ambientCityNature|150|0|openAir|openAir|0|0",
            ],
            expected: [
                "voice rovaniemi-ic-horn hornWhistle p=100 d=1800m v=0kmh env=openAir>openAir occ=0 dist=27‰ speed=1000‰ bridge=+0‰ spatial=27‰ lp=18000Hz wet=0‰ occl=1000‰ gain=27‰ att=-31.3dB",
                "voice rovaniemi-snow-wind ambientCityNature p=20 d=150m v=0kmh env=openAir>openAir occ=0 dist=928‰ speed=1000‰ bridge=+0‰ spatial=928‰ lp=18000Hz wet=0‰ occl=1000‰ gain=928‰ att=-0.6dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C15-horn-beyond-max-silent",
            scenarioID: "rovaniemi-snowfield-horn",
            kind: .voice,
            deviceTier: nil,
            voices: [
                "rovaniemi-edge-horn|hornWhistle|2000|0|openAir|openAir|0|0",
                "rovaniemi-far-horn|hornWhistle|2001|0|openAir|openAir|0|0",
            ],
            expected: [
                "voice rovaniemi-edge-horn hornWhistle p=100 d=2000m v=0kmh env=openAir>openAir occ=0 dist=25‰ speed=1000‰ bridge=+0‰ spatial=25‰ lp=18000Hz wet=0‰ occl=1000‰ gain=25‰ att=-32.0dB",
                "voice rovaniemi-far-horn hornWhistle p=100 d=2001m v=0kmh env=openAir>openAir occ=0 dist=0‰ speed=1000‰ bridge=+0‰ spatial=0‰ lp=18000Hz wet=0‰ occl=1000‰ gain=0‰ att=-60.0dB",
            ]
        ),
        Map3DAudioVerificationCase(
            id: "C16-kansai-gb6-tie-break",
            scenarioID: "kansai-gb6-junction",
            kind: .mix,
            deviceTier: .gb6,
            voices: [
                "horn-kansai-limited|hornWhistle|300|80|openAir|openAir|0|0",
                "xing-kyoto-c|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-a|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-d|crossingBell|60|0|openAir|openAir|0|0",
                "xing-kyoto-b|crossingBell|60|0|openAir|openAir|0|0",
                "follow-kansai-rail|railJointRoll|25|60|openAir|openAir|0|1",
                "follow-kansai-motor|tractionMotor|25|60|openAir|openAir|0|1",
                "kansai-local-1-motor|tractionMotor|40|50|openAir|openAir|0|0",
                "kansai-local-2-motor|tractionMotor|80|70|openAir|openAir|0|0",
                "kansai-local-3-motor|tractionMotor|120|90|openAir|openAir|0|0",
                "kansai-local-4-motor|tractionMotor|160|40|openAir|openAir|0|0",
                "kansai-local-5-motor|tractionMotor|200|100|openAir|openAir|0|0",
                "kansai-local-1-rail|railJointRoll|35|50|openAir|openAir|0|0",
                "kansai-local-2-rail|railJointRoll|70|70|openAir|openAir|0|0",
                "kansai-local-3-rail|railJointRoll|140|90|openAir|openAir|0|0",
                "kansai-local-4-rail|railJointRoll|210|40|openAir|openAir|0|0",
                "ambient-kansai-1|ambientCityNature|150|0|openAir|openAir|0|0",
                "ambient-kansai-3|ambientCityNature|300|0|openAir|openAir|0|0",
                "ambient-kansai-2|ambientCityNature|300|0|openAir|openAir|0|0",
                "ambient-kansai-4|ambientCityNature|600|0|openAir|openAir|0|0",
            ],
            expected: [
                "mix tier=gb6 max=18 voices=20 audible=20 silent=0 active=18 culled=2 duck=off bgm=1000‰",
                "#01 p=100 horn-kansai-limited hornWhistle d=300m gain=166‰ att=-15.6dB lp=18000Hz wet=0‰",
                "#02 p=80 xing-kyoto-a crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#03 p=80 xing-kyoto-b crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#04 p=80 xing-kyoto-c crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#05 p=80 xing-kyoto-d crossingBell d=60m gain=791‰ att=-2.0dB lp=18000Hz wet=0‰",
                "#06 p=75 follow-kansai-motor tractionMotor d=25m gain=374‰ att=-8.5dB lp=18000Hz wet=0‰",
                "#07 p=75 follow-kansai-rail railJointRoll d=25m gain=276‰ att=-11.1dB lp=18000Hz wet=0‰",
                "#08 p=55 kansai-local-1-motor tractionMotor d=40m gain=207‰ att=-13.6dB lp=18000Hz wet=0‰",
                "#09 p=55 kansai-local-2-motor tractionMotor d=80m gain=130‰ att=-17.7dB lp=18000Hz wet=0‰",
                "#10 p=55 kansai-local-3-motor tractionMotor d=120m gain=104‰ att=-19.6dB lp=18000Hz wet=0‰",
                "#11 p=55 kansai-local-4-motor tractionMotor d=160m gain=45‰ att=-26.9dB lp=18000Hz wet=0‰",
                "#12 p=55 kansai-local-5-motor tractionMotor d=200m gain=68‰ att=-23.3dB lp=18000Hz wet=0‰",
                "#13 p=45 kansai-local-1-rail railJointRoll d=35m gain=164‰ att=-15.7dB lp=18000Hz wet=0‰",
                "#14 p=45 kansai-local-2-rail railJointRoll d=70m gain=115‰ att=-18.7dB lp=18000Hz wet=0‰",
                "#15 p=45 kansai-local-3-rail railJointRoll d=140m gain=74‰ att=-22.6dB lp=18000Hz wet=0‰",
                "#16 p=45 kansai-local-4-rail railJointRoll d=210m gain=21‰ att=-33.5dB lp=18000Hz wet=0‰",
                "#17 p=20 ambient-kansai-1 ambientCityNature d=150m gain=928‰ att=-0.6dB lp=18000Hz wet=0‰",
                "#18 p=20 ambient-kansai-2 ambientCityNature d=300m gain=714‰ att=-2.9dB lp=18000Hz wet=0‰",
                "culled=ambient-kansai-3,ambient-kansai-4",
                "silent=-",
            ]
        ),
    ]

    // MARK: Lookups

    public static func source(_ category: Map3DAudioSourceCategory) -> Map3DAudioSourceProfile {
        sources.first { $0.category == category }!
    }

    public static func environment(_ environment: Map3DAcousticEnvironment) -> Map3DAcousticEnvironmentProfile {
        environments.first { $0.environment == environment }!
    }

    public static func maxActiveVoices(_ tier: Map3DAudioDeviceTier) -> Int {
        deviceQuotas.first { $0.tier == tier }!.maxActiveVoices
    }

    /// Every `gameDefault` value: waiting for binaural listening on devices.
    public static var pendingItems: [Map3DAudioTunable] {
        tunables.filter { $0.basis == .gameDefault }
    }
}
