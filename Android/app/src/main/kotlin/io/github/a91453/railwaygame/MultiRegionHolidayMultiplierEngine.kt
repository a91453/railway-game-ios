package io.github.a91453.railwaygame

/*
 * Decision 1729: decision 1527's holiday timetable multiplier (iOS
 * MultiRegionHolidayMultiplierSpec.swift and
 * MultiRegionHolidayMultiplierEngine.swift), line for line: the four regions'
 * holiday modes, the ridership matrix, the relief trains and their three caps
 * (block headway, turnback slots, spare consists), the dwell bloat and
 * recovery buffer, and the close of the service day. Whole numbers only;
 * `ceilDiv` rounds up and `/` down, so the sixteen standard cases print the
 * same strings as iOS and the audit tool.
 */

/** Where a value comes from (decision 1527). */
enum class MultiRegionHolidayValueSource(val rawValue: String) {
    EXACT_MATH("exactMath"),
    GAME_DEFAULT("gameDefault"),
}

/** The four regions whose festivals the contract knows. */
enum class MultiRegionHolidayRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    TOKYO("tokyo"),
    KANSAI("kansai"),
}

/** A holiday or special operating mode; the first two hold in every region. */
enum class MultiRegionHolidayMode(val rawValue: String) {
    WEEKDAY_NORMAL("weekdayNormal"),
    WEEKEND_REGULAR("weekendRegular"),
    TW_LUNAR_NEW_YEAR("twLunarNewYear"),
    TW_THREE_DAY_HOLIDAY("twThreeDayHoliday"),
    HK_LUNAR_NEW_YEAR_OVERNIGHT("hkLunarNewYearOvernight"),
    HK_TYPHOON_SIGNAL_8("hkTyphoonSignal8"),
    TOKYO_OBON_GOLDEN_WEEK("tokyoObonGoldenWeek"),
    TOKYO_MAJOR_EVENT_SURGE("tokyoMajorEventSurge"),
    KANSAI_SHOGATSU_FESTIVAL("kansaiShogatsuFestival"),
}

/** The kind of service a multiplier applies to. */
enum class MultiRegionHolidayServiceClass(val rawValue: String) {
    HIGH_SPEED_RAIL("highSpeedRail"),
    CONVENTIONAL_LIMITED_EXPRESS("conventionalLimitedExpress"),
    COMMUTER_LOCAL("commuterLocal"),
    URBAN_METRO("urbanMetro"),
    OPEN_AIR_LIGHT_RAIL("openAirLightRail"),
    FERRY("ferry"),
}

/** Two main tracks or one on the line a relief train would run on. */
enum class MultiRegionHolidayTrackKind(val rawValue: String) {
    DOUBLE_TRACK("doubleTrack"),
    SINGLE_TRACK("singleTrack"),
}

/** What a mode does to the end of the service day. */
enum class MultiRegionHolidayOvernightPolicy(val rawValue: String) {
    REGULAR_CLOSE("regularClose"),
    EXTEND_LAST_TRAIN("extendLastTrain"),
    OVERNIGHT_LOOP("overnightLoop"),
}

/** Which cap ends the relief trains, in the order a tie is reported. */
enum class MultiRegionHolidayBottleneck(val rawValue: String) {
    DEMAND_MET("demandMet"),
    BLOCK_HEADWAY("blockHeadway"),
    TURNBACK_SLOTS("turnbackSlots"),
    SPARE_CONSISTS("spareConsists"),
    ;

    companion object {
        fun of(rawValue: String): MultiRegionHolidayBottleneck? = entries.firstOrNull { it.rawValue == rawValue }
    }
}

data class MultiRegionHolidayConstant(
    val name: String,
    val value: Int,
    val unit: String,
    val source: MultiRegionHolidayValueSource,
)

data class MultiRegionHolidayModeRule(
    val mode: MultiRegionHolidayMode,
    /** The one region the mode belongs to, null when it holds in all four. */
    val region: MultiRegionHolidayRegion?,
    val title: String,
    val reliefQuotaPermille: Int,
    val overnightPolicy: MultiRegionHolidayOvernightPolicy,
    val lastTrainExtensionMinutes: Int,
    val source: MultiRegionHolidayValueSource,
)

