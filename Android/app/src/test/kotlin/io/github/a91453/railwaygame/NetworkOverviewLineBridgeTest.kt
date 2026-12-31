package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1970: from a line shown alone on the network overview to its page and back, and the layer buttons' names. */
class NetworkOverviewLineBridgeTest {
    private val lines = listOf(bridgeLine(0, 41L), bridgeLine(1, 42L), bridgeLine(2, 43L, stops = 1))

    private fun place(index: Int, x: Float, z: Float) =
        StationPlace("S$index", 0.0, 0.0, isDepot = false, sceneX = x, sceneZ = z, index = index)

    // region There and back

    @Test
    fun detailsOpenTheLinesOwnPage_andItsPageOpensTheOverviewOnIt() {
        val overview = NetworkLineBridge().overviewOpened()
        assertEquals(NetworkLineBridge(HudPanel.NETWORK), overview)
        assertNull(overview.focusedLine(lines))

        val page = overview.focused(42L).detailsOpened(lines)
        assertEquals(HudPanel.LINES, page.panel)
        assertEquals(1, page.selectedLineIndex)

        val back = page.overviewOpenedAt(lines[1])
        assertEquals(HudPanel.NETWORK, back.panel)
        assertEquals(lines[1], back.focusedLine(lines))
        // And round again it is the same.
        assertEquals(page, back.detailsOpened(lines))
    }

    @Test
    fun theOverviewsOwnButton_showsEveryLineAgain() {
        val focused = NetworkLineBridge().overviewOpenedAt(lines[0])
        assertNull(focused.overviewOpened().focusedLineId)
        assertNull(focused.focused(null).focusedLineId)
        assertEquals(HudPanel.NETWORK, focused.focused(null).panel)
    }

    @Test
    fun withNoLineAlone_orOneSoldSince_detailsChangeNothing() {
        val all = NetworkLineBridge(HudPanel.NETWORK, focusedLineId = null, selectedLineIndex = 0)
        assertEquals(all, all.detailsOpened(lines))
        val sold = NetworkLineBridge().overviewOpenedAt(bridgeLine(1, 99L))
        assertNull(sold.focusedLine(lines))
        assertEquals(sold, sold.detailsOpened(lines))
    }

    @Test
    fun aLineSoldBeforeIt_movesItsIndex_notWhichLineIsShown() {
        val focused = NetworkLineBridge().overviewOpenedAt(lines[1])
        val fewer = listOf(bridgeLine(0, 42L), bridgeLine(1, 43L))
        assertEquals(0, focused.detailsOpened(fewer).selectedLineIndex)
    }

    // endregion
    // region Which lines it can show, and how close

    @Test
    fun aLineIsShown_fromTwoStopsInDifferentPlacesOn() {
        val stations = listOf(place(0, 0f, 0f), place(1, 900f, 0f), place(2, 900f, 0f), place(3, Float.NaN, 5f))
        assertFalse(NetworkOverviewLineLink.shows(emptyList(), stations))
        assertFalse(NetworkOverviewLineLink.shows(listOf(0), stations))
        assertTrue(NetworkOverviewLineLink.shows(listOf(0, 1), stations))
        // The same stop twice, two at one place, one with no place, one not known.
        assertFalse(NetworkOverviewLineLink.shows(listOf(0, 0), stations))
        assertFalse(NetworkOverviewLineLink.shows(listOf(1, 2), stations))
        assertFalse(NetworkOverviewLineLink.shows(listOf(0, 3), stations))
        assertFalse(NetworkOverviewLineLink.shows(listOf(0, 77), stations))
        assertTrue(NetworkOverviewLineLink.shows(listOf(0, 77, 2), stations))
    }

