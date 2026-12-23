import GameCore

// Decision 1478 (TOKYO-WAVE12-WIRING-SPEC): the Swift side of Tokyo's
// Wave 1 and Wave 2, the eleven lines of decision 1425's contract
// (`tools/kansai-map` has Kansai's; Tokyo's is
// `tools/tokyo-map/tokyo_wave12_spec.json`) with decision 1477's readings,
// traction classes and pending list
// (`tools/tokyo-map/tokyo_wave12_readiness.json`), row for row.
//
// With them: every line's stations and their Japanese readings
// (``TokyoWave12Station``), the one recording a name gets however many
// lines stop there (``TokyoWave12VoiceKey``), the gauge, voltage and
// current collection of each line and of the three lines Tokyo's run onto
// (``TokyoWave12TractionClass``), the four through-running boundaries
// (``TokyoWave12ThroughRun``), the eleven interchanges
// (``TokyoWave12Interchange``), the three PLATEAU stations and Haneda
// (``TokyoWave12PlateauStation``, ``TokyoWave12Haneda``) and what nobody
// has measured yet (``TokyoWave12Pending``). ``TokyoWave12WiringChecker``
// holds them to each other.
//
// Data and checks only: nothing here lays track, sells a line, adds a map
// pack, changes a save, GameCore, ``TrackGauge/ofRealLine(_:)`` or
// ``RealTrackLevel/declared``. No coordinate is copied here: the contract
// holds the interchanges' approximate centres and the PLATEAU stations'
// registration points, and every platform's position waits for the Tokyo
// map pack. `TokyoWave12WiringTests` holds these tables to the JSON.

/// How likely a station name is to be misread by a Japanese voice
/// (decision 1477's `voice.risk`).
enum TokyoWave12TTSRisk: String, Hashable, Sendable, CaseIterable {
    case low
    case medium
    case high
}

// MARK: - Traction

/// How a train takes its power from the line.
enum TokyoWave12Collection: String, Hashable, Sendable, CaseIterable {
    case overhead
    case thirdRail
}

/// Why a train of one class cannot run on a line of another.
enum TokyoWave12TractionMismatch: String, Hashable, Sendable, CaseIterable {
    case gauge
    case voltage
    case collection
}

/// The three kinds of track and power of Tokyo's Wave 1 and 2 and the
/// lines they run onto (decision 1477's `traction.classes`): all direct
/// current, so a class is its gauge, voltage and collection.
enum TokyoWave12TractionClass: String, Hashable, Sendable, CaseIterable {
    /// 1,067 mm under a 1,500 V wire: JR East's five lines, the Toyoko
    /// Line, and the Fukutoshin and Minatomirai Lines it runs onto.
    case capeOverhead1500 = "cape-dc1500-overhead"
    /// 1,435 mm under a 1,500 V wire: the Asakusa Line, Keikyu's two lines
    /// and Keisei, which the Asakusa Line runs onto.
    case standardOverhead1500 = "standard-dc1500-overhead"
    /// 1,435 mm with a 600 V third rail: the Ginza and Marunouchi Lines.
    case standardThirdRail600 = "standard-dc600-thirdRail"

    var gauge: RailGauge {
        switch self {
        case .capeOverhead1500: .cape
        case .standardOverhead1500, .standardThirdRail600: .standard
        }
    }

    var volts: Int {
        switch self {
        case .capeOverhead1500, .standardOverhead1500: 1_500
        case .standardThirdRail600: 600
        }
    }

    var collection: TokyoWave12Collection {
        switch self {
        case .capeOverhead1500, .standardOverhead1500: .overhead
        case .standardThirdRail600: .thirdRail
        }
    }

    /// What differs between a train of this class and a line of `other`.
    func mismatches(with other: TokyoWave12TractionClass) -> [TokyoWave12TractionMismatch] {
        var found: [TokyoWave12TractionMismatch] = []
        if gauge != other.gauge { found.append(.gauge) }
        if volts != other.volts { found.append(.voltage) }
        if collection != other.collection { found.append(.collection) }
        return found
    }

    /// A train of this class may run on a line of `other`: same gauge,
    /// same voltage, same collection. The Ginza Line's 1,435 mm trains are
    /// not compatible with the Asakusa Line's 1,435 mm track.
    func isCompatible(with other: TokyoWave12TractionClass) -> Bool { mismatches(with: other).isEmpty }

    /// What the game's dispatch, which looks at the gauge only, would say.
    func isGaugeCompatible(with other: TokyoWave12TractionClass) -> Bool { gauge == other.gauge }
}

/// Each line's class, Wave 1 and 2's and the three through partners'.
enum TokyoWave12Traction {
    static let lines: [String: TokyoWave12TractionClass] = [
        "jreast:JY": .capeOverhead1500, "jreast:JK": .capeOverhead1500, "jreast:JC": .capeOverhead1500,
        "jreast:JT": .capeOverhead1500, "jreast:JO": .capeOverhead1500, "tokyu:TY": .capeOverhead1500,
        "metro:G": .standardThirdRail600, "metro:M": .standardThirdRail600,
        "toei:A": .standardOverhead1500, "keikyu:KK": .standardOverhead1500, "keikyu:KK-airport": .standardOverhead1500,
        // Through-running partners outside Wave 1 and 2.
        "keisei:KS": .standardOverhead1500, "metro:F": .capeOverhead1500, "mm:MM": .capeOverhead1500,
    ]

    /// The lines Tokyo's run onto, outside the contract's eleven.
    static let throughPartners = ["keisei:KS", "metro:F", "mm:MM"]

    static func of(_ line: String) -> TokyoWave12TractionClass? { lines[line] }

    /// The gauge ``TrackGauge/ofRealLine(_:)`` must give a line once its
    /// system is registered: never the Shinkansen's.
    static func expectedGauge(ofRealLine line: String) -> TrackGauge? { lines[line].map { TrackGauge($0.gauge) } }

    /// Systems whose lines differ in gauge, so that
    /// ``TrackGauge/ofRealLine(_:)`` must look at the line code, as it
    /// does for `kintetsu` and `fksubway`: Tokyo Metro's Ginza and
    /// Marunouchi Lines are 1,435 mm, its Fukutoshin Line 1,067 mm.
    static var systemsSplitByLine: [String: [RailGauge: [String]]] {
        var gauges: [String: [RailGauge: [String]]] = [:]
        for (line, traction) in lines {
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            gauges[parts[0], default: [:]][traction.gauge, default: []].append(parts[1])
        }
        return gauges.filter { $0.value.count > 1 }.mapValues { $0.mapValues { $0.sorted() } }
    }

    /// Pairs of Wave 1 and 2 lines the gauge alone would let a train run
    /// between though their power differs, in the contract's order.
    static func gaugeOnlyBlindSpots(lines ids: [String]) -> [[String]] {
        var pairs: [[String]] = []
        for (index, a) in ids.enumerated() {
            for b in ids[(index + 1)...] {
                guard let ca = lines[a], let cb = lines[b] else { continue }
                if ca.isGaugeCompatible(with: cb), !ca.isCompatible(with: cb) { pairs.append([a, b]) }
            }
        }
        return pairs
    }
}

// MARK: - Stations and lines

/// One station of a line, as the contract and decision 1477's readings
/// give it.
struct TokyoWave12Station: Hashable, Sendable {
    /// The operator's station number, case as written: the Marunouchi
    /// Line's branch is `m03`–`m06`, not `M03`–`M06`.
    var code: String
    var jaName: String
    /// The reading in hiragana (the long-vowel mark and the middle dot
    /// allowed).
    var hiraganaReading: String
    var ttsRisk: TokyoWave12TTSRisk
    /// The station body: `hub:<id>` for a member of one of the contract's
    /// interchanges, `<operator>|<jaName>` otherwise, so one operator's
    /// lines at one name are one station and two operators' are one only
    /// where the contract makes them an interchange.
    var canonicalStationKey: String
    /// The Traditional Chinese name, the key ``RealTrackLevel/declared``
    /// and a sold line's stops use. `nil` until the Tokyo map pack names
    /// it: the contract has no Chinese names (``TokyoWave12Pending``).
    var zhKey: String?
    /// The operator's English name; `nil` until it is taken from the
    /// operator's list, never made up from the reading.
    var enName: String?

