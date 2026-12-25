package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2149: 1:1 parity tests for [HolidaysEngine], [TaiwanHolidaysEngine],
 * [TaiwanFestivalsEngine] and [EventVenuesEngine] against GameCore's
 * `Passenger/Holidays.swift`, `Passenger/TaiwanHolidays.swift`,
 * `Passenger/TaiwanFestivals.swift` and `Passenger/EventVenues.swift`:
 *
 * - SHA-256 content locks (comments and whitespace stripped) on all 4 Swift files;
 * - Constants, JSON keys and pure-integer Kotlin guards;
 * - Cross-checks with existing [GameHolidayCalendar], [TaiwanHolidays] and [FestivalKind];
 * - Golden digests and sample vectors produced by compiling the unmodified Swift
 *   sources with Swift 6.4.4;
 * - Round-trip JSON validation against real `SaveFixtures` JSON saves.
 */
class HolidaysFestivalsEventsTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun fixtureJson(name: String): JsonValue.Object {
        val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readText()
        return MultiRegionJson.parse(text) as JsonValue.Object
    }

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun strippedSwiftSha256(path: String): String {
        val code = swift(path).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        return sha256Hex(code)
    }

    // region Swift source locks, constants and purity guards

    /**
     * All four Swift source files as ported, stripped of `//` comments and
     * whitespace. When any lock turns red, bring the iOS change over to the
     * corresponding Kotlin engine and re-verify the Swift golden digests before
     * updating the lock.
     */
    @Test
    fun theFourSwiftFilesAreTheOnesPorted() {
        assertEquals(
            "4f8f16f650311b72b0d2cd283130e2b4bbf408fba04e98fce9b5d357adcb308c",
            strippedSwiftSha256("Passenger/Holidays.swift"),
        )
        assertEquals(
            "c697195f213ed29604c1d8e076befb777673a61e638b7b726e6ecb20923f99e6",
            strippedSwiftSha256("Passenger/TaiwanHolidays.swift"),
        )
        assertEquals(
            "afedfc54b5754b083dd019093c072d6354fa63e5fa921192f0fef65796b1653c",
            strippedSwiftSha256("Passenger/TaiwanFestivals.swift"),
        )
        assertEquals(
            "4360ddc8b2b6eaf7f8dbacae7c988491d710781ecdf7241dcfb49847114d7969",
            strippedSwiftSha256("Passenger/EventVenues.swift"),
        )
    }

    @Test
    fun constantsAndJsonKeysMatchSwiftSources() {
        val holidays = swift("Passenger/Holidays.swift")
        assertTrue(holidays.contains("public static let home = \"${HolidaysEngine.HOME}\""))
        assertTrue(holidays.contains("case country, level, seed"))
        assertEquals(25, HolidaysEngine.countries.size)
        assertEquals(21, HolidayKind.entries.size)
        for (kind in HolidayKind.entries) {
            val raw = HolidaysEngine.rawValue(kind)
            assertTrue("HolidayKind.$raw missing in Swift", holidays.contains("case $raw\n"))
            assertEquals(kind, HolidaysEngine.holidayKindFromRaw(raw))
        }

        val taiwanHolidays = swift("Passenger/TaiwanHolidays.swift")
        assertTrue(taiwanHolidays.contains("static let country = \"${TaiwanHolidaysEngine.COUNTRY}\""))
        assertTrue(taiwanHolidays.contains("static let firstGameYear: Int64 = ${TaiwanHolidaysEngine.FIRST_GAME_YEAR}\n"))
        assertTrue(taiwanHolidays.contains("static let firstTableYear: Int64 = ${TaiwanHolidaysEngine.FIRST_TABLE_YEAR}\n"))
        assertTrue(taiwanHolidays.contains("static let cycle: Int64 = ${TaiwanHolidaysEngine.CYCLE}\n"))
        assertTrue(taiwanHolidays.contains("let margin: Int64 = ${TaiwanHolidaysEngine.RUNS_MARGIN}\n"))
        assertEquals(76, TaiwanHolidaysEngine.lunarDates.size)

        val taiwanFestivals = swift("Passenger/TaiwanFestivals.swift")
        assertTrue(taiwanFestivals.contains("static var reach: Int64 { Tourism.reach * 2 }"))
        assertTrue(taiwanFestivals.contains("static let stationsPerSite = ${TaiwanFestivalsEngine.STATIONS_PER_SITE}\n"))
        assertTrue(swift("City/Land.swift").contains("public static let catchmentRadius: Int64 = 51_200\n"))
        assertTrue(swift("Passenger/Tourism.swift").contains("public static let reach: Int64 = Land.catchmentRadius\n"))
        assertTrue(swift("Geometry/WorldCoordinate.swift").contains("public static let limit: Int64 = 1 << 29\n"))
        assertEquals(51_200L, TaiwanFestivalsEngine.TOURISM_REACH)
        assertEquals(102_400L, TaiwanFestivalsEngine.REACH)
        assertEquals(1L shl 29, TaiwanFestivalsEngine.WORLD_COORDINATE_LIMIT)
        assertEquals(76, TaiwanFestivalsEngine.lunarDates.size)

        val eventVenues = swift("Passenger/EventVenues.swift")
        assertTrue(eventVenues.contains("static let maximumCount = ${EventVenuesEngine.MAXIMUM_COUNT}\n"))
        assertTrue(eventVenues.contains("static let maximumSeats: Int64 = 200_000\n"))
        assertTrue(eventVenues.contains("id.utf8.count <= ${EventVenuesEngine.MAXIMUM_ID_UTF8_BYTES}"))
        assertTrue(eventVenues.contains("static var reach: Int64 { FestivalKind.reach }"))
        assertEquals(102_400L, EventVenuesEngine.REACH)
    }

    @Test
    fun allFourEnginesAreWholeNumbersAndPlainKotlin() {
        val files = listOf(
            "HolidaysEngine.kt",
            "TaiwanHolidaysEngine.kt",
            "TaiwanFestivalsEngine.kt",
            "EventVenuesEngine.kt",
        )
        for (file in files) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("(?s)/\\*.*?\\*/"), " ")
                .replace(Regex("//.*"), " ")
            assertEquals(
                "Floating-point tokens found in $file",
                emptyList<String>(),
                Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList(),
            )
            assertEquals(
                "Unexpected imports in $file",
                emptyList<String>(),
                Regex("""\nimport (\S+)""").findAll(code).map { it.groupValues[1] }.toList(),
            )
        }
    }

    @Test
    fun sharedCalendarAndCatalogDataAgreeWithEngines() {
        for ((country, existing) in GameHolidayCalendar.countries) {
            assertEquals(country, existing, HolidaysEngine.countries[country])
        }
        assertEquals(
            TaiwanHolidays.lunarDates.map { it.toList() },
            TaiwanHolidaysEngine.lunarDates,
        )
        assertEquals(
            FestivalKind.lunarDates.map { listOf(it.first, it.second) },
            TaiwanFestivalsEngine.lunarDates,
        )
        for (kind in FestivalKind.entries) {
            assertEquals(kind.days, TaiwanFestivalsEngine.days(kind))
            assertEquals(kind.notice, TaiwanFestivalsEngine.notice(kind))
            val hours = TaiwanFestivalsEngine.hours(kind)
            assertEquals(kind.firstHour, hours.start)
            assertEquals(kind.endHour, hours.endExclusive)
            for (year in -5L..10L) {
                assertEquals(kind.start(year), TaiwanFestivalsEngine.start(kind, year))
            }
        }
    }

    // endregion

    // region HolidaysEngine (Holidays.swift)

    @Test
    fun everyCountrysHolidaysFitTheGameYear() {
        assertNotNull(HolidaysEngine.countries[HolidaysEngine.HOME])
        assertEquals(25, HolidaysEngine.countries.size)
        for ((country, holidays) in HolidaysEngine.countries) {
            assertEquals(country, 2, country.length)
            assertTrue(country, holidays.isNotEmpty())
            val taken = HashSet<Long>()
            for (holiday in holidays) {
                assertTrue(
                    "$country $holiday",
                    holiday.month in 1..12 && holiday.day in 1..GameHolidayCalendar.daysInMonth(holiday.month, 0L),
                )
                assertTrue("$country $holiday", holiday.days in 1L..9L)
                assertTrue("$country $holiday", holiday.boost in 1L..200L)
                val doy = HolidaysEngine.dayOfYear(holiday)
                assertTrue("$country $holiday", doy + holiday.days <= 365L)
                for (d in doy until (doy + holiday.days)) {
                    assertTrue("$country $holiday overlaps day $d", taken.add(d))
                }
            }
            val starts = holidays.map(HolidaysEngine::dayOfYear)
            assertEquals(country, starts.sorted(), starts)
        }
        val tw = HolidaysEngine.countries.getValue("TW")
        assertEquals(
            listOf(
                HolidayKind.NEW_YEAR, HolidayKind.SPRING_FESTIVAL, HolidayKind.PEACE_MEMORIAL, HolidayKind.QINGMING,
                HolidayKind.LABOUR_DAY, HolidayKind.DRAGON_BOAT, HolidayKind.MID_AUTUMN, HolidayKind.TEACHERS_DAY,
                HolidayKind.NATIONAL_DAY, HolidayKind.RETROCESSION_DAY, HolidayKind.CONSTITUTION_DAY,
            ),
            tw.map { it.kind },
        )
        assertEquals(listOf(1L, 9L, 1L, 4L, 1L, 1L, 1L, 1L, 1L, 1L, 1L), tw.map { it.days })
        assertEquals(listOf(0L, 44L, 58L, 92L, 120L, 169L, 267L, 270L, 282L, 297L, 358L), tw.map(HolidaysEngine::dayOfYear))
    }

    /**
     * Swift 6.4.4 golden digest over all 25 countries x 2 disruption levels x
     * 1,901 days (-400..1500): table metadata, `holidays(from:through:)`,
     * `holiday(onDay:)` and `holidayMultiplier` (95,050 daily queries).
     */
    @Test
    fun holidaysSweepMatchesSwiftGolden() {
        val sortedCountries = HolidaysEngine.countries.keys.sorted()
        val lines = ArrayList<String>()
        for (country in sortedCountries) {
            val list = HolidaysEngine.countries.getValue(country)
            val desc = list.joinToString(",") {
                "${HolidaysEngine.rawValue(it.kind)}:${it.month}/${it.day}/${it.days}/${it.boost}/${HolidaysEngine.dayOfYear(it)}"
            }
            lines.add("TABLE|$country|$desc")
            for (level in HolidayDisruptionLevel.entries) {
                val disruptions = HolidayDisruptions.create(level, country)!!
                val runs = HolidaysEngine.holidays(disruptions, from = -400L, through = 1500L)
                val runsDesc = runs.joinToString(";") {
                    "${HolidaysEngine.rawValue(it.holiday.kind)}:${it.holiday.month}/${it.holiday.day}/${it.holiday.days}/${it.holiday.boost}@${it.start}..${it.end}=${it.boost}"
                }
                lines.add("RUNS|$country|${level.rawValue}|${runs.size}|$runsDesc")
                val mults = ArrayList<String>()
                for (day in -400L..1500L) {
                    val now = GameTime(day * GameTime.SECONDS_PER_DAY + if (day < 0L) 123L else 43_200L)
                    val mult = HolidaysEngine.holidayMultiplier(disruptions, now)
                    if (mult != 1_000L) {
                        val kind = HolidaysEngine.rawValue(HolidaysEngine.holiday(disruptions, day)!!.holiday.kind)
                        mults.add("$day:$kind:$mult")
                    }
                }
                lines.add("MULTS|$country|${level.rawValue}|${mults.joinToString(",")}")
            }
        }
        assertEquals(
            "1897ce9673ca8d238287bf3e1f457d1b969a290f3d64f6e50403903a47b21fce",
            sha256Hex(lines.joinToString("\n")),
        )
    }

    @Test
    fun disruptionsJsonValidationAndTransitionsMatchSwift() {
        assertNull(HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "XX"))
        assertNull(HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "tw"))
        assertEquals(25L, HolidayDisruptionLevel.LIGHT.scaled(50L))
        assertEquals(75L, HolidayDisruptionLevel.LIGHT.scaled(150L))
        assertEquals(12L, HolidayDisruptionLevel.LIGHT.scaled(25L))
        assertEquals(-1L, HolidayDisruptionLevel.LIGHT.scaled(-3L))
        assertEquals(50L, HolidayDisruptionLevel.STANDARD.scaled(50L))

        val cases = listOf(
            HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "TW")!! to """{"country":"TW","level":"standard"}""",
            HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "JP", 0u)!! to """{"country":"JP","level":"light","seed":0}""",
            HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "FI", 7u)!! to """{"country":"FI","level":"standard","seed":7}""",
            HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "US", UInt.MAX_VALUE)!! to """{"country":"US","level":"light","seed":4294967295}""",
        )
        for ((value, expectedJson) in cases) {
            val encoded = MultiRegionJson.encode(value)
            assertEquals(expectedJson, encoded)
            assertEquals(value, HolidayDisruptions.fromJson(MultiRegionJson.parse(encoded)))
        }
        // Explicit JSON null seed decodes as null (same as omitted).
        assertEquals(
            HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "TW", null),
            HolidayDisruptions.fromJson(MultiRegionJson.parse("""{"country":"TW","level":"standard","seed":null}""")),
        )
        // Malformed inputs rejected.
        for (bad in listOf(
            """{"country":"XX","level":"light"}""",
            """{"country":"tw","level":"light"}""",
            """{"country":"JP","level":"severe"}""",
            """{"country":"JP","level":"light","seed":-1}""",
            """{"country":"JP","level":"light","seed":4294967296}""",
            """{"country":"JP","level":"light","seed":"7"}""",
            """{"country":"JP"}""",
        )) {
            assertThrows(bad, MultiRegionDecodingException::class.java) {
                HolidayDisruptions.fromJson(MultiRegionJson.parse(bad))
            }
        }
        // setDisruptions invalidates passenger plan only on actual change.
        val tw = HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "TW")!!
        val jp = HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "JP")!!
        assertEquals(HolidayDisruptionsChange(null, false), HolidaysEngine.setDisruptions(null, null))
        assertEquals(HolidayDisruptionsChange(tw, true), HolidaysEngine.setDisruptions(null, tw))
        assertEquals(HolidayDisruptionsChange(tw, false), HolidaysEngine.setDisruptions(tw, tw))
        assertEquals(HolidayDisruptionsChange(jp, true), HolidaysEngine.setDisruptions(tw, jp))
        assertEquals(HolidayDisruptionsChange(null, true), HolidaysEngine.setDisruptions(jp, null))

        // Off or inverted range returns empty / 1000.
        assertEquals(emptyList<HolidayRun>(), HolidaysEngine.holidays(null, 0L, 365L))
        assertEquals(emptyList<HolidayRun>(), HolidaysEngine.holidays(tw, 5L, 4L))
        assertEquals(emptyList<HolidayRun>(), HolidaysEngine.holidays(tw, 0L, -1L))
        assertNull(HolidaysEngine.holiday(null, 0L))
        assertEquals(1_000L, HolidaysEngine.holidayMultiplier(null, GameTime.ZERO))

        // Negative clock seconds floor-divide to negative days (Swift 6.4.4 golden).
        val negSeconds = listOf(-172_801L, -172_800L, -86_401L, -86_400L, -1L, 0L, 86_399L, 86_400L)
        val actualNeg = negSeconds.joinToString(",") { "$it:${HolidaysEngine.holidayMultiplier(tw, GameTime(it))}" }
        assertEquals(
            "-172801:1000,-172800:1050,-86401:1050,-86400:1050,-1:1050,0:1050,86399:1050,86400:1000",
            actualNeg,
        )
    }

    // endregion

    // region TaiwanHolidaysEngine (TaiwanHolidays.swift)

    @Test
    fun taiwanHolidaysLunarDatesAndDaysOffMatchSwiftGolden() {
        val lunarLines = (1980L..2160L).map { realYear ->
            "$realYear:${TaiwanHolidaysEngine.lunarDates(realYear).joinToString(",")}"
        }
        assertEquals(
            "ddae84b4f46dc44c7b3f83e938e12a2dd1dd3ebf7361c41a5248875116d410dc",
            sha256Hex(lunarLines.joinToString("\n")),
        )
        assertEquals(TaiwanHolidaysEngine.lunarDates(2082L), TaiwanHolidaysEngine.lunarDates(2101L))
        assertEquals(TaiwanHolidaysEngine.lunarDates(2043L), TaiwanHolidaysEngine.lunarDates(2024L))
        assertEquals(listOf(217, 405, 619, 925), TaiwanHolidaysEngine.lunarDates(2026L))

        val daysOffLines = (-10L..120L).map { year ->
            val off = TaiwanHolidaysEngine.daysOff(year)
            "$year|${off.joinToString(",") { "${it.day}:${HolidaysEngine.rawValue(it.kind)}" }}"
        }
        assertEquals(
            "418c8c9c679706275b554c7a7b22dc76e947cc3ca440caac63f854b99fd967ee",
            sha256Hex(daysOffLines.joinToString("\n")),
        )

        // Key year spot checks (Swift 6.4.4 goldens).
        fun fmtYear(year: Long) =
            TaiwanHolidaysEngine.daysOff(year).joinToString(",") { "${it.day}:${HolidaysEngine.rawValue(it.kind)}" }
        assertEquals(
            "0:newYear,45:springFestival,46:springFestival,47:springFestival,48:springFestival,49:springFestival,50:springFestival,51:springFestival,58:peaceMemorial,93:qingming,94:qingming,120:labourDay,169:dragonBoat,267:midAutumn,270:teachersDay,282:nationalDay,297:retrocessionDay,358:constitutionDay",
            fmtYear(0L),
        )
        assertEquals(
            "730:newYear,753:springFestival,754:springFestival,755:springFestival,756:springFestival,757:springFestival,758:springFestival,759:springFestival,788:peaceMemorial,822:qingming,823:qingming,851:labourDay,878:dragonBoat,1001:teachersDay,1005:midAutumn,1012:nationalDay,1029:retrocessionDay,1089:constitutionDay",
            fmtYear(2L),
        )
        assertEquals(
            "5845:newYear,5863:springFestival,5864:springFestival,5865:springFestival,5866:springFestival,5867:springFestival,5868:springFestival,5869:springFestival,5902:peaceMemorial,5936:qingming,5937:qingming,5964:labourDay,6016:dragonBoat,6114:midAutumn,6126:nationalDay,6141:retrocessionDay,6202:constitutionDay",
            fmtYear(16L),
        )
        assertEquals(
            "27393:newYear,27419:springFestival,27420:springFestival,27421:springFestival,27422:springFestival,27423:springFestival,27451:peaceMemorial,27485:qingming,27486:qingming,27513:labourDay,27545:dragonBoat,27664:teachersDay,27671:midAutumn,27675:nationalDay,27689:retrocessionDay,27751:constitutionDay",
            fmtYear(75L),
        )
    }

    @Test
    fun taiwanHolidaysRunsAndInvertedRangeMatchSwiftGolden() {
        val windows = listOf(-400L to 1500L, 0L to 364L, 365L to 729L, 730L to 1095L, -5L to 5L, 44L to 52L, 5L to 4L)
        val expectedByLevel = mapOf(
            HolidayDisruptionLevel.LIGHT to "8689cdfc44a105d79528d5a51a8f59cd2be3f24ae56efc02c3c408c2d53bed10",
            HolidayDisruptionLevel.STANDARD to "343a0fac82f0ebbb69eb493c18948f330c2071c1906d7da5eaf21db554fcff2a",
        )
        for ((level, expectedSha) in expectedByLevel) {
            val lines = windows.map { (from, through) ->
                val runs = TaiwanHolidaysEngine.runs(from, through, level)
                val desc = runs.joinToString(";") {
                    "${HolidaysEngine.rawValue(it.holiday.kind)}:${it.holiday.month}/${it.holiday.day}/${it.holiday.days}/${it.holiday.boost}@${it.start}..${it.end}=${it.boost}"
                }
                "$from..$through|$desc"
            }
            assertEquals(level.rawValue, expectedSha, sha256Hex(lines.joinToString("\n")))
        }
        // Direct TaiwanHolidaysEngine.runs vs HolidaysEngine.holidays on inverted (0, -1):
        // Swift's TaiwanHolidays.runs checks `day > first && start <= last` without a `first <= last` guard.
        assertEquals(emptyList<HolidayRun>(), TaiwanHolidaysEngine.runs(5L, 4L, HolidayDisruptionLevel.STANDARD))
        val directInv = TaiwanHolidaysEngine.runs(0L, -1L, HolidayDisruptionLevel.STANDARD)
        assertEquals(listOf("newYear@-2..1"), directInv.map { "${HolidaysEngine.rawValue(it.holiday.kind)}@${it.start}..${it.end}" })
    }

    @Test
    fun taiwanHolidaysRealCalendarAndSpecialRuleCasesMatchSwift() {
        // Real Gregorian calendar check for 2026 & 2027 (HolidayTests.testOnTheRealCalendarTheRulesGiveTheReferencesDaysOff).
        fun realDays(year: Long, month: Long, day: Long): Long {
            val y = if (month <= 2L) year - 1L else year
            val era = (if (y >= 0L) y else y - 399L) / 400L
            val yoe = y - era * 400L
            val doy = (153L * (month + if (month > 2L) -3L else 9L) + 2L) / 5L + day - 1L
            val doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
            return era * 146_097L + doe - 719_468L - 20_454L
        }
        val realWeek = TaiwanHolidays.Week(
            day = { mmdd, year -> realDays(2026L + year, (mmdd / 100).toLong(), (mmdd % 100).toLong()) },
            weekday = { day -> (((day + 4L) % 7L + 7L) % 7L).toInt() },
        )
        val reference = mapOf(
            2026L to listOf(
                "01-01", "02-15", "02-16", "02-17", "02-18", "02-19", "02-20", "02-27", "02-28", "04-03", "04-04", "04-05",
                "04-06", "05-01", "06-19", "09-25", "09-28", "10-09", "10-10", "10-25", "10-26", "12-25",
            ),
            2027L to listOf(
                "01-01", "02-04", "02-05", "02-06", "02-07", "02-08", "02-09", "02-10", "02-28", "03-01", "04-04", "04-05",
                "04-06", "04-30", "05-01", "06-09", "09-15", "09-28", "10-10", "10-11", "10-25", "12-24", "12-25", "12-31",
            ),
        )
        val off = (0L..2L).flatMap { TaiwanHolidaysEngine.daysOff(it, on = realWeek).map { d -> d.day } }
        for ((year, dates) in reference) {
            val expected = dates.map { realDays(year, it.substring(0, 2).toLong(), it.substring(3, 5).toLong()) }
                .filter { !realWeek.isWeekend(it) }.toSet()
            val start = realDays(year, 1L, 1L)
            val end = realDays(year + 1L, 1L, 1L)
            assertEquals("$year", expected, off.filter { it in start until end && !realWeek.isWeekend(it) }.toSet())
        }

        // Two holidays on one weekend day (2042: Mid-Autumn + Teachers' Day on 9/28 shifted to Saturday) make up one day.
        val y2042 = 2042L - TaiwanHolidaysEngine.FIRST_GAME_YEAR
        assertEquals(928, TaiwanHolidaysEngine.lunarDates(2042L)[3])
        val shared = TaiwanHolidays.Week.GAME.day(928, y2042)
        val shiftSat = (6 - GameHolidayCalendar.weekday(shared)).toLong()
        val satWeek = TaiwanHolidays.Week(
            day = TaiwanHolidays.Week.GAME.day,
            weekday = { GameHolidayCalendar.weekday(it + shiftSat) },
        )
        assertEquals(6, satWeek.weekday(shared))
        val satOff = TaiwanHolidaysEngine.daysOff(y2042, on = satWeek)
        assertEquals(1, satOff.count { it.kind == HolidayKind.MID_AUTUMN || it.kind == HolidayKind.TEACHERS_DAY })
        assertEquals(satOff.size, satOff.map { it.day }.toSet().size)

        // Children's Day and Qingming both on 4/4 (2025, game year -1) across all 7 weekdays (Swift 6.4.4 golden).
        val qm404Day = TaiwanHolidays.Week.GAME.day(404, -1L)
        val expectedQm404 = listOf(
            "-274,-271", // Sun
            "-272,-271", // Mon
            "-273,-272", // Tue
            "-273,-272", // Wed
            "-272,-271", // Thu -> Children's Day moves to 4/5!
            "-273,-272", // Fri
            "-274,-273", // Sat
        )
        for (targetWeekday in 0..6) {
            val shift = (targetWeekday - GameHolidayCalendar.weekday(qm404Day)).toLong()
            val week = TaiwanHolidays.Week(
                day = TaiwanHolidays.Week.GAME.day,
                weekday = { GameHolidayCalendar.weekday(it + shift) },
            )
            val actual = TaiwanHolidaysEngine.daysOff(-1L, on = week)
                .filter { it.kind == HolidayKind.QINGMING }
                .joinToString(",") { it.day.toString() }
            assertEquals("weekday=$targetWeekday", expectedQm404[targetWeekday], actual)
        }
    }

    // endregion

    // region TaiwanFestivalsEngine (TaiwanFestivals.swift)

    private fun testFestivalAndVenueWorld(): TaiwanFestivalWorld {
        val stations = listOf(
            TaiwanFestivalStation(10L, CatalogPlanPoint(100_000L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(2L, CatalogPlanPoint(150_000L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(1L, CatalogPlanPoint(50_000L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(3L, CatalogPlanPoint(100_000L, 202_400L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(4L, CatalogPlanPoint(100_000L, 202_401L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(5L, CatalogPlanPoint(100_001L, 100_000L), allowsService = false, hasDemand = true),
            TaiwanFestivalStation(6L, CatalogPlanPoint(100_002L, 100_000L), allowsService = true, hasDemand = false),
            TaiwanFestivalStation(7L, CatalogPlanPoint(100_003L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(8L, CatalogPlanPoint(100_004L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(9L, CatalogPlanPoint(100_005L, 100_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(11L, CatalogPlanPoint(300_000L, 300_000L), allowsService = true, hasDemand = true),
            TaiwanFestivalStation(12L, CatalogPlanPoint(300_000L, 300_000L), allowsService = true, hasDemand = true),
        )
        val lines = listOf(
            TaiwanFestivalLine(isFreight = true, stops = stations.map { it.id }, hasMainTrains = true),
            TaiwanFestivalLine(
                isFreight = false,
                stops = listOf(10L, 2L, 1L, 3L, 4L, 5L, 6L, 11L, 12L),
                hasMainTrains = true,
            ),
            TaiwanFestivalLine(
                isFreight = false,
                stops = listOf(8L, 9L),
                hasMainTrains = false,
                patterns = listOf(
                    TaiwanFestivalLinePattern(hasTrains = true, calls = listOf(1, 99)),
                    TaiwanFestivalLinePattern(hasTrains = false, calls = listOf(0)),
                ),
            ),
        )
        return TaiwanFestivalWorld(CatalogWorldBounds(400_000L, 400_000L), stations, lines)
    }

    @Test
    fun taiwanFestivalDatesAndPropertiesMatchSwiftGolden() {
        assertEquals(800L, TaiwanFestivalsEngine.boost(FestivalKind.MAZU_PROCESSION))
        assertEquals(1_000L, TaiwanFestivalsEngine.boost(FestivalKind.LANTERN_FESTIVAL))
        assertEquals(1_200L, TaiwanFestivalsEngine.boost(FestivalKind.NEW_YEARS_EVE))
        assertEquals(400L, TaiwanFestivalsEngine.boost(FestivalKind.MID_AUTUMN))

        assertEquals(0..<24, TaiwanFestivalsEngine.hours(FestivalKind.MAZU_PROCESSION))
        assertEquals(17..<23, TaiwanFestivalsEngine.hours(FestivalKind.LANTERN_FESTIVAL))
        assertEquals(20..<24, TaiwanFestivalsEngine.hours(FestivalKind.NEW_YEARS_EVE))
        assertEquals(17..<23, TaiwanFestivalsEngine.hours(FestivalKind.MID_AUTUMN))

        val lines = ArrayList<String>()
        for (realYear in 1980L..2160L) {
            val row = TaiwanFestivalsEngine.lunarDates(realYear)
            lines.add("L|$realYear|${row[0]},${row[1]}")
        }
        for (kind in FestivalKind.entries) {
            for (year in -30L..160L) {
                val start = TaiwanFestivalsEngine.start(kind, year)
                assertEquals("$kind $year", year, GameHolidayCalendar.yearOfDay(start))
                val ok0 = TaiwanFestivalsEngine.starts(kind, start)
                val okPrev = TaiwanFestivalsEngine.starts(kind, start - 1L)
                val okNext = TaiwanFestivalsEngine.starts(kind, start + 1L)
                lines.add("S|${kind.rawValue}|$year|$start|$ok0|$okPrev|$okNext")
            }
        }
        assertEquals(
            "3d9d16ed253ae562e72e1950b081c8af4fd04fe44d487c447a7a60a17034ecca",
            sha256Hex(lines.joinToString("\n")),
        )
    }

    @Test
    fun taiwanFestivalSitesStationsAndNamedEventsMatchSwiftGolden() {
        val world = testFestivalAndVenueWorld()
        assertEquals(
            listOf(10L, 9L, 1L),
            TaiwanFestivalsEngine.festivalStations(CatalogPlanPoint(100_000L, 100_000L), world),
        )
        assertEquals(
            listOf(3L, 4L, 10L),
            TaiwanFestivalsEngine.festivalStations(CatalogPlanPoint(100_000L, 202_400L), world),
        )
        assertEquals(
            listOf(11L, 12L),
            TaiwanFestivalsEngine.festivalStations(CatalogPlanPoint(300_000L, 300_000L), world),
        )

        val rawSites = listOf(
            FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(100_000L, 100_000L)),
            FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(300_000L, 300_000L)),
            FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(400_000L, 100_000L)),
            FestivalSite(FestivalKind.NEW_YEARS_EVE, CatalogPlanPoint(100_000L, 100_000L)),
            FestivalSite(FestivalKind.LANTERN_FESTIVAL, CatalogPlanPoint(100_000L, 202_400L)),
            FestivalSite(FestivalKind.MAZU_PROCESSION, CatalogPlanPoint(-1L, 0L)),
            FestivalSite(FestivalKind.MAZU_PROCESSION, CatalogPlanPoint(0L, 0L)),
        )
        // Demand events off -> null.
        assertNull(TaiwanFestivalsEngine.setFestivalSites(false, world.bounds, rawSites))
        val kept = TaiwanFestivalsEngine.setFestivalSites(true, world.bounds, rawSites)!!
        assertTrue(TaiwanFestivalsEngine.areSitesValid(kept, world.bounds))
        val encodedSites = MultiRegionJson.encode(JsonValue.Array(kept.map(TaiwanFestivalsEngine::festivalSiteToJson)))
        assertEquals(
            """[{"kind":"mazuProcession","point":{"x":0,"y":0}},{"kind":"lanternFestival","point":{"x":100000,"y":202400}},{"kind":"newYearsEve","point":{"x":100000,"y":100000}},{"kind":"midAutumn","point":{"x":300000,"y":300000}}]""",
            encodedSites,
        )
        assertEquals(
            kept,
            MultiRegionJson.list(MultiRegionJson.parse(encodedSites), TaiwanFestivalsEngine::festivalSiteFromJson),
        )

        val namedLines = ArrayList<String>()
        for (day in -30L..1500L) {
            val events = TaiwanFestivalsEngine.namedFestivalEvents(day, kept, world)
            if (events.isNotEmpty()) {
                assertTrue(events.all { it.isValid })
                namedLines.add("$day|${MultiRegionJson.encode(events)}")
            }
        }
        assertEquals(13, namedLines.size)
        assertEquals(
            "1e29e8960c3491699bf488e21ab72c59b97110cd5cdf1536d6d20b3f4371447f",
            sha256Hex(namedLines.joinToString("\n")),
        )
        assertEquals(
            """-6|[{"announced":-6,"boost":1200,"end":0,"festival":"newYearsEve","kind":"festival","start":-1,"station":10},{"announced":-6,"boost":1200,"end":0,"festival":"newYearsEve","kind":"festival","start":-1,"station":9},{"announced":-6,"boost":1200,"end":0,"festival":"newYearsEve","kind":"festival","start":-1,"station":1}]""",
            namedLines.first(),
        )
        assertEquals(
            """1090|[{"announced":1090,"boost":1200,"end":1096,"festival":"newYearsEve","kind":"festival","start":1095,"station":10},{"announced":1090,"boost":1200,"end":1096,"festival":"newYearsEve","kind":"festival","start":1095,"station":9},{"announced":1090,"boost":1200,"end":1096,"festival":"newYearsEve","kind":"festival","start":1095,"station":1}]""",
            namedLines.first { it.startsWith("1090|") },
        )

        // PlanPoint limit and DemandEvent validation edge cases.
        val limit = TaiwanFestivalsEngine.WORLD_COORDINATE_LIMIT
        assertEquals(
            CatalogPlanPoint(-limit, limit),
            TaiwanFestivalsEngine.planPointFromJson(MultiRegionJson.parse("""{"x":${-limit},"y":$limit}""")),
        )
        assertThrows(MultiRegionDecodingException::class.java) {
            TaiwanFestivalsEngine.planPointFromJson(MultiRegionJson.parse("""{"x":${limit + 1L},"y":0}"""))
        }
        assertThrows(MultiRegionDecodingException::class.java) {
            TaiwanFestivalsEngine.planPointFromJson(MultiRegionJson.parse("""{"x":0,"y":${-limit - 1L}}"""))
        }
        assertFalse(TaiwanFestivalDemandEvent(TaiwanFestivalDemandEventKind.CROWD_SURGE, 1L, 0L, 1L, 2L, 600L, venue = "").isValid)
        assertFalse(TaiwanFestivalDemandEvent(TaiwanFestivalDemandEventKind.CROWD_SURGE, 1L, 0L, 1L, 2L, 600L, opens = 1_020L, closes = null).isValid)
        assertTrue(TaiwanFestivalDemandEvent(TaiwanFestivalDemandEventKind.CROWD_SURGE, 1L, 0L, 1L, 2L, 600L, opens = 1_140L, closes = 1_320L, venue = "arena").isValid)
    }

    // endregion

    // region EventVenuesEngine (EventVenues.swift)

    @Test
    fun eventVenueKindHoldsMatrixMatchesSwift() {
        assertTrue(EventVenuesEngine.holds(EventVenueKind.STADIUM, TaiwanFestivalDemandEventKind.CROWD_SURGE))
        assertTrue(EventVenuesEngine.holds(EventVenueKind.ARENA, TaiwanFestivalDemandEventKind.CROWD_SURGE))
        assertFalse(EventVenuesEngine.holds(EventVenueKind.EXHIBITION_HALL, TaiwanFestivalDemandEventKind.CROWD_SURGE))

        assertFalse(EventVenuesEngine.holds(EventVenueKind.STADIUM, TaiwanFestivalDemandEventKind.EXHIBITION))
        assertFalse(EventVenuesEngine.holds(EventVenueKind.ARENA, TaiwanFestivalDemandEventKind.EXHIBITION))
        assertTrue(EventVenuesEngine.holds(EventVenueKind.EXHIBITION_HALL, TaiwanFestivalDemandEventKind.EXHIBITION))

        for (kind in EventVenueKind.entries) {
            assertFalse(EventVenuesEngine.holds(kind, TaiwanFestivalDemandEventKind.FESTIVAL))
        }
    }

    @Test
    fun eventVenueValidationFilteringAndDrawsMatchSwiftGolden() {
        val world = testFestivalAndVenueWorld()
        val cjk21 = "漢".repeat(21) // 63 UTF-8 bytes: valid
        val cjk22 = "漢".repeat(22) // 66 UTF-8 bytes: invalid
        assertTrue(EventVenuesEngine.isValid(EventVenue("a".repeat(64), EventVenueKind.ARENA, CatalogPlanPoint(0L, 0L), 1L)))
        assertFalse(EventVenuesEngine.isValid(EventVenue("a".repeat(65), EventVenueKind.ARENA, CatalogPlanPoint(0L, 0L), 1L)))
        assertTrue(EventVenuesEngine.isValid(EventVenue(cjk21, EventVenueKind.EXHIBITION_HALL, CatalogPlanPoint(0L, 0L), 200_000L)))
        assertFalse(EventVenuesEngine.isValid(EventVenue(cjk22, EventVenueKind.EXHIBITION_HALL, CatalogPlanPoint(0L, 0L), 1L)))
        assertFalse(EventVenuesEngine.isValid(EventVenue("v", EventVenueKind.STADIUM, CatalogPlanPoint(0L, 0L), 0L)))
        assertFalse(EventVenuesEngine.isValid(EventVenue("v", EventVenueKind.STADIUM, CatalogPlanPoint(0L, 0L), 200_001L)))

        val rawVenues = listOf(
            EventVenue("", EventVenueKind.STADIUM, CatalogPlanPoint(100_000L, 100_000L), 10_000L),
            EventVenue("a".repeat(65), EventVenueKind.STADIUM, CatalogPlanPoint(100_000L, 100_000L), 10_000L),
            EventVenue(cjk22, EventVenueKind.STADIUM, CatalogPlanPoint(100_000L, 100_000L), 10_000L),
            EventVenue("v1", EventVenueKind.ARENA, CatalogPlanPoint(-1L, 100_000L), 10_000L),
            EventVenue("v1", EventVenueKind.STADIUM, CatalogPlanPoint(100_000L, 100_000L), 40_000L),
            EventVenue("v1", EventVenueKind.ARENA, CatalogPlanPoint(300_000L, 300_000L), 5_000L),
            EventVenue("v2", EventVenueKind.ARENA, CatalogPlanPoint(100_000L, 202_400L), 15_000L),
            EventVenue("v3", EventVenueKind.STADIUM, CatalogPlanPoint(300_000L, 300_000L), 55_000L),
            EventVenue("v4", EventVenueKind.EXHIBITION_HALL, CatalogPlanPoint(100_000L, 100_000L), 30_000L),
            EventVenue("v5", EventVenueKind.EXHIBITION_HALL, CatalogPlanPoint(300_000L, 300_000L), 20_000L),
            EventVenue("v_unreached", EventVenueKind.STADIUM, CatalogPlanPoint(0L, 399_999L), 200_000L),
            EventVenue("v_zero", EventVenueKind.ARENA, CatalogPlanPoint(100_000L, 100_000L), 0L),
            EventVenue("v_over", EventVenueKind.ARENA, CatalogPlanPoint(100_000L, 100_000L), 200_001L),
            EventVenue(cjk21, EventVenueKind.EXHIBITION_HALL, CatalogPlanPoint(100_000L, 202_400L), 1L),
        )
        assertNull(EventVenuesEngine.setEventVenues(false, world.bounds, rawVenues))
        val kept = EventVenuesEngine.setEventVenues(true, world.bounds, rawVenues)!!
        assertTrue(EventVenuesEngine.areVenuesValid(kept, world.bounds))

        val encodedVenues = MultiRegionJson.encode(JsonValue.Array(kept.map(EventVenuesEngine::eventVenueToJson)))
        assertEquals(
            """[{"id":"v1","kind":"stadium","point":{"x":100000,"y":100000},"seats":40000},{"id":"v2","kind":"arena","point":{"x":100000,"y":202400},"seats":15000},{"id":"v3","kind":"stadium","point":{"x":300000,"y":300000},"seats":55000},{"id":"v4","kind":"exhibitionHall","point":{"x":100000,"y":100000},"seats":30000},{"id":"v5","kind":"exhibitionHall","point":{"x":300000,"y":300000},"seats":20000},{"id":"v_unreached","kind":"stadium","point":{"x":0,"y":399999},"seats":200000},{"id":"$cjk21","kind":"exhibitionHall","point":{"x":100000,"y":202400},"seats":1}]""",
            encodedVenues,
        )
        assertEquals(
            kept,
            MultiRegionJson.list(MultiRegionJson.parse(encodedVenues), EventVenuesEngine::eventVenueFromJson),
        )

        val stationsStr = kept.joinToString(",") {
            "${it.id}:${EventVenuesEngine.eventVenueStation(it, world)?.toString() ?: "nil"}"
        }
        assertEquals("v1:10,v2:3,v3:11,v4:10,v5:11,v_unreached:nil,$cjk21:3", stationsStr)

        // Cap at 64 venues.
        val many = (1..70).map { i -> EventVenue("m$i", EventVenueKind.ARENA, CatalogPlanPoint(100_000L, 100_000L), 1_000L) }
        val capped = EventVenuesEngine.setEventVenues(true, world.bounds, many)!!
        assertEquals(64, capped.size)
        assertEquals("m1", capped.first().id)
        assertEquals("m64", capped.last().id)
        assertFalse(EventVenuesEngine.areVenuesValid(many, world.bounds))

        // 1,500 draws across 5 seeds x 3 kinds x 100 draw indices (Swift 6.4.4 golden).
        val drawLines = ArrayList<String>()
        for (seed in listOf(0u, 1u, 42u, 999_999u, UInt.MAX_VALUE)) {
            val schedule = EventVenueSchedule(seed = seed, venues = kept)
            for (kind in TaiwanFestivalDemandEventKind.entries) {
                for (draw in 0L until 100L) {
                    val result = EventVenuesEngine.drawEventVenue(schedule, kind, draw, world)
                    if (result != null) {
                        drawLines.add("$seed|${kind.rawValue}|$draw|${result.venue.id}|${result.station}")
                    } else {
                        drawLines.add("$seed|${kind.rawValue}|$draw|nil")
                    }
                }
            }
        }
        assertEquals(
            "04f7c8cabe779b18d257ef82caffdbd974b50805bd87fcc865275dfd427eaa99",
            sha256Hex(drawLines.joinToString("\n")),
        )
        assertEquals(
            "42|crowdSurge|0|v3|11;42|crowdSurge|1|v2|3;42|crowdSurge|2|v3|11;42|crowdSurge|3|v1|10;42|crowdSurge|4|v1|10;42|crowdSurge|5|v1|10;42|crowdSurge|6|v1|10;42|crowdSurge|7|v2|3;42|crowdSurge|8|v3|11;42|crowdSurge|9|v3|11",
            drawLines.filter { it.startsWith("42|crowdSurge|") }.take(10).joinToString(";"),
        )
        assertEquals(
            "4294967295|exhibition|0|v5|11;4294967295|exhibition|1|v4|10;4294967295|exhibition|2|v4|10;4294967295|exhibition|3|v4|10;4294967295|exhibition|4|v4|10",
            drawLines.filter { it.startsWith("4294967295|exhibition|") }.take(5).joinToString(";"),
        )
    }

    // endregion

    // region SaveFixtures JSON round-trip

    @Test
    fun saveFixturesRoundTripDisruptionsSitesVenuesAndEvents() {
        // v37-holidays.json: disruptions without seed.
        val v37Disruptions = fixtureJson("v37-holidays.json").obj("world")!!.obj("disruptions")!!
        val parsed37 = HolidayDisruptions.fromJson(v37Disruptions)
        assertEquals(HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "TW", null), parsed37)
        assertEquals(MultiRegionJson.encode(v37Disruptions), MultiRegionJson.encode(parsed37))

        // v41-weather.json: disruptions with seed = 7.
        val v41Disruptions = fixtureJson("v41-weather.json").obj("world")!!.obj("disruptions")!!
        val parsed41 = HolidayDisruptions.fromJson(v41Disruptions)
        assertEquals(HolidayDisruptions.create(HolidayDisruptionLevel.STANDARD, "TW", 7u), parsed41)
        assertEquals(MultiRegionJson.encode(v41Disruptions), MultiRegionJson.encode(parsed41))

        // v130-kansai-shinkansen-bought.json: JP light seed = 1.
        val v130Disruptions = fixtureJson("v130-kansai-shinkansen-bought.json").obj("world")!!.obj("disruptions")!!
        val parsed130 = HolidayDisruptions.fromJson(v130Disruptions)
        assertEquals(HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "JP", 1u), parsed130)
        assertEquals(MultiRegionJson.encode(v130Disruptions), MultiRegionJson.encode(parsed130))

        // v84-festivals.json: 4 festival sites and lantern festival events.
        val v84Demand = fixtureJson("v84-festivals.json").obj("world")!!.obj("demandEvents")!!
        val v84SitesJson = v84Demand.members.getValue("sites")
        val v84Sites = MultiRegionJson.list(v84SitesJson, TaiwanFestivalsEngine::festivalSiteFromJson)
        assertEquals(
            listOf(FestivalKind.MAZU_PROCESSION, FestivalKind.LANTERN_FESTIVAL, FestivalKind.NEW_YEARS_EVE, FestivalKind.MID_AUTUMN),
            v84Sites.map { it.kind },
        )
        assertEquals(
            MultiRegionJson.encode(v84SitesJson),
            MultiRegionJson.encode(JsonValue.Array(v84Sites.map(TaiwanFestivalsEngine::festivalSiteToJson))),
        )
        val v84EventsJson = v84Demand.members.getValue("events")
        val v84Events = MultiRegionJson.list(v84EventsJson, TaiwanFestivalDemandEvent::fromJson)
        assertTrue(v84Events.any { it.festival == FestivalKind.LANTERN_FESTIVAL })
        assertTrue(v84Events.all { it.isValid })
        assertEquals(MultiRegionJson.encode(v84EventsJson), MultiRegionJson.encode(v84Events))

        // v104-event-venues.json: 2 event venues and 1 timed venue crowdSurge.
        val v104Demand = fixtureJson("v104-event-venues.json").obj("world")!!.obj("demandEvents")!!
        val v104VenuesJson = v104Demand.members.getValue("venues")
        val v104Venues = MultiRegionJson.list(v104VenuesJson, EventVenuesEngine::eventVenueFromJson)
        assertEquals(listOf("arena", "hall"), v104Venues.map { it.id })
        assertTrue(v104Venues.all(EventVenuesEngine::isValid))
        assertEquals(
            MultiRegionJson.encode(v104VenuesJson),
            MultiRegionJson.encode(JsonValue.Array(v104Venues.map(EventVenuesEngine::eventVenueToJson))),
        )
        val v104EventsJson = v104Demand.members.getValue("events")
        val v104Events = MultiRegionJson.list(v104EventsJson, TaiwanFestivalDemandEvent::fromJson)
        assertEquals(listOf("arena"), v104Events.map { it.venue })
        assertEquals(listOf(1_140L), v104Events.map { it.opens })
        assertEquals(listOf(1_320L), v104Events.map { it.closes })
        assertTrue(v104Events.all { it.isValid })
        assertEquals(MultiRegionJson.encode(v104EventsJson), MultiRegionJson.encode(v104Events))

        // v107-night-terminal-berths.json: disruptions + 2 sites + 13 venues together.
        val v107World = fixtureJson("v107-night-terminal-berths.json").obj("world")!!
        val v107Disruptions = HolidayDisruptions.fromJson(v107World.obj("disruptions")!!)
        assertEquals(HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, "TW", 1u), v107Disruptions)
        val v107Demand = v107World.obj("demandEvents")!!
        val v107Sites = MultiRegionJson.list(v107Demand.members.getValue("sites"), TaiwanFestivalsEngine::festivalSiteFromJson)
        val v107Venues = MultiRegionJson.list(v107Demand.members.getValue("venues"), EventVenuesEngine::eventVenueFromJson)
        assertEquals(2, v107Sites.size)
        assertEquals(13, v107Venues.size)
        assertTrue(v107Venues.all(EventVenuesEngine::isValid))
        assertNotEquals(
            MultiRegionJson.encode(JsonValue.Array(v107Sites.map(TaiwanFestivalsEngine::festivalSiteToJson))),
            MultiRegionJson.encode(JsonValue.Array(v107Venues.map(EventVenuesEngine::eventVenueToJson))),
        )
    }

    // endregion
}
