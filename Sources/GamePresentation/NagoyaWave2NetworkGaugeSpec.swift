// Decision 1575 (NAGOYA-WAVE2-NETWORK-GAUGE-SPEC): the seven Nagoya Wave 2
// lines, all 1,067 mm, beside Wave 1's 1,435 mm subway lines: their gauge and
// traction class, route length, stations, trains an hour, speeds, the widest
// car each line's structure gauge takes, the formations it may run, the
// rolling stock that may be sent onto them, the through-running junctions,
// twelve operating scenarios and the fact ledger that keeps sourced values
// (verified), derived values (exactMath) and game values still to be checked
// (pendingAssumption) apart.
//
// The guard this decision adds: the Nagoya Municipal Subway is never one
// gauge for the whole operator. Its H, M and E lines are 1,435 mm on a 600 V
// third rail; its S, T and K lines are 1,067 mm under a 1,500 V wire. And
// although JR Central's Kansai line, Meitetsu and the S, T and K lines all
// share 1,067 mm and 1,500 V overhead, the subway's tunnels take cars no
// wider than 2,750 mm, so a 2,978 mm JR 313 or 315 is refused there.
//
// Data and checks only: nothing here lays track, sells a line, runs a train
// or touches a save, and nothing here imports GameCore. Every number is an
// integer (mm, tenths of a km, km/h, volts, trains an hour). The rules are in
// ``NagoyaWave2NetworkGaugeEngine``; `nagoya_wave2_network_gauge_audit.py`
// holds a second copy of these tables and the same canonical digest.

import Foundation

/// Where a value comes from.
public enum NagoyaWave2Evidence: String, Hashable, Sendable, CaseIterable {
    /// Computed from other values by a stated integer rule.
    case exactMath
    /// Taken from the public sources this decision checked.
    case verified
    /// A game value standing in until a source is found; never a fact.
    case pendingAssumption
}

/// How a train draws its current, or that it draws none.
public enum NagoyaWave2Collection: String, Hashable, Sendable, CaseIterable {
    case overhead
    case thirdRail
    case none
}

/// A line's gauge and supply. Wave 1's ``NagoyaWave1Traction`` has the
/// first three; this decision adds the unwired 1,067 mm class of the
/// Takayama line.
public enum NagoyaWave2TractionClass: String, Hashable, Sendable, CaseIterable {
    /// 1,435 mm, 600 V DC third rail: the subway's H, M and E lines.
    case standardDc600ThirdRail
    /// 1,435 mm, 1,500 V DC overhead: Kintetsu.
    case standardDc1500Overhead
    /// 1,067 mm, 1,500 V DC overhead: the subway's S, T and K lines,
    /// Meitetsu and JR Central's electrified lines.
    case capeDc1500Overhead
    /// 1,067 mm with no wire: the Takayama line, wholly unelectrified.
    case capeNonelectrified

    public var gaugeMm: Int {
        switch self {
        case .standardDc600ThirdRail, .standardDc1500Overhead: 1_435
        case .capeDc1500Overhead, .capeNonelectrified: 1_067
        }
    }

    /// Direct current in volts, 0 with no wire.
    public var volts: Int {
        switch self {
        case .standardDc600ThirdRail: 600
        case .standardDc1500Overhead, .capeDc1500Overhead: 1_500
        case .capeNonelectrified: 0
        }
    }

    public var collection: NagoyaWave2Collection {
        switch self {
        case .standardDc600ThirdRail: .thirdRail
        case .standardDc1500Overhead, .capeDc1500Overhead: .overhead
        case .capeNonelectrified: .none
        }
    }
}

/// What moves a train.
public enum NagoyaWave2Propulsion: String, Hashable, Sendable, CaseIterable {
    /// 1,500 V DC from a pantograph.
    case dc1500Pantograph
    /// 600 V DC from a third-rail shoe.
    case dc600ThirdRailShoe
    /// A diesel engine with a battery and electric drive (HC85).
    case dieselHybrid
    /// A diesel engine with a hydraulic drive (KiHa 25, KiHa 75).
    case dieselHydraulic