    init(
        _ code: String, _ jaName: String, _ hiraganaReading: String, _ ttsRisk: TokyoWave12TTSRisk, _ canonicalStationKey: String,
        zhKey: String? = nil, enName: String? = nil
    ) {
        self.code = code
        self.jaName = jaName
        self.hiraganaReading = hiraganaReading
        self.ttsRisk = ttsRisk
        self.canonicalStationKey = canonicalStationKey
        self.zhKey = zhKey
        self.enName = enName
    }

    /// What a Japanese voice is given: the reading where the name is at
    /// risk, the name itself otherwise.
    var writtenTextJa: String { ttsRisk == .low ? jaName : hiraganaReading }

    /// The recording key: one per Japanese name.
    var voiceKey: String { jaName }
}

enum TokyoWave12Topology: String, Hashable, Sendable, CaseIterable {
    case loop
    case linear
}

/// One series a line runs, as the contract lists it.
struct TokyoWave12Stock: Hashable, Sendable {
    var series: String
    var cars: [Int]
    var maxKmh: Int
}

/// A line of the contract, its stations in the contract's order.
struct TokyoWave12Line: Hashable, Sendable {
    var id: String
    var wave: Int
    var jaName: String
    var topology: TokyoWave12Topology
    var stations: [TokyoWave12Station]
    /// The Marunouchi Line's Honancho branch, from its end to the station
    /// it meets the main line at.
    var branch: [TokyoWave12Station] = []
    /// The main line's station the branch's last stop is.
    var branchJoins: String?
    /// The main line's station a spur leaves (the Airport Line's
    /// Keikyu Kamata).
    var joins: String?
    var peakHeadwayMinutes: Double
    var offpeakHeadwayMinutes: Double
    var rollingStock: [TokyoWave12Stock]

    /// `jreast`.
    var system: String { String(id.split(separator: ":", maxSplits: 1)[0]) }

    /// `<line>|<code>`, the contract's row reference.
    func row(_ station: TokyoWave12Station) -> String { "\(id)|\(station.code)" }

    /// The main line's stations and the branch's.
    var allStations: [TokyoWave12Station] { stations + branch }

    var traction: TokyoWave12TractionClass? { TokyoWave12Traction.of(id) }
}

enum TokyoWave12WiringSpec {
    /// Yamanote Line.
    static let yamanote = TokyoWave12Line(
        id: "jreast:JY", wave: 1, jaName: "山手線", topology: .loop,
        stations: [
            .init("JY01", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("JY02", "神田", "かんだ", .low, "jreast|神田"),
            .init("JY03", "秋葉原", "あきはばら", .low, "jreast|秋葉原"),
            .init("JY04", "御徒町", "おかちまち", .high, "jreast|御徒町"),
            .init("JY05", "上野", "うえの", .low, "jreast|上野"),
            .init("JY06", "鶯谷", "うぐいすだに", .high, "jreast|鶯谷"),
            .init("JY07", "日暮里", "にっぽり", .high, "jreast|日暮里"),
            .init("JY08", "西日暮里", "にしにっぽり", .high, "jreast|西日暮里"),
            .init("JY09", "田端", "たばた", .low, "jreast|田端"),
            .init("JY10", "駒込", "こまごめ", .medium, "jreast|駒込"),
            .init("JY11", "巣鴨", "すがも", .low, "jreast|巣鴨"),
            .init("JY12", "大塚", "おおつか", .low, "jreast|大塚"),
            .init("JY13", "池袋", "いけぶくろ", .low, "hub:ikebukuro"),
            .init("JY14", "目白", "めじろ", .low, "jreast|目白"),
            .init("JY15", "高田馬場", "たかだのばば", .high, "jreast|高田馬場"),
            .init("JY16", "新大久保", "しんおおくぼ", .low, "jreast|新大久保"),
            .init("JY17", "新宿", "しんじゅく", .low, "hub:shinjuku"),
            .init("JY18", "代々木", "よよぎ", .low, "jreast|代々木"),
            .init("JY19", "原宿", "はらじゅく", .low, "jreast|原宿"),
            .init("JY20", "渋谷", "しぶや", .low, "hub:shibuya"),
            .init("JY21", "恵比寿", "えびす", .low, "jreast|恵比寿"),
            .init("JY22", "目黒", "めぐろ", .low, "jreast|目黒"),
            .init("JY23", "五反田", "ごたんだ", .low, "jreast|五反田"),
            .init("JY24", "大崎", "おおさき", .low, "jreast|大崎"),
            .init("JY25", "品川", "しながわ", .low, "hub:shinagawa"),
            .init("JY26", "高輪ゲートウェイ", "たかなわげーとうぇい", .high, "jreast|高輪ゲートウェイ"),
            .init("JY27", "田町", "たまち", .medium, "jreast|田町"),
            .init("JY28", "浜松町", "はままつちょう", .medium, "jreast|浜松町"),
            .init("JY29", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("JY30", "有楽町", "ゆうらくちょう", .medium, "jreast|有楽町"),
        ],
        peakHeadwayMinutes: 2.5, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "E235系0番台", cars: [11], maxKmh: 90)]
    )

    /// Keihin-Tohoku and Negishi Lines.
    static let keihinTohoku = TokyoWave12Line(
        id: "jreast:JK", wave: 1, jaName: "京浜東北線・根岸線", topology: .linear,
        stations: [
            .init("JK01", "大船", "おおふな", .low, "jreast|大船"),
            .init("JK02", "本郷台", "ほんごうだい", .low, "jreast|本郷台"),
            .init("JK03", "港南台", "こうなんだい", .low, "jreast|港南台"),
            .init("JK04", "洋光台", "ようこうだい", .low, "jreast|洋光台"),
            .init("JK05", "新杉田", "しんすぎた", .low, "jreast|新杉田"),
            .init("JK06", "磯子", "いそご", .high, "jreast|磯子"),
            .init("JK07", "根岸", "ねぎし", .low, "jreast|根岸"),
            .init("JK08", "山手", "やまて", .high, "jreast|山手"),
            .init("JK09", "石川町", "いしかわちょう", .medium, "jreast|石川町"),
            .init("JK10", "関内", "かんない", .low, "jreast|関内"),
            .init("JK11", "桜木町", "さくらぎちょう", .medium, "jreast|桜木町"),
            .init("JK12", "横浜", "よこはま", .low, "hub:yokohama"),
            .init("JK13", "東神奈川", "ひがしかながわ", .low, "jreast|東神奈川"),
            .init("JK14", "新子安", "しんこやす", .low, "jreast|新子安"),
            .init("JK15", "鶴見", "つるみ", .low, "jreast|鶴見"),
            .init("JK16", "川崎", "かわさき", .low, "jreast|川崎"),
            .init("JK17", "蒲田", "かまた", .low, "jreast|蒲田"),
            .init("JK18", "大森", "おおもり", .low, "jreast|大森"),
            .init("JK19", "大井町", "おおいまち", .medium, "jreast|大井町"),
            .init("JK20", "品川", "しながわ", .low, "hub:shinagawa"),
            .init("JK21", "高輪ゲートウェイ", "たかなわげーとうぇい", .high, "jreast|高輪ゲートウェイ"),
            .init("JK22", "田町", "たまち", .medium, "jreast|田町"),
            .init("JK23", "浜松町", "はままつちょう", .medium, "jreast|浜松町"),
            .init("JK24", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("JK25", "有楽町", "ゆうらくちょう", .medium, "jreast|有楽町"),
            .init("JK26", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("JK27", "神田", "かんだ", .low, "jreast|神田"),
            .init("JK28", "秋葉原", "あきはばら", .low, "jreast|秋葉原"),
            .init("JK29", "御徒町", "おかちまち", .high, "jreast|御徒町"),
            .init("JK30", "上野", "うえの", .low, "jreast|上野"),
            .init("JK31", "鶯谷", "うぐいすだに", .high, "jreast|鶯谷"),
            .init("JK32", "日暮里", "にっぽり", .high, "jreast|日暮里"),
            .init("JK33", "西日暮里", "にしにっぽり", .high, "jreast|西日暮里"),
            .init("JK34", "田端", "たばた", .low, "jreast|田端"),
            .init("JK35", "上中里", "かみなかざと", .high, "jreast|上中里"),
            .init("JK36", "王子", "おうじ", .low, "jreast|王子"),
            .init("JK37", "東十条", "ひがしじゅうじょう", .low, "jreast|東十条"),
            .init("JK38", "赤羽", "あかばね", .low, "jreast|赤羽"),
            .init("JK39", "川口", "かわぐち", .low, "jreast|川口"),
            .init("JK40", "西川口", "にしかわぐち", .low, "jreast|西川口"),
            .init("JK41", "蕨", "わらび", .high, "jreast|蕨"),
            .init("JK42", "南浦和", "みなみうらわ", .low, "jreast|南浦和"),
            .init("JK43", "浦和", "うらわ", .low, "jreast|浦和"),
            .init("JK44", "北浦和", "きたうらわ", .low, "jreast|北浦和"),
            .init("JK45", "与野", "よの", .high, "jreast|与野"),
            .init("JK46", "さいたま新都心", "さいたましんとしん", .low, "jreast|さいたま新都心"),
            .init("JK47", "大宮", "おおみや", .low, "jreast|大宮"),
        ],
        peakHeadwayMinutes: 3.0, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "E233系1000番台", cars: [10], maxKmh: 90)]
    )

