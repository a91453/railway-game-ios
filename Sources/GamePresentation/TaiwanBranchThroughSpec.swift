import GameCore

// Decision 1386 (TAIWAN-BRANCH-THROUGH-LONG-CONSIST-SWIFT): decision 1372's
// data contract for the Taiwan Railway's branch through services and long
// consists, `tools/taiwan-map/taiwan_branch_through_spec.json`, written as
// Swift values, with the platform and wire checks the contract describes.
// Nothing in the game reads it yet (the contract is `testDataOnly`): buying,
// sending trains, saves and golden scenarios are as they were. Its station
// list and platform lengths are decision 1402's (28 stations, real lengths).
//
// The Jiji and Shalun lines are on sale (``RealBranchLine/names``) but not in
// decision 1372's contract; their rows come from the bundled sale data,
// `tra_branch_runs.json`, and say so (``TaiwanBranchThroughSpec/Source``).

/// Decision 1386: the Taiwan branch through services and long consists of
/// decision 1372's contract.
public enum TaiwanBranchThroughSpec {
    /// The decision that wrote the data contract this mirrors.
    public static let contractDecision = 1372
    /// The contract's task name.
    public static let contractTask = "TAIWAN-BRANCH-THROUGH-AND-LONG-CONSIST-PREP"
    /// Whether the contract is test data only (the game does not load it).
    public static let testDataOnly = true

    /// Where a row comes from.
    public enum Source: Hashable, Sendable {
        /// Decision 1372's `taiwan_branch_through_spec.json`.
        case contract
        /// The bundled sale data, `tra_branch_runs.json`, with
        /// ``RealBranchLine/doubleTrack`` (decision 1386's additions).
        case bundledSaleData
    }

    /// How a train draws its power.
    public enum Traction: Hashable, Sendable {
        /// From the overhead wire: an electric multiple unit or locomotive.
        case electric
        /// From its own engine: a diesel railcar.
        case diesel
    }

    /// A branch line on sale: its stops in order and each one's platform
    /// tracks.
    public struct BranchLine: Hashable, Sendable {
        public let network: String
        public let stops: [String]
        public let platformTracks: [Int]
        /// Passenger runs a week, `nil` where decision 1372 did not count
        /// them (the Jiji and Shalun lines).
        public let weeklyPassengerRuns: Int?
        public let source: Source
    }

    /// A stretch of line a through service runs over.
    public struct Segment: Hashable, Sendable {
        public let id: String
        /// Main-line tracks between stations: 1 or 2.
        public let tracks: Int
        public let electrified: Bool
        /// Its stops, where the contract lists them for the stretch itself.
        public let stops: [String]?
        public let platformTracks: [Int]?
        /// The stations a single-track stretch's tests are cut at.
        public let blockLimits: [String]?
        public let source: Source
    }

    /// A through service over several segments.
    public struct Route: Hashable, Sendable {
        public let id: String
        public let from: String
        public let to: String
        /// The segments it runs over, in order (``segments`` keys).
        public let legs: [String]
        /// The station between each two legs.
        public let junctions: [String]
        /// The stock the contract tests it with, not a real timetable's.
        public let stock: String
        public let weeklyMatchedRuns: Int?
        /// The shortest and longest wait between its two sold parts.
        public let gapSeconds: [Int]?
        public let source: Source
    }

    /// Where two sold lines meet and riders change, with no train through.
    public struct Transfer: Hashable, Sendable {
        public let station: String
        public let between: [String]
        public let directRun: Bool
    }

    /// A consist's cars, their real pitch and how they are powered.
    public struct Consist: Hashable, Sendable {
        public let code: String
        public let cars: Int
        /// Its real centre-to-centre pitch, in world units.
        public let pitch: Int64
        public let traction: Traction
        public let source: Source

