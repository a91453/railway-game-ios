package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1729: the station holiday forecast (iOS decision 1622), decision
 * 1527's engine and the game's holiday calendar, against the cases iOS pins
 * (StationHolidayOperationsAdvisorTests, MultiRegionHolidayMultiplierTests,
 * HolidayTests).
 */
class StationHolidayOperationsAdvisorTest {
    private val advisor = StationHolidayOperationsAdvisor
    private val engine = MultiRegionHolidayMultiplierEngine
    private val registry = MultiRegionHolidayMultiplierRegistry
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val en = AdvisorLanguage.ENGLISH
    private val ja = AdvisorLanguage.JAPANESE

    private fun event(region: MultiRegionHolidayRegion, month: Int, day: Int, year: Long = 0): StationHolidayOperationsAdvisor.Event? {
        val today = GameHolidayCalendar.day(year, month, day)
        val country = when (region) {
            MultiRegionHolidayRegion.TAIWAN -> "TW"
            MultiRegionHolidayRegion.HONG_KONG -> "HK"
            else -> "JP"
        }
        return advisor.event(region, today, GameHolidayCalendar.runs(country, today, today + 8))
    }

    private fun service(kind: MultiRegionHolidayServiceClass, spares: Int = 6, slots: Int = 4) =
        StationHolidayOperationsAdvisor.Service(
            name = "101", serviceClass = kind, baseTrains = 5, firstMinute = 300, lastMinute = 660,
            singleTrackSeconds = listOf(720, 1440, 900), spareConsists = spares, turnbackSlots = slots,
            loadPermille = 950, stops = 8,
        )

    // Engine (decision 1527)

    @Test
    fun engine_sixteenStandardCasesPrintTheAuditedStrings() {
        assertEquals(16, registry.standardCases.size)
        assertEquals(emptyList<String>(), engine.selfCheck())
        assertEquals(registry.FORMULA_VERSION, engine.FORMULA_VERSION)
        assertEquals(
            MultiRegionHolidayMode.entries.size * MultiRegionHolidayServiceClass.entries.size,
            registry.cells.size,
        )
        assertEquals(1_650, registry.cell(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL)?.ridershipPermille)
        assertEquals(820, registry.cell(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.COMMUTER_LOCAL)?.ridershipPermille)
        assertEquals(2_200, registry.cell(MultiRegionHolidayMode.TOKYO_MAJOR_EVENT_SURGE, MultiRegionHolidayServiceClass.URBAN_METRO)?.ridershipPermille)
        val suspended = registry.cells.filter { it.ridershipPermille == 0 }.map { "${it.mode.rawValue}/${it.serviceClass.rawValue}" }
        assertEquals(listOf("hkTyphoonSignal8/openAirLightRail", "hkTyphoonSignal8/ferry"), suspended)
        assertTrue(engine.modeApplies(MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayRegion.HONG_KONG))
        assertFalse(engine.modeApplies(MultiRegionHolidayMode.HK_TYPHOON_SIGNAL_8, MultiRegionHolidayRegion.TAIWAN))
        assertFalse(engine.modeApplies(MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL, MultiRegionHolidayRegion.TOKYO))
    }

