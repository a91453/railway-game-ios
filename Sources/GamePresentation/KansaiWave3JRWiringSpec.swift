// Decision 1471 (KANSAI-WAVE3-JR-WIRING-SPEC): the Swift side of the last
// group of Kansai Wave 3 lines, JR West's three: the Gakkentoshi
// (Katamachi) Line `jrwest:H`, the JR Tozai Line `jrwest:HZ` and the JR
// Takarazuka (Fukuchiyama) Line `jrwest:G`, the `3B` block of decision
// 1369's contract (`tools/kansai-map/kansai_wave3_spec.json`) and the
// lines decision 1435 drew (`tools/kansai-map/kansai_wave3b_lines.json`),
// row for row.
//
// With them: the stations that are one station with a line on sale
// (``KansaiWave3JRJoin``), the level declarations the purchase will need
// and which of them must stand alike or one over another
// (``KansaiWave3JRTrackLevels``), the Tozai Line's trains running through
// onto the other two (``KansaiWave3JRThroughRun``), the Takarazuka Line's
// trains on the Kyoto-Kobe Line's track from Osaka to Amagasaki
// (``KansaiWave3JRSharedTrack``), what each line needs on sale before it
// (``KansaiWave3JRPrerequisite``), the stations that must stay apart
// (``KansaiWave3JRStationBoundary``), the single track from Kizu to
// Matsuiyamate and where trains pass on it
// (``KansaiWave3JRSingleTrackContract``) and the Japanese readings
// (``KansaiWave3JRPronunciationOverrides``). ``KansaiWave3JRWiringChecker``
// holds them to each other and to decisions 1380's and 1381's tables.
//
// Data and checks only: nothing here lays track, sells a line, changes a
// map pack, a save, GameCore or ``RealTrackLevel/declared``. The wiring
// that does reads these tables, and `KansaiWave3JRWiringTests` holds them
// to the repository's JSON row by row.

/// How likely a station name is to be misread by a Japanese voice.
enum KansaiWave3JRTTSRisk: String, Hashable, Sendable, CaseIterable {
    case low = "低"
    case medium = "中"
    case high = "高"
}

/// Whom a station row belongs to (decision 1369 §1): a station these lines
/// build, or one the map already has.
enum KansaiWave3JRStationStatus: String, Hashable, Sendable, CaseIterable {
    case new
    case existing
    case shared
}

/// One station of a JR line, as the contract lists it.
struct KansaiWave3JRStation: Hashable, Sendable {
    /// JR West's station number (with the contract's `Z` for the Tozai
    /// Line's row of Kyobashi).
    var code: String
    /// The Traditional Chinese name, also the station's voice key.
    var zhKey: String
    var jaName: String
    var enName: String
    /// The reading in hiragana (the long-vowel mark allowed).
    var hiraganaReading: String
    var ttsRisk: KansaiWave3JRTTSRisk
    /// The station body, `jrwest|<zhKey>`: rows with one key are one
    /// station.
    var canonicalStationKey: String
    var status: KansaiWave3JRStationStatus

    init(
        _ code: String, _ zhKey: String, _ jaName: String, _ enName: String, _ hiraganaReading: String,
        _ ttsRisk: KansaiWave3JRTTSRisk, _ canonicalStationKey: String, _ status: KansaiWave3JRStationStatus
    ) {
        self.code = code
        self.zhKey = zhKey
        self.jaName = jaName
        self.enName = enName
        self.hiraganaReading = hiraganaReading
        self.ttsRisk = ttsRisk
        self.canonicalStationKey = canonicalStationKey
        self.status = status
    }

    /// What a Japanese voice is given: the reading where the name is at
    /// risk, the name itself otherwise (the contract's `writtenText_ja`).
    var writtenTextJa: String { ttsRisk == .low ? jaName : hiraganaReading }
}

/// A JR line, its stations in the contract's order.
struct KansaiWave3JRLine: Hashable, Sendable {
    var id: String
    var zhName: String
    var jaName: String
    var enName: String
    var stations: [KansaiWave3JRStation]

    /// `jrwest`.
    var system: String { KansaiWave3BKey.system(of: id) }

    /// `<line>|<code>`, the contract's row reference.
    func row(_ station: KansaiWave3JRStation) -> String { "\(id)|\(station.code)" }

    /// `<line>|<zhKey>`, the key of ``RealTrackLevel/declared``.
    func levelKey(_ station: KansaiWave3JRStation) -> String { "\(id)|\(station.zhKey)" }

    /// Its stops by their Chinese names, as a sold line's are.
    var stops: [String] { stations.map(\.zhKey) }

    /// Its two ends' rows: where the purchase takes a station near the
    /// first stop as its own (``RealLineAcquisition/junctionReach``), the
    /// line laid from either end.
    var endRows: [String] { [stations.first, stations.last].compactMap { $0 }.map(row) }
}

enum KansaiWave3JRWiringSpec {
    static let gakkentoshi = KansaiWave3JRLine(
        id: "jrwest:H", zhName: "JR 學研都市線", jaName: "学研都市線", enName: "Gakkentoshi Line", stations: [
            .init("JR-H18", "木津", "木津", "Kizu", "きづ", .high, "jrwest|木津", .new),
            .init("JR-H19", "西木津", "西木津", "Nishikizu", "にしきづ", .medium, "jrwest|西木津", .new),
            .init("JR-H20", "祝園", "祝園", "Hosono", "ほうその", .high, "jrwest|祝園", .new),
            .init("JR-H21", "下狛", "下狛", "Shimokoma", "しもこま", .high, "jrwest|下狛", .new),
            .init("JR-H22", "JR三山木", "JR三山木", "JR Miyamaki", "じぇいあーるみやまき", .high, "jrwest|JR三山木", .new),
            .init("JR-H23", "同志社前", "同志社前", "Doshishamae", "どうししゃまえ", .high, "jrwest|同志社前", .new),
            .init("JR-H24", "京田邊", "京田辺", "Kyotanabe", "きょうたなべ", .medium, "jrwest|京田邊", .new),
            .init("JR-H25", "大住", "大住", "Osumi", "おおすみ", .high, "jrwest|大住", .new),
            .init("JR-H26", "松井山手", "松井山手", "Matsuiyamate", "まついやまて", .medium, "jrwest|松井山手", .new),
            .init("JR-H27", "長尾", "長尾", "Nagao", "ながお", .medium, "jrwest|長尾", .new),
            .init("JR-H28", "藤阪", "藤阪", "Fujisaka", "ふじさか", .medium, "jrwest|藤阪", .new),
            .init("JR-H29", "津田", "津田", "Tsuda", "つだ", .medium, "jrwest|津田", .new),
            .init("JR-H30", "河內磐船", "河内磐船", "Kawachi-Iwafune", "かわちいわふね", .high, "jrwest|河內磐船", .new),
            .init("JR-H31", "星田", "星田", "Hoshida", "ほしだ", .high, "jrwest|星田", .new),
            .init("JR-H32", "寢屋川公園", "寝屋川公園", "Neyagawa-Koen", "ねやがわこうえん", .medium, "jrwest|寢屋川公園", .new),
            .init("JR-H33", "忍之丘", "忍ケ丘", "Shinobugaoka", "しのぶがおか", .high, "jrwest|忍之丘", .new),
            .init("JR-H34", "四條畷", "四条畷", "Shijonawate", "しじょうなわて", .high, "jrwest|四條畷", .new),
            .init("JR-H35", "野崎", "野崎", "Nozaki", "のざき", .medium, "jrwest|野崎", .new),
            .init("JR-H36", "住道", "住道", "Suminodo", "すみのどう", .high, "jrwest|住道", .new),
            .init("JR-H37", "鴻池新田", "鴻池新田", "Konoike-shinden", "こうのいけしんでん", .medium, "jrwest|鴻池新田", .new),
            .init("JR-H38", "德庵", "徳庵", "Tokuan", "とくあん", .high, "jrwest|德庵", .new),
            .init("JR-H39", "放出", "放出", "Hanaten", "はなてん", .high, "jrwest|放出", .new),
            .init("JR-H40", "鴫野", "鴫野", "Shigino", "しぎの", .high, "jrwest|鴫野", .new),
            .init("JR-H41", "京橋", "京橋", "Kyobashi", "きょうばし", .low, "jrwest|京橋", .existing),
        ]
    )

