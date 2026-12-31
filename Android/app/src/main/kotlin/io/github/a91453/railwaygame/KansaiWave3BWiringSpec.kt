package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.KansaiWave3ARealTrackLevel as Level
import io.github.a91453.railwaygame.KansaiWave3BPronunciationOverrides as Pronunciation
import io.github.a91453.railwaygame.KansaiWave3BStanding as Standing
import io.github.a91453.railwaygame.KansaiWave3BStation as Station
import io.github.a91453.railwaygame.KansaiWave3BStationBoundary as Boundary
import io.github.a91453.railwaygame.KansaiWave3BStationBoundary.Safeguard as Safeguard
import io.github.a91453.railwaygame.KansaiWave3BStationStatus as Status
import io.github.a91453.railwaygame.KansaiWave3BTTSRisk as Risk
import io.github.a91453.railwaygame.KansaiWave3BTraction as Traction
import io.github.a91453.railwaygame.KansaiWave3BWiringProblem as Problem
import io.github.a91453.railwaygame.KansaiWave3BWiringSpec as Spec

/*
 * Decision 2113: the second Kansai wiring batch, row by row the same as iOS's
 * (Sources/GamePresentation/KansaiWave3BWiringSpec.swift, decision 1381): the Osaka Metro
 * Chuo (C), Yotsubashi (Y), Sakaisuji (K) and Sennichimae (S) Lines, with the Kintetsu
 * Namba and Nara Line and the two Hanshin lines they meet at Namba, Tsuruhashi, Kujo and
 * Umeda.
 *
 * Where each line's rows come from (KansaiWave3BLineSource):
 *
 * - the Chuo Line is the `3B` block of decision 1369's contract
 *   (tools/kansai-map/kansai_wave3_spec.json) and the Yotsubashi Line its `3C` block, row
 *   for row;
 * - the Kintetsu and Hanshin lines are on sale already (decision 1333): their rows are
 *   those of tools/kansai-map/kansai_lines.json, and what a Japanese voice is given is
 *   what iOS's announcer says today;
 * - the Sakaisuji and Sennichimae Lines are in neither yet: their rows are written in the
 *   spec from the operator's station numbering, and wait for the contract to take them.
 *
 * With them: the stations that are one station (KansaiWave3BJoin), the level declarations
 * the purchase will need (KansaiWave3BTrackLevels), the Sakaisuji Line's running through
 * onto Hankyu's track (SakaisujiHankyuThroughContract), the stations of Namba
 * (NambaComplexInterchangeSpec), the stations that must stay apart
 * (KansaiWave3BStationBoundaryChecker) and the Japanese readings
 * (KansaiWave3BPronunciationOverrides).
 *
 * Data and checks only, on iOS too: nothing here lays track, sells a line, changes a map
 * pack or a save, and no screen reads it. KansaiWave3BWiringSpecTest reads the Swift file
 * and holds this one to it, so change the two together.
 */

/** How likely a station name is to be misread by a Japanese voice. */
internal enum class KansaiWave3BTTSRisk(val rawValue: String) {
    LOW("低"),
    MEDIUM("中"),
    HIGH("高"),
}

/**
 * Whom a station row belongs to (decision 1369 §1): a station this batch builds, one the
 * map already has, or one another row builds.
 */
internal enum class KansaiWave3BStationStatus(val rawValue: String) {
    NEW("new"),
    EXISTING("existing"),
    SHARED("shared"),
}

/** Where a line or a station stands today. */
internal enum class KansaiWave3BStanding {
    /** On a line the map sells. */
    ON_SALE,

    /** On a line of this batch. */
    THIS_BATCH,

    /** On a line another wave of decision 1369's contract plans. */
    OTHER_WAVE,

    /** On a railway the map does not have. */
    NOT_ON_MAP,
}

/**
 * The parts of the keys these tables are written in: a line `system:id`, a station body
 * `operator|name`, a row `system:id|code` and a level key `system:id|name`.
 */
internal object KansaiWave3BKey {
    /** What stands before the first [before] of [key]; [key] where it has none. */
    fun head(key: String, before: Char): String = key.substringBefore(before)

    /** What stands after the first [after] of [key]; [key] where it has none. */
    fun tail(key: String, after: Char): String = key.substringAfter(after)

    /** The railway system of a line, a row or a level key. */
    fun system(of: String): String = head(head(of, before = '|'), before = ':')

    /** The line of a row or a level key. */
    fun line(of: String): String = head(of, before = '|')

    /** The operator of a station body. */
    fun bodyOperator(of: String): String = head(of, before = '|')

    /** The station name of a station body or a level key, the code of a row. */
    fun name(of: String): String = tail(of, after = '|')
}

/** What a line's trains run on: the gauge and how they take their power. */
internal data class KansaiWave3BTraction(
    val gaugeMillimetres: Int,
    /** Direct current, in volts. */
    val volts: Int,
    val collection: Collection,
) {
    enum class Collection(val rawValue: String) {
        OVERHEAD_WIRE("overhead"),
        THIRD_RAIL("third rail"),
    }

    /** As `tools/kansai-map/kansai_lines.json` writes it: `DC 1500 V overhead`. */
    val electrification: String get() = "DC $volts V ${collection.rawValue}"

    companion object {
        /**
         * Standard gauge under a 1,500 V wire: Hankyu, Hanshin, Kintetsu, and of Osaka
         * Metro's lines here only the Sakaisuji Line, built to run onto Hankyu's.
         */
        val OVERHEAD1500 = Traction(gaugeMillimetres = 1435, volts = 1500, collection = Collection.OVERHEAD_WIRE)

        /** Standard gauge beside a 750 V third rail: Osaka Metro's other lines. */
        val THIRD_RAIL750 = Traction(gaugeMillimetres = 1435, volts = 750, collection = Collection.THIRD_RAIL)

        /** Each line of the batch and each line they meet. */
        val BY_LINE: Map<String, Traction> = mapOf(
            "osakametro:M" to THIRD_RAIL750,
            "osakametro:T" to THIRD_RAIL750,
            "osakametro:C" to THIRD_RAIL750,
            "osakametro:Y" to THIRD_RAIL750,
            "osakametro:S" to THIRD_RAIL750,
            "osakametro:K" to OVERHEAD1500,
            "hankyu:HK" to OVERHEAD1500,
            "hanshin:HS" to OVERHEAD1500,
            "hanshin:HSN" to OVERHEAD1500,
            "kintetsu:A" to OVERHEAD1500,
        )
    }
}

/** Where a line's rows are read from. */
internal sealed interface KansaiWave3BLineSource {
    /** Decision 1369's contract, in its block [block]. */
    data class Contract(val block: String) : KansaiWave3BLineSource

    /** The line is on sale: `tools/kansai-map/kansai_lines.json`. */
    data object OnSale : KansaiWave3BLineSource

    /** Neither has it yet: written here. */
    data object WrittenHere : KansaiWave3BLineSource
}

/** One station of a line. */
internal data class KansaiWave3BStation(
    /** The operator's station number. */
    val code: String,
    /** The Traditional Chinese name, also the station's voice key. */
    val zhKey: String,
    val jaName: String,
    val enName: String,
    /** The reading in hiragana (the long-vowel mark allowed). */
    val hiraganaReading: String,
    val ttsRisk: Risk,
    /** The station body, `<operator>|<zhKey>`: rows with one key are one station. */
    val canonicalStationKey: String,
    val status: Status,
    /**
     * What a Japanese voice is given where it is neither the name nor the reading as
     * written: Cosmosquare's reading though its risk is low, and Naruo's with the pause
     * the announcer already speaks.
     */
    val spokenJa: String? = null,
) {
    /**
     * What a Japanese voice is given: the reading where the name is at risk, the name
     * itself otherwise (the contract's `writtenText_ja`).
     */
    val writtenTextJa: String get() = spokenJa ?: if (ttsRisk == Risk.LOW) jaName else hiraganaReading
}

/** A line of the batch, its stations in order. */
internal data class KansaiWave3BLine(
    val id: String,
    val zhName: String,
    val source: KansaiWave3BLineSource,
    val traction: Traction,
    val stations: List<Station>,
) {
    /** Its railway system: `osakametro` of `osakametro:C`. */
    val system: String get() = KansaiWave3BKey.system(of = id)

    /** `<line>|<code>`, a row's reference. */
    fun row(station: Station): String = "$id|${station.code}"

    /** `<line>|<zhKey>`, the key of [Level.DECLARED]. */
    fun levelKey(station: Station): String = "$id|${station.zhKey}"
}

internal object KansaiWave3BWiringSpec {
    /** The contract's `3B` block. */
    val CHUO = KansaiWave3BLine(
        id = "osakametro:C", zhName = "中央線",
        source = KansaiWave3BLineSource.Contract(block = "3B"), traction = Traction.THIRD_RAIL750,
        stations = listOf(
            Station("C09", "夢洲", "夢洲", "Yumeshima", "ゆめしま", Risk.HIGH, "osakametro|夢洲", Status.NEW),
            Station("C10", "宇宙廣場", "コスモスクエア", "Cosmosquare", "こすもすくえあ", Risk.LOW, "osakametro|宇宙廣場", Status.NEW, spokenJa = "こすもすくえあ"),
            Station("C11", "大阪港", "大阪港", "Osakako", "おおさかこう", Risk.HIGH, "osakametro|大阪港", Status.NEW),
            Station("C12", "朝潮橋", "朝潮橋", "Asashiobashi", "あさしおばし", Risk.MEDIUM, "osakametro|朝潮橋", Status.NEW),
            Station("C13", "弁天町", "弁天町", "Bentencho", "べんてんちょう", Risk.MEDIUM, "osakametro|弁天町", Status.NEW),
            Station("C14", "九條", "九条", "Kujo", "くじょう", Risk.MEDIUM, "osakametro|九條", Status.NEW),
            Station("C15", "阿波座", "阿波座", "Awaza", "あわざ", Risk.HIGH, "osakametro|阿波座", Status.NEW),
            Station("C16", "本町", "本町", "Hommachi", "ほんまち", Risk.HIGH, "osakametro|本町", Status.EXISTING),
            Station("C17", "堺筋本町", "堺筋本町", "Sakaisuji-Hommachi", "さかいすじほんまち", Risk.HIGH, "osakametro|堺筋本町", Status.NEW),
            Station("C18", "谷町四丁目", "谷町四丁目", "Tanimachi 4-chome", "たにまちよんちょうめ", Risk.HIGH, "osakametro|谷町四丁目", Status.NEW),
            Station("C19", "森之宮", "森ノ宮", "Morinomiya", "もりのみや", Risk.LOW, "osakametro|森之宮", Status.NEW),
            Station("C20", "綠橋", "緑橋", "Midoribashi", "みどりばし", Risk.MEDIUM, "osakametro|綠橋", Status.NEW),
            Station("C21", "深江橋", "深江橋", "Fukaebashi", "ふかえばし", Risk.MEDIUM, "osakametro|深江橋", Status.NEW),
            Station("C22", "高井田", "高井田", "Takaida", "たかいだ", Risk.MEDIUM, "osakametro|高井田", Status.NEW),
            Station("C23", "長田", "長田", "Nagata", "ながた", Risk.HIGH, "osakametro|長田", Status.NEW),
        ),
    )

