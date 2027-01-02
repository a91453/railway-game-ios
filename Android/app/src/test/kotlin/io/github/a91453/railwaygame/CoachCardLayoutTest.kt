package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2559: the coach's card is clear of the dock, the tool rail, the small map and the followed train's card. */
class CoachCardLayoutTest {
    private fun place(w: Int, h: Int, font: Float = 1f, following: Boolean = false, map2D: Boolean = false) =
        resolveCoachCardPlacement(resolveHudLayoutMode(w.dp, h.dp, font), following, map2D, w.dp, h.dp, font)

    private fun assertAtLeast(what: String, least: Dp, value: Dp) = assertTrue("$what: $value < $least", value >= least)

    @Test
    fun onAPhoneHeldSideways_theCardIsAtTheEdge_betweenTheSmallMapAndTheToolRail() {
        val card = place(800, 360)
        assertEquals(12.dp, card.bottom)
        assertEquals(76.dp, card.end)
        val map = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, false, 800.dp, 360.dp)
        assertAtLeast("clear of the small map", map.horizontalMargin + map.longestSide, card.start)
        // The fixed 88 dp of before left 360 - 64 - 88 - 8 = 200 dp; now there is 276.
        assertEquals(276.dp, card.maxHeight)
        assertFalse(card.stacksButton)
        // Over the 2D map's own corner.
        assertEquals(12.dp + MINI_MAP_2D_BOTTOM_START_RESERVE_DP, place(800, 360, map2D = true).bottom)
    }

    @Test
    fun withATrainFollowed_theCardIsBesideItsCardSideways_andOverItElsewhere() {
        assertAtLeast("beside the train's card", 12.dp + FOLLOW_CARD_MAX_WIDTH_DP, place(800, 360, following = true).start)
        // Decision 2564: and beside the small map's button, which stands next to that card.
        for (w in listOf(740, 800, 891)) {
            val button = resolveMiniMap3DPlacement(HudLayoutMode.PHONE_LANDSCAPE_RAIL, HudPanel.NONE, false, true, w.dp, 360.dp)
            assertAtLeast("beside the small map's button at $w", button.horizontalMargin + 48.dp, place(w, 360, following = true).start)
        }
        for (font in listOf(1f, 1.5f, 2f)) {
            val portrait = place(412, 915, font, following = true)
            assertAtLeast("phone at $font", place(412, 915, font).bottom + followCardReserve(font), portrait.bottom)
            assertAtLeast("tablet at $font", 12.dp + followCardReserve(font), place(1280, 800, font, following = true).bottom)
        }
    }

    @Test
    fun uprightAndOnATablet_theCardStaysOverTheDock() {
        assertEquals(88.dp, place(412, 915).bottom)
        assertEquals(104.dp, place(412, 915, 1.5f).bottom)
        assertEquals(88.dp, place(1280, 800).bottom)
    }

    @Test
    fun largeText_putsTheButtonUnderTheWords_whereBesideThemTheyWouldBeSqueezed() {
        assertFalse(place(412, 915).stacksButton)
        assertTrue(place(412, 915, 1.5f).stacksButton)
        assertTrue(place(320, 568).stacksButton)
        assertTrue("beside the train's card", place(700, 360, 2f, following = true).stacksButton)
        assertFalse("wide and low", place(915, 412, 1.3f).stacksButton)
    }

    @Test
    fun inEveryWindow_thereIsRoomForTheCard_andItIsInsideTheWindow() {
        for ((w, h) in listOf(320 to 568, 360 to 640, 412 to 915, 480 to 320, 568 to 320, 640 to 360, 680 to 320, 740 to 360, 915 to 412, 700 to 480, 840 to 600, 1280 to 800)) {
            for (font in listOf(1f, 1.3f, 1.5f, 2f)) for (following in listOf(false, true)) for (map2D in listOf(false, true)) {
                val card = place(w, h, font, following, map2D)
                val where = "$w x $h at $font, following $following"
                // Decision 2575: beside the followed train's card in a narrow window it waits.
                if (card.visible) assertAtLeast("$where: width", 240.dp, w.dp - card.start - card.end)
                assertEquals(where, !(following && w in 480..639), card.visible)
                assertAtLeast("$where: height", 96.dp, card.maxHeight)
                assertTrue("$where: off the top", card.bottom + card.maxHeight <= h.dp)
            }
        }
    }
}
