// Decision 1380 (KANSAI-WAVE3A-WIRING-SPEC): the Swift side of decision
// 1369's Wave 3A contract (`tools/kansai-map/kansai_wave3_spec.json`):
// the Kita-Osaka Kyuko (NB), Hankyu Kobe Line (HKKB), Hankyu Takarazuka
// Line (HKTB) and Osaka Metro Tanimachi Line (T), station by station, with
// the joins to lines the map already sells, the level declarations the
// purchase will need, the stations that must stay apart, the Japanese
// readings for announcements and the trains each line is to run.
//
// Data and checks only: nothing here lays track, sells a line, changes a
// map pack, a save or ``RealTrackLevel/declared``. The wiring that does
// reads these tables, and `KansaiWave3AWiringTests` holds them to the
// JSON contract row by row.

/// How likely a station name is to be misread by a Japanese voice.
enum KansaiWave3ATTSRisk: String, Hashable, Sendable, CaseIterable {
    case low = "低"
    case medium = "中"
    case high = "高"
}

/// Whom a station row belongs to (decision 1369 §1): a station this wave
/// builds, one the map already has, or one another row builds.
enum KansaiWave3AStationStatus: String, Hashable, Sendable, CaseIterable {
    case new
    case existing
    case shared
}

/// One station of a Wave 3A line, as the contract lists it.
struct KansaiWave3AStation: Hashable, Sendable {
    /// The operator's station number (with the contract's branch suffix).
    var code: String
    /// The Traditional Chinese name, also the station's voice key.
    var zhKey: String
    var jaName: String
    var enName: String
    /// The reading in hiragana (the long-vowel mark allowed).
    var hiraganaReading: String
    var ttsRisk: KansaiWave3ATTSRisk
    /// The station body, `<operator>|<zhKey>`: rows with one key are one
    /// station.
    var canonicalStationKey: String
    var status: KansaiWave3AStationStatus