data class MultiRegionHolidayCell(
    val mode: MultiRegionHolidayMode,
    val serviceClass: MultiRegionHolidayServiceClass,
    val ridershipPermille: Int,
    val serviceFloorPermille: Int,
    val source: MultiRegionHolidayValueSource,
)

data class MultiRegionHolidayClassRule(
    val serviceClass: MultiRegionHolidayServiceClass,
    val title: String,
    val recoveryFactorPermille: Int,
    val source: MultiRegionHolidayValueSource,
)

data class MultiRegionHolidayScenario(
    val id: String,
    val title: String,
    val region: MultiRegionHolidayRegion?,
    val mode: MultiRegionHolidayMode?,
)

/** The line and the day one evaluation runs on. */
data class MultiRegionHolidayCaseInput(
    val region: MultiRegionHolidayRegion,
    val mode: MultiRegionHolidayMode,
    val serviceClass: MultiRegionHolidayServiceClass,
    val trackKind: MultiRegionHolidayTrackKind,
    val signalledHeadwaySec: Int,
    val singleTrackSectionRunSec: List<Int>,
    val windowSec: Int,
    val baseTrains: Int,
    val baseLoadPermille: Int,
    val spareConsistsAvailable: Int,
    val neighborLoanConsists: Int,
    val terminalTurnbackSlots: Int,
    val affectedStops: Int,
    val lastTrainMinute: Int,
    val firstTrainMinute: Int,
)

data class MultiRegionHolidayStandardCase(
    val id: String,
    val scenario: String,
    val input: MultiRegionHolidayCaseInput,
    val expected: String,
)

data class MultiRegionHolidayServicePlan(
    val ridershipPermille: Int,
    val demandTrains: Int,
    val plannedTrains: Int,
    val requestedReliefTrains: Int,
)

data class MultiRegionHolidayReliefDecision(
    val effectiveHeadwaySec: Int,
    val headwayCap: Int,
    val turnbackCap: Int,
    val spareCap: Int,
    val granted: Int,
    val borrowed: Int,
    val unmet: Int,
    val bottleneck: MultiRegionHolidayBottleneck,
)

data class MultiRegionHolidayCloseVerdict(
    val closeMinute: Int,
    val maintenanceWindowMinutes: Int,
    val text: String,
)

/** The registry of decision 1527. */
object MultiRegionHolidayMultiplierRegistry {
    const val DECISION = 1527
    const val FORMULA_VERSION = "multi-region-holiday-multiplier-v1"

    private val EM = MultiRegionHolidayValueSource.EXACT_MATH
    private val GD = MultiRegionHolidayValueSource.GAME_DEFAULT

    val constants: List<MultiRegionHolidayConstant> = listOf(
        MultiRegionHolidayConstant("permilleDenominator", 1_000, "permille", EM),
        MultiRegionHolidayConstant("doubleTrackMinHeadwaySec", 120, "s", EM),
        MultiRegionHolidayConstant("singleTrackMinHeadwaySec", 600, "s", EM),
        MultiRegionHolidayConstant("singleTrackCrossingClearanceSec", 60, "s", GD),
        MultiRegionHolidayConstant("dwellBloatStartPermille", 1_000, "permille", EM),
        MultiRegionHolidayConstant("dwellBloatSaturationPermille", 2_200, "permille", GD),
        MultiRegionHolidayConstant("dwellBloatMinSec", 15, "s", GD),
        MultiRegionHolidayConstant("dwellBloatMaxSec", 90, "s", GD),
        MultiRegionHolidayConstant("minimumMaintenanceWindowMinutes", 240, "min", GD),
        MultiRegionHolidayConstant("secondsPerMinute", 60, "s", EM),
        MultiRegionHolidayConstant("minutesPerDay", 1_440, "min", EM),
    )

