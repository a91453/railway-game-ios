package io.github.a91453.railwaygame

/*
 * Decision 1729: iOS decision 1578's corridor pricing contract
 * (`HSRAirCompetitionPricingSpec.swift`, `HSRAirCompetitionPricingEngine.swift`)
 * in pure Kotlin. A long-distance rail fare is a distance-tapered base fare
 * plus, for the limited express and high-speed tiers, a tapered express
 * surcharge times the stopping pattern's per-mille; a corridor shares its
 * travellers with flights (or a parallel line) by the ratio of the two
 * generalised journey times; a fare above what riders tolerate moves them to
 * the rival or keeps them at home; an average delay weighs 3.01 times in the
 * time a traveller feels.
 *
 * Whole numbers only, all `Long` as Swift's 64-bit `Int`: distances in
 * kilometres, fares in the contract's own fare units, minutes, per-mille and
 * basis points. Every division has non-negative operands, so it rounds down
 * as Swift does; the 28 pinned signatures and their FNV-1a digest match.
 */

/** The four fare groups of rail service. */
enum class HSRAirCompetitionPricingRailTier(val raw: String) {
    /** Local and regional stopping trains (普通、區間). */
    COMMUTER_LOCAL("commuterLocal"),

    /** Rapid and special rapid trains (快速、新快速). */
    RAPID_REGIONAL("rapidRegional"),

    /** Conventional-line limited expresses (在來線特急、自強號), with an express charge. */
    LIMITED_EXPRESS("limitedExpress"),

    /** High-speed lines (高鐵、新幹線), with an express charge by stopping pattern. */
    HIGH_SPEED_SHINKANSEN("highSpeedShinkansen"),
}

/** How often a train stops; only the high-speed tier offers more than one. */
enum class HSRAirCompetitionPricingServicePattern(val raw: String) {
    ALL_STOP("allStop"),
    SEMI_FAST("semiFast"),
    SUPER_EXPRESS("superExpress"),
}

/** Which part of a rail fare a bracket prices. */
enum class HSRAirCompetitionPricingFarePart(val raw: String) { BASE("base"), SURCHARGE("surcharge") }

/** What the rail corridor competes with. */
enum class HSRAirCompetitionPricingRivalMode(val raw: String) { DOMESTIC_AIR("domesticAir"), PARALLEL_RAIL("parallelRail") }

/** Where a value comes from. */
enum class HSRAirCompetitionPricingProvenanceKind { PUBLIC_FACT, EXACT_MATH, GAME_DEFAULT }

/** Why a corridor cannot be priced. */
enum class HSRAirCompetitionPricingRejection(val raw: String) {
    DISTANCE_OUT_OF_RANGE("distanceOutOfRange"),
    PATTERN_NOT_OFFERED("patternNotOffered"),
    RIVAL_NOT_OFFERED("rivalNotOffered"),
    INVALID_MINUTES("invalidMinutes"),
    INVALID_FARE("invalidFare"),
    INVALID_PERMILLE("invalidPermille"),
    INVALID_TRIPS("invalidTrips"),
}

/** Global constants of the contract. */
object HSRAirCompetitionPricingConstants {
    const val PERMILLE_DENOMINATOR = 1_000L
    const val BPS_TOTAL = 10_000L
    const val BRACKET_KM = 100L
    const val FARE_ROUNDING_UNITS = 10L
    const val DELAY_WEIGHT_PERMILLE = 3_010L
    const val AIR_ACCESS_MINUTES = 95L
    const val AIR_TAXI_MINUTES = 25L
    const val AIR_CRUISE_KM_PER_HOUR = 750L
    const val AIR_MINIMUM_KM = 150L
    const val AIR_BASE_FARE = 8_000L
    const val MAX_KM = 3_000L
    const val MAX_MINUTES = 2_000L
    const val MAX_FARE = 10_000_000L
    const val MAX_DAILY_TRIPS = 10_000_000L
    const val FARE_TOLERANCE_PERMILLE = 1_150L
    const val PUNCTUAL_DELAY_MINUTES = 1L
    const val PUNCTUAL_BONUS_PERMILLE = 100L
    const val TOLERANCE_PER_PENALTY_MINUTE_PERMILLE = 5L
    const val TOLERANCE_FLOOR_PERMILLE = 600L
    const val SHARE_SHIFT_BPS_PER_PERMILLE = 8L
    const val MAX_DEMAND_SUPPRESSION_PERMILLE = 400L
    const val SUPPRESSION_DIVISOR = 2L
    const val TYPHOON_DIVERT_PERMILLE = 800L
    const val SATISFACTION_BASE_PERMILLE = 900L
    const val SATISFACTION_PUNCTUAL_BONUS_PERMILLE = 100L
    const val SATISFACTION_PER_PENALTY_MINUTE_PERMILLE = 8L
    const val SATISFACTION_EXCESS_DIVISOR = 2L
}

data class HSRAirCompetitionPricingTierRule(
    val tier: HSRAirCompetitionPricingRailTier,
    val minimumBaseFare: Long,
    val minimumSurcharge: Long,
    val stationAccessMinutes: Long,
    val maxKm: Long,
)

data class HSRAirCompetitionPricingPatternRule(
    val tier: HSRAirCompetitionPricingRailTier,
    val pattern: HSRAirCompetitionPricingServicePattern,
    val averageKmPerHour: Long,
    val surchargePermille: Long,
)

data class HSRAirCompetitionPricingFareBracket(
    val tier: HSRAirCompetitionPricingRailTier,
    val part: HSRAirCompetitionPricingFarePart,
    val upToKm: Long,
    val unitsPer100Km: Long,
)

data class HSRAirCompetitionPricingAirFareBracket(val upToKm: Long, val unitsPer100Km: Long)

data class HSRAirCompetitionPricingSharePoint(val ratioPermille: Long, val railBps: Long)

data class HSRAirCompetitionPricingProvenance(val key: String, val kind: HSRAirCompetitionPricingProvenanceKind, val note: String)

