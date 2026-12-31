package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.ShinkansenBoardLanguage.EN
import io.github.a91453.railwaygame.ShinkansenBoardLanguage.JA
import io.github.a91453.railwaygame.ShinkansenBoardLanguage.ZH_HANT
import io.github.a91453.railwaygame.ShinkansenDepartureBoardEngine as Engine
import io.github.a91453.railwaygame.ShinkansenDirection.EASTBOUND
import io.github.a91453.railwaygame.ShinkansenDirection.WESTBOUND
import io.github.a91453.railwaygame.ShinkansenServiceClass.HIKARI
import io.github.a91453.railwaygame.ShinkansenServiceClass.KODAMA
import io.github.a91453.railwaygame.ShinkansenServiceClass.MIZUHO
import io.github.a91453.railwaygame.ShinkansenServiceClass.NOZOMI
import io.github.a91453.railwaygame.ShinkansenServiceClass.SAKURA
import io.github.a91453.railwaygame.Map3DCorridorRegion.FUKUOKA
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_KANSAI
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_NAGOYA
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_SANYO
import io.github.a91453.railwaygame.Map3DCorridorRegion.JP_TOKYO

/**
 * Decision 2090: Android verification and cross-platform drift lock for
 * [ShinkansenDepartureBoardEngine] and ShinkansenDepartureBoardSpec.kt, the
 * copy of iOS's decision 1490 board.
 *
 * Every test of iOS's ShinkansenDepartureBoardTests is here with the same
 * values. The last part reads the two Swift files (and iOS's test, and the
 * portal catalogue) as text and holds every constant, station, portal,
 * template, word, enum case, script form and worked number to them.
 */
class ShinkansenDepartureBoardEngineTest {
    private fun makeRun(
        serviceClass: ShinkansenServiceClass,
        number: Int,
        direction: ShinkansenDirection,
        origin: String,
        minute: Int,
        day: Int = 0,
        delay: Int = 0,
    ): ShinkansenScheduledRun = ShinkansenScheduledRun.of(serviceClass, number, direction, origin, day, minute, delay)
        ?: error("$serviceClass $number is not a valid run")

