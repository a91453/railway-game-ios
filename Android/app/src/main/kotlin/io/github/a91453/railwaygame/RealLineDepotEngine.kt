package io.github.a91453.railwaygame

import kotlin.math.*

/** Decision 2207. Positions use 64 world units per metre. */
internal object RealLineDepotEngine {
    const val metre = 64.0
    const val spacing = 5 * metre
    const val margin = 16 * metre
    const val gap = 30 * metre
    const val armReach = 70 * metre
    const val armHandle = 0.55 * armReach
    const val grade = 0.03
    const val depotGradeReach = 800 * metre
    const val furthestYardShift = 240 * metre
    const val riseStep = 8 * metre
    const val waterClearance = 5 * metre

    data class Geo(val latitude: Double, val longitude: Double)
    data class Yard(val start: Geo, val end: Geo)
    data class Second(val on: Geo, val joins: Geo)
    data class Fan(val leads: List<Geo>, val throat: Geo, val towardShed: Int,
                   val second: Second? = null, val platform: Geo? = null)
    data class Strip(val banks: Int)
    data class Site(
        val line: String, val english: String, val chinese: String, val junction: Geo, val yard: Yard,
        val sidings: Int, val beyond: String?, val compact: Boolean, val fan: Fan? = null,
        val strip: Strip? = null, val stablesFor: String? = null, val crossoverRamp: Double? = null,
        val sidedAtTheYard: Boolean = false, val sidingCars: Int? = null,
        val standsClearOfItsCrossover: Boolean = false, val endsCountedWithIt: Boolean = false,
        val traced: RealLineDepotTraceEngine.Trace? = null, val tandem: Boolean = false, val throatTurnout: Boolean = false,
        /**
         * Decision 2416: how much further from its switch than others', in metres, the crossover past it stands on its
         * real tracks beside a double track, where another line leaves the line at its usual place (iOS the same).
         */
        val farCrossoverFurther: Double = 0.0,
    ) {
        val rampLength get() = crossoverRamp ?: 100 * metre
        val fansAwayFromLine get() = line in setOf("tra:屏東線", "tymc:A", "tokaidoshinkansen:TK", "sanyoshinkansen:SYK",
            "jrwest:R", "hanshin:HS", "kintetsu:A") || chinese == "左營機廠"
        val mayLeaveTheFirstTrack get() = line.startsWith("hkmtr:") || line in setOf("thsr_sched:THSR",
            "kyushushinkansen:KS", "kyushushinkansen:KS2", "kumamotocity:A", "nagasakitram:1", "tra:宜蘭線",
            "tra:屏東線", "kintetsu:A", "krtc:KR", "trtc:Y", "tra:臺東線")
        fun name(text: (String, String) -> String) = when (line) {
            "hanshin:HS" -> if (english == "Ishiyagawa Depot") text(english, "石屋川車庫") else text("Amagasaki Depot", "尼崎車庫")
            "kintetsu:A" -> text("Saidaiji Depot", "西大寺檢車區")
            "tra:北迴線" -> text("Hualien Depot", "花蓮機務段")
            "tra:臺東線" -> if (english == "Yuli Sidings") text(english, "玉里留置線") else text("Taitung Depot", "臺東機務分段")
            "tra:南迴線" -> text("Fangliao Sidings", "枋寮留置線")
            "tra:屏東線" -> text("Chaozhou Depot", "潮州基地")
            "thsr_sched:THSR" -> when (english) {
                "Nangang Sidings" -> text(english, "南港留置線")
                "Wuri Depot" -> text(english, "烏日基地")
                "Yanchao Main Workshop" -> text(english, "燕巢總機廠")
                else -> text("Zuoying Depot", "左營機廠")
            }
            else -> text(english, chinese)
        }
        val ladder get() = if (compact) lightRail else depotTool
    }
    val sanxia = Site(
        line = "sanying:LB", english = "Sanxia Depot", chinese = "三峽機廠",
        junction = Geo(24.937315, 121.388084),
        yard = Yard(Geo(24.936919, 121.385823), Geo(24.934964, 121.383852)),
        sidings = 4, beyond = null, compact = false
    )
    val danhai = Site(
        line = "ntdlrt:V", english = "Danhai Depot", chinese = "淡海機廠",
        junction = Geo(25.202117, 121.435233),
        yard = Yard(Geo(25.202594, 121.434160), Geo(25.203085, 121.432866)),
        sidings = 9, beyond = "崁頂", compact = true
    )
    val muzha = Site(
        line = "trtc:BR", english = "Muzha Depot", chinese = "木柵機廠",
        junction = Geo(24.998574, 121.579812),
        yard = Yard(Geo(25.001307, 121.585648), Geo(25.000244, 121.587180)),
        sidings = 22, beyond = "動物園", compact = true,
        fan = Fan(
            leads = listOf(Geo(24.998946, 121.580409), Geo(25.000240, 121.582551), Geo(25.000499, 121.583398), Geo(25.000805, 121.583812)),
            throat = Geo(25.001270, 121.585081), towardShed = 12,
            second = Second(on = Geo(24.999391, 121.581198), joins = Geo(25.001141, 121.584254))
        )
    )
    val neihu = Site(
        line = "trtc:BR", english = "Neihu Depot", chinese = "內湖機廠",
        junction = Geo(25.055245, 121.618427),
        yard = Yard(Geo(25.059395, 121.620393), Geo(25.060406, 121.619446)),
        sidings = 22, beyond = "南港展覽館", compact = false,
        fan = Fan(
            leads = listOf(Geo(25.055384, 121.619030), Geo(25.056119, 121.619469), Geo(25.056682, 121.620048), Geo(25.057162, 121.620983), Geo(25.057809, 121.621873), Geo(25.058070, 121.621785)),
            throat = Geo(25.058581, 121.621212), towardShed = 13,
            second = Second(on = Geo(25.056145, 121.619426), joins = Geo(25.057583, 121.621691)),
            platform = Geo(25.055316, 121.617896)
        )
    )
    val ankeng = Site(
        line = "ntalrt:K", english = "Ankeng Depot", chinese = "安坑機廠",
        junction = Geo(24.943964, 121.488158),
        yard = Yard(Geo(24.944371, 121.486844), Geo(24.945657, 121.487100)),
        sidings = 7, beyond = "雙城", compact = true
    )
    val luzhu = Site(
        line = "tymc:A", english = "Luzhu Depot", chinese = "蘆竹機廠",
        junction = Geo(25.081437, 121.278549),
        yard = Yard(Geo(25.082700, 121.272200), Geo(25.082200, 121.268600)),
        sidings = 16, beyond = null, compact = false
    )
    val qingpu = Site(
        line = "tymc:A", english = "Qingpu Depot", chinese = "青埔機廠",
        junction = Geo(25.027806, 121.217032),
        yard = Yard(Geo(25.026300, 121.220050), Geo(25.024350, 121.221500)),
        sidings = 12, beyond = null, compact = true
    )
    val klrt = Site(
        line = "krtc:C", english = "Light Rail Depot", chinese = "輕軌機廠",
        junction = Geo(22.605961, 120.325089),
        yard = Yard(Geo(22.607947, 120.325549), Geo(22.610101, 120.326153)),
        sidings = 20, beyond = null, compact = true,
        strip = Strip(banks = 2)
    )
    val beitun = Site(
        line = "tmrt:TG", english = "Beitun Depot", chinese = "北屯機廠",
        junction = Geo(24.189186, 120.708858),
        yard = Yard(Geo(24.190499, 120.710920), Geo(24.188674, 120.709969)),
        sidings = 18, beyond = "北屯總站", compact = true,
        fan = Fan(
            leads = listOf(Geo(24.190327, 120.708676), Geo(24.191658, 120.708754), Geo(24.191900, 120.709950)),
            throat = Geo(24.191250, 120.710850),
            towardShed = 9
        )
    )
    val kaohsiungSouth = Site(
        line = "krtc:KR", english = "Kaohsiung South Depot", chinese = "高雄捷運南機廠",
        junction = Geo(22.573997, 120.333707),
        yard = Yard(Geo(22.583310, 120.332566), Geo(22.584464, 120.331815)),
        sidings = 13, beyond = null, compact = true, stablesFor = "小港", standsClearOfItsCrossover = true
    )
    val kaohsiungNorth = Site(
        line = "krtc:KR", english = "Kaohsiung North Depot", chinese = "高雄捷運北機廠",
        junction = Geo(22.768100, 120.306700),
        yard = Yard(Geo(22.773364, 120.303610), Geo(22.774093, 120.303379)),
        sidings = 12, beyond = null, compact = true, stablesFor = "岡山車站", standsClearOfItsCrossover = true
    )
    val shisizhang = Site(
        line = "trtc:Y", english = "Shisizhang Depot", chinese = "十四張機廠",
        junction = Geo(24.982636, 121.534700),
        yard = Yard(Geo(24.983361, 121.531667), Geo(24.985068, 121.529324)),
        sidings = 15, beyond = null, compact = true, stablesFor = "大坪林", standsClearOfItsCrossover = true
    )
    val daliao = Site(
        line = "krtc:KO", english = "Daliao Depot", chinese = "大寮機廠",
        junction = Geo(22.621439, 120.391004),
        yard = Yard(Geo(22.615760, 120.395494), Geo(22.614695, 120.396222)),
        sidings = 12, beyond = "大寮", compact = true,
        fan = Fan(
            leads = listOf(Geo(22.620806, 120.391477), Geo(22.619243, 120.392784), Geo(22.617949, 120.393684), Geo(22.617021, 120.394457), Geo(22.616538, 120.395275)),
            throat = Geo(22.616355, 120.395580),
            towardShed = 6,
            second = Second(on = Geo(22.621174, 120.391368), joins = Geo(22.617770, 120.393756))
        )
    )
    val wongChukHang = Site(
        line = "hkmtr:SIL", english = "Wong Chuk Hang Depot", chinese = "黃竹坑車廠",
        junction = Geo(22.248350, 114.172200),
        yard = Yard(Geo(22.247700, 114.168900), Geo(22.246245, 114.166520)),
        sidings = 10, beyond = null, compact = true
    )
    val siuHoWan = Site(
        line = "hkmtr:TCL", english = "Siu Ho Wan Depot", chinese = "小蠔灣車廠",
        junction = Geo(22.303002, 113.976749),
        yard = Yard(Geo(22.306620, 113.980458), Geo(22.309116, 113.984772)),
        sidings = 12, beyond = null, compact = true
    )
    val hashimoto = Site(
        line = "fksubway:N", english = "Hashimoto Depot", chinese = "橋本車輛基地",
        junction = Geo(33.556305, 130.319446),
        yard = Yard(Geo(33.556669, 130.318968), Geo(33.557909, 130.317335)),
        sidings = 19, beyond = "橋本", compact = true
    )
    val tomiai = Site(
        line = "kyushushinkansen:KS", english = "Kumamoto General Depot", chinese = "熊本綜合車輛所",
        junction = Geo(32.716903, 130.673816),
        yard = Yard(Geo(32.703771, 130.672198), Geo(32.701221, 130.671665)),
        sidings = 10, beyond = null, compact = false
    )
    val sendai = Site(
        line = "kyushushinkansen:KS", english = "Sendai Sidings", chinese = "川內留置線",
        junction = Geo(31.807888, 130.314118),
        yard = Yard(Geo(31.802778, 130.315464), Geo(31.799914, 130.316574)),
        sidings = 5, beyond = null, compact = false, stablesFor = "鹿兒島中央"
    )
    val hakataGeneral = Site(
        line = "kyushushinkansen:KS", english = "Hakata General Rolling Stock Depot", chinese = "博多綜合車輛所",
        junction = Geo(33.5267169, 130.4338370),
        yard = Yard(Geo(33.5197, 130.4366), Geo(33.5139, 130.4385)),
        sidings = 5, beyond = null, compact = false, stablesFor = "博多", sidingCars = 16
    )
    val kumamotoBefore1082 = Site(
        line = "kyushushinkansen:KS to 熊本", english = "Kumamoto Depot", chinese = "熊本車輛基地",
        junction = Geo(32.7875640, 130.6868657),
        yard = Yard(Geo(32.7870680, 130.6866147), Geo(32.7845830, 130.6853787)),
        sidings = 8, beyond = "熊本", compact = true
    )
    val tomiaiBefore1082 = Site(
        line = "kyushushinkansen:KS2", english = "Kumamoto General Depot", chinese = "熊本綜合車輛所",
        junction = Geo(32.716903, 130.673816),
        yard = Yard(Geo(32.703771, 130.672198), Geo(32.701221, 130.671665)),
        sidings = 3, beyond = null, compact = false, stablesFor = "熊本"
    )
    val oe = Site(
        line = "kumamotocity:A", english = "Ōe Depot", chinese = "大江車庫",
        junction = Geo(32.796223, 130.721983),
        yard = Yard(Geo(32.797900, 130.720080), Geo(32.798650, 130.720280)),
        sidings = 22, beyond = null, compact = true
    )
    val kamiKumamoto = Site(
        line = "kumamotocity:B", english = "Kami-Kumamoto Depot", chinese = "上熊本車庫",
        junction = Geo(32.817981, 130.699599),
        yard = Yard(Geo(32.818767, 130.700300), Geo(32.819277, 130.700906)),
        sidings = 9, beyond = "上熊本", compact = true
    )
    val urakami = Site(
        line = "nagasakitram:1", english = "Urakami Depot", chinese = "浦上車庫",
        junction = Geo(32.776493, 129.861607),
        yard = Yard(Geo(32.780350, 129.860700), Geo(32.781200, 129.860700)),
        sidings = 14, beyond = null, compact = true
    )
    val hotarujaya = Site(
        line = "nagasakitram:3", english = "Hotarujaya Depot", chinese = "螢茶屋車庫",
        junction = Geo(32.751054, 129.894538),
        yard = Yard(Geo(32.750687, 129.895516), Geo(32.750358, 129.896395)),
        sidings = 10, beyond = "螢茶屋", compact = true
    )
    val kagoshimaKotsukyoku = Site(
        line = "kagoshimatram:2", english = "Kōtsūkyoku Depot", chinese = "交通局車庫",
        junction = Geo(31.577286, 130.542458),
        yard = Yard(Geo(31.572547, 130.542497), Geo(31.571821, 130.543136)),
        sidings = 18, beyond = null, compact = true, crossoverRamp = 40 * metre, sidedAtTheYard = true
    )
    val taniyama = Site(
        line = "kagoshimatram:1", english = "Taniyama Yard", chinese = "谷山車庫",
        junction = Geo(31.529716, 130.522466),
        yard = Yard(Geo(31.529306, 130.521527), Geo(31.528895, 130.520588)),
        sidings = 28, beyond = "谷山", compact = true
    )
    val kikugaoka = Site(
        line = "kitakyushumonorail:KM", english = "Kikugaoka Depot", chinese = "企救丘總合基地",
        junction = Geo(33.819634, 130.877631),
        yard = Yard(Geo(33.819152, 130.879156), Geo(33.821525, 130.880819)),
        sidings = 9, beyond = "企救丘", compact = true
    )
    val thsrNangang = Site(
        line = "thsr_sched:THSR", english = "Nangang Sidings", chinese = "南港留置線",
        junction = Geo(25.053905, 121.612000),
        yard = Yard(Geo(25.054150, 121.615000), Geo(25.054500, 121.619500)),
        sidings = 10, beyond = "南港", compact = true
    )
    val thsrWuri = Site(
        line = "thsr_sched:THSR", english = "Wuri Depot", chinese = "烏日基地",
        junction = Geo(24.098800, 120.614700),
        yard = Yard(Geo(24.092400, 120.625200), Geo(24.090900, 120.629100)),
        sidings = 10, beyond = null, compact = false
    )
    val thsrZuoying = Site(
        line = "thsr_sched:THSR", english = "Zuoying Depot", chinese = "左營機廠",
        junction = Geo(22.699400, 120.319900),
        yard = Yard(Geo(22.697182, 120.320082), Geo(22.691809, 120.315361)),
        sidings = 30, beyond = null, compact = true, stablesFor = "左營", standsClearOfItsCrossover = true
    )
    val yilanBadu = Site(
        line = "tra:宜蘭線", english = "Qidu Yard (Badu)", chinese = "七堵調車場（八堵側）",
        junction = Geo(25.106020, 121.725510),
        yard = Yard(Geo(25.104500, 121.725000), Geo(25.101200, 121.724000)),
        sidings = 12, beyond = "八堵", compact = true
    )
    val yilanDepot = Site(
        line = "tra:宜蘭線", english = "Yilan Yard", chinese = "宜蘭機務分段",
        junction = Geo(24.770671, 121.761706),
        yard = Yard(Geo(24.770000, 121.764000), Geo(24.766500, 121.764500)),
        sidings = 10, beyond = null, compact = true
    )
    val yilanSuaoxin = Site(
        line = "tra:宜蘭線", english = "Su'aoxin Yard", chinese = "蘇澳新調車場",
        junction = Geo(24.601497, 121.835010),
        yard = Yard(Geo(24.601200, 121.837200), Geo(24.599000, 121.837500)),
        sidings = 10, beyond = null, compact = true
    )
    val hualien = Site(
        line = "tra:北迴線", english = "Hualien Depot", chinese = "花蓮機務段",
        junction = Geo(24.003697, 121.606057),
        yard = Yard(Geo(24.001164, 121.606370), Geo(23.997709, 121.604689)),
        sidings = 16, beyond = null, compact = true, stablesFor = "花蓮", sidingCars = 14, standsClearOfItsCrossover = true
    )
    val taitung = Site(
        line = "tra:臺東線", english = "Taitung Depot", chinese = "臺東機務分段",
        junction = Geo(22.801500, 121.123350),
        yard = Yard(Geo(22.803300, 121.124850), Geo(22.806500, 121.124900)),
        sidings = 12, beyond = null, compact = true, stablesFor = "臺東", standsClearOfItsCrossover = true
    )
    val yuli = Site(
        line = "tra:臺東線", english = "Yuli Sidings", chinese = "玉里留置線",
        junction = Geo(23.324500, 121.310600),
        yard = Yard(Geo(23.326000, 121.311900), Geo(23.329000, 121.312280)),
        sidings = 4, beyond = null, compact = true
    )
    val chaozhou = Site(
        line = "tra:屏東線", english = "Chaozhou Depot", chinese = "潮州基地",
        junction = Geo(22.569840, 120.538060),
        yard = Yard(Geo(22.570950, 120.539520), Geo(22.573450, 120.539790)),
        sidings = 12, beyond = null, compact = true, sidingCars = 12
    )
    val fangliao = Site(
        line = "tra:南迴線", english = "Fangliao Sidings", chinese = "枋寮留置線",
        junction = Geo(22.370268, 120.593767),
        yard = Yard(Geo(22.372319, 120.592807), Geo(22.374541, 120.591144)),
        sidings = 6, beyond = "枋寮", compact = true
    )
    val morinomiya = Site(
        line = "jrwest:O", english = "Morinomiya Depot", chinese = "森ノ宮支所",
        junction = Geo(34.686000, 135.534210),
        yard = Yard(Geo(34.687802, 135.534843), Geo(34.684142, 135.534810)),
        sidings = 22, beyond = null, compact = true,
        strip = Strip(banks = 2)
    )
    val torikai = Site(
        line = "tokaidoshinkansen:TK", english = "Torikai Depot", chinese = "鳥飼車輛基地",
        junction = Geo(34.773800, 135.569180),
        yard = Yard(Geo(34.776297, 135.570794), Geo(34.781961, 135.577818)),
        sidings = 8, beyond = null, compact = false, stablesFor = "新大阪", sidingCars = 16
    )
    val shinOsakaSidings = Site(
        line = "sanyoshinkansen:SYK", english = "Shin-Osaka Sidings", chinese = "新大阪引上線",
        junction = Geo(34.728692, 135.484708),
        yard = Yard(Geo(34.731337, 135.484200), Geo(34.728995, 135.477335)),
        sidings = 4, beyond = null, compact = false, stablesFor = "新大阪", sidingCars = 16
    )
    val hineno = Site(
        line = "jrwest:R", english = "Hineno Depot", chinese = "日根野支所",
        junction = Geo(34.385450, 135.325350),
        yard = Yard(Geo(34.383700, 135.324900), Geo(34.380800, 135.322050)),
        sidings = 18, beyond = null, compact = true
    )
    val amagasaki = Site(
        line = "hanshin:HS", english = "Amagasaki Depot", chinese = "尼崎車庫",
        junction = Geo(34.71728, 135.42255),
        yard = Yard(Geo(34.71655, 135.42205), Geo(34.71594, 135.42490)),
        sidings = 12, beyond = null, compact = true, sidingCars = 8, endsCountedWithIt = true
    )
    val ishiyagawa = Site(
        line = "hanshin:HS", english = "Ishiyagawa Depot", chinese = "石屋川車庫",
        junction = Geo(34.712686, 135.247397),
        yard = Yard(Geo(34.711541, 135.246633), Geo(34.710726, 135.243971)),
        sidings = 8, beyond = null, compact = true
    )
    val saidaiji = Site(
        line = "kintetsu:A", english = "Saidaiji Depot", chinese = "西大寺檢車區",
        junction = Geo(34.69220, 135.78600),
        yard = Yard(Geo(34.69010, 135.78580), Geo(34.68680, 135.78565)),
        sidings = 14, beyond = null, compact = true, stablesFor = "大阪難波"
    )
    val all = listOf(
        sanxia, danhai, muzha, neihu, ankeng, luzhu, qingpu, klrt, beitun, daliao,
        kaohsiungSouth, kaohsiungNorth, shisizhang,
        wongChukHang, siuHoWan, hashimoto, tomiai, sendai, hakataGeneral, kumamotoBefore1082, tomiaiBefore1082, oe, kamiKumamoto, urakami, hotarujaya,
        kagoshimaKotsukyoku, taniyama, kikugaoka, morinomiya, torikai, shinOsakaSidings, hineno, amagasaki, ishiyagawa, saidaiji,
        thsrNangang, thsrWuri, thsrZuoying,
        yilanBadu, yilanDepot, yilanSuaoxin,
        hualien, taitung, yuli, fangliao, chaozhou,
    )
    val onRealTracks = listOf(
        "chaozhouOnRealTracks", "ankengOnRealTracks", "daliaoOnRealTracks", "beitunOnRealTracks", "hakataGeneralOnRealTracks",
        "torikaiOnRealTracks", "kaohsiungSouthOnRealTracks", "kaohsiungNorthOnRealTracks",
        "neihuOnRealTracks", "muzhaOnRealTracks", "danhaiOnRealTracks",
        "taitungOnRealTracks", "hualienOnRealTracks",
        "sanxiaOnRealTracks",
        "hinenoOnRealTracks", "saidaijiOnRealTracks",
        "qingpuOnRealTracks", "luzhuOnRealTracks", "tomiaiOnRealTracks", "sendaiOnRealTracks",
        "klrtOnRealTracks", "shisizhangOnRealTracks", "thsrWuriOnRealTracks", "thsrZuoyingOnRealTracks", "thsrYanchaoOnRealTracks",
        "yilanDepotOnRealTracks", "yilanSuaoxinOnRealTracks",
    )
    val boughtOnRealTracks = listOf(
        "ankengOnRealTracks", "daliaoOnRealTracks", "beitunOnRealTracks", "hakataGeneralOnRealTracks",
        "neihuOnRealTracks", "muzhaOnRealTracks", "danhaiOnRealTracks", "tomiaiOnRealTracks", "hinenoOnRealTracks",
        "thsrWuriOnRealTracks", "thsrZuoyingOnRealTracks", "thsrYanchaoOnRealTracks",
    )
    val onRealTracksWithBlockSectionsOnly = setOf("內湖機廠", "木柵機廠", "淡海機廠")