/** One corridor to price: a rail service against its rival on one day. */
data class HSRAirCompetitionPricingCase(
    val id: String,
    val title: String,
    val tier: HSRAirCompetitionPricingRailTier,
    val pattern: HSRAirCompetitionPricingServicePattern,
    val rival: HSRAirCompetitionPricingRivalMode,
    val rivalTier: HSRAirCompetitionPricingRailTier?,
    val rivalPattern: HSRAirCompetitionPricingServicePattern?,
    val km: Long,
    /** Time on the train; 0 works it out from the pattern's average speed. */
    val railInVehicleMinutes: Long,
    val rivalInVehicleMinutes: Long,
    val railDelayMinutes: Long,
    val rivalDelayMinutes: Long,
    /** The fare the rail line asks; 0 asks the reference fare. */
    val railFare: Long,
    val rivalFare: Long,
    val rivalCancelPermille: Long,
    val dailyTrips: Long,
    /** The pinned signature. */
    val expected: String,
)

/** Every table of the contract. */
data class HSRAirCompetitionPricingRegistry(
    val tierRules: List<HSRAirCompetitionPricingTierRule>,
    val patternRules: List<HSRAirCompetitionPricingPatternRule>,
    val fareBrackets: List<HSRAirCompetitionPricingFareBracket>,
    val airFareBrackets: List<HSRAirCompetitionPricingAirFareBracket>,
    val sharePoints: List<HSRAirCompetitionPricingSharePoint>,
    val provenance: List<HSRAirCompetitionPricingProvenance>,
) {
    fun tierRule(tier: HSRAirCompetitionPricingRailTier): HSRAirCompetitionPricingTierRule? =
        tierRules.firstOrNull { it.tier == tier }

    fun patternRule(
        tier: HSRAirCompetitionPricingRailTier,
        pattern: HSRAirCompetitionPricingServicePattern,
    ): HSRAirCompetitionPricingPatternRule? = patternRules.firstOrNull { it.tier == tier && it.pattern == pattern }

    fun brackets(tier: HSRAirCompetitionPricingRailTier, part: HSRAirCompetitionPricingFarePart): List<HSRAirCompetitionPricingFareBracket> =
        fareBrackets.filter { it.tier == tier && it.part == part }

    /** The game defaults still to be checked against a source. */
    val pendingAssumptions: List<String>
        get() = provenance.filter { it.kind == HSRAirCompetitionPricingProvenanceKind.GAME_DEFAULT }.map { it.key }

    companion object {
        private val L = HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL
        private val R = HSRAirCompetitionPricingRailTier.RAPID_REGIONAL
        private val X = HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS
        private val H = HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN
        private val ALL = HSRAirCompetitionPricingServicePattern.ALL_STOP
        private val SEMI = HSRAirCompetitionPricingServicePattern.SEMI_FAST
        private val SUPER = HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS
        private val BASE = HSRAirCompetitionPricingFarePart.BASE
        private val SUR = HSRAirCompetitionPricingFarePart.SURCHARGE
        private val AIR = HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR
        private val PARALLEL = HSRAirCompetitionPricingRivalMode.PARALLEL_RAIL
        private val FACT = HSRAirCompetitionPricingProvenanceKind.PUBLIC_FACT
        private val MATH = HSRAirCompetitionPricingProvenanceKind.EXACT_MATH
        private val GAME = HSRAirCompetitionPricingProvenanceKind.GAME_DEFAULT

        val standard = HSRAirCompetitionPricingRegistry(
            tierRules = listOf(
                HSRAirCompetitionPricingTierRule(L, 150, 0, 8, 150),
                HSRAirCompetitionPricingTierRule(R, 170, 0, 10, 300),
                HSRAirCompetitionPricingTierRule(X, 190, 520, 15, 1_000),
                HSRAirCompetitionPricingTierRule(H, 190, 870, 25, 3_000),
            ),
            patternRules = listOf(
                HSRAirCompetitionPricingPatternRule(L, ALL, 45, 1_000),
                HSRAirCompetitionPricingPatternRule(R, ALL, 70, 1_000),
                HSRAirCompetitionPricingPatternRule(X, ALL, 95, 1_000),
                HSRAirCompetitionPricingPatternRule(H, ALL, 165, 1_000),
                HSRAirCompetitionPricingPatternRule(H, SEMI, 195, 1_030),
                HSRAirCompetitionPricingPatternRule(H, SUPER, 215, 1_080),
            ),
            fareBrackets = listOf(
                HSRAirCompetitionPricingFareBracket(L, BASE, 50, 1_600),
                HSRAirCompetitionPricingFareBracket(L, BASE, 150, 1_400),
                HSRAirCompetitionPricingFareBracket(R, BASE, 100, 1_700),
                HSRAirCompetitionPricingFareBracket(R, BASE, 300, 1_450),
                HSRAirCompetitionPricingFareBracket(X, BASE, 300, 1_620),
                HSRAirCompetitionPricingFareBracket(X, BASE, 600, 1_285),
                HSRAirCompetitionPricingFareBracket(X, BASE, 1_000, 705),
                HSRAirCompetitionPricingFareBracket(X, SUR, 200, 1_000),
                HSRAirCompetitionPricingFareBracket(X, SUR, 400, 500),
                HSRAirCompetitionPricingFareBracket(X, SUR, 1_000, 250),
                HSRAirCompetitionPricingFareBracket(H, BASE, 300, 1_620),
                HSRAirCompetitionPricingFareBracket(H, BASE, 600, 1_285),
                HSRAirCompetitionPricingFareBracket(H, BASE, 3_000, 705),
                HSRAirCompetitionPricingFareBracket(H, SUR, 200, 1_600),
                HSRAirCompetitionPricingFareBracket(H, SUR, 500, 900),
                HSRAirCompetitionPricingFareBracket(H, SUR, 3_000, 450),
            ),
            airFareBrackets = listOf(
                HSRAirCompetitionPricingAirFareBracket(500, 1_600),
                HSRAirCompetitionPricingAirFareBracket(1_000, 900),
                HSRAirCompetitionPricingAirFareBracket(3_000, 500),
            ),
            sharePoints = listOf(
                HSRAirCompetitionPricingSharePoint(0, 9_900),
                HSRAirCompetitionPricingSharePoint(800, 8_500),
                HSRAirCompetitionPricingSharePoint(1_000, 8_200),
                HSRAirCompetitionPricingSharePoint(1_400, 6_200),
                HSRAirCompetitionPricingSharePoint(1_760, 5_000),
                HSRAirCompetitionPricingSharePoint(1_900, 3_000),
                HSRAirCompetitionPricingSharePoint(2_200, 2_000),
                HSRAirCompetitionPricingSharePoint(3_000, 1_000),
                HSRAirCompetitionPricingSharePoint(5_000, 300),
            ),
            provenance = listOf(
                HSRAirCompetitionPricingProvenance("formula.taperedFare", MATH, "fare = max(minimum, roundUp10(ceil(sum over brackets of km in bracket * unitsPer100Km / 100))); surcharge times pattern permille before the ceiling"),
                HSRAirCompetitionPricingProvenance("formula.perceivedMinutes", MATH, "perceived = in-vehicle + access + (delay * 3010 + 500) / 1000"),
                HSRAirCompetitionPricingProvenance("formula.timeRatio", MATH, "ratio = floor(rail perceived * 1000 / rival perceived)"),
                HSRAirCompetitionPricingProvenance("formula.interpolation", MATH, "share = a.bps - floor((ratio - a.ratio) * (a.bps - b.bps) / (b.ratio - a.ratio)), held flat outside the table"),
                HSRAirCompetitionPricingProvenance("formula.shareConservation", MATH, "rail bps + rival bps == 10000 at every step"),
                HSRAirCompetitionPricingProvenance("formula.tripConservation", MATH, "rail trips + rival trips + trips kept at home == daily trips"),
                HSRAirCompetitionPricingProvenance("formula.fareCeiling", MATH, "ceiling = roundDown10(reference * effective tolerance / 1000)"),
                HSRAirCompetitionPricingProvenance("fact.corridorDistances", FACT, "Taipei-Zuoying about 345 km, Tokyo-Shin-Osaka 515 km, Shin-Osaka-Hakata 622 km, Tokyo-Hakata 1069 km, Tokyo-Kagoshima-Chuo about 1350 km by line"),
                HSRAirCompetitionPricingProvenance("fact.tieredExpressFares", FACT, "a Japanese express ticket is a base fare plus an express charge; Nozomi and Mizuho charge more than Hikari and Kodama"),
                HSRAirCompetitionPricingProvenance("fact.distanceTaper", FACT, "the JR base fare per kilometre falls beyond 300 km and again beyond 600 km"),
                HSRAirCompetitionPricingProvenance("tier.fareBrackets", GAME, "every tier's base and surcharge brackets and the air fare brackets"),
                HSRAirCompetitionPricingProvenance("tier.minimumFares", GAME, "minimum base fares 150, 170, 190, 190; minimum surcharges 520 and 870; air base fare 8000"),
                HSRAirCompetitionPricingProvenance("tier.accessMinutes", GAME, "station access 8, 10, 15 and 25 min; airport access 95 min, taxi 25 min"),
                HSRAirCompetitionPricingProvenance("tier.maxKm", GAME, "tiers run up to 150, 300, 1000 and 3000 km; flights from 150 km"),
                HSRAirCompetitionPricingProvenance("pattern.speedsAndSurcharges", GAME, "average speeds 45, 70, 95, 165, 195, 215 km/h; surcharge 1000, 1030, 1080 permille; air 750 km/h"),
                HSRAirCompetitionPricingProvenance("share.timeRatioCurve", GAME, "the nine points from time ratio to rail share"),
                HSRAirCompetitionPricingProvenance("delay.weightPermille", GAME, "a minute of average delay feels like 3.01 minutes"),
                HSRAirCompetitionPricingProvenance("price.tolerance", GAME, "tolerance 1150 permille, punctual at most 1 min delay adds 100, each felt delay minute takes 5, floor 600"),
                HSRAirCompetitionPricingProvenance("price.shareShift", GAME, "8 bps of share per permille above tolerance"),
                HSRAirCompetitionPricingProvenance("price.demandSuppression", GAME, "share-weighted overpricing / 2 stays at home, at most 400 permille"),
                HSRAirCompetitionPricingProvenance("typhoon.divert", GAME, "800 permille of cancelled flyers take the train"),
                HSRAirCompetitionPricingProvenance("satisfaction.weights", GAME, "base 900, punctual +100, 8 per felt delay minute, overpricing / 2"),
                HSRAirCompetitionPricingProvenance("scenario.numbers", GAME, "every journey time, delay, fare, cancellation and trip count of the scenarios and cases"),
            ),
        )

        @Suppress("LongParameterList")
        private fun case(
            id: String,
            title: String,
            tier: HSRAirCompetitionPricingRailTier,
            pattern: HSRAirCompetitionPricingServicePattern,
            km: Long,
            expected: String,
            rival: HSRAirCompetitionPricingRivalMode = AIR,
            rivalTier: HSRAirCompetitionPricingRailTier? = null,
            rivalPattern: HSRAirCompetitionPricingServicePattern? = null,
            railMinutes: Long = 0,
            rivalMinutes: Long = 0,
            railDelay: Long = 0,
            rivalDelay: Long = 0,
            railFare: Long = 0,
            rivalFare: Long = 0,
            cancel: Long = 0,
            trips: Long,
        ) = HSRAirCompetitionPricingCase(
            id, title, tier, pattern, rival, rivalTier, rivalPattern, km, railMinutes, rivalMinutes,
            railDelay, rivalDelay, railFare, rivalFare, cancel, trips, expected,
        )

        /** The twelve scenarios of decision 1578. */
        val standardScenarios: List<HSRAirCompetitionPricingCase> = listOf(
            case("s01-taipei-zuoying-345", "台北–左營 345 km：高鐵直達對國內航線", H, SUPER, 345,
                "km=345 fare=10310/13520 ref=10310/13520 pen=0/0 gen=122/148 ratio=824 time=8464 tol=1250/1250 share=8464/1536 dem=1000 trips=33856/6144/0 rev=349055360 ceil=12880 sat=1000",
                trips = 40_000),
            case("s02-tokyo-shin-osaka-515", "東京–新大阪 515 km：のぞみ對羽田–伊丹", H, SUPER, 515,
                "km=515 fare=14080/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7985/2015 dem=1000 trips=47910/12090/0 rev=674572800 ceil=17600 sat=1000",
                trips = 60_000),
            case("s03-shin-osaka-hakata-622", "新大阪–博多 622 km：のぞみ對伊丹–福岡", H, SUPER, 622,
                "km=622 fare=15850/17100 ref=15850/17100 pen=0/0 gen=199/170 ratio=1170 time=7350 tol=1250/1250 share=7350/2650 dem=1000 trips=18375/6625/0 rev=291243750 ceil=19810 sat=1000",
                trips = 25_000),
            case("s04-tokyo-hakata-1069", "東京–博多 1,069 km：のぞみ全程對羽田–福岡", H, SUPER, 1_069,
                "km=1069 fare=21170/20850 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=5627/4373 dem=1000 trips=16881/13119/0 rev=357370770 ceil=26460 sat=1000",
                trips = 30_000),
            case("s05-kagoshima-tokyo-1350-crossover", "鹿兒島中央–東京 1,350 km 交叉區：以みずほ＋のぞみ直達速度估算", H, SUPER, 1_350,
                "km=1350 fare=24520/22250 ref=24520/22250 pen=0/0 gen=402/228 ratio=1763 time=4958 tol=1250/1250 share=4958/5042 dem=1000 trips=5949/6051/0 rev=145869480 ceil=30650 sat=1000",
                trips = 12_000),
            case("s06-long-corridor-1800-air-led", "1,800 km 長走廊：高鐵直達仍輸給航空", H, SUPER, 1_800,
                "km=1800 fare=29870/24500 ref=29870/24500 pen=0/0 gen=528/264 ratio=2000 time=2667 tol=1250/1250 share=2667/7333 dem=1000 trips=2133/5867/0 rev=63712710 ceil=37330 sat=1000",
                trips = 8_000),
            case("s07-tokyo-osaka-delay-12-shock", "東京–新大阪高誤點衝擊：平均誤點 12 分＝感知多 36 分，票價須降", H, SUPER, 515,
                "km=515 fare=14080/16140 ref=14080/16140 pen=36/0 gen=205/162 ratio=1265 time=6875 tol=970/1250 share=6635/3365 dem=990 trips=39411/19989/600 rev=554906880 ceil=13650 sat=597",
                railDelay = 12, trips = 60_000),
            case("s08-tokyo-hakata-typhoon", "東京–博多颱風：六成航班取消，八成改搭新幹線，鐵道平均誤點 8 分", H, SUPER, 1_069,
                "km=1069 fare=21170/20850 ref=21170/20850 pen=24/0 gen=348/206 ratio=1689 time=5237 tol=1030/1250 share=7978/2022 dem=942 trips=22545/5715/1740 rev=477277650 ceil=21800 sat=708",
                railDelay = 8, cancel = 600, trips = 30_000),
            case("s09-taipei-zuoying-rail-overpriced", "台北–左營高鐵加價四成：市佔移給航空且部分旅客不出門", H, SUPER, 345,
                "km=345 fare=14430/13520 ref=10310/13520 pen=0/0 gen=122/148 ratio=824 time=8464 tol=1250/1250 share=7272/2728 dem=937 trips=27255/10225/2520 rev=393289650 ceil=12880 sat=926",
                railFare = 14_430, trips = 40_000),
            case("s10-tokyo-hakata-air-holiday-peak", "東京–博多連假機票漲六成：旅客轉向新幹線", H, SUPER, 1_069,
                "km=1069 fare=21170/32000 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=7899/2101 dem=938 trips=22227/5913/1860 rev=470545590 ceil=26460 sat=1000",
                rivalFare = 32_000, trips = 30_000),
            case("s11-limited-express-371-vs-air", "在來線特急台北–高雄 371 km：自強號 250 分對國內航線", X, ALL, 371,
                "km=371 fare=8640/13940 ref=8640/13940 pen=9/0 gen=274/150 ratio=1826 time=4058 tol=1105/1250 share=4058/5942 dem=1000 trips=8116/11884/0 rev=70122240 ceil=9540 sat=828",
                railMinutes = 250, railDelay = 3, trips = 20_000),
            case("s12-taipei-taichung-hsr-vs-tra", "台北–台中 160 km：準點高鐵加價兩成對平行 120 分、誤點 6 分的自強號", H, SUPER, 160,
                "km=160 fare=6440/4200 ref=5370/4200 pen=0/18 gen=70/153 ratio=457 time=9101 tol=1250/1060 share=9101/899 dem=1000 trips=45505/4495/0 rev=293052200 ceil=6710 sat=1000",
                rival = PARALLEL, rivalTier = X, rivalPattern = ALL, rivalMinutes = 120, rivalDelay = 6, railFare = 6_440, trips = 50_000),
        )

        /** The sixteen audit cases of decision 1578. */
        val standardAuditCases: List<HSRAirCompetitionPricingCase> = listOf(
            case("c01-local-vs-rapid-40", "區間車對平行快速 40 km：最低票價與遞減第一段", L, ALL, 40,
                "km=40 fare=640/680 ref=640/680 pen=0/0 gen=62/45 ratio=1377 time=6315 tol=1250/1250 share=6315/3685 dem=1000 trips=6315/3685/0 rev=4041600 ceil=800 sat=1000",
                rival = PARALLEL, rivalTier = R, rivalPattern = ALL, trips = 10_000),
            case("c02-super-express-300", "高鐵直達 300 km：第一段費率最後一公里，鐵道 ≥ 85%", H, SUPER, 300,
                "km=300 fare=9290/12800 ref=9290/12800 pen=0/0 gen=109/144 ratio=756 time=8577 tol=1250/1250 share=8577/1423 dem=1000 trips=8577/1423/0 rev=79680330 ceil=11610 sat=1000",
                trips = 10_000),
            case("c03-all-stop-301", "高鐵全停 301 km：第 301 公里改用第二段遞減費率", H, ALL, 301,
                "km=301 fare=8990/12820 ref=8990/12820 pen=0/0 gen=135/145 ratio=931 time=8304 tol=1250/1250 share=8304/1696 dem=1000 trips=8304/1696/0 rev=74652960 ceil=11230 sat=1000",
                trips = 10_000),
            case("c04-semi-fast-515", "ひかり型半快速 515 km：加成 1,030‰ 介於全停與直達之間", H, SEMI, 515,
                "km=515 fare=13780/16140 ref=13780/16140 pen=0/0 gen=184/162 ratio=1135 time=7525 tol=1250/1250 share=7525/2475 dem=1000 trips=7525/2475/0 rev=103694500 ceil=17220 sat=1000",
                trips = 10_000),
            case("c05-crossover-1300", "1,300 km 自然交叉點：鐵道與航空各約一半", H, SUPER, 1_300,
                "km=1300 fare=23910/22000 ref=23910/22000 pen=0/0 gen=388/224 ratio=1732 time=5094 tol=1250/1250 share=5094/4906 dem=1000 trips=5094/4906/0 rev=121797540 ceil=29880 sat=1000",
                trips = 10_000),
            case("c06-air-led-1600", "1,600 km：航空 ≥ 70%", H, SUPER, 1_600,
                "km=1600 fare=27490/23500 ref=27490/23500 pen=0/0 gen=472/248 ratio=1903 time=2990 tol=1250/1250 share=2990/7010 dem=1000 trips=2990/7010/0 rev=82195100 ceil=34360 sat=1000",
                trips = 10_000),
            case("c07-delay-1-still-punctual", "平均誤點 1 分：仍算準點，容忍度 1,250‰，感知只多 3 分", H, SUPER, 515,
                "km=515 fare=14080/16140 ref=14080/16140 pen=3/0 gen=172/162 ratio=1061 time=7895 tol=1235/1250 share=7895/2105 dem=1000 trips=7895/2105/0 rev=111161600 ceil=17380 sat=976",
                railDelay = 1, trips = 10_000),
            case("c08-delay-2-loses-bonus", "平均誤點 2 分：失去準點加成，感知多 6 分", H, SUPER, 515,
                "km=515 fare=14080/16140 ref=14080/16140 pen=6/0 gen=175/162 ratio=1080 time=7800 tol=1120/1250 share=7800/2200 dem=1000 trips=7800/2200/0 rev=109824000 ceil=15760 sat=852",
                railDelay = 2, trips = 10_000),
            case("c09-delay-12-is-36", "平均誤點 12 分恰等於感知 36 分", H, SUPER, 1_069,
                "km=1069 fare=21170/20850 ref=21170/20850 pen=36/0 gen=360/206 ratio=1747 time=5044 tol=970/1250 share=4804/5196 dem=993 trips=4770/5160/70 rev=100980900 ceil=20530 sat=597",
                railDelay = 12, trips = 10_000),
            case("c10-delay-50-half-up-floor", "平均誤點 50 分：150.5 分四捨五入為 151，容忍度落到下限 600‰", H, SUPER, 515,
                "km=515 fare=14080/16140 ref=14080/16140 pen=151/0 gen=320/162 ratio=1975 time=2750 tol=600/1250 share=0/10000 dem=945 trips=0/9450/550 rev=0 ceil=8440 sat=0",
                railDelay = 50, trips = 10_000),
            case("c11-premium-at-tolerance", "準點高鐵票價恰為參考價 1,250‰：不掉客", H, SUPER, 515,
                "km=515 fare=17600/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7985/2015 dem=1000 trips=7985/2015/0 rev=140536000 ceil=17600 sat=1000",
                railFare = 17_600, trips = 10_000),
            case("c12-premium-one-over", "票價超過容忍度 1‰：移出 8 bps", H, SUPER, 515,
                "km=515 fare=17620/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=7977/2023 dem=1000 trips=7977/2023/0 rev=140554740 ceil=17600 sat=1000",
                railFare = 17_620, trips = 10_000),
            case("c13-typhoon-all-flights-cancelled", "颱風取消全部航班：鐵道 10,000 bps，被取消旅客兩成延後出門", H, SUPER, 1_069,
                "km=1069 fare=21170/20850 ref=21170/20850 pen=0/0 gen=324/206 ratio=1572 time=5627 tol=1250/1250 share=10000/0 dem=912 trips=9120/0/880 rev=193070400 ceil=26460 sat=1000",
                cancel = 1_000, trips = 10_000),
            case("c14-share-clamped-at-zero", "高鐵票價四倍：市佔夾在 0，需求抑制封頂 400‰", H, SUPER, 515,
                "km=515 fare=56320/16140 ref=14080/16140 pen=0/0 gen=169/162 ratio=1043 time=7985 tol=1250/1250 share=0/10000 dem=600 trips=0/6000/4000 rev=0 ceil=17600 sat=0",
                railFare = 56_320, trips = 10_000),
            case("c15-reject-pattern-not-offered", "在來線特急沒有直達特快加成：拒絕", X, SUPER, 400,
                "reject:patternNotOffered", trips = 10_000),
            case("c16-reject-air-too-short", "120 km 沒有航班可比：拒絕", H, ALL, 120,
                "reject:rivalNotOffered", trips = 10_000),
        )

        /** FNV-1a 64 of the 28 signatures joined by newlines. */
        const val EXPECTED_DIGEST = "d6836b1a6a919710"
    }
}

