package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Decision 2507: what the passport's stamp and mission pages say, and where the player finds them. */
class StationPassportPresenterTest {
    private val taiwan = StationPassportRegion.TAIWAN
    private val chinese = AdvisorLanguage.TRADITIONAL_CHINESE

    private fun stamp(key: String, stops: Long = 0, people: Long = 0, at: Long = 0, region: StationPassportRegion = taiwan) =
        StationStampRecord(region, key, key, null, null, "tra_sched", StationPassportKind.ORDINARY, at, stops, people)
    private fun page(vararg stamps: StationStampRecord, language: AdvisorLanguage = chinese, stations: List<StationStampRecord> = emptyList(), home: StationPassportRegion? = null) =
        StationPassportPresenter(StationStampRecords(stamps.toList()), stations, home, language)
    private fun many(region: StationPassportRegion, count: Int) = Array(count) { stamp("s$it", region = region) }

    @Test fun theTotalsAreWhatTheRailwaysFilesList() {
        for ((map, region) in listOf(
            RealRailwayMap.TAIWAN to taiwan, RealRailwayMap.HONG_KONG to StationPassportRegion.HONG_KONG,
            RealRailwayMap.KYUSHU to StationPassportRegion.KYUSHU_YAMAGUCHI, RealRailwayMap.KANSAI to StationPassportRegion.KANSAI,
            RealRailwayMap.ROVANIEMI to StationPassportRegion.ROVANIEMI,
        )) {
            val stamps = RealStationIndex(PassportTestStations.of(map)).stamps
            assertEquals(map.name, mapOf(region to StationPassportPresenter.total(region)), stamps.groupingBy { it.region }.eachCount())
        }
    }

    @Test fun aStationsKindIsWhatItsRailwaysAre() {
        val kinds = PassportTestStations.taiwan.stamps.associate { it.key to it.kind }
        assertEquals(StationPassportKind.SIGNATURE_TERMINUS, kinds["左營"])
        assertEquals(StationPassportKind.INTERCHANGE_HUB, kinds["松山"])
        assertEquals(StationPassportKind.ORDINARY, kinds["池上"])
        assertEquals(1, RealStationIndex(PassportTestStations.of(RealRailwayMap.ROVANIEMI)).stamps.count { it.kind == StationPassportKind.ORDINARY })
    }

    @Test fun anEmptyPassportShowsAllThereIs() {
        for (language in AdvisorLanguage.entries) {
            val page = page(language = language)
            assertEquals(listOf(0 to 499, 0 to 97, 0 to 232, 0 to 272, 0 to 4), page.regions.map { it.collected to it.total })
            assertTrue(page.regions.all { it.badge == null && it.share == 0f && !it.isComplete })
            assertEquals(StationPassportPresenter.title(StationPassportRank.NEWCOMER, language), page.rank.title)
            assertTrue(page.stamps.isEmpty() && page.suggestions.isEmpty())
            assertTrue("0 / 1,104" in page.rank.stamps)
            val missions = StationMissionPresenter(null, StationStampRecords(), language)
            assertEquals(listOf(0, 16), listOf(missions.completed, missions.total))
            assertEquals(16, (missions.featured + missions.others).map { it.id }.toSet().size)
        }
    }

    @Test fun aStampClimbsFromInkToGold() {
        fun level(stops: Long, people: Long = 0) = page(stamp("a", stops, people)).stamps.single()
        assertEquals(
            listOf("墨印", "墨印", "銅章", "銅章", "銅章", "銀章", "銀章", "金章"),
            listOf(level(0), level(9, 999), level(10), level(0, 1_000), level(49), level(50), level(199), level(200)).map { it.levelTitle },
        )
        assertEquals("再停靠 6 次或載客 700 人升上銅章", level(4, 300).next)
        assertEquals("停靠 4 次 · 旅客 1,300 人", level(4, 1_300).counts)
        assertEquals(1f, level(200).share)
        assertEquals("1 more stop or 1 more passenger for Bronze", page(stamp("a", 9, 999), language = AdvisorLanguage.ENGLISH).stamps.single().next)
        assertNull(level(0).counts)
        assertTrue(level(0).detail, Regex("No\\. \\d{4} · 1970\\.01\\.01").matches(level(0).detail))
    }

    @Test fun badgesComeAtAQuarterAHalfFourFifthsAndAll() {
        val hongKong = StationPassportRegion.HONG_KONG
        fun region(count: Int) = page(*many(hongKong, count)).regions[1]
        assertEquals(
            listOf(null, "25% 徽章", "25% 徽章", "50% 徽章", "50% 徽章", "80% 徽章", "80% 徽章", "100% 徽章"),
            listOf(24, 25, 48, 49, 77, 78, 96, 97).map { region(it).badge },
        )
        assertEquals("再 1 站拿到 25% 徽章", region(24).next)
        assertTrue(region(97).isComplete)
        assertEquals("98 of them, should the files ever lose one", 98, region(98).total)
    }

