// Decision 1381 (KANSAI-WAVE3B-WIRING-SPEC): the Swift side of the second
// Kansai wiring batch: the Osaka Metro Chuo (C), Yotsubashi (Y), Sakaisuji
// (K) and Sennichimae (S) Lines, with the Kintetsu Namba and Nara Line and
// the two Hanshin lines they meet at Namba, Tsuruhashi, Kujo and Umeda.
//
// Where each line's rows come from (``KansaiWave3BLineSource``):
//
// - the Chuo Line is the `3B` block of decision 1369's contract
//   (`tools/kansai-map/kansai_wave3_spec.json`) and the Yotsubashi Line its
//   `3C` block, row for row;
// - the Kintetsu and Hanshin lines are on sale already (decision 1333):
//   their rows are those of `tools/kansai-map/kansai_lines.json`, and what a
//   Japanese voice is given is what ``CabAnnouncerPronunciation`` says today;
// - the Sakaisuji and Sennichimae Lines are in neither yet: their rows are
//   written here from the operator's station numbering, and their readings
//   and risks wait for the contract to take them.
//
// With them: the stations that are one station (``KansaiWave3BJoin``), the
// level declarations the purchase will need (``KansaiWave3BTrackLevels``),
// the Sakaisuji Line's running through onto Hankyu's track
// (``SakaisujiHankyuThroughContract``), the stations of Namba
// (``NambaComplexInterchangeSpec``), the stations that must stay apart
// (``KansaiWave3BStationBoundaryChecker``) and the Japanese readings
// (``KansaiWave3BPronunciationOverrides``).
//
// Data and checks only: nothing here lays track, sells a line, changes a
// map pack, a save or ``RealTrackLevel/declared``. The wiring that does
// reads these tables, and `KansaiWave3BWiringTests` holds them to the
// repository's JSON row by row.

/// How likely a station name is to be misread by a Japanese voice.
enum KansaiWave3BTTSRisk: String, Hashable, Sendable, CaseIterable {
    case low = "低"
    case medium = "中"
    case high = "高"
}

/// Whom a station row belongs to (decision 1369 §1): a station this batch
/// builds, one the map already has, or one another row builds.
enum KansaiWave3BStationStatus: String, Hashable, Sendable, CaseIterable {
    case new
    case existing
    case shared
}

/// Where a line or a station stands today.
enum KansaiWave3BStanding: Hashable, Sendable {
    /// On a line the map sells.
    case onSale
    /// On a line of this batch.
    case thisBatch
    /// On a line another wave of decision 1369's contract plans.
    case otherWave
    /// On a railway the map does not have.
    case notOnMap
}

/// The parts of the keys these tables are written in: a line `system:id`,
/// a station body `operator|name`, a row `system:id|code` and a level key
/// `system:id|name`.
enum KansaiWave3BKey {
    /// What stands before the first `separator` of `key`; `key` where it
    /// has none.
    static func head(_ key: String, before separator: Character) -> String {
        guard let index = key.firstIndex(of: separator) else { return key }
        return String(key[..<index])
    }

    /// What stands after the first `separator` of `key`; `key` where it
    /// has none.
    static func tail(_ key: String, after separator: Character) -> String {
        guard let index = key.firstIndex(of: separator) else { return key }
        return String(key[key.index(after: index)...])
    }

    /// The railway system of a line, a row or a level key.
    static func system(of key: String) -> String { head(head(key, before: "|"), before: ":") }

    /// The line of a row or a level key.
    static func line(of key: String) -> String { head(key, before: "|") }

    /// The operator of a station body.
    static func bodyOperator(of key: String) -> String { head(key, before: "|") }

    /// The station name of a station body or a level key, the code of a row.
    static func name(of key: String) -> String { tail(key, after: "|") }
}

/// What a line's trains run on: the gauge and how they take their power.
struct KansaiWave3BTraction: Hashable, Sendable {
    enum Collection: String, Hashable, Sendable {
        case overheadWire = "overhead"
        case thirdRail = "third rail"
    }

    var gaugeMillimetres: Int
    /// Direct current, in volts.
    var volts: Int
    var collection: Collection

    /// As `tools/kansai-map/kansai_lines.json` writes it:
    /// `DC 1500 V overhead`.
    var electrification: String { "DC \(volts) V \(collection.rawValue)" }

    /// Standard gauge under a 1,500 V wire: Hankyu, Hanshin, Kintetsu, and
    /// of Osaka Metro's lines here only the Sakaisuji Line, built to run
    /// onto Hankyu's.
    static let overhead1500 = KansaiWave3BTraction(gaugeMillimetres: 1435, volts: 1500, collection: .overheadWire)
    /// Standard gauge beside a 750 V third rail: Osaka Metro's other lines.
    static let thirdRail750 = KansaiWave3BTraction(gaugeMillimetres: 1435, volts: 750, collection: .thirdRail)

    /// Each line of the batch and each line they meet.
    static let byLine: [String: KansaiWave3BTraction] = [
        "osakametro:M": .thirdRail750,
        "osakametro:T": .thirdRail750,
        "osakametro:C": .thirdRail750,
        "osakametro:Y": .thirdRail750,
        "osakametro:S": .thirdRail750,
        "osakametro:K": .overhead1500,
        "hankyu:HK": .overhead1500,
        "hanshin:HS": .overhead1500,
        "hanshin:HSN": .overhead1500,
        "kintetsu:A": .overhead1500,
    ]
}

/// Where a line's rows are read from.
enum KansaiWave3BLineSource: Hashable, Sendable {
    /// Decision 1369's contract, in its block `block`.
    case contract(block: String)
    /// The line is on sale: `tools/kansai-map/kansai_lines.json`.
    case onSale
    /// Neither has it yet: written here.
    case writtenHere
}

/// One station of a line.
struct KansaiWave3BStation: Hashable, Sendable {
    /// The operator's station number.
    var code: String
    /// The Traditional Chinese name, also the station's voice key.
    var zhKey: String
    var jaName: String
    var enName: String
    /// The reading in hiragana (the long-vowel mark allowed).
    var hiraganaReading: String
    var ttsRisk: KansaiWave3BTTSRisk
    /// The station body, `<operator>|<zhKey>`: rows with one key are one
    /// station.
    var canonicalStationKey: String
    var status: KansaiWave3BStationStatus
    /// What a Japanese voice is given where it is neither the name nor the
    /// reading as written: Cosmosquare's reading though its risk is low,
    /// and Naruo's with the pause the announcer already speaks.
    var spokenJa: String?

    init(
        _ code: String, _ zhKey: String, _ jaName: String, _ enName: String, _ hiraganaReading: String,
        _ ttsRisk: KansaiWave3BTTSRisk, _ canonicalStationKey: String, _ status: KansaiWave3BStationStatus,
        spoken: String? = nil
    ) {
        self.code = code
        self.zhKey = zhKey
        self.jaName = jaName
        self.enName = enName
        self.hiraganaReading = hiraganaReading
        self.ttsRisk = ttsRisk
        self.canonicalStationKey = canonicalStationKey
        self.status = status
        self.spokenJa = spoken
    }

    /// What a Japanese voice is given: the reading where the name is at
    /// risk, the name itself otherwise (the contract's `writtenText_ja`).
    var writtenTextJa: String { spokenJa ?? (ttsRisk == .low ? jaName : hiraganaReading) }
}

/// A line of the batch, its stations in order.
struct KansaiWave3BLine: Hashable, Sendable {
    var id: String
    var zhName: String
    var source: KansaiWave3BLineSource
    var traction: KansaiWave3BTraction
    var stations: [KansaiWave3BStation]

    /// Its railway system: `osakametro` of `osakametro:C`.
    var system: String { KansaiWave3BKey.system(of: id) }

    /// `<line>|<code>`, a row's reference.
    func row(_ station: KansaiWave3BStation) -> String { "\(id)|\(station.code)" }

    /// `<line>|<zhKey>`, the key of ``RealTrackLevel/declared``.
    func levelKey(_ station: KansaiWave3BStation) -> String { "\(id)|\(station.zhKey)" }
}

enum KansaiWave3BWiringSpec {
    /// The contract's `3B` block.
    static let chuo = KansaiWave3BLine(
        id: "osakametro:C", zhName: "中央線", source: .contract(block: "3B"), traction: .thirdRail750, stations: [
            .init("C09", "夢洲", "夢洲", "Yumeshima", "ゆめしま", .high, "osakametro|夢洲", .new),
            .init("C10", "宇宙廣場", "コスモスクエア", "Cosmosquare", "こすもすくえあ", .low, "osakametro|宇宙廣場", .new, spoken: "こすもすくえあ"),
            .init("C11", "大阪港", "大阪港", "Osakako", "おおさかこう", .high, "osakametro|大阪港", .new),
            .init("C12", "朝潮橋", "朝潮橋", "Asashiobashi", "あさしおばし", .medium, "osakametro|朝潮橋", .new),
            .init("C13", "弁天町", "弁天町", "Bentencho", "べんてんちょう", .medium, "osakametro|弁天町", .new),
            .init("C14", "九條", "九条", "Kujo", "くじょう", .medium, "osakametro|九條", .new),
            .init("C15", "阿波座", "阿波座", "Awaza", "あわざ", .high, "osakametro|阿波座", .new),
            .init("C16", "本町", "本町", "Hommachi", "ほんまち", .high, "osakametro|本町", .existing),
            .init("C17", "堺筋本町", "堺筋本町", "Sakaisuji-Hommachi", "さかいすじほんまち", .high, "osakametro|堺筋本町", .new),
            .init("C18", "谷町四丁目", "谷町四丁目", "Tanimachi 4-chome", "たにまちよんちょうめ", .high, "osakametro|谷町四丁目", .new),
            .init("C19", "森之宮", "森ノ宮", "Morinomiya", "もりのみや", .low, "osakametro|森之宮", .new),
            .init("C20", "綠橋", "緑橋", "Midoribashi", "みどりばし", .medium, "osakametro|綠橋", .new),
            .init("C21", "深江橋", "深江橋", "Fukaebashi", "ふかえばし", .medium, "osakametro|深江橋", .new),
            .init("C22", "高井田", "高井田", "Takaida", "たかいだ", .medium, "osakametro|高井田", .new),
            .init("C23", "長田", "長田", "Nagata", "ながた", .high, "osakametro|長田", .new),
        ]
    )

