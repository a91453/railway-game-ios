package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2131: verifies [ExplorationBounty] 1:1 against
 * `Sources/GamePresentation/ExplorationBounty.swift`, `RailDiscovery.swift`,
 * and `OverseasMaps.swift`, and checks prioritization, stamp inference, and
 * live evaluation edge cases.
 *
 * All Swift parser helpers are `private` with `BountySwift` prefixes to avoid
 * any cross-file name collisions in the shared test package.
 */
class ExplorationBountySpecTest {
    private val bountySwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/ExplorationBounty.swift").readText()
    }
    private val railDiscoverySwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RailDiscovery.swift").readText()
    }
    private val overseasMapsSwift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/OverseasMaps.swift").readText()
    }

    private fun bountyStringLiteral(raw: String): String =
        raw.replace("\\\"", "\"").replace("\\\\", "\\")

    private fun bountyStringList(raw: String): List<String> =
        Regex("\"((?:[^\"\\\\]|\\\\.)*)\"").findAll(raw).map { bountyStringLiteral(it.groupValues[1]) }.toList()

    private fun bountyParseRegion(caseName: String): ExplorationBountyRegion =
        ExplorationBountyRegion.entries.first { it.rawValue == caseName }

    private fun bountyParseSwiftStops(rawStops: String): List<BountySwiftStop> {
        val pattern = Regex(
            """ExplorationStop\(\s*nameZH:\s*"((?:[^"\\]|\\.)*)",\s*nameEN:\s*"((?:[^"\\]|\\.)*)",\s*nameJA:\s*"((?:[^"\\]|\\.)*)"(?:,\s*stationName:\s*"((?:[^"\\]|\\.)*)")?(?:,\s*extraAliases:\s*\[([^\]]*)\])?\s*\)""",
        )
        return pattern.findAll(rawStops).map { m ->
            BountySwiftStop(
                nameZH = bountyStringLiteral(m.groupValues[1]),
                nameEN = bountyStringLiteral(m.groupValues[2]),
                nameJA = bountyStringLiteral(m.groupValues[3]),
                stationName = m.groupValues[4].takeIf { it.isNotEmpty() }?.let(::bountyStringLiteral),
                extraAliases = if (m.groupValues[5].isNotBlank()) bountyStringList(m.groupValues[5]) else emptyList(),
            )
        }.toList()
    }

    private data class BountySwiftStop(
        val nameZH: String,
        val nameEN: String,
        val nameJA: String,
        val stationName: String?,
        val extraAliases: List<String>,
    )

    private fun bountyExtractSwiftCatalogIds(): List<String> =
        Regex("ExplorationBountyMission\\(\\s*id:\\s*\"([^\"]+)\"")
            .findAll(bountySwift)
            .map { it.groupValues[1] }
            .toList()

    private fun bountyExtractMissionBlock(id: String): String {
        val marker = "id: \"$id\""
        val start = bountySwift.indexOf(marker)
        assertTrue("Mission $id not found in ExplorationBounty.swift", start >= 0)
        val nextStart = bountySwift.indexOf("ExplorationBountyMission(", start + marker.length)
        val end = if (nextStart >= 0) nextStart else bountySwift.indexOf("// MARK: - Prioritization", start)
        return bountySwift.substring(start, end)
    }

    private fun bountyField(block: String, name: String): String {
        val match = Regex("\\b$name:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"").find(block)
        assertNotNull("Field $name missing in block:\n$block", match)
        return bountyStringLiteral(match!!.groupValues[1])
    }

    private fun makeStamp(
        key: String,
        chinese: String,
        english: String? = null,
        system: String = "tra_sched",
    ) = ExplorationBountyStamp(
        key = key,
        chinese = chinese,
        english = english,
        system = system,
    )

    @Test
    fun constantsAndOverseasMapsMatchSwiftSources() {
        val eastMatch = Regex("""static let japanEastOfKyushu\s*=\s*([0-9.]+)""").find(railDiscoverySwift)
        assertNotNull("japanEastOfKyushu missing in RailDiscovery.swift", eastMatch)
        assertEquals(eastMatch!!.groupValues[1].toDouble(), ExplorationBountyRegion.JAPAN_EAST_OF_KYUSHU, 0.0)

        // Verify OverseasMap sectionStations for Kansai Sanyo Shinkansen (decision 1266).
        val sectionMatch = Regex(
            """static let sectionStations:\s*\[OverseasMap:\s*\[String:\s*\[String\]\]\]\s*=\s*\[(.*?)\n    \]""",
            setOf(RegexOption.DOT_MATCHES_ALL),
        ).find(overseasMapsSwift)
        assertNotNull("sectionStations missing in OverseasMaps.swift", sectionMatch)
        val kansaiListMatch = Regex("\"sanyoshinkansen\":\\s*\\[([^\\]]+)\\]").find(sectionMatch!!.groupValues[1])
        assertNotNull("sanyoshinkansen sectionStations missing", kansaiListMatch)
        val expectedKansaiStations = bountyStringList(kansaiListMatch!!.groupValues[1])
        assertEquals(
            expectedKansaiStations,
            ExplorationBountyOverseasMap.sectionStations[ExplorationBountyOverseasMap.KANSAI]?.get("sanyoshinkansen"),
        )

        // Verify Fukuoka and Kansai systems lists match OverseasMaps.swift.
        val systemsBlock = Regex("""public var systems:\s*\[String\]\s*\{(.*?)\n    \}""", setOf(RegexOption.DOT_MATCHES_ALL))
            .find(overseasMapsSwift)
        assertNotNull("OverseasMap.systems missing", systemsBlock)
        val fukuokaSystems = Regex("""case \.fukuoka:\s*\[system,\s*([^\]]+)\]""").find(systemsBlock!!.groupValues[1])
        val kansaiSystems = Regex("""case \.kansai:\s*\[system,\s*([^\]]+)\]""").find(systemsBlock.groupValues[1])
        assertEquals(
            listOf("fksubway") + bountyStringList(fukuokaSystems!!.groupValues[1]),
            ExplorationBountyOverseasMap.FUKUOKA.systems,
        )
        assertEquals(
            listOf("osakametro") + bountyStringList(kansaiSystems!!.groupValues[1]),
            ExplorationBountyOverseasMap.KANSAI.systems,
        )
    }

    @Test
    fun regionsMatchSwiftCatalogAndSymbols() {
        val realOrderMatch = Regex(
            """public static let realWorldRegions:\s*\[ExplorationBountyRegion\]\s*=\s*\[([^\]]+)\]""",
        ).find(bountySwift)
        assertNotNull(realOrderMatch)
        val expectedOrder = Regex("""\.([a-zA-Z]+)""").findAll(realOrderMatch!!.groupValues[1])
            .map { bountyParseRegion(it.groupValues[1]) }.toList()
        assertEquals(expectedOrder, ExplorationBountyRegion.realWorldRegions)

        val symbolBlock = Regex("""public var symbolName:\s*String\s*\{(.*?)\n    \}""", setOf(RegexOption.DOT_MATCHES_ALL))
            .find(bountySwift)!!.groupValues[1]
        for (region in ExplorationBountyRegion.entries) {
            val sym = Regex("case \\.${region.rawValue}:\\s*\"([^\"]+)\"").find(symbolBlock)
            assertNotNull("symbolName missing for ${region.rawValue}", sym)
            assertEquals(sym!!.groupValues[1], region.symbolName)
            assertTrue(region.title(AdvisorLanguage.TRADITIONAL_CHINESE).isNotBlank())
            assertTrue(region.title(AdvisorLanguage.ENGLISH).isNotBlank())
            assertTrue(region.title(AdvisorLanguage.JAPANESE).isNotBlank())
        }
        assertEquals(
            setOf("taiwan", "hongKong", "kyushu", "kansai", "rovaniemi", "universal"),
            ExplorationBountyRegion.entries.map { it.rawValue }.toSet(),
        )
    }

    @Test
    fun catalogMatchesSwiftOneToOne() {
        val swiftIds = bountyExtractSwiftCatalogIds()
        assertEquals(swiftIds, ExplorationBounty.catalog.map { it.id })
        assertEquals(swiftIds.size, ExplorationBounty.catalog.map { it.id }.toSet().size)

        for (mission in ExplorationBounty.catalog) {
            val block = bountyExtractMissionBlock(mission.id)
            val swiftRegion = Regex("""region:\s*\.([a-zA-Z]+)""").find(block)!!.groupValues[1]
            assertEquals("region for ${mission.id}", swiftRegion, mission.region.rawValue)
            assertEquals("symbol for ${mission.id}", bountyField(block, "symbolName"), mission.symbolName)
            assertEquals("titleZH for ${mission.id}", bountyField(block, "titleZH"), mission.titleZH)
            assertEquals("titleEN for ${mission.id}", bountyField(block, "titleEN"), mission.titleEN)
            assertEquals("titleJA for ${mission.id}", bountyField(block, "titleJA"), mission.titleJA)
            assertEquals("descriptionZH for ${mission.id}", bountyField(block, "descriptionZH"), mission.descriptionZH)
            assertEquals("descriptionEN for ${mission.id}", bountyField(block, "descriptionEN"), mission.descriptionEN)
            assertEquals("descriptionJA for ${mission.id}", bountyField(block, "descriptionJA"), mission.descriptionJA)

            when (val req = mission.requirement) {
                is ExplorationBountyRequirement.Stations -> {
                    val reqMatch = Regex(
                        """requirement:\s*\.stations\(\[(.*?)\],\s*target:\s*(\d+)\)""",
                        setOf(RegexOption.DOT_MATCHES_ALL),
                    ).find(block)
                    assertNotNull("stations requirement missing for ${mission.id}", reqMatch)
                    assertEquals(reqMatch!!.groupValues[2].toInt(), req.target)
                    val swiftStops = bountyParseSwiftStops(reqMatch.groupValues[1])
                    assertEquals("stop count for ${mission.id}", swiftStops.size, req.stops.size)
                    swiftStops.zip(req.stops).forEach { (expected, actual) ->
                        assertEquals(expected.nameZH, actual.nameZH)
                        assertEquals(expected.nameEN, actual.nameEN)
                        assertEquals(expected.nameJA, actual.nameJA)
                        assertEquals(expected.stationName, actual.stationName)
                        assertEquals(expected.extraAliases, actual.extraAliases)
                    }
                }

                is ExplorationBountyRequirement.BranchLineStops -> {
                    val m = Regex("""requirement:\s*\.branchLineStops\(minStops:\s*(\d+),\s*targetLines:\s*(\d+)\)""")
                        .find(block)!!
                    assertEquals(m.groupValues[1].toInt(), req.minStops)
                    assertEquals(m.groupValues[2].toInt(), req.targetLines)
                }

                is ExplorationBountyRequirement.ActivePassengerLines -> {
                    val m = Regex("""requirement:\s*\.activePassengerLines\(target:\s*(\d+)\)""").find(block)!!
                    assertEquals(m.groupValues[1].toInt(), req.target)
                }

                is ExplorationBountyRequirement.InterchangeHubs -> {
                    val m = Regex("""requirement:\s*\.interchangeHubs\(minLines:\s*(\d+),\s*target:\s*(\d+)\)""")
                        .find(block)!!
                    assertEquals(m.groupValues[1].toInt(), req.minLines)
                    assertEquals(m.groupValues[2].toInt(), req.target)
                }

                is ExplorationBountyRequirement.ServedStations -> {
                    val m = Regex("""requirement:\s*\.servedStations\(target:\s*(\d+)\)""").find(block)!!
                    assertEquals(m.groupValues[1].toInt(), req.target)
                }

                is ExplorationBountyRequirement.CollectedStamps -> {
                    val m = Regex("""requirement:\s*\.collectedStamps\(target:\s*(\d+)\)""").find(block)!!
                    assertEquals(m.groupValues[1].toInt(), req.target)
                }
            }
        }
    }

    @Test
    fun catalogIntegrityAndNoBannedTerms() {
        val bannedTerms = listOf(
            "舊版", "old website", "earlier version", "legacy site",
            "賞金", "bounty", "gps", "參考專案", "伺服器", "錄製",
        )
        for (region in ExplorationBountyRegion.entries) {
            assertTrue("Missing missions for $region", ExplorationBounty.catalog.any { it.region == region })
        }
        for (mission in ExplorationBounty.catalog) {
            assertTrue(mission.targetCount > 0)
            assertTrue(mission.symbolName.isNotEmpty())
            val req = mission.requirement
            if (req is ExplorationBountyRequirement.Stations) {
                assertTrue(req.stops.size >= req.target)
                assertEquals(req.stops.size, req.stops.map { it.key }.toSet().size)
                for (stop in req.stops) {
                    assertTrue(stop.key.isNotEmpty())
                    assertTrue(stop.aliases.isNotEmpty())
                    AdvisorLanguage.entries.forEach { assertTrue(stop.name(it).isNotBlank()) }
                }
            }
            val emptyProgress = ExplorationBounty.evaluate(mission, world = null, stamps = emptyList())
            assertEquals(0, emptyProgress.completedCount)
            assertFalse(emptyProgress.isCompleted)
            for (lang in AdvisorLanguage.entries) {
                val combined = "${mission.title(lang)} ${mission.description(lang)} ${emptyProgress.nextHint(lang)}".lowercase()
                assertTrue(mission.title(lang).isNotBlank())
                assertTrue(mission.description(lang).isNotBlank())
                assertTrue(emptyProgress.nextHint(lang).isNotBlank())
                for (banned in bannedTerms) {
                    assertFalse("Banned term '$banned' in ${mission.id} ($lang)", banned in combined)
                }
            }
        }
        assertEquals("巡線探索任務 2/16", ExplorationBounty.summary(2, 16, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Exploration Missions 2/16", ExplorationBounty.summary(2, 16, AdvisorLanguage.ENGLISH))
        assertEquals("巡線探索ミッション 2/16", ExplorationBounty.summary(2, 16, AdvisorLanguage.JAPANESE))
        assertEquals("收合其他區域任務", ExplorationBounty.otherRegionsToggle(true, 4, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("查看其他區域任務（4 項）", ExplorationBounty.otherRegionsToggle(false, 4, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("Show other regions (4)", ExplorationBounty.otherRegionsToggle(false, 4, AdvisorLanguage.ENGLISH))
        assertEquals("他地域のミッションを閉じる", ExplorationBounty.otherRegionsToggle(true, 4, AdvisorLanguage.JAPANESE))
        assertEquals("Done", ExplorationBounty.completedLabel(AdvisorLanguage.ENGLISH))
        assertEquals("已完成", ExplorationBounty.completedLabel(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("達成", ExplorationBounty.completedLabel(AdvisorLanguage.JAPANESE))
    }

    @Test
    fun regionPrioritizationAcrossAllMapsBlankMapAndNoWorld() {
        val cases = listOf(
            Triple("Taiwan", ExplorationBountyWorldSnapshot("TW", 121.5170), ExplorationBountyRegion.TAIWAN to ExplorationBountyRegion.UNIVERSAL),
            Triple("Hong Kong", ExplorationBountyWorldSnapshot("HK", 114.1580), ExplorationBountyRegion.HONG_KONG to ExplorationBountyRegion.UNIVERSAL),
            Triple("Kyushu", ExplorationBountyWorldSnapshot("JP", 130.4207), ExplorationBountyRegion.KYUSHU to ExplorationBountyRegion.UNIVERSAL),
            Triple("Kansai boundary", ExplorationBountyWorldSnapshot("JP", 133.75), ExplorationBountyRegion.KANSAI to ExplorationBountyRegion.UNIVERSAL),
            Triple("Kyushu just west", ExplorationBountyWorldSnapshot("JP", 133.749), ExplorationBountyRegion.KYUSHU to ExplorationBountyRegion.UNIVERSAL),
            Triple("Rovaniemi", ExplorationBountyWorldSnapshot("FI", 25.7061), ExplorationBountyRegion.ROVANIEMI to ExplorationBountyRegion.UNIVERSAL),
            Triple("Blank Map", ExplorationBountyWorldSnapshot(null, 0.0), ExplorationBountyRegion.UNIVERSAL to ExplorationBountyRegion.TAIWAN),
        )
        for ((name, world, expected) in cases) {
            val order = ExplorationBounty.prioritizedRegions(world)
            assertEquals("$name first", expected.first, order[0])
            assertEquals("$name second", expected.second, order[1])
            assertEquals(ExplorationBountyRegion.entries.toSet(), order.toSet())
            val evaluated = ExplorationBounty.evaluate(world)
            assertEquals(ExplorationBounty.catalog.size, evaluated.size)
            val split = ExplorationBounty.partition(evaluated, world)
            if (world.countryCode == null) {
                assertTrue(split.featured.all { it.mission.region == ExplorationBountyRegion.UNIVERSAL })
            } else {
                assertTrue(split.featured.any { it.mission.region == expected.first })
                assertTrue(split.featured.any { it.mission.region == ExplorationBountyRegion.UNIVERSAL })
            }
            assertEquals(evaluated.size, split.featured.size + split.otherRegions.size)
        }

        // No active world and no stamps -> real-world regions then universal; partition features Taiwan + Universal.
        val noWorldOrder = ExplorationBounty.prioritizedRegions(null, emptyList())
        assertEquals(ExplorationBountyRegion.realWorldRegions + ExplorationBountyRegion.UNIVERSAL, noWorldOrder)
        val noWorldSplit = ExplorationBounty.partition(ExplorationBounty.evaluate(null, emptyList()), null, emptyList())
        assertEquals(
            setOf(ExplorationBountyRegion.TAIWAN, ExplorationBountyRegion.UNIVERSAL),
            noWorldSplit.featured.map { it.mission.region }.toSet(),
        )
    }

    @Test
    fun stampInferenceDisambiguatesSanyoShinkansenSkipsTokyoAndBreaksTiesCanonically() {
        // Sanyo Shinkansen: Shin-Osaka -> Kansai, Hakata -> Kyushu (decision 1266).
        assertEquals(
            ExplorationBountyOverseasMap.KANSAI,
            ExplorationBountyOverseasMap.mapOfSystem("sanyoshinkansen", "新大阪"),
        )
        assertEquals(
            ExplorationBountyOverseasMap.KANSAI,
            ExplorationBountyOverseasMap.mapOfSystem("sanyoshinkansen", "新神戸"),
        )
        assertEquals(
            ExplorationBountyOverseasMap.FUKUOKA,
            ExplorationBountyOverseasMap.mapOfSystem("sanyoshinkansen", "博多"),
        )

        val kyushuStamps = listOf(
            makeStamp("博多", "博多", "Hakata", "fksubway"),
            makeStamp("武雄溫泉", "武雄溫泉", "Takeo-Onsen", "kyushushinkansen"),
            makeStamp("台北", "臺北", "Taipei", "tra_sched"),
        )
        assertEquals(ExplorationBountyRegion.KYUSHU, ExplorationBountyRegion.inferFromStamps(kyushuStamps))

        // Decision 1855: Tokyo stamps are ignored.
        val tokyoOnly = listOf(makeStamp("東京", "東京", "Tokyo", "jreast"))
        assertNull(ExplorationBountyRegion.inferFromStamps(tokyoOnly))

        // Canonical tie-breaker: Taiwan beats Hong Kong when counts match (1 vs 1).
        val tied = listOf(
            makeStamp("香港", "香港", "Hong Kong", "hkmtr"),
            makeStamp("台北", "臺北", "Taipei", "tra_sched"),
        )
        assertEquals(ExplorationBountyRegion.TAIWAN, ExplorationBountyRegion.inferFromStamps(tied))
        assertNull(ExplorationBountyRegion.inferFromStamps(emptyList()))
    }

    @Test
    fun stationMatchingDeduplicationClosedAndFreightRulesAndShownName() {
        assertEquals("Taipei (Main)", ExplorationBounty.shownStationName("Taipei_Main"))
        assertEquals("Shifen (Waterfall Stop)", ExplorationBounty.shownStationName("Shifen_Waterfall_Stop"))
        assertEquals("Ruifang", ExplorationBounty.shownStationName("Ruifang"))

        // Decision 2065: Penny's Bay Theme Park matches "迪士尼" and "Disneyland Resort" aliases, not its display name alone.
        val hkMission = ExplorationBounty.catalog.first { it.id == "hk-harbour-airport-branch" }
        val disneyStop = (hkMission.requirement as ExplorationBountyRequirement.Stations).stops.last()
        assertEquals("迪士尼", disneyStop.key)
        assertTrue(disneyStop.matches(setOf("disneylandresort")))
        assertTrue(disneyStop.matches(setOf("ディズニーリゾート")))
        assertFalse(disneyStop.matches(setOf("竹篙灣主題樂園")))

        val twWorld = ExplorationBountyWorldSnapshot(
            countryCode = "TW",
            longitudeDegrees = 121.82,
            stations = listOf(
                ExplorationBountyStation(1, "瑞芳"),
                ExplorationBountyStation(2, "猴硐"),
                ExplorationBountyStation(3, "十分"),
                ExplorationBountyStation(4, "平溪", isClosed = true),
            ),
            lines = listOf(
                ExplorationBountyLine(1, stops = listOf(1, 2, 3, 4), hasAssignedTrains = true),
            ),
        )
        val pingxi = ExplorationBounty.catalog.first { it.id == "tw-pingxi-branch" }
        val worldOnly = ExplorationBounty.evaluate(pingxi, twWorld, emptyList())
        assertEquals(3, worldOnly.completedCount)
        assertEquals(4, worldOnly.targetCount)
        assertEquals(0.75, worldOnly.fraction, 1e-9)
        assertFalse(worldOnly.isCompleted)
        assertEquals("3/4", worldOnly.counterText)
        assertTrue(worldOnly.nextHint(AdvisorLanguage.TRADITIONAL_CHINESE).contains("平溪"))
        assertTrue(worldOnly.nextHint(AdvisorLanguage.ENGLISH).contains("Pingxi"))

        // Houtong duplicated via stamp must not double-count; Jingtong completes 4/4.
        val stamps = listOf(
            makeStamp("猴硐", "猴硐", "Houtong", "tra_sched"),
            makeStamp("菁桐", "菁桐", "Jingtong", "tra_sched"),
        )
        val combined = ExplorationBounty.evaluate(pingxi, twWorld, stamps)
        assertEquals(4, combined.completedCount)
        assertEquals(4, combined.clampedCount)
        assertEquals(1.0, combined.fraction, 1e-9)
        assertTrue(combined.isCompleted)
        assertTrue(combined.nextHint(AdvisorLanguage.TRADITIONAL_CHINESE).contains("已完成"))
        assertTrue(combined.nextHint(AdvisorLanguage.ENGLISH).contains("complete"))
        assertTrue(combined.nextHint(AdvisorLanguage.JAPANESE).contains("達成"))

        // Freight lines and depots do not count toward passenger exploration missions.
        val freightWorld = ExplorationBountyWorldSnapshot(
            countryCode = "TW",
            longitudeDegrees = 121.5,
            stations = listOf(
                ExplorationBountyStation(1, "甲站"),
                ExplorationBountyStation(2, "乙站"),
                ExplorationBountyStation(3, "丙站"),
                ExplorationBountyStation(4, "瑞芳", isDepot = true, boardedYesterday = 50),
            ),
            lines = listOf(
                ExplorationBountyLine(1, stops = listOf(1, 2, 3), isFreight = true, hasAssignedTrains = true),
            ),
        )
        assertEquals(0, ExplorationBounty.evaluate(ExplorationBounty.catalog.first { it.id == "uni-branch-dispatch" }, freightWorld).completedCount)
        assertEquals(0, ExplorationBounty.evaluate(ExplorationBounty.catalog.first { it.id == "uni-network-stations" }, freightWorld).completedCount)
        assertEquals(0, ExplorationBounty.evaluate(ExplorationBounty.catalog.first { it.id == "uni-multi-line-network" }, freightWorld).completedCount)
        assertEquals(0, ExplorationBounty.evaluate(pingxi, freightWorld).completedCount)

        // Active station with yesterday ridership counts even without being on a line.
        val flowWorld = ExplorationBountyWorldSnapshot(
            countryCode = "FI",
            longitudeDegrees = 25.7,
            stations = listOf(
                ExplorationBountyStation(1, "Rovaniemi"),
                ExplorationBountyStation(2, "Muurola"),
                ExplorationBountyStation(3, "Kemijarvi", boardedYesterday = 10),
            ),
            lines = listOf(ExplorationBountyLine(1, stops = listOf(1, 2))),
        )
        val arctic = ExplorationBounty.catalog.first { it.id == "fi-arctic-snowline" }
        val arcticProgress = ExplorationBounty.evaluate(arctic, flowWorld)
        assertEquals(3, arcticProgress.completedCount)
        assertTrue(arcticProgress.isCompleted)
    }

    @Test
    fun universalMilestonesEvaluateLiveWorldAndStamps() {
        val stations = (1L..8L).map { ExplorationBountyStation(it, "車站 $it") }
        val world = ExplorationBountyWorldSnapshot(
            countryCode = null,
            stations = stations,
            lines = listOf(
                ExplorationBountyLine(1, stops = listOf(1, 2, 3, 4), hasAssignedTrains = true),
                ExplorationBountyLine(2, stops = listOf(1, 5, 6), hasRuns = true),
                ExplorationBountyLine(3, stops = listOf(6, 7, 8), hasAssignedTrains = true),
            ),
        )
        val stamps = (1..8).map { makeStamp("s$it", "名站$it", "Station $it") }
        val results = ExplorationBounty.evaluate(world, stamps).associateBy { it.id }

        assertEquals(true, results["uni-branch-dispatch"]?.isCompleted)
        assertEquals(3, results["uni-branch-dispatch"]?.completedCount)
        assertEquals(true, results["uni-interchange-hub"]?.isCompleted)
        assertEquals(2, results["uni-interchange-hub"]?.completedCount)
        assertEquals(true, results["uni-multi-line-network"]?.isCompleted)
        assertEquals(3, results["uni-multi-line-network"]?.completedCount)
        assertEquals(true, results["uni-network-stations"]?.isCompleted)
        assertEquals(8, results["uni-network-stations"]?.completedCount)
        assertEquals(true, results["uni-passport-voyager"]?.isCompleted)
        assertEquals(8, results["uni-passport-voyager"]?.completedCount)
    }
}