    @Test fun theSixRanksGoByTheBadges() {
        val regions = StationPassportRegion.entries
        fun title(vararg counts: Int) = page(*regions.zip(counts.toList()).flatMap { (region, count) -> many(region, count).toList() }.toTypedArray()).rank
        assertEquals("初次啟程", title().title)
        assertEquals("沿線旅人", title(0, 0, 0, 0, 1).title)
        assertEquals("鐵道常客", title(0, 0, 0, 0, 4).title)
        assertEquals("路網探索家", title(0, 97, 0, 0, 4).title)
        assertEquals("集章達人", title(250, 97, 232, 0, 4).title)
        val last = title(499, 97, 232, 272, 4)
        assertEquals(listOf("全線傳奇", "已是最高頭銜", 1f), listOf(last.title, last.next, last.share))
        assertEquals("再 3 點升上「鐵道常客」", title(0, 0, 0, 0, 1).next)
    }

    @Test fun theStationsNearestTheirNextLevelAreRealOnes() {
        val stations = PassportTestStations.taiwan.stamps
        val own = stations.first { it.key == "花蓮" }
        val page = page(own.copy(stops = 40), stations = stations, home = taiwan)
        assertEquals(StationPassportJournalSpec.DEFAULT_RECOMMENDATIONS, page.suggestions.size)
        assertEquals("花蓮" to "再停靠 10 次升上銀章", page.suggestions.first().let { it.name to it.next })
        assertTrue(page.suggestions.drop(1).all { it.name.isNotEmpty() && it.state == "未收集" })
        // Not read yet, or another region's: only those with a stamp are known by name.
        assertEquals(1, page(own, home = taiwan).suggestions.size)
        assertEquals(0, page(own, stations = stations, home = StationPassportRegion.KANSAI).suggestions.size)
        assertNull(StationPassportPresenter.home(null))
    }

    @Test fun theNewestStampIsFirstAndTheNewsNamesIt() {
        val stamps = arrayOf(stamp("a", at = 1), stamp("b", at = 90_000), stamp("c", at = 90_000))
        assertEquals("b", page(*stamps).stamps.last { it.name != "a" }.name)
        assertEquals("a", page(*stamps).stamps.last().name)
        assertNull(StationPassportPresenter.news(emptyList(), chinese))
        assertEquals("收集到紀念章：a", StationPassportPresenter.news(stamps.take(1), chinese))
        assertEquals("收集到紀念章：a等 3 站", StationPassportPresenter.news(stamps.toList(), chinese))
        assertEquals("駅スタンプを獲得：aほか2駅", StationPassportPresenter.news(stamps.toList(), AdvisorLanguage.JAPANESE))
    }

    @Test fun everyWordIsInItsOwnLanguage() {
        val stations = PassportTestStations.taiwan.stamps
        val some = stations.take(30).mapIndexed { i, stamp -> stamp.copy(stops = i * 9L, passengers = i.toLong()) }.toTypedArray()
        fun words(language: AdvisorLanguage): List<String> {
            val page = page(*some, language = language, stations = stations, home = taiwan)
            return with(page) { listOf(rank.title, rank.points, rank.next, rank.stamps) + regions.map { it.next } + stamps.flatMap { listOfNotNull(it.levelTitle, it.counts, it.next) } }
        }
        val (english, traditional, japanese) = AdvisorLanguage.entries.associateWith(::words)
            .let { Triple(it.getValue(AdvisorLanguage.ENGLISH), it.getValue(chinese), it.getValue(AdvisorLanguage.JAPANESE)) }
        assertTrue(english.all { text -> text.all { it.code < 0x2E80 } })
        for (i in english.indices) {
            assertNotEquals(english[i], traditional[i])
            assertNotEquals(english[i], japanese[i])
            assertNotEquals(traditional[i], japanese[i])
        }
    }

