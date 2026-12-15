import GameCore

// Decision 1495 (JAPAN-CORRIDOR-AUDIO-SCENES-SPEC): the soundscape contract
// of the five regions of Japan a Shinkansen runs through, Tokyo, Nagoya,
// Kansai, Sanyo and Kyushu (``RegionID/fukuoka``): how the track under a
// train sounds (six kinds of track structure), how that is heard from each
// camera, and which of the game's own melodies each region's railways play.
//
// Pure values, worked out each time and never saved; nothing in GameCore
// reads them. Whole numbers only: gains in per-mille (`0...1000`), filter
// cut-offs in whole hertz, speeds in whole km/h, times in whole seconds or
// milliseconds, so the same inputs give the same mix on every device.
//
// Every melody here is the game's own: a seed key and a tonal style the
// game's melody writer grows a tune from. No note of any real railway's
// departure melody or of any commercial piece is written down or copied.

// MARK: - Track structure

/// The structure under the track, as far as its sound goes.
public enum TrackAcousticSurface: String, CaseIterable, Codable, Hashable, Sendable {
    /// Plain track on ballast in the open: the beat of the rail joints.
    case ballastOpen
    /// A Shinkansen viaduct's slab track: smooth, low wheel-on-rail noise
    /// at high speed.
    case slabViaduct
    /// A long steel truss bridge: the low and middle bands of the steel
    /// ringing under the train.
    case steelTrussBridge
    /// A long mountain or undersea tunnel: heavy reverberation, a low,
    /// muffled roar, and the pressure pulse at the portal.
    case longTunnel
    /// A city subway: a closed, echoing box in which the gears and the
    /// third rail are heard clearly.
    case undergroundMetro
    /// A tramway sharing the street: slow flange squeal and the gong at
    /// the crossings.
    case streetTramway

    /// Whether the structure is open to the sky (and to the weather and
    /// the city round it).
    public var isOpenAir: Bool {
        switch self {
        case .ballastOpen, .slabViaduct, .steelTrussBridge, .streetTramway: true
        case .longTunnel, .undergroundMetro: false
        }
    }
}

/// How one ``TrackAcousticSurface`` sounds heard from beside the track, in
/// calm weather: the base the mix engine scales by speed, camera and
/// weather.
public struct TrackAcousticProfile: Hashable, Sendable {
    /// The wheels' noise just above standstill, per-mille.
    public let rollingFloorPerMille: Int
    /// The wheels' noise at ``referenceSpeedKmh`` and above, per-mille.
    public let rollingFullPerMille: Int
    /// The speed the structure's sounds reach their fullest at, km/h.
    public let referenceSpeedKmh: Int
    /// The speed below which no wind is heard, km/h.
    public let windOnsetKmh: Int
    /// The wind's rush at ``referenceSpeedKmh``, per-mille.
    public let windFullPerMille: Int
    /// The structure's own ringing at ``referenceSpeedKmh``, per-mille.
    public let bridgeResonanceFullPerMille: Int
    /// How much the structure reverberates, per-mille.
    public let reverbPerMille: Int
    /// How much of the city round it is heard, per-mille.
    public let ambientCityPerMille: Int
    /// The low-pass filter's cut-off beside the track, hertz.
    public let lowPassCutoffHz: Int
    /// The motors' and auxiliaries' hum at a standstill, per-mille.
    public let motorIdlePerMille: Int
    /// The motors' hum at ``referenceSpeedKmh``, per-mille.
    public let motorFullPerMille: Int
}

