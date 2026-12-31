package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.KansaiWave3APronunciationOverrides as Pronunciation
import io.github.a91453.railwaygame.KansaiWave3ARealTrackLevel as Level
import io.github.a91453.railwaygame.KansaiWave3AStation as Station
import io.github.a91453.railwaygame.KansaiWave3AStationBoundary as Boundary
import io.github.a91453.railwaygame.KansaiWave3AStationBoundary.Safeguard as Safeguard
import io.github.a91453.railwaygame.KansaiWave3AStationStatus as Status
import io.github.a91453.railwaygame.KansaiWave3ATTSRisk as Risk
import io.github.a91453.railwaygame.KansaiWave3AWiringProblem as Problem
import io.github.a91453.railwaygame.KansaiWave3AWiringSpec as Spec

/*
 * Decision 2113: Kansai's Wave 3A contract, row by row the same as iOS's
 * (Sources/GamePresentation/KansaiWave3AWiringSpec.swift, decision 1380) and the JSON
 * both are held to (tools/kansai-map/kansai_wave3_spec.json, decision 1369): the
 * Kita-Osaka Kyuko (NB), Hankyu Kobe Line (HKKB), Hankyu Takarazuka Line (HKTB) and
 * Osaka Metro Tanimachi Line (T), station by station, with the joins to lines the map
 * already sells, the level declarations the purchase will need, the stations that must
 * stay apart, the Japanese readings for announcements and the trains each line is to run.
 *
 * Data and checks only, on iOS too: nothing here lays track, sells a line, changes a map
 * pack or a save, and no screen reads it. KansaiWave3AWiringSpecTest reads the Swift file
 * and holds this one to it, so change the two together.
 */

/** How likely a station name is to be misread by a Japanese voice. */
internal enum class KansaiWave3ATTSRisk(val rawValue: String) {
    LOW("低"),
    MEDIUM("中"),
    HIGH("高"),
}

/**
 * Whom a station row belongs to (decision 1369 §1): a station this wave builds, one the
 * map already has, or one another row builds.
 */
internal enum class KansaiWave3AStationStatus(val rawValue: String) {
    NEW("new"),
    EXISTING("existing"),
    SHARED("shared"),
}

/** One station of a Wave 3A line, as the contract lists it. */
internal data class KansaiWave3AStation(
    /** The operator's station number (with the contract's branch suffix). */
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
) {
    /**
     * What a Japanese voice is given: the reading where the name is at risk, the name
     * itself otherwise (the contract's `writtenText_ja`).
     */
    val writtenTextJa: String get() = if (ttsRisk == Risk.LOW) jaName else hiraganaReading
}

/** A Wave 3A line, its stations in the contract's order. */
internal data class KansaiWave3ALine(
    val id: String,
    val zhName: String,
    val stations: List<Station>,
) {
    /** `<line>|<code>`, the contract's row reference. */
    fun row(station: Station): String = "$id|${station.code}"

    /** `<line>|<zhKey>`, the key of [Level.DECLARED]. */
    fun levelKey(station: Station): String = "$id|${station.zhKey}"
}

internal object KansaiWave3AWiringSpec {
    val KITA_OSAKA_NB = KansaiWave3ALine(
        id = "kitaosaka:NB", zhName = "北大阪急行",
        stations = listOf(
            Station("M06", "箕面萱野", "箕面萱野", "Minoh-kayano", "みのおかやの", Risk.HIGH, "kitaosaka|箕面萱野", Status.NEW),
            Station("M07", "箕面船場阪大前", "箕面船場阪大前", "Minoh-semba-handai-mae", "みのおせんばはんだいまえ", Risk.HIGH, "kitaosaka|箕面船場阪大前", Status.NEW),
            Station("M08", "千里中央", "千里中央", "Senri-chuo", "せんりちゅうおう", Risk.MEDIUM, "kitaosaka|千里中央", Status.NEW),
            Station("M09", "桃山台", "桃山台", "Momoyamadai", "ももやまだい", Risk.MEDIUM, "kitaosaka|桃山台", Status.NEW),
            Station("M10", "綠地公園", "緑地公園", "Ryokuchi-koen", "りょくちこうえん", Risk.MEDIUM, "kitaosaka|綠地公園", Status.NEW),
            Station("M11", "江坂", "江坂", "Esaka", "えさか", Risk.MEDIUM, "osakametro|江坂", Status.EXISTING),
        ),
    )

