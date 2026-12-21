package io.github.a91453.railwaygame

/*
 * Decision 1729: iOS decision 1616's reading of the player's network for
 * decision 1578's engine (`HSRAirCompetitionPricingAdvisor.swift`), in pure
 * Kotlin. The world reads (the longest line, its trains' fare class, its
 * patterns, its delays, GameCore's fare between its ends) are the
 * presenter's; this file takes their results and returns iOS's quote, fare
 * ceiling and sentences. Nothing is kept and no rule reads any of it.
 */

/** Where a corridor's average delay was read from. */
sealed interface CorridorDelaySource {
    /** The line's finished trips. */
    data class FinishedTrips(val count: Int) : CorridorDelaySource

    /** The lateness of the line's trains running now. */
    data class TrainsRunning(val count: Int) : CorridorDelaySource

    /** Nothing recorded yet: the corridor is priced as on time. */
    data object NoRecord : CorridorDelaySource
}

/** What riders will pay over a corridor, against the fare asked (cents). */
data class CorridorPricingHealth(
    val fareNowCents: Long,
    val fareProposedCents: Long,
    /** [fareNowCents] times the engine's tolerance, in whole dollars, rounded down. */
    val fareCeilingCents: Long,
    /** The engine's tolerance, in thousandths of the reference fare. */
    val tolerancePermille: Int,
) {
    enum class Level {
        /** On time: the fare can go above today's. */
        PREMIUM_ROOM,

        /** The fare asked is within what riders will pay. */
        WITHIN_CEILING,

        /** The fare asked is above what riders will pay. */
        OVER_CEILING,
    }

    val level: Level
        get() = when {
            fareProposedCents > fareCeilingCents -> Level.OVER_CEILING
            tolerancePermille > HSRAirCompetitionPricingConstants.PERMILLE_DENOMINATOR -> Level.PREMIUM_ROOM
            else -> Level.WITHIN_CEILING
        }
}

/** Decision 1578's quote of the company's longest passenger line, and what the fares card says of it. */
data class CorridorPricingCompetitionInsight(
    val lineId: Long,
    val lineName: String,
    /** The corridor's length, stop to stop, in whole kilometres (at least 1). */
    val km: Int,
    val tier: HSRAirCompetitionPricingRailTier,
    val pattern: HSRAirCompetitionPricingServicePattern,
    /** Whether the rival is flights (a corridor of 150 km or more). */
    val comparesWithFlights: Boolean,
    val averageDelayMinutes: Int,
    val delaySource: CorridorDelaySource,
    val health: CorridorPricingHealth,
    val railShareBps: Int,
    val rivalShareBps: Int,
    /** What the average delay adds to the time riders feel (3.01 times it). */
    val railDelayPenaltyMinutes: Int,
    val railTolerancePermille: Int,
    val demandPermille: Int,
    val railSatisfactionPermille: Int,
    val corridorText: String,
    val delayText: String,
    val healthText: String,
    /** Rail against flights, for a corridor of 150 km or more. */
    val airText: String?,
) {
    /** Whether the line counts as on time: an average delay of a minute at most. */
    val isPunctual: Boolean
        get() = averageDelayMinutes <= HSRAirCompetitionPricingConstants.PUNCTUAL_DELAY_MINUTES
}

object HSRAirCompetitionPricingAdvisor {
    /** World units in a metre (GameCore's `WorldCoordinate.unitsPerMetre`). */
    const val UNITS_PER_METRE = 64L

    /** World units in a kilometre. */
    const val UNITS_PER_KILOMETRE = UNITS_PER_METRE * 1_000L

    /** GameCore's `FareRules.standardFare`, the default flat fare (cents). */
    const val STANDARD_FARE_CENTS = 1_500L

    /** GameCore's `HighSpeed.centsPerKilometre`. */
    const val HIGH_SPEED_CENTS_PER_KILOMETRE = 135L

    private val C = HSRAirCompetitionPricingConstants

