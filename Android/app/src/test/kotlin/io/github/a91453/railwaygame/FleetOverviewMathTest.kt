package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1715: the fleet overview's counts and the train list's line filter. */
class FleetOverviewMathTest {
    private fun line(index: Int, code: String = "L$index", color: Int = 0x00AA00) = LineSummary(
        index = index, id = 100L + index, name = "Line $index", code = code, colorRgb = color,
        isRing = false, isFreight = false, isHighSpeed = false, hasRuns = true, isOpenNow = true,
        stopCount = 4, assignedTrains = 0, activeTrains = 0, lateTrains = 0, maxLatenessSeconds = 0L,
        headwayMinutes = 6L, currentRiders = 0L, waitingAlongLine = 0L, todayBoardings = 0L,
        todayRevenueCents = 0L, todayCostCents = 0L, yesterdayBoardings = 0L, yesterdayRevenueCents = 0L,
        yesterdayCostCents = 0L, recordedPunctualityPermille = -1L, runCount = 0,
        serviceLevel = ServiceLevelKind.PEAK,
    )

    /** Rows of trains3d: (id, state). */
    private fun frame(vararg rows: Pair<Long, Int>): FloatArray {
        val out = FloatArray(rows.size * GameCoreNative.TRAIN_3D_STRIDE)
        rows.forEachIndexed { i, (id, state) ->
            val b = i * GameCoreNative.TRAIN_3D_STRIDE
            out[b] = id.toFloat()
            out[b + 1] = i * 10f
            out[b + 3] = i * -10f
            out[b + 5] = state.toFloat()
            out[b + 6] = 4f
        }
        return out
    }

    @Test
    fun emptyWorld_isAllZero_andNeverNaN() {
        val overview = FleetOverviewMath.summarize(emptyList(), FloatArray(0), 0) { null }
        assertEquals(FleetOverview.EMPTY, overview)
        assertEquals(0, overview.totalTrains)
        assertEquals(0f, overview.utilization)
        assertEquals(0, overview.utilizationPercent)
        // Lines with no train: every line listed, none active.
        val idle = FleetOverviewMath.summarize(listOf(line(0), line(1)), FloatArray(0), 0) { null }
        assertEquals(2, idle.lines.size)
        assertEquals(0, idle.activeLines)
        assertTrue(idle.lines.all { it.totalTrains == 0 && it.movingPercent == 0 && it.followTargetId == null })
        assertFalse(idle.utilization.isNaN())
    }

    @Test
    fun multiLine_countsMovingAndStopped_perLineAndNetwork() {
        val lines = listOf(line(0, "BL"), line(1, "R"), line(2, "G"))
        val trains = frame(1L to 1, 2L to 0, 3L to 1, 4L to 3, 5L to 0, 6L to 2)
        val lineOf = mapOf(1L to 0, 2L to 0, 3L to 1, 4L to 1, 5L to 1, 6L to 0)
        val overview = FleetOverviewMath.summarize(lines, trains, 6) { lineOf[it] }
        assertEquals(6, overview.totalTrains)
        assertEquals(3, overview.movingTrains) // 1, 3, 4 (state 3 = moving + empty)
        assertEquals(3, overview.stoppedTrains)
        assertEquals(2, overview.activeLines)
        assertEquals(0.5f, overview.utilization, 1e-6f)
        assertEquals(50, overview.utilizationPercent)

        val bl = overview.lines[0]
        assertEquals("BL", bl.code)
        assertEquals(3, bl.totalTrains)
        assertEquals(1, bl.movingTrains)
        assertEquals(2, bl.stoppedTrains)
        assertEquals(33, bl.movingPercent)
        // Moving ones first, then the rest in track order: the first is followed.
        assertEquals(listOf(1L, 2L, 6L), bl.trainIds)
        assertEquals(1L, bl.followTargetId)

        val r = overview.lines[1]
        assertEquals(listOf(3L, 4L, 5L), r.trainIds)
        assertEquals(2, r.movingTrains)
        assertEquals(67, r.movingPercent)

        val g = overview.lines[2]
        assertEquals(0, g.totalTrains)
        assertNull(g.followTargetId)
        assertTrue(overview.unassignedTrainIds.isEmpty())
    }

    @Test
    fun unknownAndOffListLines_areUnassigned_movingFirst() {
        val lines = listOf(line(0))
        val trains = frame(10L to 0, 11L to 1, 12L to 1, 13L to 0)
        // 10: none told; 11: on no line (-1); 12: a line the list lacks; 13: line 0.
        val lineOf = mapOf(11L to TrainLineBadgeResolver.NO_LINE, 12L to 7, 13L to 0)
        val overview = FleetOverviewMath.summarize(lines, trains, 4) { lineOf[it] }
        assertEquals(listOf(11L, 12L, 10L), overview.unassignedTrainIds)
        assertEquals(2, overview.unassignedMovingTrains)
        assertEquals(1, overview.lines.single().totalTrains)
        assertEquals(4, overview.totalTrains)
        assertEquals(1, overview.activeLines)
    }