    init(
        _ code: String, _ zhKey: String, _ jaName: String, _ enName: String, _ hiraganaReading: String,
        _ ttsRisk: KansaiWave3ATTSRisk, _ canonicalStationKey: String, _ status: KansaiWave3AStationStatus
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

/// A Wave 3A line, its stations in the contract's order.
struct KansaiWave3ALine: Hashable, Sendable {
    var id: String
    var zhName: String
    var stations: [KansaiWave3AStation]

    /// `<line>|<code>`, the contract's row reference.
    func row(_ station: KansaiWave3AStation) -> String { "\(id)|\(station.code)" }

    /// `<line>|<zhKey>`, the key of ``RealTrackLevel/declared``.
    func levelKey(_ station: KansaiWave3AStation) -> String { "\(id)|\(station.zhKey)" }
}

enum KansaiWave3AWiringSpec {
    static let kitaOsakaNB = KansaiWave3ALine(
        id: "kitaosaka:NB", zhName: "北大阪急行", stations: [
            .init("M06", "箕面萱野", "箕面萱野", "Minoh-kayano", "みのおかやの", .high, "kitaosaka|箕面萱野", .new),
            .init("M07", "箕面船場阪大前", "箕面船場阪大前", "Minoh-semba-handai-mae", "みのおせんばはんだいまえ", .high, "kitaosaka|箕面船場阪大前", .new),
            .init("M08", "千里中央", "千里中央", "Senri-chuo", "せんりちゅうおう", .medium, "kitaosaka|千里中央", .new),
            .init("M09", "桃山台", "桃山台", "Momoyamadai", "ももやまだい", .medium, "kitaosaka|桃山台", .new),
            .init("M10", "綠地公園", "緑地公園", "Ryokuchi-koen", "りょくちこうえん", .medium, "kitaosaka|綠地公園", .new),
            .init("M11", "江坂", "江坂", "Esaka", "えさか", .medium, "osakametro|江坂", .existing),
        ]
    )

    static let hankyuKobe = KansaiWave3ALine(
        id: "hankyu:HKKB", zhName: "阪急神戶線", stations: [
            .init("HK-01K", "大阪梅田", "大阪梅田", "Osaka-umeda", "おおさかうめだ", .low, "hankyu|大阪梅田", .existing),
            .init("HK-02", "中津", "中津", "Nakatsu", "なかつ", .low, "hankyu|中津", .new),
            .init("HK-03K", "十三", "十三", "Juso", "じゅうそう", .high, "hankyu|十三", .existing),
            .init("HK-04", "神崎川", "神崎川", "Kanzakigawa", "かんざきがわ", .high, "hankyu|神崎川", .new),
            .init("HK-05", "園田", "園田", "Sonoda", "そのだ", .high, "hankyu|園田", .new),
            .init("HK-06", "塚口", "塚口", "Tsukaguchi", "つかぐち", .high, "hankyu|塚口", .new),
            .init("HK-07", "武庫之莊", "武庫之荘", "Mukonoso", "むこのそう", .high, "hankyu|武庫之莊", .new),
            .init("HK-08", "西宮北口", "西宮北口", "Nishinomiya-kitaguchi", "にしのみやきたぐち", .medium, "hankyu|西宮北口", .new),
            .init("HK-09", "夙川", "夙川", "Shukugawa", "しゅくがわ", .high, "hankyu|夙川", .new),
            .init("HK-10", "蘆屋川", "芦屋川", "Ashiyagawa", "あしやがわ", .medium, "hankyu|蘆屋川", .new),
            .init("HK-11", "岡本", "岡本", "Okamoto", "おかもと", .medium, "hankyu|岡本", .new),
            .init("HK-12", "御影", "御影", "Mikage", "みかげ", .medium, "hankyu|御影", .new),
            .init("HK-13", "六甲", "六甲", "Rokko", "ろっこう", .medium, "hankyu|六甲", .new),
            .init("HK-14", "王子公園", "王子公園", "Oji-koen", "おうじこうえん", .high, "hankyu|王子公園", .new),
            .init("HK-15", "春日野道", "春日野道", "Kasuganomichi", "かすがのみち", .medium, "hankyu|春日野道", .new),
            .init("HK-16", "神戶三宮", "神戸三宮", "Kobe-sannomiya", "こうべさんのみや", .low, "hankyu|神戶三宮", .new),
        ]
    )

    static let hankyuTakarazuka = KansaiWave3ALine(
        id: "hankyu:HKTB", zhName: "阪急寶塚線", stations: [
            .init("HK-01T", "大阪梅田", "大阪梅田", "Osaka-umeda", "おおさかうめだ", .low, "hankyu|大阪梅田", .existing),
            .init("HK-02T", "中津", "中津", "Nakatsu", "なかつ", .low, "hankyu|中津", .shared),
            .init("HK-03T", "十三", "十三", "Juso", "じゅうそう", .high, "hankyu|十三", .existing),
            .init("HK-41", "三國", "三国", "Mikuni", "みくに", .medium, "hankyu|三國", .new),
            .init("HK-42", "庄內", "庄内", "Shonai", "しょうない", .high, "hankyu|庄內", .new),
            .init("HK-43", "服部天神", "服部天神", "Hattori-tenjin", "はっとりてんじん", .high, "hankyu|服部天神", .new),
            .init("HK-44", "曾根", "曽根", "Sone", "そね", .high, "hankyu|曾根", .new),
            .init("HK-45", "岡町", "岡町", "Okamachi", "おかまち", .medium, "hankyu|岡町", .new),
            .init("HK-46", "豐中", "豊中", "Toyonaka", "とよなか", .medium, "hankyu|豐中", .new),
            .init("HK-47", "螢池", "蛍池", "Hotarugaike", "ほたるがいけ", .high, "hankyu|螢池", .new),
            .init("HK-48", "石橋阪大前", "石橋阪大前", "Ishibashi handai-mae", "いしばしはんだいまえ", .high, "hankyu|石橋阪大前", .new),
            .init("HK-49", "池田", "池田", "Ikeda", "いけだ", .medium, "hankyu|池田", .new),
            .init("HK-50", "川西能勢口", "川西能勢口", "Kawanishi-noseguchi", "かわにしのせぐち", .high, "hankyu|川西能勢口", .new),
            .init("HK-51", "雲雀丘花屋敷", "雲雀丘花屋敷", "Hibarigaoka-hanayashiki", "ひばりがおかはなやしき", .high, "hankyu|雲雀丘花屋敷", .new),
            .init("HK-52", "山本", "山本", "Yamamoto", "やまもと", .medium, "hankyu|山本", .new),
            .init("HK-53", "中山觀音", "中山観音", "Nakayama-kannon", "なかやまかんのん", .high, "hankyu|中山觀音", .new),
            .init("HK-54", "賣布神社", "売布神社", "Mefu-jinja", "めふじんじゃ", .high, "hankyu|賣布神社", .new),
            .init("HK-55", "清荒神", "清荒神", "Kiyoshikojin", "きよしこうじん", .high, "hankyu|清荒神", .new),
            .init("HK-56", "寶塚", "宝塚", "Takarazuka", "たからづか", .medium, "hankyu|寶塚", .new),
        ]
    )

    static let tanimachi = KansaiWave3ALine(
        id: "osakametro:T", zhName: "谷町線", stations: [
            .init("T11", "大日", "大日", "Dainichi", "だいにち", .high, "osakametro|大日", .new),
            .init("T12", "守口", "守口", "Moriguchi", "もりぐち", .medium, "osakametro|守口", .new),
            .init("T13", "太子橋今市", "太子橋今市", "Taishibashi-Imaichi", "たいしばしいまいち", .high, "osakametro|太子橋今市", .new),
            .init("T14", "千林大宮", "千林大宮", "Sembayashi-Omiya", "せんばやしおおみや", .high, "osakametro|千林大宮", .new),
            .init("T15", "關目高殿", "関目高殿", "Sekime-Takadono", "せきめたかどの", .high, "osakametro|關目高殿", .new),
            .init("T16", "野江內代", "野江内代", "Noe-Uchindai", "のえうちんだい", .high, "osakametro|野江內代", .new),
            .init("T17", "都島", "都島", "Miyakojima", "みやこじま", .high, "osakametro|都島", .new),
            .init("T18", "天神橋筋六丁目", "天神橋筋六丁目", "Tenjimbashisuji 6-chome", "てんじんばしすじろくちょうめ", .high, "osakametro|天神橋筋六丁目", .new),
            .init("T19", "中崎町", "中崎町", "Nakazakicho", "なかざきちょう", .medium, "osakametro|中崎町", .new),
            .init("T20", "東梅田", "東梅田", "Higashi-Umeda", "ひがしうめだ", .medium, "osakametro|東梅田", .new),
            .init("T21", "南森町", "南森町", "Minami-morimachi", "みなみもりまち", .medium, "osakametro|南森町", .new),
            .init("T22", "天滿橋", "天満橋", "Temmabashi", "てんまばし", .medium, "osakametro|天滿橋", .new),
            .init("T23", "谷町四丁目", "谷町四丁目", "Tanimachi 4-chome", "たにまちよんちょうめ", .high, "osakametro|谷町四丁目", .shared),
            .init("T24", "谷町六丁目", "谷町六丁目", "Tanimachi 6-chome", "たにまちろくちょうめ", .medium, "osakametro|谷町六丁目", .new),
            .init("T25", "谷町九丁目", "谷町九丁目", "Tanimachi 9-chome", "たにまちきゅうちょうめ", .medium, "osakametro|谷町九丁目", .new),
            .init("T26", "四天王寺前夕陽丘", "四天王寺前夕陽ケ丘", "Shitennoji-mae Yuhigaoka", "してんのうじまえゆうひがおか", .high, "osakametro|四天王寺前夕陽丘", .new),
            .init("T27", "天王寺", "天王寺", "Tennoji", "てんのうじ", .medium, "osakametro|天王寺", .existing),
            .init("T28", "阿倍野", "阿倍野", "Abeno", "あべの", .medium, "osakametro|阿倍野", .new),
            .init("T29", "文之里", "文の里", "Fuminosato", "ふみのさと", .high, "osakametro|文之里", .new),
            .init("T30", "田邊", "田辺", "Tanabe", "たなべ", .medium, "osakametro|田邊", .new),
            .init("T31", "駒川中野", "駒川中野", "Komagawa-Nakano", "こまがわなかの", .medium, "osakametro|駒川中野", .new),
            .init("T32", "平野", "平野", "Hirano", "ひらの", .medium, "osakametro|平野", .new),
            .init("T33", "喜連瓜破", "喜連瓜破", "Kire-Uriwari", "きれうりわり", .high, "osakametro|喜連瓜破", .new),
            .init("T34", "出戶", "出戸", "Deto", "でと", .high, "osakametro|出戶", .new),
            .init("T35", "長原", "長原", "Nagahara", "ながはら", .medium, "osakametro|長原", .new),
            .init("T36", "八尾南", "八尾南", "Yaominami", "やおみなみ", .high, "osakametro|八尾南", .new),
        ]
    )

    /// The four lines in the contract's order.
    static let lines = [kitaOsakaNB, hankyuKobe, hankyuTakarazuka, tanimachi]

    /// Decision 1369 §1: 67 rows, 6 on stations the map has, 2 on a
    /// station another row builds, 59 new.
    static let expectedRows = 67
    static let expectedNewStations = 59
    static let expectedNewByLine = ["kitaosaka:NB": 5, "hankyu:HKKB": 14, "hankyu:HKTB": 16, "osakametro:T": 24]

    /// Stations Wave 3A builds when it is wired before 3B: the 59 plus
    /// Tanimachi 4-chome, which the contract counts in the Chuo Line's C18.
    static let expectedFirstBuilt = 60
}

// MARK: - Joins

/// Rows that are one station body (the contract's `shared`).
struct KansaiWave3AJoin: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// The station is on a line the map already sells.
        case existingLine
        /// Two Wave 3A rows: the first builds it, the other reuses it.
        case withinWave
        /// A Wave 3A row and a row of a later wave, which owns the count.
        case crossWave
    }

