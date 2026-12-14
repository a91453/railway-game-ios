// Decision 1476 (NAGOYA-WAVE1-WIRING-SPEC): the Swift side of decision
// 1405's Nagoya Wave 1 contract (`tools/nagoya-map/nagoya_wave1_spec.json`,
// with decision 1436's airport amendment) and of decision 1472's readiness
// tables (`tools/nagoya-map/nagoya_wave1_readiness.json`): the seven lines
// station by station, the voice keys and readings, the nine interchanges,
// the three gauge and power classes and which lines may share track, Chubu
// Centrair's runway, and the seven PLATEAU stations with what is still to
// be settled when the map opens.
//
// Data and checks only: nothing here lays track, sells a line, changes a
// map pack, a save, ``TrackGauge/ofRealLine(_:)`` or
// ``RealTrackLevel/declared``. The wiring that does reads these tables, and
// `NagoyaWave1WiringTests` holds them to the two JSON files row by row.

import Foundation
import GameCore

/// How likely a station name is to be misread by a Japanese voice
/// (decision 1472): high for the contract's hard readings, medium for a
/// renamed, alternately written or alternately spelt name, low otherwise.
enum NagoyaWave1TTSRisk: String, Hashable, Sendable, CaseIterable {
    case high = "高"
    case medium = "中"
    case low = "低"
}

/// One station of a Wave 1 line, as the contract lists it.
struct NagoyaWave1Station: Hashable, Sendable {
    /// The operator's station number.
    var code: String
    /// The Traditional Chinese name, also the station's voice key.
    var zhName: String
    var jaName: String
    var enName: String
    /// The reading in hiragana (the long-vowel mark allowed).
    var hiraganaReading: String
    var ttsRisk: NagoyaWave1TTSRisk
    /// The interchange the station belongs to, if any.
    var hub: String?
    /// The contract's `hardReading`.
    var hardReading: Bool
    /// Another way the name is written in Chinese, or spelt in English.
    var zhAlt: String?
    var enAlt: String?
    /// The contract's note: a rename, a spelling change, a pending point.
    var note: String?

    init(
        _ code: String, _ zhName: String, _ jaName: String, _ enName: String, _ hiraganaReading: String,
        _ ttsRisk: NagoyaWave1TTSRisk, hub: String?, hardReading: Bool = false,
        zhAlt: String? = nil, enAlt: String? = nil, note: String? = nil
    ) {
        self.code = code
        self.zhName = zhName
        self.jaName = jaName
        self.enName = enName
        self.hiraganaReading = hiraganaReading
        self.ttsRisk = ttsRisk
        self.hub = hub
        self.hardReading = hardReading
        self.zhAlt = zhAlt
        self.enAlt = enAlt
        self.note = note
    }

    /// The risk decision 1472 gives the row.
    var derivedRisk: NagoyaWave1TTSRisk {
        if hardReading { return .high }
        if note != nil || zhAlt != nil || enAlt != nil { return .medium }
        return .low
    }

    /// What a Japanese voice is given: the reading where the name is at
    /// risk, the name itself otherwise.
    var writtenTextJa: String { ttsRisk == .low ? jaName : hiraganaReading }
}

/// How a line runs: end to end, or round a loop.
enum NagoyaWave1Topology: Hashable, Sendable {
    case linear(termini: [String])
    /// The Meijo Line: its core stations, then `closingVia` back to
    /// `closesAt`, `totalStations` in all.
    case loop(totalStations: Int, closingVia: [String], closesAt: String)
}

/// Trains an hour and the gap between them, at the peak and off it.
struct NagoyaWave1Service: Hashable, Sendable {
    var peakTph: Int
    var peakHeadwayMin: Double
    var offpeakTph: Int
    var offpeakHeadwayMin: Double
}

/// A train the line runs, as the contract names it.
struct NagoyaWave1RollingStock: Hashable, Sendable {
    var series: String
    var use: String
    /// The formations it runs in, shortest first.
    var cars: [Int]
    /// Top speed in km/h, where the contract has one.
    var maxKmh: Int?

    init(_ series: String, _ use: String, cars: [Int], maxKmh: Int?) {
        self.series = series
        self.use = use
        self.cars = cars
        self.maxKmh = maxKmh
    }
}

/// A line's gauge, current and how it collects it (decision 1472's three
/// classes).
enum NagoyaWave1Traction: String, Hashable, Sendable, CaseIterable {
    case capeDC1500Overhead = "cape-dc1500-overhead"
    case standardDC1500Overhead = "standard-dc1500-overhead"
    case standardDC600ThirdRail = "standard-dc600-thirdRail"

    enum CurrentCollection: String, Hashable, Sendable {
        case overhead
        case thirdRail
    }

    /// Why a train of one class cannot run on a line of another.
    enum Mismatch: Hashable, Sendable {
        case gauge
        case power
        case collection
    }

    var gaugeMm: Int {
        switch self {
        case .capeDC1500Overhead: 1_067
        case .standardDC1500Overhead, .standardDC600ThirdRail: 1_435
        }
    }

    /// Direct current, in volts.
    var volts: Int {
        switch self {
        case .capeDC1500Overhead, .standardDC1500Overhead: 1_500
        case .standardDC600ThirdRail: 600
        }
    }

    var collection: CurrentCollection {
        switch self {
        case .capeDC1500Overhead, .standardDC1500Overhead: .overhead
        case .standardDC600ThirdRail: .thirdRail
        }
    }

    /// The gauge the game lays a line of this class at.
    var trackGauge: TrackGauge { gaugeMm == 1_067 ? .cape : .standard }

    /// Everything that keeps a train of this class off `other`'s track;
    /// empty when it may run there.
    func mismatches(with other: NagoyaWave1Traction) -> [Mismatch] {
        var found: [Mismatch] = []
        if gaugeMm != other.gaugeMm { found.append(.gauge) }
        if volts != other.volts { found.append(.power) }
        if collection != other.collection { found.append(.collection) }
        return found
    }
}

/// A Wave 1 line, its stations in the contract's order.
struct NagoyaWave1Line: Hashable, Sendable {
    var id: String
    var operatorJA: String
    var zhName: String
    var enName: String
    var jaName: String
    var topology: NagoyaWave1Topology
    var lengthKm: Double
    var service: NagoyaWave1Service
    var gameServices: [String]
    var rollingStock: [NagoyaWave1RollingStock]
    var traction: NagoyaWave1Traction
    var stations: [NagoyaWave1Station]

    /// The system, the part of the id before the colon.
    var system: String { String(id.split(separator: ":").first ?? Substring(id)) }

    /// `<line>|<code>`, the row reference.
    func row(_ station: NagoyaWave1Station) -> String { "\(id)|\(station.code)" }

    /// The loop's stops in order, back to the first; the stations for a
    /// line that is not a loop.
    var loopOrder: [String] {
        switch topology {
        case .linear: stations.map(\.code)
        case .loop(_, let closingVia, let closesAt): stations.map(\.code) + closingVia + [closesAt]
        }
    }
}

