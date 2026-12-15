// Decision 1574 (HOKURIKU-PHASE5-NETWORK-SPEC): the Hokuriku Shinkansen's
// Phase 5 section, Tsuruga to Kurobe-Unazukionsen, with the conventional
// lines, third-sector railways and tramways that meet it: its ten stations
// (distances, places, platforms and passing tracks, the trains of the
// 14 o'clock hour, three-language readings), the supplies and gauges of
// every line, the AC/DC dead sections and 50/60 Hz changeovers a train
// crosses, the two Shinkansen depots, and the region box of `jp-hokuriku`
// widened east so Kurobe-Unazukionsen is on the map.
//
// Data and checks only: nothing in the game reads it yet. No train is run,
// no line is sold, no save, golden scenario or GameCore type changes. Whole
// numbers only: distances in tenths of a kilometre (`tenthKm`) or metres,
// places in millionths of a degree (`microDeg`; GameCore's ``GeoAnchor`` is
// ten-millionths, so multiply by 10), speeds in km/h, gauges in millimetres.
// Supplies are decision 1501's ``ElectrificationSystem``; boundaries that
// decision already lists name its row in `ref1501`.
//
// `tools/japan-corridor/hokuriku_phase5_network_audit.py --check` reads the
// rows of this file and holds them to the same rules in Python, and
// computes the same 64-bit FNV-1a digest as ``HokurikuPhase5NetworkEngine``.
// Anything not known from two sources is in
// ``HokurikuPhase5NetworkSpec/pendingRows`` or carries
// ``HokurikuPhase5Certainty/pending``, never stated as a fact.

/// How sure a row is.
public enum HokurikuPhase5Certainty: String, CaseIterable, Hashable, Sendable {
    /// Taken from two sources that agree.
    case sourced
    /// An approximate value ("about 12 km"): good for the map, not a survey.
    case approximate
    /// Not known yet; a game default stands in and is listed as pending.
    case pending
}

/// How likely a speech voice is to read a name wrong.
public enum HokurikuPhase5TTSRisk: String, CaseIterable, Hashable, Sendable {
    case low
    case medium
    case high
}

/// The shape of a station's platforms.
public enum HokurikuPhase5PlatformForm: String, CaseIterable, Hashable, Sendable {
    /// Island platforms, two platform tracks each.
    case island
    /// Side platforms, one platform track each.
    case side
}

/// One station of the Phase 5 section, from Tsuruga eastward.
public struct HokurikuPhase5Station: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    /// Traditional Chinese.
    public var nameZh: String
    /// The reading, hiragana only.
    public var kana: String
    /// The English name, ASCII only.
    public var enDisplay: String
    /// Operating distance from Tsuruga, in tenths of a kilometre.
    public var tenthKmFromTsuruga: Int
    /// Operating distance from Tokyo, in tenths of a kilometre.
    public var tenthKmFromTokyo: Int
    public var latMicroDeg: Int
    public var lonMicroDeg: Int
    public var form: HokurikuPhase5PlatformForm
    public var platforms: Int
    /// Platform tracks (passing tracks not counted).
    public var tracks: Int
    /// Tracks through the station with no platform, for a train that does
    /// not stop: 0 or 2 (one each way).
    public var passingTracks: Int
    public var trackNumbers: [Int]
    /// The end of the line: no train runs through it.
    public var isTerminal: Bool
    /// Down trains (toward Tsuruga) in the 14 o'clock hour, fewest and most.
    public var hour14DownMin: Int
    public var hour14DownMax: Int
    public var ttsRiskJa: HokurikuPhase5TTSRisk
    public var ttsRiskZh: HokurikuPhase5TTSRisk
    /// The hiragana a Japanese voice is given in place of the kanji; needed
    /// whenever ``ttsRiskJa`` is medium or high.
    public var kanaOverride: String?
    /// Readings a voice is known to make and the override prevents.
    public var misreadings: [String]
    /// Whether ``nameZh`` is still undecided.
    public var zhPending: Bool
    /// JR West station numbers at the station.
    public var jrNumbers: [String]
    /// Stop numbers of other operators at the station.
    public var stopCodes: [String]
    /// Lines of ``HokurikuPhase5NetworkSpec/lines`` a passenger changes to.
    public var interchanges: [String]
    /// Platform height above the ground and building height, metres; 0
    /// where not recorded.
    public var platformAboveGroundM: Int
    public var buildingHeightM: Int
}

/// Who runs a line.
public enum HokurikuPhase5LineKind: String, CaseIterable, Hashable, Sendable {
    case shinkansen
    case jr
    case thirdSector
    case privateRailway
    case tram
}

/// A line of the Phase 5 network.
public struct HokurikuPhase5Line: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    public var nameZh: String
    public var kind: HokurikuPhase5LineKind
    public var gaugeMm: Int
    public var power: ElectrificationSystem
    public var tenthKm: Int
    /// Its top speed, km/h.
    public var designKmh: Int
    public var certainty: HokurikuPhase5Certainty
}

