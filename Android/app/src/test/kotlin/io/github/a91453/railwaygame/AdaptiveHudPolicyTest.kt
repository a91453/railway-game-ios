package io.github.a91453.railwaygame

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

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

    @Test
    fun phase4Panels_applyFramingShiftAwayFromCard() {
        for (panel in listOf(HudPanel.LINES, HudPanel.STATIONS, HudPanel.FINANCE)) {
            val shift = computeCameraFramingShift(
                HudLayoutMode.TABLET_FOLDABLE_DOCK,
                panel,
                1280.dp,
                380.dp,
                isRtl = false,
            )
            assertTrue("Expected negative horizontal framing shift for $panel", shift.shiftX < 0f)
        }
    }

    @Test
    fun formatCompactMoney_formatsLocalizedUnitsAndSigns() {
        assertEquals("NT$ 789.3M", formatCompactMoney(78_934_178_100L, Locale.US))
        assertEquals("+NT$ 482.5K", formatCompactMoney(48_250_000L, Locale.US, signed = true))
        assertEquals("-NT$ 1.2M", formatCompactMoney(-120_000_000L, Locale.US, signed = true))

        assertEquals("NT$ 7.89 億", formatCompactMoney(78_934_178_100L, Locale.TAIWAN))
        assertEquals("NT$ 48.3 萬", formatCompactMoney(48_250_000L, Locale.TAIWAN))

        assertEquals("NT$ 7.89億", formatCompactMoney(78_934_178_100L, Locale.JAPAN))
        assertEquals("NT$ 48.3万", formatCompactMoney(48_250_000L, Locale.JAPAN))
    }

    @Test
    fun classifyLineHealth_distinguishesSuspendedOnTimeMinorAndMajorDelay() {
        fun sampleLine(open: Boolean = true, active: Int = 10, late: Int = 0, maxLate: Long = 0L) =
            LineSummary(
                index = 0, id = 1L, name = "L1", code = "A", colorRgb = 0x8246AF,
                isRing = false, isFreight = false, isHighSpeed = false, hasRuns = false,
                isOpenNow = open, stopCount = 10, assignedTrains = 12,
                activeTrains = active, lateTrains = late, maxLatenessSeconds = maxLate,
                headwayMinutes = 5L, currentRiders = 0L, waitingAlongLine = 0L,
                todayBoardings = 0L, todayRevenueCents = 0L, todayCostCents = 0L,
                yesterdayBoardings = 0L, yesterdayRevenueCents = 0L, yesterdayCostCents = 0L,
                recordedPunctualityPermille = -1L, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
            )

        assertEquals(LineOperationalHealth.SUSPENDED, classifyLineHealth(sampleLine(open = false, active = 0)))
        assertEquals(LineOperationalHealth.ON_TIME, classifyLineHealth(sampleLine(late = 0, maxLate = 120L)))
        assertEquals(LineOperationalHealth.MINOR_DELAY, classifyLineHealth(sampleLine(active = 10, late = 2, maxLate = 360L)))
        assertEquals(LineOperationalHealth.DELAYED, classifyLineHealth(sampleLine(active = 10, late = 6, maxLate = 360L)))
        assertEquals(LineOperationalHealth.DELAYED, classifyLineHealth(sampleLine(active = 10, late = 1, maxLate = 720L)))
    }

    @Test
    fun stationTapPicking_projectsTargetToCenterAndPrefersPassengerStations() {
        val cam = CameraOrbitalState(
            targetX = 0.0, targetY = 20.0, targetZ = 0.0,
            yawDeg = 0.0, pitchDeg = 30.0, distance = 500.0,
            viewportWidth = 1000, viewportHeight = 800,
        )
        val center = projectWorldPointToScreen(0.0, 20.0, 0.0, cam)
        assertTrue(center != null)
        assertEquals(500f, center!!.x, 1f)
        assertEquals(400f, center.y, 1f)

        val behind = projectWorldPointToScreen(0.0, 20.0, 2000.0, cam)
        assertNull(behind)

        val stations = listOf(
            StationPlace("Depot North", 0.0, 0.0, isDepot = true, sceneX = 0f, sceneY = 12f, sceneZ = 0f, index = 0),
            StationPlace("Main Terminal", 0.0, 0.0, isDepot = false, sceneX = 6f, sceneY = 12f, sceneZ = 0f, index = 1),
            StationPlace("Far Station", 0.0, 0.0, isDepot = false, sceneX = 3000f, sceneY = 12f, sceneZ = -1000f, index = 2),
        )
        val picked = pickNearestStationScreen(
            stations = stations,
            tapX = center.x,
            tapY = center.y,
            camera = cam,
            maxTapRadiusPx = 60f,
        )
        assertEquals(1, picked)

        val emptyTap = pickNearestStationScreen(
            stations = stations,
            tapX = 50f,
            tapY = 50f,
            camera = cam,
            maxTapRadiusPx = 40f,
        )
        assertNull(emptyTap)
    }
}
