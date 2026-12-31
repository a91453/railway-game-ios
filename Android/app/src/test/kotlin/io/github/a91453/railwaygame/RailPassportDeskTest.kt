package io.github.a91453.railwaygame

import androidx.compose.ui.graphics.compositeOver
import io.github.a91453.railwaygame.RailPassportStore.Notice
import io.github.a91453.railwaygame.RailPassportStore.Opened
import io.github.a91453.railwaygame.ui.panels.PassportPanelProps
import io.github.a91453.railwaygame.ui.panels.PassportTab
import io.github.a91453.railwaygame.ui.panels.frameCorners
import io.github.a91453.railwaygame.ui.panels.stampInk
import io.github.a91453.railwaygame.ui.theme.DaylightTransitLightColors
import io.github.a91453.railwaygame.ui.theme.SlateCockpitDarkColors
import io.github.a91453.railwaygame.ui.theme.contrastRatio
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 2323: what a game does for the railway passport, and where the player finds it. */
class RailPassportDeskTest {
    @get:Rule val folder = TemporaryFolder()

    private companion object {
        val files = RealRailwayFiles { map, name ->
            StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/${map.folder?.let { "MapPacks/$it" } ?: "RealRailways"}/$name")
                .takeIf { it.isFile }?.readBytes()
        }
        val real = RealRailwayData.stations { files.read(RealRailwayMap.TAIWAN, it) }
        val index = RealStationIndex(real)
    }

    private val file get() = File(folder.root, RailPassportStore.FILE_NAME)
    private fun desk(store: RailPassportStore? = RailPassportStore(file)) = PassportDesk(null, store) { 1_000 }

    private fun station(name: String, served: Boolean = true): PassportStation {
        val at = real.first { it.system == "tra_sched" && it.chinese == name }.point
        return PassportStation(name, at.latitude, at.longitude, takesVisitors = true, servedYesterday = served)
    }

    private fun PassportDesk.look(vararg stations: PassportStation) = look("taiwan", 25.0, stations.toList(), index)
    private val PassportDesk.rail get() = state.value.rail!!

    @Test
    fun aCityFillsWithTheStationsServed() {
        val desk = desk()
        assertNull("not read yet", desk.state.value.rail)
        desk.look(station("花蓮"), station("臺東", served = false), PassportStation("車站 9", 24.0, 121.6, true, true))
        assertEquals(mapOf("tw:city:east" to setOf("花蓮")), desk.rail.progress.stations)
        assertEquals("a station more is no news", emptyList<RailPassportEvent>(), desk.rail.events)
        desk.look(station("花蓮"), station("臺東"), station("玉里"))
        assertEquals(listOf(RailPassportEvent.StampUnlocked("tw:city:east")), desk.rail.events)
        assertEquals(desk.rail.progress, RailPassportStore(file).load().progress)
        // A day with nothing new leaves the file and the news as they are.
        assertTrue(file.setLastModified(1_000_000))
        desk.look(station("花蓮"))
        assertEquals(1_000_000, file.lastModified())
        assertEquals(listOf(RailPassportEvent.StampUnlocked("tw:city:east")), desk.rail.events)
        // The next game goes on with the same passport, and says nothing of it again.
        val next = desk()
        next.look(station("花蓮"))
        assertEquals(Opened(desk.rail.progress), next.rail)
    }

    @Test
    fun withoutRealStationsOrAFileNothingIsCollected() {
        val waiting = desk()
        waiting.look("taiwan", 25.0, listOf(station("花蓮")))
        assertEquals("the stations are not in yet", Opened(RailPassportProgress.EMPTY), waiting.rail)
        assertFalse(file.exists())
        waiting.look(station("花蓮"))
        assertEquals(setOf("花蓮"), waiting.rail.progress.stations["tw:city:east"])
        val demo = desk(null)
        demo.look(station("宜蘭"))
        assertEquals("a look at the bundled game", Opened(RailPassportProgress.EMPTY), demo.rail)
    }

    @Test
    fun whatCannotBeWrittenIsTriedAgain() {
        val blocked = File(folder.root, "saves")
        blocked.writeText("")
        val desk = desk(RailPassportStore(File(blocked, RailPassportStore.FILE_NAME)))
        desk.look(station("花蓮"))
        assertEquals(Notice.NOT_SAVED, desk.rail.notice)
        assertTrue(blocked.delete())
        desk.look()
        assertNull(desk.rail.notice)
        assertEquals(setOf("花蓮"), RailPassportStore(File(blocked, RailPassportStore.FILE_NAME)).load().progress.stations["tw:city:east"])
    }

    @Test
    fun aDamagedFileIsToldUntilTheAppIsOpenedAnew() {
        file.writeText("{")
        val desk = desk()
        desk.look()
        assertEquals(Notice.STARTED_AGAIN, desk.rail.notice)
        desk.look(station("花蓮"))
        assertEquals(Notice.STARTED_AGAIN, desk.rail.notice)
        val next = desk()
        next.look()
        assertNull(next.rail.notice)
        assertEquals(1, next.rail.progress.stations.size)
    }