    /// Chuo Line (Rapid).
    static let chuoRapid = TokyoWave12Line(
        id: "jreast:JC", wave: 1, jaName: "中央線快速", topology: .linear,
        stations: [
            .init("JC01", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("JC02", "神田", "かんだ", .low, "jreast|神田"),
            .init("JC03", "御茶ノ水", "おちゃのみず", .high, "jreast|御茶ノ水"),
            .init("JC04", "四ツ谷", "よつや", .high, "hub:yotsuya"),
            .init("JC05", "新宿", "しんじゅく", .low, "hub:shinjuku"),
            .init("JC06", "中野", "なかの", .medium, "jreast|中野"),
            .init("JC07", "高円寺", "こうえんじ", .low, "jreast|高円寺"),
            .init("JC08", "阿佐ケ谷", "あさがや", .medium, "jreast|阿佐ケ谷"),
            .init("JC09", "荻窪", "おぎくぼ", .low, "jreast|荻窪"),
            .init("JC10", "西荻窪", "にしおぎくぼ", .low, "jreast|西荻窪"),
            .init("JC11", "吉祥寺", "きちじょうじ", .high, "jreast|吉祥寺"),
            .init("JC12", "三鷹", "みたか", .low, "jreast|三鷹"),
            .init("JC13", "武蔵境", "むさしさかい", .low, "jreast|武蔵境"),
            .init("JC14", "東小金井", "ひがしこがねい", .low, "jreast|東小金井"),
            .init("JC15", "武蔵小金井", "むさしこがねい", .low, "jreast|武蔵小金井"),
            .init("JC16", "国分寺", "こくぶんじ", .low, "jreast|国分寺"),
            .init("JC17", "西国分寺", "にしこくぶんじ", .low, "jreast|西国分寺"),
            .init("JC18", "国立", "くにたち", .high, "jreast|国立"),
            .init("JC19", "立川", "たちかわ", .low, "jreast|立川"),
            .init("JC20", "日野", "ひの", .low, "jreast|日野"),
            .init("JC21", "豊田", "とよだ", .high, "jreast|豊田"),
            .init("JC22", "八王子", "はちおうじ", .low, "jreast|八王子"),
            .init("JC23", "西八王子", "にしはちおうじ", .low, "jreast|西八王子"),
            .init("JC24", "高尾", "たかお", .low, "jreast|高尾"),
        ],
        peakHeadwayMinutes: 2.5, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "E233系0番台", cars: [12], maxKmh: 100)]
    )

    /// Tokaido Line.
    static let tokaido = TokyoWave12Line(
        id: "jreast:JT", wave: 1, jaName: "東海道線", topology: .linear,
        stations: [
            .init("JT01", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("JT02", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("JT03", "品川", "しながわ", .low, "hub:shinagawa"),
            .init("JT04", "川崎", "かわさき", .low, "jreast|川崎"),
            .init("JT05", "横浜", "よこはま", .low, "hub:yokohama"),
        ],
        peakHeadwayMinutes: 4.0, offpeakHeadwayMinutes: 10.0,
        rollingStock: [.init(series: "E231系・E233系", cars: [10, 15], maxKmh: 120)]
    )

    /// Ginza Line.
    static let ginza = TokyoWave12Line(
        id: "metro:G", wave: 2, jaName: "銀座線", topology: .linear,
        stations: [
            .init("G01", "渋谷", "しぶや", .low, "hub:shibuya"),
            .init("G02", "表参道", "おもてさんどう", .low, "metro|表参道"),
            .init("G03", "外苑前", "がいえんまえ", .low, "metro|外苑前"),
            .init("G04", "青山一丁目", "あおやまいっちょうめ", .low, "metro|青山一丁目"),
            .init("G05", "赤坂見附", "あかさかみつけ", .low, "metro|赤坂見附"),
            .init("G06", "溜池山王", "ためいけさんのう", .low, "metro|溜池山王"),
            .init("G07", "虎ノ門", "とらのもん", .low, "metro|虎ノ門"),
            .init("G08", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("G09", "銀座", "ぎんざ", .low, "metro|銀座"),
            .init("G10", "京橋", "きょうばし", .low, "metro|京橋"),
            .init("G11", "日本橋", "にほんばし", .high, "metro|日本橋"),
            .init("G12", "三越前", "みつこしまえ", .low, "metro|三越前"),
            .init("G13", "神田", "かんだ", .low, "metro|神田"),
            .init("G14", "末広町", "すえひろちょう", .medium, "metro|末広町"),
            .init("G15", "上野広小路", "うえのひろこうじ", .low, "metro|上野広小路"),
            .init("G16", "上野", "うえの", .low, "metro|上野"),
            .init("G17", "稲荷町", "いなりちょう", .medium, "metro|稲荷町"),
            .init("G18", "田原町", "たわらまち", .high, "metro|田原町"),
            .init("G19", "浅草", "あさくさ", .low, "metro|浅草"),
        ],
        peakHeadwayMinutes: 2.0, offpeakHeadwayMinutes: 3.0,
        rollingStock: [.init(series: "1000系", cars: [6], maxKmh: 80)]
    )

    /// Marunouchi Line and its Honancho branch.
    static let marunouchi = TokyoWave12Line(
        id: "metro:M", wave: 2, jaName: "丸ノ内線", topology: .linear,
        stations: [
            .init("M01", "荻窪", "おぎくぼ", .low, "metro|荻窪"),
            .init("M02", "南阿佐ケ谷", "みなみあさがや", .medium, "metro|南阿佐ケ谷"),
            .init("M03", "新高円寺", "しんこうえんじ", .low, "metro|新高円寺"),
            .init("M04", "東高円寺", "ひがしこうえんじ", .low, "metro|東高円寺"),
            .init("M05", "新中野", "しんなかの", .low, "metro|新中野"),
            .init("M06", "中野坂上", "なかのさかうえ", .medium, "metro|中野坂上"),
            .init("M07", "西新宿", "にししんじゅく", .low, "metro|西新宿"),
            .init("M08", "新宿", "しんじゅく", .low, "hub:shinjuku"),
            .init("M09", "新宿三丁目", "しんじゅくさんちょうめ", .low, "metro|新宿三丁目"),
            .init("M10", "新宿御苑前", "しんじゅくぎょえんまえ", .high, "metro|新宿御苑前"),
            .init("M11", "四谷三丁目", "よつやさんちょうめ", .high, "metro|四谷三丁目"),
            .init("M12", "四ツ谷", "よつや", .high, "hub:yotsuya"),
            .init("M13", "赤坂見附", "あかさかみつけ", .low, "metro|赤坂見附"),
            .init("M14", "国会議事堂前", "こっかいぎじどうまえ", .low, "metro|国会議事堂前"),
            .init("M15", "霞ケ関", "かすみがせき", .medium, "metro|霞ケ関"),
            .init("M16", "銀座", "ぎんざ", .low, "metro|銀座"),
            .init("M17", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("M18", "大手町", "おおてまち", .medium, "metro|大手町"),
            .init("M19", "淡路町", "あわじちょう", .medium, "metro|淡路町"),
            .init("M20", "御茶ノ水", "おちゃのみず", .high, "metro|御茶ノ水"),
            .init("M21", "本郷三丁目", "ほんごうさんちょうめ", .low, "metro|本郷三丁目"),
            .init("M22", "後楽園", "こうらくえん", .low, "metro|後楽園"),
            .init("M23", "茗荷谷", "みょうがだに", .high, "metro|茗荷谷"),
            .init("M24", "新大塚", "しんおおつか", .low, "metro|新大塚"),
            .init("M25", "池袋", "いけぶくろ", .low, "hub:ikebukuro"),
        ],
        branch: [
            .init("m03", "方南町", "ほうなんちょう", .medium, "metro|方南町"),
            .init("m04", "中野富士見町", "なかのふじみちょう", .medium, "metro|中野富士見町"),
            .init("m05", "中野新橋", "なかのしんばし", .medium, "metro|中野新橋"),
            .init("m06", "中野坂上", "なかのさかうえ", .medium, "metro|中野坂上"),
        ],
        branchJoins: "M06",
        peakHeadwayMinutes: 2.0, offpeakHeadwayMinutes: 4.0,
        rollingStock: [.init(series: "2000系", cars: [6], maxKmh: 80)]
    )

    /// Asakusa Line.
    static let asakusa = TokyoWave12Line(
        id: "toei:A", wave: 2, jaName: "浅草線", topology: .linear,
        stations: [
            .init("A01", "西馬込", "にしまごめ", .low, "toei|西馬込"),
            .init("A02", "馬込", "まごめ", .medium, "toei|馬込"),
            .init("A03", "中延", "なかのぶ", .high, "toei|中延"),
            .init("A04", "戸越", "とごし", .high, "toei|戸越"),
            .init("A05", "五反田", "ごたんだ", .low, "toei|五反田"),
            .init("A06", "高輪台", "たかなわだい", .low, "toei|高輪台"),
            .init("A07", "泉岳寺", "せんがくじ", .low, "hub:sengakuji"),
            .init("A08", "三田", "みた", .high, "toei|三田"),
            .init("A09", "大門", "だいもん", .high, "toei|大門"),
            .init("A10", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("A11", "東銀座", "ひがしぎんざ", .low, "toei|東銀座"),
            .init("A12", "宝町", "たからちょう", .medium, "toei|宝町"),
            .init("A13", "日本橋", "にほんばし", .high, "toei|日本橋"),
            .init("A14", "人形町", "にんぎょうちょう", .medium, "toei|人形町"),
            .init("A15", "東日本橋", "ひがしにほんばし", .high, "toei|東日本橋"),
            .init("A16", "浅草橋", "あさくさばし", .high, "toei|浅草橋"),
            .init("A17", "蔵前", "くらまえ", .low, "toei|蔵前"),
            .init("A18", "浅草", "あさくさ", .low, "toei|浅草"),
            .init("A19", "本所吾妻橋", "ほんじょあづまばし", .high, "toei|本所吾妻橋"),
            .init("A20", "押上", "おしあげ", .high, "hub:oshiage"),
        ],
        peakHeadwayMinutes: 3.0, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "5500形", cars: [8], maxKmh: 110)]
    )

    /// Keikyu Main Line.
    static let keikyuMain = TokyoWave12Line(
        id: "keikyu:KK", wave: 2, jaName: "京急本線", topology: .linear,
        stations: [
            .init("KK00", "泉岳寺", "せんがくじ", .low, "hub:sengakuji"),
            .init("KK01", "品川", "しながわ", .low, "hub:shinagawa"),
            .init("KK02", "北品川", "きたしながわ", .medium, "keikyu|北品川"),
            .init("KK03", "新馬場", "しんばんば", .high, "keikyu|新馬場"),
            .init("KK04", "青物横丁", "あおものよこちょう", .low, "keikyu|青物横丁"),
            .init("KK05", "鮫洲", "さめず", .high, "keikyu|鮫洲"),
            .init("KK06", "立会川", "たちあいがわ", .high, "keikyu|立会川"),
            .init("KK07", "大森海岸", "おおもりかいがん", .low, "keikyu|大森海岸"),
            .init("KK08", "平和島", "へいわじま", .low, "keikyu|平和島"),
            .init("KK09", "大森町", "おおもりまち", .medium, "keikyu|大森町"),
            .init("KK10", "梅屋敷", "うめやしき", .low, "keikyu|梅屋敷"),
            .init("KK11", "京急蒲田", "けいきゅうかまた", .medium, "keikyu|京急蒲田"),
            .init("KK18", "雑色", "ぞうしき", .high, "keikyu|雑色"),
            .init("KK19", "六郷土手", "ろくごうどて", .low, "keikyu|六郷土手"),
            .init("KK20", "京急川崎", "けいきゅうかわさき", .medium, "keikyu|京急川崎"),
            .init("KK27", "八丁畷", "はっちょうなわて", .high, "keikyu|八丁畷"),
            .init("KK28", "鶴見市場", "つるみいちば", .low, "keikyu|鶴見市場"),
            .init("KK29", "京急鶴見", "けいきゅうつるみ", .low, "keikyu|京急鶴見"),
            .init("KK30", "花月総持寺", "かげつそうじじ", .high, "keikyu|花月総持寺"),
            .init("KK31", "生麦", "なまむぎ", .high, "keikyu|生麦"),
            .init("KK32", "京急新子安", "けいきゅうしんこやす", .low, "keikyu|京急新子安"),
            .init("KK33", "子安", "こやす", .low, "keikyu|子安"),
            .init("KK34", "神奈川新町", "かながわしんまち", .medium, "keikyu|神奈川新町"),
            .init("KK35", "京急東神奈川", "けいきゅうひがしかながわ", .low, "keikyu|京急東神奈川"),
            .init("KK36", "神奈川", "かながわ", .low, "keikyu|神奈川"),
            .init("KK37", "横浜", "よこはま", .low, "hub:yokohama"),
        ],
        peakHeadwayMinutes: 3.0, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "新1000形", cars: [4, 6, 8], maxKmh: 120)]
    )

    /// Keikyu Airport Line.
    static let keikyuAirport = TokyoWave12Line(
        id: "keikyu:KK-airport", wave: 2, jaName: "空港線", topology: .linear,
        stations: [
            .init("KK12", "糀谷", "こうじや", .high, "keikyu|糀谷"),
            .init("KK13", "大鳥居", "おおとりい", .low, "keikyu|大鳥居"),
            .init("KK14", "穴守稲荷", "あなもりいなり", .low, "keikyu|穴守稲荷"),
            .init("KK15", "天空橋", "てんくうばし", .high, "keikyu|天空橋"),
            .init("KK16", "羽田空港第3ターミナル", "はねだくうこうだいさんたーみなる", .high, "keikyu|羽田空港第3ターミナル"),
            .init("KK17", "羽田空港第1・第2ターミナル", "はねだくうこうだいいち・だいにたーみなる", .high, "hub:haneda"),
        ],
        joins: "KK11",
        peakHeadwayMinutes: 5.0, offpeakHeadwayMinutes: 10.0,
        rollingStock: [.init(series: "新1000形", cars: [6, 8], maxKmh: 120)]
    )

    /// Yokosuka Line.
    static let yokosuka = TokyoWave12Line(
        id: "jreast:JO", wave: 2, jaName: "横須賀線", topology: .linear,
        stations: [
            .init("JO19", "東京", "とうきょう", .low, "hub:tokyo"),
            .init("JO18", "新橋", "しんばし", .high, "hub:shimbashi"),
            .init("JO17", "品川", "しながわ", .low, "hub:shinagawa"),
            .init("JO16", "西大井", "にしおおい", .low, "jreast|西大井"),
            .init("JO15", "武蔵小杉", "むさしこすぎ", .low, "jreast|武蔵小杉"),
            .init("JO14", "新川崎", "しんかわさき", .low, "jreast|新川崎"),
            .init("JO13", "横浜", "よこはま", .low, "hub:yokohama"),
            .init("JO12", "保土ケ谷", "ほどがや", .high, "jreast|保土ケ谷"),
            .init("JO11", "東戸塚", "ひがしとつか", .low, "jreast|東戸塚"),
            .init("JO10", "戸塚", "とつか", .low, "jreast|戸塚"),
            .init("JO09", "大船", "おおふな", .low, "jreast|大船"),
        ],
        peakHeadwayMinutes: 6.0, offpeakHeadwayMinutes: 15.0,
        rollingStock: [.init(series: "E235系1000番台", cars: [11, 15], maxKmh: 120)]
    )

    /// Toyoko Line.
    static let toyoko = TokyoWave12Line(
        id: "tokyu:TY", wave: 2, jaName: "東横線", topology: .linear,
        stations: [
            .init("TY01", "渋谷", "しぶや", .low, "hub:shibuya"),
            .init("TY02", "代官山", "だいかんやま", .low, "tokyu|代官山"),
            .init("TY03", "中目黒", "なかめぐろ", .low, "tokyu|中目黒"),
            .init("TY04", "祐天寺", "ゆうてんじ", .high, "tokyu|祐天寺"),
            .init("TY05", "学芸大学", "がくげいだいがく", .low, "tokyu|学芸大学"),
            .init("TY06", "都立大学", "とりつだいがく", .low, "tokyu|都立大学"),
            .init("TY07", "自由が丘", "じゆうがおか", .low, "tokyu|自由が丘"),
            .init("TY08", "田園調布", "でんえんちょうふ", .low, "tokyu|田園調布"),
            .init("TY09", "多摩川", "たまがわ", .low, "tokyu|多摩川"),
            .init("TY10", "新丸子", "しんまるこ", .low, "tokyu|新丸子"),
            .init("TY11", "武蔵小杉", "むさしこすぎ", .low, "tokyu|武蔵小杉"),
            .init("TY12", "元住吉", "もとすみよし", .low, "tokyu|元住吉"),
            .init("TY13", "日吉", "ひよし", .low, "tokyu|日吉"),
            .init("TY14", "綱島", "つなしま", .low, "tokyu|綱島"),
            .init("TY15", "大倉山", "おおくらやま", .low, "tokyu|大倉山"),
            .init("TY16", "菊名", "きくな", .low, "tokyu|菊名"),
            .init("TY17", "妙蓮寺", "みょうれんじ", .high, "tokyu|妙蓮寺"),
            .init("TY18", "白楽", "はくらく", .high, "tokyu|白楽"),
            .init("TY19", "東白楽", "ひがしはくらく", .high, "tokyu|東白楽"),
            .init("TY20", "反町", "たんまち", .high, "tokyu|反町"),
            .init("TY21", "横浜", "よこはま", .low, "hub:yokohama"),
        ],
        peakHeadwayMinutes: 3.0, offpeakHeadwayMinutes: 5.0,
        rollingStock: [.init(series: "5050系", cars: [8, 10], maxKmh: 110)]
    )

    /// The eleven lines in the contract's order.
    static let lines = [yamanote, keihinTohoku, chuoRapid, tokaido, ginza, marunouchi, asakusa, keikyuMain, keikyuAirport, yokosuka, toyoko]

    static let expectedLines = 11
    static let expectedRows = 238
    static let expectedVoiceKeys = 187
    /// Recording keys by risk: decision 1477's ledger.
    static let expectedRisk: [TokyoWave12TTSRisk: Int] = [.high: 47, .medium: 27, .low: 113]
    /// 32 keys stand for two codes or more, 51 rows in all beyond one each.
    static let expectedSharedKeys = 32
    static let expectedMergedRows = 51

    /// Every row with its line.
    static var rows: [(line: TokyoWave12Line, station: TokyoWave12Station)] {
        lines.flatMap { line in line.allStations.map { (line: line, station: $0) } }
    }

    /// The contract's `game.tokyo_pack_in_game`: no Tokyo map pack yet.
    static let packInGame = false

    /// The systems ``TrackGauge/ofRealLine(_:)`` must learn when the Tokyo
    /// map pack sells these lines (decision 1477): JR East's is registered
    /// (decision 1855), the others not yet.
    static var systems: [String] {
        Set(TokyoWave12Traction.lines.keys.map { String($0.split(separator: ":", maxSplits: 1)[0]) }).sorted()
    }
}