    /** The contract's `3C` block. */
    val YOTSUBASHI = KansaiWave3BLine(
        id = "osakametro:Y", zhName = "四橋線",
        source = KansaiWave3BLineSource.Contract(block = "3C"), traction = Traction.THIRD_RAIL750,
        stations = listOf(
            Station("Y11", "西梅田", "西梅田", "Nishi-Umeda", "にしうめだ", Risk.MEDIUM, "osakametro|西梅田", Status.NEW),
            Station("Y12", "肥後橋", "肥後橋", "Higobashi", "ひごばし", Risk.HIGH, "osakametro|肥後橋", Status.NEW),
            Station("Y13", "本町", "本町", "Hommachi", "ほんまち", Risk.HIGH, "osakametro|本町", Status.EXISTING),
            Station("Y14", "四橋", "四ツ橋", "Yotsubashi", "よつばし", Risk.HIGH, "osakametro|四橋", Status.NEW),
            Station("Y15", "難波", "なんば", "Namba", "なんば", Risk.LOW, "osakametro|難波", Status.EXISTING),
            Station("Y16", "大國町", "大国町", "Daikokucho", "だいこくちょう", Risk.LOW, "osakametro|大國町", Status.EXISTING),
            Station("Y17", "花園町", "花園町", "Hanazonocho", "はなぞのちょう", Risk.HIGH, "osakametro|花園町", Status.NEW),
            Station("Y18", "岸里", "岸里", "Kishinosato", "きしのさと", Risk.HIGH, "osakametro|岸里", Status.NEW),
            Station("Y19", "玉出", "玉出", "Tamade", "たまで", Risk.HIGH, "osakametro|玉出", Status.NEW),
            Station("Y20", "北加賀屋", "北加賀屋", "Kitakagaya", "きたかがや", Risk.MEDIUM, "osakametro|北加賀屋", Status.NEW),
            Station("Y21", "住之江公園", "住之江公園", "Suminoekoen", "すみのえこうえん", Risk.MEDIUM, "osakametro|住之江公園", Status.NEW),
        ),
    )

    /**
     * Written here. Tenjimbashisuji 6-chome, Minami-morimachi, Sakaisuji-Hommachi and
     * Dobutsuen-mae bear the names and readings the contract gives them on the lines it
     * has.
     */
    val SAKAISUJI = KansaiWave3BLine(
        id = "osakametro:K", zhName = "堺筋線",
        source = KansaiWave3BLineSource.WrittenHere, traction = Traction.OVERHEAD1500,
        stations = listOf(
            Station("K11", "天神橋筋六丁目", "天神橋筋六丁目", "Tenjimbashisuji 6-chome", "てんじんばしすじろくちょうめ", Risk.HIGH, "osakametro|天神橋筋六丁目", Status.SHARED),
            Station("K12", "扇町", "扇町", "Ogimachi", "おうぎまち", Risk.MEDIUM, "osakametro|扇町", Status.NEW),
            Station("K13", "南森町", "南森町", "Minami-morimachi", "みなみもりまち", Risk.MEDIUM, "osakametro|南森町", Status.SHARED),
            Station("K14", "北濱", "北浜", "Kitahama", "きたはま", Risk.LOW, "osakametro|北濱", Status.NEW),
            Station("K15", "堺筋本町", "堺筋本町", "Sakaisuji-Hommachi", "さかいすじほんまち", Risk.HIGH, "osakametro|堺筋本町", Status.SHARED),
            Station("K16", "長堀橋", "長堀橋", "Nagahoribashi", "ながほりばし", Risk.MEDIUM, "osakametro|長堀橋", Status.NEW),
            Station("K17", "日本橋", "日本橋", "Nippombashi", "にっぽんばし", Risk.HIGH, "osakametro|日本橋", Status.NEW),
            Station("K18", "惠美須町", "恵美須町", "Ebisucho", "えびすちょう", Risk.HIGH, "osakametro|惠美須町", Status.NEW),
            Station("K19", "動物園前", "動物園前", "Dobutsuen-mae", "どうぶつえんまえ", Risk.LOW, "osakametro|動物園前", Status.EXISTING),
            Station("K20", "天下茶屋", "天下茶屋", "Tengachaya", "てんがちゃや", Risk.HIGH, "osakametro|天下茶屋", Status.NEW),
        ),
    )

    /**
     * Written here. Awaza, Namba and Tanimachi 9-chome bear the names and readings the
     * contract gives them on the lines it has.
     */
    val SENNICHIMAE = KansaiWave3BLine(
        id = "osakametro:S", zhName = "千日前線",
        source = KansaiWave3BLineSource.WrittenHere, traction = Traction.THIRD_RAIL750,
        stations = listOf(
            Station("S11", "野田阪神", "野田阪神", "Nodahanshin", "のだはんしん", Risk.MEDIUM, "osakametro|野田阪神", Status.NEW),
            Station("S12", "玉川", "玉川", "Tamagawa", "たまがわ", Risk.MEDIUM, "osakametro|玉川", Status.NEW),
            Station("S13", "阿波座", "阿波座", "Awaza", "あわざ", Risk.HIGH, "osakametro|阿波座", Status.SHARED),
            Station("S14", "西長堀", "西長堀", "Nishi-Nagahori", "にしながほり", Risk.MEDIUM, "osakametro|西長堀", Status.NEW),
            Station("S15", "櫻川", "桜川", "Sakuragawa", "さくらがわ", Risk.LOW, "osakametro|櫻川", Status.NEW),
            Station("S16", "難波", "なんば", "Namba", "なんば", Risk.LOW, "osakametro|難波", Status.EXISTING),
            Station("S17", "日本橋", "日本橋", "Nippombashi", "にっぽんばし", Risk.HIGH, "osakametro|日本橋", Status.SHARED),
            Station("S18", "谷町九丁目", "谷町九丁目", "Tanimachi 9-chome", "たにまちきゅうちょうめ", Risk.MEDIUM, "osakametro|谷町九丁目", Status.SHARED),
            Station("S19", "鶴橋", "鶴橋", "Tsuruhashi", "つるはし", Risk.MEDIUM, "osakametro|鶴橋", Status.NEW),
            Station("S20", "今里", "今里", "Imazato", "いまざと", Risk.MEDIUM, "osakametro|今里", Status.NEW),
            Station("S21", "新深江", "新深江", "Shin-Fukae", "しんふかえ", Risk.MEDIUM, "osakametro|新深江", Status.NEW),
            Station("S22", "小路", "小路", "Shoji", "しょうじ", Risk.HIGH, "osakametro|小路", Status.NEW),
            Station("S23", "北巽", "北巽", "Kita-Tatsumi", "きたたつみ", Risk.HIGH, "osakametro|北巽", Status.NEW),
            Station("S24", "南巽", "南巽", "Minami-Tatsumi", "みなみたつみ", Risk.HIGH, "osakametro|南巽", Status.NEW),
        ),
    )

    /**
     * On sale (decision 1333), `kintetsu:A` in the game: Osaka-Namba to Kintetsu-Nara,
     * through the Ikoma Tunnel between Ishikiri and Ikoma.
     */
    val KINTETSU_NAMBA_NARA = KansaiWave3BLine(
        id = "kintetsu:A", zhName = "近鐵難波・奈良線",
        source = KansaiWave3BLineSource.OnSale, traction = Traction.OVERHEAD1500,
        stations = listOf(
            Station("A01", "大阪難波", "大阪難波", "Osaka-Namba", "おおさかなんば", Risk.LOW, "kintetsu|大阪難波", Status.EXISTING),
            Station("A02", "近鐵日本橋", "近鉄日本橋", "Kintetsu-Nippombashi", "きんてつにっぽんばし", Risk.HIGH, "kintetsu|近鐵日本橋", Status.EXISTING),
            Station("A03", "大阪上本町", "大阪上本町", "Osaka-Uehommachi", "おおさかうえほんまち", Risk.HIGH, "kintetsu|大阪上本町", Status.EXISTING),
            Station("A04", "鶴橋", "鶴橋", "Tsuruhashi", "つるはし", Risk.MEDIUM, "kintetsu|鶴橋", Status.EXISTING),
            Station("A05", "今里", "今里", "Imazato", "いまざと", Risk.MEDIUM, "kintetsu|今里", Status.EXISTING),
            Station("A06", "布施", "布施", "Fuse", "ふせ", Risk.MEDIUM, "kintetsu|布施", Status.EXISTING),
            Station("A07", "河內永和", "河内永和", "Kawachi-Eiwa", "かわちえいわ", Risk.MEDIUM, "kintetsu|河內永和", Status.EXISTING),
            Station("A08", "河內小阪", "河内小阪", "Kawachi-Kosaka", "かわちこさか", Risk.HIGH, "kintetsu|河內小阪", Status.EXISTING),
            Station("A09", "八戶之里", "八戸ノ里", "Yaenosato", "やえのさと", Risk.HIGH, "kintetsu|八戶之里", Status.EXISTING),
            Station("A10", "若江岩田", "若江岩田", "Wakae-Iwata", "わかえいわた", Risk.LOW, "kintetsu|若江岩田", Status.EXISTING),
            Station("A11", "河內花園", "河内花園", "Kawachi-Hanazono", "かわちはなぞの", Risk.MEDIUM, "kintetsu|河內花園", Status.EXISTING),
            Station("A12", "東花園", "東花園", "Higashi-Hanazono", "ひがしはなぞの", Risk.LOW, "kintetsu|東花園", Status.EXISTING),
            Station("A13", "瓢簞山", "瓢箪山", "Hyotan-yama", "ひょうたんやま", Risk.HIGH, "kintetsu|瓢簞山", Status.EXISTING),
            Station("A14", "枚岡", "枚岡", "Hiraoka", "ひらおか", Risk.HIGH, "kintetsu|枚岡", Status.EXISTING),
            Station("A15", "額田", "額田", "Nukata", "ぬかた", Risk.HIGH, "kintetsu|額田", Status.EXISTING),
            Station("A16", "石切", "石切", "Ishikiri", "いしきり", Risk.MEDIUM, "kintetsu|石切", Status.EXISTING),
            Station("A17", "生駒", "生駒", "Ikoma", "いこま", Risk.LOW, "kintetsu|生駒", Status.EXISTING),
            Station("A18", "東生駒", "東生駒", "Higashi-Ikoma", "ひがしいこま", Risk.LOW, "kintetsu|東生駒", Status.EXISTING),
            Station("A19", "富雄", "富雄", "Tomio", "とみお", Risk.MEDIUM, "kintetsu|富雄", Status.EXISTING),
            Station("A20", "學園前", "学園前", "Gakuenmae", "がくえんまえ", Risk.LOW, "kintetsu|學園前", Status.EXISTING),
            Station("A21", "菖蒲池", "菖蒲池", "Ayameike", "あやめいけ", Risk.HIGH, "kintetsu|菖蒲池", Status.EXISTING),
            Station("A26", "大和西大寺", "大和西大寺", "Yamato-Saidaiji", "やまとさいだいじ", Risk.MEDIUM, "kintetsu|大和西大寺", Status.EXISTING),
            Station("A27", "新大宮", "新大宮", "Shin-Omiya", "しんおおみや", Risk.MEDIUM, "kintetsu|新大宮", Status.EXISTING),
            Station("A28", "近鐵奈良", "近鉄奈良", "Kintetsu-Nara", "きんてつなら", Risk.LOW, "kintetsu|近鐵奈良", Status.EXISTING),
        ),
    )

