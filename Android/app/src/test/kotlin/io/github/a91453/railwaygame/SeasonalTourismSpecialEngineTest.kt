package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2096: iOS decision 1591's seasonal specials' contracts
 * ([SeasonalTourismSpecialSpec]) and the board that reads them
 * ([SeasonalTourismSpecialEngine]).
 *
 * Part 1 mirrors every test of
 * `Tests/GamePresentationStandaloneTests/SeasonalTourismSpecialTests.swift`
 * with the same numbers (the one that builds a `GameWorld` uses station
 * snapshots instead). Part 2 reads the Swift sources and holds every
 * contract, constant, enum and three-language text to them.
 */
class SeasonalTourismSpecialEngineTest {
    private val engine = SeasonalTourismSpecialEngine
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE
    private val languages = AdvisorLanguage.entries

    private fun spec(id: String): SeasonalTourismSpecialSpec =
        SeasonalTourismSpecialSpec.spec(id) ?: throw AssertionError("no contract $id")

    private fun keys(vararg names: String): Set<String> = engine.stationKeys(names.toList())

    // region Part 1: iOS's own tests

    @Test
    fun catalogHoldsEveryContractOnceWithSaneNumbers() {
        val ids = SeasonalTourismSpecialSpec.catalog.map { it.id }
        assertEquals("ids must be unique", ids.size, ids.toSet().size)
        assertEquals(
            setOf(
                "tw-pingxi-lantern-extras", "tw-shanlan-rice-waves", "tw-midsummer-formosa-steam",
                "tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
                "hk-mid-autumn-overnight", "fi-christmas-night-train",
            ),
            ids.toSet(),
        )
        assertEquals(4, SeasonalTourismSpecialSpec.catalog.count { it.region == SeasonalTourismRegion.TAIWAN })
        assertEquals(4, SeasonalTourismSpecialSpec.catalog.count { it.region == SeasonalTourismRegion.JAPAN })
        assertEquals(1, SeasonalTourismSpecialSpec.catalog.count { it.region == SeasonalTourismRegion.HONG_KONG })
        assertEquals(1, SeasonalTourismSpecialSpec.catalog.count { it.region == SeasonalTourismRegion.ROVANIEMI })
        for (spec in SeasonalTourismSpecialSpec.catalog) {
            assertFalse(spec.id, spec.months.isEmpty())
            assertTrue(spec.id, spec.months.all { it in 1..12 })
            assertTrue(spec.id, spec.peakDemandBasisPoints > SeasonalTourismSpecialSpec.BASIS_POINT_SCALE)
            assertTrue(spec.id, spec.peakDemandBasisPoints <= SeasonalTourismSpecialSpec.MAXIMUM_PEAK_BASIS_POINTS)
            assertTrue(spec.id, spec.suggestedExtraRuns > 0)
            assertTrue(spec.id, spec.baseDailyVisitors > 0)
            assertTrue(spec.id, spec.seatsPerConsist > 0)
            assertTrue(spec.id, spec.stations.size >= 2)
            assertTrue(spec.id, spec.requiredStationCount in 1..spec.stations.size)
            assertEquals("${spec.id} repeats a station", spec.stations.size, spec.stations.map { it.key }.toSet().size)
        }
    }

    @Test
    fun contractsKeepTheirRealSeasons() {
        assertEquals(setOf(2), spec("tw-pingxi-lantern-extras").months)
        assertEquals(setOf(6, 7, 8), spec("tw-midsummer-formosa-steam").months)
        assertEquals(setOf(5, 6, 10, 11), spec("tw-shanlan-rice-waves").months)
        val blue = spec("tw-blue-train-south-link")
        assertEquals((1..12).toSet(), blue.months)
        assertTrue(blue.weekendsOnly)
        assertEquals(setOf(3, 4, 11), spec("jp-kyoto-arashiyama-seasonal").months)
        assertEquals(13_500, spec("tw-midsummer-formosa-steam").peakDemandBasisPoints)
        assertEquals("玉里", spec("tw-midsummer-formosa-steam").stations.first().nameZH)
        assertEquals("臺東", spec("tw-midsummer-formosa-steam").stations.last().nameZH)
        assertEquals("花蓮", spec("tw-shanlan-rice-waves").stations.first().nameZH)
        assertEquals("池上", spec("tw-shanlan-rice-waves").stations.last().nameZH)
        assertEquals(setOf(9, 10), spec("hk-mid-autumn-overnight").months)
        assertEquals(setOf(12, 1, 2, 3), spec("fi-christmas-night-train").months)
        assertEquals("枋寮", blue.stations.first().nameZH)
        assertEquals("臺東", blue.stations.last().nameZH)
    }