    var canonicalStationKey: String
    /// `<line>|<code>` of every row, Wave 3A's and the other lines'.
    var members: [String]
    var kind: Kind
    /// A member line's operator differs from the station body's
    /// (Kita-Osaka Kyuko at the Midosuji Line's Esaka).
    var crossesOperators: Bool

    static let wave3A: [KansaiWave3AJoin] = [
        .init(canonicalStationKey: "hankyu|大阪梅田", members: ["hankyu:HK|HK-01", "hankyu:HKKB|HK-01K", "hankyu:HKTB|HK-01T"], kind: .existingLine, crossesOperators: false),
        .init(canonicalStationKey: "hankyu|十三", members: ["hankyu:HK|HK-03", "hankyu:HKKB|HK-03K", "hankyu:HKTB|HK-03T"], kind: .existingLine, crossesOperators: false),
        .init(canonicalStationKey: "osakametro|江坂", members: ["osakametro:M|M11", "kitaosaka:NB|M11"], kind: .existingLine, crossesOperators: true),
        .init(canonicalStationKey: "osakametro|天王寺", members: ["osakametro:M|M23", "osakametro:T|T27"], kind: .existingLine, crossesOperators: false),
        .init(canonicalStationKey: "hankyu|中津", members: ["hankyu:HKKB|HK-02", "hankyu:HKTB|HK-02T"], kind: .withinWave, crossesOperators: false),
        .init(canonicalStationKey: "osakametro|谷町四丁目", members: ["osakametro:T|T23", "osakametro:C|C18"], kind: .crossWave, crossesOperators: false),
    ]
}

