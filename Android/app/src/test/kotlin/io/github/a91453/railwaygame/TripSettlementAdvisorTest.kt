package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1720: today's trips settled for the operations overview, as iOS
 * `TripSettlementsTests` pins them (decision 224, 1C; decision 223, point 5).
 */
class TripSettlementAdvisorTest {
    private val day = TripSettlementAdvisor.SECONDS_PER_DAY

    private fun trip(
        train: Long,
        arrival: Long?,
        fare: Long = 100_000,
        late: Boolean? = false,
        delay: Long? = null,
        interrupted: Boolean = false,
        deadhead: Boolean = false,
        line: Long? = 1,
        from: String? = "A",
        to: String? = "B",
    ) = SettlementTripRecord(train, line, from, to, arrival, interrupted, deadhead, late, delay, fare)

    @Test
    fun todaysFinishedTripsAreCountedAndTheLatestListed() {
        val now = 3 * day + 36_000
        val trips = listOf(
            trip(1, 3 * day + 100, fare = 120_000),
            trip(2, 3 * day + 900, fare = 80_000, late = true, delay = 420),
            trip(1, 3 * day + 1_800, fare = 50_000),
            trip(3, 3 * day + 1_800, fare = 10_000, late = null),
            trip(2, 3 * day + 5_000, fare = 1_340_000),
            // Yesterday, still running, stopped on the way and running empty are not settled.
            trip(1, 3 * day - 1, fare = 999_999),
            trip(1, null, fare = 999_999),
            trip(2, 3 * day + 6_000, fare = 999_999, interrupted = true),
            trip(3, 3 * day + 7_000, fare = 999_999, deadhead = true),
        )
        val settled = TripSettlementAdvisor.settle(
            trips, now, trainNames = mapOf(1L to "One", 2L to "Two"), lineCodes = mapOf(1L to "BL"), limit = 3,
        )
        assertEquals(5, settled.completed)
        // A trip not judged (isLate null) is neither on time nor late.
        assertEquals(3, settled.onTime)
        assertEquals(60, settled.onTimePercent)
        assertEquals(1_600_000L, settled.faresCents)
        assertEquals(listOf(3 * day + 5_000, 3 * day + 1_800, 3 * day + 1_800), settled.entries.map { it.arrival })
        // Same arrival: the larger train number first, as iOS's descending tuple.
        assertEquals(listOf(2L, 3L, 1L), settled.entries.map { it.trainId })
        val entry = settled.entries.first()
        assertEquals("Two", entry.trainName)
        assertEquals("A → B", entry.routeText)
        assertEquals("BL", entry.lineCode)
        assertEquals("2|${3 * day + 5_000}", entry.id)
        // Ten thousand and more drops the tenths, as iOS `TrainRoster.tenths` does.
        assertEquals("+NT$13k", entry.fareText(AdvisorLanguage.ENGLISH))
        assertEquals("+NT$1.3萬", entry.fareText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("+NT$13k", entry.fareText(AdvisorLanguage.JAPANESE))
        assertNull(entry.lateText(AdvisorLanguage.ENGLISH))
        assertEquals("準", entry.stampText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("a train the world no longer has", "", settled.entries[1].trainName)
    }

    @Test
    fun withoutTheLogThereIsNothingToSettle() {
        val settled = TripSettlementAdvisor.settle(emptyList(), 300)
        assertEquals(0, settled.completed)
        assertNull(settled.onTimePercent)
        assertEquals(emptyList<TripSettlementEntry>(), settled.entries)
        assertEquals(0L, settled.faresCents)
    }

    @Test
    fun aLateEntrySaysHowLate() {
        val late = TripSettlementEntry(1, "1207", null, null, "新竹", "基隆", 36_720, 220_000, 9)
        assertTrue(late.isLate)
        assertEquals("+9 分", late.lateText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("+9 min", late.lateText(AdvisorLanguage.ENGLISH))
        assertEquals("+9分", late.lateText(AdvisorLanguage.JAPANESE))
        assertEquals("誤", late.stampText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Late", late.stampText(AdvisorLanguage.ENGLISH))
        assertEquals("遅れ", late.stampText(AdvisorLanguage.JAPANESE))
        assertEquals("+NT$2.2k", late.fareText(AdvisorLanguage.ENGLISH))
        assertEquals("+NT$2,200", late.fareText(AdvisorLanguage.TRADITIONAL_CHINESE))
        val onTime = late.copy(lateMinutes = null)
        assertFalse(onTime.isLate)
        assertEquals("On time", onTime.stampText(AdvisorLanguage.ENGLISH))
        assertEquals("定刻", onTime.stampText(AdvisorLanguage.JAPANESE))
    }

    @Test
    fun lateMinutesAreWholeMinutesOfTheDelayAndOnlyForLateTrips() {
        val trips = listOf(
            trip(1, 500, late = true, delay = 419),
            trip(2, 400, late = true, delay = null),
            trip(3, 300, late = false, delay = 900),
        )
        val entries = TripSettlementAdvisor.settle(trips, 600).entries
        assertEquals(listOf(6L, 0L, null), entries.map { it.lateMinutes })
        assertEquals(listOf(true, true, false), entries.map { it.isLate })
    }

    @Test
    fun theDayStartsAtMidnightEvenBeforeTheEpoch() {
        assertEquals(-1L, TripSettlementAdvisor.floorDivide(-1, day))
        assertEquals(0L, TripSettlementAdvisor.floorDivide(day - 1, day))
        // Now is one second before midnight of day 0, so today began at -86400.
        val settled = TripSettlementAdvisor.settle(listOf(trip(1, -day), trip(2, -day - 1)), -1)
        assertEquals(1, settled.completed)
        assertEquals(1L, settled.entries.single().trainId)
    }

    @Test
    fun theLimitBoundsTheEntriesButNotTheCounts() {
        val trips = (1L..12L).map { trip(it, it * 60) }
        assertEquals(8, TripSettlementAdvisor.settle(trips, 1_000).entries.size)
        assertEquals(12, TripSettlementAdvisor.settle(trips, 1_000, limit = 20).entries.size)
        val none = TripSettlementAdvisor.settle(trips, 1_000, limit = -3)
        assertEquals(0, none.entries.size)
        assertEquals(12, none.completed)
        assertEquals(100, none.onTimePercent)
    }

    @Test
    fun aMissingStationIsAQuestionMarkAndAMissingCodeIsNull() {
        val entry = TripSettlementAdvisor.settle(listOf(trip(1, 10, from = null, to = "B", line = 7)), 20).entries.single()
        assertEquals("? → B", entry.routeText)
        assertNull(entry.lineCode)
        assertEquals(7L, entry.lineId)
    }

    @Test
    fun moneyIsWrittenAsIosWritesNewTaiwanDollars() {
        assertEquals("NT$ 87,488", AdvisorText.moneyText(8_748_800))
        assertEquals("NT$ 1", AdvisorText.moneyText(50))
        assertEquals("NT$ 0", AdvisorText.moneyText(49))
        assertEquals("NT$ -1", AdvisorText.moneyText(-150))
        assertEquals("NT$ -2", AdvisorText.moneyText(-151))
        assertEquals("NT$999", AdvisorText.shortMoney(99_900, AdvisorLanguage.ENGLISH))
        assertEquals("NT$1.0k", AdvisorText.shortMoney(100_000, AdvisorLanguage.ENGLISH))
        assertEquals("NT$12k", AdvisorText.shortMoney(1_200_000, AdvisorLanguage.ENGLISH))
        assertEquals("NT$1.0M", AdvisorText.shortMoney(99_995_000, AdvisorLanguage.ENGLISH))
        assertEquals("-NT$5.4k", AdvisorText.shortMoney(-540_000, AdvisorLanguage.ENGLISH))
        assertEquals("NT$900萬", AdvisorText.shortMoney(900_000_000, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("NT$1.23億", AdvisorText.shortMoney(12_300_000_000, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("-NT$1.3萬", AdvisorText.shortMoney(-1_340_000, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("1,234,567", AdvisorText.grouped(1_234_567))
        assertEquals("-1,428", AdvisorText.grouped(-1_428))
        assertEquals("0", AdvisorText.grouped(0))
    }

    // MARK: The e-ticket clearing estimate (iOS TodayICClearingSummaryTests, decision 1623)

    private fun checkConservation(summary: TodayICClearingSummary, gross: Long) {
        assertEquals(gross, summary.gross)
        assertEquals(gross, summary.operatorNet + summary.clearingFee)
        assertEquals(summary.operatorNet, summary.allocations.sumOf { it.amountCents })
        assertTrue(summary.allocations.all { it.amountCents >= 0 })
    }

    @Test
    fun regionalCardsFeesAndLargestRemainders() {
        data class Case(val region: AdvisorRailRegion?, val system: TodayICClearingSummary.CardSystem, val name: String, val rate: Long, val fee: Long)
        val cases = listOf(
            Case(null, TodayICClearingSummary.CardSystem.EASY_CARD_NTD, "悠遊卡", 20, 201),
            Case(AdvisorRailRegion.TAIWAN, TodayICClearingSummary.CardSystem.EASY_CARD_NTD, "悠遊卡", 20, 201),
            Case(AdvisorRailRegion.HONG_KONG, TodayICClearingSummary.CardSystem.OCTOPUS_HKD, "八達通", 15, 151),
            Case(AdvisorRailRegion.KANSAI, TodayICClearingSummary.CardSystem.MANACA_SUICA_JPY, "ICOCA 卡", 10, 100),
            Case(AdvisorRailRegion.KYUSHU, TodayICClearingSummary.CardSystem.MANACA_SUICA_JPY, "SUGOCA／nimoca", 10, 100),
            Case(AdvisorRailRegion.ROVANIEMI, TodayICClearingSummary.CardSystem.WALTTI_EUR, "Waltti 卡", 5, 50),
        )
        for (c in cases) {
            val summary = TodayICClearingSummary.estimate(c.region, 27, 10_099, AdvisorLanguage.TRADITIONAL_CHINESE)!!
            assertEquals(c.name, summary.systemName)
            assertEquals(c.rate, summary.feePermille)
            assertEquals(c.fee, summary.clearingFee)
            assertEquals("27 班全額刷卡試算", summary.basis)
            val japan = c.region == AdvisorRailRegion.KANSAI || c.region == AdvisorRailRegion.KYUSHU
            assertEquals(if (japan) "跨區 IC 拆帳示意（起步票價模型）" else "依起步票價拆帳示例", summary.splitLabel)
            val rule = TodayICClearingSummary.cardRules.first { it.system == c.system }
            assertTrue(summary.ruleSummary.contains("${rule.sameStationWindowSec / 60} 分鐘"))
            val weights = TodayICClearingSummary.operators.filter { it.system == c.system }.map { it.baseFareMinor }
            // The cycle-then-residual split equals the plain largest remainder split.
            assertEquals(TodayICClearingSummary.allocate(summary.operatorNet, weights), summary.allocations.map { it.amountCents })
            checkConservation(summary, 10_099)
        }
        val taiwan = TodayICClearingSummary.estimate(AdvisorRailRegion.TAIWAN, 27, 10_099, AdvisorLanguage.ENGLISH)!!
        assertEquals(9_898L, taiwan.operatorNet)
        assertEquals(listOf("TRA", "Taipei Metro", "Taoyuan Airport MRT"), taiwan.allocations.map { it.name })
        assertEquals(listOf(2_284L, 3_046L, 4_568L), taiwan.allocations.map { it.amountCents })
        assertEquals("Clearing fee (20‰)", taiwan.feeLabel)
        assertEquals("Free exit at the same station within 5 min", taiwan.ruleSummary)
        assertEquals(
            "Example split by starting fare · TRA NT$ 22.84 · Taipei Metro NT$ 30.46 · Taoyuan Airport MRT NT$ 45.68",
            taiwan.splitText(),
        )
        assertEquals("NT$ 30", taiwan.amountText(3_000))
    }

    @Test
    fun noRevenueOrNoCompletedTripGivesNoRow() {
        val none = TripSettlementAdvisor.settle(emptyList(), 0)
        assertNull(TodayICClearingSummary.estimate(null, none, AdvisorLanguage.ENGLISH))
        assertNull(TodayICClearingSummary.estimate(AdvisorRailRegion.HONG_KONG, 9, 0, AdvisorLanguage.JAPANESE))
        assertNull(TodayICClearingSummary.estimate(AdvisorRailRegion.TAIWAN, 0, 500, AdvisorLanguage.ENGLISH))
        assertNull(TodayICClearingSummary.estimate(AdvisorRailRegion.TAIWAN, 3, -500, AdvisorLanguage.ENGLISH))
        // The whole day's totals count, not only the latest entries shown.
        val trips = (1L..12L).map { trip(it, it * 60, fare = 1_000) }
        val settled = TripSettlementAdvisor.settle(trips, 1_000, limit = 2)
        val day = TodayICClearingSummary.estimate(AdvisorRailRegion.TAIWAN, settled, AdvisorLanguage.ENGLISH)!!
        assertEquals(12_000L, day.gross)
        assertEquals("Estimate if all 12 trips paid by card", day.basis)
    }

    @Test
    fun oneCentAndMaximumRevenue() {
        // The two Finnish starting fares tie: the first operator gets the odd cent.
        val tiny = TodayICClearingSummary.estimate(AdvisorRailRegion.ROVANIEMI, 1, 1, AdvisorLanguage.ENGLISH)!!
        assertEquals(listOf(1L, 0L), tiny.allocations.map { it.amountCents })
        assertEquals(0L, tiny.clearingFee)
        assertEquals("Estimate if all 1 trip paid by card", tiny.basis)
        assertTrue(tiny.splitText().contains(AdvisorText.centsText(1)))
        assertEquals("NT$ 0.01", AdvisorText.centsText(1))
        for (region in AdvisorRailRegion.values()) {
            val summary = TodayICClearingSummary.estimate(region, 1, Long.MAX_VALUE, AdvisorLanguage.JAPANESE)!!
            checkConservation(summary, Long.MAX_VALUE)
            val exact = java.math.BigInteger.valueOf(Long.MAX_VALUE)
                .multiply(java.math.BigInteger.valueOf(summary.feePermille))
                .divide(java.math.BigInteger.valueOf(1_000))
            assertEquals(exact.toLong(), summary.clearingFee)
        }
    }

    @Test
    fun largestRemainderSplitMatchesIos() {
        assertEquals(emptyList<Long>(), TodayICClearingSummary.allocate(5, emptyList()))
        assertEquals(listOf(5L, 0L), TodayICClearingSummary.allocate(5, listOf(0, 0)))
        assertEquals(listOf(4L, 6L, 8L), TodayICClearingSummary.allocate(18, listOf(15, 20, 30)))
        assertEquals(listOf(1L, 1L, 0L), TodayICClearingSummary.allocate(2, listOf(1, 1, 1)))
        for (total in 0L..200L) assertEquals(total, TodayICClearingSummary.allocate(total, listOf(170, 210, 150, 180)).sum())
    }

    @Test
    fun allCardLabelsAndOperatorNamesAreLocalized() {
        for (region in AdvisorRailRegion.values()) {
            fun strings(language: AdvisorLanguage): List<String> {
                val row = TodayICClearingSummary.estimate(region, 3, 100_000, language)!!
                return listOf(row.systemName, row.basis, row.netLabel, row.feeLabel, row.splitLabel, row.ruleSummary) +
                    row.allocations.map { it.name }
            }
            val english = strings(AdvisorLanguage.ENGLISH)
            assertEquals("Estimate if all 3 trips paid by card", english[1])
            assertTrue(english.all { it.isNotEmpty() })
            for (language in listOf(AdvisorLanguage.TRADITIONAL_CHINESE, AdvisorLanguage.JAPANESE)) {
                val localized = strings(language)
                assertEquals(english.size, localized.size)
                for ((text, fallback) in localized.zip(english)) {
                    assertTrue(text.isNotBlank())
                    assertFalse("$text == $fallback", text == fallback)
                }
            }
        }
    }
}
