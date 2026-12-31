package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AttractionKind.COAST
import io.github.a91453.railwaygame.AttractionKind.HARBOUR
import io.github.a91453.railwaygame.AttractionKind.HOT_SPRING
import io.github.a91453.railwaygame.AttractionKind.LANDMARK
import io.github.a91453.railwaygame.AttractionKind.MOUNTAIN
import io.github.a91453.railwaygame.AttractionKind.MUSEUM
import io.github.a91453.railwaygame.AttractionKind.NIGHT_MARKET
import io.github.a91453.railwaygame.AttractionKind.TEMPLE
import io.github.a91453.railwaygame.AttractionKind.TOWN

/** The six prefectures of the Kansai map, in the order iOS lists their sights. */
internal enum class KansaiPrefecture(val titleZH: String, val titleEN: String, val titleJA: String) {
    OSAKA("大阪", "Osaka", "大阪府"),
    KYOTO("京都", "Kyoto", "京都府"),
    HYOGO("兵庫", "Hyogo", "兵庫県"),
    NARA("奈良", "Nara", "奈良県"),
    SHIGA("滋賀", "Shiga", "滋賀県"),
    WAKAYAMA("和歌山", "Wakayama", "和歌山県"),
}

/** A sight as iOS's `AttractionCatalog.Spot` has it, with its Japanese name and its prefecture. */
internal data class KansaiSight(
    /** Never changed and never used again. */
    val id: String,
    val nameZH: String,
    val nameEN: String,
    val nameJA: String,
    val kind: AttractionKind,
    /** In hundredths of a star. */
    val stars: Int,
    val latitude: Double,
    val longitude: Double,
    val prefecture: KansaiPrefecture,
)

/**
 * Decision 2314: Kansai's 75 sights, value by value iOS's `AttractionCatalog.kansaiSpots`
 * (decision 2304), whose comments name the OpenStreetMap element each place is at
 * (© OpenStreetMap contributors, ODbL 1.0). KansaiSightsTest holds the two together, so change
 * them together; new ones go at the end.
 */