    @Test
    fun everySuggestedTrainIsOneTheGameDraws() {
        // iOS asks `Map3DShowcase.entry` and `Map3DTrainRegistry`; Android has
        // neither, so the Swift sources that declare them are read instead.
        val showcase = repository("Sources/GamePresentation/Map3DShowcase.swift")
        val presentation = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation")
            .walkTopDown().filter { it.isFile && it.extension == "swift" && it.name.startsWith("Map3D") }
            .map { it.readText() }.toList()
        for (spec in SeasonalTourismSpecialSpec.catalog) {
            if (spec.region != SeasonalTourismRegion.TAIWAN) {
                assertTrue(
                    "${spec.id}: ${spec.trainKey} is not a registered train",
                    presentation.any { "id: \"${spec.trainKey}\"," in it },
                )
                assertTrue("the registered trains join the showcase", "Map3DTrainRegistry.trains.flatMap(\\.showcase)" in showcase)
            } else {
                assertTrue("${spec.id}: ${spec.trainKey} is not in the showcase", "Entry(\"${spec.trainKey}\"," in showcase)
            }
        }
        assertEquals("SUMMER", SeasonalTourismSpecialSpec.spec("tw-midsummer-formosa-steam")?.trainKey)
        assertEquals("SHANLAN", SeasonalTourismSpecialSpec.spec("tw-shanlan-rice-waves")?.trainKey)
        assertEquals("BLUE", SeasonalTourismSpecialSpec.spec("tw-blue-train-south-link")?.trainKey)
        assertEquals("meitetsu2000", SeasonalTourismSpecialSpec.spec("jp-nagoya-museky-holiday")?.trainKey)
        assertEquals("kyushuAsoboy", SeasonalTourismSpecialSpec.spec("jp-aso-boy-highlands")?.trainKey)
        assertEquals("kyushuYufuinNoMori", SeasonalTourismSpecialSpec.spec("jp-yufuin-no-mori-onsen")?.trainKey)
        assertEquals("mtrUrbanLine", SeasonalTourismSpecialSpec.spec("hk-mid-autumn-overnight")?.trainKey)
        assertEquals("finlandNight", SeasonalTourismSpecialSpec.spec("fi-christmas-night-train")?.trainKey)
    }

    @Test
    fun everyTextIsWrittenInAllThreeLanguages() {
        for (spec in SeasonalTourismSpecialSpec.catalog) {
            for (language in languages) {
                assertFalse("${spec.id} title $language", spec.title(language).isEmpty())
                assertFalse("${spec.id} summary $language", spec.summary(language).isEmpty())
                assertFalse(spec.region.title(language).isEmpty())
                for (stop in spec.stations) assertFalse("${spec.id} station $language", stop.name(language).isEmpty())
                val status = engine.status(spec, spec.sortedMonths[0], emptySet())
                assertFalse(status.readinessText(language).isEmpty())
                assertFalse(status.forecastText(language).isEmpty())
                assertFalse(status.daysText(language).isEmpty())
                assertFalse(status.phase.title(language).isEmpty())
            }
            assertNotEquals(spec.id, spec.title.english, spec.title.chinese)
            assertNotEquals(spec.id, spec.summary.english, spec.summary.japanese)
        }
        for (phase in SeasonalTourismSpecialEngine.Phase.entries) {
            for (language in languages) assertFalse(phase.title(language).isEmpty())
        }
    }