    /// The contract's `3C` block.
    static let yotsubashi = KansaiWave3BLine(
        id: "osakametro:Y", zhName: "四橋線", source: .contract(block: "3C"), traction: .thirdRail750, stations: [
            .init("Y11", "西梅田", "西梅田", "Nishi-Umeda", "にしうめだ", .medium, "osakametro|西梅田", .new),
            .init("Y12", "肥後橋", "肥後橋", "Higobashi", "ひごばし", .high, "osakametro|肥後橋", .new),
            .init("Y13", "本町", "本町", "Hommachi", "ほんまち", .high, "osakametro|本町", .existing),
            .init("Y14", "四橋", "四ツ橋", "Yotsubashi", "よつばし", .high, "osakametro|四橋", .new),
            .init("Y15", "難波", "なんば", "Namba", "なんば", .low, "osakametro|難波", .existing),
            .init("Y16", "大國町", "大国町", "Daikokucho", "だいこくちょう", .low, "osakametro|大國町", .existing),
            .init("Y17", "花園町", "花園町", "Hanazonocho", "はなぞのちょう", .high, "osakametro|花園町", .new),
            .init("Y18", "岸里", "岸里", "Kishinosato", "きしのさと", .high, "osakametro|岸里", .new),
            .init("Y19", "玉出", "玉出", "Tamade", "たまで", .high, "osakametro|玉出", .new),
            .init("Y20", "北加賀屋", "北加賀屋", "Kitakagaya", "きたかがや", .medium, "osakametro|北加賀屋", .new),
            .init("Y21", "住之江公園", "住之江公園", "Suminoekoen", "すみのえこうえん", .medium, "osakametro|住之江公園", .new),
        ]
    )

    /// Written here. Tenjimbashisuji 6-chome, Minami-morimachi,
    /// Sakaisuji-Hommachi and Dobutsuen-mae bear the names and readings
    /// the contract gives them on the lines it has.
    static let sakaisuji = KansaiWave3BLine(
        id: "osakametro:K", zhName: "堺筋線", source: .writtenHere, traction: .overhead1500, stations: [
            .init("K11", "天神橋筋六丁目", "天神橋筋六丁目", "Tenjimbashisuji 6-chome", "てんじんばしすじろくちょうめ", .high, "osakametro|天神橋筋六丁目", .shared),
            .init("K12", "扇町", "扇町", "Ogimachi", "おうぎまち", .medium, "osakametro|扇町", .new),
            .init("K13", "南森町", "南森町", "Minami-morimachi", "みなみもりまち", .medium, "osakametro|南森町", .shared),
            .init("K14", "北濱", "北浜", "Kitahama", "きたはま", .medium, "osakametro|北濱", .new),
            .init("K15", "堺筋本町", "堺筋本町", "Sakaisuji-Hommachi", "さかいすじほんまち", .high, "osakametro|堺筋本町", .shared),
            .init("K16", "長堀橋", "長堀橋", "Nagahoribashi", "ながほりばし", .medium, "osakametro|長堀橋", .new),
            .init("K17", "日本橋", "日本橋", "Nippombashi", "にっぽんばし", .high, "osakametro|日本橋", .new),
            .init("K18", "惠美須町", "恵美須町", "Ebisucho", "えびすちょう", .high, "osakametro|惠美須町", .new),
            .init("K19", "動物園前", "動物園前", "Dobutsuen-mae", "どうぶつえんまえ", .low, "osakametro|動物園前", .existing),
            .init("K20", "天下茶屋", "天下茶屋", "Tengachaya", "てんがちゃや", .high, "osakametro|天下茶屋", .new),
        ]
    )

    /// Written here. Awaza, Namba and Tanimachi 9-chome bear the names and
    /// readings the contract gives them on the lines it has.
    static let sennichimae = KansaiWave3BLine(
        id: "osakametro:S", zhName: "千日前線", source: .writtenHere, traction: .thirdRail750, stations: [
            .init("S11", "野田阪神", "野田阪神", "Nodahanshin", "のだはんしん", .medium, "osakametro|野田阪神", .new),
            .init("S12", "玉川", "玉川", "Tamagawa", "たまがわ", .medium, "osakametro|玉川", .new),
            .init("S13", "阿波座", "阿波座", "Awaza", "あわざ", .high, "osakametro|阿波座", .shared),
            .init("S14", "西長堀", "西長堀", "Nishi-Nagahori", "にしながほり", .medium, "osakametro|西長堀", .new),
            .init("S15", "櫻川", "桜川", "Sakuragawa", "さくらがわ", .low, "osakametro|櫻川", .new),
            .init("S16", "難波", "なんば", "Namba", "なんば", .low, "osakametro|難波", .existing),
            .init("S17", "日本橋", "日本橋", "Nippombashi", "にっぽんばし", .high, "osakametro|日本橋", .shared),
            .init("S18", "谷町九丁目", "谷町九丁目", "Tanimachi 9-chome", "たにまちきゅうちょうめ", .medium, "osakametro|谷町九丁目", .shared),
            .init("S19", "鶴橋", "鶴橋", "Tsuruhashi", "つるはし", .medium, "osakametro|鶴橋", .new),
            .init("S20", "今里", "今里", "Imazato", "いまざと", .medium, "osakametro|今里", .new),
            .init("S21", "新深江", "新深江", "Shin-Fukae", "しんふかえ", .medium, "osakametro|新深江", .new),
            .init("S22", "小路", "小路", "Shoji", "しょうじ", .high, "osakametro|小路", .new),
            .init("S23", "北巽", "北巽", "Kita-Tatsumi", "きたたつみ", .high, "osakametro|北巽", .new),
            .init("S24", "南巽", "南巽", "Minami-Tatsumi", "みなみたつみ", .high, "osakametro|南巽", .new),
        ]
    )

    /// On sale (decision 1333), `kintetsu:A` in the game: Osaka-Namba to
    /// Kintetsu-Nara, through the Ikoma Tunnel between Ishikiri and Ikoma.
    static let kintetsuNambaNara = KansaiWave3BLine(
        id: "kintetsu:A", zhName: "近鐵難波・奈良線", source: .onSale, traction: .overhead1500, stations: [
            .init("A01", "大阪難波", "大阪難波", "Osaka-Namba", "おおさかなんば", .low, "kintetsu|大阪難波", .existing),
            .init("A02", "近鐵日本橋", "近鉄日本橋", "Kintetsu-Nippombashi", "きんてつにっぽんばし", .high, "kintetsu|近鐵日本橋", .existing),
            .init("A03", "大阪上本町", "大阪上本町", "Osaka-Uehommachi", "おおさかうえほんまち", .high, "kintetsu|大阪上本町", .existing),
            .init("A04", "鶴橋", "鶴橋", "Tsuruhashi", "つるはし", .medium, "kintetsu|鶴橋", .existing),
            .init("A05", "今里", "今里", "Imazato", "いまざと", .medium, "kintetsu|今里", .existing),
            .init("A06", "布施", "布施", "Fuse", "ふせ", .medium, "kintetsu|布施", .existing),
            .init("A07", "河內永和", "河内永和", "Kawachi-Eiwa", "かわちえいわ", .medium, "kintetsu|河內永和", .existing),
            .init("A08", "河內小阪", "河内小阪", "Kawachi-Kosaka", "かわちこさか", .high, "kintetsu|河內小阪", .existing),
            .init("A09", "八戶之里", "八戸ノ里", "Yaenosato", "やえのさと", .high, "kintetsu|八戶之里", .existing),
            .init("A10", "若江岩田", "若江岩田", "Wakae-Iwata", "わかえいわた", .low, "kintetsu|若江岩田", .existing),
            .init("A11", "河內花園", "河内花園", "Kawachi-Hanazono", "かわちはなぞの", .medium, "kintetsu|河內花園", .existing),
            .init("A12", "東花園", "東花園", "Higashi-Hanazono", "ひがしはなぞの", .low, "kintetsu|東花園", .existing),
            .init("A13", "瓢簞山", "瓢箪山", "Hyotan-yama", "ひょうたんやま", .high, "kintetsu|瓢簞山", .existing),
            .init("A14", "枚岡", "枚岡", "Hiraoka", "ひらおか", .high, "kintetsu|枚岡", .existing),
            .init("A15", "額田", "額田", "Nukata", "ぬかた", .high, "kintetsu|額田", .existing),
            .init("A16", "石切", "石切", "Ishikiri", "いしきり", .medium, "kintetsu|石切", .existing),
            .init("A17", "生駒", "生駒", "Ikoma", "いこま", .low, "kintetsu|生駒", .existing),
            .init("A18", "東生駒", "東生駒", "Higashi-Ikoma", "ひがしいこま", .low, "kintetsu|東生駒", .existing),
            .init("A19", "富雄", "富雄", "Tomio", "とみお", .medium, "kintetsu|富雄", .existing),
            .init("A20", "學園前", "学園前", "Gakuenmae", "がくえんまえ", .low, "kintetsu|學園前", .existing),
            .init("A21", "菖蒲池", "菖蒲池", "Ayameike", "あやめいけ", .high, "kintetsu|菖蒲池", .existing),
            .init("A26", "大和西大寺", "大和西大寺", "Yamato-Saidaiji", "やまとさいだいじ", .medium, "kintetsu|大和西大寺", .existing),
            .init("A27", "新大宮", "新大宮", "Shin-Omiya", "しんおおみや", .medium, "kintetsu|新大宮", .existing),
            .init("A28", "近鐵奈良", "近鉄奈良", "Kintetsu-Nara", "きんてつなら", .low, "kintetsu|近鐵奈良", .existing),
        ]
    )