    val HANKYU_KOBE = KansaiWave3ALine(
        id = "hankyu:HKKB", zhName = "阪急神戶線",
        stations = listOf(
            Station("HK-01K", "大阪梅田", "大阪梅田", "Osaka-umeda", "おおさかうめだ", Risk.LOW, "hankyu|大阪梅田", Status.EXISTING),
            Station("HK-02", "中津", "中津", "Nakatsu", "なかつ", Risk.LOW, "hankyu|中津", Status.NEW),
            Station("HK-03K", "十三", "十三", "Juso", "じゅうそう", Risk.HIGH, "hankyu|十三", Status.EXISTING),
            Station("HK-04", "神崎川", "神崎川", "Kanzakigawa", "かんざきがわ", Risk.HIGH, "hankyu|神崎川", Status.NEW),
            Station("HK-05", "園田", "園田", "Sonoda", "そのだ", Risk.HIGH, "hankyu|園田", Status.NEW),
            Station("HK-06", "塚口", "塚口", "Tsukaguchi", "つかぐち", Risk.HIGH, "hankyu|塚口", Status.NEW),
            Station("HK-07", "武庫之莊", "武庫之荘", "Mukonoso", "むこのそう", Risk.HIGH, "hankyu|武庫之莊", Status.NEW),
            Station("HK-08", "西宮北口", "西宮北口", "Nishinomiya-kitaguchi", "にしのみやきたぐち", Risk.MEDIUM, "hankyu|西宮北口", Status.NEW),
            Station("HK-09", "夙川", "夙川", "Shukugawa", "しゅくがわ", Risk.HIGH, "hankyu|夙川", Status.NEW),
            Station("HK-10", "蘆屋川", "芦屋川", "Ashiyagawa", "あしやがわ", Risk.MEDIUM, "hankyu|蘆屋川", Status.NEW),
            Station("HK-11", "岡本", "岡本", "Okamoto", "おかもと", Risk.MEDIUM, "hankyu|岡本", Status.NEW),
            Station("HK-12", "御影", "御影", "Mikage", "みかげ", Risk.MEDIUM, "hankyu|御影", Status.NEW),
            Station("HK-13", "六甲", "六甲", "Rokko", "ろっこう", Risk.MEDIUM, "hankyu|六甲", Status.NEW),
            Station("HK-14", "王子公園", "王子公園", "Oji-koen", "おうじこうえん", Risk.HIGH, "hankyu|王子公園", Status.NEW),
            Station("HK-15", "春日野道", "春日野道", "Kasuganomichi", "かすがのみち", Risk.MEDIUM, "hankyu|春日野道", Status.NEW),
            Station("HK-16", "神戶三宮", "神戸三宮", "Kobe-sannomiya", "こうべさんのみや", Risk.LOW, "hankyu|神戶三宮", Status.NEW),
        ),
    )

    val HANKYU_TAKARAZUKA = KansaiWave3ALine(
        id = "hankyu:HKTB", zhName = "阪急寶塚線",
        stations = listOf(
            Station("HK-01T", "大阪梅田", "大阪梅田", "Osaka-umeda", "おおさかうめだ", Risk.LOW, "hankyu|大阪梅田", Status.EXISTING),
            Station("HK-02T", "中津", "中津", "Nakatsu", "なかつ", Risk.LOW, "hankyu|中津", Status.SHARED),
            Station("HK-03T", "十三", "十三", "Juso", "じゅうそう", Risk.HIGH, "hankyu|十三", Status.EXISTING),
            Station("HK-41", "三國", "三国", "Mikuni", "みくに", Risk.MEDIUM, "hankyu|三國", Status.NEW),
            Station("HK-42", "庄內", "庄内", "Shonai", "しょうない", Risk.HIGH, "hankyu|庄內", Status.NEW),
            Station("HK-43", "服部天神", "服部天神", "Hattori-tenjin", "はっとりてんじん", Risk.HIGH, "hankyu|服部天神", Status.NEW),
            Station("HK-44", "曾根", "曽根", "Sone", "そね", Risk.HIGH, "hankyu|曾根", Status.NEW),
            Station("HK-45", "岡町", "岡町", "Okamachi", "おかまち", Risk.MEDIUM, "hankyu|岡町", Status.NEW),
            Station("HK-46", "豐中", "豊中", "Toyonaka", "とよなか", Risk.MEDIUM, "hankyu|豐中", Status.NEW),
            Station("HK-47", "螢池", "蛍池", "Hotarugaike", "ほたるがいけ", Risk.HIGH, "hankyu|螢池", Status.NEW),
            Station("HK-48", "石橋阪大前", "石橋阪大前", "Ishibashi handai-mae", "いしばしはんだいまえ", Risk.HIGH, "hankyu|石橋阪大前", Status.NEW),
            Station("HK-49", "池田", "池田", "Ikeda", "いけだ", Risk.MEDIUM, "hankyu|池田", Status.NEW),
            Station("HK-50", "川西能勢口", "川西能勢口", "Kawanishi-noseguchi", "かわにしのせぐち", Risk.HIGH, "hankyu|川西能勢口", Status.NEW),
            Station("HK-51", "雲雀丘花屋敷", "雲雀丘花屋敷", "Hibarigaoka-hanayashiki", "ひばりがおかはなやしき", Risk.HIGH, "hankyu|雲雀丘花屋敷", Status.NEW),
            Station("HK-52", "山本", "山本", "Yamamoto", "やまもと", Risk.MEDIUM, "hankyu|山本", Status.NEW),
            Station("HK-53", "中山觀音", "中山観音", "Nakayama-kannon", "なかやまかんのん", Risk.HIGH, "hankyu|中山觀音", Status.NEW),
            Station("HK-54", "賣布神社", "売布神社", "Mefu-jinja", "めふじんじゃ", Risk.HIGH, "hankyu|賣布神社", Status.NEW),
            Station("HK-55", "清荒神", "清荒神", "Kiyoshikojin", "きよしこうじん", Risk.HIGH, "hankyu|清荒神", Status.NEW),
            Station("HK-56", "寶塚", "宝塚", "Takarazuka", "たからづか", Risk.MEDIUM, "hankyu|寶塚", Status.NEW),
        ),
    )