    @Test fun aMissionTicksItsStationsOff() {
        val reached = StationStampRecords(missions = mapOf("tw-pingxi-branch" to StationMissionRecord(setOf("瑞芳", "十分"))))
        val page = StationMissionPresenter(null, reached, chinese)
        val mission = page.featured.first { it.id == "tw-pingxi-branch" }
        assertEquals("2/4", mission.figure)
        assertEquals(listOf(true, false, true, false, false), mission.stops.map { it.isReached })
        assertTrue(mission.hint.startsWith("下一站建議：猴硐、平溪"))
        assertTrue(page.featured.first { it.id == "uni-interchange-hub" }.stops.isEmpty())
        // On Kansai's map its own come first, and Taiwan's are a tap away.
        val kansai = StationMissionPresenter(ExplorationBountyWorldSnapshot("JP", 135.5), reached, chinese)
        assertEquals(listOf(7, 9), listOf(kansai.featured.size, kansai.others.size))
        assertTrue(kansai.others.any { it.id == "tw-pingxi-branch" && it.figure == "2/4" })
    }

    @Test fun theFoodsThreeStepsAreTickedOff() {
        val entry = DistrictStationPassportJournalSpec.stations.first { it.region == PassportRegionCode.TAIWAN && it.hasIndoorWalk }
        val payload = PassportJournalSavePayload(listOf(PassportJournalRecord(entry.id, 1, 2, null)))
        val cards = DistrictJournalPresenter(payload, PassportRegionCode.TAIWAN, chinese).lines.flatMap { it.cards }
        assertEquals(listOf("開通" to true, "美食解鎖" to true, "彩色章" to false), cards.single { it.id == entry.id }.steps)
        assertTrue(cards.all { it.steps.size == it.totalSteps && it.steps.count { (_, done) -> done } == it.doneSteps })
    }

    // The screen

    private fun source(path: String) = StringsAndWiringTestSources.source(path)

    @Test fun thePagesStringsAreInEveryLanguage() {
        val main = StringsAndWiringTestSources.mainDir()
        val name = Regex("<string name=\"([^\"]+)\">([^<]*)</string>")
        val texts = listOf("values", "values-zh-rTW", "values-ja").map { folder ->
            name.findAll(File(main, "res/$folder/strings_passport_stamps.xml").readText()).associate { it.groupValues[1] to it.groupValues[2] }
        }
        assertEquals(1, texts.map { it.keys }.toSet().size)
        for (key in texts.first().keys) {
            assertEquals(key, 3, texts.map { it.getValue(key) }.toSet().size)
            assertTrue(key, listOf("ui/panels/RailwayPassportPanel.kt", "ui/panels/PassportPanel.kt").any { "R.string.$key" in source(it) })
        }
        for ((text, view) in listOf(texts[1] to "貼軌", texts[2] to "レール目線", texts[0] to "Rail-Level")) assertTrue(view in text.getValue("passport_stamps_footer"))
        val ios = listOf("Sources/GamePresentation/StationStamps.swift", "Sources/GamePresentation/Translations/Japanese_L_O.swift")
            .joinToString("") { StringsAndWiringTestSources.repositoryFile(it).readText() }
        assertTrue("iOS's own words", texts.all { it.getValue("passport_stamps_empty") in ios })
    }

    @Test fun theGameAndThePanelAreWired() {
        assertTrue("stationStampFile = File(applicationContext.filesDir, StationStampRecordsStore.FILE_NAME)," in source("MainActivity.kt"))
        val session = source("GameSession.kt")
        assertTrue("stationStampFile?.takeIf { continueSavedGame }?.let(::StationStampRecordsStore)" in session)
        assertTrue("StationCallLog.stops(save, ended, freight)" in session)
        assertTrue("its day is the thread's before the thread begins", session.indexOf("private var passportDay = -1L") in 1 until session.indexOf("private var loop = gameCoreThread {"))
        // Another world opened on the same game day is read anew.
        val swap = session.substringAfter("private fun swapActiveWorld(").substringBefore("\n    }\n")
        assertTrue("passportDay = -1L" in swap)
        assertFalse("var passportDay = -1L\n            var capacity" in session)
        val panel = source("ui/panels/PassportPanel.kt")
        for (text in listOf("StationStampsPage(state, props.regionId, language)", "ExplorationMissionsPage(state, language)", "props.onOpen(PassportTab.STAMPS)", "PassportSteps(card.steps)")) {
            assertTrue(text, text in panel)
        }
        val page = source("ui/panels/RailwayPassportPanel.kt")
        assertFalse("every colour is the theme's", "Color(0x" in page)
        assertFalse("every word is a string or the presenter's", Regex("text = \"[A-Za-z]").containsMatchIn(page))
        assertTrue("GameSfxCue.TICKET_ISSUED" in source("GameScreen.kt"))
        for (name in listOf("StationStampRecordsStore.kt", "StationCallLog.kt", "StationMissions.kt", "StationPassportPresenter.kt")) {
            assertFalse(name, "import android" in source(name))
        }
    }
}
