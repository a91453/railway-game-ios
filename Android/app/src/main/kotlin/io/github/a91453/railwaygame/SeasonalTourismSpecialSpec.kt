package io.github.a91453.railwaygame

import java.text.Normalizer

/*
 * Decision 2096: iOS decision 1591's seasonal sightseeing specials and event
 * extras of Taiwan and Japan (decision 2584: and of Hong Kong and Rovaniemi;
 * `SeasonalTourismSpecialSpec.swift`), ported one to one. Every number is a
 * whole number: the peak demand is in basis points (10,000 = 1×). Pure Kotlin: no Android, no GameCore call, nothing kept.
 * Shown in the goals panel (decision 2584, [SeasonalTourismBoard]).
 */

/** Text in the game's three languages (iOS `GarageTrainStories.Trilingual`). */
data class SeasonalTourismText(val english: String, val chinese: String, val japanese: String) {
    fun text(language: AdvisorLanguage): String = language.pick(english, chinese, japanese)
}

/**
 * How stations' names are matched (iOS `RealRailways.stationKey(_:)`): the
 * site's transfer name (`RealStationTransfers.transferStationName(_:)`)
 * compared as the site compares names (`RealRailways.normalized(_:)`).
 */
object SeasonalTourismStationKey {
    private val prefixes = listOf("高鐵", "台鐵")
    private val suffixes = listOf("火車站", "車站", "站")

    /** NFKC, 臺 as 台, without a leading 高鐵 or 台鐵 or a trailing 火車站, 車站 or 站, trimmed. */
    fun transferStationName(name: String): String {
        var key = Normalizer.normalize(name, Normalizer.Form.NFKC).replace("臺", "台")
        for (prefix in prefixes) {
            if (key.startsWith(prefix)) {
                key = key.removePrefix(prefix)
                break
            }
        }
        // Each replace runs once, in turn, as the site's chain does.
        for (suffix in suffixes) {
            if (key.endsWith(suffix)) key = key.removeSuffix(suffix)
        }
        return key.trim()
    }

    /** 臺 read as 台, without spaces, in lower case. */
    fun normalized(name: String): String =
        name.replace("臺", "台").filter { !it.isWhitespace() }.lowercase()

    /** What makes two names one station's, in any language and spelling. */
    fun stationKey(name: String): String = normalized(transferStationName(name))
}

/**
 * One station of a special (iOS `ExplorationStop`): its names in three
 * languages and the keys any of its spellings match.
 */
data class SeasonalTourismStop(
    val nameZH: String,
    val nameEN: String,
    val nameJA: String,
    val extraAliases: List<String> = emptyList(),
) {
    /** The key of its Chinese name. */
    val key: String = SeasonalTourismStationKey.stationKey(nameZH)

    /** The keys of every spelling, each once, in order. */
    val aliases: List<String> = buildList {
        for (raw in listOf(nameZH, nameEN, nameJA) + extraAliases) {
            val normalized = SeasonalTourismStationKey.stationKey(raw)
            if (normalized.isNotEmpty() && normalized !in this) add(normalized)
        }
    }

    fun name(language: AdvisorLanguage): String = language.pick(nameEN, nameZH, nameJA)

    /** Whether any key of `normalizedKeys` is one of this stop's. */
    fun matches(normalizedKeys: Set<String>): Boolean = aliases.any { it in normalizedKeys }
}

/** Which side of the board a seasonal special belongs to. */
enum class SeasonalTourismRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    JAPAN("japan"),
    HONG_KONG("hongKong"),
    ROVANIEMI("rovaniemi"),
    ;

    val id: String get() = rawValue

    /** Its name on the board. */
    val title: SeasonalTourismText
        get() = when (this) {
            TAIWAN -> SeasonalTourismText("Taiwan", "台灣", "台湾")
            JAPAN -> SeasonalTourismText("Japan", "日本", "日本")
            HONG_KONG -> SeasonalTourismText("Hong Kong", "香港", "香港")
            ROVANIEMI -> SeasonalTourismText("Rovaniemi", "羅瓦涅米", "ロヴァニエミ")
        }

    fun title(language: AdvisorLanguage): String = title.text(language)
}