    public var volts: Int {
        switch self {
        case .dc1500Pantograph: 1_500
        case .dc600ThirdRailShoe: 600
        case .dieselHybrid, .dieselHydraulic: 0
        }
    }

    public var collection: NagoyaWave2Collection {
        switch self {
        case .dc1500Pantograph: .overhead
        case .dc600ThirdRailShoe: .thirdRail
        case .dieselHybrid, .dieselHydraulic: .none
        }
    }

    /// It burns fuel on board, so a subway tunnel refuses it.
    public var burnsFuel: Bool { collection == .none }
}

/// One stretch of a line at the peak.
public struct NagoyaWave2PeakSegment: Hashable, Sendable {
    public let label: String
    public let tph: Int
    /// The cars a train runs in on that stretch, where the source says.
    public let cars: Int?

    public init(_ label: String, tph: Int, cars: Int? = nil) {
        self.label = label
        self.tph = tph
        self.cars = cars
    }
}

/// What the dispatch check reads of a line.
public struct NagoyaWave2LineEnvelope: Hashable, Sendable {
    public let id: String
    public let traction: NagoyaWave2TractionClass
    /// The widest car its structure gauge takes.
    public let maxCarWidthMm: Int
    /// The formations its platforms and signalling take.
    public let allowedCars: [Int]
    /// A subway tunnel: no fuel burnt on board.
    public let combustionBan: Bool
}

/// A Wave 2 line.
public struct NagoyaWave2Line: Hashable, Sendable {
    public let id: String
    public let nameJA: String
    public let from: String
    public let to: String
    public let traction: NagoyaWave2TractionClass
    public let lengthTenthKm: Int
    /// `nil` where the count is pending.
    public let stationCount: Int?
    public let peak: [NagoyaWave2PeakSegment]
    public let offpeakTph: Int?
    public let maxKmh: Int?
    public let maxCarWidthMm: Int
    public let allowedCars: [Int]
    public let combustionBan: Bool

    public var envelope: NagoyaWave2LineEnvelope {
        NagoyaWave2LineEnvelope(id: id, traction: traction, maxCarWidthMm: maxCarWidthMm, allowedCars: allowedCars, combustionBan: combustionBan)
    }
}

/// A line Wave 2 meets: Wave 1's subway lines and Kintetsu for the guards,
/// and the through-running partners.
public struct NagoyaWave2NeighbourLine: Hashable, Sendable {
    public let id: String
    public let nameJA: String
    public let traction: NagoyaWave2TractionClass
    public let maxCarWidthMm: Int
    public let allowedCars: [Int]
    public let combustionBan: Bool

    public var envelope: NagoyaWave2LineEnvelope {
        NagoyaWave2LineEnvelope(id: id, traction: traction, maxCarWidthMm: maxCarWidthMm, allowedCars: allowedCars, combustionBan: combustionBan)
    }
}

/// A train type, its size and the formations it runs in.
public struct NagoyaWave2RollingStock: Hashable, Sendable {
    public let key: String
    public let nameJA: String
    public let gaugeMm: Int
    public let propulsion: NagoyaWave2Propulsion
    public let lengthMm: Int?
    public let widthMm: Int
    public let heightMm: Int?
    /// Doors a side.
    public let doors: Int?
    public let formations: [Int]
    /// Pantographs a set; 0 for a train with none.
    public let pantographs: Int?
}

/// A station where two lines' trains run through onto each other.
public struct NagoyaWave2Junction: Hashable, Sendable {
    public let station: String
    public let lineA: String
    public let lineB: String

    public func joins(_ first: String, _ second: String) -> Bool {
        (lineA == first && lineB == second) || (lineA == second && lineB == first)
    }
}