    /** On sale (decision 1333): Osaka-Umeda to Motomachi. */
    val HANSHIN_MAIN = KansaiWave3BLine(
        id = "hanshin:HS", zhName = "阪神本線",
        source = KansaiWave3BLineSource.OnSale, traction = Traction.OVERHEAD1500,
        stations = listOf(
            Station("HS01", "大阪梅田", "大阪梅田", "Osaka-Umeda", "おおさかうめだ", Risk.LOW, "hanshin|大阪梅田", Status.EXISTING),
            Station("HS02", "福島", "福島", "Fukushima", "ふくしま", Risk.LOW, "hanshin|福島", Status.EXISTING),
            Station("HS03", "野田", "野田", "Noda", "のだ", Risk.LOW, "hanshin|野田", Status.EXISTING),
            Station("HS04", "淀川", "淀川", "Yodogawa", "よどがわ", Risk.LOW, "hanshin|淀川", Status.EXISTING),
            Station("HS05", "姬島", "姫島", "Himejima", "ひめじま", Risk.MEDIUM, "hanshin|姬島", Status.EXISTING),
            Station("HS06", "千船", "千船", "Chibune", "ちぶね", Risk.HIGH, "hanshin|千船", Status.EXISTING),
            Station("HS07", "杭瀨", "杭瀬", "Kuise", "くいせ", Risk.HIGH, "hanshin|杭瀨", Status.EXISTING),
            Station("HS08", "大物", "大物", "Daimotsu", "だいもつ", Risk.HIGH, "hanshin|大物", Status.EXISTING),
            Station("HS09", "尼崎", "尼崎", "Amagasaki", "あまがさき", Risk.LOW, "hanshin|尼崎", Status.EXISTING),
            Station("HS10", "出屋敷", "出屋敷", "Deyashiki", "でやしき", Risk.HIGH, "hanshin|出屋敷", Status.EXISTING),
            Station("HS11", "尼崎泳池前", "尼崎センタープール前", "Amagasaki-Centerpool-Mae", "あまがさきせんたーぷーるまえ", Risk.MEDIUM, "hanshin|尼崎泳池前", Status.EXISTING),
            Station("HS12", "武庫川", "武庫川", "Mukogawa", "むこがわ", Risk.MEDIUM, "hanshin|武庫川", Status.EXISTING),
            Station(
                "HS13", "鳴尾・武庫川女子大前", "鳴尾・武庫川女子大前", "Naruo-Mukogawajoshidai-Mae", "なるおむこがわじょしだいまえ", Risk.HIGH,
                "hanshin|鳴尾・武庫川女子大前", Status.EXISTING, spokenJa = "なるお・むこがわじょしだいまえ",
            ),
            Station("HS14", "甲子園", "甲子園", "Koshien", "こうしえん", Risk.MEDIUM, "hanshin|甲子園", Status.EXISTING),
            Station("HS15", "久壽川", "久寿川", "Kusugawa", "くすがわ", Risk.HIGH, "hanshin|久壽川", Status.EXISTING),
            Station("HS16", "今津", "今津", "Imazu", "いまづ", Risk.MEDIUM, "hanshin|今津", Status.EXISTING),
            Station("HS17", "西宮", "西宮", "Nishinomiya", "にしのみや", Risk.LOW, "hanshin|西宮", Status.EXISTING),
            Station("HS18", "香櫨園", "香櫨園", "Koroen", "こうろえん", Risk.HIGH, "hanshin|香櫨園", Status.EXISTING),
            Station("HS19", "打出", "打出", "Uchide", "うちで", Risk.HIGH, "hanshin|打出", Status.EXISTING),
            Station("HS20", "蘆屋", "芦屋", "Ashiya", "あしや", Risk.LOW, "hanshin|蘆屋", Status.EXISTING),
            Station("HS21", "深江", "深江", "Fukae", "ふかえ", Risk.LOW, "hanshin|深江", Status.EXISTING),
            Station("HS22", "青木", "青木", "Ogi", "おおぎ", Risk.HIGH, "hanshin|青木", Status.EXISTING),
            Station("HS23", "魚崎", "魚崎", "Uozaki", "うおざき", Risk.MEDIUM, "hanshin|魚崎", Status.EXISTING),
            Station("HS24", "住吉", "住吉", "Sumiyoshi", "すみよし", Risk.LOW, "hanshin|住吉", Status.EXISTING),
            Station("HS25", "御影", "御影", "Mikage", "みかげ", Risk.MEDIUM, "hanshin|御影", Status.EXISTING),
            Station("HS26", "石屋川", "石屋川", "Ishiyagawa", "いしやがわ", Risk.MEDIUM, "hanshin|石屋川", Status.EXISTING),
            Station("HS27", "新在家", "新在家", "Shinzaike", "しんざいけ", Risk.MEDIUM, "hanshin|新在家", Status.EXISTING),
            Station("HS28", "大石", "大石", "Oishi", "おおいし", Risk.LOW, "hanshin|大石", Status.EXISTING),
            Station("HS29", "西灘", "西灘", "Nishinada", "にしなだ", Risk.LOW, "hanshin|西灘", Status.EXISTING),
            Station("HS30", "岩屋", "岩屋", "Iwaya", "いわや", Risk.LOW, "hanshin|岩屋", Status.EXISTING),
            Station("HS31", "春日野道", "春日野道", "Kasuganomichi", "かすがのみち", Risk.MEDIUM, "hanshin|春日野道", Status.EXISTING),
            Station("HS32", "神戶三宮", "神戸三宮", "Kobe-Sannomiya", "こうべさんのみや", Risk.LOW, "hanshin|神戶三宮", Status.EXISTING),
            Station("HS33", "元町", "元町", "Motomachi", "もとまち", Risk.LOW, "hanshin|元町", Status.EXISTING),
        ),
    )

    /**
     * On sale (decision 1333), `hanshin:HSN` in the game: Amagasaki to Osaka-Namba, where
     * its trains run on onto Kintetsu's track.
     */
    val HANSHIN_NAMBA = KansaiWave3BLine(
        id = "hanshin:HSN", zhName = "阪神難波線",
        source = KansaiWave3BLineSource.OnSale, traction = Traction.OVERHEAD1500,
        stations = listOf(
            Station("HS09", "尼崎", "尼崎", "Amagasaki", "あまがさき", Risk.LOW, "hanshin|尼崎", Status.EXISTING),
            Station("HS08", "大物", "大物", "Daimotsu", "だいもつ", Risk.HIGH, "hanshin|大物", Status.EXISTING),
            Station("HS49", "出來島", "出来島", "Dekijima", "できじま", Risk.HIGH, "hanshin|出來島", Status.EXISTING),
            Station("HS48", "福", "福", "Fuku", "ふく", Risk.MEDIUM, "hanshin|福", Status.EXISTING),
            Station("HS47", "傳法", "伝法", "Dempo", "でんぽう", Risk.HIGH, "hanshin|傳法", Status.EXISTING),
            Station("HS46", "千鳥橋", "千鳥橋", "Chidoribashi", "ちどりばし", Risk.LOW, "hanshin|千鳥橋", Status.EXISTING),
            Station("HS45", "西九條", "西九条", "Nishikujo", "にしくじょう", Risk.LOW, "hanshin|西九條", Status.EXISTING),
            Station("HS44", "九條", "九条", "Kujo", "くじょう", Risk.MEDIUM, "hanshin|九條", Status.EXISTING),
            Station("HS43", "巨蛋前", "ドーム前", "Dome-mae", "どーむまえ", Risk.MEDIUM, "hanshin|巨蛋前", Status.EXISTING),
            Station("HS42", "櫻川", "桜川", "Sakuragawa", "さくらがわ", Risk.LOW, "hanshin|櫻川", Status.EXISTING),
            Station("HS41", "大阪難波", "大阪難波", "Osaka-Namba", "おおさかなんば", Risk.LOW, "hanshin|大阪難波", Status.EXISTING),
        ),
    )

    /** The batch's lines, the game's line ids: seven, Hanshin's route being two of them. */
    val LINES: List<KansaiWave3BLine> =
        listOf(CHUO, YOTSUBASHI, SAKAISUJI, SENNICHIMAE, KINTETSU_NAMBA_NARA, HANSHIN_MAIN, HANSHIN_NAMBA)

    /** The six routes, each by its line ids. */
    val ROUTES: List<List<String>> = listOf(
        listOf("osakametro:C"), listOf("osakametro:Y"), listOf("osakametro:K"), listOf("osakametro:S"),
        listOf("kintetsu:A"), listOf("hanshin:HS", "hanshin:HSN"),
    )

    /**
     * 118 rows: 38 on stations the batch builds, 74 on stations the map has (the three
     * lines on sale and the Midosuji Line's), 6 on a station another row builds.
     */
    const val EXPECTED_ROWS = 118
    const val EXPECTED_NEW_STATIONS = 38
    val EXPECTED_NEW_BY_LINE: Map<String, Int> = mapOf(
        "osakametro:C" to 14, "osakametro:Y" to 8, "osakametro:K" to 6, "osakametro:S" to 10,
        "kintetsu:A" to 0, "hanshin:HS" to 0, "hanshin:HSN" to 0,
    )

    /**
     * Stations the batch builds when it is wired before the Tanimachi Line: the 38 and
     * the three that line would have built (Tenjimbashisuji 6-chome, Minami-morimachi,
     * Tanimachi 9-chome).
     */
    const val EXPECTED_FIRST_BUILT = 41

    /**
     * How near a station of the company's a line's first stop takes it as its own (iOS's
     * `RealLineAcquisition.junctionReach`), in metres.
     */
    const val JUNCTION_REACH_METRES = 450
}

// Joins

/** Rows that are one station body. */
internal data class KansaiWave3BJoin(
    val canonicalStationKey: String,
    /** `<line>|<code>` of every row, the batch's and the other lines'. */
    val members: List<String>,
    val kind: Kind,
    /**
     * Whether the contract's `shared` lists it. Where it does, its members there are these
     * without the rows of the lines written here.
     */
    val inContract: Boolean,
) {
    enum class Kind {
        /** The station is on a line the map already sells: the batch's rows are `existing`. */
        EXISTING_LINE,

        /** Rows of the batch: one builds it, the others reuse it. */
        WITHIN_BATCH,

        /** A row of another wave's line builds it (the Tanimachi Line); the batch's rows reuse it. */
        OTHER_WAVE,

        /**
         * A row of the batch builds and counts it; another wave's row reuses it (Tanimachi
         * 4-chome, the contract's C18).
         */
        COUNTED_HERE,
    }

    companion object {
        val WAVE3_B: List<KansaiWave3BJoin> = listOf(
            KansaiWave3BJoin("osakametro|本町", listOf("osakametro:M|M18", "osakametro:C|C16", "osakametro:Y|Y13"), Kind.EXISTING_LINE, inContract = true),
            KansaiWave3BJoin("osakametro|難波", listOf("osakametro:M|M20", "osakametro:Y|Y15", "osakametro:S|S16"), Kind.EXISTING_LINE, inContract = true),
            KansaiWave3BJoin("osakametro|大國町", listOf("osakametro:M|M21", "osakametro:Y|Y16"), Kind.EXISTING_LINE, inContract = true),
            KansaiWave3BJoin("osakametro|谷町四丁目", listOf("osakametro:T|T23", "osakametro:C|C18"), Kind.COUNTED_HERE, inContract = true),
            KansaiWave3BJoin("osakametro|堺筋本町", listOf("osakametro:C|C17", "osakametro:K|K15"), Kind.WITHIN_BATCH, inContract = false),
            KansaiWave3BJoin("osakametro|阿波座", listOf("osakametro:C|C15", "osakametro:S|S13"), Kind.WITHIN_BATCH, inContract = false),
            KansaiWave3BJoin("osakametro|日本橋", listOf("osakametro:K|K17", "osakametro:S|S17"), Kind.WITHIN_BATCH, inContract = false),
            KansaiWave3BJoin("osakametro|天神橋筋六丁目", listOf("osakametro:T|T18", "osakametro:K|K11"), Kind.OTHER_WAVE, inContract = false),
            KansaiWave3BJoin("osakametro|南森町", listOf("osakametro:T|T21", "osakametro:K|K13"), Kind.OTHER_WAVE, inContract = false),
            KansaiWave3BJoin("osakametro|谷町九丁目", listOf("osakametro:T|T25", "osakametro:S|S18"), Kind.OTHER_WAVE, inContract = false),
            KansaiWave3BJoin("osakametro|動物園前", listOf("osakametro:M|M22", "osakametro:K|K19"), Kind.EXISTING_LINE, inContract = false),
            // Hanshin's two lines share Amagasaki and Daimotsu (decision 1333).
            KansaiWave3BJoin("hanshin|尼崎", listOf("hanshin:HS|HS09", "hanshin:HSN|HS09"), Kind.EXISTING_LINE, inContract = false),
            KansaiWave3BJoin("hanshin|大物", listOf("hanshin:HS|HS08", "hanshin:HSN|HS08"), Kind.EXISTING_LINE, inContract = false),
        )
    }
}

