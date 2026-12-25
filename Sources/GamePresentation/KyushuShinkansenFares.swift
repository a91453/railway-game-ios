import GameCore

/// Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): the Kyushu Shinkansen's
/// operating distances (營業キロ, 288.9 km Hakata–Kagoshima-Chuo; JR Kyushu)
/// and adult single unreserved fares (普通運賃＋自由席特急料金, effective
/// 2025-04-01, from the private assets repository's
/// `docs/research/kyushu-shinkansen-2026-11-30/data/fares.csv` and
/// `stations_km.csv`).
///
/// The game stores money in New Taiwan dollar cents (decision 499), and
/// decision 1079 (`LOCAL-CURRENCY`) displays Japan's map in yen at the
/// reference rate 1 TWD = 4.8 JPY (`TWD = JPY × 5 / 24`, rounded to whole
/// dollars). Merging these fares into ``CompanyAccounts/highSpeedFares``
/// aligns Kyushu Shinkansen ticket revenue with the real 2025-04-01 tariff
/// without changing save formats or GameCore rules.
public enum KyushuShinkansenFares {
    /// One station of the Kyushu Shinkansen, north to south (Hakata to
    /// Kagoshima-Chuo), with cumulative operating km (營業キロ, used for
    /// fares) and real track km (實キロ).
    public struct Station: Hashable, Sendable {
        public let chinese: String
        public let english: String
        public let operatingTenthsKm: Int
        public let realTenthsKm: Int

        public var operatingKm: Double { Double(operatingTenthsKm) / 10 }
        public var realKm: Double { Double(realTenthsKm) / 10 }
    }

    /// All twelve stations of the Kyushu Shinkansen, Hakata (0.0 km) to
    /// Kagoshima-Chuo (288.9 km operating, 256.8 km real).
    public static let stations: [Station] = [
        Station(chinese: "博多", english: "Hakata", operatingTenthsKm: 0, realTenthsKm: 0),
        Station(chinese: "新鳥栖", english: "Shin-Tosu", operatingTenthsKm: 286, realTenthsKm: 263),
        Station(chinese: "久留米", english: "Kurume", operatingTenthsKm: 357, realTenthsKm: 320),
        Station(chinese: "筑後船小屋", english: "Chikugo-Funagoya", operatingTenthsKm: 515, realTenthsKm: 479),
        Station(chinese: "新大牟田", english: "Shin-Omuta", operatingTenthsKm: 693, realTenthsKm: 597),
        Station(chinese: "新玉名", english: "Shin-Tamana", operatingTenthsKm: 904, realTenthsKm: 763),
        Station(chinese: "熊本", english: "Kumamoto", operatingTenthsKm: 1184, realTenthsKm: 982),
        Station(chinese: "新八代", english: "Shin-Yatsushiro", operatingTenthsKm: 1513, realTenthsKm: 1300),
        Station(chinese: "新水俁", english: "Shin-Minamata", operatingTenthsKm: 1941, realTenthsKm: 1728),
        Station(chinese: "出水", english: "Izumi", operatingTenthsKm: 2101, realTenthsKm: 1888),
        Station(chinese: "川內", english: "Sendai", operatingTenthsKm: 2428, realTenthsKm: 2215),
        Station(chinese: "鹿兒島中央", english: "Kagoshima-Chuo", operatingTenthsKm: 2889, realTenthsKm: 2568),
    ]

    /// Fixed reference rate matching decision 1079 (`1 TWD = 4.8 JPY`).
    public static let yenNumerator: Int64 = 24
    public static let twdDenominator: Int64 = 5

    /// Operating distance (營業キロ, in tenths of a km) between stations `a`
    /// and `b` (indices in ``stations``).
    public static func operatingTenthsKm(between a: Int, and b: Int) -> Int {
        abs(stations[b].operatingTenthsKm - stations[a].operatingTenthsKm)
    }

    /// JR Kyushu 2025-04-01 trunk-line ordinary base fare (普通運賃, JPY) by
    /// operating distance rounded up to whole kilometres (`ceil(km)`).
    public static func baseFareJPY(operatingTenthsKm tenths: Int) -> Int64 {
        let km = (tenths + 9) / 10
        switch km {
        case ...3: return 200
        case 4...10: return 250
        case 11...15: return 340
        case 16...20: return 460
        case 21...25: return 560
        case 26...30: return 660
        case 31...35: return 760
        case 36...40: return 870
        case 41...45: return 970
        case 46...50: return 1090
        case 51...60: return 1300
        case 61...70: return 1510
        case 71...80: return 1730
        case 81...90: return 1940
        case 91...100: return 2130
        case 101...120: return 2420
        case 121...140: return 2860
        case 141...160: return 3300
        case 161...180: return 3740
        case 181...200: return 4180
        case 201...220: return 4510
        case 221...240: return 4950
        case 241...260: return 5390
        case 261...280: return 5830
        default: return 6270
        }
    }

