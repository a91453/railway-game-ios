package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier

/**
 * Decision 2093: the Android 1:1 port of iOS's `FinanceChartSpec.swift`
 * (together with the `FinanceHistory` and `LineReport` chart projections).
 *
 * First runs every test case of `Tests/GamePresentationTests/FinanceChartSpecTests.swift`
 * by matching names and numbers, then tests rounding, ranges, trilingual copy,
 * history windowing and line reports, and finally reads the Swift sources and
 * Japanese translation tables directly to guard against silent drift.
 */
class FinanceChartSpecTest {
    private fun history(freight: Boolean, property: Boolean = false): FinanceHistory {
        val days = (100L..129L).map { day ->
            FinanceDayAccount(
                day = day,
                fareRevenueCents = 50_000L,
                operatingCostCents = if (day == 110L) 90_000L else 30_000L,
                fareTrips = 40L,
                freightRevenueCents = if (freight && day == 120L) 12_000L else 0L,
                propertyRevenueCents = if (property && day == 125L) 8_500L else 0L,
            )
        }
        return FinanceHistory.make(FinanceTrendRange.THIRTY_DAYS, days = days, today = 129L)
    }

    // region iOS's cases (Tests/GamePresentationTests/FinanceChartSpecTests.swift)

    @Test
    fun theRevenueChartListsTheCostLineInItsLegend() {
        val chart = history(freight = false).revenueChart(AdvisorLanguage.ENGLISH)
        assertEquals(ChartAxis.MONEY, chart.axis)
        assertEquals(listOf("Fares", "Cost"), chart.legendNames)
        assertEquals(listOf(ChartSeries.Mark.BARS, ChartSeries.Mark.DASHED_LINE), chart.series.map { it.mark })
        assertEquals("Day 101", chart.xLabels.first())
        assertEquals(500.0, chart.series[0].values.first())
        assertEquals(300.0, chart.series[1].values.first())

        val withFreight = history(freight = true).revenueChart(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals(listOf("票價收入", "貨運收入", "成本"), withFreight.legendNames)
        assertEquals("金額", withFreight.yTitle)
    }

    @Test
    fun profitAndPassengersHaveChartsOfTheirOwn() {
        val sample = history(freight = false)
        val profit = sample.profitChart(AdvisorLanguage.ENGLISH)
        assertEquals(ChartAxis.MONEY, profit.axis)
        assertEquals("one series: the title names it", emptyList<String>(), profit.legendNames)
        assertEquals("29 of 30 periods in profit", profit.summary)
        assertEquals(-400.0, profit.series[0].values[10])
        assertEquals(-400.0..200.0, profit.valueRange)

        val trips = sample.tripsChart(AdvisorLanguage.ENGLISH)
        assertEquals(ChartAxis.PEOPLE, trips.axis)
        assertEquals(listOf(ChartSeries.Mark.LINE), trips.series.map { it.mark })
        assertEquals("1,234 people", trips.valueText(1_234.0))
        assertEquals(AdvisorText.moneyText(-40_000L), profit.valueText(-400.0))
    }

    @Test
    fun everySeriesHasAValueForEachX() {
        val sample = history(freight = true)
        val charts = listOf(
            sample.revenueChart(AdvisorLanguage.ENGLISH),
            sample.profitChart(AdvisorLanguage.ENGLISH),
            sample.tripsChart(AdvisorLanguage.ENGLISH),
        )
        for (chart in charts) {
            assertEquals(
                "${chart.title}: x labels are the audio graph's categories",
                chart.xLabels.size,
                chart.xLabels.toSet().size,
            )
            for (series in chart.series) {
                assertEquals("${chart.title}: ${series.name}", chart.xLabels.size, series.values.size)
            }
        }
    }

    @Test
    fun theLineReportKeepsRidersAndProfitApart() {
        val report = LineReport(
            lineId = 1L,
            name = "Short",
            days = listOf(
                LineOperatingDay(day = 0L, riders = 0L, fareRevenueCents = 0L, costCents = 12_000L, peakLoadPercent = 0),
                LineOperatingDay(day = 1L, riders = 0L, fareRevenueCents = 0L, costCents = 15_000L, peakLoadPercent = 0),
            ),
        )

        val riders = report.ridersChart(AdvisorLanguage.ENGLISH)
        assertEquals(ChartAxis.PEOPLE, riders.axis)
        assertEquals(listOf("Riders"), riders.series.map { it.name })
        assertEquals("Riders by day", riders.title)
        assertEquals(listOf("Day 1", "Day 2"), riders.xLabels)

        val profit = report.profitChart(AdvisorLanguage.TRADITIONAL_CHINESE)
        assertEquals(ChartAxis.MONEY, profit.axis)
        assertEquals(listOf("損益"), profit.series.map { it.name })
        assertEquals(listOf("第 1 天", "第 2 天"), profit.xLabels)
        assertEquals(report.days.map { it.profitCents.toDouble() / 100.0 }, profit.series[0].values)
        assertTrue(profit.valueRange.start < 0.0)
    }

    // endregion

    // region ChartSpec rules, rounding, ranges, and trilingual formatting

    @Test
    fun revenueChartIncludesRentOnlyWhenNonZeroAndJapaneseLabelsMatch() {
        val withAllSources = history(freight = true, property = true)
        val ja = withAllSources.revenueChart(AdvisorLanguage.JAPANESE)
        assertEquals("収入と費用", ja.title)
        assertEquals("期間", ja.xTitle)
        assertEquals("金額", ja.yTitle)
        assertEquals(listOf("運賃", "貨物", "賃料収入", "費用"), ja.legendNames)
        assertEquals(
            listOf(ChartSeries.Mark.BARS, ChartSeries.Mark.BARS, ChartSeries.Mark.BARS, ChartSeries.Mark.DASHED_LINE),
            ja.series.map { it.mark },
        )
        assertEquals(85.0, ja.series[2].values[25])
        assertEquals("101日目", ja.xLabels.first())

        val profitJa = withAllSources.profitChart(AdvisorLanguage.JAPANESE)
        assertEquals("純利益", profitJa.title)
        assertEquals("30期間中29期間が黒字", profitJa.summary)
        assertEquals(emptyList<String>(), profitJa.legendNames)

        val tripsJa = withAllSources.tripsChart(AdvisorLanguage.JAPANESE)
        assertEquals("旅客数", tripsJa.title)
        assertEquals("人数", tripsJa.yTitle)
        assertEquals("1,234人", tripsJa.valueText(1_234.0))
    }

    @Test
    fun valueTextRoundsHalfAwayFromZeroLikeSwift() {
        val moneySpec = ChartSpec("", "", emptyList(), ChartAxis.MONEY, emptyList(), "", AdvisorLanguage.ENGLISH)
        val peopleSpecEn = moneySpec.copy(axis = ChartAxis.PEOPLE, language = AdvisorLanguage.ENGLISH)
        val peopleSpecZh = moneySpec.copy(axis = ChartAxis.PEOPLE, language = AdvisorLanguage.TRADITIONAL_CHINESE)
        val peopleSpecJa = moneySpec.copy(axis = ChartAxis.PEOPLE, language = AdvisorLanguage.JAPANESE)
        val percentSpec = moneySpec.copy(axis = ChartAxis.PERCENT, language = AdvisorLanguage.JAPANESE)

        assertEquals("NT$ 1", moneySpec.valueText(0.5))
        assertEquals("NT$ 0", moneySpec.valueText(Math.nextDown(0.5)))
        assertEquals("NT$ -1", moneySpec.valueText(-0.5))
        assertEquals("NT$ -2", moneySpec.valueText(-1.5))
        assertEquals("NT$ 0", moneySpec.valueText(-0.0))
        assertEquals("NT$ 1,235", moneySpec.valueText(1_234.5))
        assertEquals("1,234 people", peopleSpecEn.valueText(1_234.4))
        assertEquals("-1,235 人", peopleSpecZh.valueText(-1_234.5))
        assertEquals("1,234人", peopleSpecJa.valueText(1_234.0))
        assertEquals("88%", percentSpec.valueText(87.5))
        assertEquals("乗車率", percentSpec.yTitle)
        assertEquals("Percent full", percentSpec.copy(language = AdvisorLanguage.ENGLISH).yTitle)
        assertEquals("滿載率", percentSpec.copy(language = AdvisorLanguage.TRADITIONAL_CHINESE).yTitle)

        assertThrows(IllegalArgumentException::class.java) { moneySpec.valueText(Double.NaN) }
        assertThrows(IllegalArgumentException::class.java) { moneySpec.valueText(Double.POSITIVE_INFINITY) }
        assertThrows(IllegalArgumentException::class.java) { moneySpec.valueText(Double.NEGATIVE_INFINITY) }
    }

    @Test
    fun valueRangeCoversZeroPercentFloorAndDegenerateSeries() {
        fun range(axis: ChartAxis, vararg values: Double?): ClosedFloatingPointRange<Double> =
            ChartSpec(
                title = "T",
                xTitle = "X",
                xLabels = List(values.size) { "$it" },
                axis = axis,
                series = listOf(ChartSeries("S", ChartSeries.Mark.BARS, values.toList())),
                summary = "",
                language = AdvisorLanguage.ENGLISH,
            ).valueRange

        assertEquals(0.0..1.0, range(ChartAxis.MONEY))
        assertEquals(0.0..1.0, range(ChartAxis.PEOPLE, null, null))
        assertEquals(0.0..1.0, range(ChartAxis.MONEY, 0.0, 0.0))
        assertEquals(-400.0..0.0, range(ChartAxis.MONEY, -400.0, -100.0))
        assertEquals(0.0..100.0, range(ChartAxis.PERCENT))
        assertEquals(0.0..100.0, range(ChartAxis.PERCENT, 20.0, 65.0))
        assertEquals(0.0..135.0, range(ChartAxis.PERCENT, 40.0, 135.0))
    }

    @Test
    fun financeHistoryWindowsYearsComparisonsAndDetailText() {
        // Empty history.
        val empty = FinanceHistory.make(FinanceTrendRange.THIRTY_DAYS, days = emptyList(), today = 10L)
        assertTrue(empty.isEmpty)
        assertFalse(empty.hasTrips)
        assertEquals("Last 30 days: nothing to show yet.", empty.summaryText(AdvisorLanguage.ENGLISH))
        assertEquals("過去 30 天：還沒有資料。", empty.summaryText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("過去30日：まだ表示するデータがありません。", empty.summaryText(AdvisorLanguage.JAPANESE))

        // Comparable 60-day history (days 0..59, today = 59).
        val sixtyDays = (0L..59L).map { day ->
            FinanceDayAccount(
                day = day,
                fareRevenueCents = if (day < 30L) 10_000L else 11_200L,
                operatingCostCents = 5_000L,
                fareTrips = if (day < 30L) 100L else 97L,
            )
        }
        val compared = FinanceHistory.make(FinanceTrendRange.THIRTY_DAYS, days = sixtyDays, today = 59L)
        assertEquals(12, compared.fareChangePercent)
        assertEquals(-3, compared.tripsChangePercent)
        assertEquals(
            "Last 30 days: fares up 12%, passengers down 3%",
            compared.summaryText(AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "過去 30 天：票收成長 12%、旅客下降 3%",
            compared.summaryText(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "過去30日: 運賃は12%増, 旅客は3%減",
            compared.summaryText(AdvisorLanguage.JAPANESE),
        )

        // 90-day buckets and young-game clamping (startDay < 0 -> Day 1).
        val ninety = FinanceHistory.make(
            FinanceTrendRange.NINETY_DAYS,
            days = listOf(FinanceDayAccount(day = 0L, fareRevenueCents = 25_000L, operatingCostCents = 40_000L, fareTrips = 15L)),
            today = 2L,
        )
        assertEquals(1, ninety.points.size)
        val firstBucket = ninety.points.first()
        assertEquals("1", firstBucket.axisKey(FinanceTrendRange.NINETY_DAYS))
        assertEquals("Days 1–3", firstBucket.label(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.ENGLISH))
        assertEquals("第 1–3 天", firstBucket.label(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("1〜3日目", firstBucket.label(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.JAPANESE))
        assertEquals(
            "Days 1–3 · revenue NT$ 250 · cost NT$ 400 · loss NT$ 150 · 15 passengers",
            firstBucket.detailText(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "第 1–3 天 · 收入 NT$ 250 · 成本 NT$ 400 · 虧損 NT$ 150 · 旅客 15 人",
            firstBucket.detailText(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "1〜3日目 · 収入 NT$ 250 · 費用 NT$ 400 · 損失 NT$ 150 · 旅客 15人",
            firstBucket.detailText(FinanceTrendRange.NINETY_DAYS, AdvisorLanguage.JAPANESE),
        )

        // All years: trips are null, calendar year labels come from GameHolidayCalendar.
        val yearly = FinanceHistory.make(
            FinanceTrendRange.ALL_YEARS,
            years = listOf(
                FinanceAnnualStatement(year = 0L, fareRevenueCents = 100_000L, totalCostCents = 80_000L),
                FinanceAnnualStatement(year = 1L, fareRevenueCents = 100_000L, totalCostCents = 70_000L),
            ),
        )
        assertFalse(yearly.hasTrips)
        assertEquals(0, yearly.fareChangePercent)
        assertNull(yearly.tripsChangePercent)
        assertEquals(listOf("Year 1", "Year 2"), yearly.revenueChart(AdvisorLanguage.ENGLISH).xLabels)
        assertEquals(listOf("第 1 年", "第 2 年"), yearly.revenueChart(AdvisorLanguage.TRADITIONAL_CHINESE).xLabels)
        assertEquals(listOf("1年目", "2年目"), yearly.revenueChart(AdvisorLanguage.JAPANESE).xLabels)
        assertEquals(listOf(null, null), yearly.tripsChart(AdvisorLanguage.ENGLISH).series[0].values)
        assertEquals("Latest closed year: fares unchanged", yearly.summaryText(AdvisorLanguage.ENGLISH))
        assertEquals("最近一個決算年度：票收持平", yearly.summaryText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("直近の決算年度: 運賃は横ばい", yearly.summaryText(AdvisorLanguage.JAPANESE))

        // floorDay handles negative seconds consistently with Swift.
        assertEquals(0L, FinanceHistory.floorDay(0L))
        assertEquals(0L, FinanceHistory.floorDay(86_399L))
        assertEquals(1L, FinanceHistory.floorDay(86_400L))
        assertEquals(-1L, FinanceHistory.floorDay(-1L))
        assertEquals(-1L, FinanceHistory.floorDay(-86_400L))
        assertEquals(-2L, FinanceHistory.floorDay(-86_401L))
    }

    @Test
    fun lineReportOperatingRatioSummaryRowAndCharts() {
        val empty = LineReport(lineId = 7L, name = "Empty", days = emptyList())
        assertNull(empty.operatingRatioPercent)
        assertEquals("No days recorded yet.", empty.summaryText(AdvisorLanguage.ENGLISH))
        assertEquals("還沒有每日紀錄。", empty.summaryText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("日別の記録はまだありません。", empty.summaryText(AdvisorLanguage.JAPANESE))
        assertEquals("No record of yesterday yet", empty.rowText(AdvisorLanguage.ENGLISH))
        assertEquals("昨日還沒有紀錄", empty.rowText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("昨日の記録はまだありません", empty.rowText(AdvisorLanguage.JAPANESE))

        val day1 = LineOperatingDay(day = 0L, riders = 1_200L, fareRevenueCents = 60_000L, costCents = 45_000L, peakLoadPercent = 82)
        val day2 = LineOperatingDay(day = 1L, riders = 1_300L, fareRevenueCents = 65_000L, costCents = 55_000L, peakLoadPercent = 91)
        val active = LineReport(lineId = 2L, name = "Main", yesterday = day2, days = listOf(day1, day2))
        // totalCost = 100_000, totalFares = 125_000 -> 80%
        assertEquals(80, active.operatingRatioPercent)
        assertEquals(
            "Last 2 days · 2,500 riders · fares NT$ 1,250 · cost NT$ 1,000 · profit NT$ 250 · operating ratio 80%",
            active.summaryText(AdvisorLanguage.ENGLISH),
        )
        assertEquals(
            "最近 2 天 · 2,500 人次 · 票收 NT$ 1,250 · 成本 NT$ 1,000 · 損益 NT$ 250 · 營業比 80%",
            active.summaryText(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
        assertEquals(
            "過去2日 · 2,500人 · 運賃NT$ 1,250 · 費用 NT$ 1,000 · 利益 NT$ 250 · 営業係数80%",
            active.summaryText(AdvisorLanguage.JAPANESE),
        )

        val ridersJa = active.ridersChart(AdvisorLanguage.JAPANESE)
        assertEquals("日別利用者", ridersJa.title)
        assertEquals("日付", ridersJa.xTitle)
        assertEquals(listOf("1日目", "2日目"), ridersJa.xLabels)
        assertEquals(listOf("利用者"), ridersJa.series.map { it.name })

        val profitJa = active.profitChart(AdvisorLanguage.JAPANESE)
        assertEquals("日別利益", profitJa.title)
        assertEquals(listOf("損益"), profitJa.series.map { it.name })
        assertEquals(listOf(150.0, 100.0), profitJa.series[0].values)
    }

    // endregion

    // region Held to iOS's source (zero drift guard)

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val chartSpecSwift = repository("Sources/GamePresentation/FinanceChartSpec.swift")
    private val financeHistorySwift = repository("Sources/GamePresentation/FinanceHistory.swift")
    private val lineReportSwift = repository("Sources/GamePresentation/LineReportText.swift")
    private val accountsSwift = repository("Sources/GameCore/Economy/Accounts.swift")
    private val assetsSwift = repository("Sources/GameCore/Economy/Assets.swift")
    private val iosTests = repository("Tests/GamePresentationTests/FinanceChartSpecTests.swift")

    private val japaneseRows: Map<String, String> by lazy {
        val dir = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations")
        buildMap {
            dir.listFiles()!!
                .filter { it.name.startsWith("Japanese_") && it.name.endsWith(".swift") }
                .forEach { file ->
                    file.readLines().forEach { line ->
                        val tab = line.indexOf('\t')
                        if (tab > 0) put(line.substring(0, tab), line.substring(tab + 1))
                    }
                }
        }
    }

    @Test
    fun everyIosCaseIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTests).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }
        assertEquals(4, ios.size)
        assertEquals(emptyList<String>(), ios - here.toSet())
    }

    @Test
    fun enumsAndStructsMatchFinanceChartSpecSwift() {
        val axisCases = all(
            """(?m)^    case (\w+)$""",
            chartSpecSwift.substringAfter("public enum ChartAxis").substringBefore("\n}"),
        ).map { (c) -> c }
        assertEquals(axisCases, ChartAxis.entries.map { it.rawValue })

        val markCases = all(
            """(?m)^        case (\w+)$""",
            chartSpecSwift.substringAfter("public enum Mark").substringBefore("\n    }"),
        ).map { (c) -> c }
        assertEquals(markCases, ChartSeries.Mark.entries.map { it.rawValue })

        val seriesFields = all(
            """(?m)^    public let (\w+):""",
            chartSpecSwift.substringAfter("public struct ChartSeries").substringBefore("\n}"),
        ).map { (f) -> f }
        assertEquals(
            seriesFields,
            ChartSeries::class.java.declaredFields.filter { !Modifier.isStatic(it.modifiers) }.map { it.name },
        )

        val specFields = all(
            """(?m)^    (?:public )?let (\w+):""",
            chartSpecSwift.substringAfter("public struct ChartSpec").substringBefore("public var legendNames"),
        ).map { (f) -> f }
        assertEquals(
            specFields,
            ChartSpec::class.java.declaredFields.filter { !Modifier.isStatic(it.modifiers) }.map { it.name },
        )
    }

    @Test
    fun financeHistoryRangeConstantsMatchSwiftAndGameCore() {
        val keptDays = Regex("""public static let keptDays = (\d+)""").find(accountsSwift)!!.groupValues[1].toInt()
        val keptYears = Regex("""public static let keptYears = (\d+)""").find(assetsSwift)!!.groupValues[1].toInt()
        assertEquals(keptDays, FinanceHistory.KEPT_DAYS)
        assertEquals(keptYears, FinanceHistory.KEPT_YEARS)

        val rangeLine = Regex("""case ([a-zA-Z, ]+)""").find(
            financeHistorySwift.substringAfter("public enum FinanceTrendRange"),
        )!!.groupValues[1]
        val swiftRanges = rangeLine.split(",").map { it.trim() }
        assertEquals(swiftRanges, FinanceTrendRange.entries.map { it.rawValue })

        val bucketDaysBlock = financeHistorySwift.substringAfter("var bucketDays: Int64").substringBefore("var bucketCount")
        val swiftBucketDays = all("""case \.(\w+): (\d+)""", bucketDaysBlock).associate { (k, v) -> k to v.toLong() }
        assertEquals(swiftBucketDays, FinanceTrendRange.entries.associate { it.rawValue to it.bucketDays })

        val bucketCountBlock = financeHistorySwift.substringAfter("var bucketCount: Int").substringBefore("public func displayName")
        val swiftBucketCounts = all("""case \.(\w+): ([\w.]+)""", bucketCountBlock).associate { (k, v) ->
            k to (if (v == "CompanyAccounts.keptYears") keptYears else v.toInt())
        }
        assertEquals(swiftBucketCounts, FinanceTrendRange.entries.associate { it.rawValue to it.bucketCount })
    }

    @Test
    fun everyChartCopyStringMatchesSwiftAndJapaneseTable() {
        val swiftCombined = chartSpecSwift + "\n" + financeHistorySwift + "\n" + lineReportSwift
        val exactPairs = listOf(
            Triple("Dollars", "金額", "金額"),
            Triple("People", "人數", "人数"),
            Triple("Percent full", "滿載率", "乗車率"),
            Triple("Period", "期間", "期間"),
            Triple("Fares", "票價收入", "運賃"),
            Triple("Freight", "貨運收入", "貨物"),
            Triple("Rent", "物業租金", "賃料収入"),
            Triple("Cost", "成本", "費用"),
            Triple("Revenue and cost", "收入與成本", "収入と費用"),
            Triple("Net profit", "淨利", "純利益"),
            Triple("Passengers", "旅客數", "旅客数"),
            Triple("Day", "日", "日付"),
            Triple("Riders", "人次", "利用者"),
            Triple("Riders by day", "每日運量", "日別利用者"),
            Triple("Profit", "損益", "損益"),
            Triple("Profit by day", "每日損益", "日別利益"),
            Triple("30 days", "30 天", "30日"),
            Triple("90 days", "90 天", "90日"),
            Triple("1 year", "1 年", "1年"),
            Triple("All years", "歷年", "全期間"),
            Triple("Last 30 days", "過去 30 天", "過去30日"),
            Triple("Last 90 days", "過去 90 天", "過去90日"),
            Triple("Last year", "過去 1 年", "過去1年"),
            Triple("Latest closed year", "最近一個決算年度", "直近の決算年度"),
            Triple("fares", "票收", "運賃"),
            Triple("passengers", "旅客", "旅客"),
            Triple("No days recorded yet.", "還沒有每日紀錄。", "日別の記録はまだありません。"),
            Triple("No record of yesterday yet", "昨日還沒有紀錄", "昨日の記録はまだありません"),
        )
        for ((en, zh, ja) in exactPairs) {
            assertTrue("Swift missing ($en, $zh)", swiftCombined.contains("language.text(\"$en\", \"$zh\")"))
            assertEquals("Japanese table mismatch for $en", ja, japaneseRows[en])
        }

        val templates = mapOf(
            "{0} people" to "{0}人",
            "{0} of {1} periods in profit" to "{1}期間中{0}期間が黒字",
            "Day {0}" to "{0}日目",
            "Days {0}–{1}" to "{0}〜{1}日目",
            "Year {0}" to "{0}年目",
            "{0}: nothing to show yet." to "{0}：まだ表示するデータがありません。",
            "{0} have no earlier period to compare with" to "{0}は比較できる前の期間がありません",
            "{0} unchanged" to "{0}は横ばい",
            "{0} up {1}%" to "{0}は{1}%増",
            "{0} down {1}%" to "{0}は{1}%減",
            "Last {0} days" to "過去{0}日",
            "{0} riders" to "{0}人",
            "fares {0}" to "運賃{0}",
            "cost {0}" to "費用 {0}",
            "profit {0}" to "利益 {0}",
            "loss {0}" to "損失 {0}",
            "revenue {0}" to "収入 {0}",
            "{0} passengers" to "旅客 {0}人",
            "operating ratio {0}%" to "営業係数{0}%",
            "peak {0}%" to "ピーク{0}%",
        )
        for ((key, ja) in templates) {
            assertEquals("Japanese template mismatch for $key", ja, japaneseRows[key])
        }
    }

    @Test
    fun iosFinanceChartSpecSourceIsTheOnePorted() {
        fun stripped(swift: String) = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertEquals("FinanceChartSpec.swift", "cccb411467378015", fnv(stripped(chartSpecSwift)))
    }

    @Test
    fun financeChartSpecIsPlainKotlin() {
        val code = StringsAndWiringTestSources.source("FinanceChartSpec.kt")
            .replace(Regex("""(?s)/\*.*?\*/"""), "")
            .replace(Regex("//.*"), "")
        assertFalse(Regex("""\b(android|androidx)\.""").containsMatchIn(code))
    }

    private fun fnv(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return digest.toString(16)
    }

    // endregion
}
