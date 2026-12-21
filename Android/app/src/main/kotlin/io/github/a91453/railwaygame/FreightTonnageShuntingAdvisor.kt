package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.FreightTonnageRegistry as R

/**
 * Decision 1728: a dry-rail tonnage and siding estimate for the selected
 * freight service, a port of iOS
 * `Sources/GamePresentation/FreightTonnageShuntingAdvisor.swift` (decisions
 * 1629 and 1655) over the engine of decision 1562
 * ([RailFreightShuntingEngine]). Only the presentation layer uses the
 * result, including a refusal. Pure Kotlin: where iOS reads GameWorld (the
 * selection, the train's type and cars, the route's grades and posted curve
 * speeds) the caller hands in plain values; nothing here reads or changes
 * GameCore.
 */

/**
 * The train types iOS `FreightTonnageShuntingAdvisor.profile(for:type:)`
 * tells apart (GameCore `TrainType`); every other type is [OTHER], which
 * leads like the default R200.
 */
enum class FreightLeadTrainType {
    R100_CHU_KUANG,
    BLUE_TRAIN,
    R200_CHU_KUANG,
    E200_CHU_KUANG,
    E500_CHU_KUANG,
    MING_RI,
    FORMOSA_STAR,
    ALISHAN,
    OTHER,
}

/**
 * Only the stretches travelled by the service's pattern, in both directions
 * (iOS `FreightTonnageShuntingAdvisor.Track`): the steepest grade rounded up
 * to a whole permille, and the sharpest curve radius the slowest posted
 * curve speed stands for.
 */
data class FreightTonnageTrack(val gradePermille: Long, val radiusM: Long) {
    companion object {
        /** GameCore `CurveSpeedLimit.kmhSquaredPerMetre`: V² ÷ R × 100. */
        const val CURVE_KMH_SQUARED_PER_METRE = 1940L

        /** GameCore `CurveSpeedLimit.highest`: a curve gentler than this (km/h) has no limit. */
        const val CURVE_HIGHEST_KMH = 400L

        /**
         * The pure part of iOS `Track.init(journey:world:)`: the steepest
         * grade `rise / run` along the route (GameCore `TrackGrade`, level is
         * 0 / 1) and the slowest posted limit (km/h, [CURVE_HIGHEST_KMH] when
         * none is posted). The grade is |rise| × 1000 ÷ |run| rounded up,
         * worked out without overflow; the posted speed is inverted
         * conservatively (decision 217) and kept at the engine's radius floor.
         */
        fun of(steepestRise: Long, steepestRun: Long, slowestKmh: Long = CURVE_HIGHEST_KMH): FreightTonnageTrack {
            require(steepestRun != 0L) { "a grade needs a positive run" }
            val scaled = java.math.BigInteger.valueOf(steepestRise).abs().multiply(java.math.BigInteger.valueOf(1_000))
            val divided = scaled.divideAndRemainder(java.math.BigInteger.valueOf(steepestRun).abs())
            // Swift's Int(whole) traps beyond Int.max; longValueExact throws.
            val whole = divided[0].longValueExact()
            val grade = Math.addExact(whole, if (divided[1].signum() == 0) 0L else 1L)
            val inverted = Math.multiplyExact(Math.multiplyExact(slowestKmh, slowestKmh), 100L) / CURVE_KMH_SQUARED_PER_METRE
            return FreightTonnageTrack(grade, maxOf(R.CURVE_RADIUS_FLOOR_M, inverted))
        }
    }
}