    // Survey records live in separate Swift extensions. Keep the ordering here.
    class Catalog(private val survey: (String) -> Site) {
        private fun select(line: String, laid: List<Site>): List<Site> {
            val base = all.filter { it.line == line }.map { s ->
                laid.find { it.line == s.line && it.chinese == s.chinese } ?: s
            }
            return base + laid.filter { s -> s.line == line && base.none { it.chinese == s.chinese } }
        }
        fun sites(line: String, real: Boolean = false) = select(line, if (real) onRealTracks.map(survey) else emptyList())
        fun bought(line: String, real: Boolean, blockSections: Boolean = true) = select(line,
            if (real) onRealTracks.map(survey) else boughtOnRealTracks.map(survey).filter {
                blockSections || it.chinese !in onRealTracksWithBlockSectionsOnly
            })
    }

    fun rounded(v: Double) = (if (v < 0) ceil(v - 0.5) else floor(v + 0.5)).toLong()
    data class V(val x: Double, val y: Double) {
        operator fun plus(b: V) = V(x+b.x, y+b.y)
        operator fun minus(b: V) = V(x-b.x, y-b.y)
        operator fun times(k: Double) = V(x*k, y*k)
        operator fun unaryMinus() = V(-x, -y)
        val length get() = sqrt(x*x+y*y)
        val normal get() = V(-y, x)
        val unit get() = if (length > 0) V(x/length, y/length) else this
        val plan get() = V(rounded(x).toDouble(), rounded(y).toDouble())
        fun dot(b: V) = x*b.x+y*b.y
        fun cross(b: V) = x*b.y-y*b.x
        fun fraction(a: V, b: V): Double {
            val d = b-a
            return if (d.dot(d) == 0.0) 0.0 else ((this-a).dot(d)/d.dot(d)).coerceIn(0.0, 1.0)
        }
        fun distance(a: V, b: V) = (this-(a+(b-a)*fraction(a, b))).length
    }
    data class Near(val along: Double, val away: Double)
    class Path(input: List<V>) {
        val points = buildList<V> {
            for (v in input) if (isEmpty() || (last()-v).length >= 0.64) add(v)
        }
        val distances = distances(points)
        val length = distances.last()
        fun point(s: Double) = interpolate(points, distances, s)
        fun tangent(s: Double) = (point(s+25*metre)-point(s-25*metre)).unit
        fun nearest(v: V): Near {
            var best = Near(0.0, Double.POSITIVE_INFINITY)
            for (i in 0 until points.lastIndex) {
                val a = points[i]
                val b = points[i+1]
                val t = v.fraction(a, b)
                val away = (v-(a+(b-a)*t)).length
                if (away < best.away) best = Near(distances[i]+(distances[i+1]-distances[i])*t, away)
            }
            return best
        }
    }
    fun distances(points: List<V>) = points.zipWithNext().runningFold(0.0) { d, (a, b) -> d+(b-a).length }
    fun interpolate(points: List<V>, run: List<Double>, distance: Double): V {
        val s = distance.coerceIn(0.0, run.last())
        val i = run.indexOfLast { it <= s }
        if (i >= points.lastIndex) return points.last()
        return points[i]+(points[i+1]-points[i])*((s-run[i])/(run[i+1]-run[i]))
    }
    data class Coordinate(val plan: V, val z: Long)
    data class Curve(val c1: V, val c2: V)
    data class NodeAt(val piece: Int, val node: Int)
    data class PieceAt(val piece: Int, val distance: Double)
    data class LineNode(val at: NodeAt, val point: V, val height: Long, val way: V)
    data class Piece(val nodes: List<Coordinate>, val curves: List<Curve?>, val start: NodeAt?, val end: NodeAt?,
                     val distances: List<Double>, val ground: List<V>, val together: Boolean = true, val structure: String = "automatic")
    data class Depot(val name: String, val at: V, val platforms: List<PieceAt>, val length: Long, val lengths: List<Long>? = null) {
        fun length(index: Int) = lengths?.get(index) ?: length
        fun berths(train: Long): List<Pair<PieceAt, Int?>> {
            if (lengths == null) return platforms.map { it to null }
            val slots = lengths.map { if (train < 0 || it < train) 0 else ((it-train)/(train+2048)).toInt()+1 }
            return (0 until (slots.maxOrNull() ?: 0)).flatMap { slot ->
                platforms.indices.filter { slot < slots[it] }.map { platforms[it] to slot }
            }
        }
    }
    data class Layout(val pieces: List<Piece>, val depot: Depot)
    fun coordinate(point: V, height: Long) = Coordinate(point.plan, height)
    fun cubic(a: V, leaving: V, b: V, arriving: V, handle: Double) = Curve((a+leaving*handle).plan, (b-arriving*handle).plan)
    private fun geometry(a: Coordinate, b: Coordinate, curve: Curve?): TrackGeometry? {
        fun V.point() = CatalogPlanPoint(x.toLong(), y.toLong())
        fun Coordinate.world() = WorldCoordinate(plan.x.toLong(), plan.y.toLong(), z)
        val shape = if (curve == null) TrackClearanceCurve.Straight
            else TrackClearanceCurve.Cubic(curve.c1.point(), curve.c2.point())
        return TrackGeometry.of(a.world(), b.world(), shape)
    }