    val TANIMACHI = KansaiWave3ALine(
        id = "osakametro:T", zhName = "谷町線",
        stations = listOf(
            Station("T11", "大日", "大日", "Dainichi", "だいにち", Risk.HIGH, "osakametro|大日", Status.NEW),
            Station("T12", "守口", "守口", "Moriguchi", "もりぐち", Risk.MEDIUM, "osakametro|守口", Status.NEW),
            Station("T13", "太子橋今市", "太子橋今市", "Taishibashi-Imaichi", "たいしばしいまいち", Risk.HIGH, "osakametro|太子橋今市", Status.NEW),
            Station("T14", "千林大宮", "千林大宮", "Sembayashi-Omiya", "せんばやしおおみや", Risk.HIGH, "osakametro|千林大宮", Status.NEW),
            Station("T15", "關目高殿", "関目高殿", "Sekime-Takadono", "せきめたかどの", Risk.HIGH, "osakametro|關目高殿", Status.NEW),
            Station("T16", "野江內代", "野江内代", "Noe-Uchindai", "のえうちんだい", Risk.HIGH, "osakametro|野江內代", Status.NEW),
            Station("T17", "都島", "都島", "Miyakojima", "みやこじま", Risk.HIGH, "osakametro|都島", Status.NEW),
            Station("T18", "天神橋筋六丁目", "天神橋筋六丁目", "Tenjimbashisuji 6-chome", "てんじんばしすじろくちょうめ", Risk.HIGH, "osakametro|天神橋筋六丁目", Status.NEW),
            Station("T19", "中崎町", "中崎町", "Nakazakicho", "なかざきちょう", Risk.MEDIUM, "osakametro|中崎町", Status.NEW),
            Station("T20", "東梅田", "東梅田", "Higashi-Umeda", "ひがしうめだ", Risk.MEDIUM, "osakametro|東梅田", Status.NEW),
            Station("T21", "南森町", "南森町", "Minami-morimachi", "みなみもりまち", Risk.MEDIUM, "osakametro|南森町", Status.NEW),
            Station("T22", "天滿橋", "天満橋", "Temmabashi", "てんまばし", Risk.MEDIUM, "osakametro|天滿橋", Status.NEW),
            Station("T23", "谷町四丁目", "谷町四丁目", "Tanimachi 4-chome", "たにまちよんちょうめ", Risk.HIGH, "osakametro|谷町四丁目", Status.SHARED),
            Station("T24", "谷町六丁目", "谷町六丁目", "Tanimachi 6-chome", "たにまちろくちょうめ", Risk.MEDIUM, "osakametro|谷町六丁目", Status.NEW),
            Station("T25", "谷町九丁目", "谷町九丁目", "Tanimachi 9-chome", "たにまちきゅうちょうめ", Risk.MEDIUM, "osakametro|谷町九丁目", Status.NEW),
            Station("T26", "四天王寺前夕陽丘", "四天王寺前夕陽ケ丘", "Shitennoji-mae Yuhigaoka", "してんのうじまえゆうひがおか", Risk.HIGH, "osakametro|四天王寺前夕陽丘", Status.NEW),
            Station("T27", "天王寺", "天王寺", "Tennoji", "てんのうじ", Risk.MEDIUM, "osakametro|天王寺", Status.EXISTING),
            Station("T28", "阿倍野", "阿倍野", "Abeno", "あべの", Risk.MEDIUM, "osakametro|阿倍野", Status.NEW),
            Station("T29", "文之里", "文の里", "Fuminosato", "ふみのさと", Risk.HIGH, "osakametro|文之里", Status.NEW),
            Station("T30", "田邊", "田辺", "Tanabe", "たなべ", Risk.MEDIUM, "osakametro|田邊", Status.NEW),
            Station("T31", "駒川中野", "駒川中野", "Komagawa-Nakano", "こまがわなかの", Risk.MEDIUM, "osakametro|駒川中野", Status.NEW),
            Station("T32", "平野", "平野", "Hirano", "ひらの", Risk.MEDIUM, "osakametro|平野", Status.NEW),
            Station("T33", "喜連瓜破", "喜連瓜破", "Kire-Uriwari", "きれうりわり", Risk.HIGH, "osakametro|喜連瓜破", Status.NEW),
            Station("T34", "出戶", "出戸", "Deto", "でと", Risk.HIGH, "osakametro|出戶", Status.NEW),
            Station("T35", "長原", "長原", "Nagahara", "ながはら", Risk.MEDIUM, "osakametro|長原", Status.NEW),
            Station("T36", "八尾南", "八尾南", "Yaominami", "やおみなみ", Risk.HIGH, "osakametro|八尾南", Status.NEW),
        ),
    )

    /** The four lines in the contract's order. */
    val LINES: List<KansaiWave3ALine> = listOf(KITA_OSAKA_NB, HANKYU_KOBE, HANKYU_TAKARAZUKA, TANIMACHI)

    /**
     * Decision 1369 §1: 67 rows, 6 on stations the map has, 2 on a station another row
     * builds, 59 new.
     */
    const val EXPECTED_ROWS = 67
    const val EXPECTED_NEW_STATIONS = 59
    val EXPECTED_NEW_BY_LINE: Map<String, Int> =
        mapOf("kitaosaka:NB" to 5, "hankyu:HKKB" to 14, "hankyu:HKTB" to 16, "osakametro:T" to 24)