class FreightTonnageShuntingAdvisor private constructor(
    val result: FreightTonnageResult,
    val region: AdvisorRailRegion,
    val totalTons: Long,
    private val siding: RailFreightShuntingSiding,
    private val axleKg: Long,
    private val marginM: Long,
    private val usesRegionalTrack: Boolean,
) {
    private data class Profile(val corridor: String, val lead: String, val wagon: String, val siding: String)

    val needsAction: Boolean get() = result.verdict != FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING

    val sidingWarning: Boolean
        get() = result.shunting != RailFreightShuntingVerdict.CLEAR && result.shunting != RailFreightShuntingVerdict.NOT_REACHED

    fun traction(language: AdvisorLanguage): String = when (result.verdict) {
        FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING ->
            language.pick("One locomotive is enough", "單機可牽引", "機関車1両でけん引可能")
        FreightTonnageVerdict.REQUIRE_BANKING_HELPER ->
            language.pick("Helper locomotive required", "需掛補機", "補機の連結が必要")
        FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED -> language.pick(
            "Split into ${result.parts} parts at the yard",
            "需於調車場解聯分 ${result.parts} 批",
            "操車場で${result.parts}編成に分割",
        )
        FreightTonnageVerdict.OVER_RATING_REJECTED ->
            language.pick("Rejected for excess tonnage", "牽引噸位超限拒收", "けん引定数を超えるため運転不可")
        FreightTonnageVerdict.AXLE_LOAD_EXCEEDED ->
            language.pick("Rejected for excess axle load", "軸重超限拒收", "軸重制限を超えるため運転不可")
    }

    fun tonnage(language: AdvisorLanguage): String {
        val trailing = AdvisorText.grouped(result.trailingTons)
        val rated = AdvisorText.grouped(result.ratedSingleTons)
        return language.pick(
            "Wagons $trailing t · Single-loco rating $rated t",
            "貨車重 $trailing 噸 · 單機額定牽引 $rated 噸",
            "貨車総重量 $trailing t · 単機のけん引定数 $rated t",
        )
    }

    fun summary(language: AdvisorLanguage): String {
        val grade = result.equivalentGradePermille
        val total = AdvisorText.grouped(totalTons)
        return language.pick(
            "Est. train weight $total t · Equivalent ruling grade $grade‰",
            "列車估算總重 $total 噸 · 等效限制坡度 $grade‰",
            "推定列車総重量 $total t · 換算勾配 $grade‰",
        )
    }

    fun shunting(language: AdvisorLanguage): String = when (result.shunting) {
        RailFreightShuntingVerdict.CLEAR -> language.pick("Cleared for siding entry", "可推進專用線", "専用線に進入可能")
        RailFreightShuntingVerdict.NOT_REACHED ->
            language.pick("Siding entry not assessed", "未進行專用線檢核", "専用線への進入は未判定")
        RailFreightShuntingVerdict.SIDING_AXLE_LOAD_EXCEEDED ->
            language.pick("Siding axle limit exceeded", "超過專用線軸重上限", "専用線の軸重制限を超過")
        RailFreightShuntingVerdict.CONSIST_TOO_LONG_FOR_SIDING ->
            language.pick("Train too long for siding", "超過股道有效長", "編成が線路有効長を超過")
        RailFreightShuntingVerdict.BUFFER_STOP_MARGIN_SHORT ->
            language.pick("Insufficient buffer stop clearance", "車擋裕度不足", "車止めまでの余裕が不足")
        RailFreightShuntingVerdict.PUSH_SPEED_TOO_HIGH ->
            language.pick("Propelling speed too high", "超過推進速限", "推進運転の制限速度を超過")
        RailFreightShuntingVerdict.YARD_ENTRY_SPEED_TOO_HIGH ->
            language.pick("Yard entry speed too high", "超過進場速限", "構内進入時の制限速度を超過")
        RailFreightShuntingVerdict.CROSSING_CUT_REQUIRED -> language.pick(
            "Crossing requires ${result.crossingCuts} separate moves",
            "平交道需分 ${result.crossingCuts} 次推進",
            "踏切では${result.crossingCuts}回に分けて推進",
        )
    }

    /** The siding figures, one per line; null when the train never reaches the siding. */
    fun sidingDetails(language: AdvisorLanguage): String? {
        if (result.shunting == RailFreightShuntingVerdict.NOT_REACHED) return null
        val length = result.consistLengthM
        val usable = siding.effectiveLengthM
        val axle = AdvisorText.grouped(axleKg)
        val limit = AdvisorText.grouped(siding.axleLoadLimitKg)
        val push = R.MAX_PUSH_SHUNT_SPEED_KMH
        val entry = R.MAX_YARD_ENTRY_SPEED_KMH
        val seconds = result.crossingOccupancySeconds
        val cap = R.CROSSING_OCCUPANCY_LIMIT_SECONDS
        return listOf(
            language.pick("Axle load $axle / $limit kg", "軸重 $axle / $limit 公斤", "軸重 $axle / $limit kg"),
            language.pick(
                "Entry length $length / $usable m · Reserve $marginM m at buffer stop",
                "入線長 $length / 有效長 $usable 公尺 · 車擋需留 $marginM 公尺",
                "進入時の編成長 $length / 有効長 $usable m · 車止めまで $marginM m 確保",
            ),
            language.pick(
                "Propelling $PUSH_KMH / $push km/h · Yard entry $ENTRY_KMH / $entry km/h",
                "推進 $PUSH_KMH / $push km/h · 進場 $ENTRY_KMH / $entry km/h",
                "推進 $PUSH_KMH / $push km/h · 構内進入 $ENTRY_KMH / $entry km/h",
            ),
            if (siding.levelCrossingWidthM == 0L) {
                language.pick("No level crossing", "無平交道", "踏切なし")
            } else {
                language.pick("Crossing closure $seconds / $cap s", "平交道封閉 $seconds / $cap 秒", "踏切遮断時間 $seconds / $cap 秒")
            },
        ).joinToString("\n")
    }

    fun note(language: AdvisorLanguage): String {
        val name = freightRegionName(region, language)
        return if (usesRegionalTrack) {
            language.pick(
                "$name · Dry track, regional route and siding estimates only",
                "$name · 依區域預設路線與專用線試算，假設軌面乾燥",
                "$name · 乾燥したレールと地域の標準路線・専用線での試算",
            )
        } else {
            language.pick(
                "$name · Dry track and simulated siding, estimate only",
                "$name · 乾軌與模擬專用線，僅供試算",
                "$name · 乾燥したレールと仮想の専用線での試算",
            )
        }
    }

    companion object {
        /** The world has no separate propelling or yard-entry movement. */
        const val PUSH_KMH = 15L
        const val ENTRY_KMH = 10L

        /** GameCore `Freight.tonsPerCar`: every car can carry this many tons. */
        const val GAME_TONS_PER_CAR = 40L

        /**
         * iOS `Selection.init?(world:train:)`: whether a train gets the card.
         * `assignedLineIsFreight` is null when the train has no line (and
         * false when its line is not found); a detached train keeps its cargo
         * until the next hourly settlement, and a passenger line always wins.
         */
        fun shows(assignedLineIsFreight: Boolean?, cargoTons: Long): Boolean =
            assignedLineIsFreight ?: (cargoTons != 0L)

        fun title(language: AdvisorLanguage): String = language.pick(
            "Freight tonnage and siding assessment",
            "貨運牽引噸位與專用線調車評估",
            "貨物列車のけん引定数と専用線の入換判定",
        )

        fun unavailable(language: AdvisorLanguage): String =
            language.pick("No estimate for this consist", "此編組無法試算", "この編成では試算できません")

        private fun profile(region: AdvisorRailRegion, type: FreightLeadTrainType?): Profile = when (region) {
            AdvisorRailRegion.TAIWAN -> if (type == FreightLeadTrainType.ALISHAN) {
                Profile("twAlishanMaterials", "afrDiesel", "twAggregateHopper", "twFenqihuMaterialsYard")
            } else {
                val lead = when (type ?: FreightLeadTrainType.R200_CHU_KUANG) {
                    FreightLeadTrainType.R100_CHU_KUANG, FreightLeadTrainType.BLUE_TRAIN -> "traR100"
                    FreightLeadTrainType.E200_CHU_KUANG -> "traE200"
                    FreightLeadTrainType.E500_CHU_KUANG, FreightLeadTrainType.MING_RI, FreightLeadTrainType.FORMOSA_STAR -> "traE500"
                    else -> "traR200"
                }
                Profile("twNorthLinkHeping", lead, "twCementHopper", "twHepingCementSilo")
            }
            AdvisorRailRegion.HONG_KONG -> Profile("hkEastRailFreight", "hkSandboxDiesel", "hkTankWagon", "hkHungHomFreightYard")
            AdvisorRailRegion.KANSAI -> Profile("jpTokaidoFreight", "jrfEF210", "jpKoki", "jpNagoyaFreightTerminal")
            AdvisorRailRegion.KYUSHU -> Profile("jpSanyoSenohachi", "jrfEF210", "jpKoki", "jpHiroshimaFreightTerminal")
            AdvisorRailRegion.ROVANIEMI -> Profile("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", "fiRovaniemiTimberYard")
        }

        /**
         * iOS `init?(region:type:cars:cargoTons:track:)`: the estimate, or
         * null when the consist is outside the engine's range or refused.
         * `track` null uses the region's corridor (iOS: no journey).
         */
        fun estimate(
            region: AdvisorRailRegion,
            type: FreightLeadTrainType? = null,
            cars: Long,
            cargoTons: Long,
            track: FreightTonnageTrack? = null,
        ): FreightTonnageShuntingAdvisor? {
            val profile = profile(region, type)
            if (cars < 1 || cars > R.WAGON_COUNT_CEILING || cargoTons < 0) return null
            val lead = R.locomotives.firstOrNull { it.id == profile.lead } ?: return null
            val wagon = R.wagons.firstOrNull { it.id == profile.wagon } ?: return null
            val base = R.corridors.firstOrNull { it.id == profile.corridor } ?: return null
            val siding = R.sidings.firstOrNull { it.id == profile.siding } ?: return null

            val corridor = base.copy(
                maxGradePermille = track?.gradePermille ?: base.maxGradePermille,
                minCurveRadiusM = track?.radiusM ?: base.minCurveRadiusM,
            )
            // Every GameCore car can carry 40 t, including on maps whose
            // simulated wagon has a smaller capacity. Keep all the cargo for
            // the axle and traction checks without changing the registry.
            val gameWagon = wagon.copy(payloadCapacityTons = maxOf(wagon.payloadCapacityTons, GAME_TONS_PER_CAR))
            val catalog = FreightTonnageCatalog(R.locomotives, listOf(gameWagon), listOf(corridor), listOf(siding))
            // The engine models identical wagons. Round a partial load up per
            // wagon so the rating never overlooks a ton on board.
            val payload = cargoTons / cars + if (cargoTons % cars == 0L) 0 else 1
            val request = FreightTonnageRequest(
                corridorId = corridor.id, leadLocomotiveId = lead.id, wagonId = wagon.id, wagonCount = cars,
                payloadTonsPerWagon = payload, weather = FreightTonnageWeather.DRY, sidingId = siding.id,
                pushSpeedKmh = PUSH_KMH, yardEntrySpeedKmh = ENTRY_KMH,
            )
            val result = try {
                RailFreightShuntingEngine.evaluate(request, catalog)
            } catch (refused: RailFreightShuntingException) {
                return null
            }
            fun perAxle(tons: Long, axles: Long): Long =
                (Math.addExact(Math.multiplyExact(tons, R.KILOGRAMS_PER_TONNE), axles) - 1) / axles
            return FreightTonnageShuntingAdvisor(
                result = result,
                region = region,
                totalTons = Math.addExact(lead.massTons, result.trailingTons),
                siding = siding,
                axleKg = maxOf(perAxle(lead.massTons, lead.axles), perAxle(wagon.tareTons + payload, wagon.axles)),
                marginM = RailFreightShuntingEngine.bufferMarginM(wagon.cargo),
                usesRegionalTrack = track == null,
            )
        }
    }
}

/** iOS `RailDiscoveryRegion.name(in:)`. */
private fun freightRegionName(region: AdvisorRailRegion, language: AdvisorLanguage): String = when (region) {
    AdvisorRailRegion.TAIWAN -> language.pick("Taiwan", "台灣", "台湾")
    AdvisorRailRegion.KYUSHU -> language.pick("Kyushu, Japan", "日本九州", "日本・九州")
    AdvisorRailRegion.KANSAI -> language.pick("Kansai, Japan", "日本京阪神", "日本・京阪神")
    AdvisorRailRegion.HONG_KONG -> language.pick("Hong Kong", "香港", "香港")
    AdvisorRailRegion.ROVANIEMI -> language.pick("Rovaniemi, Finland", "芬蘭羅瓦涅米", "フィンランド・ロヴァニエミ")
}