/** What one corridor comes to. */
data class HSRAirCompetitionPricingQuote(
    val km: Long,
    val railFare: Long,
    val rivalFare: Long,
    val railReferenceFare: Long,
    val rivalReferenceFare: Long,
    val railDelayPenaltyMinutes: Long,
    val rivalDelayPenaltyMinutes: Long,
    val railPerceivedMinutes: Long,
    val rivalPerceivedMinutes: Long,
    val timeRatioPermille: Long,
    val timeShareBps: Long,
    val railTolerancePermille: Long,
    val rivalTolerancePermille: Long,
    val railShareBps: Long,
    val rivalShareBps: Long,
    val demandPermille: Long,
    val railTrips: Long,
    val rivalTrips: Long,
    val tripsKeptHome: Long,
    val railRevenue: Long,
    val railFareCeiling: Long,
    val railSatisfactionPermille: Long,
) {
    /** The two shares add up to 10,000 bps. */
    val sharesConserve: Boolean get() = railShareBps + rivalShareBps == HSRAirCompetitionPricingConstants.BPS_TOTAL

    val signature: String
        get() = "km=$km fare=$railFare/$rivalFare ref=$railReferenceFare/$rivalReferenceFare" +
            " pen=$railDelayPenaltyMinutes/$rivalDelayPenaltyMinutes" +
            " gen=$railPerceivedMinutes/$rivalPerceivedMinutes ratio=$timeRatioPermille" +
            " time=$timeShareBps tol=$railTolerancePermille/$rivalTolerancePermille" +
            " share=$railShareBps/$rivalShareBps dem=$demandPermille" +
            " trips=$railTrips/$rivalTrips/$tripsKeptHome rev=$railRevenue" +
            " ceil=$railFareCeiling sat=$railSatisfactionPermille"
}