    /**
     * Stations Wave 3A builds when it is wired before 3B: the 59 plus Tanimachi 4-chome,
     * which the contract counts in the Chuo Line's C18.
     */
    const val EXPECTED_FIRST_BUILT = 60
}

// Joins

/** Rows that are one station body (the contract's `shared`). */
internal data class KansaiWave3AJoin(
    val canonicalStationKey: String,
    /** `<line>|<code>` of every row, Wave 3A's and the other lines'. */
    val members: List<String>,
    val kind: Kind,
    /**
     * A member line's operator differs from the station body's (Kita-Osaka Kyuko at the
     * Midosuji Line's Esaka).
     */
    val crossesOperators: Boolean,
) {
    enum class Kind {
        /** The station is on a line the map already sells. */
        EXISTING_LINE,

        /** Two Wave 3A rows: the first builds it, the other reuses it. */
        WITHIN_WAVE,

        /** A Wave 3A row and a row of a later wave, which owns the count. */
        CROSS_WAVE,
    }

    companion object {
        val WAVE3_A: List<KansaiWave3AJoin> = listOf(
            KansaiWave3AJoin("hankyu|大阪梅田", listOf("hankyu:HK|HK-01", "hankyu:HKKB|HK-01K", "hankyu:HKTB|HK-01T"), Kind.EXISTING_LINE, crossesOperators = false),
            KansaiWave3AJoin("hankyu|十三", listOf("hankyu:HK|HK-03", "hankyu:HKKB|HK-03K", "hankyu:HKTB|HK-03T"), Kind.EXISTING_LINE, crossesOperators = false),
            KansaiWave3AJoin("osakametro|江坂", listOf("osakametro:M|M11", "kitaosaka:NB|M11"), Kind.EXISTING_LINE, crossesOperators = true),
            KansaiWave3AJoin("osakametro|天王寺", listOf("osakametro:M|M23", "osakametro:T|T27"), Kind.EXISTING_LINE, crossesOperators = false),
            KansaiWave3AJoin("hankyu|中津", listOf("hankyu:HKKB|HK-02", "hankyu:HKTB|HK-02T"), Kind.WITHIN_WAVE, crossesOperators = false),
            KansaiWave3AJoin("osakametro|谷町四丁目", listOf("osakametro:T|T23", "osakametro:C|C18"), Kind.CROSS_WAVE, crossesOperators = false),
        )
    }
}

// Levels

/**
 * What Waves 3A and 3B need of iOS's `RealTrackLevel` (RealLineSharedCorridor.swift):
 * where a real line's track is at a place, under the ground, on it, or over it on a
 * viaduct, and what the game declares today. Android's purchase does not read it; this
 * copy only answers the two checkers.
 */
internal enum class KansaiWave3ARealTrackLevel(val rawValue: Int) {
    UNDERGROUND(-1),
    GROUND(0),
    ELEVATED(1),
    ;

    /** A declared level and which of two lines on one level stands higher. */
    data class Declared(val level: Level, val tier: Int)

