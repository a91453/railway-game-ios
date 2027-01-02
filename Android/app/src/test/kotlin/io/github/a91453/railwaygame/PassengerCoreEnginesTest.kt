package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2177: the Android ports of four GameCore files.
 *
 * - `Passenger/PassengerLegFlows.swift` -> [PassengerLegFlowsEngine]
 * - `Passenger/PassengerRouteMoves.swift` -> [PaxRouteMoves]
 * - `Passenger/PassengerRouteSearch.swift` -> [PaxRouteSearches]
 * - `Passenger/StationPassengers.swift` -> [StationPassengers]
 *
 * 1. The Swift files, and what they read of others, are locked (comments and
 *    whitespace stripped);
 * 2. Hand-worked cases of each rule, with its limits;
 * 3. Swift 6.4.4 golden sweeps: the whole of GameCore, unmodified, was compiled
 *    and run on seeded random values; the same seeds here must give the same
 *    lines, all of them (their count and SHA-256).
 */
class PassengerCoreEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String = source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    // region 1. Source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "PassengerLegFlows" to "00953bab5adf1a03f8308319c1fe28e328a1ed4002f4413ba368bac1a59f1257",
            "PassengerRouteMoves" to "578c167cbb265b756e311b28d3aa92fbe040bc4bd16c8a8c8e96cd97d93e75dd",
            "PassengerRouteSearch" to "a1536906c30ef30dcf1b9f9d0c19faed204e5a21931ee6d092f813eeb9cce0ff",
            "StationPassengers" to "5427b4b65721f1adb6245f18616f86645ab59c62d592bfb77e7ac4383732a6d0",
        )
        val now = locks.keys.associateWith { sha256(bare(swift("Passenger/$it.swift"))) }
        assertEquals("a Swift file changed: carry the change over to Kotlin, work the sweeps out again, then update this lock", locks, now)
    }

    /** The parts of other files ported with the four, or read by them. */
    @Test
    fun thePartsOfOtherFilesAreTheOnesPorted() {
        val routes = "Passenger/PassengerRoutes.swift"
        val demand = "Passenger/PassengerDemand.swift"
        val locks = mapOf(
            Triple(routes, "public struct PassengerRouteLeg:", "\n}\n") to "dd3bbf4a5adfcaaa1ca23aa2a30e63b8ee135f5f58693935237612b5aba8e462",
            Triple(routes, "public struct PassengerRoute:", "\n}\n") to "e9258ff1b69eeb8d4fbed10eefd11e4aa1d9de428d5c909c18f67d66e3708c41",
            Triple(routes, "static func allowance(fastest", "\n}\n") to "5f2ad3d98b144e293f81a89f72cab57ec1558c70b5e25a4d92f28b51b9418066",
            Triple(routes, "private struct PassengerRouteOrderLeg:", "struct PassengerRideEdge:") to "54dddb040a088deab96aabab25bbb11eb9764ecc54696575237b4e3bab7f1679",
            Triple(routes, "struct ServicePath:", "typealias Walk = PassengerWalk") to "dace7a434d2f4df7bce869141bbb9c89f4c4e29d93cb7bb765e49d3bb4b5f4ba",
            Triple(routes, "struct Lookup {", "/// The calls are derived from the paths.") to "9a2531f00550d0b1cfde64980b994161c8bb57ec2992d747d9d44aa19989d00e",
            Triple(demand, "static func apportion(_ total", "\n    }\n") to "a678c5326f4fb1045b1565a807b7fac100265cc2628d1e2658ab3dd2a4e19990",
            Triple(demand, "struct PassengerPlan: Sendable {", "struct PassengerPlanCache:") to "06a24822a228f2ad0a431a0ebf116cd430da93c036a42f8cd985e7e75efef93d",
        )
        val now = locks.keys.associateWith { (path, start, end) ->
            val source = swift(path)
            assertTrue("$path has no $start", start in source && end in source.substringAfter(start))
            sha256(bare(source.substringAfter(start).substringBefore(end)))
        }
        assertEquals(locks.mapKeys { it.key.second }, now.mapKeys { it.key.second })
    }

    @Test
    fun constantsMatchSwift() {
        val stations = swift("Passenger/StationPassengers.swift")
        assertTrue(stations.contains("public static let fullDaysKept: Int64 = ${StationPassengers.FULL_DAYS_KEPT}\n"))
        assertTrue(stations.contains("public static let capacity: Int64 = 4_000\n"))
        assertEquals(4_000L, StationPassengers.CAPACITY)
        assertTrue(stations.contains("static let maximumReleased: Int64 = 1 << 62\n"))
        assertEquals(4_611_686_018_427_387_904L, StationPassengers.MAXIMUM_RELEASED)
        assertTrue(stations.contains("StationExpansion.allCases.map(\\.capacity).max()!"))
        val capacities = Regex("""case \.\w+: ([\d_]+)""")
            .findAll(swift("Railway/StationExpansion.swift").substringAfter("public var capacity: Int64").substringBefore("public var price"))
            .map { it.groupValues[1].replace("_", "").toLong() }.toList()
        assertEquals(2, capacities.size)
        assertTrue(stations.contains("+ UndergroundRules.maximumLinkCapacity\n"))
        assertEquals(capacities.max() + UndergroundRules.MAXIMUM_LINK_CAPACITY, StationPassengers.MAXIMUM_CAPACITY)
        assertTrue(swift("Passenger/PassengerDemand.swift").contains("static let releaseUnit: Int64 = 3_600\n"))
        assertEquals(3_600L, DemandRemainder.RELEASE_UNIT)
        assertTrue(swift("Passenger/PassengerRouteMoves.swift").contains("static let unreachable = Int64.max / 4\n"))
        assertEquals(2_305_843_009_213_693_951L, PaxRouteMoves.UNREACHABLE)
    }

    // endregion

    // region 2. The legs' flows

    private fun leg(line: Long, from: Long, to: Long, direction: PaxJourneyDirection = OUT, pattern: Long? = null) =
        PaxJourneyLeg(line, pattern, direction, from, to)

    private fun journey(vararg legs: PaxJourneyLeg): PaxJourney = checkNotNull(PaxJourney.of(legs.first().from, legs.toList()))

    /** A pair with [choices], from station 1 to 9 on line 9: what is named of it counts only without any. */
    private fun pair(vararg choices: PaxLegFlowChoice, from: Long = 1L, to: Long = 9L, trip: PassengerTrip = PassengerTrip(9L, OUT)) =
        PaxLegFlowPair(from, to, trip, choices.toList())

    private fun hours(vararg trips: Pair<Int, Long>): List<Long> = trips.toMap().let { at -> List(24) { at[it] ?: 0L } }

    @Test
    fun noPlanIsNotAPlanWithoutTrips() {
        assertFalse(PassengerLegFlowsEngine.keepsPassengerPlan(PaxLegFlowKept.NoPlan))
        assertNull(PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.NoPlan))
        assertTrue(PassengerLegFlowsEngine.keepsPassengerPlan(PaxLegFlowKept.Plan(null)))
        assertEquals(emptyList<PaxLegFlow>(), PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(null)))
    }

    @Test
    fun aPairsTripsGoToTheLegsOfItsChoicesByWeight() {
        val direct = journey(leg(2L, 1L, 3L))
        val changing = journey(leg(1L, 1L, 2L, IN), leg(2L, 2L, 3L))
        val plan = PaxLegFlowPlan(
            pairs = listOf(
                pair(PaxLegFlowChoice(direct, 2L), PaxLegFlowChoice(changing, 1L)),
                // The same leg from another pair is added to it.
                pair(PaxLegFlowChoice(direct, 5L)),
                // Weights of nothing carry nobody.
                pair(PaxLegFlowChoice(journey(leg(9L, 1L, 4L)), 0L)),
            ),
            hourly = hours(0 to 10L, 23 to 1L) + hours(23 to 4L) + hours(5 to 7L),
        )
        // 10 by 2 : 1 is 6 2/3 and 3 1/3, so 7 and 3; a single trip goes to the heavier.
        assertEquals(
            listOf(
                PaxLegFlow(1L, IN, 1L, 2L, hours(0 to 3L)),
                PaxLegFlow(2L, OUT, 1L, 3L, hours(0 to 7L, 23 to 5L)),
                PaxLegFlow(2L, OUT, 2L, 3L, hours(0 to 3L)),
            ),
            PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(plan)),
        )
        // A plan with fewer than 24 hours a pair is no plan.
        assertThrows(IndexOutOfBoundsException::class.java) {
            PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(plan.copy(hourly = plan.hourly.dropLast(1))))
        }
    }

    /** Decision 2183: a direct plan's pairs have no choices, and all their trips are on the line they ride. */
    @Test
    fun aPairWithoutRoutesRidesItsLine() {
        val changing = journey(leg(1L, 1L, 2L), leg(2L, 2L, 3L))
        val plan = PaxLegFlowPlan(
            listOf(
                pair(from = 1L, to = 2L, trip = PassengerTrip(1L, OUT)),
                pair(from = 2L, to = 1L, trip = PassengerTrip(1L, IN)),
                pair(PaxLegFlowChoice(changing, 1L)),
                pair(from = 1L, to = 2L, trip = PassengerTrip(1L, OUT)),
                pair(from = 3L, to = 1L, trip = PassengerTrip(2L, IN)),
            ),
            hours(0 to 5L, 23 to 7L) + hours(8 to 3L) + hours(8 to 4L) + hours(0 to 1L) + hours(),
        )
        assertEquals(
            listOf(
                PaxLegFlow(1L, IN, 2L, 1L, hours(8 to 3L)),
                PaxLegFlow(1L, OUT, 1L, 2L, hours(0 to 6L, 8 to 4L, 23 to 7L)),
                PaxLegFlow(2L, OUT, 2L, 3L, hours(8 to 4L)),
            ),
            PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(plan)),
        )
    }

    /** By name, as Swift sorts them: inbound before outbound. */
    @Test
    fun flowsAreInTheOrderOfTheirDirectionsNames() {
        val plan = PaxLegFlowPlan(
            listOf(pair(PaxLegFlowChoice(journey(leg(1L, 1L, 2L), leg(1L, 2L, 1L, IN), leg(1L, 1L, 3L)), 1L))),
            hours(8 to 2L),
        )
        val flows = checkNotNull(PassengerLegFlowsEngine.plannedPassengerLegFlows(PaxLegFlowKept.Plan(plan)))
        assertEquals(listOf(IN, OUT, OUT), flows.map { it.direction })
        assertEquals(listOf(2L, 1L, 1L), flows.map { it.from })
    }

    // endregion

    // region 3. Moves and routes

    private fun path(
        line: Long,
        vararg stations: Long,
        seconds: List<Long> = List(stations.size - 1) { 120L },
        headway: Long = 10L,
        ring: Boolean = false,
        direction: PaxJourneyDirection = OUT,
        pattern: Long? = null,
        dwell: Long = 30L,
        platforms: List<PlatTransferPlatform?> = emptyList(),
    ) = PaxRouteCachePath(PaxRouteCacheSearchedPath(line, pattern, direction, stations.toList(), seconds, headway, ring, dwell, platforms))

    private fun routes(graph: PaxRouteCacheGraph, from: Long, to: Long, limit: Int = 3, choicesOnly: Boolean = false): List<PaxRoute> =
        PaxRouteSearches(graph).routes(from, to, limit, choicesOnly)

    @Test
    fun aRideIsItsRunningAndDwellsWithHalfAHeadwayOfWaiting() {
        val graph = PaxRouteCacheGraph(listOf(path(1L, 1L, 2L, 3L, seconds = listOf(100L, 121L), headway = 9L)))
        val route = routes(graph, 1L, 3L).single()
        // 100 + the dwell of 30 at station 2 + 121 seconds; half of 9 minutes, up.
        assertEquals(PaxRoute(listOf(PaxRouteLeg(leg(1L, 1L, 3L), 251L)), 5L, 5L, 0L, 0L), route)
        assertEquals(10L, route.totalMinutes)
        assertEquals(551L, route.totalSeconds)
        assertEquals(0, route.transfers)
        assertEquals(journey(leg(1L, 1L, 3L)), route.journey(1L))
        assertNull(route.journey(2L))
        // Nothing runs back, and no station 4 is served.
        assertEquals(emptyList<PaxRoute>(), routes(graph, 3L, 1L))
        assertEquals(emptyList<PaxRoute>(), routes(graph, 1L, 4L))
        assertNull(PaxRouteSearches(graph).route(4L, 1L))
        // The least wait is a minute.
        assertEquals(60L, PaxRouteMoves(PaxRouteCacheGraph(listOf(path(1L, 1L, 2L, headway = 0L)))).wait[0])
    }

    @Test
    fun aChangeCostsWhatTheNamedPlatformsMakeIt() {
        fun platform(edge: Long) = PlatTransferPlatform(2L, edge, 0L, 64L)
        fun graph(here: PlatTransferPlatform?, there: PlatTransferPlatform?) = PaxRouteCacheGraph(
            listOf(path(1L, 1L, 2L, platforms = listOf(null, here)), path(2L, 2L, 3L, platforms = listOf(there, null))),
            platformChanges = mapOf((platform(1L) to platform(2L)) to PlatTransferChange(PlatTransferKind.OTHER_LEVEL, 40L, 30L)),
        )
        assertEquals(1_150L, routes(graph(platform(1L), platform(2L)), 1L, 3L).single().transferSeconds)
        // Not named, or no change known between the two: as at one platform.
        for (other in listOf(graph(null, platform(2L)), graph(platform(1L), null), graph(platform(2L), platform(1L)))) {
            assertEquals(720L, routes(other, 1L, 3L).single().transferSeconds)
        }
        assertEquals(1, routes(graph(null, null), 1L, 3L).single().transfers)
    }

    @Test
    fun nobodyBoardsChangesOrAlightsAtAClosedStation() {
        val paths = listOf(path(1L, 1L, 2L, 3L), path(2L, 2L, 4L))
        val open = PaxRouteCacheGraph(paths)
        val closed = PaxRouteCacheGraph(paths, closed = setOf(2L))
        assertEquals(1, routes(open, 1L, 4L).size)
        assertEquals(emptyList<PaxRoute>(), routes(closed, 1L, 4L))
        assertEquals(emptyList<PaxRoute>(), routes(closed, 1L, 2L))
        assertEquals(emptyList<PaxRoute>(), routes(closed, 2L, 3L))
        // Its trains run through.
        assertEquals(270L, routes(closed, 1L, 3L).single().legs.single().rideSeconds)
        assertEquals(emptyList<Int>(), PaxRouteMoves(closed).reach(PaxRouteMoves(closed).slotOf.getValue(2L)).order.toList())
    }

    @Test
    fun aWalkComesAfterARideAndNeverTwiceInARow() {
        val walks = mapOf(
            2L to listOf(PaxRouteCacheWalk(3L, 100L, PlatTransferTier.PASSAGE), PaxRouteCacheWalk(9L, 1L, PlatTransferTier.OVERLAP)),
            4L to listOf(PaxRouteCacheWalk(5L, 100L, PlatTransferTier.VIRTUAL)),
        )
        val graph = PaxRouteCacheGraph(listOf(path(1L, 1L, 2L), path(2L, 3L, 4L), path(3L, 5L, 6L)), walks)
        val route = routes(graph, 1L, 6L).single()
        assertEquals(listOf(2L, 4L, 6L), route.legs.map { it.ride.to })
        assertEquals(200L, route.walkSeconds)
        assertEquals(1_080L + 1_530L, route.transferSeconds)
        assertEquals(listOf(4L, 44L), listOf(route.walkMinutes, route.transferMinutes))
        assertEquals(2, route.transfers)
        // On foot alone there is no way: not from the start, not to the end.
        assertEquals(emptyList<PaxRoute>(), routes(graph, 2L, 4L))
        assertEquals(emptyList<PaxRoute>(), routes(graph, 1L, 3L))
    }

    @Test
    fun aRingsNextLapTakesANewWait() {
        val ring = path(1L, 1L, 2L, 3L, 1L, ring = true)
        val route = routes(PaxRouteCacheGraph(listOf(ring)), 3L, 2L).single()
        assertEquals(listOf(leg(1L, 3L, 1L), leg(1L, 1L, 2L)), route.legs.map { it.ride })
        assertEquals(10L, route.waitMinutes)
        // Another lap of the same line is no change of trains.
        assertEquals(0, route.transfers)
        assertEquals(emptyList<PaxRoute>(), routes(PaxRouteCacheGraph(listOf(ring.copy(searched = ring.searched.copy(isRing = false)))), 3L, 2L))
    }

    @Test
    fun theSecondAndThirdRoutesAreTheNextCheapest() {
        fun line(id: Long, seconds: Long) = path(id, 1L, 2L, seconds = listOf(seconds))
        // Whole minutes with 5 of waiting: 7, 9, 10 and 13.
        val graph = PaxRouteCacheGraph(listOf(line(4L, 480L), line(3L, 300L), line(2L, 240L), line(1L, 120L)))
        fun lines(limit: Int, choicesOnly: Boolean = false) = routes(graph, 1L, 2L, limit, choicesOnly).map { it.legs.single().ride.line }
        assertEquals(listOf(1L, 2L, 3L), lines(3))
        assertEquals(listOf(1L, 2L), lines(2))
        assertEquals(listOf(1L), lines(1))
        // Asked for no route or fewer, there is none (decision 2183).
        for (limit in listOf(0, -1, Int.MIN_VALUE)) for (choicesOnly in listOf(false, true)) assertEquals(emptyList<Long>(), lines(limit, choicesOnly))
        assertEquals(listOf(1L, 2L, 3L), lines(3, choicesOnly = true))
        // Far beyond the allowance, a choice is not looked for.
        val far = PaxRouteCacheGraph(listOf(line(1L, 120L), line(2L, 3_600L)))
        assertEquals(2, routes(far, 1L, 2L).size)
        assertEquals(1, routes(far, 1L, 2L, choicesOnly = true).size)
        assertEquals(listOf(5L, 5L, 5L, 6L, 50L), listOf(0L, 10L, 11L, 12L, 101L).map(PassengerRouteSearchEngine::allowance))
    }

    @Test
    fun equalRoutesGoToTheLowerLineThenTheFewerChanges() {
        val same = PaxRouteCacheGraph(listOf(path(7L, 1L, 2L), path(3L, 1L, 2L), path(5L, 1L, 2L)))
        assertEquals(listOf(3L, 5L, 7L), routes(same, 1L, 2L).map { it.legs.single().ride.line })
        val a = PaxRoute(listOf(PaxRouteLeg(leg(1L, 1L, 2L), 60L)), 1L, 1L, 0L, 0L)
        val changing = PaxRoute(listOf(PaxRouteLeg(leg(1L, 1L, 3L), 30L), PaxRouteLeg(leg(2L, 3L, 2L), 30L)), 1L, 1L, 0L, 0L)
        val order = PassengerRouteSearchEngine.routeOrder
        assertTrue(order.compare(a, changing) < 0)
        assertTrue(order.compare(a, a.copy(waitMinutes = 2L)) < 0)
        assertTrue(order.compare(a, a.copy(legs = listOf(PaxRouteLeg(leg(1L, 1L, 2L), 61L)))) < 0)
        // The pattern and the direction do not rank a route.
        assertEquals(0, order.compare(a, a.copy(legs = listOf(PaxRouteLeg(leg(1L, 1L, 2L, IN, 4L), 60L)))))
    }

    /** One set of searches answers a pair the same whatever it was asked before. */
    @Test
    fun whatWasAskedBeforeChangesNoAnswer() {
        val draws = Draws(2_177L)
        repeat(30) { round ->
            val graph = graph(draws, round)
            val stations = PaxRouteMoves(graph).slotOf.keys.toList()
            val shared = PaxRouteSearches(graph)
            repeat(20) {
                val from = stations[draws.int(stations.size)]
                val to = stations[draws.int(stations.size)]
                assertEquals(routes(graph, from, to), shared.routes(from, to, 3, choicesOnly = false))
                assertEquals(PaxRouteSearches(graph).route(from, to), shared.route(from, to))
            }
        }
    }

    @Test
    fun secondsThatDoNotFitThrow() {
        val long = Long.MAX_VALUE - 10L
        assertThrows(ArithmeticException::class.java) {
            PaxRouteMoves(PaxRouteCacheGraph(listOf(path(1L, 1L, 2L, 3L, seconds = listOf(1L, long)))))
        }
        assertThrows(ArithmeticException::class.java) {
            PaxRouteSearches(PaxRouteCacheGraph(listOf(path(1L, 1L, 2L, seconds = listOf(long))))).route(1L, 2L)
        }
        assertEquals(0L, PassengerRouteMovesEngine.minutesRoundingUp(-5L, 60L))
        assertEquals(listOf(0L, 1L, 1L, 2L), listOf(0L, 1L, 60L, 61L).map { PassengerRouteMovesEngine.minutesRoundingUp(it, 60L) })
        assertEquals(Long.MAX_VALUE / 60L + 1L, PassengerRouteMovesEngine.minutesRoundingUp(Long.MAX_VALUE, 60L))
    }

    // endregion

    // region 4. The passengers of a station

    private fun minute(minutes: Long) = GameTime(60L * minutes)

    private val home = journey(leg(1L, 1L, 5L), leg(2L, 5L, 8L))
    private val trip = PassengerTrip(1L, OUT)

    @Test
    fun aFullStationTurnsTheRestAway() {
        val empty = StationPassengers(1L)
        assertTrue(empty.isEmpty)
        val almost = empty.release(3_999L, 5L, trip, minute(0L))
        assertEquals(listOf(3_999L, 3_999L, 0L), listOf(almost.waitingCount, almost.released, almost.overflowed))
        assertNull(almost.lastFullDay)
        val exact = almost.release(1L, 5L, trip, minute(1L))
        assertNull("the last place taken turns nobody away", exact.lastFullDay)
        val full = exact.release(7L, home, minute(1_440L))
        assertEquals(listOf(4_000L, 4_007L, 7L), listOf(full.waitingCount, full.released, full.overflowed))
        assertEquals(2, full.waiting.size)
        assertEquals(1L, full.lastFullDay)
        assertEquals(1L, full.fullDays)
        // Above the room there is now, nobody comes in and nobody is sent away.
        assertEquals(StationPassengersAdmission(full, 0L), full.enqueueTransfer(3L, home, minute(1_440L), minute(1_442L), capacity = 50L))
        assertEquals(3L, full.enqueueTransfer(3L, home, minute(1_440L), minute(1_442L), capacity = 8_000L).admitted)
        assertEquals(listOf(4_000L, 4_010L, 10L), full.release(3L, home, minute(1_440L), capacity = 50L).let { listOf(it.waitingCount, it.released, it.overflowed) })
        // Nobody released changes nothing.
        assertEquals(full, full.release(0L, home, minute(1_441L)))
        assertEquals(PassengerLedger(4_007L, 4_000L, 2L, 0L, 7L, 0L, 0L, 0L), full.ledger(4_000L, 2L))
        assertEquals(PassengerLedger.EMPTY, empty.ledger(0L, 0L))
    }

    @Test
    fun theLastEightFullDaysAreRemembered() {
        var record = StationPassengers(1L).markFull(10L)
        assertSame(record, record.markFull(10L))
        assertSame(record, record.markFull(9L))
        record = record.markFull(12L)
        assertEquals(0b101L, record.fullDays)
        assertEquals(listOf(1L, 1L, 2L, 2L), listOf(1L, 2L, 3L, 100L).map { record.fullDayCount(12L, it) })
        assertEquals(0L, record.fullDayCount(11L, 8L))
        assertEquals(0L, record.fullDayCount(12L, 0L))
        assertEquals(1L, record.fullDayCount(14L, 3L))
        assertEquals(0b1000_0001L, StationPassengers(1L).markFull(3L).markFull(10L).fullDays)
        assertEquals(1L, StationPassengers(1L).markFull(3L).markFull(11L).fullDays)
        assertEquals(0xFFL, (0L..20L).fold(StationPassengers(1L)) { days, day -> days.markFull(day) }.fullDays)
        assertEquals(0L, StationPassengers(1L).fullDayCount(5L, -1L))
        assertThrows(IllegalArgumentException::class.java) { record.fullDayCount(12L, -1L) }
    }

    @Test
    fun groupsOfOneJourneyAndMinuteJoinAndOthersGoByDestination() {
        val near = journey(leg(1L, 1L, 3L))
        val far = journey(leg(1L, 1L, 9L))
        val record = StationPassengers(1L)
            .release(4L, home, minute(5L)).release(2L, far, minute(5L)).release(1L, home, minute(5L))
            .release(3L, near, minute(5L)).release(6L, home, minute(6L))
        assertEquals(listOf(3L to 3L, 5L to 5L, 9L to 2L, 5L to 6L), record.waiting.map { it.destination to it.count })
        // Those not ready yet are a group of their own, after the others for the same stop.
        val (later, admitted) = record.enqueueTransfer(8L, home, minute(5L), minute(7L))
        assertEquals(8L, admitted)
        assertEquals(listOf(null, null, minute(7L), null, null), later.waiting.map { it.readyAt })
        assertEquals(24L, later.waitingCount)
        assertEquals(16L, later.released)
        // A group from before stands before.
        assertEquals(minute(4L), later.enqueueTransfer(1L, home, minute(4L), minute(4L)).record.waiting.first().since)
    }

    @Test
    fun leavingReversingAndReindexing() {
        val express = journey(leg(2L, 1L, 5L, pattern = 1L), leg(1L, 5L, 8L, pattern = 2L))
        val record = StationPassengers(1L).release(4L, home, minute(1L)).release(5L, express, minute(2L)).release(6L, 7L, trip, minute(3L))
        val gone = record.abandonGroups { it.line != 2L }
        assertEquals(listOf(5L), gone.left.map { it.count })
        assertEquals(listOf(10L, 2L), listOf(gone.record.waitingCount, gone.record.waiting.size.toLong()))
        assertEquals("the world counts them", 0L, gone.record.abandoned)

        val back = record.reverseDirections(1L)
        assertEquals(listOf(IN, OUT, IN), back.waiting.map { it.direction })
        assertEquals(listOf(IN, OUT), checkNotNull(back.waiting[0].journey).legs.map { it.direction })
        assertEquals(record, back.reverseDirections(1L))

        val kept = record.reindexJourneys(1L, 0L)
        assertEquals(emptyList<WaitingGroup>(), kept.left)
        assertEquals(listOf(1L, 1L), checkNotNull(kept.record.waiting[1].journey).legs.map { it.pattern })
        val lost = record.reindexJourneys(1L, 2L)
        assertEquals(listOf(5L), lost.left.map { it.count })
        assertEquals(10L, lost.record.waitingCount)
    }

    @Test
    fun boardingRefusingAndRemainders() {
        val record = StationPassengers(1L).release(4L, home, minute(1L)).release(5L, home, minute(2L)).release(6L, 7L, trip, minute(3L))
        val boarded = record.board(mapOf(0 to 4L, 2 to 1L, 9 to 3L))
        assertEquals(listOf(5L, 5L), boarded.waiting.map { it.count })
        assertEquals(listOf(minute(2L), minute(3L)), boarded.waiting.map { it.since })
        assertEquals(10L, boarded.waitingCount)
        assertEquals(record, record.board(emptyMap()))

        assertEquals(StationPassengers.MAXIMUM_RELEASED, record.refuse(StationPassengers.MAXIMUM_RELEASED).refuse(5L).refused)
        assertThrows(ArithmeticException::class.java) { record.refuse(1L).refuse(Long.MAX_VALUE) }
        assertFalse(StationPassengers(1L).refuse(1L).isEmpty)

        fun remainders(vararg values: Pair<Long, Long>) = values.map { DemandRemainder(it.first, it.second) }
        val kept = StationPassengers(1L).with(remainders = remainders(2L to 5L, 4L to 6L, 6L to 7L))
        assertEquals(
            remainders(1L to 1L, 2L to 9L, 6L to 7L, 8L to 2L),
            kept.updateRemainders(remainders(1L to 1L, 2L to 9L, 3L to 0L, 4L to 0L, 7L to 0L, 8L to 2L)).remainders,
        )
        assertEquals(kept, kept.updateRemainders(emptyList()))
        assertTrue(kept.updateRemainders(remainders(2L to 0L, 4L to 0L, 6L to 0L)).isEmpty)
    }

    @Test
    fun aRecordIsWrittenAsSwiftWritesIt() {
        val record = StationPassengers(3L).release(2L, home.copyFrom(3L), minute(1L), capacity = 1L)
            .with(demand = StationDemand(SubsidiaryDemandKind.OFFICE, 90L), remainders = listOf(DemandRemainder(5L, 3_599L)))
        val text = "{\"abandoned\":0,\"demand\":{\"dailyTrips\":90,\"kind\":\"office\"},\"lastFullDay\":0,\"overflowed\":1,\"released\":2," +
            "\"remainders\":[{\"destination\":5,\"value\":3599}],\"station\":3,\"waiting\":[{\"count\":1,\"destination\":5,\"direction\":\"outbound\"," +
            "\"journey\":{\"current\":0,\"destination\":8,\"legs\":[{\"direction\":\"outbound\",\"from\":3,\"line\":1,\"to\":5}," +
            "{\"direction\":\"outbound\",\"from\":5,\"line\":2,\"to\":8}],\"origin\":3},\"line\":1,\"since\":60}]}"
        assertEquals(text, MultiRegionJson.encode(record))
        assertEquals(record, StationPassengers.fromJson(MultiRegionJson.parse(text)))
        // More than one full day is written; one alone is not.
        val days = record.markFull(1L).with(arrived = 0L)
        assertTrue(MultiRegionJson.encode(days).contains("\"fullDays\":3,\"lastFullDay\":1"))
    }

    private fun PaxJourney.copyFrom(station: Long): PaxJourney = journey(legs.first().copy(from = station), *legs.drop(1).toTypedArray())

    @Test
    fun aSaveThatCannotBeIsRefused() {
        fun record(members: String) = "{\"station\":1,\"abandoned\":0,\"overflowed\":1,\"released\":9,\"remainders\":[],\"waiting\":[]$members}"
        fun reads(text: String) = StationPassengers.fromJson(MultiRegionJson.parse(text))
        fun refused(text: String) {
            assertThrows(text, MultiRegionDecodingException::class.java) { reads(text) }
        }
        assertEquals(9L, reads(record("")).released)
        assertEquals(1L, reads(record(",\"lastFullDay\":4")).fullDays)
        assertEquals(0L, reads(record(",\"gaveUp\":null")).gaveUp)
        for (members in listOf(
            ",\"demand\":null", ",\"arrived\":null", ",\"refused\":null", ",\"arrived\":9", ",\"gaveUp\":-1",
            ",\"lastFullDay\":-1", ",\"fullDays\":1", ",\"lastFullDay\":4,\"fullDays\":2", ",\"lastFullDay\":4,\"fullDays\":257",
            ",\"refused\":4611686018427387905",
        )) refused(record(members))
        refused(record("").replace("\"released\":9", "\"released\":4611686018427387905"))
        refused("{\"station\":1,\"abandoned\":0,\"overflowed\":0,\"released\":0,\"remainders\":[],\"waiting\":[]}")
        assertEquals(StationPassengers.MAXIMUM_RELEASED, reads(record("").replace("\"released\":9", "\"released\":4611686018427387904")).released)

        fun waiting(vararg groups: String) = record("").replace("\"waiting\":[]", "\"waiting\":[${groups.joinToString(",")}]").replace("\"released\":9", "\"released\":40000")
        fun group(destination: Long, since: Long, count: Long) =
            "{\"line\":1,\"direction\":\"outbound\",\"destination\":$destination,\"since\":$since,\"count\":$count}"
        assertEquals(20_000L, reads(waiting(group(2L, 0L, 10_000L), group(3L, 0L, 10_000L))).waitingCount)
        refused(waiting(group(2L, 0L, 10_000L), group(3L, 0L, 10_001L)))
        refused(waiting(group(2L, 0L, 20_001L)))
        refused(waiting(group(3L, 0L, 1L), group(2L, 0L, 1L)))
        refused(waiting(group(3L, 0L, 1L), group(3L, 0L, 2L)))
        refused(waiting(group(3L, 60L, 1L), group(3L, 0L, 2L)))
        refused(waiting(group(3L, 0L, 0L)))
        // Passengers from elsewhere are not this station's to account for.
        val from = { origin: Long -> MultiRegionJson.encode(WaitingGroup.of(home.copyFrom(origin), minute(0L), 9L)) }
        assertEquals(9L, reads(waiting(from(4L)).replace("40000", "1")).waitingCount)
        refused(waiting(from(1L)).replace("40000", "9"))
        assertEquals(9L, reads(waiting(from(1L)).replace("40000", "10")).waitingCount)
        refused(waiting(from(1L), from(1L)))

        val transfer = WaitingGroup.of(home, minute(3L), 1L, minute(3L))
        assertEquals(transfer, WaitingGroup.fromJson(transfer.toJson()))
        for (group in listOf(
            transfer.copy(readyAt = minute(2L)), transfer.copy(journey = null), transfer.copy(line = 3L), transfer.copy(direction = IN),
            transfer.copy(destination = 8L), transfer.copy(count = 0L),
        )) assertThrows(MultiRegionDecodingException::class.java) { WaitingGroup.fromJson(group.toJson()) }
        for (value in listOf(0L, 3_600L)) {
            assertThrows(MultiRegionDecodingException::class.java) { DemandRemainder.fromJson(DemandRemainder(1L, value).toJson()) }
        }
    }

    /** Every station's passengers in saves of several ages come back as they were written. */
    @Test
    fun savesOfEveryAgeComeBackAsTheyWere() {
        val fixtures = checkNotNull(StringsAndWiringTestSources.repositoryFile("SaveFixtures").listFiles { file -> file.extension == "json" })
        var records = 0
        var groups = 0
        for (file in fixtures.sortedBy { it.name }) {
            val world = (MiniJson.parse(file.readText()) as? JsonValue.Object)?.members?.get("world") as? JsonValue.Object ?: continue
            for (item in (world.members["passengers"] as? JsonValue.Array)?.items.orEmpty()) {
                val record = StationPassengers.fromJson(item)
                assertEquals(file.name, MultiRegionJson.encode(item), MultiRegionJson.encode(record))
                records += 1
                groups += record.waiting.size
            }
        }
        assertTrue("$records records and $groups groups were read", records > 100 && groups > 100)
    }

    // endregion

    // region 5. Sweeps against Swift 6.4.4

    /** SplitMix64, as the Swift program that wrote the answers draws. */
    private class Draws(seed: Long) {
        private var state = seed.toULong()

        fun next(count: Long): Long {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return ((z xor (z shr 31)) % count.toULong()).toLong()
        }

        fun int(count: Int): Int = next(count.toLong()).toInt()

        fun one(among: Long): Boolean = next(among) == 0L
    }

    private class Answers {
        private val sha = MessageDigest.getInstance("SHA-256")
        private var lines = 0

        fun line(text: String) {
            sha.update("$text\n".encodeToByteArray())
            lines += 1
        }

        val result: String get() = "$lines " + sha.digest().joinToString("") { "%02x".format(it) }
    }

    private fun answers(seed: Long, run: Answers.(Draws) -> Unit): String = Answers().apply { run(Draws(seed)) }.result

    private fun joined(values: Iterable<*>, separator: String = ","): String = values.joinToString(separator)

    private fun platform(station: Long, edge: Long) = PlatTransferPlatform(station, edge, 0L, 100L)

    private fun randomGraph(d: Draws, stations: Int, lines: Int, ties: Boolean): PaxRouteCacheGraph {
        val paths = ArrayList<PaxRouteCachePath>()
        repeat(lines) {
            val line = 1L + d.int(lines)
            val pattern = if (d.one(3)) d.next(3) else null
            val pool = (1L..stations).toMutableList()
            val calls = ArrayList<Long>()
            repeat(minOf(stations, 2 + d.int(5))) { calls += pool.removeAt(d.int(pool.size)) }
            val ring = d.one(4)
            if (ring) calls += calls[0] else if (d.one(8) && calls.size > 2) calls += calls[0]
            val runs = List(calls.size - 1) { if (ties) 60L * d.next(3) else 45L + d.next(500) }
            val headway = if (ties) 2L * (1L + d.next(2)) else d.next(40)
            val dwell = if (ties) 30L * d.next(2) else d.next(70)
            val named = d.one(2)
            for (direction in listOf(OUT, IN)) {
                val stops = if (direction == OUT) calls.toList() else calls.reversed()
                val platforms = if (named) stops.map { if (d.one(3)) null else platform(it, d.next(3)) } else emptyList()
                val seconds = if (direction == OUT) runs else runs.reversed()
                paths += PaxRouteCachePath(PaxRouteCacheSearchedPath(line, pattern, direction, stops, seconds, headway, ring, dwell, platforms))
                if (d.one(6)) break
            }
        }
        return finish(d, paths, stations)
    }

    private fun corridors(d: Draws, lines: Int, length: Int, ties: Boolean): PaxRouteCacheGraph {
        val paths = ArrayList<PaxRouteCachePath>()
        var stations = length
        for (line in 1L..lines) {
            var calls = (1L..length).filter { !d.one(5) }
            if (d.one(2)) {
                stations += 1
                calls = calls + stations.toLong()
            }
            if (calls.size < 2) calls = listOf(1L, length.toLong())
            val runs = List(calls.size - 1) { if (ties) 60L + 60L * d.next(2) else 60L + d.next(200) }
            val headway = if (ties) 4L else 2L + d.next(20)
            paths += PaxRouteCachePath(PaxRouteCacheSearchedPath(line, null, OUT, calls, runs, headway, false, 30L))
            paths += PaxRouteCachePath(PaxRouteCacheSearchedPath(line, null, IN, calls.reversed(), runs.reversed(), headway, false, 30L))
        }
        return finish(d, paths, stations)
    }

    private fun finish(d: Draws, paths: List<PaxRouteCachePath>, stations: Int): PaxRouteCacheGraph {
        val closed = (1L..stations).filter { d.one(14) }.toSet()
        val walks = LinkedHashMap<Long, MutableList<PaxRouteCacheWalk>>()
        for (from in 1L..stations) {
            if (from in closed) continue
            for (to in 1L..stations + 1) {
                if (to == from || to in closed || !d.one(stations.toLong())) continue
                val seconds = d.next(500)
                walks.getOrPut(from) { ArrayList() } += PaxRouteCacheWalk(to, seconds, PlatTransferTier.entries[d.int(4)])
            }
        }
        val changes = LinkedHashMap<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>()
        for (station in 1L..stations) {
            for (a in 0L..<3L) {
                for (b in 0L..<3L) {
                    if (d.one(4)) continue
                    val kind = PlatTransferKind.entries[d.int(4)]
                    val walk = d.next(200)
                    changes[platform(station, a) to platform(station, b)] = PlatTransferChange(kind, walk, d.next(90))
                }
            }
        }
        return PaxRouteCacheGraph(paths, walks, closed, changes)
    }

    private fun graph(d: Draws, round: Int): PaxRouteCacheGraph {
        val ties = round % 2 == 1
        if (round % 5 == 4) return corridors(d, 3 + d.int(3), 6 + d.int(5), ties)
        return randomGraph(d, 3 + d.int(10), 1 + d.int(7), ties)
    }

    private fun text(route: PaxRoute): String =
        joined(route.legs.map { (ride, seconds) -> "${ride.line}:${ride.pattern ?: "-"}:${ride.direction.rawValue}:${ride.from}>${ride.to}=$seconds" }, " ") +
            " | ${route.rideMinutes} ${route.waitMinutes} ${route.transferMinutes} ${route.walkMinutes} ${route.transferSeconds} ${route.walkSeconds}" +
            " ${route.totalMinutes} ${route.transfers}"

    private fun text(way: PaxRouteMoves.Way?): String = way?.let { "${it.boarding}/${joined(it.taken)}" } ?: "none"

    @Test
    fun movesSweepMatchesSwift() {
        val result = answers(217_701L) { d ->
            repeat(400) { round ->
                val m = PaxRouteMoves(graph(d, round))
                line(
                    "${m.calls} ${m.states} ${m.to.size} ${joined(m.firstCall.asList())} ${joined(m.path.asList())} ${joined(m.slot.asList())} " +
                        "${joined(m.wait.asList())} ${joined(m.line.asList())} ${joined(m.station.asList())} ${joined(m.closed.asList())}",
                )
                line(joined(m.callsAt.map { joined(it.asList()) }, ";"))
                line("${joined(m.first.asList())} ${joined(m.from.asList())} ${joined(m.to.asList())} ${joined(m.seconds.asList())} ${joined(m.changes.asList())}")
                line(joined(m.to.indices.map { "${m.moveWait[it]}/${m.moveTransfer[it]}/${m.moveWalk[it]}" }))
                line("${joined(m.firstInto.asList())} ${joined(m.into.asList())}")
                for (slot in m.callsAt.indices) {
                    line("toward $slot ${joined(m.secondsToward(slot).asList())}")
                    val reach = m.reach(slot)
                    val order = reach.order.toList()
                    line("reach $slot ${joined(reach.seconds.asList())} ${joined(reach.before.asList())} ${joined(order)}")
                    if (order.isEmpty()) continue
                    val ban = d.int(m.calls)
                    val limit = if (d.one(4)) PaxRouteMoves.UNREACHABLE - 1L else 600L + d.next(6_000)
                    val target = d.int(m.callsAt.size)
                    val parts = IntArray(m.states)
                    for (state in order) {
                        val before = reach.before[state]
                        if (before >= 0) parts[state] = maxOf(parts[before], if (state and 1 == 1 && before / 2 == ban) 1 else 0)
                    }
                    val next = m.reach(reach, ban, 0, parts, m.secondsToward(target), limit)
                    line("banned $ban $target $limit ${joined(next.seconds.asList())} ${joined(next.before.asList())} ${joined(next.order.toList())}")
                }
            }
            val queue = PaxRouteQueue()
            repeat(20_000) {
                if (d.one(3)) {
                    line(queue.pop()?.let { "${it.seconds} ${it.state}" } ?: "empty")
                } else {
                    val seconds = d.next(50) - 5L
                    queue.push(seconds, d.int(30))
                }
            }
            while (true) {
                val (seconds, state) = queue.pop() ?: break
                line("$seconds $state")
            }
            line("${queue.isEmpty}")
        }
        assertEquals("23934 8f58b345dac1e3ef937e5b77ce896aa26e90360bcfd461a1a87d8268fc39ac4f", result)
    }

    @Test
    fun searchSweepMatchesSwift() {
        val result = answers(217_702L) { d ->
            repeat(260) { round ->
                val m = PaxRouteMoves(graph(d, round))
                val search = PaxRouteSearch(m)
                val slots = m.callsAt.size
                repeat(12) {
                    val origin = d.int(slots)
                    val target = d.int(slots)
                    val banned = List(d.int(4)) { d.int(m.calls) }
                    if (d.one(2)) {
                        search.restart(origin, banned)
                        val asked = StringBuilder("free $origin ${joined(banned)}")
                        repeat(3) {
                            val to = d.int(slots)
                            val way = search.way(to)
                            asked.append(" $to:${text(way)}:${search.size}")
                            if (way != null) asked.append(" ${joined(m.rides(way))} ${text(m.route(way))}")
                        }
                        line(asked.toString())
                    } else {
                        val bound = 300L + d.next(5_000)
                        search.restart(origin, banned, m.secondsToward(target), bound)
                        val way = search.way(target, resuming = false)
                        line("held $origin $target $bound ${joined(banned)} ${text(way)} ${search.size} ${search.beyondBound ?: -1}")
                    }
                }
            }
        }
        assertEquals("3120 f354fffa5a2a5e3665e862c6aad77301c608c47ea102aa6bbed20c79070c8faa", result)
    }

    @Test
    fun routesSweepMatchesSwift() {
        fun Answers.ask(d: Draws, graph: PaxRouteCacheGraph, every: Int) {
            val stations = PaxRouteMoves(graph).callsAt.size
            val searches = PaxRouteSearches(graph)
            for (origin in 1..stations + 1) {
                for (destination in 1..stations + 1) {
                    if ((origin * 7 + destination) % every != 0) continue
                    val choicesOnly = d.one(2)
                    val limit = 1 + d.int(3)
                    val routes = searches.routes(origin.toLong(), destination.toLong(), limit, choicesOnly)
                    line("$origin>$destination $limit $choicesOnly " + joined(routes.map(::text), " ; "))
                    if (d.one(5)) line(searches.route(origin.toLong(), destination.toLong())?.let(::text) ?: "none")
                }
            }
            line("work ${searches.boundedSearches} ${searches.boundedLabels}")
        }
        fun route(d: Draws): PaxRoute {
            val legs = List(d.int(4)) {
                val line = 1L + d.int(2)
                val pattern = if (d.one(2)) null else 0L
                val direction = if (d.one(2)) OUT else IN
                val from = 1L + d.int(2)
                PaxRouteLeg(PaxJourneyLeg(line, pattern, direction, from, 1L + d.int(2)), 60L * d.next(2))
            }
            return PaxRoute(legs, d.next(2), d.next(2), 30L * d.next(4), 30L * d.next(3))
        }
        val result = answers(217_703L) { d ->
            repeat(400) { round -> ask(d, graph(d, round), every = 1) }
            repeat(6) { round ->
                ask(d, if (round % 2 == 0) corridors(d, 12, 40, round % 4 == 0) else randomGraph(d, 60, 40, round % 4 == 1), every = 11)
            }
            val order = PassengerRouteSearchEngine.routeOrder
            repeat(20_000) {
                val a = route(d)
                val b = route(d)
                line("${text(a)} ? ${text(b)} ${order.compare(a, b) < 0} ${order.compare(b, a) < 0} ${PassengerRouteSearchEngine.allowance(a.totalMinutes * 7L)}")
            }
            repeat(4_000) {
                val value = d.next(100_000) - 20_000L
                line("${PassengerRouteMovesEngine.minutesRoundingUp(value, 1L + d.next(100))}")
            }
        }
        assertEquals("61011 ea55a62f1e3c0caae8c83ee2f058e58fe5dc9b3715c02ade5393d066870804b0", result)
    }

    /** Services of one line that run alike: routes only their patterns or directions tell apart. */
    @Test
    fun twinServicesSweepMatchesSwift() {
        val result = answers(217_708L) { d ->
            repeat(500) { round ->
                val paths = ArrayList<PaxRouteCachePath>()
                for (path in graph(d, round).paths) {
                    paths += path
                    if (!d.one(2)) continue
                    val own = path.searched
                    val direction = if (d.one(2)) own.direction else own.direction.opposite
                    paths += PaxRouteCachePath(own.copy(pattern = (own.pattern ?: 5L) + 1L, direction = direction, platforms = emptyList()))
                }
                val graph = finish(d, paths, paths.maxOf { it.searched.stations.max() }.toInt())
                val stations = PaxRouteMoves(graph).callsAt.size
                val searches = PaxRouteSearches(graph)
                for (origin in 1L..stations) {
                    for (destination in 1L..stations) {
                        val routes = searches.routes(origin, destination, 3, choicesOnly = d.one(4))
                        line("$origin>$destination " + joined(routes.map(::text), " ; "))
                    }
                }
                line("work ${searches.boundedSearches} ${searches.boundedLabels}")
            }
        }
        assertEquals("30086 32503939a2bcbd8fa8be3203759fdc0be450e4c88dd54934d5dbc6848a0f29ad", result)
    }

    @Test
    fun legOrdersSweepMatchesSwift() {
        val result = answers(217_704L) { d ->
            repeat(300) {
                val nodes = ArrayList<PaxRouteOrder>()
                repeat(40) {
                    val from = nodes.getOrNull(d.int(nodes.size + 1) - 1)
                    val aboard = d.one(2)
                    val line = d.next(3)
                    val board = d.next(3)
                    nodes += PaxRouteOrder.riding(from, aboard, line, board, d.next(3))
                }
                line(joined(nodes.map { "${it.line}:${it.from}:${it.to}:${it.depth}" }))
                repeat(60) {
                    val a = d.int(41) - 1
                    val b = d.int(41) - 1
                    line("$a $b ${PaxRouteOrder.precedes(nodes.getOrNull(a), nodes.getOrNull(b))}")
                }
            }
        }
        assertEquals("18300 3c08bcca09fe450bb61242869fcb193ffa60c36746bc70d0d79a5dc4df3e9c3e", result)
    }

    private fun journey(d: Draws): PaxJourney {
        val stations = 6L
        val origin = 1L + d.next(stations)
        val legs = ArrayList<PaxJourneyLeg>()
        var at = origin
        val count = 1 + d.int(4)
        while (legs.size < count) {
            var to = 1L + d.next(stations)
            if (to == at) to = at % stations + 1L
            if (legs.size == count - 1 && to == origin) {
                val beside = origin % stations + 1L
                to = if (beside == at) at % stations + 1L else beside
            }
            val line = 1L + d.next(3)
            val pattern = if (d.one(2)) null else d.next(3)
            legs += PaxJourneyLeg(line, pattern, if (d.one(2)) OUT else IN, at, to)
            at = to
        }
        var made = checkNotNull(PaxJourney.of(origin, legs))
        repeat(d.int(count)) { made = checkNotNull(made.next) }
        return made
    }

    @Test
    fun legFlowsSweepMatchesSwift() {
        val result = answers(217_705L) { d ->
            fun flows(kept: PaxLegFlowKept) = PassengerLegFlowsEngine.plannedPassengerLegFlows(kept)
            line("${PassengerLegFlowsEngine.keepsPassengerPlan(PaxLegFlowKept.NoPlan)} ${flows(PaxLegFlowKept.NoPlan) == null}")
            line("${PassengerLegFlowsEngine.keepsPassengerPlan(PaxLegFlowKept.Plan(null))} ${flows(PaxLegFlowKept.Plan(null))?.size}")
            repeat(400) { round ->
                val hourly = ArrayList<Long>()
                val pairs = List(d.int(7)) { index ->
                    val choices = List(d.int(4)) { PaxLegFlowChoice(journey(d), if (d.one(6)) 0L else 1L + d.next(2_000)) }
                    repeat(24) { hourly += if (d.one(3)) 0L else if (d.one(10)) d.next(1_000_000) else d.next(40) }
                    // The line it rides, which counts for a pair without choices (decision 2183): no draws of its own.
                    val trip = PassengerTrip(1L + (index + round) % 3, if (index % 2 == 0) OUT else IN)
                    PaxLegFlowPair(1L + index % 6, 1L + (index + 1 + round % 5) % 6, trip, choices)
                }
                val kept = PaxLegFlowKept.Plan(PaxLegFlowPlan(pairs, hourly))
                val answer = checkNotNull(flows(kept))
                line("${PassengerLegFlowsEngine.keepsPassengerPlan(kept)} ${answer.size}")
                for (flow in answer) line("${flow.line} ${flow.direction.rawValue} ${flow.from}>${flow.to} ${joined(flow.hourly)}")
            }
        }
        assertEquals("4120 3290b0453820d1ae927d5df52b1611d3fe74becd65c3cfbb5b31d1be0cfd99b4", result)
    }

    private fun read(text: String, decode: (JsonValue) -> MultiRegionEncodable): String =
        try {
            MultiRegionJson.encode(decode(MultiRegionJson.parse(text)))
        } catch (_: MultiRegionDecodingException) {
            "refused"
        }

    private fun json(groups: List<WaitingGroup>): String = joined(groups.map { MultiRegionJson.encode(it) })

    @Test
    fun stationsSweepMatchesSwift() {
        val result = answers(217_706L) { d ->
            repeat(500) { round ->
                var record = StationPassengers(1L + d.int(6))
                var now = 86_400L * d.next(3) + 60L * d.next(1_440)
                val usual = listOf(4_000L, 8_000L, 16_000L, 50L)[round % 4]
                val journeys = List(5) { journey(d) }
                repeat(40) {
                    // Now and then less room than there are passengers waiting.
                    val capacity = if (d.one(8)) 40L else usual
                    if (d.one(2)) now += if (d.one(12)) 86_400L * (1L + d.next(10)) else 60L * d.next(3)
                    val time = GameTime(now)
                    var said = ""
                    when (d.int(12)) {
                        0, 1, 2 -> {
                            val count = d.next(capacity / 4L)
                            record = record.release(count, journeys[d.int(5)], time, capacity)
                        }
                        3 -> {
                            val count = d.next(capacity / 4L)
                            val to = 1L + d.int(6)
                            val line = 1L + d.int(3)
                            record = record.release(count, to, PassengerTrip(line, if (d.one(2)) OUT else IN), time, capacity)
                        }
                        4, 5 -> {
                            val count = d.next(capacity / 4L)
                            val way = journeys[d.int(5)]
                            val (after, admitted) = record.enqueueTransfer(count, way, time, GameTime(now + 60L * d.next(3)), capacity)
                            record = after
                            said = "$admitted"
                        }
                        6 -> {
                            val line = 1L + d.int(3)
                            val away = 1L + d.int(6)
                            val (after, left) = record.abandonGroups { !(it.line == line && it.destination == away) }
                            said = json(left)
                            val own = left.filter { (it.journey?.origin ?: after.station) == after.station }.sumOf { it.count }
                            record = after.with(abandoned = after.abandoned + own)
                        }
                        7 -> record = record.reverseDirections(1L + d.int(3))
                        8 -> {
                            val line = 1L + d.int(3)
                            val (after, left) = record.reindexJourneys(line, d.next(3))
                            record = after
                            said = json(left)
                        }
                        9 -> {
                            val counts = HashMap<Int, Long>()
                            record.waiting.forEachIndexed { index, group -> if (d.one(2)) counts[index] = d.next(group.count + 1L) }
                            record = record.board(counts)
                        }
                        10 -> record = record.refuse(if (d.one(9)) 1L shl 61 else d.next(90))
                        else -> {
                            val updates = (1L..6L).mapNotNull { if (d.one(2)) DemandRemainder(it, if (d.one(3)) 0L else 1L + d.next(3_599)) else null }
                            record = record.updateRemainders(updates)
                        }
                    }
                    val window = d.next(12)
                    val back = d.next(14) - 2L
                    val audit = record.ledger(record.waitingCount, 3L)
                    val text = MultiRegionJson.encode(record)
                    line(
                        "$text ${record.waitingCount} ${record.isEmpty} ${record.lastFullDay ?: -1} ${record.fullDays} " +
                            "${record.fullDayCount(now / 86_400L + back, window)} ${audit.released} ${audit.waiting} ${audit.riding} ${audit.arrived} " +
                            "${audit.overflowed} ${audit.abandoned} ${audit.refused} ${audit.gaveUp} $said",
                    )
                    line(read(text, StationPassengers::fromJson))
                }
            }
        }
        assertEquals("40000 471c4ad0eb3d42eb82fa7181a5106e3d2b0840e003f847d3b6fcd9a78a4a21aa", result)
    }

    private fun groupText(d: Draws, since: Long, destination: Long): String {
        val parts = ArrayList<String>()
        val count = if (d.one(40)) listOf("0", "-1", "16000", "16001", "9223372036854775807")[d.int(5)] else "${1L + d.next(30)}"
        var line = 1L + d.int(3)
        var to = destination
        var direction = if (d.one(2)) "outbound" else "inbound"
        if (d.one(2)) {
            val way = journey(d)
            if (!d.one(25)) {
                line = way.leg.line
                direction = way.leg.direction.rawValue
            }
            if (!d.one(25)) to = way.leg.to
            parts += "\"journey\":" + MultiRegionJson.encode(way)
            if (d.one(3)) parts += "\"readyAt\":${since + 60L * d.next(4) - if (d.one(12)) 120L else 0L}"
        } else if (d.one(40)) {
            parts += "\"readyAt\":$since"
        } else if (d.one(20)) {
            parts += "\"journey\":null"
        }
        if (d.one(80)) direction = "sideways"
        parts += "\"line\":$line,\"direction\":\"$direction\",\"destination\":$to,\"since\":$since"
        if (!d.one(80)) parts += "\"count\":$count"
        return "{" + joined(parts) + "}"
    }

    @Test
    fun savesSweepMatchesSwift() {
        fun of(d: Draws, vararg values: String) = values[d.int(values.size)]
        val result = answers(217_707L) { d ->
            repeat(30_000) {
                val members = ArrayList<String>()
                if (!d.one(80)) members += "\"station\":${1 + d.int(6)}"
                if (d.one(3)) {
                    val last = if (d.one(6)) "null" else "{\"kind\":\"shopping\",\"dailyTrips\":0}"
                    members += "\"demand\":" + of(
                        d, "{\"kind\":\"office\",\"dailyTrips\":900}", "{\"kind\":\"scenic\",\"dailyTrips\":5,\"homeShare\":10}",
                        "{\"kind\":\"civic\",\"dailyTrips\":1000000}", last,
                    )
                }
                val groups = ArrayList<String>()
                var since = 600L
                var destination = 1L
                repeat(d.int(4)) {
                    if (d.one(2)) {
                        since += 60L * d.next(3)
                        destination = 1L + d.int(3)
                    } else if (!d.one(5)) {
                        destination += 1L
                    }
                    groups += if (d.one(12) && groups.isNotEmpty()) groups.last() else groupText(d, since, destination)
                }
                members += "\"waiting\":[${joined(groups)}]"
                val released = if (d.one(6)) 0L else 60L + d.next(300)
                members += "\"released\":" + if (d.one(30)) of(d, "-1", "4611686018427387904", "4611686018427387905", "9223372036854775807") else "$released"
                val overflowed = if (d.one(2)) 0L else d.next(80)
                val sent = if (d.one(60)) -1L else overflowed
                members += "\"overflowed\":$sent,\"abandoned\":${if (d.one(60)) -2L else if (d.one(2)) 0L else d.next(60)}"
                for (key in listOf("arrived", "refused", "gaveUp")) {
                    if (!d.one(3)) continue
                    members += "\"$key\":" + if (d.one(15)) of(d, "null", "-1", "4611686018427387904", "4611686018427387905") else "${d.next(40)}"
                }
                val remainders = ArrayList<String>()
                var place = 0
                repeat(d.int(4)) {
                    if (!d.one(12)) place += 1 + d.int(3)
                    remainders += "{\"destination\":$place,\"value\":${if (d.one(20)) of(d, "0", "3600", "-1", "3599") else "${1L + d.next(3_599)}"}}"
                }
                members += "\"remainders\":[${joined(remainders)}]"
                if (if (overflowed > 0L) !d.one(3) else d.one(20)) {
                    members += "\"lastFullDay\":" + if (d.one(12)) of(d, "null", "-1", "0") else "${d.next(90)}"
                    if (d.one(2)) members += "\"fullDays\":" + if (d.one(8)) of(d, "0", "2", "256", "257", "null") else "${1L + 2L * d.next(128)}"
                } else if (d.one(20)) {
                    members += "\"fullDays\":" + of(d, "0", "1", "null")
                }
                // Swift worked the digest out when no station held more than 16,000 (decision 1854 made it 20,000).
                line(
                    read("{${joined(members)}}") {
                        StationPassengers.fromJson(it).also { record -> if (record.waitingCount > 16_000L) throw MultiRegionDecodingException("over 16,000") }
                    },
                )
            }
            repeat(10_000) {
                val since = 60L * d.next(40)
                val to = 1L + d.int(4)
                line(read(groupText(d, since, to), WaitingGroup::fromJson))
                val destination = d.int(9)
                line(read("{\"destination\":$destination,\"value\":${d.next(3_800) - 100L}}", DemandRemainder::fromJson))
            }
        }
        assertEquals("50000 50d6b92d81d130367d87cc8fff760dbc83a7b43b675405731c63741ef8a467be", result)
    }

    // endregion

    private companion object {
        val OUT = PaxJourneyDirection.OUTBOUND
        val IN = PaxJourneyDirection.INBOUND
    }
}
