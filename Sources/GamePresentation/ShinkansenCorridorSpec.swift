// Decision 1480 (SHINKANSEN-CORRIDOR-SPEC): the Tokaido and Sanyo
// Shinkansen as one corridor from Tokyo to Hakata across five region maps
// (`jp-tokyo`, `jp-nagoya`, `jp-kansai`, `jp-sanyo`, `fukuoka`): its 35
// stations in order, their names, readings, km, region, platform layout and
// building; the four border portals of ``BorderPortalCatalog`` the corridor
// crosses, with a speed limit each way; the stops and formations of the
// Nozomi, Hikari, Kodama, Mizuho and Sakura; and the six PLATEAU stations'
// registration points and Shinkansen rail heights the regions' maps join
// at. The JSON beside it, `tools/japan-corridor/shinkansen_corridor_spec.json`,
// holds the same values, and `ShinkansenCorridorTests` holds the two to each
// other field by field.
//
// Data and checks only: nothing here lays track, sells a line, opens a
// region, changes a map pack, a save, ``TrackGauge/ofRealLine(_:)`` or
// ``ShinkansenThroughRuns``. Whole numbers only, as GameCore keeps them:
// km in tenths, places in ten-millionths of a degree, rail heights in
// centimetres.

import GameCore

/// The two lines of the corridor, under their ``RealRailways`` system ids.
enum ShinkansenCorridorLine: String, Hashable, Sendable, CaseIterable {
    case tokaido = "tokaidoshinkansen"
    case sanyo = "sanyoshinkansen"

    /// This project's station codes: `TK01` (Tokyo) to `TK17`
    /// (Shin-Osaka), `SY01` (Hakata) to `SY19` (Shin-Osaka), as decision
    /// 1257 and the Fukuoka map number them.
    var codePrefix: String {
        switch self {
        case .tokaido: "TK"
        case .sanyo: "SY"
        }
    }

    var jaName: String {
        switch self {
        case .tokaido: "東海道新幹線"
        case .sanyo: "山陽新幹線"
        }
    }

    var enName: String {
        switch self {
        case .tokaido: "Tokaido Shinkansen"
        case .sanyo: "Sanyo Shinkansen"
        }
    }

    var stationCount: Int {
        switch self {
        case .tokaido: 17
        case .sanyo: 19
        }
    }

    /// Fare km (営業キロ) end to end, in tenths: Sanyo's by the Gantoku
    /// Line from Tokuyama west, as fares count it (its own is 644.0 km).
    var operatingKmTenths: Int {
        switch self {
        case .tokaido: 5_526
        case .sanyo: 6_223
        }
    }

    /// Route length (実キロ) end to end, in tenths.
    var actualKmTenths: Int {
        switch self {
        case .tokaido: 5_154
        case .sanyo: 5_537
        }
    }

    var maxSpeedKmh: Int64 {
        switch self {
        case .tokaido: 285
        case .sanyo: 300
        }
    }

    /// Both lines: 1,435 mm, AC 25 kV 60 Hz overhead (the Tokaido too,
    /// east of the Fuji River, through its frequency converters).
    var gaugeMm: Int { 1_435 }
    var electrification: String { "AC 25 kV 60 Hz overhead" }
}

/// Whether a value was read from two agreeing sources (or the repository's
/// own records), or is still to be checked.
enum ShinkansenCorridorCertainty: String, Hashable, Sendable, CaseIterable {
    case verified
    case pendingVerification
}

/// Platform faces and tracks at a station's Shinkansen level.
struct ShinkansenPlatformLayout: Hashable, Sendable {
    var faces: Int
    /// Tracks beside a platform.
    var platformTracks: Int
    /// Main tracks with no platform, for trains passing at speed.
    var passTracks: Int
    /// The operator's track numbers, where the repository has them.
    var trackNumbers: String?

    init(faces: Int, platformTracks: Int, passTracks: Int, trackNumbers: String? = nil) {
        self.faces = faces
        self.platformTracks = platformTracks
        self.passTracks = passTracks
        self.trackNumbers = trackNumbers
    }

    /// The same counts, track numbers aside.
    func hasShape(of other: ShinkansenPlatformLayout) -> Bool {
        faces == other.faces && platformTracks == other.platformTracks && passTracks == other.passTracks
    }
}

/// The shapes a shared Shinkansen station building is made in, and
/// `bespoke` for a station that fits none.
enum ShinkansenStationLayoutClass: String, Hashable, Sendable, CaseIterable {
    /// 相対式 2 面 2 線＋通過線 2: two side platforms, two pass tracks.
    case twoSideTwoPass
    /// 島式 2 面 4 線: two islands, four platform tracks, none passing.
    case twoIslandFourTrack
    /// 相対式 2 面 2 線: two side platforms, no pass track.
    case twoSideNoPass
    /// 相対式 2 面 2 線＋通過線 1: two side platforms, one pass track.
    case twoSideOnePass
    case bespoke

    /// The four a shared template is made for.
    static let templates: [ShinkansenStationLayoutClass] = [.twoSideTwoPass, .twoIslandFourTrack, .twoSideNoPass, .twoSideOnePass]

    var isTemplate: Bool { self != .bespoke }

    /// The layout of the class, `nil` for `bespoke`.
    var shape: ShinkansenPlatformLayout? {
        switch self {
        case .twoSideTwoPass: ShinkansenPlatformLayout(faces: 2, platformTracks: 2, passTracks: 2)
        case .twoIslandFourTrack: ShinkansenPlatformLayout(faces: 2, platformTracks: 4, passTracks: 0)
        case .twoSideNoPass: ShinkansenPlatformLayout(faces: 2, platformTracks: 2, passTracks: 0)
        case .twoSideOnePass: ShinkansenPlatformLayout(faces: 2, platformTracks: 2, passTracks: 1)
        case .bespoke: nil
        }
    }
}

/// Where a station's building comes from.
enum ShinkansenStationBuilding: String, Hashable, Sendable, CaseIterable {
    /// The PLATEAU model of decision 1405.
    case plateau
    /// One of the shared intermediate-station templates.
    case sharedTemplate
    /// A model of its own, still to be made (or its region pack's).
    case ownModel
}