    fun samples(a: Coordinate, b: Coordinate, curve: Curve?) = geometry(a, b, curve)?.points.orEmpty().map {
        Coordinate(V(it.x.toDouble(), it.y.toDouble()), it.z)
    }

    // NetworkBuilding.groundCover samples the centre of each pricing interval,
    // then adds corners only when they touch a previously unseen land block.
    fun groundCover(a: Coordinate, b: Coordinate, curve: Curve?): List<V> {
        val track = geometry(a, b, curve) ?: return emptyList()
        val surveyed = mutableListOf<V>()
        var start = 0L
        while (start < track.length) {
            val end = min(track.length, start+1024)
            val point = track.location((start+end)/2).position
            surveyed.add(V(point.x.toDouble(), point.y.toDouble()))
            start = end
        }
        fun block(v: V) = v.y.toLong()/65536 to v.x.toLong()/65536
        val blocks = surveyed.mapTo(mutableSetOf(), ::block)
        val corners = mutableListOf<V>()
        val half = 512+metre
        for (point in surveyed) for (dx in listOf(-half, half)) for (dy in listOf(-half, half)) {
            val corner = point+V(dx, dy)
            if (corner.x >= 0 && corner.y >= 0 && blocks.add(block(corner))) corners.add(corner)
        }
        return surveyed+corners
    }

