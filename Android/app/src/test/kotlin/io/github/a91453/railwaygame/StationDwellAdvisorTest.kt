package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationDwellAdvisor.Boarding
import io.github.a91453.railwaygame.StationDwellAdvisor.Bottleneck
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1732: iOS `StationDwellAdvisorTests` (decision 1314), case for case. */
class StationDwellAdvisorTest {
    private fun compare(
        a: Long,
        b: Long,
        s: Long,
        from: Long = StationDwellAdvisor.DEFAULT_WIDTH_CM,
        to: Long,
        side: Boarding = Boarding.SINGLE_SIDE,
    ): StationDwellAdvisor.Comparison {
        val result = StationDwellAdvisor.compare(a, b, s, from, to, side)
        assertNotNull("$a $b $s $from $to $side", result)
        return result!!
    }

    @Test
    fun comparesEachChangeAloneAndTogether() {
        val result = compare(11, 49, 17, to = 480, side = Boarding.DUAL_SIDE)
        // At 320 cm the formula gives 51.358 and 48.663 s. Scaling those
        // before rounding gives 43.669 and 41.377 s at 480 cm.
        assertTrue(result.isAdvisory)
        assertEquals(51L, result.baselineSeconds)
        assertEquals(44L, result.widenedSeconds)
        assertEquals(49L, result.dualSideSeconds)
        assertEquals(41L, result.proposedSeconds)
        assertEquals(-10L, result.deltaSeconds)
        assertEquals(Bottleneck.BOARDING, result.bottleneck)
    }

    @Test
    fun bothWidthsUseTheSameReference() {
        val result = compare(23, 37, 17, from = 250, to = 435)
        assertEquals(62L, result.baselineSeconds)
        assertEquals(57L, result.dualSideSeconds)
        assertEquals(50L, result.widenedSeconds)
        assertEquals(50L, result.proposedSeconds)
        assertEquals(-12L, result.deltaSeconds)
    }

    @Test
    fun oneWayFlowHasNoOpposingPenalty() {
        for ((a, b, bottleneck) in listOf(
            Triple(36L, 0L, Bottleneck.ALIGHTING),
            Triple(0L, 36L, Bottleneck.BOARDING),
            Triple(0L, 0L, Bottleneck.NONE),
        )) {
            val result = compare(a, b, 20, to = 480, side = Boarding.DUAL_SIDE)
            assertEquals(result.baselineSeconds, result.dualSideSeconds)
            assertEquals(result.widenedSeconds, result.proposedSeconds)
            assertEquals(bottleneck, result.bottleneck)
        }
    }

    @Test
    fun roundsAtHalfASecond() {
        // One boarding rider takes the total from 11.498 s to 11.505 s as the
        // number standing at the door rises from 14 to 15.
        for ((standing, expected) in listOf(14L to 11L, 15L to 12L)) {
            assertEquals(expected, StationDwellAdvisor.compare(0, 1, standing, proposedWidthCM = 320)?.baselineSeconds)
        }
    }

    @Test
    fun dualSideRemovesOnlyTheOpposingFlowTerm() {
        val result = compare(160, 160, 0, to = 320, side = Boarding.DUAL_SIDE)
        assertEquals(Bottleneck.OPPOSING_FLOW, result.bottleneck)
        assertEquals(253L, result.baselineSeconds)
        assertEquals(125L, result.proposedSeconds)
        assertEquals(-128L, result.deltaSeconds) // −0.005 × 160 × 160
    }

    @Test
    fun standingRidersCapAtFortyBeforeArithmetic() {
        fun at(standing: Long) = compare(90, 90, standing, to = 640, side = Boarding.DUAL_SIDE)
        val capped = at(40)
        assertEquals(Bottleneck.STANDING, capped.bottleneck)
        assertEquals(178L, capped.baselineSeconds)
        assertTrue(at(39).baselineSeconds < capped.baselineSeconds)
        assertEquals(capped, at(41))
        assertEquals(capped, at(Long.MAX_VALUE))
    }

    @Test
    fun widerPlatformNeverSlowerAcrossLookupIntervals() {
        for (side in Boarding.entries) {
            var previous = 300L
            for (width in 100L..1_024L) {
                val result = compare(63, 51, 22, from = 100, to = width, side = side)
                assertTrue("$side $width", result.proposedSeconds <= previous)
                previous = result.proposedSeconds
            }
        }
    }

    @Test
    fun clampsEachEstimateOnlyAfterWidthScaling() {
        val quiet = compare(1, 0, 0, to = 640)
        assertEquals(12L, quiet.baselineSeconds)
        assertEquals(10L, quiet.proposedSeconds)

        val busy = compare(200, 200, 0, to = 640)
        assertEquals(300L, busy.baselineSeconds)
        assertEquals(261L, busy.proposedSeconds) // 344.659 × 0.757858
        assertEquals(-39L, busy.deltaSeconds)
    }

    @Test
    fun rejectsInvalidInputsAndOverflow() {
        fun of(a: Long, b: Long, s: Long, from: Long, to: Long) =
            StationDwellAdvisor.compare(a, b, s, baselineWidthCM = from, proposedWidthCM = to)
        assertNull(of(-1, 1, 1, 320, 400))
        assertNull(of(1, -1, 1, 320, 400))
        assertNull(of(1, 1, -1, 320, 400))
        assertNull(of(1, 1, 1, 400, 320))
        for (invalid in listOf(Long.MIN_VALUE, -1L, 0L, Long.MAX_VALUE)) {
            assertNull(of(1, 1, 1, invalid, 400))
            assertNull(of(1, 1, 1, 320, invalid))
        }
        assertNull(of(Long.MAX_VALUE, Long.MAX_VALUE, Long.MAX_VALUE, 320, 400))
        assertNull(of(1_000_000, 1_000_000, 40, 320, 400)) // Width multiplication overflows.
    }

    @Test
    fun fixedPointResultsRepeatWithInterpolatedCountsAndWidths() {
        fun once() = compare(129, 137, 12, from = 321, to = 531, side = Boarding.DUAL_SIDE)
        val first = once()
        assertEquals(221L, first.baselineSeconds)
        assertEquals(181L, first.widenedSeconds)
        assertEquals(133L, first.dualSideSeconds)
        assertEquals(109L, first.proposedSeconds)
        repeat(20) { assertEquals(first, once()) }
    }

    @Test
    fun powerTablesMatchTheIosSourceValueForValue() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/StationDwellAdvisor.swift").readText()
        val kotlin = StringsAndWiringTestSources.source("StationDwellAdvisor.kt")
        fun numbers(text: String, start: String, end: String): List<String> {
            val from = text.indexOf(start)
            assertTrue(start, from >= 0)
            val body = text.substring(from + start.length, text.indexOf(end, from + start.length))
            return Regex("[0-9][0-9_]*").findAll(body).map { it.value.replace("_", "") }.toList()
        }
        val swiftPassenger = numbers(swift, "passengerPowers: [Int64] = [", "]")
        val swiftWidth = numbers(swift, "widthPowers: [Int64] = [", "]")
        assertEquals(129, swiftPassenger.size)
        assertEquals(129, swiftWidth.size)
        assertEquals(swiftPassenger, numbers(kotlin, "PASSENGER_POWERS = longArrayOf(", ")"))
        assertEquals(swiftWidth, numbers(kotlin, "WIDTH_POWERS = longArrayOf(", ")"))
    }
}
