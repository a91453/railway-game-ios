import Foundation
import GameCore

/// Decision 1201 (`CAB-ANNOUNCER-PRONUNCIATION`): localized TTS-only
/// pronunciation dictionary for cabin announcements (`CabAnnouncer.script`).
///
/// Maps stations whose display spelling is misread by native
/// `AVSpeechSynthesizer` voices (Taiwan Mandarin polyphones and rare glyphs,
/// Hong Kong Cantonese loanwords and Kangxi variants, Kyushu difficult kanji in
/// both `ja-JP` and `zh-TW`, and Finnish Lapland names in `en-US`) to natural
/// spoken forms without ever mutating `Station.name`, map packs, saves, or
/// `CabAnnouncement.stationName`.
public enum CabAnnouncerPronunciation: Sendable {
    /// Returns the TTS-friendly spoken form of a station or destination name
    /// for `language`.
    ///
    /// Trims leading/trailing whitespace and newlines, returns `""` if empty,
    /// and passes unmapped names through unchanged. Every replacement value is
    /// disjoint from dictionary keys in the same language so repeated
    /// application is strictly idempotent.
    public static func spoken(_ name: String, for language: DisplayLanguage) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let table = overrides(for: language)
        return table[trimmed] ?? trimmed
    }

    static func overrides(for language: DisplayLanguage) -> [String: String] {
        switch language {
        case .traditionalChinese: traditionalChineseOverrides
        case .japanese: japaneseOverrides
        case .english: englishOverrides
        }
    }

    // MARK: - zh-TW (Taiwan, Hong Kong, Kyushu in Mandarin)

    private static let traditionalChineseOverrides: [String: String] = [
        // Taiwan: polyphones, rare local glyphs, and tone fixes verified against zh-TW TTS.
        "唭哩岸": "七里岸",
        "崁頂": "看頂",
        "港墘": "港前",
        "行天宮": "邢天宮",
        "白沙屯": "白砂屯",
        "屏遮那": "平遮那",
        "龍華國小": "龍滑國小",
        "猴硐": "侯洞",
        "先嗇宮": "先瑟宮",
        "坑口站": "坑口 站",
        "林口站": "林口 站",
        "高鐵桃園站": "高鐵桃園 站",
        "太麻里": "太麻李",
        "玉里": "玉李",
        "台北101/世貿": "台北一零一 世貿",

        // Hong Kong: Cantonese place-name glyphs, polyphones, and Kangxi variants in zh-TW TTS.
        "鰂魚涌": "則魚沖",
        "東涌": "東沖",
        "紅磡": "洪看",
        "調景嶺": "條景嶺",
        "黃埔": "黃浦",
        "朗屏": "朗平",
        "杏花邨": "杏花村",
        "大埔墟": "大埔虛",
        "宋皇臺": "宋皇台",
        "深水埗": "深水步",
        "石硤尾": "石狹尾",
        "茘景": "荔景",
        "茘枝角": "荔枝角",

        // Kyushu: Japanese kokuji, kana, and misread kanji in zh-TW TTS.
        "いづろ通": "伊豆路通",
        "櫛田神社前": "節田神社前",
        "杵築": "杵竹",
        "笹貫": "替貫",
        "花畑町": "花田町",
        "七隈": "七威",
        "新水俁": "新水禹",
        "姪濱": "直濱",
        "諫早": "見早",
    ]

    // Decision 1333: the new station names on the Hanshin and Kintetsu
    // lines; decision 1349, Keihan's and Nankai's. A saved station may
    // bear any one of the three display names.
    // Keep the spoken forms separate from the map labels.
    private static let kansai: [(zh: String, ja: String, en: String, japanese: String, english: String)] = [
        ("淀川", "淀川", "Yodogawa", "淀川", "yodogawa"),
        ("姬島", "姫島", "Himejima", "ひめじま", "himejima"),
        ("千船", "千船", "Chibune", "ちぶね", "chibune"),
        ("杭瀨", "杭瀬", "Kuise", "くいせ", "kuise"),
        ("大物", "大物", "Daimotsu", "だいもつ", "daimotsu"),
        ("出屋敷", "出屋敷", "Deyashiki", "でやしき", "deyashiki"),
        ("尼崎泳池前", "尼崎センタープール前", "Amagasaki-Centerpool-Mae", "あまがさきせんたーぷーるまえ", "amagasaki center pool mae"),
        ("武庫川", "武庫川", "Mukogawa", "むこがわ", "mukogawa"),
        ("鳴尾・武庫川女子大前", "鳴尾・武庫川女子大前", "Naruo-Mukogawajoshidai-Mae", "なるお・むこがわじょしだいまえ", "naruo mukogawajoshidai mae"),
        ("甲子園", "甲子園", "Koshien", "こうしえん", "koshien"),
        ("久壽川", "久寿川", "Kusugawa", "くすがわ", "kusugawa"),
        ("今津", "今津", "Imazu", "いまづ", "imazu"),
        ("香櫨園", "香櫨園", "Koroen", "こうろえん", "koroen"),
        ("打出", "打出", "Uchide", "うちで", "uchide"),
        ("深江", "深江", "Fukae", "深江", "fukae"),
        ("青木", "青木", "Ogi", "おおぎ", "ogi"),
        ("魚崎", "魚崎", "Uozaki", "うおざき", "uozaki"),
        ("御影", "御影", "Mikage", "みかげ", "mikage"),
        ("石屋川", "石屋川", "Ishiyagawa", "いしやがわ", "ishiyagawa"),
        ("新在家", "新在家", "Shinzaike", "しんざいけ", "shinzaike"),
        ("大石", "大石", "Oishi", "大石", "oishi"),
        ("西灘", "西灘", "Nishinada", "西灘", "nishinada"),
        ("岩屋", "岩屋", "Iwaya", "岩屋", "iwaya"),
        ("春日野道", "春日野道", "Kasuganomichi", "かすがのみち", "kasuganomichi"),
        ("神戶三宮", "神戸三宮", "Kobe-Sannomiya", "神戸三宮", "kobe sannomiya"),
        ("出來島", "出来島", "Dekijima", "できじま", "dekijima"),
        ("福", "福", "Fuku", "ふく", "fuku"),
        ("傳法", "伝法", "Dempo", "でんぽう", "dempo"),
        ("千鳥橋", "千鳥橋", "Chidoribashi", "千鳥橋", "chidoribashi"),
        ("九條", "九条", "Kujo", "くじょう", "kujo"),
        ("巨蛋前", "ドーム前", "Dome-mae", "どーむまえ", "dome mae"),
        ("櫻川", "桜川", "Sakuragawa", "桜川", "sakuragawa"),
        ("大阪難波", "大阪難波", "Osaka-Namba", "大阪難波", "osaka namba"),
        ("近鐵日本橋", "近鉄日本橋", "Kintetsu-Nippombashi", "きんてつにっぽんばし", "kintetsu nippombashi"),
        ("大阪上本町", "大阪上本町", "Osaka-Uehommachi", "おおさかうえほんまち", "osaka uehommachi"),
        ("今里", "今里", "Imazato", "いまざと", "imazato"),
        ("布施", "布施", "Fuse", "ふせ", "fuse"),
        ("河內永和", "河内永和", "Kawachi-Eiwa", "かわちえいわ", "kawachi eiwa"),
        ("河內小阪", "河内小阪", "Kawachi-Kosaka", "かわちこさか", "kawachi kosaka"),
        ("八戶之里", "八戸ノ里", "Yaenosato", "やえのさと", "yaenosato"),
        ("若江岩田", "若江岩田", "Wakae-Iwata", "若江岩田", "wakae iwata"),
        ("河內花園", "河内花園", "Kawachi-Hanazono", "かわちはなぞの", "kawachi hanazono"),
        ("東花園", "東花園", "Higashi-Hanazono", "東花園", "higashi hanazono"),
        ("瓢簞山", "瓢箪山", "Hyotan-yama", "ひょうたんやま", "hyotan yama"),
        ("枚岡", "枚岡", "Hiraoka", "ひらおか", "hiraoka"),
        ("額田", "額田", "Nukata", "ぬかた", "nukata"),
        ("石切", "石切", "Ishikiri", "いしきり", "ishikiri"),
        ("生駒", "生駒", "Ikoma", "生駒", "ikoma"),
        ("東生駒", "東生駒", "Higashi-Ikoma", "東生駒", "higashi ikoma"),
        ("富雄", "富雄", "Tomio", "とみお", "tomio"),
        ("學園前", "学園前", "Gakuenmae", "学園前", "gakuemmae"),
        ("菖蒲池", "菖蒲池", "Ayameike", "あやめいけ", "ayameike"),
        ("大和西大寺", "大和西大寺", "Yamato-Saidaiji", "やまとさいだいじ", "yamato saidaiji"),
        ("新大宮", "新大宮", "Shin-Omiya", "しんおおみや", "shin omiya"),
        ("近鐵奈良", "近鉄奈良", "Kintetsu-Nara", "近鉄奈良", "kintetsu nara"),
        // Decision 1349: Keihan's Main, Oto and Nakanoshima Lines' and
        // Nankai's Main and Airport Lines' stations, in the lines' order;
        // those the Kansai map had already are spoken as recorded.
        ("北濱", "北浜", "Kitahama", "北浜", "kitahama"),
        ("天滿橋", "天満橋", "Temmabashi", "てんまばし", "temmabashi"),
        ("野江", "野江", "Noe", "のえ", "noe"),
        ("關目", "関目", "Sekime", "せきめ", "sekime"),
        ("森小路", "森小路", "Morishoji", "もりしょうじ", "morishoji"),
        ("千林", "千林", "Sembayashi", "せんばやし", "sembayashi"),
        ("瀧井", "滝井", "Takii", "たきい", "takii"),
        ("土居", "土居", "Doi", "土居", "doi"),
        ("守口市", "守口市", "Moriguchishi", "守口市", "moriguchi shi"),
        ("西三莊", "西三荘", "Nishisanso", "にしさんそう", "nishisanso"),
        ("門真市", "門真市", "Kadomashi", "かどまし", "kadoma shi"),
        ("古川橋", "古川橋", "Furukawabashi", "古川橋", "furukawabashi"),
        ("大和田", "大和田", "Owada", "おおわだ", "owada"),
        ("萱島", "萱島", "Kayashima", "かやしま", "kayashima"),
        ("寢屋川市", "寝屋川市", "Neyagawashi", "ねやがわし", "neyagawa shi"),
        ("香里園", "香里園", "Korien", "こうりえん", "korien"),
        ("光善寺", "光善寺", "Kozenji", "光善寺", "kozenji"),
        ("枚方公園", "枚方公園", "Hirakata-koen", "ひらかたこうえん", "hirakata koen"),
        ("枚方市", "枚方市", "Hirakatashi", "ひらかたし", "hirakata shi"),
        ("御殿山", "御殿山", "Goten-yama", "ごてんやま", "goten yama"),
        ("牧野", "牧野", "Makino", "まきの", "makino"),
        ("樟葉", "樟葉", "Kuzuha", "くずは", "kuzuha"),
        ("橋本", "橋本", "Hashimoto", "橋本", "hashimoto"),
        ("石清水八幡宮", "石清水八幡宮", "Iwashimizu-Hachimangu", "いわしみずはちまんぐう", "iwashimizu hachimangu"),
        ("淀", "淀", "Yodo", "淀", "yodo"),
        ("中書島", "中書島", "Chushojima", "ちゅうしょじま", "chushojima"),
        ("伏見桃山", "伏見桃山", "Fushimi-momoyama", "伏見桃山", "fushimi momoyama"),
        ("丹波橋", "丹波橋", "Tambabashi", "丹波橋", "tambabashi"),
        ("墨染", "墨染", "Sumizome", "すみぞめ", "sumizome"),
        ("藤森", "藤森", "Fujinomori", "ふじのもり", "fujinomori"),
        ("龍谷大前深草", "龍谷大前深草", "Ryukokudai-mae-Fukakusa", "龍谷大前深草", "ryukokudai mae fukakusa"),
        ("伏見稻荷", "伏見稲荷", "Fushimi-Inari", "伏見稲荷", "fushimi inari"),
        ("鳥羽街道", "鳥羽街道", "Tobakaido", "とばかいどう", "tobakaido"),
        ("東福寺", "東福寺", "Tofukuji", "東福寺", "tofukuji"),
        ("七條", "七条", "Shichijo", "しちじょう", "shichijo"),
        ("清水五條", "清水五条", "Kiyomizu-gojo", "きよみずごじょう", "kiyomizu gojo"),
        ("祇園四條", "祇園四条", "Gion-shijo", "ぎおんしじょう", "gion shijo"),
        ("三條", "三条", "Sanjo", "三条", "sanjo"),
        ("神宮丸太町", "神宮丸太町", "Jingu-marutamachi", "神宮丸太町", "jingu marutamachi"),
        ("出町柳", "出町柳", "Demachiyanagi", "でまちやなぎ", "demachiyanagi"),
        ("中之島", "中之島", "Nakanoshima", "中之島", "nakanoshima"),
        ("渡邊橋", "渡辺橋", "Watanabebashi", "わたなべばし", "watanabebashi"),
        ("大江橋", "大江橋", "Oebashi", "おおえばし", "oebashi"),
        ("浪花橋", "なにわ橋", "Naniwabashi", "なにわ橋", "naniwabashi"),
        ("天下茶屋", "天下茶屋", "Tengachaya", "てんがちゃや", "tengachaya"),
        ("岸里玉出", "岸里玉出", "Kishinosato-Tamade", "きしのさとたまで", "kishinosato tamade"),
        ("粉濱", "粉浜", "Kohama", "こはま", "kohama"),
        ("住吉大社", "住吉大社", "Sumiyoshitaisha", "住吉大社", "sumiyoshi taisha"),
        ("住之江", "住ノ江", "Suminoe", "すみのえ", "suminoe"),
        ("七道", "七道", "Shichido", "しちどう", "shichido"),
        ("堺", "堺", "Sakai", "堺", "sakai"),
        ("湊", "湊", "Minato", "みなと", "minato"),
        ("石津川", "石津川", "Ishizugawa", "いしづがわ", "ishizugawa"),
        ("諏訪之森", "諏訪ノ森", "Suwanomori", "すわのもり", "suwanomori"),
        ("濱寺公園", "浜寺公園", "Hamaderakoen", "はまでらこうえん", "hamadera koen"),
        ("羽衣", "羽衣", "Hagoromo", "羽衣", "hagoromo"),
        ("高石", "高石", "Takaishi", "高石", "takaishi"),
        ("北助松", "北助松", "Kita-Sukematsu", "北助松", "kita sukematsu"),
        ("松之濱", "松ノ浜", "Matsunohama", "まつのはま", "matsunohama"),
        ("泉大津", "泉大津", "Izumiotsu", "泉大津", "izumi otsu"),
        ("忠岡", "忠岡", "Tadaoka", "ただおか", "tadaoka"),
        ("春木", "春木", "Haruki", "春木", "haruki"),
        ("和泉大宮", "和泉大宮", "Izumi-Omiya", "和泉大宮", "izumi omiya"),
        ("岸和田", "岸和田", "Kishiwada", "岸和田", "kishiwada"),
        ("蛸地藏", "蛸地蔵", "Takojizo", "たこじぞう", "takojizo"),
        ("貝塚", "貝塚", "Kaizuka", "貝塚", "kaizuka"),
        ("二色濱", "二色浜", "Nishikinohama", "にしきのはま", "nishikinohama"),
        ("鶴原", "鶴原", "Tsuruhara", "つるはら", "tsuruhara"),
        ("井原里", "井原里", "Iharanosato", "いはらのさと", "iharanosato"),
        ("泉佐野", "泉佐野", "Izumisano", "泉佐野", "izumisano"),
        ("羽倉崎", "羽倉崎", "Hagurazaki", "はぐらざき", "hagurazaki"),
        ("吉見之里", "吉見ノ里", "Yoshiminosato", "よしみのさと", "yoshiminosato"),
        ("岡田浦", "岡田浦", "Okadaura", "岡田浦", "okadaura"),
        ("樽井", "樽井", "Tarui", "樽井", "tarui"),
        ("尾崎", "尾崎", "Ozaki", "おざき", "ozaki"),
        ("鳥取之莊", "鳥取ノ荘", "Tottorinosho", "とっとりのしょう", "tottorinosho"),
        ("箱作", "箱作", "Hakotsukuri", "はこつくり", "hakotsukuri"),
        ("淡輪", "淡輪", "Tannowa", "たんのわ", "tannowa"),
        ("岬公園", "みさき公園", "Misakikoen", "みさきこうえん", "misaki koen"),
        ("孝子", "孝子", "Kyoshi", "きょうし", "kyoshi"),
        ("和歌山大學前", "和歌山大学前", "Wakayamadaigakumae", "和歌山大学前", "wakayama daigaku mae"),
        ("紀之川", "紀ノ川", "Kinokawa", "紀ノ川", "kinokawa"),
        ("和歌山市", "和歌山市", "Wakayamashi", "和歌山市", "wakayama shi"),
    ]

    private static func withKansai(_ base: [String: String], japanese: Bool) -> [String: String] {
        var result = base
        for station in kansai {
            let spoken = japanese ? station.japanese : station.english
            for key in [station.zh, station.ja, station.en] where key != spoken {
                result[key] = spoken
            }
        }
        return result
    }

    // MARK: - ja-JP (Kyushu in Japanese & Traditional Chinese forms, plus Rovaniemi)

    private static let japaneseOverrides: [String: String] = withKansai([
        // Kyushu: difficult readings, rendaku, and Traditional-Chinese-save variants.
        // Note: 博多 (hakata) and 鳥栖 (tosu) are already read accurately by Apple ja-JP TTS.
        "いづろ通": "いづろどおり",
        "上熊本": "かみくまもと",
        "上塩屋": "かみしおや",
        "上鹽屋": "かみしおや",
        "下曽根": "しもそね",
        "下曾根": "しもそね",
        "中洲通": "なかすどおり",
        "中郡": "なかごおり",
        "二中通": "にちゅうどおり",
        "二本木口": "にほんぎぐち",
        "二軒茶屋": "にけんじゃや",
        "佐伯": "さいき",
        "佐志生": "さしう",
        "出水": "いずみ",
        "加治屋町": "かじやちょう",
        "千代県庁口": "ちよけんちょうぐち",
        "千代縣廳口": "ちよけんちょうぐち",
        "千歲町": "ちとせまち",
        "厚狭": "あさ",
        "厚狹": "あさ",
        "南鹿兒島站前": "南鹿児島駅前",
        "呉服町": "ごふくまち",
        "吳服町": "ごふくまち",
        "唐人町": "とうじんまち",
        "国府": "こくぶ",
        "國府": "こくぶ",
        "土々呂": "ととろ",
        "土土呂": "ととろ",
        "大在": "おおざい",
        "大波止": "おおはと",
        "大浦海岸通": "おおうら かいがんどおり",
        "天文館通": "てんもんかんどおり",
        "姪浜": "めいのはま",
        "姪濱": "めいのはま",
        "宮地": "みやじ",
        "宮崎機場": "宮崎空港",
        "小倉": "こくら",
        "岩屋橋": "いわやばし",
        "川內": "せんだい",
        "市棚": "いちたな",
        "市立體育館前": "市立体育館前",
        "幸崎": "こうざき",
        "思案橋": "しあんばし",
        "徳山": "とくやま",
        "德山": "とくやま",
        "慶德校前": "慶徳校前",
        "新大工町": "しんだいくまち",
        "新水俁": "新水俣",
        "新水前寺站前": "新水前寺駅前",
        "日向住吉": "ひゅうがすみよし",
        "日向市": "ひゅうが市",
        "昭和町通": "しょうわまちどおり",
        "朝日通": "あさひどおり",
        "朽網": "くさみ",
        "杉塘": "すぎども",
        "杵築": "きつき",
        "東比恵": "ひがしひえ",
        "東比惠": "ひがしひえ",
        "東都農": "ひがしつの",
        "柳ケ浦": "やなぎがうら",
        "柳ヶ浦": "やなぎがうら",
        "柳之浦": "やなぎがうら",
        "梅林": "うめばやし",
        "櫻坂": "さくらざか",
        "桜島桟橋通": "さくらじま さんばしどおり",
        "櫻島棧橋通": "さくらじま さんばしどおり",
        "武之橋": "たけのはし",
        "段山町": "だにやままち",
        "洗馬橋": "せんばばし",
        "浦上站前": "浦上駅前",
        "涙橋": "なみだばし",
        "淚橋": "なみだばし",
        "浅海井": "あざむい",
        "淺海井": "あざむい",
        "渡邊通": "わたなべどおり",
        "浜町アーケード": "はまのまち アーケード",
        "濱町商店街": "はまのまち アーケード",
        "瀨田": "瀬田",
        "熊崎": "くまさき",
        "熊本站前": "熊本駅前",
        "田崎橋": "たさきばし",
        "祇園橋": "ぎおんばし",
        "神水交差点": "くわみずこうさてん",
        "神水交差點": "くわみずこうさてん",
        "神田(交通局前)": "しんでん、こうつうきょくまえ",
        "神田（交通局前）": "しんでん、こうつうきょくまえ",
        "福大前": "ふくだいまえ",
        "福岡機場": "福岡空港",
        "立野折返線": "たての てんこうせん",
        "筑後船小屋": "ちくごふなごや",
        "縣立體育館前": "県立体育館前",
        "肥後大津": "ひごおおづ",
        "藥院": "やくいん",
        "薬院大通": "やくいん おおどおり",
        "藥院大通": "やくいん おおどおり",
        "西浜町": "にしはまのまち",
        "西濱町": "にしはまのまち",
        "西辛島町": "にしからしまちょう",
        "観光通": "かんこうどおり",
        "觀光通": "かんこうどおり",
        "諫早": "いさはや",
        "豐後竹田": "ぶんごたけだ",
        "豐後荻": "ぶんごおぎ",
        "賀茂": "かも",
        "赤迫": "あかさこ",
        "辛島町": "からしまちょう",
        "都通": "みやこどおり",
        "醫療中心": "メディカルセンター",
        "野芥": "のけ",
        "長崎站前": "長崎駅前",
        "體育場城市北": "スタジアムシティ ノース",
        "體育場城市南": "スタジアムシティ サウス",
        "騎射場": "きしゃば",
        "高見橋": "たかみばし",
        "高見馬場": "たかみばば",
        "鹿兒島中央": "鹿児島中央",
        "鹿兒島中央站前": "鹿児島中央駅前",
        "鹿兒島站前": "鹿児島駅前",
        "亀川": "かめがわ",
        "龜川": "かめがわ",

        // Finland: Rovaniemi stations fallback to Chinese/English when played in ja-JP.
        "羅瓦涅米": "ロヴァニエミ",
        "凱米耶爾維": "ケミヤルヴィ",
        "穆羅拉": "ムーロラ",
        "米西": "ミシ",
        "Rovaniemi": "ロヴァニエミ",
        "Kemijärvi": "ケミヤルヴィ",
        "Muurola": "ムーロラ",
        "Misi": "ミシ",
    ], japanese: true)

    // MARK: - en-US (Finland Lapland)

    private static let englishOverrides: [String: String] = withKansai([
        // Gentle lowercase hyphenated phonetic hints — never ALL CAPS (which TTS spells out).
        "Rovaniemi": "ro-vah-nyeh-mee",
        "Kemijärvi": "keh-mee-yair-vee",
        "Muurola": "moo-ro-la",
        "Misi": "mee-see",
    ], japanese: false)
}