    /** The integer square root, rounded down (iOS `squareRoot`, Newton's method). */
    fun squareRoot(value: Long): Long {
        if (value <= 1L) return maxOf(0L, value)
        var root = value
        var next = (root + 1) / 2
        while (next < root) {
            root = next
            next = (root + value / root) / 2
        }
        return root
    }

    /** Whole kilometres, half up, at least 1. */
    fun kilometres(units: Long): Int = maxOf(1L, (units + UNITS_PER_KILOMETRE / 2) / UNITS_PER_KILOMETRE)
        .coerceAtMost(Int.MAX_VALUE.toLong()).toInt()

    /**
     * iOS `tier(of:km:in:)`: a high-speed line is high-speed rail; a line
     * with a train of the limited express fare class or dearer a limited
     * express; one dearer than the standard or with a pattern that passes
     * stations a rapid service; any other a local service. A tier that does
     * not run as far as the line is raised to the first that does; `null`
     * when none does.
     */
    fun tierOf(
        isHighSpeed: Boolean,
        limitedExpressFare: Boolean,
        dearerThanStandard: Boolean,
        mostStationsPassed: Int,
        km: Int,
    ): HSRAirCompetitionPricingRailTier? {
        val tier = when {
            isHighSpeed -> HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN
            limitedExpressFare -> HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS
            dearerThanStandard || mostStationsPassed > 0 -> HSRAirCompetitionPricingRailTier.RAPID_REGIONAL
            else -> HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL
        }
        return raised(tier, km)
    }

    /** [tier], or the first tier above it that runs [km]; `null` when none does. */
    fun raised(tier: HSRAirCompetitionPricingRailTier, km: Int): HSRAirCompetitionPricingRailTier? {
        val tiers = HSRAirCompetitionPricingRailTier.entries
        for (index in tier.ordinal until tiers.size) {
            val rule = HSRAirCompetitionPricingRegistry.standard.tierRule(tiers[index]) ?: continue
            if (km <= rule.maxKm) return tiers[index]
        }
        return null
    }

    /**
     * A high-speed line's pattern: direct when its fastest pattern passes at
     * least half the stations between its ends, semi-fast when fewer, and
     * all-stop without one; every other tier all-stop.
     */
    fun pattern(tier: HSRAirCompetitionPricingRailTier, mostStationsPassed: Int, stopCount: Int): HSRAirCompetitionPricingServicePattern {
        if (tier != HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN) return HSRAirCompetitionPricingServicePattern.ALL_STOP
        if (mostStationsPassed <= 0) return HSRAirCompetitionPricingServicePattern.ALL_STOP
        return if (mostStationsPassed * 2 >= maxOf(1, stopCount - 2)) {
            HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS
        } else {
            HSRAirCompetitionPricingServicePattern.SEMI_FAST
        }
    }

    /** The parallel line a corridor too short for flights is set against: the tier below, all-stop. */
    fun parallelTier(below: HSRAirCompetitionPricingRailTier): HSRAirCompetitionPricingRailTier = when (below) {
        HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN -> HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS
        HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS -> HSRAirCompetitionPricingRailTier.RAPID_REGIONAL
        HSRAirCompetitionPricingRailTier.RAPID_REGIONAL, HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL ->
            HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL
    }

    /**
     * iOS `averageDelay`'s rounding: [totalDelaySeconds] (early arrivals
     * already counted as none) over [count], whole minutes half up, at most
     * the engine's longest; 0 when nothing was counted.
     */
    fun averageDelayMinutes(totalDelaySeconds: Long, count: Long): Int {
        if (count <= 0L) return 0
        val total = maxOf(0L, totalDelaySeconds)
        val minutes = (total + 60L * count / 2) / (60L * count)
        return minOf(minutes, C.MAX_MINUTES).toInt()
    }