/// A station's place on one of the two lines.
struct ShinkansenCorridorLineStop: Hashable, Sendable {
    var code: String
    /// Fare km from the line's start, in tenths.
    var operatingKmTenths: Int
    /// Route km from the line's start, in tenths.
    var actualKmTenths: Int

    init(_ code: String, operatingKmTenths: Int, actualKmTenths: Int) {
        self.code = code
        self.operatingKmTenths = operatingKmTenths
        self.actualKmTenths = actualKmTenths
    }
}

/// One station of the corridor.
struct ShinkansenCorridorStation: Hashable, Sendable {
    /// Its id in the JSON, `shin-osaka`.
    var id: String
    var jaName: String
    /// The reading in hiragana.
    var kana: String
    /// The Traditional Chinese name, as the game's maps write it.
    var zhName: String
    var enName: String
    var region: RegionID
    var tokaido: ShinkansenCorridorLineStop?
    var sanyo: ShinkansenCorridorLineStop?
    var kmCertainty: ShinkansenCorridorCertainty
    var layout: ShinkansenPlatformLayout?
    var layoutClass: ShinkansenStationLayoutClass?
    var layoutCertainty: ShinkansenCorridorCertainty
    var building: ShinkansenStationBuilding

    init(
        _ id: String, ja: String, kana: String, zh: String, en: String, region: RegionID,
        tokaido: ShinkansenCorridorLineStop?, sanyo: ShinkansenCorridorLineStop?,
        km: ShinkansenCorridorCertainty, layout: ShinkansenPlatformLayout?,
        layoutClass: ShinkansenStationLayoutClass?, layoutCertainty: ShinkansenCorridorCertainty,
        building: ShinkansenStationBuilding
    ) {
        self.id = id
        jaName = ja
        self.kana = kana
        zhName = zh
        enName = en
        self.region = region
        self.tokaido = tokaido
        self.sanyo = sanyo
        kmCertainty = km
        self.layout = layout
        self.layoutClass = layoutClass
        self.layoutCertainty = layoutCertainty
        self.building = building
    }

    func stop(on line: ShinkansenCorridorLine) -> ShinkansenCorridorLineStop? {
        switch line {
        case .tokaido: tokaido
        case .sanyo: sanyo
        }
    }

    var lines: [ShinkansenCorridorLine] { ShinkansenCorridorLine.allCases.filter { stop(on: $0) != nil } }

    /// Fare km from Tokyo, in tenths: the Tokaido's, or all of it and
    /// the Sanyo's beyond Shin-Osaka.
    var corridorOperatingKmTenths: Int? {
        if let tokaido { return tokaido.operatingKmTenths }
        return sanyo.map { ShinkansenCorridorLine.tokaido.operatingKmTenths + $0.operatingKmTenths }
    }

    /// Route km from Tokyo, in tenths.
    var corridorActualKmTenths: Int? {
        if let tokaido { return tokaido.actualKmTenths }
        return sanyo.map { ShinkansenCorridorLine.tokaido.actualKmTenths + $0.actualKmTenths }
    }
}

// MARK: - Border portals

/// Which way a train runs along the corridor.
enum ShinkansenCorridorDirection: String, Hashable, Sendable, CaseIterable {
    /// Towards Tokyo.
    case eastbound
    /// Towards Hakata.
    case westbound
}

/// One of ``BorderPortalCatalog``'s portals as the corridor crosses it:
/// between which two stations, and how fast each way. Its place, regions,
/// heading and tunnel are GameCore's (``catalogEntry``).
struct ShinkansenCorridorPortal: Hashable, Sendable {
    var id: String
    var line: ShinkansenCorridorLine
    /// The station on its Tokyo side.
    var eastStation: String
    /// The station on its Hakata side.
    var westStation: String
    var eastboundSpeedLimitKmh: Int64
    var westboundSpeedLimitKmh: Int64
    /// The tunnel's Japanese name, `nil` where it has none on the map.
    var tunnelJa: String?

    /// GameCore's portal of the same id among `portals`.
    func catalogEntry(in portals: [BorderPortalSpec] = BorderPortalCatalog.all) -> BorderPortalSpec? {
        BorderPortalCatalog.portal(id: id, in: portals)
    }

    func speedLimitKmh(_ direction: ShinkansenCorridorDirection) -> Int64 {
        switch direction {
        case .eastbound: eastboundSpeedLimitKmh
        case .westbound: westboundSpeedLimitKmh
        }
    }

    /// Which way a train running `direction` heads through it, in whole
    /// degrees from north: GameCore's heading leaving the region behind
    /// it. Every corridor portal's ``BorderPortalSpec/fromRegion`` is its
    /// western side.
    func heading(_ direction: ShinkansenCorridorDirection, in portals: [BorderPortalSpec] = BorderPortalCatalog.all) -> Int? {
        guard let portal = catalogEntry(in: portals) else { return nil }
        switch direction {
        case .eastbound: return portal.heading(leaving: portal.fromRegion)
        case .westbound: return portal.heading(leaving: portal.toRegion)
        }
    }

    static let corridor: [ShinkansenCorridorPortal] = [
        ShinkansenCorridorPortal(
            id: "portal-tokaido-east", line: .tokaido, eastStation: "atami", westStation: "mishima",
            eastboundSpeedLimitKmh: 285, westboundSpeedLimitKmh: 285, tunnelJa: "新丹那トンネル"
        ),
        ShinkansenCorridorPortal(
            id: "portal-tokaido-central", line: .tokaido, eastStation: "gifu-hashima", westStation: "maibara",
            eastboundSpeedLimitKmh: 285, westboundSpeedLimitKmh: 285, tunnelJa: nil
        ),
        ShinkansenCorridorPortal(
            id: "portal-sanyo-kansai", line: .sanyo, eastStation: "shin-kobe", westStation: "nishi-akashi",
            eastboundSpeedLimitKmh: 275, westboundSpeedLimitKmh: 275, tunnelJa: "神戸トンネル"
        ),
        ShinkansenCorridorPortal(
            id: "portal-kanmon", line: .sanyo, eastStation: "hiroshima", westStation: "shin-iwakuni",
            eastboundSpeedLimitKmh: 300, westboundSpeedLimitKmh: 300, tunnelJa: "岩国トンネル"
        ),
    ]
}

// MARK: - Train types