enum NagoyaWave1WiringSpec {
    static let meitetsuTA = NagoyaWave1Line(
        id: "meitetsu:TA", operatorJA: "名古屋鉄道",
        zhName: "名鐵常滑線・空港線", enName: "Meitetsu Tokoname Line & Airport Line", jaName: "名鉄常滑線・空港線",
        topology: .linear(termini: ["NH36", "TA24"]), lengthKm: 33.5,
        service: .init(peakTph: 17, peakHeadwayMin: 3.5, offpeakTph: 8, offpeakHeadwayMin: 7.5),
        gameServices: ["μSKY", "特急", "普通"],
        rollingStock: [
            .init("2000系 ミュースカイ", "μSKY（全車特別車）", cars: [4, 8], maxKmh: 120),
            .init("2200系", "特急（1、2 號車特別車）", cars: [6, 8], maxKmh: 120),
            .init("3300系等一般車", "急行、準急、普通", cars: [4, 6], maxKmh: nil),
        ],
        traction: .capeDC1500Overhead,
        stations: [
            .init("NH36", "名鐵名古屋", "名鉄名古屋", "Meitetsu Nagoya", "めいてつなごや", .low, hub: "nagoya"),
            .init("NH34", "金山", "金山", "Kanayama", "かなやま", .low, hub: "kanayama"),
            .init("NH33", "神宮前", "神宮前", "Jingū-mae", "じんぐうまえ", .low, hub: nil),
            .init("TA03", "大江", "大江", "Ōe", "おおえ", .low, hub: nil),
            .init("TA07", "聚樂園", "聚楽園", "Shūrakuen", "しゅうらくえん", .high, hub: nil, hardReading: true),
            .init("TA09", "太田川", "太田川", "Ōtagawa", "おおたがわ", .low, hub: nil),
            .init("TA10", "尾張橫須賀", "尾張横須賀", "Owari Yokosuka", "おわりよこすか", .low, hub: nil),
            .init("TA12", "朝倉", "朝倉", "Asakura", "あさくら", .low, hub: nil),
            .init("TA16", "新舞子", "新舞子", "Shin Maiko", "しんまいこ", .low, hub: nil),
            .init("TA22", "常滑", "常滑", "Tokoname", "とこなめ", .high, hub: nil, hardReading: true),
            .init("TA23", "臨空常滑", "りんくう常滑", "Rinkū Tokoname", "りんくうとこなめ", .low, hub: nil),
            .init("TA24", "中部國際機場", "中部国際空港", "Central Japan International Airport", "ちゅうぶこくさいくうこう", .medium, hub: "chubu-airport", zhAlt: "中部國際空港", note: "站點座標待開圖時定案：兩個公開座標相差約 54 m，見 airport.railStationPosition"),
        ]
    )

    static let tokaido = NagoyaWave1Line(
        id: "jrcentral:CA", operatorJA: "東海旅客鉄道",
        zhName: "JR 東海道本線", enName: "JR Tōkaidō Main Line", jaName: "東海道本線",
        topology: .linear(termini: ["CA42", "CA74"]), lengthKm: 102.7,
        service: .init(peakTph: 15, peakHeadwayMin: 4.0, offpeakTph: 8, offpeakHeadwayMin: 7.5),
        gameServices: ["新快速", "普通"],
        rollingStock: [
            .init("313系 5000番台", "新快速、特別快速、快速", cars: [6, 8], maxKmh: 120),
            .init("313系 0番台", "普通、加掛", cars: [4], maxKmh: 120),
            .init("315系 3000番台", "區間快速（大府—大垣）", cars: [4], maxKmh: 120),
        ],
        traction: .capeDC1500Overhead,
        stations: [
            .init("CA42", "豐橋", "豊橋", "Toyohashi", "とよはし", .low, hub: "toyohashi"),
            .init("CA47", "蒲郡", "蒲郡", "Gamagōri", "がまごおり", .high, hub: nil, hardReading: true),
            .init("CA52", "岡崎", "岡崎", "Okazaki", "おかざき", .low, hub: nil),
            .init("CA54", "安城", "安城", "Anjō", "あんじょう", .low, hub: nil),
            .init("CA58", "刈谷", "刈谷", "Kariya", "かりや", .low, hub: nil),
            .init("CA60", "大府", "大府", "Ōbu", "おおぶ", .high, hub: nil, hardReading: true),
            .init("CA61", "共和", "共和", "Kyōwa", "きょうわ", .low, hub: nil),
            .init("CA66", "金山", "金山", "Kanayama", "かなやま", .low, hub: "kanayama"),
            .init("CA68", "名古屋", "名古屋", "Nagoya", "なごや", .low, hub: "nagoya"),
            .init("CA71", "稻澤", "稲沢", "Inazawa", "いなざわ", .low, hub: nil),
            .init("CA72", "尾張一宮", "尾張一宮", "Owari-Ichinomiya", "おわりいちのみや", .low, hub: nil),
            .init("CA74", "岐阜", "岐阜", "Gifu", "ぎふ", .low, hub: "gifu"),
        ]
    )

    static let chuo = NagoyaWave1Line(
        id: "jrcentral:CF", operatorJA: "東海旅客鉄道",
        zhName: "JR 中央本線", enName: "JR Chūō Main Line", jaName: "中央本線",
        topology: .linear(termini: ["CF00", "CF12"]), lengthKm: 36.2,
        service: .init(peakTph: 14, peakHeadwayMin: 4.3, offpeakTph: 6, offpeakHeadwayMin: 10.0),
        gameServices: ["區間快速", "普通"],
        rollingStock: [
            .init("315系 0番台", "快速、區間快速、普通", cars: [8], maxKmh: 130),
        ],
        traction: .capeDC1500Overhead,
        stations: [
            .init("CF00", "名古屋", "名古屋", "Nagoya", "なごや", .low, hub: "nagoya"),
            .init("CF01", "金山", "金山", "Kanayama", "かなやま", .low, hub: "kanayama"),
            .init("CF02", "鶴舞", "鶴舞", "Tsurumai", "つるまい", .high, hub: nil, hardReading: true, note: "站名讀つるまい；同名的鶴舞公園讀つるま"),
            .init("CF03", "千種", "千種", "Chikusa", "ちくさ", .low, hub: "chikusa"),
            .init("CF04", "大曾根", "大曽根", "Ōzone", "おおぞね", .low, hub: "ozone"),
            .init("CF05", "新守山", "新守山", "Shin-Moriyama", "しんもりやま", .low, hub: nil),
            .init("CF06", "勝川", "勝川", "Kachigawa", "かちがわ", .high, hub: nil, hardReading: true),
            .init("CF07", "春日井", "春日井", "Kasugai", "かすがい", .low, hub: nil),
            .init("CF08", "神領", "神領", "Jinryō", "じんりょう", .high, hub: nil, hardReading: true),
            .init("CF09", "高藏寺", "高蔵寺", "Kōzōji", "こうぞうじ", .low, hub: nil),
            .init("CF12", "多治見", "多治見", "Tajimi", "たじみ", .low, hub: nil),
        ]
    )