    /** GameCore's `HighSpeed.fare(squaredDistance:)`: 1.35 dollars a kilometre, whole dollars half up. */
    fun highSpeedFareCents(squaredDistanceUnits: Long): Long {
        val units = squareRoot(maxOf(0L, squaredDistanceUnits))
        val dollars = (units * HIGH_SPEED_CENTS_PER_KILOMETRE + 3_200_000L) / 6_400_000L
        return dollars * 100L
    }

    /**
     * iOS `corridorFare` under GameCore's default rules (the standard flat
     * fare) with no real high-speed fare table: on a high-speed line the
     * high-speed fare when that is more.
     */
    fun defaultCorridorFareCents(squaredDistanceUnits: Long, highSpeed: Boolean): Long {
        var fare = STANDARD_FARE_CENTS
        if (highSpeed) fare = maxOf(fare, highSpeedFareCents(squaredDistanceUnits))
        return fare
    }

    /** The engine's case for a corridor: flights from 150 km, else the parallel tier below, all-stop. */
    fun corridorCase(
        tier: HSRAirCompetitionPricingRailTier,
        pattern: HSRAirCompetitionPricingServicePattern,
        km: Int,
        delayMinutes: Int,
        railFare: Long,
    ): HSRAirCompetitionPricingCase {
        val flights = km >= C.AIR_MINIMUM_KM
        return HSRAirCompetitionPricingCase(
            id = "corridor", title = "", tier = tier, pattern = pattern,
            rival = if (flights) HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR else HSRAirCompetitionPricingRivalMode.PARALLEL_RAIL,
            rivalTier = if (flights) null else parallelTier(tier),
            rivalPattern = if (flights) null else HSRAirCompetitionPricingServicePattern.ALL_STOP,
            km = km.toLong(), railInVehicleMinutes = 0, rivalInVehicleMinutes = 0,
            railDelayMinutes = delayMinutes.toLong(), rivalDelayMinutes = 0,
            railFare = railFare, rivalFare = 0, rivalCancelPermille = 0, dailyTrips = 0, expected = "",
        )
    }

    /** Basis points to whole percent, half up. */
    fun percent(bps: Long): Long = (bps + 50) / 100

    /** iOS `Money.wholeText` in TWD: "NT$12,345", no space after the sign. */
    fun wholeText(cents: Long): String = "NT$" + AdvisorText.grouped(AdvisorText.wholeDollars(cents))

    fun tierText(
        tier: HSRAirCompetitionPricingRailTier,
        pattern: HSRAirCompetitionPricingServicePattern,
        language: AdvisorLanguage,
    ): String = when (tier) {
        HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN -> when (pattern) {
            HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS ->
                language.pick("express high-speed rail", "高速鐵路直達車", "高速鉄道（速達タイプ）")
            HSRAirCompetitionPricingServicePattern.SEMI_FAST ->
                language.pick("semi-fast high-speed rail", "高速鐵路跳站車", "高速鉄道（主要駅停車タイプ）")
            HSRAirCompetitionPricingServicePattern.ALL_STOP ->
                language.pick("all-stations high-speed rail", "高速鐵路站站停", "高速鉄道（各駅停車タイプ）")
        }
        HSRAirCompetitionPricingRailTier.LIMITED_EXPRESS -> language.pick("a limited express", "特急列車", "特急列車")
        HSRAirCompetitionPricingRailTier.RAPID_REGIONAL -> language.pick("a rapid service", "快速列車", "快速列車")
        HSRAirCompetitionPricingRailTier.COMMUTER_LOCAL -> language.pick("a local service", "區間車", "普通列車")
    }