/// The five train types of the corridor.
enum ShinkansenServiceType: String, Hashable, Sendable, CaseIterable {
    case nozomi
    case hikari
    case kodama
    case mizuho
    case sakura

    var jaName: String {
        switch self {
        case .nozomi: "のぞみ"
        case .hikari: "ひかり"
        case .kodama: "こだま"
        case .mizuho: "みずほ"
        case .sakura: "さくら"
        }
    }

    /// The names are already kana; the reading is the name.
    var kana: String { jaName }

    var zhName: String {
        switch self {
        case .nozomi: "希望"
        case .hikari: "光"
        case .kodama: "回聲"
        case .mizuho: "瑞穗"
        case .sakura: "櫻花"
        }
    }

    var enName: String {
        switch self {
        case .nozomi: "Nozomi"
        case .hikari: "Hikari"
        case .kodama: "Kodama"
        case .mizuho: "Mizuho"
        case .sakura: "Sakura"
        }
    }
}

/// A train as the 3D map draws it: a model key (``Map3DN700S/key`` and
/// the rest) and its cars.
struct ShinkansenFormation: Hashable, Sendable {
    var modelKey: String
    var cars: Int

    init(_ modelKey: String, cars: Int) {
        self.modelKey = modelKey
        self.cars = cars
    }

    static let n700s16 = ShinkansenFormation(Map3DN700S.key, cars: 16)
    static let kyushuN700 = ShinkansenFormation(Map3DKyushuN700.key, cars: Map3DKyushuN700.cars)
    static let series500 = ShinkansenFormation(Map3DShinkansen500.key, cars: Map3DShinkansen500.cars)

    /// The models a corridor train may be drawn with.
    static let knownModelKeys: Set<String> = [Map3DN700S.key, Map3DN700A.key, Map3DKyushuN700.key, Map3DShinkansen500.key, Map3DSeries700.key]
}

/// The part of a train type's run on one line, and the trains it runs
/// there, the first the usual one.
struct ShinkansenServiceSegment: Hashable, Sendable {
    var line: ShinkansenCorridorLine
    var from: String
    var to: String
    var formations: [ShinkansenFormation]
}

/// Where a train type runs on beyond Hakata.
struct ShinkansenKyushuContinuation: Hashable, Sendable {
    var system: String
    /// The game's through service line (``ShinkansenThroughRuns/realLineID``).
    var realLineID: String
    var terminusJa: String
}

/// A train type's run: how far it reaches, its trains on each line, where
/// every train of it stops and where only some do.
struct ShinkansenServiceRule: Hashable, Sendable {
    var type: ShinkansenServiceType
    /// One train runs across Shin-Osaka from one line onto the other.
    var isThrough: Bool
    /// The farthest it runs, east end first.
    var rangeStart: String
    var rangeEnd: String
    var segments: [ShinkansenServiceSegment]
    /// Where every train of the type stops, east to west.
    var requiredStops: [String]
    /// Where some trains stop.
    var optionalStops: [String]
    var continuesOnto: ShinkansenKyushuContinuation?

    var stops: Set<String> { Set(requiredStops).union(optionalStops) }

    /// The trains it runs on `line`, `[]` where it does not run there.
    func formations(on line: ShinkansenCorridorLine) -> [ShinkansenFormation] {
        segments.filter { $0.line == line }.flatMap(\.formations)
    }

    static let throughToKyushu = ShinkansenKyushuContinuation(
        system: "kyushushinkansen", realLineID: ShinkansenThroughRuns.realLineID, terminusJa: "鹿児島中央"
    )

    static let corridor: [ShinkansenServiceRule] = [
        ShinkansenServiceRule(
            type: .nozomi, isThrough: true, rangeStart: "tokyo", rangeEnd: "hakata",
            segments: [
                ShinkansenServiceSegment(line: .tokaido, from: "tokyo", to: "shin-osaka", formations: [.n700s16]),
                ShinkansenServiceSegment(line: .sanyo, from: "shin-osaka", to: "hakata", formations: [.n700s16]),
            ],
            requiredStops: [
                "tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura",
                "hakata",
            ],
            optionalStops: ["himeji", "fukuyama", "tokuyama", "shin-yamaguchi"],
            continuesOnto: nil
        ),
        ShinkansenServiceRule(
            type: .hikari, isThrough: true, rangeStart: "tokyo", rangeEnd: "okayama",
            segments: [
                ShinkansenServiceSegment(line: .tokaido, from: "tokyo", to: "shin-osaka", formations: [.n700s16]),
                ShinkansenServiceSegment(line: .sanyo, from: "shin-osaka", to: "okayama", formations: [.n700s16]),
            ],
            requiredStops: ["tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka"],
            optionalStops: [
                "odawara", "atami", "mishima", "shizuoka", "hamamatsu", "toyohashi", "gifu-hashima", "maibara", "shin-kobe",
                "nishi-akashi", "himeji", "aioi", "okayama",
            ],
            continuesOnto: nil
        ),
        ShinkansenServiceRule(
            type: .kodama, isThrough: false, rangeStart: "tokyo", rangeEnd: "hakata",
            segments: [
                ShinkansenServiceSegment(line: .tokaido, from: "tokyo", to: "shin-osaka", formations: [.n700s16]),
                ShinkansenServiceSegment(line: .sanyo, from: "shin-osaka", to: "hakata", formations: [.series500, .kyushuN700]),
            ],
            requiredStops: ShinkansenCorridorSpec.stations.map(\.id),
            optionalStops: [],
            continuesOnto: nil
        ),
        ShinkansenServiceRule(
            type: .mizuho, isThrough: false, rangeStart: "shin-osaka", rangeEnd: "hakata",
            segments: [ShinkansenServiceSegment(line: .sanyo, from: "shin-osaka", to: "hakata", formations: [.kyushuN700])],
            requiredStops: ["shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"],
            optionalStops: ["himeji"],
            continuesOnto: throughToKyushu
        ),
        ShinkansenServiceRule(
            type: .sakura, isThrough: false, rangeStart: "shin-osaka", rangeEnd: "hakata",
            segments: [ShinkansenServiceSegment(line: .sanyo, from: "shin-osaka", to: "hakata", formations: [.kyushuN700])],
            requiredStops: ["shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"],
            optionalStops: ["himeji", "fukuyama", "tokuyama", "shin-yamaguchi"],
            continuesOnto: throughToKyushu
        ),
    ]
}