// MARK: - Levels

/// A level and tier as ``RealTrackLevel/declared`` holds them.
struct KansaiWave3ALevel: Hashable, Sendable {
    var level: RealTrackLevel
    var tier: Int

    init(_ level: RealTrackLevel, _ tier: Int) {
        self.level = level
        self.tier = tier
    }
}

/// The level declarations Wave 3A's wiring adds to
/// ``RealTrackLevel/declared`` (the contract's `trackLevels` of the four
/// lines), and the line-station pairs it must leave out.
enum KansaiWave3ATrackLevels {
    static let declared: [String: KansaiWave3ALevel] = [
        // Beside the Kyoto Line's elevated Osaka-umeda (decision 1273).
        "hankyu:HKKB|大阪梅田": .init(.elevated, 0),
        "hankyu:HKTB|大阪梅田": .init(.elevated, 0),
        // Higashi-Umeda is under the ground and its own station, 374 m
        // from the Midosuji Line's Umeda (the boundary below).
        "osakametro:T|東梅田": .init(.underground, 0),
        "osakametro:T|天滿橋": .init(.underground, 0),
        // Above the Chuo Line's platforms (3B, tier 0).
        "osakametro:T|谷町四丁目": .init(.underground, 1),
        // Below the Midosuji Line's Tennoji (tier 0).
        "osakametro:T|天王寺": .init(.underground, -1),
    ]