    val modes: List<MultiRegionHolidayModeRule> = run {
        val p = MultiRegionHolidayOvernightPolicy.REGULAR_CLOSE
        val ext = MultiRegionHolidayOvernightPolicy.EXTEND_LAST_TRAIN
        val loop = MultiRegionHolidayOvernightPolicy.OVERNIGHT_LOOP
        listOf(
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.WEEKDAY_NORMAL, null, "平日基準", 1_000, p, 0, EM),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.WEEKEND_REGULAR, null, "一般週末", 500, p, 0, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayRegion.TAIWAN, "台灣春節返鄉尖峰", 1_000, ext, 30, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY, MultiRegionHolidayRegion.TAIWAN, "台灣中秋與三天連假", 800, p, 0, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT, MultiRegionHolidayRegion.HONG_KONG, "香港除夕通宵", 800, loop, 0, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayRegion.HONG_KONG, "香港八號風球", 0, p, 0, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK, MultiRegionHolidayRegion.TOKYO, "東京黃金週與盂蘭盆歸省", 1_000, p, 0, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE, MultiRegionHolidayRegion.TOKYO, "東京大型展會與花火大會", 1_000, ext, 45, GD),
            MultiRegionHolidayModeRule(MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL, MultiRegionHolidayRegion.KANSAI, "關西正月參拜與祇園祭", 900, loop, 0, GD),
        )
    }

    val classes: List<MultiRegionHolidayClassRule> = listOf(
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, "高鐵／新幹線", 1_200, GD),
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS, "台鐵幹線／在來線特急", 1_000, GD),
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.COMMUTER_LOCAL, "通勤區間車／在來線普通", 800, GD),
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.URBAN_METRO, "地下鐵／港鐵地底段", 700, GD),
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.OPEN_AIR_LIGHT_RAIL, "露天輕鐵／新交通", 600, GD),
        MultiRegionHolidayClassRule(MultiRegionHolidayServiceClass.FERRY, "渡輪", 1_000, GD),
    )

    /**
     * Nine modes by six classes, in mode order then class order: each row
     * the ridership and the service floor of the six classes.
     */
    private val matrix: List<Pair<MultiRegionHolidayMode, IntArray>> = listOf(
        MultiRegionHolidayMode.WEEKDAY_NORMAL to intArrayOf(1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000, 1_000),
        MultiRegionHolidayMode.WEEKEND_REGULAR to intArrayOf(1_150, 1_000, 1_100, 1_000, 700, 700, 850, 800, 900, 800, 1_200, 1_000),
        MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR to intArrayOf(1_650, 1_000, 1_650, 1_000, 820, 800, 780, 750, 800, 750, 1_300, 1_000),
        MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY to intArrayOf(1_400, 1_000, 1_350, 1_000, 850, 800, 900, 800, 950, 800, 1_250, 1_000),
        MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT to intArrayOf(1_100, 1_000, 1_000, 1_000, 1_000, 1_000, 1_450, 1_000, 1_200, 1_000, 1_300, 1_000),
        MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8 to intArrayOf(400, 500, 400, 500, 400, 500, 450, 600, 0, 0, 0, 0),
        MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK to intArrayOf(1_550, 1_000, 1_300, 1_000, 750, 700, 800, 750, 900, 800, 1_100, 1_000),
        MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE to intArrayOf(1_000, 1_000, 1_000, 1_000, 1_100, 1_000, 2_200, 1_000, 1_500, 1_000, 1_300, 1_000),
        MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL to intArrayOf(1_350, 1_000, 1_300, 1_000, 1_150, 1_000, 1_200, 1_000, 1_000, 1_000, 1_000, 1_000),
    )

    val cells: List<MultiRegionHolidayCell> = matrix.flatMap { (mode, row) ->
        MultiRegionHolidayServiceClass.entries.mapIndexed { i, serviceClass ->
            MultiRegionHolidayCell(
                mode, serviceClass, row[2 * i], row[2 * i + 1],
                if (mode == MultiRegionHolidayMode.WEEKDAY_NORMAL) EM else GD,
            )
        }
    }

    val scenarios: List<MultiRegionHolidayScenario> = listOf(
        MultiRegionHolidayScenario("S01", "台灣春節台鐵東部幹線加開受單線間隔封頂", MultiRegionHolidayRegion.TAIWAN, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR),
        MultiRegionHolidayScenario("S02", "台灣高鐵連假 12 車編組備車極限", MultiRegionHolidayRegion.TAIWAN, MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY),
        MultiRegionHolidayScenario("S03", "台灣春節高鐵返鄉加班全數滿足", MultiRegionHolidayRegion.TAIWAN, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR),
        MultiRegionHolidayScenario("S04", "台灣春節通勤區間車減班", MultiRegionHolidayRegion.TAIWAN, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR),
        MultiRegionHolidayScenario("S05", "香港八號風球露天輕鐵與渡輪停駛", MultiRegionHolidayRegion.HONG_KONG, MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8),
        MultiRegionHolidayScenario("S06", "香港八號風球港鐵地底段縮班保底", MultiRegionHolidayRegion.HONG_KONG, MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8),
        MultiRegionHolidayScenario("S07", "香港除夕通宵接續清晨首班", MultiRegionHolidayRegion.HONG_KONG, MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT),
        MultiRegionHolidayScenario("S08", "東京大型展會單廊道 2,200‰ 湧入與直通折返上限", MultiRegionHolidayRegion.TOKYO, MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE),
        MultiRegionHolidayScenario("S09", "東京黃金週新幹線加班受閉塞間隔封頂", MultiRegionHolidayRegion.TOKYO, MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK),
        MultiRegionHolidayScenario("S10", "關西正月參拜備車不足由鄰廠補齊", MultiRegionHolidayRegion.KANSAI, MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL),
        MultiRegionHolidayScenario("S11", "關西正月參拜鄰廠也不足而截班", MultiRegionHolidayRegion.KANSAI, MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL),
        MultiRegionHolidayScenario("S12", "平日與一般週末基準", null, null),
    )

    /** 花東線 single-track sections (decision 1510's local run times, 吉安 to 東竹). */
    val eastCorridorSingleSectionsSec: List<Int> = listOf(1_080, 1_200, 720, 1_320, 1_440, 900)

    @Suppress("LongParameterList")
    private fun case(
        id: String, scenario: String, region: MultiRegionHolidayRegion, mode: MultiRegionHolidayMode,
        serviceClass: MultiRegionHolidayServiceClass, headway: Int, sections: List<Int>, window: Int,
        base: Int, load: Int, spare: Int, loan: Int, turnback: Int, stops: Int, last: Int, first: Int, expected: String,
    ) = MultiRegionHolidayStandardCase(
        id, scenario,
        MultiRegionHolidayCaseInput(
            region, mode, serviceClass,
            if (sections.isEmpty()) MultiRegionHolidayTrackKind.DOUBLE_TRACK else MultiRegionHolidayTrackKind.SINGLE_TRACK,
            headway, sections, window, base, load, spare, loan, turnback, stops, last, first,
        ),
        expected,
    )

    val standardCases: List<MultiRegionHolidayStandardCase> = run {
        val tw = MultiRegionHolidayRegion.TAIWAN
        val hk = MultiRegionHolidayRegion.HONG_KONG
        val tk = MultiRegionHolidayRegion.TOKYO
        val ks = MultiRegionHolidayRegion.KANSAI
        val east = eastCorridorSingleSectionsSec
        listOf(
            case("C01", "S12", tw, MultiRegionHolidayMode.WEEKDAY_NORMAL, MultiRegionHolidayServiceClass.COMMUTER_LOCAL, 180, emptyList(), 3_600, 12, 900, 2, 0, 2, 10, 1_440, 330,
                "weekdayNormal/commuterLocal ridership=1000 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=8@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=900 dwell=+0s buffer=0min close=regularClose@24:00 window=330"),
            case("C02", "S12", ks, MultiRegionHolidayMode.WEEKEND_REGULAR, MultiRegionHolidayServiceClass.COMMUTER_LOCAL, 150, emptyList(), 3_600, 10, 950, 2, 0, 2, 10, 1_470, 300,
                "weekendRegular/commuterLocal ridership=700 planned=7 requested=0 granted=0 bottleneck=demandMet headwayCap=17@150s turnback=2 spare=2+0 borrowed=0 unmet=0 load=950 dwell=+0s buffer=0min close=regularClose@24:30 window=270"),
            case("C03", "S01", tw, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS, 0, east, 21_600, 5, 950, 6, 0, 4, 8, 1_380, 300,
                "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=6+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327"),
            case("C04", "S01", tw, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS, 0, east, 21_600, 5, 950, 1, 0, 4, 8, 1_380, 300,
                "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=1 bottleneck=spareConsists headwayCap=2@3000s turnback=4 spare=1+0 borrowed=0 unmet=3 load=1307 dwell=+34s buffer=5min close=lateClose@23:35(+35) window=325"),
            case("C05", "S02", tw, MultiRegionHolidayMode.TW_THREE_DAY_HOLIDAY, MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, 240, emptyList(), 3_600, 8, 900, 3, 0, 6, 6, 1_440, 360,
                "twThreeDayHoliday/highSpeedRail ridership=1400 planned=8 requested=4 granted=3 bottleneck=spareConsists headwayCap=7@240s turnback=6 spare=3+0 borrowed=0 unmet=1 load=917 dwell=+0s buffer=0min close=regularClose@24:00 window=360"),
            case("C06", "S03", tw, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, 240, emptyList(), 3_600, 8, 900, 8, 0, 6, 6, 1_440, 360,
                "twLunarNewYear/highSpeedRail ridership=1650 planned=8 requested=6 granted=6 bottleneck=demandMet headwayCap=7@240s turnback=6 spare=8+0 borrowed=0 unmet=0 load=849 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=330"),
            case("C07", "S04", tw, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.COMMUTER_LOCAL, 180, emptyList(), 3_600, 12, 900, 2, 0, 2, 10, 1_440, 330,
                "twLunarNewYear/commuterLocal ridership=820 planned=10 requested=0 granted=0 bottleneck=demandMet headwayCap=10@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=886 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=300"),
            case("C08", "S05", hk, MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayServiceClass.OPEN_AIR_LIGHT_RAIL, 180, emptyList(), 3_600, 15, 2_000, 30, 10, 30, 20, 1_470, 330,
                "hkTyphoonSignal8/openAirLightRail suspended ridership=0 planned=0 granted=0 close=suspended"),
            case("C09", "S05", hk, MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayServiceClass.FERRY, 600, emptyList(), 3_600, 4, 1_200, 3, 0, 3, 2, 1_410, 390,
                "hkTyphoonSignal8/ferry suspended ridership=0 planned=0 granted=0 close=suspended"),
            case("C10", "S06", hk, MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayServiceClass.URBAN_METRO, 120, emptyList(), 3_600, 20, 800, 4, 0, 8, 12, 1_500, 360,
                "hkTyphoonSignal8/urbanMetro ridership=450 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=18@120s turnback=8 spare=4+0 borrowed=0 unmet=0 load=600 dwell=+0s buffer=0min close=regularClose@25:00 window=300"),
            case("C11", "S07", hk, MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT, MultiRegionHolidayServiceClass.URBAN_METRO, 120, emptyList(), 3_600, 24, 850, 4, 0, 8, 12, 1_500, 360,
                "hkLunarNewYearOvernight/urbanMetro ridership=1450 planned=24 requested=9 granted=4 bottleneck=spareConsists headwayCap=6@120s turnback=8 spare=4+0 borrowed=0 unmet=5 load=1057 dwell=+18s buffer=3min close=overnightLoop@30:00 window=0"),
            case("C12", "S08", tk, MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE, MultiRegionHolidayServiceClass.URBAN_METRO, 180, emptyList(), 3_600, 12, 900, 10, 0, 3, 6, 1_470, 300,
                "tokyoMajorEventSurge/urbanMetro ridership=2200 planned=12 requested=15 granted=3 bottleneck=turnbackSlots headwayCap=8@180s turnback=3 spare=10+0 borrowed=0 unmet=12 load=1584 dwell=+51s buffer=4min close=lateCloseCapped@25:00(+30/49) window=240"),
            case("C13", "S09", tk, MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK, MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, 210, emptyList(), 3_600, 15, 900, 6, 0, 4, 4, 1_440, 360,
                "tokyoObonGoldenWeek/highSpeedRail ridership=1550 planned=15 requested=9 granted=2 bottleneck=blockHeadway headwayCap=2@210s turnback=4 spare=6+0 borrowed=0 unmet=7 load=1231 dwell=+29s buffer=3min close=lateClose@24:03(+3) window=357"),
            case("C14", "S10", ks, MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL, MultiRegionHolidayServiceClass.COMMUTER_LOCAL, 150, emptyList(), 3_600, 14, 950, 1, 2, 4, 10, 1_470, 300,
                "kansaiShogatsuFestival/commuterLocal ridership=1150 planned=14 requested=3 granted=3 bottleneck=demandMet headwayCap=10@150s turnback=4 spare=1+2 borrowed=2 unmet=0 load=900 dwell=+0s buffer=0min close=overnightLoop@29:00 window=0"),
            case("C15", "S11", ks, MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL, MultiRegionHolidayServiceClass.URBAN_METRO, 150, emptyList(), 3_600, 16, 950, 1, 1, 4, 10, 1_470, 300,
                "kansaiShogatsuFestival/urbanMetro ridership=1200 planned=16 requested=4 granted=2 bottleneck=spareConsists headwayCap=8@150s turnback=4 spare=1+1 borrowed=1 unmet=2 load=1014 dwell=+15s buffer=2min close=overnightLoop@29:00 window=0"),
            case("C16", "S01", tw, MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS, 0, east, 21_600, 5, 950, 2, 0, 4, 8, 1_380, 300,
                "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=2+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327"),
        )
    }

    fun constant(name: String): Int = constants.firstOrNull { it.name == name }?.value ?: 0

    fun modeRule(mode: MultiRegionHolidayMode): MultiRegionHolidayModeRule? = modes.firstOrNull { it.mode == mode }

    fun cell(mode: MultiRegionHolidayMode, serviceClass: MultiRegionHolidayServiceClass): MultiRegionHolidayCell? =
        cells.firstOrNull { it.mode == mode && it.serviceClass == serviceClass }

    fun classRule(serviceClass: MultiRegionHolidayServiceClass): MultiRegionHolidayClassRule? =
        classes.firstOrNull { it.serviceClass == serviceClass }
}