    static let tozai = KansaiWave3JRLine(
        id: "jrwest:HZ", zhName: "JR 東西線", jaName: "JR東西線", enName: "JR Tozai Line", stations: [
            .init("JR-H41Z", "京橋", "京橋", "Kyobashi", "きょうばし", .low, "jrwest|京橋", .existing),
            .init("JR-H42", "大阪城北詰", "大阪城北詰", "Osakajo-kitazume", "おおさかじょうきたづめ", .medium, "jrwest|大阪城北詰", .new),
            .init("JR-H43", "大阪天滿宮", "大阪天満宮", "Osaka Temmangu", "おおさかてんまんぐう", .medium, "jrwest|大阪天滿宮", .new),
            .init("JR-H44", "北新地", "北新地", "Kitashinchi", "きたしんち", .medium, "jrwest|北新地", .new),
            .init("JR-H45", "新福島", "新福島", "Shin-Fukushima", "しんふくしま", .medium, "jrwest|新福島", .new),
            .init("JR-H46", "海老江", "海老江", "Ebie", "えびえ", .high, "jrwest|海老江", .new),
            .init("JR-H47", "御幣島", "御幣島", "Mitejima", "みてじま", .high, "jrwest|御幣島", .new),
            .init("JR-H48", "加島", "加島", "Kashima", "かしま", .medium, "jrwest|加島", .new),
            .init("JR-H49", "尼崎", "尼崎", "Amagasaki", "あまがさき", .low, "jrwest|尼崎", .existing),
        ]
    )

    static let takarazuka = KansaiWave3JRLine(
        id: "jrwest:G", zhName: "JR 寶塚線", jaName: "JR宝塚線", enName: "JR Takarazuka Line", stations: [
            .init("JR-G47", "大阪", "大阪", "Osaka", "おおさか", .low, "jrwest|大阪", .existing),
            .init("JR-G48", "塚本", "塚本", "Tsukamoto", "つかもと", .medium, "jrwest|塚本", .existing),
            .init("JR-G49", "尼崎", "尼崎", "Amagasaki", "あまがさき", .low, "jrwest|尼崎", .existing),
            .init("JR-G50", "塚口", "塚口", "Tsukaguchi", "つかぐち", .high, "jrwest|塚口", .new),
            .init("JR-G51", "猪名寺", "猪名寺", "Inadera", "いなでら", .high, "jrwest|猪名寺", .new),
            .init("JR-G52", "伊丹", "伊丹", "Itami", "いたみ", .medium, "jrwest|伊丹", .new),
            .init("JR-G53", "北伊丹", "北伊丹", "Kita-Itami", "きたいたみ", .medium, "jrwest|北伊丹", .new),
            .init("JR-G54", "川西池田", "川西池田", "Kawanishi-Ikeda", "かわにしいけだ", .medium, "jrwest|川西池田", .new),
            .init("JR-G55", "中山寺", "中山寺", "Nakayamadera", "なかやまでら", .high, "jrwest|中山寺", .new),
            .init("JR-G56", "寶塚", "宝塚", "Takarazuka", "たからづか", .medium, "jrwest|寶塚", .new),
            .init("JR-G57", "生瀨", "生瀬", "Namaze", "なまぜ", .high, "jrwest|生瀨", .new),
            .init("JR-G58", "西宮名鹽", "西宮名塩", "Nishinomiya-Najio", "にしのみやなじお", .high, "jrwest|西宮名鹽", .new),
            .init("JR-G59", "武田尾", "武田尾", "Takedao", "たけだお", .high, "jrwest|武田尾", .new),
            .init("JR-G60", "道場", "道場", "Dojo", "どうじょう", .medium, "jrwest|道場", .new),
            .init("JR-G61", "三田", "三田", "Sanda", "さんだ", .high, "jrwest|三田", .new),
            .init("JR-G62", "新三田", "新三田", "Shin-Sanda", "しんさんだ", .high, "jrwest|新三田", .new),
            .init("JR-G63", "廣野", "広野", "Hirono", "ひろの", .high, "jrwest|廣野", .new),
            .init("JR-G64", "相野", "相野", "Aino", "あいの", .high, "jrwest|相野", .new),
            .init("JR-G65", "藍本", "藍本", "Aimoto", "あいもと", .high, "jrwest|藍本", .new),
            .init("JR-G66", "草野", "草野", "Kusano", "くさの", .medium, "jrwest|草野", .new),
            .init("JR-G67", "古市", "古市", "Furuichi", "ふるいち", .high, "jrwest|古市", .new),
            .init("JR-G68", "南矢代", "南矢代", "Minami-Yashiro", "みなみやしろ", .high, "jrwest|南矢代", .new),
            .init("JR-G69", "篠山口", "篠山口", "Sasayamaguchi", "ささやまぐち", .high, "jrwest|篠山口", .new),
        ]
    )

    /// The three lines in the contract's order.
    static let lines = [gakkentoshi, tozai, takarazuka]

    /// 56 rows: 50 stations the three lines build, 6 rows on stations of
    /// lines on sale (Kyobashi twice, Amagasaki twice, Osaka, Tsukamoto),
    /// none on a station another row builds.
    static let expectedRows = 56
    static let expectedNewStations = 50
    static let expectedNewByLine = ["jrwest:H": 23, "jrwest:HZ": 7, "jrwest:G": 20]

    /// All three run 1,067 mm track under a 1,500 V wire, as the lines
    /// they join and run onto (decision 1391).
    static let traction = KansaiTraction.capeOverhead