/** A quote or the reason there is none (Swift's `Result`). */
sealed interface HSRAirCompetitionPricingResult {
    data class Success(val quote: HSRAirCompetitionPricingQuote) : HSRAirCompetitionPricingResult
    data class Failure(val rejection: HSRAirCompetitionPricingRejection) : HSRAirCompetitionPricingResult
}

/** The pricing rules of decision 1578. */
object HSRAirCompetitionPricingEngine {
    private val C = HSRAirCompetitionPricingConstants
    private val STANDARD get() = HSRAirCompetitionPricingRegistry.standard

    fun ceilDiv(numerator: Long, denominator: Long): Long = (numerator + denominator - 1) / denominator

    fun roundUp(units: Long, step: Long): Long = ceilDiv(units, step) * step

    /** The sum over the brackets of the kilometres in each times its rate per hundred kilometres. */
    fun taperedHundredths(km: Long, steps: List<Pair<Long, Long>>): Long {
        var total = 0L
        var start = 0L
        for ((upToKm, rate) in steps) {
            if (km > start) total += (minOf(km, upToKm) - start) * rate
            start = upToKm
        }
        return total
    }

    fun taperedHundredthsOf(km: Long, brackets: List<HSRAirCompetitionPricingFareBracket>): Long =
        taperedHundredths(km, brackets.map { it.upToKm to it.unitsPer100Km })

