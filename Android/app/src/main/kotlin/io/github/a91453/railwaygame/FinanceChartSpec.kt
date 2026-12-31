package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.floor

/*
 * Decision 2093: the Android 1:1 port of iOS's finance chart contract
 * (`Sources/GamePresentation/FinanceChartSpec.swift`, together with the pure
 * value projections from `FinanceHistory.swift` and `LineReportText.swift`
 * that build its five charts).
 *
 * Each chart's series always share one y axis: money and people never share a
 * scale (decision 176, decision 179, UI health check H). Pure Kotlin: no
 * Android, no GameCore call, no locale. Change iOS first:
 * `FinanceChartSpecTest` reads the Swift sources directly and holds this file
 * to them.
 */

/** What a chart's y axis counts (iOS `ChartAxis`). */
enum class ChartAxis(val rawValue: String) {
    /** Dollars. */
    MONEY("money"),

    /** Passengers or riders. */
    PEOPLE("people"),

    /** A whole percent of seats (decision 472's fullest sections). */
    PERCENT("percent"),
}

/** One series of a chart: one value per x, `null` where there is none (iOS `ChartSeries`). */
data class ChartSeries(
    /** Its name in the legend and to screen readers. */
    val name: String,
    val mark: Mark,
    /** One value per x of the chart: dollars, people or percent, as the chart's axis. */
    val values: List<Double?>,
) {
    enum class Mark(val rawValue: String) {
        BARS("bars"),
        LINE("line"),

        /** A dashed line over bars. */
        DASHED_LINE("dashedLine"),
    }
}

/** A finance chart specification (iOS `ChartSpec`). */
data class ChartSpec(
    val title: String,
    /** What x is ("Period", "Day"). */
    val xTitle: String,
    /** Each x, spoken: "Day 12", "Days 8–14", "Year 2". */
    val xLabels: List<String>,
    val axis: ChartAxis,
    val series: List<ChartSeries>,
    /** The sentence a screen reader reads first. */
    val summary: String,
    val language: AdvisorLanguage,
) {
    /**
     * The names the legend lists: only a chart of more than one series needs
     * one (a single series is named by the chart's title).
     */
    val legendNames: List<String>
        get() = if (series.size > 1) series.map { it.name } else emptyList()

    /** The y axis's name. */
    val yTitle: String
        get() = when (axis) {
            ChartAxis.MONEY -> language.pick("Dollars", "金額", "金額")
            ChartAxis.PEOPLE -> language.pick("People", "人數", "人数")
            ChartAxis.PERCENT -> language.pick("Percent full", "滿載率", "乗車率")
        }

    /**
     * A value on the y axis, spoken: "NT$ 1,234", "1,234 people", or "87%".
     * Rounds halves away from zero, matching Swift `Double.rounded()`.
     */
    fun valueText(value: Double): String {
        val whole = roundHalfAwayFromZero(value)
        return when (axis) {
            ChartAxis.MONEY -> AdvisorText.moneyText(Math.multiplyExact(whole, 100L))
            ChartAxis.PEOPLE -> {
                val grouped = AdvisorText.grouped(whole)
                language.pick("$grouped people", "$grouped 人", "${grouped}人")
            }
            ChartAxis.PERCENT -> "$whole%"
        }
    }

    /**
     * The lowest and highest values, with zero in the range (and the seats,
     * 100%, on a chart of percent).
     */
    val valueRange: ClosedFloatingPointRange<Double>
        get() {
            val values = series.flatMap { it.values }.filterNotNull()
            val floorValue = if (axis == ChartAxis.PERCENT) 100.0 else 0.0
            val low = minOf(0.0, values.minOrNull() ?: 0.0)
            val high = maxOf(floorValue, values.maxOrNull() ?: 0.0)
            return low..(if (high > low) high else low + 1.0)
        }
}

