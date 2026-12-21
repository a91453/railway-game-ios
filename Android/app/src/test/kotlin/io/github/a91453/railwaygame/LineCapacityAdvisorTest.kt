package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.LineCapacityAdvisor.Bottleneck
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1732: iOS `LineCapacityAdvisorTests` (decision 1315). The cases
 * that build a `GameWorld` are given here as [LineCapacitySnapshot]s with
 * the same shape (a ring, a three-stop single-track corridor with and
 * without a passing platform at the middle stop).
 */
class LineCapacityAdvisorTest {
    private fun plan(seconds: Long, trains: Int, maximum: Int, reference: Long? = null): LineCapacityAdvisor? =
        LineCapacityAdvisor.of(seconds, false, trains, maximum, Bottleneck.MinimumHeadway, reference)

    private fun planOf(seconds: Long, trains: Int, maximum: Int, reference: Long? = null): LineCapacityAdvisor {
        val result = plan(seconds, trains, maximum, reference)
        assertNotNull(result)
        return result!!
    }

    @Test
    fun referenceCeilingUsesSecondsAndFloorsOnlyOnce() {
        assertEquals(7L, LineCapacityAdvisor.fleetCeiling(42, 600))
        assertEquals(9L, LineCapacityAdvisor.fleetCeiling(28, 1_200))
        assertEquals(0L, LineCapacityAdvisor.fleetCeiling(12, 281))
        assertEquals(Long.MAX_VALUE, LineCapacityAdvisor.fleetCeiling(Long.MAX_VALUE, 3_600))
        assertNull(LineCapacityAdvisor.fleetCeiling(Long.MAX_VALUE, 3_601))
        assertNull(LineCapacityAdvisor.fleetCeiling(Long.MAX_VALUE, Long.MAX_VALUE))
        assertNull(LineCapacityAdvisor.fleetCeiling(-1, 600))
    }

    @Test
    fun missingLineOrInvalidCycleIsUnavailable() {
        assertNull(LineCapacityAdvisor.advise(null))
        assertNull(LineCapacityAdvisor.fleetCeiling(42, 0))
        assertNull(plan(0, 2, 5))
        assertNull(plan(-1, 2, 5))
        assertNull(plan(600, -1, 5))
        assertNull(plan(600, 2, -1))
        val empty = planOf(600, 0, 5)
        assertNull(empty.referenceFleetCeiling)
        assertNull(empty.current.headwayMinutes)
        assertEquals(0L, empty.current.tph)
        assertEquals(6L, empty.marginalTPH)
        assertNull(empty.headwayReductionMinutes)
        // A negative reference is dropped, as iOS does.
        assertNull(planOf(600, 2, 5, reference = -3).vehicleReferenceTPH)
    }

    @Test
    fun classComparisonDoesNotOverrideTheLineOrLimitTheGain() {
        val low = planOf(600, 4, 5, reference = 12)
        val high = planOf(600, 4, 5, reference = 42)
        assertEquals(2L, low.referenceFleetCeiling)
        assertEquals(7L, high.referenceFleetCeiling)
        assertEquals(low.current, high.current)
        assertEquals(low.addingOne, high.addingOne)
        assertEquals(3L, low.current.headwayMinutes) // 10 minutes across four trains, rounded up.
        assertEquals(20L, low.current.tph)
        assertEquals(LineCapacityAdvisor.MINIMUM_HEADWAY_MINUTES, low.addingOne.headwayMinutes)
        assertEquals(low.lineLimit, low.addingOne)
        assertEquals(10L, low.marginalTPH)
        assertEquals(1L, low.headwayReductionMinutes)
        assertEquals(600L, low.estimatedTransitionSeconds)
        val short = planOf(281, 2, 2)
        assertEquals(30L, short.corridorLimit?.tph)
        // Two trains cannot evenly cover a five-minute cycle every two minutes.
        assertEquals(20L, short.lineLimit.tph)
        assertEquals(0L, short.marginalTPH)
    }

    @Test
    fun longCycleAndRoundingCanImproveHeadwayWithoutChangingWholeTPH() {
        val plan = planOf(7_201, 3, 60)
        assertEquals(5_400L, plan.estimatedTransitionSeconds)
        assertEquals(41L, plan.current.headwayMinutes)
        assertEquals(31L, plan.addingOne.headwayMinutes)
        assertEquals(10L, plan.headwayReductionMinutes)
        assertEquals(0L, plan.marginalTPH)
    }

    private fun ring(assigned: Int, maximum: Int, trafficControl: Boolean) = LineCapacitySnapshot(
        hasRuns = false, isRing = true, assignedTrainsets = assigned, maximumTrainsets = maximum,
        roundTripSeconds = 470, legSeconds = listOf(140, 150, 120), dwellSeconds = 20, terminalDwellSeconds = 120,
        trafficControlEnabled = trafficControl, trackCounts = listOf(2, 2, 2), canMeetAtStop = listOf(true, true, true),
    )

    @Test
    fun ringCountsOnlyCompletePairsAndCanHaveZeroCapacity() {
        val pair = LineCapacityAdvisor.advise(ring(2, 8, trafficControl = false))!!
        assertEquals(Bottleneck.MinimumHeadway, pair.bottleneck)
        assertEquals(8L, pair.current.headwayMinutes)
        assertEquals(7L, pair.current.tph)
        assertEquals(pair.current, pair.addingOne)
        val odd = LineCapacityAdvisor.advise(ring(3, 8, trafficControl = false))!!
        assertEquals(pair.current, odd.current)
        assertEquals(4L, odd.addingOne.headwayMinutes)
        assertEquals(8L, odd.marginalTPH)

        // The two arcs between stations cannot carry a simultaneous pair of
        // opposed laps: GameCore's limit is no train at all.
        val blocked = LineCapacityAdvisor.advise(ring(3, 0, trafficControl = true), vehicleReferenceTPH = 42)!!
        assertEquals(Bottleneck.SharedRing, blocked.bottleneck)
        assertNull(blocked.corridorLimit)
        assertEquals(0, blocked.maximumTrainsets)
        assertEquals(0L, blocked.lineLimit.tph)
        assertNull(blocked.addingOne.headwayMinutes)
        assertEquals(0L, blocked.marginalTPH)

        // A ring whose pairs reach the minimum headway is not constrained.
        assertEquals(Bottleneck.MinimumHeadway, LineCapacityAdvisor.advise(ring(2, 8, trafficControl = true))!!.bottleneck)
    }

