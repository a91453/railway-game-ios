package io.github.a91453.railwaygame

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AdaptiveHudPolicyTest {
    @Test
    fun layoutMode_enforces680dpBreakpointAndCompactHeightRule() {
        // Tablets and unfolded foldables -> TABLET_FOLDABLE_DOCK
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(1480.dp, 924.dp)) // Tab S12 Ultra 16:10
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(1400.dp, 876.dp)) // Tab S12+ 16:10
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(1024.dp, 768.dp)) // Z Fold 8 4:3
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(802.dp, 802.dp))  // Z Fold 8 Ultra 10:9
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(680.dp, 720.dp))  // Exact 680dp boundary

        // Narrow windows / cover screens / split-screen < 680dp -> NARROW_BOTTOM_SHEET
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(679.dp, 800.dp))
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(620.dp, 840.dp))
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(393.dp, 866.dp))  // Z Flip 8 portrait
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(416.dp, 657.dp))  // Fold 8 cover

        // Compact-height landscape phones -> PHONE_LANDSCAPE_RAIL
        assertEquals(HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(866.dp, 393.dp)) // Z Flip 8 landscape
        assertEquals(HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(854.dp, 393.dp))
    }

    @Test
    fun sidePanelWidth_neverExceedsMin380DpOr45Percent() {
        val widths = listOf(680.dp, 768.dp, 802.dp, 1024.dp, 1400.dp, 1480.dp)
        for (w in widths) {
            val panelW = computeSidePanelWidth(w)
            assertTrue("Panel $panelW > 380dp for $w", panelW <= 380.dp)
            assertTrue("Panel $panelW > 45% of $w", panelW <= w * 0.45f + 0.01.dp)
        }
        assertEquals(360.9f, computeSidePanelWidth(802.dp).value, 0.05f)
        assertEquals(380.0f, computeSidePanelWidth(1480.dp).value, 0.05f)
    }

    @Test
    fun sidePanelWidth_respectsVerticalBookHinge() {
        val posture = FoldPostureInfo(
            isSeparating = true,
            isBookMode = true,
            hingeBoundsLeftDp = 506.dp,
            hingeBoundsRightDp = 518.dp,
        )
        val panelW = computeSidePanelWidth(1024.dp, posture, isRtl = false)
        assertTrue(panelW <= 380.dp)
        assertTrue(panelW <= (1024.dp - 518.dp - 24.dp) + 0.01.dp)
    }

    @Test
    fun framingShift_offsetsAwayFromPanelAndResetsOnClose() {
        assertEquals(
            CameraFramingShift(0f, 0f),
            computeCameraFramingShift(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, 1480.dp, 380.dp, isRtl = false),
        )
        val ltrShift = computeCameraFramingShift(
            HudLayoutMode.TABLET_FOLDABLE_DOCK,
            HudPanel.CAMERA,
            1024.dp,
            380.dp,
            isRtl = false,
        )
        assertTrue(ltrShift.shiftX < 0f)
        assertEquals(0f, ltrShift.shiftY, 1e-5f)

        val rtlShift = computeCameraFramingShift(
            HudLayoutMode.TABLET_FOLDABLE_DOCK,
            HudPanel.CAMERA,
            1024.dp,
            380.dp,
            isRtl = true,
        )
        assertTrue(rtlShift.shiftX > 0f)

        val narrowShift = computeCameraFramingShift(
            HudLayoutMode.NARROW_BOTTOM_SHEET,
            HudPanel.TRAINS,
            620.dp,
            620.dp,
            isRtl = false,
        )
        assertEquals(0f, narrowShift.shiftX, 1e-5f)
        assertTrue(narrowShift.shiftY > 0f)
    }

    @Test
    fun adaptiveVerticalFov_isContinuousAtSquareAndPreservesPortraitWidth() {
        assertEquals(42.0, computeAdaptiveVerticalFovDegrees(16.0 / 10.0), 1e-4)
        assertEquals(42.0, computeAdaptiveVerticalFovDegrees(4.0 / 3.0), 1e-4)
        assertEquals(42.0, computeAdaptiveVerticalFovDegrees(10.0 / 9.0), 1e-4)
        assertEquals(42.0, computeAdaptiveVerticalFovDegrees(1.0), 1e-4)
        assertTrue(computeAdaptiveVerticalFovDegrees(0.75) > 50.0)
        assertEquals(72.0, computeAdaptiveVerticalFovDegrees(9.0 / 22.0), 1e-4)
    }
}