    @Test
    fun monthWrapsAroundTheYear() {
        assertEquals(1, engine.monthAfter(12))
        assertEquals(2, engine.monthAfter(1))
        assertEquals(12, engine.normalizedMonth(0))
        assertEquals(1, engine.normalizedMonth(13))
        assertEquals(11, engine.normalizedMonth(-1))
        assertEquals(1, engine.normalizedMonth(25))
    }

    @Test
    fun twelveMonthLookupOfEveryContract() {
        val expectedRunning = mapOf(
            1 to setOf("tw-blue-train-south-link", "jp-nagoya-museky-holiday", "fi-christmas-night-train"),
            2 to setOf("tw-pingxi-lantern-extras", "tw-blue-train-south-link", "fi-christmas-night-train"),
            3 to setOf(
                "tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-aso-boy-highlands",
                "fi-christmas-night-train",
            ),
            4 to setOf(
                "tw-blue-train-south-link", "jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            ),
            5 to setOf(
                "tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            ),
            6 to setOf("tw-shanlan-rice-waves", "tw-midsummer-formosa-steam", "tw-blue-train-south-link"),
            7 to setOf(
                "tw-midsummer-formosa-steam", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            ),
            8 to setOf(
                "tw-midsummer-formosa-steam", "tw-blue-train-south-link", "jp-nagoya-museky-holiday",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            ),
            9 to setOf("tw-blue-train-south-link", "hk-mid-autumn-overnight"),
            10 to setOf(
                "tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
                "hk-mid-autumn-overnight",
            ),
            11 to setOf(
                "tw-shanlan-rice-waves", "tw-blue-train-south-link", "jp-kyoto-arashiyama-seasonal",
                "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen",
            ),
            12 to setOf("tw-blue-train-south-link", "jp-nagoya-museky-holiday", "fi-christmas-night-train"),
        )
        val expectedNext = mapOf(
            1 to setOf("tw-pingxi-lantern-extras"),
            2 to setOf("jp-nagoya-museky-holiday", "jp-kyoto-arashiyama-seasonal", "jp-aso-boy-highlands"),
            3 to setOf("jp-yufuin-no-mori-onsen"),
            4 to setOf("tw-shanlan-rice-waves"),
            5 to setOf("tw-midsummer-formosa-steam"),
            6 to setOf("jp-nagoya-museky-holiday", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"),
            7 to emptySet(),
            8 to setOf("hk-mid-autumn-overnight"),
            9 to setOf("tw-shanlan-rice-waves", "jp-aso-boy-highlands", "jp-yufuin-no-mori-onsen"),
            10 to setOf("jp-kyoto-arashiyama-seasonal"),
            11 to setOf("jp-nagoya-museky-holiday", "fi-christmas-night-train"),
            12 to emptySet<String>(),
        )
        for (month in 1..12) {
            val all = engine.statuses(month, emptyList())
            assertEquals(SeasonalTourismSpecialSpec.catalog.size, all.size)
            val running = all.filter { it.phase == SeasonalTourismSpecialEngine.Phase.IN_SEASON }.map { it.id }.toSet()
            val next = all.filter { it.phase == SeasonalTourismSpecialEngine.Phase.NEXT_MONTH }.map { it.id }.toSet()
            assertEquals("month $month running", expectedRunning[month], running)
            assertEquals("month $month next", expectedNext[month], next)
            val board = engine.board(month, emptyList())
            assertEquals("month $month board", running + next, board.map { it.id }.toSet())
            assertTrue(board.all { it.phase != SeasonalTourismSpecialEngine.Phase.OFF_SEASON })
            // Running ones come first.
            val phases = board.map { it.phase }
            assertEquals("month $month order", phases.sorted(), phases)
        }
    }

    @Test
    fun phaseWrapsDecemberIntoJanuary() {
        val pingxi = spec("tw-pingxi-lantern-extras")
        assertEquals(SeasonalTourismSpecialEngine.Phase.NEXT_MONTH, engine.phase(pingxi, 1))
        assertEquals(SeasonalTourismSpecialEngine.Phase.IN_SEASON, engine.phase(pingxi, 2))
        assertEquals(SeasonalTourismSpecialEngine.Phase.OFF_SEASON, engine.phase(pingxi, 3))
        assertEquals("13 reads as January", SeasonalTourismSpecialEngine.Phase.NEXT_MONTH, engine.phase(pingxi, 13))
        val nagoya = spec("jp-nagoya-museky-holiday")
        assertEquals(SeasonalTourismSpecialEngine.Phase.NEXT_MONTH, engine.phase(nagoya, 11))
        assertEquals(SeasonalTourismSpecialEngine.Phase.IN_SEASON, engine.phase(nagoya, 12))
    }

    @Test
    fun stationCoverageAndEligibility() {
        val steam = spec("tw-midsummer-formosa-steam")
        val none = engine.status(steam, 7, emptySet())
        assertFalse(none.isEligible)
        assertEquals(0, none.coverageBasisPoints)
        assertEquals(3, none.stationsStillNeeded)
        assertEquals(listOf("玉里", "池上", "關山", "臺東"), none.missingStations.map { it.nameZH })
        assertEquals(0, none.recommendedConsists)
        assertEquals(0, none.expectedExtraVisitors)

        // 台東 matches 臺東; two of four is not enough.
        val two = engine.status(steam, 7, keys("玉里", "台東"))
        assertEquals(listOf("玉里", "臺東"), two.openedStations.map { it.nameZH })
        assertEquals(5_000, two.coverageBasisPoints)
        assertFalse(two.isEligible)
        assertEquals(1, two.stationsStillNeeded)
        assertEquals("no sets for a special that cannot run", 0, two.recommendedConsists)
        assertTrue(two.expectedExtraVisitors > 0)

        val three = engine.status(steam, 7, keys("Yuli", "Chishang", "臺東"))
        assertTrue(three.isEligible)
        assertEquals(7_500, three.coverageBasisPoints)
        assertEquals(listOf("關山"), three.missingStations.map { it.nameZH })
        assertEquals("已滿足行駛條件", three.readinessText(zh))

        val all = engine.status(steam, 7, keys("玉里", "池上", "關山", "臺東"))
        assertEquals(10_000, all.coverageBasisPoints)
        assertTrue(all.missingStations.isEmpty())
    }

    @Test
    fun readinessTextNamesTheMissingStations() {
        val status = engine.status(spec("tw-pingxi-lantern-extras"), 2, keys("瑞芳", "十分"))
        assertEquals("尚缺 2 站：平溪、菁桐", status.readinessText(zh))
        assertEquals("Open 2 more of: Pingxi, Jingtong", status.readinessText(en))
        assertEquals("あと 2 駅を開業：平渓・菁桐", status.readinessText(ja))
    }

    @Test
    fun japaneseStationsMatchTheirOtherSpellings() {
        val nagoya = spec("jp-nagoya-museky-holiday")
        assertTrue(engine.status(nagoya, 1, keys("名鉄名古屋", "神宮前", "中部国際空港")).isEligible)
        assertTrue(engine.status(nagoya, 1, keys("名鐵名古屋", "神宮前", "中部國際空港")).isEligible)
        val yufuin = spec("jp-yufuin-no-mori-onsen")
        assertTrue(engine.status(yufuin, 5, keys("博多", "久留米", "由布院駅")).isEligible)
    }

    @Test
    fun boardPutsRunnableSpecialsFirstAndFiltersByRegion() {
        val opened = listOf("玉里", "池上", "關山", "臺東")
        val board = engine.board(6, opened, SeasonalTourismRegion.TAIWAN)
        assertEquals(
            listOf(
                "tw-midsummer-formosa-steam", // in season, can run
                "tw-shanlan-rice-waves", // in season, lacks 花蓮 and others
                "tw-blue-train-south-link", // in season, lacks the South-Link
            ),
            board.map { it.id },
        )
        assertTrue(engine.board(6, opened, SeasonalTourismRegion.JAPAN).all { it.spec.region == SeasonalTourismRegion.JAPAN })
    }

    @Test
    fun boardReadsTheWorldsMonthAndOpenStations() {
        // iOS builds a `GameWorld` with three stations and a depot; Android
        // hands the board the same stations as snapshots.
        val stations = listOf(
            SeasonalTourismStationSnapshot("瑞芳", isDepot = false, isClosed = false),
            SeasonalTourismStationSnapshot("十分", isDepot = false, isClosed = false),
            SeasonalTourismStationSnapshot("平溪", isDepot = false, isClosed = false),
            SeasonalTourismStationSnapshot("菁桐", isDepot = true, isClosed = false),
            SeasonalTourismStationSnapshot("關山", isDepot = false, isClosed = true),
        )
        val names = engine.openedStationNames(stations)
        assertEquals("a depot or a closed station is not an open station", setOf("瑞芳", "十分", "平溪"), names.toSet())
        for (month in 1..12) {
            val board = engine.boardFor(month, stations, SeasonalTourismRegion.TAIWAN)
            assertEquals(engine.board(month, names, SeasonalTourismRegion.TAIWAN).map { it.id }, board.map { it.id })
        }
        val status = engine.status(spec("tw-pingxi-lantern-extras"), 2, engine.stationKeys(names))
        assertFalse("菁桐 is a depot", status.isEligible)
        assertEquals(listOf("菁桐"), status.missingStations.map { it.nameZH })
    }

    @Test
    fun expectedExtraVisitorsInBasisPoints() {
        // 1,200 × 0.35 × 1 = 420.
        assertEquals(420, engine.expectedExtraVisitors(1_200, 13_500, 10_000))
        // 1,200 × 0.35 × 0.75 = 315.
        assertEquals(315, engine.expectedExtraVisitors(1_200, 13_500, 7_500))
        // Rounded down: 7 × 0.35 = 2.45.
        assertEquals(2, engine.expectedExtraVisitors(7, 13_500, 10_000))
        assertEquals(0, engine.expectedExtraVisitors(1_000, 10_000, 10_000))
        assertEquals("below 1× is 1×", 0, engine.expectedExtraVisitors(1_000, 5_000, 10_000))
        assertEquals(0, engine.expectedExtraVisitors(-5, 20_000, 10_000))
        assertEquals(0, engine.expectedExtraVisitors(100, 20_000, -1))
    }

    @Test
    fun extremeInputsAreClampedWithoutOverflow() {
        // Int.MAX_VALUE everywhere: base 10^6, peak 3×, coverage 1× → 2,000,000.
        assertEquals(2_000_000, engine.expectedExtraVisitors(Int.MAX_VALUE, Int.MAX_VALUE, Int.MAX_VALUE))
        assertEquals(0, engine.expectedExtraVisitors(Int.MIN_VALUE, Int.MIN_VALUE, Int.MIN_VALUE))
        assertEquals(8, engine.recommendedConsists(Int.MAX_VALUE, 1, 8))
        assertEquals(1, engine.recommendedConsists(Int.MAX_VALUE, Int.MAX_VALUE, Int.MAX_VALUE))
        assertEquals(10_000, engine.coverageBasisPoints(Int.MAX_VALUE, 4))
        assertEquals(0, engine.coverageBasisPoints(3, 0))
    }

    @Test
    fun recommendedConsistsRoundUpToWholeSetsAndStopAtTheCap() {
        assertEquals(0, engine.recommendedConsists(0, 300, 2))
        assertEquals(1, engine.recommendedConsists(1, 300, 2))
        assertEquals(1, engine.recommendedConsists(300, 300, 2))
        assertEquals(2, engine.recommendedConsists(301, 300, 2))
        assertEquals(2, engine.recommendedConsists(5_000, 300, 2))
        assertEquals(0, engine.recommendedConsists(100, 0, 2))
    }

    @Test
    fun everyContractAtFullCoverageInItsSeason() {
        for (spec in SeasonalTourismSpecialSpec.catalog) {
            val status = engine.status(spec, spec.sortedMonths[0], engine.stationKeys(spec.stations.map { it.nameZH }))
            assertTrue(spec.id, status.isEligible)
            assertEquals(spec.id, 10_000, status.coverageBasisPoints)
            val expected = spec.baseDailyVisitors * (spec.peakDemandBasisPoints - 10_000) / 10_000
            assertEquals(spec.id, expected, status.expectedExtraVisitors)
            assertTrue(spec.id, status.recommendedConsists > 0)
            assertTrue(spec.id, status.recommendedConsists <= spec.suggestedExtraRuns)
        }
        // Pingxi: 6,000 × 0.8 = 4,800 sightseers, 16 sets of 300, capped at 8.
        val pingxi = spec("tw-pingxi-lantern-extras")
        val status = engine.status(pingxi, 2, engine.stationKeys(pingxi.stations.map { it.nameZH }))
        assertEquals(4_800, status.expectedExtraVisitors)
        assertEquals(8, status.recommendedConsists)
        assertEquals("每日觀光客 +4800 人・建議加開 8 列", status.forecastText(zh))
    }

    // endregion

    // region Part 2: held to the Swift sources

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val specSwift by lazy { repository("Sources/GamePresentation/SeasonalTourismSpecialSpec.swift") }
    private val engineSwift by lazy { repository("Sources/GamePresentation/SeasonalTourismSpecialEngine.swift") }
    private val iosTestsSwift by lazy { repository("Tests/GamePresentationStandaloneTests/SeasonalTourismSpecialTests.swift") }

    private val string = """"((?:[^"\\]|\\.)*)""""
    private val trilingual = Regex("""Trilingual\(\s*$string,\s*$string,\s*$string\s*\)""")

    private fun text(match: MatchResult, first: Int = 1) =
        SeasonalTourismText(match.groupValues[first], match.groupValues[first + 1], match.groupValues[first + 2])

    private fun swiftInt(literal: String): Int = literal.replace("_", "").toInt()

    private fun swiftConstant(name: String, source: String): Int =
        swiftInt(Regex("""static let $name = (-?[\d_]+)""").find(source)!!.groupValues[1])

    @Test
    fun everyIosTestHasAnAndroidTwin() {
        val ios = Regex("""func test(\w+)\(""").findAll(iosTestsSwift).map { it.groupValues[1] }.toList()
        assertEquals(16, ios.size)
        val android = SeasonalTourismSpecialEngineTest::class.java.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        for (name in ios) {
            val twin = name.replaceFirstChar { it.lowercase() }
            assertTrue("iOS test$name has no Android twin", twin in android)
        }
    }

    @Test
    fun catalogMatchesTheSwiftSourceFieldByField() {
        val blocks = Regex("""(?s)SeasonalTourismSpecialSpec\(\s*id: "([^"]+)",(.*?)\n {8}\),""").findAll(specSwift).toList()
        assertEquals(SeasonalTourismSpecialSpec.catalog.size, blocks.size)
        val stopPattern = Regex(
            """ExplorationStop\(\s*nameZH: $string, nameEN: $string, nameJA: $string(?:,\s*extraAliases: \[([^\]]*)])?\s*\)""",
        )
        val parsed = blocks.map { block ->
            val id = block.groupValues[1]
            val body = block.groupValues[2]
            fun int(name: String) = swiftInt(Regex("""\b$name: ([\d_]+),""").find(body)!!.groupValues[1])
            val monthsLiteral = Regex("""months: (\[[^\]]*]|Set\(1\.\.\.12\))""").find(body)!!.groupValues[1]
            val months = if (monthsLiteral == "Set(1...12)") {
                (1..12).toSet()
            } else {
                monthsLiteral.trim('[', ']').split(",").map { it.trim().toInt() }.toSet()
            }
            val stations = stopPattern.findAll(body).map { stop ->
                val extras = stop.groupValues[4].takeIf { it.isNotBlank() }
                    ?.let { Regex(string).findAll(it).map { s -> s.groupValues[1] }.toList() } ?: emptyList()
                SeasonalTourismStop(stop.groupValues[1], stop.groupValues[2], stop.groupValues[3], extras)
            }.toList()
            val region = Regex("""region: \.(\w+),""").find(body)!!.groupValues[1]
            SeasonalTourismSpecialSpec(
                id = id,
                region = SeasonalTourismRegion.entries.single { it.rawValue == region },
                months = months,
                weekendsOnly = Regex("""weekendsOnly: (true|false),""").find(body)?.groupValues?.get(1) == "true",
                peakDemandBasisPoints = int("peakDemandBasisPoints"),
                suggestedExtraRuns = int("suggestedExtraRuns"),
                baseDailyVisitors = int("baseDailyVisitors"),
                seatsPerConsist = int("seatsPerConsist"),
                stations = stations,
                requiredStationCount = int("requiredStationCount"),
                trainKey = Regex("""trainKey: "([^"]+)",""").find(body)!!.groupValues[1],
                title = text(Regex("""title: GarageTrainStories\.$trilingual""").find(body)!!),
                summary = text(Regex("""summary: GarageTrainStories\.$trilingual""").find(body)!!),
            )
        }
        assertEquals(parsed.map { it.id }, SeasonalTourismSpecialSpec.catalog.map { it.id })
        for ((ios, android) in parsed.zip(SeasonalTourismSpecialSpec.catalog)) assertEquals(ios.id, ios, android)
        // Taiwan's first, as the Swift catalog adds them up.
        assertTrue("catalog: [SeasonalTourismSpecialSpec] = taiwan + japan + hongKong + rovaniemi" in specSwift)
        assertEquals(
            with(SeasonalTourismSpecialSpec) { taiwan + japan + hongKong + rovaniemi },
            SeasonalTourismSpecialSpec.catalog,
        )
    }

    @Test
    fun constantsAndEnumsMatchTheSwiftSource() {
        assertEquals(swiftConstant("basisPointScale", specSwift), SeasonalTourismSpecialSpec.BASIS_POINT_SCALE)
        assertEquals(swiftConstant("maximumPeakBasisPoints", specSwift), SeasonalTourismSpecialSpec.MAXIMUM_PEAK_BASIS_POINTS)
        assertTrue("the base is clamped to 1,000,000", "min(max(baseDailyVisitors, 0), 1_000_000)" in engineSwift)
        assertTrue("normalizedMonth", "((month - 1) % 12 + 12) % 12 + 1" in engineSwift)
        assertTrue("whole sets rounded up", "(extraVisitors - 1) / seatsPerConsist + 1" in engineSwift)

        val regionBlock = Regex("""(?s)public enum SeasonalTourismRegion\b.*?\n}""").find(specSwift)!!.value
        val regionCases = Regex("""(?m)^\s+case (\w+)$""").findAll(regionBlock).map { it.groupValues[1] }.toList()
        assertEquals(regionCases, SeasonalTourismRegion.entries.map { it.rawValue })

        val phaseCases = Regex("""case (\w+) = (\d+)""").findAll(engineSwift).map { it.groupValues[1] to it.groupValues[2].toInt() }.toList()
        assertEquals(
            phaseCases.map { it.second },
            SeasonalTourismSpecialEngine.Phase.entries.map { it.rawValue },
        )
        assertEquals(listOf("inSeason", "nextMonth", "offSeason"), phaseCases.map { it.first })
    }

    @Test
    fun everyBoardTextMatchesTheSwiftSourceInAllThreeLanguages() {
        // Region names and phase names: `case .x: GarageTrainStories.Trilingual(...)`.
        val caseTitle = Regex("""case \.(\w+): GarageTrainStories\.$trilingual""")
        val regionTitles = caseTitle.findAll(specSwift).associate { it.groupValues[1] to text(it, first = 2) }
        assertEquals(SeasonalTourismRegion.entries.size, regionTitles.size)
        for (region in SeasonalTourismRegion.entries) assertEquals(region.rawValue, regionTitles[region.rawValue], region.title)
        val phaseTitles = caseTitle.findAll(engineSwift).associate { it.groupValues[1] to text(it, first = 2) }
        assertEquals(SeasonalTourismSpecialEngine.Phase.entries.size, phaseTitles.size)
        val phaseNames = mapOf(
            SeasonalTourismSpecialEngine.Phase.IN_SEASON to "inSeason",
            SeasonalTourismSpecialEngine.Phase.NEXT_MONTH to "nextMonth",
            SeasonalTourismSpecialEngine.Phase.OFF_SEASON to "offSeason",
        )
        for ((phase, name) in phaseNames) assertEquals(name, phaseTitles[name], phase.title)

        // The status lines, in the order the Swift file writes them.
        val statusBlock = Regex("""(?s)public struct Status\b.*?\n {4}}""").find(engineSwift)!!.value
        val lines = trilingual.findAll(statusBlock).map { text(it) }.toList()
        assertEquals(5, lines.size)
        val (ready, missing, forecast, weekends, daily) = lines
        val separators = Regex("""case \.(\w+): separator = $string""").findAll(statusBlock)
            .associate { it.groupValues[1] to it.groupValues[2] }
        val swiftLanguage = mapOf(en to "english", zh to "traditionalChinese", ja to "japanese")

        val pingxi = spec("tw-pingxi-lantern-extras")
        val lacking = engine.status(pingxi, 2, keys("瑞芳", "十分"))
        val eligible = engine.status(pingxi, 2, engine.stationKeys(pingxi.stations.map { it.nameZH }))
        val blue = engine.status(spec("tw-blue-train-south-link"), 9, emptySet())
        for (language in languages) {
            assertEquals(ready.text(language), eligible.readinessText(language))
            val names = lacking.missingStations.joinToString(separators.getValue(swiftLanguage.getValue(language))) { it.name(language) }
            val expectedMissing = missing.text(language).replace("\\(count)", "2").replace("\\(names)", names)
            assertEquals(expectedMissing, lacking.readinessText(language))
            val expectedForecast = forecast.text(language).replace("\\(visitors)", "4800").replace("\\(sets)", "8")
            assertEquals(expectedForecast, eligible.forecastText(language))
            assertEquals(weekends.text(language), blue.daysText(language))
            assertEquals(daily.text(language), eligible.daysText(language))
        }
    }

    @Test
    fun stationKeysFollowTheSitesTransferNames() {
        val key = SeasonalTourismStationKey
        assertEquals("台東", key.stationKey("臺東"))
        assertEquals("台東", key.stationKey("臺東車站"))
        assertEquals("台東", key.stationKey("台鐵臺東火車站"))
        assertEquals("台中", key.stationKey("高鐵台中站"))
        assertEquals("taipeimainstation", key.stationKey(" Taipei Main Station "))
        assertEquals("名鉄名古屋", key.stationKey("名鉄名古屋"))
        assertEquals("由布院駅", key.stationKey("由布院駅"))
        // NFKC: full-width letters read as their ASCII.
        assertEquals("aso", key.stationKey("ＡＳＯ"))
        assertEquals("", key.stationKey("站"))
        assertTrue(engine.stationKeys(listOf("", "  ", "站")).isEmpty())
        // The suffixes come off once each, in turn: 火車站 then 車站 then 站.
        assertEquals("X", key.transferStationName("X站火車站"))
        assertEquals("X車站", key.transferStationName("X車站站"))
        val stop = SeasonalTourismStop("中部國際機場", "Central Japan International Airport", "中部国際空港", listOf("中部國際空港"))
        assertEquals(
            listOf("中部國際機場", "centraljapaninternationalairport", "中部国際空港", "中部國際空港"),
            stop.aliases,
        )
        assertEquals("中部國際機場", stop.key)
    }

    // endregion
}
