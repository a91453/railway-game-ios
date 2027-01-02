package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.cos

/**
 * Decision 1672: the Android port of iOS decision 1648's small-map geometry
 * ([MiniMapProjection], [MiniMapCameraCone], [MiniMapCameraPose]); the cases
 * mirror `Tests/GamePresentationTests/MiniMapTests.swift` with the same numbers.
 */
class MiniMap3DMathTest {
    private val square = MiniMapBounds(0.0, 0.0, 4_000.0, 4_000.0)
    private val squareProjection = MiniMapProjection(square, MiniMapSize(120.0, 120.0))
    private val centre = MiniMapPoint(2_000.0, 2_000.0)

    private fun assertPoint(actual: MiniMapPoint, x: Double, y: Double, label: String, accuracy: Double = 1e-6) {
        assertEquals("$label x", x, actual.x, accuracy)
        assertEquals("$label y", y, actual.y, accuracy)
    }

    private fun assertInside(points: List<MiniMapPoint>, size: MiniMapSize) {
        for (p in points) {
            assertTrue("finite $p", p.x.isFinite() && p.y.isFinite())
            assertTrue("x >= 0: $p", p.x >= -1e-9)
            assertTrue("x <= w: $p", p.x <= size.width + 1e-9)
            assertTrue("y >= 0: $p", p.y >= -1e-9)
            assertTrue("y <= h: $p", p.y <= size.height + 1e-9)
        }
    }

    @Test
    fun cone_pointsNorthEastSouthWest_clockwiseFromNorth() {
        val fov = PI / 3
        val north = squareProjection.cameraCone(centre, 0.0, fov, 1_000.0, arcSegments = 8)!!
        assertPoint(north.apex, 60.0, 60.0, "north apex")
        assertEquals(30.0, north.radius, 1e-6)
        assertEquals(9, north.arcPoints.size)
        assertEquals(10, north.polygon.size)
        assertFalse(north.isApexClamped)
        assertPoint(north.arcPoints[4], 60.0, 30.0, "north mid ray")
        assertPoint(north.arcPoints[0], 45.0, 60 - 30 * cos(PI / 6), "north left edge")
        assertPoint(north.arcPoints[8], 75.0, 60 - 30 * cos(PI / 6), "north right edge")

        val east = squareProjection.cameraCone(centre, PI / 2, fov, 1_000.0, arcSegments = 8)!!
        assertPoint(east.arcPoints[4], 90.0, 60.0, "east mid ray")
        assertPoint(east.arcPoints[0], 60 + 30 * cos(PI / 6), 45.0, "east left edge")
        assertPoint(east.arcPoints[8], 60 + 30 * cos(PI / 6), 75.0, "east right edge")

        val south = squareProjection.cameraCone(centre, PI, fov, 1_000.0, arcSegments = 8)!!
        val southNeg = squareProjection.cameraCone(centre, -PI, fov, 1_000.0, arcSegments = 8)!!
        assertPoint(south.arcPoints[4], 60.0, 90.0, "south mid ray")
        assertPoint(south.arcPoints[0], 75.0, 60 + 30 * cos(PI / 6), "south left edge")
        assertPoint(south.arcPoints[8], 45.0, 60 + 30 * cos(PI / 6), "south right edge")
        assertEquals(PI, south.heading, 1e-9)
        assertEquals(PI, southNeg.heading, 1e-9)
        assertPoint(southNeg.arcPoints[4], 60.0, 90.0, "south (-π) mid ray")

        val west = squareProjection.cameraCone(centre, -PI / 2, fov, 1_000.0, arcSegments = 8)!!
        val westWrapped = squareProjection.cameraCone(centre, 3 * PI / 2, fov, 1_000.0, arcSegments = 8)!!
        assertPoint(west.arcPoints[4], 30.0, 60.0, "west mid ray")
        assertPoint(west.arcPoints[0], 60 - 30 * cos(PI / 6), 75.0, "west left edge")
        assertPoint(west.arcPoints[8], 60 - 30 * cos(PI / 6), 45.0, "west right edge")
        assertEquals(-PI / 2, west.heading, 1e-9)
        assertEquals(-PI / 2, westWrapped.heading, 1e-9)
        assertPoint(westWrapped.arcPoints[4], 30.0, 60.0, "west (3π/2) mid ray")
    }