        /// From its first car's centre to its last car's.
        public var centreSpan: Int64 { Int64(cars - 1) * pitch }
        /// Twice how far its body reaches past the end cars' centres at
        /// each end: half a pitch, kept whole (649.5 units is 1299 halves).
        public var overhangEachEndHalves: Int64 { pitch }
        /// End to end, with real car lengths.
        public var realLength: Int64 { Int64(cars) * pitch }
        /// End to end, at the standard 16 m car.
        public var standardLength: Int64 { Int64(cars) * Train.carLength }
        /// The platform the acquisition formula lays for as many cars: a car
        /// more at 16 m (``RealBranchLine/platformLength(cars:of:real:)``).
        public var acquisitionPlatform: Int64 { Int64(cars + 1) * Train.carLength }
        /// How much longer its real length is than that platform.
        public var shortfall: Int64 { max(0, realLength - acquisitionPlatform) }
        /// Its real length in whole metres, rounded up.
        public var minimumMetres: Int64 { TaiwanBranchThroughSpec.wholeMetres(realLength) }
    }

    /// A station on the long-consist corridor (Badu to Fangliao).
    public struct LongConsistStation: Hashable, Sendable {
        public let name: String
        public let code: String
        /// Most passing tracks a direction has, `nil` where none are listed.
        public let passingTracks: Int?
        /// Its longest platform today in whole metres, rounded down
        /// (decision 1402): the shortest official reading, else the
        /// OpenStreetMap one; the Yilan Line's four keep decision 1372's
        /// 285 m test target, not a measurement.
        public let plannedMetres: Int64
        /// Each source's reading in metres (``TaiwanBranchThroughSpec/readingSources``),
        /// empty on the Yilan Line.
        public let readings: [String: Double]
        /// The consists longer than its platform (``consists`` keys).
        public let shortFor: [String]
        /// Monday EMU3000 calls in the bundled timetable.
        public let emu3000Calls: Int
    }

    /// World units in a metre.
    public static let unitsPerMetre: Int64 = 64
    /// The standard car pitch: 16 m.
    public static let standardPitch: Int64 = 1_024
    /// Cars of a branch line's trains and of the eastern trunk's (the Yilan,
    /// North-Link, Taitung and South-Link lines, `RealLineAcquisition`'s
    /// `isEasternTrunkLine`).
    public static let branchCars = 3
    public static let easternTrunkCars = 8
    /// The lines that run ``easternTrunkCars``, in trunk order.
    public static let easternTrunkLines = ["宜蘭線", "北迴線", "臺東線", "南迴線"]
    /// Stations of the Taiwan Railway whose platforms hold more cars than
    /// the line's trains (``RealBranchLine/realPlatformCars``): none.
    public static let traOverrides: [String] = []
    /// Stations a source shows long enough whose adopted length still cannot
    /// take an EMU3000 (decision 1402): the two plans disagree at Kangle,
    /// the official reading is the shorter at Jinlun and Longxi.
    public static let conservative = ["康樂", "金崙", "瀧溪"]
    /// The sources a station's ``LongConsistStation/readings`` are keyed by.
    public static let readingSources = ["hualienTaitung2021", "southLink2013", "osm"]

    /// `units` in whole metres, rounded up.
    public static func wholeMetres(_ units: Int64) -> Int64 {
        (units + unitsPerMetre - 1) / unitsPerMetre
    }

    // MARK: Contract rows

    public static let soldBranches: [String: BranchLine] = [
        "PINGXI": BranchLine(network: "PINGXI", stops: ["三貂嶺", "大華", "十分", "望古", "嶺腳", "平溪", "菁桐"],
                             platformTracks: [3, 1, 2, 1, 1, 1, 1], weeklyPassengerRuns: 231, source: .contract),
        "SHENAO": BranchLine(network: "SHENAO", stops: ["瑞芳", "海科館", "八斗子"],
                             platformTracks: [1, 1, 1], weeklyPassengerRuns: 120, source: .contract),
        "NEIWAN": BranchLine(network: "NEIWAN", stops: ["竹中", "上員", "榮華", "竹東", "橫山", "九讚頭", "合興", "富貴", "內灣"],
                             platformTracks: [2, 1, 1, 2, 1, 2, 1, 1, 1], weeklyPassengerRuns: 258, source: .contract),
        "LIUJIA": BranchLine(network: "LIUJIA", stops: ["竹中", "六家"],
                             platformTracks: [2, 1], weeklyPassengerRuns: 574, source: .contract),
        "JIJI": BranchLine(network: "JIJI", stops: ["二水", "源泉", "濁水", "龍泉", "集集", "水里", "車埕"],
                           platformTracks: [2, 1, 2, 1, 1, 1, 1], weeklyPassengerRuns: nil, source: .bundledSaleData),
        "SHALUN": BranchLine(network: "SHALUN", stops: ["中洲", "長榮大學", "沙崙"],
                             platformTracks: [3, 2, 3], weeklyPassengerRuns: nil, source: .bundledSaleData),
    ]

