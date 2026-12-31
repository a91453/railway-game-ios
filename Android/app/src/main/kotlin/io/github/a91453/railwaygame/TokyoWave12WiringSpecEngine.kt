package io.github.a91453.railwaygame

/** Decision 2210. Tokyo waves 1 and 2, including the through-running partners. */
internal object TokyoWave12WiringSpecEngine {
    enum class Risk { low, medium, high }
    enum class Collection { overhead, thirdRail }
    enum class Mismatch { gauge, voltage, collection }
    enum class TractionClass(val rawValue: String, val gauge: RailGauge, val volts: Int, val collection: Collection) {
        capeOverhead1500("cape-dc1500-overhead", RailGauge.CAPE, 1500, Collection.overhead),
        standardOverhead1500("standard-dc1500-overhead", RailGauge.STANDARD, 1500, Collection.overhead),
        standardThirdRail600("standard-dc600-thirdRail", RailGauge.STANDARD, 600, Collection.thirdRail);

        fun mismatches(other: TractionClass) = buildList {
            if (gauge != other.gauge) add(Mismatch.gauge)
            if (volts != other.volts) add(Mismatch.voltage)
            if (collection != other.collection) add(Mismatch.collection)
        }
        fun isCompatible(other: TractionClass) = mismatches(other).isEmpty()
        fun isGaugeCompatible(other: TractionClass) = gauge == other.gauge
    }

    object Traction {
        val lines = mapOf(
        "jreast:JY" to TractionClass.capeOverhead1500, "jreast:JK" to TractionClass.capeOverhead1500, "jreast:JC" to TractionClass.capeOverhead1500,
        "jreast:JT" to TractionClass.capeOverhead1500, "jreast:JO" to TractionClass.capeOverhead1500, "tokyu:TY" to TractionClass.capeOverhead1500,
        "metro:G" to TractionClass.standardThirdRail600, "metro:M" to TractionClass.standardThirdRail600,
        "toei:A" to TractionClass.standardOverhead1500, "keikyu:KK" to TractionClass.standardOverhead1500, "keikyu:KK-airport" to TractionClass.standardOverhead1500,
        "keisei:KS" to TractionClass.standardOverhead1500, "metro:F" to TractionClass.capeOverhead1500, "mm:MM" to TractionClass.capeOverhead1500,
        )
        val throughPartners = listOf("keisei:KS", "metro:F", "mm:MM")
        fun of(line: String) = lines[line]
        fun expectedGauge(line: String) = lines[line]?.let { TrackGauge(it.gauge) }
        val systemsSplitByLine get() = lines.entries.groupBy { it.key.substringBefore(':') }
            .mapValues { (_, group) -> group.groupBy({ it.value.gauge }, { it.key.substringAfter(':') })
                .mapValues { it.value.sorted() } }.filterValues { it.size > 1 }

        fun gaugeOnlyBlindSpots(ids: List<String>) = buildList {
            for ((i, a) in ids.withIndex()) for (b in ids.drop(i + 1)) {
                val left = of(a) ?: continue
                val right = of(b) ?: continue
                if (left.isGaugeCompatible(right) && !left.isCompatible(right)) add(listOf(a, b))
            }
        }
    }

    data class Station(
        val code: String, val jaName: String, val hiraganaReading: String, val ttsRisk: Risk,
        val canonicalStationKey: String, val zhKey: String? = null, val enName: String? = null,
    ) {
        val writtenTextJa get() = if (ttsRisk == Risk.low) jaName else hiraganaReading
        val voiceKey get() = jaName
    }
    enum class Topology { loop, linear }
    data class Stock(val series: String, val cars: List<Int>, val maxKmh: Int)
    data class Line(
        val id: String, val wave: Int, val jaName: String, val topology: Topology,
        val stations: List<Station>, val branch: List<Station> = emptyList(),
        val branchJoins: String? = null, val joins: String? = null,
        val peakHeadwayMinutes: Double, val offpeakHeadwayMinutes: Double, val rollingStock: List<Stock>,
    ) {
        val system get() = id.substringBefore(':')
        fun row(station: Station) = "$id|${station.code}"
        val allStations get() = stations + branch
        val traction get() = Traction.of(id)
    }
    data class Interchange(val id: String, val jaName: String, val members: List<String>) {
        val canonicalStationKey get() = "hub:$id"
    }
    data class ThroughRun(val node: String, val peer: String, val hub: String) {
        companion object {
            fun line(node: String, lines: List<Line>): String? {
                if (':' !in node) return lines.firstOrNull { it.allStations.any { s -> s.code == node } }?.id
                val parts = node.trimStart(':').split(':', limit = 2)
                if (parts.size != 2 || parts[1].isEmpty()) return null
                return parts[0] + ":" + parts[1].dropLastWhile {
                    it.category in listOf(CharCategory.DECIMAL_DIGIT_NUMBER, CharCategory.LETTER_NUMBER, CharCategory.OTHER_NUMBER)
                }
            }
        }
    }
    data class LandmarkOption(
        val railHeightM: Double, val suppressesPlatforms: String, val keepsBelowM: Double?, val condition: String?,
    )
    data class PlateauStation(
        val id: String, val nameJa: String, val nameZh: String, val nameEn: String, val hub: String?,
        val landmarkOptions: List<LandmarkOption>, val checklistItems: Int,
    )
    object Haneda {
        const val airportKey = "hnd"
        const val line = "keikyu:KK-airport"
        const val hub = "haneda"
        const val terminal1And2 = "KK17"
        const val terminal3 = "KK16"
    }
    data class Pending(val scope: String, val field: String, val resolveWhen: String)
    val addedHere = setOf("stations|zh")
    const val packInGame = false
    val systems get() = Traction.lines.keys.map { it.substringBefore(':') }.distinct().sorted()
    val expectedRisk = mapOf(Risk.high to 47, Risk.medium to 27, Risk.low to 113)
    const val expectedSharedKeys = 32
    const val expectedMergedRows = 51