    @Test
    fun cone_radiusClampsTo14AndToTheSmallMapsSides_andFovTo10To160Degrees() {
        val bounds = MiniMapCameraCone.radiusBounds(squareProjection.size)
        assertEquals(14.0, bounds.start, 0.0)
        assertEquals(minOf(120 * 0.42, 120 * 0.65), bounds.endInclusive, 1e-9)

        val near = squareProjection.cameraCone(centre, 0.0, PI / 3, 10.0)!!
        val zero = squareProjection.cameraCone(centre, 0.0, PI / 3, 0.0)!!
        assertEquals(MiniMapCameraCone.MINIMUM_RADIUS, near.radius, 1e-6)
        assertEquals(MiniMapCameraCone.MINIMUM_RADIUS, zero.radius, 1e-6)
        val mid = squareProjection.cameraCone(centre, 0.0, PI / 3, 1_000.0)!!
        assertEquals(30.0, mid.radius, 1e-6)
        val far = squareProjection.cameraCone(centre, 0.0, PI / 3, 200_000.0)!!
        assertEquals(bounds.endInclusive, far.radius, 1e-6)
        assertTrue(near.radius < mid.radius && mid.radius < far.radius)

        // A long, thin map (Taiwan): the shorter side's 65 % caps the fan.
        val thinRegion = MiniMapBounds(0.0, 0.0, 1_000.0, 10_000.0)
        val thinSize = miniMapSize(thinRegion, 120.0)
        assertEquals(MINI_MAP_SHORTEST_SIDE_DP, thinSize.width, 0.0)
        val thinFar = MiniMapProjection(thinRegion, thinSize)
            .cameraCone(MiniMapPoint(500.0, 5_000.0), 0.0, PI / 3, 500_000.0)!!
        assertEquals(thinSize.width * MiniMapCameraCone.MAXIMUM_SHORTEST_SIDE_SHARE, thinFar.radius, 1e-6)

        assertEquals(MiniMapCameraCone.MINIMUM_FIELD_OF_VIEW, squareProjection.cameraCone(centre, 0.0, 0.01, 1_000.0)!!.fieldOfView, 1e-6)
        assertEquals(MiniMapCameraCone.MAXIMUM_FIELD_OF_VIEW, squareProjection.cameraCone(centre, 0.0, 3.1, 1_000.0)!!.fieldOfView, 1e-6)

        // A map too small for 14: the lower bound follows the upper one down.
        val tiny = MiniMapCameraCone.radiusBounds(MiniMapSize(20.0, 20.0))
        assertEquals(tiny.endInclusive, tiny.start, 0.0)
    }

    @Test
    fun cone_clipsAtTheEdges_clampsAnOutsideApex_andRejectsNaNAndInfinity() {
        val size = squareProjection.size
        val corner = squareProjection.cameraCone(MiniMapPoint(3_800.0, 200.0), PI / 4, PI / 2, 2_000.0)!!
        assertFalse(corner.isApexClamped)
        assertTrue(corner.polygon.size >= 3)
        assertInside(listOf(corner.apex) + corner.arcPoints + corner.polygon, size)

        val outside = squareProjection.cameraCone(MiniMapPoint(-5_000.0, 9_000.0), PI / 4, PI / 3, 1_000.0)!!
        assertTrue(outside.isApexClamped)
        assertPoint(outside.apex, 0.0, 120.0, "clamped apex")
        assertInside(listOf(outside.apex) + outside.arcPoints + outside.polygon, size)

        assertNull(squareProjection.cameraCone(MiniMapPoint(Double.NaN, 2_000.0), 0.0, 1.0, 500.0))
        assertNull(squareProjection.cameraCone(MiniMapPoint(2_000.0, Double.POSITIVE_INFINITY), 0.0, 1.0, 500.0))
        assertNull(squareProjection.cameraCone(centre, Double.NaN, 1.0, 500.0))
        assertNull(squareProjection.cameraCone(centre, Double.NEGATIVE_INFINITY, 1.0, 500.0))
        assertNull(squareProjection.cameraCone(centre, 0.0, Double.NaN, 500.0))
        assertNull(squareProjection.cameraCone(centre, 0.0, 0.0, 500.0))
        assertNull(squareProjection.cameraCone(centre, 0.0, -0.5, 500.0))
        assertNull(squareProjection.cameraCone(centre, 0.0, 1.0, Double.NaN))
        assertNull(squareProjection.cameraCone(centre, 0.0, 1.0, -1.0))
        assertNull(squareProjection.cameraCone(centre, 0.0, 1.0, Double.POSITIVE_INFINITY))
        assertNull(MiniMapProjection(square, MiniMapSize(0.0, 120.0)).cameraCone(centre, 0.0, 1.0, 500.0))

        val fallback = squareProjection.worldPoint(MiniMapPoint(Double.NaN, Double.POSITIVE_INFINITY))
        assertPoint(fallback, 2_000.0, 2_000.0, "non-finite tap goes to the centre")
    }

    @Test
    fun tap_turnsIntoTheWorldPointUnderIt_andAnOutsideTapStopsAtTheEdge() {
        val region = MiniMapBounds(1_000.0, 2_000.0, 9_000.0, 6_000.0)
        val size = miniMapSize(region, 120.0)
        assertEquals(MiniMapSize(120.0, 60.0), size)
        val projection = MiniMapProjection(region, size)

        val jumped = projection.worldPoint(MiniMapPoint(90.0, 15.0))
        assertPoint(jumped, 7_000.0, 3_000.0, "tap")
        val cone = projection.cameraCone(jumped, PI / 2, PI / 3, 1_000.0)!!
        assertPoint(cone.apex, 90.0, 15.0, "apex back at the tap")
        assertFalse(cone.isApexClamped)

        assertPoint(projection.worldPoint(MiniMapPoint(-40.0, 200.0)), region.minX, region.maxY, "outside tap")
    }

    @Test
    fun sutherlandHodgman_keepsAnInsidePolygon_andCutsOneCrossingAnEdge() {
        val size = MiniMapSize(10.0, 10.0)
        val inside = listOf(MiniMapPoint(1.0, 1.0), MiniMapPoint(9.0, 1.0), MiniMapPoint(5.0, 9.0))
        assertEquals(inside, clipPolygonToRect(inside, size))

        val crossing = listOf(MiniMapPoint(5.0, 5.0), MiniMapPoint(15.0, 5.0), MiniMapPoint(15.0, 8.0), MiniMapPoint(5.0, 8.0))
        val clipped = clipPolygonToRect(crossing, size)
        assertInside(clipped, size)
        assertTrue(clipped.contains(MiniMapPoint(10.0, 5.0)))
        assertTrue(clipped.contains(MiniMapPoint(10.0, 8.0)))
        assertTrue(clipPolygonToRect(listOf(MiniMapPoint(20.0, 20.0), MiniMapPoint(30.0, 20.0), MiniMapPoint(25.0, 30.0)), size).isEmpty())
        assertTrue(clipPolygonToRect(emptyList(), size).isEmpty())
    }