    public static let segments: [String: Segment] = [
        "PINGXI": Segment(id: "PINGXI", tracks: 1, electrified: false, stops: nil, platformTracks: nil,
                          blockLimits: ["三貂嶺", "十分", "菁桐"], source: .contract),
        "宜蘭線": Segment(id: "宜蘭線", tracks: 2, electrified: true, stops: ["三貂嶺", "猴硐", "瑞芳"],
                       platformTracks: [2, 4, 4], blockLimits: nil, source: .contract),
        "SHENAO": Segment(id: "SHENAO", tracks: 1, electrified: false, stops: nil, platformTracks: nil,
                          blockLimits: ["瑞芳", "八斗子"], source: .contract),
        "hsinchu": Segment(id: "hsinchu", tracks: 2, electrified: true, stops: ["新竹", "北新竹", "千甲", "新莊", "竹中"],
                           platformTracks: nil, blockLimits: nil, source: .contract),
        "NEIWAN": Segment(id: "NEIWAN", tracks: 1, electrified: false, stops: nil, platformTracks: nil,
                          blockLimits: ["竹中", "竹東", "九讚頭", "內灣"], source: .contract),
        "LIUJIA": Segment(id: "LIUJIA", tracks: 2, electrified: true, stops: nil, platformTracks: nil,
                          blockLimits: nil, source: .contract),
        // Decision 1386: the trunk at Ershui, where the Jiji Line leaves it.
        "ershui": Segment(id: "ershui", tracks: 2, electrified: true, stops: ["二水"],
                          platformTracks: nil, blockLimits: nil, source: .bundledSaleData),
        // Cut at its stops with two platform tracks, as decision 1372 cuts
        // the Pingxi and Neiwan lines.
        "JIJI": Segment(id: "JIJI", tracks: 1, electrified: false, stops: nil, platformTracks: nil,
                        blockLimits: ["二水", "濁水", "車埕"], source: .bundledSaleData),
        // Tainan to Zhongzhou on the trunk, in `tra.json`'s order.
        "tainan": Segment(id: "tainan", tracks: 2, electrified: true, stops: ["臺南", "保安", "仁德", "中洲"],
                          platformTracks: nil, blockLimits: nil, source: .bundledSaleData),
        "SHALUN": Segment(id: "SHALUN", tracks: 2, electrified: true, stops: nil, platformTracks: nil,
                          blockLimits: nil, source: .bundledSaleData),
    ]

    public static let routes: [String: Route] = [
        "pingxiShenao": Route(id: "pingxiShenao", from: "菁桐", to: "八斗子", legs: ["PINGXI", "宜蘭線", "SHENAO"],
                              junctions: ["三貂嶺", "瑞芳"], stock: "DR1000", weeklyMatchedRuns: 120,
                              gapSeconds: [630, 990], source: .contract),
        "hsinchuNeiwan": Route(id: "hsinchuNeiwan", from: "新竹", to: "內灣", legs: ["hsinchu", "NEIWAN"],
                               junctions: ["竹中"], stock: "DR1000", weeklyMatchedRuns: nil, gapSeconds: nil,
                               source: .contract),
        "hsinchuLiujia": Route(id: "hsinchuLiujia", from: "新竹", to: "六家", legs: ["hsinchu", "LIUJIA"],
                               junctions: ["竹中"], stock: "EMU800", weeklyMatchedRuns: nil, gapSeconds: nil,
                               source: .contract),
        "ershuiCheting": Route(id: "ershuiCheting", from: "二水", to: "車埕", legs: ["ershui", "JIJI"],
                               junctions: ["二水"], stock: "DR1000", weeklyMatchedRuns: nil, gapSeconds: nil,
                               source: .bundledSaleData),
        "tainanShalun": Route(id: "tainanShalun", from: "臺南", to: "沙崙", legs: ["tainan", "SHALUN"],
                              junctions: ["中洲"], stock: "EMU800", weeklyMatchedRuns: nil, gapSeconds: nil,
                              source: .bundledSaleData),
    ]

