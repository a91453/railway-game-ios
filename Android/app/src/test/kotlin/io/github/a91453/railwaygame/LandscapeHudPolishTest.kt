package io.github.a91453.railwaygame

import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.ui.components.resolveInsolvencyBannerTopPadding
import io.github.a91453.railwaygame.ui.components.segmentWidths
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2564: the segmented control's widths, and what stands at the top of a phone held sideways. */
class LandscapeHudPolishTest {
    private fun screen() = StringsAndWiringTestSources.source("GameScreen.kt")

    private fun body(start: String): String = screen().substringAfter("private fun $start(").substringBefore("\n}\n")

    @Test
    fun segments_areAlike_whereEveryLabelFits() {
        assertEquals(listOf(100, 100, 100), segmentWidths(listOf(60, 90, 48), 300))
        assertEquals("no pixel is lost", listOf(101, 101, 100), segmentWidths(listOf(60, 90, 48), 302))
    }

    @Test
    fun aLongLabel_takesMore_andTheRestIsShared() {
        val widths = segmentWidths(listOf(48, 150, 48), 300)!!
        assertEquals(300, widths.sum())
        assertEquals(listOf(66, 168, 66), widths)
    }

    @Test
    fun labelsThatDoNotFit_haveNoRow() {
        assertNull(segmentWidths(listOf(120, 120, 120), 300))
        assertEquals("exactly full", listOf(100, 120, 80), segmentWidths(listOf(100, 120, 80), 300))
        assertEquals(emptyList<Int>(), segmentWidths(emptyList(), 300))
    }

    private fun alert(mode: HudLayoutMode, width: Float, panel: Float?, credit: Boolean, font: Float = 1f) =
        SignalAlertPresenter.resolveCapsulePlacement(
            layoutMode = mode,
            narrowTopLayout = resolveNarrowTopHudLayout(width.dp, font),
            maxWidthDp = width,
            fontScale = font,
            insolvencyBannerVisible = false,
            hasOpenSidePanel = panel != null,
            sidePanelWidthDp = panel ?: 0f,
            belowMapCredit = credit,
        )

    /** The credit's line is 24 dp high at most, in the middle of its 48 dp box. */
    @Test
    fun anAlert_leavesTheMapsCreditInSight_onEveryLayout() {
        val windows = listOf(
            Triple(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 891f, 387f), Triple(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 700f, 340f),
            Triple(HudLayoutMode.NARROW_BOTTOM_SHEET, 411f, 800f), Triple(HudLayoutMode.TABLET_FOLDABLE_DOCK, 1280f, 800f),
            Triple(HudLayoutMode.TABLET_FOLDABLE_DOCK, 802f, 802f),
        )
        for ((mode, width, _) in windows) for (panel in listOf(null, 220f)) {
            val narrowTop = resolveNarrowTopHudLayout(width.dp, 1f)
            val credit = resolveOsmAttributionPlacement(mode, narrowTop, false, width, 1f)
            val wordsEnd = credit.topMarginDp + OSM_ATTRIBUTION_HEIGHT_DP / 2 + 12f
            val placed = alert(mode, width, panel, credit = true)
            assertTrue("$mode $width: ${placed.topPaddingDp} < $wordsEnd", placed.topPaddingDp >= wordsEnd)
            // Beside the compass and the photo button, which stand under the credit.
            assertTrue(placed.startPaddingDp >= credit.startMarginDp + 48f)
            assertTrue(placed.maxWidthDp <= width - placed.startPaddingDp - placed.endPaddingDp + 0.01f)
            val banner = resolveInsolvencyBannerTopPadding(mode, narrowTop, width.dp, 1f, belowMapCredit = true)
            assertTrue("$mode $width banner", banner.value >= wordsEnd)
        }
        // The 2D map writes its own credit at the bottom: nothing moves there.
        assertEquals(62f, alert(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 891f, null, credit = false).topPaddingDp, 0f)
        assertEquals(2, Regex("belowMapCredit = mode == ViewMode\\.MAP_3D,").findAll(screen()).count())
    }

