package io.github.a91453.railwaygame

/*
 * Decision 2096: iOS decision 1544's Hong Kong tropical cyclone signals
 * (T3 / T8 / T9 / T10) with open-air withdrawal to shelter, the black
 * rainstorm floodgate interlock, and Finland's extreme cold point-heater and
 * snowplow guard (HK-FI-EXTREME-OPS-SPEC, `HkFiExtremeOpsSpec.swift`), ported
 * one to one. Only values: the constants with where each comes from, the
 * valid signal codes, the pending assumptions, the twelve scenarios and the
 * sixteen worked cases with their exact output lines. The rules are in
 * `HkFiExtremeOpsEngine`. Every quantity is an integer. Not wired into the
 * game yet, on iOS or here.
 */

/** Where the rules are set. */
enum class HkFiExtremeRegion(val rawValue: String) {
    HONG_KONG("hongKong"),
    FINLAND("finland"),
}

/** What the track of the segment is exposed to. */
enum class HkFiSegmentExposure(val rawValue: String) {
    /** Bored or cut-and-cover tunnel under land. */
    UNDERGROUND_TUNNEL("undergroundTunnel"),

    /** Immersed or bored tunnel under the harbour, the lowest point of a line. */
    CROSS_HARBOUR_TUNNEL("crossHarbourTunnel"),

    /** Open track on the ground. */
    AT_GRADE("atGrade"),

    /** Open track on a viaduct. */
    ELEVATED_VIADUCT("elevatedViaduct"),

    /** Open track on a bridge over the sea (Tsing Ma, Kap Shui Mun). */
    SEA_CROSSING_BRIDGE("seaCrossingBridge"),
    ;

    /** Under a roof of earth: wind, snow and frost do not reach the track. */
    val isUnderground: Boolean get() = this == UNDERGROUND_TUNNEL || this == CROSS_HARBOUR_TUNNEL
}

/** Where a number comes from. */
enum class HkFiExtremeProvenance(val rawValue: String) {
    /** Follows from the other numbers or a formula; not to be tuned. */
    EXACT_MATH("exactMath"),

    /** The project's own starting value, to be tuned in play. */
    GAME_DEFAULT("gameDefault"),
}

/** The unit a constant is counted in. */
enum class HkFiExtremeUnit(val rawValue: String) {
    KMH("kmh"),
    MM_PER_HOUR("mmPerHour"),
    MM("mm"),
    TEMP_C("tempC"),
    CM("cm"),
    PERMILLE("permille"),
}

/** One named constant of the contract. */
data class HkFiExtremeConstant(
    val name: String,
    val value: Int,
    val unit: HkFiExtremeUnit,
    val provenance: HkFiExtremeProvenance,
)

/** One assumption behind the constants, grouped for tuning. */
data class HkFiPendingAssumption(
    val id: String,
    val provenance: HkFiExtremeProvenance,
    val titleZh: String,
    val constantNames: List<String>,
)

/** Which rule a scenario mainly exercises. */
enum class HkFiExtremeRule(val rawValue: String) {
    TYPHOON_SIGNAL("typhoonSignal"),
    BLACK_RAINSTORM("blackRainstorm"),
    WINTER_POINTS("winterPoints"),
    SNOWPLOW_GUARD("snowplowGuard"),
    SENSOR_GUARD("sensorGuard"),
}

/** One real-world extreme weather situation and the worked cases that pin it. */
data class HkFiExtremeScenario(
    val id: String,
    val region: HkFiExtremeRegion,
    val rule: HkFiExtremeRule,
    val titleZh: String,
    val titleEn: String,
    val caseIDs: List<String>,
)