    /// Left out: Hankyu's and JR's Takarazuka are two stations and
    /// neither is declared; Juso is one ground station of Hankyu's three
    /// lines.
    static let undeclared: [String] = [
        "hankyu:HKTB|寶塚",
        "jrwest:G|寶塚",
        "hankyu:HK|十三",
        "hankyu:HKKB|十三",
        "hankyu:HKTB|十三",
    ]

    /// What the game declares today, read from ``RealTrackLevel/declared``.
    static var existing: [String: KansaiWave3ALevel] {
        RealTrackLevel.declared.mapValues { KansaiWave3ALevel($0.level, $0.tier) }
    }
}

// MARK: - Readings

/// The Japanese readings of Wave 3A's medium- and high-risk station names,
/// by each name a saved station may bear (Traditional Chinese and
/// Japanese), in the form ``CabAnnouncerPronunciation`` keeps for Kansai.
enum KansaiWave3APronunciationOverrides {
    struct Entry: Hashable, Sendable {
        var zhKey: String
        var jaName: String
        var reading: String
        var risk: KansaiWave3ATTSRisk
    }

    /// One entry per station name, in line order.
    static var entries: [Entry] { collect(from: KansaiWave3AWiringSpec.lines) }

    static func collect(from lines: [KansaiWave3ALine]) -> [Entry] {
        var seen: Set<String> = []
        var result: [Entry] = []
        for line in lines {
            for station in line.stations where station.ttsRisk != .low && seen.insert(station.zhKey).inserted {
                result.append(Entry(zhKey: station.zhKey, jaName: station.jaName, reading: station.hiraganaReading, risk: station.ttsRisk))
            }
        }
        return result
    }

    /// Display name (either language) to reading.
    static var japanese: [String: String] {
        var table: [String: String] = [:]
        for entry in entries {
            for key in [entry.zhKey, entry.jaName] where key != entry.reading {
                table[key] = entry.reading
            }
        }
        return table
    }

    /// Hiragana, with the long-vowel mark.
    static func isHiragana(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) || $0.value == 0x30FC }
    }
}

// MARK: - Trains

/// The trains each Wave 3A line is to run, as
/// ``Map3DRealTrains/formation(system:id:name:)`` draws them.
struct KansaiWave3AFleetPlan: Hashable, Sendable {
    enum Status: Hashable, Sendable {
        /// The map already draws the line with this model, cars and
        /// alternate (``Map3DRealTrains/japanFormation(system:id:name:)``).
        case drawn
        /// The map names no train for the line yet and draws boxes; the
        /// model is the nearest the game has, to stand in when the line is
        /// wired.
        case standInNotMapped
    }

    var line: String
    var modelKey: String
    var cars: Int
    /// The set the line's odd-numbered trains are drawn as, if any.
    var alternateKey: String?
    /// Additional sets drawn on selected runs (``Map3DRealTrains/Formation/runs``).
    var runKeys: Set<String> = []
    var status: Status