// MARK: - Voice

/// One recording: every row of one Japanese name.
struct TokyoWave12VoiceKey: Hashable, Sendable {
    var key: String
    var reading: String
    var risk: TokyoWave12TTSRisk
    var writtenTextJa: String
    /// `<line>|<code>` of each row, in line order.
    var rows: [String]
    /// The interchanges its rows belong to (at most one).
    var hubs: [String]

    /// One key per Japanese name, in the order the lines first name them.
    /// A name whose rows disagree on reading or risk takes its first row's;
    /// the checker reports the disagreement.
    static func collect(from lines: [TokyoWave12Line], interchanges: [TokyoWave12Interchange]) -> [TokyoWave12VoiceKey] {
        var hubOf: [String: String] = [:]
        for hub in interchanges {
            for member in hub.members { hubOf[member] = hub.id }
        }
        var order: [String] = []
        var keys: [String: TokyoWave12VoiceKey] = [:]
        for line in lines {
            for station in line.allStations {
                let row = line.row(station)
                if keys[station.voiceKey] == nil {
                    order.append(station.voiceKey)
                    keys[station.voiceKey] = TokyoWave12VoiceKey(
                        key: station.voiceKey, reading: station.hiraganaReading, risk: station.ttsRisk,
                        writtenTextJa: station.writtenTextJa, rows: [], hubs: []
                    )
                }
                keys[station.voiceKey]?.rows.append(row)
                if let hub = hubOf[station.code], keys[station.voiceKey]?.hubs.contains(hub) == false {
                    keys[station.voiceKey]?.hubs.append(hub)
                }
            }
        }
        return order.compactMap { keys[$0] }
    }