    static let kintetsuNagoya = NagoyaWave1Line(
        id: "kintetsu:E", operatorJA: "近畿日本鉄道",
        zhName: "近鐵名古屋線", enName: "Kintetsu Nagoya Line", jaName: "近鉄名古屋線",
        topology: .linear(termini: ["E01", "E39"]), lengthKm: 66.5,
        service: .init(peakTph: 18, peakHeadwayMin: 3.3, offpeakTph: 8, offpeakHeadwayMin: 7.5),
        gameServices: ["急行", "普通"],
        rollingStock: [
            .init("5200系", "急行", cars: [4], maxKmh: nil),
            .init("2610系", "急行", cars: [4], maxKmh: nil),
            .init("1000、1010、1201、1230系群、9000系等", "準急、普通", cars: [2, 3], maxKmh: nil),
        ],
        traction: .standardDC1500Overhead,
        stations: [
            .init("E01", "近鐵名古屋", "近鉄名古屋", "Kintetsu-Nagoya", "きんてつなごや", .low, hub: "nagoya"),
            .init("E08", "近鐵蟹江", "近鉄蟹江", "Kintetsu-Kanie", "きんてつかにえ", .low, hub: nil),
            .init("E11", "近鐵彌富", "近鉄弥富", "Kintetsu-Yatomi", "きんてつやとみ", .low, hub: nil),
            .init("E13", "桑名", "桑名", "Kuwana", "くわな", .low, hub: nil),
            .init("E17", "近鐵富田", "近鉄富田", "Kintetsu-Tomida", "きんてつとみだ", .high, hub: nil, hardReading: true),
            .init("E21", "近鐵四日市", "近鉄四日市", "Kintetsu-Yokkaichi", "きんてつよっかいち", .low, hub: nil),
            .init("E24", "鹽濱", "塩浜", "Shiohama", "しおはま", .low, hub: nil),
            .init("E29", "伊勢若松", "伊勢若松", "Ise-Wakamatsu", "いせわかまつ", .low, hub: nil),
            .init("E31", "白子", "白子", "Shiroko", "しろこ", .high, hub: nil, hardReading: true),
            .init("E38", "江戶橋", "江戸橋", "Edobashi", "えどばし", .low, hub: nil),
            .init("E39", "津", "津", "Tsu", "つ", .low, hub: nil),
        ]
    )

    static let higashiyama = NagoyaWave1Line(
        id: "nagoyasubway:H", operatorJA: "名古屋市交通局",
        zhName: "名古屋市營地下鐵東山線", enName: "Nagoya Municipal Subway Higashiyama Line", jaName: "名古屋市営地下鉄東山線",
        topology: .linear(termini: ["H01", "H22"]), lengthKm: 20.6,
        service: .init(peakTph: 20, peakHeadwayMin: 3.0, offpeakTph: 10, offpeakHeadwayMin: 6.0),
        gameServices: ["普通"],
        rollingStock: [
            .init("N1000形", "普通", cars: [6], maxKmh: 65),
            .init("5050形", "普通", cars: [6], maxKmh: 65),
        ],
        traction: .standardDC600ThirdRail,
        stations: [
            .init("H01", "高畑", "高畑", "Takabata", "たかばた", .high, hub: nil, hardReading: true),
            .init("H03", "岩塚", "岩塚", "Iwatsuka", "いわつか", .low, hub: nil),
            .init("H04", "中村公園", "中村公園", "Nakamura-Kōen", "なかむらこうえん", .low, hub: nil),
            .init("H08", "名古屋", "名古屋", "Nagoya", "なごや", .low, hub: "nagoya"),
            .init("H09", "伏見", "伏見", "Fushimi", "ふしみ", .low, hub: nil),
            .init("H10", "榮", "栄", "Sakae", "さかえ", .low, hub: "sakae"),
            .init("H12", "千種", "千種", "Chikusa", "ちくさ", .low, hub: "chikusa"),
            .init("H13", "今池", "今池", "Imaike", "いまいけ", .low, hub: nil),
            .init("H14", "池下", "池下", "Ikeshita", "いけした", .low, hub: nil),
            .init("H16", "本山", "本山", "Motoyama", "もとやま", .low, hub: "motoyama"),
            .init("H17", "東山公園", "東山公園", "Higashiyama-Kōen", "ひがしやまこうえん", .low, hub: nil),
            .init("H18", "星丘", "星ヶ丘", "Hoshigaoka", "ほしがおか", .medium, hub: nil, zhAlt: "星ヶ丘"),
            .init("H20", "上社", "上社", "Kamiyashiro", "かみやしろ", .high, hub: nil, hardReading: true),
            .init("H22", "藤丘", "藤が丘", "Fujigaoka", "ふじがおか", .medium, hub: nil, zhAlt: "藤が丘", note: "2004 年起站名寫作「藤が丘」（原「藤ヶ丘」）"),
        ]
    )

    static let meijo = NagoyaWave1Line(
        id: "nagoyasubway:M", operatorJA: "名古屋市交通局",
        zhName: "名古屋市營地下鐵名城線", enName: "Nagoya Municipal Subway Meijō Line", jaName: "名古屋市営地下鉄名城線",
        topology: .loop(totalStations: 28, closingVia: ["M24", "M25", "M26", "M27", "M28"], closesAt: "M01"), lengthKm: 26.4,
        service: .init(peakTph: 19, peakHeadwayMin: 3.2, offpeakTph: 6, offpeakHeadwayMin: 10.0),
        gameServices: ["普通（雙向環狀）"],
        rollingStock: [
            .init("2000形", "普通", cars: [6], maxKmh: 65),
        ],
        traction: .standardDC600ThirdRail,
        stations: [
            .init("M01", "金山", "金山", "Kanayama", "かなやま", .low, hub: "kanayama"),
            .init("M03", "上前津", "上前津", "Kami-Maezu", "かみまえづ", .high, hub: nil, hardReading: true),
            .init("M05", "榮", "栄", "Sakae", "さかえ", .low, hub: "sakae"),
            .init("M06", "久屋大通", "久屋大通", "Hisaya-Ōdori", "ひさやおおどおり", .low, hub: nil),
            .init("M07", "名古屋城", "名古屋城", "Nagoya-jō", "なごやじょう", .medium, hub: nil, enAlt: "Nagoyajo", note: "2023-01-04 由「市役所」改名"),
            .init("M11", "平安通", "平安通", "Heian-dōri", "へいあんどおり", .low, hub: nil),
            .init("M12", "大曾根", "大曽根", "Ōzone", "おおぞね", .low, hub: "ozone"),
            .init("M13", "名古屋巨蛋前矢田", "ナゴヤドーム前矢田", "Nagoya Dome-mae Yada", "なごやどーむまえやだ", .low, hub: nil),
            .init("M17", "本山", "本山", "Motoyama", "もとやま", .low, hub: "motoyama"),
            .init("M18", "名古屋大學", "名古屋大学", "Nagoya Daigaku", "なごやだいがく", .low, hub: nil),
            .init("M20", "八事", "八事", "Yagoto", "やごと", .high, hub: nil, hardReading: true),
            .init("M23", "新瑞橋", "新瑞橋", "Aratamabashi", "あらたまばし", .high, hub: nil, hardReading: true),
        ]
    )

    static let aonami = NagoyaWave1Line(
        id: "aonami:AN", operatorJA: "名古屋臨海高速鉄道",
        zhName: "あおなみ線", enName: "Aonami Line", jaName: "あおなみ線",
        topology: .linear(termini: ["AN01", "AN11"]), lengthKm: 15.2,
        service: .init(peakTph: 6, peakHeadwayMin: 10.0, offpeakTph: 4, offpeakHeadwayMin: 15.0),
        gameServices: ["普通"],
        rollingStock: [
            .init("1000形", "普通", cars: [4], maxKmh: nil),
        ],
        traction: .capeDC1500Overhead,
        stations: [
            .init("AN01", "名古屋", "名古屋", "Nagoya", "なごや", .low, hub: "nagoya"),
            .init("AN02", "笹島演奏廳", "ささしまライブ", "Sasashima-raibu", "ささしまらいぶ", .medium, hub: nil, zhAlt: "笹島Live", note: "官方英文採羅馬字 Sasashima-raibu"),
            .init("AN04", "荒子", "荒子", "Arako", "あらこ", .low, hub: nil),
            .init("AN06", "中島", "中島", "Nakajima", "なかじま", .low, hub: nil),
            .init("AN07", "港北", "港北", "Kōhoku", "こうほく", .medium, hub: nil, note: "2022-03-12 由「名古屋競馬場前」改名"),
            .init("AN08", "荒子川公園", "荒子川公園", "Arakogawa-kōen", "あらこがわこうえん", .low, hub: nil),
            .init("AN09", "稻永", "稲永", "Inaei", "いなえい", .high, hub: nil, hardReading: true),
            .init("AN11", "金城埠頭", "金城ふ頭", "Kinjō-futō", "きんじょうふとう", .medium, hub: nil, zhAlt: "金城ふ頭"),
        ]
    )