    @Test
    fun heading_normalizesInto_minusPiExclusive_toPiInclusive() {
        assertEquals(0.0, MiniMapCameraCone.normalizeHeading(0.0), 0.0)
        assertTrue("-0 comes back as +0", 1.0 / MiniMapCameraCone.normalizeHeading(-0.0) > 0)
        assertEquals(0.0, MiniMapCameraCone.normalizeHeading(2 * PI), 1e-12)
        assertEquals(PI, MiniMapCameraCone.normalizeHeading(PI), 0.0)
        assertEquals(PI, MiniMapCameraCone.normalizeHeading(-PI), 0.0)
        assertEquals(-PI / 2, MiniMapCameraCone.normalizeHeading(7 * PI / 2), 1e-12)
        assertEquals(PI / 4, MiniMapCameraCone.normalizeHeading(-7 * PI / 4), 1e-12)
    }

    @Test
    fun pose_fromTheOrbitCamera_headingIsYaw_spanGrowsWithDistance_andBadValuesGiveNull() {
        val orbit = CameraOrbitalState(
            targetX = 195.0, targetY = 24.0, targetZ = 125.0,
            yawDeg = 90.0, pitchDeg = 27.0, distance = 580.0,
            viewportWidth = 1600, viewportHeight = 900,
        )
        val pose = MiniMapCameraPose.fromOrbit(orbit)!!
        assertPoint(pose.position, 195.0, 125.0, "ground target")
        assertEquals(PI / 2, pose.heading, 1e-12)
        // 42° tall at 16:9 is about 69.5° wide.
        assertEquals(2 * kotlin.math.atan(kotlin.math.tan(Math.toRadians(21.0)) * 1600.0 / 900.0), pose.horizontalFieldOfView, 1e-12)
        assertTrue(pose.viewRadiusWorld > 0)

        val further = MiniMapCameraPose.fromOrbit(orbit.copy(distance = 1_160.0))!!
        assertEquals(pose.viewRadiusWorld * 2, further.viewRadiusWorld, 1e-6)

        // Straight down (pitch 90°): the span is the view's own width on the ground.
        val down = MiniMapCameraPose.fromOrbit(orbit.copy(pitchDeg = 90.0, viewportWidth = 900))!!
        assertEquals(2 * 580.0 * kotlin.math.tan(Math.toRadians(21.0)), down.viewRadiusWorld, 1e-6)

        // The orbit camera's eye sits behind the target: yaw -90° looks west.
        assertEquals(-PI / 2, MiniMapCameraPose.fromOrbit(orbit.copy(yawDeg = -90.0))!!.heading, 1e-12)
        assertEquals(PI / 2, MiniMapCameraPose.fromOrbit(orbit.copy(yawDeg = 450.0))!!.heading, 1e-12)

        assertNull(MiniMapCameraPose.fromOrbit(orbit.copy(targetX = Double.NaN)))
        assertNull(MiniMapCameraPose.fromOrbit(orbit.copy(yawDeg = Double.POSITIVE_INFINITY)))
        assertNull(MiniMapCameraPose.fromOrbit(orbit.copy(distance = 0.0)))
        assertNull(MiniMapCameraPose.fromOrbit(orbit.copy(distance = Double.NaN)))
        // A zero viewport counts as 1×1 instead of dividing by zero.
        assertNotNull(MiniMapCameraPose.fromOrbit(orbit.copy(viewportWidth = 0, viewportHeight = 0)))
    }

    @Test
    fun content_readsTrackPiecesThroughAFitToTheStations_andSkipsDepotsAndBadRows() {
        // Scene metres = (lon − 121) × 100 000 east, (25 − lat) × 110 000 south.
        fun station(lon: Double, lat: Double, depot: Boolean = false) = StationPlace(
            name = "s", longitude = lon, latitude = lat, isDepot = depot,
            sceneX = ((lon - 121.0) * 100_000).toFloat(), sceneZ = ((25.0 - lat) * 110_000).toFloat(),
        )
        val stations = listOf(station(121.0, 25.0), station(121.02, 24.99), station(121.01, 24.98, depot = true))
        val fit = LonLatToScene.fit(stations)!!
        assertPoint(fit.project(121.03, 24.97), 3_000.0, 3_300.0, "fitted", accuracy = 0.5)

        val tracks = doubleArrayOf(
            2.0, 121.0, 25.0, 121.02, 24.99,
            1.0, 121.0, 25.0, // one point: not a line
            3.0, 121.0, 25.0, Double.NaN, 24.99, 121.01, 24.98, // the NaN point is dropped, two are left
        )
        val content = MiniMap3DContent.from(tracks, stations)!!
        assertEquals(2, content.tracks.size)
        assertEquals(4, content.tracks[1].size)
        assertEquals(2, content.stations.size)
        assertTrue(content.hasContent)
        assertTrue(content.region.minX < 0 && content.region.maxX > 2_000)

        // A truncated array stops instead of reading past its end.
        assertEquals(0, MiniMap3DContent.from(doubleArrayOf(5.0, 121.0, 25.0), stations)!!.tracks.size)
        // No scene positions read (all zero): no fit, stations only.
        val flat = stations.map { StationPlace(it.name, it.longitude, it.latitude, it.isDepot) }
        assertNull(LonLatToScene.fit(flat))
        assertEquals(0, MiniMap3DContent.from(tracks, flat)!!.tracks.size)
        assertNull(MiniMap3DContent.from(DoubleArray(0), emptyList()))
    }