    @Test
    fun engine_headwaysPlansAndCaps() {
        val base = registry.standardCases.first { it.id == "C03" }.input
        assertEquals(3_000, engine.effectiveHeadwaySec(base))
        assertEquals(600, engine.effectiveHeadwaySec(base.copy(singleTrackSectionRunSec = listOf(239))))
        assertEquals(602, engine.effectiveHeadwaySec(base.copy(singleTrackSectionRunSec = listOf(241))))
        val double = base.copy(trackKind = MultiRegionHolidayTrackKind.DOUBLE_TRACK, singleTrackSectionRunSec = emptyList(), signalledHeadwaySec = 90)
        assertEquals(120, engine.effectiveHeadwaySec(double))
        val trunk = registry.cell(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS)!!
        val plan = engine.servicePlan(10, trunk, 1_000)
        assertEquals(listOf(17, 10, 7), listOf(plan.demandTrains, plan.plannedTrains, plan.requestedReliefTrains))
        assertEquals(MultiRegionHolidayBottleneck.SPARE_CONSISTS, engine.reliefDecision(base.copy(spareConsistsAvailable = 1), 5, 4).bottleneck)
        assertEquals(MultiRegionHolidayBottleneck.BLOCK_HEADWAY, engine.reliefDecision(base.copy(spareConsistsAvailable = 2), 5, 4).bottleneck)
        assertEquals(MultiRegionHolidayBottleneck.TURNBACK_SLOTS, engine.reliefDecision(base.copy(terminalTurnbackSlots = 1), 5, 4).bottleneck)
        val borrowed = engine.reliefDecision(base.copy(spareConsistsAvailable = 0, neighborLoanConsists = 3), 5, 2)
        assertEquals(2, borrowed.borrowed)
        assertEquals(MultiRegionHolidayBottleneck.DEMAND_MET, borrowed.bottleneck)
        assertEquals("25:30", engine.clock(1_530))
        assertEquals("invalidInput(baseTrains)", engine.evaluate(base.copy(baseTrains = 0)))
        assertEquals(
            "regionMismatch(tokyoObonGoldenWeek@taiwan)",
            engine.evaluate(base.copy(mode = MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK)),
        )
    }

    // Calendar (GameCalendar, Holidays, TaiwanHolidays)

    @Test
    fun calendar_gameDaysAndWeek() {
        assertEquals(0L, GameHolidayCalendar.day(0, 1, 1))
        assertEquals(365L, GameHolidayCalendar.day(1, 1, 1))
        assertEquals(GameCalendarDate(0, 2, 17), GameHolidayCalendar.dateOfDay(47))
        assertEquals(GameCalendarDate(-1, 12, 31), GameHolidayCalendar.dateOfDay(-1))
        assertEquals(GameCalendarDate(2, 2, 29), GameHolidayCalendar.dateOfDay(GameHolidayCalendar.day(2, 2, 29)))
        assertTrue(GameHolidayCalendar.isLeap(2))
        assertEquals(1, GameHolidayCalendar.weekday(0))
        assertTrue(GameHolidayCalendar.isWeekend(5))
        assertTrue(GameHolidayCalendar.isWeekend(6))
        assertFalse(GameHolidayCalendar.isWeekend(7))
        assertEquals(7L, GameHolidayCalendar.HOLIDAY_NOTICE)
    }

    @Test
    fun calendar_taiwansHolidaysFollowTheLawOnTheGamesOwnWeek() {
        fun run(day: Long) = GameHolidayCalendar.holiday("TW", day)?.let { Triple(it.holiday.kind, it.start, it.end) }
        assertEquals(Triple(HolidayKind.NEW_YEAR, -2L, 1L), run(0))
        assertEquals(50L, GameHolidayCalendar.holiday("TW", 0)?.boost)
        assertNull(run(1))
        assertNull(run(44))
        for (day in 45L..51L) {
            assertEquals("$day", Triple(HolidayKind.SPRING_FESTIVAL, 45L, 52L), run(day))
            assertEquals(200L, GameHolidayCalendar.holiday("TW", day)?.boost)
        }
        assertNull(run(52))
        assertEquals(Triple(HolidayKind.PEACE_MEMORIAL, 58L, 59L), run(58))
        assertEquals(Triple(HolidayKind.QINGMING, 93L, 95L), run(93))
        assertEquals(Triple(HolidayKind.MID_AUTUMN, 267L, 268L), run(267))
        assertEquals(Triple(HolidayKind.TEACHERS_DAY, 270L, 273L), run(270))
        assertEquals(Triple(HolidayKind.NATIONAL_DAY, 282L, 283L), run(282))
        assertEquals(Triple(HolidayKind.NATIONAL_DAY, 647L, 648L), run(GameHolidayCalendar.day(1, 10, 10)))
        // 2027's Lunar New Year (6 February) runs from the Saturday before to the Sunday after.
        assertEquals(Triple(HolidayKind.SPRING_FESTIVAL, 397L, 406L), run(401))
        assertEquals(Triple(HolidayKind.NATIONAL_DAY, -83L, -82L), run(-83))
        assertEquals(
            listOf(HolidayKind.SPRING_FESTIVAL, HolidayKind.PEACE_MEMORIAL, HolidayKind.QINGMING, HolidayKind.LABOUR_DAY),
            GameHolidayCalendar.runs("TW", 40, 120).map { it.holiday.kind },
        )
        assertEquals(listOf(365L), GameHolidayCalendar.runs("TW", 364, 366).map { it.start })
        assertTrue(GameHolidayCalendar.runs("TW", 5, 4).isEmpty())
        assertEquals(listOf(217, 405, 619, 925), TaiwanHolidays.lunarDates(2026))
        assertEquals(TaiwanHolidays.lunarDates(2082), TaiwanHolidays.lunarDates(2101))
        assertEquals(TaiwanHolidays.lunarDates(2043), TaiwanHolidays.lunarDates(2024))
    }