    public static let transfer = Transfer(station: "竹中", between: ["NEIWAN", "LIUJIA"], directRun: false)

    /// The contract's two long consists, both 20.3 m a car:
    /// `(203 × 64 + 5) ÷ 10` = 1,299 units.
    public static let consists: [String: Consist] = [
        "EMU3000": Consist(code: "EMU3000", cars: 12, pitch: 1_299, traction: .electric, source: .contract),
        "PUSHPULL": Consist(code: "PUSHPULL", cars: 14, pitch: 1_299, traction: .electric, source: .contract),
    ]

    /// The branch lines' three DR1000 cars, 20 m each (``Train/carPitch``).
    public static let branchConsist = Consist(code: "DR1000", cars: 3, pitch: 1_280, traction: .diesel,
                                              source: .bundledSaleData)

    /// The stock the routes are tested with and how each is powered.
    public static let traction: [String: Traction] = [
        "EMU3000": .electric, "PUSHPULL": .electric, "EMU800": .electric, "DR1000": .diesel,
    ]

    /// Decision 1402's 28 stations: the Yilan Line's four at decision 1372's
    /// 285 m test target, then every station south of Suaoxin where a
    /// Monday EMU3000 calls, each at its longest platform today.
    public static let longConsistStations: [LongConsistStation] = [
        LongConsistStation(name: "八堵", code: "0920", passingTracks: 1, plannedMetres: 285,
                           readings: [:], shortFor: [], emu3000Calls: 5),
        LongConsistStation(name: "瑞芳", code: "7360", passingTracks: 3, plannedMetres: 285,
                           readings: [:], shortFor: [], emu3000Calls: 5),
        LongConsistStation(name: "宜蘭", code: "7190", passingTracks: 2, plannedMetres: 285,
                           readings: [:], shortFor: [], emu3000Calls: 25),
        LongConsistStation(name: "羅東", code: "7160", passingTracks: 3, plannedMetres: 285,
                           readings: [:], shortFor: [], emu3000Calls: 24),
        LongConsistStation(name: "蘇澳新", code: "7130", passingTracks: 2, plannedMetres: 301,
                           readings: ["osm": 301.0], shortFor: [], emu3000Calls: 1),
        LongConsistStation(name: "南澳", code: "7090", passingTracks: 4, plannedMetres: 309,
                           readings: ["osm": 309.0], shortFor: [], emu3000Calls: 1),
        LongConsistStation(name: "新城 (太魯閣)", code: "7030", passingTracks: 3, plannedMetres: 315,
                           readings: ["osm": 315.0], shortFor: [], emu3000Calls: 5),
        LongConsistStation(name: "花蓮", code: "7000", passingTracks: 2, plannedMetres: 303,
                           readings: ["hualienTaitung2021": 303.0, "osm": 332.0], shortFor: [], emu3000Calls: 34),
        LongConsistStation(name: "吉安", code: "6250", passingTracks: 2, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0, "osm": 315.0], shortFor: [], emu3000Calls: 18),
        LongConsistStation(name: "志學", code: "6240", passingTracks: 2, plannedMetres: 280,
                           readings: ["hualienTaitung2021": 280.0, "osm": 276.0], shortFor: ["PUSHPULL"], emu3000Calls: 16),
        LongConsistStation(name: "壽豐", code: "6220", passingTracks: 2, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0, "osm": 280.0], shortFor: [], emu3000Calls: 20),
        LongConsistStation(name: "林榮新光", code: "6200", passingTracks: 1, plannedMetres: 260,
                           readings: ["hualienTaitung2021": 260.0, "osm": 253.0], shortFor: ["PUSHPULL"], emu3000Calls: 5),
        LongConsistStation(name: "鳳林", code: "6180", passingTracks: 2, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0], shortFor: [], emu3000Calls: 19),
        LongConsistStation(name: "光復", code: "6160", passingTracks: 2, plannedMetres: 301,
                           readings: ["hualienTaitung2021": 301.5], shortFor: [], emu3000Calls: 19),
        LongConsistStation(name: "瑞穗", code: "6130", passingTracks: 4, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0], shortFor: [], emu3000Calls: 23),
        LongConsistStation(name: "玉里", code: "6110", passingTracks: 2, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0, "osm": 308.0], shortFor: [], emu3000Calls: 27),
        LongConsistStation(name: "富里", code: "6080", passingTracks: 3, plannedMetres: 285,
                           readings: ["hualienTaitung2021": 285.0, "osm": 177.0], shortFor: [], emu3000Calls: 18),
        LongConsistStation(name: "池上", code: "6070", passingTracks: 2, plannedMetres: 310,
                           readings: ["hualienTaitung2021": 310.0], shortFor: [], emu3000Calls: 21),
        LongConsistStation(name: "關山", code: "6050", passingTracks: 4, plannedMetres: 280,
                           readings: ["hualienTaitung2021": 280.0, "osm": 293.0], shortFor: ["PUSHPULL"], emu3000Calls: 22),
        LongConsistStation(name: "鹿野", code: "6020", passingTracks: 2, plannedMetres: 265,
                           readings: ["hualienTaitung2021": 265.0, "osm": 276.0], shortFor: ["PUSHPULL"], emu3000Calls: 14),
        LongConsistStation(name: "臺東", code: "6000", passingTracks: nil, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0, "osm": 315.0], shortFor: [], emu3000Calls: 38),
        LongConsistStation(name: "康樂", code: "5240", passingTracks: 2, plannedMetres: 200,
                           readings: ["hualienTaitung2021": 300.0, "southLink2013": 200.0], shortFor: ["EMU3000", "PUSHPULL"], emu3000Calls: 2),
        LongConsistStation(name: "知本", code: "5230", passingTracks: 2, plannedMetres: 300,
                           readings: ["hualienTaitung2021": 300.0, "southLink2013": 300.0, "osm": 261.0], shortFor: [], emu3000Calls: 23),
        LongConsistStation(name: "太麻里", code: "5220", passingTracks: 2, plannedMetres: 300,
                           readings: ["southLink2013": 300.0, "osm": 313.0], shortFor: [], emu3000Calls: 19),
        LongConsistStation(name: "金崙", code: "5210", passingTracks: 3, plannedMetres: 240,
                           readings: ["southLink2013": 240.0, "osm": 289.0], shortFor: ["EMU3000", "PUSHPULL"], emu3000Calls: 13),
        LongConsistStation(name: "瀧溪", code: "5200", passingTracks: 3, plannedMetres: 200,
                           readings: ["southLink2013": 200.0, "osm": 252.0], shortFor: ["EMU3000", "PUSHPULL"], emu3000Calls: 2),
        LongConsistStation(name: "大武", code: "5190", passingTracks: 3, plannedMetres: 300,
                           readings: ["southLink2013": 300.0, "osm": 312.0], shortFor: [], emu3000Calls: 19),
        LongConsistStation(name: "枋寮", code: "5120", passingTracks: 2, plannedMetres: 300,
                           readings: ["southLink2013": 300.0, "osm": 325.0], shortFor: [], emu3000Calls: 22),
    ]

    /// The platform the acquisition formula lays for a branch line's
    /// three cars (64 m) and for the eastern trunk's eight (144 m).
    public static var branchPlatform: Int64 { Int64(branchCars + 1) * standardPitch }
    public static var easternTrunkPlatform: Int64 { Int64(easternTrunkCars + 1) * standardPitch }
}

