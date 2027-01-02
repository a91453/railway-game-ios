import GameCore

/// Decision 2565: the real fares of the Sanyo and Tokaido Shinkansen the
/// maps hold, an adult's single unreserved ticket (普通運賃＋自由席特急料金),
/// as the Kyushu Shinkansen has had since decision 1082
/// (``KyushuShinkansenFares``, the same yen to the dollar).
///
/// - The Sanyo Shinkansen: JR West's own table of its current base fares
///   and express charges (現行 山陽新幹線［ひかり］［こだま］［さくら］
///   ［つばめ］, read 2027-01-02). An unreserved seat is ¥530 less than the
///   table's reserved one in the usual season, but where the table already
///   gives the unreserved one (特定特急料金, set in italics there).
/// - The Tokaido Shinkansen: the published fares of September 2026, with JR
///   Central's rule that an unreserved seat is ¥530 less.
/// - From the Sanyo Shinkansen onto the Kyushu Shinkansen: JR Kyushu's
///   rules since 2025-04-01 (its fare guide, pages 6 and 7): the base fare
///   over the whole way and the addition for the way in Kyushu beyond
///   Hakata, and each railway's own express charge.
enum SanyoTokaidoShinkansenFares {
    /// The stations of the Sanyo Shinkansen on the Kyushu map, from Hakata,
    /// with the tenths of a kilometre its fares count from there
    /// (運賃計算キロ).
    static let sanyo: [(name: String, english: String, tenthsKm: Int)] = [
        ("博多", "Hakata", 0), ("小倉", "Kokura", 672), ("新下關", "Shin-Shimonoseki", 862), ("厚狹", "Asa", 1128),
        ("新山口", "Shin-Yamaguchi", 1479), ("德山", "Tokuyama", 1922), ("新岩國", "Shin-Iwakuni", 2437),
    ]

    /// The fares between them in yen, and the part of each that is the
    /// express charge: each pair once, the station nearer Hakata first.
    static let sanyoYen: [[(total: Int64, express: Int64)]] = [
        // 博多 to 小倉, 新下關, 厚狹, 新山口, 德山, 新岩國
        [(2_160, 990), (3_280, 1_760), (4_510, 2_530), (5_170, 2_530), (5_940, 2_530), (7_910, 3_400)],
        // 小倉 to 新下關 …
        [(1_200, 870), (2_620, 1_760), (3_280, 1_760), (4_840, 2_530), (5_610, 2_530)],
        [(1_380, 870), (2_160, 990), (4_510, 2_530), (5_170, 2_530)],
        [(1_550, 870), (3_100, 1_760), (4_840, 2_530)],
        [(1_640, 870), (3_450, 1_760)],
        [(1_860, 870)],
    ]

    /// The fares in yen between the stations of the Kansai map.
    static let kansaiYen: [(a: String, b: String, yen: Int64)] = [
        ("新神戶", "新大阪", 1_530), ("新大阪", "京都", 1_450), ("京都", "米原", 2_160),
        ("新大阪", "米原", 4_510), ("新神戶", "京都", 2_870), ("新神戶", "米原", 5_170),
    ]

    /// Their names in English, where a game begun in English names them so.
    static let kansaiEnglish = ["新神戶": "Shin-Kobe", "新大阪": "Shin-Osaka", "京都": "Kyoto", "米原": "Maibara"]

    /// The fares `world`'s stations have, by their names, or `nil` for a
    /// pair these railways do not run between.
    static func yen(between a: String, and b: String) -> Int64? {
        if let pair = kansaiYen.first(where: { same($0.a, a) && same($0.b, b) || same($0.a, b) && same($0.b, a) }) { return pair.yen }
        func sanyoIndex(_ name: String) -> Int? { sanyo.firstIndex { $0.name == name || $0.english == name } }
        func kyushuIndex(_ name: String) -> Int? { KyushuShinkansenFares.stations.firstIndex { $0.chinese == name || $0.english == name } }
        if let i = sanyoIndex(a), let j = sanyoIndex(b) {
            return i == j ? nil : sanyoYen[min(i, j)][abs(i - j) - 1].total
        }
        // Past Hakata: one station on each railway.
        for (north, south) in [(a, b), (b, a)] {
            if let i = sanyoIndex(north), i > 0, let j = kyushuIndex(south), j > 0 { return throughYen(sanyo: i, kyushu: j) }
        }
        return nil
    }

