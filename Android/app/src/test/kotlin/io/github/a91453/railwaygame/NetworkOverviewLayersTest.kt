package io.github.a91453.railwaygame

import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1950: the network overview's three layers, their colours (the iOS app's) and their buttons' room. */
class NetworkOverviewLayersTest {
    @Test
    fun oneLayerAtATime_andItsButtonAgainPutsItAway() {
        for (layer in NetworkOverviewLayer.entries) {
            assertEquals(layer, NetworkOverviewLayer.pressing(layer, null))
            assertNull(NetworkOverviewLayer.pressing(layer, layer))
            assertEquals(layer, NetworkOverviewLayer.fromKey(layer.key))
        }
        assertEquals(
            NetworkOverviewLayer.COVERAGE,
            NetworkOverviewLayer.pressing(NetworkOverviewLayer.COVERAGE, NetworkOverviewLayer.POPULATION),
        )
        assertNull(NetworkOverviewLayer.fromKey(null))
        assertNull(NetworkOverviewLayer.fromKey("a later version's"))
        assertFalse(NetworkOverviewLayer.PASSENGER_LOAD.needsPopulation)
    }

    @Test
    fun peopleFallInFortySteps_andDarkenAllTheWay() {
        assertEquals(0, PopulationColors.band(0.0))
        assertEquals(0, PopulationColors.band(249.9))
        assertEquals(1, PopulationColors.band(250.0))
        assertEquals(38, PopulationColors.band(9_749.0))
        assertEquals(39, PopulationColors.band(9_750.0))
        assertEquals(39, PopulationColors.band(1e9))
        assertEquals(0, PopulationColors.band(Double.NaN))
        for ((position, rgb) in PopulationColors.STOPS) assertEquals(rgb, PopulationColors.rgb(position))
        val lightness = (0 until PopulationColors.BANDS).map { relativeLuminance(PopulationColors.bandRgb(it)) }
        assertEquals(lightness.sortedDescending(), lightness)
        assertEquals(PopulationColors.BANDS, lightness.toSet().size)
    }

    @Test
    fun trainsDarkenAsTheyFill_andAreRedOnlyPastFull() {
        assertEquals(PassengerLoadColors.EMPTY_RGB, PassengerLoadColors.rgb(0))
        assertEquals(PassengerLoadColors.EMPTY_RGB, PassengerLoadColors.rgb(-5))
        assertEquals(PassengerLoadColors.FULL_RGB, PassengerLoadColors.rgb(1000))
        assertEquals(PassengerLoadColors.OVER_RGB, PassengerLoadColors.rgb(1001))
        // SectionFlow.color(ratio: 0.5): 0.5 to the power 0.72 is 0.607.
        assertEquals(mixRgb(0xE3F2FD, 0x0D47A1, 0.6071), PassengerLoadColors.rgb(500))
        val lightness = (0..1000 step 50).map { relativeLuminance(PassengerLoadColors.rgb(it.toLong())) }
        assertEquals(lightness.sortedDescending(), lightness)
    }

    @Test
    fun theShareReached_isRoundedDown_andNeverSaysNoneForSome() {
        assertNull(CoverageShare(0, 0).percent)
        assertEquals(0, CoverageShare(1_000, 0).percent)
        assertFalse(CoverageShare(1_000, 0).isUnderOnePercent)
        assertTrue(CoverageShare(1_000, 9).isUnderOnePercent)
        assertEquals(99, CoverageShare(1_000, 999).percent)
        assertEquals(100, CoverageShare(1_000, 1_000).percent)
    }

    @Test
    fun theButtonsTakeAsManyRowsAsTheirNamesNeed() {
        assertEquals(1, networkOverviewLayerRows(338.dp, 1f))
        assertEquals(2, networkOverviewLayerRows(272.dp, 1f))
        assertEquals(2, networkOverviewLayerRows(338.dp, 1.6f))
        assertEquals(1, networkOverviewLayerRows(560.dp, 2f))
        assertEquals(3, networkOverviewLayerRows(150.dp, 2f))
        assertEquals(3, networkOverviewLayerRows(0.dp, 1f))
    }

    @Test
    fun theMapTakesTheRoomLeft_orKeepsItsLeastHeightWhereThereIsTooLittle() {
        // Its least height, one row of buttons and the key.
        assertTrue(networkOverviewMapFills(288.dp, 360.dp, 1f))
        assertFalse(networkOverviewMapFills(287.dp, 360.dp, 1f))
        // A phone on its side, and very large text in half a screen, scroll.
        assertFalse(networkOverviewMapFills(NETWORK_OVERVIEW_MIN_BODY_DP, 320.dp, 1f))
        assertFalse(networkOverviewMapFills(380.dp, 338.dp, 2f))
        // A phone's whole-screen overview keeps the map in it at the largest text the rules plan for.
        val full = resolveNetworkOverviewLayout(
            HudLayoutMode.NARROW_BOTTOM_SHEET, HudPanel.NETWORK, fullRequested = true, maxWidth = 393.dp, maxHeight = 851.dp, fontScale = 2f,
        )
        assertTrue(networkOverviewMapFills(full.bodyHeight, 345.dp, 2f))
    }

    @Test
    fun theLayersAreWired_andReadNothingWhileNotSeen() {
        val panel = StringsAndWiringTestSources.source("ui/panels/NetworkOverviewPanel.kt")
        assertTrue(panel.contains("val readFor = props.layer.takeIf { tab == TAB_MAP }"))
        assertTrue(panel.contains("DisposableEffect(Unit) { onDispose { onReadLayer(null) } }"))
        // Each name whole on one line, on a 48 dp target that says what the layer shows and whether it is on.
        val buttons = panel.substring(panel.indexOf("private fun NetworkLayerButtons"), panel.indexOf("private fun NetworkLayerKey"))
        assertTrue(buttons.contains("FlowRow("))
        assertTrue(buttons.contains("AlongTouchTargetBox("))
        assertTrue(buttons.contains("softWrap = false"))
        assertFalse(buttons.contains("TextOverflow"))
        assertTrue(buttons.contains("selected = on"))
        assertTrue(buttons.contains("contentDescription = description"))
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("networkAnalysisLayer?.takeIf { foreground }?.let { layer ->"))
        assertTrue(session.contains("ctx.analysis.clear()"))
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("miniMapPrefs?.saveNetworkOverviewLayer(layer)"))
    }
}