    @Test
    fun calendar_everyTaiwaneseYearHasItsHolidaysOnce() {
        for (year in -2L..120L) {
            val runs = TaiwanHolidays.runs(GameHolidayCalendar.day(year, 1, 1), GameHolidayCalendar.day(year + 1, 1, 1) - 1)
            runs.zipWithNext().forEach { (a, b) -> assertTrue("$year", a.end <= b.start) }
            assertTrue("$year", runs.all { it.end - it.start <= 11 })
            val days = TaiwanHolidays.daysOff(year)
            assertEquals("$year", days.size, days.map { it.first }.toSet().size)
            val spring = days.count { it.second == HolidayKind.SPRING_FESTIVAL }
            assertTrue("$year", spring in 5..7)
            assertTrue("$year", days.count { it.second == HolidayKind.QINGMING } <= 2)
            assertTrue("$year", days.all { !GameHolidayCalendar.isWeekend(it.first) || it.second == HolidayKind.SPRING_FESTIVAL })
        }
    }

    @Test
    fun calendar_otherCountriesKeepTheirFixedDays() {
        // Hong Kong's Lunar New Year: 17 February for three days, every year.
        val hk = GameHolidayCalendar.runs("HK", GameHolidayCalendar.day(1, 2, 16), GameHolidayCalendar.day(1, 2, 16))
        assertTrue(hk.isEmpty())
        val spring = GameHolidayCalendar.holiday("HK", GameHolidayCalendar.day(1, 2, 18))
        assertEquals(HolidayKind.SPRING_FESTIVAL, spring?.holiday?.kind)
        assertEquals(GameHolidayCalendar.day(1, 2, 17), spring?.start)
        assertEquals(HolidayKind.GOLDEN_WEEK, GameHolidayCalendar.holiday("JP", GameHolidayCalendar.day(0, 5, 6))?.holiday?.kind)
        assertNull(GameHolidayCalendar.holiday("JP", GameHolidayCalendar.day(0, 5, 7)))
        assertTrue(GameHolidayCalendar.runs("XX", 0, 400).isEmpty())
    }

    // Advisor (iOS StationHolidayOperationsAdvisorTests)