/// A train of one type sent over one or more lines, and the verdict the
/// engine must give.
public struct NagoyaWave2Scenario: Hashable, Sendable {
    public let id: String
    public let legs: [String]
    public let trainKey: String
    public let cars: Int
    public let expected: String
}

/// One row of the fact ledger.
public struct NagoyaWave2Fact: Hashable, Sendable {
    public let key: String
    public let evidence: NagoyaWave2Evidence
    public let note: String

    public init(_ key: String, _ evidence: NagoyaWave2Evidence, _ note: String) {
        self.key = key
        self.evidence = evidence
        self.note = note
    }
}

/// Decision 1575's tables.
public enum NagoyaWave2NetworkGaugeSpec {
    public static let decision = 1575
    public static let task = "NAGOYA-WAVE2-NETWORK-GAUGE-SPEC"

    /// The operator whose gauge depends on the line code.
    public static let subwayOperator = "nagoyasubway"
    /// The subway's line codes and their classes.
    public static let subwayCodeTraction: [String: NagoyaWave2TractionClass] = [
        "H": .standardDc600ThirdRail,
        "M": .standardDc600ThirdRail,
        "E": .standardDc600ThirdRail,
        "S": .capeDc1500Overhead,
        "T": .capeDc1500Overhead,
        "K": .capeDc1500Overhead,
    ]
    /// The widest car the S, T and K tunnels take.
    public static let subwayTunnelMaxWidthMm = 2_750
    /// Limited express Hida from Nagoya, round trips a day.
    public static let hidaDailyRoundTrips = 10

    // MARK: - The seven Wave 2 lines

    public static let lines: [NagoyaWave2Line] = [
        NagoyaWave2Line(
            id: "nagoyasubway:S", nameJA: "桜通線", from: "S01 太閤通", to: "S21 徳重",
            traction: .capeDc1500Overhead, lengthTenthKm: 191, stationCount: 21,
            peak: [NagoyaWave2PeakSegment("吹上→今池", tph: 13, cars: 5)], offpeakTph: 6, maxKmh: 75,
            maxCarWidthMm: 2_750, allowedCars: [5], combustionBan: true
        ),
        NagoyaWave2Line(
            id: "nagoyasubway:T", nameJA: "鶴舞線", from: "T01 上小田井", to: "T20 赤池",
            traction: .capeDc1500Overhead, lengthTenthKm: 204, stationCount: 20,
            peak: [NagoyaWave2PeakSegment("八事→いりなか", tph: 13, cars: 6)], offpeakTph: 6, maxKmh: 75,
            maxCarWidthMm: 2_750, allowedCars: [6], combustionBan: true
        ),
        NagoyaWave2Line(
            id: "nagoyasubway:K", nameJA: "上飯田線", from: "K01 上飯田", to: "K02 平安通",
            traction: .capeDc1500Overhead, lengthTenthKm: 8, stationCount: 2,
            peak: [NagoyaWave2PeakSegment("上飯田→平安通", tph: 7, cars: 4)], offpeakTph: nil, maxKmh: 75,
            maxCarWidthMm: 2_750, allowedCars: [4], combustionBan: true
        ),
        NagoyaWave2Line(
            id: "meitetsu:NH", nameJA: "名古屋本線", from: "NH01 豊橋", to: "NH60 名鉄岐阜",
            traction: .capeDc1500Overhead, lengthTenthKm: 998, stationCount: 60,
            peak: [NagoyaWave2PeakSegment("神宮前→金山", tph: 34), NagoyaWave2PeakSegment("栄生→名鉄名古屋", tph: 28)],
            offpeakTph: nil, maxKmh: 120,
            maxCarWidthMm: 2_750, allowedCars: [2, 4, 6, 8], combustionBan: false
        ),
        NagoyaWave2Line(
            id: "meitetsu:IY", nameJA: "犬山線", from: "IY01 下小田井", to: "IY17 新鵜沼",
            traction: .capeDc1500Overhead, lengthTenthKm: 268, stationCount: 17,
            peak: [NagoyaWave2PeakSegment("下小田井→枇杷島分岐点", tph: 11)], offpeakTph: nil, maxKmh: 110,
            maxCarWidthMm: 2_750, allowedCars: [4, 6, 8], combustionBan: false
        ),
        NagoyaWave2Line(
            id: "jrcentral:CJ", nameJA: "関西本線", from: "CJ00 名古屋", to: "CJ17 亀山",
            traction: .capeDc1500Overhead, lengthTenthKm: 599, stationCount: 18,
            peak: [NagoyaWave2PeakSegment("八田→名古屋", tph: 7, cars: 4)], offpeakTph: nil, maxKmh: 120,
            maxCarWidthMm: 3_000, allowedCars: [2, 3, 4, 6], combustionBan: false
        ),
        NagoyaWave2Line(
            id: "jrcentral:CG", nameJA: "高山本線", from: "CG00 岐阜", to: "猪谷",
            traction: .capeNonelectrified, lengthTenthKm: 1_892, stationCount: nil,
            peak: [NagoyaWave2PeakSegment("岐阜→美濃太田", tph: 2)], offpeakTph: nil, maxKmh: nil,
            maxCarWidthMm: 3_000, allowedCars: [2, 4, 6], combustionBan: false
        ),
    ]

