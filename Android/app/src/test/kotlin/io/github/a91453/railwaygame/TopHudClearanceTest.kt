package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2575: narrow phones held sideways, and what shares the line under the top HUD. */
class TopHudClearanceTest {
    private val scales = listOf(1f, 1.15f, 1.3f, 1.5f, 1.8f, 2f)
    /** Widths inside the safe area: a 640 × 360 phone, one with a cutout, a 568 dp one, split windows, and the wide ones of before. */
    private val widths = listOf(480, 520, 568, 592, 640, 679, 680, 740, 800, 820, 866, 915)

    private fun screen() = StringsAndWiringTestSources.source("GameScreen.kt")
    private fun body(start: String): String = screen().substringAfter("private fun $start(").substringBefore("\n}\n")

    // ---- the layout

    @Test fun aNarrowPhoneHeldSideways_hasTheToolRail() {
        for (scale in scales) {
            for (w in listOf(480, 568, 592, 640, 679)) for (h in listOf(280, 320, 360, 411)) {
                assertEquals("$w x $h at $scale", HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(w.dp, h.dp, scale))
            }
            // Upright, square, a low split half, and a window tall enough for a drawer stay as they were.
            for ((w, h) in listOf(360 to 640, 411 to 891, 479 to 320, 470 to 470, 600 to 480, 650 to 620, 679 to 800)) {
                assertEquals("$w x $h at $scale", HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(w.dp, h.dp, scale))
            }
        }
    }

    @Test fun theMapKeepsItsShare_besideAnOpenPanelAndTheRail() {
        for (scale in scales) {
            var last = 0.dp
            for (w in 480..920) {
                val panel = computePhoneLandscapePanelWidth(w.dp, scale)
                val map = w.dp - panel - 68.dp
                assertTrue("$w at $scale: $map", map >= minOf(w.dp * 0.36f, 200.dp))
                assertTrue("the card never shrinks as the window grows, $w at $scale", panel >= last)
                assertTrue(panel >= MIN_SIDE_PANEL_WIDTH_DP)
                last = panel
            }
        }
        assertEquals("the same on both sides of the old breakpoint", 250.dp, computePhoneLandscapePanelWidth(679.dp))
        assertEquals(284.dp, computePhoneLandscapePanelWidth(679.dp, 2f))
        for (w in listOf(568, 592, 640)) assertEquals(250.dp, computePhoneLandscapePanelWidth(w.dp))
    }

    @Test fun theRailsButtonsAre48Dp_andScrollWhereTheyDoNotFit() {
        for (h in listOf(280, 320, 360, 411)) {
            val room = h.dp - 66.dp
            val spacing = computeToolRailItemSpacing(room, 6)
            assertTrue("$h", toolRailNeedsScroll(room, 6) || MIN_TOUCH_TARGET_DP * 6 + spacing * 5 <= room)
        }
    }

    // ---- the top row

    @Test fun theTopRow_showsWhatFits() {
        val wide = RailTopHud(financeOnFirstRow = true, showsCameraPlaces = true, showsSpeeds = true)
        val two = RailTopHud(financeOnFirstRow = false, showsCameraPlaces = true, showsSpeeds = true)
        val narrow = RailTopHud(financeOnFirstRow = true, showsCameraPlaces = false, showsSpeeds = true)
        for (w in listOf(820, 866, 915)) assertEquals("as before", wide, resolveRailTopHud(w.dp, 1f, false))
        for (w in listOf(680, 740, 819)) assertEquals("as before", two, resolveRailTopHud(w.dp, 1f, false))
        for (w in listOf(520, 568, 592, 640, 679)) assertEquals("$w", narrow, resolveRailTopHud(w.dp, 1f, false))
        assertEquals(RailTopHud(financeOnFirstRow = false, showsCameraPlaces = false, showsSpeeds = true), resolveRailTopHud(480.dp, 1f, false))
        // Large text on a wide phone: one row with everything left the camera's places no width at all.
        assertEquals(narrow, resolveRailTopHud(866.dp, 1.3f, false))
        assertFalse(resolveRailTopHud(866.dp, 2f, false).showsCameraPlaces)
    }