    @Test
    fun theStationsAreReadOnceForEachMap() {
        val work = ArrayDeque<() -> Unit>()
        var reads = 0
        var told = 0
        val problems = ArrayList<String>()
        val reader = RealStationReader(
            { map, name -> reads++; if (map == RealRailwayMap.KANSAI) null else files.read(map, name) }, { work += it }, { problems += it },
        )
        fun ask(region: String?) = reader.stations(region) { told++ }
        for (region in listOf(null, "", "jp-tokyo")) assertNull(ask(region))
        assertTrue(work.isEmpty())
        assertNull(ask("taiwan"))
        assertNull("on its way", ask("taiwan"))
        work.removeFirst()()
        assertEquals(1, told)
        assertTrue(ask("taiwan")!!.named("花蓮", station("花蓮").let { RealLineDepotEngine.Geo(it.latitude, it.longitude) }).isNotEmpty())
        assertEquals("the names and the stations", 2, reads)
        assertTrue(work.isEmpty())
        // A pack that is not on the device is looked for again the next time.
        assertNull(ask("jp-kansai"))
        work.removeFirst()()
        assertEquals(1, told)
        assertEquals(1, problems.size)
        assertNull(ask("jp-kansai"))
        // Another map is opened before it is in: its answer is let go.
        assertNull(ask("rovaniemi"))
        work.removeFirst()()
        work.removeFirst()()
        assertEquals(2, told)
        assertEquals(1, ask("rovaniemi")!!.named("羅瓦涅米", RealLineDepotEngine.Geo(66.4979, 25.7051)).size.coerceAtMost(1))
        assertEquals(RealRailwayMap.entries, listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi").map(RealStationReader::map))
    }

    // The page

    private fun props(regionId: String?) = PassportPanelProps(MutableStateFlow(PassportDesk.State()), regionId, PassportTab.SIGHTS, {}, {}, {})

    @Test
    fun everyMapHasThePassportsPage() {
        val everywhere = listOf(PassportTab.STAMPS, PassportTab.FOOD, PassportTab.MISSIONS, PassportTab.RAIL)
        assertEquals(everywhere + PassportTab.SIGHTS, props("jp-kansai").tabs)
        for (region in listOf("taiwan", "hongKong", "fukuoka", "rovaniemi", null)) assertEquals(everywhere, props(region).tabs)
    }

    @Test
    fun theFiveInksAndFramesAreTheirOwnAndCanBeSeen() {
        for (c in listOf(SlateCockpitDarkColors, DaylightTransitLightColors)) {
            val inks = StationPassportFrame.entries.map { stampInk(it, c) }
            assertEquals(5, inks.toSet().size)
            for (ink in inks + c.textTertiary) {
                val ground = ink.copy(alpha = 0.14f).compositeOver(c.surfaceInset)
                assertTrue("$ink: ${contrastRatio(ink, ground)}", contrastRatio(ink, ground) >= 3.0)
            }
        }
        val corners = StationPassportFrame.entries.mapNotNull(::frameCorners)
        assertEquals(listOf(8, 12, 9), corners.map { it.size })
        assertTrue(corners.flatten().all { it.x in 0f..1f && it.y in 0f..1f })
    }

    @Test
    fun theGameAndThePanelAreWired() {
        fun source(path: String) = StringsAndWiringTestSources.source(path)
        val activity = source("MainActivity.kt")
        assertTrue("railPassportFile = File(applicationContext.filesDir, RailPassportStore.FILE_NAME)," in activity)
        assertTrue("realStations = RealStationReader(" in activity)
        val session = source("GameSession.kt")
        assertTrue("railPassportFile?.takeIf { continueSavedGame }?.let(::RailPassportStore)" in session)
        assertTrue("realStations?.stations(region?.regionId) { enqueueCommand(::readPassport) }" in session)
        val panel = source("ui/panels/PassportPanel.kt")
        assertTrue("props.onOpen(PassportTab.RAIL)" in panel)
        assertTrue("RailPassportPage(it, props.regionId, language)" in panel)
        val page = source("ui/panels/RailPassportPage.kt")
        assertTrue(".heightIn(min = MIN_TOUCH_TARGET_DP)" in page)
        assertFalse("every colour is the theme's", "Color(0x" in page)
        for (name in listOf("RailPassportStationMapper.kt", "RailPassportStore.kt", "RailPassportPhotoEvaluator.kt", "RailPassportPresenter.kt")) {
            assertFalse(name, "import android" in source(name))
        }
        // The page says what cannot be done yet, in each language.
        for (folder in listOf("values", "values-zh-rTW", "values-ja")) {
            val strings = File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml").readText()
            for (key in listOf("passport_open_rail", "passport_tab_rail", "passport_rail_subtitle", "passport_rail_hint")) assertTrue("$folder $key", "\"$key\"" in strings)
        }
    }
}