    /** The rail reference fare of a tier and pattern, or null when the tier does not run the pattern. */
    fun railFare(
        tier: HSRAirCompetitionPricingRailTier,
        pattern: HSRAirCompetitionPricingServicePattern,
        km: Long,
        registry: HSRAirCompetitionPricingRegistry = STANDARD,
    ): Long? {
        val rule = registry.tierRule(tier) ?: return null
        val patternRule = registry.patternRule(tier, pattern) ?: return null
        val step = C.FARE_ROUNDING_UNITS
        val baseRaw = ceilDiv(taperedHundredthsOf(km, registry.brackets(tier, HSRAirCompetitionPricingFarePart.BASE)), C.BRACKET_KM)
        val base = maxOf(rule.minimumBaseFare, roundUp(baseRaw, step))
        val surchargeBrackets = registry.brackets(tier, HSRAirCompetitionPricingFarePart.SURCHARGE)
        var surcharge = 0L
        if (surchargeBrackets.isNotEmpty()) {
            val raw = taperedHundredthsOf(km, surchargeBrackets) * patternRule.surchargePermille
            val surchargeRaw = ceilDiv(raw, C.BRACKET_KM * C.PERMILLE_DENOMINATOR)
            surcharge = maxOf(rule.minimumSurcharge, roundUp(surchargeRaw, step))
        }
        return base + surcharge
    }