/**
 * One seasonal sightseeing special or event extra: when it runs, how much
 * busier its stations get, which stations it needs, which train suits it,
 * and its name and story in three languages.
 */
data class SeasonalTourismSpecialSpec(
    val id: String,
    val region: SeasonalTourismRegion,
    /** The months it runs, 1 to 12. */
    val months: Set<Int>,
    /** Whether it runs only on weekends and holidays inside those months. */
    val weekendsOnly: Boolean = false,
    /** The stations' demand in season, in basis points (13,500 = 1.35×). */
    val peakDemandBasisPoints: Int,
    /** The extra runs a day the real operator adds at the peak; the most extra sets the board recommends. */
    val suggestedExtraRuns: Int,
    /** The sightseers a day the event draws to its stations at 1×, before the peak. */
    val baseDailyVisitors: Int,
    /** The seats one set of [trainKey] offers. */
    val seatsPerConsist: Int,
    /** The stations it calls at, in running order. */
    val stations: List<SeasonalTourismStop>,
    /** How many of [stations] the player must have opened for it to run. */
    val requiredStationCount: Int,
    /** The train it suits: an iOS `Map3DShowcase` key. */
    val trainKey: String,
    val title: SeasonalTourismText,
    val summary: SeasonalTourismText,
) {
    /** Whether it runs in `month` (1 to 12). */
    fun runs(inMonth: Int): Boolean = inMonth in months

    /** The months it runs, in order. */
    val sortedMonths: List<Int> get() = months.sorted()

    fun title(language: AdvisorLanguage): String = title.text(language)
    fun summary(language: AdvisorLanguage): String = summary.text(language)

    companion object {
        /** The basis points of 1× demand. */
        const val BASIS_POINT_SCALE: Int = 10_000

        /** The highest peak a contract may ask for (3×). */
        const val MAXIMUM_PEAK_BASIS_POINTS: Int = 30_000

        /** The contract `id`. */
        fun spec(id: String): SeasonalTourismSpecialSpec? = catalog.firstOrNull { it.id == id }

        private fun stop(zh: String, en: String, ja: String, vararg extra: String) =
            SeasonalTourismStop(nameZH = zh, nameEN = en, nameJA = ja, extraAliases = extra.toList())

        val taiwan: List<SeasonalTourismSpecialSpec> = listOf(
            SeasonalTourismSpecialSpec(
                id = "tw-pingxi-lantern-extras",
                region = SeasonalTourismRegion.TAIWAN,
                months = setOf(2),
                peakDemandBasisPoints = 18_000,
                suggestedExtraRuns = 8,
                baseDailyVisitors = 6_000,
                seatsPerConsist = 300,
                stations = listOf(
                    stop("瑞芳", "Ruifang", "瑞芳"),
                    stop("十分", "Shifen", "十分"),
                    stop("平溪", "Pingxi", "平渓"),
                    stop("菁桐", "Jingtong", "菁桐"),
                ),
                requiredStationCount = 4,
                trainKey = "dieselRailcar",
                title = SeasonalTourismText(
                    "Pingxi Sky Lantern Festival extras",
                    "平溪天燈節加班車",
                    "平渓天灯祭の臨時列車",
                ),
                summary = SeasonalTourismText(
                    "Lantern night fills the valley: extra railcars shuttle crowds from Ruifang up to Shifen, Pingxi and Jingtong.",
                    "天燈節湧入大批遊客，加開柴油客車從瑞芳往返十分、平溪與菁桐，把人潮送進山谷。",
                    "天灯祭の夜は谷が人でいっぱい。瑞芳から十分・平渓・菁桐へ気動車を増発して見物客を運ぶ。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "tw-shanlan-rice-waves",
                region = SeasonalTourismRegion.TAIWAN,
                months = setOf(5, 6, 10, 11),
                peakDemandBasisPoints = 14_000,
                suggestedExtraRuns = 2,
                baseDailyVisitors = 1_500,
                seatsPerConsist = 200,
                stations = listOf(
                    stop("花蓮", "Hualien", "花蓮"),
                    stop("光復", "Guangfu", "光復"),
                    stop("瑞穗", "Ruisui", "瑞穂"),
                    stop("玉里", "Yuli", "玉里"),
                    stop("池上", "Chishang", "池上"),
                ),
                requiredStationCount = 4,
                trainKey = "SHANLAN",
                title = SeasonalTourismText(
                    "Shan-Lan rice-wave sightseeing train",
                    "山嵐號稻浪景觀列車",
                    "山嵐号・稲穂の景観列車",
                ),
                summary = SeasonalTourismText(
                    "When the Rift Valley's rice turns green and gold, the Shan-Lan runs from Hualien down to Chishang's fields.",
                    "花東縱谷稻浪轉綠轉金的季節，山嵐號從花蓮一路開到池上田野。",
                    "花東縦谷の稲穂が緑から金色に変わる季節、山嵐号が花蓮から池上の田園へ走る。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "tw-midsummer-formosa-steam",
                region = SeasonalTourismRegion.TAIWAN,
                months = setOf(6, 7, 8),
                peakDemandBasisPoints = 13_500,
                suggestedExtraRuns = 2,
                baseDailyVisitors = 1_200,
                seatsPerConsist = 300,
                stations = listOf(
                    stop("玉里", "Yuli", "玉里"),
                    stop("池上", "Chishang", "池上"),
                    stop("關山", "Guanshan", "関山"),
                    stop("臺東", "Taitung", "台東"),
                ),
                requiredStationCount = 3,
                trainKey = "SUMMER",
                title = SeasonalTourismText(
                    "Midsummer Formosa steam special",
                    "仲夏寶島號花東蒸機專列",
                    "仲夏宝島号・花東SL特別列車",
                ),
                summary = SeasonalTourismText(
                    "Every summer the steam locomotive returns to the Rift Valley, running from Yuli to Taitung with its whistle across the fields.",
                    "每年夏天蒸汽機車重返花東縱谷，從玉里一路鳴笛開到臺東。",
                    "毎年夏、蒸気機関車が花東縦谷に戻り、汽笛を響かせて玉里から台東まで走る。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "tw-blue-train-south-link",
                region = SeasonalTourismRegion.TAIWAN,
                months = (1..12).toSet(),
                weekendsOnly = true,
                peakDemandBasisPoints = 12_500,
                suggestedExtraRuns = 1,
                baseDailyVisitors = 800,
                seatsPerConsist = 360,
                stations = listOf(
                    stop("枋寮", "Fangliao", "枋寮"),
                    stop("大武", "Dawu", "大武"),
                    stop("金崙", "Jinlun", "金崙"),
                    stop("太麻里", "Taimali", "太麻里"),
                    stop("臺東", "Taitung", "台東"),
                ),
                requiredStationCount = 5,
                trainKey = "BLUE",
                title = SeasonalTourismText(
                    "Blue Train South-Link seaside special",
                    "藍皮解憂號南迴海景專列",
                    "藍皮解憂号・南廻線の海景列車",
                ),
                summary = SeasonalTourismText(
                    "Open windows and ceiling fans along the Pacific: the old blue coaches run Fangliao to Taitung every weekend.",
                    "推開車窗、吊扇輕轉，復古藍皮客車每個週末沿太平洋從枋寮開往臺東。",
                    "窓を開けて扇風機が回る。懐かしい青い客車が毎週末、太平洋沿いに枋寮から台東へ走る。",
                ),
            ),
        )

        val japan: List<SeasonalTourismSpecialSpec> = listOf(
            SeasonalTourismSpecialSpec(
                id = "jp-nagoya-museky-holiday",
                region = SeasonalTourismRegion.JAPAN,
                months = setOf(1, 3, 4, 5, 7, 8, 12),
                peakDemandBasisPoints = 12_500,
                suggestedExtraRuns = 4,
                baseDailyVisitors = 5_000,
                seatsPerConsist = 200,
                stations = listOf(
                    stop("名鐵名古屋", "Meitetsu Nagoya", "名鉄名古屋"),
                    stop("神宮前", "Jingu-mae", "神宮前"),
                    stop("中部國際機場", "Central Japan International Airport", "中部国際空港", "中部國際空港"),
                ),
                requiredStationCount = 3,
                trainKey = "meitetsu2000",
                title = SeasonalTourismText(
                    "μSKY holiday extras with sightseeing passes",
                    "ミュースカイ觀光套票增班",
                    "ミュースカイ観光きっぷ増発",
                ),
                summary = SeasonalTourismText(
                    "New Year, spring, Golden Week and summer travellers fill the airport express: add μSKY runs from Meitetsu Nagoya to the airport.",
                    "新年、春假、黃金週與暑假旅客擠滿機場特急，加開名鐵名古屋往中部國際機場的ミュースカイ。",
                    "年末年始・春・GW・夏休みは空港特急が満員。名鉄名古屋から中部国際空港へミュースカイを増発しよう。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "jp-kyoto-arashiyama-seasonal",
                region = SeasonalTourismRegion.JAPAN,
                months = setOf(3, 4, 11),
                peakDemandBasisPoints = 16_000,
                suggestedExtraRuns = 6,
                baseDailyVisitors = 8_000,
                seatsPerConsist = 900,
                stations = listOf(
                    stop("大阪梅田", "Osaka-umeda", "大阪梅田"),
                    stop("京都河原町", "Kyoto-kawaramachi", "京都河原町"),
                    stop("桂", "Katsura", "桂"),
                    stop("嵐山", "Arashiyama", "嵐山"),
                ),
                requiredStationCount = 3,
                trainKey = "hankyu1300",
                title = SeasonalTourismText(
                    "Arashiyama cherry and autumn-leaf specials",
                    "京都嵐山賞櫻賞楓臨時直通車",
                    "嵐山 桜・紅葉シーズンの臨時直通列車",
                ),
                summary = SeasonalTourismText(
                    "Cherry blossom and autumn leaves bring crowds to Arashiyama: run through trains from Osaka-umeda and Kyoto-kawaramachi via Katsura.",
                    "賞櫻與賞楓季節嵐山人潮洶湧，從大阪梅田與京都河原町經桂加開直通列車。",
                    "桜と紅葉の季節は嵐山が大混雑。大阪梅田・京都河原町から桂経由で直通列車を走らせよう。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "jp-aso-boy-highlands",
                region = SeasonalTourismRegion.JAPAN,
                months = setOf(3, 4, 5, 7, 8, 10, 11),
                weekendsOnly = true,
                peakDemandBasisPoints = 13_000,
                suggestedExtraRuns = 2,
                baseDailyVisitors = 1_000,
                seatsPerConsist = 170,
                stations = listOf(
                    stop("熊本", "Kumamoto", "熊本"),
                    stop("肥後大津", "Higo-Ozu", "肥後大津"),
                    stop("阿蘇", "Aso", "阿蘇"),
                ),
                requiredStationCount = 3,
                trainKey = "kyushuAsoboy",
                title = SeasonalTourismText(
                    "ASO BOY! highland seasonal runs",
                    "阿蘇男孩高原季節加班",
                    "あそぼーい！高原シーズン増発",
                ),
                summary = SeasonalTourismText(
                    "Families head for the Aso caldera on spring, summer and autumn weekends: run the ASO BOY! from Kumamoto up to Aso.",
                    "春夏秋的週末親子遊客湧向阿蘇火山口，加開 ASO BOY! 從熊本開上阿蘇。",
                    "春・夏・秋の週末は家族連れが阿蘇へ。熊本から阿蘇へあそぼーい！を増発しよう。",
                ),
            ),
            SeasonalTourismSpecialSpec(
                id = "jp-yufuin-no-mori-onsen",
                region = SeasonalTourismRegion.JAPAN,
                months = setOf(4, 5, 7, 8, 10, 11),
                peakDemandBasisPoints = 14_500,
                suggestedExtraRuns = 2,
                baseDailyVisitors = 2_000,
                seatsPerConsist = 200,
                stations = listOf(
                    stop("博多", "Hakata", "博多"),
                    stop("久留米", "Kurume", "久留米"),
                    stop("由布院", "Yufuin", "由布院", "由布院駅"),
                    stop("別府", "Beppu", "別府"),
                ),
                requiredStationCount = 3,
                trainKey = "kyushuYufuinNoMori",
                title = SeasonalTourismText(
                    "Yufuin no Mori hot-spring seasonal runs",
                    "由布院之森溫泉季節加班",
                    "ゆふいんの森 温泉シーズン増発",
                ),
                summary = SeasonalTourismText(
                    "Golden Week, summer and autumn leaves fill the hot-spring towns: add Yufuin no Mori runs from Hakata to Yufuin and Beppu.",
                    "黃金週、暑假與賞楓季節溫泉鄉客滿，加開由布院之森從博多前往由布院與別府。",
                    "GW・夏休み・紅葉の季節は温泉地が満員。博多から由布院・別府へゆふいんの森を増発しよう。",
                ),
            ),
        )

        val hongKong: List<SeasonalTourismSpecialSpec> = listOf(
            SeasonalTourismSpecialSpec(
                id = "hk-mid-autumn-overnight",
                region = SeasonalTourismRegion.HONG_KONG,
                months = setOf(9, 10),
                peakDemandBasisPoints = 15_000,
                suggestedExtraRuns = 8,
                baseDailyVisitors = 30_000,
                seatsPerConsist = 2_500,
                stations = listOf(
                    stop("尖沙咀", "Tsim Sha Tsui", "尖沙咀"),
                    stop("金鐘", "Admiralty", "金鐘"),
                    stop("銅鑼灣", "Causeway Bay", "銅鑼湾"),
                    stop("天后", "Tin Hau", "天后"),
                ),
                requiredStationCount = 3,
                trainKey = "mtrUrbanLine",
                title = SeasonalTourismText(
                    "Mid-Autumn overnight trains",
                    "中秋通宵列車",
                    "中秋節の終夜運転",
                ),
                summary = SeasonalTourismText(
                    "On Mid-Autumn night most city lines run until dawn: see the moon over the harbour at Tsim Sha Tsui, then the lanterns near Tin Hau.",
                    "中秋夜大多數市區線通宵行駛，先到尖沙咀看海港上的月亮，再搭往天后看維園花燈。",
                    "中秋節の夜は市街地のほとんどの路線が終夜運転。尖沙咀で港に浮かぶ月を眺め、天后の近くで灯籠を楽しもう。",
                ),
            ),
        )

        val rovaniemi: List<SeasonalTourismSpecialSpec> = listOf(
            SeasonalTourismSpecialSpec(
                id = "fi-christmas-night-train",
                region = SeasonalTourismRegion.ROVANIEMI,
                months = setOf(1, 2, 3, 12),
                peakDemandBasisPoints = 16_000,
                suggestedExtraRuns = 2,
                baseDailyVisitors = 600,
                seatsPerConsist = 240,
                stations = listOf(
                    stop("羅瓦涅米", "Rovaniemi", "ロヴァニエミ"),
                    stop("米西", "Misi", "ミシ"),
                    stop("凱米耶爾維", "Kemijärvi", "ケミヤルヴィ"),
                ),
                requiredStationCount = 3,
                trainKey = "finlandNight",
                title = SeasonalTourismText(
                    "Christmas night train season",
                    "聖誕夜車季",
                    "クリスマスの夜行列車シーズン",
                ),
                summary = SeasonalTourismText(
                    "Double-deck sleepers carry travellers from the south up to the Arctic Circle, for snowy forests and, on clear nights, the northern lights.",
                    "雙層臥鋪夜車載著旅客從南方開往北極圈，窗外是積雪的森林，天氣晴朗的夜裡還有機會看到極光。",
                    "2階建ての寝台列車が、南から北極圏へ旅人を運ぶ。車窓には雪の森、晴れた夜にはオーロラが見えることも。",
                ),
            ),
        )

        /** Every contract, Taiwan's first; the board keeps this order among specials of the same standing. */
        val catalog: List<SeasonalTourismSpecialSpec> = taiwan + japan + hongKong + rovaniemi
    }
}