/// What kind of supply boundary.
public enum HokurikuPhase5BoundaryKind: String, CaseIterable, Hashable, Sendable {
    /// AC meets DC: a dual-current train coasts through with its breaker
    /// open.
    case acDcDeadSection
    /// 50 Hz meets 60 Hz on the Shinkansen: the ground switches the section
    /// as the train passes (an SP, sectioning post).
    case frequencyChangeover
}

/// A place where one supply meets another.
public struct HokurikuPhase5Boundary: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    public var kind: HokurikuPhase5BoundaryKind
    /// The line it is on.
    public var line: String
    /// The supply on the Tokyo or Maibara side, and on the other side.
    public var sideA: ElectrificationSystem
    public var sideB: ElectrificationSystem
    public var gaugeMm: Int
    /// Operating distance from Tokyo, tenths of a kilometre; `nil` where
    /// not known.
    public var tenthKmFromTokyo: Int?
    /// Distance from the named station, metres; `nil` where not known.
    public var metresFromStation: Int?
    /// Distance from the nearest tunnel portal, metres; `nil` where none.
    public var metresFromPortal: Int?
    /// Whether it lies inside the Phase 5 region box.
    public var insidePhase5: Bool
    public var certainty: HokurikuPhase5Certainty
    /// The same boundary's row in decision 1501, if it has one.
    public var ref1501: String?
}

/// A train type.
public struct HokurikuPhase5Vehicle: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    public var gaugeMm: Int
    /// The supplies it draws from; empty for a self-powered train.
    public var systems: [ElectrificationSystem]
    /// Diesel or diesel-hybrid: runs with or without a wire, draws none.
    public var selfPowered: Bool
    public var maxKmh: Int
    public var cars: Int
}

/// A Shinkansen service's stops in the Phase 5 section, from Tsuruga east.
public struct HokurikuPhase5Service: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    public var stops: [String]
    public var certainty: HokurikuPhase5Certainty
}

/// Which way from its station a depot lies.
public enum HokurikuPhase5Direction: String, CaseIterable, Hashable, Sendable {
    case west
    case south
}

/// A Shinkansen depot.
public struct HokurikuPhase5Depot: Hashable, Sendable {
    public var id: String
    public var nameJa: String
    public var nearStation: String
    /// How far from that station, tenths of a kilometre.
    public var tenthKmOffset: Int
    public var direction: HokurikuPhase5Direction
    /// The platform track it is reached from; `nil` where not recorded.
    public var accessTrack: Int?
    /// Arrival and storage tracks; 0 where not recorded.
    public var storageTracks: Int
    /// Sets it can hold; 0 where not recorded.
    public var capacitySets: Int
    /// Sets and cars allotted to it; 0 where not recorded.
    public var fleetSets: Int
    public var fleetCars: Int
    public var certainty: HokurikuPhase5Certainty
}

/// A region box in millionths of a degree.
public struct HokurikuPhase5RegionBox: Hashable, Sendable {
    public var id: String
    public var southMicroDeg: Int
    public var northMicroDeg: Int
    public var westMicroDeg: Int
    public var eastMicroDeg: Int
}

/// How the east edge of `jp-hokuriku` reaches Kurobe-Unazukionsen.
public enum HokurikuPhase5EastEdgeMode: String, CaseIterable, Hashable, Sendable {
    /// The box's east edge moves to 137.55°: the station is on the map.
    case extendedBox
    /// The box stays at 137.4°: the station is reached through an east
    /// portal, off the map.
    case eastPortal
}

/// What a reference case or scenario asks the engine.
public enum HokurikuPhase5CaseKind: String, CaseIterable, Hashable, Sendable {
    /// Overtaking at `target`; `flag`: the fast train stops there too.
    case overtake
    /// `subject` runs on line `target`.
    case line
    /// `subject` crosses boundary `target`.
    case boundary
    /// Station `target` against a box; `flag`: the extended box.
    case region
    /// Service `subject` overtakes service `other` at station `targets[0]`.
    case plan
    /// `subject` runs `targets` in order (`line:` and `boundary:` items).
    case route
    /// How many stations fall in a box; `flag`: the extended box.
    case regionSweep
}

/// One of the sixteen reference cases.
public struct HokurikuPhase5ReferenceCase: Hashable, Sendable {
    public var id: String
    public var kind: HokurikuPhase5CaseKind
    public var subject: String
    public var target: String
    public var flag: Bool
    public var expected: String
}

/// One of the twelve operating scenarios.
public struct HokurikuPhase5Scenario: Hashable, Sendable {
    public var id: String
    public var titleZh: String
    public var kind: HokurikuPhase5CaseKind
    public var subject: String
    public var other: String
    public var targets: [String]
    public var flag: Bool
    public var expected: String
}

