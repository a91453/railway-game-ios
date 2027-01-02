package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2135: [DemandEventsEngine], [DemandEvent] and [DemandEventSchedule]
 * against GameCore's `Passenger/DemandEvents.swift` (and the venue, festival
 * and event-wave helpers it invokes): Swift source constants, stripped-source
 * drift lock, FNV-1a determinism, 60-day schedule progression, busiest-fifth
 * weighting, evening crowd-surge hours (decision 730), real event venues
 * (decision 768), named and scenario festivals (decisions 90 and 576),
 * validation invariants, and real save-fixture round-trips.
 */
class DemandEventsEngineTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private val source: String by lazy { swift("Passenger/DemandEvents.swift") }
    private val engine = DemandEventsEngine
    private val stationIds = (1L..6L).toList()
    private val defaultFlows = stationIds.mapIndexed { index, id ->
        DemandEventStationFlow(station = id, dailyTrips = 500L * (index + 1))
    }
    private val defaultBounds = CatalogWorldBounds(width = 16_384L, height = 4_096L)

    // region Swift source parity & drift lock

    @Test
    fun constantsMatchSwiftSources() {
        assertTrue(source.contains("public static let earliestOpening: Int64 = 120\n"))
        assertTrue(source.contains("public static let latestClosing: Int64 = 1_350\n"))
        assertTrue(source.contains("static let maximumDraws: Int64 = 1 << 40\n"))
        assertTrue(source.contains("static let maximumEvents = 64\n"))
        assertTrue(source.contains("static let maximumSites = FestivalKind.allCases.count\n"))
        assertTrue(source.contains("nextDraw += roll(\"first\", in: 3...7)\n"))
        assertTrue(source.contains("var value: UInt32 = 2_166_136_261\n"))
        assertTrue(source.contains("value = value &* 16_777_619\n"))
        assertTrue(source.contains("let gap = schedule.roll(\"gap.\\(schedule.draws)\", in: 8...12)\n"))
        assertTrue(source.contains("schedule.nextDraw = day + max(1, gap / max(1, stations / 10))\n"))
        assertTrue(source.contains("let busiest = ranked[(ranked.count + 4) / 5 - 1].1\n"))
        assertTrue(source.contains("let weights = flows.map { \$0.1 * (\$0.1 >= busiest ? 10 : 1) }\n"))
        assertTrue(source.contains("let start = day + schedule.roll(\"event.\\(draw).wait\", in: 2...5)\n"))
        assertTrue(source.contains("schedule.roll(\"event.\\(draw).days\", in: 3...7)"))
        assertTrue(source.contains("schedule.roll(\"event.\\(draw).days\", in: 1...2)"))
        assertTrue(source.contains("schedule.roll(\"event.\\(draw).boost\", in: 200...500)"))
        assertTrue(source.contains("schedule.roll(\"event.\\(draw).boost\", in: 500...1_000)"))
        assertTrue(source.contains("let opens = 1_020 + 30 * schedule.roll(\"event.\\(draw).opens\", in: 0...4)\n"))
        assertTrue(source.contains("let closes = opens + 120 + 30 * schedule.roll(\"event.\\(draw).hours\", in: 0...3)\n"))
        assertTrue(source.contains("(1...2_000).contains(boost)"))
        assertTrue(source.contains("venue.utf8.count > 64"))
        assertTrue(source.contains("days <= 30"))

        val venuesSource = swift("Passenger/EventVenues.swift")
        assertTrue(venuesSource.contains("static let maximumCount = 64\n"))
        assertTrue(venuesSource.contains("static let maximumSeats: Int64 = 200_000\n"))

        val festivalsSource = swift("Passenger/TaiwanFestivals.swift")
        assertTrue(festivalsSource.contains("static let stationsPerSite = 3\n"))
        assertTrue(festivalsSource.contains("case .mazuProcession: 800\n"))
        assertTrue(festivalsSource.contains("case .lanternFestival: 1_000\n"))
        assertTrue(festivalsSource.contains("case .newYearsEve: 1_200\n"))
        assertTrue(festivalsSource.contains("case .midAutumn: 400\n"))

        val landSource = swift("City/Land.swift")
        assertTrue(landSource.contains("public static let catchmentRadius: Int64 = 51_200\n"))

        assertEquals(120L, DemandEvent.EARLIEST_OPENING)
        assertEquals(1_350L, DemandEvent.LATEST_CLOSING)
        assertEquals(1L shl 40, DemandEventSchedule.MAXIMUM_DRAWS)
        assertEquals(64, DemandEventSchedule.MAXIMUM_EVENTS)
        assertEquals(4, DemandEventSchedule.MAXIMUM_SITES)
        assertEquals(64, DemandEventsEngine.MAXIMUM_VENUES)
        assertEquals(200_000L, DemandEventsEngine.MAXIMUM_VENUE_SEATS)
        assertEquals(102_400L, DemandEventsEngine.VENUE_AND_FESTIVAL_REACH)
        assertEquals(3, DemandEventsEngine.STATIONS_PER_FESTIVAL_SITE)
    }

    @Test
    fun jsonCodingKeysMatchSwiftSource() {
        val scheduleSection = source.substringAfter("extension DemandEventSchedule: Codable").substringBefore("public init(from")
        val swiftKeys = Regex("""case ([\w, ]+)""").findAll(scheduleSection)
            .flatMap { it.groupValues[1].split(", ") }
            .toSet()
        val fullSchedule = DemandEventSchedule(
            seed = 1u,
            events = emptyList(),
            nextDraw = 5L,
            draws = 0L,
            sites = listOf(FestivalSite(FestivalKind.LANTERN_FESTIVAL, CatalogPlanPoint(10L, 20L))),
            venues = listOf(EventVenue("v1", EventVenueKind.ARENA, CatalogPlanPoint(30L, 40L), 10_000L)),
        )
        val encoded = fullSchedule.toJson() as JsonValue.Object
        assertEquals(swiftKeys, encoded.members.keys)
    }

    /**
     * Stripped-source SHA-256 lock of `Sources/GameCore/Passenger/DemandEvents.swift`.
     * When this fails, port the Swift change into `DemandEventsEngine.kt` first,
     * then update this digest.
     */
    @Test
    fun theSwiftFileIsTheOnePorted() {
        val stripped = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(stripped.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }
        assertEquals("5fde449b5970ad5facf9a2c9f56deadb2216b706b1a769b1576772fc312374b9", digest)
    }

    @Test
    fun theEngineUsesWholeNumbersAndNoExternalImports() {
        val code = StringsAndWiringTestSources.source("DemandEventsEngine.kt")
            .replace(Regex("(?s)/\\*.*?\\*/"), " ")
            .replace(Regex("//.*"), " ")
        assertTrue(code.contains("object DemandEventsEngine"))
        assertEquals(
            emptyList<String>(),
            Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList(),
        )
        assertEquals(
            emptyList<String>(),
            Regex("""\nimport (\S+)""").findAll(code).map { it.groupValues[1] }.toList(),
        )
    }

    // endregion

    // region FNV-1a determinism & 60-day schedule progression

    @Test
    fun fnv1aHashesMatchGameCoreVectors() {
        assertEquals(1_130_935_913u, DemandEventSchedule.create(seed = 42u, fromDay = 0L).hash("first"))
        assertEquals(1_441_645_609u, DemandEventSchedule.create(seed = 0u, fromDay = 0L).hash(""))
        assertEquals(1_078_441_504u, DemandEventSchedule.create(seed = 7u, fromDay = 0L).hash("event.0.kind"))
        val first = DemandEventSchedule.create(seed = 42u, fromDay = 10L).nextDraw
        assertTrue("first draw falls 3..7 days after start: $first", first in 13L..17L)
    }

    @Test
    fun eventsAreDrawnAnnouncedAndEndOnTheirDays() {
        val seen = ArrayList<DemandEvent>()
        var schedule: DemandEventSchedule? = DemandEventSchedule.create(seed = 42u, fromDay = 0L)
        val stations = stationIds.toSet()
        for (day in 1L..60L) {
            schedule = engine.startDemandEventDay(
                schedule = schedule,
                day = day,
                stationFlows = defaultFlows,
                existingStations = stations,
            )
            val current = schedule!!
            for (event in current.events) {
                if (event !in seen) seen.add(event)
            }
            assertTrue(current.events.all { it.announced <= day && day <= it.end })
            assertNull(engine.demandEventProblem(current, day, stations, defaultBounds))
        }
        assertTrue("About one every 8 to 12 days, saw ${seen.size}", seen.size >= 4)
        for (event in seen) {
            assertTrue(event.isValid)
            assertTrue(event.start - event.announced in 2L..5L)
            when (event.kind) {
                DemandEventKind.EXHIBITION -> {
                    assertTrue(event.end - event.start in 3L..7L)
                    assertTrue(event.boost in 200L..500L)
                    assertNull("an exhibition runs all day", event.opens)
                    assertNull(event.closes)
                }
                DemandEventKind.CROWD_SURGE -> {
                    assertTrue(event.end - event.start in 1L..2L)
                    assertTrue(event.boost in 500L..1_000L)
                    val opens = event.opens!!
                    val closes = event.closes!!
                    assertTrue("opens=$opens", opens in 1_020L..1_140L && opens % 30L == 0L)
                    assertTrue("duration=${closes - opens}", closes - opens in 120L..210L && (closes - opens) % 30L == 0L)
                }
                DemandEventKind.FESTIVAL -> throw AssertionError("Festivals are never randomly drawn")
            }
        }
        assertTrue("seed 42 draws a crowd surge in 60 days", seen.any { it.kind == DemandEventKind.CROWD_SURGE })

        // Determinism: identical seed produces identical schedule; another seed diverges.
        var again: DemandEventSchedule? = DemandEventSchedule.create(seed = 42u, fromDay = 0L)
        var other: DemandEventSchedule? = DemandEventSchedule.create(seed = 43u, fromDay = 0L)
        for (day in 1L..60L) {
            again = engine.startDemandEventDay(again, day, defaultFlows, stations)
            other = engine.startDemandEventDay(other, day, defaultFlows, stations)
        }
        assertEquals(schedule, again)
        assertNotEquals(schedule!!.events, other!!.events)
    }

    @Test
    fun stationTrafficWeightsBoostBusiestFifthTenFoldIncludingTies() {
        // 6 stations: (6 + 4) / 5 - 1 = index 1 -> top 2 stations get 10x.
        assertEquals(
            listOf(500L, 1_000L, 1_500L, 2_000L, 25_000L, 30_000L),
            engine.stationTrafficWeights(defaultFlows),
        )
        // Ties at the cutoff also get 10x, preserving input order.
        val tied = listOf(
            DemandEventStationFlow(1L, 100L),
            DemandEventStationFlow(2L, 500L),
            DemandEventStationFlow(3L, 500L),
            DemandEventStationFlow(4L, 200L),
            DemandEventStationFlow(5L, 500L),
        )
        // 5 stations: index (5 + 4) / 5 - 1 = 0 -> busiest = 500; all three 500-trip stations weigh 10x.
        assertEquals(listOf(100L, 5_000L, 5_000L, 200L, 5_000L), engine.stationTrafficWeights(tied))
        assertEquals(emptyList<Long>(), engine.stationTrafficWeights(emptyList()))
    }

    @Test
    fun cadenceAcceleratesWithMoreStationsAndNeverDropsBelowOneDay() {
        val base = DemandEventSchedule(seed = 42u, nextDraw = 10L, draws = 0L)
        val rawGap = base.roll("gap.0", 8L..12L)

        // 6 stations -> stations / 10 == 0 -> divisor clamped to 1.
        val small = engine.startDemandEventDay(base, day = 10L, stationFlows = defaultFlows)!!
        assertEquals(10L + rawGap, small.nextDraw)
        assertEquals(1L, small.draws)

        // 25 stations -> stations / 10 == 2 -> gap / 2.
        val twentyFive = (1L..25L).map { DemandEventStationFlow(it, 100L) }
        val medium = engine.startDemandEventDay(base, day = 10L, stationFlows = twentyFive)!!
        assertEquals(10L + maxOf(1L, rawGap / 2L), medium.nextDraw)

        // 150 stations -> gap / 15 == 0 -> clamped to 1 day.
        val hundredFifty = (1L..150L).map { DemandEventStationFlow(it, 100L) }
        val large = engine.startDemandEventDay(base, day = 10L, stationFlows = hundredFifty)!!
        assertEquals(11L, large.nextDraw)

        // Zero demand stations still advance draws and nextDraw, without appending an event.
        val empty = engine.startDemandEventDay(base, day = 10L, stationFlows = emptyList())!!
        assertTrue(empty.events.isEmpty())
        assertEquals(10L + rawGap, empty.nextDraw)
        assertEquals(1L, empty.draws)
    }

    /** Decision 2606, as GameCore's `testWithAsManyEventsAsASaveHoldsTheNextWaits`: a 65th event made a save nobody could read. */
    @Test
    fun withAsManyEventsAsASaveHoldsTheNextWaits() {
        val events = List(DemandEventSchedule.MAXIMUM_EVENTS) {
            DemandEvent(kind = DemandEventKind.EXHIBITION, station = stationIds.first(), announced = 9L, start = 9L, end = if (it == 0) 12L else 39L, boost = 200L)
        }
        val full = DemandEventSchedule(seed = 42u, events = events, nextDraw = 10L, draws = 3L)
        fun problem(schedule: DemandEventSchedule, day: Long) =
            engine.demandEventProblem(schedule, day, existingStations = stationIds.toSet(), bounds = defaultBounds)
        var schedule = full
        for (day in 10L..11L) {
            schedule = engine.startDemandEventDay(schedule, day, stationFlows = defaultFlows)!!
            assertEquals("none drawn while there is no room", full, schedule)
            assertNull(problem(schedule, day))
        }
        schedule = engine.startDemandEventDay(schedule, day = 12L, stationFlows = defaultFlows)!!
        assertEquals(4L, schedule.draws)
        assertEquals(DemandEventSchedule.MAXIMUM_EVENTS, schedule.events.size)
        assertEquals(12L, schedule.events.last().announced)
        assertNull(problem(schedule, 12L))
    }

    @Test
    fun theLastDrawASaveMayCountStopsFurtherDraws() {
        val atCap = DemandEventSchedule(
            seed = 42u,
            nextDraw = 0L,
            draws = DemandEventSchedule.MAXIMUM_DRAWS,
        )
        assertNull(engine.demandEventProblem(atCap, day = 0L, existingStations = stationIds.toSet(), bounds = defaultBounds))
        val day1 = engine.startDemandEventDay(atCap, day = 1L, stationFlows = defaultFlows)!!
        val day2 = engine.startDemandEventDay(day1, day = 2L, stationFlows = defaultFlows)!!
        assertEquals(DemandEventSchedule.MAXIMUM_DRAWS, day2.draws)
        assertTrue(day2.events.isEmpty())
        assertNull(engine.demandEventProblem(day2, day = 2L, existingStations = stationIds.toSet(), bounds = defaultBounds))
    }

    // endregion

    // region Multipliers, timed events and wave share

    @Test
    fun activeEventsMultiplierAndTimedSelectionFollowLargestBoostAndOrder() {
        val base = DemandEventSchedule.create(seed = 42u, fromDay = 0L).copy(
            events = listOf(
                DemandEvent(DemandEventKind.EXHIBITION, station = 3L, announced = 0L, start = 0L, end = 3L, boost = 500L),
                DemandEvent(DemandEventKind.CROWD_SURGE, station = 3L, announced = 0L, start = 1L, end = 2L, boost = 800L, opens = 1_140L, closes = 1_320L),
                DemandEvent(DemandEventKind.CROWD_SURGE, station = 3L, announced = 0L, start = 1L, end = 2L, boost = 800L, opens = 1_020L, closes = 1_140L),
                DemandEvent(DemandEventKind.EXHIBITION, station = 4L, announced = 0L, start = 1L, end = 4L, boost = 900L),
                DemandEvent(DemandEventKind.CROWD_SURGE, station = 4L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 1_080L, closes = 1_260L),
            ),
        )

        // Day 0: only 500 boost active at station 3.
        assertEquals(1_500L, engine.demandMultiplier(base, station = 3L, day = 0L))
        assertEquals(1_000L, engine.demandMultiplier(base, station = 1L, day = 0L))
        assertEquals(1, engine.activeDemandEvents(base, station = 3L, day = 0L).size)
        assertTrue(engine.timedDemandEvents(base, day = 0L).isEmpty())

        // Day 1: station 3 has two 800-boost timed surges (first drawn wins);
        // station 4 has an all-day 900-boost exhibition masking its smaller 600-boost timed surge.
        assertEquals(1_800L, engine.demandMultiplier(base, station = 3L, day = 1L))
        assertEquals(1_900L, engine.demandMultiplier(base, station = 4L, day = 1L))
        val timed = engine.timedDemandEvents(base, day = 1L)
        assertEquals(setOf(3L), timed.keys)
        assertEquals(1_140L, timed.getValue(3L).opens)
        assertEquals(1_320L, timed.getValue(3L).closes)

        // Day 3: station 3 exhibition ended at end = 3.
        assertEquals(1_000L, engine.demandMultiplier(base, station = 3L, day = 3L))
        assertEquals(1_000L, engine.demandMultiplier(null, station = 3L, day = 0L))

        // Event wave share (decision 730): trips - roundHalfUp(trips * 1000 / (1000 + boost)).
        assertEquals(444L, engine.eventShare(trips = 1_000L, boost = 800L)) // 1000 - (1000000 + 900) / 1800 = 1000 - 556 = 444
        assertEquals(500L, engine.eventShare(trips = 1_000L, boost = 1_000L))
        assertEquals(0L, engine.eventShare(trips = 0L, boost = 800L))
    }

    // endregion

    // region Commands, event venues and festivals

    @Test
    fun setDemandEventsPreservesSitesAndVenuesAcrossSeedChange() {
        val s0 = engine.setDemandEvents(current = null, seed = 42u, now = GameTime(0L))!!
        val s1 = engine.setEventVenues(
            s0,
            listOf(
                EventVenue("a", EventVenueKind.STADIUM, CatalogPlanPoint(100L, 100L), 10_000L),
                EventVenue("a", EventVenueKind.ARENA, CatalogPlanPoint(200L, 100L), 10_000L),
                EventVenue("out", EventVenueKind.ARENA, CatalogPlanPoint(-1L, 100L), 10_000L),
                EventVenue("none", EventVenueKind.ARENA, CatalogPlanPoint(300L, 100L), 0L),
                EventVenue("", EventVenueKind.ARENA, CatalogPlanPoint(300L, 100L), 10L),
            ),
            defaultBounds,
        )!!
        assertEquals(listOf("a"), s1.venues.map { it.id })
        assertEquals(EventVenueKind.STADIUM, s1.venues.first().kind)

        val s2 = engine.setFestivalSites(
            s1,
            listOf(
                FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(10L, 10L)),
                FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(20L, 20L)),
                FestivalSite(FestivalKind.NEW_YEARS_EVE, CatalogPlanPoint(-5L, 0L)),
                FestivalSite(FestivalKind.MAZU_PROCESSION, CatalogPlanPoint(30L, 30L)),
            ),
            defaultBounds,
        )!!
        // Last of a kind wins, ordered by FestivalKind.entries.
        assertEquals(listOf(FestivalKind.MAZU_PROCESSION, FestivalKind.MID_AUTUMN), s2.sites.map { it.kind })
        assertEquals(CatalogPlanPoint(20L, 20L), s2.sites[1].point)

        // Same seed is a no-op; different seed starts fresh while keeping sites & venues.
        assertEquals(s2, engine.setDemandEvents(s2, seed = 42u, day = 99L))
        val reseeded = engine.setDemandEvents(s2, seed = 7u, day = 10L)!!
        assertEquals(7u, reseeded.seed)
        assertEquals(s2.sites, reseeded.sites)
        assertEquals(s2.venues, reseeded.venues)

        // Turning off clears everything; setters on null return null.
        assertNull(engine.setDemandEvents(reseeded, seed = null, day = 10L))
        assertNull(engine.setEventVenues(null, s1.venues, defaultBounds))
        assertNull(engine.setFestivalSites(null, s2.sites, defaultBounds))
    }

    @Test
    fun realVenuesCaptureMatchingEventsWithoutChangingKindScheduleOrBoost() {
        val sites = listOf(
            DemandEventStationSite(1L, CatalogPlanPoint(1_536L, 1_536L)),
            DemandEventStationSite(2L, CatalogPlanPoint(3_584L, 1_536L)),
            DemandEventStationSite(3L, CatalogPlanPoint(5_632L, 1_536L)),
            DemandEventStationSite(4L, CatalogPlanPoint(7_680L, 1_536L)),
            DemandEventStationSite(5L, CatalogPlanPoint(9_728L, 1_536L)),
            DemandEventStationSite(6L, CatalogPlanPoint(11_776L, 1_536L)),
        )
        val venues = listOf(
            EventVenue("arena", EventVenueKind.ARENA, sites[1].point, 15_000L),
            EventVenue("hall", EventVenueKind.EXHIBITION_HALL, sites[4].point, 20_000L),
        )
        assertTrue(engine.venueHolds(EventVenueKind.STADIUM, DemandEventKind.CROWD_SURGE))
        assertTrue(engine.venueHolds(EventVenueKind.ARENA, DemandEventKind.CROWD_SURGE))
        assertFalse(engine.venueHolds(EventVenueKind.STADIUM, DemandEventKind.EXHIBITION))
        assertTrue(engine.venueHolds(EventVenueKind.EXHIBITION_HALL, DemandEventKind.EXHIBITION))
        assertFalse(engine.venueHolds(EventVenueKind.EXHIBITION_HALL, DemandEventKind.CROWD_SURGE))
        assertFalse(EventVenueKind.entries.any { engine.venueHolds(it, DemandEventKind.FESTIVAL) })

        var plain: DemandEventSchedule? = DemandEventSchedule.create(seed = 42u, fromDay = 0L)
        var held: DemandEventSchedule? = engine.setEventVenues(plain, venues, defaultBounds)
        val plainSeen = ArrayList<DemandEvent>()
        val heldSeen = ArrayList<DemandEvent>()
        val existing = stationIds.toSet()

        for (day in 1L..90L) {
            plain = engine.startDemandEventDay(plain, day, defaultFlows, existing)
            held = engine.startDemandEventDay(held, day, defaultFlows, existing, venueStations = sites)
            plain!!.events.filter { it !in plainSeen }.forEach(plainSeen::add)
            held!!.events.filter { it !in heldSeen }.forEach(heldSeen::add)
        }
        assertTrue(plainSeen.all { it.venue == null })
        assertEquals(plainSeen.map { it.kind }, heldSeen.map { it.kind })
        assertEquals(plainSeen.map { it.start }, heldSeen.map { it.start })
        assertEquals(plainSeen.map { it.boost }, heldSeen.map { it.boost })
        assertNotEquals(plainSeen.map { it.station }, heldSeen.map { it.station })
        for (event in heldSeen) {
            when (event.kind) {
                DemandEventKind.CROWD_SURGE -> {
                    assertEquals(2L, event.station)
                    assertEquals("arena", event.venue)
                    assertNotNull(event.opens)
                }
                DemandEventKind.EXHIBITION -> {
                    assertEquals(5L, event.station)
                    assertEquals("hall", event.venue)
                    assertNull(event.opens)
                }
                DemandEventKind.FESTIVAL -> throw AssertionError("never drawn")
            }
        }
    }

    @Test
    fun namedAndScenarioFestivalsAnnounceAtNoticeAhead() {
        val bounds = CatalogWorldBounds(width = 65_536L, height = 4_096L)
        val stations = listOf(
            DemandEventStationSite(1L, CatalogPlanPoint(1_536L, 1_536L)),
            DemandEventStationSite(2L, CatalogPlanPoint(3_584L, 1_536L)),
            DemandEventStationSite(3L, CatalogPlanPoint(5_632L, 1_536L)),
            // Far beyond 102,400 units? Use 200,000 in larger bounds to test reach cutoff.
            DemandEventStationSite(4L, CatalogPlanPoint(200_000L, 1_536L)),
        )
        val bigBounds = CatalogWorldBounds(width = 300_000L, height = 4_096L)
        val lanternStart = FestivalKind.LANTERN_FESTIVAL.start(0L)
        val announceDay = lanternStart - FestivalKind.LANTERN_FESTIVAL.notice
        val schedule = engine.setFestivalSites(
            DemandEventSchedule.create(seed = 42u, fromDay = 0L),
            listOf(FestivalSite(FestivalKind.LANTERN_FESTIVAL, stations[0].point)),
            bigBounds,
        )!!
        val after = engine.startDemandEventDay(
            schedule = schedule.copy(nextDraw = announceDay + 10L),
            day = announceDay,
            stationFlows = emptyList(),
            existingStations = setOf(1L, 2L, 3L, 4L),
            venueStations = stations,
        )!!
        assertEquals(listOf(1L, 2L, 3L), after.events.map { it.station })
        assertTrue(after.events.all {
            it.kind == DemandEventKind.FESTIVAL &&
                it.festival == FestivalKind.LANTERN_FESTIVAL &&
                it.announced == announceDay &&
                it.start == lanternStart &&
                it.end == lanternStart + 3L &&
                it.boost == 1_000L
        })
        assertFalse(after.events.any { it.station == 4L })
        assertNull(engine.demandEventProblem(after, announceDay, setOf(1L, 2L, 3L, 4L), bigBounds))

        // Scenario festival: fixed dayOfYear and lunar-following festival.
        val scenario = DemandEventScenarioContext(
            startDay = 0L,
            events = listOf(
                DemandEventScenarioFestival(station = 2L, dayOfYear = 10L, days = 3L, boost = 1_500L, notice = 2L),
                DemandEventScenarioFestival(station = 1L, dayOfYear = 0L, days = 4L, boost = 900L, notice = 7L, follows = FestivalKind.LANTERN_FESTIVAL),
            ),
        )
        val fixedDay = engine.startDemandEventDay(
            schedule = DemandEventSchedule.create(seed = 1u, fromDay = 0L).copy(nextDraw = 99L),
            day = 8L,
            stationFlows = emptyList(),
            existingStations = setOf(1L, 2L),
            scenario = scenario,
        )!!
        assertEquals(1, fixedDay.events.size)
        assertEquals(DemandEvent(DemandEventKind.FESTIVAL, 2L, 8L, 10L, 13L, 1_500L), fixedDay.events.single())
        assertNull(engine.demandEventProblem(fixedDay, 8L, setOf(1L, 2L), bounds))

        val lunarDay = engine.startDemandEventDay(
            schedule = DemandEventSchedule.create(seed = 1u, fromDay = 0L).copy(nextDraw = 999L),
            day = announceDay,
            stationFlows = emptyList(),
            existingStations = setOf(1L, 2L),
            scenario = scenario,
        )!!
        assertEquals(
            listOf(DemandEvent(DemandEventKind.FESTIVAL, 1L, announceDay, lanternStart, lanternStart + 4L, 900L)),
            lunarDay.events,
        )
    }

    // endregion

    // region Validation & JSON round-trip with real SaveFixtures

    @Test
    fun badEventsVenuesSitesAndDrawsAreRefused() {
        val base = DemandEventSchedule.create(seed = 9u, fromDay = 0L)
        val existing = stationIds.toSet()

        val badEvents = listOf(
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 99L, announced = 0L, start = 1L, end = 2L, boost = 600L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 2L, end = 2L, boost = 600L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 0L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 2_001L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 5L, start = 6L, end = 7L, boost = 600L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = Long.MIN_VALUE, start = Long.MIN_VALUE, end = Long.MAX_VALUE, boost = 600L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 32L, boost = 600L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 1_140L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, closes = 1_320L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 1_150L, closes = 1_320L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 1_140L, closes = 1_140L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 90L, closes = 300L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, opens = 1_200L, closes = 1_380L),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, venue = ""),
            DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 1L, end = 2L, boost = 600L, venue = "a".repeat(65)),
        )
        for (bad in badEvents) {
            assertEquals(
                "Expected rejection for $bad",
                "A demand event is not one the game could have drawn.",
                engine.demandEventProblem(base.copy(events = listOf(bad)), day = 0L, existingStations = existing, bounds = defaultBounds),
            )
        }

        // Day past event.end is rejected; day == event.end is accepted.
        val ending = DemandEvent(DemandEventKind.CROWD_SURGE, station = 1L, announced = 0L, start = 0L, end = 2L, boost = 600L)
        assertNull(engine.demandEventProblem(base.copy(events = listOf(ending)), day = 2L, existingStations = existing, bounds = defaultBounds))
        assertNotNull(engine.demandEventProblem(base.copy(events = listOf(ending)), day = 3L, existingStations = existing, bounds = defaultBounds))

        // Out-of-range draws and too many events.
        assertEquals(
            "The demand events are out of range.",
            engine.demandEventProblem(base.copy(draws = Long.MAX_VALUE), day = 0L, existingStations = existing, bounds = defaultBounds),
        )
        assertEquals(
            "The demand events are out of range.",
            engine.demandEventProblem(base.copy(draws = -1L), day = 0L, existingStations = existing, bounds = defaultBounds),
        )

        // Bad festival sites and bad event venues.
        val dupSite = listOf(
            FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(10L, 10L)),
            FestivalSite(FestivalKind.MID_AUTUMN, CatalogPlanPoint(20L, 20L)),
        )
        assertEquals(
            "A festival place is out of range.",
            engine.demandEventProblem(base.copy(sites = dupSite), day = 0L, existingStations = existing, bounds = defaultBounds),
        )
        val outVenue = EventVenue("a", EventVenueKind.STADIUM, CatalogPlanPoint(99_999L, 100L), 10L)
        val overSeats = EventVenue("a", EventVenueKind.STADIUM, CatalogPlanPoint(100L, 100L), 300_000L)
        val dupVenues = listOf(
            EventVenue("a", EventVenueKind.STADIUM, CatalogPlanPoint(100L, 100L), 10L),
            EventVenue("a", EventVenueKind.STADIUM, CatalogPlanPoint(100L, 100L), 10L),
        )
        for (badVenues in listOf(listOf(outVenue), listOf(overSeats), dupVenues)) {
            assertEquals(
                "An event venue is out of range.",
                engine.demandEventProblem(base.copy(venues = badVenues), day = 0L, existingStations = existing, bounds = defaultBounds),
            )
        }
    }

    @Test
    fun jsonOmitsOptionalFieldsWhenAbsentAndRoundTripsSaveFixtures() {
        val plainEvent = DemandEvent(DemandEventKind.CROWD_SURGE, station = 3L, announced = 0L, start = 0L, end = 1L, boost = 700L)
        val plainEventJson = MultiRegionJson.encode(plainEvent)
        assertFalse(plainEventJson.contains("opens"))
        assertFalse(plainEventJson.contains("closes"))
        assertFalse(plainEventJson.contains("venue"))
        assertFalse(plainEventJson.contains("festival"))
        assertEquals(plainEvent, DemandEvent.fromJson(MultiRegionJson.parse(plainEventJson)))

        val plainSchedule = DemandEventSchedule.create(seed = 5u, fromDay = 0L)
        val plainScheduleJson = MultiRegionJson.encode(plainSchedule)
        assertFalse(plainScheduleJson.contains("sites"))
        assertFalse(plainScheduleJson.contains("venues"))
        assertEquals(plainSchedule, DemandEventSchedule.fromJson(MultiRegionJson.parse(plainScheduleJson)))

        // Reject negative or > UInt32 seed in JSON.
        assertThrows(MultiRegionDecodingException::class.java) {
            DemandEventSchedule.fromJson(MultiRegionJson.parse("""{"draws":0,"events":[],"nextDraw":5,"seed":-1}"""))
        }

        // Round-trip and validate real SaveFixtures containing demandEvents.
        for (fixtureName in listOf(
            "v19-scenario-festival.json",
            "v84-festivals.json",
            "v98-demand-hours.json",
            "v104-event-venues.json",
        )) {
            val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$fixtureName").readText()
            val root = MultiRegionJsonObject(MultiRegionJson.parse(text))
            val world = MultiRegionJsonObject(root.value("world"))
            val rawDemandEvents = world.value("demandEvents")
            val schedule = DemandEventSchedule.fromJson(rawDemandEvents)
            assertEquals("JSON round-trip for $fixtureName", MultiRegionJson.encode(rawDemandEvents), MultiRegionJson.encode(schedule))

            val clockNow = GameTime(MultiRegionJsonObject(world.value("clock")).long("now"))
            val boundsObj = MultiRegionJsonObject(world.value("bounds"))
            val bounds = CatalogWorldBounds(boundsObj.long("width"), boundsObj.long("height"))
            val stations = world.list("stations") { MultiRegionJsonObject(it).long("id") }.toSet()
            assertNull("Fixture $fixtureName must validate cleanly", engine.demandEventProblem(schedule, clockNow, stations, bounds))
        }
    }

    // endregion
}