/** How far back a trend chart looks (iOS `FinanceTrendRange`). */
enum class FinanceTrendRange(
    val rawValue: String,
    /** Days of one bucket: 1, 7, 30, or 360 (closed calendar years have no fixed length). */
    val bucketDays: Long,
    /** How many buckets: 30 days, 13 weeks, 12 thirty-day periods, or up to 50 closed years. */
    val bucketCount: Int,
) {
    THIRTY_DAYS("thirtyDays", 1L, 30),
    NINETY_DAYS("ninetyDays", 7L, 13),
    ONE_YEAR("oneYear", 30L, 12),
    ALL_YEARS("allYears", 360L, FinanceHistory.KEPT_YEARS),
    ;

    fun displayName(language: AdvisorLanguage): String = when (this) {
        THIRTY_DAYS -> language.pick("30 days", "30 天", "30日")
        NINETY_DAYS -> language.pick("90 days", "90 天", "90日")
        ONE_YEAR -> language.pick("1 year", "1 年", "1年")
        ALL_YEARS -> language.pick("All years", "歷年", "全期間")
    }
}

/**
 * One day's ledger totals in cents (iOS `DayAccount` fields read by
 * `FinanceHistory`).
 */
data class FinanceDayAccount(
    val day: Long,
    val fareRevenueCents: Long = 0L,
    val operatingCostCents: Long = 0L,
    val maintenanceCostCents: Long = 0L,
    val energyCostCents: Long = 0L,
    val staffCostCents: Long = 0L,
    val interestCostCents: Long = 0L,
    val fareTrips: Long = 0L,
    val propertyRevenueCents: Long = 0L,
    val propertyCostCents: Long = 0L,
    val taxCostCents: Long = 0L,
    val freightRevenueCents: Long = 0L,
) {
    /** Running railway cost (`DayAccount.totalCost`). */
    val totalCostCents: Long
        get() = operatingCostCents + maintenanceCostCents + energyCostCents + staffCostCents
}

/**
 * One closed calendar year's income totals in cents (iOS `AnnualStatement`
 * fields read by `FinanceHistory`).
 */
data class FinanceAnnualStatement(
    val year: Long,
    val fareRevenueCents: Long = 0L,
    val freightRevenueCents: Long = 0L,
    val propertyRevenueCents: Long = 0L,
    val totalCostCents: Long = 0L,
    val propertyCostCents: Long = 0L,
    val interestCostCents: Long = 0L,
    val taxCostCents: Long = 0L,
)

/** One bucket of a trend chart (iOS `FinanceTrendPoint`), money in cents. */
data class FinanceTrendPoint(
    /** The bucket's first day (a closed year's first day for [FinanceTrendRange.ALL_YEARS]). */
    val startDay: Long,
    /** Its last day, inclusive. */
    val endDay: Long,
    val fareRevenueCents: Long,
    val freightRevenueCents: Long,
    val propertyRevenueCents: Long,
    /** Every cash cost: running, property upkeep/tax, interest and profit tax. */
    val costCents: Long,
    /** Passengers who paid, or `null` where it was not kept (closed years). */
    val trips: Long?,
) {
    val id: Long get() = startDay

    val revenueCents: Long
        get() = fareRevenueCents + freightRevenueCents + propertyRevenueCents

    /** Revenue less cost: positive is a profit. */
    val netProfitCents: Long
        get() = revenueCents - costCents

    /**
     * The bucket's x value on a chart's axis: the day it starts on (from day 1),
     * or the closed year (from year 1).
     */
    fun axisKey(range: FinanceTrendRange): String =
        if (range == FinanceTrendRange.ALL_YEARS) {
            "${GameHolidayCalendar.yearOfDay(startDay) + 1L}"
        } else {
            "${maxOf(startDay, 0L) + 1L}"
        }

    /** "Day 12", "Days 8–14", or for a closed year "Year 2". */
    fun label(range: FinanceTrendRange, language: AdvisorLanguage): String = when (range) {
        FinanceTrendRange.ALL_YEARS -> {
            val year = GameHolidayCalendar.yearOfDay(startDay) + 1L
            language.pick("Year $year", "第 $year 年", "${year}年目")
        }
        FinanceTrendRange.THIRTY_DAYS -> {
            val day = startDay + 1L
            language.pick("Day $day", "第 $day 天", "${day}日目")
        }
        FinanceTrendRange.NINETY_DAYS, FinanceTrendRange.ONE_YEAR -> {
            val from = maxOf(startDay, 0L) + 1L
            val to = maxOf(endDay, 0L) + 1L
            language.pick("Days $from–$to", "第 $from–$to 天", "${from}〜${to}日目")
        }
    }

    /** A tapped bucket's numbers, on one line. */
    fun detailText(range: FinanceTrendRange, language: AdvisorLanguage): String {
        val revenue = AdvisorText.moneyText(revenueCents)
        val cost = AdvisorText.moneyText(costCents)
        val parts = mutableListOf(
            label(range, language),
            language.pick("revenue $revenue", "收入 $revenue", "収入 $revenue"),
            language.pick("cost $cost", "成本 $cost", "費用 $cost"),
            if (netProfitCents < 0L) {
                val loss = AdvisorText.moneyText(0L - netProfitCents)
                language.pick("loss $loss", "虧損 $loss", "損失 $loss")
            } else {
                val profit = AdvisorText.moneyText(netProfitCents)
                language.pick("profit $profit", "利潤 $profit", "利益 $profit")
            },
        )
        if (trips != null) {
            parts += language.pick("$trips passengers", "旅客 $trips 人", "旅客 ${trips}人")
        }
        return parts.joinToString(" · ")
    }

    companion object {
        /** Converts integer cents to dollars as `Double`, matching Swift `FinanceTrendPoint.dollars`. */
        fun dollars(cents: Long): Double = cents.toDouble() / 100.0
    }
}