    static var wave12: [TokyoWave12VoiceKey] {
        collect(from: TokyoWave12WiringSpec.lines, interchanges: TokyoWave12Interchange.wave12)
    }

    /// Whether `text` is a reading: hiragana, the long-vowel mark and the
    /// middle dot (decision 1477's `[ぁ-ゖー・]+`).
    static func isReading(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC || $0.value == 0x30FB }
    }

    /// The kana a written name holds that its reading must hold too, as
    /// hiragana: 御茶ノ水's ノ, 高輪ゲートウェイ's ゲートウェイ. The small
    /// ケ of 阿佐ケ谷 is read が and is left out.
    static func writtenKana(of name: String) -> [String] {
        var runs: [String] = []
        var run = ""
        for scalar in name.unicodeScalars {
            let value = scalar.value
            let hiragana = (0x3041...0x3096).contains(value)
            let katakana = (0x30A1...0x30F5).contains(value) && value != 0x30B1
            let mark = value == 0x30FC || (0x30F7...0x30FA).contains(value)
            if hiragana || katakana || mark {
                let folded = katakana ? Unicode.Scalar(value - 0x60).map { String(Character($0)) } ?? "" : String(Character(scalar))
                run += folded
            } else if !run.isEmpty {
                runs.append(run)
                run = ""
            }
        }
        if !run.isEmpty { runs.append(run) }
        return runs
    }
}

// MARK: - Interchanges and through running

/// One of the contract's interchanges: rows of one name, of different
/// lines, within its 100 m tolerance of one centre.
struct TokyoWave12Interchange: Hashable, Sendable {
    var id: String
    var jaName: String
    /// Station codes, in the contract's order.
    var members: [String]

    var canonicalStationKey: String { "hub:\(id)" }