    // MARK: - Neighbour lines

    public static let neighbours: [NagoyaWave2NeighbourLine] = [
        NagoyaWave2NeighbourLine(id: "nagoyasubway:H", nameJA: "東山線", traction: .standardDc600ThirdRail, maxCarWidthMm: 2_550, allowedCars: [6], combustionBan: true),
        NagoyaWave2NeighbourLine(id: "nagoyasubway:M", nameJA: "名城線", traction: .standardDc600ThirdRail, maxCarWidthMm: 2_550, allowedCars: [6], combustionBan: true),
        NagoyaWave2NeighbourLine(id: "nagoyasubway:E", nameJA: "名港線", traction: .standardDc600ThirdRail, maxCarWidthMm: 2_550, allowedCars: [6], combustionBan: true),
        NagoyaWave2NeighbourLine(id: "kintetsu:E", nameJA: "近鉄名古屋線", traction: .standardDc1500Overhead, maxCarWidthMm: 2_800, allowedCars: [2, 4, 6, 8, 10], combustionBan: false),
        NagoyaWave2NeighbourLine(id: "meitetsu:TT", nameJA: "豊田線", traction: .capeDc1500Overhead, maxCarWidthMm: 2_750, allowedCars: [6], combustionBan: false),
        NagoyaWave2NeighbourLine(id: "meitetsu:KM", nameJA: "小牧線", traction: .capeDc1500Overhead, maxCarWidthMm: 2_750, allowedCars: [4], combustionBan: false),
        NagoyaWave2NeighbourLine(id: "jrcentral:CA", nameJA: "東海道本線", traction: .capeDc1500Overhead, maxCarWidthMm: 3_000, allowedCars: [2, 3, 4, 6, 8, 10], combustionBan: false),
    ]

    // MARK: - Rolling stock