    fun delayText(minutes: Int, felt: Int, source: CorridorDelaySource, language: AdvisorLanguage): String {
        if (source == CorridorDelaySource.NoRecord) {
            return language.pick(
                "No delays recorded yet, so riders count it as on time.",
                "還沒有誤點紀錄，旅客先當它準點。",
                "遅延の記録がまだないため、乗客は定時運行とみなします。",
            )
        }
        if (minutes <= C.PUNCTUAL_DELAY_MINUTES) {
            return language.pick(
                "On time (average delay $minutes min): riders accept a higher fare.",
                "準點（平均誤點 $minutes 分）：旅客願意付高一點的票價。",
                "定時運行（平均遅延 $minutes 分）：乗客は高めの運賃も受け入れます。",
            )
        }
        return language.pick(
            "Average delay $minutes min feels like $felt min to riders, about three times as long.",
            "平均誤點 $minutes 分，旅客感覺像 $felt 分，約三倍長。",
            "平均遅延 $minutes 分は、乗客には $felt 分、約3倍に感じられます。",
        )
    }

    fun healthText(health: CorridorPricingHealth, language: AdvisorLanguage): String {
        val ceiling = wholeText(health.fareCeilingCents)
        val proposed = wholeText(health.fareProposedCents)
        return when (health.level) {
            CorridorPricingHealth.Level.OVER_CEILING -> language.pick(
                "This fare, $proposed end to end, is above the $ceiling riders will pay: expect fewer riders.",
                "這個票價全程 $proposed，高過旅客願意付的 $ceiling：搭的人會變少。",
                "この運賃は全区間 $proposed で、乗客が払える $ceiling を超えています。利用者が減る見込みです。",
            )
            CorridorPricingHealth.Level.PREMIUM_ROOM, CorridorPricingHealth.Level.WITHIN_CEILING -> language.pick(
                "Riders will pay up to $ceiling end to end; this fare charges $proposed.",
                "旅客全程最多願意付 $ceiling；這個票價收 $proposed。",
                "乗客は全区間で最大 $ceiling まで払います。この運賃は $proposed です。",
            )
        }
    }

    fun airText(quote: HSRAirCompetitionPricingQuote, language: AdvisorLanguage): String {
        val rail = percent(quote.railShareBps)
        val air = percent(quote.rivalShareBps)
        return language.pick(
            "Against flights this far: trains about $rail% of travellers, planes $air%.",
            "這個距離和飛機比：火車約載 $rail% 旅客，飛機 $air%。",
            "この距離での飛行機との比較：鉄道が旅客の約 $rail%、飛行機が $air%。",
        )
    }