// MARK: - PLATEAU stations

/// Where a PLATEAU station's model is registered on the map (decision
/// 1405's bounding-box centre) and the height of its Shinkansen rails, the
/// constants a region's map joins the corridor at.
struct ShinkansenCorridorPlateauStation: Hashable, Sendable {
    var id: String
    /// Ten-millionths of a degree, as ``GeoAnchor``.
    var latitude: Int64
    var longitude: Int64
    /// The Shinkansen level's rail height in the model, in centimetres.
    var railHeightCm: Int
    var isElevated: Bool
    var trackNumbers: String?
    var layoutJa: String

    var anchor: GeoAnchor? { GeoAnchor(latitude: latitude, longitude: longitude) }

    static let corridor: [ShinkansenCorridorPlateauStation] = [
        ShinkansenCorridorPlateauStation(
            id: "tokyo", latitude: 356_811_621, longitude: 1_397_671_837, railHeightCm: 852, isElevated: true,
            trackNumbers: "14–19", layoutJa: "3 面 6 線"
        ),
        ShinkansenCorridorPlateauStation(
            id: "shinagawa", latitude: 356_291_573, longitude: 1_397_394_131, railHeightCm: 50, isElevated: false,
            trackNumbers: "21–24", layoutJa: "2 面 4 線"
        ),
        ShinkansenCorridorPlateauStation(
            id: "shin-yokohama", latitude: 355_073_721, longitude: 1_396_176_041, railHeightCm: 850, isElevated: true,
            trackNumbers: nil, layoutJa: "2 面 4 線"
        ),
        ShinkansenCorridorPlateauStation(
            id: "hamamatsu", latitude: 347_038_240, longitude: 1_377_351_811, railHeightCm: 852, isElevated: true,
            trackNumbers: nil, layoutJa: "相對式 2 面 2 線＋通過線 2"
        ),
        ShinkansenCorridorPlateauStation(
            id: "toyohashi", latitude: 347_628_747, longitude: 1_373_815_645, railHeightCm: 0, isElevated: false,
            trackNumbers: nil, layoutJa: "2 面 3 線"
        ),
        ShinkansenCorridorPlateauStation(
            id: "nagoya", latitude: 351_706_855, longitude: 1_368_818_302, railHeightCm: 700, isElevated: true,
            trackNumbers: "14–17", layoutJa: "2 面 4 線"
        ),
    ]
}

// MARK: - Still to be verified

/// A value still to be checked before the corridor is wired.
struct ShinkansenCorridorPending: Hashable, Sendable {
    /// A station id, a portal id or `services`.
    var scope: String
    var field: String

    init(_ scope: String, _ field: String) {
        self.scope = scope
        self.field = field
    }

    /// What the stations leave unverified: their layout or their km.
    static func derived(from stations: [ShinkansenCorridorStation]) -> [ShinkansenCorridorPending] {
        stations.flatMap { station -> [ShinkansenCorridorPending] in
            var items: [ShinkansenCorridorPending] = []
            if station.layoutCertainty == .pendingVerification { items.append(ShinkansenCorridorPending(station.id, "layout")) }
            if station.kmCertainty == .pendingVerification { items.append(ShinkansenCorridorPending(station.id, "km")) }
            return items
        }
    }

    /// Beyond the stations: the tunnel east of Maibara has no name on the
    /// map, and trains an hour are left to each region's timetable.
    static let fixed: [ShinkansenCorridorPending] = [
        ShinkansenCorridorPending("portal-tokaido-central", "tunnelSectionID"),
        ShinkansenCorridorPending("services", "tph"),
    ]

    static var corridor: [ShinkansenCorridorPending] { derived(from: ShinkansenCorridorSpec.stations) + fixed }
}

// MARK: - The corridor

enum ShinkansenCorridorSpec {
    /// The regions the corridor runs through, from Tokyo.
    static let regions: [RegionID] = [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]
    /// The one station both lines share.
    static let sharedStationID = "shin-osaka"
    static let expectedStations = 35
    /// Fare and route km, Tokyo to Hakata, in tenths.
    static let operatingKmTenths = 11_749
    static let actualKmTenths = 10_691