// Levels

/** A level and tier as [Level.DECLARED] holds them. */
internal data class KansaiWave3BLevel(val level: Level, val tier: Int)

/** Of two lines' platforms at one station, which stands under the other. */
internal data class KansaiWave3BLevelOrder(
    val station: String,
    /** The level keys, `<line>|<zhKey>`. */
    val lower: String,
    val upper: String,
) {
    companion object {
        val WAVE3_B: List<KansaiWave3BLevelOrder> = listOf(
            // Tsuruhashi's three levels: the Sennichimae Line under the
            // ground, Kintetsu on its viaduct, the Loop Line across over it.
            KansaiWave3BLevelOrder(station = "鶴橋", lower = "osakametro:S|鶴橋", upper = "kintetsu:A|鶴橋"),
            KansaiWave3BLevelOrder(station = "鶴橋", lower = "kintetsu:A|鶴橋", upper = "jrwest:O|鶴橋"),
            // Kujo: Hanshin's tunnel under the Chuo Line's viaduct.
            KansaiWave3BLevelOrder(station = "九條", lower = "hanshin:HSN|九條", upper = "osakametro:C|九條"),
            // Hommachi: the Chuo Line under the Midosuji and Yotsubashi Lines.
            KansaiWave3BLevelOrder(station = "本町", lower = "osakametro:C|本町", upper = "osakametro:M|本町"),
            KansaiWave3BLevelOrder(station = "本町", lower = "osakametro:C|本町", upper = "osakametro:Y|本町"),
            KansaiWave3BLevelOrder(station = "谷町四丁目", lower = "osakametro:C|谷町四丁目", upper = "osakametro:T|谷町四丁目"),
            KansaiWave3BLevelOrder(station = "弁天町", lower = "jrwest:O|弁天町", upper = "osakametro:C|弁天町"),
            KansaiWave3BLevelOrder(station = "森之宮", lower = "osakametro:C|森之宮", upper = "jrwest:O|森之宮"),
            KansaiWave3BLevelOrder(station = "日本橋", lower = "osakametro:S|日本橋", upper = "osakametro:K|日本橋"),
            // Namba: the Sennichimae Line crosses under the two lines that run
            // north and south.
            KansaiWave3BLevelOrder(station = "難波", lower = "osakametro:S|難波", upper = "osakametro:M|難波"),
            KansaiWave3BLevelOrder(station = "難波", lower = "osakametro:S|難波", upper = "osakametro:Y|難波"),
        )
    }
}

/**
 * The level declarations the batch's wiring adds to
 * [Level.DECLARED], and the line-station pairs it leaves out. A tier
 * is an order among lines on one level, not a depth: every tier under the ground waits
 * for a survey (decision 1369 §3).
 */
internal object KansaiWave3BTrackLevels {
    /** The contract's `trackLevels` of the Chuo and Yotsubashi Lines. */
    val CONTRACTED: Map<String, KansaiWave3BLevel> = mapOf(
        "osakametro:C|弁天町" to KansaiWave3BLevel(Level.ELEVATED, 1),
        "osakametro:C|本町" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:C|谷町四丁目" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:C|森之宮" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:Y|本町" to KansaiWave3BLevel(Level.UNDERGROUND, 1),
        "osakametro:Y|西梅田" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:Y|難波" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
    )

    /** The contract's `trackLevels` of lines outside the batch whose stations the batch's stand against. */
    val NEIGHBOURS: Map<String, KansaiWave3BLevel> = mapOf(
        "osakametro:M|本町" to KansaiWave3BLevel(Level.UNDERGROUND, 1),
        "osakametro:T|谷町四丁目" to KansaiWave3BLevel(Level.UNDERGROUND, 1),
        "osakametro:T|東梅田" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "jrwest:HZ|北新地" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "jrwest:O|弁天町" to KansaiWave3BLevel(Level.ELEVATED, 0),
        "jrwest:O|森之宮" to KansaiWave3BLevel(Level.ELEVATED, 0),
    )

    /** Written here, for the lines the contract does not have and the stations their boundaries rely on. */
    val PROPOSED: Map<String, KansaiWave3BLevel> = mapOf(
        // The Sennichimae Line crosses under the Midosuji and Yotsubashi
        // Lines at Namba and under the Sakaisuji Line at Nippombashi.
        "osakametro:S|難波" to KansaiWave3BLevel(Level.UNDERGROUND, -1),
        "osakametro:K|日本橋" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:S|日本橋" to KansaiWave3BLevel(Level.UNDERGROUND, -1),
        // Under Kintetsu's and the Loop Line's viaducts at Tsuruhashi.
        "osakametro:S|鶴橋" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        // Kujo: the Chuo Line is on its viaduct, Hanshin under the ground.
        "osakametro:C|九條" to KansaiWave3BLevel(Level.ELEVATED, 0),
        "hanshin:HSN|九條" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        // Nodahanshin, the Sennichimae Line's first stop, stands beside
        // Hanshin's Noda on its viaduct and JR's Ebie in its tunnel.
        "osakametro:S|野田阪神" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "hanshin:HS|野田" to KansaiWave3BLevel(Level.ELEVATED, 0),
        "jrwest:HZ|海老江" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "osakametro:K|天下茶屋" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        // Sannomiya: Hanshin under the ground, Hankyu and JR on viaducts.
        "hanshin:HS|神戶三宮" to KansaiWave3BLevel(Level.UNDERGROUND, 0),
        "hankyu:HKKB|神戶三宮" to KansaiWave3BLevel(Level.ELEVATED, 0),
        "jrwest:A|三之宮" to KansaiWave3BLevel(Level.ELEVATED, 0),
        // Nankai's Namba viaduct (line on sale already) sits apart from
        // Midosuji, Yotsubashi, Sennichimae, Osaka-Namba and JR-Namba.
        "nankai:NK|難波" to KansaiWave3BLevel(Level.ELEVATED, 0),
    )

    /** All three; where two have one key, the earlier's. */
    val declared: Map<String, KansaiWave3BLevel> get() = PROPOSED + NEIGHBOURS + CONTRACTED

    /**
     * The contract's `undeclared` of the batch's lines and of the Hankyu station the
     * Sakaisuji Line's trains come onto.
     */
    val UNDECLARED: List<String> = listOf(
        "osakametro:C|堺筋本町",
        "osakametro:M|大國町",
        "osakametro:Y|大國町",
        "hankyu:HK|淡路",
    )

    /** Stations where two lines cross and nobody has said which is deeper: declared only once measured. */
    val SURVEY_FIRST: List<String> = listOf(
        "osakametro:K|堺筋本町",
        "osakametro:C|阿波座",
        "osakametro:S|阿波座",
        "osakametro:K|天神橋筋六丁目",
        "osakametro:K|南森町",
        "osakametro:S|谷町九丁目",
        "osakametro:K|動物園前",
    )

    /** What the game declares today, read from [Level.DECLARED]. */
    val existing: Map<String, KansaiWave3BLevel>
        get() = Level.DECLARED.mapValues { KansaiWave3BLevel(it.value.level, it.value.tier) }
}

// Problems

/** What the checks find wrong. */
internal sealed interface KansaiWave3BWiringProblem {
    data class DuplicateCode(val at: String) : Problem
    data class EmptyField(val at: String) : Problem
    data class NotHiragana(val at: String) : Problem
    data class CountMismatch(val at: String) : Problem

    /** Two station bodies that must stay apart are one. */
    data class Merged(val a: String, val b: String) : Problem
    data class JoinBroken(val at: String) : Problem
    data class UnjoinedRow(val at: String) : Problem

    /** A level key names a station its line does not have. */
    data class UnknownStation(val at: String) : Problem

    /** A boundary or an order relies on a level declaration that is missing. */
    data class MissingLevel(val at: String) : Problem
    data class LevelConflict(val at: String) : Problem
    data class MustStayUndeclared(val at: String) : Problem

    /** Two platforms of one station stand in the wrong order. */
    data class WrongOrder(val at: String) : Problem
    data class ReadingConflict(val at: String) : Problem

    /** A boundary's safeguard does not hold. */
    data class UnsafeBoundary(val at: String) : Problem

    /** A line's gauge or power is not what its table says. */
    data class TractionMismatch(val at: String) : Problem

    /** The Sakaisuji Line's through running is broken. */
    data class ThroughBroken(val at: String) : Problem

    /** A station the through trains call at would be built twice. */
    data class DuplicateStation(val at: String) : Problem
}

// Sakaisuji Line onto Hankyu

/**
 * The Sakaisuji Line's trains running onto Hankyu's track and Hankyu's onto the Sakaisuji
 * Line (since 1969): from Tenjimbashisuji 6-chome, under the ground and Osaka Metro's
 * station, over Hankyu's Senri Line to Awaji, and on from there to Kita-Senri or, on the
 * Kyoto Main Line's track, to Takatsuki-shi.
 *
 * The map has the Kyoto Main Line (`hankyu:HK`) and not the Senri Line, so no through
 * train can be laid yet ([missingLegs]): the contract says what the wiring must hold to
 * when it is.
 */