    class Survey(val ground: (V) -> Double, val text: (String, String) -> String,
                 val cover: (Coordinate, Coordinate, Curve?) -> List<V> = ::groundCover, val water: (V) -> Boolean = { false }) {
        fun piece(points: List<Coordinate>, curves: List<Curve?>, start: NodeAt?, end: NodeAt? = null): Piece {
            val ground = curves.indices.flatMap { i ->
                listOf(points[i].plan, points[i+1].plan) + cover(points[i], points[i+1], curves[i])
            }
            return Piece(points.toList(), curves.toList(), start, end, distances(points.map { it.plan }), ground)
        }
    }
    fun climb(distance: Double, limit: Double = grade) = max(0.0, limit*distance-1)
    fun bezier(a: V, b: V, c: V, d: V, t: Double): V {
        val u = 1-t
        return a*(u*u*u)+b*(3*u*u*t)+c*(3*u*t*t)+d*(t*t*t)
    }
    fun armLength(point: V, way: V, foot: V, lead: V) = distances((0..16).map {
        bezier(point, point+way*armHandle, foot-lead*armHandle, foot, it/16.0)
    }).last()
    fun marks(j: Double, ramp: Double = 100*metre) = listOf(j-gap-ramp, j-gap, j, j+2*armReach, j+2*armReach+gap, j+2*armReach+gap+ramp)