/** The decision 1527 engine. */
object MultiRegionHolidayMultiplierEngine {
    const val FORMULA_VERSION = "multi-region-holiday-multiplier-v1"

    private val R = MultiRegionHolidayMultiplierRegistry

    fun ceilDiv(numerator: Int, denominator: Int): Int = ceilDiv(numerator.toLong(), denominator.toLong())

    /** Decision 2609: products of counts and per-milles outgrow 32 bits; what is past an `Int` is the largest one. */
    fun ceilDiv(numerator: Long, denominator: Long): Int =
        ((numerator + denominator - 1) / denominator).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()

    // 1. Multipliers

    /** Whether the mode can be used in the region. */
    fun modeApplies(mode: MultiRegionHolidayMode, region: MultiRegionHolidayRegion): Boolean {
        val rule = R.modeRule(mode) ?: return false
        return rule.region == null || rule.region == region
    }

    /** The service a mode leaves before relief trains. */
    fun servicePlan(baseTrains: Int, cell: MultiRegionHolidayCell, quotaPermille: Int): MultiRegionHolidayServicePlan {
        val denominator = R.constant("permilleDenominator").toLong()
        val demand = ceilDiv(baseTrains.toLong() * cell.ridershipPermille, denominator)
        val floor = ceilDiv(baseTrains.toLong() * cell.serviceFloorPermille, denominator)
        val planned = minOf(baseTrains, maxOf(demand, floor))
        val surplus = maxOf(0, demand - baseTrains)
        val requested = ceilDiv(surplus.toLong() * quotaPermille, denominator)
        return MultiRegionHolidayServicePlan(cell.ridershipPermille, demand, planned, requested)
    }