internal data class SakaisujiHankyuThroughContract(
    val metroLine: String,
    val partnerLine: String,
    /** What both lines must run on. */
    val required: Traction,
    val traction: Map<String, Traction>,
    /**
     * Where the two railways' track meets: Osaka Metro's station, which Hankyu's trains
     * use and Hankyu has no platforms of its own at.
     */
    val boundaryStation: String,
    /** Where the through trains come onto the Kyoto Main Line's track. */
    val mergeStation: String,
    val legs: List<Leg>,
    val routes: List<Route>,
) {
    /** Why trains of one line may not run onto another. */
    sealed interface Refusal {
        data class UnknownLine(val line: String) : Refusal
        data class Gauge(val have: Int, val need: Int) : Refusal
        data class Voltage(val have: Int, val need: Int) : Refusal
        data class Collection(val have: Traction.Collection, val need: Traction.Collection) : Refusal

        /** The same gauge and power, and no track that joins the two. */
        data class NoConnection(val line: String, val other: String) : Refusal
    }

    /** A stretch of the way, on one owner's track. */
    data class Leg(
        val zhName: String,
        /** The stations it runs between, by their Chinese names. */
        val from: String,
        val to: String,
        /** Whose track it is: a railway system. */
        val trackOwner: String,
        /** The line whose track and platforms the trains use; `null` where the map has no such line. */
        val hostLine: String?,
        val standing: Standing,
        /**
         * The station bodies called at, in order; empty where the map has no line. Each is
         * the track owner's own station: a through train stops at the platforms that are
         * there.
         */
        val calls: List<String>,
    )

    /** A through service, by the legs it runs over. */
    data class Route(val destination: String, val legs: List<Int>)

    /**
     * Why trains of [running] may not run onto [onto]; empty where they may. Both must run
     * on [required] (a train with a pantograph takes nothing from a third rail, nor the
     * other way about), and only the two lines of the contract are joined by track.
     */
    fun refusals(running: String, onto: String): List<Refusal> {
        val own = traction[running] ?: return listOf(Refusal.UnknownLine(running))
        val theirs = traction[onto] ?: return listOf(Refusal.UnknownLine(onto))
        val found = mutableListOf<Refusal>()
        for (have in listOf(own, theirs)) {
            if (have.gaugeMillimetres != required.gaugeMillimetres) {
                found += Refusal.Gauge(have = have.gaugeMillimetres, need = required.gaugeMillimetres)
            }
            if (have.volts != required.volts) found += Refusal.Voltage(have = have.volts, need = required.volts)
            if (have.collection != required.collection) {
                found += Refusal.Collection(have = have.collection, need = required.collection)
            }
        }
        if (found.isEmpty() && setOf(running, onto) != setOf(metroLine, partnerLine)) found += Refusal.NoConnection(running, onto)
        return found
    }

    fun mayRunThrough(line: String, onto: String): Boolean = refusals(running = line, onto = onto).isEmpty()

    /** The legs of the service to [toward], in order; empty where the contract has no such service. */
    fun path(toward: String): List<Leg> = routes.firstOrNull { it.destination == toward }?.let(::legsOf).orEmpty()

    /** The legs a route names, those the contract does not have left out. */
    private fun legsOf(route: Route): List<Leg> = route.legs.mapNotNull { legs.getOrNull(it) }

    /** The legs of that service the map has no line for. */
    fun missingLegs(toward: String): List<Leg> = path(toward).filter { it.standing == Standing.NOT_ON_MAP }

    /** Whether the service can be laid on the lines the map has. */
    fun canBeLaid(toward: String): Boolean = path(toward).isNotEmpty() && missingLegs(toward).isEmpty()

    /**
     * Station bodies that must never exist: Hankyu's own Tenjimbashisuji 6-chome, and
     * Osaka Metro's of any station the through trains call at on Hankyu's track.
     */
    val forbiddenStationBodies: List<String>
        get() {
            val metro = KansaiWave3BKey.system(of = metroLine)
            val partner = KansaiWave3BKey.system(of = partnerLine)
            return listOf("$partner|${KansaiWave3BKey.name(of = boundaryStation)}") +
                legs.filter { it.trackOwner != metro }.flatMap { it.calls }.map { "$metro|${KansaiWave3BKey.name(of = it)}" }
        }

    fun problems(
        lines: List<KansaiWave3BLine>,
        joins: List<KansaiWave3BJoin>,
        undeclared: List<String>,
        levels: Map<String, KansaiWave3BLevel>,
        existingLevels: Map<String, KansaiWave3BLevel>,
    ): List<Problem> = buildList {
        // Gauge and power.
        if (!mayRunThrough(metroLine, onto = partnerLine)) add(Problem.ThroughBroken("$metroLine+$partnerLine"))
        val metro = lines.firstOrNull { it.id == metroLine }
        if (metro == null) {
            add(Problem.ThroughBroken(metroLine))
            return@buildList
        }
        if (traction[metroLine] != metro.traction) add(Problem.TractionMismatch(metroLine))

        // The boundary is the Sakaisuji Line's first station, one station with the other
        // lines' platforms there.
        if (metro.stations.firstOrNull()?.canonicalStationKey != boundaryStation) add(Problem.ThroughBroken(boundaryStation))
        val boundaryJoined = joins.any { join ->
            join.canonicalStationKey == boundaryStation && join.members.any { KansaiWave3BKey.line(of = it) == metroLine }
        }
        if (!boundaryJoined) add(Problem.JoinBroken(boundaryStation))

        // Awaji is Hankyu's, and stays without a level declaration.
        val mergeName = KansaiWave3BKey.name(of = mergeStation)
        val mergeKey = "$partnerLine|$mergeName"
        if (KansaiWave3BKey.bodyOperator(of = mergeStation) != KansaiWave3BKey.system(of = partnerLine)) {
            add(Problem.DuplicateStation(mergeStation))
        }
        if (mergeKey !in undeclared || levels[mergeKey] != null || existingLevels[mergeKey] != null) {
            add(Problem.MustStayUndeclared(mergeKey))
        }

        checkLegs(metro, this)
        checkRoutes(mergeName, this)

        // No station is built twice.
        val bodies = lines.flatMap { it.stations }.map { it.canonicalStationKey }.toSet() + joins.map { it.canonicalStationKey }
        for (body in forbiddenStationBodies) if (body in bodies) add(Problem.DuplicateStation(body))
    }

    /** Legs: whose track, whose platforms. */
    private fun checkLegs(metro: KansaiWave3BLine, found: MutableList<Problem>) {
        val metroBodies = metro.stations.map { it.canonicalStationKey }.reversed()
        for ((index, leg) in legs.withIndex()) {
            val broken = Problem.ThroughBroken("leg $index")
            val notOnMap = leg.standing == Standing.NOT_ON_MAP
            if (leg.hostLine != null) {
                if (KansaiWave3BKey.system(of = leg.hostLine) != leg.trackOwner || notOnMap || leg.calls.isEmpty()) found += broken
                if (leg.hostLine == metroLine && leg.calls != metroBodies) found += broken
            } else if (!notOnMap || leg.calls.isNotEmpty()) {
                found += broken
            }
            for (call in leg.calls) {
                if (KansaiWave3BKey.bodyOperator(of = call) != leg.trackOwner) found += Problem.DuplicateStation(call)
            }
            if (leg.calls.isNotEmpty() &&
                (KansaiWave3BKey.name(of = leg.calls.first()) != leg.from || KansaiWave3BKey.name(of = leg.calls.last()) != leg.to)
            ) {
                found += broken
            }
        }
    }

    /**
     * Routes: unbroken from the Sakaisuji Line, the track changing owner once, at the
     * boundary, and through Awaji.
     */
    private fun checkRoutes(mergeName: String, found: MutableList<Problem>) {
        val boundaryName = KansaiWave3BKey.name(of = boundaryStation)
        for (route in routes) {
            val broken = Problem.ThroughBroken(route.destination)
            val path = legsOf(route)
            if (path.isEmpty() || path.size != route.legs.size) {
                found += broken
                continue
            }
            val pairs = path.zipWithNext()
            val changes = pairs.filter { (a, b) -> a.trackOwner != b.trackOwner }
            val unbroken = pairs.all { (a, b) -> a.to == b.from }
            val ownerChangesAtBoundary = changes.size == 1 && changes.first().second.from == boundaryName
            val passesMerge = path.any { it.from == mergeName || it.to == mergeName }
            if (!unbroken || !ownerChangesAtBoundary || !passesMerge ||
                path.first().hostLine != metroLine || path.last().to != route.destination
            ) {
                found += broken
            }
        }
    }

    companion object {
        val STANDARD = SakaisujiHankyuThroughContract(
            metroLine = "osakametro:K",
            partnerLine = "hankyu:HK",
            required = Traction.OVERHEAD1500,
            traction = Traction.BY_LINE,
            boundaryStation = "osakametro|天神橋筋六丁目",
            mergeStation = "hankyu|淡路",
            legs = listOf(
                Leg(
                    zhName = "堺筋線", from = "天下茶屋", to = "天神橋筋六丁目", trackOwner = "osakametro", hostLine = "osakametro:K",
                    standing = Standing.THIS_BATCH,
                    calls = listOf(
                        "osakametro|天下茶屋", "osakametro|動物園前", "osakametro|惠美須町", "osakametro|日本橋", "osakametro|長堀橋",
                        "osakametro|堺筋本町", "osakametro|北濱", "osakametro|南森町", "osakametro|扇町", "osakametro|天神橋筋六丁目",
                    ),
                ),
                Leg(
                    zhName = "阪急千里線（天神橋筋六丁目—淡路）", from = "天神橋筋六丁目", to = "淡路", trackOwner = "hankyu", hostLine = null,
                    standing = Standing.NOT_ON_MAP, calls = emptyList(),
                ),
                Leg(
                    zhName = "阪急京都本線（淡路—高槻市）", from = "淡路", to = "高槻市", trackOwner = "hankyu", hostLine = "hankyu:HK",
                    standing = Standing.ON_SALE,
                    calls = listOf(
                        "hankyu|淡路", "hankyu|上新庄", "hankyu|相川", "hankyu|正雀", "hankyu|攝津市",
                        "hankyu|南茨木", "hankyu|茨木市", "hankyu|總持寺", "hankyu|富田", "hankyu|高槻市",
                    ),
                ),
                Leg(
                    zhName = "阪急千里線（淡路—北千里）", from = "淡路", to = "北千里", trackOwner = "hankyu", hostLine = null,
                    standing = Standing.NOT_ON_MAP, calls = emptyList(),
                ),
            ),
            routes = listOf(
                Route(destination = "高槻市", legs = listOf(0, 1, 2)),
                Route(destination = "北千里", legs = listOf(0, 1, 3)),
            ),
        )
    }
}

// Namba

/**
 * The stations of Namba, and which of them are one station.
 *
 * Osaka Metro's Namba is one station of three lines on storeys of their own. Osaka-Namba
 * is one set of platforms under two names, Hanshin's and Kintetsu's, whose trains run
 * through it onto each other's track. JR's JR-Namba (under the ground since 1996) and
 * Nankai's Namba (on its viaduct) are stations of their own, a walk from the others.
 */
internal data class NambaComplexInterchangeSpec(val members: List<Member>, val links: List<Link>) {
    /** The way a line's platforms run. */
    enum class Axis {
        NORTH_SOUTH,
        EAST_WEST,
    }

    /** How two station bodies stand to each other. */
    enum class Relation {
        /** One station body. */
        SAME_STATION,

        /** Two operators' names for one set of platforms; their trains run through. */
        CO_BUILT_THROUGH,

        /** Two stations; passengers walk between them. */
        TRANSFER,
    }

    /** One line's platforms. */
    data class Member(
        /** `<line>|<zhKey>`. */
        val levelKey: String,
        val stationBody: String,
        val level: Level,
        val tier: Int,
        val axis: Axis,
        val standing: Standing,
    ) {
        val line: String get() = KansaiWave3BKey.line(of = levelKey)
    }

    /** Two station bodies of the complex. */
    data class Link(
        val a: String,
        val b: String,
        val relation: Relation,
        /**
         * The distance between the map pack's station coordinates (of Osaka Metro's Namba,
         * the Midosuji Line's); `null` where one of the two has none yet.
         */
        val candidateMetres: Int?,
    ) {
        fun joins(one: String, other: String): Boolean = (a == one && b == other) || (a == other && b == one)
    }

    /** The complex's station bodies, in the members' order. */
    val stationBodies: List<String> get() = members.map { it.stationBody }.distinct()

    /**
     * How two station bodies stand to each other; `null` where either is not of the
     * complex or no link names the two.
     */
    fun relation(between: String, and: String): Relation? {
        val bodies = stationBodies
        if (between !in bodies || and !in bodies) return null
        if (between == and) return Relation.SAME_STATION
        return links.firstOrNull { it.joins(between, and) }?.relation
    }

    /**
     * Whether two station bodies are one set of platforms or one station: only then may
     * the purchase lay one's line at the other's.
     */
    fun mayShareAStation(a: String, b: String): Boolean = when (relation(between = a, and = b)) {
        Relation.SAME_STATION, Relation.CO_BUILT_THROUGH -> true
        Relation.TRANSFER, null -> false
    }

    fun problems(
        lines: List<KansaiWave3BLine>,
        levels: Map<String, KansaiWave3BLevel>,
        existingLevels: Map<String, KansaiWave3BLevel>,
    ): List<Problem> = buildList {
        for (member in members) checkMember(member, lines, levels[member.levelKey] ?: existingLevels[member.levelKey], this)

        // Platforms of one station that cross stand on storeys of their own.
        for ((index, a) in members.withIndex()) {
            for (b in members.drop(index + 1)) {
                if (a.stationBody == b.stationBody && a.axis != b.axis && a.level == b.level && a.tier == b.tier) {
                    add(Problem.LevelConflict(b.levelKey))
                }
            }
        }

        // Every two station bodies are linked once.
        val bodies = stationBodies
        for ((index, a) in bodies.withIndex()) {
            for (b in bodies.drop(index + 1)) if (links.count { it.joins(a, b) } != 1) add(Problem.JoinBroken("$a+$b"))
        }

        for (link in links) {
            if (link.a == link.b || link.a !in bodies || link.b !in bodies) add(Problem.JoinBroken("${link.a}+${link.b}")) else checkLink(link, this)
        }
    }