extension TrackAcousticSurface {
    /// The structure's sound beside the track (decision 1495's table).
    public var profile: TrackAcousticProfile {
        switch self {
        case .ballastOpen:
            TrackAcousticProfile(rollingFloorPerMille: 180, rollingFullPerMille: 820, referenceSpeedKmh: 130, windOnsetKmh: 60, windFullPerMille: 520, bridgeResonanceFullPerMille: 0, reverbPerMille: 60, ambientCityPerMille: 480, lowPassCutoffHz: 16_000, motorIdlePerMille: 60, motorFullPerMille: 640)
        case .slabViaduct:
            TrackAcousticProfile(rollingFloorPerMille: 120, rollingFullPerMille: 760, referenceSpeedKmh: 320, windOnsetKmh: 80, windFullPerMille: 900, bridgeResonanceFullPerMille: 90, reverbPerMille: 90, ambientCityPerMille: 340, lowPassCutoffHz: 14_500, motorIdlePerMille: 50, motorFullPerMille: 560)
        case .steelTrussBridge:
            TrackAcousticProfile(rollingFloorPerMille: 220, rollingFullPerMille: 900, referenceSpeedKmh: 160, windOnsetKmh: 60, windFullPerMille: 620, bridgeResonanceFullPerMille: 880, reverbPerMille: 220, ambientCityPerMille: 260, lowPassCutoffHz: 12_000, motorIdlePerMille: 60, motorFullPerMille: 600)
        case .longTunnel:
            TrackAcousticProfile(rollingFloorPerMille: 200, rollingFullPerMille: 940, referenceSpeedKmh: 300, windOnsetKmh: 60, windFullPerMille: 980, bridgeResonanceFullPerMille: 0, reverbPerMille: 920, ambientCityPerMille: 0, lowPassCutoffHz: 6_200, motorIdlePerMille: 70, motorFullPerMille: 700)
        case .undergroundMetro:
            TrackAcousticProfile(rollingFloorPerMille: 200, rollingFullPerMille: 860, referenceSpeedKmh: 110, windOnsetKmh: 40, windFullPerMille: 700, bridgeResonanceFullPerMille: 0, reverbPerMille: 740, ambientCityPerMille: 0, lowPassCutoffHz: 11_500, motorIdlePerMille: 90, motorFullPerMille: 820)
        case .streetTramway:
            TrackAcousticProfile(rollingFloorPerMille: 140, rollingFullPerMille: 520, referenceSpeedKmh: 40, windOnsetKmh: 30, windFullPerMille: 160, bridgeResonanceFullPerMille: 0, reverbPerMille: 140, ambientCityPerMille: 820, lowPassCutoffHz: 15_000, motorIdlePerMille: 70, motorFullPerMille: 480)
        }
    }
}

// MARK: - Camera

/// Where the player hears the train from.
public enum CorridorCameraPerspective: String, CaseIterable, Codable, Hashable, Sendable {
    /// Standing beside the line.
    case exteriorTrackside
    /// The map seen from above.
    case aerialOverview
    /// In the driver's cab.
    case cabInterior
    /// Among the passengers.
    case passengerSaloon

    /// Whether the player is inside the train, behind its body.
    public var isInsideTrain: Bool {
        switch self {
        case .exteriorTrackside, .aerialOverview: false
        case .cabInterior, .passengerSaloon: true
        }
    }
}

/// How much of each sound reaches a ``CorridorCameraPerspective``, all
/// per-mille of what is heard beside the track.
public struct CorridorPerspectiveTransmission: Hashable, Sendable {
    public let rollingPerMille: Int
    public let motorPerMille: Int
    public let bridgePerMille: Int
    public let reverbPerMille: Int
    public let windPerMille: Int
    public let ambientPerMille: Int
    /// The share of the trackside low-pass cut-off left: under 1000 inside
    /// the train, as its body keeps the high notes out.
    public let lowPassPerMille: Int
    /// How strongly the pressure pulse at a tunnel's portal is felt.
    public let tunnelPulsePerMille: Int
}