    /** The air reference fare. */
    fun airFare(km: Long, registry: HSRAirCompetitionPricingRegistry = STANDARD): Long {
        val raw = ceilDiv(taperedHundredths(km, registry.airFareBrackets.map { it.upToKm to it.unitsPer100Km }), C.BRACKET_KM)
        return roundUp(C.AIR_BASE_FARE + raw, C.FARE_ROUNDING_UNITS)
    }

    /** Minutes an average delay adds to the time a traveller feels: 3.01 times, half up. */
    fun delayPenaltyMinutes(averageDelayMinutes: Long): Long =
        (averageDelayMinutes * C.DELAY_WEIGHT_PERMILLE + C.PERMILLE_DENOMINATOR / 2) / C.PERMILLE_DENOMINATOR

    /** How far above its reference fare a mode can ask before it loses riders. */
    fun effectiveTolerancePermille(averageDelayMinutes: Long): Long {
        val bonus = if (averageDelayMinutes <= C.PUNCTUAL_DELAY_MINUTES) C.PUNCTUAL_BONUS_PERMILLE else 0L
        val raw = C.FARE_TOLERANCE_PERMILLE + bonus -
            delayPenaltyMinutes(averageDelayMinutes) * C.TOLERANCE_PER_PENALTY_MINUTE_PERMILLE
        return maxOf(C.TOLERANCE_FLOOR_PERMILLE, raw)
    }

    fun inVehicleMinutes(km: Long, kmPerHour: Long): Long = ceilDiv(km * 60, kmPerHour)

    /** The rail share the ratio of generalised times gives, held flat beyond the curve's ends. */
    fun timeShareBps(ratioPermille: Long, registry: HSRAirCompetitionPricingRegistry = STANDARD): Long {
        val points = registry.sharePoints
        val first = points.firstOrNull() ?: return 0L
        val last = points.last()
        if (ratioPermille <= first.ratioPermille) return first.railBps
        for (index in 1 until points.size) {
            val a = points[index - 1]
            val b = points[index]
            if (ratioPermille <= b.ratioPermille) {
                val drop = (ratioPermille - a.ratioPermille) * (a.railBps - b.railBps) / (b.ratioPermille - a.ratioPermille)
                return a.railBps - drop
            }
        }
        return last.railBps
    }

    fun validate(testCase: HSRAirCompetitionPricingCase, registry: HSRAirCompetitionPricingRegistry): HSRAirCompetitionPricingRejection? {
        val tierRule = registry.tierRule(testCase.tier)
        if (tierRule == null || testCase.km < 1 || testCase.km > C.MAX_KM || testCase.km > tierRule.maxKm) {
            return HSRAirCompetitionPricingRejection.DISTANCE_OUT_OF_RANGE
        }
        if (registry.patternRule(testCase.tier, testCase.pattern) == null) return HSRAirCompetitionPricingRejection.PATTERN_NOT_OFFERED
        when (testCase.rival) {
            HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR ->
                if (testCase.rivalTier != null || testCase.rivalPattern != null || testCase.km < C.AIR_MINIMUM_KM) {
                    return HSRAirCompetitionPricingRejection.RIVAL_NOT_OFFERED
                }
            HSRAirCompetitionPricingRivalMode.PARALLEL_RAIL -> {
                val rivalTier = testCase.rivalTier
                val rivalPattern = testCase.rivalPattern
                val rivalRule = rivalTier?.let { registry.tierRule(it) }
                if (rivalTier == null || rivalPattern == null || rivalRule == null || testCase.km > rivalRule.maxKm ||
                    registry.patternRule(rivalTier, rivalPattern) == null
                ) {
                    return HSRAirCompetitionPricingRejection.RIVAL_NOT_OFFERED
                }
            }
        }
        val minutes = listOf(testCase.railInVehicleMinutes, testCase.rivalInVehicleMinutes, testCase.railDelayMinutes, testCase.rivalDelayMinutes)
        if (minutes.any { it < 0 || it > C.MAX_MINUTES }) return HSRAirCompetitionPricingRejection.INVALID_MINUTES
        if (listOf(testCase.railFare, testCase.rivalFare).any { it < 0 || it > C.MAX_FARE }) return HSRAirCompetitionPricingRejection.INVALID_FARE
        if (testCase.rivalCancelPermille < 0 || testCase.rivalCancelPermille > C.PERMILLE_DENOMINATOR) {
            return HSRAirCompetitionPricingRejection.INVALID_PERMILLE
        }
        if (testCase.dailyTrips < 0 || testCase.dailyTrips > C.MAX_DAILY_TRIPS) return HSRAirCompetitionPricingRejection.INVALID_TRIPS
        return null
    }

