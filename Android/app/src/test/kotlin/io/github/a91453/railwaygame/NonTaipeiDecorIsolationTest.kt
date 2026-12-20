package io.github.a91453.railwaygame

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NonTaipeiDecorIsolationTest {
    private fun region(lat: Long, lon: Long, id: String = "taiwan") =
        WorldRegionInfo(id, id == "japan", true, 0, 0, lat, lon, 0, 0)

    @Test fun taipeiAndInclusiveBounds() {
        assertTrue(isTaipeiBasinRegion(region(250_470_000, 1_215_170_000)))
        assertTrue(isTaipeiBasinRegion(region(245_000_000, 1_205_000_000)))
        assertTrue(isTaipeiBasinRegion(region(256_000_000, 1_222_000_000)))
    }

    @Test fun otherRegionsAndPendingSessionStayHidden() {
        assertFalse(isTaipeiBasinRegion(null))
        assertFalse(isTaipeiBasinRegion(region(226_700_000, 1_204_900_000))) // Pingtung
        assertFalse(isTaipeiBasinRegion(region(226_300_000, 1_203_000_000))) // Kaohsiung
        assertFalse(isTaipeiBasinRegion(region(241_400_000, 1_206_800_000))) // Taichung
        assertFalse(isTaipeiBasinRegion(region(335_900_000, 1_304_200_000, "japan"))) // Kyushu
        assertFalse(isTaipeiBasinRegion(region(223_000_000, 1_141_700_000, "hongkong")))
        assertFalse(isTaipeiBasinRegion(region(250_470_000, 1_215_170_000, "japan")))
    }
}