    /// On sale (decision 1333): Osaka-Umeda to Motomachi.
    static let hanshinMain = KansaiWave3BLine(
        id: "hanshin:HS", zhName: "阪神本線", source: .onSale, traction: .overhead1500, stations: [
            .init("HS01", "大阪梅田", "大阪梅田", "Osaka-Umeda", "おおさかうめだ", .low, "hanshin|大阪梅田", .existing),
            .init("HS02", "福島", "福島", "Fukushima", "ふくしま", .low, "hanshin|福島", .existing),
            .init("HS03", "野田", "野田", "Noda", "のだ", .low, "hanshin|野田", .existing),
            .init("HS04", "淀川", "淀川", "Yodogawa", "よどがわ", .low, "hanshin|淀川", .existing),
            .init("HS05", "姬島", "姫島", "Himejima", "ひめじま", .medium, "hanshin|姬島", .existing),
            .init("HS06", "千船", "千船", "Chibune", "ちぶね", .high, "hanshin|千船", .existing),
            .init("HS07", "杭瀨", "杭瀬", "Kuise", "くいせ", .high, "hanshin|杭瀨", .existing),
            .init("HS08", "大物", "大物", "Daimotsu", "だいもつ", .high, "hanshin|大物", .existing),
            .init("HS09", "尼崎", "尼崎", "Amagasaki", "あまがさき", .low, "hanshin|尼崎", .existing),
            .init("HS10", "出屋敷", "出屋敷", "Deyashiki", "でやしき", .high, "hanshin|出屋敷", .existing),
            .init("HS11", "尼崎泳池前", "尼崎センタープール前", "Amagasaki-Centerpool-Mae", "あまがさきせんたーぷーるまえ", .medium, "hanshin|尼崎泳池前", .existing),
            .init("HS12", "武庫川", "武庫川", "Mukogawa", "むこがわ", .medium, "hanshin|武庫川", .existing),
            .init(
                "HS13", "鳴尾・武庫川女子大前", "鳴尾・武庫川女子大前", "Naruo-Mukogawajoshidai-Mae", "なるおむこがわじょしだいまえ", .high,
                "hanshin|鳴尾・武庫川女子大前", .existing, spoken: "なるお・むこがわじょしだいまえ"
            ),
            .init("HS14", "甲子園", "甲子園", "Koshien", "こうしえん", .medium, "hanshin|甲子園", .existing),
            .init("HS15", "久壽川", "久寿川", "Kusugawa", "くすがわ", .high, "hanshin|久壽川", .existing),
            .init("HS16", "今津", "今津", "Imazu", "いまづ", .medium, "hanshin|今津", .existing),
            .init("HS17", "西宮", "西宮", "Nishinomiya", "にしのみや", .low, "hanshin|西宮", .existing),
            .init("HS18", "香櫨園", "香櫨園", "Koroen", "こうろえん", .high, "hanshin|香櫨園", .existing),
            .init("HS19", "打出", "打出", "Uchide", "うちで", .high, "hanshin|打出", .existing),
            .init("HS20", "蘆屋", "芦屋", "Ashiya", "あしや", .low, "hanshin|蘆屋", .existing),
            .init("HS21", "深江", "深江", "Fukae", "ふかえ", .low, "hanshin|深江", .existing),
            .init("HS22", "青木", "青木", "Ogi", "おおぎ", .high, "hanshin|青木", .existing),
            .init("HS23", "魚崎", "魚崎", "Uozaki", "うおざき", .medium, "hanshin|魚崎", .existing),
            .init("HS24", "住吉", "住吉", "Sumiyoshi", "すみよし", .low, "hanshin|住吉", .existing),
            .init("HS25", "御影", "御影", "Mikage", "みかげ", .medium, "hanshin|御影", .existing),
            .init("HS26", "石屋川", "石屋川", "Ishiyagawa", "いしやがわ", .medium, "hanshin|石屋川", .existing),
            .init("HS27", "新在家", "新在家", "Shinzaike", "しんざいけ", .medium, "hanshin|新在家", .existing),
            .init("HS28", "大石", "大石", "Oishi", "おおいし", .low, "hanshin|大石", .existing),
            .init("HS29", "西灘", "西灘", "Nishinada", "にしなだ", .low, "hanshin|西灘", .existing),
            .init("HS30", "岩屋", "岩屋", "Iwaya", "いわや", .low, "hanshin|岩屋", .existing),
            .init("HS31", "春日野道", "春日野道", "Kasuganomichi", "かすがのみち", .medium, "hanshin|春日野道", .existing),
            .init("HS32", "神戶三宮", "神戸三宮", "Kobe-Sannomiya", "こうべさんのみや", .low, "hanshin|神戶三宮", .existing),
            .init("HS33", "元町", "元町", "Motomachi", "もとまち", .low, "hanshin|元町", .existing),
        ]
    )

    /// On sale (decision 1333), `hanshin:HSN` in the game: Amagasaki to
    /// Osaka-Namba, where its trains run on onto Kintetsu's track.
    static let hanshinNamba = KansaiWave3BLine(
        id: "hanshin:HSN", zhName: "阪神難波線", source: .onSale, traction: .overhead1500, stations: [
            .init("HS09", "尼崎", "尼崎", "Amagasaki", "あまがさき", .low, "hanshin|尼崎", .existing),
            .init("HS08", "大物", "大物", "Daimotsu", "だいもつ", .high, "hanshin|大物", .existing),
            .init("HS49", "出來島", "出来島", "Dekijima", "できじま", .high, "hanshin|出來島", .existing),
            .init("HS48", "福", "福", "Fuku", "ふく", .medium, "hanshin|福", .existing),
            .init("HS47", "傳法", "伝法", "Dempo", "でんぽう", .high, "hanshin|傳法", .existing),
            .init("HS46", "千鳥橋", "千鳥橋", "Chidoribashi", "ちどりばし", .low, "hanshin|千鳥橋", .existing),
            .init("HS45", "西九條", "西九条", "Nishikujo", "にしくじょう", .low, "hanshin|西九條", .existing),
            .init("HS44", "九條", "九条", "Kujo", "くじょう", .medium, "hanshin|九條", .existing),
            .init("HS43", "巨蛋前", "ドーム前", "Dome-mae", "どーむまえ", .medium, "hanshin|巨蛋前", .existing),
            .init("HS42", "櫻川", "桜川", "Sakuragawa", "さくらがわ", .low, "hanshin|櫻川", .existing),
            .init("HS41", "大阪難波", "大阪難波", "Osaka-Namba", "おおさかなんば", .low, "hanshin|大阪難波", .existing),
        ]
    )

    /// The batch's lines, the game's line ids: seven, Hanshin's route
    /// being two of them.
    static let lines = [chuo, yotsubashi, sakaisuji, sennichimae, kintetsuNambaNara, hanshinMain, hanshinNamba]

    /// The six routes, each by its line ids.
    static let routes: [[String]] = [
        ["osakametro:C"], ["osakametro:Y"], ["osakametro:K"], ["osakametro:S"], ["kintetsu:A"], ["hanshin:HS", "hanshin:HSN"],
    ]

    /// 118 rows: 38 on stations the batch builds, 74 on stations the map
    /// has (the three lines on sale and the Midosuji Line's), 6 on a
    /// station another row builds.
    static let expectedRows = 118
    static let expectedNewStations = 38
    static let expectedNewByLine = [
        "osakametro:C": 14, "osakametro:Y": 8, "osakametro:K": 6, "osakametro:S": 10,
        "kintetsu:A": 0, "hanshin:HS": 0, "hanshin:HSN": 0,
    ]

    /// Stations the batch builds when it is wired before the Tanimachi
    /// Line: the 38 and the three that line would have built
    /// (Tenjimbashisuji 6-chome, Minami-morimachi, Tanimachi 9-chome).
    static let expectedFirstBuilt = 41

    /// How near a station of the company's a line's first stop takes it as
    /// its own (``RealLineAcquisition/junctionReach``), in metres.
    static let junctionReachMetres = 450
}

// MARK: - Joins

/// Rows that are one station body.
struct KansaiWave3BJoin: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// The station is on a line the map already sells: the batch's
        /// rows are `existing`.
        case existingLine
        /// Rows of the batch: one builds it, the others reuse it.
        case withinBatch
        /// A row of another wave's line builds it (the Tanimachi Line);
        /// the batch's rows reuse it.
        case otherWave
        /// A row of the batch builds and counts it; another wave's row
        /// reuses it (Tanimachi 4-chome, the contract's C18).
        case countedHere
    }

    var canonicalStationKey: String
    /// `<line>|<code>` of every row, the batch's and the other lines'.
    var members: [String]
    var kind: Kind
    /// Whether the contract's `shared` lists it. Where it does, its
    /// members there are these without the rows of the lines written here.
    var inContract: Bool

    static let wave3B: [KansaiWave3BJoin] = [
        .init(canonicalStationKey: "osakametro|本町", members: ["osakametro:M|M18", "osakametro:C|C16", "osakametro:Y|Y13"], kind: .existingLine, inContract: true),
        .init(canonicalStationKey: "osakametro|難波", members: ["osakametro:M|M20", "osakametro:Y|Y15", "osakametro:S|S16"], kind: .existingLine, inContract: true),
        .init(canonicalStationKey: "osakametro|大國町", members: ["osakametro:M|M21", "osakametro:Y|Y16"], kind: .existingLine, inContract: true),
        .init(canonicalStationKey: "osakametro|谷町四丁目", members: ["osakametro:T|T23", "osakametro:C|C18"], kind: .countedHere, inContract: true),
        .init(canonicalStationKey: "osakametro|堺筋本町", members: ["osakametro:C|C17", "osakametro:K|K15"], kind: .withinBatch, inContract: false),
        .init(canonicalStationKey: "osakametro|阿波座", members: ["osakametro:C|C15", "osakametro:S|S13"], kind: .withinBatch, inContract: false),
        .init(canonicalStationKey: "osakametro|日本橋", members: ["osakametro:K|K17", "osakametro:S|S17"], kind: .withinBatch, inContract: false),
        .init(canonicalStationKey: "osakametro|天神橋筋六丁目", members: ["osakametro:T|T18", "osakametro:K|K11"], kind: .otherWave, inContract: false),
        .init(canonicalStationKey: "osakametro|南森町", members: ["osakametro:T|T21", "osakametro:K|K13"], kind: .otherWave, inContract: false),
        .init(canonicalStationKey: "osakametro|谷町九丁目", members: ["osakametro:T|T25", "osakametro:S|S18"], kind: .otherWave, inContract: false),
        .init(canonicalStationKey: "osakametro|動物園前", members: ["osakametro:M|M22", "osakametro:K|K19"], kind: .existingLine, inContract: false),
        // Hanshin's two lines share Amagasaki and Daimotsu (decision 1333).
        .init(canonicalStationKey: "hanshin|尼崎", members: ["hanshin:HS|HS09", "hanshin:HSN|HS09"], kind: .existingLine, inContract: false),
        .init(canonicalStationKey: "hanshin|大物", members: ["hanshin:HS|HS08", "hanshin:HSN|HS08"], kind: .existingLine, inContract: false),
    ]
}

// MARK: - Levels

/// A level and tier as ``RealTrackLevel/declared`` holds them.
struct KansaiWave3BLevel: Hashable, Sendable {
    var level: RealTrackLevel
    var tier: Int

    init(_ level: RealTrackLevel, _ tier: Int) {
        self.level = level
        self.tier = tier
    }
}

/// Of two lines' platforms at one station, which stands under the other.
struct KansaiWave3BLevelOrder: Hashable, Sendable {
    var station: String
    /// The level keys, `<line>|<zhKey>`.
    var lower: String
    var upper: String

    static let wave3B: [KansaiWave3BLevelOrder] = [
        // Tsuruhashi's three levels: the Sennichimae Line under the
        // ground, Kintetsu on its viaduct, the Loop Line across over it.
        .init(station: "鶴橋", lower: "osakametro:S|鶴橋", upper: "kintetsu:A|鶴橋"),
        .init(station: "鶴橋", lower: "kintetsu:A|鶴橋", upper: "jrwest:O|鶴橋"),
        // Kujo: Hanshin's tunnel under the Chuo Line's viaduct.
        .init(station: "九條", lower: "hanshin:HSN|九條", upper: "osakametro:C|九條"),
        // Hommachi: the Chuo Line under the Midosuji and Yotsubashi Lines.
        .init(station: "本町", lower: "osakametro:C|本町", upper: "osakametro:M|本町"),
        .init(station: "本町", lower: "osakametro:C|本町", upper: "osakametro:Y|本町"),
        .init(station: "谷町四丁目", lower: "osakametro:C|谷町四丁目", upper: "osakametro:T|谷町四丁目"),
        .init(station: "弁天町", lower: "jrwest:O|弁天町", upper: "osakametro:C|弁天町"),
        .init(station: "森之宮", lower: "osakametro:C|森之宮", upper: "jrwest:O|森之宮"),
        .init(station: "日本橋", lower: "osakametro:S|日本橋", upper: "osakametro:K|日本橋"),
        // Namba: the Sennichimae Line crosses under the two lines that run
        // north and south.
        .init(station: "難波", lower: "osakametro:S|難波", upper: "osakametro:M|難波"),
        .init(station: "難波", lower: "osakametro:S|難波", upper: "osakametro:Y|難波"),
    ]
}