    /** Measured in dp of 1× text: what the row cannot give up, and the speeds or the clock scrolling in the rest. */
    @Test fun theFirstRow_leavesTheClockRoom_atEveryWidthAndScale() {
        for (w in widths) for (scale in scales) for (open in listOf(false, true)) {
            val top = resolveRailTopHud(w.dp, scale, open)
            if (top.showsCameraPlaces) continue
            val money = if (top.financeOnFirstRow) 120.dp * scale + 8.dp + 54.dp else 0.dp
            val clock = w.dp - 24.dp - 56.dp - money
            assertTrue("$w at $scale, panel $open: $clock", clock >= 75.dp * scale + 32.dp || w < 568)
        }
    }

    @Test fun theSecondRow_neverReachesUnderAnOpenPanel() {
        for (w in widths) for (scale in scales) {
            val top = resolveRailTopHud(w.dp, scale, panelOpen = true)
            if (top.financeOnFirstRow) continue
            val end = 12.dp + 120.dp * scale + 54.dp
            assertTrue("$w at $scale", end <= w.dp - TOOL_RAIL_RESERVE_DP - computePhoneLandscapePanelWidth(w.dp, scale))
        }
        // Where the clock stands alone it is because a panel is open, never on the bare map.
        for (w in widths) for (scale in scales) assertTrue(resolveRailTopHud(w.dp, scale, panelOpen = false).showsSpeeds)
    }

    @Test fun theFollowedTrainsCard_isNotUnderThePanel() {
        for (w in widths) for (scale in scales) {
            assertTrue(railShowsFollowCard(w.dp, scale, panelOpen = false))
            val beside = w.dp - 68.dp - computePhoneLandscapePanelWidth(w.dp, scale)
            assertEquals("$w at $scale", 12.dp + FOLLOW_CARD_MAX_WIDTH_DP + 8.dp <= beside, railShowsFollowCard(w.dp, scale, panelOpen = true))
            if (w >= 680) assertTrue("as before at $w, $scale", railShowsFollowCard(w.dp, scale, panelOpen = true))
        }
    }

    // ---- the place's name, the credit and the alerts

    private fun panelWidth(mode: HudLayoutMode, w: Dp, scale: Float) = when (mode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> 0.dp
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelWidth(w, scale)
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeSidePanelWidth(w, fontScale = scale)
    }

    @Test fun theNameAndTheCredit_shareTheLine_clearOfTheRailAndThePanel() {
        val windows = widths.map { it to 360 } + listOf(320 to 568, 360 to 640, 411 to 891, 802 to 802, 1024 to 768, 1480 to 924)
        for ((w, h) in windows) for (scale in scales) for (open in listOf(false, true)) for (credit in listOf(false, true)) {
            val mode = resolveHudLayoutMode(w.dp, h.dp, scale)
            val panel = panelWidth(mode, w.dp, scale)
            val second = if (mode == HudLayoutMode.PHONE_LANDSCAPE_RAIL && !resolveRailTopHud(w.dp, scale, open).financeOnFirstRow) 120.dp * scale + 54.dp else 0.dp
            val row = resolveMapCaptionRow(w.dp, scale, 12.dp, second, topTrailingReserve(mode, open, panel), credit)
            val where = "$w x $h at $scale, panel $open, credit $credit"
            val edge = when (mode) {
                HudLayoutMode.NARROW_BOTTOM_SHEET -> w.dp
                HudLayoutMode.PHONE_LANDSCAPE_RAIL -> w.dp - 60.dp - if (open) panel + 8.dp else 0.dp
                HudLayoutMode.TABLET_FOLDABLE_DOCK -> w.dp - 14.dp - if (open) panel else 0.dp
            }
            assertTrue("$where: beside the second row", row.start >= 12.dp && (second == 0.dp || row.start > 12.dp + second))
            if (row.maxWidth > MIN_TOUCH_TARGET_DP) assertTrue("$where: ${row.start + row.maxWidth} > $edge", row.start + row.maxWidth <= edge)
            val name = row.placeMaxWidth ?: continue
            assertTrue("$where: a readable name", name >= 52.dp * scale)
            if (credit) assertTrue("$where: the credit whole", row.maxWidth - name - MAP_CAPTION_GAP_DP >= 84.dp * scale + 12.dp - 0.01.dp)
        }
    }