    /// The lines on sale a row of these lines is one station with
    /// (`tools/kansai-map/kansai_contracts.py` `ON_SALE`, the contract's
    /// `game.lines`).
    static let joinedLinesOnSale = ["jrwest:A", "jrwest:O", "jrwest:HRK"]
}

// MARK: - Joins

/// Rows that are one station body (the contract's `shared`): each a
/// station of a line on sale, which every JR row of it reuses.
struct KansaiWave3JRJoin: Hashable, Sendable {
    var canonicalStationKey: String
    /// `<line>|<code>` of every row, these lines' and the lines on sale's,
    /// in the contract's order.
    var members: [String]

    static let wave3JR: [KansaiWave3JRJoin] = [
        // Kyobashi: the Gakkentoshi and Tozai Lines' ground platforms
        // under the Loop Line's viaduct (Keihan's is over it, one station
        // by decision 1349's storeys).
        .init(canonicalStationKey: "jrwest|京橋", members: ["jrwest:H|JR-H41", "jrwest:HZ|JR-H41Z", "jrwest:O|JR-O08"]),
        // Amagasaki: the Tozai Line's end beside the Kyoto-Kobe Line,
        // where the Takarazuka Line turns north.
        .init(canonicalStationKey: "jrwest|尼崎", members: ["jrwest:HZ|JR-H49", "jrwest:G|JR-G49", "jrwest:A|JR-A49"]),
        .init(canonicalStationKey: "jrwest|大阪", members: ["jrwest:G|JR-G47", "jrwest:A|JR-A47", "jrwest:O|JR-O11", "jrwest:HRK|JR-HRK03"]),
        .init(canonicalStationKey: "jrwest|塚本", members: ["jrwest:G|JR-G48", "jrwest:A|JR-A48"]),
    ]
}

// MARK: - Levels

/// A level and tier as ``RealTrackLevel/declared`` holds them.
struct KansaiWave3JRLevel: Hashable, Sendable {
    var level: RealTrackLevel
    var tier: Int

    init(_ level: RealTrackLevel, _ tier: Int) {
        self.level = level
        self.tier = tier
    }
}

/// Of two lines' platforms at one station, which stands under the other.
struct KansaiWave3JRLevelOrder: Hashable, Sendable {
    var station: String
    /// The level keys, `<line>|<zhKey>`.
    var lower: String
    var upper: String
}

/// The level declarations the three lines' wiring adds to
/// ``RealTrackLevel/declared``, the line-station pairs it leaves out, and
/// which platforms stand alike or one over another.
enum KansaiWave3JRTrackLevels {
    /// The contract's `trackLevels` of the three lines.
    static let contracted: [String: KansaiWave3JRLevel] = [
        // Osaka: beside the Kyoto-Kobe and Loop Lines on their viaduct.
        "jrwest:G|大阪": .init(.elevated, 0),
        // Kyobashi: on the ground under the Loop Line.
        "jrwest:H|京橋": .init(.ground, 0),
        "jrwest:HZ|京橋": .init(.ground, 0),
        // Amagasaki: three lines' platforms side by side on the ground.
        "jrwest:HZ|尼崎": .init(.ground, 0),
        "jrwest:G|尼崎": .init(.ground, 0),
        // Kitashinchi, under the ground, its own station beside Umeda's.
        "jrwest:HZ|北新地": .init(.underground, 0),
    ]

    /// The contract's `trackLevels` of a line on sale these lines meet,
    /// not yet in the game's.
    static let neighbours: [String: KansaiWave3JRLevel] = [
        "jrwest:A|尼崎": .init(.ground, 0),
    ]

    /// Written for a boundary: decision 1381's (``KansaiWave3BTrackLevels/proposed``)
    /// for Ebie beside the Sennichimae Line's Nodahanshin.
    static let proposed: [String: KansaiWave3JRLevel] = [
        "jrwest:HZ|海老江": .init(.underground, 0),
    ]

    /// All three.
    static var declared: [String: KansaiWave3JRLevel] {
        contracted.merging(neighbours) { own, _ in own }.merging(proposed) { own, _ in own }
    }

    /// The contract's `undeclared` of the three lines: JR's and Hankyu's
    /// Takarazuka are two stations and neither is declared (decision 1380).
    static let undeclared: [String] = [
        "jrwest:G|寶塚",
    ]

    /// Platforms of one station that stand at one level and tier, side by
    /// side (decision 848): two lines that run along each other there, or
    /// whose trains run from one onto the other.
    static let alike: [[String]] = [
        ["jrwest:G|大阪", "jrwest:A|大阪", "jrwest:O|大阪"],
        ["jrwest:H|京橋", "jrwest:HZ|京橋"],
        ["jrwest:HZ|尼崎", "jrwest:G|尼崎", "jrwest:A|尼崎"],
    ]

    /// Platforms one over another.
    static let orders: [KansaiWave3JRLevelOrder] = [
        // Kyobashi's three levels: JR's two lines on the ground, the Loop
        // Line across over them, Keihan over that (decision 1349).
        .init(station: "京橋", lower: "jrwest:H|京橋", upper: "jrwest:O|京橋"),
        .init(station: "京橋", lower: "jrwest:HZ|京橋", upper: "jrwest:O|京橋"),
        .init(station: "京橋", lower: "jrwest:O|京橋", upper: "keihan:KH|京橋"),
        // Osaka: Haruka under the ground (decision 1303), the Takarazuka
        // Line up beside the Kyoto-Kobe Line.
        .init(station: "大阪", lower: "jrwest:HRK|大阪", upper: "jrwest:G|大阪"),
    ]

    /// What the game declares today, read from ``RealTrackLevel/declared``.
    static var existing: [String: KansaiWave3JRLevel] {
        RealTrackLevel.declared.mapValues { KansaiWave3JRLevel($0.level, $0.tier) }
    }

    /// What decisions 1380 and 1381 declare for their lines and their
    /// neighbours, once wired.
    static var otherWaves: [String: KansaiWave3JRLevel] {
        var levels: [String: KansaiWave3JRLevel] = [:]
        for (key, value) in KansaiWave3ATrackLevels.declared { levels[key] = KansaiWave3JRLevel(value.level, value.tier) }
        for (key, value) in KansaiWave3BTrackLevels.declared {
            if let earlier = levels[key], earlier != KansaiWave3JRLevel(value.level, value.tier) { continue }
            levels[key] = KansaiWave3JRLevel(value.level, value.tier)
        }
        return levels
    }

    /// What decisions 1380 and 1381 leave out or measure first.
    static var otherWavesUndeclared: [String] {
        KansaiWave3ATrackLevels.undeclared + KansaiWave3BTrackLevels.undeclared + KansaiWave3BTrackLevels.surveyFirst
    }
}

// MARK: - Through running and shared track

/// A line's trains running on from its end onto another line, at a
/// station both have.
struct KansaiWave3JRThroughRun: Hashable, Sendable {
    var from: String
    var onto: String
    /// The station, by its Chinese name: an end of ``from``.
    var at: String
    /// The contract's `shared` key holding both lines there.
    var sharedKey: String
    /// ``onto``'s next stop the through trains run to.
    var onwardTo: String