/// The level declarations the batch's wiring adds to
/// ``RealTrackLevel/declared``, and the line-station pairs it leaves out.
/// A tier is an order among lines on one level, not a depth: every tier
/// under the ground waits for a survey (decision 1369 §3).
enum KansaiWave3BTrackLevels {
    /// The contract's `trackLevels` of the Chuo and Yotsubashi Lines.
    static let contracted: [String: KansaiWave3BLevel] = [
        "osakametro:C|弁天町": .init(.elevated, 1),
        "osakametro:C|本町": .init(.underground, 0),
        "osakametro:C|谷町四丁目": .init(.underground, 0),
        "osakametro:C|森之宮": .init(.underground, 0),
        "osakametro:Y|本町": .init(.underground, 1),
        "osakametro:Y|西梅田": .init(.underground, 0),
        "osakametro:Y|難波": .init(.underground, 0),
    ]

    /// The contract's `trackLevels` of lines outside the batch whose
    /// stations the batch's stand against.
    static let neighbours: [String: KansaiWave3BLevel] = [
        "osakametro:M|本町": .init(.underground, 1),
        "osakametro:T|谷町四丁目": .init(.underground, 1),
        "osakametro:T|東梅田": .init(.underground, 0),
        "jrwest:HZ|北新地": .init(.underground, 0),
        "jrwest:O|弁天町": .init(.elevated, 0),
        "jrwest:O|森之宮": .init(.elevated, 0),
    ]

    /// Written here, for the lines the contract does not have and the
    /// stations their boundaries rely on.
    static let proposed: [String: KansaiWave3BLevel] = [
        // The Sennichimae Line crosses under the Midosuji and Yotsubashi
        // Lines at Namba and under the Sakaisuji Line at Nippombashi.
        "osakametro:S|難波": .init(.underground, -1),
        "osakametro:K|日本橋": .init(.underground, 0),
        "osakametro:S|日本橋": .init(.underground, -1),
        // Under Kintetsu's and the Loop Line's viaducts at Tsuruhashi.
        "osakametro:S|鶴橋": .init(.underground, 0),
        // Kujo: the Chuo Line is on its viaduct, Hanshin under the ground.
        "osakametro:C|九條": .init(.elevated, 0),
        "hanshin:HSN|九條": .init(.underground, 0),
        // Nodahanshin, the Sennichimae Line's first stop, stands beside
        // Hanshin's Noda on its viaduct and JR's Ebie in its tunnel.
        "osakametro:S|野田阪神": .init(.underground, 0),
        "hanshin:HS|野田": .init(.elevated, 0),
        "jrwest:HZ|海老江": .init(.underground, 0),
        "osakametro:K|天下茶屋": .init(.underground, 0),
        // Sannomiya: Hanshin under the ground, Hankyu and JR on viaducts.
        "hanshin:HS|神戶三宮": .init(.underground, 0),
        "hankyu:HKKB|神戶三宮": .init(.elevated, 0),
        "jrwest:A|三之宮": .init(.elevated, 0),
        // Nankai's Namba viaduct (line on sale already) sits apart from
        // Midosuji, Yotsubashi, Sennichimae, Osaka-Namba and JR-Namba.
        "nankai:NK|難波": .init(.elevated, 0),
    ]

    /// All three.
    static var declared: [String: KansaiWave3BLevel] {
        contracted.merging(neighbours) { own, _ in own }.merging(proposed) { own, _ in own }
    }

    /// The contract's `undeclared` of the batch's lines and of the Hankyu
    /// station the Sakaisuji Line's trains come onto.
    static let undeclared: [String] = [
        "osakametro:C|堺筋本町",
        "osakametro:M|大國町",
        "osakametro:Y|大國町",
        "hankyu:HK|淡路",
    ]

    /// Stations where two lines cross and nobody has said which is
    /// deeper: declared only once measured.
    static let surveyFirst: [String] = [
        "osakametro:K|堺筋本町",
        "osakametro:C|阿波座",
        "osakametro:S|阿波座",
        "osakametro:K|天神橋筋六丁目",
        "osakametro:K|南森町",
        "osakametro:S|谷町九丁目",
        "osakametro:K|動物園前",
    ]

    /// What the game declares today, read from ``RealTrackLevel/declared``.
    static var existing: [String: KansaiWave3BLevel] {
        RealTrackLevel.declared.mapValues { KansaiWave3BLevel($0.level, $0.tier) }
    }
}

// MARK: - Problems

/// What the checks find wrong.
enum KansaiWave3BWiringProblem: Hashable, Sendable {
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
    /// A boundary or an order relies on a level declaration that is missing.
    case missingLevel(String)
    case levelConflict(String)
    case mustStayUndeclared(String)
    /// Two platforms of one station stand in the wrong order.
    case wrongOrder(String)
    case readingConflict(String)
    /// A boundary's safeguard does not hold.
    case unsafeBoundary(String)
    /// A line's gauge or power is not what its table says.
    case tractionMismatch(String)
    /// The Sakaisuji Line's through running is broken.
    case throughBroken(String)
    /// A station the through trains call at would be built twice.
    case duplicateStation(String)
}

// MARK: - Sakaisuji Line onto Hankyu

/// The Sakaisuji Line's trains running onto Hankyu's track and Hankyu's
/// onto the Sakaisuji Line (since 1969): from Tenjimbashisuji 6-chome,
/// under the ground and Osaka Metro's station, over Hankyu's Senri Line to
/// Awaji, and on from there to Kita-Senri or, on the Kyoto Main Line's
/// track, to Takatsuki-shi.
///
/// The map has the Kyoto Main Line (`hankyu:HK`) and not the Senri Line,
/// so no through train can be laid yet (``missingLegs(toward:)``): the
/// contract says what the wiring must hold to when it is.
struct SakaisujiHankyuThroughContract: Hashable, Sendable {
    /// Why trains of one line may not run onto another.
    enum Refusal: Hashable, Sendable {
        case unknownLine(String)
        case gauge(have: Int, need: Int)
        case voltage(have: Int, need: Int)
        case collection(have: KansaiWave3BTraction.Collection, need: KansaiWave3BTraction.Collection)
        /// The same gauge and power, and no track that joins the two.
        case noConnection(String, String)
    }

    /// A stretch of the way, on one owner's track.
    struct Leg: Hashable, Sendable {
        var zhName: String
        /// The stations it runs between, by their Chinese names.
        var from: String
        var to: String
        /// Whose track it is: a railway system.
        var trackOwner: String
        /// The line whose track and platforms the trains use; `nil` where
        /// the map has no such line.
        var hostLine: String?
        var standing: KansaiWave3BStanding
        /// The station bodies called at, in order; empty where the map
        /// has no line. Each is the track owner's own station: a through
        /// train stops at the platforms that are there.
        var calls: [String]
    }

    /// A through service, by the legs it runs over.
    struct Route: Hashable, Sendable {
        var destination: String
        var legs: [Int]
    }

    var metroLine: String
    var partnerLine: String
    /// What both lines must run on.
    var required: KansaiWave3BTraction
    var traction: [String: KansaiWave3BTraction]
    /// Where the two railways' track meets: Osaka Metro's station, which
    /// Hankyu's trains use and Hankyu has no platforms of its own at.
    var boundaryStation: String
    /// Where the through trains come onto the Kyoto Main Line's track.
    var mergeStation: String
    var legs: [Leg]
    var routes: [Route]

    static let standard = SakaisujiHankyuThroughContract(
        metroLine: "osakametro:K",
        partnerLine: "hankyu:HK",
        required: .overhead1500,
        traction: KansaiWave3BTraction.byLine,
        boundaryStation: "osakametro|天神橋筋六丁目",
        mergeStation: "hankyu|淡路",
        legs: [
            Leg(
                zhName: "堺筋線", from: "天下茶屋", to: "天神橋筋六丁目", trackOwner: "osakametro", hostLine: "osakametro:K",
                standing: .thisBatch,
                calls: [
                    "osakametro|天下茶屋", "osakametro|動物園前", "osakametro|惠美須町", "osakametro|日本橋", "osakametro|長堀橋",
                    "osakametro|堺筋本町", "osakametro|北濱", "osakametro|南森町", "osakametro|扇町", "osakametro|天神橋筋六丁目",
                ]
            ),
            Leg(
                zhName: "阪急千里線（天神橋筋六丁目—淡路）", from: "天神橋筋六丁目", to: "淡路", trackOwner: "hankyu", hostLine: nil,
                standing: .notOnMap, calls: []
            ),
            Leg(
                zhName: "阪急京都本線（淡路—高槻市）", from: "淡路", to: "高槻市", trackOwner: "hankyu", hostLine: "hankyu:HK",
                standing: .onSale,
                calls: [
                    "hankyu|淡路", "hankyu|上新庄", "hankyu|相川", "hankyu|正雀", "hankyu|攝津市",
                    "hankyu|南茨木", "hankyu|茨木市", "hankyu|總持寺", "hankyu|富田", "hankyu|高槻市",
                ]
            ),
            Leg(
                zhName: "阪急千里線（淡路—北千里）", from: "淡路", to: "北千里", trackOwner: "hankyu", hostLine: nil,
                standing: .notOnMap, calls: []
            ),
        ],
        routes: [
            Route(destination: "高槻市", legs: [0, 1, 2]),
            Route(destination: "北千里", legs: [0, 1, 3]),
        ]
    )

    /// Why trains of `line` may not run onto `other`; empty where they
    /// may. Both must run on ``required`` (a train with a pantograph takes
    /// nothing from a third rail, nor the other way about), and only the
    /// two lines of the contract are joined by track.
    func refusals(running line: String, onto other: String) -> [Refusal] {
        guard let own = traction[line] else { return [.unknownLine(line)] }
        guard let theirs = traction[other] else { return [.unknownLine(other)] }
        var found: [Refusal] = []
        for have in [own, theirs] {
            if have.gaugeMillimetres != required.gaugeMillimetres {
                found.append(.gauge(have: have.gaugeMillimetres, need: required.gaugeMillimetres))
            }
            if have.volts != required.volts {
                found.append(.voltage(have: have.volts, need: required.volts))
            }
            if have.collection != required.collection {
                found.append(.collection(have: have.collection, need: required.collection))
            }
        }
        if found.isEmpty, Set([line, other]) != Set([metroLine, partnerLine]) {
            found.append(.noConnection(line, other))
        }
        return found
    }