    static let wave3A: [KansaiWave3AFleetPlan] = [
        // Decision 1455 / 1467: the Kita-Osaka Kyuko's 9000 series, its
        // odd-numbered trains the Midosuji Line's 30000 series running
        // through to Minoh-kayano, and every fourth run the 8000 series.
        .init(line: "kitaosaka:NB", modelKey: Map3DKitaOsaka9000.key, cars: Map3DKitaOsaka9000.cars,
              alternateKey: Map3DOsakaMetro30000.key, runKeys: [Map3DKitaOsaka8000.key], status: .drawn),
        // Decision 1450 / 1465 / 1466: Hankyu's 1000 series on both lines,
        // with the 8000 series on Kobe and the 9000 series on Takarazuka as
        // their odd-numbered alternate fleets.
        .init(line: "hankyu:HKKB", modelKey: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternateKey: Map3DHankyu8000.key, status: .drawn),
        .init(line: "hankyu:HKTB", modelKey: Map3DHankyu1000.key, cars: Map3DHankyu1000.cars, alternateKey: Map3DHankyu9000.key, status: .drawn),
        // Decision 1464: the Tanimachi Line's own six-car 22 series with
        // Kyomurasaki purple bands.
        .init(line: "osakametro:T", modelKey: Map3DOsakaMetro22.key, cars: Map3DOsakaMetro22.cars, alternateKey: nil, status: .drawn),
    ]
}

// MARK: - Boundaries

/// What the checker finds wrong.
enum KansaiWave3AWiringProblem: Hashable, Sendable {
    case duplicateCode(String)
    case emptyField(String)
    case notHiragana(String)
    case writtenTextMismatch(String)
    case countMismatch(String)
    /// Two station bodies that must stay apart are one.
    case merged(String, String)
    case joinBroken(String)
    case unjoinedRow(String)
    /// A boundary relies on a level declaration that is missing.
    case missingLevel(String)
    case levelConflict(String)
    case mustStayUndeclared(String)
    case readingConflict(String)
}

/// Two station bodies that must never be merged, and how the purchase is
/// kept from merging them.
struct KansaiWave3AStationBoundary: Hashable, Sendable {
    enum Safeguard: Hashable, Sendable {
        /// Within the 450 m junction reach of one operator: both lines'
        /// stations are declared, with no name in common
        /// (``RealStationIdentity``).
        case declaredLevels(ours: String, theirs: String)
        /// Neither line declares the station; the two keep their own
        /// station bodies.
        case bothUndeclared(ours: String, theirs: String)
        /// Different operators and station bodies.
        case distinctStationBodies
    }

    var name: String
    var ours: String
    var theirs: String
    /// `<line>|<code>` of the Wave 3A row and of the other station's row.
    var ourRow: String
    var theirRow: String
    var sameOperator: Bool
    /// The distance between the contract's candidate coordinates.
    var candidateMetres: Int
    var safeguard: Safeguard
}

struct KansaiWave3AStationBoundaryChecker: Sendable {
    var lines: [KansaiWave3ALine] = KansaiWave3AWiringSpec.lines
    var joins: [KansaiWave3AJoin] = KansaiWave3AJoin.wave3A
    var levels: [String: KansaiWave3ALevel] = KansaiWave3ATrackLevels.declared
    var undeclared: [String] = KansaiWave3ATrackLevels.undeclared
    var existingLevels: [String: KansaiWave3ALevel] = KansaiWave3ATrackLevels.existing

    static let boundaries: [KansaiWave3AStationBoundary] = [
        .init(
            name: "東梅田≠梅田", ours: "osakametro|東梅田", theirs: "osakametro|梅田",
            ourRow: "osakametro:T|T20", theirRow: "osakametro:M|M16", sameOperator: true, candidateMetres: 374,
            safeguard: .declaredLevels(ours: "osakametro:T|東梅田", theirs: "osakametro:M|梅田")
        ),
        .init(
            name: "阪急寶塚≠JR寶塚", ours: "hankyu|寶塚", theirs: "jrwest|寶塚",
            ourRow: "hankyu:HKTB|HK-56", theirRow: "jrwest:G|JR-G56", sameOperator: false, candidateMetres: 202,
            safeguard: .bothUndeclared(ours: "hankyu:HKTB|寶塚", theirs: "jrwest:G|寶塚")
        ),
        .init(
            name: "阪急中津≠地鐵中津", ours: "hankyu|中津", theirs: "osakametro|中津",
            ourRow: "hankyu:HKKB|HK-02", theirRow: "osakametro:M|M15", sameOperator: false, candidateMetres: 483,
            safeguard: .distinctStationBodies
        ),
        .init(
            name: "阪急塚口≠JR塚口", ours: "hankyu|塚口", theirs: "jrwest|塚口",
            ourRow: "hankyu:HKKB|HK-06", theirRow: "jrwest:G|JR-G50", sameOperator: false, candidateMetres: 822,
            safeguard: .distinctStationBodies
        ),
    ]

