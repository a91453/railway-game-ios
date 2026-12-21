package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1727: the LED departure board ported from iOS
 * `StationDepartureBoardAdvisor` (decision 1628) and the board rules of
 * decision 1490, held to the cases `StationDepartureBoardAdvisorTests.swift`
 * pins.
 */
class StationDepartureBoardAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private val open = DepartureBoardStation("B", closed = false, isDepot = false, isSignal = false, platformCount = 2)

    private fun call(
        id: String,
        direction: BoardDirection,
        scheduled: Long,
        expected: Long = scheduled,
        destination: String = "C",
        number: Int = ShinkansenBoardRules.trainNumber(0, direction),
        kind: ShinkansenServiceClass? = null,
        japanese: Boolean = false,
        express: Boolean = false,
        platform: Int? = null,
    ) = DepartureBoardCall(
        id = id, direction = direction, number = number, kind = kind, japanese = japanese, express = express,
        trainId = null, destinationName = destination, scheduledSeconds = scheduled, expectedSeconds = expected,
        platform = platform,
    )

    // MARK: - Board rules (decision 1490)

    @Test
    fun clockWrapsPastMidnightAndCountsBackBeforeIt() {
        assertEquals("00:00", ShinkansenBoardRules.hhmm(0))
        assertEquals("00:11", ShinkansenBoardRules.hhmm(660))
        assertEquals("06:05", ShinkansenBoardRules.hhmm(6 * 3_600 + 300))
        assertEquals("00:05", ShinkansenBoardRules.hhmm(86_400 + 300))
        assertEquals("23:59", ShinkansenBoardRules.hhmm(-60))
    }

    @Test
    fun statusFollowsTheWindowThenTheDelay() {
        assertEquals(BoardStatus.Departed, ShinkansenBoardRules.departure(600, 600, 601).status)
        assertEquals(BoardStatus.Departing, ShinkansenBoardRules.departure(600, 600, 480).status)
        assertEquals(BoardStatus.OnTime, ShinkansenBoardRules.departure(600, 600, 479).status)
        val late = ShinkansenBoardRules.departure(660, 975, 400)
        assertEquals("00:11", late.hhmm)
        assertEquals(5, late.delayMinutes)
        assertEquals(BoardStatus.Delayed(5), late.status)
        // An early train is never "-1 min".
        assertEquals(0, ShinkansenBoardRules.departure(900, 800, 0).delayMinutes)
    }

    @Test
    fun downIsOddUpIsEven() {
        assertEquals(1, ShinkansenBoardRules.trainNumber(0, BoardDirection.WESTBOUND))
        assertEquals(2, ShinkansenBoardRules.trainNumber(0, BoardDirection.EASTBOUND))
        assertEquals(7, ShinkansenBoardRules.trainNumber(3, BoardDirection.WESTBOUND))
        assertTrue(ShinkansenBoardRules.validateTrainNumberParity(831, BoardDirection.WESTBOUND))
        assertFalse(ShinkansenBoardRules.validateTrainNumberParity(830, BoardDirection.WESTBOUND))
        assertFalse(ShinkansenBoardRules.validateTrainNumberParity(0, BoardDirection.EASTBOUND))
    }

    @Test
    fun sanyoAndThroughStoppingPatternsNameTheService() {
        val sanyo = ShinkansenBoardRules.SANYO_REAL_LINE
        assertEquals(ShinkansenServiceClass.KODAMA, ShinkansenBoardRules.serviceKind(sanyo, 7, 0, 6, (0..6).toList()))
        assertEquals(ShinkansenServiceClass.KODAMA, ShinkansenBoardRules.serviceKind(sanyo, 7, 6, 0, (6 downTo 0).toList()))
        assertEquals(ShinkansenServiceClass.NOZOMI, ShinkansenBoardRules.serviceKind(sanyo, 7, 0, 6, listOf(0, 1, 4, 6)))
        assertEquals(ShinkansenServiceClass.NOZOMI, ShinkansenBoardRules.serviceKind(sanyo, 7, 6, 0, listOf(6, 4, 1, 0)))
        // A partial run keeps its terminus and no name; so does a run with a set way.
        assertNull(ShinkansenBoardRules.serviceKind(sanyo, 7, 0, 5, (0..5).toList()))
        assertNull(ShinkansenBoardRules.serviceKind(sanyo, 7, 0, 6, (0..6).toList(), hasWay = true))
        val through = ShinkansenBoardRules.KYUSHU_THROUGH_REAL_LINE
        assertEquals(ShinkansenServiceClass.MIZUHO, ShinkansenBoardRules.serviceKind(through, 5, 0, 4, listOf(0, 3, 4)))
        assertEquals(ShinkansenServiceClass.SAKURA, ShinkansenBoardRules.serviceKind(through, 5, 0, 4, (0..4).toList()))
        assertEquals(
            ShinkansenServiceClass.SAKURA,
            ShinkansenBoardRules.serviceKind(through, 13, 0, 12, listOf(0, 1, 2, 3, 4, 5, 9, 10, 11, 12)),
        )
        assertNull(ShinkansenBoardRules.serviceKind("other", 7, 0, 6, (0..6).toList()))
    }

    @Test
    fun serviceNumbersComeFromTheHakataTemplatesWithParity() {
        assertEquals(830, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.KODAMA, 0, BoardDirection.EASTBOUND))
        assertEquals(831, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.KODAMA, 0, BoardDirection.WESTBOUND))
        assertEquals(833, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.KODAMA, 1, BoardDirection.WESTBOUND))
        assertEquals(1, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.NOZOMI, 0, BoardDirection.WESTBOUND))
        // Nozomi runs 1..59 then 100..199: the 30th down number is 101.
        assertEquals(101, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.NOZOMI, 30, BoardDirection.WESTBOUND))
        assertEquals(600, ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.MIZUHO, 0, BoardDirection.EASTBOUND))
        assertNull(ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.MIZUHO, 10, BoardDirection.EASTBOUND))
        assertNull(ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.HIKARI, 0, BoardDirection.EASTBOUND))
    }

    @Test
    fun corridorNamesAreFoundInAnyLanguageAndKeepTheirRegion() {
        assertEquals(35, ShinkansenBoardRules.corridorNodes.size)
        assertEquals("shin-iwakuni", ShinkansenBoardRules.corridorNode("新岩國")?.id)
        assertEquals("shin-iwakuni", ShinkansenBoardRules.corridorNode("新岩国")?.id)
        assertEquals("fukuoka", ShinkansenBoardRules.corridorNode("Hakata")?.region)
        assertEquals(34, ShinkansenBoardRules.corridorIndex("博多"))
        assertEquals("fukuoka", ShinkansenBoardRules.corridorRegion(AdvisorRailRegion.KYUSHU))
        assertEquals("jpKansai", ShinkansenBoardRules.corridorRegion(AdvisorRailRegion.KANSAI))
        assertNull(ShinkansenBoardRules.corridorRegion(AdvisorRailRegion.TAIWAN))
        assertNull(ShinkansenBoardRules.corridorRegion(null))
    }

    // MARK: - The board (decision 1628)

    @Test
    fun onlyOpenHighSpeedPassengerStationsHaveABoard() {
        assertNull(StationDepartureBoardAdvisor.board(open, false, false, false, emptyList(), 0, en))
        val board = StationDepartureBoardAdvisor.board(open, true, false, false, emptyList(), 0, en)
        assertNotNull(board)
        assertEquals("High-speed rail departures", board!!.title)
        assertTrue(board.rows(BoardDirection.WESTBOUND).isEmpty())
        assertTrue(board.rows(BoardDirection.EASTBOUND).isEmpty())
        assertEquals("No departures in this direction in the next three hours.", board.empty)
        assertNull(StationDepartureBoardAdvisor.board(open.copy(closed = true), true, false, false, emptyList(), 0, en))
        assertNull(StationDepartureBoardAdvisor.board(open.copy(isDepot = true), true, false, false, emptyList(), 0, en))
        assertNull(StationDepartureBoardAdvisor.board(open.copy(isSignal = true), true, false, false, emptyList(), 0, en))
    }

    @Test
    fun corridorBoardNeedsNoHighSpeedLineAndAddsNoRuns() {
        val board = StationDepartureBoardAdvisor.board(open, false, false, true, emptyList(), 0, ja)!!
        assertEquals("新幹線の発車案内", board.title)
        assertTrue(board.westbound.isEmpty() && board.eastbound.isEmpty())
    }

    @Test
    fun bothDirectionsInChinese() {
        val calls = listOf(
            call("d", BoardDirection.WESTBOUND, 1_260, destination = "C"),
            call("u", BoardDirection.EASTBOUND, 1_560, destination = "A"),
        )
        val board = StationDepartureBoardAdvisor.board(open, true, false, false, calls, 0, zh)!!
        val down = board.rows(BoardDirection.WESTBOUND)
        val up = board.rows(BoardDirection.EASTBOUND)
        assertEquals(listOf("00:21"), down.map { it.departureHHMM })
        assertEquals(listOf("00:26"), up.map { it.departureHHMM })
        assertEquals("往 C", down.first().destination)
        assertEquals("往 A", up.first().destination)
        assertEquals("準點", down.first().statusText)
        assertEquals("月台未定", down.first().platform)
        assertFalse(down.first().platformKnown)
        assertEquals(1, down.first().trainNumber % 2)
        assertEquals(0, up.first().trainNumber % 2)
        assertEquals("下行", board.down)
        assertEquals("上行", board.up)
        assertEquals("高鐵", down.first().service)
        assertEquals(BoardDirection.WESTBOUND, board.initialDirection)
    }

    @Test
    fun sanyoKodamaInAllThreeLanguages() {
        val number = ShinkansenBoardRules.serviceNumber(ShinkansenServiceClass.KODAMA, 0, BoardDirection.EASTBOUND)!!
        val kodama = call(
            "r", BoardDirection.EASTBOUND, 300, destination = "新岩国", number = number,
            kind = ShinkansenServiceClass.KODAMA, japanese = true,
        )
        for ((language, expected) in listOf(
            en to listOf("Shinkansen departures", "Kodama", "830", "To Shin-Iwakuni", "On time"),
            zh to listOf("新幹線發車資訊", "回聲", "830 號", "往 新岩國", "準點"),
            ja to listOf("新幹線の発車案内", "こだま", "830 号", "新岩国行き", "定刻"),
        )) {
            val board = StationDepartureBoardAdvisor.board(open, false, true, true, listOf(kodama), 0, language)!!
            assertEquals(expected[0], board.title)
            assertEquals(BoardDirection.EASTBOUND, board.initialDirection)
            val row = board.rows(BoardDirection.EASTBOUND).single()
            assertEquals(expected[1], row.service)
            assertEquals(expected[2], row.numberText)
            assertEquals(expected[3], row.destination)
            assertEquals(expected[4], row.statusText)
            assertEquals("00:05", row.departureHHMM)
        }
    }

    @Test
    fun lateTrainKeepsTheScheduledMinuteAndSaysTheDelay() {
        for ((language, text) in listOf(en to "Delayed +5 min", zh to "誤點 +5 分", ja to "遅れ +5分")) {
            val board = StationDepartureBoardAdvisor.board(
                open, true, false, false, listOf(call("late", BoardDirection.WESTBOUND, 660, 975)), 400, language,
            )!!
            val row = board.rows(BoardDirection.WESTBOUND).single()
            assertEquals(660L, row.scheduledSeconds)
            assertEquals(975L, row.expectedSeconds)
            assertEquals("00:11", row.departureHHMM)
            assertEquals(BoardStatus.Delayed(5), row.status)
            assertEquals(text, row.statusText)
            assertEquals(575L, row.secondsUntil)
            assertEquals(5, row.delayMinutes)
        }
        val origin = StationDepartureBoardAdvisor.board(
            open, true, false, false, listOf(call("go", BoardDirection.WESTBOUND, 45)), 0, zh,
        )!!
        assertEquals("即將發車", origin.rows(BoardDirection.WESTBOUND).single().statusText)
    }

    @Test
    fun departedStaysOneMinuteAndTheHorizonIsThreeHours() {
        val calls = listOf(
            call("gone", BoardDirection.WESTBOUND, 1_000),
            call("far", BoardDirection.WESTBOUND, 1_030 + 3 * 3_600 + 1),
            call("edge", BoardDirection.WESTBOUND, 1_030 + 3 * 3_600),
        )
        val board = StationDepartureBoardAdvisor.board(open, true, false, false, calls, 1_030, ja)!!
        val rows = board.rows(BoardDirection.WESTBOUND)
        assertEquals(listOf("gone"), rows.filter { it.status == BoardStatus.Departed }.map { it.id })
        assertEquals("発車済", rows.first().statusText)
        assertEquals(0L, rows.first().secondsUntil)
        assertFalse(rows.any { it.id == "far" })
        assertTrue(rows.any { it.id == "edge" })
        val later = StationDepartureBoardAdvisor.board(open, true, false, false, calls, 1_061, ja)!!
        assertFalse(later.rows(BoardDirection.WESTBOUND).any { it.id == "gone" })
    }

    @Test
    fun rowsAreSoonestFirstThenByNumberAndAtMostSix() {
        val calls = (0 until 9).map { i ->
            call("c$i", BoardDirection.WESTBOUND, 600L + (i / 2) * 60L, number = 99 - i * 2)
        }
        val rows = StationDepartureBoardAdvisor.board(open, true, false, false, calls, 0, en)!!.westbound
        assertEquals(ShinkansenBoardRules.ROWS_PER_DIRECTION, rows.size)
        assertEquals(listOf("c1", "c0", "c3", "c2", "c5", "c4"), rows.map { it.id })
    }

    @Test
    fun aOnePlatformStationNamesItAndExpressIsNamed() {
        val single = open.copy(platformCount = 1)
        val express = call("x", BoardDirection.WESTBOUND, 600, express = true)
        for ((language, platform, service) in listOf(
            Triple(en, "Platform 1", "Express"),
            Triple(zh, "第 1 月台", "快車"),
            Triple(ja, "1番線", "優等列車"),
        )) {
            val row = StationDepartureBoardAdvisor.board(single, true, false, false, listOf(express), 0, language)!!
                .rows(BoardDirection.WESTBOUND).single()
            assertEquals(platform, row.platform)
            assertTrue(row.platformKnown)
            assertEquals(service, row.service)
        }
        val routed = StationDepartureBoardAdvisor.board(
            open, true, false, false, listOf(call("p", BoardDirection.WESTBOUND, 600, platform = 2)), 0, ja,
        )!!
        assertEquals("2番線", routed.westbound.single().platform)
        assertEquals("番線未定", StationDepartureBoardAdvisor.board(
            open, true, false, false, listOf(call("q", BoardDirection.WESTBOUND, 600)), 0, ja,
        )!!.westbound.single().platform)
    }

    @Test
    fun boardSentencesAvoidDecision1645Terms() {
        val source = StringsAndWiringTestSources.source("StationDepartureBoardAdvisor.kt")
        for (term in listOf("折返し", "閉そく", "台湾鉄道", "台北メトロ")) assertFalse(term, source.contains(term))
    }
}