    @Test
    fun theOverviewFramesTheLine_wholeWithRoomRoundIt() {
        val region = MiniMapBounds(-10_000.0, -8_000.0, 10_000.0, 8_000.0)
        val view = NetworkOverviewViewport.fit(region, MiniMapSize(360.0, 420.0))
        val line = MiniMapBounds(2_000.0, -3_000.0, 6_000.0, 1_000.0)
        val shown = view.showing(line)
        assertTrue(shown.zoom > view.zoom)
        val from = shown.screenPoint(line.minX, line.minY)
        val to = shown.screenPoint(line.maxX, line.maxY)
        assertEquals(360 * NetworkOverviewViewport.FOCUS_MARGIN, from.x, 0.01)
        assertEquals(360 * (1 - NetworkOverviewViewport.FOCUS_MARGIN), to.x, 0.01)
        assertTrue(from.y > 0 && to.y < 420)
        assertTrue(abs((from.y + to.y) / 2 - 210) < 0.01)

        // A line of a few metres stops at the closest zoom; one with no size or no numbers does no harm.
        assertEquals(view.maxZoom, view.showing(MiniMapBounds(5.0, 5.0, 5.0, 5.0)).zoom, 1e-9)
        assertEquals(view, view.showing(MiniMapBounds(Double.NaN, 0.0, 1.0, 1.0)))
    }

    @Test
    fun aLinesGround_isAllOfItsPath() {
        assertNull(NetworkOverviewLineLink.bounds(null))
        val path = buildMiniMapLinePaths(
            lines, mapOf(41L to MiniMapLineStops(41L, lines[0].name, listOf(0, 1, 2))), listOf(place(0, 5f, 9f), place(1, -20f, 30f), place(2, 40f, 12f)),
        ).single()
        assertEquals(MiniMapBounds(-20.0, 9.0, 40.0, 30.0), NetworkOverviewLineLink.bounds(path))
    }

    // endregion
    // region The layer buttons

    /** Three names [width] wide together at the standard size. */
    private fun names(width: Int): (Float) -> List<Dp> = { scale -> List(3) { (width * scale / 3).dp } }

    @Test
    fun theLayersNames_areWhole_orSmaller_orPictures_neverCut() {
        // 200 dp of names, 72 of sides, 16 of gaps: 288 at the standard size.
        assertEquals(NetworkLayerLabels.Names(1f), NetworkLayerLabels.fitting(289.dp, 1f, names(200)))
        assertEquals(NetworkLayerLabels.Icons, NetworkLayerLabels.fitting(287.dp, 1f, names(200)))
        // Text made larger: as the player has it, then smaller, down to the standard size.
        assertEquals(NetworkLayerLabels.Names(1.3f), NetworkLayerLabels.fitting(349.dp, 1.3f, names(200)))
        assertEquals(NetworkLayerLabels.Names(1.15f), NetworkLayerLabels.fitting(345.dp, 1.3f, names(200)))
        assertEquals(NetworkLayerLabels.Names(1f), NetworkLayerLabels.fitting(300.dp, 1.3f, names(200)))
        assertEquals(NetworkLayerLabels.Icons, NetworkLayerLabels.fitting(250.dp, 1.3f, names(200)))
        // Text as large as someone needs it is never made smaller.
        assertEquals(NetworkLayerLabels.Icons, NetworkLayerLabels.fitting(345.dp, 2f, names(200)))
        assertEquals(NetworkLayerLabels.Names(2f), NetworkLayerLabels.fitting(560.dp, 2f, names(200)))
        // A size smaller than the standard one stays the player's.
        assertEquals(NetworkLayerLabels.Names(0.85f), NetworkLayerLabels.fitting(289.dp, 0.85f, names(200)))
        assertEquals(NetworkLayerLabels.Names(1f), NetworkLayerLabels.fitting(289.dp, Float.NaN, names(200)))
    }

    @Test
    fun whateverTheRoom_theRowFits() {
        for (room in 170..700 step 10) for (scale in listOf(0.85f, 1f, 1.15f, 1.3f, 1.5f, 1.8f, 2f)) {
            when (val labels = NetworkLayerLabels.fitting(room.dp, scale, names(210))) {
                is NetworkLayerLabels.Names -> assertTrue(210 * labels.fontScale + 72 + 16 <= room + 0.01f)
                NetworkLayerLabels.Icons -> assertTrue(3 * 48 + 16 <= room)
            }
        }
    }

    // endregion
}
