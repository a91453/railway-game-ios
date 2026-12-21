package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1729: the Kotlin port of iOS decisions 1543 (the terminus
 * turnaround engine) and 1621 (the timetable's turnaround card), pinned to
 * iOS `TerminusTurnaroundCrewTests` and `TimetableTurnaroundAdvisorTests`.
 * iOS train types map to their stock class: C381 and the B-type metro car
 * are urban commuter, the high-speed train a limited express, EMU3000 a
 * reserved-seat express.
 */
class TimetableTurnaroundAdvisorTest {
    private val urban = TerminusTurnaroundStockClass.URBAN_COMMUTER
    private val express = TerminusTurnaroundStockClass.LIMITED_EXPRESS
    private val reserved = TerminusTurnaroundStockClass.TRA_RESERVED

    private fun advice(
        stock: TerminusTurnaroundStockClass,
        cars: Int,
        stop: Int,
        late: Int = 0,
        platform: Int = 300,
        language: AdvisorLanguage = AdvisorLanguage.TRADITIONAL_CHINESE,
    ): TimetableTurnaroundSummary {
        val summary = TimetableTurnaroundAdvisor.summary(stock, cars, stop, late, platform, language)
        assertNotNull(summary)
        return summary!!
    }

    @Test
    fun registryHoldsTogetherAndEverySixteenWorkedCaseMatchesItsLine() {
        assertEquals(emptyList<String>(), TerminusTurnaroundCrewSpec.problems())
        val outcomes = TerminusTurnaroundCrewEngine.auditStandardCases()
        assertEquals(16, outcomes.size)
        for (outcome in outcomes) assertEquals(outcome.id, outcome.expectedLine, outcome.actualLine)
        assertTrue(outcomes.all { it.passed })
    }

    @Test
    fun turnaroundPartsFollowTheIntegerFormulas() {
        assertEquals(220, TerminusTurnaroundCrewEngine.trainLengthM(11, urban))
        assertEquals(189, TerminusTurnaroundCrewEngine.trainLengthM(9, express))
        assertEquals(176, TerminusTurnaroundCrewEngine.crewWalkSec(220))
        assertEquals(236, TerminusTurnaroundCrewEngine.sameDriverEndChangeSec(220))
        assertEquals(206, TerminusTurnaroundCrewEngine.relaySavingSec(220))
        // A ceiling: 1 m is 0.8 s of walking, 2 m 1.6 s.
        assertEquals(1, TerminusTurnaroundCrewEngine.crewWalkSec(1))
        assertEquals(2, TerminusTurnaroundCrewEngine.crewWalkSec(2))
        assertEquals(510, TerminusTurnaroundCrewEngine.requiredTurnaroundSec(90, 212, 420))
        assertEquals(TurnaroundFlag.entries, TerminusTurnaroundCrewEngine.ordered(TurnaroundFlag.entries.reversed()))
    }

    @Test
    fun normalMinimumIncludesOnlyTheSlowerParallelTask() {
        val metro = advice(urban, cars = 4, stop = 180, platform = 80)
        assertEquals(TurnaroundStatusCode.ON_TIME, metro.decision.statusCode)
        assertEquals(80, metro.decision.trainLengthM)
        assertEquals(30, metro.decision.deboardClearanceSec)
        assertEquals(124, metro.decision.endChangeSec)
        assertEquals(60, metro.decision.cabinTurnaroundSec)
        assertEquals(154, metro.minimumSec)
        assertEquals(94, metro.relaySavingSec)
        assertEquals("折返餘裕 26 秒", metro.conclusion)

        val fast = advice(express, cars = 12, stop = 540)
        assertEquals(252, fast.decision.trainLengthM)
        assertEquals(262, fast.decision.endChangeSec)
        assertEquals(232, fast.relaySavingSec)
        assertEquals(510, fast.minimumSec)
        val emu = advice(reserved, cars = 12, stop = 1_020)
        assertEquals(1_020, emu.minimumSec)
        assertEquals(222, emu.relaySavingSec)
        assertEquals(TurnaroundStatusCode.ON_TIME, emu.decision.statusCode)
    }

    @Test
    fun delayConsumesSlackThenRelayHelpsOnlyUntilTheCabinIsReady() {
        val tight = advice(urban, cars = 4, stop = 180, late = 90)
        assertEquals(TurnaroundStatusCode.RECOVERED, tight.decision.statusCode)
        assertEquals(listOf(TurnaroundFlag.CREW_RELAY_SWAP), tight.decision.flags)
        assertEquals(90, tight.decision.availableBufferSec)
        assertEquals(90, tight.decision.requiredTurnaroundSec)
        assertEquals(64, tight.decision.recoveredSec)
        assertEquals(94, tight.relaySavingSec)
        assertTrue(tight.conclusion.contains("接力換班"))
        assertTrue(tight.parallelText.contains("2 分 4 秒"))

        val missed = advice(urban, cars = 4, stop = 180, late = 151)
        assertEquals(TurnaroundStatusCode.DELAYED_OUTBOUND, missed.decision.statusCode)
        assertEquals(61, missed.decision.outboundDelaySec)
        assertEquals("預估回程誤點 2 分", missed.statusText)
        assertEquals(
            "折り返し列車は約 2 分遅れの見込み",
            advice(urban, cars = 4, stop = 180, late = 151, language = AdvisorLanguage.JAPANESE).statusText,
        )
        val early = advice(urban, cars = 4, stop = 120, late = -34)
        assertEquals(TurnaroundStatusCode.ON_TIME, early.decision.statusCode)
        assertEquals(154, early.decision.availableBufferSec)
    }

    @Test
    fun longCleanDoesNotWasteARelayDriver() {
        val tight = advice(express, cars = 12, stop = 540, late = 90)
        assertEquals(TurnaroundStatusCode.RECOVERED, tight.decision.statusCode)
        assertEquals(listOf(TurnaroundFlag.MINOR_CLEANING_SKIPPED), tight.decision.flags)
        assertEquals(360, tight.decision.cabinTurnaroundSec)
        assertEquals(450, tight.decision.requiredTurnaroundSec)
        assertEquals(510, tight.minimumSec)
        assertTrue(tight.conclusion.contains("縮短客室整備"))
        val late = advice(express, cars = 12, stop = 540, late = 240)
        assertEquals(90, late.decision.outboundDelaySec)
        assertEquals(120, late.decision.recoveredSec)
    }

    @Test
    fun shortAndMissingPlatformsDoNotReportZeroMinutesOfWork() {
        val short = advice(reserved, cars = 12, stop = 1_200, platform = 239)
        assertEquals(TurnaroundStatusCode.REJECTED, short.decision.statusCode)
        assertEquals(listOf(TurnaroundFlag.TRAIN_LONGER_THAN_PLATFORM), short.decision.flags)
        assertEquals(1_020, short.minimumSec)
        assertEquals("列車 240 公尺 · 月台 239 公尺", short.conclusion)
        val absent = advice(urban, cars = 4, stop = 180, platform = 0)
        assertEquals(listOf(TurnaroundFlag.NO_PLATFORM), absent.decision.flags)
        assertNotEquals(short.statusText, absent.statusText)
    }

    @Test
    fun allCardFieldsAreLocalizedAcrossOutcomes() {
        data class Case(val stock: TerminusTurnaroundStockClass, val cars: Int, val delay: Int, val platform: Int)
        val cases = listOf(
            Case(urban, 4, 0, 100), Case(urban, 4, 60, 100), Case(urban, 4, 190, 100),
            Case(express, 12, 90, 300), Case(express, 12, 240, 300), Case(reserved, 12, 901, 300),
            Case(reserved, 12, 0, 239), Case(urban, 4, 0, 0),
        )
        for (case in cases) {
            fun fields(language: AdvisorLanguage): List<String> {
                val card = advice(case.stock, case.cars, if (case.cars == 4) 180 else 540, case.delay, case.platform, language)
                return listOf(
                    card.title, card.statusText, card.conclusion, card.windowText, card.minimumText,
                    card.clearanceText, card.parallelText, card.relayText,
                )
            }
            val english = fields(AdvisorLanguage.ENGLISH)
            assertTrue(english.all { it.isNotEmpty() })
            for (language in listOf(AdvisorLanguage.TRADITIONAL_CHINESE, AdvisorLanguage.JAPANESE)) {
                for ((translated, original) in fields(language).zip(english)) {
                    assertFalse(translated.isBlank())
                    assertNotEquals(original, translated)
                    assertFalse(translated, translated.contains(" min"))
                }
            }
        }
    }

    @Test
    fun stationTitleAndArrivalWindowMatchTheWorldCards() {
        // iOS testEditorUsesTheNextReversalOrTheAssignedShortWorking: the title with the station.
        val english = TimetableTurnaroundAdvisor.summary(urban, 4, 180, 0, 80, AdvisorLanguage.ENGLISH, stationName = "Beta")!!
        assertEquals("Terminus turnaround · Beta", english.title)
        val japanese = TimetableTurnaroundAdvisor.summary(urban, 4, 120, 0, 80, AdvisorLanguage.JAPANESE, stationName = "Beta")!!
        assertEquals("終着駅での折り返し整備 · Beta", japanese.title)
        assertEquals(TurnaroundStatusCode.RECOVERED, japanese.decision.statusCode)
        assertEquals(120, japanese.decision.availableBufferSec)
        // iOS testAtTheTerminusUsesActualArrivalInTheCurrentCycle: a minute late on a three-minute stop.
        val card = TimetableTurnaroundAdvisor.summary(urban, 4, 180, 60, 100, AdvisorLanguage.TRADITIONAL_CHINESE)!!
        assertEquals(120, card.decision.availableBufferSec)
        assertEquals(listOf(TurnaroundFlag.CREW_RELAY_SWAP), card.decision.flags)
        assertEquals("排定停留 3 分 · 晚到 1 分 · 可用 2 分", card.windowText)
        // An estimated stop and a train past its departure.
        val past = TimetableTurnaroundAdvisor.summary(
            urban, 4, 60, 90, 100, AdvisorLanguage.ENGLISH, estimated = true,
        )!!
        assertEquals("Estimated stop 1 min · 1 min 30 s late · Past departure by 30 s", past.windowText)
        val early = TimetableTurnaroundAdvisor.summary(urban, 4, 180, -30, 100, AdvisorLanguage.JAPANESE)!!
        assertEquals("所定停車時間 3分 · 30秒早着 · 残り3分30秒", early.windowText)
    }

    @Test
    fun durationTextInThreeLanguages() {
        val cases = listOf(16L to listOf("16 s", "16 秒", "16秒"), 420L to listOf("7 min", "7 分", "7分"),
            424L to listOf("7 min 4 s", "7 分 4 秒", "7分4秒"))
        for ((seconds, texts) in cases) {
            assertEquals(texts[0], TimetableTurnaroundAdvisor.durationText(seconds, AdvisorLanguage.ENGLISH))
            assertEquals(texts[1], TimetableTurnaroundAdvisor.durationText(seconds, AdvisorLanguage.TRADITIONAL_CHINESE))
            assertEquals(texts[2], TimetableTurnaroundAdvisor.durationText(seconds, AdvisorLanguage.JAPANESE))
        }
    }

    @Test
    fun invalidFormationsAndOverflowingWindowsGiveNoCard() {
        assertNull(TimetableTurnaroundAdvisor.summary(urban, 0, 180, 0, 100, AdvisorLanguage.ENGLISH))
        assertNull(TimetableTurnaroundAdvisor.summary(urban, 17, 180, 0, 400, AdvisorLanguage.ENGLISH))
        assertNull(TimetableTurnaroundAdvisor.summary(urban, 4, -1, 0, 100, AdvisorLanguage.ENGLISH))
        assertNull(TimetableTurnaroundAdvisor.summary(urban, 4, 10, Int.MIN_VALUE, 100, AdvisorLanguage.ENGLISH))
        assertNull(TimetableTurnaroundAdvisor.summary(urban, 4, 0, Int.MAX_VALUE, 100, AdvisorLanguage.ENGLISH))
        assertNotNull(TimetableTurnaroundAdvisor.summary(urban, 16, Int.MAX_VALUE, 0, 400, AdvisorLanguage.ENGLISH))
    }

    @Test
    fun arrivalDelayAtTheLongLimitRejectsOnlyOverflowingTimes() {
        assertEquals(0L, TimetableTurnaroundAdvisor.arrivalDelay(Long.MAX_VALUE, 0L, 1L, Long.MAX_VALUE))
        assertEquals(-Long.MAX_VALUE, TimetableTurnaroundAdvisor.arrivalDelay(0L, Long.MAX_VALUE, 0L, null))
        assertNull(TimetableTurnaroundAdvisor.arrivalDelay(Long.MAX_VALUE, 0L, 2L, Long.MAX_VALUE))
        assertNull(TimetableTurnaroundAdvisor.arrivalDelay(Long.MAX_VALUE, 1L, 1L, Long.MAX_VALUE))
        assertNull(TimetableTurnaroundAdvisor.arrivalDelay(Long.MIN_VALUE, 1L, 0L, null))
    }
}