    /// The seven lines in the contract's order.
    static let lines = [meitetsuTA, tokaido, chuo, kintetsuNagoya, higashiyama, meijo, aonami]

    /// Decision 1405: 80 station rows; decision 1472: 70 voice keys, 15
    /// high-, 7 medium- and 48 low-risk.
    static let expectedRows = 80
    static let expectedVoiceKeys = 70
    static let expectedRiskCounts: [NagoyaWave1TTSRisk: Int] = [.high: 15, .medium: 7, .low: 48]

    /// Every line is still planned: the game has no Nagoya map, so none is
    /// for sale (the contract's `nagoya_pack_in_game` and `regionsOpen`).
    static let mapPackInGame = false

    /// Stations whose note records a rename, with the former name and the
    /// day it changed.
    static let renames: [(code: String, former: String, since: String)] = [
        ("M07", "市役所", "2023-01-04"),
        ("AN07", "名古屋競馬場前", "2022-03-12"),
    ]
}

// MARK: - Voice

/// One recording key: stations with one Japanese name are one key, its
/// Traditional Chinese name the key (decision 1472's ledger).
struct NagoyaWave1VoiceKey: Hashable, Sendable {
    var zhKey: String
    var jaName: String
    var enName: String
    var hiraganaReading: String
    /// The highest risk of its rows.
    var risk: NagoyaWave1TTSRisk
    var hub: String?
    /// The station codes it is spoken for, in line order.
    var codes: [String]

    var writtenTextJa: String { risk == .low ? jaName : hiraganaReading }
}

enum NagoyaWave1Voice {
    /// The keys in the order their first station appears.
    static var keys: [NagoyaWave1VoiceKey] { collect(from: NagoyaWave1WiringSpec.lines) }

    static func collect(from lines: [NagoyaWave1Line]) -> [NagoyaWave1VoiceKey] {
        var order: [String] = []
        var groups: [String: [NagoyaWave1Station]] = [:]
        for line in lines {
            for station in line.stations {
                if groups[station.jaName] == nil { order.append(station.jaName) }
                groups[station.jaName, default: []].append(station)
            }
        }
        let rank: [NagoyaWave1TTSRisk] = [.high, .medium, .low]
        return order.compactMap { ja in
            guard let group = groups[ja], let first = group.first else { return nil }
            let risk = group.map(\.ttsRisk).min { (rank.firstIndex(of: $0) ?? 0) < (rank.firstIndex(of: $1) ?? 0) } ?? .low
            return NagoyaWave1VoiceKey(
                zhKey: first.zhName, jaName: ja, enName: first.enName, hiraganaReading: first.hiraganaReading,
                risk: risk, hub: first.hub, codes: group.map(\.code)
            )
        }
    }

    /// The readings of the medium- and high-risk names, by each name a
    /// station may bear (Traditional Chinese and Japanese), in the form
    /// ``CabAnnouncerPronunciation`` keeps them.
    static var japanese: [String: String] {
        var table: [String: String] = [:]
        for key in keys where key.risk != .low {
            for name in [key.zhKey, key.jaName] where name != key.hiraganaReading {
                table[name] = key.hiraganaReading
            }
        }
        return table
    }

    /// The fifteen hard readings (Japanese name, hiragana), in line order.
    static var hardReadings: [(jaName: String, reading: String)] {
        keys.filter { $0.risk == .high }.map { ($0.jaName, $0.hiraganaReading) }
    }

    /// Hiragana, with the long-vowel mark.
    static func isHiragana(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) || $0.value == 0x30FC }
    }

    /// Katakana to hiragana, for a name written in kana.
    static func hiragana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x30A1...0x30F6).contains(scalar.value) ? Unicode.Scalar(scalar.value - 0x60) ?? scalar : scalar
        }))
    }
}

// MARK: - Interchanges

/// A station complex where Wave 1 lines meet, or where one links to
/// something outside the wave.
struct NagoyaWave1Interchange: Hashable, Sendable {
    var id: String
    var jaName: String
    var zhName: String
    /// Station codes, in the contract's order.
    var members: [String]
    /// Members whose name is their own and must never be merged into the
    /// complex's name, with the reason.
    var distinctNames: [String: String]
    var externalLinks: [String]

    static let wave1: [NagoyaWave1Interchange] = [
        .init(
            id: "nagoya", jaName: "名古屋", zhName: "名古屋", members: ["CA68", "CF00", "H08", "AN01", "NH36", "E01"],
            distinctNames: [
                "NH36": "名鉄名古屋是名鐵自己的地下站，以通路和 JR 名古屋站轉乘；站名不併成「名古屋」",
                "E01": "近鉄名古屋是近鐵自己的地下頭端站，以通路和 JR 名古屋站轉乘；站名不併成「名古屋」",
            ],
            externalLinks: ["plateau:nagoya"]
        ),
        .init(id: "kanayama", jaName: "金山", zhName: "金山", members: ["NH34", "CA66", "CF01", "M01"], distinctNames: [:], externalLinks: []),
        .init(id: "sakae", jaName: "栄", zhName: "榮", members: ["H10", "M05"], distinctNames: [:], externalLinks: []),
        .init(id: "ozone", jaName: "大曽根", zhName: "大曾根", members: ["CF04", "M12"], distinctNames: [:], externalLinks: []),
        .init(id: "chikusa", jaName: "千種", zhName: "千種", members: ["CF03", "H12"], distinctNames: [:], externalLinks: []),
        .init(id: "motoyama", jaName: "本山", zhName: "本山", members: ["H16", "M17"], distinctNames: [:], externalLinks: []),
        .init(id: "chubu-airport", jaName: "中部国際空港", zhName: "中部國際機場", members: ["TA24"], distinctNames: [:], externalLinks: ["airport:NGO"]),
        .init(id: "gifu", jaName: "岐阜", zhName: "岐阜", members: ["CA74"], distinctNames: [:], externalLinks: ["名鉄岐阜（名鐵名古屋本線，Wave 1 範圍外）"]),
        .init(
            id: "toyohashi", jaName: "豊橋", zhName: "豐橋", members: ["CA42"], distinctNames: [:],
            externalLinks: ["plateau:toyohashi", "東海道新幹線、名鐵名古屋本線、豊橋鐵道（Wave 1 範圍外）"]
        ),
    ]
}

// MARK: - Track joins

/// Two Wave 1 lines whose tracks are joined so trains run from one onto
/// the other.
struct NagoyaWave1TrackJoin: Hashable, Sendable {
    var lineA: String
    var lineB: String
    var hub: String

    /// Wave 1 has none: every interchange is a walk between platforms
    /// (the Meijo-Meiko through running is left for later, decision 1405).
    static let planned: [NagoyaWave1TrackJoin] = []