    static let wave3JR: [KansaiWave3JRThroughRun] = [
        // The Tozai Line's trains go on as Gakkentoshi Line trains at
        // Kyobashi, and on to the Takarazuka Line northward at Amagasaki.
        .init(from: "jrwest:HZ", onto: "jrwest:H", at: "京橋", sharedKey: "jrwest|京橋", onwardTo: "鴫野"),
        .init(from: "jrwest:HZ", onto: "jrwest:G", at: "尼崎", sharedKey: "jrwest|尼崎", onwardTo: "塚口"),
    ]
}

/// A line's trains on another line's track, calling at its platforms.
struct KansaiWave3JRSharedTrack: Hashable, Sendable {
    var line: String
    var host: String
    /// The stops it shares, in its own order, from its first: the host's
    /// stops, one after another.
    var calls: [String]
    /// The host's main tracks there.
    var tracks: Int

    /// The Takarazuka Line's trains from Osaka by Tsukamoto to Amagasaki
    /// run on the Kyoto-Kobe Line's four tracks (decision 1435's
    /// `trackSections`), and leave them past Amagasaki for Tsukaguchi.
    static let takarazukaOnKyotoKobe = KansaiWave3JRSharedTrack(
        line: "jrwest:G", host: "jrwest:A", calls: ["大阪", "塚本", "尼崎"], tracks: 4
    )

    static let wave3JR = [takarazukaOnKyotoKobe]

    /// As decision 1264's corridor would say it: from the line's start
    /// to just past its last call. Not in ``SharedCorridorSpec/declared``:
    /// nothing lays it yet.
    var corridor: SharedCorridorSpec {
        SharedCorridorSpec(
            line: line, host: host, merge: .lineStart, diverge: .past(calls.last ?? ""), tracks: tracks, calls: calls
        )
    }
}

/// What must be on sale before a line can be wired, and the ends it is
/// sold between.
struct KansaiWave3JRPrerequisite: Hashable, Sendable {
    var line: String
    var from: String
    var to: String
    /// Lines on sale whose station a row of the line is.
    var joinsOnSale: [String]
    /// The line whose track it runs on, if any.
    var runsOn: String?
    /// Lines of this group its trains run on to (``KansaiWave3JRThroughRun``):
    /// both must be bought for a through train, neither for the line.
    var runsThroughOnto: [String]

    static let wave3JR: [KansaiWave3JRPrerequisite] = [
        .init(line: "jrwest:H", from: "木津", to: "京橋", joinsOnSale: ["jrwest:O"], runsOn: nil, runsThroughOnto: []),
        .init(line: "jrwest:HZ", from: "京橋", to: "尼崎", joinsOnSale: ["jrwest:O", "jrwest:A"], runsOn: nil,
              runsThroughOnto: ["jrwest:H", "jrwest:G"]),
        .init(line: "jrwest:G", from: "大阪", to: "篠山口", joinsOnSale: ["jrwest:A", "jrwest:O", "jrwest:HRK"], runsOn: "jrwest:A",
              runsThroughOnto: []),
    ]
}

// MARK: - Single track

/// The Gakkentoshi Line is single from Kizu to Matsuiyamate and double
/// from there to Kyobashi (decision 1435's `trackSections`, after Kizugawa
/// City). Of the single stretch's stations only Hosono, JR Miyamaki,
/// Kyotanabe and Osumi have a loop where trains pass; Nishikizu,
/// Shimokoma and Doshishamae have one track, and so has Kizu for this
/// line's trains.
struct KansaiWave3JRSingleTrackContract: Hashable, Sendable {
    var line: String
    var profile: RealLineTrackProfile
    /// Tracks at the single stretch's stations, as ``RealLineRuns/tracks``
    /// counts them: the main track and its loops.
    var stationTracks: [String: Int]
    /// Where the double track ends and most trains from Kyobashi turn.
    var cut: String

    static let gakkentoshi = KansaiWave3JRSingleTrackContract(
        line: "jrwest:H",
        profile: RealLineTrackProfile(lines: ["jrwest:H"], segments: [
            TrackSegmentSpec(from: "木津", to: "松井山手", tracks: 1),
            TrackSegmentSpec(from: "松井山手", to: "京橋", tracks: 2),
        ]),
        stationTracks: [
            "木津": 1, "西木津": 1, "祝園": 2, "下狛": 1, "JR三山木": 2, "同志社前": 1, "京田邊": 2, "大住": 2,
        ],
        cut: "松井山手"
    )

    /// The stations two trains pass at, by their names.
    func passingStations(stops: [String]) -> [String] {
        profile.passingStops(stops: stops, tracks: stationTracks).map { stops[$0] }
    }

    /// The single stretch's blocks.
    func blocks(stops: [String]) -> [RealLineTrackProfile.SingleTrackBlock] {
        profile.singleTrackBlocks(stops: stops, tracks: stationTracks)
    }

    /// The least time between two trains the same way over the single
    /// stretch, run as a single line is (one train the other way between
    /// them): twice the longest block's run, stops on the way and, at a
    /// dead end, a turn. `runs[i]` is leg `i`'s seconds.
    func leastHeadway(stops: [String], runs: [Int64], dwell: Int64, turn: Int64) -> Int64? {
        guard runs.count == stops.count - 1 else { return nil }
        return blocks(stops: stops).map { block in
            let run = runs[block.from..<block.to].reduce(0, +) + dwell * Int64(block.to - block.from - 1)
            return block.leastHeadway(run: run, turn: turn)
        }.max()
    }
}

// MARK: - Readings

/// The Japanese readings of the three lines' medium- and high-risk
/// station names, by each name a saved station may bear (Traditional
/// Chinese and Japanese), in the form ``CabAnnouncerPronunciation`` keeps
/// for Kansai. None of them is in the announcer's table yet.
enum KansaiWave3JRPronunciationOverrides {
    struct Entry: Hashable, Sendable {
        var zhKey: String
        var jaName: String
        var reading: String
        var risk: KansaiWave3JRTTSRisk
        /// The line whose row names the station first.
        var line: String
    }

    /// One entry per station name, in line order.
    static var entries: [Entry] { collect(from: KansaiWave3JRWiringSpec.lines) }

    static func collect(from lines: [KansaiWave3JRLine]) -> [Entry] {
        var seen: Set<String> = []
        var result: [Entry] = []
        for line in lines {
            for station in line.stations where station.ttsRisk != .low && seen.insert(station.zhKey).inserted {
                result.append(Entry(
                    zhKey: station.zhKey, jaName: station.jaName, reading: station.writtenTextJa, risk: station.ttsRisk, line: line.id
                ))
            }
        }
        return result
    }

    /// Display name (either language) to what the voice is given.
    static var japanese: [String: String] { table(of: entries) }