/** The buckets of one trend range, oldest first (iOS `FinanceHistory`). */
data class FinanceHistory(
    val range: FinanceTrendRange,
    val points: List<FinanceTrendPoint>,
    val fareRevenueCents: Long,
    val previousFareRevenueCents: Long,
    val trips: Long?,
    val previousTrips: Long?,
) {
    val isEmpty: Boolean get() = points.isEmpty()

    /** Whether a chart of passengers has anything to draw (closed years have no count). */
    val hasTrips: Boolean get() = points.any { it.trips != null }

    val fareChangePercent: Int?
        get() = percentChange(previousFareRevenueCents, fareRevenueCents)

    val tripsChangePercent: Int?
        get() {
            val current = trips ?: return null
            val previous = previousTrips ?: return null
            return percentChange(previous, current)
        }

    /**
     * What a screen reader reads, and the line above the charts:
     * "Last 30 days: fares up 12%, passengers down 3%".
     *
     * Matches Swift `DisplayLanguage.base`: Japanese uses English's `": "` and
     * `", "` separators when joining non-empty parts, and its translated
     * empty-state template when empty.
     */
    fun summaryText(language: AdvisorLanguage): String {
        val window = when (range) {
            FinanceTrendRange.THIRTY_DAYS -> language.pick("Last 30 days", "過去 30 天", "過去30日")
            FinanceTrendRange.NINETY_DAYS -> language.pick("Last 90 days", "過去 90 天", "過去90日")
            FinanceTrendRange.ONE_YEAR -> language.pick("Last year", "過去 1 年", "過去1年")
            FinanceTrendRange.ALL_YEARS -> language.pick("Latest closed year", "最近一個決算年度", "直近の決算年度")
        }
        if (points.isEmpty()) {
            return language.pick(
                "$window: nothing to show yet.",
                "$window：還沒有資料。",
                "$window：まだ表示するデータがありません。",
            )
        }
        val parts = mutableListOf(
            changeText(language.pick("fares", "票收", "運賃"), fareChangePercent, language),
        )
        if (hasTrips) {
            parts += changeText(language.pick("passengers", "旅客", "旅客"), tripsChangePercent, language)
        }
        val useEnglishPunctuation = language != AdvisorLanguage.TRADITIONAL_CHINESE
        val colon = if (useEnglishPunctuation) ": " else "："
        val comma = if (useEnglishPunctuation) ", " else "、"
        return window + colon + parts.joinToString(comma)
    }

    private fun spec(
        title: String,
        axis: ChartAxis,
        series: List<ChartSeries>,
        summary: String,
        language: AdvisorLanguage,
    ): ChartSpec = ChartSpec(
        title = title,
        xTitle = language.pick("Period", "期間", "期間"),
        xLabels = points.map { it.label(range, language) },
        axis = axis,
        series = series,
        summary = summary,
        language = language,
    )

    /**
     * Revenue by source as bars, fares always and freight and rent only where
     * there was any, and cost as a dashed line: all in dollars.
     */
    fun revenueChart(language: AdvisorLanguage): ChartSpec {
        val sources: List<Pair<String, (FinanceTrendPoint) -> Long>> = listOf(
            language.pick("Fares", "票價收入", "運賃") to { it.fareRevenueCents },
            language.pick("Freight", "貨運收入", "貨物") to { it.freightRevenueCents },
            language.pick("Rent", "物業租金", "賃料収入") to { it.propertyRevenueCents },
        )
        val series = mutableListOf<ChartSeries>()
        sources.forEachIndexed { index, (name, selector) ->
            if (index == 0 || points.any { selector(it) != 0L }) {
                series += ChartSeries(
                    name = name,
                    mark = ChartSeries.Mark.BARS,
                    values = points.map { FinanceTrendPoint.dollars(selector(it)) },
                )
            }
        }
        series += ChartSeries(
            name = language.pick("Cost", "成本", "費用"),
            mark = ChartSeries.Mark.DASHED_LINE,
            values = points.map { FinanceTrendPoint.dollars(it.costCents) },
        )
        return spec(
            title = language.pick("Revenue and cost", "收入與成本", "収入と費用"),
            axis = ChartAxis.MONEY,
            series = series,
            summary = summaryText(language),
            language = language,
        )
    }

    /** Net profit as bars, in dollars. */
    fun profitChart(language: AdvisorLanguage): ChartSpec {
        val losses = points.count { it.netProfitCents < 0L }
        val inProfit = points.size - losses
        val total = points.size
        val summary = language.pick(
            "$inProfit of $total periods in profit",
            "$total 段期間中 $inProfit 段獲利",
            "${total}期間中${inProfit}期間が黒字",
        )
        val series = listOf(
            ChartSeries(
                name = language.pick("Net profit", "淨利", "純利益"),
                mark = ChartSeries.Mark.BARS,
                values = points.map { FinanceTrendPoint.dollars(it.netProfitCents) },
            ),
        )
        return spec(
            title = language.pick("Net profit", "淨利", "純利益"),
            axis = ChartAxis.MONEY,
            series = series,
            summary = summary,
            language = language,
        )
    }

    /** Passengers as a line, where they were counted. */
    fun tripsChart(language: AdvisorLanguage): ChartSpec {
        val series = listOf(
            ChartSeries(
                name = language.pick("Passengers", "旅客數", "旅客数"),
                mark = ChartSeries.Mark.LINE,
                values = points.map { it.trips?.toDouble() },
            ),
        )
        return spec(
            title = language.pick("Passengers", "旅客數", "旅客数"),
            axis = ChartAxis.PEOPLE,
            series = series,
            summary = summaryText(language),
            language = language,
        )
    }

    companion object {
        /** `CompanyAccounts.keptDays` in GameCore. */
        const val KEPT_DAYS: Int = 732

        /** `CompanyAccounts.keptYears` in GameCore. */
        const val KEPT_YEARS: Int = 50

        /** `GameTime.secondsPerDay` in GameCore. */
        const val SECONDS_PER_DAY: Long = 86_400L

        /** Floor division of game clock seconds into day index (`FinanceHistory.floorDay`). */
        fun floorDay(seconds: Long): Long {
            val quotient = seconds / SECONDS_PER_DAY
            return if (seconds % SECONDS_PER_DAY < 0L) quotient - 1L else quotient
        }

        /**
         * The history of [range] as of day [today] (the day in progress is the
         * last one in the window), mirroring `FinanceHistory.make(_:accounts:today:)`.
         */
        fun make(
            range: FinanceTrendRange,
            days: List<FinanceDayAccount> = emptyList(),
            years: List<FinanceAnnualStatement> = emptyList(),
            today: Long = 0L,
        ): FinanceHistory = when (range) {
            FinanceTrendRange.ALL_YEARS -> years(years)
            FinanceTrendRange.THIRTY_DAYS,
            FinanceTrendRange.NINETY_DAYS,
            FinanceTrendRange.ONE_YEAR,
            -> windowed(range, days, today)
        }

        private fun windowed(
            range: FinanceTrendRange,
            days: List<FinanceDayAccount>,
            today: Long,
        ): FinanceHistory {
            val size = range.bucketDays
            val count = range.bucketCount.toLong()
            val first = today - size * count + 1L
            val byDay = days.associateBy { it.day }

            fun bucket(start: Long): FinanceTrendPoint {
                var fare = 0L
                var freight = 0L
                var property = 0L
                var cost = 0L
                var trips = 0L
                var day = start
                val endExclusive = start + size
                while (day < endExclusive) {
                    val account = byDay[day]
                    if (account != null) {
                        fare += account.fareRevenueCents
                        freight += account.freightRevenueCents
                        property += account.propertyRevenueCents
                        cost += account.totalCostCents + account.propertyCostCents + account.interestCostCents + account.taxCostCents
                        trips += account.fareTrips
                    }
                    day += 1L
                }
                return FinanceTrendPoint(
                    startDay = start,
                    endDay = start + size - 1L,
                    fareRevenueCents = fare,
                    freightRevenueCents = freight,
                    propertyRevenueCents = property,
                    costCents = cost,
                    trips = trips,
                )
            }

            val points = List(range.bucketCount) { index -> bucket(first + index.toLong() * size) }
            val before = List(range.bucketCount) { index -> bucket(first - (count - index.toLong()) * size) }
            val kept = points.dropWhile { it.revenueCents == 0L && it.costCents == 0L && it.trips == 0L }
            val comparable = days.size >= KEPT_DAYS ||
                (days.firstOrNull()?.let { first - size * count >= it.day } ?: false)
            return FinanceHistory(
                range = range,
                points = kept,
                fareRevenueCents = points.sumOf { it.fareRevenueCents },
                previousFareRevenueCents = if (comparable) before.sumOf { it.fareRevenueCents } else 0L,
                trips = points.sumOf { it.trips ?: 0L },
                previousTrips = if (comparable) before.sumOf { it.trips ?: 0L } else null,
            )
        }

        private fun years(statements: List<FinanceAnnualStatement>): FinanceHistory {
            val points = statements.map { statement ->
                FinanceTrendPoint(
                    startDay = GameHolidayCalendar.day(statement.year, 1, 1),
                    endDay = GameHolidayCalendar.day(statement.year + 1L, 1, 1) - 1L,
                    fareRevenueCents = statement.fareRevenueCents,
                    freightRevenueCents = statement.freightRevenueCents,
                    propertyRevenueCents = statement.propertyRevenueCents,
                    costCents = statement.totalCostCents + statement.propertyCostCents + statement.interestCostCents + statement.taxCostCents,
                    trips = null,
                )
            }
            return FinanceHistory(
                range = FinanceTrendRange.ALL_YEARS,
                points = points,
                fareRevenueCents = points.lastOrNull()?.fareRevenueCents ?: 0L,
                previousFareRevenueCents = points.dropLast(1).lastOrNull()?.fareRevenueCents ?: 0L,
                trips = null,
                previousTrips = null,
            )
        }

        /**
         * The change from [previous] to [current], in whole percent rounded
         * half away from zero; `null` when [previous] is not positive.
         */
        internal fun percentChange(previous: Long, current: Long): Int? {
            if (previous <= 0L) return null
            val change = (current.toDouble() - previous.toDouble()) / previous.toDouble() * 100.0
            return Math.toIntExact(roundHalfAwayFromZero(change))
        }

        private fun changeText(name: String, percent: Int?, language: AdvisorLanguage): String {
            if (percent == null) {
                return language.pick(
                    "$name have no earlier period to compare with",
                    "${name}沒有更早的期間可比",
                    "${name}は比較できる前の期間がありません",
                )
            }
            if (percent == 0) {
                return language.pick("$name unchanged", "${name}持平", "${name}は横ばい")
            }
            val size = abs(percent)
            return if (percent > 0) {
                language.pick("$name up $size%", "${name}成長 $size%", "${name}は${size}%増")
            } else {
                language.pick("$name down $size%", "${name}下降 $size%", "${name}は${size}%減")
            }
        }
    }
}

