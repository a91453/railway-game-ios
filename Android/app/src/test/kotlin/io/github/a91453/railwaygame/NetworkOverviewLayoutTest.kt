package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1842: the network overview's three sizes, what a tap does, its land, and the small map's two buttons. */
class NetworkOverviewLayoutTest {
    private fun layout(
        width: Dp,
        height: Dp,
        full: Boolean = false,
        panel: HudPanel = HudPanel.NETWORK,
        fontScale: Float = 1f,
        fold: FoldPostureInfo = FoldPostureInfo(),
    ) = resolveNetworkOverviewLayout(resolveHudLayoutMode(width, height, fontScale), panel, full, width, height, fontScale, fold)

    @Test
    fun aNarrowWindowGoesFromTheCornerToHalfToFull_andOthersUseTheirOneSideCard() {
        assertEquals(NetworkOverviewStage.CORNER, layout(393.dp, 851.dp, panel = HudPanel.NONE).stage)
        assertEquals(NetworkOverviewStage.CORNER, layout(393.dp, 851.dp, full = true, panel = HudPanel.LINES).stage)
        val half = layout(393.dp, 851.dp)
        val full = layout(393.dp, 851.dp, full = true)
        assertEquals(NetworkOverviewStage.HALF, half.stage)
        assertEquals(NetworkOverviewStage.FULL, full.stage)
        assertTrue(half.canResize && full.canResize)
        assertTrue(full.bodyHeight > half.bodyHeight)

        for ((width, height) in listOf(800.dp to 360.dp, 1280.dp to 800.dp)) {
            val side = layout(width, height, full = true)
            assertEquals("$width: one size", NetworkOverviewStage.HALF, side.stage)
            assertFalse(side.canResize)
        }
        // Half-open like a laptop it stays under the hinge.
        val laptop = FoldPostureInfo(isTabletop = true, hingeBoundsTopDp = 420.dp, hingeBoundsBottomDp = 430.dp)
        assertEquals(NetworkOverviewStage.HALF, layout(393.dp, 851.dp, full = true, fold = laptop).stage)
    }

    @Test
    fun theMapFitsItsCard_atEveryFontScale() {
        for ((width, height) in listOf(320.dp to 640.dp, 393.dp to 851.dp, 600.dp to 960.dp, 800.dp to 360.dp, 1280.dp to 800.dp)) {
            for (fontScale in listOf(1f, 1.3f, 2f)) for (full in listOf(false, true)) {
                val shown = layout(width, height, full, fontScale = fontScale)
                val card = when {
                    shown.stage == NetworkOverviewStage.FULL -> height - 20.dp
                    else -> when (resolveHudLayoutMode(width, height, fontScale)) {
                        HudLayoutMode.NARROW_BOTTOM_SHEET -> computeNarrowDrawerMaxHeight(width, height, fontScale)
                        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelMaxHeight(height)
                        HudLayoutMode.TABLET_FOLDABLE_DOCK -> computeTabletPanelMaxHeight(width, height)
                    }
                }
                val place = "$width x $height at $fontScale, full $full"
                assertTrue(place, shown.bodyHeight >= NETWORK_OVERVIEW_MIN_BODY_DP)
                // Header, tabs and padding over it; only a card too short for the least map scrolls.
                if (shown.bodyHeight > NETWORK_OVERVIEW_MIN_BODY_DP) assertTrue(place, shown.bodyHeight + 112.dp <= card)
            }
        }
    }

    @Test
    fun aTapOnTheGround_fliesThere_andTheOverviewStays() {
        for (stage in listOf(NetworkOverviewStage.HALF, NetworkOverviewStage.FULL)) {
            val step = networkOverviewStep(stage, NetworkOverviewHit.Ground(12.0, -34.0))
            assertEquals(NetworkOverviewStep(stage, flyTo = MiniMapPoint(12.0, -34.0)), step)
        }
    }