    static let wave12: [TokyoWave12Interchange] = [
        .init(id: "tokyo", jaName: "東京", members: ["JY01", "JK26", "JC01", "JT01", "M17", "JO19"]),
        .init(id: "shinagawa", jaName: "品川", members: ["JY25", "JK20", "JT03", "KK01", "JO17"]),
        .init(id: "shimbashi", jaName: "新橋", members: ["JY29", "JK24", "JT02", "G08", "A10", "JO18"]),
        .init(id: "shibuya", jaName: "渋谷", members: ["JY20", "G01", "TY01"]),
        .init(id: "shinjuku", jaName: "新宿", members: ["JY17", "JC05", "M08"]),
        .init(id: "ikebukuro", jaName: "池袋", members: ["JY13", "M25"]),
        .init(id: "yokohama", jaName: "横浜", members: ["JK12", "JT05", "KK37", "JO13", "TY21"]),
        .init(id: "yotsuya", jaName: "四ツ谷", members: ["JC04", "M12"]),
        .init(id: "sengakuji", jaName: "泉岳寺", members: ["A07", "KK00"]),
        .init(id: "oshiage", jaName: "押上", members: ["A20"]),
        .init(id: "haneda", jaName: "羽田空港第1・第2ターミナル", members: ["KK17"]),
    ]
}

/// One through-running boundary: a line's end where its trains run on
/// onto another line, the other side a Wave 1 or 2 station or a station
/// of a line outside them (`keisei:KS45`).
struct TokyoWave12ThroughRun: Hashable, Sendable {
    /// A Wave 1 or 2 station code.
    var node: String
    /// The station it runs onto: a code, or `<system>:<code>` outside.
    var peer: String
    /// The interchange both are at.
    var hub: String

    static let wave12: [TokyoWave12ThroughRun] = [
        // Keikyu's trains onto the Asakusa Line at Sengakuji.
        .init(node: "KK00", peer: "A07", hub: "sengakuji"),
        // The Asakusa Line's onto Keisei at Oshiage.
        .init(node: "A20", peer: "keisei:KS45", hub: "oshiage"),
        // The Toyoko Line's onto the Fukutoshin Line at Shibuya.
        .init(node: "TY01", peer: "metro:F16", hub: "shibuya"),
        // And onto the Minatomirai Line at Yokohama.
        .init(node: "TY21", peer: "mm:MM01", hub: "yokohama"),
    ]

    /// The line a node belongs to: `keisei:KS45` is `keisei:KS`, a Wave 1
    /// or 2 code its row's line.
    static func line(of node: String, in lines: [TokyoWave12Line]) -> String? {
        if node.contains(":") {
            let parts = node.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            var code = parts[1]
            while code.last?.isNumber == true { code.removeLast() }
            return "\(parts[0]):\(code)"
        }
        return lines.first { $0.allStations.contains { $0.code == node } }?.id
    }
}

// MARK: - PLATEAU stations and Haneda

/// One way to draw a PLATEAU station over the game's platforms (the
/// contract's `stationLandmark`).
struct TokyoWave12LandmarkOption: Hashable, Sendable {
    var railHeightM: Double
    /// `elevated` or `all`.
    var suppressesPlatforms: String
    var keepsBelowM: Double?
    /// When this option is the one, where there is a choice.
    var when: String?
}

/// One of the three PLATEAU stations the contract shares with Nagoya's.
/// Coordinates, outlines and bearings stay in the contract.
struct TokyoWave12PlateauStation: Hashable, Sendable {
    var id: String
    var nameJa: String
    var nameZh: String
    var nameEn: String
    /// The interchange it is, if a Wave 1 or 2 line stops there.
    var hub: String?
    var landmarkOptions: [TokyoWave12LandmarkOption]
    /// The contract's checklist, item by item, to be done when it is
    /// brought in.
    var checklistItems: Int

    static let wave12: [TokyoWave12PlateauStation] = [
        .init(
            id: "tokyo", nameJa: "東京", nameZh: "東京", nameEn: "Tokyo", hub: "tokyo",
            landmarkOptions: [.init(railHeightM: 8.52, suppressesPlatforms: "elevated", keepsBelowM: nil, when: nil)], checklistItems: 5
        ),
        // Two options: which one waits for how the Tokyo map draws Keikyu.
        .init(
            id: "shinagawa", nameJa: "品川", nameZh: "品川", nameEn: "Shinagawa", hub: "shinagawa",
            landmarkOptions: [
                .init(railHeightM: 7.0, suppressesPlatforms: "all", keepsBelowM: 1.7, when: "東京圖把京急畫成高架"),
                .init(railHeightM: 0.5, suppressesPlatforms: "all", keepsBelowM: nil, when: "東京圖只把京急畫在地面或不畫"),
            ],
            checklistItems: 5
        ),
        // No Wave 1 or 2 line stops at Shin-Yokohama: stock only.
        .init(
            id: "shin-yokohama", nameJa: "新横浜", nameZh: "新橫濱", nameEn: "Shin-Yokohama", hub: nil,
            landmarkOptions: [.init(railHeightM: 8.5, suppressesPlatforms: "elevated", keepsBelowM: 1.2, when: nil)], checklistItems: 3
        ),
    ]
}

/// Haneda Airport's two stations on the Airport Line. Terminal 1 and 2
/// is the interchange; Terminal 3 is the stop before it, outside it, and
/// neither the airport's reference point, elevation, runways nor
/// Terminal 3's position is known here.
enum TokyoWave12Haneda {
    static let airportKey = "hnd"
    static let line = "keikyu:KK-airport"
    static let hub = "haneda"
    static let terminal1And2 = "KK17"
    static let terminal3 = "KK16"
}

// MARK: - Pending

/// Something the contract does not settle yet: decision 1477's pending
/// list (`tokyo_wave12_readiness.py --pending`), scope and field, and the
/// Chinese names this table adds. Nothing here fills a value in.
struct TokyoWave12Pending: Hashable, Sendable {
    var scope: String
    var field: String
    var resolveWhen: String

    static let wave12: [TokyoWave12Pending] = [
        .init(scope: "stations", field: "lat/lon", resolveWhen: "開東京地圖包時用 OSM 軌道中心線逐站量"),
        .init(scope: "stations", field: "lat/lon（精確）", resolveWhen: "開東京地圖包時改成各線月台中心"),
        .init(scope: "stations", field: "en", resolveWhen: "錄英文前以各營運者站一覽補英文站名"),
        .init(scope: "stations", field: "zh", resolveWhen: "開東京地圖包時以地圖包的中文站名補，RealTrackLevel.declared 與賣線的站名用它"),
        .init(scope: "plateau:tokyo", field: "map", resolveWhen: "東京地圖包建立的 PR"),
        .init(scope: "plateau:tokyo", field: "groundElevationM", resolveWhen: "接回時由地圖包的地形量（preflight ground-test）"),
        .init(scope: "plateau:tokyo", field: "trackBearings[中央線上層].modelDeg", resolveWhen: "接回時在模型裡量"),
        .init(scope: "plateau:tokyo", field: "plateau.provider", resolveWhen: "接回時開資料集頁核對"),
        .init(scope: "plateau:shinagawa", field: "map", resolveWhen: "東京地圖包建立的 PR"),
        .init(scope: "plateau:shinagawa", field: "groundElevationM", resolveWhen: "接回時由地圖包的地形量（preflight ground-test）"),
        .init(scope: "plateau:shinagawa", field: "levels[JR 東日本].modelRailHeightM", resolveWhen: "接回時在模型裡量"),
        .init(scope: "plateau:shinagawa", field: "trackBearings[JR 東日本（地面）]", resolveWhen: "接回時截圖核對月台，必要時請工作室轉格點"),
        .init(scope: "plateau:shinagawa", field: "plateau.provider", resolveWhen: "接回時開資料集頁核對"),
        .init(scope: "plateau:shinagawa", field: "stationLandmark", resolveWhen: "看東京圖怎麼畫京急（高架或地面）"),
        .init(scope: "plateau:shin-yokohama", field: "map", resolveWhen: "東京地圖包建立的 PR"),
        .init(scope: "plateau:shin-yokohama", field: "groundElevationM", resolveWhen: "接回時由地圖包的地形量（preflight ground-test）"),
        .init(scope: "plateau:shin-yokohama", field: "line", resolveWhen: "東海道新幹線、JR 横浜線或相鉄・東急新横浜線排進範圍時"),
        .init(scope: "plateau:shin-yokohama", field: "levels[JR 横浜線（1 面 2 線）].modelRailHeightM", resolveWhen: "接回時在模型裡量"),
        .init(scope: "plateau:shin-yokohama", field: "trackBearings[JR 横浜線（地面）].modelDeg", resolveWhen: "接回時在模型裡量"),
        .init(scope: "airport:HND", field: "KK16.lat/lon", resolveWhen: "開東京地圖包時用 OSM 軌道中心線量"),
        .init(scope: "airport:HND", field: "KK17.lat/lon（精確）", resolveWhen: "開東京地圖包時改成月台中心"),
        .init(scope: "airport:HND", field: "referencePoint/elevationM/runways", resolveWhen: "接機場模型前，以 AIP 原文與兩個以上公開來源取值"),
        .init(scope: "airport:HND", field: "AirportCatalog", resolveWhen: "開東京地圖包、羽田成為可蓋的機場時"),
        .init(scope: "game", field: "TrackGauge.ofRealLine", resolveWhen: "JR 東日本已登錄（決策 1855）；其他系統由開東京地圖包的 PR 補（1,067 或 1,435，依本表）"),
        .init(scope: "game", field: "TrackGauge.ofRealLine[metro]", resolveWhen: "登錄時照 kintetsu、fksubway 的寫法看 parts[1]"),
        .init(scope: "game", field: "electrification", resolveWhen: "開圖時讓銀座線、丸ノ内線的軌道和淺草線、京急不相連，或另加供電檢查"),
    ]