    companion object {
        /**
         * The real level of a line's station where a map's structure data does not say it,
         * by `<line>|<station>`.
         */
        val DECLARED: Map<String, Declared> = mapOf(
            "jrwest:A|新大阪" to Declared(Level.GROUND, 0),
            "osakametro:M|新大阪" to Declared(Level.ELEVATED, 0),
            "sanyoshinkansen:SYK|新大阪" to Declared(Level.ELEVATED, 1),
            "tokaidoshinkansen:TK|新大阪" to Declared(Level.ELEVATED, 1),
            "osakametro:M|梅田" to Declared(Level.UNDERGROUND, 0),
            "hankyu:HK|大阪梅田" to Declared(Level.ELEVATED, 0),
            "jrwest:A|大阪" to Declared(Level.ELEVATED, 0),
            "jrwest:O|大阪" to Declared(Level.ELEVATED, 0),
            // Decision 1301: Kyoto Station, where JR Kyoto Line (tracks 0–10)
            // stands on the ground parallel 66 m north of the Tokaido Shinkansen's
            // elevated viaduct (tracks 11–14). Parallel (not crossing), so not a
            // storey, but keeps JR on the ground whichever line is bought first.
            "jrwest:A|京都" to Declared(Level.GROUND, 0),
            "tokaidoshinkansen:TK|京都" to Declared(Level.ELEVATED, 0),
            // Decision 1303: Haruka stops on Kyoto Track 30 (ground), Shin-Osaka
            // west ground tracks, Umekita Underground at Osaka, and Tennoji's
            // ground cutting beside Loop Line, while Hanwa Line terminates on
            // Tennoji's 5 m upper deck (`Map3DTennojiStation`).
            "jrwest:HRK|京都" to Declared(Level.GROUND, 0),
            "jrwest:HRK|新大阪" to Declared(Level.GROUND, 0),
            "jrwest:HRK|大阪" to Declared(Level.UNDERGROUND, 0),
            "osakametro:M|天王寺" to Declared(Level.UNDERGROUND, 0),
            "jrwest:O|天王寺" to Declared(Level.GROUND, 0),
            "jrwest:HRK|天王寺" to Declared(Level.GROUND, 0),
            "jrwest:R|天王寺" to Declared(Level.ELEVATED, 0),
            "jrwest:R|日根野" to Declared(Level.GROUND, 0),
            "jrwest:S|日根野" to Declared(Level.GROUND, 0),
            "jrwest:HRK|日根野" to Declared(Level.GROUND, 0),
            // Decision 1333: the Loop Line passes below Hanshin at
            // Nishikujo and above Kintetsu at Tsuruhashi.
            "jrwest:O|西九條" to Declared(Level.ELEVATED, 0),
            "hanshin:HSN|西九條" to Declared(Level.ELEVATED, 1),
            "kintetsu:A|鶴橋" to Declared(Level.ELEVATED, 0),
            "jrwest:O|鶴橋" to Declared(Level.ELEVATED, 1),
            "hanshin:HS|大阪梅田" to Declared(Level.UNDERGROUND, 0),
            "osakametro:M|難波" to Declared(Level.UNDERGROUND, 0),
            "hanshin:HSN|大阪難波" to Declared(Level.UNDERGROUND, 0),
            "kintetsu:A|大阪難波" to Declared(Level.UNDERGROUND, 0),
            // Decision 1349: Keihan's viaduct crosses over the Loop Line's at
            // Kyobashi, and Nankai's over it at Shin-Imamiya. Keihan's
            // Yodoyabashi and its Nakanoshima Line's Naniwabashi and Oebashi,
            // each within 450 m of another, are stations of their own; the
            // Nakanoshima Line passes under the Midosuji Line beside Oebashi.
            "jrwest:O|京橋" to Declared(Level.ELEVATED, 0),
            "keihan:KH|京橋" to Declared(Level.ELEVATED, 1),
            "jrwest:O|新今宮" to Declared(Level.ELEVATED, 0),
            "nankai:NK|新今宮" to Declared(Level.ELEVATED, 1),
            "keihan:KH|淀屋橋" to Declared(Level.UNDERGROUND, 0),
            "keihan:KHN|浪花橋" to Declared(Level.UNDERGROUND, 0),
            "keihan:KHN|大江橋" to Declared(Level.UNDERGROUND, 0),
            // Decision 1823: Minquan West Road, where the Red Line's island
            // (B1) crosses over the Orange Line's (B3), the transfer hall
            // between them. The Orange Line's two branches are one track there
            // (``SharedCorridorSpec/xinzhuangOnLuzhou``).
            "trtc:R|民權西路" to Declared(Level.UNDERGROUND, 1),
            "trtc:O_LUZHOU|民權西路" to Declared(Level.UNDERGROUND, 0),
            "trtc:O_XINZHUANG|民權西路" to Declared(Level.UNDERGROUND, 0),
        )

        /** [DECLARED] for the station [station] of line [line]. */
        fun declared(line: String, station: String): Declared? = DECLARED["$line|$station"]
    }
}

/** A level and tier as [Level.DECLARED] holds them. */
internal data class KansaiWave3ALevel(val level: Level, val tier: Int)

/**
 * The level declarations Wave 3A's wiring adds to [Level.DECLARED]
 * (the contract's `trackLevels` of the four lines), and the line-station pairs it must
 * leave out.
 */
internal object KansaiWave3ATrackLevels {
    val DECLARED: Map<String, KansaiWave3ALevel> = mapOf(
        // Beside the Kyoto Line's elevated Osaka-umeda (decision 1273).
        "hankyu:HKKB|大阪梅田" to KansaiWave3ALevel(Level.ELEVATED, 0),
        "hankyu:HKTB|大阪梅田" to KansaiWave3ALevel(Level.ELEVATED, 0),
        // Higashi-Umeda is under the ground and its own station, 374 m
        // from the Midosuji Line's Umeda (the boundary below).
        "osakametro:T|東梅田" to KansaiWave3ALevel(Level.UNDERGROUND, 0),
        "osakametro:T|天滿橋" to KansaiWave3ALevel(Level.UNDERGROUND, 0),
        // Above the Chuo Line's platforms (3B, tier 0).
        "osakametro:T|谷町四丁目" to KansaiWave3ALevel(Level.UNDERGROUND, 1),
        // Below the Midosuji Line's Tennoji (tier 0).
        "osakametro:T|天王寺" to KansaiWave3ALevel(Level.UNDERGROUND, -1),
    )

    /**
     * Left out: Hankyu's and JR's Takarazuka are two stations and neither is declared;
     * Juso is one ground station of Hankyu's three lines.
     */
    val UNDECLARED: List<String> = listOf(
        "hankyu:HKTB|寶塚",
        "jrwest:G|寶塚",
        "hankyu:HK|十三",
        "hankyu:HKKB|十三",
        "hankyu:HKTB|十三",
    )

    /** What the game declares today, read from [Level.DECLARED]. */
    val existing: Map<String, KansaiWave3ALevel>
        get() = Level.DECLARED.mapValues { KansaiWave3ALevel(it.value.level, it.value.tier) }
}

// Readings

/**
 * The Japanese readings of Wave 3A's medium- and high-risk station names, by each name a
 * saved station may bear (Traditional Chinese and Japanese), in the form iOS's
 * `CabAnnouncerPronunciation` keeps for Kansai.
 */
internal object KansaiWave3APronunciationOverrides {
    data class Entry(
        val zhKey: String,
        val jaName: String,
        val reading: String,
        val risk: Risk,
    )

    /** One entry per station name, in line order. */
    val entries: List<Entry> get() = collect(Spec.LINES)