    /** Decision 2386: a loop of a station, from where it leaves the line to where it rejoins it. */
    data class ThroatLoop(val a: Double, val b: Double, val offset: Double, val onSecond: Boolean)

    /** Decision 2386: a station by a depot's turnouts, along the line: its whole stretch, its platforms' and its loops. */
    data class Throat(val span: ClosedRange<Double>, val platforms: ClosedRange<Double>, val loops: List<ThroatLoop>)

    /**
     * Decision 2386: those marks for a lead leaving the line at [j] on its [side] (above 0 the first track's), clear of
     * [stations]; null where they are not. At a station whose loops all lie on the other side of the line only the
     * platforms are kept clear, with a whole edge between the marks and where a loop joins the line; an end of a
     * crossover nearer than that is moved onto the loop's own, away from the switch. With [further]
     * ([Site.farCrossoverFurther]) the crossover past the switch that much further from it
     * (`marks(at:ramp:side:clearOf:further:)`).
     */
    fun marks(j: Double, ramp: Double, side: Double, stations: List<Throat>, further: Double = 0.0): List<Double>? {
        val marks = marks(j, ramp).toMutableList()
        if (further > 0) {
            for (index in 4..5) marks[index] += further
            // Nothing of a real lead is past its switch: next to the crossover.
            marks[3] = marks[4] - gap
        }
        fun meets(range: ClosedRange<Double>) = range.start <= marks.last() && marks.first() <= range.endInclusive
        for (station in stations) {
            if (!meets(station.span)) continue
            if (station.loops.isEmpty() || station.loops.any { it.onSecond != side > 0 || it.offset * side >= 0 }) return null
            val joins = station.loops.flatMap { listOf(it.a, it.b) }
            for (index in marks.indices) {
                if (index == 2 || index == 3) continue
                val mark = marks[index]
                marks[index] = joins.filter { abs(it - mark) < gap && abs(it - j) >= abs(mark - j) }.minByOrNull { abs(it - mark) } ?: mark
            }
            val margin = 16 * metre
            if (meets(station.platforms.start - margin..station.platforms.endInclusive + margin) ||
                marks.zipWithNext().any { (a, b) -> b - a < gap } ||
                marks.any { mark -> joins.any { it != mark && abs(it - mark) < gap } }
            ) return null
        }
        return marks
    }
    data class Ladder(val reach: Double, val straight: Double, val bothSides: Boolean) {
        fun offset(k: Int) = if (!bothSides) k else if (k%2 == 1) (k+1)/2 else -(k/2)
        fun parent(k: Int) = if (!bothSides) k-1 else if (k <= 2) 0 else k-2
        fun turnout(k: Int) = (if (offset(k) < 0) 2*straight else straight)+(abs(offset(k))-1)*(reach+straight)
    }
    val depotTool = Ladder(50*metre, 22*metre, false)
    val lightRail = Ladder(25*metre, 15*metre, true)
    data class Track(val lane: String, val up: Boolean)
    data class QuadLead(val piece: Int, val offset: Double)
    fun quadLead(tracks: List<Pair<Track, Double>>, depotLane: String, onFirst: Boolean, pieces: Map<Track, Int>): QuadLead? {
        val outer = (if (onFirst) tracks.maxByOrNull { it.second } else tracks.minByOrNull { it.second }) ?: return null
        if (outer.first.lane != depotLane) return null
        return QuadLead(pieces[outer.first] ?: return null, outer.second)
    }
    fun footOffset(onFirst: Boolean, quad: QuadLead? = null) = if (quad != null)
        quad.offset + (if (quad.offset >= 0) armReach else -armReach) else if (onFirst) armReach else -spacing-armReach
    fun extent(site: Site, length: Long): Pair<Double, Double> {
        val ladder = site.ladder
        val start = ((1 until site.sidings).maxOfOrNull { ladder.turnout(it)+ladder.reach } ?: ladder.straight)+margin
        return start to start+length+margin
    }