    func mayRunThrough(_ line: String, onto other: String) -> Bool {
        refusals(running: line, onto: other).isEmpty
    }

    /// The legs of the service to `destination`, in order; empty where the
    /// contract has no such service.
    func path(toward destination: String) -> [Leg] {
        guard let route = routes.first(where: { $0.destination == destination }) else { return [] }
        return route.legs.compactMap { legs.indices.contains($0) ? legs[$0] : nil }
    }

    /// The legs of that service the map has no line for.
    func missingLegs(toward destination: String) -> [Leg] {
        path(toward: destination).filter { $0.standing == .notOnMap }
    }

    /// Whether the service can be laid on the lines the map has.
    func canBeLaid(toward destination: String) -> Bool {
        let legs = path(toward: destination)
        return !legs.isEmpty && legs.allSatisfy { $0.standing != .notOnMap }
    }

    /// Station bodies that must never exist: Hankyu's own
    /// Tenjimbashisuji 6-chome, and Osaka Metro's of any station the
    /// through trains call at on Hankyu's track.
    var forbiddenStationBodies: [String] {
        let metro = KansaiWave3BKey.system(of: metroLine), partner = KansaiWave3BKey.system(of: partnerLine)
        var bodies = ["\(partner)|\(KansaiWave3BKey.name(of: boundaryStation))"]
        for leg in legs where leg.trackOwner != metro {
            bodies += leg.calls.map { "\(metro)|\(KansaiWave3BKey.name(of: $0))" }
        }
        return bodies
    }

    func problems(
        lines: [KansaiWave3BLine], joins: [KansaiWave3BJoin], undeclared: [String],
        levels: [String: KansaiWave3BLevel], existingLevels: [String: KansaiWave3BLevel]
    ) -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        // Gauge and power.
        if !mayRunThrough(metroLine, onto: partnerLine) { found.append(.throughBroken("\(metroLine)+\(partnerLine)")) }
        guard let metro = lines.first(where: { $0.id == metroLine }) else {
            found.append(.throughBroken(metroLine))
            return found
        }
        if traction[metroLine] != metro.traction { found.append(.tractionMismatch(metroLine)) }

        // The boundary is the Sakaisuji Line's first station, one station
        // with the other lines' platforms there.
        if metro.stations.first?.canonicalStationKey != boundaryStation { found.append(.throughBroken(boundaryStation)) }
        let boundaryJoined = joins.contains { join in
            join.canonicalStationKey == boundaryStation && join.members.contains { KansaiWave3BKey.line(of: $0) == metroLine }
        }
        if !boundaryJoined { found.append(.joinBroken(boundaryStation)) }

        // Awaji is Hankyu's, and stays without a level declaration.
        let mergeName = KansaiWave3BKey.name(of: mergeStation)
        let mergeKey = "\(partnerLine)|\(mergeName)"
        if KansaiWave3BKey.bodyOperator(of: mergeStation) != KansaiWave3BKey.system(of: partnerLine) {
            found.append(.duplicateStation(mergeStation))
        }
        if !undeclared.contains(mergeKey) || levels[mergeKey] != nil || existingLevels[mergeKey] != nil {
            found.append(.mustStayUndeclared(mergeKey))
        }

        // Legs: whose track, whose platforms.
        let metroBodies = Array(metro.stations.map(\.canonicalStationKey).reversed())
        for (index, leg) in legs.enumerated() {
            let name = "leg \(index)"
            if let host = leg.hostLine {
                if KansaiWave3BKey.system(of: host) != leg.trackOwner || leg.standing == .notOnMap || leg.calls.isEmpty {
                    found.append(.throughBroken(name))
                }
                if host == metroLine, leg.calls != metroBodies { found.append(.throughBroken(name)) }
            } else if leg.standing != .notOnMap || !leg.calls.isEmpty {
                found.append(.throughBroken(name))
            }
            for call in leg.calls where KansaiWave3BKey.bodyOperator(of: call) != leg.trackOwner {
                found.append(.duplicateStation(call))
            }
            if let first = leg.calls.first, let last = leg.calls.last,
               KansaiWave3BKey.name(of: first) != leg.from || KansaiWave3BKey.name(of: last) != leg.to {
                found.append(.throughBroken(name))
            }
        }

        // Routes: unbroken from the Sakaisuji Line, the track changing
        // owner once, at the boundary, and through Awaji.
        let boundaryName = KansaiWave3BKey.name(of: boundaryStation)
        for route in routes {
            let path = route.legs.compactMap { legs.indices.contains($0) ? legs[$0] : nil }
            guard !path.isEmpty, path.count == route.legs.count else {
                found.append(.throughBroken(route.destination))
                continue
            }
            let pairs = Array(zip(path, path.dropFirst()))
            let changes = pairs.filter { $0.0.trackOwner != $0.1.trackOwner }
            let unbroken = pairs.allSatisfy { $0.0.to == $0.1.from }
            let ownerChangesAtBoundary = changes.count == 1 && changes.first?.1.from == boundaryName
            let passesMerge = path.contains { $0.from == mergeName || $0.to == mergeName }
            if !unbroken || !ownerChangesAtBoundary || !passesMerge
                || path.first?.hostLine != metroLine || path.last?.to != route.destination {
                found.append(.throughBroken(route.destination))
            }
        }

        // No station is built twice.
        let bodies = Set(lines.flatMap { $0.stations.map(\.canonicalStationKey) } + joins.map(\.canonicalStationKey))
        for body in forbiddenStationBodies where bodies.contains(body) {
            found.append(.duplicateStation(body))
        }
        return found
    }
}

// MARK: - Namba

/// The stations of Namba, and which of them are one station.
///
/// Osaka Metro's Namba is one station of three lines on storeys of their
/// own. Osaka-Namba is one set of platforms under two names, Hanshin's and
/// Kintetsu's, whose trains run through it onto each other's track. JR's
/// JR-Namba (under the ground since 1996) and Nankai's Namba (on its
/// viaduct) are stations of their own, a walk from the others, on railways
/// the map does not have.
struct NambaComplexInterchangeSpec: Hashable, Sendable {
    /// The way a line's platforms run.
    enum Axis: Hashable, Sendable {
        case northSouth
        case eastWest
    }

    /// How two station bodies stand to each other.
    enum Relation: Hashable, Sendable {
        /// One station body.
        case sameStation
        /// Two operators' names for one set of platforms; their trains run
        /// through.
        case coBuiltThrough
        /// Two stations; passengers walk between them.
        case transfer
    }

    /// One line's platforms.
    struct Member: Hashable, Sendable {
        /// `<line>|<zhKey>`.
        var levelKey: String
        var stationBody: String
        var level: RealTrackLevel
        var tier: Int
        var axis: Axis
        var standing: KansaiWave3BStanding

        var line: String { KansaiWave3BKey.line(of: levelKey) }
    }

    /// Two station bodies of the complex.
    struct Link: Hashable, Sendable {
        var a: String
        var b: String
        var relation: Relation
        /// The distance between the map pack's station coordinates (of
        /// Osaka Metro's Namba, the Midosuji Line's); `nil` where one of
        /// the two has none yet.
        var candidateMetres: Int?
    }

    var members: [Member]
    var links: [Link]

    static let namba = NambaComplexInterchangeSpec(
        members: [
            Member(levelKey: "osakametro:M|難波", stationBody: "osakametro|難波", level: .underground, tier: 0, axis: .northSouth, standing: .onSale),
            Member(levelKey: "osakametro:Y|難波", stationBody: "osakametro|難波", level: .underground, tier: 0, axis: .northSouth, standing: .thisBatch),
            Member(levelKey: "osakametro:S|難波", stationBody: "osakametro|難波", level: .underground, tier: -1, axis: .eastWest, standing: .thisBatch),
            Member(levelKey: "hanshin:HSN|大阪難波", stationBody: "hanshin|大阪難波", level: .underground, tier: 0, axis: .eastWest, standing: .onSale),
            Member(levelKey: "kintetsu:A|大阪難波", stationBody: "kintetsu|大阪難波", level: .underground, tier: 0, axis: .eastWest, standing: .onSale),
            Member(levelKey: "jrwest:Q|JR難波", stationBody: "jrwest|JR難波", level: .underground, tier: 0, axis: .northSouth, standing: .notOnMap),
            Member(levelKey: "nankai:NK|難波", stationBody: "nankai|難波", level: .elevated, tier: 0, axis: .northSouth, standing: .onSale),
        ],
        links: [
            Link(a: "hanshin|大阪難波", b: "kintetsu|大阪難波", relation: .coBuiltThrough, candidateMetres: 0),
            Link(a: "osakametro|難波", b: "hanshin|大阪難波", relation: .transfer, candidateMetres: 255),
            Link(a: "osakametro|難波", b: "kintetsu|大阪難波", relation: .transfer, candidateMetres: 255),
            Link(a: "osakametro|難波", b: "jrwest|JR難波", relation: .transfer, candidateMetres: nil),
            Link(a: "osakametro|難波", b: "nankai|難波", relation: .transfer, candidateMetres: nil),
            Link(a: "hanshin|大阪難波", b: "jrwest|JR難波", relation: .transfer, candidateMetres: nil),
            Link(a: "hanshin|大阪難波", b: "nankai|難波", relation: .transfer, candidateMetres: nil),
            Link(a: "kintetsu|大阪難波", b: "jrwest|JR難波", relation: .transfer, candidateMetres: nil),
            Link(a: "kintetsu|大阪難波", b: "nankai|難波", relation: .transfer, candidateMetres: nil),
            Link(a: "jrwest|JR難波", b: "nankai|難波", relation: .transfer, candidateMetres: nil),
        ]
    )

    /// The complex's station bodies, in the members' order.
    var stationBodies: [String] {
        var seen: Set<String> = []
        return members.map(\.stationBody).filter { seen.insert($0).inserted }
    }