    /** Members: each its operator's station, at the level declared. */
    private fun checkMember(member: Member, lines: List<KansaiWave3BLine>, have: KansaiWave3BLevel?, found: MutableList<Problem>) {
        val merged = Problem.Merged(member.stationBody, member.levelKey)
        if (KansaiWave3BKey.bodyOperator(of = member.stationBody) != KansaiWave3BKey.system(of = member.levelKey)) found += merged
        if (member.standing == Standing.NOT_ON_MAP) return
        if (have == null) {
            found += Problem.MissingLevel(member.levelKey)
        } else if (have != KansaiWave3BLevel(member.level, member.tier)) {
            found += Problem.LevelConflict(member.levelKey)
        }
        val line = lines.firstOrNull { it.id == member.line } ?: return
        val name = KansaiWave3BKey.name(of = member.levelKey)
        if (line.stations.none { it.zhKey == name && it.canonicalStationKey == member.stationBody }) found += merged
    }

    private fun checkLink(link: Link, found: MutableList<Problem>) {
        val merged = Problem.Merged(link.a, link.b)
        val first = members.filter { it.stationBody == link.a }
        val second = members.filter { it.stationBody == link.b }
        when (link.relation) {
            // Two station bodies are never one station.
            Relation.SAME_STATION -> found += merged
            // One set of platforms: one level, one way, one power.
            Relation.CO_BUILT_THROUGH -> {
                for (a in first) {
                    for (b in second) {
                        if (a.level != b.level || a.tier != b.tier || a.axis != b.axis) found += Problem.LevelConflict(b.levelKey)
                        val own = Traction.BY_LINE[a.line]
                        if (own == null || own != Traction.BY_LINE[b.line]) found += Problem.TractionMismatch(b.line)
                    }
                }
                if (link.candidateMetres != 0) found += Problem.UnsafeBoundary("${link.a}+${link.b}")
            }
            // Two stations of one name are told apart only as a viaduct's over a tunnel's.
            Relation.TRANSFER -> if (KansaiWave3BKey.name(of = link.a) == KansaiWave3BKey.name(of = link.b)) {
                val levelsA = first.map { it.level }.toSet()
                val levelsB = second.map { it.level }.toSet()
                if (levelsA + levelsB != setOf(Level.ELEVATED, Level.UNDERGROUND) || levelsA.any { it in levelsB }) found += merged
            }
        }
    }

    companion object {
        val NAMBA = NambaComplexInterchangeSpec(
            members = listOf(
                Member("osakametro:M|難波", "osakametro|難波", Level.UNDERGROUND, tier = 0, Axis.NORTH_SOUTH, Standing.ON_SALE),
                Member("osakametro:Y|難波", "osakametro|難波", Level.UNDERGROUND, tier = 0, Axis.NORTH_SOUTH, Standing.THIS_BATCH),
                Member("osakametro:S|難波", "osakametro|難波", Level.UNDERGROUND, tier = -1, Axis.EAST_WEST, Standing.THIS_BATCH),
                Member("hanshin:HSN|大阪難波", "hanshin|大阪難波", Level.UNDERGROUND, tier = 0, Axis.EAST_WEST, Standing.ON_SALE),
                Member("kintetsu:A|大阪難波", "kintetsu|大阪難波", Level.UNDERGROUND, tier = 0, Axis.EAST_WEST, Standing.ON_SALE),
                Member("jrwest:Q|JR難波", "jrwest|JR難波", Level.UNDERGROUND, tier = 0, Axis.NORTH_SOUTH, Standing.NOT_ON_MAP),
                Member("nankai:NK|難波", "nankai|難波", Level.ELEVATED, tier = 0, Axis.NORTH_SOUTH, Standing.ON_SALE),
            ),
            links = listOf(
                Link(a = "hanshin|大阪難波", b = "kintetsu|大阪難波", relation = Relation.CO_BUILT_THROUGH, candidateMetres = 0),
                Link(a = "osakametro|難波", b = "hanshin|大阪難波", relation = Relation.TRANSFER, candidateMetres = 255),
                Link(a = "osakametro|難波", b = "kintetsu|大阪難波", relation = Relation.TRANSFER, candidateMetres = 255),
                Link(a = "osakametro|難波", b = "jrwest|JR難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "osakametro|難波", b = "nankai|難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "hanshin|大阪難波", b = "jrwest|JR難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "hanshin|大阪難波", b = "nankai|難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "kintetsu|大阪難波", b = "jrwest|JR難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "kintetsu|大阪難波", b = "nankai|難波", relation = Relation.TRANSFER, candidateMetres = null),
                Link(a = "jrwest|JR難波", b = "nankai|難波", relation = Relation.TRANSFER, candidateMetres = null),
            ),
        )
    }
}

// Readings

/**
 * The Japanese readings of the batch's medium- and high-risk station names, by each name a
 * saved station may bear (Traditional Chinese and Japanese), in the form iOS's
 * `CabAnnouncerPronunciation` keeps for Kansai.
 *
 * These are Kansai's readings: 日本橋 is Nippombashi here and Nihombashi in Tokyo, so the
 * table is merged for this map only.
 */
internal object KansaiWave3BPronunciationOverrides {
    data class Entry(
        val zhKey: String,
        val jaName: String,
        /** What a Japanese voice is given. */
        val reading: String,
        val risk: Risk,
        /** The line whose row names the station first. */
        val line: String,
    )

    /** One entry per station name, in line order. */
    val entries: List<Entry> get() = collect(Spec.LINES)

    /**
     * The names at risk, and those a voice is given another text for though their risk is
     * low (Cosmosquare).
     */
    fun collect(lines: List<KansaiWave3BLine>): List<Entry> {
        val seen = mutableSetOf<String>()
        return lines.flatMap { line ->
            line.stations.filter { (it.ttsRisk != Risk.LOW || it.spokenJa != null) && seen.add(it.zhKey) }
                .map { Entry(zhKey = it.zhKey, jaName = it.jaName, reading = it.writtenTextJa, risk = it.ttsRisk, line = line.id) }
        }
    }

    /** Display name (either language) to what the voice is given. */
    val japanese: Map<String, String> get() = table(entries)

    fun table(of: List<Entry>): Map<String, String> = buildMap {
        for (entry in of) {
            for (key in listOf(entry.zhKey, entry.jaName)) if (key != entry.reading) put(key, entry.reading)
        }
    }