    /// JR Kyushu 2025-04-01 unreserved Shinkansen express charge
    /// (自由席特急料金, JPY) between stations `a` and `b` (`a != b`).
    ///
    /// Four designated short pairs carry the special ¥870 unreserved rate
    /// (Hakata–Shin-Tosu, Hakata–Kurume, Kumamoto–Shin-Yatsushiro,
    /// Sendai–Kagoshima-Chuo); Hakata–Chikugo-Funagoya (47.9 km real /
    /// 51.5 km operating) and Hakata–Shin-Yatsushiro (130.0 km real /
    /// 151.3 km operating) sit in the ¥1,390 and ¥2,890 bands respectively,
    /// matching all 23 verified pairs in `data/fares.csv`.
    public static func unreservedExpressJPY(between a: Int, and b: Int) -> Int64 {
        let low = min(a, b), high = max(a, b)
        switch (low, high) {
        case (0, 1), (0, 2), (6, 7), (10, 11):
            return 870
        case (0, 3):
            return 1390
        case (0, 7):
            return 2890
        default:
            break
        }
        let km = (operatingTenthsKm(between: low, and: high) + 9) / 10
        switch km {
        case ...50: return 1390
        case 51...100: return 2010
        case 101...150: return 2890
        case 151...200: return 3700
        case 201...250: return 4430
        default: return 5150
        }
    }

    /// Total adult single unreserved fare (普通運賃＋自由席特急料金, JPY)
    /// between stations `a` and `b`, or `0` when `a == b`.
    public static func totalJPY(between a: Int, and b: Int) -> Int64 {
        guard a != b else { return 0 }
        return baseFareJPY(operatingTenthsKm: operatingTenthsKm(between: a, and: b))
            + unreservedExpressJPY(between: a, and: b)
    }

    /// Converts a yen amount to whole New Taiwan dollars in game ``Money``
    /// cents at 1 TWD = 4.8 JPY.
    public static func money(fromJPY yen: Int64) -> Money {
        let twd = (yen * twdDenominator + yenNumerator / 2) / yenNumerator
        return Money(max(1, twd) * 100)
    }

    /// Total fare in game ``Money`` between two stations by name (either
    /// Traditional Chinese or English), or `nil` if either is not on the
    /// Kyushu Shinkansen or both name the same station.
    public static func fare(between a: String, and b: String) -> Money? {
        guard let i = index(of: a), let j = index(of: b), i != j else { return nil }
        return money(fromJPY: totalJPY(between: i, and: j))
    }

    private static func index(of name: String) -> Int? {
        stations.firstIndex { $0.chinese == name || $0.english == name }
    }

    /// Merges the Kyushu Shinkansen fare table for every pair of Kyushu
    /// Shinkansen stations currently present in `world` into
    /// ``CompanyAccounts/highSpeedFares``, preserving any existing fares for
    /// other station pairs.
    static func apply(to world: inout GameWorld) throws(GameError) {
        var stationByIndex: [Int: StationID] = [:]
        for station in world.stations where !station.isDepot {
            if let i = index(of: station.name), stationByIndex[i] == nil {
                stationByIndex[i] = station.id
            }
        }
        let present = stationByIndex.keys.sorted()
        guard present.count >= 2 else { return }
        var byKey: [PairKey: HighSpeedFare] = [:]
        for existing in world.accounts.highSpeedFares {
            byKey[PairKey(existing.from, existing.to)] = existing
        }
        for p in 0..<present.count {
            for q in (p + 1)..<present.count {
                let i = present[p], j = present[q]
                guard let from = stationByIndex[i], let to = stationByIndex[j], from != to else { continue }
                let entry = HighSpeedFare(between: from, and: to, fare: money(fromJPY: totalJPY(between: i, and: j)))
                byKey[PairKey(entry.from, entry.to)] = entry
            }
        }
        try world.setHighSpeedFares(Array(byKey.values))
    }

    private struct PairKey: Hashable {
        let a: StationID
        let b: StationID
        init(_ x: StationID, _ y: StationID) { (a, b) = x < y ? (x, y) : (y, x) }
    }
}