    fun quote(testCase: HSRAirCompetitionPricingCase, registry: HSRAirCompetitionPricingRegistry = STANDARD): HSRAirCompetitionPricingResult {
        validate(testCase, registry)?.let { return HSRAirCompetitionPricingResult.Failure(it) }
        val notOffered = HSRAirCompetitionPricingResult.Failure(HSRAirCompetitionPricingRejection.PATTERN_NOT_OFFERED)
        val tierRule = registry.tierRule(testCase.tier) ?: return notOffered
        val patternRule = registry.patternRule(testCase.tier, testCase.pattern) ?: return notOffered
        val railReference = railFare(testCase.tier, testCase.pattern, testCase.km, registry) ?: return notOffered
        val permille = C.PERMILLE_DENOMINATOR
        val total = C.BPS_TOTAL
        val km = testCase.km

        val railOffer = if (testCase.railFare == 0L) railReference else testCase.railFare
        val railInVehicle = if (testCase.railInVehicleMinutes == 0L) {
            inVehicleMinutes(km, patternRule.averageKmPerHour)
        } else {
            testCase.railInVehicleMinutes
        }
        val railPenalty = delayPenaltyMinutes(testCase.railDelayMinutes)
        val railPerceived = tierRule.stationAccessMinutes + railInVehicle + railPenalty

        val rivalPenalty = delayPenaltyMinutes(testCase.rivalDelayMinutes)
        val rivalReference: Long
        val rivalPerceived: Long
        when (testCase.rival) {
            HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR -> {
                rivalReference = airFare(km, registry)
                rivalPerceived = C.AIR_ACCESS_MINUTES + C.AIR_TAXI_MINUTES + inVehicleMinutes(km, C.AIR_CRUISE_KM_PER_HOUR) + rivalPenalty
            }
            HSRAirCompetitionPricingRivalMode.PARALLEL_RAIL -> {
                val rivalNot = HSRAirCompetitionPricingResult.Failure(HSRAirCompetitionPricingRejection.RIVAL_NOT_OFFERED)
                val rivalTier = testCase.rivalTier ?: return rivalNot
                val rivalPattern = testCase.rivalPattern ?: return rivalNot
                val rivalRule = registry.tierRule(rivalTier) ?: return rivalNot
                val rivalPatternRule = registry.patternRule(rivalTier, rivalPattern) ?: return rivalNot
                rivalReference = railFare(rivalTier, rivalPattern, km, registry) ?: return rivalNot
                val rivalInVehicle = if (testCase.rivalInVehicleMinutes == 0L) {
                    inVehicleMinutes(km, rivalPatternRule.averageKmPerHour)
                } else {
                    testCase.rivalInVehicleMinutes
                }
                rivalPerceived = rivalRule.stationAccessMinutes + rivalInVehicle + rivalPenalty
            }
        }
        val rivalOffer = if (testCase.rivalFare == 0L) rivalReference else testCase.rivalFare

        val ratio = railPerceived * permille / rivalPerceived
        val timeShare = timeShareBps(ratio, registry)

        val railTolerance = effectiveTolerancePermille(testCase.railDelayMinutes)
        val rivalTolerance = effectiveTolerancePermille(testCase.rivalDelayMinutes)
        val railExcess = maxOf(0L, railOffer * permille / railReference - railTolerance)
        val rivalExcess = maxOf(0L, rivalOffer * permille / rivalReference - rivalTolerance)
        val shift = C.SHARE_SHIFT_BPS_PER_PERMILLE
        val priced = minOf(total, maxOf(0L, timeShare - railExcess * shift + rivalExcess * shift))

        val cancelled = (total - priced) * testCase.rivalCancelPermille / permille
        val diverted = cancelled * C.TYPHOON_DIVERT_PERMILLE / permille
        val railKeep = priced + diverted
        val rivalKeep = total - priced - cancelled
        val keep = railKeep + rivalKeep
        val railShare = if (keep == 0L) 0L else (railKeep * total + keep / 2) / keep
        val rivalShare = total - railShare

        val weighted = railExcess * timeShare + rivalExcess * (total - timeShare)
        val suppression = minOf(C.MAX_DEMAND_SUPPRESSION_PERMILLE, weighted / (C.SUPPRESSION_DIVISOR * total))
        val demand = (permille - suppression) * keep / total
        val travelling = testCase.dailyTrips * demand / permille
        val railTrips = travelling * railShare / total
        val rivalTrips = travelling - railTrips
        val keptHome = testCase.dailyTrips - travelling

        val step = C.FARE_ROUNDING_UNITS
        val ceiling = railReference * railTolerance / permille / step * step
        var satisfaction = C.SATISFACTION_BASE_PERMILLE
        if (testCase.railDelayMinutes <= C.PUNCTUAL_DELAY_MINUTES) satisfaction += C.SATISFACTION_PUNCTUAL_BONUS_PERMILLE
        satisfaction -= railPenalty * C.SATISFACTION_PER_PENALTY_MINUTE_PERMILLE
        satisfaction -= railExcess / C.SATISFACTION_EXCESS_DIVISOR
        satisfaction = minOf(permille, maxOf(0L, satisfaction))

        return HSRAirCompetitionPricingResult.Success(
            HSRAirCompetitionPricingQuote(
                km = km, railFare = railOffer, rivalFare = rivalOffer,
                railReferenceFare = railReference, rivalReferenceFare = rivalReference,
                railDelayPenaltyMinutes = railPenalty, rivalDelayPenaltyMinutes = rivalPenalty,
                railPerceivedMinutes = railPerceived, rivalPerceivedMinutes = rivalPerceived,
                timeRatioPermille = ratio, timeShareBps = timeShare,
                railTolerancePermille = railTolerance, rivalTolerancePermille = rivalTolerance,
                railShareBps = railShare, rivalShareBps = rivalShare, demandPermille = demand,
                railTrips = railTrips, rivalTrips = rivalTrips, tripsKeptHome = keptHome,
                railRevenue = railTrips * railOffer, railFareCeiling = ceiling,
                railSatisfactionPermille = satisfaction,
            ),
        )
    }