    object FanLayout {
        const val ramp = 30*metre
        const val radius = 30*metre
        const val angle = PI/6
        const val firstAfter = 8*metre
        const val firstReach = 30*metre
        const val sideGap = 16*metre
        val arcAlong = radius*sin(angle)
        val arcAcross = radius*(1-cos(angle))
        fun sides(site: Site): Pair<Int, Int> {
            val toward = (site.fan?.towardShed ?: 0).coerceIn(0, max(site.sidings-1, 0))
            return toward to max(site.sidings-1-toward, 0)
        }
        fun ladderTurnout(k: Int, g: Double) = g+arcAlong+(spacing*k-2*arcAcross)/tan(angle)
        fun lastCurve(count: Int, g: Double) = when (count) {
            0 -> g
            1 -> g+firstAfter+firstReach
            else -> ladderTurnout(count, g)+arcAlong
        }
        fun extent(site: Site, length: Long): Pair<Double, Double> {
            val (a, b) = sides(site)
            val start = maxOf(lastCurve(max(a, b), 0.0), lastCurve(min(a, b), sideGap), sideGap+firstAfter)+margin
            return start to start+length+margin
        }
        fun lead(junction: V, way: V, leads: List<V>, throat: V, yardWay: V) = buildList {
            val p = listOf(junction)+leads+listOf(throat-yardWay*(20*metre), throat)
            val tangents = p.indices.map { if (it == 0) way.unit else if (it >= p.size-2) yardWay.unit else (p[it+1]-p[it-1]).unit }
            add(junction)
            for (i in 0 until p.lastIndex) {
                val chord = (p[i+1]-p[i]).length
                val steps = max(2, ceil(chord/(4*metre)).toInt())
                for (k in 1..steps) {
                    val t = k.toDouble()/steps
                    val u = t*t
                    val v = u*t
                    add(p[i]*(2*v-3*u+1)+tangents[i]*chord*(v-2*u+t)+p[i+1]*(-2*v+3*u)+tangents[i+1]*chord*(v-u))
                }
            }
        }
    }

    /** `RealLineDepotLayout.Strip` (decision 621): a yard along the line, its sidings in banks one after another, open at both ends. */
    object StripLayout {
        const val foot = 40*metre
        const val turn = 25*metre
        const val running = foot+turn
        const val radius = 25*metre
        const val angle = 35*PI/180
        const val bankGap = 30*metre
        const val firstAfter = FanLayout.firstAfter
        const val firstReach = FanLayout.firstReach
        val arcAlong = radius*sin(angle)
        val arcAcross = radius*(1-cos(angle))
        val handle = 4.0/3*tan(angle/4)*radius
        fun counts(site: Site): List<Int> {
            val banks = max(site.strip?.banks ?: 1, 1)
            return (0 until banks).map { site.sidings/banks+(if (it < site.sidings%banks) 1 else 0) }
        }
        fun ladderTurnout(k: Int) = arcAlong+(spacing*k-2*arcAcross)/tan(angle)
        fun throat(count: Int) = when (count) {
            0 -> 0.0
            1 -> firstAfter+firstReach
            else -> max(ladderTurnout(count)+arcAlong, firstAfter+firstReach)
        }
        fun platformStart(count: Int) = throat(count)+margin
        fun bankLength(count: Int, length: Long) = 2*platformStart(count)+length
    }

    private class Bank(val count: Int, val length: Double, val origin: V, val way: V, val across: V) {
        /** Where along it, from its end on the running track, its nodes there are; the running track's own numbers. */
        val nodes = mutableMapOf<Double, Int>()
        fun at(along: Double, off: Double) = origin+way*along+across*off
    }

    /**
     * `RealLineDepotLayout.strip` (decision 621): [site]'s yard beside the second track, [second] its nodes
     * and [secondPiece] its piece, its wye off [marks]' third and fourth. `null` where it cannot stand level.
     */
    fun strip(site: Site, path: Path, j: Double, second: List<LineNode>, marks: List<Int>, first: Int, length: Long, survey: Survey,
              secondPiece: Int = 1): Layout? = with(StripLayout) {
        if (marks.size != 6 || site.sidings <= 0) return null
        val up = second[marks[2]]
        val down = second[marks[3]]
        val side = if ((up.point-path.point(j)).dot(path.tangent(j).normal) >= 0) 1.0 else -1.0
        val counts = counts(site)
        val middle = j+armReach
        val away = path.tangent(middle).normal*side
        val foot = path.point(middle)+away*(spacing+StripLayout.foot)

        // Each bank straight along the line's chord over it, its running track clear of the second track all along.
        val banks = mutableListOf<Bank>()
        var from = armReach+turn
        for (count in counts) {
            val long = bankLength(count, length)
            val a = path.point(j+from)
            val way = (path.point(j+from+long)-a).unit
            val outward = way.normal*(if (way.normal.dot(path.tangent(j+from).normal*side) >= 0) 1.0 else -1.0)
            val nearest = (0..(long/riseStep).toInt()).maxOf { (path.point(j+from+it*riseStep)-a).dot(outward) }
            banks += Bank(count, long, a+outward*(nearest+spacing+running), way, -outward)
            from += long+bankGap
        }

        val rises = listOf(up, down).map { it.height to grade*(foot-it.point).length }
        val low = rises.maxOf { it.first-it.second }
        val high = rises.minOf { it.first+it.second }
        if (low > high) return null
        val centre = banks[banks.size/2].let { it.at(it.length/2, spacing*(counts.max()+1)/2) }
        val height = rounded(survey.ground(centre).coerceIn(low, high))
        fun level(points: List<V>) = points.map { coordinate(it, height) }

        val track = mutableListOf(foot)
        val bends = mutableListOf<Curve?>()
        for ((i, bank) in banks.withIndex()) {
            val start = bank.at(0.0, 0.0)
            bends += if (i == 0) cubic(foot, away, start, bank.way, 0.55*turn)
                else banks[i-1].let { cubic(it.at(it.length, 0.0), it.way, start, bank.way, bankGap/3) }
            val alongs = sortedSetOf(0.0, bank.length)
            if (bank.count >= 1) alongs += listOf(firstAfter, bank.length-firstAfter)
            for ((number, along) in alongs.withIndex()) {
                if (number > 0) bends += null
                bank.nodes[along] = track.size
                track += bank.at(along, 0.0)
            }
        }
        val footNode = NodeAt(first, 0)
        fun arm(from: LineNode, way: V, mark: Int) = survey.piece(
            listOf(coordinate(from.point, from.height), coordinate(foot, height)),
            listOf(Curve((from.point+way*(0.55*armReach)).plan, (foot-away*(0.55*StripLayout.foot)).plan)), NodeAt(secondPiece, mark), footNode,
        )
        val pieces = mutableListOf(survey.piece(level(track), bends, null), arm(up, up.way.unit, marks[2]), arm(down, -down.way.unit, marks[3]))

        val platforms = mutableListOf<PieceAt>()
        val middles = mutableListOf<V>()
        for (bank in banks) {
            val n = bank.count
            if (n <= 0) continue
            val l = bank.length
            val w = bank.way
            val laid = mutableListOf<Triple<Piece, Int, Double>>()
            fun add(points: List<V>, curves: List<Curve?>, straight: Int, off: Double, start: NodeAt, end: NodeAt) {
                laid += Triple(survey.piece(level(points), curves, start, end), straight, off)
            }
            fun onRunning(along: Double) = NodeAt(first, bank.nodes.getValue(along))
            val out = (w*cos(angle)+bank.across*sin(angle)).unit
            val back = (w*cos(angle)-bank.across*sin(angle)).unit
            val b = firstAfter+firstReach
            val s = listOf(bank.at(firstAfter, 0.0), bank.at(b, spacing), bank.at(l-b, spacing), bank.at(l-firstAfter, 0.0))
            add(s, listOf(cubic(s[0], w, s[1], w, firstReach/2), null, cubic(s[2], w, s[3], w, firstReach/2)), 1, spacing,
                onRunning(firstAfter), onRunning(l-firstAfter))
            if (n >= 2) {
                val ladder = first+pieces.size+laid.size
                val points = mutableListOf(bank.at(0.0, 0.0), bank.at(arcAlong, arcAcross))
                val curves = mutableListOf<Curve?>(cubic(points[0], w, points[1], out, handle))
                for (k in 2..n) {
                    points += bank.at(ladderTurnout(k), spacing*k-arcAcross)
                    curves += null
                }
                val bend = ladderTurnout(n)+arcAlong
                val outer = spacing*n
                points += bank.at(bend, outer)
                curves += cubic(points[points.size-2], out, points.last(), w, handle)
                val straight = points.lastIndex
                points += bank.at(l-bend, outer)
                curves += null
                points += bank.at(l-ladderTurnout(n), outer-arcAcross)
                curves += cubic(points[points.size-2], w, points.last(), back, handle)
                for (k in n-1 downTo 2) {
                    points += bank.at(l-ladderTurnout(k), spacing*k-arcAcross)
                    curves += null
                }
                points += bank.at(l-arcAlong, arcAcross)
                curves += null
                points += bank.at(l, 0.0)
                curves += cubic(points[points.size-2], back, points.last(), w, handle)
                add(points, curves, straight, outer, onRunning(0.0), onRunning(l))
                for (k in n-1 downTo 2) {
                    val along = ladderTurnout(k)+arcAlong
                    val off = spacing*k
                    val p = listOf(points[k], bank.at(along, off), bank.at(l-along, off), points[2*n+3-k])
                    add(p, listOf(cubic(p[0], out, p[1], w, handle), null, cubic(p[2], w, p[3], back, handle)), 1, off,
                        NodeAt(ladder, k), NodeAt(ladder, 2*n+3-k))
                }
            }
            val start = platformStart(n)
            val along = mutableListOf<Pair<Double, PieceAt>>()
            for ((piece, straight, off) in laid) {
                val a = piece.nodes[straight].plan
                val way = (piece.nodes[straight+1].plan-a).unit
                along += off to PieceAt(first+pieces.size, piece.distances[straight]+(bank.at(start, off)-a).dot(way))
                middles += bank.at(start+length/2.0, off)
                pieces += piece
            }
            platforms += along.sortedBy { it.first }.map { it.second }
        }
        val station = middles.fold(V(0.0, 0.0)) { sum, v -> sum+v }*(1.0/max(middles.size, 1))
        Layout(pieces, Depot(site.name(survey.text), station.plan, platforms, length))
    }