    public static let rollingStock: [NagoyaWave2RollingStock] = [
        NagoyaWave2RollingStock(key: "nagoyasubway-6000", nameJA: "名古屋市交通局6000形・6050形", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: 20_000, widthMm: 2_746, heightMm: 4_140, doors: 4, formations: [5], pantographs: 3),
        NagoyaWave2RollingStock(key: "nagoyasubway-n3000", nameJA: "名古屋市交通局3050形・N3000形", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: 20_000, widthMm: 2_746, heightMm: 4_067, doors: 4, formations: [6], pantographs: 3),
        NagoyaWave2RollingStock(key: "nagoyasubway-7000", nameJA: "名古屋市交通局7000形", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_746, heightMm: nil, doors: nil, formations: [4], pantographs: nil),
        NagoyaWave2RollingStock(key: "meitetsu-100-200", nameJA: "名鉄100系・200系", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_730, heightMm: nil, doors: nil, formations: [6], pantographs: nil),
        NagoyaWave2RollingStock(key: "meitetsu-300", nameJA: "名鉄300系", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_740, heightMm: nil, doors: nil, formations: [4], pantographs: nil),
        NagoyaWave2RollingStock(key: "meitetsu-nh-general", nameJA: "名鉄2200系・3500系・3300系・3150系・9500系", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_700, heightMm: nil, doors: nil, formations: [2, 4, 6, 8], pantographs: nil),
        NagoyaWave2RollingStock(key: "jrcentral-313", nameJA: "JR東海313系", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_978, heightMm: nil, doors: nil, formations: [2, 3, 4, 6], pantographs: nil),
        NagoyaWave2RollingStock(key: "jrcentral-315", nameJA: "JR東海315系", gaugeMm: 1_067, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_978, heightMm: nil, doors: nil, formations: [4, 8], pantographs: nil),
        NagoyaWave2RollingStock(key: "jrcentral-hc85", nameJA: "JR東海HC85系", gaugeMm: 1_067, propulsion: .dieselHybrid, lengthMm: nil, widthMm: 2_930, heightMm: nil, doors: nil, formations: [2, 4, 6], pantographs: 0),
        NagoyaWave2RollingStock(key: "jrcentral-kiha25", nameJA: "JR東海キハ25形", gaugeMm: 1_067, propulsion: .dieselHydraulic, lengthMm: nil, widthMm: 2_930, heightMm: nil, doors: nil, formations: [2], pantographs: 0),
        NagoyaWave2RollingStock(key: "jrcentral-kiha75", nameJA: "JR東海キハ75形", gaugeMm: 1_067, propulsion: .dieselHydraulic, lengthMm: nil, widthMm: 2_930, heightMm: nil, doors: nil, formations: [2, 4], pantographs: 0),
        NagoyaWave2RollingStock(key: "nagoyasubway-n1000", nameJA: "名古屋市交通局N1000形", gaugeMm: 1_435, propulsion: .dc600ThirdRailShoe, lengthMm: nil, widthMm: 2_546, heightMm: nil, doors: nil, formations: [6], pantographs: 0),
        NagoyaWave2RollingStock(key: "kintetsu-nagoya-commuter", nameJA: "近鉄名古屋線一般車", gaugeMm: 1_435, propulsion: .dc1500Pantograph, lengthMm: nil, widthMm: 2_800, heightMm: nil, doors: nil, formations: [2, 4, 6], pantographs: nil),
    ]

    // MARK: - Through-running junctions

    public static let junctions: [NagoyaWave2Junction] = [
        NagoyaWave2Junction(station: "上小田井", lineA: "nagoyasubway:T", lineB: "meitetsu:IY"),
        NagoyaWave2Junction(station: "赤池", lineA: "nagoyasubway:T", lineB: "meitetsu:TT"),
        NagoyaWave2Junction(station: "上飯田", lineA: "nagoyasubway:K", lineB: "meitetsu:KM"),
        NagoyaWave2Junction(station: "枇杷島分岐点", lineA: "meitetsu:NH", lineB: "meitetsu:IY"),
        NagoyaWave2Junction(station: "岐阜", lineA: "jrcentral:CA", lineB: "jrcentral:CG"),
    ]

    // MARK: - The twelve operating scenarios