    val yamanote = Line(
        id = "jreast:JY", wave = 1, jaName = "山手線", topology = Topology.loop,
        stations = listOf(
            Station("JY01", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("JY02", "神田", "かんだ", Risk.low, "jreast|神田"),
            Station("JY03", "秋葉原", "あきはばら", Risk.low, "jreast|秋葉原"),
            Station("JY04", "御徒町", "おかちまち", Risk.high, "jreast|御徒町"),
            Station("JY05", "上野", "うえの", Risk.low, "jreast|上野"),
            Station("JY06", "鶯谷", "うぐいすだに", Risk.high, "jreast|鶯谷"),
            Station("JY07", "日暮里", "にっぽり", Risk.high, "jreast|日暮里"),
            Station("JY08", "西日暮里", "にしにっぽり", Risk.high, "jreast|西日暮里"),
            Station("JY09", "田端", "たばた", Risk.low, "jreast|田端"),
            Station("JY10", "駒込", "こまごめ", Risk.medium, "jreast|駒込"),
            Station("JY11", "巣鴨", "すがも", Risk.low, "jreast|巣鴨"),
            Station("JY12", "大塚", "おおつか", Risk.low, "jreast|大塚"),
            Station("JY13", "池袋", "いけぶくろ", Risk.low, "hub:ikebukuro"),
            Station("JY14", "目白", "めじろ", Risk.low, "jreast|目白"),
            Station("JY15", "高田馬場", "たかだのばば", Risk.high, "jreast|高田馬場"),
            Station("JY16", "新大久保", "しんおおくぼ", Risk.low, "jreast|新大久保"),
            Station("JY17", "新宿", "しんじゅく", Risk.low, "hub:shinjuku"),
            Station("JY18", "代々木", "よよぎ", Risk.low, "jreast|代々木"),
            Station("JY19", "原宿", "はらじゅく", Risk.low, "jreast|原宿"),
            Station("JY20", "渋谷", "しぶや", Risk.low, "hub:shibuya"),
            Station("JY21", "恵比寿", "えびす", Risk.low, "jreast|恵比寿"),
            Station("JY22", "目黒", "めぐろ", Risk.low, "jreast|目黒"),
            Station("JY23", "五反田", "ごたんだ", Risk.low, "jreast|五反田"),
            Station("JY24", "大崎", "おおさき", Risk.low, "jreast|大崎"),
            Station("JY25", "品川", "しながわ", Risk.low, "hub:shinagawa"),
            Station("JY26", "高輪ゲートウェイ", "たかなわげーとうぇい", Risk.high, "jreast|高輪ゲートウェイ"),
            Station("JY27", "田町", "たまち", Risk.medium, "jreast|田町"),
            Station("JY28", "浜松町", "はままつちょう", Risk.medium, "jreast|浜松町"),
            Station("JY29", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("JY30", "有楽町", "ゆうらくちょう", Risk.medium, "jreast|有楽町"),
        ),
        peakHeadwayMinutes = 2.5, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "E235系0番台", cars = listOf(11), maxKmh = 90))
    )
    val keihinTohoku = Line(
        id = "jreast:JK", wave = 1, jaName = "京浜東北線・根岸線", topology = Topology.linear,
        stations = listOf(
            Station("JK01", "大船", "おおふな", Risk.low, "jreast|大船"),
            Station("JK02", "本郷台", "ほんごうだい", Risk.low, "jreast|本郷台"),
            Station("JK03", "港南台", "こうなんだい", Risk.low, "jreast|港南台"),
            Station("JK04", "洋光台", "ようこうだい", Risk.low, "jreast|洋光台"),
            Station("JK05", "新杉田", "しんすぎた", Risk.low, "jreast|新杉田"),
            Station("JK06", "磯子", "いそご", Risk.high, "jreast|磯子"),
            Station("JK07", "根岸", "ねぎし", Risk.low, "jreast|根岸"),
            Station("JK08", "山手", "やまて", Risk.high, "jreast|山手"),
            Station("JK09", "石川町", "いしかわちょう", Risk.medium, "jreast|石川町"),
            Station("JK10", "関内", "かんない", Risk.low, "jreast|関内"),
            Station("JK11", "桜木町", "さくらぎちょう", Risk.medium, "jreast|桜木町"),
            Station("JK12", "横浜", "よこはま", Risk.low, "hub:yokohama"),
            Station("JK13", "東神奈川", "ひがしかながわ", Risk.low, "jreast|東神奈川"),
            Station("JK14", "新子安", "しんこやす", Risk.low, "jreast|新子安"),
            Station("JK15", "鶴見", "つるみ", Risk.low, "jreast|鶴見"),
            Station("JK16", "川崎", "かわさき", Risk.low, "jreast|川崎"),
            Station("JK17", "蒲田", "かまた", Risk.low, "jreast|蒲田"),
            Station("JK18", "大森", "おおもり", Risk.low, "jreast|大森"),
            Station("JK19", "大井町", "おおいまち", Risk.medium, "jreast|大井町"),
            Station("JK20", "品川", "しながわ", Risk.low, "hub:shinagawa"),
            Station("JK21", "高輪ゲートウェイ", "たかなわげーとうぇい", Risk.high, "jreast|高輪ゲートウェイ"),
            Station("JK22", "田町", "たまち", Risk.medium, "jreast|田町"),
            Station("JK23", "浜松町", "はままつちょう", Risk.medium, "jreast|浜松町"),
            Station("JK24", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("JK25", "有楽町", "ゆうらくちょう", Risk.medium, "jreast|有楽町"),
            Station("JK26", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("JK27", "神田", "かんだ", Risk.low, "jreast|神田"),
            Station("JK28", "秋葉原", "あきはばら", Risk.low, "jreast|秋葉原"),
            Station("JK29", "御徒町", "おかちまち", Risk.high, "jreast|御徒町"),
            Station("JK30", "上野", "うえの", Risk.low, "jreast|上野"),
            Station("JK31", "鶯谷", "うぐいすだに", Risk.high, "jreast|鶯谷"),
            Station("JK32", "日暮里", "にっぽり", Risk.high, "jreast|日暮里"),
            Station("JK33", "西日暮里", "にしにっぽり", Risk.high, "jreast|西日暮里"),
            Station("JK34", "田端", "たばた", Risk.low, "jreast|田端"),
            Station("JK35", "上中里", "かみなかざと", Risk.high, "jreast|上中里"),
            Station("JK36", "王子", "おうじ", Risk.low, "jreast|王子"),
            Station("JK37", "東十条", "ひがしじゅうじょう", Risk.low, "jreast|東十条"),
            Station("JK38", "赤羽", "あかばね", Risk.low, "jreast|赤羽"),
            Station("JK39", "川口", "かわぐち", Risk.low, "jreast|川口"),
            Station("JK40", "西川口", "にしかわぐち", Risk.low, "jreast|西川口"),
            Station("JK41", "蕨", "わらび", Risk.high, "jreast|蕨"),
            Station("JK42", "南浦和", "みなみうらわ", Risk.low, "jreast|南浦和"),
            Station("JK43", "浦和", "うらわ", Risk.low, "jreast|浦和"),
            Station("JK44", "北浦和", "きたうらわ", Risk.low, "jreast|北浦和"),
            Station("JK45", "与野", "よの", Risk.high, "jreast|与野"),
            Station("JK46", "さいたま新都心", "さいたましんとしん", Risk.low, "jreast|さいたま新都心"),
            Station("JK47", "大宮", "おおみや", Risk.low, "jreast|大宮"),
        ),
        peakHeadwayMinutes = 3.0, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "E233系1000番台", cars = listOf(10), maxKmh = 90))
    )
    val chuoRapid = Line(
        id = "jreast:JC", wave = 1, jaName = "中央線快速", topology = Topology.linear,
        stations = listOf(
            Station("JC01", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("JC02", "神田", "かんだ", Risk.low, "jreast|神田"),
            Station("JC03", "御茶ノ水", "おちゃのみず", Risk.high, "jreast|御茶ノ水"),
            Station("JC04", "四ツ谷", "よつや", Risk.high, "hub:yotsuya"),
            Station("JC05", "新宿", "しんじゅく", Risk.low, "hub:shinjuku"),
            Station("JC06", "中野", "なかの", Risk.medium, "jreast|中野"),
            Station("JC07", "高円寺", "こうえんじ", Risk.low, "jreast|高円寺"),
            Station("JC08", "阿佐ケ谷", "あさがや", Risk.medium, "jreast|阿佐ケ谷"),
            Station("JC09", "荻窪", "おぎくぼ", Risk.low, "jreast|荻窪"),
            Station("JC10", "西荻窪", "にしおぎくぼ", Risk.low, "jreast|西荻窪"),
            Station("JC11", "吉祥寺", "きちじょうじ", Risk.high, "jreast|吉祥寺"),
            Station("JC12", "三鷹", "みたか", Risk.low, "jreast|三鷹"),
            Station("JC13", "武蔵境", "むさしさかい", Risk.low, "jreast|武蔵境"),
            Station("JC14", "東小金井", "ひがしこがねい", Risk.low, "jreast|東小金井"),
            Station("JC15", "武蔵小金井", "むさしこがねい", Risk.low, "jreast|武蔵小金井"),
            Station("JC16", "国分寺", "こくぶんじ", Risk.low, "jreast|国分寺"),
            Station("JC17", "西国分寺", "にしこくぶんじ", Risk.low, "jreast|西国分寺"),
            Station("JC18", "国立", "くにたち", Risk.high, "jreast|国立"),
            Station("JC19", "立川", "たちかわ", Risk.low, "jreast|立川"),
            Station("JC20", "日野", "ひの", Risk.low, "jreast|日野"),
            Station("JC21", "豊田", "とよだ", Risk.high, "jreast|豊田"),
            Station("JC22", "八王子", "はちおうじ", Risk.low, "jreast|八王子"),
            Station("JC23", "西八王子", "にしはちおうじ", Risk.low, "jreast|西八王子"),
            Station("JC24", "高尾", "たかお", Risk.low, "jreast|高尾"),
        ),
        peakHeadwayMinutes = 2.5, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "E233系0番台", cars = listOf(12), maxKmh = 100))
    )
    val tokaido = Line(
        id = "jreast:JT", wave = 1, jaName = "東海道線", topology = Topology.linear,
        stations = listOf(
            Station("JT01", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("JT02", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("JT03", "品川", "しながわ", Risk.low, "hub:shinagawa"),
            Station("JT04", "川崎", "かわさき", Risk.low, "jreast|川崎"),
            Station("JT05", "横浜", "よこはま", Risk.low, "hub:yokohama"),
        ),
        peakHeadwayMinutes = 4.0, offpeakHeadwayMinutes = 10.0,
        rollingStock = listOf(Stock(series = "E231系・E233系", cars = listOf(10, 15), maxKmh = 120))
    )
    val ginza = Line(
        id = "metro:G", wave = 2, jaName = "銀座線", topology = Topology.linear,
        stations = listOf(
            Station("G01", "渋谷", "しぶや", Risk.low, "hub:shibuya"),
            Station("G02", "表参道", "おもてさんどう", Risk.low, "metro|表参道"),
            Station("G03", "外苑前", "がいえんまえ", Risk.low, "metro|外苑前"),
            Station("G04", "青山一丁目", "あおやまいっちょうめ", Risk.low, "metro|青山一丁目"),
            Station("G05", "赤坂見附", "あかさかみつけ", Risk.low, "metro|赤坂見附"),
            Station("G06", "溜池山王", "ためいけさんのう", Risk.low, "metro|溜池山王"),
            Station("G07", "虎ノ門", "とらのもん", Risk.low, "metro|虎ノ門"),
            Station("G08", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("G09", "銀座", "ぎんざ", Risk.low, "metro|銀座"),
            Station("G10", "京橋", "きょうばし", Risk.low, "metro|京橋"),
            Station("G11", "日本橋", "にほんばし", Risk.high, "metro|日本橋"),
            Station("G12", "三越前", "みつこしまえ", Risk.low, "metro|三越前"),
            Station("G13", "神田", "かんだ", Risk.low, "metro|神田"),
            Station("G14", "末広町", "すえひろちょう", Risk.medium, "metro|末広町"),
            Station("G15", "上野広小路", "うえのひろこうじ", Risk.low, "metro|上野広小路"),
            Station("G16", "上野", "うえの", Risk.low, "metro|上野"),
            Station("G17", "稲荷町", "いなりちょう", Risk.medium, "metro|稲荷町"),
            Station("G18", "田原町", "たわらまち", Risk.high, "metro|田原町"),
            Station("G19", "浅草", "あさくさ", Risk.low, "metro|浅草"),
        ),
        peakHeadwayMinutes = 2.0, offpeakHeadwayMinutes = 3.0,
        rollingStock = listOf(Stock(series = "1000系", cars = listOf(6), maxKmh = 80))
    )
    val marunouchi = Line(
        id = "metro:M", wave = 2, jaName = "丸ノ内線", topology = Topology.linear,
        stations = listOf(
            Station("M01", "荻窪", "おぎくぼ", Risk.low, "metro|荻窪"),
            Station("M02", "南阿佐ケ谷", "みなみあさがや", Risk.medium, "metro|南阿佐ケ谷"),
            Station("M03", "新高円寺", "しんこうえんじ", Risk.low, "metro|新高円寺"),
            Station("M04", "東高円寺", "ひがしこうえんじ", Risk.low, "metro|東高円寺"),
            Station("M05", "新中野", "しんなかの", Risk.low, "metro|新中野"),
            Station("M06", "中野坂上", "なかのさかうえ", Risk.medium, "metro|中野坂上"),
            Station("M07", "西新宿", "にししんじゅく", Risk.low, "metro|西新宿"),
            Station("M08", "新宿", "しんじゅく", Risk.low, "hub:shinjuku"),
            Station("M09", "新宿三丁目", "しんじゅくさんちょうめ", Risk.low, "metro|新宿三丁目"),
            Station("M10", "新宿御苑前", "しんじゅくぎょえんまえ", Risk.high, "metro|新宿御苑前"),
            Station("M11", "四谷三丁目", "よつやさんちょうめ", Risk.high, "metro|四谷三丁目"),
            Station("M12", "四ツ谷", "よつや", Risk.high, "hub:yotsuya"),
            Station("M13", "赤坂見附", "あかさかみつけ", Risk.low, "metro|赤坂見附"),
            Station("M14", "国会議事堂前", "こっかいぎじどうまえ", Risk.low, "metro|国会議事堂前"),
            Station("M15", "霞ケ関", "かすみがせき", Risk.medium, "metro|霞ケ関"),
            Station("M16", "銀座", "ぎんざ", Risk.low, "metro|銀座"),
            Station("M17", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("M18", "大手町", "おおてまち", Risk.medium, "metro|大手町"),
            Station("M19", "淡路町", "あわじちょう", Risk.medium, "metro|淡路町"),
            Station("M20", "御茶ノ水", "おちゃのみず", Risk.high, "metro|御茶ノ水"),
            Station("M21", "本郷三丁目", "ほんごうさんちょうめ", Risk.low, "metro|本郷三丁目"),
            Station("M22", "後楽園", "こうらくえん", Risk.low, "metro|後楽園"),
            Station("M23", "茗荷谷", "みょうがだに", Risk.high, "metro|茗荷谷"),
            Station("M24", "新大塚", "しんおおつか", Risk.low, "metro|新大塚"),
            Station("M25", "池袋", "いけぶくろ", Risk.low, "hub:ikebukuro"),
        ),
        branch = listOf(
            Station("m03", "方南町", "ほうなんちょう", Risk.medium, "metro|方南町"),
            Station("m04", "中野富士見町", "なかのふじみちょう", Risk.medium, "metro|中野富士見町"),
            Station("m05", "中野新橋", "なかのしんばし", Risk.medium, "metro|中野新橋"),
            Station("m06", "中野坂上", "なかのさかうえ", Risk.medium, "metro|中野坂上"),
        ),
        branchJoins = "M06",
        peakHeadwayMinutes = 2.0, offpeakHeadwayMinutes = 4.0,
        rollingStock = listOf(Stock(series = "2000系", cars = listOf(6), maxKmh = 80))
    )
    val asakusa = Line(
        id = "toei:A", wave = 2, jaName = "浅草線", topology = Topology.linear,
        stations = listOf(
            Station("A01", "西馬込", "にしまごめ", Risk.low, "toei|西馬込"),
            Station("A02", "馬込", "まごめ", Risk.medium, "toei|馬込"),
            Station("A03", "中延", "なかのぶ", Risk.high, "toei|中延"),
            Station("A04", "戸越", "とごし", Risk.high, "toei|戸越"),
            Station("A05", "五反田", "ごたんだ", Risk.low, "toei|五反田"),
            Station("A06", "高輪台", "たかなわだい", Risk.low, "toei|高輪台"),
            Station("A07", "泉岳寺", "せんがくじ", Risk.low, "hub:sengakuji"),
            Station("A08", "三田", "みた", Risk.high, "toei|三田"),
            Station("A09", "大門", "だいもん", Risk.high, "toei|大門"),
            Station("A10", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("A11", "東銀座", "ひがしぎんざ", Risk.low, "toei|東銀座"),
            Station("A12", "宝町", "たからちょう", Risk.medium, "toei|宝町"),
            Station("A13", "日本橋", "にほんばし", Risk.high, "toei|日本橋"),
            Station("A14", "人形町", "にんぎょうちょう", Risk.medium, "toei|人形町"),
            Station("A15", "東日本橋", "ひがしにほんばし", Risk.high, "toei|東日本橋"),
            Station("A16", "浅草橋", "あさくさばし", Risk.high, "toei|浅草橋"),
            Station("A17", "蔵前", "くらまえ", Risk.low, "toei|蔵前"),
            Station("A18", "浅草", "あさくさ", Risk.low, "toei|浅草"),
            Station("A19", "本所吾妻橋", "ほんじょあづまばし", Risk.high, "toei|本所吾妻橋"),
            Station("A20", "押上", "おしあげ", Risk.high, "hub:oshiage"),
        ),
        peakHeadwayMinutes = 3.0, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "5500形", cars = listOf(8), maxKmh = 110))
    )
    val keikyuMain = Line(
        id = "keikyu:KK", wave = 2, jaName = "京急本線", topology = Topology.linear,
        stations = listOf(
            Station("KK00", "泉岳寺", "せんがくじ", Risk.low, "hub:sengakuji"),
            Station("KK01", "品川", "しながわ", Risk.low, "hub:shinagawa"),
            Station("KK02", "北品川", "きたしながわ", Risk.medium, "keikyu|北品川"),
            Station("KK03", "新馬場", "しんばんば", Risk.high, "keikyu|新馬場"),
            Station("KK04", "青物横丁", "あおものよこちょう", Risk.low, "keikyu|青物横丁"),
            Station("KK05", "鮫洲", "さめず", Risk.high, "keikyu|鮫洲"),
            Station("KK06", "立会川", "たちあいがわ", Risk.high, "keikyu|立会川"),
            Station("KK07", "大森海岸", "おおもりかいがん", Risk.low, "keikyu|大森海岸"),
            Station("KK08", "平和島", "へいわじま", Risk.low, "keikyu|平和島"),
            Station("KK09", "大森町", "おおもりまち", Risk.medium, "keikyu|大森町"),
            Station("KK10", "梅屋敷", "うめやしき", Risk.low, "keikyu|梅屋敷"),
            Station("KK11", "京急蒲田", "けいきゅうかまた", Risk.medium, "keikyu|京急蒲田"),
            Station("KK18", "雑色", "ぞうしき", Risk.high, "keikyu|雑色"),
            Station("KK19", "六郷土手", "ろくごうどて", Risk.low, "keikyu|六郷土手"),
            Station("KK20", "京急川崎", "けいきゅうかわさき", Risk.medium, "keikyu|京急川崎"),
            Station("KK27", "八丁畷", "はっちょうなわて", Risk.high, "keikyu|八丁畷"),
            Station("KK28", "鶴見市場", "つるみいちば", Risk.low, "keikyu|鶴見市場"),
            Station("KK29", "京急鶴見", "けいきゅうつるみ", Risk.low, "keikyu|京急鶴見"),
            Station("KK30", "花月総持寺", "かげつそうじじ", Risk.high, "keikyu|花月総持寺"),
            Station("KK31", "生麦", "なまむぎ", Risk.high, "keikyu|生麦"),
            Station("KK32", "京急新子安", "けいきゅうしんこやす", Risk.low, "keikyu|京急新子安"),
            Station("KK33", "子安", "こやす", Risk.low, "keikyu|子安"),
            Station("KK34", "神奈川新町", "かながわしんまち", Risk.medium, "keikyu|神奈川新町"),
            Station("KK35", "京急東神奈川", "けいきゅうひがしかながわ", Risk.low, "keikyu|京急東神奈川"),
            Station("KK36", "神奈川", "かながわ", Risk.low, "keikyu|神奈川"),
            Station("KK37", "横浜", "よこはま", Risk.low, "hub:yokohama"),
        ),
        peakHeadwayMinutes = 3.0, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "新1000形", cars = listOf(4, 6, 8), maxKmh = 120))
    )
    val keikyuAirport = Line(
        id = "keikyu:KK-airport", wave = 2, jaName = "空港線", topology = Topology.linear,
        stations = listOf(
            Station("KK12", "糀谷", "こうじや", Risk.high, "keikyu|糀谷"),
            Station("KK13", "大鳥居", "おおとりい", Risk.low, "keikyu|大鳥居"),
            Station("KK14", "穴守稲荷", "あなもりいなり", Risk.low, "keikyu|穴守稲荷"),
            Station("KK15", "天空橋", "てんくうばし", Risk.high, "keikyu|天空橋"),
            Station("KK16", "羽田空港第3ターミナル", "はねだくうこうだいさんたーみなる", Risk.high, "keikyu|羽田空港第3ターミナル"),
            Station("KK17", "羽田空港第1・第2ターミナル", "はねだくうこうだいいち・だいにたーみなる", Risk.high, "hub:haneda"),
        ),
        joins = "KK11",
        peakHeadwayMinutes = 5.0, offpeakHeadwayMinutes = 10.0,
        rollingStock = listOf(Stock(series = "新1000形", cars = listOf(6, 8), maxKmh = 120))
    )
    val yokosuka = Line(
        id = "jreast:JO", wave = 2, jaName = "横須賀線", topology = Topology.linear,
        stations = listOf(
            Station("JO19", "東京", "とうきょう", Risk.low, "hub:tokyo"),
            Station("JO18", "新橋", "しんばし", Risk.high, "hub:shimbashi"),
            Station("JO17", "品川", "しながわ", Risk.low, "hub:shinagawa"),
            Station("JO16", "西大井", "にしおおい", Risk.low, "jreast|西大井"),
            Station("JO15", "武蔵小杉", "むさしこすぎ", Risk.low, "jreast|武蔵小杉"),
            Station("JO14", "新川崎", "しんかわさき", Risk.low, "jreast|新川崎"),
            Station("JO13", "横浜", "よこはま", Risk.low, "hub:yokohama"),
            Station("JO12", "保土ケ谷", "ほどがや", Risk.high, "jreast|保土ケ谷"),
            Station("JO11", "東戸塚", "ひがしとつか", Risk.low, "jreast|東戸塚"),
            Station("JO10", "戸塚", "とつか", Risk.low, "jreast|戸塚"),
            Station("JO09", "大船", "おおふな", Risk.low, "jreast|大船"),
        ),
        peakHeadwayMinutes = 6.0, offpeakHeadwayMinutes = 15.0,
        rollingStock = listOf(Stock(series = "E235系1000番台", cars = listOf(11, 15), maxKmh = 120))
    )
    val toyoko = Line(
        id = "tokyu:TY", wave = 2, jaName = "東横線", topology = Topology.linear,
        stations = listOf(
            Station("TY01", "渋谷", "しぶや", Risk.low, "hub:shibuya"),
            Station("TY02", "代官山", "だいかんやま", Risk.low, "tokyu|代官山"),
            Station("TY03", "中目黒", "なかめぐろ", Risk.low, "tokyu|中目黒"),
            Station("TY04", "祐天寺", "ゆうてんじ", Risk.high, "tokyu|祐天寺"),
            Station("TY05", "学芸大学", "がくげいだいがく", Risk.low, "tokyu|学芸大学"),
            Station("TY06", "都立大学", "とりつだいがく", Risk.low, "tokyu|都立大学"),
            Station("TY07", "自由が丘", "じゆうがおか", Risk.low, "tokyu|自由が丘"),
            Station("TY08", "田園調布", "でんえんちょうふ", Risk.low, "tokyu|田園調布"),
            Station("TY09", "多摩川", "たまがわ", Risk.low, "tokyu|多摩川"),
            Station("TY10", "新丸子", "しんまるこ", Risk.low, "tokyu|新丸子"),
            Station("TY11", "武蔵小杉", "むさしこすぎ", Risk.low, "tokyu|武蔵小杉"),
            Station("TY12", "元住吉", "もとすみよし", Risk.low, "tokyu|元住吉"),
            Station("TY13", "日吉", "ひよし", Risk.low, "tokyu|日吉"),
            Station("TY14", "綱島", "つなしま", Risk.low, "tokyu|綱島"),
            Station("TY15", "大倉山", "おおくらやま", Risk.low, "tokyu|大倉山"),
            Station("TY16", "菊名", "きくな", Risk.low, "tokyu|菊名"),
            Station("TY17", "妙蓮寺", "みょうれんじ", Risk.high, "tokyu|妙蓮寺"),
            Station("TY18", "白楽", "はくらく", Risk.high, "tokyu|白楽"),
            Station("TY19", "東白楽", "ひがしはくらく", Risk.high, "tokyu|東白楽"),
            Station("TY20", "反町", "たんまち", Risk.high, "tokyu|反町"),
            Station("TY21", "横浜", "よこはま", Risk.low, "hub:yokohama"),
        ),
        peakHeadwayMinutes = 3.0, offpeakHeadwayMinutes = 5.0,
        rollingStock = listOf(Stock(series = "5050系", cars = listOf(8, 10), maxKmh = 110))
    )
    val lines = listOf(yamanote, keihinTohoku, chuoRapid, tokaido, ginza, marunouchi, asakusa, keikyuMain, keikyuAirport, yokosuka, toyoko)
    val expectedLines = 11
    val expectedRows = 238
    val expectedVoiceKeys = 187
    val interchanges = listOf(
        Interchange(id = "tokyo", jaName = "東京", members = listOf("JY01", "JK26", "JC01", "JT01", "M17", "JO19")),
        Interchange(id = "shinagawa", jaName = "品川", members = listOf("JY25", "JK20", "JT03", "KK01", "JO17")),
        Interchange(id = "shimbashi", jaName = "新橋", members = listOf("JY29", "JK24", "JT02", "G08", "A10", "JO18")),
        Interchange(id = "shibuya", jaName = "渋谷", members = listOf("JY20", "G01", "TY01")),
        Interchange(id = "shinjuku", jaName = "新宿", members = listOf("JY17", "JC05", "M08")),
        Interchange(id = "ikebukuro", jaName = "池袋", members = listOf("JY13", "M25")),
        Interchange(id = "yokohama", jaName = "横浜", members = listOf("JK12", "JT05", "KK37", "JO13", "TY21")),
        Interchange(id = "yotsuya", jaName = "四ツ谷", members = listOf("JC04", "M12")),
        Interchange(id = "sengakuji", jaName = "泉岳寺", members = listOf("A07", "KK00")),
        Interchange(id = "oshiage", jaName = "押上", members = listOf("A20")),
        Interchange(id = "haneda", jaName = "羽田空港第1・第2ターミナル", members = listOf("KK17")),
    )
    val through = listOf(
        ThroughRun(node = "KK00", peer = "A07", hub = "sengakuji"),
        ThroughRun(node = "A20", peer = "keisei:KS45", hub = "oshiage"),
        ThroughRun(node = "TY01", peer = "metro:F16", hub = "shibuya"),
        ThroughRun(node = "TY21", peer = "mm:MM01", hub = "yokohama"),
    )
    val plateau = listOf(
        PlateauStation(
            id = "tokyo", nameJa = "東京", nameZh = "東京", nameEn = "Tokyo", hub = "tokyo",
            landmarkOptions = listOf(LandmarkOption(railHeightM = 8.52, suppressesPlatforms = "elevated", keepsBelowM = null, condition = null)), checklistItems = 5
        ),
        PlateauStation(
            id = "shinagawa", nameJa = "品川", nameZh = "品川", nameEn = "Shinagawa", hub = "shinagawa",
            landmarkOptions = listOf(
                LandmarkOption(railHeightM = 7.0, suppressesPlatforms = "all", keepsBelowM = 1.7, condition = "東京圖把京急畫成高架"),
                LandmarkOption(railHeightM = 0.5, suppressesPlatforms = "all", keepsBelowM = null, condition = "東京圖只把京急畫在地面或不畫"),
            ),
            checklistItems = 5
        ),
        PlateauStation(
            id = "shin-yokohama", nameJa = "新横浜", nameZh = "新橫濱", nameEn = "Shin-Yokohama", hub = null,
            landmarkOptions = listOf(LandmarkOption(railHeightM = 8.5, suppressesPlatforms = "elevated", keepsBelowM = 1.2, condition = null)), checklistItems = 3
        ),
    )
    val pending = listOf(
        Pending(scope = "stations", field = "lat/lon", resolveWhen = "開東京地圖包時用 OSM 軌道中心線逐站量"),
        Pending(scope = "stations", field = "lat/lon（精確）", resolveWhen = "開東京地圖包時改成各線月台中心"),
        Pending(scope = "stations", field = "en", resolveWhen = "錄英文前以各營運者站一覽補英文站名"),
        Pending(scope = "stations", field = "zh", resolveWhen = "開東京地圖包時以地圖包的中文站名補，RealTrackLevel.declared 與賣線的站名用它"),
        Pending(scope = "plateau:tokyo", field = "map", resolveWhen = "東京地圖包建立的 PR"),
        Pending(scope = "plateau:tokyo", field = "groundElevationM", resolveWhen = "接回時由地圖包的地形量（preflight ground-test）"),
        Pending(scope = "plateau:tokyo", field = "trackBearings[中央線上層].modelDeg", resolveWhen = "接回時在模型裡量"),
        Pending(scope = "plateau:tokyo", field = "plateau.provider", resolveWhen = "接回時開資料集頁核對"),
        Pending(scope = "plateau:shinagawa", field = "map", resolveWhen = "東京地圖包建立的 PR"),
        Pending(scope = "plateau:shinagawa", field = "groundElevationM", resolveWhen = "接回時由地圖包的地形量（preflight ground-test）"),
        Pending(scope = "plateau:shinagawa", field = "levels[JR 東日本].modelRailHeightM", resolveWhen = "接回時在模型裡量"),
        Pending(scope = "plateau:shinagawa", field = "trackBearings[JR 東日本（地面）]", resolveWhen = "接回時截圖核對月台，必要時請工作室轉格點"),
        Pending(scope = "plateau:shinagawa", field = "plateau.provider", resolveWhen = "接回時開資料集頁核對"),
        Pending(scope = "plateau:shinagawa", field = "stationLandmark", resolveWhen = "看東京圖怎麼畫京急（高架或地面）"),
        Pending(scope = "plateau:shin-yokohama", field = "map", resolveWhen = "東京地圖包建立的 PR"),
        Pending(scope = "plateau:shin-yokohama", field = "groundElevationM", resolveWhen = "接回時由地圖包的地形量（preflight ground-test）"),
        Pending(scope = "plateau:shin-yokohama", field = "line", resolveWhen = "東海道新幹線、JR 横浜線或相鉄・東急新横浜線排進範圍時"),
        Pending(scope = "plateau:shin-yokohama", field = "levels[JR 横浜線（1 面 2 線）].modelRailHeightM", resolveWhen = "接回時在模型裡量"),
        Pending(scope = "plateau:shin-yokohama", field = "trackBearings[JR 横浜線（地面）].modelDeg", resolveWhen = "接回時在模型裡量"),
        Pending(scope = "airport:HND", field = "KK16.lat/lon", resolveWhen = "開東京地圖包時用 OSM 軌道中心線量"),
        Pending(scope = "airport:HND", field = "KK17.lat/lon（精確）", resolveWhen = "開東京地圖包時改成月台中心"),
        Pending(scope = "airport:HND", field = "referencePoint/elevationM/runways", resolveWhen = "接機場模型前，以 AIP 原文與兩個以上公開來源取值"),
        Pending(scope = "airport:HND", field = "AirportCatalog", resolveWhen = "開東京地圖包、羽田成為可蓋的機場時"),
        Pending(scope = "game", field = "TrackGauge.ofRealLine", resolveWhen = "JR 東日本已登錄（決策 1855）；其他系統由開東京地圖包的 PR 補（1,067 或 1,435，依本表）"),
        Pending(scope = "game", field = "TrackGauge.ofRealLine[metro]", resolveWhen = "登錄時照 kintetsu、fksubway 的寫法看 parts[1]"),
        Pending(scope = "game", field = "electrification", resolveWhen = "開圖時讓銀座線、丸ノ内線的軌道和淺草線、京急不相連，或另加供電檢查"),
    )

    val rows get() = lines.flatMap { line -> line.allStations.map { line to it } }
    data class VoiceKey(
        val key: String, val reading: String, val risk: Risk, val writtenTextJa: String,
        val rows: List<String>, val hubs: List<String>,
    ) {
        companion object {
            fun collect(lines: List<Line>, interchanges: List<Interchange>): List<VoiceKey> {
                val hubs = interchanges.flatMap { hub -> hub.members.map { it to hub.id } }.toMap()
                return lines.flatMap { line -> line.allStations.map { line to it } }
                    .groupBy { it.second.voiceKey }.map { (key, group) ->
                        val s = group.first().second
                        VoiceKey(key, s.hiraganaReading, s.ttsRisk, s.writtenTextJa,
                            group.map { (l, station) -> l.row(station) }, group.mapNotNull { hubs[it.second.code] }.distinct())
                    }
            }
            val wave12 get() = collect(lines, interchanges)
            fun isReading(text: String) = text.isNotEmpty() && text.all {
                it.code in 0x3041..0x3096 || it.code == 0x30fc || it.code == 0x30fb
            }
            fun writtenKana(name: String): List<String> = buildList {
                val run = StringBuilder()
                fun flush() {
                    if (run.isNotEmpty()) add(run.toString())
                    run.clear()
                }
                for (c in name) when {
                    c.code in 0x30a1..0x30f5 && c.code != 0x30b1 -> run.append(c - 0x60)
                    c.code in 0x3041..0x3096 || c.code == 0x30fc || c.code in 0x30f7..0x30fa -> run.append(c)
                    else -> flush()
                }
                flush()
            }
        }
    }

    data class Problem(val kind: String, val detail: String)
    val kansaiReadings by lazy {
        listOf(KansaiWave3APronunciationOverrides.japanese, KansaiWave3BPronunciationOverrides.japanese,
            KansaiWave3JRPronunciationOverrides.japanese).flatMap { it.entries }
            .groupBy({ it.key }, { it.value }).mapValues { it.value.toSet() }
    }

    // Resolved default of the Swift checker (CabAnnouncerPronunciation).
    private val defaultJapanese by lazy {
        mapOf(
            "Amagasaki-Centerpool-Mae" to "あまがさきせんたーぷーるまえ",
            "Ayameike" to "あやめいけ",
            "Chibune" to "ちぶね",
            "Chidoribashi" to "千鳥橋",
            "Chushojima" to "ちゅうしょじま",
            "Daimotsu" to "だいもつ",
            "Dekijima" to "できじま",
            "Demachiyanagi" to "でまちやなぎ",
            "Dempo" to "でんぽう",
            "Deyashiki" to "でやしき",
            "Doi" to "土居",
            "Dome-mae" to "どーむまえ",
            "Fujinomori" to "ふじのもり",
            "Fukae" to "深江",
            "Fuku" to "ふく",
            "Furukawabashi" to "古川橋",
            "Fuse" to "ふせ",
            "Fushimi-Inari" to "伏見稲荷",
            "Fushimi-momoyama" to "伏見桃山",
            "Gakuenmae" to "学園前",
            "Gion-shijo" to "ぎおんしじょう",
            "Goten-yama" to "ごてんやま",
            "Hagoromo" to "羽衣",
            "Hagurazaki" to "はぐらざき",
            "Hakotsukuri" to "はこつくり",
            "Hamaderakoen" to "はまでらこうえん",
            "Haruki" to "春木",
            "Hashimoto" to "橋本",
            "Higashi-Hanazono" to "東花園",
            "Higashi-Ikoma" to "東生駒",
            "Himejima" to "ひめじま",
            "Hirakata-koen" to "ひらかたこうえん",
            "Hirakatashi" to "ひらかたし",
            "Hiraoka" to "ひらおか",
            "Hyotan-yama" to "ひょうたんやま",
            "Iharanosato" to "いはらのさと",
            "Ikoma" to "生駒",
            "Imazato" to "いまざと",
            "Imazu" to "いまづ",
            "Ishikiri" to "いしきり",
            "Ishiyagawa" to "いしやがわ",
            "Ishizugawa" to "いしづがわ",
            "Iwashimizu-Hachimangu" to "いわしみずはちまんぐう",
            "Iwaya" to "岩屋",
            "Izumi-Omiya" to "和泉大宮",
            "Izumiotsu" to "泉大津",
            "Izumisano" to "泉佐野",
            "Jingu-marutamachi" to "神宮丸太町",
            "Kadomashi" to "かどまし",
            "Kaizuka" to "貝塚",
            "Kasuganomichi" to "かすがのみち",
            "Kawachi-Eiwa" to "かわちえいわ",
            "Kawachi-Hanazono" to "かわちはなぞの",
            "Kawachi-Kosaka" to "かわちこさか",
            "Kayashima" to "かやしま",
            "Kemijärvi" to "ケミヤルヴィ",
            "Kinokawa" to "紀ノ川",
            "Kintetsu-Nara" to "近鉄奈良",
            "Kintetsu-Nippombashi" to "きんてつにっぽんばし",
            "Kishinosato-Tamade" to "きしのさとたまで",
            "Kishiwada" to "岸和田",
            "Kita-Sukematsu" to "北助松",
            "Kitahama" to "北浜",
            "Kiyomizu-gojo" to "きよみずごじょう",
            "Kobe-Sannomiya" to "神戸三宮",
            "Kohama" to "こはま",
            "Korien" to "こうりえん",
            "Koroen" to "こうろえん",
            "Koshien" to "こうしえん",
            "Kozenji" to "光善寺",
            "Kuise" to "くいせ",
            "Kujo" to "くじょう",
            "Kusugawa" to "くすがわ",
            "Kuzuha" to "くずは",
            "Kyoshi" to "きょうし",
            "Makino" to "まきの",
            "Matsunohama" to "まつのはま",
            "Mikage" to "みかげ",
            "Minato" to "みなと",
            "Misakikoen" to "みさきこうえん",
            "Misi" to "ミシ",
            "Moriguchishi" to "守口市",
            "Morishoji" to "もりしょうじ",
            "Mukogawa" to "むこがわ",
            "Muurola" to "ムーロラ",
            "Nakanoshima" to "中之島",
            "Naniwabashi" to "なにわ橋",
            "Naruo-Mukogawajoshidai-Mae" to "なるお・むこがわじょしだいまえ",
            "Neyagawashi" to "ねやがわし",
            "Nishikinohama" to "にしきのはま",
            "Nishinada" to "西灘",
            "Nishisanso" to "にしさんそう",
            "Noe" to "のえ",
            "Nukata" to "ぬかた",
            "Oebashi" to "おおえばし",
            "Ogi" to "おおぎ",
            "Oishi" to "大石",
            "Okadaura" to "岡田浦",
            "Osaka-Namba" to "大阪難波",
            "Osaka-Uehommachi" to "おおさかうえほんまち",
            "Owada" to "おおわだ",
            "Ozaki" to "おざき",
            "Rovaniemi" to "ロヴァニエミ",
            "Ryukokudai-mae-Fukakusa" to "龍谷大前深草",
            "Sakai" to "堺",
            "Sakuragawa" to "桜川",
            "Sanjo" to "三条",
            "Sekime" to "せきめ",
            "Sembayashi" to "せんばやし",
            "Shichido" to "しちどう",
            "Shichijo" to "しちじょう",
            "Shin-Omiya" to "しんおおみや",
            "Shinzaike" to "しんざいけ",
            "Suminoe" to "すみのえ",
            "Sumiyoshitaisha" to "住吉大社",
            "Sumizome" to "すみぞめ",
            "Suwanomori" to "すわのもり",
            "Tadaoka" to "ただおか",
            "Takaishi" to "高石",
            "Takii" to "たきい",
            "Takojizo" to "たこじぞう",
            "Tambabashi" to "丹波橋",
            "Tannowa" to "たんのわ",
            "Tarui" to "樽井",
            "Temmabashi" to "てんまばし",
            "Tengachaya" to "てんがちゃや",
            "Tobakaido" to "とばかいどう",
            "Tofukuji" to "東福寺",
            "Tomio" to "とみお",
            "Tottorinosho" to "とっとりのしょう",
            "Tsuruhara" to "つるはら",
            "Uchide" to "うちで",
            "Uozaki" to "うおざき",
            "Wakae-Iwata" to "若江岩田",
            "Wakayamadaigakumae" to "和歌山大学前",
            "Wakayamashi" to "和歌山市",
            "Watanabebashi" to "わたなべばし",
            "Yaenosato" to "やえのさと",
            "Yamato-Saidaiji" to "やまとさいだいじ",
            "Yodo" to "淀",
            "Yodogawa" to "淀川",
            "Yoshiminosato" to "よしみのさと",
            "いづろ通" to "いづろどおり",
            "みさき公園" to "みさきこうえん",
            "ドーム前" to "どーむまえ",
            "七条" to "しちじょう",
            "七條" to "しちじょう",
            "七道" to "しちどう",
            "三條" to "三条",
            "上塩屋" to "かみしおや",
            "上熊本" to "かみくまもと",
            "上鹽屋" to "かみしおや",
            "下曽根" to "しもそね",
            "下曾根" to "しもそね",
            "中書島" to "ちゅうしょじま",
            "中洲通" to "なかすどおり",
            "中郡" to "なかごおり",
            "久壽川" to "くすがわ",
            "久寿川" to "くすがわ",
            "九条" to "くじょう",
            "九條" to "くじょう",
            "亀川" to "かめがわ",
            "二中通" to "にちゅうどおり",
            "二本木口" to "にほんぎぐち",
            "二色浜" to "にしきのはま",
            "二色濱" to "にしきのはま",
            "二軒茶屋" to "にけんじゃや",
            "井原里" to "いはらのさと",
            "今津" to "いまづ",
            "今里" to "いまざと",
            "伏見稻荷" to "伏見稲荷",
            "伝法" to "でんぽう",
            "住ノ江" to "すみのえ",
            "住之江" to "すみのえ",
            "佐伯" to "さいき",
            "佐志生" to "さしう",
            "傳法" to "でんぽう",
            "八戶之里" to "やえのさと",
            "八戸ノ里" to "やえのさと",
            "凱米耶爾維" to "ケミヤルヴィ",
            "出來島" to "できじま",
            "出屋敷" to "でやしき",
            "出来島" to "できじま",
            "出水" to "いずみ",
            "出町柳" to "でまちやなぎ",
            "加治屋町" to "かじやちょう",
            "北濱" to "北浜",
            "千代県庁口" to "ちよけんちょうぐち",
            "千代縣廳口" to "ちよけんちょうぐち",
            "千林" to "せんばやし",
            "千歲町" to "ちとせまち",
            "千船" to "ちぶね",
            "南鹿兒島站前" to "南鹿児島駅前",
            "厚狭" to "あさ",
            "厚狹" to "あさ",
            "吉見ノ里" to "よしみのさと",
            "吉見之里" to "よしみのさと",
            "吳服町" to "ごふくまち",
            "呉服町" to "ごふくまち",
            "和歌山大學前" to "和歌山大学前",
            "唐人町" to "とうじんまち",
            "国府" to "こくぶ",
            "國府" to "こくぶ",
            "土々呂" to "ととろ",
            "土土呂" to "ととろ",
            "墨染" to "すみぞめ",
            "大和田" to "おおわだ",
            "大和西大寺" to "やまとさいだいじ",
            "大在" to "おおざい",
            "大江橋" to "おおえばし",
            "大波止" to "おおはと",
            "大浦海岸通" to "おおうら かいがんどおり",
            "大物" to "だいもつ",
            "大阪上本町" to "おおさかうえほんまち",
            "天下茶屋" to "てんがちゃや",
            "天文館通" to "てんもんかんどおり",
            "天満橋" to "てんまばし",
            "天滿橋" to "てんまばし",
            "姪浜" to "めいのはま",
            "姪濱" to "めいのはま",
            "姫島" to "ひめじま",
            "姬島" to "ひめじま",
            "孝子" to "きょうし",
            "學園前" to "学園前",
            "宮地" to "みやじ",
            "宮崎機場" to "宮崎空港",
            "富雄" to "とみお",
            "寝屋川市" to "ねやがわし",
            "寢屋川市" to "ねやがわし",
            "小倉" to "こくら",
            "尼崎センタープール前" to "あまがさきせんたーぷーるまえ",
            "尼崎泳池前" to "あまがさきせんたーぷーるまえ",
            "尾崎" to "おざき",
            "岩屋橋" to "いわやばし",
            "岬公園" to "みさきこうえん",
            "岸里玉出" to "きしのさとたまで",
            "川內" to "せんだい",
            "巨蛋前" to "どーむまえ",
            "市棚" to "いちたな",
            "市立體育館前" to "市立体育館前",
            "布施" to "ふせ",
            "幸崎" to "こうざき",
            "御影" to "みかげ",
            "御殿山" to "ごてんやま",
            "徳山" to "とくやま",
            "德山" to "とくやま",
            "忠岡" to "ただおか",
            "思案橋" to "しあんばし",
            "慶德校前" to "慶徳校前",
            "打出" to "うちで",
            "新在家" to "しんざいけ",
            "新大宮" to "しんおおみや",
            "新大工町" to "しんだいくまち",
            "新水俁" to "新水俣",
            "新水前寺站前" to "新水前寺駅前",
            "日向住吉" to "ひゅうがすみよし",
            "日向市" to "ひゅうが市",
            "春日野道" to "かすがのみち",
            "昭和町通" to "しょうわまちどおり",
            "朝日通" to "あさひどおり",
            "朽網" to "くさみ",
            "杉塘" to "すぎども",
            "杭瀨" to "くいせ",
            "杭瀬" to "くいせ",
            "東比恵" to "ひがしひえ",
            "東比惠" to "ひがしひえ",
            "東都農" to "ひがしつの",
            "杵築" to "きつき",
            "松ノ浜" to "まつのはま",
            "松之濱" to "まつのはま",
            "枚岡" to "ひらおか",
            "枚方公園" to "ひらかたこうえん",
            "枚方市" to "ひらかたし",
            "柳ケ浦" to "やなぎがうら",
            "柳ヶ浦" to "やなぎがうら",
            "柳之浦" to "やなぎがうら",
            "桜島桟橋通" to "さくらじま さんばしどおり",
            "梅林" to "うめばやし",
            "森小路" to "もりしょうじ",
            "樟葉" to "くずは",
            "櫻坂" to "さくらざか",
            "櫻島棧橋通" to "さくらじま さんばしどおり",
            "櫻川" to "桜川",
            "武之橋" to "たけのはし",
            "武庫川" to "むこがわ",
            "段山町" to "だにやままち",
            "河內小阪" to "かわちこさか",
            "河內永和" to "かわちえいわ",
            "河內花園" to "かわちはなぞの",
            "河内小阪" to "かわちこさか",
            "河内永和" to "かわちえいわ",
            "河内花園" to "かわちはなぞの",
            "洗馬橋" to "せんばばし",
            "浅海井" to "あざむい",
            "浜寺公園" to "はまでらこうえん",
            "浜町アーケード" to "はまのまち アーケード",
            "浦上站前" to "浦上駅前",
            "浪花橋" to "なにわ橋",
            "涙橋" to "なみだばし",
            "淚橋" to "なみだばし",
            "淡輪" to "たんのわ",
            "淺海井" to "あざむい",
            "清水五条" to "きよみずごじょう",
            "清水五條" to "きよみずごじょう",
            "渡辺橋" to "わたなべばし",
            "渡邊橋" to "わたなべばし",
            "渡邊通" to "わたなべどおり",
            "湊" to "みなと",
            "滝井" to "たきい",
            "濱寺公園" to "はまでらこうえん",
            "濱町商店街" to "はまのまち アーケード",
            "瀧井" to "たきい",
            "瀨田" to "瀬田",
            "熊崎" to "くまさき",
            "熊本站前" to "熊本駅前",
            "牧野" to "まきの",
            "瓢箪山" to "ひょうたんやま",
            "瓢簞山" to "ひょうたんやま",
            "田崎橋" to "たさきばし",
            "甲子園" to "こうしえん",
            "石切" to "いしきり",
            "石屋川" to "いしやがわ",
            "石津川" to "いしづがわ",
            "石清水八幡宮" to "いわしみずはちまんぐう",
            "祇園四条" to "ぎおんしじょう",
            "祇園四條" to "ぎおんしじょう",
            "祇園橋" to "ぎおんばし",
            "神戶三宮" to "神戸三宮",
            "神水交差点" to "くわみずこうさてん",
            "神水交差點" to "くわみずこうさてん",
            "神田(交通局前)" to "しんでん、こうつうきょくまえ",
            "神田（交通局前）" to "しんでん、こうつうきょくまえ",
            "福" to "ふく",
            "福大前" to "ふくだいまえ",
            "福岡機場" to "福岡空港",
            "穆羅拉" to "ムーロラ",
            "立野折返線" to "たての てんこうせん",
            "筑後船小屋" to "ちくごふなごや",
            "箱作" to "はこつくり",
            "米西" to "ミシ",
            "粉浜" to "こはま",
            "粉濱" to "こはま",
            "紀之川" to "紀ノ川",
            "縣立體育館前" to "県立体育館前",
            "羅瓦涅米" to "ロヴァニエミ",
            "羽倉崎" to "はぐらざき",
            "肥後大津" to "ひごおおづ",
            "菖蒲池" to "あやめいけ",
            "萱島" to "かやしま",
            "薬院大通" to "やくいん おおどおり",
            "藤森" to "ふじのもり",
            "藥院" to "やくいん",
            "藥院大通" to "やくいん おおどおり",
            "蛸地蔵" to "たこじぞう",
            "蛸地藏" to "たこじぞう",
            "西三荘" to "にしさんそう",
            "西三莊" to "にしさんそう",
            "西浜町" to "にしはまのまち",
            "西濱町" to "にしはまのまち",
            "西辛島町" to "にしからしまちょう",
            "観光通" to "かんこうどおり",
            "觀光通" to "かんこうどおり",
            "諏訪ノ森" to "すわのもり",
            "諏訪之森" to "すわのもり",
            "諫早" to "いさはや",
            "豐後竹田" to "ぶんごたけだ",
            "豐後荻" to "ぶんごおぎ",
            "賀茂" to "かも",
            "赤迫" to "あかさこ",
            "辛島町" to "からしまちょう",
            "近鉄日本橋" to "きんてつにっぽんばし",
            "近鐵奈良" to "近鉄奈良",
            "近鐵日本橋" to "きんてつにっぽんばし",
            "都通" to "みやこどおり",
            "醫療中心" to "メディカルセンター",
            "野江" to "のえ",
            "野芥" to "のけ",
            "長崎站前" to "長崎駅前",
            "門真市" to "かどまし",
            "関目" to "せきめ",
            "關目" to "せきめ",
            "青木" to "おおぎ",
            "額田" to "ぬかた",
            "香櫨園" to "こうろえん",
            "香里園" to "こうりえん",
            "騎射場" to "きしゃば",
            "體育場城市北" to "スタジアムシティ ノース",
            "體育場城市南" to "スタジアムシティ サウス",
            "高見橋" to "たかみばし",
            "高見馬場" to "たかみばば",
            "魚崎" to "うおざき",
            "鳥取ノ荘" to "とっとりのしょう",
            "鳥取之莊" to "とっとりのしょう",
            "鳥羽街道" to "とばかいどう",
            "鳴尾・武庫川女子大前" to "なるお・むこがわじょしだいまえ",
            "鶴原" to "つるはら",
            "鹿兒島中央" to "鹿児島中央",
            "鹿兒島中央站前" to "鹿児島中央駅前",
            "鹿兒島站前" to "鹿児島駅前",
            "龜川" to "かめがわ",
        )
    }

    // Resolved default of the Swift checker (CabAnnouncerPronunciation).
    private val defaultChinese by lazy {
        mapOf(
            "いづろ通" to "伊豆路通",
            "七隈" to "七威",
            "先嗇宮" to "先瑟宮",
            "台北101/世貿" to "台北一零一 世貿",
            "唭哩岸" to "七里岸",
            "坑口站" to "坑口 站",
            "大埔墟" to "大埔虛",
            "太麻里" to "太麻李",
            "姪濱" to "直濱",
            "宋皇臺" to "宋皇台",
            "屏遮那" to "平遮那",
            "崁頂" to "看頂",
            "新水俁" to "新水禹",
            "朗屏" to "朗平",
            "杏花邨" to "杏花村",
            "東涌" to "東沖",
            "杵築" to "杵竹",
            "林口站" to "林口 站",
            "櫛田神社前" to "節田神社前",
            "深水埗" to "深水步",
            "港墘" to "港前",
            "猴硐" to "侯洞",
            "玉里" to "玉李",
            "白沙屯" to "白砂屯",
            "石硤尾" to "石狹尾",
            "笹貫" to "替貫",
            "紅磡" to "洪看",
            "花畑町" to "花田町",
            "茘景" to "荔景",
            "茘枝角" to "荔枝角",
            "行天宮" to "邢天宮",
            "調景嶺" to "條景嶺",
            "諫早" to "見早",
            "高鐵桃園站" to "高鐵桃園 站",
            "鰂魚涌" to "則魚沖",
            "黃埔" to "黃浦",
            "龍華國小" to "龍滑國小",
        )
    }

    data class WiringChecker(
        val lines: List<Line> = TokyoWave12WiringSpecEngine.lines,
        val interchanges: List<Interchange> = TokyoWave12WiringSpecEngine.interchanges,
        val through: List<ThroughRun> = TokyoWave12WiringSpecEngine.through,
        val traction: Map<String, TractionClass> = Traction.lines,
        val stockTraction: Map<String, TractionClass> = emptyMap(),
        val plateau: List<PlateauStation> = TokyoWave12WiringSpecEngine.plateau,
        val pending: List<Pending> = TokyoWave12WiringSpecEngine.pending,
        val announcerJapanese: Map<String, String> = defaultJapanese,
        val announcerChinese: Map<String, String> = defaultChinese,
        val otherReadings: Map<String, Set<String>> = kansaiReadings,
        val registeredGauge: (String) -> TrackGauge? = { TrackGauge.ofRealLine(it) },
    ) {
        val rows get() = lines.flatMap { line -> line.allStations.map { line to it } }
        val voiceKeys get() = VoiceKey.collect(lines, interchanges)

        fun problems(): List<Problem> {
            val found = linkedSetOf<Problem>()
            fun report(kind: String, detail: String) { found.add(Problem(kind, detail)) }
            val rows = rows
            val keys = voiceKeys
            val codes = mutableSetOf<String>()
            for ((line, s) in rows) {
                val ref = line.row(s)
                if (!codes.add(s.code)) report("duplicateCode", ref)
                if (listOfNotNull(s.code, s.jaName, s.hiraganaReading, s.canonicalStationKey, s.zhKey, s.enName)
                        .any { it.isBlank() }) report("emptyField", ref)
                if (!VoiceKey.isReading(s.hiraganaReading)) report("notHiragana", ref)
                if (VoiceKey.writtenKana(s.jaName).any { it !in s.hiraganaReading }) report("kanaNotRead", ref)
            }
            fun count(name: String, actual: Int, expected: Int) {
                if (actual != expected) report("countMismatch", "$name $actual")
            }
            count("lines", lines.size, expectedLines)
            count("rows", rows.size, expectedRows)
            count("voice keys", keys.size, expectedVoiceKeys)
            for (risk in Risk.entries) count(risk.name, keys.count { it.risk == risk }, expectedRisk.getValue(risk))
            val shared = keys.filter { it.rows.size > 1 }
            count("shared keys", shared.size, expectedSharedKeys)
            count("merged rows", shared.sumOf { it.rows.size - 1 }, expectedMergedRows)

            val hubs = interchanges.flatMap { h -> h.members.map { it to h } }.toMap()
            val names = mutableMapOf<String, String>()
            for ((line, s) in rows) {
                val natural = hubs[s.code]?.canonicalStationKey ?: "${line.system}|${s.jaName}"
                if (s.canonicalStationKey != natural) report("bodyBroken", line.row(s))
                val earlier = names.put(s.canonicalStationKey, s.jaName)
                if (earlier != null && earlier != s.jaName) report("bodyBroken", s.canonicalStationKey)
            }
            val byKey = keys.associateBy { it.key }
            for ((line, s) in rows) {
                val key = byKey[s.voiceKey]
                if (key?.reading != s.hiraganaReading || key.risk != s.ttsRisk) report("voiceSplit", line.row(s))
            }
            val keyOf = rows.associate { it.second.code to it.second.voiceKey }
            val allowed = mutableSetOf<String>()
            for (line in lines) {
                val end = line.branch.lastOrNull()?.code ?: continue
                val joins = line.branchJoins
                if (joins == null) {
                    report("branchBroken", line.id)
                    continue
                }
                if (line.stations.none { it.code == joins } || keyOf[end] != keyOf[joins]) report("branchBroken", "$end>$joins")
                allowed.addAll(listOf(end, joins))
            }
            for (code in keyOf.keys.sorted()) {
                val twin = code.map { if (it.isUpperCase()) it.lowercaseChar() else it.uppercaseChar() }.joinToString("")
                if (twin != code && keyOf[twin] == keyOf[code] && code !in allowed)
                    report("caseTwinMerged", listOf(code, twin).sorted().joinToString("/"))
            }
            for (group in keys.groupBy { it.reading }.values) if (group.size > 1)
                for (key in group) if (key.risk != Risk.high) report("homophoneNotHigh", key.key)
            for (key in keys) {
                if (otherReadings[key.key].orEmpty().any { it != key.reading } && key.risk != Risk.high)
                    report("otherMapNotHigh", key.key)
                val spoken = announcerJapanese[key.key]
                if (spoken != null && spoken != key.reading && spoken != key.key) report("announcerConflict", key.key)
                if (key.key in announcerChinese) report("announcerChineseKey", key.key)
            }
            val byCode = rows.asReversed().associateBy { it.second.code }
            for (hub in interchanges) {
                val used = mutableSetOf<String>()
                for (member in hub.members) {
                    val entry = byCode[member]
                    if (entry == null || entry.second.jaName != hub.jaName || !used.add(entry.first.id))
                        report("hubBroken", "${hub.id}|$member")
                }
                if (hub.members.isEmpty()) report("hubBroken", hub.id)
            }
            for (key in keys) if (key.hubs.size > 1) report("hubBroken", key.key)
            fun fleet(line: Line, other: TractionClass, prefix: String) {
                for (stock in line.rollingStock) {
                    val id = "${line.id}|${stock.series}"
                    val train = stockTraction[id] ?: traction[line.id] ?: continue
                    if (!train.isCompatible(other)) report("fleetIncompatible", prefix + id)
                }
            }
            for (line in lines) {
                val own = traction[line.id]
                if (own == null) report("tractionMissing", line.id) else fleet(line, own, "")
            }
            for (id in Traction.throughPartners) if (id !in traction) report("tractionMissing", id)
            val seen = mutableSetOf<String>()
            for ((node, peer, hubId) in through) {
                val name = "$node>$peer"
                if (!seen.add(node) || !seen.add(peer)) report("throughBroken", name)
                val own = ThroughRun.line(node, lines)
                val other = ThroughRun.line(peer, lines)
                val line = lines.firstOrNull { it.id == own }
                val hub = interchanges.firstOrNull { it.id == hubId }
                if (own == null || other == null || line == null || hub == null) {
                    report("throughBroken", name)
                    continue
                }
                if ((line.stations.firstOrNull()?.code != node && line.stations.lastOrNull()?.code != node) ||
                    node !in hub.members || (':' !in peer && peer !in hub.members) || own == other) report("throughBroken", name)
                val a = traction[own]
                val b = traction[other]
                if (a == null || b == null) {
                    report("tractionMissing", if (a == null) own else other)
                    continue
                }
                if (!a.isCompatible(b) || !b.isCompatible(a)) report("throughIncompatible", name)
                fleet(line, b, "$name ")
                lines.firstOrNull { it.id == other }?.let { fleet(it, a, "$name ") }
            }
            for ((id, cls) in traction.toSortedMap()) {
                val gauge = registeredGauge(id) ?: continue
                if (gauge != TrackGauge(cls.gauge)) report("gaugeRegistration", id)
            }
            val fields = pending.map { "${it.scope}|${it.field}" }
            val ids = mutableSetOf<String>()
            for (station in plateau) {
                val id = "plateau:${station.id}"
                if (!ids.add(id)) report("pendingBroken", id)
                val options = station.landmarkOptions
                if (options.isEmpty() || options.size > 1 &&
                    (options.any { it.condition.isNullOrEmpty() } || "$id|stationLandmark" !in fields))
                    report("pendingBroken", "$id|stationLandmark")
                if (station.hub != null) {
                    if (interchanges.firstOrNull { it.id == station.hub }?.jaName != station.nameJa) report("hubBroken", id)
                } else if ("$id|line" !in fields) report("pendingBroken", "$id|line")
            }
            val unique = mutableSetOf<String>()
            for (field in fields) if (!unique.add(field)) report("pendingBroken", field)
            if (rows.any { it.second.zhKey == null } && "stations|zh" !in fields) report("pendingBroken", "stations|zh")
            if (rows.any { it.second.enName == null } && "stations|en" !in fields) report("pendingBroken", "stations|en")
            return found.toList()
        }
    }
}