    @Test
    fun duplicateLineIndex_isListedOnce() {
        val overview = FleetOverviewMath.summarize(listOf(line(0), line(0)), frame(1L to 1), 1) { 0 }
        assertEquals(1, overview.lines.size)
        assertEquals(1, overview.lines[0].totalTrains)
    }

    @Test
    fun countBeyondTheBuffer_andBrokenState_areSafe() {
        val trains = frame(1L to 1, 2L to 1)
        // A count larger than the rows written reads only whole rows.
        assertEquals(2, FleetOverviewMath.rowCount(trains, 50))
        assertEquals(0, FleetOverviewMath.rowCount(trains, -3))
        assertEquals(0, FleetOverviewMath.rowCount(FloatArray(5), 1))
        val broken = trains.copyOf()
        broken[5] = Float.NaN
        assertEquals(0, FleetOverviewMath.stateAt(broken, 0))
        val overview = FleetOverviewMath.summarize(listOf(line(0)), broken, 99) { 0 }
        assertEquals(2, overview.totalTrains)
        assertEquals(1, overview.movingTrains)
    }

    @Test
    fun utilization_isClampedAndFinite() {
        assertEquals(0f, FleetOverviewMath.utilization(0, 0))
        assertEquals(0f, FleetOverviewMath.utilization(5, 0))
        assertEquals(0f, FleetOverviewMath.utilization(3, -2))
        assertEquals(1f, FleetOverviewMath.utilization(9, 4))
        assertEquals(0f, FleetOverviewMath.utilization(-1, 4))
        assertEquals(0.25f, FleetOverviewMath.utilization(1, 4), 1e-6f)
        assertEquals(100, FleetOverviewMath.percent(9, 4))
        assertEquals(0, FleetOverviewMath.percent(1, 0))
    }

    @Test
    fun filterRows_allLineNoLineAndUnknown() {
        val trains = frame(1L to 1, 2L to 0, 3L to 1, 4L to 0)
        val lineOf = mapOf(1L to 0, 2L to 1, 3L to 0, 4L to 9)
        val of: (Long) -> Int? = { lineOf[it] }
        assertArrayEquals(intArrayOf(0, 1, 2, 3), FleetOverviewMath.filterRows(trains, 4, null, of))
        assertArrayEquals(intArrayOf(0, 2), FleetOverviewMath.filterRows(trains, 4, 0, of))
        assertArrayEquals(intArrayOf(1), FleetOverviewMath.filterRows(trains, 4, 1, of))
        // A line no train runs on: nothing.
        assertArrayEquals(intArrayOf(), FleetOverviewMath.filterRows(trains, 4, 5, of))
        // No known line: none of them without the list; with it, the train on line 9 the list lacks.
        assertArrayEquals(intArrayOf(), FleetOverviewMath.filterRows(trains, 4, FleetOverviewMath.FILTER_NO_LINE, of))
        assertArrayEquals(
            intArrayOf(3),
            FleetOverviewMath.filterRows(trains, 4, FleetOverviewMath.FILTER_NO_LINE, of, knownLines = setOf(0, 1)),
        )
        // A train not told yet counts as no line.
        assertArrayEquals(intArrayOf(0, 1, 2, 3), FleetOverviewMath.filterRows(trains, 4, -1, { null }))
        // Only the first rows counted.
        assertArrayEquals(intArrayOf(0), FleetOverviewMath.filterRows(trains, 2, 0, of))
        assertArrayEquals(intArrayOf(), FleetOverviewMath.filterRows(FloatArray(0), 3, null, of))
    }

    @Test
    fun filterAndSummary_agreeOnEveryLine() {
        val lines = listOf(line(0), line(1), line(2))
        val ids = (1L..40L).toList()
        val trains = frame(*ids.map { it to (it % 3).toInt() }.toTypedArray())
        val of: (Long) -> Int? = { id -> (id % 5).toInt().takeIf { it < 4 } }
        val overview = FleetOverviewMath.summarize(lines, trains, ids.size, of)
        val known = lines.map { it.index }.toSet()
        for (summary in overview.lines) {
            val rows = FleetOverviewMath.filterRows(trains, ids.size, summary.lineIndex, of, known)
            assertEquals(summary.totalTrains, rows.size)
            assertEquals(summary.trainIds.toSet(), rows.map { trainIdAt(trains, it) }.toSet())
        }
        val none = FleetOverviewMath.filterRows(trains, ids.size, FleetOverviewMath.FILTER_NO_LINE, of, known)
        assertEquals(overview.unassignedTrainIds.toSet(), none.map { trainIdAt(trains, it) }.toSet())
        assertEquals(overview.totalTrains, overview.lines.sumOf { it.totalTrains } + overview.unassignedTrainIds.size)
    }
}