    // 2. Relief trains and the three caps

    /** The shortest safe headway one way. */
    fun effectiveHeadwaySec(input: MultiRegionHolidayCaseInput): Int = when (input.trackKind) {
        MultiRegionHolidayTrackKind.DOUBLE_TRACK ->
            maxOf(R.constant("doubleTrackMinHeadwaySec"), input.signalledHeadwaySec)
        MultiRegionHolidayTrackKind.SINGLE_TRACK -> {
            val critical = input.singleTrackSectionRunSec.maxOrNull() ?: 0
            val clearance = R.constant("singleTrackCrossingClearanceSec")
            maxOf(R.constant("singleTrackMinHeadwaySec"), 2 * (critical + clearance))
        }
    }

    /** Relief trains granted: the least of the request and the three caps. */
    fun reliefDecision(input: MultiRegionHolidayCaseInput, plannedTrains: Int, requested: Int): MultiRegionHolidayReliefDecision {
        val headway = effectiveHeadwaySec(input)
        val headwayCap = maxOf(0, input.windowSec / headway - plannedTrains)
        val turnbackCap = input.terminalTurnbackSlots
        val spareCap = input.spareConsistsAvailable + input.neighborLoanConsists
        val granted = minOf(requested, headwayCap, turnbackCap, spareCap)
        val bottleneck = when (granted) {
            requested -> MultiRegionHolidayBottleneck.DEMAND_MET
            headwayCap -> MultiRegionHolidayBottleneck.BLOCK_HEADWAY
            turnbackCap -> MultiRegionHolidayBottleneck.TURNBACK_SLOTS
            else -> MultiRegionHolidayBottleneck.SPARE_CONSISTS
        }
        return MultiRegionHolidayReliefDecision(
            effectiveHeadwaySec = headway, headwayCap = headwayCap, turnbackCap = turnbackCap,
            spareCap = spareCap, granted = granted,
            borrowed = maxOf(0, granted - input.spareConsistsAvailable),
            unmet = requested - granted, bottleneck = bottleneck,
        )
    }