    @Test
    fun bounds_padTheContent_andKeepAMinimumSpan() {
        val one = MiniMapBounds.enclosing(listOf(MiniMapPoint(100.0, 200.0)))!!
        assertEquals(MiniMapBounds.MINIMUM_SPAN * (1 + 2 * MiniMapBounds.CONTENT_MARGIN_FRACTION), one.width, 1e-9)
        assertEquals(100.0, (one.minX + one.maxX) / 2, 1e-9)
        assertNull(MiniMapBounds.enclosing(listOf(MiniMapPoint(Double.NaN, 1.0))))
        val wide = MiniMapBounds.enclosing(listOf(MiniMapPoint(0.0, 0.0), MiniMapPoint(10_000.0, 100.0)))!!
        assertEquals(10_000 * 1.12, wide.width, 1e-6)
        assertEquals(600 * 1.12, wide.height, 1e-6)
    }

    @Test
    fun placement_avoidsTheDockTheSideCardTheRailAndTheHinge() {
        // Tablet, nothing open: trailing, above the 82 dp dock.
        val tablet = resolveMiniMap3DPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, false, false, 1280.dp, 800.dp)
        assertTrue(tablet.visible)
        assertEquals(MiniMap3DCorner.BOTTOM_END, tablet.corner)
        assertEquals(82.dp, tablet.verticalMargin)
        assertEquals(168.dp, tablet.longestSide)
        // Side card open on the trailing edge: the small map moves to the leading corner.
        val tabletPanel = resolveMiniMap3DPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.LINES, false, false, 1280.dp, 800.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_START, tabletPanel.corner)
        // Tabletop: top half, below the top HUD, above the hinge.
        val tabletop = resolveMiniMap3DPlacement(
            HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, false, false, 1024.dp, 768.dp,
            foldPosture = FoldPostureInfo(isSeparating = true, isTabletop = true, hingeBoundsTopDp = 380.dp, hingeBoundsBottomDp = 388.dp),
        )
        assertEquals(MiniMap3DCorner.TOP_END, tabletop.corner)
        assertTrue(tabletop.verticalMargin + tabletop.longestSide <= 380.dp)
        // Book posture: no wider than the pane it sits in.
        val book = resolveMiniMap3DPlacement(
            HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, false, false, 800.dp, 700.dp,
            foldPosture = FoldPostureInfo(isSeparating = true, isBookMode = true, hingeBoundsLeftDp = 700.dp, hingeBoundsRightDp = 710.dp),
        )
        assertFalse("a 90 dp trailing pane minus margins is too narrow", book.visible)
        val bookWide = resolveMiniMap3DPlacement(
            HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, false, false, 800.dp, 700.dp,
            foldPosture = FoldPostureInfo(isSeparating = true, isBookMode = true, hingeBoundsLeftDp = 395.dp, hingeBoundsRightDp = 405.dp),
        )
        assertTrue(bookWide.visible)
        assertTrue("stays in the trailing pane", bookWide.longestSide <= 800.dp - 405.dp - 28.dp)

        // Phone landscape: leading bottom, clear of the trailing rail.
        val rail = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, false, 866.dp, 393.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_START, rail.corner)
        assertEquals(120.dp, rail.longestSide)

        // Narrow: above the dock; gone while the bottom drawer is open.
        val narrow = resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NONE, false, false, 393.dp, 866.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_END, narrow.corner)
        assertEquals(84.dp, narrow.verticalMargin)
        assertFalse(resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.STATIONS, false, false, 393.dp, 866.dp).visible)
        assertEquals(100.dp, resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NONE, false, false, 393.dp, 866.dp, fontScale = 1.5f).verticalMargin)

        // With the HUD hidden (as iOS): not shown.
        assertFalse(resolveMiniMap3DPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, true, false, 1280.dp, 800.dp).visible)
        // Too short a window for a 96 dp map: not shown.
        assertFalse(resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NONE, false, false, 400.dp, 250.dp).visible)
        // Every shown map is at least 96 dp and has room for the 44 dp button.
        for (p in listOf(tablet, tabletPanel, tabletop, rail, narrow)) {
            assertTrue(p.longestSide >= MINI_MAP_3D_MIN_LONGEST_SIDE_DP)
            assertTrue(p.longestSide >= MINI_MAP_3D_BUTTON_SIZE_DP)
        }
    }

    // Decision 1838: the small map stays, collapsed, while a train is followed.

    private data class FollowWindow(val mode: HudLayoutMode, val width: Dp, val height: Dp)

    private val followWindows = listOf(
        FollowWindow(HudLayoutMode.NARROW_BOTTOM_SHEET, 393.dp, 866.dp),
        FollowWindow(HudLayoutMode.NARROW_BOTTOM_SHEET, 320.dp, 640.dp),
        FollowWindow(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 866.dp, 393.dp),
        FollowWindow(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 720.dp, 340.dp),
        FollowWindow(HudLayoutMode.TABLET_FOLDABLE_DOCK, 1280.dp, 800.dp),
        FollowWindow(HudLayoutMode.TABLET_FOLDABLE_DOCK, 700.dp, 840.dp),
    )

    @Test
    fun following_keepsA48dpButton_andHidesWithTheHud() {
        assertTrue(MINI_MAP_3D_BUTTON_TOUCH_DP >= 48.dp)
        for (w in followWindows) for (scale in listOf(1f, 1.5f, 2f)) {
            val shown = resolveMiniMap3DPlacement(w.mode, HudPanel.NONE, false, true, w.width, w.height, fontScale = scale)
            assertTrue("$w at $scale", shown.visible)
            // The whole touch target is on the screen, and the open map has room too.
            assertTrue("$w", shown.horizontalMargin >= 0.dp && shown.horizontalMargin + MINI_MAP_3D_BUTTON_TOUCH_DP <= w.width)
            assertTrue("$w", shown.verticalMargin >= 0.dp && shown.verticalMargin + MINI_MAP_3D_BUTTON_TOUCH_DP <= w.height)
            assertTrue("$w", shown.longestSide >= MINI_MAP_3D_MIN_LONGEST_SIDE_DP)
            assertTrue("$w", shown.verticalMargin + shown.longestSide <= w.height)
            for (panel in listOf(HudPanel.NONE, HudPanel.LINES)) for (following in listOf(true, false)) {
                val hidden = resolveMiniMap3DPlacement(w.mode, panel, true, following, w.width, w.height, fontScale = scale)
                assertFalse("$w $panel following=$following", hidden.visible)
            }
        }
    }

    @Test
    fun following_startsCollapsed_andLeavesTheKeptChoiceAlone() {
        assertFalse(miniMap3DExpanded(isFollowingTrain = true, saved = true, openedWhileFollowing = false))
        assertTrue(miniMap3DExpanded(isFollowingTrain = true, saved = false, openedWhileFollowing = true))
        assertTrue(miniMap3DExpanded(isFollowingTrain = false, saved = true, openedWhileFollowing = false))
        assertFalse(miniMap3DExpanded(isFollowingTrain = false, saved = false, openedWhileFollowing = true))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("if (!isFollowingTrain) miniMapOpenedWhileFollowing = false"))
        assertTrue(screen.contains("if (isFollowingTrain) miniMapOpenedWhileFollowing = expanded else setMiniMap3DExpanded(expanded)"))
        assertTrue(screen.contains("lookOnly = isFollowingTrain"))
        // The button is drawn by the tile that never answers a finger in less than 48 dp.
        val overlay = StringsAndWiringTestSources.source("ui/components/MiniMap3DOverlay.kt")
        assertTrue(overlay.contains("tileSize = MINI_MAP_3D_BUTTON_SIZE_DP"))
    }

    /** Decision 2607: the two buttons of the collapsed small map keep to the place of the open one. */
    @Test
    fun theWholeNetworksButton_saysSoWhereThereIsRoom() {
        assertTrue(MINI_MAP_3D_MIN_LONGEST_SIDE_DP >= MINI_MAP_3D_BUTTON_TOUCH_DP * 2)
        assertTrue("a phone on its side", networkButtonShowsWord(120.dp, 1f))
        assertTrue("a phone upright, a tablet", networkButtonShowsWord(132.dp, 1f) && networkButtonShowsWord(168.dp, 1.3f))
        assertFalse(networkButtonShowsWord(MINI_MAP_3D_MIN_LONGEST_SIDE_DP, 1f))
        assertFalse(networkButtonShowsWord(120.dp, 1.3f))
        assertFalse(networkButtonShowsWord(168.dp, 2.2f))
    }

    @Test
    fun following_keepsOffTheTrainCard() {
        assertEquals(120.dp, followCardReserve(1f))
        assertTrue(followCardReserve(2f) > followCardReserve(1f))
        // Narrow: the card fills the width over the dock, so the map goes above it.
        val still = resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NONE, false, false, 393.dp, 866.dp)
        val narrow = resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NONE, false, true, 393.dp, 866.dp)
        assertEquals(still.corner, narrow.corner)
        assertTrue(narrow.verticalMargin >= still.verticalMargin + followCardReserve(1f))
        // The bottom drawer still covers the place it would stand in.
        assertFalse(resolveMiniMap3DPlacement(HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.LINES, false, true, 393.dp, 866.dp).visible)

        // Phone landscape: beside the card (12 dp in, at most 304 dp wide).
        val rail = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, true, 866.dp, 393.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_START, rail.corner)
        assertTrue(rail.horizontalMargin >= 12.dp + FOLLOW_CARD_MAX_WIDTH_DP)
        assertTrue(rail.horizontalMargin + rail.longestSide <= 866.dp - 76.dp)
        // With a panel open and no room beside the card: above it.
        val railPanel = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.LINES, false, true, 740.dp, 393.dp)
        assertTrue(railPanel.visible)
        assertEquals(12.dp, railPanel.horizontalMargin)
        assertTrue(railPanel.verticalMargin >= 12.dp + followCardReserve(1f))
        assertTrue(railPanel.verticalMargin + railPanel.longestSide <= 393.dp - 56.dp)

        // Tablet: the card is leading and the map trailing; with a side card open both lead, map above.
        val tablet = resolveMiniMap3DPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.NONE, false, true, 700.dp, 840.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_END, tablet.corner)
        assertTrue(700.dp - tablet.horizontalMargin - tablet.longestSide >= 14.dp + 280.dp)
        val tabletPanel = resolveMiniMap3DPlacement(HudLayoutMode.TABLET_FOLDABLE_DOCK, HudPanel.LINES, false, true, 1280.dp, 800.dp)
        assertEquals(MiniMap3DCorner.BOTTOM_START, tabletPanel.corner)
        assertTrue(tabletPanel.verticalMargin >= 12.dp + followCardReserve(1f))
    }

    // Decision 1708: line colours and the small map over the 2D map.

    private fun summary(
        index: Int,
        id: Long,
        name: String,
        colorRgb: Int,
        stopCount: Int,
        isRing: Boolean = false,
    ) = LineSummary(
        index = index, id = id, name = name, code = "", colorRgb = colorRgb,
        isRing = isRing, isFreight = false, isHighSpeed = false, hasRuns = true, isOpenNow = true,
        stopCount = stopCount, assignedTrains = 0, activeTrains = 0, lateTrains = 0, maxLatenessSeconds = 0,
        headwayMinutes = 0, currentRiders = 0, waitingAlongLine = 0, todayBoardings = 0, todayRevenueCents = 0,
        todayCostCents = 0, yesterdayBoardings = 0, yesterdayRevenueCents = 0, yesterdayCostCents = 0,
        recordedPunctualityPermille = -1, runCount = 0, serviceLevel = ServiceLevelKind.PEAK,
    )

    private fun detail(line: LineSummary, stations: List<Int>) = LineDetail(
        summary = line,
        stops = stations.mapIndexed { order, station -> LineStopDetail(order, station, 0, 0, 0, 0, 0) },
    )

    private val linePlaces = listOf(
        StationPlace("A", 121.0, 25.0, false, sceneX = 0f, sceneZ = 0f, index = 0),
        StationPlace("B", 121.01, 25.0, false, sceneX = 1_000f, sceneZ = 0f, index = 1),
        StationPlace("C", 121.01, 24.99, false, sceneX = 1_000f, sceneZ = 1_100f, index = 2),
        StationPlace("D", 121.0, 24.99, false, sceneX = 0f, sceneZ = 1_100f, index = 3),
        StationPlace("X", 121.0, 24.98, false, sceneX = Float.NaN, sceneZ = 0f, index = 4),
    )

    @Test
    fun linePaths_followTheStopsInLineOrder_keepColours_andSkipWhatIsUnknown() {
        val red = summary(index = 1, id = 11, name = "Red", colorRgb = 0xE3002C, stopCount = 3)
        val blue = summary(index = 0, id = 10, name = "Blue", colorRgb = 0x0070BD, stopCount = 2)
        val ring = summary(index = 2, id = 12, name = "Ring", colorRgb = -1, stopCount = 4, isRing = true)
        val unseen = summary(index = 3, id = 13, name = "Unseen", colorRgb = 0x008659, stopCount = 2)
        var known = emptyMap<Long, MiniMapLineStops>()
        known = withMiniMapLineStops(known, detail(red, listOf(0, 1, 2)))
        known = withMiniMapLineStops(known, detail(blue, listOf(3, 2)))
        known = withMiniMapLineStops(known, detail(ring, listOf(0, 1, 2, 3)))
        // The same card read again (1 Hz) gives back the very same map.
        assertTrue(known === withMiniMapLineStops(known, detail(red, listOf(0, 1, 2))))

        val paths = buildMiniMapLinePaths(listOf(red, unseen, ring, blue), known, linePlaces)
        assertEquals(listOf(0, 1, 2), paths.map { it.lineIndex })
        assertEquals(0x0070BD, paths[0].colorRgb)
        assertEquals(0xE3002C, paths[1].colorRgb)
        assertNull("a line with no colour of its own", paths[2].colorRgb)
        assertEquals(listOf(MiniMapPoint(0.0, 1_100.0), MiniMapPoint(1_000.0, 1_100.0)), paths[0].points)
        assertEquals(MiniMapPoint(1_000.0, 1_100.0), paths[1].points.last())
        // The ring is closed back to its first station.
        assertEquals(5, paths[2].points.size)
        assertEquals(paths[2].points.first(), paths[2].points.last())
        // The same input in another order draws the same.
        assertEquals(paths, buildMiniMapLinePaths(listOf(blue, ring, red, unseen), known, linePlaces.reversed()))

        // Nothing known, or no lines: nothing drawn over the track.
        assertTrue(buildMiniMapLinePaths(listOf(red, blue), emptyMap(), linePlaces).isEmpty())
        assertTrue(buildMiniMapLinePaths(emptyList(), known, linePlaces).isEmpty())
        // Stops read for another world's line of the same id (another name or stop count) are not used.
        assertTrue(buildMiniMapLinePaths(listOf(red.copy(name = "Other")), known, linePlaces).isEmpty())
        assertTrue(buildMiniMapLinePaths(listOf(red.copy(stopCount = 4)), known, linePlaces).isEmpty())
    }

    @Test
    fun linePaths_skipMissingAndNonFiniteStations_andRepeatedStops() {
        val line = summary(index = 0, id = 1, name = "L", colorRgb = 0x123456, stopCount = 5)
        val known = withMiniMapLineStops(emptyMap(), detail(line, listOf(0, 4, 99, 0, 1)))
        val path = buildMiniMapLinePaths(listOf(line), known, linePlaces).single()
        // Station 4 has a NaN point, 99 does not exist, the second 0 repeats the first.
        assertEquals(listOf(MiniMapPoint(0.0, 0.0), MiniMapPoint(1_000.0, 0.0)), path.points)

        // Fewer than two usable stations: no route.
        val short = summary(index = 0, id = 2, name = "S", colorRgb = 0x123456, stopCount = 3)
        val shortKnown = withMiniMapLineStops(emptyMap(), detail(short, listOf(4, 99, 1)))
        assertTrue(buildMiniMapLinePaths(listOf(short), shortKnown, linePlaces).isEmpty())

        // Stops are kept in stop order even when the card listed them otherwise.
        val shuffled = LineDetail(
            summary = line,
            stops = listOf(
                LineStopDetail(1, 1, 0, 0, 0, 0, 0),
                LineStopDetail(0, 3, 0, 0, 0, 0, 0),
            ),
        )
        assertEquals(listOf(3, 1), withMiniMapLineStops(emptyMap(), shuffled)[1L]!!.stationIndices)
    }

    @Test
    fun lineDisplayColour_keepsClearColours_andLiftsFaintOnes() {
        // A clear red stands out on both grounds and is kept.
        assertEquals(0xE3002C, miniMapLineDisplayRgb(0xE3002C, darkBackground = true))
        assertEquals(0xE3002C, miniMapLineDisplayRgb(0xE3002C, darkBackground = false))
        // Navy at night is lightened, pale yellow by day is darkened, each enough to stand out.
        val navyAtNight = miniMapLineDisplayRgb(0x101040, darkBackground = true)
        assertTrue(relativeLuminance(navyAtNight) > relativeLuminance(0x101040))
        assertTrue((relativeLuminance(navyAtNight) + 0.05) / (0.015 + 0.05) >= MINI_MAP_LINE_MIN_CONTRAST)
        val paleByDay = miniMapLineDisplayRgb(0xFFF5A0, darkBackground = false)
        assertTrue(relativeLuminance(paleByDay) < relativeLuminance(0xFFF5A0))
        assertTrue((0.9 + 0.05) / (relativeLuminance(paleByDay) + 0.05) >= MINI_MAP_LINE_MIN_CONTRAST)
        // Only the colour bits are read.
        assertEquals(0xE3002C, miniMapLineDisplayRgb(0x7FE3002C, darkBackground = true))
        // Black at night still ends up visible.
        val blackAtNight = miniMapLineDisplayRgb(0x000000, darkBackground = true)
        assertTrue((relativeLuminance(blackAtNight) + 0.05) / (0.015 + 0.05) >= MINI_MAP_LINE_MIN_CONTRAST)
    }

    private val lonLat = LonLatToScene(a = 100_000.0, b = -12_100_000.0, c = -110_000.0, d = 2_750_000.0)

    @Test
    fun lonLat_unprojectsWhatItProjects() {
        for ((lon, lat) in listOf(121.0 to 25.0, 121.5 to 24.0, 120.25 to 22.6)) {
            val back = lonLat.unproject(lonLat.project(lon, lat))!!
            assertEquals(lon, back.longitude, 1e-9)
            assertEquals(lat, back.latitude, 1e-9)
        }
        assertNull(lonLat.unproject(MiniMapPoint(Double.NaN, 0.0)))
        assertNull(lonLat.unproject(MiniMapPoint(0.0, Double.POSITIVE_INFINITY)))
        assertNull(lonLat.copy(a = 0.0).unproject(MiniMapPoint(0.0, 0.0)))
        assertNull(lonLat.copy(c = Double.NaN).unproject(MiniMapPoint(0.0, 0.0)))
    }

    @Test
    fun viewport2D_roundTripsThroughTheSmallMap_andTapsOutsideGoToTheEdge() {
        // The region 121.00–121.04 E, 24.96–25.00 N: 4 000 × 4 400 m.
        val region = MiniMapBounds(0.0, 0.0, 4_000.0, 4_400.0)
        val projection = MiniMapProjection(region, miniMapSize(region, 132.0))
        val viewport = MiniMap2DViewport(24.98, 121.02, 0.005, 0.01)
        val box = projection.viewportBox(viewport, lonLat)!!
        // 0.02° × 100 000 m × scale wide, 0.01° × 110 000 m × scale tall, centred.
        assertEquals(2_000.0 * projection.scale, box.width, 1e-6)
        assertEquals(1_100.0 * projection.scale, box.height, 1e-6)
        assertFalse(box.isClamped)
        assertPoint(box.center, (box.left + box.right) / 2, (box.top + box.bottom) / 2, "centre", 1e-6)

        // The box's centre goes back to the 2D map's centre.
        val back = projection.latLonAt(box.center, lonLat)!!
        assertEquals(121.02, back.longitude, 1e-9)
        assertEquals(24.98, back.latitude, 1e-9)
        // Every point of the small map round-trips: tap → place → small map.
        for (p in listOf(MiniMapPoint(10.0, 10.0), MiniMapPoint(60.0, 100.0), MiniMapPoint(110.0, 130.0))) {
            val place = projection.latLonAt(p, lonLat)!!
            val again = projection.screenPoint(lonLat.project(place.longitude, place.latitude))
            assertPoint(again, p.x, p.y, "round trip", 1e-6)
        }
        // A tap beside the map goes to the region's nearest edge.
        val beside = projection.latLonAt(MiniMapPoint(-50.0, -50.0), lonLat)!!
        assertEquals(121.0, beside.longitude, 1e-9)
        assertEquals(25.0, beside.latitude, 1e-9)
        assertNull(projection.latLonAt(MiniMapPoint(1.0, 1.0), lonLat.copy(a = 0.0)))
    }

    @Test
    fun viewport2D_isClippedWidenedAndGuarded() {
        val region = MiniMapBounds(0.0, 0.0, 4_000.0, 4_400.0)
        val projection = MiniMapProjection(region, miniMapSize(region, 132.0))
        val size = projection.size
        // Zoomed far out: the box is the whole small map, marked clamped.
        val wide = projection.viewportBox(MiniMap2DViewport(24.98, 121.02, 5.0, 5.0), lonLat)!!
        assertTrue(wide.isClamped)
        assertEquals(0.0, wide.left, 1e-9); assertEquals(size.width, wide.right, 1e-9)
        assertEquals(0.0, wide.top, 1e-9); assertEquals(size.height, wide.bottom, 1e-9)
        // Zoomed far in: still drawn at the smallest size, round its centre.
        val tiny = projection.viewportBox(MiniMap2DViewport(24.98, 121.02, 0.0, 0.0), lonLat)!!
        assertEquals(MiniMapViewportBox.MINIMUM_SIDE_DP, tiny.width, 1e-9)
        assertEquals(MiniMapViewportBox.MINIMUM_SIDE_DP, tiny.height, 1e-9)
        assertEquals(tiny.center.x, (tiny.left + tiny.right) / 2, 1e-9)
        // Looking at somewhere off the small map: the box and the dot stay inside, at the edge.
        val away = projection.viewportBox(MiniMap2DViewport(20.0, 130.0, 0.01, 0.01), lonLat)!!
        assertTrue(away.isClamped)
        assertTrue(away.left >= 0.0 && away.right <= size.width && away.top >= 0.0 && away.bottom <= size.height)
        assertEquals(size.width, away.center.x, 1e-9)
        assertEquals(size.height, away.center.y, 1e-9)
        assertEquals(MiniMapViewportBox.MINIMUM_SIDE_DP, away.width, 1e-9)
        // Non-finite or negative input: nothing drawn.
        assertNull(projection.viewportBox(MiniMap2DViewport(Double.NaN, 121.0, 0.01, 0.01), lonLat))
        assertNull(projection.viewportBox(MiniMap2DViewport(25.0, Double.POSITIVE_INFINITY, 0.01, 0.01), lonLat))
        assertNull(projection.viewportBox(MiniMap2DViewport(25.0, 121.0, -0.01, 0.01), lonLat))
        assertNull(projection.viewportBox(MiniMap2DViewport(25.0, 121.0, 0.01, 0.01), lonLat.copy(b = Double.NaN)))
        assertNull(MiniMapProjection(region, MiniMapSize(0.0, 0.0)).viewportBox(MiniMap2DViewport(25.0, 121.0, 0.01, 0.01), lonLat))
    }

    @Test
    fun viewport2D_fromBounds_readsTheVisibleArea() {
        val v = MiniMap2DViewport.fromBounds(south = 24.9, west = 121.4, north = 25.1, east = 121.6)!!
        assertEquals(25.0, v.centerLatitude, 1e-9)
        assertEquals(121.5, v.centerLongitude, 1e-9)
        assertEquals(0.1, v.halfSpanLatitude, 1e-9)
        assertEquals(0.1, v.halfSpanLongitude, 1e-9)
        // Across the date line.
        val dateLine = MiniMap2DViewport.fromBounds(south = -1.0, west = 179.0, north = 1.0, east = -179.0)!!
        assertEquals(180.0, dateLine.centerLongitude, 1e-9)
        assertEquals(1.0, dateLine.halfSpanLongitude, 1e-9)
        assertNull(MiniMap2DViewport.fromBounds(Double.NaN, 121.0, 25.0, 122.0))
        assertNull(MiniMap2DViewport.fromBounds(25.0, 121.0, 24.0, 122.0))
    }

    @Test
    fun content_keepsItsLonLatFit_forThe2DMap() {
        val content = MiniMap3DContent.from(doubleArrayOf(2.0, 121.0, 25.0, 121.01, 24.99), linePlaces.take(4))!!
        val fit = content.lonLat!!
        assertPoint(fit.project(121.01, 24.99), 1_000.0, 1_100.0, "fit", accuracy = 0.5)
        val flat = linePlaces.take(4).map { StationPlace(it.name, it.longitude, it.latitude, it.isDepot, index = it.index) }
        assertNull(MiniMap3DContent.from(DoubleArray(0), flat)!!.lonLat)
    }

    @Test
    fun placement_over2D_staysAboveTheBaseMapLogo() {
        val rail3D = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, false, 866.dp, 393.dp)
        val rail2D = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, false, 866.dp, 393.dp, map2D = true)
        assertEquals(MiniMap3DCorner.BOTTOM_START, rail2D.corner)
        assertEquals(rail3D.verticalMargin + MINI_MAP_2D_BOTTOM_START_RESERVE_DP, rail2D.verticalMargin)
        assertEquals(120.dp, rail2D.longestSide)
        // A short window takes the reserve off the map's height, not off the logo.
        val short2D = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, false, 700.dp, 200.dp, map2D = true)
        assertTrue(!short2D.visible || short2D.verticalMargin + short2D.longestSide <= 200.dp - 56.dp - 8.dp)
        // The other layouts are already above the dock: unchanged.
        for (mode in listOf(HudLayoutMode.NARROW_BOTTOM_SHEET, HudLayoutMode.TABLET_FOLDABLE_DOCK)) {
            val w = if (mode == HudLayoutMode.NARROW_BOTTOM_SHEET) 393.dp else 1280.dp
            val h = if (mode == HudLayoutMode.NARROW_BOTTOM_SHEET) 866.dp else 800.dp
            assertEquals(
                resolveMiniMap3DPlacement(mode, HudPanel.NONE, false, false, w, h),
                resolveMiniMap3DPlacement(mode, HudPanel.NONE, false, false, w, h, map2D = true),
            )
        }
    }
}