    /// How two station bodies stand to each other; `nil` where either is
    /// not of the complex or no link names the two.
    func relation(between a: String, and b: String) -> Relation? {
        let bodies = stationBodies
        guard bodies.contains(a), bodies.contains(b) else { return nil }
        if a == b { return .sameStation }
        return links.first { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) }?.relation
    }

    /// Whether two station bodies are one set of platforms or one station:
    /// only then may the purchase lay one's line at the other's.
    func mayShareAStation(_ a: String, _ b: String) -> Bool {
        switch relation(between: a, and: b) {
        case .sameStation, .coBuiltThrough: true
        case .transfer, nil: false
        }
    }

    func problems(
        lines: [KansaiWave3BLine], levels: [String: KansaiWave3BLevel], existingLevels: [String: KansaiWave3BLevel]
    ) -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []

        // Members: each its operator's station, at the level declared.
        for member in members {
            if KansaiWave3BKey.bodyOperator(of: member.stationBody) != KansaiWave3BKey.system(of: member.levelKey) {
                found.append(.merged(member.stationBody, member.levelKey))
            }
            guard member.standing != .notOnMap else { continue }
            if let have = levels[member.levelKey] ?? existingLevels[member.levelKey] {
                if have != KansaiWave3BLevel(member.level, member.tier) { found.append(.levelConflict(member.levelKey)) }
            } else {
                found.append(.missingLevel(member.levelKey))
            }
            if let line = lines.first(where: { $0.id == member.line }) {
                let name = KansaiWave3BKey.name(of: member.levelKey)
                if !line.stations.contains(where: { $0.zhKey == name && $0.canonicalStationKey == member.stationBody }) {
                    found.append(.merged(member.stationBody, member.levelKey))
                }
            }
        }

        // Platforms of one station that cross stand on storeys of their own.
        for (index, a) in members.enumerated() {
            for b in members.dropFirst(index + 1)
            where a.stationBody == b.stationBody && a.axis != b.axis && a.level == b.level && a.tier == b.tier {
                found.append(.levelConflict(b.levelKey))
            }
        }

        // Every two station bodies are linked once.
        let bodies = stationBodies
        for (index, a) in bodies.enumerated() {
            for b in bodies.dropFirst(index + 1) {
                let between = links.filter { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) }
                if between.count != 1 { found.append(.joinBroken("\(a)+\(b)")) }
            }
        }

        for link in links {
            guard link.a != link.b, bodies.contains(link.a), bodies.contains(link.b) else {
                found.append(.joinBroken("\(link.a)+\(link.b)"))
                continue
            }
            let first = members.filter { $0.stationBody == link.a }
            let second = members.filter { $0.stationBody == link.b }
            switch link.relation {
            case .sameStation:
                // Two station bodies are never one station.
                found.append(.merged(link.a, link.b))
            case .coBuiltThrough:
                // One set of platforms: one level, one way, one power.
                for a in first {
                    for b in second {
                        if a.level != b.level || a.tier != b.tier || a.axis != b.axis { found.append(.levelConflict(b.levelKey)) }
                        let own = KansaiWave3BTraction.byLine[a.line], theirs = KansaiWave3BTraction.byLine[b.line]
                        if own == nil || own != theirs { found.append(.tractionMismatch(b.line)) }
                    }
                }
                if link.candidateMetres != 0 { found.append(.unsafeBoundary("\(link.a)+\(link.b)")) }
            case .transfer:
                // Two stations of one name are told apart only as a
                // viaduct's over a tunnel's.
                if KansaiWave3BKey.name(of: link.a) == KansaiWave3BKey.name(of: link.b) {
                    let levelsA = Set(first.map(\.level)), levelsB = Set(second.map(\.level))
                    if levelsA.union(levelsB) != [.elevated, .underground] || !levelsA.isDisjoint(with: levelsB) {
                        found.append(.merged(link.a, link.b))
                    }
                }
            }
        }
        return found
    }
}

// MARK: - Readings

/// The Japanese readings of the batch's medium- and high-risk station
/// names, by each name a saved station may bear (Traditional Chinese and
/// Japanese), in the form ``CabAnnouncerPronunciation`` keeps for Kansai.
///
/// These are Kansai's readings: 日本橋 is Nippombashi here and Nihombashi
/// in Tokyo, so the table is merged for this map only.
enum KansaiWave3BPronunciationOverrides {
    struct Entry: Hashable, Sendable {
        var zhKey: String
        var jaName: String
        /// What a Japanese voice is given.
        var reading: String
        var risk: KansaiWave3BTTSRisk
        /// The line whose row names the station first.
        var line: String
    }

    /// One entry per station name, in line order.
    static var entries: [Entry] { collect(from: KansaiWave3BWiringSpec.lines) }