    fun collect(lines: List<KansaiWave3ALine>): List<Entry> {
        val seen = mutableSetOf<String>()
        return lines.flatMap { it.stations }
            .filter { it.ttsRisk != Risk.LOW && seen.add(it.zhKey) }
            .map { Entry(zhKey = it.zhKey, jaName = it.jaName, reading = it.hiraganaReading, risk = it.ttsRisk) }
    }

    /** Display name (either language) to reading. */
    val japanese: Map<String, String>
        get() = entries.flatMap { entry -> listOf(entry.zhKey, entry.jaName).filter { it != entry.reading }.map { it to entry.reading } }.toMap()

    /** Hiragana, with the long-vowel mark. */
    fun isHiragana(text: String): Boolean = text.isNotEmpty() && text.all { it in '\u3041'..'\u309F' || it == '\u30FC' }
}

// Trains

/** The trains each Wave 3A line is to run, as iOS's `Map3DRealTrains.formation` draws them. */
internal data class KansaiWave3AFleetPlan(
    val line: String,
    val modelKey: String,
    val cars: Int,
    /** The set the line's odd-numbered trains are drawn as, if any. */
    val alternateKey: String?,
    /** Additional sets drawn on selected runs (`Map3DRealTrains.Formation.runs`). */
    val runKeys: Set<String> = emptySet(),
    val status: Status,
) {
    enum class Status {
        /**
         * The map already draws the line with this model, cars and alternate
         * (`Map3DRealTrains.japanFormation`).
         */
        DRAWN,

        /**
         * The map names no train for the line yet and draws boxes; the model is the
         * nearest the game has, to stand in when the line is wired.
         */
        STAND_IN_NOT_MAPPED,
    }

    companion object {
        val WAVE3_A: List<KansaiWave3AFleetPlan> = listOf(
            // Decision 1455 / 1467: the Kita-Osaka Kyuko's 9000 series, its odd-numbered
            // trains the Midosuji Line's 30000 series running through to Minoh-kayano,
            // and every fourth run the 8000 series.
            KansaiWave3AFleetPlan(
                line = "kitaosaka:NB", modelKey = "kitaOsaka9000", cars = 10,
                alternateKey = "osakaMetro30000", runKeys = setOf("kitaOsaka8000"), status = Status.DRAWN,
            ),
            // Decision 1450 / 1465 / 1466: Hankyu's 1000 series on both lines, with the
            // 8000 series on Kobe and the 9000 series on Takarazuka as their odd-numbered
            // alternate fleets.
            KansaiWave3AFleetPlan(line = "hankyu:HKKB", modelKey = "hankyu1000", cars = 8, alternateKey = "hankyu8000", status = Status.DRAWN),
            KansaiWave3AFleetPlan(line = "hankyu:HKTB", modelKey = "hankyu1000", cars = 8, alternateKey = "hankyu9000", status = Status.DRAWN),
            // Decision 1464: the Tanimachi Line's own six-car 22 series with Kyomurasaki
            // purple bands.
            KansaiWave3AFleetPlan(line = "osakametro:T", modelKey = "osakaMetro22", cars = 6, alternateKey = null, status = Status.DRAWN),
        )
    }
}

// Boundaries

/** What the checker finds wrong. */
internal sealed interface KansaiWave3AWiringProblem {
    data class DuplicateCode(val at: String) : Problem
    data class EmptyField(val at: String) : Problem
    data class NotHiragana(val at: String) : Problem
    data class WrittenTextMismatch(val at: String) : Problem
    data class CountMismatch(val at: String) : Problem

    /** Two station bodies that must stay apart are one. */
    data class Merged(val a: String, val b: String) : Problem
    data class JoinBroken(val at: String) : Problem
    data class UnjoinedRow(val at: String) : Problem

    /** A boundary relies on a level declaration that is missing. */
    data class MissingLevel(val at: String) : Problem
    data class LevelConflict(val at: String) : Problem
    data class MustStayUndeclared(val at: String) : Problem
    data class ReadingConflict(val at: String) : Problem
}

/**
 * Two station bodies that must never be merged, and how the purchase is kept from merging
 * them.
 */
internal data class KansaiWave3AStationBoundary(
    val name: String,
    val ours: String,
    val theirs: String,
    /** `<line>|<code>` of the Wave 3A row and of the other station's row. */
    val ourRow: String,
    val theirRow: String,
    val sameOperator: Boolean,
    /** The distance between the contract's candidate coordinates. */
    val candidateMetres: Int,
    val safeguard: Safeguard,
) {
    sealed interface Safeguard {
        /**
         * Within the 450 m junction reach of one operator: both lines' stations are
         * declared, with no name in common (iOS's `RealStationIdentity`).
         */
        data class DeclaredLevels(val ours: String, val theirs: String) : Safeguard

        /** Neither line declares the station; the two keep their own station bodies. */
        data class BothUndeclared(val ours: String, val theirs: String) : Safeguard

        /** Different operators and station bodies. */
        data object DistinctStationBodies : Safeguard
    }
}