internal object KansaiSightsCatalog {
    val sights: List<KansaiSight> = listOf(
        // Osaka: 20.
        KansaiSight("ks01", "大阪城", "Osaka Castle", "大阪城", LANDMARK, 400, 34.68737, 135.52585, KansaiPrefecture.OSAKA),
        KansaiSight("ks02", "通天閣", "Tsutenkaku Tower", "通天閣", LANDMARK, 350, 34.65254, 135.50631, KansaiPrefecture.OSAKA),
        KansaiSight("ks03", "道頓堀", "Dotonbori", "道頓堀", NIGHT_MARKET, 400, 34.66903, 135.50157, KansaiPrefecture.OSAKA),
        KansaiSight("ks04", "黑門市場", "Kuromon Market", "黒門市場", NIGHT_MARKET, 300, 34.66533, 135.50698, KansaiPrefecture.OSAKA),
        KansaiSight("ks05", "心齋橋筋商店街", "Shinsaibashi-suji Shopping Street", "心斎橋筋商店街", TOWN, 300, 34.67335, 135.50136, KansaiPrefecture.OSAKA),
        KansaiSight("ks06", "海遊館", "Osaka Aquarium Kaiyukan", "海遊館", MUSEUM, 350, 34.65488, 135.42892, KansaiPrefecture.OSAKA),
        KansaiSight("ks07", "天保山", "Tempozan", "天保山", HARBOUR, 250, 34.65620, 135.43097, KansaiPrefecture.OSAKA),
        KansaiSight("ks08", "梅田藍天大廈", "Umeda Sky Building", "梅田スカイビル", LANDMARK, 350, 34.70530, 135.49014, KansaiPrefecture.OSAKA),
        KansaiSight("ks09", "四天王寺", "Shitennoji Temple", "四天王寺", TEMPLE, 300, 34.65463, 135.51640, KansaiPrefecture.OSAKA),
        KansaiSight("ks10", "住吉大社", "Sumiyoshi Taisha", "住吉大社", TEMPLE, 350, 34.61271, 135.49300, KansaiPrefecture.OSAKA),
        KansaiSight("ks11", "大阪天滿宮", "Osaka Temmangu Shrine", "大阪天満宮", TEMPLE, 300, 34.69615, 135.51278, KansaiPrefecture.OSAKA),
        KansaiSight("ks12", "國立國際美術館", "The National Museum of Art, Osaka", "国立国際美術館", MUSEUM, 250, 34.69169, 135.49209, KansaiPrefecture.OSAKA),
        KansaiSight("ks13", "大阪歷史博物館", "Osaka Museum of History", "大阪歴史博物館", MUSEUM, 250, 34.68262, 135.52081, KansaiPrefecture.OSAKA),
        KansaiSight("ks14", "大阪市立美術館", "Osaka City Museum of Fine Arts", "大阪市立美術館", MUSEUM, 250, 34.65009, 135.51049, KansaiPrefecture.OSAKA),
        KansaiSight("ks15", "萬博紀念公園・太陽之塔", "Expo'70 Commemorative Park", "万博記念公園・太陽の塔", LANDMARK, 350, 34.80952, 135.53240, KansaiPrefecture.OSAKA),
        KansaiSight("ks16", "箕面瀑布", "Minoh Falls", "箕面大滝", MOUNTAIN, 300, 34.85389, 135.47197, KansaiPrefecture.OSAKA),
        KansaiSight("ks17", "大仙陵古墳", "Nintoku-tenno-ryo Kofun", "大仙陵古墳", LANDMARK, 350, 34.56342, 135.48678, KansaiPrefecture.OSAKA),
        KansaiSight("ks18", "岸和田城", "Kishiwada Castle", "岸和田城", LANDMARK, 250, 34.45879, 135.37077, KansaiPrefecture.OSAKA),
        KansaiSight("ks19", "中之島公園", "Nakanoshima Park", "中之島公園", TOWN, 250, 34.69242, 135.50777, KansaiPrefecture.OSAKA),
        KansaiSight("ks20", "勝尾寺", "Katsuoji Temple", "勝尾寺", TEMPLE, 300, 34.86559, 135.49248, KansaiPrefecture.OSAKA),
        // Kyoto: 22.
        KansaiSight("ks21", "清水寺", "Kiyomizu-dera Temple", "清水寺", TEMPLE, 400, 34.99442, 135.78448, KansaiPrefecture.KYOTO),
        KansaiSight("ks22", "伏見稻荷大社", "Fushimi Inari Taisha", "伏見稲荷大社", TEMPLE, 400, 34.96717, 135.77335, KansaiPrefecture.KYOTO),
        KansaiSight("ks23", "金閣寺", "Kinkaku-ji", "金閣寺", TEMPLE, 400, 35.03952, 135.72845, KansaiPrefecture.KYOTO),
        KansaiSight("ks24", "銀閣寺", "Ginkaku-ji", "銀閣寺", TEMPLE, 350, 35.02654, 135.79804, KansaiPrefecture.KYOTO),
        KansaiSight("ks25", "嵐山・渡月橋", "Togetsu-kyo Bridge", "嵐山・渡月橋", MOUNTAIN, 350, 35.01287, 135.67776, KansaiPrefecture.KYOTO),
        KansaiSight("ks26", "天龍寺", "Tenryu-ji", "天龍寺", TEMPLE, 350, 35.01617, 135.67462, KansaiPrefecture.KYOTO),
        KansaiSight("ks27", "二條城", "Nijo-jo Castle", "二条城", LANDMARK, 350, 35.01396, 135.74851, KansaiPrefecture.KYOTO),
        KansaiSight("ks28", "京都御所", "Kyoto Imperial Palace", "京都御所", LANDMARK, 300, 35.02526, 135.76235, KansaiPrefecture.KYOTO),
        KansaiSight("ks29", "八坂神社", "Yasaka Shrine", "八坂神社", TEMPLE, 350, 35.00349, 135.77839, KansaiPrefecture.KYOTO),
        KansaiSight("ks30", "祇園花見小路", "Hanamikoji Street", "祇園・花見小路", TOWN, 350, 35.00268, 135.77485, KansaiPrefecture.KYOTO),
        KansaiSight("ks31", "錦市場", "Nishiki Market", "錦市場", NIGHT_MARKET, 350, 35.00503, 135.76471, KansaiPrefecture.KYOTO),
        KansaiSight("ks32", "京都塔", "Kyoto Tower", "京都タワー", LANDMARK, 300, 34.98756, 135.75933, KansaiPrefecture.KYOTO),
        KansaiSight("ks33", "京都鐵道博物館", "Kyoto Railway Museum", "京都鉄道博物館", MUSEUM, 350, 34.98649, 135.74271, KansaiPrefecture.KYOTO),
        KansaiSight("ks34", "平等院", "Byodoin Temple", "平等院", TEMPLE, 400, 34.88929, 135.80760, KansaiPrefecture.KYOTO),
        KansaiSight("ks35", "三十三間堂", "Sanjusangen-do", "三十三間堂", TEMPLE, 350, 34.98799, 135.77178, KansaiPrefecture.KYOTO),
        KansaiSight("ks36", "東寺", "To-ji Temple", "東寺", TEMPLE, 350, 34.98119, 135.74771, KansaiPrefecture.KYOTO),
        KansaiSight("ks37", "南禪寺", "Nanzen-ji", "南禅寺", TEMPLE, 300, 35.01162, 135.79268, KansaiPrefecture.KYOTO),
        KansaiSight("ks38", "哲學之道", "Philosopher's Path", "哲学の道", TOWN, 300, 35.02559, 135.79572, KansaiPrefecture.KYOTO),
        KansaiSight("ks39", "下鴨神社", "Shimogamo Shrine", "下鴨神社", TEMPLE, 300, 35.03697, 135.77273, KansaiPrefecture.KYOTO),
        KansaiSight("ks40", "龍安寺", "Ryoan-ji Temple", "龍安寺", TEMPLE, 350, 35.03349, 135.71806, KansaiPrefecture.KYOTO),
        KansaiSight("ks41", "貴船神社", "Kifune Shrine", "貴船神社", TEMPLE, 300, 35.12181, 135.76300, KansaiPrefecture.KYOTO),
        KansaiSight("ks42", "天橋立", "Amanohashidate", "天橋立", COAST, 400, 35.56799, 135.19288, KansaiPrefecture.KYOTO),
        // Hyogo: 12.
        KansaiSight("ks43", "神戶港塔", "Kobe Port Tower", "神戸ポートタワー", LANDMARK, 400, 34.68263, 135.18672, KansaiPrefecture.HYOGO),
        KansaiSight("ks44", "美利堅公園", "Meriken Park", "メリケンパーク", HARBOUR, 300, 34.68324, 135.18833, KansaiPrefecture.HYOGO),
        KansaiSight("ks45", "南京町", "Nankinmachi", "南京町", NIGHT_MARKET, 350, 34.68799, 135.18808, KansaiPrefecture.HYOGO),
        KansaiSight("ks46", "北野異人館街", "Kitano-cho Historic District", "北野異人館街", TOWN, 350, 34.70126, 135.18973, KansaiPrefecture.HYOGO),
        KansaiSight("ks47", "生田神社", "Ikuta Shrine", "生田神社", TEMPLE, 300, 34.69477, 135.19049, KansaiPrefecture.HYOGO),
        KansaiSight("ks48", "有馬溫泉", "Arima Onsen", "有馬温泉", HOT_SPRING, 400, 34.79679, 135.24794, KansaiPrefecture.HYOGO),
        KansaiSight("ks49", "六甲山", "Mt. Rokko", "六甲山", MOUNTAIN, 350, 34.77799, 135.26374, KansaiPrefecture.HYOGO),
        KansaiSight("ks50", "摩耶山掬星台", "Mt. Maya Kikuseidai", "摩耶山 掬星台", MOUNTAIN, 300, 34.73395, 135.20670, KansaiPrefecture.HYOGO),
        KansaiSight("ks51", "明石海峽大橋", "Akashi Kaikyo Bridge", "明石海峡大橋", LANDMARK, 350, 34.61685, 135.02106, KansaiPrefecture.HYOGO),
        KansaiSight("ks52", "舞子海上步道", "Maiko Marine Promenade", "舞子海上プロムナード", COAST, 250, 34.63114, 135.03303, KansaiPrefecture.HYOGO),
        KansaiSight("ks53", "須磨海濱公園", "Suma Seaside Park", "須磨海浜公園", COAST, 250, 34.64390, 135.12746, KansaiPrefecture.HYOGO),
        KansaiSight("ks54", "兵庫縣立美術館", "Hyogo Prefectural Museum of Art", "兵庫県立美術館", MUSEUM, 250, 34.69923, 135.21815, KansaiPrefecture.HYOGO),
        // Nara: 9.
        KansaiSight("ks55", "東大寺", "Todai-ji Temple", "東大寺", TEMPLE, 400, 34.68899, 135.83987, KansaiPrefecture.NARA),
        KansaiSight("ks56", "春日大社", "Kasugataisha Shrine", "春日大社", TEMPLE, 350, 34.68149, 135.84847, KansaiPrefecture.NARA),
        KansaiSight("ks57", "奈良公園", "Nara Park", "奈良公園", TOWN, 350, 34.68390, 135.84140, KansaiPrefecture.NARA),
        KansaiSight("ks58", "興福寺", "Kohfukuji", "興福寺", TEMPLE, 350, 34.68318, 135.83190, KansaiPrefecture.NARA),
        KansaiSight("ks59", "法隆寺", "Horyu-ji", "法隆寺", TEMPLE, 400, 34.61398, 135.73598, KansaiPrefecture.NARA),
        KansaiSight("ks60", "藥師寺", "Yakushiji Temple", "薬師寺", TEMPLE, 300, 34.66873, 135.78452, KansaiPrefecture.NARA),
        KansaiSight("ks61", "平城宮跡", "Nara Palace Site Historical Park", "平城宮跡", LANDMARK, 300, 34.69059, 135.79585, KansaiPrefecture.NARA),
        KansaiSight("ks62", "吉野山", "Mt. Yoshino", "吉野山", MOUNTAIN, 350, 34.36838, 135.85885, KansaiPrefecture.NARA),
        KansaiSight("ks63", "石舞台古墳", "Ishibutai Kofun", "石舞台古墳", LANDMARK, 250, 34.46685, 135.82614, KansaiPrefecture.NARA),
        // Shiga: 6.
        KansaiSight("ks64", "比叡山延曆寺", "Enryakuji Temple", "比叡山延暦寺", TEMPLE, 350, 35.07044, 135.84094, KansaiPrefecture.SHIGA),
        KansaiSight("ks65", "彥根城", "Hikone Castle", "彦根城", LANDMARK, 400, 35.27648, 136.25192, KansaiPrefecture.SHIGA),
        KansaiSight("ks66", "石山寺", "Ishiyamadera Temple", "石山寺", TEMPLE, 300, 34.96041, 135.90549, KansaiPrefecture.SHIGA),
        KansaiSight("ks67", "近江八幡・八幡堀", "Hachimanbori Moat", "近江八幡・八幡堀", TOWN, 300, 35.13982, 136.09060, KansaiPrefecture.SHIGA),
        KansaiSight("ks68", "長濱黑壁廣場", "Kurokabe Square", "長浜・黒壁スクエア", TOWN, 300, 35.38068, 136.26708, KansaiPrefecture.SHIGA),
        KansaiSight("ks69", "雄琴溫泉", "Ogoto Onsen", "おごと温泉", HOT_SPRING, 250, 35.08899, 135.89366, KansaiPrefecture.SHIGA),
        // Wakayama: 6.
        KansaiSight("ks70", "高野山金剛峯寺", "Kongobuji Temple", "高野山 金剛峯寺", TEMPLE, 400, 34.21398, 135.58365, KansaiPrefecture.WAKAYAMA),
        KansaiSight("ks71", "高野山奧之院", "Okunoin", "高野山 奥之院", TEMPLE, 350, 34.22335, 135.60573, KansaiPrefecture.WAKAYAMA),
        KansaiSight("ks72", "和歌山城", "Wakayama Castle", "和歌山城", LANDMARK, 350, 34.22765, 135.17151, KansaiPrefecture.WAKAYAMA),
        KansaiSight("ks73", "紀三井寺", "Kimiidera Temple", "紀三井寺", TEMPLE, 300, 34.18487, 135.18973, KansaiPrefecture.WAKAYAMA),
        KansaiSight("ks74", "淡嶋神社", "Awashima Shrine", "淡嶋神社", TEMPLE, 250, 34.27370, 135.06669, KansaiPrefecture.WAKAYAMA),
        KansaiSight("ks75", "和歌浦", "Wakanoura", "和歌浦", COAST, 250, 34.18677, 135.17273, KansaiPrefecture.WAKAYAMA),
    )
}