    static func table(of entries: [Entry]) -> [String: String] {
        var table: [String: String] = [:]
        for entry in entries {
            for key in [entry.zhKey, entry.jaName] where key != entry.reading {
                table[key] = entry.reading
            }
        }
        return table
    }

    /// The names the work order names as the riskiest to read.
    static let watched = ["放出", "四條畷", "同志社前", "住道", "鴻池新田", "海老江", "加島", "北伊丹", "道場"]
}

// MARK: - Boundaries

/// Two station bodies that must never be merged, and how the purchase is
/// kept from merging them.
///
/// The purchase takes a station within 450 m of a line's first stop as
/// that stop's own unless both are declared with no name in common
/// (``RealStationIdentity``), and a station of a stop's own name within
/// 450 m of any stop (decision 400); a stop between the ends meets a
/// station of another name only by its name.
struct KansaiWave3JRStationBoundary: Hashable, Sendable {
    enum Safeguard: Hashable, Sendable {
        /// Both stations are declared, under different names.
        case declaredLevels(ours: String, theirs: String)
        /// One name, neither declared (decision 1380's Takarazuka).
        case bothUndeclared(ours: String, theirs: String)
        /// Further apart than the junction reach.
        case beyondReach
        /// Different names, neither row an end of its line.
        case distinctNames

        /// Whether it keeps a line's end from taking the other station,
        /// within reach, as its own.
        var holdsAtAnEnd: Bool {
            switch self {
            case .declaredLevels, .beyondReach: true
            case .bothUndeclared, .distinctNames: false
            }
        }
    }

    var name: String
    var ours: String
    var theirs: String
    /// `<line>|<code>` of the JR row and of the other station's row (a
    /// line on sale's by `<line>|<zhKey>` where the contract has no row).
    var ourRow: String
    var theirRow: String
    /// The distance between the two stations' coordinates in the map pack
    /// or the contract; `nil` where one of the two has none yet.
    var candidateMetres: Int?
    var safeguard: Safeguard

    var sameName: Bool { KansaiWave3BKey.name(of: ours) == KansaiWave3BKey.name(of: theirs) }

    static let wave3JR: [KansaiWave3JRStationBoundary] = umeda + others

    /// Kitashinchi and Osaka among Umeda's stations; Osaka is the
    /// Takarazuka Line's first stop.
    static let umeda: [KansaiWave3JRStationBoundary] = [
        .init(
            name: "北新地≠JR大阪", ours: "jrwest|北新地", theirs: "jrwest|大阪",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "jrwest:G|JR-G47", candidateMetres: 437,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "jrwest:G|大阪")
        ),
        .init(
            name: "北新地≠阪急大阪梅田", ours: "jrwest|北新地", theirs: "hankyu|大阪梅田",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "hankyu:HKKB|HK-01K", candidateMetres: 783,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "hankyu:HKKB|大阪梅田")
        ),
        .init(
            name: "北新地≠阪神大阪梅田", ours: "jrwest|北新地", theirs: "hanshin|大阪梅田",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "hanshin:HS|大阪梅田", candidateMetres: 344,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "hanshin:HS|大阪梅田")
        ),
        .init(
            name: "北新地≠梅田", ours: "jrwest|北新地", theirs: "osakametro|梅田",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "osakametro:M|梅田", candidateMetres: 564,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "osakametro:M|梅田")
        ),
        .init(
            name: "北新地≠東梅田", ours: "jrwest|北新地", theirs: "osakametro|東梅田",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "osakametro:T|T20", candidateMetres: 344,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "osakametro:T|東梅田")
        ),
        .init(
            name: "北新地≠西梅田", ours: "jrwest|北新地", theirs: "osakametro|西梅田",
            ourRow: "jrwest:HZ|JR-H44", theirRow: "osakametro:Y|Y11", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "jrwest:HZ|北新地", theirs: "osakametro:Y|西梅田")
        ),
        .init(
            name: "JR大阪≠阪神大阪梅田", ours: "jrwest|大阪", theirs: "hanshin|大阪梅田",
            ourRow: "jrwest:G|JR-G47", theirRow: "hanshin:HS|大阪梅田", candidateMetres: 224,
            safeguard: .declaredLevels(ours: "jrwest:G|大阪", theirs: "hanshin:HS|大阪梅田")
        ),
        .init(
            name: "JR大阪≠梅田", ours: "jrwest|大阪", theirs: "osakametro|梅田",
            ourRow: "jrwest:G|JR-G47", theirRow: "osakametro:M|梅田", candidateMetres: 330,
            safeguard: .declaredLevels(ours: "jrwest:G|大阪", theirs: "osakametro:M|梅田")
        ),
        .init(
            name: "JR大阪≠阪急大阪梅田", ours: "jrwest|大阪", theirs: "hankyu|大阪梅田",
            ourRow: "jrwest:G|JR-G47", theirRow: "hankyu:HKKB|HK-01K", candidateMetres: 511,
            safeguard: .declaredLevels(ours: "jrwest:G|大阪", theirs: "hankyu:HKKB|大阪梅田")
        ),
    ]

    static let others: [KansaiWave3JRStationBoundary] = [
        .init(
            name: "新福島≠JR福島", ours: "jrwest|新福島", theirs: "jrwest|福島",
            ourRow: "jrwest:HZ|JR-H45", theirRow: "jrwest:O|福島", candidateMetres: 298,
            safeguard: .distinctNames
        ),
        .init(
            name: "新福島≠阪神福島", ours: "jrwest|新福島", theirs: "hanshin|福島",
            ourRow: "jrwest:HZ|JR-H45", theirRow: "hanshin:HS|福島", candidateMetres: 291,
            safeguard: .distinctNames
        ),
        .init(
            name: "海老江≠野田阪神", ours: "jrwest|海老江", theirs: "osakametro|野田阪神",
            ourRow: "jrwest:HZ|JR-H46", theirRow: "osakametro:S|S11", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "jrwest:HZ|海老江", theirs: "osakametro:S|野田阪神")
        ),
        .init(
            name: "海老江≠阪神野田", ours: "jrwest|海老江", theirs: "hanshin|野田",
            ourRow: "jrwest:HZ|JR-H46", theirRow: "hanshin:HS|野田", candidateMetres: 354,
            safeguard: .distinctNames
        ),
        .init(
            name: "大阪天滿宮≠南森町", ours: "jrwest|大阪天滿宮", theirs: "osakametro|南森町",
            ourRow: "jrwest:HZ|JR-H43", theirRow: "osakametro:T|T21", candidateMetres: 293,
            safeguard: .distinctNames
        ),
        .init(
            name: "JR尼崎≠阪神尼崎", ours: "jrwest|尼崎", theirs: "hanshin|尼崎",
            ourRow: "jrwest:HZ|JR-H49", theirRow: "hanshin:HS|尼崎", candidateMetres: 2001,
            safeguard: .beyondReach
        ),
        .init(
            name: "JR塚口≠阪急塚口", ours: "jrwest|塚口", theirs: "hankyu|塚口",
            ourRow: "jrwest:G|JR-G50", theirRow: "hankyu:HKKB|HK-06", candidateMetres: 822,
            safeguard: .beyondReach
        ),
        .init(
            name: "川西池田≠川西能勢口", ours: "jrwest|川西池田", theirs: "hankyu|川西能勢口",
            ourRow: "jrwest:G|JR-G54", theirRow: "hankyu:HKTB|HK-50", candidateMetres: 417,
            safeguard: .distinctNames
        ),
        .init(
            name: "中山寺≠中山觀音", ours: "jrwest|中山寺", theirs: "hankyu|中山觀音",
            ourRow: "jrwest:G|JR-G55", theirRow: "hankyu:HKTB|HK-53", candidateMetres: 532,
            safeguard: .beyondReach
        ),
        .init(
            name: "JR寶塚≠阪急寶塚", ours: "jrwest|寶塚", theirs: "hankyu|寶塚",
            ourRow: "jrwest:G|JR-G56", theirRow: "hankyu:HKTB|HK-56", candidateMetres: 202,
            safeguard: .bothUndeclared(ours: "jrwest:G|寶塚", theirs: "hankyu:HKTB|寶塚")
        ),
    ]

    /// The contract's `separate` groups with a station of these lines: no
    /// two keys of a group are one station.
    static let contractSeparateGroups: [[String]] = [
        ["hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"],
        ["hankyu|寶塚", "jrwest|寶塚"],
        ["hankyu|塚口", "jrwest|塚口"],
        ["jrwest|尼崎", "hanshin|尼崎"],
    ]

    /// Groups written here, likewise (decision 1381's Nodahanshin group
    /// among them).
    static let writtenSeparateGroups: [[String]] = [
        ["jrwest|新福島", "jrwest|福島", "hanshin|福島"],
        ["osakametro|野田阪神", "hanshin|野田", "jrwest|海老江"],
        ["jrwest|大阪天滿宮", "osakametro|南森町"],
        ["jrwest|川西池田", "hankyu|川西能勢口"],
        ["jrwest|中山寺", "hankyu|中山觀音"],
    ]

    static let separateGroups: [[String]] = contractSeparateGroups + writtenSeparateGroups
}