    /// The one this table adds to decision 1477's.
    static let addedHere: Set<String> = ["stations|zh"]
}

// MARK: - Checker

/// What the checker finds wrong.
enum TokyoWave12WiringProblem: Hashable, Sendable {
    case duplicateCode(String)
    case emptyField(String)
    case notHiragana(String)
    /// The written name's kana are not in its reading.
    case kanaNotRead(String)
    case countMismatch(String)
    /// A row's station body is not the one its interchange or operator
    /// and name make it.
    case bodyBroken(String)
    /// Rows of one name read or rated differently.
    case voiceSplit(String)
    case hubBroken(String)
    /// Two codes that differ only in case share a key (m03 and M03).
    case caseTwinMerged(String)
    case branchBroken(String)
    /// Two names read alike, or a name another map reads otherwise, not
    /// listed high.
    case homophoneNotHigh(String)
    case otherMapNotHigh(String)
    /// The announcer's table would read the name otherwise.
    case announcerConflict(String)
    /// The name is already a key of the announcer's Chinese table.
    case announcerChineseKey(String)
    case tractionMissing(String)
    case throughBroken(String)
    case throughIncompatible(String)
    /// A series cannot run on its own line or on the line it runs onto.
    case fleetIncompatible(String)
    /// The game lays a line at another gauge than its class.
    case gaugeRegistration(String)
    case pendingBroken(String)
}

struct TokyoWave12WiringChecker: Sendable {
    var lines: [TokyoWave12Line] = TokyoWave12WiringSpec.lines
    var interchanges: [TokyoWave12Interchange] = TokyoWave12Interchange.wave12
    var through: [TokyoWave12ThroughRun] = TokyoWave12ThroughRun.wave12
    var traction: [String: TokyoWave12TractionClass] = TokyoWave12Traction.lines
    /// The classes of the through partners' trains, by line: those of
    /// their own line unless written here.
    var stockTraction: [String: TokyoWave12TractionClass] = [:]
    var plateau: [TokyoWave12PlateauStation] = TokyoWave12PlateauStation.wave12
    var pending: [TokyoWave12Pending] = TokyoWave12Pending.wave12
    /// The cab announcer's Japanese and Chinese tables.
    var announcerJapanese: [String: String] = CabAnnouncerPronunciation.overrides(for: .japanese)
    var announcerChinese: [String: String] = CabAnnouncerPronunciation.overrides(for: .traditionalChinese)
    /// Readings other maps give a name (Kansai Wave 3's tables; the tests
    /// add the other maps' JSON).
    var otherReadings: [String: Set<String>] = TokyoWave12WiringChecker.kansaiReadings
    /// The game's gauge for a real line.
    var registeredGauge: @Sendable (String) -> TrackGauge? = { TrackGauge.ofRealLine($0) }

    static var kansaiReadings: [String: Set<String>] {
        var readings: [String: Set<String>] = [:]
        for table in [
            KansaiWave3APronunciationOverrides.japanese, KansaiWave3BPronunciationOverrides.japanese,
            KansaiWave3JRPronunciationOverrides.japanese,
        ] {
            for (name, reading) in table { readings[name, default: []].insert(reading) }
        }
        return readings
    }

    private var rows: [(line: TokyoWave12Line, station: TokyoWave12Station)] {
        lines.flatMap { line in line.allStations.map { (line: line, station: $0) } }
    }

    var voiceKeys: [TokyoWave12VoiceKey] { TokyoWave12VoiceKey.collect(from: lines, interchanges: interchanges) }