    /** 10 dp of margin and 48 dp of targets end over the 62 dp line where the alerts and the side panel begin. */
    @Test
    fun theTopPills_addNoHeightToTheir48DpTargets() {
        for (pill in listOf("ClockSpeedStatusPillLeaf", "CameraViewModesPill", "Legacy2DFallbackPill")) {
            val padding = Regex("""contentPadding = PaddingValues\((.*?)\)""").find(body(pill))!!.groupValues[1]
            assertTrue("$pill: $padding", padding.contains("start = ") && !padding.contains("vertical") && !padding.contains("top"))
        }
    }

    @Test
    fun theCoachsCard_isSoft_andItsButtonIsACapsule() {
        val card = body("FirstFiveMinCoachCard")
        assertFalse("no loud edge", "borderColor" in card)
        assertTrue(".heightIn(min = 48.dp)" in card)
        assertEquals("the progress and the button", 2, Regex("""\.background\(soft, CircleShape\)""").findAll(card).count())
    }

    @Test
    fun theMapsCredit_isWordsWithoutAFrame_andStillAWholeTarget() {
        val slot = body("OsmAttribution3DHudSlot")
        assertFalse(".border(" in slot)
        assertTrue("c.mapCaption" in slot)
        assertTrue(".height(OSM_ATTRIBUTION_HEIGHT_DP.dp)" in slot && "min = MIN_TOUCH_TARGET_DP" in slot)
        assertEquals(48f, OSM_ATTRIBUTION_HEIGHT_DP, 0f)
    }

    /** Under 820 dp wide the money and the sights are a second row, on the same line as the place's name and the credit. */
    @Test
    fun onANarrowSidewaysPhone_theCreditStandsBesideTheSecondRow_notUnderIt() {
        assertEquals("nothing moves without that row", 0.dp, mapCaptionShift(0.dp))
        assertTrue(mapCaptionShift(190.dp) >= 190.dp)
        assertTrue("onSecondRowWidth(with(density) { it.width.toDp() })" in body("PhoneLandscapeRailHudLayout"))
        assertTrue("the row gone, the credit is back", "onDispose { onSecondRowWidth(0.dp) }" in body("PhoneLandscapeRailHudLayout"))
        assertTrue("placement.startMarginDp.dp + besideRow" in body("OsmAttribution3DHudSlot"))
        assertTrue("placement.startMarginDp.dp + mapCaptionShift(secondRowWidth)" in body("CurrentPlace2DHudSlot"))
        assertTrue("secondRowWidth = hudSecondRowWidth," in screen())
    }

    /** In a low window the compass stands past the small map, where an alert used to cover it. */
    @Test
    fun anAlert_staysBesideTheCompass_whereverItStands() {
        var moved = 0
        for (w in listOf(680, 686, 740, 800, 891)) for (h in listOf(280, 308, 340, 387)) {
            val mode = resolveHudLayoutMode(w.dp, h.dp, 1f)
            val compass = resolveMap3DCompassPlacement(mode, HudPanel.NONE, w.dp, h.dp)
            val column = mapTopStartColumn(mode, w.dp, h.dp)
            if (compass.visible) assertTrue("$w x $h: $column", column >= compass.startMargin + MAP_3D_COMPASS_TOUCH_DP)
            if (column > MAP_TOP_START_COLUMN_DP.dp) moved++
            assertTrue("$w x $h leaves the alert room", w.dp - column - 68.dp >= 380.dp)
        }
        assertTrue("some of these windows are low enough", moved > 0)
        assertEquals(1, Regex("startColumnDp = mapTopStartColumn\\(").findAll(screen()).count())
        assertTrue("start = if (belowMapCredit) column else 16.dp" in screen())
    }
}