    @Test fun theNameShows_whereItDidBefore_andWaitsForAnAlert() {
        assertEquals(160.dp, resolveMapCaptionRow(866.dp, 1f, 12.dp, 0.dp, 76.dp, hasCredit = true).placeMaxWidth)
        assertNotNull(resolveMapCaptionRow(360.dp, 1f, 12.dp, 0.dp, 12.dp, hasCredit = true).placeMaxWidth)
        assertNotNull(resolveMapCaptionRow(640.dp, 1f, 12.dp, 0.dp, 76.dp, hasCredit = true).placeMaxWidth)
        assertNull("the credit first", resolveMapCaptionRow(320.dp, 2f, 12.dp, 0.dp, 12.dp, hasCredit = true).placeMaxWidth)
        assertNull(resolveMapCaptionRow(866.dp, 1f, 12.dp, 0.dp, 76.dp, hasCredit = false, alertOnThisLine = true).placeMaxWidth)
    }

    @Test fun theInsolvencyBanner_isClearOfTheRailAndThePanel() {
        for (w in widths) for (scale in scales) for (open in listOf(false, true)) for (start in listOf(16.dp, 68.dp)) {
            val panel = computePhoneLandscapePanelWidth(w.dp, scale)
            val end = insolvencyBannerEndPadding(HudLayoutMode.PHONE_LANDSCAPE_RAIL, w.dp, start, open, panel)
            if (!open) assertEquals("$w at $scale: always on the bare map", 76.dp, end)
            if (end == null) continue
            assertTrue(end >= 60.dp + if (open) panel + 8.dp else 0.dp)
            assertTrue(w.dp - start - end >= TOP_BANNER_MIN_WIDTH_DP)
        }
        assertEquals("upright as before", 16.dp, insolvencyBannerEndPadding(HudLayoutMode.NARROW_BOTTOM_SHEET, 360.dp, 68.dp, true, 0.dp))
    }

    @Test fun theSignalAlert_isNotUnderThePanel() {
        for (w in widths) for (scale in scales) for (credit in listOf(false, true)) {
            val panel = computePhoneLandscapePanelWidth(w.dp, scale)
            val placed = SignalAlertPresenter.resolveCapsulePlacement(
                layoutMode = HudLayoutMode.PHONE_LANDSCAPE_RAIL, narrowTopLayout = resolveNarrowTopHudLayout(w.dp, scale),
                maxWidthDp = w.toFloat(), fontScale = scale, insolvencyBannerVisible = false, hasOpenSidePanel = true,
                sidePanelWidthDp = panel.value, belowMapCredit = credit,
            )
            assertTrue("$w at $scale", placed.endPaddingDp >= 68f + panel.value)
            assertTrue("$w at $scale", placed.startPaddingDp + placed.maxWidthDp + placed.endPaddingDp <= w + 0.01f)
        }
    }

    @Test fun theScreenAsksTheseRules() {
        val rail = body("PhoneLandscapeRailHudLayout")
        assertTrue("resolveRailTopHud(maxWidth, fontScale, panelOpen = activePanel != HudPanel.NONE)" in rail)
        assertTrue("railShowsFollowCard(maxWidth, fontScale, activePanel != HudPanel.NONE)" in rail)
        assertTrue("Modifier.weight(1f, fill = false).testTag(\"status\")" in rail)
        for (slot in listOf("OsmAttribution3DHudSlot", "CurrentPlace2DHudSlot")) assertTrue(slot, "resolveMapCaptionRow(" in body(slot))
        assertTrue("alertOnThisLine = signals.hud != null" in body("CurrentPlace2DHudSlot"))
        assertTrue("insolvencyBannerEndPadding(" in body("InsolvencyBannerHudSlot"))
        assertTrue("if (placement.visible) card(" in body("CoachCardSlot"))
        assertTrue("canBuyALine = canBuyALine," in body("FirstFiveMinCoachHudSlot"))
    }
}
