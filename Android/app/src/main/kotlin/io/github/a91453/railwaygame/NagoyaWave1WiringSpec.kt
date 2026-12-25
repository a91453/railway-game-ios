package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.NagoyaWave1PlateauStation.Level.ELEVATED
import io.github.a91453.railwaygame.NagoyaWave1PlateauStation.Level.ELEVATED_UPPER
import io.github.a91453.railwaygame.NagoyaWave1PlateauStation.Level.GROUND
import io.github.a91453.railwaygame.NagoyaWave1PlateauStation.Level.NOT_BUILT
import io.github.a91453.railwaygame.NagoyaWave1PlateauStation.Level.UNDERGROUND
import io.github.a91453.railwaygame.NagoyaWave1TTSRisk.HIGH
import io.github.a91453.railwaygame.NagoyaWave1TTSRisk.LOW
import io.github.a91453.railwaygame.NagoyaWave1TTSRisk.MEDIUM
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/*
 * Decision 2115: the Android 1:1 copy of iOS's decision 1476
 * (`Sources/GamePresentation/NagoyaWave1WiringSpec.swift`), itself held to
 * decision 1405's Nagoya Wave 1 contract
 * (`tools/nagoya-map/nagoya_wave1_spec.json`, with decision 1436's airport
 * amendment) and decision 1472's readiness tables
 * (`tools/nagoya-map/nagoya_wave1_readiness.json`): the seven lines station by
 * station, the voice keys and readings, the nine interchanges, the three gauge
 * and power classes and which lines may share track, Chubu Centrair's runway,
 * and the seven PLATEAU stations with what is still to be settled when the map
 * opens.
 *
 * Data and checks only: nothing here lays track, sells a line, changes a map
 * pack or touches a save, and no screen reads it yet. Change iOS first:
 * `NagoyaWave1WiringSpecTest` reads the Swift source and both JSON files row by
 * row.
 */

// region The game's gauges, as far as the contract is held to them

/**
 * The single gauges of GameCore's `TrackGauge` (decision 970) a bought real line
 * may be laid at. A read-only copy for [NagoyaWave1WiringChecker]; GameCore
 * stays the authority and the test reads its Swift.
 */
internal enum class NagoyaWave1TrackGauge(val railMillimetres: Int, val shinkansenLoading: Boolean) {
    FOREST(762, false),
    CAPE(1_067, false),
    STANDARD(1_435, false),
    SHINKANSEN(1_435, true),
    BROAD(1_524, false),
    ;

    companion object {
        private val kintetsuCape = setOf("F", "N", "O", "P")

        /**
         * GameCore's `TrackGauge.ofRealLine(_:)`: the gauge a real line is laid at
         * by its id (`kintetsu:E`), `null` for a system the game does not know.
         */
        fun ofRealLine(name: String): NagoyaWave1TrackGauge? {
            val trimmed = name.dropWhile { it == ':' }
            if (trimmed.isEmpty()) return null
            val line = trimmed.substringAfter(':', "")
            return when (trimmed.substringBefore(':')) {
                "tra", "tra_sched", "jrkyushu" -> CAPE
                "thsr", "thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen" -> SHINKANSEN
                "jrwest", "nankai", "jreast" -> CAPE
                "afr", "afr_sched" -> FOREST
                "trtc", "mrt", "tmrt", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "hkmtr", "kumamotocity", "nagasakitram", "kagoshimatram",
                "osakametro", "hankyu", "hanshin", "keihan", "kyotosubway",
                -> STANDARD
                "kintetsu" -> if (line in kintetsuCape) CAPE else STANDARD
                "vr" -> BROAD
                "fksubway" -> if (line == "N") STANDARD else CAPE
                else -> null
            }
        }
    }
}

// endregion

// region Lines and stations

/**
 * How likely a station name is to be misread by a Japanese voice (decision
 * 1472): high for the contract's hard readings, medium for a renamed,
 * alternately written or alternately spelt name, low otherwise.
 */
internal enum class NagoyaWave1TTSRisk(val rawValue: String) {
    HIGH("高"),
    MEDIUM("中"),
    LOW("低"),
}

/** One station of a Wave 1 line, as the contract lists it. */
internal data class NagoyaWave1Station(
    /** The operator's station number. */
    val code: String,
    /** The Traditional Chinese name, also the station's voice key. */
    val zhName: String,
    val jaName: String,
    val enName: String,
    /** The reading in hiragana (the long-vowel mark allowed). */
    val hiraganaReading: String,
    val ttsRisk: NagoyaWave1TTSRisk,
    /** The interchange the station belongs to, if any. */
    val hub: String?,
    /** The contract's `hardReading`. */
    val hardReading: Boolean = false,
    /** Another way the name is written in Chinese. */
    val zhAlt: String? = null,
    /** Another way the name is spelt in English. */
    val enAlt: String? = null,
    /** The contract's note: a rename, a spelling change, a pending point. */
    val note: String? = null,
) {
    /** The risk decision 1472 gives the row. */
    val derivedRisk: NagoyaWave1TTSRisk
        get() = when {
            hardReading -> HIGH
            note != null || zhAlt != null || enAlt != null -> MEDIUM
            else -> LOW
        }

    /**
     * What a Japanese voice is given: the reading where the name is at risk, the
     * name itself otherwise.
     */
    val writtenTextJa: String get() = if (ttsRisk == LOW) jaName else hiraganaReading
}

/** How a line runs: end to end, or round a loop. */
internal sealed interface NagoyaWave1Topology {
    data class Linear(val termini: List<String>) : NagoyaWave1Topology

    /**
     * The Meijo Line: its core stations, then [closingVia] back to [closesAt],
     * [totalStations] in all.
     */
    data class Loop(val totalStations: Int, val closingVia: List<String>, val closesAt: String) : NagoyaWave1Topology
}

/** Trains an hour and the gap between them, at the peak and off it. */
internal data class NagoyaWave1Service(
    val peakTph: Int,
    val peakHeadwayMin: Double,
    val offpeakTph: Int,
    val offpeakHeadwayMin: Double,
)

/** A train the line runs, as the contract names it. */
internal data class NagoyaWave1RollingStock(
    val series: String,
    val use: String,
    /** The formations it runs in, shortest first. */
    val cars: List<Int>,
    /** Top speed in km/h, where the contract has one. */
    val maxKmh: Int?,
)

/** A line's gauge, current and how it collects it (decision 1472's three classes). */
internal enum class NagoyaWave1Traction(val rawValue: String) {
    CAPE_DC1500_OVERHEAD("cape-dc1500-overhead"),
    STANDARD_DC1500_OVERHEAD("standard-dc1500-overhead"),
    STANDARD_DC600_THIRD_RAIL("standard-dc600-thirdRail"),
    ;

    enum class CurrentCollection(val rawValue: String) {
        OVERHEAD("overhead"),
        THIRD_RAIL("thirdRail"),
    }

    /** Why a train of one class cannot run on a line of another. */
    enum class Mismatch { GAUGE, POWER, COLLECTION }

    val gaugeMm: Int
        get() = when (this) {
            CAPE_DC1500_OVERHEAD -> 1_067
            STANDARD_DC1500_OVERHEAD, STANDARD_DC600_THIRD_RAIL -> 1_435
        }

    /** Direct current, in volts. */
    val volts: Int
        get() = when (this) {
            CAPE_DC1500_OVERHEAD, STANDARD_DC1500_OVERHEAD -> 1_500
            STANDARD_DC600_THIRD_RAIL -> 600
        }

    val collection: CurrentCollection
        get() = when (this) {
            CAPE_DC1500_OVERHEAD, STANDARD_DC1500_OVERHEAD -> CurrentCollection.OVERHEAD
            STANDARD_DC600_THIRD_RAIL -> CurrentCollection.THIRD_RAIL
        }

    /** The gauge the game lays a line of this class at. */
    val trackGauge: NagoyaWave1TrackGauge
        get() = if (gaugeMm == 1_067) NagoyaWave1TrackGauge.CAPE else NagoyaWave1TrackGauge.STANDARD

    /**
     * Everything that keeps a train of this class off [other]'s track; empty when
     * it may run there.
     */
    fun mismatches(other: NagoyaWave1Traction): List<Mismatch> = buildList {
        if (gaugeMm != other.gaugeMm) add(Mismatch.GAUGE)
        if (volts != other.volts) add(Mismatch.POWER)
        if (collection != other.collection) add(Mismatch.COLLECTION)
    }
}