    @Test
    fun taiwanMovingLunarHolidayUsesLongestSectionAndThenSpareCap() {
        val spring = event(MultiRegionHolidayRegion.TAIWAN, 2, 17)!!
        assertEquals(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, spring.mode)
        assertEquals(MultiRegionHolidayMode.TW_LUNAR_NEW_YEAR, event(MultiRegionHolidayRegion.TAIWAN, 2, 6, year = 1)?.mode)
        assertEquals(0L, event(MultiRegionHolidayRegion.TAIWAN, 2, 6, year = 1)?.daysAhead)
        val block = advisor.advisory(spring, service(MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS), zh)!!
        assertEquals("春節 · 今日生效 · 旅客量 1.65×", block.title)
        assertEquals("101 · 預估單向 5 班，建議加班 +4 班（閉塞間隔上限 +2 班）", block.service)
        assertEquals("停站 +22 秒 · 延後收班 33 分", block.operations)
        val spare = advisor.advisory(spring, service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, spares = 1), zh)!!
        assertTrue(spare.service.contains("備用編組上限 +1 班"))
        assertEquals("停站 +34 秒 · 延後收班 36 分", spare.operations)
        for ((date, name) in listOf((10 to 10) to "國慶日", (12 to 31) to "跨年")) {
            val holiday = event(MultiRegionHolidayRegion.TAIWAN, date.first, date.second)!!
            val row = advisor.advisory(holiday, service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL), zh)!!
            assertEquals("$name · 今日生效 · 旅客量 1.40×", row.title)
            assertEquals("照常收班", row.operations)
        }
    }

    @Test
    fun hongKongOvernightAndTurnbackLimit() {
        for ((date, name) in listOf((9 to 26) to "Mid-Autumn Festival", (12 to 31) to "New Year’s Eve", (2 to 16) to "Lunar New Year’s Eve")) {
            val holiday = event(MultiRegionHolidayRegion.HONG_KONG, date.first, date.second)!!
            val row = advisor.advisory(holiday, service(MultiRegionHolidayServiceClass.URBAN_METRO, slots = 1), en)!!
            assertEquals("$name · Today · Ridership 1.45×", row.title)
            assertTrue(row.service, row.service.contains("suggested extras +3 (max +1, turnback tracks)"))
            assertTrue(row.operations.contains("Overnight until first train"))
        }
    }

    @Test
    fun japaneseTravelPeaksAndRegionalLimits() {
        for ((date, name) in listOf((5 to 6) to "ゴールデンウィーク", (8 to 13) to "お盆")) {
            val holiday = event(MultiRegionHolidayRegion.TOKYO, date.first, date.second)!!
            val row = advisor.advisory(holiday, service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL), ja)!!
            assertEquals("$name · 本日適用 · 利用者数 1.55×", row.title)
            assertTrue(row.service.contains("閉塞間隔の上限 +2本"))
        }
        val newYear = event(MultiRegionHolidayRegion.KANSAI, 1, 1)!!
        val row = advisor.advisory(newYear, service(MultiRegionHolidayServiceClass.URBAN_METRO), ja)!!
        assertEquals("元日 · 本日適用 · 利用者数 1.20×", row.title)
        assertEquals("始発まで終夜運転", row.operations)
        assertEquals(MultiRegionHolidayMode.WEEKEND_REGULAR, event(MultiRegionHolidayRegion.KANSAI, 5, 2)?.mode)
        assertEquals(MultiRegionHolidayRegion.KANSAI, advisor.region(AdvisorRailRegion.KANSAI))
        assertEquals(MultiRegionHolidayRegion.TOKYO, advisor.region(AdvisorRailRegion.KYUSHU))
        assertNull(advisor.region(AdvisorRailRegion.ROVANIEMI))
        val invalid = StationHolidayOperationsAdvisor.Event(
            MultiRegionHolidayRegion.TAIWAN, MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK,
            StationHolidayOperationsAdvisor.Occasion.Obon, 0,
        )
        assertNull(advisor.advisory(invalid, service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL), en))
    }

    @Test
    fun maintenanceWindowCapsLastTrain() {
        val eve = event(MultiRegionHolidayRegion.TOKYO, 12, 31)!!
        val metro = StationHolidayOperationsAdvisor.Service(
            name = "12", serviceClass = MultiRegionHolidayServiceClass.URBAN_METRO, baseTrains = 12, firstMinute = 300,
            lastMinute = 1470, singleTrackSeconds = emptyList(), spareConsists = 10, turnbackSlots = 3,
            loadPermille = 900, stops = 6,
        )
        assertEquals("Dwell +51 s · Last train 30 min later", advisor.advisory(eve, metro, en)!!.operations)
    }

    @Test
    fun onlyTodayOrNearestFestivalThroughDaySeven() {
        assertNull(event(MultiRegionHolidayRegion.TAIWAN, 1, 15))
        assertNull(event(MultiRegionHolidayRegion.TOKYO, 4, 24))
        val preview = event(MultiRegionHolidayRegion.TOKYO, 4, 25)!!
        assertEquals(7L, preview.daysAhead)
        assertEquals(MultiRegionHolidayMode.TOKYO_OBON_GOLDEN_WEEK, preview.mode)
        assertEquals(7L, event(MultiRegionHolidayRegion.HONG_KONG, 2, 9)?.daysAhead)
        assertEquals(MultiRegionHolidayMode.HK_LUNAR_NEW_YEAR_OVERNIGHT, event(MultiRegionHolidayRegion.HONG_KONG, 2, 9)?.mode)
        val weekend = event(MultiRegionHolidayRegion.TAIWAN, 1, 6)!!
        assertEquals(MultiRegionHolidayMode.WEEKEND_REGULAR, weekend.mode)
        val row = advisor.advisory(weekend, service(MultiRegionHolidayServiceClass.COMMUTER_LOCAL), en)!!
        assertEquals("Weekend · Today · Ridership 0.70×", row.title)
        assertEquals("101 · About 4 trains each way", row.service)
        assertEquals("Usual last train", row.operations)
    }

    @Test
    fun threeLanguagesCoverPreviewAndAllBottlenecks() {
        val preview = event(MultiRegionHolidayRegion.TOKYO, 4, 25)!!
        val latin = Regex("[A-Za-z]")
        for (input in listOf(
            service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL),
            service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, spares = 0),
            service(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, slots = 1),
        )) {
            for ((language, marker) in listOf(zh to "7 天後預告", en to "In 7 days", ja to "7日後の予告")) {
                val row = advisor.advisory(preview, input, language)!!
                assertTrue(row.title, row.title.contains(marker))
                for (text in listOf(row.title, row.service, row.operations)) {
                    assertTrue(text.isNotBlank())
                    if (language != en) assertFalse(text, latin.containsMatchIn(text))
                }
            }
        }
    }

    @Test
    fun mapEventReadsTheMapsCountryAndServiceClassFlags() {
        // 1 January 2026 in Kansai: New Year, the shogatsu mode (as iOS's world test).
        val kansai = advisor.event(AdvisorRailRegion.KANSAI, 0)!!
        assertEquals(StationHolidayOperationsAdvisor.Occasion.Holiday(HolidayKind.NEW_YEAR), kansai.occasion)
        assertEquals(MultiRegionHolidayMode.KANSAI_SHOGATSU_FESTIVAL, kansai.mode)
        val row = advisor.advisory(kansai, service(MultiRegionHolidayServiceClass.COMMUTER_LOCAL), en)!!
        assertEquals("New Year · Today · Ridership 1.15×", row.title)
        // A quiet Taiwan weekday has nothing; Rovaniemi has no holiday region.
        assertNull(advisor.event(AdvisorRailRegion.TAIWAN, GameHolidayCalendar.day(0, 1, 15)))
        assertNull(advisor.event(AdvisorRailRegion.ROVANIEMI, 0))
        assertEquals("JP", advisor.countryCode(AdvisorRailRegion.KYUSHU))
        assertEquals("FI", advisor.countryCode(AdvisorRailRegion.ROVANIEMI))
        assertEquals(MultiRegionHolidayServiceClass.HIGH_SPEED_RAIL, advisor.serviceClass(true, true, true, true))
        assertEquals(MultiRegionHolidayServiceClass.OPEN_AIR_LIGHT_RAIL, advisor.serviceClass(false, true, true, false))
        assertEquals(MultiRegionHolidayServiceClass.URBAN_METRO, advisor.serviceClass(false, false, true, true))
        assertEquals(MultiRegionHolidayServiceClass.CONVENTIONAL_LIMITED_EXPRESS, advisor.serviceClass(false, false, false, true))
        assertEquals(MultiRegionHolidayServiceClass.COMMUTER_LOCAL, advisor.serviceClass(false, false, false, false))
        assertNotNull(advisor.event(AdvisorRailRegion.HONG_KONG, GameHolidayCalendar.day(0, 2, 16)))
        assertEquals(2, StationHolidayOperationsAdvisor.MINIMUM_HEADWAY_MINUTES)
    }
}
