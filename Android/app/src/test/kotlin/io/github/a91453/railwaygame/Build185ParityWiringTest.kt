package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2314: the train length control, the ★ and the passport are where the player finds them. */
class Build185ParityWiringTest {
    private fun source(path: String) = StringsAndWiringTestSources.source(path)
    private val screen = source("GameScreen.kt")

    @Test fun theStarStandsInEachTopBarOfThe3DMap() {
        val tile = "SightsHudTile(ops.passport, active = activePanel == HudPanel.PASSPORT)"
        // Two on a tablet, one on a phone on its side, three on a phone upright.
        assertEquals(6, screen.split(tile).size - 1)
        // Decision 2575: on its side the money and the ★ are one piece, at the end of the first row or in the second.
        assertTrue("if (top.financeOnFirstRow) financeAndSights()" in screen && "if (!top.financeOnFirstRow) financeAndSights()" in screen)
        assertEquals(5, screen.split("if (mode == ViewMode.MAP_3D) $tile").size - 1)
        // In the narrow bar's second row it takes the place of the way back from the 2D map.
        assertTrue(Regex("""Legacy2DFallbackPill\(onReturnTo3D = onReturnTo3D\)\s+} else \{\s+${Regex.escape(tile)}""").containsMatchIn(screen))
        val panel = source("ui/panels/PassportPanel.kt")
        assertTrue("if (props?.hasSights != true) return" in panel)
        assertTrue("glyph = AlongGlyph.Star,\n        contentDescription = stringResource(R.string.tool_sights)," in panel)
        assertTrue("props.onOpen(PassportTab.SIGHTS)" in panel)
        // The rule it follows is iOS's, for the same button.
        val ios = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Views/HUDView.swift").readText()
        assertTrue("session.language.text(\"Sights\", \"觀光景點\")" in ios)
    }

    @Test fun thePassportOpensFromTheGoalsAndClosesWithBack() {
        assertTrue("props.passport?.let { PassportEntry(it) }" in source("ui/panels/GoalsPanel.kt"))
        assertTrue("HudPanel.PASSPORT -> ops.passport?.let { PassportPanelLeaf(it, onClose) }" in screen)
        assertTrue("\"passport\" -> HudPanel.PASSPORT" in source("MainActivity.kt"))
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(BackNavigationState(activePanel = HudPanel.PASSPORT, selectedLineIndex = 1)))
        assertTrue("session.isRidingAtRailLevel = railLevelView && isFollowingTrain" in screen)
    }

    @Test fun theTrainLengthControlIsOnTheLinesPageAndGoesThroughTheSave() {
        val page = source("ui/panels/OperationalPanels.kt")
        assertTrue(page.indexOf("LineDispatchControlCard(") < page.indexOf("TrainCarsLeaf(line = line)"))
        assertTrue("LocalTrainCarsEditing provides trainCarsEditing," in screen)
        val session = source("GameSession.kt")
        assertTrue("goOnIn(ctx, trainCarsDesk.press(ctx.world, scope, cars) ?: return@enqueueForWorld)" in session)
        // Nothing keeps the number of a world let go of.
        val pressed = session.substringAfter("internal fun pressTrainCars(").substringBefore("\n    }\n")
        assertTrue("realLineDesk.worldChanged()" in pressed)
        // The loop starts as the session is made: what it reads stands before it.
        assertTrue(session.indexOf("private val passportDesk") < session.indexOf("private var loop = gameCoreThread {"))
        for (file in listOf("TrainCarsPlanEngine.kt", "SightsPassportEngine.kt", "KansaiSightsCatalog.kt", "PassportRideLegTracker.kt", "PassportDesk.kt")) {
            assertFalse(file, "import android" in source(file))
        }
    }
}