    /// The names at risk, and those a voice is given another text for
    /// though their risk is low (Cosmosquare).
    static func collect(from lines: [KansaiWave3BLine]) -> [Entry] {
        var seen: Set<String> = []
        var result: [Entry] = []
        for line in lines {
            for station in line.stations where station.ttsRisk != .low || station.spokenJa != nil {
                guard seen.insert(station.zhKey).inserted else { continue }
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

    /// Hiragana, the long-vowel mark between two of them allowed (the
    /// contract's form).
    static func isHiragana(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, let last = scalars.last, first.value != 0x30FC, last.value != 0x30FC else { return false }
        var afterMark = false
        for scalar in scalars {
            let isMark = scalar.value == 0x30FC
            guard isMark || (0x3041...0x3096).contains(scalar.value) else { return false }
            if isMark, afterMark { return false }
            afterMark = isMark
        }
        return true
    }
}

// MARK: - Boundaries

/// Two station bodies that must never be merged, and how the purchase is
/// kept from merging them.
///
/// The purchase takes a station of the company's within 450 m of a line's
/// first stop as that stop's own unless both are declared
/// (``RealTrackLevel/declared``) with no name in common
/// (``RealStationIdentity``): a first stop is safe only by
/// ``Safeguard/declaredLevels(ours:theirs:)`` or by distance.
struct KansaiWave3BStationBoundary: Hashable, Sendable {
    enum Safeguard: Hashable, Sendable {
        /// Both lines' stations are declared, under different names.
        case declaredLevels(ours: String, theirs: String)
        /// One name, a viaduct's platforms over a tunnel's, both declared:
        /// each on its own level.
        case ownLevels(ours: String, theirs: String)
        /// One name, further apart than the junction reach.
        case beyondReach
        /// Different operators and different names, neither a first stop.
        case distinctNames
        /// The other station's railway is not on the map. When it is
        /// added, its station is declared at this level; where the two
        /// bear one name, the purchase needs a rule of its own first.
        case whenAdded(theirLevel: RealTrackLevel)
        /// One name, on one side of the ground or not yet measured:
        /// measured and declared before the line is wired.
        case surveyFirst

        var isDeclaredLevels: Bool {
            if case .declaredLevels = self { return true }
            return false
        }

        /// Whether it keeps a line's first stop from taking the other
        /// station as its own.
        var holdsAtAFirstStop: Bool {
            switch self {
            case .declaredLevels, .beyondReach, .whenAdded: true
            case .ownLevels, .distinctNames, .surveyFirst: false
            }
        }
    }

    var name: String
    /// The two station bodies.
    var ours: String
    var theirs: String
    /// `<line>|<code>` of a row of each; `nil` for a station on a railway
    /// the map does not have.
    var ourRow: String
    var theirRow: String?
    /// The distance between the two stations' coordinates in the map pack
    /// or the contract; `nil` where one of the two has none yet.
    var candidateMetres: Int?
    var safeguard: Safeguard

    var sameOperator: Bool { KansaiWave3BKey.bodyOperator(of: ours) == KansaiWave3BKey.bodyOperator(of: theirs) }
    var sameName: Bool { KansaiWave3BKey.name(of: ours) == KansaiWave3BKey.name(of: theirs) }

    static let wave3B: [KansaiWave3BStationBoundary] = [umeda, namba, sannomiya, tsuruhashiAndKujo, others].flatMap { $0 }

    /// Umeda's six stations (and Kitashinchi): Nishi-Umeda and Hanshin's
    /// Osaka-Umeda are each a line's first stop.
    static let umeda: [KansaiWave3BStationBoundary] = [
        .init(
            name: "西梅田≠梅田", ours: "osakametro|西梅田", theirs: "osakametro|梅田",
            ourRow: "osakametro:Y|Y11", theirRow: "osakametro:M|M16", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "osakametro:M|梅田")
        ),
        .init(
            name: "西梅田≠東梅田", ours: "osakametro|西梅田", theirs: "osakametro|東梅田",
            ourRow: "osakametro:Y|Y11", theirRow: "osakametro:T|T20", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "osakametro:T|東梅田")
        ),
        .init(
            name: "西梅田≠阪神大阪梅田", ours: "osakametro|西梅田", theirs: "hanshin|大阪梅田",
            ourRow: "osakametro:Y|Y11", theirRow: "hanshin:HS|HS01", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "hanshin:HS|大阪梅田")
        ),
        .init(
            name: "西梅田≠阪急大阪梅田", ours: "osakametro|西梅田", theirs: "hankyu|大阪梅田",
            ourRow: "osakametro:Y|Y11", theirRow: "hankyu:HK|HK-01", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "hankyu:HK|大阪梅田")
        ),
        .init(
            name: "西梅田≠JR大阪", ours: "osakametro|西梅田", theirs: "jrwest|大阪",
            ourRow: "osakametro:Y|Y11", theirRow: "jrwest:A|JR-A47", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "jrwest:A|大阪")
        ),
        .init(
            name: "西梅田≠北新地", ours: "osakametro|西梅田", theirs: "jrwest|北新地",
            ourRow: "osakametro:Y|Y11", theirRow: "jrwest:HZ|JR-H44", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|西梅田", theirs: "jrwest:HZ|北新地")
        ),
        // One name, 530 m apart: beyond the reach, and only so. Within it
        // a first stop would take the other station as its own.
        .init(
            name: "阪神大阪梅田≠阪急大阪梅田", ours: "hanshin|大阪梅田", theirs: "hankyu|大阪梅田",
            ourRow: "hanshin:HS|HS01", theirRow: "hankyu:HK|HK-01", candidateMetres: 530,
            safeguard: .beyondReach
        ),
        .init(
            name: "阪神大阪梅田≠梅田", ours: "hanshin|大阪梅田", theirs: "osakametro|梅田",
            ourRow: "hanshin:HS|HS01", theirRow: "osakametro:M|M16", candidateMetres: 223,
            safeguard: .declaredLevels(ours: "hanshin:HS|大阪梅田", theirs: "osakametro:M|梅田")
        ),
        .init(
            name: "阪神大阪梅田≠JR大阪", ours: "hanshin|大阪梅田", theirs: "jrwest|大阪",
            ourRow: "hanshin:HS|HS01", theirRow: "jrwest:A|JR-A47", candidateMetres: 187,
            safeguard: .declaredLevels(ours: "hanshin:HS|大阪梅田", theirs: "jrwest:A|大阪")
        ),
        .init(
            name: "阪神大阪梅田≠東梅田", ours: "hanshin|大阪梅田", theirs: "osakametro|東梅田",
            ourRow: "hanshin:HS|HS01", theirRow: "osakametro:T|T20", candidateMetres: 266,
            safeguard: .declaredLevels(ours: "hanshin:HS|大阪梅田", theirs: "osakametro:T|東梅田")
        ),
        .init(
            name: "阪神大阪梅田≠北新地", ours: "hanshin|大阪梅田", theirs: "jrwest|北新地",
            ourRow: "hanshin:HS|HS01", theirRow: "jrwest:HZ|JR-H44", candidateMetres: 345,
            safeguard: .declaredLevels(ours: "hanshin:HS|大阪梅田", theirs: "jrwest:HZ|北新地")
        ),
    ]

    /// Namba: Osaka Metro's Namba is neither Osaka-Namba nor Nankai's
    /// Namba nor JR-Namba (``NambaComplexInterchangeSpec``, which has the
    /// 255 m from the Midosuji Line's platforms to Osaka-Namba; the
    /// Yotsubashi and Sennichimae Lines' own are not measured yet).
    static let namba: [KansaiWave3BStationBoundary] = [
        .init(
            name: "難波≠阪神大阪難波", ours: "osakametro|難波", theirs: "hanshin|大阪難波",
            ourRow: "osakametro:Y|Y15", theirRow: "hanshin:HSN|HS41", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:Y|難波", theirs: "hanshin:HSN|大阪難波")
        ),
        // Osaka-Namba is Kintetsu's first stop.
        .init(
            name: "難波≠近鐵大阪難波", ours: "osakametro|難波", theirs: "kintetsu|大阪難波",
            ourRow: "osakametro:S|S16", theirRow: "kintetsu:A|A01", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:S|難波", theirs: "kintetsu:A|大阪難波")
        ),
        .init(
            name: "難波≠南海難波", ours: "osakametro|難波", theirs: "nankai|難波",
            ourRow: "osakametro:Y|Y15", theirRow: nil, candidateMetres: nil,
            safeguard: .whenAdded(theirLevel: .elevated)
        ),
        .init(
            name: "難波≠JR難波", ours: "osakametro|難波", theirs: "jrwest|JR難波",
            ourRow: "osakametro:S|S16", theirRow: nil, candidateMetres: nil,
            safeguard: .whenAdded(theirLevel: .underground)
        ),
        .init(
            name: "阪神大阪難波≠南海難波", ours: "hanshin|大阪難波", theirs: "nankai|難波",
            ourRow: "hanshin:HSN|HS41", theirRow: nil, candidateMetres: nil,
            safeguard: .whenAdded(theirLevel: .elevated)
        ),
        .init(
            name: "近鐵大阪難波≠南海難波", ours: "kintetsu|大阪難波", theirs: "nankai|難波",
            ourRow: "kintetsu:A|A01", theirRow: nil, candidateMetres: nil,
            safeguard: .whenAdded(theirLevel: .elevated)
        ),
    ]

    /// Sannomiya: Hanshin's Kobe-Sannomiya under the ground, Hankyu's of
    /// the same name on its viaduct, JR's Sannomiya on its own.
    static let sannomiya: [KansaiWave3BStationBoundary] = [
        .init(
            name: "阪神神戶三宮≠阪急神戶三宮", ours: "hanshin|神戶三宮", theirs: "hankyu|神戶三宮",
            ourRow: "hanshin:HS|HS32", theirRow: "hankyu:HKKB|HK-16", candidateMetres: 244,
            safeguard: .ownLevels(ours: "hanshin:HS|神戶三宮", theirs: "hankyu:HKKB|神戶三宮")
        ),
        .init(
            name: "阪神神戶三宮≠JR三之宮", ours: "hanshin|神戶三宮", theirs: "jrwest|三之宮",
            ourRow: "hanshin:HS|HS32", theirRow: "jrwest:A|JR-A61", candidateMetres: 126,
            safeguard: .declaredLevels(ours: "hanshin:HS|神戶三宮", theirs: "jrwest:A|三之宮")
        ),
    ]

    /// Tsuruhashi and Kujo: one name on a viaduct and in a tunnel.
    static let tsuruhashiAndKujo: [KansaiWave3BStationBoundary] = [
        .init(
            name: "千日前線鶴橋≠近鐵鶴橋", ours: "osakametro|鶴橋", theirs: "kintetsu|鶴橋",
            ourRow: "osakametro:S|S19", theirRow: "kintetsu:A|A04", candidateMetres: nil,
            safeguard: .ownLevels(ours: "osakametro:S|鶴橋", theirs: "kintetsu:A|鶴橋")
        ),
        .init(
            name: "千日前線鶴橋≠JR鶴橋", ours: "osakametro|鶴橋", theirs: "jrwest|鶴橋",
            ourRow: "osakametro:S|S19", theirRow: "jrwest:O|JR-O04", candidateMetres: nil,
            safeguard: .ownLevels(ours: "osakametro:S|鶴橋", theirs: "jrwest:O|鶴橋")
        ),
        .init(
            name: "中央線九條≠阪神九條", ours: "osakametro|九條", theirs: "hanshin|九條",
            ourRow: "osakametro:C|C14", theirRow: "hanshin:HSN|HS44", candidateMetres: 194,
            safeguard: .ownLevels(ours: "osakametro:C|九條", theirs: "hanshin:HSN|九條")
        ),
    ]

    static let others: [KansaiWave3BStationBoundary] = [
        .init(
            name: "日本橋≠近鐵日本橋", ours: "osakametro|日本橋", theirs: "kintetsu|近鐵日本橋",
            ourRow: "osakametro:K|K17", theirRow: "kintetsu:A|A02", candidateMetres: nil,
            safeguard: .distinctNames
        ),
        .init(
            name: "天下茶屋≠南海天下茶屋", ours: "osakametro|天下茶屋", theirs: "nankai|天下茶屋",
            ourRow: "osakametro:K|K20", theirRow: nil, candidateMetres: nil,
            safeguard: .whenAdded(theirLevel: .elevated)
        ),
        // Nodahanshin is the Sennichimae Line's first stop.
        .init(
            name: "野田阪神≠阪神野田", ours: "osakametro|野田阪神", theirs: "hanshin|野田",
            ourRow: "osakametro:S|S11", theirRow: "hanshin:HS|HS03", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:S|野田阪神", theirs: "hanshin:HS|野田")
        ),
        .init(
            name: "野田阪神≠JR海老江", ours: "osakametro|野田阪神", theirs: "jrwest|海老江",
            ourRow: "osakametro:S|S11", theirRow: "jrwest:HZ|JR-H46", candidateMetres: nil,
            safeguard: .declaredLevels(ours: "osakametro:S|野田阪神", theirs: "jrwest:HZ|海老江")
        ),
        .init(
            name: "玉川≠JR野田", ours: "osakametro|玉川", theirs: "jrwest|野田",
            ourRow: "osakametro:S|S12", theirRow: "jrwest:O|JR-O13", candidateMetres: nil,
            safeguard: .distinctNames
        ),
        .init(
            name: "阪神野田≠JR野田", ours: "hanshin|野田", theirs: "jrwest|野田",
            ourRow: "hanshin:HS|HS03", theirRow: "jrwest:O|JR-O13", candidateMetres: 610,
            safeguard: .beyondReach
        ),
        // Taisho is the Loop Line's; Hanshin's nearest station is Dome-mae.
        .init(
            name: "阪神巨蛋前≠JR大正", ours: "hanshin|巨蛋前", theirs: "jrwest|大正",
            ourRow: "hanshin:HSN|HS43", theirRow: "jrwest:O|JR-O16", candidateMetres: 581,
            safeguard: .distinctNames
        ),
        .init(
            name: "千日前線櫻川≠阪神櫻川", ours: "osakametro|櫻川", theirs: "hanshin|櫻川",
            ourRow: "osakametro:S|S15", theirRow: "hanshin:HSN|HS42", candidateMetres: nil,
            safeguard: .surveyFirst
        ),
        .init(
            name: "千日前線今里≠近鐵今里", ours: "osakametro|今里", theirs: "kintetsu|今里",
            ourRow: "osakametro:S|S20", theirRow: "kintetsu:A|A05", candidateMetres: nil,
            safeguard: .surveyFirst
        ),
        .init(
            name: "阪神尼崎≠JR尼崎", ours: "hanshin|尼崎", theirs: "jrwest|尼崎",
            ourRow: "hanshin:HS|HS09", theirRow: "jrwest:A|JR-A49", candidateMetres: 2018,
            safeguard: .beyondReach
        ),
    ]

    /// The contract's `separate` groups with a station of the batch: no
    /// two keys of a group are one station.
    static let contractSeparateGroups: [[String]] = [
        ["hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"],
        ["osakametro|難波", "hanshin|大阪難波"],
        ["osakametro|難波", "kintetsu|大阪難波"],
        ["jrwest|尼崎", "hanshin|尼崎"],
    ]

    /// Groups written here, likewise. Hanshin's and Kintetsu's Osaka-Namba
    /// are one set of platforms, and Kintetsu's and JR's Tsuruhashi one
    /// station on two storeys, so neither pair shares a group.
    static let writtenSeparateGroups: [[String]] = [
        ["osakametro|難波", "nankai|難波", "jrwest|JR難波"],
        ["hanshin|大阪難波", "nankai|難波", "jrwest|JR難波"],
        ["kintetsu|大阪難波", "nankai|難波", "jrwest|JR難波"],
        ["hanshin|神戶三宮", "hankyu|神戶三宮", "jrwest|三之宮"],
        ["osakametro|鶴橋", "kintetsu|鶴橋"],
        ["osakametro|鶴橋", "jrwest|鶴橋"],
        ["osakametro|九條", "hanshin|九條"],
        ["osakametro|日本橋", "kintetsu|近鐵日本橋"],
        ["osakametro|天下茶屋", "nankai|天下茶屋"],
        ["osakametro|野田阪神", "hanshin|野田", "jrwest|海老江"],
        ["osakametro|玉川", "jrwest|野田", "hanshin|野田"],
        ["hanshin|巨蛋前", "jrwest|大正"],
        ["osakametro|櫻川", "hanshin|櫻川"],
        ["osakametro|今里", "kintetsu|今里"],
    ]

    static let separateGroups: [[String]] = contractSeparateGroups + writtenSeparateGroups
}

struct KansaiWave3BStationBoundaryChecker: Sendable {
    var lines: [KansaiWave3BLine] = KansaiWave3BWiringSpec.lines
    var joins: [KansaiWave3BJoin] = KansaiWave3BJoin.wave3B
    var levels: [String: KansaiWave3BLevel] = KansaiWave3BTrackLevels.declared
    var undeclared: [String] = KansaiWave3BTrackLevels.undeclared
    var surveyFirst: [String] = KansaiWave3BTrackLevels.surveyFirst
    var existingLevels: [String: KansaiWave3BLevel] = KansaiWave3BTrackLevels.existing
    var levelOrders: [KansaiWave3BLevelOrder] = KansaiWave3BLevelOrder.wave3B
    var boundaries: [KansaiWave3BStationBoundary] = KansaiWave3BStationBoundary.wave3B
    var separateGroups: [[String]] = KansaiWave3BStationBoundary.separateGroups
    var through: SakaisujiHankyuThroughContract = .standard
    var namba: NambaComplexInterchangeSpec = .namba

    private var rows: [(line: KansaiWave3BLine, station: KansaiWave3BStation)] {
        lines.flatMap { line in line.stations.map { (line: line, station: $0) } }
    }

    private func stationRow(at reference: String) -> KansaiWave3BStation? {
        for line in lines {
            if let station = line.stations.first(where: { line.row($0) == reference }) { return station }
        }
        return nil
    }

    private func level(_ key: String) -> KansaiWave3BLevel? { levels[key] ?? existingLevels[key] }