internal data class KansaiWave3AStationBoundaryChecker(
    val lines: List<KansaiWave3ALine> = Spec.LINES,
    val joins: List<KansaiWave3AJoin> = KansaiWave3AJoin.WAVE3_A,
    val levels: Map<String, KansaiWave3ALevel> = KansaiWave3ATrackLevels.DECLARED,
    val undeclared: List<String> = KansaiWave3ATrackLevels.UNDECLARED,
    val existingLevels: Map<String, KansaiWave3ALevel> = KansaiWave3ATrackLevels.existing,
) {
    companion object {
        val BOUNDARIES: List<Boundary> = listOf(
            Boundary(
                name = "東梅田≠梅田", ours = "osakametro|東梅田", theirs = "osakametro|梅田",
                ourRow = "osakametro:T|T20", theirRow = "osakametro:M|M16", sameOperator = true, candidateMetres = 374,
                safeguard = Safeguard.DeclaredLevels(ours = "osakametro:T|東梅田", theirs = "osakametro:M|梅田"),
            ),
            Boundary(
                name = "阪急寶塚≠JR寶塚", ours = "hankyu|寶塚", theirs = "jrwest|寶塚",
                ourRow = "hankyu:HKTB|HK-56", theirRow = "jrwest:G|JR-G56", sameOperator = false, candidateMetres = 202,
                safeguard = Safeguard.BothUndeclared(ours = "hankyu:HKTB|寶塚", theirs = "jrwest:G|寶塚"),
            ),
            Boundary(
                name = "阪急中津≠地鐵中津", ours = "hankyu|中津", theirs = "osakametro|中津",
                ourRow = "hankyu:HKKB|HK-02", theirRow = "osakametro:M|M15", sameOperator = false, candidateMetres = 483,
                safeguard = Safeguard.DistinctStationBodies,
            ),
            Boundary(
                name = "阪急塚口≠JR塚口", ours = "hankyu|塚口", theirs = "jrwest|塚口",
                ourRow = "hankyu:HKKB|HK-06", theirRow = "jrwest:G|JR-G50", sameOperator = false, candidateMetres = 822,
                safeguard = Safeguard.DistinctStationBodies,
            ),
        )

        /** The contract's `separate` groups with a Wave 3A station: no two keys of a group are one station. */
        val SEPARATE_GROUPS: List<List<String>> = listOf(
            listOf("hankyu|大阪梅田", "hanshin|大阪梅田", "jrwest|大阪", "osakametro|梅田", "osakametro|東梅田", "osakametro|西梅田", "jrwest|北新地"),
            listOf("hankyu|中津", "osakametro|中津"),
            listOf("hankyu|寶塚", "jrwest|寶塚"),
            listOf("hankyu|塚口", "jrwest|塚口"),
        )

        /**
         * The station body a row of [on] names unless a join says otherwise: its
         * operator's, by its Chinese name.
         */
        fun naturalKey(of: Station, on: KansaiWave3ALine): String = "${pieces(on.id, ':').firstOrNull() ?: on.id}|${of.zhKey}"

        /** Swift's `split`, which leaves the empty pieces out. */
        private fun pieces(text: String, separator: Char): List<String> = text.split(separator).filter { it.isNotEmpty() }
    }

    private data class Row(val line: KansaiWave3ALine, val station: Station) {
        val reference: String get() = line.row(station)
    }

    private val rows: List<Row> get() = lines.flatMap { line -> line.stations.map { Row(line, it) } }

    private fun station(reference: String): Station? = rows.firstOrNull { it.reference == reference }?.station

    private fun level(key: String): KansaiWave3ALevel? = levels[key] ?: existingLevels[key]

    /** Everything wrong with the tables, each problem once, in the order iOS finds it. */
    fun problems(): List<Problem> = buildList {
        checkRows(this)
        checkCounts(this)
        checkJoins(this)
        checkLevels(this)
        checkStationBodies(this)
        checkBoundaries(this)
        checkSeparateGroups(this)
        checkReadings(this)
    }.distinct()

    /** Rows: unique codes, no blank field, hiragana readings, voice text. */
    private fun checkRows(found: MutableList<Problem>) {
        for (line in lines) {
            val codes = mutableSetOf<String>()
            for (station in line.stations) {
                val reference = line.row(station)
                if (!codes.add(station.code)) found += Problem.DuplicateCode(reference)
                val fields = listOf(
                    station.code, station.zhKey, station.jaName, station.enName, station.hiraganaReading, station.canonicalStationKey,
                )
                if (fields.any { it.isBlank() }) found += Problem.EmptyField(reference)
                if (!Pronunciation.isHiragana(station.hiraganaReading)) found += Problem.NotHiragana(reference)
                if (station.ttsRisk != Risk.LOW && station.writtenTextJa != station.hiraganaReading) {
                    found += Problem.WrittenTextMismatch(reference)
                }
            }
        }
    }

    private fun checkCounts(found: MutableList<Problem>) {
        val rows = rows
        if (rows.size != Spec.EXPECTED_ROWS) found += Problem.CountMismatch("rows ${rows.size}")
        val new = rows.filter { it.station.status == Status.NEW }
        if (new.size != Spec.EXPECTED_NEW_STATIONS) found += Problem.CountMismatch("new ${new.size}")
        if (new.distinctBy { it.station.canonicalStationKey }.size != new.size) found += Problem.CountMismatch("new rows sharing a body")
        for (line in lines) {
            if (line.stations.count { it.status == Status.NEW } != Spec.EXPECTED_NEW_BY_LINE[line.id]) found += Problem.CountMismatch(line.id)
        }
        val crossWave = joins.filter { it.kind == KansaiWave3AJoin.Kind.CROSS_WAVE }.map { it.canonicalStationKey }.toSet()
        val firstBuilt = rows.map { it.station }
            .filter { it.status == Status.NEW || it.canonicalStationKey in crossWave }
            .map { it.canonicalStationKey }.toSet()
        if (firstBuilt.size != Spec.EXPECTED_FIRST_BUILT) found += Problem.CountMismatch("first built ${firstBuilt.size}")
    }

    /** Joins: every member row of Wave 3A names the join's body, and every row that builds nothing is in one. */
    private fun checkJoins(found: MutableList<Problem>) {
        val joinedRows = mutableSetOf<String>()
        for (join in joins) {
            val broken = Problem.JoinBroken(join.canonicalStationKey)
            val ownMembers = join.members.filter { member -> lines.any { member.startsWith("${it.id}|") } }
            if (ownMembers.isEmpty()) found += broken
            val statuses = mutableListOf<Status>()
            for (member in ownMembers) {
                joinedRows += member
                val station = station(member)
                if (station == null || station.canonicalStationKey != join.canonicalStationKey) {
                    found += Problem.JoinBroken(member)
                    continue
                }
                statuses += station.status
            }
            val operators = join.members.mapNotNull { pieces(it, ':').firstOrNull() }.toSet()
            val body = pieces(join.canonicalStationKey, '|').firstOrNull() ?: ""
            if ((operators != setOf(body)) != join.crossesOperators) found += broken
            val expected = when (join.kind) {
                KansaiWave3AJoin.Kind.EXISTING_LINE -> statuses.all { it == Status.EXISTING }
                KansaiWave3AJoin.Kind.WITHIN_WAVE ->
                    statuses.count { it == Status.NEW } == 1 && statuses.count { it == Status.SHARED } == statuses.size - 1
                KansaiWave3AJoin.Kind.CROSS_WAVE -> statuses.all { it == Status.SHARED }
            }
            if (!expected) found += broken
        }
        for (row in rows) {
            if (row.station.status != Status.NEW && row.reference !in joinedRows) found += Problem.UnjoinedRow(row.reference)
        }
    }

    /** Levels: Wave 3A's agree with the game's, and the left-out stay out. */
    private fun checkLevels(found: MutableList<Problem>) {
        for (key in levels.keys.sorted()) {
            val have = existingLevels[key]
            if (have != null && have != levels[key]) found += Problem.LevelConflict(key)
        }
        for (key in undeclared) if (level(key) != null) found += Problem.MustStayUndeclared(key)
    }

    /**
     * Station bodies: a row names its operator's station by its name, but where a join
     * across operators says otherwise (Esaka).
     */
    private fun checkStationBodies(found: MutableList<Problem>) {
        val acrossOperators = joins.filter { it.crossesOperators }.flatMap { it.members }.toSet()
        for (row in rows) {
            if (row.reference in acrossOperators) continue
            val natural = naturalKey(of = row.station, on = row.line)
            if (row.station.canonicalStationKey != natural) found += Problem.Merged(natural, row.station.canonicalStationKey)
        }
    }

    private fun checkBoundaries(found: MutableList<Problem>) {
        for (boundary in BOUNDARIES) {
            val merged = Problem.Merged(boundary.ours, boundary.theirs)
            val station = station(boundary.ourRow)
            if (station == null) {
                found += Problem.JoinBroken(boundary.ourRow)
            } else if (station.canonicalStationKey != boundary.ours) {
                found += Problem.Merged(boundary.ours, station.canonicalStationKey)
            }
            if (rows.any { it.station.canonicalStationKey == boundary.theirs }) found += merged
            if (joins.any { boundary.ourRow in it.members && boundary.theirRow in it.members }) found += merged
            when (val safeguard = boundary.safeguard) {
                is Safeguard.DeclaredLevels -> {
                    for (key in listOf(safeguard.ours, safeguard.theirs)) if (level(key) == null) found += Problem.MissingLevel(key)
                    if (pieces(safeguard.ours, '|').lastOrNull() == pieces(safeguard.theirs, '|').lastOrNull()) found += merged
                }
                is Safeguard.BothUndeclared ->
                    for (key in listOf(safeguard.ours, safeguard.theirs)) {
                        if (level(key) != null || key !in undeclared) found += Problem.MustStayUndeclared(key)
                    }
                Safeguard.DistinctStationBodies -> if (boundary.ours == boundary.theirs) found += merged
            }
        }
    }

    /** No join puts two keys of a separate group in one station. */
    private fun checkSeparateGroups(found: MutableList<Problem>) {
        for (join in joins) {
            val keys = rows.filter { it.reference in join.members }.map { naturalKey(of = it.station, on = it.line) }.toSet() +
                join.canonicalStationKey
            for (group in SEPARATE_GROUPS) {
                val inside = group.filter { it in keys }
                if (inside.size > 1) found += Problem.Merged(inside[0], inside[1])
            }
        }
    }

    /** Readings: one reading per name. */
    private fun checkReadings(found: MutableList<Problem>) {
        val readings = mutableMapOf<String, String>()
        for (station in rows.map { it.station }) {
            if (station.ttsRisk == Risk.LOW) continue
            for (key in listOf(station.zhKey, station.jaName)) {
                val earlier = readings.put(key, station.hiraganaReading)
                if (earlier != null && earlier != station.hiraganaReading) found += Problem.ReadingConflict(key)
            }
        }
    }
}
