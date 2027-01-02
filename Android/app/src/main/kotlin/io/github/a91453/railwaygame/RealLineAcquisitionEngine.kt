package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.LineAcquisitionEngine.Tier
import kotlin.math.abs
import kotlin.math.roundToLong

/** Decision 2214. Distances are world units, including the lateral offsets. */
internal object RealLineAcquisitionEngine {
    const val METRE = 64.0
    private const val MARGIN = 16 * METRE
    private val trams = setOf("kumamotocity", "nagasakitram", "kagoshimatram")
    private val rightHand = setOf("mrt", "tymc", "ntdlrt", "ntalrt", "sanying", "krtc", "tmrt", "vr")
    private val trunk = setOf("宜蘭線", "北迴線", "臺東線", "南迴線", "屏東線")
    private val highSpeed = setOf("thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen")
    val single = setOf("trtc:G_XBT", "jrkyushu:HH", "afr:AFR_ALISHAN", "jrkyushu:NS")
    private val double = setOf("LIUJIA", "SHALUN", "宜蘭線", "北迴線")
    private val overtakes = mapOf(
        "tymc:A" to listOf("長庚醫院站"),
        "thsr_sched:THSR" to listOf("台北", "桃園", "新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南"),
        "tra:宜蘭線" to listOf("四腳亭", "瑞芳", "猴硐", "雙溪", "福隆", "大里", "龜山", "頭城", "礁溪", "宜蘭", "羅東", "冬山", "蘇澳新"),
        "tra:北迴線" to listOf("新城 (太魯閣)", "和平", "南澳"),
        "tra:臺東線" to listOf("玉里"),
        "tra:屏東線" to listOf("美術館", "高雄", "鳳山", "九曲堂", "屏東", "西勢", "潮州", "南州"),
    )
    private val junctions = mapOf(
        "ntdlrt:VB" to "濱海沙崙", "sanyoshinkansen:SY" to "博多", "tokaidoshinkansen:TK" to "新大阪",
        "jrwest:S" to "日根野", "nankai:NKA" to "泉佐野", "hanshin:HSN" to "大物", "kintetsu:A" to "大阪難波",
        "fksubway:H" to "中洲川端", "kumamotocity:B" to "辛島町",
    )
    val blockSectionsOnly = setOf("thsr_sched:THSR", "sanyoshinkansen:SY", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:HRK")

    /** Decision 2565: buying one turns block sections on in a game of simple rules (`RealBranchLine.turnsBlockSectionsOn`). */
    val turnsBlockSectionsOn = setOf("tra:宜蘭線", "tra:北迴線", "tra:臺東線", "tra:南迴線", "tra:屏東線")

    /** Decision 2565: whether [world] sells [blockSectionsOnly]'s lines: in block sections, and not in a simple game a line turned them on in. */
    fun sellsHighSpeedRail(world: GameWorldEngine.GameWorld) = world.blockSections &&
        (world.curveSpeedLimits || world.realisticOperation || world.doorCrowding || world.rollingStockEconomics)

    fun dataSystem(system: String) = when (system) {
        "mrt" -> "trtc"
        "afr_sched" -> "afr"
        else -> system
    }

    fun keepsRight(realLine: String): Boolean {
        val key = realLine.trimStart(':').substringBefore(':')
        return key == "trtc" || key in rightHand
    }

    fun runsOnStateTrack(realLine: String) = realLine.startsWith("vr:")
    fun monthlyFee(id: String) = if (id == "thsr_sched:THSR") 1_000_000_000L else 0L

    fun measuredPlatformLengthUnits(metres: Double, base: Long) =
        if (metres > 0 && metres <= 2000) maxOf(base, (metres * METRE).roundToLong()) else base

    data class Rail(
        val system: String, val network: String, val english: String, val chinese: String,
        val shares: String?, val tier: Tier, val leavesALine: Boolean,
    ) {
        fun line(stops: List<String>, after: String? = null, ring: Boolean = false, endsAt: String? = null) =
            RealBranchLine(network, english, chinese, stops, system, after, tier, leavesALine, ring, endsAt)
    }

    data class RealBranchLine(
        val network: String, val english: String, val chinese: String, val stops: List<String>,
        val system: String = "tra_sched", val after: String? = null,
        val tier: Tier = if (system == "tra_sched") Tier.BRANCH else Tier.LIGHT_RAIL,
        val leavesALine: Boolean = false, val isRing: Boolean = false, val endsAt: String? = null,
    ) {
        val isUrban = system != "tra_sched"
        val id = (if (isUrban) dataSystem(system) else "tra") + ":" + network
        val runsID = endsAt?.let { "$id to $it" } ?: id
        val keepsRight = keepsRight(id)
        val isDoubleTrack = if (isUrban) id !in single else network in double
        val isTRATrunkLine = !isUrban && network in trunk
        val isTaiwanHighSpeedRail = id == "thsr_sched:THSR"
        val isTaoyuanAirport = id == "tymc:A"
        val isWenhu = system == "mrt" && network == "BR"
        val isForestRailway = system == "afr_sched"
        val readsGroundBesideYards = isTaoyuanAirport || isTRATrunkLine || id == "krtc:KR" || id == "trtc:Y"
        val standsOnItsOwnPoints get() = id == "trtc:Y" || id == "krtc:KO" || system == "jreast" || overseasLines.any { it.system == system }
        val runsOnOnlyPastItsLoops = system == "kagoshimatram"
        val keepsRunsAwayFromItsEnds = id == "kagoshimatram:2" && after != null
        val paysForFirstStop = isUrban && after == null && !leavesALine
        val leavesAt = if (after == null) null else junctions[id]
        val leavesToTheRight = id == "kumamotocity:B" || id == "jrwest:S" || id == "nankai:NKA" || id == "hanshin:HSN"
        /** Decision 2386: whether it leaves that track where the two lines' drawings part ([RealLineJoiningEngine.partingSplit]). */
        val partsFromItsDrawing = id == "jrwest:S" || id == "nankai:NKA"

        /**
         * Decision 2386: the station on whose loops past an island the airport line that turns off this one stands, and
         * the lines on that side that leave no room for them where they are the company's before it.
         */
        val roomForAirportLine = when (id) {
            "nankai:NK" -> listOf("nankai:NKA") to "泉佐野"
            "jrwest:R" -> listOf("jrwest:S", "jrwest:HRK") to "日根野"
            else -> null
        }
        val overtakeStations = overtakes[id].orEmpty()
        val othersTurnBackAt = when (id) {
            "sanyoshinkansen:SY" -> if (endsAt == null) listOf("小倉") else emptyList()
            "jrwest:R" -> listOf("日根野")
            "nankai:NK" -> listOf("泉佐野")
            "hanshin:HS" -> listOf("尼崎")
            else -> emptyList()
        }
        val turnsBackBetween = id == "trtc:Y" || isTaoyuanAirport || isTaiwanHighSpeedRail || isTRATrunkLine ||
            (id == "kyushushinkansen:KS" && endsAt == null) || id == "tokaidoshinkansen:TK" ||
            system in trams || othersTurnBackAt.isNotEmpty()
        val straightensItsLoops = id in setOf("kyushushinkansen:KS", "kyushushinkansen:KS2", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK")
        val rulingGrade = when {
            isForestRailway -> 0.066
            isTaoyuanAirport -> 0.038
            system == "sanyoshinkansen" -> 0.015
            system == "osakametro" || id == "hanshin:HSN" -> 0.035
            else -> 0.025
        }
        val depotLeadGrade = if (isWenhu) 0.03 else rulingGrade
        val risingGrades = when {
            id in setOf("kintetsu:A", "keihan:KH", "keihan:KHN") -> listOf(rulingGrade, 0.035)
            rulingGrade < 0.025 -> listOf(rulingGrade, 0.025)
            else -> listOf(rulingGrade)
        }
        val stationSlack = (if (isTaoyuanAirport) listOf(0, 4, 8, 12, 24, 36, 48) else listOf(0, 4, 8, 12)).map { it * METRE }
        val trainType = when {
            isForestRailway -> RollingStockType.ALISHAN
            tier == Tier.BRANCH -> null
            tier == Tier.LIGHT_RAIL -> RollingStockType.C
            isWenhu -> RollingStockType.APM
            (system == "mrt" && network != "Y") || system == "krtc" -> RollingStockType.A
            system in highSpeed -> RollingStockType.HIGH_SPEED
            system == "kitakyushumonorail" -> RollingStockType.MONORAIL
            system == "jreast" -> RollingStockType.JR_EAST_COMMUTER
            else -> RollingStockType.B
        }
        val cars = when {
            isTRATrunkLine -> 8
            !isUrban -> 3
            id == "krtc:C" -> 2
            isWenhu || id == "trtc:Y" -> 4
            else -> demoCars(system, network)
        }
        val stationLayout = when {
            system in trams -> Layout.streetTram
            isTRATrunkLine -> Layout.metro
            !isUrban -> Layout.branch
            trainType == RollingStockType.HIGH_SPEED && !isTaiwanHighSpeedRail -> Layout.highSpeed
            cars > 3 -> Layout.metro
            else -> Layout.lightRail
        }

        fun islandStations(islands: Set<String>) = when {
            !isUrban -> stops.filter { "$system|$it" in islands && it !in overtakeStations }
            system != "hkmtr" -> emptyList()
            // Decision 2493: Olympic's two platforms both stand between the line's two ways.
            network == "TCL" -> listOf("香港", "九龍", "奧運", "東涌")
            network == "SIL" -> listOf("金鐘", "利東", "黃竹坑", "海怡半島")
            network == "EAL_LMC" -> listOf("落馬洲")
            network == "TKL_LHP" -> listOf("將軍澳", "康城")
            else -> emptyList()
        }

        fun keepsEndsShort(blockSections: Boolean) =
            id in setOf("hanshin:HS", "hanshin:HSN", "kintetsu:A") || (blockSections && (id == "jrwest:R" || id == "jrwest:S"))

        fun endsAtItsPlatforms(name: String) = when (id) {
            "kitakyushumonorail:KM" -> name == "小倉"
            "hankyu:HK" -> name == "大阪梅田" || name == "京都河原町"
            "keihan:KH" -> name == "淀屋橋"
            "keihan:KHN" -> name == "天滿橋"
            "jrwest:HRK" -> name == "京都"
            // Decision 2273: the building across the end of its tracks.
            "tra:SHALUN" -> name == "沙崙"
            else -> false
        }

        fun platformLength(real: Boolean, name: String? = null, tierAtStop: Int? = null, metres: Double? = null): Long {
            if (system in trams) return 26 * 64L
            val count = maxOf(cars, when {
                id == "hanshin:HS" && (name == "尼崎" || name == "大物") -> 8
                id == "kyushushinkansen:KS" && name == "博多" -> 16
                else -> 0
            })
            val base = maxOf((count + 1) * TrainLengthEngine.CAR_LENGTH, count * TrainLengthEngine.carPitch(trainType, real))
            if (!real || !isTRATrunkLine || metres == null || (network == "臺東線" && (tierAtStop ?: 3) > 2)) return base
            return measuredPlatformLengthUnits(metres, base)
        }
    }


    private fun demoCars(system: String, network: String) = when ("$system|$network") {
        "kyushushinkansen|NK" -> 6
        "jrkyushu|HH" -> 4
        "jrkyushu|NS" -> 4
        "jrwest|O", "jrwest|R", "jrwest|S" -> 8
        "jrwest|HRK", "hanshin|HS" -> 6
        "jreast|JY" -> 11
        "jreast|JC" -> 12
        "jreast|JT", "jreast|JO" -> 15
        else -> when (system) {
            "tra_sched" -> 8
            "thsr_sched" -> 12
            "mrt" -> 6
            "kyushushinkansen" -> 8
            "jrkyushu" -> 6
            "sanyoshinkansen" -> 16
            "tokaidoshinkansen" -> 16
            "osakametro" -> 10
            "hankyu", "hanshin", "kintetsu" -> 8
            "keihan" -> 8
            "nankai" -> 6
            "jrwest" -> 7
            "kumamotocity" -> 1
            "nagasakitram" -> 1
            "kagoshimatram" -> 1
            "tymc", "afr_sched", "kitakyushumonorail" -> 4
            "jreast" -> 10
            "krtc", "sanying" -> 3
            else -> 2
        }
    }

    fun realTracks(id: String) = when (id) {
        "thsr_sched:THSR" -> overtakes.getValue(id).associateWith { if (it == "台中") 6 else 4 }
        "kyushushinkansen:KS" -> mapOf("博多" to 6, "新鳥栖" to 4, "筑後船小屋" to 3, "熊本" to 4, "新水俁" to 3, "鹿兒島中央" to 4)
        "kyushushinkansen:KS to 熊本" -> mapOf("博多" to 6, "新鳥栖" to 4, "筑後船小屋" to 3, "熊本" to 4)
        "kyushushinkansen:NK" -> mapOf("武雄溫泉" to 2, "長崎" to 4)
        "sanyoshinkansen:SY" -> mapOf("小倉" to 4, "新岩國" to 5)
        "sanyoshinkansen:SY to 小倉" -> mapOf("小倉" to 4)
        "sanyoshinkansen:SYK" -> mapOf("新神戶" to 4, "新大阪" to 6)
        "tokaidoshinkansen:TK" -> mapOf("新大阪" to 6, "京都" to 4, "米原" to 4)
        "kitakyushumonorail:KM" -> mapOf("小倉" to 2)
        else -> emptyMap()
    }

    val urbanLines = listOf(
        Rail("ntdlrt", "V", "Danhai LRT Green Mountain Line", "淡海輕軌綠山線", "ntdlrt:VB", Tier.LIGHT_RAIL, false),
        Rail("ntdlrt", "VB", "Danhai LRT Blue Coast Line", "淡海輕軌藍海線", "ntdlrt:V", Tier.LIGHT_RAIL, false),
        Rail("ntalrt", "K", "Ankeng LRT", "安坑輕軌", null, Tier.LIGHT_RAIL, false),
        Rail("mrt", "R_XBT", "Xinbeitou Branch Line", "新北投支線", null, Tier.METRO, true),
        Rail("mrt", "G_XBT", "Xiaobitan Branch Line", "小碧潭支線", null, Tier.METRO, true),
        Rail("sanying", "LB", "Sanying Line", "三鶯線", null, Tier.METRO, false),
        Rail("mrt", "BR", "Wenhu Line", "文湖線", null, Tier.METRO, false),
        Rail("mrt", "Y", "Circular Line", "環狀線", null, Tier.METRO, false),
        Rail("tymc", "A", "Taoyuan Airport MRT", "桃園機場捷運", null, Tier.METRO, false),
        Rail("krtc", "C", "Kaohsiung Circular Light Rail", "高雄環狀輕軌", null, Tier.LIGHT_RAIL, false),
        Rail("tmrt", "TG", "Taichung Metro Green Line", "臺中捷運綠線", null, Tier.METRO, false),
        Rail("krtc", "KR", "Kaohsiung Metro Red Line", "高雄捷運紅線", null, Tier.METRO, false),
        Rail("krtc", "KO", "Kaohsiung Metro Orange Line", "高雄捷運橘線", null, Tier.METRO, false),
        Rail("thsr_sched", "THSR", "Taiwan High Speed Rail", "台灣高鐵", null, Tier.METRO, false),
        Rail("afr_sched", "AFR_ALISHAN", "Alishan Forest Railway", "阿里山林鐵", null, Tier.BRANCH, false),
    )

    val overseasLines = listOf(
        Rail("hkmtr", "TCL", "Tung Chung Line", "東涌綫", null, Tier.METRO, false),
        Rail("hkmtr", "AEL", "Airport Express", "機場快綫", null, Tier.METRO, false),
        Rail("hkmtr", "TML", "Tuen Ma Line", "屯馬綫", null, Tier.METRO, false),
        Rail("hkmtr", "EAL", "East Rail Line", "東鐵綫", null, Tier.METRO, false),
        Rail("hkmtr", "EAL_LMC", "East Rail Line (Lok Ma Chau)", "東鐵綫（落馬洲）", null, Tier.METRO, true),
        Rail("hkmtr", "TWL", "Tsuen Wan Line", "荃灣綫", null, Tier.METRO, false),
        Rail("hkmtr", "ISL", "Island Line", "港島綫", null, Tier.METRO, false),
        Rail("hkmtr", "KTL", "Kwun Tong Line", "觀塘綫", null, Tier.METRO, false),
        Rail("hkmtr", "TKL", "Tseung Kwan O Line", "將軍澳綫", null, Tier.METRO, false),
        Rail("hkmtr", "TKL_LHP", "Tseung Kwan O Line (LOHAS Park)", "將軍澳綫（康城）", null, Tier.METRO, true),
        Rail("hkmtr", "SIL", "South Island Line", "南港島綫", null, Tier.METRO, false),
        Rail("hkmtr", "DRL", "Disneyland Resort Line", "迪士尼綫", null, Tier.METRO, false),
        Rail("vr", "KJA", "Kemijärvi Line", "凱米耶爾維線", null, Tier.BRANCH, false),
        Rail("vr", "MUL", "Rovaniemi–Muurola", "羅瓦涅米—穆羅拉", null, Tier.BRANCH, false),
        Rail("fksubway", "K", "Kuko Line", "空港線", null, Tier.METRO, false),
        Rail("fksubway", "H", "Hakozaki Line", "箱崎線", "fksubway:K", Tier.METRO, false),
        Rail("fksubway", "N", "Nanakuma Line", "七隈線", null, Tier.METRO, false),
        Rail("kyushushinkansen", "KS", "Kyushu Shinkansen", "九州新幹線", null, Tier.METRO, false),
        Rail("kyushushinkansen", "KS2", "Kyushu Shinkansen (Shin-Minamata)", "九州新幹線（新水俁）", null, Tier.METRO, false),
        Rail("kyushushinkansen", "NK", "Nishi-Kyushu Shinkansen", "西九州新幹線", null, Tier.METRO, false),
        Rail("jrkyushu", "RK", "Relay Kamome", "海鷗接力號", null, Tier.BRANCH, false),
        Rail("jrkyushu", "HH", "Hohi Line", "豐肥本線", null, Tier.BRANCH, false),
        Rail("jrkyushu", "NP", "Nippo Line (Kokura–Oita)", "日豐本線（小倉—大分）", null, Tier.BRANCH, false),
        Rail("jrkyushu", "NS", "Nippo Line (Oita–Miyazaki Airport)", "日豐本線（大分—宮崎機場）", null, Tier.BRANCH, false),
        Rail("sanyoshinkansen", "SY", "Sanyo Shinkansen", "山陽新幹線", "kyushushinkansen:KS", Tier.METRO, false),
        Rail("kumamotocity", "A", "Kumamoto City Tram Line A", "熊本市電A系統", null, Tier.LIGHT_RAIL, false),
        Rail("kumamotocity", "B", "Kumamoto City Tram Line B", "熊本市電B系統", "kumamotocity:A", Tier.LIGHT_RAIL, false),
        Rail("nagasakitram", "1", "Nagasaki Tram Route 1", "長崎電車1號系統", null, Tier.LIGHT_RAIL, false),
        Rail("nagasakitram", "3", "Nagasaki Tram Route 3", "長崎電車3號系統", "nagasakitram:1", Tier.LIGHT_RAIL, false),
        Rail("kagoshimatram", "1", "Kagoshima Tram Route 1", "鹿兒島市電1系統", null, Tier.LIGHT_RAIL, false),
        Rail("kagoshimatram", "2", "Kagoshima Tram Route 2", "鹿兒島市電2系統", "kagoshimatram:1", Tier.LIGHT_RAIL, false),
        Rail("kitakyushumonorail", "KM", "Kitakyushu Monorail", "北九州單軌電車", null, Tier.METRO, false),
        Rail("osakametro", "M", "Midosuji Line", "御堂筋線", null, Tier.METRO, false),
        Rail("sanyoshinkansen", "SYK", "Sanyo Shinkansen (Shin-Kobe–Shin-Osaka)", "山陽新幹線（新神戶—新大阪）", null, Tier.METRO, false),
        Rail("tokaidoshinkansen", "TK", "Tokaido Shinkansen", "東海道新幹線", "sanyoshinkansen:SYK", Tier.METRO, false),
        Rail("jrwest", "A", "JR Kyoto and Kobe Lines", "JR 京都・神戶線", null, Tier.METRO, false),
        Rail("jrwest", "O", "Osaka Loop Line", "大阪環狀線", null, Tier.METRO, false),
        Rail("hankyu", "HK", "Hankyu Kyoto Main Line", "阪急京都本線", null, Tier.METRO, false),
        Rail("jrwest", "R", "Hanwa Line", "阪和線", null, Tier.METRO, false),
        Rail("jrwest", "S", "Kansai Airport Line", "關西機場線", "jrwest:R", Tier.METRO, false),
        Rail("jrwest", "HRK", "Limited Express Haruka", "關空特急遙", null, Tier.METRO, false),
        Rail("hanshin", "HS", "Hanshin Main Line", "阪神本線", null, Tier.METRO, false),
        Rail("hanshin", "HSN", "Hanshin Namba Line", "阪神難波線", "hanshin:HS", Tier.METRO, false),
        Rail("kintetsu", "A", "Kintetsu Namba and Nara Line", "近鐵難波・奈良線", "hanshin:HSN", Tier.METRO, false),
        Rail("keihan", "KH", "Keihan Main and Oto Lines", "京阪本線・鴨東線", null, Tier.METRO, false),
        Rail("keihan", "KHN", "Keihan Nakanoshima Line", "京阪中之島線", null, Tier.METRO, false),
        Rail("nankai", "NK", "Nankai Main Line", "南海本線", null, Tier.METRO, false),
        Rail("nankai", "NKA", "Nankai Airport Line", "南海空港線", "nankai:NK", Tier.METRO, true),
    )

    data class Loop(val offset: Double, val level: Int, val second: Boolean = false)

    /** Decision 2416: where the Hanwa Line's trains stand aside for Haruka (iOS `RealBranchLine.hanwaPassingStations`). */
    val hanwaPassingStations = setOf("鶴之丘", "杉本町", "上野芝", "鳳", "和泉府中", "東岸和田", "東貝塚", "熊取")

    /**
     * Decision 2386: the end of the loops [realLoops] gives a station between the ends that joins no track there: -1 the
     * side the line comes from, 1 the side it goes on to, 0 neither (`loopsEndShort(system:network:name:)`).
     */
    fun loopsEndShort(system: String, network: String, name: String): Int =
        if (system == "jrwest" && network == "R" && name == "日根野") -1 else 0

    fun realLoops(system: String, network: String, name: String, end: Boolean): List<Loop>? {
        val id = "$system:$network"
        val island = 11 * METRE
        val between = 5 * METRE
        val inner = 6 * METRE
        fun pair() = listOf(Loop(island, 1), Loop(-island, 1, true))
        fun four() = listOf(Loop(inner, 1), Loop(-inner, 1, true), Loop(inner + island, 2), Loop(-inner - island, 2, true))
        fun terminal() = listOf(Loop(island, 1), Loop(-between, 1), Loop(-between - island, 2))
        return when (id) {
            "thsr_sched:THSR" -> when {
                !end -> when (name) {
                    "台中" -> four()
                    "苗栗" -> HighSpeedStationTracks.MIAOLI.loops
                    "彰化" -> HighSpeedStationTracks.CHANGHUA.loops
                    else -> null
                }
                name == "左營" -> listOf(
                    Loop(island, 2), Loop(island + between, 3), Loop(2 * island + between, 4),
                    Loop(-between, 1), Loop(-between - island, 2), Loop(-2 * between - island, 3),
                )
                name == "南港" -> listOf(11, 18, 29, 36, 47).mapIndexed { i, m -> Loop(-m * METRE, i + 2) } + Loop(between, 1)
                else -> null
            }
            "tra_sched:屏東線" -> when {
                !end && name == "潮州" -> four()
                !end && name in overtakes.getValue("tra:屏東線") -> pair()
                end && name == "新左營" -> listOf(Loop(between, 1), Loop(-between, 1), Loop(between + island, 2), Loop(-between - island, 2))
                else -> null
            }
            "hanshin:HS" -> if (name == "尼崎" && !end) pair() else null
            // Decision 2386: the airport lines' two tracks beyond an island from the main line's own.
            "jrwest:R" -> when {
                end -> null
                name == "日根野" -> listOf(Loop(island, 1), Loop(island + between + 2 * METRE, 2))
                name in hanwaPassingStations -> pair()
                else -> null
            }
            "nankai:NK" -> if (name == "泉佐野" && !end) listOf(Loop(island, 1), Loop(island + between + 2 * METRE, 2)) else null
            "jrwest:HRK" -> if (name == "京都" && end) (1..3).map { Loop(-it * inner, it) } else null
            "sanyoshinkansen:SY" -> if (name != "小倉") null else if (end) terminal() else pair()
            "sanyoshinkansen:SYK", "tokaidoshinkansen:TK" -> when {
                end && network == "TK" && name == "新大阪" -> listOf(
                    Loop(15 * METRE, 1), Loop(-between, 1), Loop(-20.2 * METRE, 2), Loop(-25.2 * METRE, 3), Loop(-40.2 * METRE, 4),
                )
                end && network == "SYK" && name == "新神戶" -> terminal()
                !end && network == "TK" && name == "京都" -> pair()
                else -> null
            }
            "kitakyushumonorail:KM" -> if (end && name == "小倉") listOf(Loop(-14.142 * METRE, 1)) else null
            // Decision 2224: Nobeoka's loops lie as the real station's, one west of the main track
            // and four east of it, in Swift's order. The line runs south, so west is its right and
            // positive.
            "jrkyushu:NS" -> if (end && name == "延岡") {
                listOf(Loop(-island, 1), Loop(between, 1)) + (1..3).map { Loop(-island - it * inner, it + 1) }
            } else null
            "kyushushinkansen:NK" -> when {
                !end -> null
                name == "長崎" -> terminal()
                name == "武雄溫泉" -> listOf(Loop(between, 1))
                else -> null
            }
            "kyushushinkansen:KS" -> when {
                end -> if (name == "鹿兒島中央" || name == "熊本") terminal() else null
                name == "新鳥栖" || name == "熊本" -> pair()
                name == "筑後船小屋" -> listOf(Loop(-island, 1, true))
                name == "新水俁" -> listOf(Loop(island, 1))
                else -> null
            }
            else -> null
        }
    }

    data class Layout(
        val loopReach: Double, val loopRamp: Double, val loopOffset: Double, val endLevels: Int, val rampExtra: Double = 0.0,
    ) {
        companion object {
            val branch = Layout(200 * METRE, 100 * METRE, 6 * METRE, 1)
            val lightRail = Layout(100 * METRE, 50 * METRE, 6 * METRE, 3)
            val streetTram = Layout(60 * METRE, 30 * METRE, 6 * METRE, 1)
            val metro = Layout(150 * METRE, 50 * METRE, 6 * METRE, 2)
            val highSpeed = branch.copy(endLevels = 4)
        }

        fun holding(half: Double) = copy(loopReach = maxOf(loopReach, half + loopRamp))
        fun shortened(half: Double) = copy(loopReach = minOf(loopReach, half + MARGIN + loopRamp))
        fun lastEndShift(half: Double, before: Double) =
            if (half > before && 2 * half - before + MARGIN <= loopReach - loopRamp) before - half else 0.0
        fun reach(level: Int) = loopReach + (level - 1) * loopRamp
        fun ramp(level: Int) = level * loopRamp + if (level <= 2) rampExtra else 0.0

        fun ends(line: RealBranchLine, name: String? = null): Layout {
            val extended = loopReach + MARGIN + 25 * METRE
            if (line.straightensItsLoops && name != null) return copy(loopReach = extended, rampExtra = 0.0)
            if (line.id == "hanshin:HSN" && (name == null || name == "大阪難波")) return copy(endLevels = 4, rampExtra = 0.0)
            if (line.id == "fksubway:K" && name == "姪濱") return copy(endLevels = maxOf(endLevels, 3), rampExtra = 0.0)
            if (!line.isTaiwanHighSpeedRail && !line.isTRATrunkLine) return this
            val deep = line.id == "tra:北迴線" || (line.isTaiwanHighSpeedRail && (name == null || name == "左營"))
            val extra = when (line.id) {
                "tra:北迴線" -> 0.0
                "tra:臺東線" -> 10 * METRE
                "tra:南迴線" -> 14 * METRE
                else -> if (line.isTRATrunkLine) 25 * METRE else rampExtra
            }
            return copy(loopReach = extended, endLevels = maxOf(endLevels, if (deep) 4 else 3), rampExtra = extra)
        }
    }

    data class Station(val along: Double, val away: Double)

    fun alignedStations(
        at: List<Station>, realEnds: List<Pair<Double, Double>?>, half: Double,
        length: Double, endReach: Double, gap: Double,
    ): List<Station> {
        val placed = at.toMutableList()
        val wanted = at.mapIndexed { i, station ->
            val (first, last) = realEnds.getOrNull(i) ?: return@mapIndexed null
            val middle = (first + last) / 2
            if (last - first < 10 * METRE || abs(middle - station.along) > 250 * METRE) return@mapIndexed null
            val low = minOf(if (i == 0) endReach else half + MARGIN, station.along)
            val high = maxOf(length - (if (i == at.lastIndex) endReach else half + MARGIN), station.along)
            middle.coerceIn(low, high)
        }
        fun clear(value: Double, i: Int, neighbour: Int): Boolean {
            if (neighbour !in at.indices) return true
            val before = at[i].along - at[neighbour].along
            fun fits(other: Double): Boolean {
                val delta = value - other
                return abs(delta) >= minOf(gap, abs(before)) && (delta.toBits() < 0) == (before.toBits() < 0)
            }
            return fits(placed[neighbour].along) && (neighbour < i || wanted[neighbour]?.let(::fits) != false)
        }
        for (i in at.indices) {
            val value = wanted[i] ?: continue
            if (clear(value, i, i - 1) && clear(value, i, i + 1)) placed[i] = at[i].copy(along = value)
        }
        return placed
    }

    fun clampedPlatformLengths(
        along: List<Double>, pathLength: Double, baseLengths: List<Long>, targetLengths: List<Long>,
        deepestLevels: List<Int>, openEnds: List<Int>, leavingFirst: Boolean, clearances: List<Double>,
        layoutForHalf: (Int, Double) -> Layout,
    ): List<Long> {
        if (listOf(baseLengths, targetLengths, deepestLevels, openEnds).any { it.size != along.size }) return targetLengths
        val halves = targetLengths.map { it / 2.0 }.toMutableList()
        val floors = baseLengths.map { it / 2.0 }
        fun reach(i: Int, half: Double): Double {
            if (leavingFirst && i == 0) return 0.0
            val level = deepestLevels[i]
            return if (level > 0) layoutForHalf(i, half).reach(level) else half + MARGIN
        }
        fun overhead(i: Int): Double {
            if (leavingFirst && i == 0) return 0.0
            val probe = 10_000 * METRE
            return reach(i, probe) - probe
        }
        fun clampEnd(i: Int, distance: Double) {
            if ((leavingFirst && i == 0) || openEnds[i] != 0 || halves[i] <= floors[i]) return
            val available = maxOf(0.0, distance - METRE)
            if (reach(i, halves[i]) > available) halves[i] = maxOf(floors[i], available - overhead(i))
        }
        if (along.isNotEmpty()) {
            clampEnd(0, along.first())
            clampEnd(along.lastIndex, pathLength - along.last())
        }
        for (i in 0 until along.lastIndex) {
            val next = i + 1
            val clearance = clearances.getOrNull(i) ?: (60 * METRE)
            val a = reach(i, halves[i])
            val b = reach(next, halves[next])
            val excess = a + b + clearance - (along[next] - along[i])
            if (excess <= 0) continue
            val left = maxOf(0.0, a - reach(i, floors[i]))
            val right = maxOf(0.0, b - reach(next, floors[next]))
            if (left + right <= 0) continue
            val cut = minOf(left, excess * left / (left + right))
            val cutRight = minOf(right, excess - cut)
            val cutLeft = cut + minOf(left - cut, maxOf(0.0, excess - cut - cutRight))
            if (cutLeft > 0) halves[i] = maxOf(floors[i], a - cutLeft - overhead(i))
            if (cutRight > 0) halves[next] = maxOf(floors[next], b - cutRight - overhead(next))
        }
        return along.indices.map { minOf(targetLengths[it], maxOf(baseLengths[it], (halves[it] * 2).toLong())) }
    }

    data class Carried(val start: Double, val end: Double, val tunnel: Boolean)

    private fun carriedAt(at: Double, before: Double?, after: Double?, carried: List<Carried>, tunnel: Boolean): Boolean {
        val reach = 160 * METRE
        val near = if (tunnel) 96 * METRE else 0.0
        return carried.any {
            it.tunnel == tunnel && (!tunnel || it.end - it.start >= reach) &&
                at >= it.start - near && at <= it.end + near &&
                (before == null || it.start <= at - minOf(reach, at - before)) &&
                (after == null || it.end >= at + minOf(reach, after - at))
        }
    }

    fun isRaised(at: Double, before: Double?, after: Double?, carried: List<Carried>) =
        carriedAt(at, before, after, carried, false)

    fun isSunk(at: Double, before: Double?, after: Double?, carried: List<Carried>) =
        carriedAt(at, before, after, carried, true)

    fun <T : Comparable<T>> buyingOrder(tiles: Set<T>, owned: List<T>, neighbours: (T) -> Iterable<T>): List<T>? {
        val reached = owned.toMutableSet()
        val left = (tiles - reached).toSortedSet()
        val order = mutableListOf<T>()
        while (left.isNotEmpty()) {
            val next = left.firstOrNull { neighbours(it).any(reached::contains) } ?: return null
            order.add(next)
            reached.add(next)
            left.remove(next)
        }
        return order
    }
}