    /** The case's pinned form: the quote's signature or `reject:<reason>`. */
    fun signature(testCase: HSRAirCompetitionPricingCase, registry: HSRAirCompetitionPricingRegistry = STANDARD): String =
        when (val result = quote(testCase, registry)) {
            is HSRAirCompetitionPricingResult.Success -> result.quote.signature
            is HSRAirCompetitionPricingResult.Failure -> "reject:" + result.rejection.raw
        }

    /** The rail share of an on-time super-express high-speed line against flights at reference fares. */
    fun naturalRailShareBps(km: Long, registry: HSRAirCompetitionPricingRegistry = STANDARD): Long? {
        val testCase = HSRAirCompetitionPricingCase(
            "natural", "", HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN, HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS,
            HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR, null, null, km, 0, 0, 0, 0, 0, 0, 0, 0, "",
        )
        return (quote(testCase, registry) as? HSRAirCompetitionPricingResult.Success)?.quote?.railShareBps
    }

    val allStandardCases: List<HSRAirCompetitionPricingCase>
        get() = HSRAirCompetitionPricingRegistry.standardScenarios + HSRAirCompetitionPricingRegistry.standardAuditCases

    fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            digest = digest xor (byte.toInt() and 0xFF).toULong()
            digest *= 0x00000100000001B3uL
        }
        return digest.toString(16).padStart(16, '0')
    }

    fun signatureDigest(registry: HSRAirCompetitionPricingRegistry = STANDARD): String =
        fnv1a64(allStandardCases.joinToString("\n") { signature(it, registry) })

    /** The ids of the standard cases whose signature differs from the pinned one. */
    fun mismatches(registry: HSRAirCompetitionPricingRegistry = STANDARD): List<String> =
        allStandardCases.filter { signature(it, registry) != it.expected }.map { it.id }

    /** What is wrong with a registry's tables; empty when nothing is. */
    fun selfCheck(registry: HSRAirCompetitionPricingRegistry): List<String> {
        val problems = ArrayList<String>()
        for (tier in HSRAirCompetitionPricingRailTier.entries) {
            val rules = registry.tierRules.filter { it.tier == tier }
            val rule = rules.singleOrNull()
            if (rule == null) {
                problems.add("tier ${tier.raw} has ${rules.size} rules")
                continue
            }
            if (rule.minimumBaseFare <= 0 || rule.minimumSurcharge < 0 || rule.stationAccessMinutes < 0) {
                problems.add("tier ${tier.raw} has a bad minimum or access time")
            }
            if (rule.maxKm < 1 || rule.maxKm > C.MAX_KM) problems.add("tier ${tier.raw} runs out of range")
            if (registry.patternRule(tier, HSRAirCompetitionPricingServicePattern.ALL_STOP) == null) {
                problems.add("tier ${tier.raw} has no all-stop pattern")
            }
            for (part in HSRAirCompetitionPricingFarePart.entries) {
                val brackets = registry.brackets(tier, part)
                if (part == HSRAirCompetitionPricingFarePart.BASE && brackets.isEmpty()) problems.add("tier ${tier.raw} has no base fare")
                if (part == HSRAirCompetitionPricingFarePart.SURCHARGE && brackets.isEmpty() != (rule.minimumSurcharge == 0L)) {
                    problems.add("tier ${tier.raw} has a surcharge minimum without brackets or brackets without one")
                }
                problems += bracketProblems(brackets.map { it.upToKm to it.unitsPer100Km }, rule.maxKm, "${tier.raw} ${part.raw}")
            }
        }
        for (rule in registry.patternRules) {
            if (rule.averageKmPerHour <= 0 || rule.surchargePermille < C.PERMILLE_DENOMINATOR) {
                problems.add("pattern ${rule.tier.raw} ${rule.pattern.raw} is out of range")
            }
            if (rule.tier != HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN &&
                rule.pattern != HSRAirCompetitionPricingServicePattern.ALL_STOP
            ) {
                problems.add("only the high-speed tier has more than one pattern")
            }
        }
        problems += bracketProblems(registry.airFareBrackets.map { it.upToKm to it.unitsPer100Km }, C.MAX_KM, "air")
        val points = registry.sharePoints
        if (points.firstOrNull()?.ratioPermille != 0L) problems.add("the share curve does not start at ratio 0")
        for ((a, b) in points.zipWithNext()) {
            if (b.ratioPermille <= a.ratioPermille || b.railBps > a.railBps) {
                problems.add("the share curve is not falling at ratio ${b.ratioPermille}")
            }
        }
        if (points.any { it.railBps < 0 || it.railBps > C.BPS_TOTAL }) problems.add("a share point is outside 0...10000")
        val keys = registry.provenance.map { it.key }
        if (keys.toSet().size != keys.size) problems.add("a provenance key is used twice")
        return problems
    }

    private fun bracketProblems(steps: List<Pair<Long, Long>>, maxKm: Long, name: String): List<String> {
        val last = steps.lastOrNull() ?: return emptyList()
        val problems = ArrayList<String>()
        if (last.first != maxKm) problems.add("$name brackets end at ${last.first}, not $maxKm")
        for ((a, b) in steps.zipWithNext()) {
            if (b.first <= a.first || b.second > a.second) problems.add("$name brackets do not taper at ${b.first} km")
        }
        if (steps.any { it.second <= 0 }) problems.add("$name has a bracket without a rate")
        return problems
    }
}