extension CorridorCameraPerspective {
    /// How the camera hears (decision 1495's table).
    public var transmission: CorridorPerspectiveTransmission {
        switch self {
        case .exteriorTrackside:
            CorridorPerspectiveTransmission(rollingPerMille: 1_000, motorPerMille: 700, bridgePerMille: 1_000, reverbPerMille: 1_000, windPerMille: 1_000, ambientPerMille: 1_000, lowPassPerMille: 1_000, tunnelPulsePerMille: 1_000)
        case .aerialOverview:
            CorridorPerspectiveTransmission(rollingPerMille: 550, motorPerMille: 400, bridgePerMille: 700, reverbPerMille: 600, windPerMille: 450, ambientPerMille: 750, lowPassPerMille: 850, tunnelPulsePerMille: 600)
        case .cabInterior:
            CorridorPerspectiveTransmission(rollingPerMille: 420, motorPerMille: 900, bridgePerMille: 500, reverbPerMille: 400, windPerMille: 300, ambientPerMille: 200, lowPassPerMille: 450, tunnelPulsePerMille: 700)
        case .passengerSaloon:
            CorridorPerspectiveTransmission(rollingPerMille: 300, motorPerMille: 500, bridgePerMille: 380, reverbPerMille: 350, windPerMille: 180, ambientPerMille: 150, lowPassPerMille: 380, tunnelPulsePerMille: 500)
        }
    }
}

// MARK: - The mix

/// One moment's mix of the corridor's sounds: what the app sets its
/// players' gains and filter to. Gains are per-mille (`0...1000`), the
/// cut-off whole hertz.
public struct CorridorAudioMixFrame: Codable, Hashable, Sendable {
    public let rollingNoiseGainPerMille: Int
    public let motorTractionGainPerMille: Int
    public let bridgeResonancePerMille: Int
    public let tunnelReverbPerMille: Int
    public let lowPassCutoffHz: Int
    public let windRushGainPerMille: Int
    public let ambientCityGainPerMille: Int

    /// The lowest and highest cut-off a frame may have, hertz.
    public static let lowPassRange: ClosedRange<Int> = 200...20_000

    /// A frame, `nil` when a gain is outside `0...1000` or the cut-off
    /// outside ``lowPassRange``.
    public init?(
        rollingNoiseGainPerMille: Int, motorTractionGainPerMille: Int, bridgeResonancePerMille: Int,
        tunnelReverbPerMille: Int, lowPassCutoffHz: Int, windRushGainPerMille: Int, ambientCityGainPerMille: Int
    ) {
        let gains = [
            rollingNoiseGainPerMille, motorTractionGainPerMille, bridgeResonancePerMille,
            tunnelReverbPerMille, windRushGainPerMille, ambientCityGainPerMille,
        ]
        guard gains.allSatisfy({ JapanCorridorAudioSpec.perMilleRange.contains($0) }),
              Self.lowPassRange.contains(lowPassCutoffHz)
        else { return nil }
        self.rollingNoiseGainPerMille = rollingNoiseGainPerMille
        self.motorTractionGainPerMille = motorTractionGainPerMille
        self.bridgeResonancePerMille = bridgeResonancePerMille
        self.tunnelReverbPerMille = tunnelReverbPerMille
        self.lowPassCutoffHz = lowPassCutoffHz
        self.windRushGainPerMille = windRushGainPerMille
        self.ambientCityGainPerMille = ambientCityGainPerMille
    }

    private enum CodingKeys: String, CodingKey {
        case rollingNoiseGainPerMille, motorTractionGainPerMille, bridgeResonancePerMille
        case tunnelReverbPerMille, lowPassCutoffHz, windRushGainPerMille, ambientCityGainPerMille
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let frame = Self(
            rollingNoiseGainPerMille: try container.decode(Int.self, forKey: .rollingNoiseGainPerMille),
            motorTractionGainPerMille: try container.decode(Int.self, forKey: .motorTractionGainPerMille),
            bridgeResonancePerMille: try container.decode(Int.self, forKey: .bridgeResonancePerMille),
            tunnelReverbPerMille: try container.decode(Int.self, forKey: .tunnelReverbPerMille),
            lowPassCutoffHz: try container.decode(Int.self, forKey: .lowPassCutoffHz),
            windRushGainPerMille: try container.decode(Int.self, forKey: .windRushGainPerMille),
            ambientCityGainPerMille: try container.decode(Int.self, forKey: .ambientCityGainPerMille)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .rollingNoiseGainPerMille, in: container,
                debugDescription: "a gain is outside 0...1000 or the cut-off outside 200...20000 Hz"
            )
        }
        self = frame
    }
}