/// A value not known yet.
public struct HokurikuPhase5PendingItem: Hashable, Sendable {
    public var scope: String
    public var field: String
}

/// Decision 1574: the rows of the contract.
public enum HokurikuPhase5NetworkSpec {
    public static let decision = 1574
    public static let task = "HOKURIKU-PHASE5-NETWORK-SPEC"
    /// Whether the game loads it (it does not).
    public static let testDataOnly = true
    /// The `RegionID` raw value the section belongs to.
    public static let regionID = "jp-hokuriku"
    /// Tsuruga's operating distance from Tokyo, tenths of a kilometre.
    public static let tsurugaFromTokyoTenthKm = 5756
    /// The Shinkansen's design speed, gauge and cars per set.
    public static let designKmh = 260
    public static let shinkansenGaugeMm = 1435
    public static let conventionalGaugeMm = 1067
    public static let shinkansenCars = 12
    /// Metres per degree of longitude at Kurobe-Unazukionsen's latitude
    /// (36.87°: 111,320 m × cos 36.87°); a game default for the whole box.
    public static let metresPerDegreeLongitude = 89060
    /// The east edge this decision chooses.
    public static let chosenEastEdge = HokurikuPhase5EastEdgeMode.extendedBox
    /// The digest of ``HokurikuPhase5NetworkEngine/canonicalText(_:)`` for
    /// the standard rows; Python computes the same.
    public static let expectedDigest: UInt64 = 0xe7df_64d8_6b57_c378