    /// Pairs the game's gauge-only dispatch would let through though their
    /// power differs (decision 1472): the Kintetsu Nagoya Line, 1,500 V
    /// overhead, and the Higashiyama and Meijo Lines, 600 V third rail,
    /// all 1,435 mm. Their tracks must never be joined.
    static let forbidden: [(lineA: String, lineB: String)] = [
        ("kintetsu:E", "nagoyasubway:H"),
        ("kintetsu:E", "nagoyasubway:M"),
    ]
}

// MARK: - Airport

/// Chubu Centrair (NGO / RJGG), decision 1405 as decision 1436 amended it.
struct NagoyaWave1Airport: Hashable, Sendable {
    struct Runway: Hashable, Sendable {
        var designator: String
        var lengthM: Int
        var widthM: Int
    }

    struct Point: Hashable, Sendable {
        var lat: Double
        var lon: Double
    }

    var iata: String
    var icao: String
    var nameJA: String
    var nameZH: String
    var nameEN: String
    var referencePoint: Point
    /// The aerodrome's published elevation, for the island's ground.
    var elevationM: Double
    var elevationFt: Int
    /// Both runway ends, for the runway's surface.
    var runwayElevationM: Double
    var runwayElevationFt: Int
    /// The runways in use: one until the alternative runway opens.
    var runways: [Runway]
    /// The alternative runway approved on 2025-02-17: no designator yet.
    var plannedRunway: Runway
    var plannedRunwayOpeningBy: String
    var railStation: String
    var railLine: String
    var fastestRailToMeitetsuNagoyaMin: Int
    /// The rail station's two published points, about 54 m apart; neither
    /// is used until the map settles it.
    var railStationCandidates: [Point]
    var railStationDifferenceM: Int
    var railStationPositionPending: Bool

    static let chubuCentrair = NagoyaWave1Airport(
        iata: "NGO", icao: "RJGG", nameJA: "中部国際空港", nameZH: "中部國際機場", nameEN: "Chubu Centrair International Airport",
        referencePoint: .init(lat: 34.8584, lon: 136.8054),
        elevationM: 3.7, elevationFt: 12, runwayElevationM: 4.57, runwayElevationFt: 15,
        runways: [.init(designator: "18/36", lengthM: 3_500, widthM: 60)],
        plannedRunway: .init(designator: "", lengthM: 3_290, widthM: 45), plannedRunwayOpeningBy: "2028-03-31",
        railStation: "TA24", railLine: "meitetsu:TA", fastestRailToMeitetsuNagoyaMin: 28,
        railStationCandidates: [.init(lat: 34.8598889, lon: 136.8161389), .init(lat: 34.8595, lon: 136.8165)],
        railStationDifferenceM: 54, railStationPositionPending: true
    )
}

// MARK: - PLATEAU stations

/// One of the seven PLATEAU station models and how it is to be placed
/// (decision 1405 §PLATEAU).
struct NagoyaWave1PlateauStation: Hashable, Sendable {
    enum Level: String, Hashable, Sendable {
        case underground
        case ground
        case elevated
        case elevatedUpper
        case notBuilt
    }

    struct Tracks: Hashable, Sendable {
        var tracks: String
        var real: Level
        var model: Level
        var modelRailHeightM: Double?
        /// Where the model's level differs from the real one.
        var mismatch: String?

        init(_ tracks: String, real: Level, model: Level, railHeightM: Double?, mismatch: String? = nil) {
            self.tracks = tracks
            self.real = real
            self.model = model
            self.modelRailHeightM = railHeightM
            self.mismatch = mismatch
        }
    }

    /// One way the station's landmark may be laid; more than one means the
    /// map has to choose.
    struct LandmarkOption: Hashable, Sendable {
        var railHeightM: Double?
        var suppressesPlatforms: String
        var keepsBelowM: Double?
        var when: String?

        init(railHeightM: Double?, suppresses: String, keepsBelowM: Double?, when: String? = nil) {
            self.railHeightM = railHeightM
            self.suppressesPlatforms = suppresses
            self.keepsBelowM = keepsBelowM
            self.when = when
        }
    }

    var id: String
    var nameJA: String
    var nameZH: String
    var nameEN: String
    var region: RegionID
    var modelOrigin: NagoyaWave1Airport.Point
    /// From the model's origin to its bounding box's centre, in metres.
    var bboxCentreOffsetEastM: Double
    var bboxCentreOffsetNorthM: Double
    /// Where the station is registered: the bounding box's centre.
    var registration: NagoyaWave1Airport.Point
    var gsi: NagoyaWave1Airport.Point
    var bboxEastM: Double
    var bboxNorthM: Double
    var bboxHeightM: Double
    var nearTriangles: Int
    var farTriangles: Int
    var levels: [Tracks]
    var landmark: [LandmarkOption]
    var plateauDataset: String
    var plateauFiscalYear: Int