// MARK: - Railways and melodies

/// The kinds of railway a region's melodies are told apart by.
public enum CorridorRailSystemKind: String, CaseIterable, Codable, Hashable, Sendable {
    case shinkansen
    case jrConventional = "jr-conventional"
    case urbanSubway = "urban-subway"
    case privateRailway = "private-railway"
    case streetTram = "street-tram"
}

/// The character of one of the game's own melodies.
public enum ChimeTonalStyle: String, CaseIterable, Codable, Hashable, Sendable {
    /// A bright major scale.
    case majorBright
    /// A soft major pentatonic, no semitones.
    case pentatonicSoft
    /// A crisp glockenspiel, short struck notes.
    case glockenspielCrisp
    /// Mixolydian, the lowered seventh: warm and unhurried.
    case mixolydianWarm
    /// Lydian, the raised fourth: airy, a little floating.
    case lydianAiry
}

/// What may be heard at once, lowest first: a sound is turned down
/// (ducked) while one above it plays.
public enum CorridorAudioPriority: Int, CaseIterable, Codable, Comparable, Hashable, Sendable {
    case ambience = 0
    case departureMelody = 1
    case cabinChime = 2
    case stationAnnouncement = 3
    case safetyAlarm = 4

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One of the game's own departure melodies, for one kind of railway in
/// one region: the seed the game's melody writer grows it from and its
/// character. No real melody's notes are written here.
public struct OriginalChimeAssignment: Codable, Hashable, Sendable {
    public let region: RegionID
    public let system: CorridorRailSystemKind
    /// The melody's key, `orig-` and then the region and the railway.
    public let melodyID: String
    public let tonalStyle: ChimeTonalStyle
    /// The melody's tonic, a MIDI note in ``rootPitchRange``.
    public let rootPitch: Int
    /// Beats per minute, in ``tempoRange``.
    public let tempoBPM: Int
    /// The longest it plays, whole seconds, at most
    /// ``JapanCorridorAudioSpec/maxMelodySeconds``, so it never holds a
    /// train at the platform.
    public let maxPlaySeconds: Int

    public static let rootPitchRange: ClosedRange<Int> = 60...84
    public static let tempoRange: ClosedRange<Int> = 80...144

    /// An assignment, `nil` when it is out of shape (a key not starting
    /// with `orig-`, a note, tempo or length out of range).
    public init?(
        region: RegionID, system: CorridorRailSystemKind, melodyID: String, tonalStyle: ChimeTonalStyle,
        rootPitch: Int, tempoBPM: Int, maxPlaySeconds: Int
    ) {
        guard JapanCorridorAudioSpec.isOriginalMelodyID(melodyID),
              Self.rootPitchRange.contains(rootPitch),
              Self.tempoRange.contains(tempoBPM),
              (1...JapanCorridorAudioSpec.maxMelodySeconds).contains(maxPlaySeconds)
        else { return nil }
        self.region = region
        self.system = system
        self.melodyID = melodyID
        self.tonalStyle = tonalStyle
        self.rootPitch = rootPitch
        self.tempoBPM = tempoBPM
        self.maxPlaySeconds = maxPlaySeconds
    }

    /// Where it stands among the sounds: a departure melody.
    public var priority: CorridorAudioPriority { .departureMelody }

    /// The seed the melody writer grows the tune from: the FNV-1a hash of
    /// ``melodyID``, the same on every device.
    public var seedKey: UInt32 { JapanCorridorAudioSpec.seedKey(of: melodyID) }

    private enum CodingKeys: String, CodingKey {
        case region, system, melodyID, tonalStyle, rootPitch, tempoBPM, maxPlaySeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let assignment = Self(
            region: try container.decode(RegionID.self, forKey: .region),
            system: try container.decode(CorridorRailSystemKind.self, forKey: .system),
            melodyID: try container.decode(String.self, forKey: .melodyID),
            tonalStyle: try container.decode(ChimeTonalStyle.self, forKey: .tonalStyle),
            rootPitch: try container.decode(Int.self, forKey: .rootPitch),
            tempoBPM: try container.decode(Int.self, forKey: .tempoBPM),
            maxPlaySeconds: try container.decode(Int.self, forKey: .maxPlaySeconds)
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .melodyID, in: container,
                debugDescription: "not one of the game's own melodies, or a note, tempo or length out of range"
            )
        }
        self = assignment
    }
}