    private static func same(_ name: String, _ other: String) -> Bool { name == other || kansaiEnglish[name] == other }

    /// The fare in yen from station `i` of ``sanyo`` to station `j` of the
    /// Kyushu Shinkansen, both past Hakata.
    static func throughYen(sanyo i: Int, kyushu j: Int) -> Int64 {
        let kyushu = KyushuShinkansenFares.operatingTenthsKm(between: 0, and: j)
        return band(standardBands, tenthsKm: sanyo[i].tenthsKm + kyushu) + band(kyushuAdditions, tenthsKm: kyushu)
            + sanyoYen[0][i - 1].express + KyushuShinkansenFares.unreservedExpressJPY(between: 0, and: j)
    }

    /// The base fares the railways of Honshu and Kyushu reckon a way over
    /// both by (基準額), by the last whole kilometre of each band, as far as
    /// Shin-Iwakuni to Kagoshima-Chuo.
    static let standardBands: [(km: Int, yen: Int64)] = [
        (100, 1_690), (120, 1_980), (140, 2_310), (160, 2_640), (180, 3_080), (200, 3_410), (220, 3_740), (240, 4_070), (260, 4_510),
        (280, 4_840), (300, 5_170), (320, 5_500), (340, 5_720), (360, 6_050), (380, 6_380), (400, 6_600), (420, 6_930), (440, 7_150),
        (460, 7_480), (480, 7_700), (500, 8_030), (520, 8_360), (540, 8_580),
    ]

    /// What the way in Kyushu adds to it (加算額), from Hakata, by its last
    /// whole kilometre.
    static let kyushuAdditions: [(km: Int, yen: Int64)] = [
        (30, 150), (35, 170), (40, 190), (45, 220), (50, 230), (60, 310), (70, 340), (80, 390), (90, 410), (120, 440), (140, 550),
        (180, 660), (220, 770), (260, 880), (280, 990), (300, 1_100),
    ]

    private static func band(_ bands: [(km: Int, yen: Int64)], tenthsKm: Int) -> Int64 {
        let km = (tenthsKm + 9) / 10
        return bands.first { km <= $0.km }?.yen ?? bands[bands.count - 1].yen
    }

    /// Gives every pair of `world`'s stations on these railways its fare,
    /// the first station of each name, keeping the fares of every other
    /// pair.
    static func apply(to world: inout GameWorld) throws(GameError) {
        var names: Set<String> = []
        let stations = world.stations.filter { !$0.isDepot && !$0.isSignal && names.insert($0.name).inserted }
        try world.addHighSpeedFares(stations.indices.flatMap { i in
            stations[(i + 1)...].compactMap { other in
                yen(between: stations[i].name, and: other.name).map {
                    HighSpeedFare(between: stations[i].id, and: other.id, fare: KyushuShinkansenFares.money(fromJPY: $0))
                }
            }
        })
    }
}

extension HighSpeedFares {
    /// Decision 2565: gives every two of `stations`, the High Speed Rail's
    /// from Nangang to Zuoying, the real fare the demo's trips pay
    /// (``standard``), keeping the fares of every other pair.
    static func apply(along stations: [StationID], to world: inout GameWorld) throws(GameError) {
        guard stations.count == standard.count else { return }
        try world.addHighSpeedFares(stations.indices.flatMap { i in
            stations.indices.filter { $0 > i }.map { j in HighSpeedFare(between: stations[i], and: stations[j], fare: standard[i][j]) }
        })
    }
}

extension GameWorld {
    /// Decision 2565: sets `fares` among the high-speed fares (decision
    /// 325), in place of those their pairs had; the other pairs keep theirs.
    fileprivate mutating func addHighSpeedFares(_ fares: [HighSpeedFare]) throws(GameError) {
        struct Pair: Hashable { let from: StationID, to: StationID }
        let given = Set(fares.map { Pair(from: $0.from, to: $0.to) })
        try setHighSpeedFares(accounts.highSpeedFares.filter { !given.contains(Pair(from: $0.from, to: $0.to)) } + fares)
    }
}