    static let wave1: [NagoyaWave1PlateauStation] = [
        .init(
            id: "nagoya", nameJA: "名古屋", nameZH: "名古屋", nameEN: "Nagoya", region: .jpNagoya,
            modelOrigin: .init(lat: 35.1707722, lon: 136.8816028),
            bboxCentreOffsetEastM: 20.69, bboxCentreOffsetNorthM: -9.65,
            registration: .init(lat: 35.1706855, lon: 136.8818302), gsi: .init(lat: 35.1709551, lon: 136.8812424),
            bboxEastM: 312.06, bboxNorthM: 448.36, bboxHeightM: 245.6,
            nearTriangles: 5362, farTriangles: 2362,
            levels: [
                .init("東海道新幹線 14–17 番（2 面 4 線）", real: .elevated, model: .elevated, railHeightM: 7.0),
                .init("JR 在來線 1–13 番（6 面 12 線）", real: .elevated, model: .ground, railHeightM: 0.0, mismatch: "實際是高架或低土堤，模型照 OSM layer 放在地面；遊戲日後把在來線畫成高架時要改抑制範圍並重做"),
                .init("あおなみ線（1 面 2 線）", real: .elevated, model: .notBuilt, railHeightM: nil),
                .init("名鐵名古屋（3 面 2 線）", real: .underground, model: .notBuilt, railHeightM: nil),
                .init("近鐵名古屋（4 面 5 線）", real: .underground, model: .notBuilt, railHeightM: nil),
                .init("東山線、櫻通線", real: .underground, model: .notBuilt, railHeightM: nil),
            ],
            landmark: [
                .init(railHeightM: 7.0, suppresses: "elevated", keepsBelowM: 1.2),
            ],
            plateauDataset: "plateau-23100-nagoya-shi-2022", plateauFiscalYear: 2022
        ),
        .init(
            id: "toyohashi", nameJA: "豊橋", nameZH: "豐橋", nameEN: "Toyohashi", region: .jpNagoya,
            modelOrigin: .init(lat: 34.7629, lon: 137.3819),
            bboxCentreOffsetEastM: -30.68, bboxCentreOffsetNorthM: -2.82,
            registration: .init(lat: 34.7628747, lon: 137.3815645), gsi: .init(lat: 34.7622247, lon: 137.381588),
            bboxEastM: 272.53, bboxNorthM: 377.07, bboxHeightM: 60.1,
            nearTriangles: 4808, farTriangles: 2012,
            levels: [
                .init("東海道新幹線（2 面 3 線）", real: .ground, model: .ground, railHeightM: 0.0),
                .init("JR 在來線＋名鐵（5 面 8 線）", real: .ground, model: .ground, railHeightM: 0.0),
            ],
            landmark: [
                .init(railHeightM: nil, suppresses: "all", keepsBelowM: nil),
            ],
            plateauDataset: "plateau-23201-toyohashi-shi-2024", plateauFiscalYear: 2024
        ),
        .init(
            id: "hamamatsu", nameJA: "浜松", nameZH: "濱松", nameEN: "Hamamatsu", region: .jpNagoya,
            modelOrigin: .init(lat: 34.704, lon: 137.7353),
            bboxCentreOffsetEastM: -10.88, bboxCentreOffsetNorthM: -19.59,
            registration: .init(lat: 34.703824, lon: 137.7351811), gsi: .init(lat: 34.7039888, lon: 137.7353088),
            bboxEastM: 398.79, bboxNorthM: 271.46, bboxHeightM: 46.6,
            nearTriangles: 5426, farTriangles: 2236,
            levels: [
                .init("東海道新幹線（相對式 2 面 2 線＋通過線 2）", real: .elevated, model: .elevated, railHeightM: 8.52),
                .init("JR 在來線（2 面 4 線）", real: .elevated, model: .elevated, railHeightM: 8.52),
            ],
            landmark: [
                .init(railHeightM: 8.52, suppresses: "elevated", keepsBelowM: nil),
            ],
            plateauDataset: "plateau-22130-hamamatsu-shi-2023", plateauFiscalYear: 2023
        ),
        .init(
            id: "tokyo", nameJA: "東京", nameZH: "東京", nameEN: "Tokyo", region: .jpTokyo,
            modelOrigin: .init(lat: 35.6813, lon: 139.7662),
            bboxCentreOffsetEastM: 88.95, bboxCentreOffsetNorthM: -15.35,
            registration: .init(lat: 35.6811621, lon: 139.7671837), gsi: .init(lat: 35.6812588, lon: 139.7662166),
            bboxEastM: 332.42, bboxNorthM: 476.3, bboxHeightM: 38.6,
            nearTriangles: 6260, farTriangles: 2224,
            levels: [
                .init("東海道・東北新幹線 14–23 番", real: .elevated, model: .elevated, railHeightM: 8.52),
                .init("JR 在來線 3–10 番", real: .elevated, model: .elevated, railHeightM: 8.52),
                .init("中央線 1、2 番（上層）", real: .elevatedUpper, model: .elevatedUpper, railHeightM: 15.52),
                .init("総武・横須賀線、京葉線", real: .underground, model: .notBuilt, railHeightM: nil),
                .init("丸ノ内線", real: .underground, model: .notBuilt, railHeightM: nil),
            ],
            landmark: [
                .init(railHeightM: 8.52, suppresses: "elevated", keepsBelowM: nil),
            ],
            plateauDataset: "plateau-13101-chiyoda-ku-2025", plateauFiscalYear: 2025
        ),
        .init(
            id: "shinagawa", nameJA: "品川", nameZH: "品川", nameEN: "Shinagawa", region: .jpTokyo,
            modelOrigin: .init(lat: 35.6286, lon: 139.7392),
            bboxCentreOffsetEastM: 19.28, bboxCentreOffsetNorthM: 62.04,
            registration: .init(lat: 35.6291573, lon: 139.7394131), gsi: .init(lat: 35.6286021, lon: 139.7392268),
            bboxEastM: 308.96, bboxNorthM: 524.98, bboxHeightM: 106.3,
            nearTriangles: 5508, farTriangles: 2244,
            levels: [
                .init("東海道新幹線 21–24 番（地面，被站舍覆蓋）", real: .ground, model: .ground, railHeightM: 0.5),
                .init("JR 東日本", real: .ground, model: .ground, railHeightM: nil),
                .init("京急（2 面 3 線）", real: .elevated, model: .elevated, railHeightM: 7.0),
            ],
            landmark: [
                .init(railHeightM: 7.0, suppresses: "all", keepsBelowM: 1.7, when: "東京圖把京急畫成高架"),
                .init(railHeightM: 0.5, suppresses: "all", keepsBelowM: nil, when: "東京圖只把京急畫在地面或不畫"),
            ],
            plateauDataset: "plateau-13103-minato-ku-2025", plateauFiscalYear: 2025
        ),
        .init(
            id: "shin-yokohama", nameJA: "新横浜", nameZH: "新橫濱", nameEN: "Shin-Yokohama", region: .jpTokyo,
            modelOrigin: .init(lat: 35.507271742, lon: 139.617722082),
            bboxCentreOffsetEastM: -10.69, bboxCentreOffsetNorthM: 11.17,
            registration: .init(lat: 35.5073721, lon: 139.6176041), gsi: .init(lat: 35.5067229, lon: 139.617416),
            bboxEastM: 309.36, bboxNorthM: 304.55, bboxHeightM: 81.4,
            nearTriangles: 4356, farTriangles: 1608,
            levels: [
                .init("東海道新幹線（2 面 4 線）", real: .elevated, model: .elevated, railHeightM: 8.5),
                .init("JR 横浜線（1 面 2 線）", real: .ground, model: .ground, railHeightM: nil),
                .init("市營地下鐵藍線、相鉄・東急新横浜線", real: .underground, model: .notBuilt, railHeightM: nil),
            ],
            landmark: [
                .init(railHeightM: 8.5, suppresses: "elevated", keepsBelowM: 1.2),
            ],
            plateauDataset: "plateau-14100-yokohama-shi-2024", plateauFiscalYear: 2024
        ),
        .init(
            id: "kanazawa", nameJA: "金沢", nameZH: "金澤", nameEN: "Kanazawa", region: .jpHokuriku,
            modelOrigin: .init(lat: 36.5781, lon: 136.6486),
            bboxCentreOffsetEastM: -30.21, bboxCentreOffsetNorthM: -13.75,
            registration: .init(lat: 36.5779765, lon: 136.6482621), gsi: .init(lat: 36.5780767, lon: 136.6485907),
            bboxEastM: 284.64, bboxNorthM: 318.16, bboxHeightM: 34.4,
            nearTriangles: 5860, farTriangles: 2312,
            levels: [
                .init("北陸新幹線（2 面 4 線）", real: .elevated, model: .elevated, railHeightM: 8.52),
                .init("IR いしかわ鉄道・七尾線（3 面 7 線）", real: .elevated, model: .elevated, railHeightM: 8.52),
                .init("北陸鉄道浅野川線", real: .underground, model: .notBuilt, railHeightM: nil),
            ],
            landmark: [
                .init(railHeightM: 8.52, suppresses: "elevated", keepsBelowM: nil),
            ],
            plateauDataset: "plateau-17201-kanazawa-shi-2024", plateauFiscalYear: 2024
        ),
    ]
}

// MARK: - Pending

/// Something the contract leaves open on purpose, to be settled when the
/// map opens or the model is brought in (decision 1472's `--pending`).
struct NagoyaWave1PendingItem: Hashable, Sendable {
    var scope: String
    var field: String

    init(_ scope: String, _ field: String) {
        self.scope = scope
        self.field = field
    }