    // Three stops on single track: west → middle 300 s, middle → east 400 s,
    // the same back; a minute's dwell at the middle stop, two at each end.
    private val legs = listOf(300L, 400L, 400L, 300L)
    private val roundTrip = legs.sum() + 2 * 120 + 2 * 60

    private fun corridor(
        maximum: Int?,
        trafficControl: Boolean,
        passing: List<Boolean> = listOf(false, false, false),
        hasRuns: Boolean = false,
        assigned: Int = 1,
    ) = LineCapacitySnapshot(
        hasRuns = hasRuns, isRing = false, assignedTrainsets = assigned, maximumTrainsets = maximum,
        roundTripSeconds = roundTrip, legSeconds = legs, dwellSeconds = 60, terminalDwellSeconds = 120,
        trafficControlEnabled = trafficControl, trackCounts = listOf(1, 1), canMeetAtStop = passing,
    )

    @Test
    fun sharedBidirectionalTrackConsumesOneRoundTripAndIsRepeatable() {
        val free = LineCapacityAdvisor.advise(corridor(maximum = 15, trafficControl = false))!!
        assertEquals(Bottleneck.MinimumHeadway, free.bottleneck)
        assertTrue(free.marginalTPH > 0)

        val snapshot = corridor(maximum = 1, trafficControl = true)
        val shared = LineCapacityAdvisor.advise(snapshot, vehicleReferenceTPH = 42)!!
        assertEquals(Bottleneck.SharedSingleTrack(0..2, roundTrip), shared.bottleneck)
        assertEquals(1, shared.maximumTrainsets)
        assertEquals(snapshot.roundTripMinutes, shared.current.headwayMinutes)
        assertEquals(60 / snapshot.roundTripMinutes, shared.current.tph)
        assertEquals(shared.lineLimit, shared.current)
        assertEquals(shared.lineLimit, shared.corridorLimit)
        assertEquals(0L, shared.marginalTPH)
        assertEquals(0L, shared.headwayReductionMinutes)
        assertEquals(shared, LineCapacityAdvisor.advise(snapshot, vehicleReferenceTPH = 42))
    }

    @Test
    fun noRegularForecastForFixedRunsOrABrokenJourney() {
        assertNull(LineCapacityAdvisor.advise(corridor(maximum = 1, trafficControl = true, hasRuns = true)))
        assertNull(LineCapacityAdvisor.advise(corridor(maximum = null, trafficControl = true)))
    }

    @Test
    fun passingPlatformSplitsTheBlockAndExposesTheNarrowerHalf() {
        val advice = LineCapacityAdvisor.advise(
            corridor(maximum = 2, trafficControl = true, passing = listOf(false, true, false)),
        )!!
        val east = legs[1] + legs[2] + 120 + 30
        assertEquals(Bottleneck.SharedSingleTrack(1..2, east), advice.bottleneck)
        assertEquals((east + 59) / 60, advice.corridorLimit?.headwayMinutes)
        assertEquals(2, advice.maximumTrainsets)
    }

    @Test
    fun aSidingTooShortForTheLongestTrainKeepsTheWholeBlock() {
        // iOS's pattern-train case: the middle platform cannot hold the
        // longer express, so no meet there, and only main-service trains count.
        val advice = LineCapacityAdvisor.advise(corridor(maximum = 1, trafficControl = true, assigned = 1))!!
        assertEquals(1, advice.assignedTrainsets)
        assertEquals(Bottleneck.SharedSingleTrack(0..2, advice.cycleSeconds), advice.bottleneck)
    }

    @Test
    fun equalBlocksKeepTheFirstInStopOrder() {
        val snapshot = LineCapacitySnapshot(
            hasRuns = false, isRing = false, assignedTrainsets = 1, maximumTrainsets = 1,
            roundTripSeconds = 1_500, legSeconds = listOf(300, 300, 300, 300), dwellSeconds = 60,
            terminalDwellSeconds = 120, trafficControlEnabled = true, trackCounts = listOf(1, 1),
            canMeetAtStop = listOf(false, true, false),
        )
        val advice = LineCapacityAdvisor.advise(snapshot)!!
        assertEquals(Bottleneck.SharedSingleTrack(0..1, 120 + 600 + 30), advice.bottleneck)
    }

    @Test
    fun doubleTrackSectionsAreNotABlock() {
        val snapshot = corridor(maximum = 1, trafficControl = true).copy(trackCounts = listOf(2, 1))
        val advice = LineCapacityAdvisor.advise(snapshot)!!
        // Only middle → east is single: the middle stop's two dwells, the leg both ways, the east end.
        assertEquals(Bottleneck.SharedSingleTrack(1..2, 120 + 800 + 120), advice.bottleneck)
    }

    @Test
    fun minimumHeadwayMatchesGameCore() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/ServiceLine.swift").readText()
        assertTrue(swift.contains("public static let minimumHeadwayMinutes: Int64 = ${LineCapacityAdvisor.MINIMUM_HEADWAY_MINUTES}"))
    }
}
