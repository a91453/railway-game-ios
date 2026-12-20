package io.github.a91453.railwaygame

/**
 * Decision 1720: today's trips as the operations overview settles them, a
 * port of iOS `Sources/GamePresentation/TripSettlements.swift` (ARCHITECTURE
 * decision 224, 1C, "今天的結算"; decision 223, point 5): the day's finished
 * trips, how many ran on time, what they earned, and the latest of them one
 * by one, read from the trip log. Pure Kotlin: the caller hands in the trip
 * log's rows, the clock and the names; nothing here reads GameCore.
 */

/** One row of GameCore's trip log, as the settlement reads it (iOS `Trip`). */
data class SettlementTripRecord(
    val trainId: Long,
    val lineId: Long?,
    /** The station names; `null` for a station the world no longer has ("?"). */
    val fromStation: String?,
    val toStation: String?,
    /** Seconds of game time at its last stop, `null` while still running. */
    val arrivalSeconds: Long?,
    val isInterrupted: Boolean,
    val isDeadhead: Boolean,
    /** `true` late, `false` on time, `null` not judged (counts as neither). */
    val isLate: Boolean?,
    /** Seconds late at its last stop, when known. */
    val delaySeconds: Long?,
    /** Its line's share of what its riders paid, in TWD cents. */
    val fareCents: Long,
)

/** One finished trip (iOS `TripSettlements.Entry`). */
data class TripSettlementEntry(
    val trainId: Long,
    val trainName: String,
    val lineId: Long?,
    /** The line's badge code (decision 216), or `null`. */
    val lineCode: String?,
    val from: String,
    val to: String,
    /** When it arrived at its last stop, in seconds of game time. */
    val arrival: Long,
    /** Its trip's takings, TWD cents. */
    val fareCents: Long,
    /** Minutes late at its last stop when late (decision 207), else `null`. */
    val lateMinutes: Long?,
) {
    val id: String get() = "$trainId|$arrival"
    val isLate: Boolean get() = lateMinutes != null

    /** "Taipei → Hsinchu". */
    val routeText: String get() = "$from → $to"

    /** "+NT$13.4k", "+NT$1.3萬". */
    fun fareText(language: AdvisorLanguage): String = "+" + AdvisorText.shortMoney(fareCents, language)

    /** "+6 min" for a late trip, else `null`. */
    fun lateText(language: AdvisorLanguage): String? =
        lateMinutes?.let { language.pick("+$it min", "+$it 分", "+${it}分") }

    /** The stamp beside it: "On time" or "Late". */
    fun stampText(language: AdvisorLanguage): String =
        if (isLate) language.pick("Late", "誤", "遅れ") else language.pick("On time", "準", "定刻")
}

/** Today's finished trips, settled (iOS `TripSettlements`). */
data class TripSettlements(
    /** Today's finished trips with riders (not empty runs, not stopped on the way). */
    val completed: Int,
    /** Of those, how many were on time. */
    val onTime: Int,
    /** What they earned together, TWD cents. */
    val faresCents: Long,
    /** The latest of them, the latest first, at most the limit asked. */
    val entries: List<TripSettlementEntry>,
) {
    /** The share on time in whole percent, or `null` with no trip yet. */
    val onTimePercent: Int? get() = if (completed == 0) null else onTime * 100 / completed
}

object TripSettlementAdvisor {
    const val SECONDS_PER_DAY = 86_400L
    const val SECONDS_PER_MINUTE = 60L
    const val DEFAULT_LIMIT = 8

    /** iOS `TrainRoster.floorDivide`: division rounded toward minus infinity. */
    fun floorDivide(value: Long, divisor: Long): Long = Math.floorDiv(value, divisor)

    /**
     * Today's trips of the log (`nowSeconds` of game time), with the `limit`
     * latest as entries. `trainNames` and `lineCodes` are by id; a train the
     * world no longer has is named "".
     */
    fun settle(
        trips: List<SettlementTripRecord>,
        nowSeconds: Long,
        trainNames: Map<Long, String> = emptyMap(),
        lineCodes: Map<Long, String> = emptyMap(),
        limit: Int = DEFAULT_LIMIT,
    ): TripSettlements {
        val today = floorDivide(nowSeconds, SECONDS_PER_DAY) * SECONDS_PER_DAY
        val finished = trips.filter { trip ->
            val arrival = trip.arrivalSeconds
            arrival != null && !trip.isInterrupted && !trip.isDeadhead && arrival >= today
        }
        val latest = finished.sortedWith(
            compareByDescending<SettlementTripRecord> { it.arrivalSeconds!! }.thenByDescending { it.trainId },
        )
        val entries = latest.take(maxOf(0, limit)).map { trip ->
            TripSettlementEntry(
                trainId = trip.trainId,
                trainName = trainNames[trip.trainId] ?: "",
                lineId = trip.lineId,
                lineCode = trip.lineId?.let { lineCodes[it] },
                from = trip.fromStation ?: "?",
                to = trip.toStation ?: "?",
                arrival = trip.arrivalSeconds!!,
                fareCents = trip.fareCents,
                lateMinutes = if (trip.isLate == true) (trip.delaySeconds ?: 0L) / SECONDS_PER_MINUTE else null,
            )
        }
        return TripSettlements(
            completed = finished.size,
            onTime = finished.count { it.isLate == false },
            faresCents = finished.sumOf { it.fareCents },
            entries = entries,
        )
    }
}