    /** Hiragana, the long-vowel mark between two of them allowed (the contract's form). */
    fun isHiragana(text: String): Boolean {
        val mark = '\u30FC'
        if (text.isEmpty() || text.first() == mark || text.last() == mark) return false
        return text.all { it == mark || it in '\u3041'..'\u3096' } && "$mark$mark" !in text
    }
}

// Boundaries

/**
 * Two station bodies that must never be merged, and how the purchase is kept from merging
 * them.
 *
 * The purchase takes a station of the company's within 450 m of a line's first stop as
 * that stop's own unless both are declared ([Level.DECLARED]) with no
 * name in common (iOS's `RealStationIdentity`): a first stop is safe only by
 * [Safeguard.DeclaredLevels] or by distance.
 */
internal data class KansaiWave3BStationBoundary(
    val name: String,
    /** The two station bodies. */
    val ours: String,
    val theirs: String,
    /** `<line>|<code>` of a row of each; `null` for a station on a railway the map does not have. */
    val ourRow: String,
    val theirRow: String?,
    /**
     * The distance between the two stations' coordinates in the map pack or the contract;
     * `null` where one of the two has none yet.
     */
    val candidateMetres: Int?,
    val safeguard: Safeguard,
) {
    sealed interface Safeguard {
        /** Both lines' stations are declared, under different names. */
        data class DeclaredLevels(val ours: String, val theirs: String) : Safeguard

        /** One name, a viaduct's platforms over a tunnel's, both declared: each on its own level. */
        data class OwnLevels(val ours: String, val theirs: String) : Safeguard

        /** One name, further apart than the junction reach. */
        data object BeyondReach : Safeguard

        /** Different operators and different names, neither a first stop. */
        data object DistinctNames : Safeguard

        /**
         * The other station's railway is not on the map. When it is added, its station is
         * declared at this level; where the two bear one name, the purchase needs a rule
         * of its own first.
         */
        data class WhenAdded(val theirLevel: Level) : Safeguard

        /**
         * One name, on one side of the ground or not yet measured: measured and declared
         * before the line is wired.
         */
        data object SurveyFirst : Safeguard

        val isDeclaredLevels: Boolean get() = this is DeclaredLevels

        /** Whether it keeps a line's first stop from taking the other station as its own. */
        val holdsAtAFirstStop: Boolean
            get() = when (this) {
                is DeclaredLevels, BeyondReach, is WhenAdded -> true
                is OwnLevels, DistinctNames, SurveyFirst -> false
            }
    }

    val sameOperator: Boolean get() = KansaiWave3BKey.bodyOperator(of = ours) == KansaiWave3BKey.bodyOperator(of = theirs)
    val sameName: Boolean get() = KansaiWave3BKey.name(of = ours) == KansaiWave3BKey.name(of = theirs)

    companion object {
        /**
         * Umeda's six stations (and Kitashinchi): Nishi-Umeda and Hanshin's Osaka-Umeda are
         * each a line's first stop.
         */
        val UMEDA: List<Boundary> = listOf(
            Boundary(
                name = "西梅田≠梅田", ours = "osakametro|西梅田", theirs = "osakametro|梅田",
                ourRow = "osakametro:Y|Y11", theirRow = "osakametro:M|M16", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "osakametro:M|梅田"),
            ),
            Boundary(
                name = "西梅田≠東梅田", ours = "osakametro|西梅田", theirs = "osakametro|東梅田",
                ourRow = "osakametro:Y|Y11", theirRow = "osakametro:T|T20", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "osakametro:T|東梅田"),
            ),
            Boundary(
                name = "西梅田≠阪神大阪梅田", ours = "osakametro|西梅田", theirs = "hanshin|大阪梅田",
                ourRow = "osakametro:Y|Y11", theirRow = "hanshin:HS|HS01", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "hanshin:HS|大阪梅田"),
            ),
            Boundary(
                name = "西梅田≠阪急大阪梅田", ours = "osakametro|西梅田", theirs = "hankyu|大阪梅田",
                ourRow = "osakametro:Y|Y11", theirRow = "hankyu:HK|HK-01", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "hankyu:HK|大阪梅田"),
            ),
            Boundary(
                name = "西梅田≠JR大阪", ours = "osakametro|西梅田", theirs = "jrwest|大阪",
                ourRow = "osakametro:Y|Y11", theirRow = "jrwest:A|JR-A47", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "jrwest:A|大阪"),
            ),
            Boundary(
                name = "西梅田≠北新地", ours = "osakametro|西梅田", theirs = "jrwest|北新地",
                ourRow = "osakametro:Y|Y11", theirRow = "jrwest:HZ|JR-H44", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|西梅田", theirs = "jrwest:HZ|北新地"),
            ),
            // One name, 530 m apart: beyond the reach, and only so. Within it
            // a first stop would take the other station as its own.
            Boundary(
                name = "阪神大阪梅田≠阪急大阪梅田", ours = "hanshin|大阪梅田", theirs = "hankyu|大阪梅田",
                ourRow = "hanshin:HS|HS01", theirRow = "hankyu:HK|HK-01", candidateMetres = 530,
                safeguard = Safeguard.BeyondReach,
            ),
            Boundary(
                name = "阪神大阪梅田≠梅田", ours = "hanshin|大阪梅田", theirs = "osakametro|梅田",
                ourRow = "hanshin:HS|HS01", theirRow = "osakametro:M|M16", candidateMetres = 223,
                safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|大阪梅田", theirs = "osakametro:M|梅田"),
            ),
            Boundary(
                name = "阪神大阪梅田≠JR大阪", ours = "hanshin|大阪梅田", theirs = "jrwest|大阪",
                ourRow = "hanshin:HS|HS01", theirRow = "jrwest:A|JR-A47", candidateMetres = 187,
                safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|大阪梅田", theirs = "jrwest:A|大阪"),
            ),
            Boundary(
                name = "阪神大阪梅田≠東梅田", ours = "hanshin|大阪梅田", theirs = "osakametro|東梅田",
                ourRow = "hanshin:HS|HS01", theirRow = "osakametro:T|T20", candidateMetres = 266,
                safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|大阪梅田", theirs = "osakametro:T|東梅田"),
            ),
            Boundary(
                name = "阪神大阪梅田≠北新地", ours = "hanshin|大阪梅田", theirs = "jrwest|北新地",
                ourRow = "hanshin:HS|HS01", theirRow = "jrwest:HZ|JR-H44", candidateMetres = 345,
                safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|大阪梅田", theirs = "jrwest:HZ|北新地"),
            ),
        )

        /**
         * Namba: Osaka Metro's Namba is neither Osaka-Namba nor Nankai's Namba nor JR-Namba
         * ([NambaComplexInterchangeSpec], which has the 255 m from the Midosuji Line's
         * platforms to Osaka-Namba; the Yotsubashi and Sennichimae Lines' own are not
         * measured yet).
         */
        val NAMBA: List<Boundary> = listOf(
            Boundary(
                name = "難波≠阪神大阪難波", ours = "osakametro|難波", theirs = "hanshin|大阪難波",
                ourRow = "osakametro:Y|Y15", theirRow = "hanshin:HSN|HS41", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:Y|難波", theirs = "hanshin:HSN|大阪難波"),
            ),
            // Osaka-Namba is Kintetsu's first stop.
            Boundary(
                name = "難波≠近鐵大阪難波", ours = "osakametro|難波", theirs = "kintetsu|大阪難波",
                ourRow = "osakametro:S|S16", theirRow = "kintetsu:A|A01", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:S|難波", theirs = "kintetsu:A|大阪難波"),
            ),
            Boundary(
                name = "難波≠南海難波", ours = "osakametro|難波", theirs = "nankai|難波",
                ourRow = "osakametro:Y|Y15", theirRow = null, candidateMetres = null,
                safeguard = Safeguard.WhenAdded(theirLevel = Level.ELEVATED),
            ),
            Boundary(
                name = "難波≠JR難波", ours = "osakametro|難波", theirs = "jrwest|JR難波",
                ourRow = "osakametro:S|S16", theirRow = null, candidateMetres = null,
                safeguard = Safeguard.WhenAdded(theirLevel = Level.UNDERGROUND),
            ),
            Boundary(
                name = "阪神大阪難波≠南海難波", ours = "hanshin|大阪難波", theirs = "nankai|難波",
                ourRow = "hanshin:HSN|HS41", theirRow = null, candidateMetres = null,
                safeguard = Safeguard.WhenAdded(theirLevel = Level.ELEVATED),
            ),
            Boundary(
                name = "近鐵大阪難波≠南海難波", ours = "kintetsu|大阪難波", theirs = "nankai|難波",
                ourRow = "kintetsu:A|A01", theirRow = null, candidateMetres = null,
                safeguard = Safeguard.WhenAdded(theirLevel = Level.ELEVATED),
            ),
        )

        /**
         * Sannomiya: Hanshin's Kobe-Sannomiya under the ground, Hankyu's of the same name
         * on its viaduct, JR's Sannomiya on its own.
         */
        val SANNOMIYA: List<Boundary> = listOf(
            Boundary(
                name = "阪神神戶三宮≠阪急神戶三宮", ours = "hanshin|神戶三宮", theirs = "hankyu|神戶三宮",
                ourRow = "hanshin:HS|HS32", theirRow = "hankyu:HKKB|HK-16", candidateMetres = 244,
                safeguard = Safeguard.OwnLevels(ours = "hanshin:HS|神戶三宮", theirs = "hankyu:HKKB|神戶三宮"),
            ),
            Boundary(
                name = "阪神神戶三宮≠JR三之宮", ours = "hanshin|神戶三宮", theirs = "jrwest|三之宮",
                ourRow = "hanshin:HS|HS32", theirRow = "jrwest:A|JR-A61", candidateMetres = 126,
                safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|神戶三宮", theirs = "jrwest:A|三之宮"),
            ),
        )

        /** Tsuruhashi and Kujo: one name on a viaduct and in a tunnel. */
        val TSURUHASHI_AND_KUJO: List<Boundary> = listOf(
            Boundary(
                name = "千日前線鶴橋≠近鐵鶴橋", ours = "osakametro|鶴橋", theirs = "kintetsu|鶴橋",
                ourRow = "osakametro:S|S19", theirRow = "kintetsu:A|A04", candidateMetres = null,
                safeguard = Safeguard.OwnLevels(ours = "osakametro:S|鶴橋", theirs = "kintetsu:A|鶴橋"),
            ),
            Boundary(
                name = "千日前線鶴橋≠JR鶴橋", ours = "osakametro|鶴橋", theirs = "jrwest|鶴橋",
                ourRow = "osakametro:S|S19", theirRow = "jrwest:O|JR-O04", candidateMetres = null,
                safeguard = Safeguard.OwnLevels(ours = "osakametro:S|鶴橋", theirs = "jrwest:O|鶴橋"),
            ),
            Boundary(
                name = "中央線九條≠阪神九條", ours = "osakametro|九條", theirs = "hanshin|九條",
                ourRow = "osakametro:C|C14", theirRow = "hanshin:HSN|HS44", candidateMetres = 194,
                safeguard = Safeguard.OwnLevels(ours = "osakametro:C|九條", theirs = "hanshin:HSN|九條"),
            ),
        )

        val OTHERS: List<Boundary> = listOf(
            Boundary(
                name = "日本橋≠近鐵日本橋", ours = "osakametro|日本橋", theirs = "kintetsu|近鐵日本橋",
                ourRow = "osakametro:K|K17", theirRow = "kintetsu:A|A02", candidateMetres = null,
                safeguard = Safeguard.DistinctNames,
            ),
            Boundary(
                name = "天下茶屋≠南海天下茶屋", ours = "osakametro|天下茶屋", theirs = "nankai|天下茶屋",
                ourRow = "osakametro:K|K20", theirRow = null, candidateMetres = null,
                safeguard = Safeguard.WhenAdded(theirLevel = Level.ELEVATED),
            ),
            // Nodahanshin is the Sennichimae Line's first stop.
            Boundary(
                name = "野田阪神≠阪神野田", ours = "osakametro|野田阪神", theirs = "hanshin|野田",
                ourRow = "osakametro:S|S11", theirRow = "hanshin:HS|HS03", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:S|野田阪神", theirs = "hanshin:HS|野田"),
            ),
            Boundary(
                name = "野田阪神≠JR海老江", ours = "osakametro|野田阪神", theirs = "jrwest|海老江",
                ourRow = "osakametro:S|S11", theirRow = "jrwest:HZ|JR-H46", candidateMetres = null,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:S|野田阪神", theirs = "jrwest:HZ|海老江"),
            ),
            Boundary(
                name = "玉川≠JR野田", ours = "osakametro|玉川", theirs = "jrwest|野田",
                ourRow = "osakametro:S|S12", theirRow = "jrwest:O|JR-O13", candidateMetres = null,
                safeguard = Safeguard.DistinctNames,
            ),
            Boundary(
                name = "阪神野田≠JR野田", ours = "hanshin|野田", theirs = "jrwest|野田",
                ourRow = "hanshin:HS|HS03", theirRow = "jrwest:O|JR-O13", candidateMetres = 610,
                safeguard = Safeguard.BeyondReach,
            ),
            // Taisho is the Loop Line's; Hanshin's nearest station is Dome-mae.
            Boundary(
                name = "阪神巨蛋前≠JR大正", ours = "hanshin|巨蛋前", theirs = "jrwest|大正",
                ourRow = "hanshin:HSN|HS43", theirRow = "jrwest:O|JR-O16", candidateMetres = 581,
                safeguard = Safeguard.DistinctNames,
            ),
            Boundary(
                name = "千日前線櫻川≠阪神櫻川", ours = "osakametro|櫻川", theirs = "hanshin|櫻川",
                ourRow = "osakametro:S|S15", theirRow = "hanshin:HSN|HS42", candidateMetres = null,
                safeguard = Safeguard.SurveyFirst,
            ),
            Boundary(
                name = "千日前線今里≠近鐵今里", ours = "osakametro|今里", theirs = "kintetsu|今里",
                ourRow = "osakametro:S|S20", theirRow = "kintetsu:A|A05", candidateMetres = null,
                safeguard = Safeguard.SurveyFirst,
            ),
            Boundary(
                name = "阪神尼崎≠JR尼崎", ours = "hanshin|尼崎", theirs = "jrwest|尼崎",
                ourRow = "hanshin:HS|HS09", theirRow = "jrwest:A|JR-A49", candidateMetres = 2018,
                safeguard = Safeguard.BeyondReach,
            ),
        )

        val WAVE3_B: List<Boundary> = UMEDA + NAMBA + SANNOMIYA + TSURUHASHI_AND_KUJO + OTHERS

        /** The contract's `separate` groups with a station of the batch: no two keys of a group are one station. */
        val CONTRACT_SEPARATE_GROUPS: List<List<String>> = listOf(
            listOf("hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"),
            listOf("osakametro|難波", "hanshin|大阪難波"),
            listOf("osakametro|難波", "kintetsu|大阪難波"),
            listOf("jrwest|尼崎", "hanshin|尼崎"),
        )

        /**
         * Groups written here, likewise. Hanshin's and Kintetsu's Osaka-Namba are one set
         * of platforms, and Kintetsu's and JR's Tsuruhashi one station on two storeys, so
         * neither pair shares a group.
         */
        val WRITTEN_SEPARATE_GROUPS: List<List<String>> = listOf(
            listOf("osakametro|難波", "nankai|難波", "jrwest|JR難波"),
            listOf("hanshin|大阪難波", "nankai|難波", "jrwest|JR難波"),
            listOf("kintetsu|大阪難波", "nankai|難波", "jrwest|JR難波"),
            listOf("hanshin|神戶三宮", "hankyu|神戶三宮", "jrwest|三之宮"),
            listOf("osakametro|鶴橋", "kintetsu|鶴橋"),
            listOf("osakametro|鶴橋", "jrwest|鶴橋"),
            listOf("osakametro|九條", "hanshin|九條"),
            listOf("osakametro|日本橋", "kintetsu|近鐵日本橋"),
            listOf("osakametro|天下茶屋", "nankai|天下茶屋"),
            listOf("osakametro|野田阪神", "hanshin|野田", "jrwest|海老江"),
            listOf("osakametro|玉川", "jrwest|野田", "hanshin|野田"),
            listOf("hanshin|巨蛋前", "jrwest|大正"),
            listOf("osakametro|櫻川", "hanshin|櫻川"),
            listOf("osakametro|今里", "kintetsu|今里"),
        )

        val SEPARATE_GROUPS: List<List<String>> = CONTRACT_SEPARATE_GROUPS + WRITTEN_SEPARATE_GROUPS
    }
}