    // 3. Dwell bloat and recovery buffer

    fun loadPermille(baseTrains: Int, baseLoadPermille: Int, ridershipPermille: Int, trainsRunning: Int): Int {
        if (trainsRunning <= 0) return 0
        val denominator = R.constant("permilleDenominator")
        return ceilDiv(baseTrains.toLong() * baseLoadPermille * ridershipPermille, trainsRunning.toLong() * denominator)
    }

    fun extraDwellSeconds(loadPermille: Int): Int {
        val start = R.constant("dwellBloatStartPermille")
        if (loadPermille <= start) return 0
        val saturation = R.constant("dwellBloatSaturationPermille")
        val low = R.constant("dwellBloatMinSec")
        val high = R.constant("dwellBloatMaxSec")
        return minOf(high.toLong(), low + (loadPermille - start).toLong() * (high - low) / (saturation - start)).toInt()
    }

    fun recoveryBufferMinutes(extraDwellSec: Int, affectedStops: Int, serviceClass: MultiRegionHolidayServiceClass): Int {
        val factor = R.classRule(serviceClass)?.recoveryFactorPermille ?: 0
        val perMinute = R.constant("secondsPerMinute") * R.constant("permilleDenominator")
        return ceilDiv(extraDwellSec.toLong() * affectedStops * factor, perMinute.toLong())
    }