    /**
     * iOS `corridorCompetitionInsight(for:in:)` after its world reads: the
     * fare charged now ([fareNowCents]) is the engine's reference fare, the
     * fare asked ([fareProposedCents]) that reference moved by the same
     * ratio; the fare riders will pay comes back as the fare now times the
     * engine's tolerance. `null` where iOS returns `nil` (no fare, a tier
     * that does not run the pattern or distance).
     */
    @Suppress("LongParameterList")
    fun insight(
        lineId: Long,
        lineName: String,
        km: Int,
        tier: HSRAirCompetitionPricingRailTier,
        pattern: HSRAirCompetitionPricingServicePattern,
        averageDelayMinutes: Int,
        delaySource: CorridorDelaySource,
        fareNowCents: Long,
        fareProposedCents: Long,
        language: AdvisorLanguage,
    ): CorridorPricingCompetitionInsight? {
        val reference = HSRAirCompetitionPricingEngine.railFare(tier, pattern, km.toLong()) ?: return null
        if (fareNowCents <= 0L) return null
        val scaled = java.math.BigInteger.valueOf(reference)
            .multiply(java.math.BigInteger.valueOf(fareProposedCents))
            .divide(java.math.BigInteger.valueOf(fareNowCents))
        val offered = scaled.max(java.math.BigInteger.ONE).min(java.math.BigInteger.valueOf(C.MAX_FARE)).toLong()
        val railFare = if (fareProposedCents == fareNowCents) 0L else offered
        val testCase = corridorCase(tier, pattern, km, averageDelayMinutes, railFare)
        val quote = (HSRAirCompetitionPricingEngine.quote(testCase) as? HSRAirCompetitionPricingResult.Success)?.quote
            ?: return null

        val ceilingCents = fareNowCents * quote.railTolerancePermille / 1_000 / 100 * 100
        val health = CorridorPricingHealth(
            fareNowCents = fareNowCents,
            fareProposedCents = fareProposedCents,
            fareCeilingCents = ceilingCents,
            tolerancePermille = quote.railTolerancePermille.toInt(),
        )
        val tierText = tierText(tier, pattern, language)
        val flights = testCase.rival == HSRAirCompetitionPricingRivalMode.DOMESTIC_AIR
        return CorridorPricingCompetitionInsight(
            lineId = lineId,
            lineName = lineName,
            km = km,
            tier = tier,
            pattern = pattern,
            comparesWithFlights = flights,
            averageDelayMinutes = averageDelayMinutes,
            delaySource = delaySource,
            health = health,
            railShareBps = quote.railShareBps.toInt(),
            rivalShareBps = quote.rivalShareBps.toInt(),
            railDelayPenaltyMinutes = quote.railDelayPenaltyMinutes.toInt(),
            railTolerancePermille = quote.railTolerancePermille.toInt(),
            demandPermille = quote.demandPermille.toInt(),
            railSatisfactionPermille = quote.railSatisfactionPermille.toInt(),
            corridorText = language.pick(
                "Longest line $lineName: about $km km, run as $tierText.",
                "最長的路線 $lineName：約 $km 公里，以${tierText}計。",
                "最長路線 $lineName：約 $km km、${tierText}として計算。",
            ),
            delayText = delayText(averageDelayMinutes, quote.railDelayPenaltyMinutes.toInt(), delaySource, language),
            healthText = healthText(health, language),
            airText = if (flights) airText(quote, language) else null,
        )
    }

    /**
     * iOS `airRouteRailCompetitionHint(for:km:in:)` after its world reads:
     * how a train would share a corridor of the flight's [km] with the
     * planes, or `null` under 150 km or beyond the farthest a train runs.
     * With the company's high-speed line ([ownLineName]) its [pattern] and
     * [delayMinutes]; without one, pass [HSRAirCompetitionPricingServicePattern.SUPER_EXPRESS] and 0.
     */
    fun airRouteRailCompetitionHint(
        km: Int,
        ownLineName: String?,
        pattern: HSRAirCompetitionPricingServicePattern,
        delayMinutes: Int,
        language: AdvisorLanguage,
    ): String? {
        if (km < C.AIR_MINIMUM_KM || km > C.MAX_KM) return null
        val testCase = corridorCase(HSRAirCompetitionPricingRailTier.HIGH_SPEED_SHINKANSEN, pattern, km, delayMinutes, 0L)
        val quote = (HSRAirCompetitionPricingEngine.quote(testCase) as? HSRAirCompetitionPricingResult.Success)?.quote
            ?: return null
        val rail = percent(quote.railShareBps)
        val air = percent(quote.rivalShareBps)
        if (ownLineName != null) {
            return language.pick(
                "If high-speed rail like $ownLineName (average delay $delayMinutes min) ran these $km km, trains would carry about $rail% of travellers and planes $air%.",
                "若有像 $ownLineName（平均誤點 $delayMinutes 分）的高速鐵路跑這 $km 公里，火車約載 $rail% 旅客，飛機 $air%。",
                "$ownLineName（平均遅延 $delayMinutes 分）のような高速鉄道がこの $km km を走れば、鉄道が旅客の約 $rail%、飛行機が $air% を運びます。",
            )
        }
        return language.pick(
            "If an on-time direct high-speed line ran these $km km, trains would carry about $rail% of travellers and planes $air%.",
            "若有準點的高速鐵路直達車跑這 $km 公里，火車約載 $rail% 旅客，飛機 $air%。",
            "定時運行の高速鉄道速達タイプがこの $km km を走れば、鉄道が旅客の約 $rail%、飛行機が $air% を運びます。",
        )
    }
}