// MARK: - Checker

/// What the checker finds wrong.
enum KansaiWave3JRWiringProblem: Hashable, Sendable {
    case duplicateCode(String)
    case emptyField(String)
    case notHiragana(String)
    case countMismatch(String)
    /// Two station bodies that must stay apart are one.
    case merged(String, String)
    case joinBroken(String)
    case unjoinedRow(String)
    /// A level key names a station its line does not have.
    case unknownStation(String)
    case missingLevel(String)
    /// Two tables, or a table and the game, declare one key differently.
    case levelConflict(String)
    case mustStayUndeclared(String)
    /// Platforms said to stand alike do not.
    case notAlike(String)
    case wrongOrder(String)
    case readingConflict(String)
    case unsafeBoundary(String)
    case throughBroken(String)
    case sharedTrackBroken(String)
    case prerequisiteBroken(String)
    /// The single stretch is laid double, or the double one single.
    case doubleOnSingle(String)
    case singleOnDouble(String)
    case noPassingStation(String)
}

struct KansaiWave3JRWiringChecker: Sendable {
    var lines: [KansaiWave3JRLine] = KansaiWave3JRWiringSpec.lines
    var joins: [KansaiWave3JRJoin] = KansaiWave3JRJoin.wave3JR
    var levels: [String: KansaiWave3JRLevel] = KansaiWave3JRTrackLevels.declared
    var undeclared: [String] = KansaiWave3JRTrackLevels.undeclared
    var existingLevels: [String: KansaiWave3JRLevel] = KansaiWave3JRTrackLevels.existing
    var otherWaveLevels: [String: KansaiWave3JRLevel] = KansaiWave3JRTrackLevels.otherWaves
    var otherWaveUndeclared: [String] = KansaiWave3JRTrackLevels.otherWavesUndeclared
    var alike: [[String]] = KansaiWave3JRTrackLevels.alike
    var orders: [KansaiWave3JRLevelOrder] = KansaiWave3JRTrackLevels.orders
    var through: [KansaiWave3JRThroughRun] = KansaiWave3JRThroughRun.wave3JR
    var sharedTracks: [KansaiWave3JRSharedTrack] = KansaiWave3JRSharedTrack.wave3JR
    var prerequisites: [KansaiWave3JRPrerequisite] = KansaiWave3JRPrerequisite.wave3JR
    var boundaries: [KansaiWave3JRStationBoundary] = KansaiWave3JRStationBoundary.wave3JR
    var separateGroups: [[String]] = KansaiWave3JRStationBoundary.separateGroups
    var singleTrack: KansaiWave3JRSingleTrackContract = .gakkentoshi
    /// The stops of the lines on sale they meet, by line.
    var onSaleStops: [String: [String]] = [:]
    /// Readings other tables give names (decisions 1380 and 1381).
    var otherReadings: [String: String] = KansaiWave3APronunciationOverrides.japanese
        .merging(KansaiWave3BPronunciationOverrides.japanese) { first, _ in first }

    private var rows: [(line: KansaiWave3JRLine, station: KansaiWave3JRStation)] {
        lines.flatMap { line in line.stations.map { (line: line, station: $0) } }
    }

    private func stationRow(at reference: String) -> KansaiWave3JRStation? {
        for line in lines {
            if let station = line.stations.first(where: { line.row($0) == reference }) { return station }
        }
        return nil
    }

    private func level(_ key: String) -> KansaiWave3JRLevel? { levels[key] ?? existingLevels[key] ?? otherWaveLevels[key] }