    @Test
    fun aTapOnAStation_fliesThere_selectsIt_andTheOverviewStays() {
        val step = networkOverviewStep(NetworkOverviewStage.FULL, NetworkOverviewHit.Station(5, 1.0, 2.0))
        assertEquals(NetworkOverviewStage.FULL, step.stage)
        assertEquals(MiniMapPoint(1.0, 2.0), step.flyTo)
        assertEquals(5, step.selectStationIndex)
        assertNull(step.followTrainId)
    }

    @Test
    fun aTapOnATrain_putsTheOverviewAway_andFollowsIt() {
        for (stage in listOf(NetworkOverviewStage.HALF, NetworkOverviewStage.FULL)) {
            val step = networkOverviewStep(stage, NetworkOverviewHit.Train(77L))
            assertEquals(NetworkOverviewStep(NetworkOverviewStage.CORNER, followTrainId = 77L), step)
        }
        assertEquals(NetworkOverviewStep(NetworkOverviewStage.HALF), networkOverviewStep(NetworkOverviewStage.HALF, null))
    }

    @Test
    fun backShrinksTheWholeScreenFirst_thenLeavesTheTrain_thenCloses() {
        val full = BackNavigationState(activePanel = HudPanel.NETWORK, networkOverviewFull = true, followingTrain = true)
        assertEquals(BackAction.SHRINK_NETWORK_OVERVIEW, resolveBackAction(full))
        val half = full.copy(networkOverviewFull = false)
        assertEquals(BackAction.STOP_FOLLOW, resolveBackAction(half))
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(half.copy(followingTrain = false)))
        // A size left over from before says nothing about another panel.
        assertEquals(BackAction.CLOSE_PANEL, resolveBackAction(BackNavigationState(activePanel = HudPanel.TRAINS, networkOverviewFull = true)))
    }

    @Test
    fun theSmallMapsTwoButtonsAreOnTheMapOnlyWhereItHasRoom() {
        val square = miniMapFrame(MiniMapBounds(0.0, 0.0, 1_000.0, 1_000.0), 132.0)
        assertEquals(MiniMapButtonSide.INSIDE, square.buttons)
        val tall = miniMapFrame(MiniMapBounds(0.0, 0.0, 100.0, 1_000.0), 132.0)
        assertEquals(MiniMapButtonSide.BESIDE, tall.buttons)
        assertTrue(tall.mapSize.height >= 2 * MIN_TOUCH_TARGET_DP.value)
        val flat = miniMapFrame(MiniMapBounds(0.0, 0.0, 1_000.0, 100.0), 132.0)
        assertEquals(MiniMapButtonSide.ABOVE, flat.buttons)
        for (longest in listOf(96.0, 120.0, 132.0, 160.0)) {
            for (region in listOf(MiniMapBounds(0.0, 0.0, 100.0, 1_000.0), MiniMapBounds(0.0, 0.0, 1_000.0, 100.0), MiniMapBounds(0.0, 0.0, 800.0, 1_000.0))) {
                val frame = miniMapFrame(region, longest)
                val buttons = MIN_TOUCH_TARGET_DP.value
                val width = frame.mapSize.width + if (frame.buttons == MiniMapButtonSide.BESIDE) buttons else 0f
                val height = frame.mapSize.height + if (frame.buttons == MiniMapButtonSide.ABOVE) buttons else 0f
                assertTrue("$longest $region: $width x $height", width <= longest + 1e-6 && height <= longest + 1e-6)
            }
        }
    }

    @Test
    fun theCornerMapMakesWayForTheOverview() {
        for (mode in HudLayoutMode.entries) {
            assertFalse(resolveMiniMap3DPlacement(mode, HudPanel.NETWORK, false, false, 1280.dp, 800.dp).visible)
        }
    }

    // What stands still.

    private val asset by lazy { java.io.File(StringsAndWiringTestSources.mainDir(), "assets/$NETWORK_OVERVIEW_WATER_ASSET").readText() }

    private fun water(longitude: Double, latitude: Double) = NetworkOverviewWater.at(longitude, latitude, asset.lineSequence())

    private fun NetworkOverviewWater.isWater(longitude: Double, latitude: Double): Boolean {
        var inside = false
        for (ring in rings) {
            var j = ring.size - 2
            for (i in ring.indices step 2) {
                if ((ring[i + 1] > latitude) != (ring[j + 1] > latitude) &&
                    longitude < (ring[j] - ring[i]) * (latitude - ring[i + 1]) / (ring[j + 1] - ring[i + 1]) + ring[i]
                ) {
                    inside = !inside
                }
                j = i
            }
        }
        return inside
    }

    @Test
    fun eachLaunchMapHasItsLandAndSea() {
        val places = listOf(
            // land, then water (Rovaniemi has rivers and lakes, too narrow to name one point of)
            Triple("taiwan", 121.517 to 25.048, 119.8 to 24.0),
            Triple("hongkong", 114.170 to 22.316, 114.1628 to 22.2895),
            Triple("kansai", 135.496 to 34.702, 135.25 to 34.55),
            Triple("kyushu", 130.420 to 33.590, 130.35 to 33.62),
            Triple("rovaniemi", 25.60 to 66.55, 25.60 to 66.55),
        )
        for ((name, land, sea) in places) {
            val here = water(land.first, land.second)
            assertNotNull(name, here)
            assertEquals(name, here!!.name)
            assertTrue(name, here.rings.isNotEmpty())
            if (name == "rovaniemi") continue
            assertFalse("$name: land", here.isWater(land.first, land.second))
            assertTrue("$name: sea", here.isWater(sea.first, sea.second))
        }
        assertNull("no launch map in the Atlantic", water(-30.0, 30.0))
        assertNull(NetworkOverviewWater.at(121.5, 25.0, sequenceOf("region broken 1 2", "ring x y", "")))
    }

    @Test
    fun trackLandAndStationsAreLaidByTheScenesOwnProjection() {
        val region = WorldRegionInfo("tw", false, true, 1, 1, 250_000_000, 1_215_000_000, 0, 0)
        val first = StationPlace("A", 121.5, 25.0, false, sceneX = 0f, sceneZ = 0f, index = 0)
        val geo = SceneGeoFrame.of(region, listOf(first))!!
        for ((longitude, latitude) in listOf(121.5 to 25.0, 120.3 to 22.6, 121.9 to 25.3)) {
            assertEquals(longitude, geo.longitude(geo.sceneX(longitude)), 1e-9)
            assertEquals(latitude, geo.latitude(geo.sceneZ(latitude)), 1e-9)
        }
        val far = StationPlace(
            "B", 120.3, 22.6, false,
            sceneX = geo.sceneX(120.3).toFloat(), sceneZ = geo.sceneZ(22.6).toFloat(), index = 1,
        )
        val map = WorldMap(121.5, 25.0, doubleArrayOf(3.0, 121.5, 25.0, 121.0, 24.0, 120.3, 22.6), listOf(first, far))
        val drawn = NetworkOverviewMap.from(map, geo, water(121.5, 25.0))!!
        val track = drawn.tracks.single()
        assertEquals(drawn.stations[1].x, track[4], 0.1)
        assertEquals(drawn.stations[1].y, track[5], 0.1)
        assertTrue(drawn.water.isNotEmpty())
        val land = drawn.land!!
        assertTrue(land.minX < drawn.region.minX && land.maxX > drawn.region.maxX)
        // North is up: the box's north edge is its least y.
        assertTrue(land.minY < land.maxY && land.minY < drawn.region.minY)
        // A world with no place on the Earth still has its track; one with nothing built has no overview.
        assertNull(NetworkOverviewMap.from(map, null, null)!!.land)
        assertNull(NetworkOverviewMap.from(WorldMap(121.5, 25.0, DoubleArray(0), emptyList()), geo, null))
        // A piece cut short is left out, not read past the end.
        val cut = WorldMap(121.5, 25.0, doubleArrayOf(3.0, 121.5, 25.0), listOf(first))
        assertTrue(NetworkOverviewMap.from(cut, geo, null)!!.tracks.isEmpty())
    }

    @Test
    fun aThinnedTrackKeepsItsEndsAndItsShape() {
        val track = DoubleArray(202) { i -> if (i % 2 == 0) (i / 2) * 10.0 else 0.0 } // 0..1000 m, every 10 m
        val thin = thinnedPolyline(track, 95.0)
        assertEquals(11, thin.size / 2)
        assertEquals(0.0, thin.first(), 0.0)
        assertEquals(1_000.0, thin[thin.size - 2], 0.0)
        assertTrue(thinnedPolyline(doubleArrayOf(0.0, 0.0, 1.0, 0.0), 50.0).size == 4)
        assertTrue(thinnedPolyline(track, 0.0) === track)
        assertTrue(thinnedPolyline(DoubleArray(0), 5.0).isEmpty())
    }

    // How it is wired.

    @Test
    fun theOverviewWorksOnlyWhileOpen_andItsTrainsRedrawNothingElse() {
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkOverviewPanel.kt")
        val still = panel.substring(panel.indexOf("private fun NetworkStillLayer("), panel.indexOf("private fun NetworkLiveLayer("))
        assertFalse("the still layer knows no trains", still.contains("frameFlow") || still.contains("trains3d"))
        val live = panel.substring(panel.indexOf("private fun NetworkLiveLayer("), panel.indexOf("private fun lineColor("))
        // The frame is read in the drawing alone, never by delegation in the composition.
        assertTrue(live.contains("val frame = frameFlow.collectAsStateWithLifecycle()"))
        assertTrue(live.indexOf("frame.value") > live.indexOf("Canvas("))
        assertEquals(1, Regex("frameFlow\\.collectAsState").findAll(panel).count())

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("HudPanel.NETWORK -> ops.networkPanel(LocalNetworkOverviewLayout.current)"))
        assertEquals("composed by the open panel only", 1, Regex("NetworkOverviewPanelLeaf\\(").findAll(screen).count())
        assertTrue(screen.contains("onOpenOverview = openNetworkOverview,"))
        val step = screen.substring(screen.indexOf("val performNetworkStep"), screen.indexOf("val toggleFollow"))
        assertTrue(step.contains("step.followTrainId?.let { followTrainById(it) }"))
        assertTrue(step.contains("if (step.stage == NetworkOverviewStage.CORNER) activePanel = HudPanel.NONE"))
        assertTrue(step.contains("step.selectStationIndex?.let { selectStation(it) }"))
        // Every line's stops are read once as it opens, not every second.
        assertTrue(panel.contains("LaunchedEffect(map) { props.onRequestLineStops() }"))
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("fun requestNetworkLineStops() = enqueueCommand { ctx ->"))
    }

    /** Decision 1894. */
    @Test
    fun theWholeScreenOverview_stopsThe3DMap_andKeepsItsCameraMarkTrue() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("suspended = stationCutawayOpen || networkOverviewFull,"))
        // Half a screen leaves the 3D map in sight, so only the whole one stops it.
        assertTrue(screen.contains("val networkOverviewFull = networkOverviewStage == NetworkOverviewStage.FULL"))
        // A stopped map does not say where a tap sent its camera.
        val step = screen.substring(screen.indexOf("val performNetworkStep"), screen.indexOf("val toggleFollow"))
        assertTrue(step.contains("if (networkOverviewFull && mode == ViewMode.MAP_3D && from != null) {"))
        assertTrue(screen.contains("if (networkOverviewFull && isFollowingTrain) noCameraOrbitFlow else cameraOrbitFlow"))
        assertTrue(screen.contains("orbitFlow = overviewOrbitFlow,"))
    }

    @Test
    fun theSmallMapKeepsItsTapItsDragAndItsClose_andHasTheExpandButton() {
        val overlay = StringsAndWiringTestSources.source("ui/components/MiniMap3DOverlay.kt")
        assertTrue(overlay.contains("contentDescription = stringResource(R.string.network_overview_open)"))
        assertTrue(overlay.contains("onClick = onOpenOverview,"))
        assertTrue(overlay.contains("onClick = { onExpandedChange(false) },"))
        assertTrue(overlay.contains("expand(Modifier.align(Alignment.TopEnd))"))
        assertTrue(overlay.contains("MINI_MAP_3D_DRAG_THRESHOLD_DP"))
    }
}