    fun groundSamples(points: List<V>, site: Site, length: Long, back: Double, step: Double,
                      beyond: Boolean = false, throat: V? = null): List<V> {
        if (points.size != 3 || beyond && site.beyond == null) return emptyList()
        val way = (points[2]-points[1]).unit
        val fan = beyond && site.fan != null && throat != null
        val origin = (if (fan) requireNotNull(throat) else points[1])-way*back
        val along = if (fan) back+FanLayout.ramp+FanLayout.extent(site, length).second
            else back+site.ladder.straight+furthestYardShift+extent(site, length).second
        val (a, b) = FanLayout.sides(site)
        val widest = if (fan) max(a, b) else (0 until max(1, site.sidings)).maxOf { abs(site.ladder.offset(it)) }
        val n = ((widest+1)*spacing/step).toInt()+1
        return (0..(along/step).toInt()).flatMap { i -> (-n..n).map { (origin+way*(i*step)+way.normal*(it*step)).plan } }
    }

    fun lay(site: Site, points: List<V>, path: Path, j: Double, second: List<LineNode>, marks: List<Pair<Int, Int>>,
            first: Int, length: Long, survey: Survey, onFirst: Boolean = false, secondPiece: Int = 1,
            quad: QuadLead? = null, lineGrade: Double = 0.025): Layout? {
        if (marks.size != 6 || points.size != 3 || site.sidings <= 0) return null
        val arms = (2..3).map { k ->
            val index = if (onFirst || quad != null) marks[k].first else marks[k].second
            val n = second[index]
            n.copy(at = NodeAt(quad?.piece ?: if (onFirst) 0 else secondPiece, index), way = if (k == 2) n.way.unit else -n.way.unit)
        }
        val middle = j+armReach
        val foot = path.point(middle)+path.tangent(middle).normal*footOffset(onFirst, quad)
        val lead = (points[1]-foot).unit
        val (start, far) = extent(site, length)
        val platforms = points[1]+(points[2]-points[1]).unit*((start+far)/2)
        fun footHeight(limit: Double): Long? {
            val low = arms.maxOf { it.height-climb((foot-it.point).length, limit) }
            val high = arms.minOf { it.height+climb((foot-it.point).length, limit) }
            return if (low > high) null else rounded(survey.ground(foot).coerceIn(low, high))
        }
        var h = footHeight(if (site.line == "krtc:KR") min(grade, lineGrade) else grade)
        val initial = h
        if ((foot-platforms).length > depotGradeReach && (initial == null || arms.any {
                abs(initial-it.height) > lineGrade*armLength(it.point, it.way, foot, lead)
            })) h = footHeight(min(grade, lineGrade))
        val height = h ?: return null
        val node = NodeAt(first, 1)
        val pieces = arms.mapIndexed { i, n ->
            survey.piece(listOf(coordinate(n.point, n.height), coordinate(foot, height)),
                listOf(cubic(n.point, n.way, foot, lead, armHandle)), n.at, if (i == 0) null else node)
        }
        val toward = if (site.fansAwayFromLine) path.point(path.nearest(points[1]).along)-points[1] else path.tangent(j)
        val laid = yard(site, points, LineNode(node, foot, height, lead), toward, first+2, length, survey) ?: return null
        return laid.copy(pieces = pieces+laid.pieces)
    }

    fun lay(site: Site, end: LineNode, first: Int, length: Long, survey: Survey, shed: V? = null): Layout? {
        if (site.sidings <= 0) return null
        if (site.fan != null && shed != null) return fanned(site, end, shed, first, length, survey)
        val origin = end.point+end.way*site.ladder.straight
        return yard(site, listOf(end.point, origin, origin+end.way*site.ladder.reach), end, end.way, first, length, survey)
    }