// MARK: - Wire check

/// Decision 1386: whether a stock may run a through service, by its
/// traction and each leg's wire.
public struct TaiwanBranchThroughValidator: Sendable {
    public enum Verdict: Hashable, Sendable {
        /// Every leg can take it.
        case compatible
        /// An electric train on legs with no wire: those legs, and the
        /// junctions where the wire ends or starts along the route.
        case rejected(unwiredLegs: [String], wireEnds: [String])
        /// The route, a leg or the stock is not in the contract.
        case unknown(String)
    }

    public init() {}

    /// `stock` on route `routeID`.
    public func check(route routeID: String, stock: String) -> Verdict {
        guard let route = TaiwanBranchThroughSpec.routes[routeID] else { return .unknown(routeID) }
        guard let traction = TaiwanBranchThroughSpec.traction[stock] else { return .unknown(stock) }
        var wired: [Bool] = []
        for leg in route.legs {
            guard let segment = TaiwanBranchThroughSpec.segments[leg] else { return .unknown(leg) }
            wired.append(segment.electrified)
        }
        guard traction == .electric else { return .compatible }
        let unwired = zip(route.legs, wired).filter { !$0.1 }.map(\.0)
        guard !unwired.isEmpty else { return .compatible }
        var ends: [String] = []
        for index in route.junctions.indices where index + 1 < wired.count && wired[index] != wired[index + 1] {
            ends.append(route.junctions[index])
        }
        return .rejected(unwiredLegs: unwired, wireEnds: ends)
    }

