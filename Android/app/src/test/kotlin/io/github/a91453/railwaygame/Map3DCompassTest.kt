package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/** Decision 2006: which way the 3D map's compass points, when it is there, how it turns back, and where it stands. */
class Map3DCompassTest {
    private val policy = Map3DCompassPolicy
    private val notNumbers = listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)

    private fun orbit(yaw: Double, pitch: Double = 45.0) = CameraOrbitalState(
        targetX = 1_000.0, targetY = 12.0, targetZ = -2_000.0,
        yawDeg = yaw, pitchDeg = pitch, distance = 600.0, viewportWidth = 1080, viewportHeight = 2160,
    )

    /** Degrees between two directions, 0 to 180. */
    private fun apart(a: Double, b: Double) = abs(policy.normalizeDegrees(a - b))

    // MARK: angles

    @Test
    fun anAngleIsBroughtIntoOneTurn() {
        val said = mapOf(
            0.0 to 0.0, 360.0 to 0.0, -360.0 to 0.0, 720.0 to 0.0, 180.0 to 180.0, -180.0 to 180.0, 540.0 to 180.0, -540.0 to 180.0,
            181.0 to -179.0, -181.0 to 179.0, 350.0 to -10.0, -350.0 to 10.0, 450.0 to 90.0, -450.0 to -90.0, 36_032.0 to 32.0,
        )
        for ((angle, expected) in said) assertEquals("$angle", expected, policy.normalizeDegrees(angle), 1e-9)
        var angle = -1_080.0
        while (angle <= 1_080.0) {
            val brought = policy.normalizeDegrees(angle)
            assertTrue("$angle", brought > -180.0 && brought <= 180.0)
            assertEquals("$angle", 0.0, Math.IEEEremainder(angle - brought, 360.0), 1e-9)
            angle += 0.5
        }
    }

    @Test
    fun northIsNeverMinusZero_andAnAngleThatIsNoNumberIsNorth() {
        for (zero in listOf(0.0, -0.0, 360.0, -360.0)) {
            assertEquals(0.0.toRawBits(), policy.normalizeDegrees(zero).toRawBits())
            assertEquals(0.0.toRawBits(), policy.needleDegrees(zero).toRawBits())
        }
        for (yaw in notNumbers) {
            assertEquals(0.0, policy.normalizeDegrees(yaw), 0.0)
            assertEquals(0.0, policy.needleDegrees(yaw), 0.0)
            assertEquals(0.0, policy.shortestYawDeltaToNorth(yaw), 0.0)
            assertEquals(0.0, policy.yawTurningNorth(yaw, 0.5), 0.0)
            assertTrue(policy.facesNorth(yaw))
            assertEquals(Map3DCompassState(0.0, true), Map3DCompassState.of(orbit(yaw)))
            assertEquals(0.0, policy.yawTurningNorth(90.0, yaw), 0.0)
            assertEquals(30.0, policy.nearestTurn(yaw, 30.0), 0.0)
            assertEquals(30.0, policy.nearestTurn(30.0, yaw), 0.0)
        }
        assertEquals("no camera yet", Map3DCompassState(0.0, true), Map3DCompassState.of(null))
    }

    @Test
    fun facingNorth_hasOneDegreeEachWay_roundEveryTurn() {
        for (turns in listOf(-720.0, -360.0, 0.0, 360.0, 720.0)) {
            for (off in listOf(0.0, 0.5, -0.5, 1.0, -1.0)) assertTrue("${turns + off}", policy.facesNorth(turns + off))
            for (off in listOf(1.01, -1.01, 32.0, -32.0, 90.0, 180.0)) assertFalse("${turns + off}", policy.facesNorth(turns + off))
        }
    }

    // MARK: which way north is

    @Test
    fun northOnTheGround_isTowardsLessZ() {
        val taipei = WorldRegionInfo("taipei", false, true, 640_000, 640_000, 250_478_000, 1_215_170_000, 0, 0)
        val geo = SceneGeoFrame.of(taipei, emptyList())!!
        assertTrue(geo.sceneZ(25.10) < geo.sceneZ(25.05))
        assertTrue(geo.sceneX(121.55) > geo.sceneX(121.50))
    }

    /** The needle against the camera itself: a point to the north, put on the screen by the map's own projection. */
    @Test
    fun theNeedlePointsToWhereNorthIsOnTheScreen() {
        var yaw = -400.0
        while (yaw <= 400.0) {
            // Looking all but straight down, an angle on the ground is the angle on the screen.
            val camera = orbit(yaw, pitch = 89.99)
            val here = projectWorldPointToScreen(camera.targetX, camera.targetY, camera.targetZ, camera)!!
            val north = projectWorldPointToScreen(camera.targetX, camera.targetY, camera.targetZ - 20.0, camera)!!
            // Clockwise from the top of the screen, whose y grows downward.
            val seen = Math.toDegrees(atan2((north.x - here.x).toDouble(), (here.y - north.y).toDouble()))
            assertEquals("yaw $yaw", 0.0, apart(seen, policy.needleDegrees(yaw)), 0.1)
            yaw += 12.5
        }
    }

    /** Leaning over as the game does, north stays on the side of the screen the needle points to. */
    @Test
    fun theNeedleIsOnTheRightSide_whenTheCameraLeans() {
        for (pitch in listOf(27.0, 45.0, 60.0)) for (yaw in listOf(-150.0, -90.0, -32.0, 32.0, 90.0, 150.0, 328.0)) {
            val camera = orbit(yaw, pitch)
            val here = projectWorldPointToScreen(camera.targetX, camera.targetY, camera.targetZ, camera)!!
            val north = projectWorldPointToScreen(camera.targetX, camera.targetY, camera.targetZ - 20.0, camera)!!
            val needle = Math.toRadians(policy.needleDegrees(yaw))
            assertEquals("yaw $yaw across", sin(needle) > 0, north.x > here.x)
            if (abs(cos(needle)) > 0.1) assertEquals("yaw $yaw up", cos(needle) > 0, north.y < here.y)
        }
    }

    @Test
    fun theFourWinds() {
        assertEquals("facing north, straight up", 0.0, policy.needleDegrees(0.0), 0.0)
        assertEquals("facing east, north is at the left", -90.0, policy.needleDegrees(90.0), 0.0)
        assertEquals("facing west, at the right", 90.0, policy.needleDegrees(-90.0), 0.0)
        assertEquals("facing south, straight down", 180.0, policy.needleDegrees(180.0), 0.0)
        assertEquals("the map as it opens", 32.0, policy.needleDegrees(-32.0), 0.0)
    }

    /** The small map has north at its top and the fan turned by its heading: the needle turns the other way by as much. */
    @Test
    fun theNeedleAgreesWithTheSmallMapsFan() {
        var yaw = -360.0
        while (yaw <= 720.0) {
            val heading = Math.toDegrees(MiniMapCameraPose.fromOrbit(orbit(yaw))!!.heading)
            assertEquals("yaw $yaw", 0.0, apart(-heading, Map3DCompassState.of(orbit(yaw)).needleDegrees), 1e-9)
            yaw += 15.0
        }
    }

    // MARK: the turn back

    @Test
    fun theTurnBackGoesTheShorterWay() {
        val said = mapOf(350.0 to 10.0, 10.0 to -10.0, -32.0 to 32.0, -350.0 to -10.0, 190.0 to 170.0, 170.0 to -170.0, 0.0 to 0.0, 359.9 to 0.1)
        for ((yaw, delta) in said) assertEquals("$yaw", delta, policy.shortestYawDeltaToNorth(yaw), 1e-9)
        var yaw = -720.0
        while (yaw <= 720.0) {
            val delta = policy.shortestYawDeltaToNorth(yaw)
            assertTrue("$yaw", abs(delta) <= 180.0)
            assertEquals("$yaw", 0.0, policy.normalizeDegrees(yaw + delta), 1e-9)
            yaw += 7.5
        }
    }

    @Test
    fun theTurnBackStartsWhereItIs_onlyComesNearer_andEndsAtZeroExactly() {
        for (yaw in listOf(-350.0, -180.0, -32.0, 0.4, 90.0, 179.0, 181.0, 350.0)) {
            assertEquals(yaw, policy.yawTurningNorth(yaw, 0.0), 0.0)
            assertEquals(yaw, policy.yawTurningNorth(yaw, -0.2), 0.0)
            var off = apart(yaw, 0.0)
            for (step in 1..20) {
                val now = apart(policy.yawTurningNorth(yaw, step / 20.0), 0.0)
                assertTrue("$yaw at $step", now < off)
                off = now
            }
            for (end in listOf(1.0, 1.5)) assertEquals(0.0.toRawBits(), policy.yawTurningNorth(yaw, end).toRawBits())
        }
        assertEquals("iOS's MotionRule.turnNorth", 240L, Map3DCompassPolicy.TURN_NORTH_MILLIS)
    }

    @Test
    fun theDrawnNeedle_goesRoundTheShorterWay_pastSouth() {
        assertEquals(185.0, policy.nearestTurn(175.0, -175.0), 1e-9)
        assertEquals(-185.0, policy.nearestTurn(-175.0, 175.0), 1e-9)
        assertEquals(365.0, policy.nearestTurn(355.0, 5.0), 1e-9)
        assertEquals(20.0, policy.nearestTurn(10.0, 20.0), 1e-9)
        var drawn = 0.0
        for (step in 1..200) {
            val next = policy.nearestTurn(drawn, policy.needleDegrees(-9.0 * step))
            assertEquals("no jump at $step", 9.0, next - drawn, 1e-9)
            drawn = next
        }
    }

    // MARK: when it is there

    @Test
    fun itIsThere_onlyOnTheBare3DMapTurnedFromNorth() {
        for (bits in 0 until 32) {
            fun on(bit: Int) = bits and (1 shl bit) != 0
            val shown = policy.shouldShowCompass(
                mode3D = on(0), isFollowingTrain = on(1), inspectionMode = on(2), facesNorth = on(3), hasBlockingSheet = on(4),
            )
            assertEquals("$bits", bits == 1, shown)
        }
    }

    // MARK: where it stands

    private data class Box(val name: String, val left: Dp, val top: Dp, val right: Dp, val bottom: Dp) {
        fun meets(o: Box) = left < o.right && o.left < right && top < o.bottom && o.top < bottom
    }

    private data class Window(
        val width: Dp, val height: Dp, val scale: Float = 1f, val fold: FoldPostureInfo = FoldPostureInfo(), val rtl: Boolean = false,
    ) {
        val mode = resolveHudLayoutMode(width, height, scale)
    }

    private fun place(w: Window, panel: HudPanel) =
        resolveMap3DCompassPlacement(w.mode, panel, w.width, w.height, w.scale, w.fold, w.rtl)

    private fun compassBox(p: Map3DCompassPlacement) =
        Box("compass", p.startMargin, p.topMargin, p.startMargin + 48.dp, p.topMargin + 48.dp)

    /** What the HUD draws round the map, measured from the start edge, as its layouts place it. */
    private fun hud(w: Window, panel: HudPanel): List<Box> {
        val open = panel != HudPanel.NONE
        val top = topHudReserveDp(w.mode, resolveNarrowTopHudLayout(w.width, w.scale), w.width.value, w.scale).dp
        val out = mutableListOf(
            Box("clock and money", 0.dp, 0.dp, w.width, top),
            Box("place and credit", 0.dp, top, w.width, top + 48.dp),
        )
        when (w.mode) {
            HudLayoutMode.NARROW_BOTTOM_SHEET -> {
                val dock = if (isLargeFontScale(w.scale)) 100.dp else 84.dp
                out += Box("dock", 0.dp, w.height - dock, w.width, w.height)
            }
            HudLayoutMode.PHONE_LANDSCAPE_RAIL -> {
                out += Box("rail", w.width - 60.dp, 56.dp, w.width, w.height)
                val panelWidth = computePhoneLandscapePanelWidth(w.width, w.scale)
                if (open) out += Box("panel", w.width - 68.dp - panelWidth, 56.dp, w.width - 68.dp, w.height)
            }
            HudLayoutMode.TABLET_FOLDABLE_DOCK -> {
                out += Box("dock", 0.dp, w.height - 82.dp, w.width, w.height)
                val panelWidth = computeSidePanelWidth(w.width, w.fold, w.rtl, w.scale)
                val panelTop = computeTabletPanelTopPadding(w.width, w.fold)
                if (open) out += Box("panel", w.width - 14.dp - panelWidth, panelTop, w.width - 14.dp, w.height)
            }
        }
        val small = resolveMiniMap3DPlacement(
            w.mode, panel, hudHidden = false, isFollowingTrain = false, maxWidth = w.width, maxHeight = w.height,
            fontScale = w.scale, foldPosture = w.fold, isRtl = w.rtl,
        )
        if (small.visible) {
            val left = if (small.corner == MiniMap3DCorner.BOTTOM_START) small.horizontalMargin else w.width - small.horizontalMargin - small.longestSide
            val from = if (small.corner == MiniMap3DCorner.TOP_END) small.verticalMargin else w.height - small.verticalMargin - small.longestSide
            out += Box("small map", left, from, left + small.longestSide, from + small.longestSide)
        }
        if (w.fold.isTabletop) out += Box("hinge", 0.dp, w.fold.hingeBoundsTopDp, w.width, w.fold.hingeBoundsBottomDp)
        if (w.fold.isBookMode) {
            val from = if (w.rtl) w.width - w.fold.hingeBoundsRightDp else w.fold.hingeBoundsLeftDp
            val to = if (w.rtl) w.width - w.fold.hingeBoundsLeftDp else w.fold.hingeBoundsRightDp
            out += Box("hinge", from, 0.dp, to, w.height)
        }
        return out
    }

    private fun assertClear(w: Window, panel: HudPanel): Boolean {
        val p = place(w, panel)
        if (!p.visible) return false
        val compass = compassBox(p)
        assertTrue("$w $panel: on the screen", compass.left >= 0.dp && compass.right <= w.width && compass.bottom <= w.height)
        for (other in hud(w, panel)) assertFalse("$w $panel: over the ${other.name}", compass.meets(other))
        return true
    }

    private val panels = listOf(HudPanel.NONE, HudPanel.LINES, HudPanel.NETWORK, HudPanel.SETTINGS)

    @Test
    fun itCoversNothingOfTheHud_inAnyWindowFontScaleAndPanel() {
        var shown = 0
        for (width in 240..1400 step 20) for (height in 240..1400 step 20) for (scale in listOf(1f, 1.3f, 2f)) {
            val w = Window(width.dp, height.dp, scale)
            for (panel in panels) if (assertClear(w, panel)) shown += 1
        }
        assertTrue("$shown", shown > 10_000)
    }

    @Test
    fun itKeepsOffTheFold() {
        for (width in 700..1200 step 50) for (height in 600..1100 step 50) for (panel in panels) for (rtl in listOf(false, true)) {
            val tabletop = FoldPostureInfo(
                isSeparating = true, isTabletop = true, hingeBoundsTopDp = height.dp / 2 - 4.dp, hingeBoundsBottomDp = height.dp / 2 + 4.dp,
            )
            val book = FoldPostureInfo(
                isSeparating = true, isBookMode = true, hingeBoundsLeftDp = width.dp / 2 - 4.dp, hingeBoundsRightDp = width.dp / 2 + 4.dp,
            )
            for (fold in listOf(tabletop, book)) assertTrue("$width x $height $panel", assertClear(Window(width.dp, height.dp, 1f, fold, rtl), panel))
        }
    }

    @Test
    fun onEveryUsualScreen_itIsThere_underThePlaceAndTheCredit() {
        val start = mapOf(
            Window(393.dp, 820.dp) to (12.dp to 168.dp),
            Window(360.dp, 640.dp) to (12.dp to 168.dp),
            Window(393.dp, 820.dp, 1.5f) to (12.dp to 184.dp),
            Window(866.dp, 393.dp) to (12.dp to 116.dp),
            Window(780.dp, 360.dp) to (12.dp to 116.dp),
            Window(1280.dp, 800.dp) to (14.dp to 118.dp),
            Window(800.dp, 1200.dp) to (14.dp to 160.dp),
            Window(720.dp, 760.dp) to (14.dp to 160.dp),
        )
        for ((w, at) in start) assertEquals("$w", Map3DCompassPlacement(true, at.first, at.second), place(w, HudPanel.NONE))
        // A side panel leaves it where it is; the narrow drawer reaches up to the clock.
        for (w in start.keys) assertEquals("$w", w.mode != HudLayoutMode.NARROW_BOTTOM_SHEET, place(w, HudPanel.LINES).visible)
    }

    @Test
    fun aLowWindow_putsItBesideTheSmallMap_andOneWithNoRoomLeavesItOut() {
        // 290 dp high: the small map's 120 dp reach up to 158, into the compass's 116 to 164.
        val low = place(Window(780.dp, 290.dp), HudPanel.NONE)
        assertEquals(Map3DCompassPlacement(true, (12 + 120 + 4).dp, 116.dp), low)
        assertFalse(place(Window(780.dp, 170.dp), HudPanel.NONE).visible)
        assertFalse(place(Window(400.dp, 290.dp), HudPanel.NONE).visible)
    }

    @Test
    fun itIsTheSizeOfTheSmallMapsButton_withAFullTouchTarget() {
        assertEquals(44.dp, MAP_3D_COMPASS_SIZE_DP)
        assertEquals(48.dp, MAP_3D_COMPASS_TOUCH_DP)
    }
}