    static let wave1: [NagoyaWave1PendingItem] = [
        .init("stations", "lat/lon"),
        .init("plateau:nagoya", "map"),
        .init("plateau:nagoya", "groundElevationM"),
        // The conventional lines are raised in reality and on the ground in
        // the model.
        .init("plateau:nagoya", "levels[JR 在來線 1–13 番（6 面 12 線）]"),
        .init("plateau:toyohashi", "map"),
        .init("plateau:toyohashi", "groundElevationM"),
        .init("plateau:hamamatsu", "map"),
        .init("plateau:hamamatsu", "groundElevationM"),
        .init("plateau:tokyo", "map"),
        .init("plateau:tokyo", "groundElevationM"),
        .init("plateau:tokyo", "plateau.provider"),
        .init("plateau:shinagawa", "map"),
        .init("plateau:shinagawa", "groundElevationM"),
        .init("plateau:shinagawa", "levels[JR 東日本].modelRailHeightM"),
        .init("plateau:shinagawa", "plateau.provider"),
        // Two landmark heights, by how the Tokyo map draws the Keikyu.
        .init("plateau:shinagawa", "stationLandmark"),
        .init("plateau:shin-yokohama", "map"),
        .init("plateau:shin-yokohama", "groundElevationM"),
        .init("plateau:shin-yokohama", "levels[JR 横浜線（1 面 2 線）].modelRailHeightM"),
        .init("plateau:kanazawa", "map"),
        .init("plateau:kanazawa", "groundElevationM"),
        .init("airport:NGO", "railStationPosition"),
        .init("airport:NGO", "runways[18/36].thresholds"),
        .init("airport:NGO", "plannedRunway.designator"),
        .init("airport:NGO", "elevationM/runwayElevationM"),
        .init("game", "TrackGauge.ofRealLine"),
        .init("game", "electrification"),
    ]
}

// MARK: - Checker

/// What the checker finds wrong.
enum NagoyaWave1WiringProblem: Hashable, Sendable {
    case duplicateCode(String)
    case emptyField(String)
    case notHiragana(String)
    case riskMismatch(String)
    case kanaMismatch(String)
    case countMismatch(String)
    case topologyBroken(String)
    case hubMismatch(String)
    /// A station kept apart at its interchange shares a voice key or name.
    case merged(String, String)
    case readingConflict(String)
    case announcerConflict(String)
    case unknownLine(String)
    case tractionMismatch(String, String)
    case forbiddenJoin(String, String)
    case blindSpotUnlisted(String, String)
    case gameGaugeMismatch(String)
    case outsideRegion(String)
    case registrationOff(String)
    case boundingBox(String)
    case triangles(String)
    case landmark(String)
    case airport(String)
    case renameMissing(String)
}

struct NagoyaWave1WiringChecker: Sendable {
    var lines: [NagoyaWave1Line] = NagoyaWave1WiringSpec.lines
    var interchanges: [NagoyaWave1Interchange] = NagoyaWave1Interchange.wave1
    var joins: [NagoyaWave1TrackJoin] = NagoyaWave1TrackJoin.planned
    var plateau: [NagoyaWave1PlateauStation] = NagoyaWave1PlateauStation.wave1
    var airport: NagoyaWave1Airport = .chubuCentrair
    /// Whether to hold the voice keys against ``CabAnnouncerPronunciation``.
    var checksAnnouncer = true

    /// The contract's region boxes (south, north, west, east).
    static let regionBoxes: [RegionID: (south: Double, north: Double, west: Double, east: Double)] = [
        .jpNagoya: (34.5, 35.7, 136.4, 137.9),
        .jpTokyo: (35.3, 35.9, 139.3, 140.1),
        .jpHokuriku: (35.6, 37.0, 135.9, 137.4),
    ]
    static let offsetToleranceM = 0.5
    static let gsiToleranceM = 150.0
    /// `glb_to_swift` keeps whole centimetres in an Int16.
    static let int16CentimetreRangeM = 327.67
    /// Decision 1198: near-landmark triangles per 8.192 km cell.
    static let cellM = 8_192.0
    static let cellTriangles = 120_000
    /// Map3DRealTrains' viaduct height: a rail higher than this is raised.
    static let viaductM = 4.0
    /// A rail this close to the ground is laid on it.
    static let groundMaxM = 1.5
    static let earthM = 6_371_008.8

    static func inside(_ point: NagoyaWave1Airport.Point, _ region: RegionID) -> Bool {
        guard let box = regionBoxes[region] else { return false }
        return (box.south...box.north).contains(point.lat) && (box.west...box.east).contains(point.lon)
    }

    static func distanceM(_ a: NagoyaWave1Airport.Point, _ b: NagoyaWave1Airport.Point) -> Double {
        let radians = Double.pi / 180
        let dLat = (b.lat - a.lat) * radians
        let dLon = (b.lon - a.lon) * radians
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * radians) * cos(b.lat * radians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthM * asin(min(1, sqrt(h)))
    }

    static func moved(_ point: NagoyaWave1Airport.Point, east: Double, north: Double) -> NagoyaWave1Airport.Point {
        let degrees = 180 / Double.pi
        return .init(
            lat: point.lat + north / earthM * degrees,
            lon: point.lon + east / (earthM * cos(point.lat / degrees)) * degrees
        )
    }

    private func line(_ id: String) -> NagoyaWave1Line? { lines.first { $0.id == id } }