    /// Everything wrong with the tables, each problem once.
    func problems() -> [KansaiWave3BWiringProblem] {
        var found = rowProblems()
        found += countProblems()
        found += joinProblems()
        found += levelProblems()
        found += boundaryProblems()
        found += separationProblems()
        found += readingProblems()
        found += through.problems(lines: lines, joins: joins, undeclared: undeclared, levels: levels, existingLevels: existingLevels)
        found += namba.problems(lines: lines, levels: levels, existingLevels: existingLevels)
        var unique: [KansaiWave3BWiringProblem] = []
        for problem in found where !unique.contains(problem) { unique.append(problem) }
        return unique
    }

    /// Rows: unique codes, no blank field, hiragana readings, each its
    /// operator's station by its Chinese name, each line on its own power.
    private func rowProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        for line in lines {
            var codes: Set<String> = []
            for station in line.stations {
                let reference = line.row(station)
                if !codes.insert(station.code).inserted { found.append(.duplicateCode(reference)) }
                let fields = [
                    station.code, station.zhKey, station.jaName, station.enName, station.hiraganaReading,
                    station.canonicalStationKey, station.writtenTextJa,
                ]
                if fields.contains(where: { $0.allSatisfy(\.isWhitespace) }) { found.append(.emptyField(reference)) }
                if !KansaiWave3BPronunciationOverrides.isHiragana(station.hiraganaReading) { found.append(.notHiragana(reference)) }
                let natural = "\(line.system)|\(station.zhKey)"
                if station.canonicalStationKey != natural { found.append(.merged(natural, station.canonicalStationKey)) }
                // A line on sale builds nothing.
                if line.source == .onSale, station.status != .existing { found.append(.countMismatch(reference)) }
            }
            if KansaiWave3BTraction.byLine[line.id] != line.traction { found.append(.tractionMismatch(line.id)) }
        }
        return found
    }

    private func countProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        let all = rows
        if all.count != KansaiWave3BWiringSpec.expectedRows { found.append(.countMismatch("rows \(all.count)")) }
        let new = all.filter { $0.station.status == .new }
        if new.count != KansaiWave3BWiringSpec.expectedNewStations { found.append(.countMismatch("new \(new.count)")) }
        if Set(new.map { $0.station.canonicalStationKey }).count != new.count { found.append(.countMismatch("new rows sharing a body")) }
        for line in lines where line.stations.filter({ $0.status == .new }).count != KansaiWave3BWiringSpec.expectedNewByLine[line.id] {
            found.append(.countMismatch(line.id))
        }
        let builtElsewhere = Set(joins.filter { $0.kind == .otherWave }.map(\.canonicalStationKey))
        let firstBuilt = Set(
            all.filter { $0.station.status == .new || builtElsewhere.contains($0.station.canonicalStationKey) }
                .map { $0.station.canonicalStationKey }
        )
        if firstBuilt.count != KansaiWave3BWiringSpec.expectedFirstBuilt { found.append(.countMismatch("first built \(firstBuilt.count)")) }
        return found
    }

    /// Joins: every row of the batch a join names is that station body,
    /// of the body's operator, with the status the join's kind gives it;
    /// and every row that builds nothing is in one.
    private func joinProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        let batchLines = Set(lines.map(\.id))
        var joinedRows: Set<String> = []
        for join in joins {
            let own = join.members.filter { batchLines.contains(KansaiWave3BKey.line(of: $0)) }
            if own.isEmpty { found.append(.joinBroken(join.canonicalStationKey)) }
            var statuses: [KansaiWave3BStationStatus] = []
            for member in own {
                joinedRows.insert(member)
                guard let station = stationRow(at: member), station.canonicalStationKey == join.canonicalStationKey else {
                    found.append(.joinBroken(member))
                    continue
                }
                statuses.append(station.status)
            }
            let body = KansaiWave3BKey.bodyOperator(of: join.canonicalStationKey)
            if join.members.contains(where: { KansaiWave3BKey.system(of: $0) != body }) {
                found.append(.joinBroken(join.canonicalStationKey))
            }
            let new = statuses.filter { $0 == .new }.count
            let shared = statuses.filter { $0 == .shared }.count
            let expected: Bool
            switch join.kind {
            case .existingLine: expected = statuses.allSatisfy { $0 == .existing }
            case .withinBatch: expected = new == 1 && shared == statuses.count - 1
            case .otherWave: expected = shared == statuses.count
            case .countedHere: expected = new == 1 && statuses.count == 1
            }
            if !expected { found.append(.joinBroken(join.canonicalStationKey)) }
        }
        for (line, station) in rows where line.source != .onSale && station.status != .new && !joinedRows.contains(line.row(station)) {
            found.append(.unjoinedRow(line.row(station)))
        }
        // Two rows of one station body are joined.
        var byBody: [String: [String]] = [:]
        for (line, station) in rows { byBody[station.canonicalStationKey, default: []].append(line.row(station)) }
        for (body, members) in byBody.sorted(by: { $0.key < $1.key }) where members.count > 1 {
            let named = joins.first { $0.canonicalStationKey == body }?.members ?? []
            if !members.allSatisfy({ named.contains($0) }) { found.append(.joinBroken(body)) }
        }
        return found
    }

    /// Levels: the batch's agree with the game's, the left-out stay out,
    /// each key names a station of its line, and the platforms of a
    /// station stand in the order said.
    private func levelProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        for (key, wanted) in levels.sorted(by: { $0.key < $1.key }) {
            if let have = existingLevels[key], have != wanted { found.append(.levelConflict(key)) }
        }
        for key in undeclared + surveyFirst where levels[key] != nil || existingLevels[key] != nil {
            found.append(.mustStayUndeclared(key))
        }
        for key in levels.keys.sorted() + undeclared + surveyFirst {
            guard let line = lines.first(where: { $0.id == KansaiWave3BKey.line(of: key) }) else { continue }
            if !line.stations.contains(where: { $0.zhKey == KansaiWave3BKey.name(of: key) }) { found.append(.unknownStation(key)) }
        }
        for order in levelOrders {
            guard let lower = level(order.lower) else {
                found.append(.missingLevel(order.lower))
                continue
            }
            guard let upper = level(order.upper) else {
                found.append(.missingLevel(order.upper))
                continue
            }
            if (lower.level.rawValue, lower.tier) >= (upper.level.rawValue, upper.tier) { found.append(.wrongOrder(order.station)) }
        }
        return found
    }

    private func boundaryProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        let reach = KansaiWave3BWiringSpec.junctionReachMetres
        let firstRows = Set(lines.compactMap { line in line.stations.first.map { line.row($0) } })
        for boundary in boundaries {
            if boundary.ours == boundary.theirs { found.append(.merged(boundary.ours, boundary.theirs)) }
            if let station = stationRow(at: boundary.ourRow) {
                if station.canonicalStationKey != boundary.ours { found.append(.merged(boundary.ours, station.canonicalStationKey)) }
            } else {
                found.append(.joinBroken(boundary.ourRow))
            }
            if let theirRow = boundary.theirRow {
                if lines.contains(where: { $0.id == KansaiWave3BKey.line(of: theirRow) }) {
                    if let station = stationRow(at: theirRow) {
                        if station.canonicalStationKey != boundary.theirs { found.append(.merged(boundary.theirs, station.canonicalStationKey)) }
                    } else {
                        found.append(.joinBroken(theirRow))
                    }
                }
                for join in joins where join.members.contains(boundary.ourRow) && join.members.contains(theirRow) {
                    found.append(.merged(boundary.ours, boundary.theirs))
                }
            }

            // Not measured counts as within reach.
            let near = boundary.candidateMetres.map { $0 <= reach } ?? true
            switch boundary.safeguard {
            case .declaredLevels(let ours, let theirs):
                for key in [ours, theirs] where level(key) == nil { found.append(.missingLevel(key)) }
                if KansaiWave3BKey.name(of: ours) == KansaiWave3BKey.name(of: theirs) || boundary.sameName {
                    found.append(.unsafeBoundary(boundary.name))
                }
            case .ownLevels(let ours, let theirs):
                for key in [ours, theirs] where level(key) == nil { found.append(.missingLevel(key)) }
                if let own = level(ours), let other = level(theirs), Set([own.level, other.level]) != [.elevated, .underground] {
                    found.append(.unsafeBoundary(boundary.name))
                }
            case .beyondReach:
                if near { found.append(.unsafeBoundary(boundary.name)) }
            case .distinctNames:
                if boundary.sameName || boundary.sameOperator { found.append(.unsafeBoundary(boundary.name)) }
            case .whenAdded:
                if boundary.theirRow != nil { found.append(.unsafeBoundary(boundary.name)) }
            case .surveyFirst:
                if boundary.candidateMetres != nil { found.append(.unsafeBoundary(boundary.name)) }
            }

            // Two stations of one system that near are kept apart only by
            // their declarations.
            if boundary.sameOperator, near, !boundary.safeguard.isDeclaredLevels {
                found.append(.unsafeBoundary(boundary.name))
            }
            // A line's first stop takes a station within reach as its own.
            let atFirstStop = firstRows.contains(boundary.ourRow) || boundary.theirRow.map { firstRows.contains($0) } == true
            if atFirstStop, !boundary.safeguard.holdsAtAFirstStop {
                found.append(.unsafeBoundary(boundary.name))
            }
        }
        return found
    }

    /// No join puts two keys of a separate group in one station, and no
    /// group names a station twice.
    private func separationProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        for group in separateGroups where Set(group).count != group.count {
            found.append(.merged(group[0], group[0]))
        }
        for join in joins {
            var keys: Set<String> = [join.canonicalStationKey]
            for member in join.members {
                if let station = stationRow(at: member) { keys.insert("\(KansaiWave3BKey.system(of: member))|\(station.zhKey)") }
            }
            for group in separateGroups {
                let inside = group.filter { keys.contains($0) }
                if inside.count > 1 { found.append(.merged(inside[0], inside[1])) }
            }
        }
        return found
    }

    /// Readings: one reading and one risk per name.
    private func readingProblems() -> [KansaiWave3BWiringProblem] {
        var found: [KansaiWave3BWiringProblem] = []
        var readings: [String: String] = [:]
        var risks: [String: KansaiWave3BTTSRisk] = [:]
        var spoken: [String: String] = [:]
        for (_, station) in rows {
            if let earlier = risks[station.zhKey], earlier != station.ttsRisk { found.append(.readingConflict(station.zhKey)) }
            risks[station.zhKey] = station.ttsRisk
            if let earlier = spoken[station.zhKey], earlier != station.writtenTextJa { found.append(.readingConflict(station.zhKey)) }
            spoken[station.zhKey] = station.writtenTextJa
            for key in [station.zhKey, station.jaName] {
                if let earlier = readings[key], earlier != station.hiraganaReading { found.append(.readingConflict(key)) }
                readings[key] = station.hiraganaReading
            }
        }
        return found
    }
}
