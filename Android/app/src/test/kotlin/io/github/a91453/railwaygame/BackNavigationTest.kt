package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BackNavigationTest {
    @Test
    fun dialogOrImeTakesPrecedenceEvenOverADraft() {
        val editing = BackNavigationState(hasMapDraft = true, activePanel = HudPanel.BUILD)
        assertNull(resolveBackAction(editing.copy(windowFocused = false)))
        assertNull(resolveBackAction(editing.copy(imeVisible = true)))
        assertEquals(BackAction.CANCEL_MAP_DRAFT, resolveBackAction(editing))
    }

    @Test
    fun eachPressResolvesOnlyTheTopLayer() {
        val editing = BackNavigationState(
            hasMapDraft = true,
            hudHidden = true,
            followingTrain = true,
            activePanel = HudPanel.LINES,
            selectedLineIndex = 0,
        )
        assertEquals(BackAction.CANCEL_MAP_DRAFT, resolveBackAction(editing))
        val photo = editing.copy(hasMapDraft = false)
        assertEquals(BackAction.SHOW_HUD, resolveBackAction(photo))
        val following = photo.copy(hudHidden = false)
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(following))
        val detail = following.copy(followingTrain = false)
        assertEquals(BackAction.CLOSE_LINE_DETAIL, resolveBackAction(detail))
        val list = detail.copy(selectedLineIndex = null)
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(list))
        assertNull(resolveBackAction(list.copy(activePanel = HudPanel.NONE)))
    }

    @Test
    fun aMapModeCanHandleBackWithoutAnOpenPanel() {
        assertEquals(BackAction.CANCEL_MAP_DRAFT, resolveBackAction(BackNavigationState(hasMapDraft = true)))
        assertEquals(BackAction.SHOW_HUD, resolveBackAction(BackNavigationState(hudHidden = true)))
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(BackNavigationState(followingTrain = true)))
    }

    @Test
    fun onlyTheActivePanelOwnsADetail() {
        val both = BackNavigationState(selectedLineIndex = 2, selectedStationIndex = 0)
        assertEquals(BackAction.CLOSE_LINE_DETAIL, resolveBackAction(both.copy(activePanel = HudPanel.LINES)))
        assertEquals(BackAction.CLOSE_STATION_DETAIL, resolveBackAction(both.copy(activePanel = HudPanel.STATIONS)))
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(both.copy(activePanel = HudPanel.FINANCE)))
        assertNull(resolveBackAction(both))
    }

    @Test
    fun theAirRoutesPage_isOneStepAboveTheLinesList_andUnderALine() {
        val page = BackNavigationState(activePanel = HudPanel.LINES, airRoutesOpen = true)
        assertEquals(BackAction.CLOSE_AIR_ROUTES, resolveBackAction(page))
        assertEquals(BackAction.CLOSE_LINE_DETAIL, resolveBackAction(page.copy(selectedLineIndex = 1)))
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(page.copy(airRoutesOpen = false)))
        // Another panel closes itself, not a page behind it.
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(page.copy(activePanel = HudPanel.FINANCE)))
        assertNull(resolveBackAction(page.copy(activePanel = HudPanel.NONE)))
    }

    @Test
    fun everyPanelIncludingTheBuildCatalogClosesInOnePressWithoutADraft() {
        for (panel in HudPanel.entries.filterNot { it == HudPanel.NONE }) {
            assertEquals(panel.name, BackAction.CLOSE_PANEL, resolveBackAction(BackNavigationState(activePanel = panel)))
        }
        val following = BackNavigationState(followingTrain = true, activePanel = HudPanel.BUILD)
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(following))
    }

    /** Decision 2223: nothing of another panel's stands before the goals. */
    @Test
    fun theGoalsCloseInOnePress_afterTheTrainFollowedIsLeft() {
        val goals = BackNavigationState(
            activePanel = HudPanel.GOALS, selectedLineIndex = 1, selectedStationIndex = 2, airRoutesOpen = true, recordsOverPostcard = true,
        )
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(goals))
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(goals.copy(followingTrain = true)))
        assertEquals(BackAction.SHOW_HUD, resolveBackAction(goals.copy(hudHidden = true)))
    }

    @Test
    fun holdingEscapeAfterClosingAStationDetailLeavesTheListOpen() {
        val detail = BackNavigationState(activePanel = HudPanel.STATIONS, selectedStationIndex = 1)
        val actions = mutableListOf<BackAction>()
        assertTrue(handleEscapeDown(resolveBackAction(detail), 0, actions::add))
        val list = detail.copy(selectedStationIndex = null)
        assertTrue(handleEscapeDown(resolveBackAction(list), 1, actions::add))
        assertTrue(handleEscapeDown(resolveBackAction(list), 2, actions::add))
        assertEquals(listOf(BackAction.CLOSE_STATION_DETAIL), actions)

        assertTrue(handleEscapeDown(resolveBackAction(list), 0, actions::add))
        assertEquals(listOf(BackAction.CLOSE_STATION_DETAIL, BackAction.CLOSE_PANEL), actions)
    }

    @Test
    fun cleanMapLeavesBothInputsUnhandled() {
        val action = resolveBackAction(BackNavigationState())
        assertNull(action)
        assertFalse(handleEscapeDown(action, 0) { error("No action expected") })
        assertFalse(handleEscapeDown(action, 1) { error("No action expected") })
    }
}