/** What the dispatcher knows about one segment of a line at one moment. */
data class HkFiExtremeOpsInput(
    val region: HkFiExtremeRegion,
    val exposure: HkFiSegmentExposure,
    /** The Hong Kong Observatory's tropical cyclone signal in force: 0 (none), 1, 3, 8, 9 or 10. */
    val signalCode: Int,
    /** The rain of the last hour, mm/h. */
    val rainfallMmPerHour: Int,
    /** The segment's station has low-lying entrances that can flood. */
    val lowLyingStation: Boolean,
    /** Standing water measured at that station's entrances, mm. */
    val stationWaterDepthMm: Int,
    /** Air temperature, whole degrees Celsius. */
    val tempC: Int,
    /** Snow lying on the track, cm. */
    val snowDepthCm: Int,
    /** A snowplow has cleared the segment since the snow fell. */
    val snowCleared: Boolean,
    /** The points' heaters answer their resistance check. */
    val pointHeaterOperational: Boolean,
    /** The next train is routed over a diverging (non-through) road. */
    val divergingRouteRequested: Boolean,
    /** The segment's normal line speed, km/h. */
    val lineSpeedKmh: Int,
    /** The line's length in tunnel, metres. */
    val undergroundLengthM: Int,
    /** The line's length in the open (at grade, viaduct, bridge), metres. */
    val openAirLengthM: Int,
)

/** One worked case: an input and the exact line the engine must print for it. */
data class HkFiExtremeAuditCase(
    val id: String,
    val scenarioID: String,
    val input: HkFiExtremeOpsInput,
    val expectedLine: String,
)

/** The registry of iOS decision 1544. */
object HkFiExtremeOpsSpec {
    // region Constants

    const val PERMILLE_SCALE: Int = 1_000
    const val NORMAL_HEADWAY_MULTIPLIER_PERMILLE: Int = 1_000

    // Rule 1: tropical cyclone signals.
    const val T8_HEADWAY_MULTIPLIER_PERMILLE: Int = 1_500
    const val T8_OPEN_AIR_SPEED_CAP_KMH: Int = 60
    const val T8_SEA_CROSSING_SPEED_CAP_KMH: Int = 40
    const val T9_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE: Int = 2_000
    const val T10_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE: Int = 2_500
    const val SHELTER_RUN_SPEED_CAP_KMH: Int = 40

    // Rule 2: black rainstorm and floodgates.
    const val BLACK_RAINSTORM_MM_PER_HOUR: Int = 70
    const val FLOOD_ALERT_DEPTH_MM: Int = 50
    const val LOW_LYING_TUNNEL_SPEED_CAP_KMH: Int = 40
    const val BLACK_RAIN_OPEN_AIR_SPEED_CAP_KMH: Int = 60
    const val BLACK_RAIN_HEADWAY_MULTIPLIER_PERMILLE: Int = 1_250

    // Rule 3: extreme cold, point heaters and snow.
    const val EXTREME_COLD_TEMP_C: Int = -20
    const val EXTREME_COLD_HEADWAY_MULTIPLIER_PERMILLE: Int = 1_200
    const val POINT_LOCK_TEMP_C: Int = -15
    const val POINT_FREEZE_LIMIT_TEMP_C: Int = -25
    const val FROZEN_POINTS_SPEED_CAP_KMH: Int = 40
    const val HEATER_OVERWHELMED_TEMP_C: Int = -30
    const val SNOW_SAFETY_LIMIT_CM: Int = 25
    const val SNOW_UNCLEARED_SPEED_CAP_KMH: Int = 30
    const val SNOW_STANDBY_LIMIT_CM: Int = 40

    // Sensor plausibility.
    const val SNOW_MELT_CONTRADICTION_TEMP_C: Int = 10
    const val MIN_PLAUSIBLE_TEMP_C: Int = -60
    const val MAX_PLAUSIBLE_TEMP_C: Int = 50
    const val MAX_LINE_SPEED_KMH: Int = 350

    /** The Hong Kong Observatory's tropical cyclone signal numbers, with 0 for none. */
    val validSignalCodes: List<Int> = listOf(0, 1, 3, 8, 9, 10)

    private fun constant(name: String, value: Int, unit: HkFiExtremeUnit, provenance: HkFiExtremeProvenance) =
        HkFiExtremeConstant(name, value, unit, provenance)

    private val exact = HkFiExtremeProvenance.EXACT_MATH
    private val game = HkFiExtremeProvenance.GAME_DEFAULT