    public static let stations: [HokurikuPhase5Station] = [
        HokurikuPhase5Station(id: "tsuruga", nameJa: "敦賀", nameZh: "敦賀", kana: "つるが", enDisplay: "Tsuruga", tenthKmFromTsuruga: 0, tenthKmFromTokyo: 5756, latMicroDeg: 35_644_600, lonMicroDeg: 136_078_100, form: .island, platforms: 2, tracks: 4, passingTracks: 0, trackNumbers: [11, 12, 13, 14], isTerminal: true, hour14DownMin: 3, hour14DownMax: 3, ttsRiskJa: .medium, ttsRiskZh: .low, kanaOverride: "つるが", misreadings: ["とんが"], zhPending: false, jrNumbers: ["JR-A01", "JR-B08"], stopCodes: [], interchanges: ["jr-hokuriku-biwako", "jr-kosei", "hapiline-fukui"], platformAboveGroundM: 21, buildingHeightM: 37),
        HokurikuPhase5Station(id: "echizen-takefu", nameJa: "越前たけふ", nameZh: "越前たけふ", kana: "えちぜんたけふ", enDisplay: "Echizen-Takefu", tenthKmFromTsuruga: 302, tenthKmFromTokyo: 5454, latMicroDeg: 35_895_700, lonMicroDeg: 136_199_300, form: .side, platforms: 2, tracks: 2, passingTracks: 2, trackNumbers: [1, 2], isTerminal: false, hour14DownMin: 2, hour14DownMax: 2, ttsRiskJa: .high, ttsRiskZh: .high, kanaOverride: "えちぜんたけふ", misreadings: ["えちぜんたけう"], zhPending: true, jrNumbers: [], stopCodes: [], interchanges: [], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "fukui", nameJa: "福井", nameZh: "福井", kana: "ふくい", enDisplay: "Fukui", tenthKmFromTsuruga: 492, tenthKmFromTokyo: 5264, latMicroDeg: 36_062_400, lonMicroDeg: 136_224_400, form: .island, platforms: 1, tracks: 2, passingTracks: 0, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 2, hour14DownMax: 3, ttsRiskJa: .low, ttsRiskZh: .low, kanaOverride: nil, misreadings: [], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["fukui-railway", "hapiline-fukui", "echizen-railway"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "awaraonsen", nameJa: "芦原温泉", nameZh: "蘆原溫泉", kana: "あわらおんせん", enDisplay: "Awaraonsen", tenthKmFromTsuruga: 672, tenthKmFromTokyo: 5084, latMicroDeg: 36_215_600, lonMicroDeg: 136_235_600, form: .side, platforms: 2, tracks: 2, passingTracks: 0, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 2, hour14DownMax: 2, ttsRiskJa: .high, ttsRiskZh: .low, kanaOverride: "あわらおんせん", misreadings: ["あしはらおんせん"], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["hapiline-fukui"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "kagaonsen", nameJa: "加賀温泉", nameZh: "加賀溫泉", kana: "かがおんせん", enDisplay: "Kagaonsen", tenthKmFromTsuruga: 835, tenthKmFromTokyo: 4921, latMicroDeg: 36_320_100, lonMicroDeg: 136_350_900, form: .side, platforms: 2, tracks: 2, passingTracks: 2, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 2, hour14DownMax: 2, ttsRiskJa: .low, ttsRiskZh: .low, kanaOverride: nil, misreadings: [], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["ir-ishikawa"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "komatsu", nameJa: "小松", nameZh: "小松", kana: "こまつ", enDisplay: "Komatsu", tenthKmFromTsuruga: 980, tenthKmFromTokyo: 4776, latMicroDeg: 36_402_900, lonMicroDeg: 136_453_400, form: .side, platforms: 2, tracks: 2, passingTracks: 0, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 2, hour14DownMax: 2, ttsRiskJa: .low, ttsRiskZh: .low, kanaOverride: nil, misreadings: [], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["ir-ishikawa"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "kanazawa", nameJa: "金沢", nameZh: "金澤", kana: "かなざわ", enDisplay: "Kanazawa", tenthKmFromTsuruga: 1251, tenthKmFromTokyo: 4505, latMicroDeg: 36_578_100, lonMicroDeg: 136_648_600, form: .island, platforms: 2, tracks: 4, passingTracks: 0, trackNumbers: [11, 12, 13, 14], isTerminal: false, hour14DownMin: 3, hour14DownMax: 3, ttsRiskJa: .low, ttsRiskZh: .low, kanaOverride: nil, misreadings: [], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["ir-ishikawa", "jr-nanao"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "shin-takaoka", nameJa: "新高岡", nameZh: "新高岡", kana: "しんたかおか", enDisplay: "Shin-Takaoka", tenthKmFromTsuruga: 1648, tenthKmFromTokyo: 4108, latMicroDeg: 36_726_400, lonMicroDeg: 137_010_800, form: .side, platforms: 2, tracks: 2, passingTracks: 0, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 2, hour14DownMax: 2, ttsRiskJa: .low, ttsRiskZh: .low, kanaOverride: nil, misreadings: [], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["jr-johana"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "toyama", nameJa: "富山", nameZh: "富山", kana: "とやま", enDisplay: "Toyama", tenthKmFromTsuruga: 1837, tenthKmFromTokyo: 3919, latMicroDeg: 36_701_200, lonMicroDeg: 137_213_100, form: .island, platforms: 2, tracks: 4, passingTracks: 0, trackNumbers: [11, 12, 13, 14], isTerminal: false, hour14DownMin: 2, hour14DownMax: 3, ttsRiskJa: .medium, ttsRiskZh: .low, kanaOverride: "とやま", misreadings: ["とみやま"], zhPending: false, jrNumbers: [], stopCodes: ["C15", "T01"], interchanges: ["ainokaze-toyama", "jr-takayama", "toyama-tram", "dentetsu-toyama"], platformAboveGroundM: 0, buildingHeightM: 0),
        HokurikuPhase5Station(id: "kurobe-unazukionsen", nameJa: "黒部宇奈月温泉", nameZh: "黑部宇奈月溫泉", kana: "くろべうなづきおんせん", enDisplay: "Kurobe-Unazukionsen", tenthKmFromTsuruga: 2175, tenthKmFromTokyo: 3581, latMicroDeg: 36_874_000, lonMicroDeg: 137_481_400, form: .side, platforms: 2, tracks: 2, passingTracks: 0, trackNumbers: [11, 12], isTerminal: false, hour14DownMin: 1, hour14DownMax: 1, ttsRiskJa: .high, ttsRiskZh: .low, kanaOverride: "くろべうなづきおんせん", misreadings: ["くろべうなつきおんせん", "くろべうなずきおんせん"], zhPending: false, jrNumbers: [], stopCodes: [], interchanges: ["dentetsu-toyama"], platformAboveGroundM: 0, buildingHeightM: 0),
    ]

    public static let lines: [HokurikuPhase5Line] = [
        HokurikuPhase5Line(id: "hokuriku-shinkansen-p5", nameJa: "北陸新幹線（敦賀–黒部宇奈月温泉）", nameZh: "北陸新幹線（敦賀–黑部宇奈月溫泉）", kind: .shinkansen, gaugeMm: 1435, power: .ac25k60Hz, tenthKm: 2175, designKmh: 260, certainty: .sourced),
        HokurikuPhase5Line(id: "hapiline-fukui", nameJa: "ハピラインふくい線", nameZh: "HAPI-LINE 福井線", kind: .thirdSector, gaugeMm: 1067, power: .ac20k60Hz, tenthKm: 843, designKmh: 120, certainty: .sourced),
        HokurikuPhase5Line(id: "ir-ishikawa", nameJa: "IRいしかわ鉄道線", nameZh: "IR石川鐵道線", kind: .thirdSector, gaugeMm: 1067, power: .ac20k60Hz, tenthKm: 642, designKmh: 120, certainty: .sourced),
        HokurikuPhase5Line(id: "ainokaze-toyama", nameJa: "あいの風とやま鉄道線", nameZh: "愛之風富山鐵道線", kind: .thirdSector, gaugeMm: 1067, power: .ac20k60Hz, tenthKm: 1001, designKmh: 120, certainty: .sourced),
        HokurikuPhase5Line(id: "nihonkai-hisui", nameJa: "日本海ひすいライン", nameZh: "日本海翡翠線", kind: .thirdSector, gaugeMm: 1067, power: .ac20k60Hz, tenthKm: 593, designKmh: 110, certainty: .pending),
        HokurikuPhase5Line(id: "jr-hokuriku-biwako", nameJa: "北陸本線（米原–敦賀）", nameZh: "北陸本線（米原–敦賀）", kind: .jr, gaugeMm: 1067, power: .dc1500Overhead, tenthKm: 459, designKmh: 120, certainty: .pending),
        HokurikuPhase5Line(id: "jr-kosei", nameJa: "湖西線", nameZh: "湖西線", kind: .jr, gaugeMm: 1067, power: .dc1500Overhead, tenthKm: 741, designKmh: 130, certainty: .pending),
        HokurikuPhase5Line(id: "jr-nanao", nameJa: "七尾線", nameZh: "七尾線", kind: .jr, gaugeMm: 1067, power: .dc1500Overhead, tenthKm: 595, designKmh: 100, certainty: .pending),
        HokurikuPhase5Line(id: "jr-takayama", nameJa: "高山本線", nameZh: "高山本線", kind: .jr, gaugeMm: 1067, power: .nonElectrified, tenthKm: 2258, designKmh: 120, certainty: .pending),
        HokurikuPhase5Line(id: "jr-johana", nameJa: "城端線", nameZh: "城端線", kind: .jr, gaugeMm: 1067, power: .nonElectrified, tenthKm: 299, designKmh: 85, certainty: .pending),
        HokurikuPhase5Line(id: "toyama-tram", nameJa: "富山地方鉄道 富山軌道線", nameZh: "富山地方鐵道 富山市內電車", kind: .tram, gaugeMm: 1067, power: .dc600Tramway, tenthKm: 154, designKmh: 40, certainty: .pending),
        HokurikuPhase5Line(id: "fukui-railway", nameJa: "福井鉄道 福武線", nameZh: "福井鐵道 福武線", kind: .tram, gaugeMm: 1067, power: .dc600Tramway, tenthKm: 214, designKmh: 65, certainty: .pending),
        HokurikuPhase5Line(id: "echizen-railway", nameJa: "えちぜん鉄道", nameZh: "越前鐵道", kind: .privateRailway, gaugeMm: 1067, power: .dc600Tramway, tenthKm: 530, designKmh: 65, certainty: .pending),
        HokurikuPhase5Line(id: "dentetsu-toyama", nameJa: "富山地方鉄道 本線", nameZh: "富山地方鐵道 本線", kind: .privateRailway, gaugeMm: 1067, power: .dc1500Overhead, tenthKm: 533, designKmh: 95, certainty: .pending),
    ]

    /// From Tokyo westward for the Shinkansen, then the conventional lines.
    public static let boundaries: [HokurikuPhase5Boundary] = [
        HokurikuPhase5Boundary(id: "shin-karuizawa-sp", nameJa: "軽井沢付近 50→60 Hz 切替", kind: .frequencyChangeover, line: "hokuriku-shinkansen", sideA: .ac25k50Hz, sideB: .ac25k60Hz, gaugeMm: 1435, tenthKmFromTokyo: nil, metresFromStation: nil, metresFromPortal: nil, insidePhase5: false, certainty: .pending, ref1501: "karuizawa-sakudaira"),
        HokurikuPhase5Boundary(id: "shin-takada-sp", nameJa: "上越妙高付近 60→50 Hz 切替", kind: .frequencyChangeover, line: "hokuriku-shinkansen", sideA: .ac25k60Hz, sideB: .ac25k50Hz, gaugeMm: 1435, tenthKmFromTokyo: nil, metresFromStation: nil, metresFromPortal: nil, insidePhase5: false, certainty: .pending, ref1501: nil),
        HokurikuPhase5Boundary(id: "shin-itoigawa-sp", nameJa: "糸魚川–黒部宇奈月温泉間 50→60 Hz 切替", kind: .frequencyChangeover, line: "hokuriku-shinkansen", sideA: .ac25k50Hz, sideB: .ac25k60Hz, gaugeMm: 1435, tenthKmFromTokyo: nil, metresFromStation: nil, metresFromPortal: nil, insidePhase5: false, certainty: .pending, ref1501: nil),
        HokurikuPhase5Boundary(id: "tsuruga-north-dead-section", nameJa: "敦賀北方デッドセクション", kind: .acDcDeadSection, line: "hapiline-fukui", sideA: .dc1500Overhead, sideB: .ac20k60Hz, gaugeMm: 1067, tenthKmFromTokyo: nil, metresFromStation: 1700, metresFromPortal: 400, insidePhase5: true, certainty: .sourced, ref1501: "tsuruga-minamiimajo"),
        HokurikuPhase5Boundary(id: "tsubata-nanao-dead-section", nameJa: "津幡–中津幡間デッドセクション", kind: .acDcDeadSection, line: "jr-nanao", sideA: .ac20k60Hz, sideB: .dc1500Overhead, gaugeMm: 1067, tenthKmFromTokyo: nil, metresFromStation: nil, metresFromPortal: nil, insidePhase5: true, certainty: .pending, ref1501: nil),
        HokurikuPhase5Boundary(id: "itoigawa-kajiyashiki-dead-section", nameJa: "糸魚川–梶屋敷間デッドセクション", kind: .acDcDeadSection, line: "nihonkai-hisui", sideA: .ac20k60Hz, sideB: .dc1500Overhead, gaugeMm: 1067, tenthKmFromTokyo: nil, metresFromStation: nil, metresFromPortal: nil, insidePhase5: false, certainty: .pending, ref1501: nil),
    ]

    public static let vehicles: [HokurikuPhase5Vehicle] = [
        HokurikuPhase5Vehicle(id: "w7", nameJa: "W7系", gaugeMm: 1435, systems: [.ac25k50Hz, .ac25k60Hz], selfPowered: false, maxKmh: 260, cars: 12),
        HokurikuPhase5Vehicle(id: "e7", nameJa: "E7系", gaugeMm: 1435, systems: [.ac25k50Hz, .ac25k60Hz], selfPowered: false, maxKmh: 260, cars: 12),
        HokurikuPhase5Vehicle(id: "n700s", nameJa: "N700S（60 Hz 単周波の対照）", gaugeMm: 1435, systems: [.ac25k60Hz], selfPowered: false, maxKmh: 300, cars: 16),
        HokurikuPhase5Vehicle(id: "e5", nameJa: "E5系（50 Hz 単周波の対照）", gaugeMm: 1435, systems: [.ac25k50Hz], selfPowered: false, maxKmh: 320, cars: 10),
        HokurikuPhase5Vehicle(id: "jr521", nameJa: "521系", gaugeMm: 1067, systems: [.dc1500Overhead, .ac20k60Hz], selfPowered: false, maxKmh: 120, cars: 2),
        HokurikuPhase5Vehicle(id: "jr225", nameJa: "225系（直流専用の対照）", gaugeMm: 1067, systems: [.dc1500Overhead], selfPowered: false, maxKmh: 130, cars: 4),
        HokurikuPhase5Vehicle(id: "hc85", nameJa: "HC85系", gaugeMm: 1067, systems: [], selfPowered: true, maxKmh: 120, cars: 4),
        HokurikuPhase5Vehicle(id: "kiha120", nameJa: "キハ120形", gaugeMm: 1067, systems: [], selfPowered: true, maxKmh: 95, cars: 1),
        HokurikuPhase5Vehicle(id: "toyama-lrv", nameJa: "富山地方鉄道 低床車", gaugeMm: 1067, systems: [.dc600Tramway], selfPowered: false, maxKmh: 40, cars: 3),
        HokurikuPhase5Vehicle(id: "fukui-f1000", nameJa: "福井鉄道 F1000形", gaugeMm: 1067, systems: [.dc600Tramway], selfPowered: false, maxKmh: 65, cars: 3),
        HokurikuPhase5Vehicle(id: "echizen-l", nameJa: "えちぜん鉄道 L形", gaugeMm: 1067, systems: [.dc600Tramway], selfPowered: false, maxKmh: 65, cars: 2),
    ]

    public static let services: [HokurikuPhase5Service] = [
        HokurikuPhase5Service(id: "kagayaki", nameJa: "かがやき", stops: ["tsuruga", "fukui", "kanazawa", "toyama"], certainty: .pending),
        HokurikuPhase5Service(id: "hakutaka", nameJa: "はくたか", stops: ["tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen", "komatsu", "kanazawa", "shin-takaoka", "toyama", "kurobe-unazukionsen"], certainty: .pending),
        HokurikuPhase5Service(id: "tsurugi-all-stops", nameJa: "つるぎ（各駅）", stops: ["tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen", "komatsu", "kanazawa", "shin-takaoka", "toyama"], certainty: .sourced),
        HokurikuPhase5Service(id: "tsurugi-rapid", nameJa: "つるぎ（速達）", stops: ["tsuruga", "fukui", "kanazawa"], certainty: .sourced),
    ]

    public static let depots: [HokurikuPhase5Depot] = [
        HokurikuPhase5Depot(id: "hakusan-general-depot", nameJa: "白山総合車両所", nearStation: "kanazawa", tenthKmOffset: 120, direction: .west, accessTrack: nil, storageTracks: 0, capacitySets: 0, fleetSets: 22, fleetCars: 264, certainty: .approximate),
        HokurikuPhase5Depot(id: "tsuruga-branch-depot", nameJa: "白山総合車両所敦賀支所", nearStation: "tsuruga", tenthKmOffset: 20, direction: .south, accessTrack: 14, storageTracks: 7, capacitySets: 10, fleetSets: 0, fleetCars: 0, certainty: .approximate),
    ]

    /// The legacy box is decision 1245's `jp-hokuriku` box as
    /// `NagoyaWave1WiringChecker.regionBoxes` writes it (35.6–37.0°N,
    /// 135.9–137.4°E); the extended one moves only its east edge.
    public static let regionBoxes: [HokurikuPhase5RegionBox] = [
        HokurikuPhase5RegionBox(id: "legacy", southMicroDeg: 35_600_000, northMicroDeg: 37_000_000, westMicroDeg: 135_900_000, eastMicroDeg: 137_400_000),
        HokurikuPhase5RegionBox(id: "extended", southMicroDeg: 35_600_000, northMicroDeg: 37_000_000, westMicroDeg: 135_900_000, eastMicroDeg: 137_550_000),
    ]

    public static let referenceCases: [HokurikuPhase5ReferenceCase] = [
        HokurikuPhase5ReferenceCase(id: "overtake-echizen-takefu-pass", kind: .overtake, subject: "", target: "echizen-takefu", flag: false, expected: "passThrough"),
        HokurikuPhase5ReferenceCase(id: "overtake-kagaonsen-pass", kind: .overtake, subject: "", target: "kagaonsen", flag: false, expected: "passThrough"),
        HokurikuPhase5ReferenceCase(id: "overtake-fukui-pass", kind: .overtake, subject: "", target: "fukui", flag: false, expected: "forbidden:noPassingTrack"),
        HokurikuPhase5ReferenceCase(id: "overtake-kanazawa-both-stop", kind: .overtake, subject: "", target: "kanazawa", flag: true, expected: "bothStop"),
        HokurikuPhase5ReferenceCase(id: "overtake-tsuruga-terminal", kind: .overtake, subject: "", target: "tsuruga", flag: true, expected: "forbidden:terminal"),
        HokurikuPhase5ReferenceCase(id: "w7-phase5-line", kind: .line, subject: "w7", target: "hokuriku-shinkansen-p5", flag: false, expected: "ok"),
        HokurikuPhase5ReferenceCase(id: "e7-shin-itoigawa-sp", kind: .boundary, subject: "e7", target: "shin-itoigawa-sp", flag: false, expected: "groundSwitched"),
        HokurikuPhase5ReferenceCase(id: "n700s-shin-itoigawa-sp", kind: .boundary, subject: "n700s", target: "shin-itoigawa-sp", flag: false, expected: "blocked:system-ac25k50Hz"),
        HokurikuPhase5ReferenceCase(id: "521-tsuruga-north", kind: .boundary, subject: "jr521", target: "tsuruga-north-dead-section", flag: false, expected: "coast"),
        HokurikuPhase5ReferenceCase(id: "225-tsuruga-north", kind: .boundary, subject: "jr225", target: "tsuruga-north-dead-section", flag: false, expected: "blocked:system-ac20k60Hz"),
        HokurikuPhase5ReferenceCase(id: "521-tsubata-nanao", kind: .boundary, subject: "jr521", target: "tsubata-nanao-dead-section", flag: false, expected: "coast"),
        HokurikuPhase5ReferenceCase(id: "hc85-takayama", kind: .line, subject: "hc85", target: "jr-takayama", flag: false, expected: "selfPowered"),
        HokurikuPhase5ReferenceCase(id: "521-takayama", kind: .line, subject: "jr521", target: "jr-takayama", flag: false, expected: "blocked:noWire"),
        HokurikuPhase5ReferenceCase(id: "w7-hapiline", kind: .line, subject: "w7", target: "hapiline-fukui", flag: false, expected: "blocked:gauge-1067"),
        HokurikuPhase5ReferenceCase(id: "kurobe-legacy-box", kind: .region, subject: "", target: "kurobe-unazukionsen", flag: false, expected: "beyondEast:7249"),
        HokurikuPhase5ReferenceCase(id: "kurobe-extended-box", kind: .region, subject: "", target: "kurobe-unazukionsen", flag: true, expected: "inside"),
    ]

    public static let scenarios: [HokurikuPhase5Scenario] = [
        HokurikuPhase5Scenario(id: "kagayaki-passes-tsurugi-echizen-takefu", titleZh: "かがやき在越前たけふ走通過線越過各停つるぎ", kind: .plan, subject: "kagayaki", other: "tsurugi-all-stops", targets: ["echizen-takefu"], flag: false, expected: "passThrough"),
        HokurikuPhase5Scenario(id: "rapid-passes-tsurugi-kagaonsen", titleZh: "速達つるぎ在加賀溫泉越過各停つるぎ", kind: .plan, subject: "tsurugi-rapid", other: "tsurugi-all-stops", targets: ["kagaonsen"], flag: false, expected: "passThrough"),
        HokurikuPhase5Scenario(id: "kagayaki-awaraonsen-no-passing", titleZh: "蘆原溫泉無通過線不可排越行", kind: .plan, subject: "kagayaki", other: "tsurugi-all-stops", targets: ["awaraonsen"], flag: false, expected: "forbidden:noPassingTrack"),
        HokurikuPhase5Scenario(id: "kagayaki-komatsu-no-passing", titleZh: "小松暫照無通過線不可排越行", kind: .plan, subject: "kagayaki", other: "tsurugi-all-stops", targets: ["komatsu"], flag: false, expected: "forbidden:noPassingTrack"),
        HokurikuPhase5Scenario(id: "kagayaki-hakutaka-kanazawa", titleZh: "金澤島式四線緩急接續", kind: .plan, subject: "kagayaki", other: "hakutaka", targets: ["kanazawa"], flag: false, expected: "bothStop"),
        HokurikuPhase5Scenario(id: "rapid-tsurugi-fukui-two-tracks", titleZh: "福井一面二線兩車皆停仍不可越行", kind: .plan, subject: "tsurugi-rapid", other: "tsurugi-all-stops", targets: ["fukui"], flag: false, expected: "forbidden:noPassingTrack"),
        HokurikuPhase5Scenario(id: "w7-tokyo-to-tsuruga", titleZh: "W7 系東京直通敦賀通過三處頻率切換", kind: .route, subject: "w7", other: "", targets: ["boundary:shin-karuizawa-sp", "boundary:shin-takada-sp", "boundary:shin-itoigawa-sp", "line:hokuriku-shinkansen-p5"], flag: false, expected: "ok"),
        HokurikuPhase5Scenario(id: "e5-blocked-at-karuizawa", titleZh: "E5 系 50 Hz 單頻在輕井澤受阻", kind: .route, subject: "e5", other: "", targets: ["boundary:shin-karuizawa-sp", "line:hokuriku-shinkansen-p5"], flag: false, expected: "blocked:system-ac25k60Hz"),
        HokurikuPhase5Scenario(id: "521-maibara-to-nanao", titleZh: "521 系米原經敦賀與津幡兩死區直通七尾線", kind: .route, subject: "jr521", other: "", targets: ["line:jr-hokuriku-biwako", "boundary:tsuruga-north-dead-section", "line:hapiline-fukui", "line:ir-ishikawa", "boundary:tsubata-nanao-dead-section", "line:jr-nanao"], flag: false, expected: "ok"),
        HokurikuPhase5Scenario(id: "225-into-hapiline", titleZh: "直流專用 225 系不可進入交流區", kind: .route, subject: "jr225", other: "", targets: ["line:jr-hokuriku-biwako", "boundary:tsuruga-north-dead-section", "line:hapiline-fukui"], flag: false, expected: "blocked:system-ac20k60Hz"),
        HokurikuPhase5Scenario(id: "toyama-lrv-onto-dentetsu", titleZh: "600 V 路面電車不可駛入電鐵富山 1500 V 本線", kind: .route, subject: "toyama-lrv", other: "", targets: ["line:toyama-tram", "line:dentetsu-toyama"], flag: false, expected: "blocked:system-dc1500Overhead"),
        HokurikuPhase5Scenario(id: "extended-box-sweep", titleZh: "擴展區域盒收進全部十站", kind: .regionSweep, subject: "", other: "", targets: [], flag: true, expected: "inside:10"),
    ]

    /// Values not known yet, beside every row of ``HokurikuPhase5Certainty/pending``.
    public static let pendingRows: [HokurikuPhase5PendingItem] = [
        HokurikuPhase5PendingItem(scope: "shin-karuizawa-sp", field: "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem(scope: "shin-takada-sp", field: "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem(scope: "shin-itoigawa-sp", field: "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem(scope: "komatsu", field: "passingTracks"),
        HokurikuPhase5PendingItem(scope: "shin-takaoka", field: "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem(scope: "shin-takaoka", field: "trackNumbers"),
        HokurikuPhase5PendingItem(scope: "kurobe-unazukionsen", field: "trackNumbers"),
        HokurikuPhase5PendingItem(scope: "echizen-takefu", field: "nameZh"),
        HokurikuPhase5PendingItem(scope: "toyama", field: "hour14DownMax"),
        HokurikuPhase5PendingItem(scope: "tsuruga", field: "jrNumbers"),
        HokurikuPhase5PendingItem(scope: "toyama", field: "stopCodes"),
        HokurikuPhase5PendingItem(scope: "hakusan-general-depot", field: "fleetSets"),
        HokurikuPhase5PendingItem(scope: "contract", field: "metresPerDegreeLongitude"),
        HokurikuPhase5PendingItem(scope: "vehicles", field: "maxKmh"),
    ]
}