    // 4. Close of the service day

    /** `HH:MM` of a service-day minute, hours past 24 kept (25:30). */
    fun clock(minute: Int): String {
        val hours = minute / 60
        val minutes = minute % 60
        return (if (hours < 10) "0" else "") + hours + ":" + (if (minutes < 10) "0" else "") + minutes
    }

    fun closeVerdict(
        input: MultiRegionHolidayCaseInput,
        rule: MultiRegionHolidayModeRule,
        bufferMinutes: Int,
    ): MultiRegionHolidayCloseVerdict {
        val nextFirst = R.constant("minutesPerDay") + input.firstTrainMinute
        if (rule.overnightPolicy == MultiRegionHolidayOvernightPolicy.OVERNIGHT_LOOP) {
            return MultiRegionHolidayCloseVerdict(nextFirst, 0, "overnightLoop@" + clock(nextFirst))
        }
        val extensionMinutes =
            if (rule.overnightPolicy == MultiRegionHolidayOvernightPolicy.EXTEND_LAST_TRAIN) rule.lastTrainExtensionMinutes else 0
        val wanted = extensionMinutes + bufferMinutes
        val latest = nextFirst - R.constant("minimumMaintenanceWindowMinutes")
        val close = minOf(input.lastTrainMinute + wanted, maxOf(input.lastTrainMinute, latest))
        val applied = close - input.lastTrainMinute
        val text = when {
            wanted == 0 -> "regularClose@" + clock(close)
            applied == wanted -> "lateClose@" + clock(close) + "(+" + applied + ")"
            else -> "lateCloseCapped@" + clock(close) + "(+" + applied + "/" + wanted + ")"
        }
        return MultiRegionHolidayCloseVerdict(close, nextFirst - close, text)
    }