/** One day of a line's report: money in cents (iOS `LineOperatingDay`). */
data class LineOperatingDay(
    val day: Long,
    val riders: Long,
    val fareRevenueCents: Long,
    val costCents: Long,
    /** The fullest a train was as it left a stop, in whole percent. */
    val peakLoadPercent: Int,
    val trainDistance: Long = 0L,
) {
    val id: Long get() = day

    /** Fares less the line's own running costs. */
    val profitCents: Long get() = fareRevenueCents - costCents
}

/** A line's operating report (iOS `LineReport`, decision 179). */
data class LineReport(
    val lineId: Long,
    val name: String,
    val today: LineOperatingDay? = null,
    val yesterday: LineOperatingDay? = null,
    /** Completed days kept, oldest first. */
    val days: List<LineOperatingDay>,
) {
    val totalFaresCents: Long get() = days.sumOf { it.fareRevenueCents }
    val totalCostCents: Long get() = days.sumOf { it.costCents }
    val totalProfitCents: Long get() = totalFaresCents - totalCostCents
    val totalRiders: Long get() = days.sumOf { it.riders }

    /**
     * Cost as a whole percent of fares over the days kept (営業係数 / 營業比):
     * 100 breaks even, more loses; `null` before any fares.
     */
    val operatingRatioPercent: Int?
        get() {
            val fares = totalFaresCents
            if (fares <= 0L) return null
            return ((totalCostCents * 100L + fares / 2L) / fares).toInt()
        }

    /** The line's row text in the lines list. */
    fun rowText(language: AdvisorLanguage): String {
        val last = yesterday
        if (last == null) {
            val current = today ?: return language.pick(
                "No record of yesterday yet",
                "昨日還沒有紀錄",
                "昨日の記録はまだありません",
            )
            val riders = AdvisorText.grouped(current.riders)
            val fares = AdvisorText.moneyText(current.fareRevenueCents)
            return listOf(
                language.pick(
                    "Today so far (through last hour): $riders riders",
                    "今日（截至上個整點）$riders 人次",
                    "今日（直近の正時まで）：利用者${riders}人",
                ),
                language.pick("fares $fares", "票收 $fares", "運賃$fares"),
                language.pick("peak ${current.peakLoadPercent}%", "尖峰 ${current.peakLoadPercent}%", "ピーク${current.peakLoadPercent}%"),
            ).joinToString(" · ")
        }
        val riders = AdvisorText.grouped(last.riders)
        val fares = AdvisorText.moneyText(last.fareRevenueCents)
        val profit = AdvisorText.moneyText(last.profitCents)
        return listOf(
            language.pick("Yesterday $riders riders", "昨日 $riders 人次", "昨日 利用者${riders}人"),
            language.pick("fares $fares", "票收 $fares", "運賃$fares"),
            language.pick("profit $profit", "損益 $profit", "利益 $profit"),
            language.pick("peak ${last.peakLoadPercent}%", "尖峰 ${last.peakLoadPercent}%", "ピーク${last.peakLoadPercent}%"),
        ).joinToString(" · ")
    }

    /** The totals over the days kept, on one line (also what screen readers read for the charts). */
    fun summaryText(language: AdvisorLanguage): String {
        if (days.isEmpty()) {
            return language.pick("No days recorded yet.", "還沒有每日紀錄。", "日別の記録はまだありません。")
        }
        val riders = AdvisorText.grouped(totalRiders)
        val fares = AdvisorText.moneyText(totalFaresCents)
        val cost = AdvisorText.moneyText(totalCostCents)
        val profit = AdvisorText.moneyText(totalProfitCents)
        val parts = mutableListOf(
            language.pick("Last ${days.size} days", "最近 ${days.size} 天", "過去${days.size}日"),
            language.pick("$riders riders", "$riders 人次", "${riders}人"),
            language.pick("fares $fares", "票收 $fares", "運賃$fares"),
            language.pick("cost $cost", "成本 $cost", "費用 $cost"),
            language.pick("profit $profit", "損益 $profit", "利益 $profit"),
        )
        operatingRatioPercent?.let { ratio ->
            parts += language.pick("operating ratio $ratio%", "營業比 $ratio%", "営業係数$ratio%")
        }
        return parts.joinToString(" · ")
    }

    /** A tapped day's numbers, on one line. */
    fun dayText(day: LineOperatingDay, language: AdvisorLanguage): String {
        val number = day.day + 1L
        val riders = AdvisorText.grouped(day.riders)
        val fares = AdvisorText.moneyText(day.fareRevenueCents)
        val cost = AdvisorText.moneyText(day.costCents)
        val profit = AdvisorText.moneyText(day.profitCents)
        return listOf(
            language.pick("Day $number", "第 $number 天", "${number}日目"),
            language.pick("$riders riders", "$riders 人次", "${riders}人"),
            language.pick("fares $fares", "票收 $fares", "運賃$fares"),
            language.pick("cost $cost", "成本 $cost", "費用 $cost"),
            language.pick("profit $profit", "損益 $profit", "利益 $profit"),
            language.pick("peak ${day.peakLoadPercent}%", "尖峰 ${day.peakLoadPercent}%", "ピーク${day.peakLoadPercent}%"),
        ).joinToString(" · ")
    }

    private fun spec(
        title: String,
        axis: ChartAxis,
        series: List<ChartSeries>,
        language: AdvisorLanguage,
    ): ChartSpec = ChartSpec(
        title = title,
        xTitle = language.pick("Day", "日", "日付"),
        xLabels = days.map {
            val number = it.day + 1L
            language.pick("Day $number", "第 $number 天", "${number}日目")
        },
        axis = axis,
        series = series,
        summary = summaryText(language),
        language = language,
    )

    /**
     * Riders each day as bars. The day's profit has a chart of its own
     * ([profitChart]), not a line on this one's scale of people.
     */
    fun ridersChart(language: AdvisorLanguage): ChartSpec {
        val series = listOf(
            ChartSeries(
                name = language.pick("Riders", "人次", "利用者"),
                mark = ChartSeries.Mark.BARS,
                values = days.map { it.riders.toDouble() },
            ),
        )
        return spec(
            title = language.pick("Riders by day", "每日運量", "日別利用者"),
            axis = ChartAxis.PEOPLE,
            series = series,
            language = language,
        )
    }

    /** Fares less the line's running costs each day, as bars in dollars. */
    fun profitChart(language: AdvisorLanguage): ChartSpec {
        val series = listOf(
            ChartSeries(
                name = language.pick("Profit", "損益", "損益"),
                mark = ChartSeries.Mark.BARS,
                values = days.map { it.profitCents.toDouble() / 100.0 },
            ),
        )
        return spec(
            title = language.pick("Profit by day", "每日損益", "日別利益"),
            axis = ChartAxis.MONEY,
            series = series,
            language = language,
        )
    }
}

/**
 * IEEE 754 round-to-nearest-or-away-from-zero to `Long`, matching Swift's
 * `Int64(value.rounded())` (unlike `Math.round`, which rounds `-0.5` to `0`).
 */
internal fun roundHalfAwayFromZero(value: Double): Long {
    require(value.isFinite()) { "Cannot round non-finite value: $value" }
    val magnitude = abs(value)
    val rounded = if (magnitude >= 4_503_599_627_370_496.0) {
        value
    } else {
        val truncated = floor(magnitude)
        val roundedMag = if (magnitude - truncated >= 0.5) truncated + 1.0 else truncated
        if (value < 0.0) -roundedMag else roundedMag
    }
    if (rounded < -9_223_372_036_854_775_808.0 || rounded >= 9_223_372_036_854_775_808.0) {
        throw ArithmeticException("Rounded value out of Long range: $value")
    }
    return rounded.toLong()
}
