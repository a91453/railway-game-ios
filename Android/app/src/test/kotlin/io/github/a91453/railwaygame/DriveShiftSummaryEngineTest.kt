package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DriveShiftSummaryEngine.LegKey
import io.github.a91453.railwaygame.DrivenRun.Grade
import io.github.a91453.railwaygame.DrivenRun.Marks
import io.github.a91453.railwaygame.DrivenRun.Outcome
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2440: a shift's sums and words, by the cases of `DriveShiftSummaryTests` and `DriveShiftTextTests`. */
class DriveShiftSummaryEngineTest {
    private val english = AdvisorLanguage.ENGLISH
    private val chinese = AdvisorLanguage.TRADITIONAL_CHINESE
    private val japanese = AdvisorLanguage.JAPANESE

    private fun run(outcome: Outcome = Outcome.STOPPED, offset: Long = 0, lateness: Long = 0, overspeed: Long = 0, emergency: Boolean = false) =
        DrivenRun(train = 7, outcome = outcome, offset = offset, lateness = lateness, overspeed = overspeed, usedEmergency = emergency)

    private fun key(leg: Int) = LegKey(7, leg, leg * 600L)

    private fun DriveShiftSummary.settled(leg: Int, outcome: Outcome = Outcome.STOPPED, offset: Long, lateness: Long, marks: Marks) =
        recording(run(outcome, offset, lateness), key(leg), marks)

    /** Three stops: an A 1.2 m past and 12 s late, an S on the mark and on time, and a missed stop (D). */
    private val threeStops = DriveShiftSummary()
        .settled(1, offset = 77, lateness = 12_400, marks = Marks(40, 30, 20))
        .settled(2, offset = -16, lateness = 0, marks = Marks(50, 30, 20))
        .settled(3, Outcome.PASSED, offset = 0, lateness = 0, marks = Marks(0, 0, 0))

    @Test fun theSwiftSourceIsTheOnePorted() {
        assertSwiftSource("Sources/GamePresentation/DriveShiftSummary.swift", "1d52566825d028c2520b5df25ef8128117d90c1b020e5b9846448d8bf7d9bc04")
        assertSwiftSource("Sources/GamePresentation/DriveShiftText.swift", "8bf9e8544ea79588707651c9407c028d69e632f806a76c9e8afb1b09b2ccdca1")
    }

    @Test fun marksGradesAndSignedErrorsAreSummed_andTheSameLegOnce() {
        val runs = listOf(
            run(offset = -32, lateness = 500),
            run(offset = 128, lateness = -20_000, overspeed = 2_000, emergency = true),
            run(offset = -640, lateness = -500),
        )
        var shift = DriveShiftSummary()
        for ((index, run) in runs.withIndex()) {
            shift = shift.recording(run, key(index + 1))
            assertEquals("told twice", shift, shift.recording(run, key(index + 1)))
            assertTrue(key(index + 1) in shift)
        }
        assertEquals(3, shift.legCount)
        assertEquals(runs.sumOf { it.marks.position }, shift.position)
        assertEquals(runs.sumOf { it.marks.time }, shift.time)
        assertEquals(46L, shift.handling)
        assertEquals(mapOf(Grade.S to 1, Grade.B to 2), shift.gradeCounts)
        assertEquals(-32L, shift.bestStopOffset)
        assertEquals(-640L, shift.worstStopOffset)
        assertEquals("the earlier of two as near", 500L, shift.bestScheduleDelta)
        assertEquals(-20_000L, shift.worstScheduleDelta)
        assertEquals("another train's", shift, shift.recording(run().copy(train = 8), key(4)))
    }