/// The chime played in the cabin as a Shinkansen crosses a border portal
/// into the next region: the game's own, in that region's Shinkansen
/// melody's character.
public struct CrossRegionCabinChime: Hashable, Sendable {
    /// The ``BorderPortalSpec/id`` crossed.
    public let portalID: String
    /// The region the train comes into.
    public let enteringRegion: RegionID
    public let melodyID: String
    public let tonalStyle: ChimeTonalStyle
    public let rootPitch: Int
    public let tempoBPM: Int
    public let maxPlaySeconds: Int

    /// Where it stands among the sounds: a cabin chime.
    public var priority: CorridorAudioPriority { .cabinChime }

    /// The melody writer's seed, as ``OriginalChimeAssignment/seedKey``.
    public var seedKey: UInt32 { JapanCorridorAudioSpec.seedKey(of: melodyID) }
}

// MARK: - The tables

/// Decision 1495's tables.
public enum JapanCorridorAudioSpec {
    /// The five regions, west of Hokuriku, a Shinkansen runs through, east
    /// to west.
    public static let regions: [RegionID] = [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]

    /// Every gain is in this range.
    public static let perMilleRange: ClosedRange<Int> = 0...1_000

    /// The longest a departure melody or cabin chime plays, seconds.
    public static let maxMelodySeconds = 12

    /// The longest a cross-region cabin chime plays, seconds.
    public static let cabinChimeSeconds = 6

    /// The fastest speed the mix tells apart, km/h; faster is heard as it.
    public static let speedCeilingKmh = 360