/**
 * Decision 1720: the e-ticket clearing estimate under today's settlement, a
 * port of iOS `Sources/GamePresentation/TodayICClearingSummary.swift`
 * (decision 1623) with the card rules, the operators and the largest
 * remainder split of decision 1566 it reads. A what-if in game money: the
 * trip log has neither payment methods nor gate legs, so all of today's fares
 * count as one card payment and each operator of the region's card system is
 * weighted by its starting fare (an example, not the day's real legs). Whole
 * numbers throughout: `allocations` add up to `operatorNet`, and
 * `operatorNet + clearingFee == gross`.
 */
data class TodayICClearingSummary(
    val gross: Long,
    val clearingFee: Long,
    val operatorNet: Long,
    val allocations: List<Allocation>,
    val feePermille: Long,
    val systemName: String,
    val basis: String,
    val netLabel: String,
    val feeLabel: String,
    val splitLabel: String,
    val ruleSummary: String,
) {
    data class Allocation(val name: String, val amountCents: Long)

    /** "Example split by starting fare · TRA NT$ 3 · …". */
    fun splitText(): String = splitLabel + " · " + allocations.joinToString(" · ") { "${it.name} ${amountText(it.amountCents)}" }

    /** Cents are kept visible where whole dollars would hide a fee or a share. */
    fun amountText(cents: Long): String = if (cents % 100 == 0L) AdvisorText.moneyText(cents) else AdvisorText.centsText(cents)

    /** The card systems of decision 1566. */
    enum class CardSystem { EASY_CARD_NTD, MANACA_SUICA_JPY, OCTOPUS_HKD, WALTTI_EUR }

    /** What of a card rule the estimate reads (iOS `RailICFareClearingCardRule`). */
    data class CardRule(val system: CardSystem, val clearingFeePermille: Long, val sameStationWindowSec: Long)

    /** What of an operator the estimate reads (iOS `RailICFareClearingOperator`), in registry order. */
    data class Operator(val id: String, val system: CardSystem, val name: String, val baseFareMinor: Long)

    companion object {
        const val PERMILLE_DENOMINATOR = 1_000L

        /** `RailICFareClearingRegistry.standard.cardRules` (game values). */
        val cardRules: List<CardRule> = listOf(
            CardRule(CardSystem.EASY_CARD_NTD, 20, 300),
            CardRule(CardSystem.MANACA_SUICA_JPY, 10, 300),
            CardRule(CardSystem.OCTOPUS_HKD, 15, 1_200),
            CardRule(CardSystem.WALTTI_EUR, 5, 300),
        )

        /** `RailICFareClearingRegistry.standard.operators`, in the registry's order (the tie order). */
        val operators: List<Operator> = listOf(
            Operator("tra", CardSystem.EASY_CARD_NTD, "臺鐵", 15),
            Operator("trtc", CardSystem.EASY_CARD_NTD, "臺北捷運", 20),
            Operator("tymetro", CardSystem.EASY_CARD_NTD, "桃園機場捷運", 30),
            Operator("meitetsu", CardSystem.MANACA_SUICA_JPY, "名鐵犬山線", 170),
            Operator("nagoya-subway", CardSystem.MANACA_SUICA_JPY, "名古屋市營地下鐵鶴舞線", 210),
            Operator("jr-east", CardSystem.MANACA_SUICA_JPY, "JR東日本中央・總武緩行線", 150),
            Operator("tokyo-metro", CardSystem.MANACA_SUICA_JPY, "東京地下鐵東西線", 180),
            Operator("mtr", CardSystem.OCTOPUS_HKD, "港鐵屯馬線", 550),
            Operator("light-rail", CardSystem.OCTOPUS_HKD, "輕鐵", 590),
            Operator("linkkari", CardSystem.WALTTI_EUR, "Linkkari 市區公車", 320),
            Operator("player-line", CardSystem.WALTTI_EUR, "玩家羅瓦涅米路線", 320),
        )

        /**
         * iOS `RailICFareClearingGateEngine.allocate`: `total` split by
         * `weights`, rounded down, the units left over to the largest
         * remainders, ties to the earlier weight.
         */
        fun allocate(total: Long, weights: List<Long>): List<Long> {
            if (weights.isEmpty()) return emptyList()
            val whole = weights.sum()
            if (whole <= 0) return listOf(total) + List(weights.size - 1) { 0L }
            val shares = weights.map { total * it / whole }.toMutableList()
            val remainders = weights.map { total * it % whole }
            val left = total - shares.sum()
            val order = weights.indices.sortedWith { a, b ->
                if (remainders[a] != remainders[b]) remainders[b].compareTo(remainders[a]) else a.compareTo(b)
            }
            for (index in order.take(left.toInt())) shares[index] += 1
            return shares
        }

        /**
         * The estimate for today's `completed` trips and their `faresCents`,
         * or `null` with no trip or no takings. A map outside the regions
         * follows Taiwan's rules, as iOS does for a blank map.
         */
        fun estimate(
            region: AdvisorRailRegion?,
            completed: Int,
            faresCents: Long,
            language: AdvisorLanguage,
        ): TodayICClearingSummary? {
            if (completed <= 0 || faresCents <= 0) return null
            fun label(en: String, zh: String, ja: String) = language.pick(en, zh, ja)
            // Kansai and Kyushu share the sample operators and weights of decision 1566.
            val (system, systemName) = when (region ?: AdvisorRailRegion.TAIWAN) {
                AdvisorRailRegion.TAIWAN -> CardSystem.EASY_CARD_NTD to label("EasyCard", "悠遊卡", "悠遊カード")
                AdvisorRailRegion.HONG_KONG -> CardSystem.OCTOPUS_HKD to label("Octopus", "八達通", "オクトパスカード")
                AdvisorRailRegion.KANSAI -> CardSystem.MANACA_SUICA_JPY to label("ICOCA card", "ICOCA 卡", "ICOCAカード")
                AdvisorRailRegion.KYUSHU -> CardSystem.MANACA_SUICA_JPY to label("SUGOCA / nimoca", "SUGOCA／nimoca", "SUGOCA・nimoca")
                AdvisorRailRegion.ROVANIEMI -> CardSystem.WALTTI_EUR to label("Waltti card", "Waltti 卡", "Walttiカード")
            }
            val rule = cardRules.firstOrNull { it.system == system } ?: return null
            val members = operators.filter { it.system == system }
            val weights = members.map { it.baseFareMinor }
            val totalWeight = weights.sum()
            if (totalWeight <= 0) return null

            // floor(gross * rate / 1000) without multiplying a day of fares by the rate.
            val rate = rule.clearingFeePermille
            val whole = faresCents / PERMILLE_DENOMINATOR
            val remainder = faresCents % PERMILLE_DENOMINATOR
            val clearingFee = whole * rate + remainder * rate / PERMILLE_DENOMINATOR
            val operatorNet = faresCents - clearingFee

            // Each full weight cycle gives each operator exactly its weight;
            // only the residual needs the largest remainder split.
            val cycles = operatorNet / totalWeight
            val residual = operatorNet % totalWeight
            val extras = allocate(residual, weights)
            fun operatorName(op: Operator): String = when (op.id) {
                "tra" -> label("TRA", "台鐵", "台鉄")
                "trtc" -> label("Taipei Metro", "北捷", "台北MRT")
                "tymetro" -> label("Taoyuan Airport MRT", "機捷", "桃園空港MRT")
                "mtr" -> label("MTR", "港鐵", "香港MTR")
                "light-rail" -> label("Light Rail", "輕鐵", "ライトレール")
                "meitetsu" -> label("Meitetsu", "名鐵", "名鉄")
                "nagoya-subway" -> label("Nagoya Subway", "名古屋地下鐵", "名古屋市営地下鉄")
                "jr-east" -> label("JR East", "JR 東日本", "JR東日本")
                "tokyo-metro" -> label("Tokyo Metro", "東京地下鐵", "東京メトロ")
                "linkkari" -> label("Linkkari buses", "Linkkari 公車", "Linkkariバス")
                "player-line" -> label("Your line", "自營路線", "自社線")
                else -> op.name
            }
            val allocations = members.zip(extras).map { (op, extra) ->
                Allocation(operatorName(op), cycles * op.baseFareMinor + extra)
            }
            val trips = if (completed == 1) "trip" else "trips"
            val minutes = rule.sameStationWindowSec / TripSettlementAdvisor.SECONDS_PER_MINUTE
            return TodayICClearingSummary(
                gross = faresCents,
                clearingFee = clearingFee,
                operatorNet = operatorNet,
                allocations = allocations,
                feePermille = rate,
                systemName = systemName,
                basis = label(
                    "Estimate if all $completed $trips paid by card", "$completed 班全額刷卡試算", "${completed}便すべてをIC決済とした試算",
                ),
                netLabel = label("Net to operators", "業者淨收", "事業者の手取り"),
                feeLabel = label("Clearing fee", "清分中心手續費", "精算手数料") + " ($rate‰)",
                splitLabel = if (system == CardSystem.MANACA_SUICA_JPY) {
                    label("Sample clearing split (starting fare)", "跨區 IC 拆帳示意（起步票價模型）", "IC精算の配分モデル例（初乗り運賃比）")
                } else {
                    label("Example split by starting fare", "依起步票價拆帳示例", "初乗り運賃に応じた配分例")
                },
                ruleSummary = label(
                    "Free exit at the same station within $minutes min", "同站進出 $minutes 分鐘內免費", "同じ駅での入出場は${minutes}分以内なら無料",
                ),
            )
        }

        /** iOS `init?(world:settled:language:)`: the whole day's totals, not only the latest entries. */
        fun estimate(region: AdvisorRailRegion?, settled: TripSettlements, language: AdvisorLanguage): TodayICClearingSummary? =
            estimate(region, settled.completed, settled.faresCents, language)
    }
}