    /// Everything wrong with the tables, each problem once.
    func problems() -> [KansaiWave3JRWiringProblem] {
        var found = rowProblems()
        found += countProblems()
        found += joinProblems()
        found += levelProblems()
        found += throughProblems()
        found += sharedTrackProblems()
        found += prerequisiteProblems()
        found += boundaryProblems()
        found += separationProblems()
        found += readingProblems()
        found += singleTrackProblems()
        var unique: [KansaiWave3JRWiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    /// Rows: unique codes, no blank field, hiragana readings, each JR's
    /// station by its Chinese name.
    private func rowProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        for line in lines {
            var codes: Set<String> = []
            for station in line.stations {
                let reference = line.row(station)
                if !codes.insert(station.code).inserted { found.append(.duplicateCode(reference)) }
                let fields = [station.code, station.zhKey, station.jaName, station.enName, station.hiraganaReading, station.canonicalStationKey]
                if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(reference)) }
                if !KansaiWave3BPronunciationOverrides.isHiragana(station.hiraganaReading) { found.append(.notHiragana(reference)) }
                let natural = "\(line.system)|\(station.zhKey)"
                if station.canonicalStationKey != natural { found.append(.merged(natural, station.canonicalStationKey)) }
            }
        }
        return found
    }

    private func countProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        let all = rows
        if all.count != KansaiWave3JRWiringSpec.expectedRows { found.append(.countMismatch("rows \(all.count)")) }
        let new = all.filter { $0.station.status == .new }
        if new.count != KansaiWave3JRWiringSpec.expectedNewStations { found.append(.countMismatch("new \(new.count)")) }
        if Set(new.map { $0.station.canonicalStationKey }).count != new.count { found.append(.countMismatch("new rows sharing a body")) }
        for line in lines where line.stations.filter({ $0.status == .new }).count != KansaiWave3JRWiringSpec.expectedNewByLine[line.id] {
            found.append(.countMismatch(line.id))
        }
        return found
    }

    /// Joins: every JR row a join names is that body and `existing`, the
    /// other members are lines on sale of one operator, and every row that
    /// builds nothing is in one.
    private func joinProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        let own = Set(lines.map(\.id))
        var joinedRows: Set<String> = []
        for join in joins {
            let body = KansaiWave3BKey.bodyOperator(of: join.canonicalStationKey)
            if join.members.contains(where: { KansaiWave3BKey.system(of: $0) != body }) { found.append(.joinBroken(join.canonicalStationKey)) }
            let ours = join.members.filter { own.contains(KansaiWave3BKey.line(of: $0)) }
            let theirs = join.members.filter { !own.contains(KansaiWave3BKey.line(of: $0)) }
            if ours.isEmpty || theirs.isEmpty { found.append(.joinBroken(join.canonicalStationKey)) }
            for member in theirs where !KansaiWave3JRWiringSpec.joinedLinesOnSale.contains(KansaiWave3BKey.line(of: member)) {
                found.append(.joinBroken(member))
            }
            for member in ours {
                joinedRows.insert(member)
                let station = stationRow(at: member)
                if station?.canonicalStationKey != join.canonicalStationKey || station?.status != .existing {
                    found.append(.joinBroken(member))
                }
            }
        }
        for (line, station) in rows where station.status != .new && !joinedRows.contains(line.row(station)) {
            found.append(.unjoinedRow(line.row(station)))
        }
        var byBody: [String: [String]] = [:]
        for (line, station) in rows { byBody[station.canonicalStationKey, default: []].append(line.row(station)) }
        for (body, members) in byBody.sorted(by: { $0.key < $1.key }) where members.count > 1 {
            let named = joins.first { $0.canonicalStationKey == body }?.members ?? []
            if !members.allSatisfy({ named.contains($0) }) { found.append(.joinBroken(body)) }
        }
        return found
    }

    /// Levels: these agree with the game's and with decisions 1380's and
    /// 1381's, the left-out stay out everywhere, each own key names a
    /// station of its line, alike platforms are alike and stacked ones in
    /// order.
    private func levelProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        for (key, wanted) in levels.sorted(by: { $0.key < $1.key }) {
            if let have = existingLevels[key], have != wanted { found.append(.levelConflict(key)) }
            if let other = otherWaveLevels[key], other != wanted { found.append(.levelConflict(key)) }
            if otherWaveUndeclared.contains(key) { found.append(.mustStayUndeclared(key)) }
        }
        for key in undeclared where levels[key] != nil || existingLevels[key] != nil || otherWaveLevels[key] != nil {
            found.append(.mustStayUndeclared(key))
        }
        for key in levels.keys.sorted() + undeclared {
            guard let line = lines.first(where: { $0.id == KansaiWave3BKey.line(of: key) }) else { continue }
            if !line.stops.contains(KansaiWave3BKey.name(of: key)) { found.append(.unknownStation(key)) }
        }
        for group in alike {
            let declared = group.compactMap { level($0) }
            if declared.count != group.count {
                for key in group where level(key) == nil { found.append(.missingLevel(key)) }
            } else if Set(declared).count > 1 {
                found.append(.notAlike(group[0]))
            }
        }
        for order in orders {
            guard let lower = level(order.lower) else { found.append(.missingLevel(order.lower)); continue }
            guard let upper = level(order.upper) else { found.append(.missingLevel(order.upper)); continue }
            if (lower.level.rawValue, lower.tier) >= (upper.level.rawValue, upper.tier) { found.append(.wrongOrder(order.station)) }
        }
        return found
    }

    /// Through runs: from an end of one line onto a stop of the other,
    /// joined in one body, on one level, and on to the stop next to it.
    private func throughProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        for run in through {
            let name = "\(run.from)>\(run.onto)@\(run.at)"
            guard let from = lines.first(where: { $0.id == run.from }), let onto = lines.first(where: { $0.id == run.onto }) else {
                found.append(.throughBroken(name))
                continue
            }
            if from.stops.first != run.at && from.stops.last != run.at { found.append(.throughBroken(name)) }
            guard let index = onto.stops.firstIndex(of: run.at) else {
                found.append(.throughBroken(name))
                continue
            }
            let neighbours = [index - 1, index + 1].filter { onto.stops.indices.contains($0) }.map { onto.stops[$0] }
            if !neighbours.contains(run.onwardTo) { found.append(.throughBroken(name)) }
            guard let join = joins.first(where: { $0.canonicalStationKey == run.sharedKey }),
                  join.members.contains(where: { KansaiWave3BKey.line(of: $0) == run.from }),
                  join.members.contains(where: { KansaiWave3BKey.line(of: $0) == run.onto }) else {
                found.append(.throughBroken(name))
                continue
            }
            let a = level("\(run.from)|\(run.at)"), b = level("\(run.onto)|\(run.at)")
            if a == nil || a != b { found.append(.throughBroken(name)) }
        }
        return found
    }

    /// Shared track: the calls are the line's first stops and the host's,
    /// one after another, each a join, on one level with the host's.
    private func sharedTrackProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        for shared in sharedTracks {
            let name = "\(shared.line) on \(shared.host)"
            guard let line = lines.first(where: { $0.id == shared.line }), !shared.calls.isEmpty else {
                found.append(.sharedTrackBroken(name))
                continue
            }
            if Array(line.stops.prefix(shared.calls.count)) != shared.calls { found.append(.sharedTrackBroken(name)) }
            if let host = onSaleStops[shared.host] {
                guard let start = host.firstIndex(of: shared.calls[0]),
                      Array(host.dropFirst(start).prefix(shared.calls.count)) == shared.calls else {
                    found.append(.sharedTrackBroken(name))
                    continue
                }
            }
            if ![2, 4].contains(shared.tracks) { found.append(.sharedTrackBroken(name)) }
            for call in shared.calls {
                let joined = joins.contains { join in
                    KansaiWave3BKey.name(of: join.canonicalStationKey) == call
                        && join.members.contains { KansaiWave3BKey.line(of: $0) == shared.line }
                        && join.members.contains { KansaiWave3BKey.line(of: $0) == shared.host }
                }
                if !joined { found.append(.sharedTrackBroken("\(name) \(call)")) }
                if level("\(shared.line)|\(call)") != level("\(shared.host)|\(call)") { found.append(.sharedTrackBroken("\(name) \(call)")) }
            }
        }
        return found
    }

    /// Prerequisites: the ends are the line's, and the lines on sale it
    /// needs are exactly those its joins name.
    private func prerequisiteProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        let own = Set(lines.map(\.id))
        for line in lines {
            guard let need = prerequisites.first(where: { $0.line == line.id }) else {
                found.append(.prerequisiteBroken(line.id))
                continue
            }
            if need.from != line.stops.first || need.to != line.stops.last { found.append(.prerequisiteBroken(line.id)) }
            var joined: [String] = []
            for join in joins where join.members.contains(where: { KansaiWave3BKey.line(of: $0) == line.id }) {
                for member in join.members {
                    let other = KansaiWave3BKey.line(of: member)
                    if !own.contains(other), !joined.contains(other) { joined.append(other) }
                }
            }
            if Set(joined) != Set(need.joinsOnSale) || joined.count != need.joinsOnSale.count { found.append(.prerequisiteBroken(line.id)) }
            if let host = need.runsOn, !sharedTracks.contains(where: { $0.line == line.id && $0.host == host }) {
                found.append(.prerequisiteBroken(line.id))
            }
            let onto = through.filter { $0.from == line.id }.map(\.onto)
            if Set(onto) != Set(need.runsThroughOnto) { found.append(.prerequisiteBroken(line.id)) }
        }
        return found
    }

    private func boundaryProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        let reach = KansaiWave3BWiringSpec.junctionReachMetres
        let ends = Set(lines.flatMap(\.endRows))
        for boundary in boundaries {
            if boundary.ours == boundary.theirs { found.append(.merged(boundary.ours, boundary.theirs)) }
            if let station = stationRow(at: boundary.ourRow) {
                if station.canonicalStationKey != boundary.ours { found.append(.merged(boundary.ours, station.canonicalStationKey)) }
            } else {
                found.append(.joinBroken(boundary.ourRow))
            }
            for join in joins where join.members.contains(boundary.ourRow) && join.members.contains(boundary.theirRow) {
                found.append(.merged(boundary.ours, boundary.theirs))
            }
            let near = boundary.candidateMetres.map { $0 <= reach } ?? true
            switch boundary.safeguard {
            case .declaredLevels(let ours, let theirs):
                for key in [ours, theirs] where level(key) == nil { found.append(.missingLevel(key)) }
                if boundary.sameName || KansaiWave3BKey.name(of: ours) == KansaiWave3BKey.name(of: theirs) {
                    found.append(.unsafeBoundary(boundary.name))
                }
            case .bothUndeclared(let ours, let theirs):
                for key in [ours, theirs] where level(key) != nil { found.append(.mustStayUndeclared(key)) }
                if !undeclared.contains(ours) && !otherWaveUndeclared.contains(ours) { found.append(.mustStayUndeclared(ours)) }
                if !undeclared.contains(theirs) && !otherWaveUndeclared.contains(theirs) { found.append(.mustStayUndeclared(theirs)) }
            case .beyondReach:
                if near { found.append(.unsafeBoundary(boundary.name)) }
            case .distinctNames:
                if boundary.sameName || ends.contains(boundary.ourRow) || ends.contains(boundary.theirRow) {
                    found.append(.unsafeBoundary(boundary.name))
                }
            }
            // A line's end takes a station within reach as its own unless
            // both are declared.
            let atEnd = ends.contains(boundary.ourRow) || ends.contains(boundary.theirRow)
            if atEnd, near, !boundary.safeguard.holdsAtAnEnd { found.append(.unsafeBoundary(boundary.name)) }
        }
        return found
    }

    /// No join puts two keys of a separate group in one station, and no
    /// group names a station twice.
    private func separationProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        for group in separateGroups where Set(group).count != group.count {
            found.append(.merged(group[0], group[0]))
        }
        for join in joins {
            var keys: Set<String> = [join.canonicalStationKey]
            for member in join.members {
                if let station = stationRow(at: member) {
                    keys.insert("\(KansaiWave3BKey.system(of: member))|\(station.zhKey)")
                    keys.insert(station.canonicalStationKey)
                }
            }
            for group in separateGroups {
                let inside = group.filter { keys.contains($0) }
                if inside.count > 1 { found.append(.merged(inside[0], inside[1])) }
            }
        }
        return found
    }

    /// Readings: one reading and one risk per name, here and against the
    /// other waves' tables.
    private func readingProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        var readings: [String: String] = [:]
        var risks: [String: KansaiWave3JRTTSRisk] = [:]
        for (_, station) in rows {
            if let earlier = risks[station.zhKey], earlier != station.ttsRisk { found.append(.readingConflict(station.zhKey)) }
            risks[station.zhKey] = station.ttsRisk
            for key in [station.zhKey, station.jaName] {
                if let earlier = readings[key], earlier != station.hiraganaReading { found.append(.readingConflict(key)) }
                readings[key] = station.hiraganaReading
                if station.ttsRisk != .low, let other = otherReadings[key], other != station.writtenTextJa {
                    found.append(.readingConflict(key))
                }
            }
        }
        let table = KansaiWave3JRPronunciationOverrides.table(of: KansaiWave3JRPronunciationOverrides.collect(from: lines))
        for (name, reading) in table where table[reading] != nil { found.append(.readingConflict(name)) }
        return found
    }

    /// The single stretch: one track from the line's start to the cut and
    /// two beyond, as the profile lays it; every block between two places
    /// trains pass, and none of them a double leg.
    private func singleTrackProblems() -> [KansaiWave3JRWiringProblem] {
        var found: [KansaiWave3JRWiringProblem] = []
        guard let line = lines.first(where: { $0.id == singleTrack.line }) else {
            return [.noPassingStation(singleTrack.line)]
        }
        let stops = line.stops
        guard let legs = singleTrack.profile.legs(stops: stops), let cut = stops.firstIndex(of: singleTrack.cut) else {
            return [.noPassingStation(singleTrack.line)]
        }
        for leg in legs.indices {
            let name = "\(stops[leg])-\(stops[leg + 1])"
            if leg < cut, legs[leg] != 1 { found.append(.doubleOnSingle(name)) }
            if leg >= cut, legs[leg] != 2 { found.append(.singleOnDouble(name)) }
        }
        let cuts = singleTrack.profile.cuts(stops: stops)
        if cuts.map(\.name) != [singleTrack.cut] { found.append(.doubleOnSingle(singleTrack.cut)) }
        for name in singleTrack.stationTracks.keys.sorted() {
            guard let index = stops.firstIndex(of: name) else { found.append(.unknownStation("\(line.id)|\(name)")); continue }
            if index >= cut { found.append(.singleOnDouble(name)) }
        }
        let passing = Set(singleTrack.passingStations(stops: stops))
        if !passing.contains(singleTrack.cut) { found.append(.noPassingStation(singleTrack.cut)) }
        if passing.count < 2 { found.append(.noPassingStation(line.id)) }
        return found
    }
}
