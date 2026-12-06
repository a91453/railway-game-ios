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

    // MARK: - ja-JP (Kyushu in Japanese & Traditional Chinese forms, plus Rovaniemi)

    private static let japaneseOverrides: [String: String] = [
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
        "厚狹": "厚狭",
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
        "德山": "徳山",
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
        "神水交差点": "くわみず交差点",
        "神水交差點": "くわみず交差点",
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
    ]

    // MARK: - en-US (Finland Lapland)

    private static let englishOverrides: [String: String] = [
        // Gentle lowercase hyphenated phonetic hints — never ALL CAPS (which TTS spells out).
        "Rovaniemi": "ro-vah-nyeh-mee",
        "Kemijärvi": "keh-mee-yair-vee",
        "Muurola": "moo-ro-la",
        "Misi": "mee-see",
    ]
}
