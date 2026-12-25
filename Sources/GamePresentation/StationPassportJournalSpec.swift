// Decision 2066: the station passport's grades, stamp designs and regional
// milestones (STATION-PASSPORT-JOURNAL).
//
// Only values: the regions, the kinds of station, the five grades of a
// stamp, the frames, the milestones and the ranks, with their numbers. The
// arithmetic is in `StationPassportJournalEngine`. Everything is worked out
// from counts the caller has; nothing here is written to a save, so none of
// these types is `Codable`. Counts are `Int64`, ratios thousandths
// (`Permille`).
//
// `StationStamps` (decision 348) stays the record of which real stations
// were collected and when. No screen reads this yet.
//
// Android has the same in `StationPassportJournalSpec.kt`: change the two
// together.

/// The five maps, in the passport's order.
public enum StationPassportRegion: String, CaseIterable, Hashable, Sendable {
    case taiwan
    case hongKong
    case kyushuYamaguchi
    case kansai
    case rovaniemi

    /// Its place in the passport, from 0.
    var order: Int {
        switch self {
        case .taiwan: 0
        case .hongKong: 1
        case .kyushuYamaguchi: 2
        case .kansai: 3
        case .rovaniemi: 4
        }
    }
}

/// What a station is to a stamp collector, plainest first. A station that is
/// several of these is the last of them.
public enum StationPassportKind: Int, CaseIterable, Hashable, Sendable {
    case ordinary = 0
    /// Two lines or more meet here.
    case interchangeHub = 1
    /// A station of cultural or historical note.
    case culturalLandmark = 2
    /// A high-speed or Shinkansen station, or a line's end on the Arctic
    /// Circle's map.
    case signatureTerminus = 3
}

/// How far a station's stamp has come.
public enum StationPassportLevel: Int, CaseIterable, Hashable, Sendable {
    case uncollected = 0
    case ink = 1
    case bronze = 2
    case silver = 3
    case gold = 4

    /// The stops that earn it.
    public var requiredStops: Int64 {
        switch self {
        case .uncollected: 0
        case .ink: 1
        case .bronze: 10
        case .silver: 50
        case .gold: 200
        }
    }

    /// The level after it; `nil` after gold.
    public var next: StationPassportLevel? {
        StationPassportLevel(rawValue: rawValue + 1)
    }
}

/// The outline a stamp is printed in.
public enum StationPassportFrame: String, CaseIterable, Hashable, Sendable {
    case circle
    case octagon
    case stationWindow
    /// Rovaniemi's only.
    case snowflakeArctic
    /// Japan's only.
    case vermilionTorii
}

/// How much of a region is collected.
public enum StationPassportBadge: Int, CaseIterable, Hashable, Sendable {
    case locked = 0
    case quarter = 1
    case half = 2
    case most = 3
    case complete = 4

    /// The share of the region's stations that unlocks it.
    public var requiredPermille: Int64 {
        switch self {
        case .locked: 0
        case .quarter: 250
        case .half: 500
        case .most: 800
        case .complete: 1_000
        }
    }

    /// The badge after it; `nil` after the last.
    public var next: StationPassportBadge? {
        StationPassportBadge(rawValue: rawValue + 1)
    }
}

/// The whole passport's rank, by the badges of the five regions: a region's
/// badge is worth its `rawValue`, so 20 points are all there are.
public enum StationPassportRank: Int, CaseIterable, Hashable, Sendable {
    case newcomer = 0
    case traveller = 1
    case regular = 2
    case explorer = 3
    case expert = 4
    case legend = 5

    public var requiredPoints: Int {
        switch self {
        case .newcomer: 0
        case .traveller: 1
        case .regular: 4
        case .explorer: 8
        case .expert: 14
        case .legend: 20
        }
    }

    /// The rank after it; `nil` after the last.
    public var next: StationPassportRank? {
        StationPassportRank(rawValue: rawValue + 1)
    }

    public var titleZH: String {
        switch self {
        case .newcomer: "初次啟程"
        case .traveller: "沿線旅人"
        case .regular: "鐵道常客"
        case .explorer: "路網探索家"
        case .expert: "集章達人"
        case .legend: "全線傳奇"
        }
    }

    public var titleEN: String {
        switch self {
        case .newcomer: "First Departure"
        case .traveller: "Line Traveller"
        case .regular: "Railway Regular"
        case .explorer: "Network Explorer"
        case .expert: "Stamp Expert"
        case .legend: "Legend of Every Line"
        }
    }

    public var titleJA: String {
        switch self {
        case .newcomer: "はじめての出発"
        case .traveller: "沿線の旅人"
        case .regular: "鉄道の常連"
        case .explorer: "路線網の探検家"
        case .expert: "スタンプの達人"
        case .legend: "全線の伝説"
        }
    }
}

/// The numbers of the contract that belong to no single case above.
public enum StationPassportJournalSpec {
    /// The people on and off that earn bronze as well as ten stops do.
    /// Silver and gold are for stops alone.
    public static let bronzePassengers: Int64 = 1_000
    public static let permilleScale: Int64 = 1_000
    /// How many stations are recommended when the caller does not say.
    public static let defaultRecommendations = 5

    /// FNV-1a, 64 bits.
    public static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    public static let fnvPrime: UInt64 = 0x100_0000_01b3
    /// Between the station's ID and the region in what is hashed: no UTF-8
    /// text has this byte, so no two pairs read the same.
    public static let hashSeparator: UInt8 = 0xff

    /// A stamp's number is 1 to this, so that it has four digits and is
    /// never 0000.
    public static let serialCount: UInt64 = 9_999
    /// A motif: `rayCount` × `ringCount` × `glyphCount`.
    public static let motifCount: UInt64 = 512
    public static let minimumRays = 3
    public static let rayCount = 8
    public static let minimumRings = 1
    public static let ringCount = 4
    public static let glyphCount = 16
    public static let colorSlotCount: UInt64 = 8

    /// The frames a stamp of `kind` in `region` may have; the station's ID
    /// picks one.
    public static func frames(region: StationPassportRegion, kind: StationPassportKind) -> [StationPassportFrame] {
        switch kind {
        case .ordinary:
            return [.circle, .octagon]
        case .interchangeHub:
            return [.octagon, .stationWindow]
        case .culturalLandmark:
            switch region {
            case .taiwan, .hongKong: return [.circle, .stationWindow]
            case .kyushuYamaguchi, .kansai: return [.vermilionTorii]
            case .rovaniemi: return [.snowflakeArctic]
            }
        case .signatureTerminus:
            return region == .rovaniemi ? [.snowflakeArctic] : [.stationWindow]
        }
    }
}