    /// Everything wrong with the tables, each problem once.
    func problems() -> [TokyoWave12WiringProblem] {
        var found = rowProblems()
        found += countProblems()
        found += bodyProblems()
        found += voiceProblems()
        found += hubProblems()
        found += tractionProblems()
        found += throughProblems()
        found += gaugeProblems()
        found += plateauProblems()
        var unique: [TokyoWave12WiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    /// Rows: unique codes, no blank field, readings in hiragana that hold
    /// the name's own kana.
    private func rowProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        var codes: Set<String> = []
        for (line, station) in rows {
            let reference = line.row(station)
            if !codes.insert(station.code).inserted { found.append(.duplicateCode(reference)) }
            let fields = [station.code, station.jaName, station.hiraganaReading, station.canonicalStationKey] + [station.zhKey, station.enName].compactMap { $0 }
            if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(reference)) }
            if !TokyoWave12VoiceKey.isReading(station.hiraganaReading) { found.append(.notHiragana(reference)) }
            for run in TokyoWave12VoiceKey.writtenKana(of: station.jaName) where !station.hiraganaReading.contains(run) {
                found.append(.kanaNotRead(reference))
            }
        }
        return found
    }

    private func countProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        if lines.count != TokyoWave12WiringSpec.expectedLines { found.append(.countMismatch("lines \(lines.count)")) }
        if rows.count != TokyoWave12WiringSpec.expectedRows { found.append(.countMismatch("rows \(rows.count)")) }
        let keys = voiceKeys
        if keys.count != TokyoWave12WiringSpec.expectedVoiceKeys { found.append(.countMismatch("voice keys \(keys.count)")) }
        for risk in TokyoWave12TTSRisk.allCases {
            let count = keys.filter { $0.risk == risk }.count
            if count != TokyoWave12WiringSpec.expectedRisk[risk] { found.append(.countMismatch("\(risk.rawValue) \(count)")) }
        }
        let shared = keys.filter { $0.rows.count > 1 }
        if shared.count != TokyoWave12WiringSpec.expectedSharedKeys { found.append(.countMismatch("shared keys \(shared.count)")) }
        let merged = shared.reduce(0) { $0 + $1.rows.count - 1 }
        if merged != TokyoWave12WiringSpec.expectedMergedRows { found.append(.countMismatch("merged rows \(merged)")) }
        return found
    }

    /// Bodies: an interchange's members are its body, every other row its
    /// operator's body of its name.
    private func bodyProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        var hubOf: [String: TokyoWave12Interchange] = [:]
        for hub in interchanges {
            for member in hub.members { hubOf[member] = hub }
        }
        var names: [String: String] = [:]
        for (line, station) in rows {
            let natural = hubOf[station.code]?.canonicalStationKey ?? "\(line.system)|\(station.jaName)"
            if station.canonicalStationKey != natural { found.append(.bodyBroken(line.row(station))) }
            if let earlier = names[station.canonicalStationKey], earlier != station.jaName {
                found.append(.bodyBroken(station.canonicalStationKey))
            }
            names[station.canonicalStationKey] = station.jaName
        }
        return found
    }

    /// Voice: one reading and risk per name, a branch's end one key with
    /// the station it joins, no two case twins in one key, two names read
    /// alike or read otherwise on another map listed high, and no clash
    /// with the announcer's tables.
    private func voiceProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        let voiceKeys = voiceKeys
        let byKey = Dictionary(voiceKeys.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for (line, station) in rows {
            let key = byKey[station.voiceKey]
            if key?.reading != station.hiraganaReading || key?.risk != station.ttsRisk { found.append(.voiceSplit(line.row(station))) }
        }
        var keyOf: [String: String] = [:]
        for (_, station) in rows { keyOf[station.code] = station.voiceKey }
        var allowedTwins: Set<String> = []
        for line in lines where !line.branch.isEmpty {
            guard let end = line.branch.last, let joins = line.branchJoins else {
                found.append(.branchBroken(line.id))
                continue
            }
            if !line.stations.contains(where: { $0.code == joins }) || keyOf[end.code] != keyOf[joins] {
                found.append(.branchBroken("\(end.code)>\(joins)"))
            }
            allowedTwins.insert(end.code)
            allowedTwins.insert(joins)
        }
        for code in keyOf.keys.sorted() {
            let twin = String(code.map { $0.isUppercase ? Character($0.lowercased()) : Character($0.uppercased()) })
            guard twin != code, let twinKey = keyOf[twin], twinKey == keyOf[code], !allowedTwins.contains(code) else { continue }
            found.append(.caseTwinMerged(code < twin ? "\(code)/\(twin)" : "\(twin)/\(code)"))
        }
        var byReading: [String: [String]] = [:]
        for key in voiceKeys { byReading[key.reading, default: []].append(key.key) }
        for (_, names) in byReading where names.count > 1 {
            for name in names where byKey[name]?.risk != .high { found.append(.homophoneNotHigh(name)) }
        }
        for key in voiceKeys {
            if let others = otherReadings[key.key], !others.subtracting([key.reading]).isEmpty, key.risk != .high {
                found.append(.otherMapNotHigh(key.key))
            }
            if let spoken = announcerJapanese[key.key], spoken != key.reading, spoken != key.key {
                found.append(.announcerConflict(key.key))
            }
            if announcerChinese[key.key] != nil { found.append(.announcerChineseKey(key.key)) }
        }
        return found
    }

    /// Interchanges: every member a row of the hub's name, of a different
    /// line, under one key; no key spans two hubs.
    private func hubProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        let byCode = Dictionary(rows.map { ($0.station.code, $0) }, uniquingKeysWith: { first, _ in first })
        for hub in interchanges {
            var hubLines: Set<String> = []
            for member in hub.members {
                guard let entry = byCode[member] else {
                    found.append(.hubBroken("\(hub.id)|\(member)"))
                    continue
                }
                if entry.station.jaName != hub.jaName || !hubLines.insert(entry.line.id).inserted { found.append(.hubBroken("\(hub.id)|\(member)")) }
            }
            if hub.members.isEmpty { found.append(.hubBroken(hub.id)) }
        }
        for key in voiceKeys where key.hubs.count > 1 { found.append(.hubBroken(key.key)) }
        return found
    }

    /// Traction: every line and partner classed, every series runs on its
    /// own line.
    private func tractionProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        for line in lines {
            guard let own = traction[line.id] else {
                found.append(.tractionMissing(line.id))
                continue
            }
            for stock in line.rollingStock {
                let train = stockTraction["\(line.id)|\(stock.series)"] ?? own
                if !train.isCompatible(with: own) { found.append(.fleetIncompatible("\(line.id)|\(stock.series)")) }
            }
        }
        for partner in TokyoWave12Traction.throughPartners where traction[partner] == nil { found.append(.tractionMissing(partner)) }
        return found
    }

    /// Through running: a line's end at its interchange, onto a classed
    /// line of the same gauge, voltage and collection, and every series of
    /// each side able to run on the other.
    private func throughProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        var seen: Set<String> = []
        for run in through {
            let name = "\(run.node)>\(run.peer)"
            if !seen.insert(run.node).inserted || !seen.insert(run.peer).inserted { found.append(.throughBroken(name)) }
            guard let ownLine = TokyoWave12ThroughRun.line(of: run.node, in: lines),
                  let peerLine = TokyoWave12ThroughRun.line(of: run.peer, in: lines),
                  let line = lines.first(where: { $0.id == ownLine }),
                  let hub = interchanges.first(where: { $0.id == run.hub }) else {
                found.append(.throughBroken(name))
                continue
            }
            if line.stations.first?.code != run.node && line.stations.last?.code != run.node { found.append(.throughBroken(name)) }
            if !hub.members.contains(run.node) { found.append(.throughBroken(name)) }
            if !run.peer.contains(":"), !hub.members.contains(run.peer) { found.append(.throughBroken(name)) }
            if ownLine == peerLine { found.append(.throughBroken(name)) }
            guard let ownClass = traction[ownLine], let peerClass = traction[peerLine] else {
                found.append(.tractionMissing(traction[ownLine] == nil ? ownLine : peerLine))
                continue
            }
            if !ownClass.isCompatible(with: peerClass) || !peerClass.isCompatible(with: ownClass) {
                found.append(.throughIncompatible(name))
            }
            for (mine, theirs) in [(ownLine, peerClass), (peerLine, ownClass)] {
                for stock in lines.first(where: { $0.id == mine })?.rollingStock ?? [] {
                    let train = stockTraction["\(mine)|\(stock.series)"] ?? traction[mine]
                    if let train, !train.isCompatible(with: theirs) { found.append(.fleetIncompatible("\(name) \(mine)|\(stock.series)")) }
                }
            }
        }
        return found
    }

    /// The game's gauge for each line it knows: its class's, never the
    /// Shinkansen's.
    private func gaugeProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        for (line, cls) in traction.sorted(by: { $0.key < $1.key }) {
            guard let gauge = registeredGauge(line) else { continue }
            if gauge != TrackGauge(cls.gauge) { found.append(.gaugeRegistration(line)) }
        }
        return found
    }

    /// PLATEAU and pending: each station named once, at most one option
    /// without its condition, a Wave 1 or 2 station's hub one of the
    /// interchanges, and the pending list naming each field once.
    private func plateauProblems() -> [TokyoWave12WiringProblem] {
        var found: [TokyoWave12WiringProblem] = []
        var ids: Set<String> = []
        for station in plateau {
            if !ids.insert(station.id).inserted { found.append(.pendingBroken("plateau:\(station.id)")) }
            if station.landmarkOptions.isEmpty { found.append(.pendingBroken("plateau:\(station.id)|stationLandmark")) }
            if station.landmarkOptions.count > 1, station.landmarkOptions.contains(where: { ($0.when ?? "").isEmpty }) {
                found.append(.pendingBroken("plateau:\(station.id)|stationLandmark"))
            }
            if station.landmarkOptions.count > 1, !pending.contains(where: { $0.scope == "plateau:\(station.id)" && $0.field == "stationLandmark" }) {
                found.append(.pendingBroken("plateau:\(station.id)|stationLandmark"))
            }
            if let hub = station.hub {
                if interchanges.first(where: { $0.id == hub })?.jaName != station.nameJa { found.append(.hubBroken("plateau:\(station.id)")) }
            } else if !pending.contains(where: { $0.scope == "plateau:\(station.id)" && $0.field == "line" }) {
                found.append(.pendingBroken("plateau:\(station.id)|line"))
            }
        }
        var fields: Set<String> = []
        for item in pending where !fields.insert("\(item.scope)|\(item.field)").inserted {
            found.append(.pendingBroken("\(item.scope)|\(item.field)"))
        }
        // While no line has its Chinese name, the list must say so.
        if rows.contains(where: { $0.station.zhKey == nil }), !fields.contains("stations|zh") { found.append(.pendingBroken("stations|zh")) }
        if rows.contains(where: { $0.station.enName == nil }), !fields.contains("stations|en") { found.append(.pendingBroken("stations|en")) }
        return found
    }
}