    func problems() -> [NagoyaWave1WiringProblem] {
        var found: [NagoyaWave1WiringProblem] = []
        let rows = lines.flatMap { line in line.stations.map { (line: line, station: $0) } }

        // Rows: unique codes, no blank field, hiragana readings, risk as
        // decision 1472 gives it, a kana name read as written.
        var codes: Set<String> = []
        for (line, station) in rows {
            let reference = line.row(station)
            if !codes.insert(station.code).inserted { found.append(.duplicateCode(reference)) }
            let fields = [station.code, station.zhName, station.jaName, station.enName, station.hiraganaReading]
            if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(reference)) }
            if !NagoyaWave1Voice.isHiragana(station.hiraganaReading) { found.append(.notHiragana(reference)) }
            if station.ttsRisk != station.derivedRisk { found.append(.riskMismatch(reference)) }
            let kana = station.jaName.unicodeScalars.allSatisfy { (0x3041...0x30FC).contains($0.value) }
            if kana, NagoyaWave1Voice.hiragana(station.jaName) != station.hiraganaReading { found.append(.kanaMismatch(reference)) }
        }
        if rows.count != NagoyaWave1WiringSpec.expectedRows { found.append(.countMismatch("rows \(rows.count)")) }

        // Topology: termini are the end rows; the loop closes in order.
        for line in lines {
            switch line.topology {
            case .linear(let termini):
                if termini != [line.stations.first?.code, line.stations.last?.code].compactMap({ $0 }) {
                    found.append(.topologyBroken(line.id))
                }
            case .loop(let total, let closingVia, let closesAt):
                let order = line.loopOrder
                let numbers = order.map { code in Int(String(code.drop { character in !character.isNumber })) ?? -1 }
                let core = Array(numbers.dropLast())
                if order.first != closesAt || order.last != closesAt || core != core.sorted() || Set(core).count != core.count
                    || core.first != 1 || core.last != total || closingVia.isEmpty {
                    found.append(.topologyBroken(line.id))
                }
                if line.stations.filter({ $0.hub != nil }).count < 2 { found.append(.topologyBroken(line.id)) }
            }
        }

        // Interchanges: members and rows agree; the kept-apart stay apart.
        let byCode = Dictionary(rows.map { ($0.station.code, $0) }, uniquingKeysWith: { first, _ in first })
        for hub in interchanges {
            let named = rows.filter { $0.station.hub == hub.id }.map(\.station.code)
            if Set(named) != Set(hub.members) || named.count != hub.members.count { found.append(.hubMismatch(hub.id)) }
            for code in hub.distinctNames.keys.sorted() {
                guard let row = byCode[code], hub.members.contains(code) else {
                    found.append(.hubMismatch("\(hub.id)|\(code)"))
                    continue
                }
                if [row.station.jaName, row.station.zhName].contains(where: { $0 == hub.jaName || $0 == hub.zhName }) {
                    found.append(.merged(code, hub.id))
                }
            }
            let lineCount = Set(hub.members.compactMap { byCode[$0]?.line.id }).count
            if lineCount < 2 && hub.externalLinks.isEmpty { found.append(.hubMismatch(hub.id)) }
        }
        for (line, station) in rows where station.hub != nil && !interchanges.contains(where: { $0.id == station.hub }) {
            found.append(.hubMismatch(line.row(station)))
        }

        // Voice: every row in one key; no name across two keys; the kept
        // apart in keys of their own; one reading per name.
        let keys = NagoyaWave1Voice.collect(from: lines)
        if keys.count != NagoyaWave1WiringSpec.expectedVoiceKeys { found.append(.countMismatch("voice keys \(keys.count)")) }
        for risk in NagoyaWave1TTSRisk.allCases where keys.filter({ $0.risk == risk }).count != NagoyaWave1WiringSpec.expectedRiskCounts[risk] {
            found.append(.countMismatch("risk \(risk.rawValue)"))
        }
        let fields: [KeyPath<NagoyaWave1VoiceKey, String>] = [\.zhKey, \.enName]
        for field in fields {
            var seen: Set<String> = []
            for key in keys where !seen.insert(key[keyPath: field]).inserted { found.append(.merged(key[keyPath: field], key.jaName)) }
        }
        for hub in interchanges {
            for code in hub.distinctNames.keys.sorted() {
                if let key = keys.first(where: { $0.codes.contains(code) }), key.codes.count > 1 {
                    found.append(.merged(code, key.jaName))
                }
            }
        }
        var readings: [String: String] = [:]
        for (line, station) in rows {
            for name in [station.zhName, station.jaName] {
                if let earlier = readings[name], earlier != station.hiraganaReading { found.append(.readingConflict(line.row(station))) }
                readings[name] = station.hiraganaReading
            }
        }
        if checksAnnouncer {
            for (name, reading) in NagoyaWave1Voice.japanese {
                let spoken = CabAnnouncerPronunciation.spoken(name, for: .japanese)
                if spoken != name && spoken != reading { found.append(.announcerConflict(name)) }
            }
        }

        // Traction: no join between lines that cannot share trains; every
        // same-gauge, different-power pair listed as forbidden; the game's
        // gauge, where it knows the system, the class's.
        for join in joins {
            guard let a = line(join.lineA), let b = line(join.lineB) else {
                found.append(.unknownLine("\(join.lineA)|\(join.lineB)"))
                continue
            }
            if !a.traction.mismatches(with: b.traction).isEmpty { found.append(.tractionMismatch(a.id, b.id)) }
            if NagoyaWave1TrackJoin.forbidden.contains(where: { Set([$0.lineA, $0.lineB]) == Set([a.id, b.id]) }) {
                found.append(.forbiddenJoin(a.id, b.id))
            }
        }
        for (index, a) in lines.enumerated() {
            for b in lines[(index + 1)...] where a.traction.gaugeMm == b.traction.gaugeMm && a.traction != b.traction {
                if !NagoyaWave1TrackJoin.forbidden.contains(where: { $0.lineA == a.id && $0.lineB == b.id }) {
                    found.append(.blindSpotUnlisted(a.id, b.id))
                }
            }
        }
        for line in lines {
            if let gauge = TrackGauge.ofRealLine(line.id), gauge != line.traction.trackGauge { found.append(.gameGaugeMismatch(line.id)) }
        }

        // Airport.
        if !Self.inside(airport.referencePoint, .jpNagoya) { found.append(.outsideRegion("airport:\(airport.iata)")) }
        if airport.runwayElevationM < airport.elevationM { found.append(.airport("runway below aerodrome")) }
        if airport.runways.count != 1 { found.append(.airport("runways")) }
        if !airport.plannedRunway.designator.isEmpty { found.append(.airport("plannedRunway.designator")) }
        if byCode[airport.railStation]?.line.id != airport.railLine || byCode[airport.railStation]?.station.hub != "chubu-airport" {
            found.append(.airport("railStation"))
        }
        for candidate in airport.railStationCandidates where !Self.inside(candidate, .jpNagoya) {
            found.append(.outsideRegion("airport:\(airport.railStation)"))
        }
        if !(interchanges.first { $0.id == "chubu-airport" }?.externalLinks.contains("airport:\(airport.iata)") ?? false) {
            found.append(.airport("interchange"))
        }

        // PLATEAU stations: in their region, registered at the box centre
        // and near the GSI point, half a box in Int16 centimetres, raised
        // platforms with a rail height, triangles within a cell's budget.
        var cells: [String: Int] = [:]
        for station in plateau {
            for (name, point) in [("modelOrigin", station.modelOrigin), ("registration", station.registration), ("gsi", station.gsi)]
            where !Self.inside(point, station.region) {
                found.append(.outsideRegion("\(station.id).\(name)"))
            }
            let centre = Self.moved(station.modelOrigin, east: station.bboxCentreOffsetEastM, north: station.bboxCentreOffsetNorthM)
            if Self.distanceM(centre, station.registration) > Self.offsetToleranceM
                || Self.distanceM(station.registration, station.gsi) > Self.gsiToleranceM {
                found.append(.registrationOff(station.id))
            }
            if min(station.bboxEastM, station.bboxNorthM, station.bboxHeightM) <= 0
                || max(station.bboxEastM, station.bboxNorthM) / 2 > Self.int16CentimetreRangeM {
                found.append(.boundingBox(station.id))
            }
            if !(station.nearTriangles > station.farTriangles && station.farTriangles > 0) { found.append(.triangles(station.id)) }
            let raised = station.levels.contains { $0.model == .elevated || $0.model == .elevatedUpper }
            if station.landmark.isEmpty { found.append(.landmark(station.id)) }
            if raised && station.landmark.contains(where: { $0.railHeightM == nil }) { found.append(.landmark(station.id)) }
            for level in station.levels {
                guard let height = level.modelRailHeightM else { continue }
                let raisedLevel = level.model == .elevated || level.model == .elevatedUpper
                if raisedLevel ? height <= Self.viaductM : (level.model == .ground && height > Self.groundMaxM) {
                    found.append(.landmark("\(station.id)|\(level.tracks)"))
                }
            }
            if station.landmark.count > 1, station.landmark.contains(where: { $0.when == nil }) { found.append(.landmark(station.id)) }
            let x = Int((station.registration.lon * 111_320 * cos(station.registration.lat * .pi / 180) / Self.cellM).rounded(.down))
            let y = Int((station.registration.lat * 110_540 / Self.cellM).rounded(.down))
            cells["\(x),\(y)", default: 0] += station.nearTriangles
        }
        for (cell, triangles) in cells where triangles > Self.cellTriangles { found.append(.triangles(cell)) }

        // Renames are written in the station's note.
        for rename in NagoyaWave1WiringSpec.renames {
            guard let note = byCode[rename.code]?.station.note, note.contains(rename.former), note.contains(rename.since) else {
                found.append(.renameMissing(rename.code))
                continue
            }
        }

        var unique: [NagoyaWave1WiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }
}