    public static let scenarios: [NagoyaWave2Scenario] = [
        NagoyaWave2Scenario(id: "sakuradori-6000-local", legs: ["nagoyasubway:S"], trainKey: "nagoyasubway-6000", cars: 5, expected: "accepted"),
        NagoyaWave2Scenario(id: "tsurumai-inuyama-n3000", legs: ["nagoyasubway:T", "meitetsu:IY"], trainKey: "nagoyasubway-n3000", cars: 6, expected: "accepted"),
        NagoyaWave2Scenario(id: "toyota-tsurumai-meitetsu100", legs: ["meitetsu:TT", "nagoyasubway:T"], trainKey: "meitetsu-100-200", cars: 6, expected: "accepted"),
        NagoyaWave2Scenario(id: "komaki-kamiiida-meitetsu300", legs: ["meitetsu:KM", "nagoyasubway:K"], trainKey: "meitetsu-300", cars: 4, expected: "accepted"),
        NagoyaWave2Scenario(id: "mie-kiha75-kansai", legs: ["jrcentral:CJ"], trainKey: "jrcentral-kiha75", cars: 4, expected: "accepted"),
        NagoyaWave2Scenario(id: "jr313-into-tsurumai", legs: ["nagoyasubway:T"], trainKey: "jrcentral-313", cars: 6, expected: "rejected:nagoyasubway:T/width:228"),
        NagoyaWave2Scenario(id: "jr315-into-kamiiida", legs: ["nagoyasubway:K"], trainKey: "jrcentral-315", cars: 4, expected: "rejected:nagoyasubway:K/width:228"),
        NagoyaWave2Scenario(id: "hida-hc85-gifu-takayama", legs: ["jrcentral:CA", "jrcentral:CG"], trainKey: "jrcentral-hc85", cars: 6, expected: "accepted"),
        NagoyaWave2Scenario(id: "jr313-into-takayama", legs: ["jrcentral:CG"], trainKey: "jrcentral-313", cars: 2, expected: "rejected:jrcentral:CG/traction:noWire"),
        NagoyaWave2Scenario(
            id: "kintetsu-into-higashiyama", legs: ["nagoyasubway:H"], trainKey: "kintetsu-nagoya-commuter", cars: 6,
            expected: "rejected:nagoyasubway:H/traction:volts;nagoyasubway:H/traction:collection;nagoyasubway:H/width:250"
        ),
        NagoyaWave2Scenario(
            id: "higashiyama-n1000-into-kintetsu", legs: ["kintetsu:E"], trainKey: "nagoyasubway-n1000", cars: 6,
            expected: "rejected:kintetsu:E/traction:volts;kintetsu:E/traction:collection"
        ),
        NagoyaWave2Scenario(
            id: "kiha75-into-kamiiida", legs: ["nagoyasubway:K"], trainKey: "jrcentral-kiha75", cars: 4,
            expected: "rejected:nagoyasubway:K/traction:combustion;nagoyasubway:K/width:180"
        ),
    ]

    // MARK: - The fact ledger