    /// The 35 stations from Tokyo to Hakata.
    static let stations: [ShinkansenCorridorStation] = [
        ShinkansenCorridorStation(
            "tokyo", ja: "東京", kana: "とうきょう", zh: "東京", en: "Tokyo", region: .jpTokyo,
            tokaido: .init("TK01", operatingKmTenths: 0, actualKmTenths: 0),
            sanyo: nil,
            km: .verified, layout: .init(faces: 3, platformTracks: 6, passTracks: 0, trackNumbers: "14–19"),
            layoutClass: .bespoke, layoutCertainty: .verified, building: .plateau
        ),
        ShinkansenCorridorStation(
            "shinagawa", ja: "品川", kana: "しながわ", zh: "品川", en: "Shinagawa", region: .jpTokyo,
            tokaido: .init("TK02", operatingKmTenths: 68, actualKmTenths: 68),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: "21–24"),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .verified, building: .plateau
        ),
        ShinkansenCorridorStation(
            "shin-yokohama", ja: "新横浜", kana: "しんよこはま", zh: "新橫濱", en: "Shin-Yokohama", region: .jpTokyo,
            tokaido: .init("TK03", operatingKmTenths: 288, actualKmTenths: 255),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: nil),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .pendingVerification, building: .plateau
        ),
        ShinkansenCorridorStation(
            "odawara", ja: "小田原", kana: "おだわら", zh: "小田原", en: "Odawara", region: .jpTokyo,
            tokaido: .init("TK04", operatingKmTenths: 839, actualKmTenths: 767),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "atami", ja: "熱海", kana: "あたみ", zh: "熱海", en: "Atami", region: .jpTokyo,
            tokaido: .init("TK05", operatingKmTenths: 1046, actualKmTenths: 954),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 0, trackNumbers: nil),
            layoutClass: .twoSideNoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "mishima", ja: "三島", kana: "みしま", zh: "三島", en: "Mishima", region: .jpNagoya,
            tokaido: .init("TK06", operatingKmTenths: 1207, actualKmTenths: 1113),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 1, trackNumbers: nil),
            layoutClass: .twoSideOnePass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "shin-fuji", ja: "新富士", kana: "しんふじ", zh: "新富士", en: "Shin-Fuji", region: .jpNagoya,
            tokaido: .init("TK07", operatingKmTenths: 1462, actualKmTenths: 1350),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "shizuoka", ja: "静岡", kana: "しずおか", zh: "靜岡", en: "Shizuoka", region: .jpNagoya,
            tokaido: .init("TK08", operatingKmTenths: 1802, actualKmTenths: 1674),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "kakegawa", ja: "掛川", kana: "かけがわ", zh: "掛川", en: "Kakegawa", region: .jpNagoya,
            tokaido: .init("TK09", operatingKmTenths: 2293, actualKmTenths: 2113),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "hamamatsu", ja: "浜松", kana: "はままつ", zh: "濱松", en: "Hamamatsu", region: .jpNagoya,
            tokaido: .init("TK10", operatingKmTenths: 2571, actualKmTenths: 2389),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .verified, building: .plateau
        ),
        ShinkansenCorridorStation(
            "toyohashi", ja: "豊橋", kana: "とよはし", zh: "豐橋", en: "Toyohashi", region: .jpNagoya,
            tokaido: .init("TK11", operatingKmTenths: 2936, actualKmTenths: 2742),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 1, trackNumbers: nil),
            layoutClass: .twoSideOnePass, layoutCertainty: .verified, building: .plateau
        ),
        ShinkansenCorridorStation(
            "mikawa-anjo", ja: "三河安城", kana: "みかわあんじょう", zh: "三河安城", en: "Mikawa-Anjo", region: .jpNagoya,
            tokaido: .init("TK12", operatingKmTenths: 3363, actualKmTenths: 3128),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "nagoya", ja: "名古屋", kana: "なごや", zh: "名古屋", en: "Nagoya", region: .jpNagoya,
            tokaido: .init("TK13", operatingKmTenths: 3660, actualKmTenths: 3420),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: "14–17"),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .verified, building: .plateau
        ),
        ShinkansenCorridorStation(
            "gifu-hashima", ja: "岐阜羽島", kana: "ぎふはしま", zh: "岐阜羽島", en: "Gifu-Hashima", region: .jpNagoya,
            tokaido: .init("TK14", operatingKmTenths: 3963, actualKmTenths: 3671),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "maibara", ja: "米原", kana: "まいばら", zh: "米原", en: "Maibara", region: .jpKansai,
            tokaido: .init("TK15", operatingKmTenths: 4459, actualKmTenths: 4082),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: nil),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "kyoto", ja: "京都", kana: "きょうと", zh: "京都", en: "Kyoto", region: .jpKansai,
            tokaido: .init("TK16", operatingKmTenths: 5136, actualKmTenths: 4763),
            sanyo: nil,
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: nil),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-osaka", ja: "新大阪", kana: "しんおおさか", zh: "新大阪", en: "Shin-Osaka", region: .jpKansai,
            tokaido: .init("TK17", operatingKmTenths: 5526, actualKmTenths: 5154),
            sanyo: .init("SY19", operatingKmTenths: 0, actualKmTenths: 0),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-kobe", ja: "新神戸", kana: "しんこうべ", zh: "新神戶", en: "Shin-Kobe", region: .jpKansai,
            tokaido: nil,
            sanyo: .init("SY18", operatingKmTenths: 369, actualKmTenths: 326),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 0, trackNumbers: nil),
            layoutClass: .twoSideNoPass, layoutCertainty: .verified, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "nishi-akashi", ja: "西明石", kana: "にしあかし", zh: "西明石", en: "Nishi-Akashi", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY17", operatingKmTenths: 597, actualKmTenths: 548),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "himeji", ja: "姫路", kana: "ひめじ", zh: "姬路", en: "Himeji", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY16", operatingKmTenths: 917, actualKmTenths: 859),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "aioi", ja: "相生", kana: "あいおい", zh: "相生", en: "Aioi", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY15", operatingKmTenths: 1124, actualKmTenths: 1059),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "okayama", ja: "岡山", kana: "おかやま", zh: "岡山", en: "Okayama", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY14", operatingKmTenths: 1803, actualKmTenths: 1609),
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: "21–24"),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .verified, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-kurashiki", ja: "新倉敷", kana: "しんくらしき", zh: "新倉敷", en: "Shin-Kurashiki", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY13", operatingKmTenths: 2055, actualKmTenths: 1867),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "fukuyama", ja: "福山", kana: "ふくやま", zh: "福山", en: "Fukuyama", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY12", operatingKmTenths: 2386, actualKmTenths: 2177),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-onomichi", ja: "新尾道", kana: "しんおのみち", zh: "新尾道", en: "Shin-Onomichi", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY11", operatingKmTenths: 2587, actualKmTenths: 2351),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "mihara", ja: "三原", kana: "みはら", zh: "三原", en: "Mihara", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY10", operatingKmTenths: 2702, actualKmTenths: 2456),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "higashi-hiroshima", ja: "東広島", kana: "ひがしひろしま", zh: "東廣島", en: "Higashi-Hiroshima", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY09", operatingKmTenths: 3098, actualKmTenths: 2765),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "hiroshima", ja: "広島", kana: "ひろしま", zh: "廣島", en: "Hiroshima", region: .jpSanyo,
            tokaido: nil,
            sanyo: .init("SY08", operatingKmTenths: 3416, actualKmTenths: 3058),
            km: .verified, layout: .init(faces: 2, platformTracks: 4, passTracks: 0, trackNumbers: "11–14"),
            layoutClass: .twoIslandFourTrack, layoutCertainty: .verified, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-iwakuni", ja: "新岩国", kana: "しんいわくに", zh: "新岩國", en: "Shin-Iwakuni", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY07", operatingKmTenths: 3830, actualKmTenths: 3500),
            km: .verified, layout: .init(faces: 2, platformTracks: 2, passTracks: 2, trackNumbers: nil),
            layoutClass: .twoSideTwoPass, layoutCertainty: .pendingVerification, building: .sharedTemplate
        ),
        ShinkansenCorridorStation(
            "tokuyama", ja: "徳山", kana: "とくやま", zh: "德山", en: "Tokuyama", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY06", operatingKmTenths: 4301, actualKmTenths: 3881),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-yamaguchi", ja: "新山口", kana: "しんやまぐち", zh: "新山口", en: "Shin-Yamaguchi", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY05", operatingKmTenths: 4744, actualKmTenths: 4292),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "asa", ja: "厚狭", kana: "あさ", zh: "厚狹", en: "Asa", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY04", operatingKmTenths: 5095, actualKmTenths: 4533),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "shin-shimonoseki", ja: "新下関", kana: "しんしものせき", zh: "新下關", en: "Shin-Shimonoseki", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY03", operatingKmTenths: 5361, actualKmTenths: 4771),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "kokura", ja: "小倉", kana: "こくら", zh: "小倉", en: "Kokura", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY02", operatingKmTenths: 5551, actualKmTenths: 4978),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
        ShinkansenCorridorStation(
            "hakata", ja: "博多", kana: "はかた", zh: "博多", en: "Hakata", region: .fukuoka,
            tokaido: nil,
            sanyo: .init("SY01", operatingKmTenths: 6223, actualKmTenths: 5537),
            km: .verified, layout: nil,
            layoutClass: nil, layoutCertainty: .pendingVerification, building: .ownModel
        ),
    ]

    /// Station `id`, `nil` when the corridor has none.
    static func station(id: String, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> ShinkansenCorridorStation? {
        stations.first { $0.id == id }
    }

    /// Where station `id` is along the corridor, from Tokyo.
    static func index(of id: String, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> Int? {
        stations.firstIndex { $0.id == id }
    }

    /// The stations of `line`, in their order from Tokyo.
    static func stations(on line: ShinkansenCorridorLine, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> [ShinkansenCorridorStation] {
        stations.filter { $0.stop(on: line) != nil }
    }

    /// The stations in `region`, in their order from Tokyo.
    static func stations(in region: RegionID, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> [ShinkansenCorridorStation] {
        stations.filter { $0.region == region }
    }

    /// The shared-template stations.
    static var templateStations: [ShinkansenCorridorStation] { stations.filter { $0.building == .sharedTemplate } }

    /// The stations from `start` to `end` inclusive, in the order a train
    /// between them calls; `[]` when either is not a corridor station.
    static func span(from start: String, to end: String, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> [ShinkansenCorridorStation] {
        guard let a = index(of: start, in: stations), let b = index(of: end, in: stations) else { return [] }
        return a <= b ? Array(stations[a...b]) : Array(stations[b...a].reversed())
    }

    /// The portals a train from `start` to `end` runs through, in order.
    static func portalsCrossed(
        from start: String, to end: String, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations,
        portals: [ShinkansenCorridorPortal] = ShinkansenCorridorPortal.corridor
    ) -> [ShinkansenCorridorPortal] {
        let calls = span(from: start, to: end, in: stations)
        return zip(calls, calls.dropFirst()).compactMap { first, second in
            portals.first {
                ($0.eastStation == first.id && $0.westStation == second.id) || ($0.eastStation == second.id && $0.westStation == first.id)
            }
        }
    }

    /// The regions a train from `start` to `end` is in, in order, each once.
    static func regionsCrossed(from start: String, to end: String, in stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations) -> [RegionID] {
        var regions: [RegionID] = []
        for station in span(from: start, to: end, in: stations) where regions.last != station.region {
            regions.append(station.region)
        }
        return regions
    }

    /// The rule of `type`.
    static func rule(_ type: ShinkansenServiceType, in rules: [ShinkansenServiceRule] = ShinkansenServiceRule.corridor) -> ShinkansenServiceRule? {
        rules.first { $0.type == type }
    }

    /// The types some of whose trains stop at station `id`.
    static func services(callingAt id: String, in rules: [ShinkansenServiceRule] = ShinkansenServiceRule.corridor) -> [ShinkansenServiceType] {
        rules.filter { $0.stops.contains(id) }.map(\.type)
    }

    /// Whether one train of `type` can carry a passenger from `start` to
    /// `end` without a change: both are stops of its, and where it is
    /// not a through type, on the same one of its segments.
    static func runsThrough(
        _ type: ShinkansenServiceType, from start: String, to end: String,
        rules: [ShinkansenServiceRule] = ShinkansenServiceRule.corridor
    ) -> Bool {
        guard start != end, let found = rule(type, in: rules), found.stops.contains(start), found.stops.contains(end) else { return false }
        if found.isThrough { return true }
        return found.segments.contains { segment in
            let calls = Set(span(from: segment.from, to: segment.to).map(\.id))
            return calls.contains(start) && calls.contains(end)
        }
    }
}

// MARK: - Checker

/// What the checker finds wrong.
enum ShinkansenCorridorProblem: Hashable, Sendable {
    case countMismatch(String)
    case duplicateID(String)
    case duplicateCode(String)
    case emptyField(String)
    case notHiragana(String)
    case codeOutOfOrder(String)
    case kmNotIncreasing(String)
    case lineTotal(String)
    case regionOrder(String)
    case sharedStation(String)
    /// Two neighbouring stations in two regions with no portal between.
    case portalMissing(String)
    /// A portal not between the stations, regions or line it names.
    case portalBroken(String)
    /// A portal that is not ``BorderPortalCatalog``'s, or not as it is.
    case portalCatalogMismatch(String)
    case layoutBroken(String)
    case templateBroken(String)
    case serviceBroken(String)
    case formationBroken(String)
    case plateauBroken(String)
    case pendingMissing(String)
    case pendingSettled(String)
}

struct ShinkansenCorridorChecker: Sendable {
    var stations: [ShinkansenCorridorStation] = ShinkansenCorridorSpec.stations
    var portals: [ShinkansenCorridorPortal] = ShinkansenCorridorPortal.corridor
    var rules: [ShinkansenServiceRule] = ShinkansenServiceRule.corridor
    var plateau: [ShinkansenCorridorPlateauStation] = ShinkansenCorridorPlateauStation.corridor
    var pending: [ShinkansenCorridorPending] = ShinkansenCorridorPending.corridor
    /// GameCore's portals.
    var catalog: [BorderPortalSpec] = BorderPortalCatalog.all

    /// Everything wrong with the tables, each problem once.
    func problems() -> [ShinkansenCorridorProblem] {
        var found = stationProblems()
        found += orderProblems()
        found += portalProblems()
        found += layoutProblems()
        found += serviceProblems()
        found += plateauProblems()
        found += pendingProblems()
        var unique: [ShinkansenCorridorProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    static func isHiragana(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC }
    }

    private func stationProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        if stations.count != ShinkansenCorridorSpec.expectedStations { found.append(.countMismatch("stations \(stations.count)")) }
        var ids: Set<String> = []
        var codes: Set<String> = []
        for station in stations {
            if !ids.insert(station.id).inserted { found.append(.duplicateID(station.id)) }
            for field in [station.id, station.jaName, station.kana, station.zhName, station.enName] where field.allSatisfy(\.isWhitespace) {
                found.append(.emptyField(station.id))
            }
            if !Self.isHiragana(station.kana) { found.append(.notHiragana(station.id)) }
            if station.lines.isEmpty { found.append(.sharedStation("\(station.id) on no line")) }
            for line in station.lines {
                guard let code = station.stop(on: line)?.code else { continue }
                if !codes.insert(code).inserted { found.append(.duplicateCode(code)) }
            }
        }
        let shared = stations.filter { $0.lines.count > 1 }.map(\.id)
        if shared != [ShinkansenCorridorSpec.sharedStationID] { found.append(.sharedStation(shared.joined(separator: ","))) }
        return found
    }

    /// Codes in order, km growing on each line and along the corridor,
    /// each line's km ending at its total, and the regions in order.
    private func orderProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        for line in ShinkansenCorridorLine.allCases {
            let members = ShinkansenCorridorSpec.stations(on: line, in: stations)
            if members.count != line.stationCount { found.append(.countMismatch("\(line.rawValue) \(members.count)")) }
            for (position, station) in members.enumerated() {
                // Tokaido counts from Tokyo, Sanyo from Hakata.
                let number = line == .tokaido ? position + 1 : members.count - position
                let expected = line.codePrefix + (number < 10 ? "0\(number)" : "\(number)")
                if station.stop(on: line)?.code != expected { found.append(.codeOutOfOrder(station.id)) }
            }
            let stops = members.compactMap { $0.stop(on: line) }
            for (previous, next) in zip(stops, stops.dropFirst())
            where next.operatingKmTenths <= previous.operatingKmTenths || next.actualKmTenths <= previous.actualKmTenths {
                found.append(.kmNotIncreasing("\(line.rawValue) \(next.code)"))
            }
            if stops.first?.operatingKmTenths != 0 || stops.first?.actualKmTenths != 0
                || stops.last?.operatingKmTenths != line.operatingKmTenths || stops.last?.actualKmTenths != line.actualKmTenths {
                found.append(.lineTotal(line.rawValue))
            }
        }
        let operating = stations.map(\.corridorOperatingKmTenths)
        let actual = stations.map(\.corridorActualKmTenths)
        for index in stations.indices.dropFirst() {
            if let a = operating[index - 1], let b = operating[index], let c = actual[index - 1], let d = actual[index], b > a, d > c { continue }
            found.append(.kmNotIncreasing(stations[index].id))
        }
        if stations.last?.corridorOperatingKmTenths != ShinkansenCorridorSpec.operatingKmTenths
            || stations.last?.corridorActualKmTenths != ShinkansenCorridorSpec.actualKmTenths {
            found.append(.lineTotal("corridor"))
        }
        var runs: [RegionID] = []
        for station in stations where runs.last != station.region { runs.append(station.region) }
        if runs != ShinkansenCorridorSpec.regions { found.append(.regionOrder(runs.map(\.rawValue).joined(separator: ","))) }
        return found
    }

    /// Each region boundary has its portal; each portal joins two
    /// neighbouring stations of its line, its GameCore regions are theirs
    /// (west side first), and its speeds are GameCore's and the line's.
    private func portalProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        let corridorCatalog = catalog.filter { portal in
            portal.systemIDs.contains { id in ShinkansenCorridorLine.allCases.contains { $0.rawValue == id } }
        }
        if Set(corridorCatalog.map(\.id)) != Set(portals.map(\.id)) || portals.count != corridorCatalog.count {
            found.append(.portalCatalogMismatch(portals.map(\.id).sorted().joined(separator: ",")))
        }
        for (east, west) in zip(stations, stations.dropFirst()) where east.region != west.region {
            if !portals.contains(where: { $0.eastStation == east.id && $0.westStation == west.id }) {
                found.append(.portalMissing("\(east.id)|\(west.id)"))
            }
        }
        for portal in portals {
            guard let eastIndex = ShinkansenCorridorSpec.index(of: portal.eastStation, in: stations),
                  let westIndex = ShinkansenCorridorSpec.index(of: portal.westStation, in: stations)
            else {
                found.append(.portalBroken(portal.id))
                continue
            }
            let east = stations[eastIndex]
            let west = stations[westIndex]
            if westIndex != eastIndex + 1 || east.region == west.region { found.append(.portalBroken(portal.id)) }
            if east.stop(on: portal.line) == nil || west.stop(on: portal.line) == nil { found.append(.portalBroken(portal.id)) }
            for direction in ShinkansenCorridorDirection.allCases where !(1...portal.line.maxSpeedKmh).contains(portal.speedLimitKmh(direction)) {
                found.append(.portalBroken(portal.id))
            }
            guard let spec = portal.catalogEntry(in: catalog) else {
                found.append(.portalCatalogMismatch(portal.id))
                continue
            }
            if spec.fromRegion != west.region || spec.toRegion != east.region { found.append(.portalCatalogMismatch(portal.id)) }
            if !spec.systemIDs.contains(portal.line.rawValue) { found.append(.portalCatalogMismatch(portal.id)) }
            if portal.eastboundSpeedLimitKmh != spec.handoverSpeedLimitKmh || portal.westboundSpeedLimitKmh != spec.handoverSpeedLimitKmh {
                found.append(.portalCatalogMismatch(portal.id))
            }
            if (spec.tunnelSectionID == nil) != (portal.tunnelJa == nil) { found.append(.portalCatalogMismatch(portal.id)) }
        }
        return found
    }

    /// A class needs a layout of its shape; a verified layout needs a
    /// class; a shared template uses one of the four template classes.
    private func layoutProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        for station in stations {
            switch (station.layout, station.layoutClass) {
            case (nil, nil):
                if station.layoutCertainty == .verified { found.append(.layoutBroken(station.id)) }
            case let (layout?, layoutClass?):
                if layout.faces < 1 || layout.platformTracks < 1 || layout.passTracks < 0 { found.append(.layoutBroken(station.id)) }
                if let shape = layoutClass.shape, !layout.hasShape(of: shape) { found.append(.layoutBroken(station.id)) }
            default:
                found.append(.layoutBroken(station.id))
            }
            if station.building == .sharedTemplate, station.layoutClass?.isTemplate != true { found.append(.templateBroken(station.id)) }
        }
        return found
    }

    /// The five types in order; stops on the corridor within the range,
    /// none twice, the range's start always a stop and its end at least
    /// sometimes; segments joined end to end along their lines; only
    /// sixteen cars on the Tokaido; a through train keeps its formation;
    /// Kodama calls everywhere; Kyushu's trains stay off the Tokaido.
    private func serviceProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        if rules.map(\.type) != ShinkansenServiceType.allCases {
            found.append(.countMismatch("services \(rules.map(\.type.rawValue).joined(separator: ","))"))
        }
        for rule in rules {
            let name = rule.type.rawValue
            guard let start = ShinkansenCorridorSpec.index(of: rule.rangeStart, in: stations),
                  let end = ShinkansenCorridorSpec.index(of: rule.rangeEnd, in: stations), start < end
            else {
                found.append(.serviceBroken("\(name) range"))
                continue
            }
            let reach = stations[start...end].map(\.id)
            for stop in rule.requiredStops + rule.optionalStops where !reach.contains(stop) {
                found.append(.serviceBroken("\(name) \(stop)"))
            }
            if !Set(rule.requiredStops).isDisjoint(with: rule.optionalStops)
                || Set(rule.requiredStops).count != rule.requiredStops.count || Set(rule.optionalStops).count != rule.optionalStops.count {
                found.append(.serviceBroken("\(name) stops twice"))
            }
            if !rule.requiredStops.contains(rule.rangeStart) || !rule.stops.contains(rule.rangeEnd) {
                found.append(.serviceBroken("\(name) ends"))
            }
            let order = rule.requiredStops.compactMap { ShinkansenCorridorSpec.index(of: $0, in: stations) }
            if order != order.sorted() { found.append(.serviceBroken("\(name) order")) }
            var cursor = rule.rangeStart
            for segment in rule.segments {
                if segment.from != cursor { found.append(.serviceBroken("\(name) segments")) }
                for id in [segment.from, segment.to] where ShinkansenCorridorSpec.station(id: id, in: stations)?.stop(on: segment.line) == nil {
                    found.append(.serviceBroken("\(name) \(segment.line.rawValue) \(id)"))
                }
                cursor = segment.to
                if segment.formations.isEmpty { found.append(.formationBroken("\(name) \(segment.line.rawValue)")) }
                for formation in segment.formations {
                    if !ShinkansenFormation.knownModelKeys.contains(formation.modelKey) || !(1...16).contains(formation.cars) {
                        found.append(.formationBroken("\(name) \(formation.modelKey)"))
                    }
                    if segment.line == .tokaido, formation.cars != 16 { found.append(.formationBroken("\(name) tokaido \(formation.cars)")) }
                }
            }
            if cursor != rule.rangeEnd { found.append(.serviceBroken("\(name) segments")) }
            if rule.isThrough {
                if rule.segments.count < 2 { found.append(.serviceBroken("\(name) through")) }
                if Set(rule.segments.compactMap(\.formations.first)).count > 1 { found.append(.formationBroken("\(name) through")) }
            }
            if rule.type == .kodama, rule.requiredStops != reach { found.append(.serviceBroken("\(name) all stops")) }
            if let onto = rule.continuesOnto {
                if rule.rangeEnd != "hakata" || rule.segments.contains(where: { $0.line == .tokaido }) {
                    found.append(.serviceBroken("\(name) kyushu"))
                }
                if onto.system != "kyushushinkansen" || !onto.realLineID.hasPrefix("kyushushinkansen:") {
                    found.append(.serviceBroken("\(name) kyushu"))
                }
            }
        }
        return found
    }

    /// The PLATEAU list is the plateau-built stations; each registration
    /// is a place, each rail height elevated above 4 m or ground within
    /// 1.5 m, and its track numbers the station's.
    private func plateauProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        let built = stations.filter { $0.building == .plateau }.map(\.id)
        if Set(built) != Set(plateau.map(\.id)) || built.count != plateau.count {
            found.append(.plateauBroken(plateau.map(\.id).joined(separator: ",")))
        }
        for entry in plateau {
            guard let station = ShinkansenCorridorSpec.station(id: entry.id, in: stations), entry.anchor != nil else {
                found.append(.plateauBroken(entry.id))
                continue
            }
            if entry.isElevated ? entry.railHeightCm <= 400 : !(0...150).contains(entry.railHeightCm) {
                found.append(.plateauBroken(entry.id))
            }
            if let tracks = entry.trackNumbers, station.layout?.trackNumbers != tracks { found.append(.plateauBroken(entry.id)) }
        }
        return found
    }

    /// Every unverified value is listed, and a listed station value is
    /// one still unverified.
    private func pendingProblems() -> [ShinkansenCorridorProblem] {
        var found: [ShinkansenCorridorProblem] = []
        let derived = ShinkansenCorridorPending.derived(from: stations)
        for item in derived where !pending.contains(item) { found.append(.pendingMissing("\(item.scope)|\(item.field)")) }
        let ids = Set(stations.map(\.id))
        for item in pending where ids.contains(item.scope) && !derived.contains(item) {
            found.append(.pendingSettled("\(item.scope)|\(item.field)"))
        }
        for portal in portals where portal.tunnelJa == nil && !pending.contains(ShinkansenCorridorPending(portal.id, "tunnelSectionID")) {
            found.append(.pendingMissing("\(portal.id)|tunnelSectionID"))
        }
        return found
    }
}