/** A Wave 1 line, its stations in the contract's order. */
internal data class NagoyaWave1Line(
    val id: String,
    val operatorJA: String,
    val zhName: String,
    val enName: String,
    val jaName: String,
    val topology: NagoyaWave1Topology,
    val lengthKm: Double,
    val service: NagoyaWave1Service,
    val gameServices: List<String>,
    val rollingStock: List<NagoyaWave1RollingStock>,
    val traction: NagoyaWave1Traction,
    val stations: List<NagoyaWave1Station>,
) {
    /** The system, the part of the id before the colon. */
    val system: String get() = id.split(':').firstOrNull { it.isNotEmpty() } ?: id

    /** `<line>|<code>`, the row reference. */
    fun row(station: NagoyaWave1Station): String = "$id|${station.code}"

    /**
     * The loop's stops in order, back to the first; the stations for a line that
     * is not a loop.
     */
    val loopOrder: List<String>
        get() = when (topology) {
            is NagoyaWave1Topology.Linear -> stations.map { it.code }
            is NagoyaWave1Topology.Loop -> stations.map { it.code } + topology.closingVia + topology.closesAt
        }
}

/** A station that changed its name: the former name and the day it changed. */
internal data class NagoyaWave1Rename(val code: String, val former: String, val since: String)