    /** Every constant with its iOS name, unit and provenance. */
    val constants: List<HkFiExtremeConstant> = listOf(
        constant("permilleScale", PERMILLE_SCALE, HkFiExtremeUnit.PERMILLE, exact),
        constant("normalHeadwayMultiplierPermille", NORMAL_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, exact),
        constant("t8HeadwayMultiplierPermille", T8_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, game),
        constant("t8OpenAirSpeedCapKmh", T8_OPEN_AIR_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("t8SeaCrossingSpeedCapKmh", T8_SEA_CROSSING_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("t9UndergroundHeadwayMultiplierPermille", T9_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, game),
        constant("t10UndergroundHeadwayMultiplierPermille", T10_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, game),
        constant("shelterRunSpeedCapKmh", SHELTER_RUN_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("blackRainstormMmPerHour", BLACK_RAINSTORM_MM_PER_HOUR, HkFiExtremeUnit.MM_PER_HOUR, game),
        constant("floodAlertDepthMm", FLOOD_ALERT_DEPTH_MM, HkFiExtremeUnit.MM, game),
        constant("lowLyingTunnelSpeedCapKmh", LOW_LYING_TUNNEL_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("blackRainOpenAirSpeedCapKmh", BLACK_RAIN_OPEN_AIR_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("blackRainHeadwayMultiplierPermille", BLACK_RAIN_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, game),
        constant("extremeColdTempC", EXTREME_COLD_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("extremeColdHeadwayMultiplierPermille", EXTREME_COLD_HEADWAY_MULTIPLIER_PERMILLE, HkFiExtremeUnit.PERMILLE, game),
        constant("pointLockTempC", POINT_LOCK_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("pointFreezeLimitTempC", POINT_FREEZE_LIMIT_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("frozenPointsSpeedCapKmh", FROZEN_POINTS_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("heaterOverwhelmedTempC", HEATER_OVERWHELMED_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("snowSafetyLimitCm", SNOW_SAFETY_LIMIT_CM, HkFiExtremeUnit.CM, game),
        constant("snowUnclearedSpeedCapKmh", SNOW_UNCLEARED_SPEED_CAP_KMH, HkFiExtremeUnit.KMH, game),
        constant("snowStandbyLimitCm", SNOW_STANDBY_LIMIT_CM, HkFiExtremeUnit.CM, game),
        constant("snowMeltContradictionTempC", SNOW_MELT_CONTRADICTION_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("minPlausibleTempC", MIN_PLAUSIBLE_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("maxPlausibleTempC", MAX_PLAUSIBLE_TEMP_C, HkFiExtremeUnit.TEMP_C, game),
        constant("maxLineSpeedKmh", MAX_LINE_SPEED_KMH, HkFiExtremeUnit.KMH, game),
    )

    /** The gameDefault constants, still to tune in play. */
    val pendingConstants: List<HkFiExtremeConstant>
        get() = constants.filter { it.provenance == HkFiExtremeProvenance.GAME_DEFAULT }

    // endregion

    // region Pending assumptions

    /** The assumptions behind the constants. exactMath ones follow from a formula. */
    val pendingAssumptions: List<HkFiPendingAssumption> = listOf(
        HkFiPendingAssumption(
            "A01", exact, "隧道／露天比例運能：地底占比 = 地底長 × 1000 / 全長；保留運能 = 保留占比 × 1000 / 班距倍率",
            listOf("permilleScale"),
        ),
        HkFiPendingAssumption(
            "A02", exact, "疊加規則：速度取各上限最小值，班距倍率取各倍率最大值，平常倍率 1000",
            listOf("normalHeadwayMultiplierPermille"),
        ),
        HkFiPendingAssumption(
            "A03", game, "八號風球有限度服務：班距拉長、露天與跨海段限速",
            listOf("t8HeadwayMultiplierPermille", "t8OpenAirSpeedCapKmh", "t8SeaCrossingSpeedCapKmh"),
        ),
        HkFiPendingAssumption(
            "A04", game, "九號／十號風球露天段即時停駛退避與地底骨架班距",
            listOf("t9UndergroundHeadwayMultiplierPermille", "t10UndergroundHeadwayMultiplierPermille", "shelterRunSpeedCapKmh"),
        ),
        HkFiPendingAssumption(
            "A05", game, "黑雨地底站防洪閘關閉條件與過海／低窪隧道限速",
            listOf(
                "blackRainstormMmPerHour", "floodAlertDepthMm", "lowLyingTunnelSpeedCapKmh", "blackRainOpenAirSpeedCapKmh",
                "blackRainHeadwayMultiplierPermille",
            ),
        ),
        HkFiPendingAssumption(
            "A06", game, "芬蘭嚴寒班距與加熱器故障鎖定主線直股溫度",
            listOf("extremeColdTempC", "extremeColdHeadwayMultiplierPermille", "pointLockTempC"),
        ),
        HkFiPendingAssumption(
            "A07", game, "-25 °C 轉轍器加熱失效凍結上限與 -30 °C 加熱器不敵暴雪",
            listOf("pointFreezeLimitTempC", "frozenPointsSpeedCapKmh", "heaterOverwhelmedTempC"),
        ),
        HkFiPendingAssumption(
            "A08", game, "除雪安全限值、未清限速與待命除雪雪深",
            listOf("snowSafetyLimitCm", "snowUnclearedSpeedCapKmh", "snowStandbyLimitCm"),
        ),
        HkFiPendingAssumption(
            "A09", game, "感測合理範圍：融雪矛盾溫度、氣溫上下限、最高線速",
            listOf("snowMeltContradictionTempC", "minPlausibleTempC", "maxPlausibleTempC", "maxLineSpeedKmh"),
        ),
    )

    // endregion

    // region Scenarios

    private val hk = HkFiExtremeRegion.HONG_KONG
    private val fi = HkFiExtremeRegion.FINLAND

    val standardScenarios: List<HkFiExtremeScenario> = listOf(
        HkFiExtremeScenario(
            "S01", hk, HkFiExtremeRule.TYPHOON_SIGNAL, "機場快線青馬大橋：九號風球即時停駛退避青衣站，八號風球跨海限速",
            "Airport Express on Tsing Ma Bridge: shelter at Tsing Yi under T9, slow under T8", listOf("C01", "C02"),
        ),
        HkFiExtremeScenario(
            "S02", hk, HkFiExtremeRule.TYPHOON_SIGNAL, "東鐵線露天段八號風球減速加疏班距",
            "East Rail open section under T8: slower and sparser", listOf("C03"),
        ),
        HkFiExtremeScenario(
            "S03", hk, HkFiExtremeRule.TYPHOON_SIGNAL, "屯馬線高架十號風球清客後駛入車廠避風",
            "Tuen Ma viaduct under T10: clear the train and run to the depot", listOf("C04"),
        ),
        HkFiExtremeScenario(
            "S04", hk, HkFiExtremeRule.TYPHOON_SIGNAL, "港島線純地底十號風球維持地底骨架服務",
            "Island Line, all underground, keeps a core service under T10", listOf("C05"),
        ),
        HkFiExtremeScenario(
            "S05", hk, HkFiExtremeRule.TYPHOON_SIGNAL, "東鐵線金鐘–紅磡過海地底段九號風球短編組折返接駁",
            "East Rail Admiralty–Hung Hom harbour tunnel shuttles under T9", listOf("C06"),
        ),
        HkFiExtremeScenario(
            "S06", hk, HkFiExtremeRule.BLACK_RAINSTORM, "荃灣線過海段黑雨：低窪出入口防洪板與過海隧道限速，69 mm/h 不觸發",
            "Tsuen Wan Line harbour section in a black rainstorm: floodgates and 40 km/h", listOf("C07", "C08"),
        ),
        HkFiExtremeScenario(
            "S07", hk, HkFiExtremeRule.BLACK_RAINSTORM, "八號風球疊加黑雨的高架段：取較嚴限速與較疏班距，積水未達警戒不關閘",
            "T8 and a black rainstorm on a viaduct: the stricter of each", listOf("C09"),
        ),
        HkFiExtremeScenario(
            "S08", fi, HkFiExtremeRule.WINTER_POINTS, "羅瓦涅米 -28 °C 轉轍器加熱故障強制鎖定主線直股；回暖至 -15 °C 剛好不鎖",
            "Rovaniemi at -28 °C: failed point heater locks the through road", listOf("C10", "C11"),
        ),
        HkFiExtremeScenario(
            "S09", fi, HkFiExtremeRule.SNOWPLOW_GUARD, "赫爾辛基電車積雪 45 cm 未清，待命除雪車",
            "Helsinki tram under 45 cm of uncleared snow waits for the plow", listOf("C12"),
        ),
        HkFiExtremeScenario(
            "S10", fi, HkFiExtremeRule.SNOWPLOW_GUARD, "VR 主線積雪 26 cm 未清限速 30 km/h 除雪車先行；25 cm 剛好不限",
            "VR main line: 26 cm uncleared runs behind the plow at 30 km/h", listOf("C13", "C14"),
        ),
        HkFiExtremeScenario(
            "S11", fi, HkFiExtremeRule.WINTER_POINTS, "赫爾辛基地鐵地面段 -31 °C 暴雪：加熱器不敵，鎖定直股並隨除雪車",
            "Helsinki metro open section at -31 °C in heavy snow: heaters overwhelmed", listOf("C15"),
        ),
        HkFiExtremeScenario(
            "S12", hk, HkFiExtremeRule.SENSOR_GUARD, "感測數值矛盾：香港 24 °C 回報積雪，拒絕並待人工確認",
            "Contradictory readings: snow reported in Hong Kong at 24 °C is refused", listOf("C16"),
        ),
    )

    // endregion

    // region Worked cases

    @Suppress("LongParameterList")
    private fun input(
        region: HkFiExtremeRegion,
        exposure: HkFiSegmentExposure,
        signal: Int,
        rain: Int,
        lowLying: Boolean,
        water: Int,
        temp: Int,
        snow: Int,
        cleared: Boolean,
        heater: Boolean,
        diverging: Boolean,
        speed: Int,
        underground: Int,
        openAir: Int,
    ) = HkFiExtremeOpsInput(region, exposure, signal, rain, lowLying, water, temp, snow, cleared, heater, diverging, speed, underground, openAir)

    private val tunnel = HkFiSegmentExposure.UNDERGROUND_TUNNEL
    private val harbour = HkFiSegmentExposure.CROSS_HARBOUR_TUNNEL
    private val grade = HkFiSegmentExposure.AT_GRADE
    private val viaduct = HkFiSegmentExposure.ELEVATED_VIADUCT
    private val bridge = HkFiSegmentExposure.SEA_CROSSING_BRIDGE

    val standardAuditCases: List<HkFiExtremeAuditCase> = listOf(
        HkFiExtremeAuditCase(
            "C01", "S01",
            input(hk, bridge, 9, 20, false, 0, 26, 0, true, true, false, 135, 9_000, 26_300),
            "C01 status=shelterWithdrawal speed=40 scope=withdrawToShelter headway=0 underground=254 capacity=127 flags=openAirWithdrawal,dischargeAtCurrentStation,proceedToShelter",
        ),
        HkFiExtremeAuditCase(
            "C02", "S01",
            input(hk, bridge, 8, 20, false, 0, 26, 0, true, true, false, 135, 9_000, 26_300),
            "C02 status=reducedService speed=40 scope=limitedService headway=1500 underground=254 capacity=666 flags=t8ReducedService",
        ),
        HkFiExtremeAuditCase(
            "C03", "S02",
            input(hk, grade, 8, 10, false, 0, 27, 0, true, true, false, 120, 4_000, 37_000),
            "C03 status=reducedService speed=60 scope=limitedService headway=1500 underground=97 capacity=666 flags=t8ReducedService",
        ),
        HkFiExtremeAuditCase(
            "C04", "S03",
            input(hk, viaduct, 10, 30, false, 0, 25, 0, true, true, false, 100, 20_000, 36_000),
            "C04 status=shelterWithdrawal speed=40 scope=withdrawToShelter headway=0 underground=357 capacity=142 flags=openAirWithdrawal,dischargeAtCurrentStation,proceedToShelter",
        ),
        HkFiExtremeAuditCase(
            "C05", "S04",
            input(hk, tunnel, 10, 40, false, 0, 25, 0, true, true, false, 80, 16_000, 0),
            "C05 status=undergroundCoreOnly speed=80 scope=undergroundShuttleOnly headway=2500 underground=1000 capacity=400 flags=undergroundCoreRetained,shortFormationShuttle",
        ),
        HkFiExtremeAuditCase(
            "C06", "S05",
            input(hk, harbour, 9, 30, false, 0, 26, 0, true, true, false, 120, 4_000, 37_000),
            "C06 status=undergroundCoreOnly speed=120 scope=undergroundShuttleOnly headway=2000 underground=97 capacity=48 flags=undergroundCoreRetained,shortFormationShuttle",
        ),
        HkFiExtremeAuditCase(
            "C07", "S06",
            input(hk, harbour, 0, 85, true, 80, 27, 0, true, true, false, 80, 14_000, 2_000),
            "C07 status=reducedService speed=40 scope=limitedService headway=1250 underground=875 capacity=800 flags=blackRainstorm,floodgateClosureAdvised,lowLyingTunnelSpeedCap",
        ),
        HkFiExtremeAuditCase(
            "C08", "S06",
            input(hk, harbour, 0, 69, true, 80, 27, 0, true, true, false, 80, 14_000, 2_000),
            "C08 status=normal speed=80 scope=fullNetwork headway=1000 underground=875 capacity=1000 flags=-",
        ),
        HkFiExtremeAuditCase(
            "C09", "S07",
            input(hk, viaduct, 8, 72, true, 49, 26, 0, true, true, false, 100, 20_000, 36_000),
            "C09 status=reducedService speed=60 scope=limitedService headway=1500 underground=357 capacity=666 flags=t8ReducedService,blackRainstorm",
        ),
        HkFiExtremeAuditCase(
            "C10", "S08",
            input(fi, grade, 0, 0, false, 0, -28, 10, false, false, true, 160, 0, 220_000),
            "C10 status=winterDegraded speed=40 scope=mainLineThroughOnly headway=1200 underground=0 capacity=833 flags=extremeCold,pointHeaterFailed,pointsLockedMainLine,divergingRouteRefused,pointsFrozenLimit",
        ),
        HkFiExtremeAuditCase(
            "C11", "S08",
            input(fi, grade, 0, 0, false, 0, -15, 5, true, false, true, 160, 0, 220_000),
            "C11 status=winterDegraded speed=160 scope=fullNetwork headway=1000 underground=0 capacity=1000 flags=pointHeaterFailed",
        ),
        HkFiExtremeAuditCase(
            "C12", "S09",
            input(fi, grade, 0, 0, false, 0, -8, 45, false, true, false, 40, 0, 12_000),
            "C12 status=snowStandby speed=0 scope=standbyForSnowplow headway=0 underground=0 capacity=0 flags=snowOverSafetyLimit,standbyForSnowplow",
        ),
        HkFiExtremeAuditCase(
            "C13", "S10",
            input(fi, grade, 0, 0, false, 0, -12, 26, false, true, false, 200, 1_000, 186_000),
            "C13 status=winterDegraded speed=30 scope=fullNetwork headway=1000 underground=5 capacity=1000 flags=snowOverSafetyLimit,snowplowLeads",
        ),
        HkFiExtremeAuditCase(
            "C14", "S10",
            input(fi, grade, 0, 0, false, 0, -20, 25, false, true, false, 200, 1_000, 186_000),
            "C14 status=winterDegraded speed=200 scope=fullNetwork headway=1200 underground=5 capacity=833 flags=extremeCold",
        ),
        HkFiExtremeAuditCase(
            "C15", "S11",
            input(fi, grade, 0, 0, false, 0, -31, 30, false, true, false, 80, 21_000, 22_000),
            "C15 status=winterDegraded speed=30 scope=mainLineThroughOnly headway=1200 underground=488 capacity=833 flags=extremeCold,heaterOverwhelmed,pointsLockedMainLine,pointsFrozenLimit,snowOverSafetyLimit,snowplowLeads",
        ),
        HkFiExtremeAuditCase(
            "C16", "S12",
            input(hk, grade, 8, 30, false, 0, 24, 5, true, true, false, 120, 4_000, 37_000),
            "C16 status=rejectedSensorConflict speed=0 scope=heldPendingVerification headway=0 underground=0 capacity=0 flags=rejectSnowInHongKong,rejectSnowAboveMeltPoint",
        ),
    )

    // endregion

    // region Consistency

    /** What is wrong with the registry; empty when it holds together. */
    fun problems(): List<String> {
        val found = ArrayList<String>()
        if (NORMAL_HEADWAY_MULTIPLIER_PERMILLE != PERMILLE_SCALE) {
            found.add("normalHeadwayMultiplierPermille is not permilleScale")
        }
        if (!(T8_HEADWAY_MULTIPLIER_PERMILLE <= T9_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE &&
                T9_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE <= T10_UNDERGROUND_HEADWAY_MULTIPLIER_PERMILLE)
        ) {
            found.add("T8 <= T9 <= T10 headway multipliers do not hold")
        }
        if (!(HEATER_OVERWHELMED_TEMP_C < POINT_FREEZE_LIMIT_TEMP_C && POINT_FREEZE_LIMIT_TEMP_C < EXTREME_COLD_TEMP_C &&
                EXTREME_COLD_TEMP_C < POINT_LOCK_TEMP_C)
        ) {
            found.add("the cold thresholds are out of order")
        }
        if (!(SNOW_SAFETY_LIMIT_CM < SNOW_STANDBY_LIMIT_CM)) found.add("snowSafetyLimitCm is not under snowStandbyLimitCm")
        if (!(MIN_PLAUSIBLE_TEMP_C < HEATER_OVERWHELMED_TEMP_C && SNOW_MELT_CONTRADICTION_TEMP_C < MAX_PLAUSIBLE_TEMP_C)) {
            found.add("the plausible temperature range does not hold the rules")
        }
        val names = HashSet<String>()
        for (constant in constants) {
            if (!names.add(constant.name)) found.add("constant ${constant.name} listed twice")
        }
        val owners = HashMap<String, Int>()
        for (assumption in pendingAssumptions) {
            for (name in assumption.constantNames) {
                owners[name] = (owners[name] ?: 0) + 1
                val constant = constants.firstOrNull { it.name == name }
                if (constant == null) {
                    found.add("${assumption.id} names unknown $name")
                    continue
                }
                if (constant.provenance != assumption.provenance) {
                    found.add("${assumption.id} holds $name of another provenance")
                }
            }
        }
        for (constant in constants) {
            if (owners[constant.name] != 1) found.add("${constant.name} is not in exactly one assumption")
        }
        if (standardScenarios.size != 12) found.add("${standardScenarios.size} scenarios, not 12")
        if (standardAuditCases.size != 16) found.add("${standardAuditCases.size} cases, not 16")
        if (standardScenarios.map { it.id }.toSet().size != standardScenarios.size) found.add("duplicate scenario id")
        if (standardAuditCases.map { it.id }.toSet().size != standardAuditCases.size) found.add("duplicate case id")
        if (standardScenarios.map { it.region }.toSet() != HkFiExtremeRegion.entries.toSet()) found.add("a region has no scenario")
        if (standardScenarios.map { it.rule }.toSet() != HkFiExtremeRule.entries.toSet()) found.add("a rule has no scenario")
        standardAuditCases.forEachIndexed { index, item ->
            val id = "C" + (if (index + 1 < 10) "0" else "") + (index + 1)
            if (item.id != id) found.add("case ${index + 1} is ${item.id}, not $id")
            if (!item.expectedLine.startsWith(item.id + " ")) found.add("${item.id} line does not start with its id")
            val scenario = standardScenarios.firstOrNull { it.id == item.scenarioID }
            if (scenario == null) {
                found.add("${item.id} names unknown scenario ${item.scenarioID}")
                return@forEachIndexed
            }
            if (item.id !in scenario.caseIDs) found.add("${scenario.id} does not list ${item.id}")
            if (scenario.region != item.input.region) found.add("${item.id} is set outside ${scenario.id}'s region")
        }
        for (scenario in standardScenarios) {
            if (scenario.caseIDs.isEmpty()) found.add("${scenario.id} has no case")
            for (caseID in scenario.caseIDs) {
                if (standardAuditCases.none { it.id == caseID && it.scenarioID == scenario.id }) {
                    found.add("${scenario.id} lists $caseID, which is not its case")
                }
            }
        }
        return found
    }

    // endregion
}
