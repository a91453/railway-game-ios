package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2609: a dense holiday service's products outgrow 32 bits, and the delay it causes is still told. */
class MultiRegionHolidayMultiplierEngineTest {
    private val engine = MultiRegionHolidayMultiplierEngine

    @Test
    fun theStandardCases_areAsTheyWere() {
        assertEquals(emptyList<String>(), engine.selfCheck())
    }

    @Test
    fun aDenseService_isNotCountedRoundTheCorner() {
        // 1200 x 900 x 2200 = 2,376,000,000, past an Int.
        val load = engine.loadPermille(baseTrains = 1_200, baseLoadPermille = 900, ridershipPermille = 2_200, trainsRunning = 1_200)
        assertEquals(1_980, load)
        val dwell = engine.extraDwellSeconds(load)
        assertTrue("$dwell", dwell > 0)
        assertEquals(dwell, engine.extraDwellSeconds(Int.MAX_VALUE).coerceAtMost(dwell))
        assertTrue(engine.recoveryBufferMinutes(dwell, affectedStops = 10, MultiRegionHolidayServiceClass.URBAN_METRO) > 0)
    }

    @Test
    fun whatIsPastAnInt_isTheLargest_andNeverNegative() {
        assertEquals(Int.MAX_VALUE, engine.ceilDiv(1L shl 40, 1L))
        assertEquals(Int.MAX_VALUE, engine.ceilDiv(Int.MAX_VALUE, 1))
        assertEquals(2, engine.ceilDiv(Int.MAX_VALUE, Int.MAX_VALUE - 1))
        assertEquals(Int.MAX_VALUE, engine.loadPermille(2_000_000, 2_000, 2_200, trainsRunning = 1))
        val longest = engine.extraDwellSeconds(Int.MAX_VALUE)
        assertEquals(MultiRegionHolidayMultiplierRegistry.constant("dwellBloatMaxSec"), longest)
        val buffers = listOf(10, 1_000_000, 100_000_000).map { engine.recoveryBufferMinutes(longest, it, MultiRegionHolidayServiceClass.URBAN_METRO) }
        assertTrue("$buffers", buffers.all { it > 0 } && buffers == buffers.sorted())
    }
}