internal object NagoyaWave1WiringSpec {
    val meitetsuTA = NagoyaWave1Line(
        id = "meitetsu:TA", operatorJA = "名古屋鉄道",
        zhName = "名鐵常滑線・空港線", enName = "Meitetsu Tokoname Line & Airport Line", jaName = "名鉄常滑線・空港線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("NH36", "TA24")), lengthKm = 33.5,
        service = NagoyaWave1Service(peakTph = 17, peakHeadwayMin = 3.5, offpeakTph = 8, offpeakHeadwayMin = 7.5),
        gameServices = listOf("μSKY", "特急", "普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("2000系 ミュースカイ", "μSKY（全車特別車）", cars = listOf(4, 8), maxKmh = 120),
            NagoyaWave1RollingStock("2200系", "特急（1、2 號車特別車）", cars = listOf(6, 8), maxKmh = 120),
            NagoyaWave1RollingStock("3300系等一般車", "急行、準急、普通", cars = listOf(4, 6), maxKmh = null),
        ),
        traction = NagoyaWave1Traction.CAPE_DC1500_OVERHEAD,
        stations = listOf(
            NagoyaWave1Station("NH36", "名鐵名古屋", "名鉄名古屋", "Meitetsu Nagoya", "めいてつなごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("NH34", "金山", "金山", "Kanayama", "かなやま", LOW, hub = "kanayama"),
            NagoyaWave1Station("NH33", "神宮前", "神宮前", "Jingū-mae", "じんぐうまえ", LOW, hub = null),
            NagoyaWave1Station("TA03", "大江", "大江", "Ōe", "おおえ", LOW, hub = null),
            NagoyaWave1Station("TA07", "聚樂園", "聚楽園", "Shūrakuen", "しゅうらくえん", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("TA09", "太田川", "太田川", "Ōtagawa", "おおたがわ", LOW, hub = null),
            NagoyaWave1Station("TA10", "尾張橫須賀", "尾張横須賀", "Owari Yokosuka", "おわりよこすか", LOW, hub = null),
            NagoyaWave1Station("TA12", "朝倉", "朝倉", "Asakura", "あさくら", LOW, hub = null),
            NagoyaWave1Station("TA16", "新舞子", "新舞子", "Shin Maiko", "しんまいこ", LOW, hub = null),
            NagoyaWave1Station("TA22", "常滑", "常滑", "Tokoname", "とこなめ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("TA23", "臨空常滑", "りんくう常滑", "Rinkū Tokoname", "りんくうとこなめ", LOW, hub = null),
            NagoyaWave1Station("TA24", "中部國際機場", "中部国際空港", "Central Japan International Airport", "ちゅうぶこくさいくうこう", MEDIUM, hub = "chubu-airport", zhAlt = "中部國際空港", note = "站點座標待開圖時定案：兩個公開座標相差約 54 m，見 airport.railStationPosition"),
        ),
    )

    val tokaido = NagoyaWave1Line(
        id = "jrcentral:CA", operatorJA = "東海旅客鉄道",
        zhName = "JR 東海道本線", enName = "JR Tōkaidō Main Line", jaName = "東海道本線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("CA42", "CA74")), lengthKm = 102.7,
        service = NagoyaWave1Service(peakTph = 15, peakHeadwayMin = 4.0, offpeakTph = 8, offpeakHeadwayMin = 7.5),
        gameServices = listOf("新快速", "普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("313系 5000番台", "新快速、特別快速、快速", cars = listOf(6, 8), maxKmh = 120),
            NagoyaWave1RollingStock("313系 0番台", "普通、加掛", cars = listOf(4), maxKmh = 120),
            NagoyaWave1RollingStock("315系 3000番台", "區間快速（大府—大垣）", cars = listOf(4), maxKmh = 120),
        ),
        traction = NagoyaWave1Traction.CAPE_DC1500_OVERHEAD,
        stations = listOf(
            NagoyaWave1Station("CA42", "豐橋", "豊橋", "Toyohashi", "とよはし", LOW, hub = "toyohashi"),
            NagoyaWave1Station("CA47", "蒲郡", "蒲郡", "Gamagōri", "がまごおり", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("CA52", "岡崎", "岡崎", "Okazaki", "おかざき", LOW, hub = null),
            NagoyaWave1Station("CA54", "安城", "安城", "Anjō", "あんじょう", LOW, hub = null),
            NagoyaWave1Station("CA58", "刈谷", "刈谷", "Kariya", "かりや", LOW, hub = null),
            NagoyaWave1Station("CA60", "大府", "大府", "Ōbu", "おおぶ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("CA61", "共和", "共和", "Kyōwa", "きょうわ", LOW, hub = null),
            NagoyaWave1Station("CA66", "金山", "金山", "Kanayama", "かなやま", LOW, hub = "kanayama"),
            NagoyaWave1Station("CA68", "名古屋", "名古屋", "Nagoya", "なごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("CA71", "稻澤", "稲沢", "Inazawa", "いなざわ", LOW, hub = null),
            NagoyaWave1Station("CA72", "尾張一宮", "尾張一宮", "Owari-Ichinomiya", "おわりいちのみや", LOW, hub = null),
            NagoyaWave1Station("CA74", "岐阜", "岐阜", "Gifu", "ぎふ", LOW, hub = "gifu"),
        ),
    )

    val chuo = NagoyaWave1Line(
        id = "jrcentral:CF", operatorJA = "東海旅客鉄道",
        zhName = "JR 中央本線", enName = "JR Chūō Main Line", jaName = "中央本線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("CF00", "CF12")), lengthKm = 36.2,
        service = NagoyaWave1Service(peakTph = 14, peakHeadwayMin = 4.3, offpeakTph = 6, offpeakHeadwayMin = 10.0),
        gameServices = listOf("區間快速", "普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("315系 0番台", "快速、區間快速、普通", cars = listOf(8), maxKmh = 130),
        ),
        traction = NagoyaWave1Traction.CAPE_DC1500_OVERHEAD,
        stations = listOf(
            NagoyaWave1Station("CF00", "名古屋", "名古屋", "Nagoya", "なごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("CF01", "金山", "金山", "Kanayama", "かなやま", LOW, hub = "kanayama"),
            NagoyaWave1Station("CF02", "鶴舞", "鶴舞", "Tsurumai", "つるまい", HIGH, hub = null, hardReading = true, note = "站名讀つるまい；同名的鶴舞公園讀つるま"),
            NagoyaWave1Station("CF03", "千種", "千種", "Chikusa", "ちくさ", LOW, hub = "chikusa"),
            NagoyaWave1Station("CF04", "大曾根", "大曽根", "Ōzone", "おおぞね", LOW, hub = "ozone"),
            NagoyaWave1Station("CF05", "新守山", "新守山", "Shin-Moriyama", "しんもりやま", LOW, hub = null),
            NagoyaWave1Station("CF06", "勝川", "勝川", "Kachigawa", "かちがわ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("CF07", "春日井", "春日井", "Kasugai", "かすがい", LOW, hub = null),
            NagoyaWave1Station("CF08", "神領", "神領", "Jinryō", "じんりょう", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("CF09", "高藏寺", "高蔵寺", "Kōzōji", "こうぞうじ", LOW, hub = null),
            NagoyaWave1Station("CF12", "多治見", "多治見", "Tajimi", "たじみ", LOW, hub = null),
        ),
    )

    val kintetsuNagoya = NagoyaWave1Line(
        id = "kintetsu:E", operatorJA = "近畿日本鉄道",
        zhName = "近鐵名古屋線", enName = "Kintetsu Nagoya Line", jaName = "近鉄名古屋線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("E01", "E39")), lengthKm = 66.5,
        service = NagoyaWave1Service(peakTph = 18, peakHeadwayMin = 3.3, offpeakTph = 8, offpeakHeadwayMin = 7.5),
        gameServices = listOf("急行", "普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("5200系", "急行", cars = listOf(4), maxKmh = null),
            NagoyaWave1RollingStock("2610系", "急行", cars = listOf(4), maxKmh = null),
            NagoyaWave1RollingStock("1000、1010、1201、1230系群、9000系等", "準急、普通", cars = listOf(2, 3), maxKmh = null),
        ),
        traction = NagoyaWave1Traction.STANDARD_DC1500_OVERHEAD,
        stations = listOf(
            NagoyaWave1Station("E01", "近鐵名古屋", "近鉄名古屋", "Kintetsu-Nagoya", "きんてつなごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("E08", "近鐵蟹江", "近鉄蟹江", "Kintetsu-Kanie", "きんてつかにえ", LOW, hub = null),
            NagoyaWave1Station("E11", "近鐵彌富", "近鉄弥富", "Kintetsu-Yatomi", "きんてつやとみ", LOW, hub = null),
            NagoyaWave1Station("E13", "桑名", "桑名", "Kuwana", "くわな", LOW, hub = null),
            NagoyaWave1Station("E17", "近鐵富田", "近鉄富田", "Kintetsu-Tomida", "きんてつとみだ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("E21", "近鐵四日市", "近鉄四日市", "Kintetsu-Yokkaichi", "きんてつよっかいち", LOW, hub = null),
            NagoyaWave1Station("E24", "鹽濱", "塩浜", "Shiohama", "しおはま", LOW, hub = null),
            NagoyaWave1Station("E29", "伊勢若松", "伊勢若松", "Ise-Wakamatsu", "いせわかまつ", LOW, hub = null),
            NagoyaWave1Station("E31", "白子", "白子", "Shiroko", "しろこ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("E38", "江戶橋", "江戸橋", "Edobashi", "えどばし", LOW, hub = null),
            NagoyaWave1Station("E39", "津", "津", "Tsu", "つ", LOW, hub = null),
        ),
    )

    val higashiyama = NagoyaWave1Line(
        id = "nagoyasubway:H", operatorJA = "名古屋市交通局",
        zhName = "名古屋市營地下鐵東山線", enName = "Nagoya Municipal Subway Higashiyama Line", jaName = "名古屋市営地下鉄東山線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("H01", "H22")), lengthKm = 20.6,
        service = NagoyaWave1Service(peakTph = 20, peakHeadwayMin = 3.0, offpeakTph = 10, offpeakHeadwayMin = 6.0),
        gameServices = listOf("普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("N1000形", "普通", cars = listOf(6), maxKmh = 65),
            NagoyaWave1RollingStock("5050形", "普通", cars = listOf(6), maxKmh = 65),
        ),
        traction = NagoyaWave1Traction.STANDARD_DC600_THIRD_RAIL,
        stations = listOf(
            NagoyaWave1Station("H01", "高畑", "高畑", "Takabata", "たかばた", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("H03", "岩塚", "岩塚", "Iwatsuka", "いわつか", LOW, hub = null),
            NagoyaWave1Station("H04", "中村公園", "中村公園", "Nakamura-Kōen", "なかむらこうえん", LOW, hub = null),
            NagoyaWave1Station("H08", "名古屋", "名古屋", "Nagoya", "なごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("H09", "伏見", "伏見", "Fushimi", "ふしみ", LOW, hub = null),
            NagoyaWave1Station("H10", "榮", "栄", "Sakae", "さかえ", LOW, hub = "sakae"),
            NagoyaWave1Station("H12", "千種", "千種", "Chikusa", "ちくさ", LOW, hub = "chikusa"),
            NagoyaWave1Station("H13", "今池", "今池", "Imaike", "いまいけ", LOW, hub = null),
            NagoyaWave1Station("H14", "池下", "池下", "Ikeshita", "いけした", LOW, hub = null),
            NagoyaWave1Station("H16", "本山", "本山", "Motoyama", "もとやま", LOW, hub = "motoyama"),
            NagoyaWave1Station("H17", "東山公園", "東山公園", "Higashiyama-Kōen", "ひがしやまこうえん", LOW, hub = null),
            NagoyaWave1Station("H18", "星丘", "星ヶ丘", "Hoshigaoka", "ほしがおか", MEDIUM, hub = null, zhAlt = "星ヶ丘"),
            NagoyaWave1Station("H20", "上社", "上社", "Kamiyashiro", "かみやしろ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("H22", "藤丘", "藤が丘", "Fujigaoka", "ふじがおか", MEDIUM, hub = null, zhAlt = "藤が丘", note = "2004 年起站名寫作「藤が丘」（原「藤ヶ丘」）"),
        ),
    )

    val meijo = NagoyaWave1Line(
        id = "nagoyasubway:M", operatorJA = "名古屋市交通局",
        zhName = "名古屋市營地下鐵名城線", enName = "Nagoya Municipal Subway Meijō Line", jaName = "名古屋市営地下鉄名城線",
        topology = NagoyaWave1Topology.Loop(totalStations = 28, closingVia = listOf("M24", "M25", "M26", "M27", "M28"), closesAt = "M01"), lengthKm = 26.4,
        service = NagoyaWave1Service(peakTph = 19, peakHeadwayMin = 3.2, offpeakTph = 6, offpeakHeadwayMin = 10.0),
        gameServices = listOf("普通（雙向環狀）"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("2000形", "普通", cars = listOf(6), maxKmh = 65),
        ),
        traction = NagoyaWave1Traction.STANDARD_DC600_THIRD_RAIL,
        stations = listOf(
            NagoyaWave1Station("M01", "金山", "金山", "Kanayama", "かなやま", LOW, hub = "kanayama"),
            NagoyaWave1Station("M03", "上前津", "上前津", "Kami-Maezu", "かみまえづ", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("M05", "榮", "栄", "Sakae", "さかえ", LOW, hub = "sakae"),
            NagoyaWave1Station("M06", "久屋大通", "久屋大通", "Hisaya-Ōdori", "ひさやおおどおり", LOW, hub = null),
            NagoyaWave1Station("M07", "名古屋城", "名古屋城", "Nagoya-jō", "なごやじょう", MEDIUM, hub = null, enAlt = "Nagoyajo", note = "2023-01-04 由「市役所」改名"),
            NagoyaWave1Station("M11", "平安通", "平安通", "Heian-dōri", "へいあんどおり", LOW, hub = null),
            NagoyaWave1Station("M12", "大曾根", "大曽根", "Ōzone", "おおぞね", LOW, hub = "ozone"),
            NagoyaWave1Station("M13", "名古屋巨蛋前矢田", "ナゴヤドーム前矢田", "Nagoya Dome-mae Yada", "なごやどーむまえやだ", LOW, hub = null),
            NagoyaWave1Station("M17", "本山", "本山", "Motoyama", "もとやま", LOW, hub = "motoyama"),
            NagoyaWave1Station("M18", "名古屋大學", "名古屋大学", "Nagoya Daigaku", "なごやだいがく", LOW, hub = null),
            NagoyaWave1Station("M20", "八事", "八事", "Yagoto", "やごと", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("M23", "新瑞橋", "新瑞橋", "Aratamabashi", "あらたまばし", HIGH, hub = null, hardReading = true),
        ),
    )

    val aonami = NagoyaWave1Line(
        id = "aonami:AN", operatorJA = "名古屋臨海高速鉄道",
        zhName = "あおなみ線", enName = "Aonami Line", jaName = "あおなみ線",
        topology = NagoyaWave1Topology.Linear(termini = listOf("AN01", "AN11")), lengthKm = 15.2,
        service = NagoyaWave1Service(peakTph = 6, peakHeadwayMin = 10.0, offpeakTph = 4, offpeakHeadwayMin = 15.0),
        gameServices = listOf("普通"),
        rollingStock = listOf(
            NagoyaWave1RollingStock("1000形", "普通", cars = listOf(4), maxKmh = null),
        ),
        traction = NagoyaWave1Traction.CAPE_DC1500_OVERHEAD,
        stations = listOf(
            NagoyaWave1Station("AN01", "名古屋", "名古屋", "Nagoya", "なごや", LOW, hub = "nagoya"),
            NagoyaWave1Station("AN02", "笹島演奏廳", "ささしまライブ", "Sasashima-raibu", "ささしまらいぶ", MEDIUM, hub = null, zhAlt = "笹島Live", note = "官方英文採羅馬字 Sasashima-raibu"),
            NagoyaWave1Station("AN04", "荒子", "荒子", "Arako", "あらこ", LOW, hub = null),
            NagoyaWave1Station("AN06", "中島", "中島", "Nakajima", "なかじま", LOW, hub = null),
            NagoyaWave1Station("AN07", "港北", "港北", "Kōhoku", "こうほく", MEDIUM, hub = null, note = "2022-03-12 由「名古屋競馬場前」改名"),
            NagoyaWave1Station("AN08", "荒子川公園", "荒子川公園", "Arakogawa-kōen", "あらこがわこうえん", LOW, hub = null),
            NagoyaWave1Station("AN09", "稻永", "稲永", "Inaei", "いなえい", HIGH, hub = null, hardReading = true),
            NagoyaWave1Station("AN11", "金城埠頭", "金城ふ頭", "Kinjō-futō", "きんじょうふとう", MEDIUM, hub = null, zhAlt = "金城ふ頭"),
        ),
    )

    /** The seven lines in the contract's order. */
    val lines: List<NagoyaWave1Line> = listOf(meitetsuTA, tokaido, chuo, kintetsuNagoya, higashiyama, meijo, aonami)

    /** Decision 1405: 80 station rows. */
    const val EXPECTED_ROWS = 80

    /** Decision 1472: 70 voice keys, 15 high-, 7 medium- and 48 low-risk. */
    const val EXPECTED_VOICE_KEYS = 70
    val expectedRiskCounts: Map<NagoyaWave1TTSRisk, Int> = mapOf(HIGH to 15, MEDIUM to 7, LOW to 48)

    /**
     * Every line is still planned: the game has no Nagoya map, so none is for
     * sale (the contract's `nagoya_pack_in_game` and `regionsOpen`).
     */
    const val MAP_PACK_IN_GAME = false

    /**
     * Stations whose note records a rename, with the former name and the day it
     * changed.
     */
    val renames: List<NagoyaWave1Rename> = listOf(
        NagoyaWave1Rename("M07", "市役所", "2023-01-04"),
        NagoyaWave1Rename("AN07", "名古屋競馬場前", "2022-03-12"),
    )
}

// endregion

// region Voice

/**
 * One recording key: stations with one Japanese name are one key, its
 * Traditional Chinese name the key (decision 1472's ledger).
 */
internal data class NagoyaWave1VoiceKey(
    val zhKey: String,
    val jaName: String,
    val enName: String,
    val hiraganaReading: String,
    /** The highest risk of its rows. */
    val risk: NagoyaWave1TTSRisk,
    val hub: String?,
    /** The station codes it is spoken for, in line order. */
    val codes: List<String>,
) {
    val writtenTextJa: String get() = if (risk == LOW) jaName else hiraganaReading
}

/** A name a Japanese voice misreads, and how it is read. */
internal data class NagoyaWave1HardReading(val jaName: String, val reading: String)

internal object NagoyaWave1Voice {
    /** The keys in the order their first station appears. */
    val keys: List<NagoyaWave1VoiceKey> get() = collect(NagoyaWave1WiringSpec.lines)

    fun collect(lines: List<NagoyaWave1Line>): List<NagoyaWave1VoiceKey> {
        val rank = listOf(HIGH, MEDIUM, LOW)
        // Grouped in the order each name first appears.
        return lines.flatMap { it.stations }.groupBy { it.jaName }.map { (ja, group) ->
            val first = group.first()
            NagoyaWave1VoiceKey(
                zhKey = first.zhName, jaName = ja, enName = first.enName, hiraganaReading = first.hiraganaReading,
                risk = group.map { it.ttsRisk }.minBy(rank::indexOf), hub = first.hub, codes = group.map { it.code },
            )
        }
    }

    /**
     * The readings of the medium- and high-risk names, by each name a station may
     * bear (Traditional Chinese and Japanese), in the form iOS's
     * `CabAnnouncerPronunciation` keeps them.
     */
    val japanese: Map<String, String>
        get() {
            val table = LinkedHashMap<String, String>()
            for (key in keys) {
                if (key.risk == LOW) continue
                for (name in listOf(key.zhKey, key.jaName)) {
                    if (name != key.hiraganaReading) table[name] = key.hiraganaReading
                }
            }
            return table
        }

    /** The fifteen hard readings (Japanese name, hiragana), in line order. */
    val hardReadings: List<NagoyaWave1HardReading>
        get() = keys.filter { it.risk == HIGH }.map { NagoyaWave1HardReading(it.jaName, it.hiraganaReading) }

    /** Hiragana, with the long-vowel mark. */
    fun isHiragana(text: String): Boolean = text.isNotEmpty() && scalars(text).all { it in 0x3041..0x309F || it == 0x30FC }

    /** Katakana to hiragana, for a name written in kana. */
    fun hiragana(text: String): String = buildString {
        for (scalar in scalars(text)) appendCodePoint(if (scalar in 0x30A1..0x30F6) scalar - 0x60 else scalar)
    }

    /** The text's Unicode scalars, as Swift's `unicodeScalars`. */
    internal fun scalars(text: String): List<Int> = buildList {
        var at = 0
        while (at < text.length) {
            val scalar = text.codePointAt(at)
            add(scalar)
            at += Character.charCount(scalar)
        }
    }
}

// endregion

// region Interchanges

/**
 * A station complex where Wave 1 lines meet, or where one links to something
 * outside the wave.
 */
internal data class NagoyaWave1Interchange(
    val id: String,
    val jaName: String,
    val zhName: String,
    /** Station codes, in the contract's order. */
    val members: List<String>,
    /**
     * Members whose name is their own and must never be merged into the
     * complex's name, with the reason.
     */
    val distinctNames: Map<String, String>,
    val externalLinks: List<String>,
) {
    companion object {
        val wave1: List<NagoyaWave1Interchange> = listOf(
            NagoyaWave1Interchange(
                id = "nagoya", jaName = "名古屋", zhName = "名古屋", members = listOf("CA68", "CF00", "H08", "AN01", "NH36", "E01"),
                distinctNames = mapOf(
                    "NH36" to "名鉄名古屋是名鐵自己的地下站，以通路和 JR 名古屋站轉乘；站名不併成「名古屋」",
                    "E01" to "近鉄名古屋是近鐵自己的地下頭端站，以通路和 JR 名古屋站轉乘；站名不併成「名古屋」",
                ),
                externalLinks = listOf("plateau:nagoya"),
            ),
            NagoyaWave1Interchange(id = "kanayama", jaName = "金山", zhName = "金山", members = listOf("NH34", "CA66", "CF01", "M01"), distinctNames = emptyMap(), externalLinks = emptyList()),
            NagoyaWave1Interchange(id = "sakae", jaName = "栄", zhName = "榮", members = listOf("H10", "M05"), distinctNames = emptyMap(), externalLinks = emptyList()),
            NagoyaWave1Interchange(id = "ozone", jaName = "大曽根", zhName = "大曾根", members = listOf("CF04", "M12"), distinctNames = emptyMap(), externalLinks = emptyList()),
            NagoyaWave1Interchange(id = "chikusa", jaName = "千種", zhName = "千種", members = listOf("CF03", "H12"), distinctNames = emptyMap(), externalLinks = emptyList()),
            NagoyaWave1Interchange(id = "motoyama", jaName = "本山", zhName = "本山", members = listOf("H16", "M17"), distinctNames = emptyMap(), externalLinks = emptyList()),
            NagoyaWave1Interchange(id = "chubu-airport", jaName = "中部国際空港", zhName = "中部國際機場", members = listOf("TA24"), distinctNames = emptyMap(), externalLinks = listOf("airport:NGO")),
            NagoyaWave1Interchange(id = "gifu", jaName = "岐阜", zhName = "岐阜", members = listOf("CA74"), distinctNames = emptyMap(), externalLinks = listOf("名鉄岐阜（名鐵名古屋本線，Wave 1 範圍外）")),
            NagoyaWave1Interchange(
                id = "toyohashi", jaName = "豊橋", zhName = "豐橋", members = listOf("CA42"), distinctNames = emptyMap(),
                externalLinks = listOf("plateau:toyohashi", "東海道新幹線、名鐵名古屋本線、豊橋鐵道（Wave 1 範圍外）"),
            ),
        )
    }
}

// endregion

// region Track joins

/** Two Wave 1 lines, by id. */
internal data class NagoyaWave1LinePair(val lineA: String, val lineB: String)

/**
 * Two Wave 1 lines whose tracks are joined so trains run from one onto the
 * other.
 */
internal data class NagoyaWave1TrackJoin(val lineA: String, val lineB: String, val hub: String) {
    companion object {
        /**
         * Wave 1 has none: every interchange is a walk between platforms (the
         * Meijo-Meiko through running is left for later, decision 1405).
         */
        val planned: List<NagoyaWave1TrackJoin> = emptyList()

        /**
         * Pairs the game's gauge-only dispatch would let through though their
         * power differs (decision 1472): the Kintetsu Nagoya Line, 1,500 V
         * overhead, and the Higashiyama and Meijo Lines, 600 V third rail, all
         * 1,435 mm. Their tracks must never be joined.
         */
        val forbidden: List<NagoyaWave1LinePair> = listOf(
            NagoyaWave1LinePair("kintetsu:E", "nagoyasubway:H"),
            NagoyaWave1LinePair("kintetsu:E", "nagoyasubway:M"),
        )
    }
}

// endregion

// region Airport

/** Chubu Centrair (NGO / RJGG), decision 1405 as decision 1436 amended it. */
internal data class NagoyaWave1Airport(
    val iata: String,
    val icao: String,
    val nameJA: String,
    val nameZH: String,
    val nameEN: String,
    val referencePoint: Point,
    /** The aerodrome's published elevation, for the island's ground. */
    val elevationM: Double,
    val elevationFt: Int,
    /** Both runway ends, for the runway's surface. */
    val runwayElevationM: Double,
    val runwayElevationFt: Int,
    /** The runways in use: one until the alternative runway opens. */
    val runways: List<Runway>,
    /** The alternative runway approved on 2025-02-17: no designator yet. */
    val plannedRunway: Runway,
    val plannedRunwayOpeningBy: String,
    val railStation: String,
    val railLine: String,
    val fastestRailToMeitetsuNagoyaMin: Int,
    /**
     * The rail station's two published points, about 54 m apart; neither is used
     * until the map settles it.
     */
    val railStationCandidates: List<Point>,
    val railStationDifferenceM: Int,
    val railStationPositionPending: Boolean,
) {
    data class Runway(val designator: String, val lengthM: Int, val widthM: Int)

    data class Point(val lat: Double, val lon: Double)

    companion object {
        val chubuCentrair = NagoyaWave1Airport(
            iata = "NGO", icao = "RJGG", nameJA = "中部国際空港", nameZH = "中部國際機場", nameEN = "Chubu Centrair International Airport",
            referencePoint = NagoyaWave1Airport.Point(lat = 34.8584, lon = 136.8054),
            elevationM = 3.7, elevationFt = 12, runwayElevationM = 4.57, runwayElevationFt = 15,
            runways = listOf(NagoyaWave1Airport.Runway(designator = "18/36", lengthM = 3_500, widthM = 60)),
            plannedRunway = NagoyaWave1Airport.Runway(designator = "", lengthM = 3_290, widthM = 45), plannedRunwayOpeningBy = "2028-03-31",
            railStation = "TA24", railLine = "meitetsu:TA", fastestRailToMeitetsuNagoyaMin = 28,
            railStationCandidates = listOf(NagoyaWave1Airport.Point(lat = 34.8598889, lon = 136.8161389), NagoyaWave1Airport.Point(lat = 34.8595, lon = 136.8165)),
            railStationDifferenceM = 54, railStationPositionPending = true,
        )
    }
}

// endregion

// region PLATEAU stations

/**
 * One of the seven PLATEAU station models and how it is to be placed (decision
 * 1405 §PLATEAU).
 */
internal data class NagoyaWave1PlateauStation(
    val id: String,
    val nameJA: String,
    val nameZH: String,
    val nameEN: String,
    val region: JapanCorridorRegionID,
    val modelOrigin: NagoyaWave1Airport.Point,
    /** From the model's origin to its bounding box's centre, in metres. */
    val bboxCentreOffsetEastM: Double,
    val bboxCentreOffsetNorthM: Double,
    /** Where the station is registered: the bounding box's centre. */
    val registration: NagoyaWave1Airport.Point,
    val gsi: NagoyaWave1Airport.Point,
    val bboxEastM: Double,
    val bboxNorthM: Double,
    val bboxHeightM: Double,
    val nearTriangles: Int,
    val farTriangles: Int,
    val levels: List<Tracks>,
    val landmark: List<LandmarkOption>,
    val plateauDataset: String,
    val plateauFiscalYear: Int,
) {
    enum class Level(val rawValue: String) {
        UNDERGROUND("underground"),
        GROUND("ground"),
        ELEVATED("elevated"),
        ELEVATED_UPPER("elevatedUpper"),
        NOT_BUILT("notBuilt"),
    }

    data class Tracks(
        val tracks: String,
        val real: Level,
        val model: Level,
        val modelRailHeightM: Double?,
        /** Where the model's level differs from the real one. */
        val mismatch: String? = null,
    )

    /**
     * One way the station's landmark may be laid; more than one means the map has
     * to choose.
     */
    data class LandmarkOption(
        val railHeightM: Double?,
        val suppressesPlatforms: String,
        val keepsBelowM: Double?,
        /** The condition it is laid under (iOS `when`). */
        val whenDrawn: String? = null,
    )

    companion object {
        val wave1: List<NagoyaWave1PlateauStation> = listOf(
            NagoyaWave1PlateauStation(
                id = "nagoya", nameJA = "名古屋", nameZH = "名古屋", nameEN = "Nagoya", region = JapanCorridorRegionID.JP_NAGOYA,
                modelOrigin = NagoyaWave1Airport.Point(lat = 35.1707722, lon = 136.8816028),
                bboxCentreOffsetEastM = 20.69, bboxCentreOffsetNorthM = -9.65,
                registration = NagoyaWave1Airport.Point(lat = 35.1706855, lon = 136.8818302), gsi = NagoyaWave1Airport.Point(lat = 35.1709551, lon = 136.8812424),
                bboxEastM = 312.06, bboxNorthM = 448.36, bboxHeightM = 245.6,
                nearTriangles = 5362, farTriangles = 2362,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道新幹線 14–17 番（2 面 4 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 7.0),
                    NagoyaWave1PlateauStation.Tracks("JR 在來線 1–13 番（6 面 12 線）", real = ELEVATED, model = GROUND, modelRailHeightM = 0.0, mismatch = "實際是高架或低土堤，模型照 OSM layer 放在地面；遊戲日後把在來線畫成高架時要改抑制範圍並重做"),
                    NagoyaWave1PlateauStation.Tracks("あおなみ線（1 面 2 線）", real = ELEVATED, model = NOT_BUILT, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("名鐵名古屋（3 面 2 線）", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("近鐵名古屋（4 面 5 線）", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("東山線、櫻通線", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 7.0, suppressesPlatforms = "elevated", keepsBelowM = 1.2),
                ),
                plateauDataset = "plateau-23100-nagoya-shi-2022", plateauFiscalYear = 2022,
            ),
            NagoyaWave1PlateauStation(
                id = "toyohashi", nameJA = "豊橋", nameZH = "豐橋", nameEN = "Toyohashi", region = JapanCorridorRegionID.JP_NAGOYA,
                modelOrigin = NagoyaWave1Airport.Point(lat = 34.7629, lon = 137.3819),
                bboxCentreOffsetEastM = -30.68, bboxCentreOffsetNorthM = -2.82,
                registration = NagoyaWave1Airport.Point(lat = 34.7628747, lon = 137.3815645), gsi = NagoyaWave1Airport.Point(lat = 34.7622247, lon = 137.381588),
                bboxEastM = 272.53, bboxNorthM = 377.07, bboxHeightM = 60.1,
                nearTriangles = 4808, farTriangles = 2012,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道新幹線（2 面 3 線）", real = GROUND, model = GROUND, modelRailHeightM = 0.0),
                    NagoyaWave1PlateauStation.Tracks("JR 在來線＋名鐵（5 面 8 線）", real = GROUND, model = GROUND, modelRailHeightM = 0.0),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = null, suppressesPlatforms = "all", keepsBelowM = null),
                ),
                plateauDataset = "plateau-23201-toyohashi-shi-2024", plateauFiscalYear = 2024,
            ),
            NagoyaWave1PlateauStation(
                id = "hamamatsu", nameJA = "浜松", nameZH = "濱松", nameEN = "Hamamatsu", region = JapanCorridorRegionID.JP_NAGOYA,
                modelOrigin = NagoyaWave1Airport.Point(lat = 34.704, lon = 137.7353),
                bboxCentreOffsetEastM = -10.88, bboxCentreOffsetNorthM = -19.59,
                registration = NagoyaWave1Airport.Point(lat = 34.703824, lon = 137.7351811), gsi = NagoyaWave1Airport.Point(lat = 34.7039888, lon = 137.7353088),
                bboxEastM = 398.79, bboxNorthM = 271.46, bboxHeightM = 46.6,
                nearTriangles = 5426, farTriangles = 2236,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道新幹線（相對式 2 面 2 線＋通過線 2）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                    NagoyaWave1PlateauStation.Tracks("JR 在來線（2 面 4 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 8.52, suppressesPlatforms = "elevated", keepsBelowM = null),
                ),
                plateauDataset = "plateau-22130-hamamatsu-shi-2023", plateauFiscalYear = 2023,
            ),
            NagoyaWave1PlateauStation(
                id = "tokyo", nameJA = "東京", nameZH = "東京", nameEN = "Tokyo", region = JapanCorridorRegionID.JP_TOKYO,
                modelOrigin = NagoyaWave1Airport.Point(lat = 35.6813, lon = 139.7662),
                bboxCentreOffsetEastM = 88.95, bboxCentreOffsetNorthM = -15.35,
                registration = NagoyaWave1Airport.Point(lat = 35.6811621, lon = 139.7671837), gsi = NagoyaWave1Airport.Point(lat = 35.6812588, lon = 139.7662166),
                bboxEastM = 332.42, bboxNorthM = 476.3, bboxHeightM = 38.6,
                nearTriangles = 6260, farTriangles = 2224,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道・東北新幹線 14–23 番", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                    NagoyaWave1PlateauStation.Tracks("JR 在來線 3–10 番", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                    NagoyaWave1PlateauStation.Tracks("中央線 1、2 番（上層）", real = ELEVATED_UPPER, model = ELEVATED_UPPER, modelRailHeightM = 15.52),
                    NagoyaWave1PlateauStation.Tracks("総武・横須賀線、京葉線", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("丸ノ内線", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 8.52, suppressesPlatforms = "elevated", keepsBelowM = null),
                ),
                plateauDataset = "plateau-13101-chiyoda-ku-2025", plateauFiscalYear = 2025,
            ),
            NagoyaWave1PlateauStation(
                id = "shinagawa", nameJA = "品川", nameZH = "品川", nameEN = "Shinagawa", region = JapanCorridorRegionID.JP_TOKYO,
                modelOrigin = NagoyaWave1Airport.Point(lat = 35.6286, lon = 139.7392),
                bboxCentreOffsetEastM = 19.28, bboxCentreOffsetNorthM = 62.04,
                registration = NagoyaWave1Airport.Point(lat = 35.6291573, lon = 139.7394131), gsi = NagoyaWave1Airport.Point(lat = 35.6286021, lon = 139.7392268),
                bboxEastM = 308.96, bboxNorthM = 524.98, bboxHeightM = 106.3,
                nearTriangles = 5508, farTriangles = 2244,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道新幹線 21–24 番（地面，被站舍覆蓋）", real = GROUND, model = GROUND, modelRailHeightM = 0.5),
                    NagoyaWave1PlateauStation.Tracks("JR 東日本", real = GROUND, model = GROUND, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("京急（2 面 3 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 7.0),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 7.0, suppressesPlatforms = "all", keepsBelowM = 1.7, whenDrawn = "東京圖把京急畫成高架"),
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 0.5, suppressesPlatforms = "all", keepsBelowM = null, whenDrawn = "東京圖只把京急畫在地面或不畫"),
                ),
                plateauDataset = "plateau-13103-minato-ku-2025", plateauFiscalYear = 2025,
            ),
            NagoyaWave1PlateauStation(
                id = "shin-yokohama", nameJA = "新横浜", nameZH = "新橫濱", nameEN = "Shin-Yokohama", region = JapanCorridorRegionID.JP_TOKYO,
                modelOrigin = NagoyaWave1Airport.Point(lat = 35.507271742, lon = 139.617722082),
                bboxCentreOffsetEastM = -10.69, bboxCentreOffsetNorthM = 11.17,
                registration = NagoyaWave1Airport.Point(lat = 35.5073721, lon = 139.6176041), gsi = NagoyaWave1Airport.Point(lat = 35.5067229, lon = 139.617416),
                bboxEastM = 309.36, bboxNorthM = 304.55, bboxHeightM = 81.4,
                nearTriangles = 4356, farTriangles = 1608,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("東海道新幹線（2 面 4 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.5),
                    NagoyaWave1PlateauStation.Tracks("JR 横浜線（1 面 2 線）", real = GROUND, model = GROUND, modelRailHeightM = null),
                    NagoyaWave1PlateauStation.Tracks("市營地下鐵藍線、相鉄・東急新横浜線", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 8.5, suppressesPlatforms = "elevated", keepsBelowM = 1.2),
                ),
                plateauDataset = "plateau-14100-yokohama-shi-2024", plateauFiscalYear = 2024,
            ),
            NagoyaWave1PlateauStation(
                id = "kanazawa", nameJA = "金沢", nameZH = "金澤", nameEN = "Kanazawa", region = JapanCorridorRegionID.JP_HOKURIKU,
                modelOrigin = NagoyaWave1Airport.Point(lat = 36.5781, lon = 136.6486),
                bboxCentreOffsetEastM = -30.21, bboxCentreOffsetNorthM = -13.75,
                registration = NagoyaWave1Airport.Point(lat = 36.5779765, lon = 136.6482621), gsi = NagoyaWave1Airport.Point(lat = 36.5780767, lon = 136.6485907),
                bboxEastM = 284.64, bboxNorthM = 318.16, bboxHeightM = 34.4,
                nearTriangles = 5860, farTriangles = 2312,
                levels = listOf(
                    NagoyaWave1PlateauStation.Tracks("北陸新幹線（2 面 4 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                    NagoyaWave1PlateauStation.Tracks("IR いしかわ鉄道・七尾線（3 面 7 線）", real = ELEVATED, model = ELEVATED, modelRailHeightM = 8.52),
                    NagoyaWave1PlateauStation.Tracks("北陸鉄道浅野川線", real = UNDERGROUND, model = NOT_BUILT, modelRailHeightM = null),
                ),
                landmark = listOf(
                    NagoyaWave1PlateauStation.LandmarkOption(railHeightM = 8.52, suppressesPlatforms = "elevated", keepsBelowM = null),
                ),
                plateauDataset = "plateau-17201-kanazawa-shi-2024", plateauFiscalYear = 2024,
            ),
        )
    }
}

// endregion

// region Pending

/**
 * Something the contract leaves open on purpose, to be settled when the map
 * opens or the model is brought in (decision 1472's `--pending`).
 */
internal data class NagoyaWave1PendingItem(val scope: String, val field: String) {
    companion object {
        val wave1: List<NagoyaWave1PendingItem> = listOf(
            NagoyaWave1PendingItem("stations", "lat/lon"),
            NagoyaWave1PendingItem("plateau:nagoya", "map"),
            NagoyaWave1PendingItem("plateau:nagoya", "groundElevationM"),
            // The conventional lines are raised in reality and on the ground in
            // the model.
            NagoyaWave1PendingItem("plateau:nagoya", "levels[JR 在來線 1–13 番（6 面 12 線）]"),
            NagoyaWave1PendingItem("plateau:toyohashi", "map"),
            NagoyaWave1PendingItem("plateau:toyohashi", "groundElevationM"),
            NagoyaWave1PendingItem("plateau:hamamatsu", "map"),
            NagoyaWave1PendingItem("plateau:hamamatsu", "groundElevationM"),
            NagoyaWave1PendingItem("plateau:tokyo", "map"),
            NagoyaWave1PendingItem("plateau:tokyo", "groundElevationM"),
            NagoyaWave1PendingItem("plateau:tokyo", "plateau.provider"),
            NagoyaWave1PendingItem("plateau:shinagawa", "map"),
            NagoyaWave1PendingItem("plateau:shinagawa", "groundElevationM"),
            NagoyaWave1PendingItem("plateau:shinagawa", "levels[JR 東日本].modelRailHeightM"),
            NagoyaWave1PendingItem("plateau:shinagawa", "plateau.provider"),
            // Two landmark heights, by how the Tokyo map draws the Keikyu.
            NagoyaWave1PendingItem("plateau:shinagawa", "stationLandmark"),
            NagoyaWave1PendingItem("plateau:shin-yokohama", "map"),
            NagoyaWave1PendingItem("plateau:shin-yokohama", "groundElevationM"),
            NagoyaWave1PendingItem("plateau:shin-yokohama", "levels[JR 横浜線（1 面 2 線）].modelRailHeightM"),
            NagoyaWave1PendingItem("plateau:kanazawa", "map"),
            NagoyaWave1PendingItem("plateau:kanazawa", "groundElevationM"),
            NagoyaWave1PendingItem("airport:NGO", "railStationPosition"),
            NagoyaWave1PendingItem("airport:NGO", "runways[18/36].thresholds"),
            NagoyaWave1PendingItem("airport:NGO", "plannedRunway.designator"),
            NagoyaWave1PendingItem("airport:NGO", "elevationM/runwayElevationM"),
            NagoyaWave1PendingItem("game", "TrackGauge.ofRealLine"),
            NagoyaWave1PendingItem("game", "electrification"),
        )
    }
}

// endregion

// region Checker

/** What the checker finds wrong. */
internal sealed interface NagoyaWave1WiringProblem {
    data class DuplicateCode(val row: String) : NagoyaWave1WiringProblem
    data class EmptyField(val row: String) : NagoyaWave1WiringProblem
    data class NotHiragana(val row: String) : NagoyaWave1WiringProblem
    data class RiskMismatch(val row: String) : NagoyaWave1WiringProblem
    data class KanaMismatch(val row: String) : NagoyaWave1WiringProblem
    data class CountMismatch(val what: String) : NagoyaWave1WiringProblem
    data class TopologyBroken(val line: String) : NagoyaWave1WiringProblem
    data class HubMismatch(val hub: String) : NagoyaWave1WiringProblem

    /** A station kept apart at its interchange shares a voice key or name. */
    data class Merged(val name: String, val into: String) : NagoyaWave1WiringProblem
    data class ReadingConflict(val row: String) : NagoyaWave1WiringProblem
    data class AnnouncerConflict(val name: String) : NagoyaWave1WiringProblem
    data class UnknownLine(val join: String) : NagoyaWave1WiringProblem
    data class TractionMismatch(val lineA: String, val lineB: String) : NagoyaWave1WiringProblem
    data class ForbiddenJoin(val lineA: String, val lineB: String) : NagoyaWave1WiringProblem
    data class BlindSpotUnlisted(val lineA: String, val lineB: String) : NagoyaWave1WiringProblem
    data class GameGaugeMismatch(val line: String) : NagoyaWave1WiringProblem
    data class OutsideRegion(val at: String) : NagoyaWave1WiringProblem
    data class RegistrationOff(val station: String) : NagoyaWave1WiringProblem
    data class BoundingBox(val station: String) : NagoyaWave1WiringProblem
    data class Triangles(val at: String) : NagoyaWave1WiringProblem
    data class Landmark(val at: String) : NagoyaWave1WiringProblem
    data class Airport(val what: String) : NagoyaWave1WiringProblem
    data class RenameMissing(val code: String) : NagoyaWave1WiringProblem
}

/** A box of latitude and longitude. */
internal data class NagoyaWave1RegionBox(val south: Double, val north: Double, val west: Double, val east: Double)

internal data class NagoyaWave1WiringChecker(
    val lines: List<NagoyaWave1Line> = NagoyaWave1WiringSpec.lines,
    val interchanges: List<NagoyaWave1Interchange> = NagoyaWave1Interchange.wave1,
    val joins: List<NagoyaWave1TrackJoin> = NagoyaWave1TrackJoin.planned,
    val plateau: List<NagoyaWave1PlateauStation> = NagoyaWave1PlateauStation.wave1,
    val airport: NagoyaWave1Airport = NagoyaWave1Airport.chubuCentrair,
    /**
     * How the cabin announcer reads a name in Japanese, to hold the voice keys
     * against. `null` skips that check: Android has no copy of iOS's
     * `CabAnnouncerPronunciation` yet, so the caller hands it in.
     */
    val announcerJapanese: ((String) -> String)? = null,
) {
    private fun line(id: String): NagoyaWave1Line? = lines.firstOrNull { it.id == id }

    private data class Row(val line: NagoyaWave1Line, val station: NagoyaWave1Station) {
        val reference: String get() = line.row(station)
    }

    fun problems(): List<NagoyaWave1WiringProblem> {
        val rows = lines.flatMap { line -> line.stations.map { Row(line, it) } }
        val byCode = LinkedHashMap<String, Row>()
        for (row in rows) if (row.station.code !in byCode) byCode[row.station.code] = row
        return buildList {
            addAll(rowProblems(rows))
            addAll(topologyProblems())
            addAll(interchangeProblems(rows, byCode))
            addAll(voiceProblems(rows))
            addAll(tractionProblems())
            addAll(airportProblems(byCode))
            addAll(plateauProblems())
            addAll(renameProblems(byCode))
        }.distinct()
    }

    /**
     * Rows: unique codes, no blank field, hiragana readings, risk as decision 1472
     * gives it, a kana name read as written.
     */
    private fun rowProblems(rows: List<Row>): List<NagoyaWave1WiringProblem> = buildList {
        val codes = HashSet<String>()
        for (row in rows) {
            val station = row.station
            val reference = row.reference
            if (!codes.add(station.code)) add(NagoyaWave1WiringProblem.DuplicateCode(reference))
            val fields = listOf(station.code, station.zhName, station.jaName, station.enName, station.hiraganaReading)
            if (fields.any { it.isBlank() }) add(NagoyaWave1WiringProblem.EmptyField(reference))
            if (!NagoyaWave1Voice.isHiragana(station.hiraganaReading)) add(NagoyaWave1WiringProblem.NotHiragana(reference))
            if (station.ttsRisk != station.derivedRisk) add(NagoyaWave1WiringProblem.RiskMismatch(reference))
            val kana = NagoyaWave1Voice.scalars(station.jaName).all { it in 0x3041..0x30FC }
            if (kana && NagoyaWave1Voice.hiragana(station.jaName) != station.hiraganaReading) {
                add(NagoyaWave1WiringProblem.KanaMismatch(reference))
            }
        }
        if (rows.size != NagoyaWave1WiringSpec.EXPECTED_ROWS) add(NagoyaWave1WiringProblem.CountMismatch("rows ${rows.size}"))
    }

    /** Topology: termini are the end rows; the loop closes in order. */
    private fun topologyProblems(): List<NagoyaWave1WiringProblem> = buildList {
        for (line in lines) {
            when (val topology = line.topology) {
                is NagoyaWave1Topology.Linear -> {
                    if (topology.termini != listOfNotNull(line.stations.firstOrNull()?.code, line.stations.lastOrNull()?.code)) {
                        add(NagoyaWave1WiringProblem.TopologyBroken(line.id))
                    }
                }
                is NagoyaWave1Topology.Loop -> {
                    val order = line.loopOrder
                    val core = order.map(::stationNumber).dropLast(1)
                    if (order.firstOrNull() != topology.closesAt || order.lastOrNull() != topology.closesAt || core != core.sorted() ||
                        core.toSet().size != core.size || core.firstOrNull() != 1 || core.lastOrNull() != topology.totalStations ||
                        topology.closingVia.isEmpty()
                    ) {
                        add(NagoyaWave1WiringProblem.TopologyBroken(line.id))
                    }
                    if (line.stations.count { it.hub != null } < 2) add(NagoyaWave1WiringProblem.TopologyBroken(line.id))
                }
            }
        }
    }

    /** Interchanges: members and rows agree; the kept-apart stay apart. */
    private fun interchangeProblems(rows: List<Row>, byCode: Map<String, Row>): List<NagoyaWave1WiringProblem> = buildList {
        for (hub in interchanges) {
            val named = rows.filter { it.station.hub == hub.id }.map { it.station.code }
            if (named.toSet() != hub.members.toSet() || named.size != hub.members.size) add(NagoyaWave1WiringProblem.HubMismatch(hub.id))
            for (code in hub.distinctNames.keys.sorted()) {
                val station = byCode[code]?.station
                if (station == null || code !in hub.members) {
                    add(NagoyaWave1WiringProblem.HubMismatch("${hub.id}|$code"))
                    continue
                }
                if (listOf(station.jaName, station.zhName).any { it == hub.jaName || it == hub.zhName }) {
                    add(NagoyaWave1WiringProblem.Merged(code, hub.id))
                }
            }
            val lineCount = hub.members.mapNotNull { byCode[it]?.line?.id }.toSet().size
            if (lineCount < 2 && hub.externalLinks.isEmpty()) add(NagoyaWave1WiringProblem.HubMismatch(hub.id))
        }
        for (row in rows) {
            if (row.station.hub != null && interchanges.none { it.id == row.station.hub }) {
                add(NagoyaWave1WiringProblem.HubMismatch(row.reference))
            }
        }
    }

    /**
     * Voice: every row in one key; no name across two keys; the kept apart in keys
     * of their own; one reading per name.
     */
    private fun voiceProblems(rows: List<Row>): List<NagoyaWave1WiringProblem> = buildList {
        val keys = NagoyaWave1Voice.collect(lines)
        if (keys.size != NagoyaWave1WiringSpec.EXPECTED_VOICE_KEYS) add(NagoyaWave1WiringProblem.CountMismatch("voice keys ${keys.size}"))
        for (risk in NagoyaWave1TTSRisk.entries) {
            if (keys.count { it.risk == risk } != NagoyaWave1WiringSpec.expectedRiskCounts[risk]) {
                add(NagoyaWave1WiringProblem.CountMismatch("risk ${risk.rawValue}"))
            }
        }
        for (field in listOf(NagoyaWave1VoiceKey::zhKey, NagoyaWave1VoiceKey::enName)) {
            val seen = HashSet<String>()
            for (key in keys) if (!seen.add(field(key))) add(NagoyaWave1WiringProblem.Merged(field(key), key.jaName))
        }
        for (hub in interchanges) {
            for (code in hub.distinctNames.keys.sorted()) {
                val key = keys.firstOrNull { code in it.codes }
                if (key != null && key.codes.size > 1) add(NagoyaWave1WiringProblem.Merged(code, key.jaName))
            }
        }
        val readings = HashMap<String, String>()
        for (row in rows) {
            for (name in listOf(row.station.zhName, row.station.jaName)) {
                val earlier = readings[name]
                if (earlier != null && earlier != row.station.hiraganaReading) add(NagoyaWave1WiringProblem.ReadingConflict(row.reference))
                readings[name] = row.station.hiraganaReading
            }
        }
        if (announcerJapanese != null) {
            // The spec's own readings, as iOS holds them, not the injected lines'.
            for ((name, reading) in NagoyaWave1Voice.japanese) {
                val spoken = announcerJapanese.invoke(name)
                if (spoken != name && spoken != reading) add(NagoyaWave1WiringProblem.AnnouncerConflict(name))
            }
        }
    }

    /**
     * Traction: no join between lines that cannot share trains; every same-gauge,
     * different-power pair listed as forbidden; the game's gauge, where it knows
     * the system, the class's.
     */
    private fun tractionProblems(): List<NagoyaWave1WiringProblem> = buildList {
        for (join in joins) {
            val a = line(join.lineA)
            val b = line(join.lineB)
            if (a == null || b == null) {
                add(NagoyaWave1WiringProblem.UnknownLine("${join.lineA}|${join.lineB}"))
                continue
            }
            if (a.traction.mismatches(b.traction).isNotEmpty()) add(NagoyaWave1WiringProblem.TractionMismatch(a.id, b.id))
            if (NagoyaWave1TrackJoin.forbidden.any { setOf(it.lineA, it.lineB) == setOf(a.id, b.id) }) {
                add(NagoyaWave1WiringProblem.ForbiddenJoin(a.id, b.id))
            }
        }
        for ((index, a) in lines.withIndex()) {
            for (b in lines.drop(index + 1)) {
                if (a.traction.gaugeMm != b.traction.gaugeMm || a.traction == b.traction) continue
                if (NagoyaWave1LinePair(a.id, b.id) !in NagoyaWave1TrackJoin.forbidden) {
                    add(NagoyaWave1WiringProblem.BlindSpotUnlisted(a.id, b.id))
                }
            }
        }
        for (line in lines) {
            val gauge = NagoyaWave1TrackGauge.ofRealLine(line.id)
            if (gauge != null && gauge != line.traction.trackGauge) add(NagoyaWave1WiringProblem.GameGaugeMismatch(line.id))
        }
    }

    private fun airportProblems(byCode: Map<String, Row>): List<NagoyaWave1WiringProblem> = buildList {
        if (!inside(airport.referencePoint, JapanCorridorRegionID.JP_NAGOYA)) add(NagoyaWave1WiringProblem.OutsideRegion("airport:${airport.iata}"))
        if (airport.runwayElevationM < airport.elevationM) add(NagoyaWave1WiringProblem.Airport("runway below aerodrome"))
        if (airport.runways.size != 1) add(NagoyaWave1WiringProblem.Airport("runways"))
        if (airport.plannedRunway.designator.isNotEmpty()) add(NagoyaWave1WiringProblem.Airport("plannedRunway.designator"))
        val rail = byCode[airport.railStation]
        if (rail?.line?.id != airport.railLine || rail.station.hub != "chubu-airport") add(NagoyaWave1WiringProblem.Airport("railStation"))
        for (candidate in airport.railStationCandidates) {
            if (!inside(candidate, JapanCorridorRegionID.JP_NAGOYA)) add(NagoyaWave1WiringProblem.OutsideRegion("airport:${airport.railStation}"))
        }
        if (interchanges.firstOrNull { it.id == "chubu-airport" }?.externalLinks?.contains("airport:${airport.iata}") != true) {
            add(NagoyaWave1WiringProblem.Airport("interchange"))
        }
    }

    /**
     * PLATEAU stations: in their region, registered at the box centre and near the
     * GSI point, half a box in Int16 centimetres, raised platforms with a rail
     * height, triangles within a cell's budget.
     */
    private fun plateauProblems(): List<NagoyaWave1WiringProblem> = buildList {
        val cells = LinkedHashMap<String, Int>()
        for (station in plateau) {
            for ((name, point) in listOf("modelOrigin" to station.modelOrigin, "registration" to station.registration, "gsi" to station.gsi)) {
                if (!inside(point, station.region)) add(NagoyaWave1WiringProblem.OutsideRegion("${station.id}.$name"))
            }
            val centre = moved(station.modelOrigin, east = station.bboxCentreOffsetEastM, north = station.bboxCentreOffsetNorthM)
            if (distanceM(centre, station.registration) > OFFSET_TOLERANCE_M || distanceM(station.registration, station.gsi) > GSI_TOLERANCE_M) {
                add(NagoyaWave1WiringProblem.RegistrationOff(station.id))
            }
            if (min(min(station.bboxEastM, station.bboxNorthM), station.bboxHeightM) <= 0 ||
                max(station.bboxEastM, station.bboxNorthM) / 2 > INT16_CENTIMETRE_RANGE_M
            ) {
                add(NagoyaWave1WiringProblem.BoundingBox(station.id))
            }
            if (!(station.nearTriangles > station.farTriangles && station.farTriangles > 0)) add(NagoyaWave1WiringProblem.Triangles(station.id))
            if (station.landmark.isEmpty()) add(NagoyaWave1WiringProblem.Landmark(station.id))
            if (station.levels.any { it.isRaised } && station.landmark.any { it.railHeightM == null }) {
                add(NagoyaWave1WiringProblem.Landmark(station.id))
            }
            for (level in station.levels) {
                val height = level.modelRailHeightM ?: continue
                if (if (level.isRaised) height <= VIADUCT_M else level.model == GROUND && height > GROUND_MAX_M) {
                    add(NagoyaWave1WiringProblem.Landmark("${station.id}|${level.tracks}"))
                }
            }
            if (station.landmark.size > 1 && station.landmark.any { it.whenDrawn == null }) add(NagoyaWave1WiringProblem.Landmark(station.id))
            val x = floor(station.registration.lon * 111_320 * cos(station.registration.lat * PI / 180) / CELL_M).toLong()
            val y = floor(station.registration.lat * 110_540 / CELL_M).toLong()
            cells["$x,$y"] = (cells["$x,$y"] ?: 0) + station.nearTriangles
        }
        for ((cell, triangles) in cells) if (triangles > CELL_TRIANGLES) add(NagoyaWave1WiringProblem.Triangles(cell))
    }

    private val NagoyaWave1PlateauStation.Tracks.isRaised: Boolean get() = model == ELEVATED || model == ELEVATED_UPPER

    /** Renames are written in the station's note. */
    private fun renameProblems(byCode: Map<String, Row>): List<NagoyaWave1WiringProblem> = buildList {
        for (rename in NagoyaWave1WiringSpec.renames) {
            val note = byCode[rename.code]?.station?.note
            if (note == null || rename.former !in note || rename.since !in note) add(NagoyaWave1WiringProblem.RenameMissing(rename.code))
        }
    }

    companion object {
        /** The contract's region boxes. */
        val regionBoxes: Map<JapanCorridorRegionID, NagoyaWave1RegionBox> = mapOf(
            JapanCorridorRegionID.JP_NAGOYA to NagoyaWave1RegionBox(34.5, 35.7, 136.4, 137.9),
            JapanCorridorRegionID.JP_TOKYO to NagoyaWave1RegionBox(35.3, 35.9, 139.3, 140.1),
            JapanCorridorRegionID.JP_HOKURIKU to NagoyaWave1RegionBox(35.6, 37.0, 135.9, 137.4),
        )
        const val OFFSET_TOLERANCE_M = 0.5
        const val GSI_TOLERANCE_M = 150.0

        /** `glb_to_swift` keeps whole centimetres in an Int16. */
        const val INT16_CENTIMETRE_RANGE_M = 327.67

        /** Decision 1198: near-landmark triangles per 8.192 km cell. */
        const val CELL_M = 8_192.0
        const val CELL_TRIANGLES = 120_000

        /** iOS `Map3DRealTrains`' viaduct height: a rail higher than this is raised. */
        const val VIADUCT_M = 4.0

        /** A rail this close to the ground is laid on it. */
        const val GROUND_MAX_M = 1.5
        const val EARTH_M = 6_371_008.8

        fun inside(point: NagoyaWave1Airport.Point, region: JapanCorridorRegionID): Boolean {
            val box = regionBoxes[region] ?: return false
            return point.lat in box.south..box.north && point.lon in box.west..box.east
        }

        fun distanceM(a: NagoyaWave1Airport.Point, b: NagoyaWave1Airport.Point): Double {
            val radians = PI / 180
            val dLat = (b.lat - a.lat) * radians
            val dLon = (b.lon - a.lon) * radians
            val h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * radians) * cos(b.lat * radians) * sin(dLon / 2) * sin(dLon / 2)
            return 2 * EARTH_M * asin(min(1.0, sqrt(h)))
        }

        fun moved(point: NagoyaWave1Airport.Point, east: Double, north: Double): NagoyaWave1Airport.Point {
            val degrees = 180 / PI
            return NagoyaWave1Airport.Point(
                lat = point.lat + north / EARTH_M * degrees,
                lon = point.lon + east / (EARTH_M * cos(point.lat / degrees)) * degrees,
            )
        }

        /** The number in a station code (`M07` is 7), -1 where it has none. */
        private fun stationNumber(code: String): Int = code.dropWhile { it !in '0'..'9' }.toIntOrNull() ?: -1
    }
}

// endregion
