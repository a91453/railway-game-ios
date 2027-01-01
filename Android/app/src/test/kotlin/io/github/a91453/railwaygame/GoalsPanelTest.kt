package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.FireworksRest
import io.github.a91453.railwaygame.ui.panels.OpeningMissionText
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2223: the goals panel: a managed game's next steps, the festival's card, and the ways there. */
class GoalsPanelTest {
    // region The next steps

    private fun economy(managed: Boolean = true, revenue: Long = 0, cost: Long = 0) =
        WorldEconomySummary(0, false, managed, 0, 0, 0, revenue, cost, 0, 0, 0, 0, 0, 0, 0, 0)

    private fun line(id: Long, trains: Int = 1, freight: Boolean = false) = LineSummary(
        index = id.toInt(), id = id, name = "Line $id", code = "", colorRgb = 0, isRing = false, isFreight = freight, isHighSpeed = false,
        hasRuns = true, isOpenNow = true, stopCount = 2, assignedTrains = trains, activeTrains = trains, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = 10, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0, todayCostCents = 0,
        yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0, recordedPunctualityPermille = 0, runCount = 0,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun stops(vararg lines: Pair<Long, List<Int>>) = lines.associate { (id, at) -> id to MiniMapLineStops(id, "Line $id", at) }
    private fun met(steps: List<NextStepProgress>?) = steps!!.filter { it.isMet }.map { it.step }

    @Test
    fun aNewCompanyHasEveryStepBeforeIt_andAFreeGameHasNone() {
        val steps = NextStepsEngine.steps(economy(), emptyList(), emptyMap())!!
        assertEquals(NextStep.entries.toList(), steps.map { it.step })
        assertEquals(emptyList<NextStep>(), met(steps))
        assertEquals(listOf(1L, 1L, 2L, 2L, 1L), steps.map { it.target })
        assertNull(NextStepsEngine.steps(economy(managed = false), listOf(line(1)), emptyMap()))
        assertNull(NextStepsEngine.steps(null, listOf(line(1)), emptyMap()))
    }

    @Test
    fun eachStepIsReadFromTheNetworkAsItIs() {
        fun of(economy: WorldEconomySummary, lines: List<LineSummary>, stops: Map<Long, MiniMapLineStops> = emptyMap()) = met(NextStepsEngine.steps(economy, lines, stops))
        assertEquals(listOf(NextStep.FIRST_LINE), of(economy(), listOf(line(1))))
        assertEquals("freight lines are not counted", emptyList<NextStep>(), of(economy(), listOf(line(1, trains = 3, freight = true))))
        assertEquals(listOf(NextStep.FIRST_LINE, NextStep.PROFITABLE_DAY), of(economy(revenue = 101, cost = 100), listOf(line(1))))
        assertEquals("as much out as in is no profit", listOf(NextStep.FIRST_LINE), of(economy(revenue = 100, cost = 100), listOf(line(1))))
        assertEquals("one train on each of two", listOf(NextStep.FIRST_LINE, NextStep.SECOND_LINE), of(economy(), listOf(line(1), line(2))))
        assertEquals(listOf(NextStep.FIRST_LINE, NextStep.SECOND_TRAIN), of(economy(), listOf(line(1, trains = 2))))
        val two = listOf(line(1), line(2))
        assertTrue(NextStep.TRANSFER_STATION in of(economy(), two, stops(1L to listOf(4, 5), 2L to listOf(5, 6))))
        assertFalse(NextStep.TRANSFER_STATION in of(economy(), two, stops(1L to listOf(4, 5), 2L to listOf(6, 7))))
        assertFalse("a line that calls twice is one", NextStep.TRANSFER_STATION in of(economy(), listOf(line(1)), stops(1L to listOf(4, 5, 4))))
        assertFalse("a line no longer there", NextStep.TRANSFER_STATION in of(economy(), listOf(line(1)), stops(1L to listOf(4), 9L to listOf(4))))
        val half = NextStepsEngine.steps(economy(), listOf(line(1)), emptyMap())!!.first { it.step == NextStep.SECOND_LINE }
        assertEquals(0.5f, half.fraction, 0f)
        assertEquals(2L, NextStepProgress(NextStep.SECOND_LINE, 9).shown)
    }

    // endregion
    // region The festival's card

    @Test
    fun theFireworksButton_isThereOnlyWhenTheMapWouldDrawThem() {
        assertNull(FireworksRest.of(festiveDecorations = true, animationsOn = true, lowPower3D = false, clayOverview = false))
        assertEquals(FireworksRest.DECORATIONS_OFF, FireworksRest.of(festiveDecorations = false, animationsOn = true, lowPower3D = false, clayOverview = false))
        assertEquals(FireworksRest.ANIMATIONS_OFF, FireworksRest.of(festiveDecorations = true, animationsOn = false, lowPower3D = false, clayOverview = false))
        assertEquals(FireworksRest.LOW_POWER, FireworksRest.of(festiveDecorations = true, animationsOn = true, lowPower3D = true, clayOverview = false))
        assertEquals(FireworksRest.CLAY_OVERVIEW, FireworksRest.of(festiveDecorations = true, animationsOn = true, lowPower3D = false, clayOverview = true))
    }

    @Test
    fun theCardShowsOnlyDuringTheFestival_withEveryMissionAndItsBadge() {
        val panel = StringsAndWiringTestSources.source("ui/panels/GoalsPanel.kt")
        assertTrue("if (props.festival.isOn) {\n            OpeningEventCard(" in panel)
        assertEquals("and nowhere else", 2, Regex("""OpeningEventCard\(""").findAll(panel).count())
        assertTrue("for (mission in OpeningMission.entries)" in panel)
        assertEquals(OpeningMission.entries.size, OpeningMission.entries.map { OpeningMissionText.of(it) }.toSet().size)
        assertFalse("a second scroller inside the HUD's stops the app", "verticalScroll" in panel)
    }

    // endregion
    // region The ways there

    private val screen = StringsAndWiringTestSources.source("GameScreen.kt")
    private fun section(source: String, from: String, to: String): String =
        source.substringAfter(from, "").substringBefore(to).also { assertTrue("$from is not there", it.isNotEmpty()) }

    @Test
    fun theGoalsOpenFromFinance_byG_fromTheNotice_andFromOutside() {
        assertTrue("HudPanel.GOALS -> ops.goals?.let { GoalsPanelLeaf(it, onClose) }" in section(screen, "private fun PanelBody(", "private class SettingsStorageState"))
        assertTrue("onOpenGoals = ops.goals?.onOpen," in screen)
        assertTrue("R.string.goals_open_action" in section(StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt"), "fun FinancePanelLeaf(", "private fun FinanceKeyValueRow"))
        assertTrue("Key.G -> if (isInitialPress) { togglePanel(HudPanel.GOALS); true } else false" in screen)
        assertTrue("\"goals\" -> HudPanel.GOALS" in StringsAndWiringTestSources.source("MainActivity.kt"))
        val notice = section(screen, "OpeningNoticeCard(\n", "// Decision 1748: one coach card")
        assertTrue("openingFestival.dismissNotice()\n                                activePanel = HudPanel.GOALS" in notice)
        assertTrue("one card at a time", "visible = isMapBare && openingNotice == null," in screen)
    }

    @Test
    fun theButtonShowsTheMapInThreeDimensions_andAsksForTheFireworks() {
        val launch = section(screen, "onLaunchFireworks = {", "onOpen = {")
        for (step in listOf("activePanel = HudPanel.NONE", "mode = ViewMode.MAP_3D", "openingFestival.show.ask()")) assertTrue(step, step in launch)
    }

    @Test
    fun theMissionsAreLookedAt_eachHour_onOpening_onFollowing_andOnAPhoto() {
        val effects = section(screen, "OpeningFestivalEffects(\n", "val isMapBare")
        assertTrue("isRidingTrain = isFollowingTrain && followedTrainId != null," in effects)
        assertTrue("isTakingPhoto = hudHidden && mode == ViewMode.MAP_3D" in effects)
        assertTrue("goalsOpen = activePanel == HudPanel.GOALS," in effects)
        val festival = StringsAndWiringTestSources.source("OpeningFestival.kt")
        assertTrue("if (isRidingTrain) festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value, deed = OpeningDeed.RODE))" in festival)
        assertTrue("deed = OpeningDeed.PHOTOGRAPHED_LANDMARK" in festival && "session.lineOnTime.collect {}" in festival)
        assertTrue("if (!festival.isOn) return" in festival && "if (festival.records.hasAllBadges) return" in festival)
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("_lineOnTime.subscriptionCount.value > 0" in session)
        assertTrue("another world, another look", "onTimeTrainLook.clear()" in section(session, "private fun swapActiveWorld(", "private fun run()"))
    }

    // endregion
    // region The words

    private fun strings(folder: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).associate {
            nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent.replace("\\'", "'")
        }
    }

    private val mine = Regex("""^(opening_|goals_|next_|panel_goals_).*""")

    @Test
    fun everyLanguageHasItsOwnWords_forTheSameThings() {
        val (english, chinese, japanese) = listOf("values", "values-zh-rTW", "values-ja").map { folder -> strings(folder).filterKeys(mine::matches) }
        assertEquals(41, english.size)
        assertEquals(english.keys, chinese.keys)
        assertEquals(english.keys, japanese.keys)
        for ((name, text) in english) {
            if (name == "goals_progress_fmt") continue
            assertTrue(name, text != chinese[name] && text != japanese[name])
            assertFalse(name, Regex("[\\u3040-\\u30FF]").containsMatchIn(chinese.getValue(name)))
        }
    }

    @Test
    fun theWordsAreIosOwn_whereAndroidHasTheSame() {
        val (english, chinese, japanese) = listOf("values", "values-zh-rTW", "values-ja").map(::strings)
        val ios = listOf("Sources/GamePresentation/OpeningEvent.swift", "Sources/GamePresentation/NextSteps.swift", "RailwayGameApp/Views/GoalsPanel.swift")
            .joinToString("\n") { StringsAndWiringTestSources.repositoryFile(it).readText() }
        val translations = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles()!!
            .filter { it.name.startsWith("Japanese_") }.flatMap { it.readLines() }.toSet()
        for (name in listOf(
            "opening_first_run_title", "opening_first_run_how", "opening_first_run_badge", "opening_drive_title", "opening_drive_badge",
            "opening_stamps_title", "opening_stamps_badge", "opening_greeting_title", "opening_fireworks_action",
            "next_first_line_title", "next_profitable_day_title", "next_second_line_title", "next_second_line_hint",
            "next_second_train_title", "next_transfer_station_title",
        )) {
            assertTrue(name, "language.text(\"${english[name]}\", \"${chinese[name]}\")" in ios || "$0.text(\"${english[name]}\", \"${chinese[name]}\")" in ios)
            assertTrue("$name in Japanese", "${english[name]}\t${japanese[name]}" in translations)
        }
    }

    // endregion
}