    @Test fun aMissedStopCountsWithNoPlaceOrTimeOfItsOwn() {
        for (outcome in listOf(Outcome.PASSED, Outcome.TIMED_OUT)) {
            val shift = DriveShiftSummary().recording(run(outcome, offset = 4_000, lateness = 90_000), key(1))
            assertEquals(1, shift.legCount)
            assertEquals(mapOf(Grade.D to 1), shift.gradeCounts)
            assertEquals(0L, shift.totalMarks)
            assertNull(shift.bestStopOffset)
            assertNull(shift.worstScheduleDelta)
        }
        // As far off as a number goes either way.
        val far = DriveShiftSummary().recording(run(offset = Long.MAX_VALUE), key(1)).recording(run(offset = Long.MIN_VALUE), key(2), Marks(0, 0, 0))
        assertEquals(Long.MIN_VALUE, far.worstStopOffset)
        assertEquals(Long.MAX_VALUE, far.bestStopOffset)
    }

    @Test fun theStopNumberShowsFromTheSecondStopOn() {
        for (settled in listOf(-1, 0)) assertNull(DriveShiftSummaryEngine.stopNumberText(settled, english))
        assertEquals("Shift stop 2", DriveShiftSummaryEngine.stopNumberText(1, english))
        assertEquals("本班第 3 站", DriveShiftSummaryEngine.stopNumberText(2, chinese))
        assertEquals("乗務3駅目", DriveShiftSummaryEngine.stopNumberText(2, japanese))
    }

    @Test fun anEmptyShiftSaysNothing() {
        val shift = DriveShiftSummary()
        assertNull(shift.grade)
        assertNull(shift.gradesText)
        assertNull(shift.progressText(english))
        val report = shift.report(english)
        assertNull(report.grade)
        assertNull(report.stopping)
        assertNull(report.timing)
    }

    @Test fun theProgressLineCountsStopsAndMarks() {
        val one = DriveShiftSummary().settled(1, offset = 0, lateness = 0, marks = Marks(40, 30, 20))
        assertEquals("Shift: 1 stop · 90 points", one.progressText(english))
        assertEquals("Shift: 3 stops · 190 points", threeStops.progressText(english))
        assertEquals("本班：3 站 · 190 分", threeStops.progressText(chinese))
        assertEquals("この乗務：3駅 · 190点", threeStops.progressText(japanese))
    }

    @Test fun theReportNamesTheBestAndWorstStops() {
        assertEquals(190L, threeStops.totalMarks)
        // 190 over three stops is 63 a stop: a C, by the world's bands.
        assertEquals(Grade.C, threeStops.grade)
        assertEquals("S×1 · A×1 · D×1", threeStops.gradesText)
        assertEquals(
            DriveShiftSummaryEngine.ReportText(
                title = "Shift Report", grade = "C", summary = "3 stops · 190 points", grades = "S×1 · A×1 · D×1",
                stopping = "Stopping: best on the mark, worst 1.2 m past", timing = "Timing: best On time, worst 12 s late",
            ),
            threeStops.report(english),
        )
        val said = threeStops.report(chinese)
        assertEquals("當班總評", said.title)
        assertEquals("停車：最佳 對準停車點，最差 超過 1.2 m", said.stopping)
        assertEquals("乗務総評", threeStops.report(japanese).title)
        assertEquals("停止：最良 停止位置ぴったり、最悪 1.2 m超過", threeStops.report(japanese).stopping)
    }

    @Test fun oneStoppedLegReadsOnce() {
        val shift = DriveShiftSummary()
            .settled(1, offset = -154, lateness = -3_000, marks = Marks(30, 20, 10))
            .settled(2, Outcome.TIMED_OUT, offset = 0, lateness = 0, marks = Marks(0, 0, 0))
        assertEquals("Stopping: 2.4 m short", shift.report(english).stopping)
        assertEquals("Timing: 3 s early", shift.report(english).timing)
        assertEquals("C×1 · D×1", shift.gradesText)
    }

    @Test fun halfAMetreIsStillOnTheMark() {
        assertEquals("on the mark", DriveShiftSummaryEngine.offsetText(32, english))
        assertEquals("0.5 m past", DriveShiftSummaryEngine.offsetText(33, english))
        assertEquals("未到 0.5 m", DriveShiftSummaryEngine.offsetText(-33, chinese))
        assertEquals("a half second is rounded away from nothing", "1 s late", DriveShiftSummaryEngine.timingText(500, english))
        assertEquals("On time", DriveShiftSummaryEngine.timingText(499, english))
    }
}