    /** The morning of the board tests: every class both ways, Nozomi 3 fifteen minutes late. */
    private val morning: List<ShinkansenScheduledRun> = listOf(
        makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 6 * 60),
        makeRun(HIKARI, 501, WESTBOUND, "tokyo", 6 * 60 + 3),
        makeRun(KODAMA, 701, WESTBOUND, "tokyo", 6 * 60 + 6),
        makeRun(NOZOMI, 61, WESTBOUND, "tokyo", 6 * 60 + 10),
        makeRun(NOZOMI, 3, WESTBOUND, "tokyo", 6 * 60 + 20, delay = 900),
        makeRun(HIKARI, 581, WESTBOUND, "tokyo", 6 * 60 + 33),
        makeRun(MIZUHO, 601, WESTBOUND, "shin-osaka", 6 * 60),
        makeRun(KODAMA, 831, WESTBOUND, "shin-osaka", 6 * 60 + 5),
        makeRun(SAKURA, 541, WESTBOUND, "shin-osaka", 6 * 60 + 15),
        makeRun(NOZOMI, 2, EASTBOUND, "hakata", 6 * 60),
        makeRun(KODAMA, 830, EASTBOUND, "hakata", 6 * 60 + 5),
        makeRun(MIZUHO, 600, EASTBOUND, "hakata", 6 * 60 + 10),
        makeRun(SAKURA, 540, EASTBOUND, "hakata", 6 * 60 + 30),
        makeRun(HIKARI, 500, EASTBOUND, "shin-osaka", 6 * 60),
        makeRun(KODAMA, 700, EASTBOUND, "shin-osaka", 6 * 60 + 2),
        makeRun(NOZOMI, 200, EASTBOUND, "shin-osaka", 6 * 60 + 9),
        makeRun(NOZOMI, 60, EASTBOUND, "hiroshima", 6 * 60 + 5),
    )

    private fun board(
        station: String,
        direction: ShinkansenDirection,
        now: Int = 0,
        limit: Int = 20,
        runs: List<ShinkansenScheduledRun>? = null,
        language: ShinkansenBoardLanguage = JA,
    ): List<ShinkansenBoardRow> = Engine.buildDepartureBoard(station, direction, now, runs ?: morning, limit, language)

    private fun overlaps(a: IntRange, b: IntRange) = a.first <= b.last && b.first <= a.last

    // Corridor

    @Test
    fun corridorHas35StationsInOrderInDecision1245sRegions() {
        val nodes = ShinkansenCorridor.NODES
        assertEquals(35, nodes.size)
        assertEquals(35, nodes.map { it.id }.toSet().size)
        assertEquals("tokyo", nodes.first().id)
        assertEquals("hakata", nodes.last().id)
        assertEquals(16, ShinkansenCorridor.SHIN_OSAKA_INDEX)
        assertEquals(0, nodes.first().operatingMetres)
        assertEquals(552_600, nodes[16].operatingMetres)
        assertEquals(1_174_900, nodes.last().operatingMetres)
        for ((east, west) in nodes.zipWithNext()) {
            assertTrue("${east.id} → ${west.id}", east.operatingMetres < west.operatingMetres)
        }
        val expected = mapOf(
            "atami" to JP_TOKYO, "mishima" to JP_NAGOYA, "gifu-hashima" to JP_NAGOYA, "maibara" to JP_KANSAI,
            "shin-osaka" to JP_KANSAI, "shin-kobe" to JP_KANSAI, "nishi-akashi" to JP_SANYO, "hiroshima" to JP_SANYO,
            "shin-iwakuni" to FUKUOKA, "hakata" to FUKUOKA,
        )
        for ((id, region) in expected) assertEquals(id, region, ShinkansenCorridor.node(id)?.region)
        val order = mutableListOf<Map3DCorridorRegion>()
        for (node in nodes) if (order.lastOrNull() != node.region) order += node.region
        assertEquals(listOf(JP_TOKYO, JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA), order)
        assertTrue(nodes.all { it.region.isJapanRegion })
    }

    @Test
    fun portalMarksFallBetweenTheStationsWhoseRegionsChange() {
        val marks = ShinkansenCorridor.PORTAL_MARKS
        assertEquals(
            listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"),
            marks.map { it.portalID },
        )
        val nodes = ShinkansenCorridor.NODES
        for (mark in marks) {
            val east = ShinkansenCorridor.index(mark.eastNodeID)!!
            val west = ShinkansenCorridor.index(mark.westNodeID)!!
            assertEquals(mark.portalID, east + 1, west)
            assertNotEquals(mark.portalID, nodes[east].region, nodes[west].region)
            assertTrue(mark.portalID, mark.operatingMetres > nodes[east].operatingMetres)
            assertTrue(mark.portalID, mark.operatingMetres < nodes[west].operatingMetres)
        }
        // Every change of region along the corridor has its mark.
        val changes = nodes.zipWithNext().filter { it.first.region != it.second.region }.map { it.first.id }
        assertEquals(marks.map { it.eastNodeID }, changes)
    }

    @Test
    fun segmentRunSecondsAreTheStandardSpeeds() {
        val seconds = ShinkansenCorridor.SEGMENT_RUN_SECONDS
        assertEquals(34, seconds.size)
        assertTrue(seconds.all { it > 0 })
        assertEquals(188, seconds[0]) // Tokyo–Shinagawa, 6.8 km at 130 km/h
        assertEquals(849, seconds[33]) // Kokura–Hakata, 67.2 km at 285 km/h
        assertEquals(listOf(130, 130, 255, 255), (0..3).map(ShinkansenCorridor::runningSpeedKmh))
        assertEquals(255, ShinkansenCorridor.runningSpeedKmh(15))
        assertEquals(285, ShinkansenCorridor.runningSpeedKmh(16))
    }

    // Train numbers and templates

    @Test
    fun westboundIsOddAndEastboundEven() {
        assertTrue(Engine.validateTrainNumberParity(1, WESTBOUND))
        assertTrue(Engine.validateTrainNumberParity(2, EASTBOUND))
        assertFalse(Engine.validateTrainNumberParity(2, WESTBOUND))
        assertFalse(Engine.validateTrainNumberParity(1, EASTBOUND))
        assertFalse(Engine.validateTrainNumberParity(0, EASTBOUND))
        assertFalse(Engine.validateTrainNumberParity(-1, WESTBOUND))
        assertNull(ShinkansenScheduledRun.of(NOZOMI, 2, WESTBOUND, departureMinuteOfDay = 360))
        assertNull(ShinkansenScheduledRun.of(SAKURA, 541, EASTBOUND, departureMinuteOfDay = 360))
        assertNotNull(ShinkansenScheduledRun.of(SAKURA, 540, EASTBOUND, departureMinuteOfDay = 360))
    }

    @Test
    fun templatesCoverEachClassWithoutOverlap() {
        for (serviceClass in ShinkansenServiceClass.entries) {
            val templates = ShinkansenTrainTemplate.ALL.filter { it.serviceClass == serviceClass }
            assertFalse("$serviceClass", templates.isEmpty())
            val ranges = templates.flatMap { it.numberRanges }
            for ((i, a) in ranges.withIndex()) {
                for (b in ranges.drop(i + 1)) assertFalse("$serviceClass $a $b", overlaps(a, b))
            }
        }
        for (template in ShinkansenTrainTemplate.ALL) {
            val indices = template.stopIDs.mapNotNull(ShinkansenCorridor::index)
            assertEquals(template.id, template.stopIDs.size, indices.size)
            assertEquals(template.id, indices.sorted(), indices)
            assertEquals(template.id, indices.size, indices.toSet().size)
            assertEquals(
                template.id,
                template.serviceClass == MIZUHO || template.serviceClass == SAKURA,
                template.westThroughDestination != null,
            )
        }
        fun cars(c: ShinkansenServiceClass, n: Int) = ShinkansenTrainTemplate.resolve(c, n)?.carCount
        assertEquals(16, cars(NOZOMI, 1))
        assertEquals(16, cars(NOZOMI, 199))
        assertEquals(16, cars(HIKARI, 501))
        assertEquals(16, cars(KODAMA, 701))
        assertEquals(8, cars(KODAMA, 831))
        assertEquals(8, cars(MIZUHO, 601))
        assertEquals(8, cars(SAKURA, 541))
        assertEquals("hiroshima", ShinkansenTrainTemplate.resolve(NOZOMI, 61)?.stopIDs?.last())
        assertEquals("okayama", ShinkansenTrainTemplate.resolve(HIKARI, 581)?.stopIDs?.last())
        assertNull(ShinkansenTrainTemplate.resolve(NOZOMI, 301))
        assertNull(ShinkansenTrainTemplate.resolve(KODAMA, 801))
        assertNull(ShinkansenTrainTemplate.resolve(MIZUHO, 621))
        assertEquals(120, ShinkansenTrainTemplate.resolve(SAKURA, 541)?.dwell("hakata"))
        assertEquals(60, ShinkansenTrainTemplate.resolve(SAKURA, 541)?.dwell("kokura"))
        assertEquals(60, ShinkansenTrainTemplate.resolve(NOZOMI, 1)?.dwell("hakata"))
    }

    @Test
    fun runRejectsOutOfRangeValues() {
        fun make(origin: String? = null, day: Int = 0, minute: Int = 360, delay: Int = 0) =
            ShinkansenScheduledRun.of(NOZOMI, 1, WESTBOUND, origin, day, minute, delay)
        assertEquals("tokyo", make()?.originStationID)
        assertNotNull(make("nagoya"))
        assertNull(make(minute = 1_440))
        assertNull(make(minute = -1))
        assertNull(make(delay = -1))
        assertNull(make(day = -1))
        assertNull(make(day = ShinkansenScheduledRun.MAXIMUM_SERVICE_DAY + 1))
        assertNotNull(make(day = ShinkansenScheduledRun.MAXIMUM_SERVICE_DAY))
        assertNull(make(delay = ShinkansenScheduledRun.SECONDS_PER_DAY + 1))
        assertNull(make("odawara")) // not a Nozomi stop
        assertNull(make("hakata")) // its last stop
        assertNull(make("kagoshima-chuo")) // not in the corridor
        assertEquals(120, make(delay = 60)?.withDelay(120)?.delaySeconds)
        assertNull(make()?.withDelay(-5))
    }

    // Run times and portals

    @Test
    fun nozomi1TokyoToHakata() {
        val estimate = Engine.estimateStopTimes(makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 360))!!
        assertEquals(
            listOf("tokyo", "shinagawa", "shin-yokohama", "nagoya", "kyoto", "shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"),
            estimate.stops.map { it.stationID },
        )
        assertNull(estimate.stops.first().scheduledArrivalSeconds)
        assertEquals(21_600, estimate.stops.first().scheduledDepartureSeconds)
        assertEquals(30_541, estimate.stops[5].scheduledDepartureSeconds) // Shin-Osaka 08:29
        assertEquals(39_093, estimate.stops.last().scheduledArrivalSeconds) // Hakata 10:51
        assertTrue(estimate.stops.last().isLastStop)
        val times = estimate.stops.flatMap { listOfNotNull(it.scheduledArrivalSeconds, it.scheduledDepartureSeconds) }
        assertEquals(times.sorted(), times)
        assertEquals(times.size, times.toSet().size)

        assertEquals(
            listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"),
            estimate.portalCrossings.map { it.portalID },
        )
        assertEquals(listOf(23_876, 28_611, 31_256, 35_798), estimate.portalCrossings.map { it.scheduledSeconds })
        assertEquals(listOf(JP_TOKYO, JP_NAGOYA, JP_KANSAI, JP_SANYO), estimate.portalCrossings.map { it.fromRegion })
        assertEquals(listOf(JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA), estimate.portalCrossings.map { it.toRegion })
        // Each crossing falls between the stops either side of it.
        val bounds = listOf("shin-yokohama" to "nagoya", "nagoya" to "kyoto", "shin-kobe" to "okayama", "hiroshima" to "kokura")
        for ((crossing, pair) in estimate.portalCrossings.zip(bounds)) {
            val left = estimate.stops.first { it.stationID == pair.first }.scheduledDepartureSeconds!!
            val right = estimate.stops.first { it.stationID == pair.second }.scheduledArrivalSeconds!!
            assertTrue(crossing.portalID, crossing.scheduledSeconds > left)
            assertTrue(crossing.portalID, crossing.scheduledSeconds < right)
            assertEquals(crossing.scheduledSeconds, crossing.expectedSeconds)
            val mark = ShinkansenCorridor.PORTAL_MARKS.first { it.portalID == crossing.portalID }
            assertEquals(ShinkansenCorridor.node(mark.eastNodeID)?.region, crossing.fromRegion)
            assertEquals(ShinkansenCorridor.node(mark.westNodeID)?.region, crossing.toRegion)
        }
    }

    @Test
    fun eastboundRunsTheSameTimesBackwards() {
        val down = Engine.estimateStopTimes(makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 360))!!
        val up = Engine.estimateStopTimes(makeRun(NOZOMI, 2, EASTBOUND, "hakata", 360))!!
        assertEquals(down.stops.map { it.stationID }.reversed(), up.stops.map { it.stationID })
        assertEquals(39_093, up.stops.last().scheduledArrivalSeconds)
        assertEquals(
            listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east"),
            up.portalCrossings.map { it.portalID },
        )
        assertEquals(listOf(JP_SANYO, JP_KANSAI, JP_NAGOYA, JP_TOKYO), up.portalCrossings.map { it.toRegion })
    }

    @Test
    fun delayMovesEveryTimeByTheSameSeconds() {
        val onTime = makeRun(SAKURA, 541, WESTBOUND, "shin-osaka", 375)
        val plain = Engine.estimateStopTimes(onTime)!!
        val late = Engine.estimateStopTimes(onTime, 420)!!
        assertNull(Engine.estimateStopTimes(onTime, -1))
        assertEquals(plain.stops.map { it.scheduledDepartureSeconds }, late.stops.map { it.scheduledDepartureSeconds })
        for (stop in late.stops) {
            assertEquals(stop.scheduledArrivalSeconds?.plus(420), stop.expectedArrivalSeconds)
            assertEquals(stop.scheduledDepartureSeconds?.plus(420), stop.expectedDepartureSeconds)
        }
        assertEquals(plain.portalCrossings.map { it.scheduledSeconds + 420 }, late.portalCrossings.map { it.expectedSeconds })
        assertEquals(listOf("portal-sanyo-kansai", "portal-kanmon"), late.portalCrossings.map { it.portalID })
        // The run's own delay is what the one-argument form reads.
        val delayed = onTime.withDelay(420)!!
        assertEquals(late.copy(run = delayed), Engine.estimateStopTimes(delayed))
    }

    @Test
    fun sakuraLeavesHakataForKagoshimaChuoAndWrapsPastMidnight() {
        val night = makeRun(SAKURA, 541, WESTBOUND, "shin-osaka", 23 * 60 + 30)
        val estimate = Engine.estimateStopTimes(night)!!
        val hakata = estimate.stops.last()
        assertEquals("hakata", hakata.stationID)
        assertEquals(93_752, hakata.scheduledArrivalSeconds)
        assertEquals(93_872, hakata.scheduledDepartureSeconds) // two minutes, decision 1066
        assertFalse(hakata.isLastStop)
        assertEquals("02:02", Engine.hhmm(93_752))
        assertEquals("00:00", Engine.hhmm(86_400))
        assertEquals("23:59", Engine.hhmm(-60))

        val rows = board("hakata", WESTBOUND, now = 93_000, runs = listOf(night), language = ZH_HANT)
        assertEquals(listOf(541), rows.map { it.trainNumber })
        assertEquals("02:04", rows.first().departureHHMM)
        assertEquals("鹿兒島中央", rows.first().destinationDisplayName)
        assertEquals(listOf("鹿兒島中央"), rows.first().callingAtDisplayList)
        assertEquals(emptyList<Map3DCorridorRegion>(), rows.first().crossesRegions)
    }

    @Test
    fun remainingStopsDropThosePassed() {
        val estimate = Engine.estimateStopTimes(makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 360))!!
        assertEquals(11, estimate.remainingStops(0).size)
        val rest = estimate.remainingStops(30_000) // after Kyoto, before Shin-Osaka leaves
        assertEquals(listOf("shin-osaka", "shin-kobe", "okayama", "hiroshima", "kokura", "hakata"), rest.map { it.stationID })
        assertEquals(listOf("hakata"), estimate.remainingStops(39_093).map { it.stationID })
        assertEquals(emptyList<ShinkansenStopEstimate>(), estimate.remainingStops(39_094))
    }

    // Boards at six hubs

    private val westboundOrders = mapOf(
        "tokyo" to listOf(1, 501, 701, 61, 581, 3),
        "nagoya" to listOf(1, 61, 501, 3, 581, 701),
        "shin-osaka" to listOf(601, 831, 541, 1, 61, 3, 581),
        "okayama" to listOf(601, 541, 831, 1, 61, 3),
        "hiroshima" to listOf(601, 541, 831, 1, 3),
        "hakata" to listOf(601, 541),
    )
    private val eastboundOrders = mapOf(
        "tokyo" to emptyList(),
        "nagoya" to listOf(500, 200, 700, 60, 2),
        "shin-osaka" to listOf(500, 700, 200, 60, 2),
        "okayama" to listOf(60, 2, 600, 540, 830),
        "hiroshima" to listOf(60, 2, 600, 830, 540),
        "hakata" to listOf(2, 830, 600, 540),
    )

    @Test
    fun boardOrderAtSixHubs() {
        for (language in ShinkansenBoardLanguage.entries) {
            for ((station, numbers) in westboundOrders) {
                val rows = board(station, WESTBOUND, language = language)
                assertEquals("$station westbound $language", numbers, rows.map { it.trainNumber })
                assertEquals(rows.map { it.expectedDepartureSeconds }.sorted(), rows.map { it.expectedDepartureSeconds })
            }
            for ((station, numbers) in eastboundOrders) {
                assertEquals("$station eastbound $language", numbers, board(station, EASTBOUND, language = language).map { it.trainNumber })
            }
        }
    }

    @Test
    fun tokyoBoardInThreeLanguages() {
        val ja = board("tokyo", WESTBOUND, language = JA)
        val zh = board("tokyo", WESTBOUND, language = ZH_HANT)
        val en = board("tokyo", WESTBOUND, language = EN)

        assertEquals("のぞみ 1 号", ja.first().serviceDisplayName)
        assertEquals("希望 1 號", zh.first().serviceDisplayName)
        assertEquals("Nozomi 1", en.first().serviceDisplayName)
        assertEquals(listOf("博多", "博多", "Hakata"), listOf(ja, zh, en).map { it.first().destinationDisplayName })
        assertEquals(listOf("16両", "16 輛", "16 cars"), listOf(ja, zh, en).map { it.first().carCountDisplay })
        assertEquals(listOf("定刻", "準點", "On time"), listOf(ja, zh, en).map { it.first().statusBadge })
        assertEquals("06:00", ja.first().departureHHMM)
        assertEquals("品川", ja.first().callingAtDisplayList.first())
        assertEquals("Shinagawa", en.first().callingAtDisplayList.first())
        assertEquals(10, zh.first().callingAtDisplayList.size)
        assertFalse(ja.first().callingAtDisplayList.contains("東京"))
        assertEquals(listOf(JP_NAGOYA, JP_KANSAI, JP_SANYO, FUKUOKA), ja.first().crossesRegions)

        val names = ja.associateBy { it.trainNumber }
        assertEquals("ひかり 501 号", names[501]?.serviceDisplayName)
        assertEquals("新大阪", names[501]?.destinationDisplayName)
        assertEquals(listOf(JP_NAGOYA, JP_KANSAI), names[501]?.crossesRegions)
        assertEquals("こだま 701 号", names[701]?.serviceDisplayName)
        assertEquals("広島", names[61]?.destinationDisplayName)
        assertEquals(listOf(JP_NAGOYA, JP_KANSAI, JP_SANYO), names[61]?.crossesRegions)
        assertEquals("岡山", names[581]?.destinationDisplayName)

        // Nozomi 3 is timetabled before Hikari 581 but runs after it.
        val late = ja.last()
        assertEquals(3, late.trainNumber)
        assertEquals("06:20", late.departureHHMM)
        assertEquals(15, late.delayMinutes)
        assertEquals(ShinkansenBoardStatus.Delayed(15), late.status)
        assertEquals("遅れ 15分", late.statusBadge)
        assertEquals("延誤 15 分", zh.last().statusBadge)
        assertEquals("Delayed 15 min", en.last().statusBadge)
        assertEquals(900, late.expectedDepartureSeconds - late.scheduledDepartureSeconds)
    }

    @Test
    fun boardsOfTheOtherHubs() {
        val nagoya = board("nagoya", WESTBOUND, language = EN)
        assertEquals(
            listOf("Kyoto", "Shin-Osaka", "Shin-Kobe", "Okayama", "Hiroshima", "Kokura", "Hakata"),
            nagoya.first().callingAtDisplayList,
        )
        assertEquals(listOf(JP_KANSAI, JP_SANYO, FUKUOKA), nagoya.first().crossesRegions)
        assertEquals("07:40", nagoya.first().departureHHMM)
        // Hikari 581 and Kodama 701 leave Nagoya the same second: the lower number first.
        assertEquals(nagoya[4].expectedDepartureSeconds, nagoya[5].expectedDepartureSeconds)

        val osaka = board("shin-osaka", WESTBOUND, language = ZH_HANT)
        assertEquals("瑞穗 601 號", osaka.first().serviceDisplayName)
        assertEquals("鹿兒島中央", osaka.first().destinationDisplayName)
        assertEquals("8 輛", osaka.first().carCountDisplay)
        assertEquals(listOf("新神戶", "岡山", "廣島", "小倉", "博多", "鹿兒島中央"), osaka.first().callingAtDisplayList)
        assertEquals("回聲 831 號", osaka[1].serviceDisplayName)
        assertEquals("櫻花 541 號", osaka[2].serviceDisplayName)

        val okayama = board("okayama", EASTBOUND, language = JA)
        assertEquals("東京", okayama.first().destinationDisplayName)
        assertEquals(listOf("東京", "東京", "新大阪", "新大阪", "新大阪"), okayama.map { it.destinationDisplayName })
        assertFalse(okayama.first().callingAtDisplayList.contains("岡山"))
        assertFalse(okayama.first().callingAtDisplayList.contains("広島")) // passed already

        val hiroshima = board("hiroshima", WESTBOUND, language = EN)
        assertEquals("Mizuho 601", hiroshima.first().serviceDisplayName)
        assertEquals("Kagoshima-Chuo", hiroshima.first().destinationDisplayName)
        assertEquals(listOf(FUKUOKA), hiroshima.first().crossesRegions)
        assertEquals(listOf("Kokura", "Hakata", "Kagoshima-Chuo"), hiroshima.first().callingAtDisplayList)

        val hakata = board("hakata", EASTBOUND, language = JA)
        assertEquals(listOf(JP_SANYO, JP_KANSAI, JP_NAGOYA, JP_TOKYO), hakata.first().crossesRegions)
        assertEquals(listOf("のぞみ 2 号", "こだま 830 号", "みずほ 600 号", "さくら 540 号"), hakata.map { it.serviceDisplayName })
        assertEquals(listOf("16両", "8両", "8両", "8両"), hakata.map { it.carCountDisplay })
    }

    @Test
    fun trainsEndingHereAreNotDepartures() {
        val ending = listOf(
            Triple("tokyo", EASTBOUND, 2), Triple("shin-osaka", WESTBOUND, 501), Triple("shin-osaka", WESTBOUND, 701),
            Triple("shin-osaka", EASTBOUND, 600), Triple("shin-osaka", EASTBOUND, 540), Triple("shin-osaka", EASTBOUND, 830),
            Triple("okayama", WESTBOUND, 581), Triple("hiroshima", WESTBOUND, 61), Triple("hakata", WESTBOUND, 1),
            Triple("hakata", WESTBOUND, 831), Triple("tokyo", EASTBOUND, 60),
        )
        for ((station, direction, number) in ending) {
            assertFalse("$number at $station", board(station, direction).any { it.trainNumber == number })
        }
        // Nor a station it passes.
        assertFalse(board("odawara", WESTBOUND).any { it.trainNumber == 1 })
        assertTrue(board("odawara", WESTBOUND).any { it.trainNumber == 501 })
        assertEquals(emptyList<ShinkansenBoardRow>(), board("nowhere", WESTBOUND))
        assertEquals(emptyList<ShinkansenBoardRow>(), board("tokyo", WESTBOUND, limit = 0))
        assertEquals(listOf(1, 501, 701), board("tokyo", WESTBOUND, limit = 3).map { it.trainNumber })
    }

    @Test
    fun statusAroundTheDeparture() {
        val only = listOf(makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 360))
        val leaves = 21_600
        fun status(now: Int) = board("tokyo", WESTBOUND, now = now, runs = only).firstOrNull()?.status
        assertEquals(ShinkansenBoardStatus.OnTime, status(leaves - 121))
        assertEquals(ShinkansenBoardStatus.Departing, status(leaves - 120))
        assertEquals(ShinkansenBoardStatus.Departing, status(leaves))
        assertEquals(ShinkansenBoardStatus.Departed, status(leaves + 30))
        assertEquals(ShinkansenBoardStatus.Departed, status(leaves + 60))
        assertNull(status(leaves + 61))
        val badges = ShinkansenBoardLanguage.entries.map {
            board("tokyo", WESTBOUND, now = leaves + 30, runs = only, language = it).first().statusBadge
        }
        assertEquals(listOf("発車済", "已發車", "Departed"), badges)
        assertEquals("發車中", ShinkansenBoardStatus.Departing.badge(ZH_HANT))

        // A late train stays on the board until its expected time has gone.
        val late = listOf(makeRun(NOZOMI, 1, WESTBOUND, "tokyo", 360, delay = 600))
        assertEquals(ShinkansenBoardStatus.Delayed(10), board("tokyo", WESTBOUND, now = leaves + 120, runs = late).first().status)
    }

    // Language purity

    @Test
    fun everyNameKeepsToItsLanguage() {
        val names = ShinkansenCorridor.NODES.map { it.name } + ShinkansenServiceClass.entries.map { it.names } +
            ShinkansenBoardLexicon.ALL + ShinkansenCorridor.KAGOSHIMA_CHUO
        for (name in names) {
            for (language in ShinkansenBoardLanguage.entries) {
                assertEquals("$name $language", emptyList<String>(), Engine.languageProblems(name.text(language), language))
            }
        }
    }

    @Test
    fun boardsArePureInEachLanguage() {
        val hubs = listOf("tokyo", "nagoya", "shin-osaka", "okayama", "hiroshima", "hakata")
        var checked = 0
        for (station in hubs) {
            for (direction in ShinkansenDirection.entries) {
                for (language in ShinkansenBoardLanguage.entries) {
                    for (row in board(station, direction, language = language)) {
                        assertEquals(language, row.language)
                        assertEquals("$station ${row.trainNumber} $language", emptyList<String>(), Engine.validateLanguagePurity(row, language))
                        checked += 1
                    }
                }
            }
        }
        assertTrue(checked > 150)

        // A row read as the wrong language is caught.
        val ja = board("tokyo", WESTBOUND, language = JA)[0]
        val zh = board("tokyo", WESTBOUND, language = ZH_HANT)[0]
        assertFalse(Engine.validateLanguagePurity(ja, ZH_HANT).isEmpty()) // kana
        assertFalse(Engine.validateLanguagePurity(zh, EN).isEmpty()) // CJK
        assertFalse(Engine.validateLanguagePurity(zh, JA).isEmpty()) // 號, 輛, 準
        assertFalse(Engine.languageProblems("新横浜", ZH_HANT).isEmpty()) // Japanese 横, 浜
        assertFalse(Engine.languageProblems("ｺﾀﾞﾏ", ZH_HANT).isEmpty()) // half-width katakana
        assertFalse(Engine.languageProblems("Ōsaka", EN).isEmpty())
        assertFalse(Engine.languageProblems("Nozomi 1 号", EN).isEmpty())
        assertFalse(Engine.languageProblems("Nozomi", JA).isEmpty())
        assertEquals(emptyList<String>(), Engine.languageProblems("新橫濱", ZH_HANT))
        // The words of each problem, as Swift writes them.
        assertEquals(listOf("zh-Hant: Japanese form 横 in \"新横浜\"", "zh-Hant: Japanese form 浜 in \"新横浜\""), Engine.languageProblems("新横浜", ZH_HANT))
        assertEquals(listOf("ja: Latin letter N in \"N號\"", "ja: Traditional Chinese form 號 in \"N號\""), Engine.languageProblems("N號", JA))
        assertEquals(listOf("en: non-ASCII Ō in \"Ō\""), Engine.languageProblems("Ō", EN))
        assertEquals(listOf("zh-Hant: kana の in \"の\""), Engine.languageProblems("の", ZH_HANT))
    }

    // Determinism and the decoder's checks

    @Test
    fun boardIsDeterministicWhateverTheOrderOfRuns() {
        for (station in listOf("tokyo", "nagoya", "okayama", "hakata")) {
            for (direction in ShinkansenDirection.entries) {
                val first = board(station, direction, now = 25_000)
                assertEquals(first, board(station, direction, now = 25_000, runs = morning.reversed()))
                assertEquals(first, board(station, direction, now = 25_000))
            }
        }
    }

    @Test
    fun theRunsSwiftsDecoderRefusesAreRefused() {
        // iOS's Codable round trip: the same fields make the same run; the
        // four invalid records of iOS's test are not runs.
        for (run in morning) {
            assertEquals(run, ShinkansenScheduledRun.of(run.serviceClass, run.trainNumber, run.direction, run.originStationID, run.serviceDay, run.departureMinuteOfDay, run.delaySeconds))
            assertEquals(run.hashCode(), run.withDelay(run.delaySeconds).hashCode())
        }
        assertNull(ShinkansenScheduledRun.of(NOZOMI, 2, WESTBOUND, "tokyo", 0, 360, 0))
        assertNull(ShinkansenScheduledRun.of(NOZOMI, 1, WESTBOUND, "tokyo", 0, 1440, 0))
        assertNull(ShinkansenScheduledRun.of(NOZOMI, 1, WESTBOUND, "tokyo", 0, 360, -1))
        assertNull(ShinkansenScheduledRun.of(KODAMA, 831, WESTBOUND, "tokyo", 0, 360, 0))
    }

    @Test
    fun theLiveStationBoardAndThisOneAgree() {
        // StationDepartureBoardAdvisor (decision 1628) carries the same
        // stations, windows and clock text: they must not drift apart.
        assertEquals(
            ShinkansenCorridor.NODES.map { listOf(it.id, it.name.ja, it.name.zhHant, it.name.en, it.region.name) },
            ShinkansenBoardRules.corridorNodes.map { listOf(it.id, it.ja, it.zh, it.en, kotlinName(it.region)) },
        )
        assertEquals(Engine.DEPARTED_GRACE_SECONDS.toLong(), ShinkansenBoardRules.DEPARTED_GRACE_SECONDS)
        assertEquals(Engine.DEPARTING_WINDOW_SECONDS.toLong(), ShinkansenBoardRules.DEPARTING_WINDOW_SECONDS)
        for (seconds in listOf(-60, 0, 59, 60, 21_600, 30_541, 86_399, 86_400, 93_752, 200_000)) {
            assertEquals("$seconds", ShinkansenBoardRules.hhmm(seconds.toLong()), Engine.hhmm(seconds))
        }
        for ((scheduled, expected, now) in listOf(Triple(21_600, 21_600, 0), Triple(21_600, 22_500, 22_000), Triple(21_600, 21_600, 21_661))) {
            val mine = Engine.departure(scheduled, expected, now)
            val theirs = ShinkansenBoardRules.departure(scheduled.toLong(), expected.toLong(), now.toLong())
            assertEquals(theirs.hhmm, mine.hhmm)
            assertEquals(theirs.delayMinutes, mine.delayMinutes)
            assertEquals(theirs.status.javaClass.simpleName, mine.status.javaClass.simpleName)
        }
    }

    // Cross-platform Swift text & structure drift lock

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("(?m)^\\s*///.*$"), "")

    private val spec = swift("Sources/GamePresentation/ShinkansenDepartureBoardSpec.swift")
    private val engine = swift("Sources/GamePresentation/ShinkansenDepartureBoardEngine.swift")
    private val iosTest = swift("Tests/GamePresentationStandaloneTests/ShinkansenDepartureBoardTests.swift")

    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private fun number(text: String) = text.replace("_", "").toInt()

    @Test
    fun everySwiftConstantMatchesKotlin() {
        val swiftEngine = Regex("""public static let (\w+) = ([\d_]+)\n""").findAll(engine)
            .associate { kotlinName(it.groupValues[1]) to number(it.groupValues[2]) }
        assertEquals(4, swiftEngine.size)
        val kotlinEngine = Engine::class.java.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && it.type == Int::class.javaPrimitiveType && !it.isSynthetic && !it.name.startsWith("$") }
            .associate { it.name to it.getInt(null) }
        assertEquals(swiftEngine, kotlinEngine)

        val swiftSpec = Regex("""public static let (\w+) = ([\d_]+)\n""").findAll(spec)
            .associate { it.groupValues[1] to number(it.groupValues[2]) }
        assertEquals(
            mapOf(
                "throughCallDwellSeconds" to ShinkansenTrainTemplate.THROUGH_CALL_DWELL_SECONDS,
                "secondsPerDay" to ShinkansenScheduledRun.SECONDS_PER_DAY,
                "maximumServiceDay" to ShinkansenScheduledRun.MAXIMUM_SERVICE_DAY,
            ),
            swiftSpec,
        )
        assertTrue("""public static let shinOsakaID = "${ShinkansenCorridor.SHIN_OSAKA_ID}"""" in spec)
        assertTrue("if index < 2 { return 130 }" in spec)
        assertTrue("return index < shinOsakaIndex ? 255 : 285" in spec)
        assertTrue("(metres * 3_600 + metresPerHour / 2) / metresPerHour" in spec)
    }

    @Test
    fun everySwiftStationAndPortalIsTheSame() {
        val nodes = Regex("""node\("([^"]+)", ja: "([^"]+)", zhHant: "([^"]+)", en: "([^"]+)", \.(\w+), ([\d_]+)\)""")
            .findAll(spec).map { m ->
                val g = m.groupValues
                ShinkansenCorridorStation(g[1], ShinkansenTrilingualName(g[2], g[3], g[4]), Map3DCorridorRegion.valueOf(kotlinName(g[5])), number(g[6]))
            }.toList()
        assertEquals(nodes, ShinkansenCorridor.NODES)

        val marks = Regex("""ShinkansenPortalMark\(portalID: "([^"]+)", eastNodeID: "([^"]+)", westNodeID: "([^"]+)",\s*operatingMetres: ([\d_]+)\)""")
            .findAll(spec).map { ShinkansenPortalMark(it.groupValues[1], it.groupValues[2], it.groupValues[3], number(it.groupValues[4])) }
            .toList()
        assertEquals(marks, ShinkansenCorridor.PORTAL_MARKS)

        // GameCore's portal catalogue joins the two regions either side of each mark.
        val contracts = swift("Sources/GameCore/World/MultiRegionContracts.swift")
        for (mark in ShinkansenCorridor.PORTAL_MARKS) {
            val portal = Regex("""portal\("${mark.portalID}", \.(\w+), \.(\w+),""").find(contracts)
            assertNotNull(mark.portalID, portal)
            val joined = setOf(kotlinName(portal!!.groupValues[1]), kotlinName(portal.groupValues[2]))
            val sides = setOf(ShinkansenCorridor.node(mark.eastNodeID)!!.region.name, ShinkansenCorridor.node(mark.westNodeID)!!.region.name)
            assertEquals(mark.portalID, sides, joined)
        }
        // Regions are GameCore's: every case, in order, with its saved name.
        val regionBody = contracts.substringAfter("public enum RegionID: String").substringBefore("public var isJapanRegion")
        val regions = Regex("""case (\w+)(?: = "([^"]+)")?""").findAll(regionBody)
            .map { kotlinName(it.groupValues[1]) to it.groupValues[2].ifEmpty { it.groupValues[1] } }.toList()
        assertEquals(regions, Map3DCorridorRegion.entries.map { it.name to it.rawValue })
    }

    @Test
    fun everySwiftTemplateIsTheSame() {
        fun stops(name: String) = Regex("""private static let $name = \[(.*?)]""", RegexOption.DOT_MATCHES_ALL).find(spec)!!
            .groupValues[1].let { body -> Regex(""""([^"]+)"""").findAll(body).map { it.groupValues[1] }.toList() }
        val nozomi = stops("nozomiStops")
        val hikari = stops("hikariStops")
        val all = Regex("""public static let all: \[ShinkansenTrainTemplate] = \[(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
            .find(spec)!!.groupValues[1]
        val blocks = all.split("ShinkansenTrainTemplate(").drop(1)
        assertEquals(9, blocks.size)
        for ((block, template) in blocks.zip(ShinkansenTrainTemplate.ALL)) {
            val flat = block.replace(Regex("\\s+"), " ")
            fun field(name: String) = Regex("""$name: (.+?)(?:, \w+:|\),?\s*$)""").find(flat)!!.groupValues[1].trim()
            assertEquals(""""${template.id}"""", field("id"))
            assertEquals(".${template.serviceClass.rawValue}", field("serviceClass"))
            val ranges = Regex("""([\d_]+)\.\.\.([\d_]+)""").findAll(field("numberRanges"))
                .map { number(it.groupValues[1])..number(it.groupValues[2]) }.toList()
            assertEquals(template.id, ranges, template.numberRanges)
            assertEquals(template.id, field("carCount").toInt(), template.carCount)
            assertEquals(template.id, field("dwellSeconds").toInt(), template.dwellSeconds)
            val through = field("westThroughDestination")
            assertEquals(template.id, if (through == "nil") null else ShinkansenCorridor.KAGOSHIMA_CHUO, template.westThroughDestination)
            assertTrue(template.id, through == "nil" || through == "ShinkansenCorridor.kagoshimaChuo")
            val expression = Regex("""stopIDs: (.+?), westThroughDestination""").find(flat)!!.groupValues[1]
            val swiftStops = when (expression) {
                "nozomiStops" -> nozomi
                "Array(nozomiStops.prefix(through: 8))" -> nozomi.take(9)
                "Array(nozomiStops.prefix(through: 5))" -> nozomi.take(6)
                "hikariStops" -> hikari
                "ShinkansenCorridor.nodes.prefix(through: ShinkansenCorridor.shinOsakaIndex).map(\\.id)" ->
                    nodesIDs().take(ShinkansenCorridor.SHIN_OSAKA_INDEX + 1)
                "ShinkansenCorridor.nodes.suffix(from: ShinkansenCorridor.shinOsakaIndex).map(\\.id)" ->
                    nodesIDs().drop(ShinkansenCorridor.SHIN_OSAKA_INDEX)
                else -> if (expression.startsWith("hikariStops + [")) {
                    hikari + Regex(""""([^"]+)"""").findAll(expression).map { it.groupValues[1] }
                } else {
                    Regex(""""([^"]+)"""").findAll(expression).map { it.groupValues[1] }.toList().also {
                        assertTrue("${template.id}: $expression", expression.startsWith("["))
                    }
                }
            }
            assertEquals(template.id, swiftStops, template.stopIDs)
        }
    }

    private fun nodesIDs() = Regex("""node\("([^"]+)", ja:""").findAll(spec).map { it.groupValues[1] }.toList()

    @Test
    fun everySwiftWordAndEnumIsTheSame() {
        fun names(pattern: String) = Regex("""$pattern = ShinkansenTrilingualName\(ja: "([^"]*)", zhHant: "([^"]*)", en: "([^"]*)"\)""")
        val lexicon = names("""public static let (\w+)""").findAll(spec)
            .associate { it.groupValues[1] to ShinkansenTrilingualName(it.groupValues[2], it.groupValues[3], it.groupValues[4]) }
        assertEquals(
            mapOf(
                "onTime" to ShinkansenBoardLexicon.ON_TIME, "delayed" to ShinkansenBoardLexicon.DELAYED,
                "minuteUnit" to ShinkansenBoardLexicon.MINUTE_UNIT, "departing" to ShinkansenBoardLexicon.DEPARTING,
                "departed" to ShinkansenBoardLexicon.DEPARTED, "carUnit" to ShinkansenBoardLexicon.CAR_UNIT,
                "trainNumberSuffix" to ShinkansenBoardLexicon.TRAIN_NUMBER_SUFFIX, "kagoshimaChuo" to ShinkansenCorridor.KAGOSHIMA_CHUO,
            ),
            lexicon,
        )
        assertTrue("onTime, delayed, minuteUnit, departing, departed, carUnit, trainNumberSuffix," in spec)
        val classNames = Regex("""case \.(\w+): ShinkansenTrilingualName\(ja: "([^"]*)", zhHant: "([^"]*)", en: "([^"]*)"\)""")
            .findAll(spec).map { it.groupValues[1] to ShinkansenTrilingualName(it.groupValues[2], it.groupValues[3], it.groupValues[4]) }.toList()
        assertEquals(ShinkansenServiceClass.entries.map { it.rawValue to it.names }, classNames)

        fun cases(enum: String) = Regex("""public enum $enum: String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).find(spec)!!
            .groupValues[1].let { body -> Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?""").findAll(body) }
            .map { it.groupValues[1] to it.groupValues[2].ifEmpty { it.groupValues[1] } }.toList()
        assertEquals(ShinkansenDirection.entries.map { it.name.lowercase() to it.rawValue }, cases("ShinkansenDirection"))
        assertEquals(ShinkansenBoardLanguage.entries.map { kotlinName(cases("ShinkansenBoardLanguage")[it.ordinal].first) to it.rawValue },
            ShinkansenBoardLanguage.entries.map { it.name to it.rawValue })
        assertEquals(ShinkansenBoardLanguage.entries.map { it.rawValue }, cases("ShinkansenBoardLanguage").map { it.second })
        assertEquals(ShinkansenServiceClass.entries.map { it.rawValue }, cases("ShinkansenServiceClass").map { it.first })
        assertTrue("case .westbound: 1" in spec && "case .eastbound: 0" in spec)
        assertEquals(listOf(1, 0), ShinkansenDirection.entries.map { it.trainNumberParity })
        // The words' shapes, as Swift writes them.
        assertTrue("""case .ja: "\(cars)\(carUnit.ja)"""" in spec)
        assertTrue("""case .zhHant: "\(delayed.zhHant) \(minutes) \(minuteUnit.zhHant)"""" in spec)
        assertTrue("""return "\(name) \(number) \(ShinkansenBoardLexicon.trainNumberSuffix.text(in: language))"""" in spec)
    }

    @Test
    fun everySwiftScriptFormAndKanaRangeIsTheSame() {
        fun forms(name: String) = Regex("""static let $name = Set\("([^"]+)"\.unicodeScalars\)""").find(engine)!!
            .groupValues[1].codePoints().toArray().toSet()
        assertEquals(forms("japaneseOnlyForms"), Engine.JAPANESE_ONLY_FORMS)
        assertEquals(forms("traditionalOnlyForms"), Engine.TRADITIONAL_ONLY_FORMS)
        val ranges = Regex("""case (0x[0-9A-F]+\.\.\.0x[0-9A-F]+(?:, 0x[0-9A-F]+\.\.\.0x[0-9A-F]+)*): true""").find(engine)!!
            .groupValues[1].split(", ").map { range ->
                val (low, high) = range.split("...").map { it.removePrefix("0x").toInt(16) }
                low..high
            }
        assertEquals(listOf(0x3040..0x30FF, 0x31F0..0x31FF, 0xFF66..0xFF9F), ranges)
        for (range in ranges) {
            assertTrue(Engine.isKana(range.first) && Engine.isKana(range.last))
            assertFalse(Engine.isKana(range.first - 1) || Engine.isKana(range.last + 1))
        }
        assertTrue("!(0x20...0x7E).contains(scalar.value)" in engine)
    }

    @Test
    fun iOSsWorkedNumbersAreTheOnesHeldHere() {
        // The values this file asserts, as iOS's test writes them.
        val fragments = listOf(
            "XCTAssertEqual(seconds[0], 188)", "XCTAssertEqual(seconds[33], 849)",
            "scheduledDepartureSeconds, 21_600)", "scheduledDepartureSeconds, 30_541)", "scheduledArrivalSeconds, 39_093)",
            "[23_876, 28_611, 31_256, 35_798]", "scheduledArrivalSeconds, 93_752)", "scheduledDepartureSeconds, 93_872)",
            "XCTAssertEqual(Engine.hhmm(93_752), \"02:02\")", "XCTAssertEqual(rows.first?.departureHHMM, \"02:04\")",
            "XCTAssertEqual(nagoya.first?.departureHHMM, \"07:40\")", "XCTAssertEqual(late.statusBadge, \"遅れ 15分\")",
            "XCTAssertEqual(status(leaves - 121), .onTime)", "XCTAssertNil(status(leaves + 61))",
            "XCTAssertEqual(badges, [\"発車済\", \"已發車\", \"Departed\"])", "XCTAssertGreaterThan(checked, 150)",
        )
        for (fragment in fragments) assertTrue(fragment, fragment in iosTest)
        for ((station, numbers) in westboundOrders + eastboundOrders.mapKeys { "east:" + it.key }) {
            val key = station.removePrefix("east:")
            assertTrue("$station $numbers", "\"$key\": ${numbers.joinToString(", ", "[", "]")}" in iosTest)
        }
        val runs = Regex("""makeRun\(\.(\w+), (\d+), \.(\w+), from: "([^"]+)", at: 6 \* 60(?: \+ (\d+))?(?:, delay: (\d+))?\)""")
            .findAll(iosTest.substringAfter("private var morning").substringBefore("private func board"))
            .map { m ->
                makeRun(
                    ShinkansenServiceClass.valueOf(m.groupValues[1].uppercase()), m.groupValues[2].toInt(),
                    ShinkansenDirection.valueOf(m.groupValues[3].uppercase()), m.groupValues[4],
                    6 * 60 + (m.groupValues[5].toIntOrNull() ?: 0), delay = m.groupValues[6].toIntOrNull() ?: 0,
                )
            }.toList()
        assertEquals(morning, runs)
    }
}