    /// The contract's `separate` groups with a Wave 3A station: no two
    /// keys of a group are one station.
    static let separateGroups: [[String]] = [
        ["hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"],
        ["hankyu|中津", "osakametro|中津"],
        ["hankyu|寶塚", "jrwest|寶塚"],
        ["hankyu|塚口", "jrwest|塚口"],
    ]

    /// The station body a row of `line` names unless a join says
    /// otherwise: its operator's, by its Chinese name.
    static func naturalKey(of station: KansaiWave3AStation, on line: KansaiWave3ALine) -> String {
        "\(line.id.split(separator: ":").first.map(String.init) ?? line.id)|\(station.zhKey)"
    }

    private func row(_ reference: String) -> KansaiWave3AStation? {
        for line in lines {
            if let station = line.stations.first(where: { line.row($0) == reference }) { return station }
        }
        return nil
    }

    private func level(_ key: String) -> KansaiWave3ALevel? { levels[key] ?? existingLevels[key] }

    func problems() -> [KansaiWave3AWiringProblem] {
        var found: [KansaiWave3AWiringProblem] = []
        let rows = lines.flatMap { line in line.stations.map { (line: line, station: $0) } }

        // Rows: unique codes, no blank field, hiragana readings, voice text.
        for line in lines {
            var codes: Set<String> = []
            for station in line.stations {
                let reference = line.row(station)
                if !codes.insert(station.code).inserted { found.append(.duplicateCode(reference)) }
                let fields = [station.code, station.zhKey, station.jaName, station.enName, station.hiraganaReading, station.canonicalStationKey]
                if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) {
                    found.append(.emptyField(reference))
                }
                if !KansaiWave3APronunciationOverrides.isHiragana(station.hiraganaReading) { found.append(.notHiragana(reference)) }
                if station.ttsRisk != .low, station.writtenTextJa != station.hiraganaReading { found.append(.writtenTextMismatch(reference)) }
            }
        }

        // Counts.
        if rows.count != KansaiWave3AWiringSpec.expectedRows { found.append(.countMismatch("rows \(rows.count)")) }
        let new = rows.filter { $0.station.status == .new }
        if new.count != KansaiWave3AWiringSpec.expectedNewStations { found.append(.countMismatch("new \(new.count)")) }
        if Set(new.map { $0.station.canonicalStationKey }).count != new.count { found.append(.countMismatch("new rows sharing a body")) }
        for line in lines where line.stations.filter({ $0.status == .new }).count != KansaiWave3AWiringSpec.expectedNewByLine[line.id] {
            found.append(.countMismatch(line.id))
        }
        let crossWave = Set(joins.filter { $0.kind == .crossWave }.map(\.canonicalStationKey))
        let firstBuilt = Set(rows.filter { $0.station.status == .new || crossWave.contains($0.station.canonicalStationKey) }.map { $0.station.canonicalStationKey })
        if firstBuilt.count != KansaiWave3AWiringSpec.expectedFirstBuilt { found.append(.countMismatch("first built \(firstBuilt.count)")) }