    public static let facts: [NagoyaWave2Fact] = [
        NagoyaWave2Fact("split.nagoyasubway.HME", .verified, "東山・名城・名港線 1,435 mm、DC 600 V 第三軌"),
        NagoyaWave2Fact("split.nagoyasubway.STK", .verified, "櫻通・鶴舞・上飯田線 1,067 mm、DC 1,500 V 架空線"),
        NagoyaWave2Fact("loadingGauge.nagoyasubway.STK.2750", .verified, "S/T/K 隧道車寬上限 2,750 mm"),
        NagoyaWave2Fact("line.nagoyasubway:S.contract", .verified, "19.1 km、21 站、尖峰 13 本、日間 6 本、75 km/h"),
        NagoyaWave2Fact("line.nagoyasubway:T.contract", .verified, "20.4 km、20 站、尖峰 13 本、日間 6 本、75 km/h"),
        NagoyaWave2Fact("line.nagoyasubway:K.contract", .verified, "0.8 km、2 站、尖峰 7 本、75 km/h"),
        NagoyaWave2Fact("line.meitetsu:NH.contract", .verified, "99.8 km、60 站、東段 34 本、西段 28 本、120 km/h"),
        NagoyaWave2Fact("line.meitetsu:NH.sharedSectionKmh", .verified, "豊橋—平井信號場 JR 共用段 85 km/h"),
        NagoyaWave2Fact("line.meitetsu:IY.contract", .verified, "26.8 km、17 站、尖峰 11 本、110 km/h"),
        NagoyaWave2Fact("line.jrcentral:CJ.contract", .verified, "59.9 km、18 站、尖峰 7 本、120 km/h（名古屋—河原田）"),
        NagoyaWave2Fact("line.jrcentral:CG.contract", .verified, "岐阜—猪谷 189.2 km、全線非電化、岐阜—美濃太田 2 本"),
        NagoyaWave2Fact("constant.hidaDailyRoundTrips", .verified, "特急ひだ名古屋發每日 10 往返"),
        NagoyaWave2Fact("train.nagoyasubway-6000.dimensions", .verified, "20,000 × 2,746 × 4,140 mm、4 扉、5 輛、3 弓"),
        NagoyaWave2Fact("train.nagoyasubway-n3000.dimensions", .verified, "20,000 × 2,746 × 4,067 mm、4 扉、6 輛、3 弓"),
        NagoyaWave2Fact("train.nagoyasubway-7000.widthMm", .verified, "2,746 mm、4 輛"),
        NagoyaWave2Fact("train.jrcentral-313.widthMm", .verified, "2,978 mm"),
        NagoyaWave2Fact("train.jrcentral-315.widthMm", .verified, "2,978 mm"),
        NagoyaWave2Fact("train.jrcentral-hc85.noPantograph", .verified, "油電混動、無集電弓、4+2 增結"),
        NagoyaWave2Fact("junction.上小田井", .verified, "鶴舞線—名鐵犬山線直通"),
        NagoyaWave2Fact("junction.赤池", .verified, "鶴舞線—名鐵豊田線直通"),
        NagoyaWave2Fact("junction.上飯田", .verified, "上飯田線—名鐵小牧線直通"),
        NagoyaWave2Fact("junction.枇杷島分岐点", .verified, "名古屋本線—犬山線分岐"),
        NagoyaWave2Fact("junction.岐阜", .verified, "東海道本線電化區—高山本線非電化區（特急ひだ）"),
        NagoyaWave2Fact("rule.headwayHalfUp", .exactMath, "班距十分之一分 = (1200 + tph) / (2 × tph)，四捨五入"),
        NagoyaWave2Fact("rule.averageSpacingFloor", .exactMath, "平均站距公尺 = tenthKm × 100 / (站數 − 1)，捨去"),
        NagoyaWave2Fact("rule.widthOverrun", .exactMath, "超寬 = 車寬 − 線路車寬上限"),
        NagoyaWave2Fact("line.nagoyasubway:K.offpeakTph", .pendingAssumption, "上飯田線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:NH.offpeakTph", .pendingAssumption, "名古屋本線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:NH.maxCarWidthMm", .pendingAssumption, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("line.meitetsu:NH.stockDimensions", .pendingAssumption, "2200/3500/3300/3150/9500 系尺寸細節"),
        NagoyaWave2Fact("line.meitetsu:IY.offpeakTph", .pendingAssumption, "犬山線日間班次未取得"),
        NagoyaWave2Fact("line.meitetsu:IY.maxCarWidthMm", .pendingAssumption, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("line.meitetsu:IY.tsurumaiDaytimeThrough", .pendingAssumption, "鶴舞線日間直通犬山線有無"),
        NagoyaWave2Fact("line.jrcentral:CJ.offpeakTph", .pendingAssumption, "關西本線日間班次未取得"),
        NagoyaWave2Fact("line.jrcentral:CJ.maxCarWidthMm", .pendingAssumption, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CJ.allowedCars", .pendingAssumption, "關西本線編成 2/3/4/6 為遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.stationCount", .pendingAssumption, "高山本線 JR 東海段站數口徑"),
        NagoyaWave2Fact("line.jrcentral:CG.maxKmh", .pendingAssumption, "高山本線最高營運速度差異"),
        NagoyaWave2Fact("line.jrcentral:CG.offpeakTph", .pendingAssumption, "高山本線日間班次口徑"),
        NagoyaWave2Fact("line.jrcentral:CG.maxCarWidthMm", .pendingAssumption, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.allowedCars", .pendingAssumption, "高山本線編成 2/4/6 為遊戲值"),
        NagoyaWave2Fact("line.jrcentral:CG.terminalCode", .pendingAssumption, "猪谷站號"),
        NagoyaWave2Fact("neighbour.nagoyasubway:HME.maxCarWidthMm", .pendingAssumption, "東山・名城・名港線車寬上限採 2,550 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.kintetsu:E.maxCarWidthMm", .pendingAssumption, "近鐵車寬上限採 2,800 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.kintetsu:E.allowedCars", .pendingAssumption, "近鐵名古屋線編成為遊戲值"),
        NagoyaWave2Fact("neighbour.meitetsu:TT.maxCarWidthMm", .pendingAssumption, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.meitetsu:KM.maxCarWidthMm", .pendingAssumption, "名鐵車寬上限採 2,750 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.jrcentral:CA.maxCarWidthMm", .pendingAssumption, "在來線車寬上限採 3,000 mm 遊戲值"),
        NagoyaWave2Fact("neighbour.jrcentral:CA.allowedCars", .pendingAssumption, "東海道本線編成為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-7000.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-100-200.widthMm", .pendingAssumption, "車寬 2,730 mm 為遊戲值（約 2,700–2,740 mm）"),
        NagoyaWave2Fact("train.meitetsu-100-200.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-300.widthMm", .pendingAssumption, "車寬 2,740 mm 為遊戲值（約 2,700–2,740 mm）"),
        NagoyaWave2Fact("train.meitetsu-300.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-nh-general.widthMm", .pendingAssumption, "車寬約 2,700 mm 為遊戲值"),
        NagoyaWave2Fact("train.meitetsu-nh-general.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.meitetsu-nh-general.formations", .pendingAssumption, "各系編成合併為 2/4/6/8"),
        NagoyaWave2Fact("train.jrcentral-313.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.jrcentral-313.formations", .pendingAssumption, "編成 2/3/4/6 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-315.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.jrcentral-315.formations", .pendingAssumption, "編成 4/8 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-hc85.widthMm", .pendingAssumption, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-hc85.dimensions", .pendingAssumption, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha25.widthMm", .pendingAssumption, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha25.dimensions", .pendingAssumption, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha25.formations", .pendingAssumption, "編成 2 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha75.widthMm", .pendingAssumption, "車寬 2,930 mm 為遊戲值"),
        NagoyaWave2Fact("train.jrcentral-kiha75.dimensions", .pendingAssumption, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.jrcentral-kiha75.formations", .pendingAssumption, "編成 2/4 為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-n1000.widthMm", .pendingAssumption, "車寬 2,546 mm 為遊戲值"),
        NagoyaWave2Fact("train.nagoyasubway-n1000.dimensions", .pendingAssumption, "車長、車高、扉數未取得"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.widthMm", .pendingAssumption, "車寬 2,800 mm 為遊戲值"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.dimensions", .pendingAssumption, "車長、車高、扉數、弓數未取得"),
        NagoyaWave2Fact("train.kintetsu-nagoya-commuter.formations", .pendingAssumption, "編成 2/4/6 為遊戲值"),
    ]

    /// The ledger's pending rows.
    public static var pendingItems: [NagoyaWave2Fact] {
        facts.filter { fact in fact.evidence == .pendingAssumption }
    }

    public static func isPending(_ key: String) -> Bool {
        facts.contains { fact in fact.key == key && fact.evidence == .pendingAssumption }
    }
}