    // Evaluation

    /** The first thing wrong with an input, null when it can be evaluated. */
    fun inputIssue(input: MultiRegionHolidayCaseInput): String? {
        if (input.baseTrains <= 0) return "baseTrains"
        if (input.windowSec <= 0) return "windowSec"
        if (input.baseLoadPermille < 0) return "baseLoadPermille"
        if (input.spareConsistsAvailable < 0 || input.neighborLoanConsists < 0) return "spareConsists"
        if (input.terminalTurnbackSlots < 0) return "terminalTurnbackSlots"
        if (input.affectedStops < 0) return "affectedStops"
        when (input.trackKind) {
            MultiRegionHolidayTrackKind.DOUBLE_TRACK ->
                if (input.signalledHeadwaySec <= 0 || input.singleTrackSectionRunSec.isNotEmpty()) return "trackKind"
            MultiRegionHolidayTrackKind.SINGLE_TRACK ->
                if (input.singleTrackSectionRunSec.isEmpty() || input.singleTrackSectionRunSec.any { it <= 0 }) return "trackKind"
        }
        val day = R.constant("minutesPerDay")
        if (input.lastTrainMinute < 0 || input.lastTrainMinute >= 2 * day) return "lastTrainMinute"
        if (input.firstTrainMinute < 0 || input.firstTrainMinute >= day) return "firstTrainMinute"
        return null
    }

    /** One evaluation as the standard cases print it. */
    fun evaluate(input: MultiRegionHolidayCaseInput): String {
        val head = input.mode.rawValue + "/" + input.serviceClass.rawValue
        inputIssue(input)?.let { return "invalidInput($it)" }
        val rule = R.modeRule(input.mode)
        val cell = R.cell(input.mode, input.serviceClass)
        if (!modeApplies(input.mode, input.region) || rule == null || cell == null) {
            return "regionMismatch(" + input.mode.rawValue + "@" + input.region.rawValue + ")"
        }
        if (cell.ridershipPermille == 0) {
            return "$head suspended ridership=0 planned=0 granted=0 close=suspended"
        }
        val plan = servicePlan(input.baseTrains, cell, rule.reliefQuotaPermille)
        val relief = reliefDecision(input, plan.plannedTrains, plan.requestedReliefTrains)
        val load = loadPermille(input.baseTrains, input.baseLoadPermille, plan.ridershipPermille, plan.plannedTrains + relief.granted)
        val dwell = extraDwellSeconds(load)
        val buffer = recoveryBufferMinutes(dwell, input.affectedStops, input.serviceClass)
        val close = closeVerdict(input, rule, buffer)
        return listOf(
            head,
            "ridership=${plan.ridershipPermille}",
            "planned=${plan.plannedTrains}",
            "requested=${plan.requestedReliefTrains}",
            "granted=${relief.granted}",
            "bottleneck=${relief.bottleneck.rawValue}",
            "headwayCap=${relief.headwayCap}@${relief.effectiveHeadwaySec}s",
            "turnback=${relief.turnbackCap}",
            "spare=${input.spareConsistsAvailable}+${input.neighborLoanConsists}",
            "borrowed=${relief.borrowed}",
            "unmet=${relief.unmet}",
            "load=$load",
            "dwell=+${dwell}s",
            "buffer=${buffer}min",
            "close=${close.text}",
            "window=${close.maintenanceWindowMinutes}",
        ).joinToString(" ")
    }

    /** The standard cases whose output differs from the registry, with what the engine prints. */
    fun selfCheck(): List<String> = R.standardCases.mapNotNull { standard ->
        val actual = evaluate(standard.input)
        if (actual == standard.expected) null else standard.id + ": " + actual
    }
}