internal data class KansaiWave3BStationBoundaryChecker(
    val lines: List<KansaiWave3BLine> = Spec.LINES,
    val joins: List<KansaiWave3BJoin> = KansaiWave3BJoin.WAVE3_B,
    val levels: Map<String, KansaiWave3BLevel> = KansaiWave3BTrackLevels.declared,
    val undeclared: List<String> = KansaiWave3BTrackLevels.UNDECLARED,
    val surveyFirst: List<String> = KansaiWave3BTrackLevels.SURVEY_FIRST,
    val existingLevels: Map<String, KansaiWave3BLevel> = KansaiWave3BTrackLevels.existing,
    val levelOrders: List<KansaiWave3BLevelOrder> = KansaiWave3BLevelOrder.WAVE3_B,
    val boundaries: List<Boundary> = Boundary.WAVE3_B,
    val separateGroups: List<List<String>> = Boundary.SEPARATE_GROUPS,
    val through: SakaisujiHankyuThroughContract = SakaisujiHankyuThroughContract.STANDARD,
    val namba: NambaComplexInterchangeSpec = NambaComplexInterchangeSpec.NAMBA,
) {
    private data class Row(val line: KansaiWave3BLine, val station: Station) {
        val reference: String get() = line.row(station)
    }

    private val rows: List<Row> get() = lines.flatMap { line -> line.stations.map { Row(line, it) } }

    private fun stationRow(at: String): Station? = rows.firstOrNull { it.reference == at }?.station

    private fun level(key: String): KansaiWave3BLevel? = levels[key] ?: existingLevels[key]

    /** Everything wrong with the tables, each problem once, in the order iOS finds it. */
    fun problems(): List<Problem> = buildList {
        checkRows(this)
        checkCounts(this)
        checkJoins(this)
        checkLevels(this)
        for (boundary in boundaries) checkBoundary(boundary, this)
        checkSeparation(this)
        checkReadings(this)
        addAll(through.problems(lines, joins, undeclared, levels, existingLevels))
        addAll(namba.problems(lines, levels, existingLevels))
    }.distinct()

    /**
     * Rows: unique codes, no blank field, hiragana readings, each its operator's station by
     * its Chinese name, each line on its own power.
     */
    private fun checkRows(found: MutableList<Problem>) {
        for (line in lines) {
            val codes = mutableSetOf<String>()
            for (station in line.stations) {
                val reference = line.row(station)
                if (!codes.add(station.code)) found += Problem.DuplicateCode(reference)
                val fields = listOf(
                    station.code, station.zhKey, station.jaName, station.enName, station.hiraganaReading,
                    station.canonicalStationKey, station.writtenTextJa,
                )
                if (fields.any { it.isBlank() }) found += Problem.EmptyField(reference)
                if (!Pronunciation.isHiragana(station.hiraganaReading)) found += Problem.NotHiragana(reference)
                val natural = "${line.system}|${station.zhKey}"
                if (station.canonicalStationKey != natural) found += Problem.Merged(natural, station.canonicalStationKey)
                // A line on sale builds nothing.
                if (line.source == KansaiWave3BLineSource.OnSale && station.status != Status.EXISTING) found += Problem.CountMismatch(reference)
            }
            if (Traction.BY_LINE[line.id] != line.traction) found += Problem.TractionMismatch(line.id)
        }
    }

    private fun checkCounts(found: MutableList<Problem>) {
        val all = rows
        if (all.size != Spec.EXPECTED_ROWS) found += Problem.CountMismatch("rows ${all.size}")
        val new = all.filter { it.station.status == Status.NEW }
        if (new.size != Spec.EXPECTED_NEW_STATIONS) found += Problem.CountMismatch("new ${new.size}")
        if (new.distinctBy { it.station.canonicalStationKey }.size != new.size) found += Problem.CountMismatch("new rows sharing a body")
        for (line in lines) {
            if (line.stations.count { it.status == Status.NEW } != Spec.EXPECTED_NEW_BY_LINE[line.id]) found += Problem.CountMismatch(line.id)
        }
        val builtElsewhere = joins.filter { it.kind == KansaiWave3BJoin.Kind.OTHER_WAVE }.map { it.canonicalStationKey }.toSet()
        val firstBuilt = all.map { it.station }
            .filter { it.status == Status.NEW || it.canonicalStationKey in builtElsewhere }
            .map { it.canonicalStationKey }.toSet()
        if (firstBuilt.size != Spec.EXPECTED_FIRST_BUILT) found += Problem.CountMismatch("first built ${firstBuilt.size}")
    }

    /**
     * Joins: every row of the batch a join names is that station body, of the body's
     * operator, with the status the join's kind gives it; and every row that builds
     * nothing is in one.
     */
    private fun checkJoins(found: MutableList<Problem>) {
        val batchLines = lines.map { it.id }.toSet()
        val joinedRows = mutableSetOf<String>()
        for (join in joins) {
            val broken = Problem.JoinBroken(join.canonicalStationKey)
            val own = join.members.filter { KansaiWave3BKey.line(of = it) in batchLines }
            if (own.isEmpty()) found += broken
            val statuses = mutableListOf<Status>()
            for (member in own) {
                joinedRows += member
                val station = stationRow(at = member)
                if (station == null || station.canonicalStationKey != join.canonicalStationKey) {
                    found += Problem.JoinBroken(member)
                    continue
                }
                statuses += station.status
            }
            val body = KansaiWave3BKey.bodyOperator(of = join.canonicalStationKey)
            if (join.members.any { KansaiWave3BKey.system(of = it) != body }) found += broken
            val new = statuses.count { it == Status.NEW }
            val shared = statuses.count { it == Status.SHARED }
            val expected = when (join.kind) {
                KansaiWave3BJoin.Kind.EXISTING_LINE -> statuses.all { it == Status.EXISTING }
                KansaiWave3BJoin.Kind.WITHIN_BATCH -> new == 1 && shared == statuses.size - 1
                KansaiWave3BJoin.Kind.OTHER_WAVE -> shared == statuses.size
                KansaiWave3BJoin.Kind.COUNTED_HERE -> new == 1 && statuses.size == 1
            }
            if (!expected) found += broken
        }
        for (row in rows) {
            if (row.line.source != KansaiWave3BLineSource.OnSale && row.station.status != Status.NEW && row.reference !in joinedRows) {
                found += Problem.UnjoinedRow(row.reference)
            }
        }
        // Two rows of one station body are joined.
        for ((body, members) in rows.groupBy({ it.station.canonicalStationKey }, { it.reference }).toSortedMap()) {
            if (members.size < 2) continue
            val named = joins.firstOrNull { it.canonicalStationKey == body }?.members.orEmpty()
            if (!named.containsAll(members)) found += Problem.JoinBroken(body)
        }
    }

    /**
     * Levels: the batch's agree with the game's, the left-out stay out, each key names a
     * station of its line, and the platforms of a station stand in the order said.
     */
    private fun checkLevels(found: MutableList<Problem>) {
        val keys = levels.keys.sorted()
        for (key in keys) {
            val have = existingLevels[key]
            if (have != null && have != levels[key]) found += Problem.LevelConflict(key)
        }
        for (key in undeclared + surveyFirst) if (level(key) != null) found += Problem.MustStayUndeclared(key)
        for (key in keys + undeclared + surveyFirst) {
            val line = lines.firstOrNull { it.id == KansaiWave3BKey.line(of = key) } ?: continue
            if (line.stations.none { it.zhKey == KansaiWave3BKey.name(of = key) }) found += Problem.UnknownStation(key)
        }
        for (order in levelOrders) {
            val missing = listOf(order.lower, order.upper).firstOrNull { level(it) == null }
            if (missing != null) {
                found += Problem.MissingLevel(missing)
                continue
            }
            val lower = level(order.lower) ?: continue
            val upper = level(order.upper) ?: continue
            if (compareValuesBy(lower, upper, { it.level.rawValue }, { it.tier }) >= 0) found += Problem.WrongOrder(order.station)
        }
    }

    private fun checkBoundary(boundary: Boundary, found: MutableList<Problem>) {
        val merged = Problem.Merged(boundary.ours, boundary.theirs)
        val unsafe = Problem.UnsafeBoundary(boundary.name)
        if (boundary.ours == boundary.theirs) found += merged
        checkBoundaryRow(boundary.ourRow, boundary.ours, found)
        if (boundary.theirRow != null) {
            if (lines.any { it.id == KansaiWave3BKey.line(of = boundary.theirRow) }) checkBoundaryRow(boundary.theirRow, boundary.theirs, found)
            if (joins.any { boundary.ourRow in it.members && boundary.theirRow in it.members }) found += merged
        }

        // Not measured counts as within reach.
        val near = boundary.candidateMetres == null || boundary.candidateMetres <= Spec.JUNCTION_REACH_METRES
        when (val safeguard = boundary.safeguard) {
            is Safeguard.DeclaredLevels -> {
                for (key in listOf(safeguard.ours, safeguard.theirs)) if (level(key) == null) found += Problem.MissingLevel(key)
                if (KansaiWave3BKey.name(of = safeguard.ours) == KansaiWave3BKey.name(of = safeguard.theirs) || boundary.sameName) found += unsafe
            }
            is Safeguard.OwnLevels -> {
                for (key in listOf(safeguard.ours, safeguard.theirs)) if (level(key) == null) found += Problem.MissingLevel(key)
                val own = level(safeguard.ours)
                val other = level(safeguard.theirs)
                if (own != null && other != null && setOf(own.level, other.level) != setOf(Level.ELEVATED, Level.UNDERGROUND)) found += unsafe
            }
            Safeguard.BeyondReach -> if (near) found += unsafe
            Safeguard.DistinctNames -> if (boundary.sameName || boundary.sameOperator) found += unsafe
            is Safeguard.WhenAdded -> if (boundary.theirRow != null) found += unsafe
            Safeguard.SurveyFirst -> if (boundary.candidateMetres != null) found += unsafe
        }

        // Two stations of one system that near are kept apart only by their declarations.
        if (boundary.sameOperator && near && !boundary.safeguard.isDeclaredLevels) found += unsafe
        // A line's first stop takes a station within reach as its own.
        val atFirstStop = lines.any { line ->
            val first = line.stations.firstOrNull()?.let(line::row)
            first != null && (first == boundary.ourRow || first == boundary.theirRow)
        }
        if (atFirstStop && !boundary.safeguard.holdsAtAFirstStop) found += unsafe
    }

    /** A boundary's row is there, and is the station body the boundary says. */
    private fun checkBoundaryRow(row: String, body: String, found: MutableList<Problem>) {
        val station = stationRow(at = row)
        if (station == null) {
            found += Problem.JoinBroken(row)
        } else if (station.canonicalStationKey != body) {
            found += Problem.Merged(body, station.canonicalStationKey)
        }
    }

    /** No join puts two keys of a separate group in one station, and no group names a station twice. */
    private fun checkSeparation(found: MutableList<Problem>) {
        for (group in separateGroups) if (group.toSet().size != group.size) found += Problem.Merged(group[0], group[0])
        for (join in joins) {
            val keys = mutableSetOf(join.canonicalStationKey)
            for (member in join.members) {
                stationRow(at = member)?.let { keys += "${KansaiWave3BKey.system(of = member)}|${it.zhKey}" }
            }
            for (group in separateGroups) {
                val inside = group.filter { it in keys }
                if (inside.size > 1) found += Problem.Merged(inside[0], inside[1])
            }
        }
    }

    /** Readings: one reading and one risk per name. */
    private fun checkReadings(found: MutableList<Problem>) {
        val readings = mutableMapOf<String, String>()
        val risks = mutableMapOf<String, Risk>()
        val spoken = mutableMapOf<String, String>()
        for (station in rows.map { it.station }) {
            val conflict = Problem.ReadingConflict(station.zhKey)
            if ((risks.put(station.zhKey, station.ttsRisk) ?: station.ttsRisk) != station.ttsRisk) found += conflict
            if ((spoken.put(station.zhKey, station.writtenTextJa) ?: station.writtenTextJa) != station.writtenTextJa) found += conflict
            for (key in listOf(station.zhKey, station.jaName)) {
                val earlier = readings.put(key, station.hiraganaReading) ?: station.hiraganaReading
                if (earlier != station.hiraganaReading) found += Problem.ReadingConflict(key)
            }
        }
    }
}