    private fun yard(site: Site, points: List<V>, foot: LineNode, toward: V, first: Int, length: Long, survey: Survey): Layout? {
        val way = (points[2]-points[1]).unit
        val ladder = site.ladder
        val fan = if (way.normal.dot(toward) < 0) way.normal else -way.normal
        val (start, far) = extent(site, length)
        val range = 0 until site.sidings
        fun placed(shift: Double): Triple<V, Long, Boolean> {
            val yard = points[1]+way*shift
            val reach = climb((yard-foot.point).length)
            val ends = listOf(foot.point to yard)+range.map {
                val offset = fan*(ladder.offset(it)*spacing)
                (yard+offset) to (yard+way*far+offset)
            }
            var needed = Double.NEGATIVE_INFINITY
            for ((a, b) in ends) for (i in 0..((b-a).length/riseStep).toInt()) {
                val v = a+(b-a).unit*(i*riseStep)
                if (survey.water(v)) needed = max(needed, survey.ground(v)+waterClearance)
            }
            val h = max(survey.ground(yard), needed).coerceIn(foot.height-reach, foot.height+reach)
            return Triple(yard, rounded(h), h >= needed)
        }
        val initial = placed(0.0)
        val (yard, h) = if (initial.third) initial else (1..(furthestYardShift/riseStep).toInt()).asSequence()
            .map { placed(it*riseStep) }.firstOrNull { it.third } ?: initial
        fun at(s: Double, k: Int) = yard+way*s+fan*(ladder.offset(k)*spacing)
        val pieces = mutableListOf<Piece>()
        val platforms = mutableListOf<PieceAt>()
        val branches = mutableMapOf<Int, NodeAt>()
        for (k in range) {
            val nodes = mutableListOf<Coordinate>()
            val curves = mutableListOf<Curve?>()
            val before: Double
            val from: NodeAt
            if (k == 0) {
                before = (yard-foot.point).length
                nodes.add(coordinate(foot.point, foot.height))
                nodes.add(coordinate(yard, h))
                curves.add(cubic(foot.point, foot.way, yard, way, before/3))
                from = foot.at
            } else {
                val turnout = ladder.turnout(k)
                val branch = at(turnout, ladder.parent(k))
                val bend = at(turnout+ladder.reach, k)
                val tangent = (way*4096.0).plan
                val chord = bend.plan-branch.plan
                if (chord.length == 0.0 || tangent.dot(chord) < 0) return null
                val shift = (tangent*((chord.length/3)/tangent.length)).plan
                curves.add(Curve(branch.plan+shift, bend.plan-shift))
                from = branches[k] ?: return null
                nodes.add(coordinate(branch, h))
                nodes.add(coordinate(bend, h))
                before = (bend-branch).length-(turnout+ladder.reach)
            }
            for (child in 1 until site.sidings) if (ladder.parent(child) == k) {
                branches[child] = NodeAt(first+k, nodes.size)
                nodes.add(coordinate(at(ladder.turnout(child), k), h))
                curves.add(null)
            }
            nodes.add(coordinate(at(far, k), h))
            curves.add(null)
            pieces.add(survey.piece(nodes, curves, from))
            platforms.add(PieceAt(first+k, before+start))
        }
        val offsets = range.map(ladder::offset)
        val station = at((start+far)/2, 0)+fan*((offsets.max()+offsets.min())*spacing/2)
        return Layout(pieces, Depot(site.name(survey.text), station.plan, platforms, length))
    }

    private fun fanned(site: Site, end: LineNode, shed: V, first: Int, length: Long, survey: Survey): Layout = with(FanLayout) {
        val way = end.way.unit
        val start = end.point+way*ramp
        val toward = if ((shed-end.point).dot(way.normal) >= 0) 1.0 else -1.0
        val (a, b) = sides(site)
        val (platformStart, far) = extent(site, length)
        fun at(s: Double, x: Double) = start+way*s+way.normal*x
        val widest = (max(a, b)+1)*spacing
        var needed = Double.NEGATIVE_INFINITY
        for (i in 0..(far/riseStep).toInt()) for (j in 0..(2*widest/riseStep).toInt()) {
            val v = at(i*riseStep, -widest+j*riseStep)
            if (survey.water(v)) needed = max(needed, survey.ground(v)+waterClearance)
        }
        val h = rounded(max(survey.ground(start), needed).coerceIn(end.height-climb(ramp), end.height+climb(ramp)))
        val sides = listOf(toward to a, -toward to b).sortedByDescending { it.second }.mapIndexed { i, (sign, n) -> Triple(sign, n, i*sideGap) }
        val handle = 4.0/3*tan(angle/4)*radius
        val turnouts = sortedSetOf(0.0)
        for ((_, n, g) in sides) {
            if (n >= 1) turnouts.add(g+firstAfter)
            if (n >= 2) turnouts.add(g)
        }
        val nodes = listOf(coordinate(end.point, end.height))+(turnouts+far).map { coordinate(at(it, 0.0), h) }
        val pieces = mutableListOf(survey.piece(nodes, List(nodes.size-1) { null }, end.at))
        val platforms = mutableListOf(PieceAt(first, ramp+platformStart))
        val offsets = mutableListOf(0.0)
        fun onStraight(s: Double) = NodeAt(first, 1+turnouts.indexOf(s))
        fun siding(points: List<V>, curves: List<Curve?>, along: Double, across: Double, node: NodeAt) {
            val laid = survey.piece((points+at(far, across)).map { coordinate(it, h) }, curves+listOf(null), node)
            platforms.add(PieceAt(first+pieces.size, laid.distances[points.lastIndex]+platformStart-along))
            offsets.add(across)
            pieces.add(laid)
        }
        for ((sign, n, g) in sides) {
            if (n < 1) continue
            val s = g+firstAfter
            val t = s+firstReach
            val x = sign*spacing
            siding(listOf(at(s, 0.0), at(t, x)), listOf(cubic(at(s, 0.0), way, at(t, x), way, firstReach/2)), t, x, onStraight(s))
            if (n < 2) continue
            val out = (way*cos(angle)+way.normal*(sign*sin(angle))).unit
            val corner = at(g+arcAlong, sign*arcAcross)
            val piece = first+pieces.size
            val ladder = mutableListOf(at(g, 0.0), corner)
            val curves = mutableListOf<Curve?>(cubic(ladder[0], way, corner, out, handle))
            for (k in 2..n) {
                ladder.add(at(ladderTurnout(k, g), sign*(spacing*k-arcAcross)))
                curves.add(null)
            }
            val outer = ladderTurnout(n, g)+arcAlong
            val across = sign*spacing*n
            curves.add(cubic(ladder.last(), out, at(outer, across), way, handle))
            ladder.add(at(outer, across))
            siding(ladder, curves, outer, across, onStraight(g))
            for (k in n-1 downTo 2) {
                val along = ladderTurnout(k, g)+arcAlong
                val offset = sign*spacing*k
                siding(listOf(ladder[k], at(along, offset)), listOf(cubic(ladder[k], out, at(along, offset), way, handle)),
                    along, offset, NodeAt(piece, k))
            }
        }
        val station = at((platformStart+far)/2, (offsets.max()+offsets.min())/2)
        Layout(pieces, Depot(site.name(survey.text), station.plan, platforms, length))
    }
}