        // Joins: every member row of Wave 3A names the join's body.
        let waveLines = Set(lines.map(\.id))
        var joinedRows: Set<String> = []
        for join in joins {
            let ownMembers = join.members.filter { member in waveLines.contains { member.hasPrefix("\($0)|") } }
            if ownMembers.isEmpty { found.append(.joinBroken(join.canonicalStationKey)) }
            var statuses: [KansaiWave3AStationStatus] = []
            for member in ownMembers {
                joinedRows.insert(member)
                guard let station = row(member), station.canonicalStationKey == join.canonicalStationKey else {
                    found.append(.joinBroken(member))
                    continue
                }
                statuses.append(station.status)
            }
            let operators = Set(join.members.compactMap { $0.split(separator: ":").first.map(String.init) })
            let body = join.canonicalStationKey.split(separator: "|").first.map(String.init) ?? ""
            if (operators != [body]) != join.crossesOperators { found.append(.joinBroken(join.canonicalStationKey)) }
            let expected: Bool
            switch join.kind {
            case .existingLine: expected = statuses.allSatisfy { $0 == .existing }
            case .withinWave: expected = statuses.filter { $0 == .new }.count == 1 && statuses.filter { $0 == .shared }.count == statuses.count - 1
            case .crossWave: expected = statuses.allSatisfy { $0 == .shared }
            }
            if !expected { found.append(.joinBroken(join.canonicalStationKey)) }
        }
        for (line, station) in rows where station.status != .new && !joinedRows.contains(line.row(station)) {
            found.append(.unjoinedRow(line.row(station)))
        }

        // Levels: Wave 3A's agree with the game's, and the left-out stay out.
        for (key, wanted) in levels.sorted(by: { $0.key < $1.key }) {
            if let have = existingLevels[key], have != wanted { found.append(.levelConflict(key)) }
        }
        for key in undeclared where levels[key] != nil || existingLevels[key] != nil {
            found.append(.mustStayUndeclared(key))
        }

        // Station bodies: a row names its operator's station by its name,
        // but where a join across operators says otherwise (Esaka).
        let acrossOperators = Set(joins.filter(\.crossesOperators).flatMap(\.members))
        for (line, station) in rows where !acrossOperators.contains(line.row(station)) {
            let natural = Self.naturalKey(of: station, on: line)
            if station.canonicalStationKey != natural { found.append(.merged(natural, station.canonicalStationKey)) }
        }

        // Boundaries.
        for boundary in Self.boundaries {
            if let station = row(boundary.ourRow) {
                if station.canonicalStationKey != boundary.ours { found.append(.merged(boundary.ours, station.canonicalStationKey)) }
            } else {
                found.append(.joinBroken(boundary.ourRow))
            }
            for (_, station) in rows where station.canonicalStationKey == boundary.theirs {
                found.append(.merged(boundary.ours, boundary.theirs))
            }
            for join in joins where join.members.contains(boundary.ourRow) && join.members.contains(boundary.theirRow) {
                found.append(.merged(boundary.ours, boundary.theirs))
            }
            switch boundary.safeguard {
            case .declaredLevels(let ours, let theirs):
                for key in [ours, theirs] where level(key) == nil { found.append(.missingLevel(key)) }
                if ours.split(separator: "|").last == theirs.split(separator: "|").last {
                    found.append(.merged(boundary.ours, boundary.theirs))
                }
            case .bothUndeclared(let ours, let theirs):
                for key in [ours, theirs] where level(key) != nil || !undeclared.contains(key) {
                    found.append(.mustStayUndeclared(key))
                }
            case .distinctStationBodies:
                if boundary.ours == boundary.theirs { found.append(.merged(boundary.ours, boundary.theirs)) }
            }
        }

        // No join puts two keys of a separate group in one station.
        for join in joins {
            var keys: Set<String> = [join.canonicalStationKey]
            for line in lines {
                for station in line.stations where join.members.contains(line.row(station)) {
                    keys.insert(Self.naturalKey(of: station, on: line))
                }
            }
            for group in Self.separateGroups {
                let inside = group.filter { keys.contains($0) }
                if inside.count > 1 { found.append(.merged(inside[0], inside[1])) }
            }
        }

        // Readings: one reading per name, none blank.
        var readings: [String: String] = [:]
        for (_, station) in rows where station.ttsRisk != .low {
            for key in [station.zhKey, station.jaName] {
                if let earlier = readings[key], earlier != station.hiraganaReading { found.append(.readingConflict(key)) }
                readings[key] = station.hiraganaReading
            }
        }

        var unique: [KansaiWave3AWiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }
}