    /// Whether `melodyID` names one of the game's own melodies: `orig-`
    /// and then lowercase letters, digits and hyphens.
    public static func isOriginalMelodyID(_ melodyID: String) -> Bool {
        guard melodyID.hasPrefix("orig-"), melodyID.count > 5 else { return false }
        return melodyID.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            // a...z, 0...9 and the hyphen.
            return (97...122).contains(value) || (48...57).contains(value) || value == 45
        }
    }

    /// The FNV-1a hash of `text`, as ``DepartureMelody`` picks a line's
    /// melody.
    public static func seedKey(of text: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        return hash
    }

    /// The departure melody of every kind of railway in every region,
    /// region by region in ``regions``' order, the railways in
    /// ``CorridorRailSystemKind/allCases``' order. Within a region no two
    /// share a style, and no two regions' Shinkansen do.
    public static let assignments: [OriginalChimeAssignment] = [
        assignment(.jpTokyo, .shinkansen, .majorBright, root: 72, bpm: 120, seconds: 8),
        assignment(.jpTokyo, .jrConventional, .glockenspielCrisp, root: 76, bpm: 132, seconds: 7),
        assignment(.jpTokyo, .urbanSubway, .pentatonicSoft, root: 74, bpm: 112, seconds: 6),
        assignment(.jpTokyo, .privateRailway, .lydianAiry, root: 79, bpm: 126, seconds: 7),
        assignment(.jpTokyo, .streetTram, .mixolydianWarm, root: 67, bpm: 96, seconds: 5),

        assignment(.jpNagoya, .shinkansen, .lydianAiry, root: 74, bpm: 118, seconds: 8),
        assignment(.jpNagoya, .jrConventional, .majorBright, root: 72, bpm: 128, seconds: 7),
        assignment(.jpNagoya, .urbanSubway, .glockenspielCrisp, root: 77, bpm: 116, seconds: 6),
        assignment(.jpNagoya, .privateRailway, .pentatonicSoft, root: 69, bpm: 104, seconds: 7),
        assignment(.jpNagoya, .streetTram, .mixolydianWarm, root: 65, bpm: 92, seconds: 5),

        assignment(.jpKansai, .shinkansen, .pentatonicSoft, root: 71, bpm: 114, seconds: 8),
        assignment(.jpKansai, .jrConventional, .mixolydianWarm, root: 74, bpm: 124, seconds: 7),
        assignment(.jpKansai, .urbanSubway, .majorBright, root: 76, bpm: 120, seconds: 6),
        assignment(.jpKansai, .privateRailway, .glockenspielCrisp, root: 79, bpm: 108, seconds: 9),
        assignment(.jpKansai, .streetTram, .lydianAiry, root: 69, bpm: 90, seconds: 5),

        assignment(.jpSanyo, .shinkansen, .glockenspielCrisp, root: 76, bpm: 116, seconds: 8),
        assignment(.jpSanyo, .jrConventional, .pentatonicSoft, root: 70, bpm: 110, seconds: 7),
        assignment(.jpSanyo, .urbanSubway, .lydianAiry, root: 72, bpm: 106, seconds: 6),
        assignment(.jpSanyo, .privateRailway, .majorBright, root: 67, bpm: 100, seconds: 7),
        assignment(.jpSanyo, .streetTram, .mixolydianWarm, root: 64, bpm: 88, seconds: 6),

        assignment(.fukuoka, .shinkansen, .mixolydianWarm, root: 74, bpm: 122, seconds: 8),
        assignment(.fukuoka, .jrConventional, .lydianAiry, root: 76, bpm: 118, seconds: 7),
        assignment(.fukuoka, .urbanSubway, .pentatonicSoft, root: 72, bpm: 112, seconds: 6),
        assignment(.fukuoka, .privateRailway, .majorBright, root: 79, bpm: 126, seconds: 7),
        assignment(.fukuoka, .streetTram, .glockenspielCrisp, root: 71, bpm: 94, seconds: 5),
    ]

    /// The melody of `system` in `region`, `nil` outside the five regions.
    public static func assignment(for region: RegionID, system: CorridorRailSystemKind) -> OriginalChimeAssignment? {
        assignments.first { $0.region == region && $0.system == system }
    }

    /// The portals of ``BorderPortalCatalog/japan`` with one of the five
    /// regions on both sides, in the catalogue's order.
    public static var corridorPortals: [BorderPortalSpec] {
        BorderPortalCatalog.japan.filter { regions.contains($0.fromRegion) && regions.contains($0.toRegion) }
    }

    /// A cabin chime for each way through each of ``corridorPortals``: the
    /// way to ``BorderPortalSpec/toRegion`` first, then back.
    public static var crossRegionCabinChimes: [CrossRegionCabinChime] {
        corridorPortals.flatMap { portal in
            [portal.toRegion, portal.fromRegion].compactMap { entering in
                cabinChime(portalID: portal.id, entering: entering)
            }
        }
    }

    private static func cabinChime(portalID: String, entering: RegionID) -> CrossRegionCabinChime? {
        guard let shinkansen = assignment(for: entering, system: .shinkansen) else { return nil }
        return CrossRegionCabinChime(
            portalID: portalID, enteringRegion: entering,
            melodyID: "orig-cabin-\(portalID)-to-\(entering.rawValue)",
            tonalStyle: shinkansen.tonalStyle, rootPitch: shinkansen.rootPitch,
            tempoBPM: shinkansen.tempoBPM, maxPlaySeconds: cabinChimeSeconds
        )
    }

    private static func assignment(
        _ region: RegionID, _ system: CorridorRailSystemKind, _ style: ChimeTonalStyle,
        root: Int, bpm: Int, seconds: Int
    ) -> OriginalChimeAssignment {
        guard let assignment = OriginalChimeAssignment(
            region: region, system: system, melodyID: "orig-\(region.rawValue)-\(system.rawValue)",
            tonalStyle: style, rootPitch: root, tempoBPM: bpm, maxPlaySeconds: seconds
        ) else { preconditionFailure("JapanCorridorAudioSpec: \(region) \(system) is out of shape") }
        return assignment
    }
}