    /// The route's own stock on it (``TaiwanBranchThroughSpec/Route/stock``).
    public func checkOwnStock(route routeID: String) -> Verdict {
        guard let route = TaiwanBranchThroughSpec.routes[routeID] else { return .unknown(routeID) }
        return check(route: routeID, stock: route.stock)
    }
}

// MARK: - Platform check

/// Decision 1386: whether a consist stands whole at each platform, by the
/// standard formula or by real car lengths.
public struct TaiwanLongConsistPlatformValidator: Sendable {
    /// What a train's length is measured by.
    public enum Basis: Hashable, Sendable {
        /// Every car 16 m, the game without real car lengths: the
        /// acquisition formula's 208 m and 240 m platforms hold the trains.
        case standardFormula
        /// Each type's real car (decision 227): EMU3000 12 cars 243.5625 m,
        /// push-pull 14 cars 284.15625 m.
        case realCarLength
    }

    /// A station's platform, in world units.
    public struct Platform: Hashable, Sendable {
        public let station: String
        public let length: Int64

        public init(station: String, length: Int64) {
            self.station = station
            self.length = length
        }
    }

    /// A platform too short for the train, and by how much.
    public struct Short: Hashable, Sendable {
        public let station: String
        public let length: Int64
        public let shortfall: Int64
    }

    public struct Verdict: Hashable, Sendable {
        public let consist: String
        public let basis: Basis
        /// The train's length end to end.
        public let required: Int64
        /// The platforms too short, in the order given.
        public let short: [Short]

        /// Whether it stands whole at every platform.
        public var accepted: Bool { short.isEmpty }
        /// The stations it may not call at.
        public var affectedStations: [String] { short.map(\.station) }
        /// The most any platform must be lengthened by.
        public var minimumExtension: Int64 { short.map(\.shortfall).max() ?? 0 }
        /// That in whole metres, rounded up.
        public var minimumExtensionMetres: Int64 { TaiwanBranchThroughSpec.wholeMetres(minimumExtension) }
    }

    public let basis: Basis

    public init(basis: Basis) {
        self.basis = basis
    }

    /// The consist's length on this basis.
    public func required(_ consist: TaiwanBranchThroughSpec.Consist) -> Int64 {
        basis == .realCarLength ? consist.realLength : consist.standardLength
    }

    /// The consist at each of `platforms`; no partial stop is allowed
    /// (unlike the short-platform hint, decision 1372).
    public func check(_ consist: TaiwanBranchThroughSpec.Consist, at platforms: [Platform]) -> Verdict {
        let needed = required(consist)
        let short = platforms.filter { $0.length < needed }
            .map { Short(station: $0.station, length: $0.length, shortfall: needed - $0.length) }
        return Verdict(consist: consist.code, basis: basis, required: needed, short: short)
    }

    /// The consist at every stop of the branch line `network`, its
    /// platforms as the acquisition formula lays them (three cars, 64 m).
    public func check(_ consist: TaiwanBranchThroughSpec.Consist, onBranch network: String) -> Verdict? {
        guard let line = TaiwanBranchThroughSpec.soldBranches[network] else { return nil }
        let platforms = line.stops.map { Platform(station: $0, length: TaiwanBranchThroughSpec.branchPlatform) }
        return check(consist, at: platforms)
    }

    /// The consist along the corridor at each station's real platform
    /// (`upgraded`, decision 1402) or at the eastern trunk's 144 m as bought.
    public func checkCorridor(_ consist: TaiwanBranchThroughSpec.Consist, upgraded: Bool) -> Verdict {
        let platforms = TaiwanBranchThroughSpec.longConsistStations.map {
            Platform(station: $0.name,
                     length: upgraded ? $0.plannedMetres * TaiwanBranchThroughSpec.unitsPerMetre : TaiwanBranchThroughSpec.easternTrunkPlatform)
        }
        return check(consist, at: platforms)
    }
}
