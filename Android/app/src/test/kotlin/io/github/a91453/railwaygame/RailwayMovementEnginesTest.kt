package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2181: the Android ports of five files of GameCore's railway.
 *
 * - `Railway/TrainMovement.swift` -> [TrainMovement], [TrainMovementEngine]
 * - `Railway/RailwayNetworkTrains.swift` -> [RailwayTrainsNetwork]
 * - `Railway/TrainTrips.swift` -> [TripCall], [TrainTrip], [TrainTripsEngine]
 * - `Railway/DrivenRun.swift` -> [DrivenRun], [DrivingRecord], [DrivenRunEngine]
 * - `Railway/TrackSystem.swift` -> [TrackSystem], [TrackKind], [TrackCompatibility], [TrackSystemEngine]
 *
 * 1. The five Swift files, and the rules they read of others that are ported
 *    with them, are locked (comments and whitespace stripped), and constants are
 *    read from the Swift sources;
 * 2. Hand-worked cases of each rule, with its limits, and what is refused;
 * 3. Swift 6.4.4 golden sweeps: the whole of GameCore, unmodified, was run on
 *    seeded random values; the same seeds here must give the same lines, all of
 *    them (their count and SHA-256).
 */
class RailwayMovementEnginesTest {
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray()).joinToString("") { "%02x".format(it) }

    private fun bare(text: String): String = text.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun refused(block: () -> Unit) {
        assertThrows(IllegalArgumentException::class.java) { block() }
    }

    private fun overflows(block: () -> Unit) {
        assertThrows(ArithmeticException::class.java) { block() }
    }

    private fun undecodable(block: () -> Unit) {
        assertThrows(MultiRegionDecodingException::class.java) { block() }
    }

    private fun forward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.FORWARD)
    private fun backward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.BACKWARD)
    private fun at(traversal: InterlockingTraversal, offset: Long) = EmptyRunPlatPosition(traversal, offset)

    // region 1. Source locks and constants

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "TrainMovement" to "1a9a8441bfd2dcafb3c390bbd4a8de3a0a89d5abbb30d7b5db053b3bcb6ec0b3",
            "RailwayNetworkTrains" to "c5289c00dd0c79b1e6e4ee405416be39c8a91d21afe1dd30578cb31a8773a656",
            "TrainTrips" to "48287ca66eaf2ba8674f26ffd7f3e1cf8c8ab9ab57414048c47f205ddb2ad220",
            "DrivenRun" to "0bd81983157e2c94ca52a6b1016b6351ef85db63dd7bf05c5aea1670d7d81a64",
            "TrackSystem" to "250c91768eb40bfc0ca551ca482435d80ff04dd2f1ab607b1c967be17d6d3b47",
        )
        for ((file, expected) in locks) {
            assertEquals("$file.swift changed: carry the change over to Kotlin, then update this lock", expected, sha256(bare(swift("Railway/$file.swift"))))
        }
    }

    /** The rules of other Swift files that are written out in these ports, or that they take from an earlier one. */
    @Test
    fun theRulesReadOfOtherFilesAreTheOnesPorted() {
        val locks = listOf(
            Triple("RouteResources", "func resources(covering", "02d1497d35c55012ca87859f258ae13e5ce65b3a381d70eea20f744c1fcf92da"),
            Triple("RouteNeeds", "func bodyStretches", "020781b38c61dbf05c873de23c47794107eed926fe5cfe5df99c77b89e9eecab"),
            Triple("TrackSections", "static func share(of track", "c7e1e770a7b40ea0503642b468ebd30cad34c8e844e06b95a09860b5ca3fe466"),
            Triple("ServiceDwell", "static func gap(from", "8854b26acec33e9e2721cba52a3bdff3e1ea079cc21162a66fb820b94924f02a"),
            Triple("RailwayNetwork", "func cutSpans", "321de18c65d51a1298d4993c744a7579aede8a26f13f0b7e3c171622594182a4"),
        )
        for ((file, start, expected) in locks) {
            val source = swift("Railway/$file.swift")
            val from = source.indexOf(start)
            assertTrue("$start is in $file.swift", from >= 0)
            assertEquals("$start of $file.swift changed", expected, sha256(bare(source.substring(from, source.indexOf("\n    }\n", from)))))
        }
    }

    @Test
    fun theConstantsAreSwifts() {
        val source = swift("Railway/DrivenRun.swift")
        fun constant(name: String): Long {
            val value = checkNotNull(Regex("""static let $name(?:: Int64)? = (.+)""").find(source)) { name }.groupValues[1]
            val units = value.replace("WorldCoordinate.unitsPerMetre", WorldCoordinate.UNITS_PER_METRE.toString()).replace("_", "")
            return units.split(" ").let { parts ->
                parts.drop(1).chunked(2).fold(parts[0].toLong()) { sum, (sign, next) -> if (sign == "*") sum * next.toLong() else sum / next.toLong() }
            }
        }
        val ported = mapOf(
            "positionMarks" to DrivenRun.POSITION_MARKS, "timeMarks" to DrivenRun.TIME_MARKS, "handlingMarks" to DrivenRun.HANDLING_MARKS,
            "exactOffset" to DrivenRun.EXACT_OFFSET, "shortOffset" to DrivenRun.SHORT_OFFSET, "pastOffset" to DrivenRun.PAST_OFFSET,
            "exactLateness" to DrivenRun.EXACT_LATENESS, "offLateness" to DrivenRun.OFF_LATENESS,
            "overspeedMarksPerSecond" to DrivenRun.OVERSPEED_MARKS_PER_SECOND, "emergencyMarks" to DrivenRun.EMERGENCY_MARKS,
            "stopWindow" to DrivenRun.STOP_WINDOW, "longest" to DrivenRun.LONGEST, "bonusFloor" to DrivenRun.BONUS_FLOOR,
            "bonusBase" to DrivenRun.BONUS_BASE, "bonusPerRider" to DrivenRun.BONUS_PER_RIDER,
            "shortestSeconds" to DrivenRun.SHORTEST_SECONDS, "assistedBonusMarks" to DrivenRun.ASSISTED_BONUS_MARKS,
        )
        for ((name, value) in ported) assertEquals(name, constant(name), value)
        assertTrue("static let maximumHourly: Int64 = 1 << 40" in swift("Economy/Operations.swift"))
        assertEquals(1L shl 40, LineAccountsEngine.MAXIMUM_HOURLY)
        assertTrue("static let punctualSeconds: Int64 = 5 * GameTime.secondsPerMinute" in swift("Railway/RealisticOperation.swift"))
        assertEquals(300L, LineAccountsEngine.PUNCTUAL_SECONDS)
        assertTrue("static let spanLength: Int64 = 1_024" in swift("Railway/RailwayNetwork.swift"))
        assertEquals(1_024L, BlockSectionsEngine.SPAN_LENGTH)
    }

    // endregion

    // region 2. TrainMovement

    @Test
    fun aMinutesSecondsAddUpToTheRate() {
        assertEquals(17L, TrainMovementEngine.distance(1_024, 0, 1))
        assertEquals(1_024L, (0L until 60).sumOf { TrainMovementEngine.distance(1_024, it, it + 1) })
        assertEquals(0L, TrainMovementEngine.distance(59, 0, 1))
        assertEquals(1L, TrainMovementEngine.distance(59, 59, 60))
        assertEquals(Long.MAX_VALUE, TrainMovementEngine.distance(Long.MAX_VALUE, 0, 60))
    }

    @Test
    fun aTrainStopsWhereItsPathEnds() {
        fun go(distance: Long, end: Long? = null, edges: List<Long> = listOf(2, 3), blocked: Long? = null) =
            TrainMovementEngine.travel(forward(1), 40, 100, distance, edges, 0, end) { _, next ->
                if (next == blocked) null else TrainMovementEntry(backward(next), 100)
            }
        assertEquals(TrainMovementTravel(at(forward(1), 100), 0), go(60))
        assertEquals("one unit more enters the next edge", TrainMovementTravel(at(backward(2), 1), 1), go(61))
        assertEquals(TrainMovementTravel(at(backward(3), 100), 2), go(Long.MAX_VALUE))
        assertEquals("the end is on the last edge", TrainMovementTravel(at(backward(3), 7), 2), go(Long.MAX_VALUE, end = 7))
        assertEquals(TrainMovementTravel(at(backward(2), 50), 1), go(110, end = 7))
        assertEquals("what cannot be entered stays unconsumed", TrainMovementTravel(at(backward(2), 100), 1), go(900, blocked = 3))
        assertEquals("a train there does not move", TrainMovementTravel(at(forward(1), 40), 0), go(9, end = 40, edges = emptyList()))
        refused { go(-1) }
        refused { go(1, end = 39, edges = emptyList()) }
    }

    @Test
    fun aMovementFitsWhereItsTrainStands() {
        val ahead = TrainMovement(rate = 5, cursor = 1, edges = listOf(2, 3))
        assertEquals(listOf(3L), ahead.remainingEdges)
        assertTrue(ahead.fits(at(forward(2), 0)))
        assertFalse("the last edge entered is the one it is on", ahead.fits(at(forward(1), 0)))
        assertFalse("not the next one", TrainMovement(0, 0, listOf(2)).fits(at(forward(2), 0)))
        assertFalse("an unplaced train is idle", ahead.fits(null))
        assertTrue(TrainMovement.IDLE.fits(null))
        assertTrue(TrainMovement(0, 0, end = 9).fits(at(forward(1), 9)))
        assertFalse(TrainMovement(0, 0, end = 9).fits(at(forward(1), 10)))
    }

    @Test
    fun aMovementIsReadAsItWasWritten() {
        val text = """{"cursor":1,"edges":[2,3],"end":4,"rate":5}"""
        assertEquals(text, MultiRegionJson.encode(TrainMovement.fromJson(text)))
        assertEquals(TrainMovement.IDLE, TrainMovement.fromJson("""{"rate":0,"cursor":0,"continuation":[]}"""))
        for (bad in listOf(
            """{"rate":0,"cursor":0,"continuation":[{"x":1,"y":1}]}""", """{"rate":0,"cursor":0,"end":null}""", """{"rate":0,"cursor":0,"edges":null}""",
            """{"rate":-1,"cursor":0}""", """{"rate":0,"cursor":2,"edges":[1,2]}""", """{"rate":0,"cursor":0,"edges":[2,2]}""",
            """{"rate":0,"cursor":0,"edges":[0]}""", """{"rate":0,"cursor":0,"edges":[1],"end":0}""", """{"rate":0,"cursor":1}""",
        )) undecodable { TrainMovement.fromJson(bad) }
    }

    // endregion

    // region 2. The network's trains

    /** Three edges in a row, 1,000, 2,000 and 1,000 long, the middle one laid from right to left. */
    private val row = network(
        nodes = listOf(0L, 1_000L, 3_000L, 4_000L).map { WorldCoordinate(it, 0, 0) },
        edges = listOf(Laid(1, 1, 2), Laid(2, 3, 2), Laid(3, 3, 4)),
    )

    @Test
    fun aBodyLiesBackOverTheTrackItCameBy() {
        assertEquals(listOf(backward(2)), row.transitions(forward(1)))
        assertEquals(emptyList<InterlockingTraversal>(), row.transitions(forward(3)))
        assertEquals(listOf(2L, 1L), row.trailBehind(forward(3), 100, 2_101))
        assertEquals("the tail just reaches the edge's end", listOf(2L), row.trailBehind(forward(3), 100, 2_100))
        assertNull("the track behind ends first", row.trailBehind(forward(3), 100, 3_101))
        assertTrue(row.isTrail(listOf(2, 1), forward(3), 100, 2_101))
        assertFalse("one edge too many", row.isTrail(listOf(2, 1), forward(3), 100, 2_100))
        assertFalse("one too few", row.isTrail(listOf(2), forward(3), 100, 2_101))
        assertEquals(listOf(2L), row.trailAfter(1, emptyList(), listOf(2, 3), 5, 100))
        assertEquals(emptyList<Long>(), row.trailAfter(1, listOf(9), listOf(2, 3), 5, 0))
        refused { row.trailAfter(1, emptyList(), listOf(9, 3), 5, 100) }
    }

    @Test
    fun turningRoundPutsTheHeadWhereTheTailWas() {
        val train = EmptyRunPlatPlacement(at(forward(3), 100), listOf(2, 1), 2_300)
        val turned = EmptyRunPlatPlacement(at(backward(1), 200), listOf(2, 3), 2_300)
        assertEquals(turned, row.reversed(train))
        assertEquals(train, row.reversed(turned))
        val short = EmptyRunPlatPlacement(at(forward(2), 500), emptyList(), 100)
        assertEquals(at(backward(2), 1_600), row.reversed(short).position)
        refused { row.reversed(EmptyRunPlatPlacement(at(forward(9), 0), emptyList(), 0)) }
    }

    @Test
    fun aTrainHoldsEverythingItTouches() {
        fun held(placement: EmptyRunPlatPlacement) = row.resources(placement)
        assertEquals("on the boundary of two spans, both", listOf(LoopCrossingResource.Span(2, 0, 1_000), LoopCrossingResource.Span(2, 1_000, 2_000)),
            held(EmptyRunPlatPlacement(at(forward(2), 1_000), emptyList(), 0)))
        assertEquals("at a node, the node alone", listOf(LoopCrossingResource.Node(2)), held(EmptyRunPlatPlacement(at(forward(1), 1_000), emptyList(), 0)))
        assertEquals(
            listOf(LoopCrossingResource.Node(3), LoopCrossingResource.Span(3, 0, 1_000), LoopCrossingResource.Node(3), LoopCrossingResource.Span(2, 0, 1_000)),
            held(EmptyRunPlatPlacement(at(forward(3), 100), listOf(2), 200)),
        )
        assertEquals(emptyList<LoopCrossingResource>(), row.resources(null))
        assertEquals(listOf(WorldCoordinate(3_100, 0, 0), WorldCoordinate(3_000, 0, 0), WorldCoordinate(2_900, 0, 0)),
            row.bodyPath(EmptyRunPlatPlacement(at(forward(3), 100), listOf(2), 200)))
        assertNull(row.location(at(forward(1), 1_001)))
        assertNull(row.location(at(forward(1), -1)))
    }

    // endregion

    // region 2. The trip log

    private val oneTrain = EmptyRunPlatTrain(
        id = 1, timetable = listOf(
            EmptyRunPlatScheduledStop(1, GameTime(0), GameTime(60)), EmptyRunPlatScheduledStop(2, GameTime(500), GameTime(600)),
            EmptyRunPlatScheduledStop(1, GameTime(1_000), GameTime(1_000)),
        ), timetablePeriod = 2_000,
    )

    private fun waiting(stop: Int, cycle: Long = 0) = oneTrain.copy(execution = EmptyRunPlatExecution.WaitingAtStop(stop, cycle))

    @Test
    fun aTripOpensAtItsFirstCallAndEndsAtItsLast() {
        var log = TrainTripsLog()
        log = TrainTripsEngine.loggingArrival(log, waiting(1), 7, GameTime(5))
        assertEquals("a trip from before the log is not recorded halfway", emptyList<TrainTrip>(), log.trips)
        log = TrainTripsEngine.loggingArrival(log, waiting(0, cycle = 1), 7, GameTime(2_000))
        assertEquals(GameTime(2_060), log.trips.single().scheduledDeparture)
        assertEquals(GameTime(3_000), log.trips.single().scheduledArrival)
        log = TrainTripsEngine.loggingDeparture(log, 1, 1, GameTime(2_100))
        log = TrainTripsEngine.loggingDeparture(log, 1, 1, GameTime(2_200))
        assertEquals("only once", GameTime(2_100), log.trips.single().departure)
        log = TrainTripsEngine.creditingTrip(log, 1, Money(500), 3)
        log = TrainTripsEngine.loggingArrival(log, waiting(1, 1), 7, GameTime(2_500))
        log = TrainTripsEngine.loggingArrival(log, waiting(2, 1), 7, GameTime(3_301))
        val trip = log.trips.single()
        assertFalse(trip.isRunning)
        assertEquals(301L, trip.delay)
        assertEquals(true, trip.isLate)
        assertEquals(
            """{"arrival":3301,"boarded":3,"calls":[[1,2000,2100],[2,2500],[1,3301]],"fare":500,"from":1,"line":7,"plannedArrival":3000,"plannedDeparture":2060,"to":1,"train":1}""",
            MultiRegionJson.encode(trip),
        )
        assertEquals(trip, TrainTrip.fromJson(trip.toJson()))
        assertEquals("a finished trip is credited nothing", log, TrainTripsEngine.creditingTrip(log, 1, Money(500), 3))
        assertNull(TrainTripsEngine.problem(log, next = 2))
        assertEquals(TrainTripsEngine.TRIP_PROBLEM, TrainTripsEngine.problem(log, next = 1))
        for (number in listOf(0L, -3L)) { // Decision 2194: trains are numbered from 1
            assertEquals(TrainTripsEngine.TRIP_PROBLEM, TrainTripsEngine.problem(log.copy(trips = listOf(trip.copy(train = number))), next = 2))
        }
        assertEquals(TrainTripsEngine.ORDER_PROBLEM, TrainTripsEngine.problem(log.copy(trips = listOf(trip.copy(arrival = null), trip)), next = 2))
    }

    @Test
    fun theLogKeepsTodayAndYesterday() {
        val day = GameTime.SECONDS_PER_DAY
        var log = TrainTripsLog()
        for (start in listOf(0L, day, 2 * day)) {
            log = TrainTripsEngine.loggingArrival(log, waiting(0), null, GameTime(start))
            log = TrainTripsEngine.interruptingTrip(log, 1, GameTime(start + 9))
        }
        assertEquals(listOf(day, 2 * day), log.trips.map { it.sentOut.seconds })
        assertNull(log.trips[0].delay)
        assertEquals(log, TrainTripsEngine.droppingTrips(log, before = Long.MIN_VALUE))
        assertEquals("a day too far off drops them all", 0, TrainTripsEngine.droppingTrips(log, before = Long.MAX_VALUE).trips.size)
        val off = TrainTripsLog(log.trips, isKept = false)
        assertEquals("a log not kept is not written", off, TrainTripsEngine.loggingArrival(off, waiting(0), null, GameTime(3 * day)))
        overflows { TrainTripsEngine.loggingArrival(TrainTripsLog(), waiting(0, cycle = 2).copy(timetablePeriod = Long.MAX_VALUE), null, GameTime(0)) }
    }

    // endregion

    // region 2. Driven runs

    private fun run(offset: Long = 0, lateness: Long = 0, overspeed: Long = 0, emergency: Boolean = false, assisted: Boolean = false) =
        DrivenRun(1, DrivenRun.Outcome.STOPPED, offset, lateness, overspeed, emergency, assisted)

    @Test
    fun aRunIsMarkedForWhereWhenAndHow() {
        assertEquals(DrivenRun.Marks(50, 30, 20), run(offset = -32, lateness = 5_000).marks)
        assertEquals("half way from 0.5 m to 25 m short", 25L, run(offset = -816).marks.position)
        assertEquals("half way from 0.5 m to 12.5 m past", 25L, run(offset = 416).marks.position)
        assertEquals(0L, run(offset = 800).marks.position)
        assertEquals(15L, run(lateness = -32_500).marks.time)
        assertEquals("4.8 marks lost round to 5", 15L, run(overspeed = 2_400).marks.handling)
        assertEquals(0L, run(overspeed = 30_000, emergency = true).marks.handling)
        assertEquals(DrivenRun.Marks(0, 0, 0), run().copy(outcome = DrivenRun.Outcome.PASSED).marks)
        val grades = listOf(95L, 94L, 85L, 84L, 70L, 69L, 50L, 49L).map { DrivenRun.Marks(it, 0, 0).grade.rawValue }
        assertEquals(listOf("S", "A", "A", "B", "B", "C", "C", "D"), grades)
        overflows { run(offset = Long.MIN_VALUE).marks }
        overflows { run(lateness = Long.MIN_VALUE).marks }
        overflows { run(overspeed = Long.MAX_VALUE / 2 + 1).marks }
        overflows { run(overspeed = Long.MAX_VALUE / 2).marks }
    }

    @Test
    fun aGoodRunIsPaid() {
        assertEquals(Money.ZERO, DrivenRunEngine.bonus(50, 100))
        assertEquals(Money(100_000), DrivenRunEngine.bonus(100, 100))
        assertEquals("in whole dollars, rounded down", Money(1_000), DrivenRunEngine.bonus(51, 1))
        assertEquals("the assist's cap", Money(50_000), DrivenRunEngine.bonus(100, 100, assisted = true))
        overflows { DrivenRunEngine.bonus(100, Long.MAX_VALUE / 500) }
        overflows { DrivenRunEngine.bonus(100, Long.MAX_VALUE / 10_000) }
    }

    private val driver = DrivenRunTrain(isPlaced = true, runsService = true, hasLine = false, riders = 100)

    @Test
    fun aRunIsSettledIntoTheRecord() {
        fun settle(run: DrivenRun, driving: DrivingRecord?, now: Long, train: DrivenRunTrain? = driver, keeps: Boolean = true) =
            DrivenRunEngine.settle(run, train, driving, GameTime(now), keeps)
        val first = settle(run(assisted = true), null, 86_400) as DrivenRunOutcome.Settled
        assertEquals(DrivenRunLedgerRow(GameTime(86_400), Money(50_000), day = 1), first.row)
        assertEquals(DrivingRecord(1, 1, 0, Money(50_000), 86_400, assisted = 1), first.settlement.record)
        assertTrue(first.settlement.isCapped)
        assertFalse("never one the assist helped with", first.settlement.isBest)
        val second = settle(run(lateness = 60_000), first.settlement.record, 86_420, keeps = false) as DrivenRunOutcome.Settled
        assertTrue("the first unaided is the best so far", second.settlement.isBest)
        assertNull("a company with no accounts is paid nothing", second.row)
        assertEquals(DrivingRecord(2, 2, 70, Money(50_000), 86_420, assisted = 1), second.settlement.record)
        assertNull(DrivenRunEngine.problem(second.settlement.record, GameTime(86_420)))
        assertEquals(DrivenRunOutcome.InvalidDrivenRun, settle(run(), second.settlement.record, 86_439))
        assertEquals(DrivenRunOutcome.InvalidDrivenRun, settle(run(offset = 3_201), null, 0))
        assertEquals(DrivenRunOutcome.InvalidDrivenRun, settle(run(), null, 0, train = driver.copy(isPlaced = false)))
        assertEquals(DrivenRunOutcome.UnknownTrain(1), settle(run(), null, 0, train = null))
        assertEquals(DrivenRunEngine.RECORD_PROBLEM, DrivenRunEngine.problem(second.settlement.record, GameTime(86_419)))
    }

    /** Records [DrivenRunEngine.problem] passes, on which a settlement stops: so it does in Swift. */
    @Test
    fun aSoundRecordMayStillOverflowASettlement() {
        for (record in listOf(
            DrivingRecord(1, 0, 0, Money.ZERO, last = Long.MIN_VALUE), DrivingRecord(Long.MAX_VALUE, 0, 0, Money.ZERO, last = 0),
            DrivingRecord(1, 0, 0, Money(Long.MAX_VALUE), last = 0),
        )) {
            assertNull(DrivenRunEngine.problem(record, GameTime(1_000)))
            overflows { DrivenRunEngine.settle(run(), driver, record, GameTime(1_000), keepsAccounts = true) }
        }
    }

    // endregion

    // region 2. Track systems

    @Test
    fun aGuidewayCostsMoreAndIsItsTrainsAlone() {
        assertEquals(TrackSystemPrice(1_201, false), TrackSystemEngine.price(1_001, TrackSystem.STRADDLE))
        assertEquals("2.6 rounds up", TrackSystemPrice(3, false), TrackSystemEngine.price(2, TrackSystem.SUSPENDED))
        assertTrue(TrackSystemEngine.price(Long.MAX_VALUE, TrackSystem.MAGLEV).overflow)
        assertFalse("ordinary track is its own price", TrackSystemEngine.price(Long.MAX_VALUE, TrackSystem.CONVENTIONAL).overflow)
        // Where the half no longer fits, Swift stops rather than answering an overflow.
        overflows { TrackSystemEngine.price(Long.MAX_VALUE / 200, TrackSystem.STRADDLE) }
        overflows { TrackSystemEngine.price(Long.MAX_VALUE / 600, TrackSystem.MAGLEV) }
        // The table is the one the app's train choices show.
        for (type in listOf(null) + RollingStockType.entries) for (kind in TrackKind.entries) {
            assertEquals("$type on $kind", RollingStockLineTrack.runs(type, RollingStockTrackKind.valueOf(kind.name)), TrackCompatibility.runs(type, kind))
        }
    }

    private fun journeys(vararg edges: Long) = mapOf(MountainTrkJourneyKey(0) to MountainTrkJourney(edges.first(), edges.toList()))

    @Test
    fun aLineLetsGoTheTrainsItsGuidewayDoesNotCarry() {
        val world = TrackSystemWorld(
            nodes = listOf(1, 2, 3), edges = listOf(TrackSystemEdge(1, 1, 2, system = TrackSystem.MAGLEV), TrackSystemEdge(2, 2, 3, system = TrackSystem.MAGLEV)),
            trains = listOf(TrackSystemTrain(1, RollingStockType.MAGLEV), TrackSystemTrain(2), TrackSystemTrain(3, RollingStockType.MONORAIL)),
            lines = listOf(TrackSystemLine(1, trains = listOf(1, 2), patternTrains = listOf(listOf(3)), journeys = journeys(1, 2))),
        )
        assertEquals(setOf(TrackKind.MAGLEV), TrackSystemEngine.trackKinds(world, 1))
        val line = TrackSystemEngine.releasingTrainsOffTheirSystem(world).single()
        assertEquals(listOf(1L) to listOf(emptyList<Long>()), line.trains to line.patternTrains)
        assertTrue(TrackSystemEngine.runs(world, RollingStockType.MAGLEV, line))
        assertFalse(TrackSystemEngine.runs(world, null, line))
        assertTrue(TrackSystemEngine.runsOver(world, world.trains[0], listOf(1, 99)))
        assertFalse(TrackSystemEngine.runsOver(world, world.trains[1], listOf(1)))
    }

    @Test
    fun aPieceOfTrackOnlyOneGuidewayTrainRunsOnBecomesItsGuideway() {
        val edges = listOf(TrackSystemEdge(1, 1, 2), TrackSystemEdge(2, 2, 3), TrackSystemEdge(3, 4, 5))
        val trains = listOf(TrackSystemTrain(1, RollingStockType.SKY_RAIL), TrackSystemTrain(2))
        val line = TrackSystemLine(1, trains = listOf(1), journeys = journeys(1))
        fun laid(world: TrackSystemWorld) = TrackSystemEngine.layingGuideways(world)
        val world = TrackSystemWorld(listOf(1, 2, 3, 4, 5), edges, trains, listOf(line))
        assertEquals("the whole piece, not only the line's way", mapOf(1L to TrackSystem.SUSPENDED, 2L to TrackSystem.SUSPENDED), laid(world))
        assertEquals("not with another system's train on it", emptyMap<Long, TrackSystem>(), laid(world.copy(trains = listOf(trains[0], trains[1].copy(edges = listOf(2))))))
        assertEquals("nor mountain track in it", emptyMap<Long, TrackSystem>(), laid(world.copy(edges = edges.map { it.copy(mountain = it.id == 2L) })))
        assertEquals("a line with no train decides nothing", emptyMap<Long, TrackSystem>(), laid(world.copy(lines = listOf(line.copy(trains = emptyList())))))
    }

    // endregion

    // region 3. Swift 6.4.4 golden sweeps

    /** SplitMix64, with the same draws as the Swift program that wrote the answers. */
    private class Generator(seed: Long) {
        private var state = seed.toULong()

        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun below(bound: Long): Long = (next() % bound.toULong()).toLong()

        fun int(bound: Int): Int = below(bound.toLong()).toInt()

        fun one(inEvery: Long): Boolean = below(inEvery) == 0L

        /** A signed number of any size. */
        fun signed(least: Long): Long {
            val value = next().toLong()
            return value shr (least + below(62 - least)).toInt()
        }

        fun <T> pick(list: List<T>): T = list[int(list.size)]
    }

    /** Counts and hashes the lines Swift printed. */
    private class Lines {
        private val digest = MessageDigest.getInstance("SHA-256")
        private var count = 0

        fun add(vararg parts: Any?) {
            digest.update(parts.joinToString(" ") { it?.toString() ?: "nil" }.encodeToByteArray())
            digest.update('\n'.code.toByte())
            count++
        }

        fun assertSwifts(lines: Int, sha256: String) {
            assertEquals(lines to sha256, count to digest.digest().joinToString("") { "%02x".format(it) })
        }
    }

    private fun t(v: InterlockingTraversal) = "${v.edge}" + if (v.direction == InterlockingDirection.FORWARD) "+" else "-"
    private fun t(v: List<InterlockingTraversal>?) = v?.joinToString(",") { t(it) }
    private fun ids(v: List<Long>?) = v?.joinToString(",")
    private fun t(v: EmptyRunPlatPosition) = "${t(v.traversal)}@${v.offset}"
    private fun t(v: WorldCoordinate) = "${v.x},${v.y},${v.z}"
    private fun t(v: TrackLocation) = "${t(v.position)}>${v.direction.dx},${v.direction.dy}>${v.grade.rise}/${v.grade.run}"
    private fun held(v: List<LoopCrossingResource>) = v.joinToString(",") {
        when (it) {
            is LoopCrossingResource.Node -> "n${it.node}"
            is LoopCrossingResource.Span -> "s${it.edge}:${it.start}-${it.end}"
        }
    }

    private fun read(decode: () -> MultiRegionEncodable): String = try {
        MultiRegionJson.encode(decode())
    } catch (_: MultiRegionDecodingException) {
        "refused"
    }

    /** An object of [fields], each left out one time in its last figure and otherwise one of its values, the first half the time. */
    private fun drawn(r: Generator, vararg fields: Triple<String, List<String>, Long>): String {
        val parts = mutableListOf<String>()
        for ((key, values, missing) in fields) {
            if (r.one(missing)) continue
            parts += "\"$key\":" + if (r.one(2)) values[0] else r.pick(values)
        }
        return parts.joinToString(",", "{", "}")
    }

    @Test
    fun movementsAreSwifts() {
        val r = Generator(2181)
        val out = Lines()
        repeat(40_000) {
            val rate = r.signed(1) and Long.MAX_VALUE
            val a = r.below(61)
            val b = a + r.below(61 - a)
            out.add(TrainMovementEngine.distance(rate, a, b), TrainMovementEngine.distance(rate, 0, 60) == rate)
        }
        out.add(TrainMovementEngine.distance(Long.MAX_VALUE, 0, 60), TrainMovementEngine.distance(Long.MAX_VALUE, 59, 60))
        repeat(40_000) {
            val edges = List(r.int(5)) { r.below(5) }
            val movement = TrainMovement(rate = r.below(5) - 1, cursor = r.int(6) - 1, edges = edges, end = if (r.one(2)) r.below(5) - 1 else null)
            val edge = r.below(4) + 1
            val position = at(if (r.one(2)) forward(edge) else backward(edge), r.below(4))
            if (!movement.isWellFormed) {
                out.add("bad")
            } else {
                out.add(movement.fits(position), movement.fits(null), ids(movement.remainingEdges), movement.hasRemainingPath, MultiRegionJson.encode(movement))
            }
        }
        out.add(TrainMovement.IDLE.fits(null), MultiRegionJson.encode(TrainMovement.IDLE))
        repeat(40_000) {
            val parts = mutableListOf<String>()
            if (!r.one(12)) parts += "\"rate\":" + r.pick(listOf("0", "1024", "9223372036854775807", "-1", "null", "\"5\"", "7"))
            if (!r.one(12)) parts += "\"cursor\":" + r.pick(listOf("0", "1", "0", "2", "-1", "4294967296", "null"))
            if (!r.one(3)) {
                parts += "\"edges\":" + r.pick(listOf("[]", "[1]", "[3,4]", "[3,4,3]", "[3,3]", "[0]", "null", "[1,null]", "{}", "[9223372036854775807,2]"))
            }
            if (r.one(2)) parts += "\"end\":" + r.pick(listOf("0", "1", "-1", "null", "4096", "true"))
            if (r.one(4)) parts += "\"continuation\":" + r.pick(listOf("[]", "null", "[{\"x\":1,\"y\":2}]", "[1]", "{}", "[]"))
            if (r.one(6)) parts += "\"other\":1"
            out.add(read { TrainMovement.fromJson(parts.joinToString(",", "{", "}")) })
        }
        repeat(60_000) {
            val huge = r.one(8)
            fun size(): Long = if (huge) (r.signed(1) and Long.MAX_VALUE) or 1 else 1 + r.below(2_000)
            val edges = List(r.int(6)) { it + 2L }
            val cursor = r.int(edges.size + 1)
            val length = size()
            val offset = if (r.one(5)) length else if (r.below(length) == 0L) 0 else r.below(length)
            val lengths = edges.map { size() }
            val blocked = r.below(12)
            var end = if (r.one(2)) size() else null
            if (cursor == edges.size && end != null && end < offset) end = offset
            val distance = if (r.one(10)) Long.MAX_VALUE else r.below(8_000)
            val (position, reached) = TrainMovementEngine.travel(backward(1), offset, length, distance, edges, cursor, end) { from, next ->
                if (next == blocked) {
                    null
                } else {
                    TrainMovementEntry(EmptyRunPlatNetwork.reverseTraversal(from).copy(edge = next), lengths[(next - 2).toInt()])
                }
            }
            out.add(t(position), reached)
        }
        out.assertSwifts(180_002, "9d12f540353a29f51b789dbaa01e63f0b20b4d5db39f79533c53538b6e00b3ca")
    }

    /** An edge as it is laid between two nodes, numbered from 1. */
    private class Laid(val id: Long, val from: Long, val to: Long, val shape: RailwayTrainsShape = RailwayTrainsShape())

    /** The network of [edges], each node's ends joined as GameCore joins them: where the track goes straight on. */
    private fun network(nodes: List<WorldCoordinate>, edges: List<Laid>, platforms: List<EmptyRunPlatPlatform> = emptyList()): RailwayTrainsNetwork {
        fun place(node: Long) = nodes[(node - 1).toInt()]
        val lines = edges.associate { it.id to TrackGeometry.of(place(it.from), place(it.to), it.shape.curve, it.shape.profile)!! }
        val joined = nodes.indices.map { index ->
            val node = index + 1L
            val ends = edges.filter { it.from == node || it.to == node }
                .map { it.id to lines.getValue(it.id).run { if (it.from == node) startDirection else endDirection } }
            InterlockingNode(node, ends.map { (edge, way) -> InterlockingNodeEnd(edge, ends.filter { it.first != edge && way.isOpposite(it.second) }.map { it.first }) })
        }
        val track = InterlockingNetwork(joined, edges.map { InterlockingEdge(it.id, it.from, it.to, lines.getValue(it.id).length) })
        return RailwayTrainsNetwork(
            EmptyRunPlatNetwork(track, platforms), nodes.withIndex().associate { it.index + 1L to it.value }, edges.associate { it.id to it.shape },
        )
    }

    private fun randomNetwork(r: Generator): RailwayTrainsNetwork {
        val columns = 3 + r.int(4)
        val rows = 1 + r.int(3)
        val pitch = r.pick(listOf(1_500L, 4_096L, 9_999L))
        val nodes = List(rows * columns) {
            WorldCoordinate(10_000 + it % columns * pitch, 10_000 + it / columns * 3_000L, if (r.one(3)) r.below(200) - 100 else 0)
        }
        val edges = mutableListOf<Laid>()
        fun lay(a: Int, b: Int, curve: TrackClearanceCurve = TrackClearanceCurve.Straight) {
            val profile = if (nodes[a].z != nodes[b].z && r.one(2)) TrackProfile(r.below(900), r.below(900)) else TrackProfile.UNIFORM
            if (TrackGeometry.of(nodes[a], nodes[b], curve, profile) != null) {
                edges += Laid(edges.size + 1L, a + 1L, b + 1L, RailwayTrainsShape(curve, profile))
            }
        }
        for (y in 0 until rows) for (x in 0 until columns - 1) {
            val a = y * columns + x
            if (!r.one(6)) if (r.one(2)) lay(a, a + 1) else lay(a + 1, a)
            if (rows > 1 && r.one(2)) {
                val c = r.int(rows) * columns + x + 1
                val third = pitch / 3
                lay(a, c, TrackClearanceCurve.Cubic(CatalogPlanPoint(nodes[a].x + third, nodes[a].y), CatalogPlanPoint(nodes[c].x - third, nodes[c].y)))
            }
        }
        repeat(r.int(3)) {
            val a = r.int(nodes.size)
            lay(a, r.int(nodes.size))
        }
        if (edges.size > 3 && r.one(2)) edges.removeAt(r.int(edges.size))
        val lengths = edges.associate { it.id to TrackGeometry.of(nodes[(it.from - 1).toInt()], nodes[(it.to - 1).toInt()], it.shape.curve, it.shape.profile)!!.length }
        val platforms = mutableListOf<EmptyRunPlatPlatform>()
        for (k in 0 until r.int(4)) {
            if (edges.isEmpty()) continue
            val edge = r.pick(edges).id
            val length = lengths.getValue(edge)
            val start = r.below(length)
            val end = start + 1 + r.below(length - start)
            val platform = EmptyRunPlatPlatform(1L + r.int(3), edge, start, end)
            // RailwayNetwork.addPlatform requires non-overlapping platforms on each edge.
            if (platforms.none { it.edge == edge && it.start < end && start < it.end }) platforms += platform
        }
        return network(nodes, edges, platforms)
    }

    @Test
    fun trainsOnTheNetworkAreSwifts() {
        val r = Generator(951)
        val out = Lines()
        repeat(500) {
            val network = randomNetwork(r)
            val edges = network.ways.track.edges
            out.add("net", network.ways.track.nodes.size, edges.size)
            for (edge in edges) {
                out.add(
                    edge.id, edge.length, t(network.transitions(forward(edge.id))) + "|" + t(network.transitions(backward(edge.id))),
                    network.spans(edge.id).joinToString(",") { "${it.start}-${it.end}" },
                )
            }
            if (edges.isNotEmpty()) repeat(40) { oneTrain(r, network, edges.map { it.id }, out) }
        }
        out.assertSwifts(88_329, "c884d08806eaff73de9c9e2aad16b2f9c53a4db15f2d49d7b375ac05c5a3d724")
    }

    private fun oneTrain(r: Generator, network: RailwayTrainsNetwork, edges: List<Long>, out: Lines) {
        val known = edges + 99L
        val on = if (r.one(30)) 99L else r.pick(edges)
        val head = if (r.one(2)) forward(on) else backward(on)
        val edgeLength = network.edge(on)?.length ?: 1_000
        val offset = when {
            r.one(10) -> edgeLength
            r.one(20) -> r.below(3) - 1 + if (r.one(2)) edgeLength else 0
            else -> r.below(edgeLength + 1)
        }
        val length = if (r.one(4)) 0L else 1 + r.below(r.pick(listOf(600L, 5_000L, 20_000L)))
        val position = at(head, offset)
        val isOn = network.isOnNetwork(head, offset)
        val trail = network.trailBehind(head, offset, length)
        out.add(t(position), length, isOn, ids(trail), network.location(position)?.let(::t))
        val other = trail.orEmpty().toMutableList()
        if (r.one(2)) other += r.pick(known) else if (other.isNotEmpty()) other[r.int(other.size)] = r.pick(known)
        out.add(network.isTrail(trail.orEmpty(), head, offset, length), network.isTrail(other, head, offset, length), t(network.trailTraversals(head, other)))
        if (!isOn || trail == null || (length > 0 && offset <= 0)) return
        val train = EmptyRunPlatPlacement(position, trail, length)
        val ahead = mutableListOf<Long>()
        var end = head
        for (k in 0 until r.int(5)) {
            val ways = network.transitions(end)
            if (ways.isEmpty()) break
            end = r.pick(ways)
            ahead += end.edge
        }
        if (r.one(6)) ahead += r.pick(known)
        val back = network.reversed(train)
        assertEquals("turning round twice gives back the original", train, network.reversed(back))
        out.add(t(back.position), ids(back.trailEdges), held(network.resources(train)))
        out.add(network.bodyPath(train).joinToString(" ") { t(it) })
        val (moved, cursor) = TrainMovementEngine.travel(head, offset, edgeLength, r.below(30_000), ahead, 0, enter = network::entry)
        val now = network.trailAfter(head.edge, trail, ahead.take(cursor), moved.offset, length)
        assertTrue("a train that moved still has its body", network.isTrail(now, moved.traversal, moved.offset, length))
        out.add(t(network.pathAhead(position, TrainMovement(0, 0, ahead))), t(moved), cursor, ids(now))
    }

    @Test
    fun tripLogsAreSwifts() {
        val r = Generator(223)
        val out = Lines()
        val day = GameTime.SECONDS_PER_DAY
        for (k in 0 until 160) {
            var now = if (k % 5 == 0) 0 else r.below(400) * day + r.below(day)
            var log = TrainTripsLog(isKept = !r.one(12))
            val count = 1 + r.int(4)
            val trains = MutableList(count) { n ->
                val stops = 1 + r.int(5)
                var time = r.below(3 * day)
                val timetable = List(stops) { s ->
                    val leaves = time + r.below(200)
                    EmptyRunPlatScheduledStop(s % 3 + 1L, GameTime(time), GameTime(leaves)).also { time = leaves + 60 + r.below(2_000) }
                }
                EmptyRunPlatTrain(
                    id = n + 1L, timetable = timetable, timetablePeriod = if (r.one(2)) 7_200 + r.below(20_000) else null, isDeadheading = r.one(4),
                )
            }
            repeat(70) {
                now += if (r.one(12)) r.below(2 * day) else r.below(900)
                val i = r.int(count)
                val id = trains[i].id
                when (r.int(12)) {
                    in 0..4 -> {
                        val stop = if (r.one(3)) 0 else r.int(trains[i].timetable.size)
                        val cycle = if (trains[i].timetablePeriod == null) 0 else r.below(5)
                        val execution = if (r.one(10)) EmptyRunPlatExecution.TravellingToStop(stop, cycle) else EmptyRunPlatExecution.WaitingAtStop(stop, cycle)
                        trains[i] = trains[i].copy(execution = execution)
                        val line = 7L.takeIf { id == 1L || (id == 3L && count > 2) }
                        log = TrainTripsEngine.loggingArrival(log, trains[i], line, GameTime(now))
                    }
                    in 5..7 -> log = TrainTripsEngine.loggingDeparture(log, id, 1L + r.int(3), GameTime(now))
                    8 -> log = TrainTripsEngine.interruptingTrip(log, id, GameTime(now))
                    9 -> {
                        val fare = if (r.one(6)) 1L shl 40 else r.below(100_000) * 100
                        log = TrainTripsEngine.creditingTrip(log, id, Money(fare), if (r.one(6)) 1L shl 40 else r.below(500))
                    }
                    10 -> log = TrainTripsEngine.retimingRunningTrip(log, trains[i])
                    else -> {
                        val before = if (r.one(3)) r.signed(0) else now / day - r.below(3)
                        if (r.one(6)) log = TrainTripsEngine.droppingTrips(log, before)
                    }
                }
                out.add(MultiRegionJson.encode(TrainTripsEngine.trips(log, id).takeLast(1)), log.trips.size)
            }
            out.add(MultiRegionJson.encode(log.trips))
            out.add(log.trips.joinToString(" ") { "${it.sentOut.seconds}/${it.departure?.seconds ?: "nil"}/${it.isRunning}/${it.delay ?: "nil"}/${it.isLate ?: "nil"}" })
            out.add(TrainTripsEngine.problem(log, count + 1L), TrainTripsEngine.problem(log, count.toLong()))
            for (n in 0 until 12) {
                if (log.trips.size <= 1) continue
                val trips = log.trips.toMutableList()
                val a = r.int(trips.size)
                val b = r.int(trips.size)
                val trip = trips[a]
                when (r.int(7)) {
                    0 -> {
                        trips[a] = trips[b]
                        trips[b] = trip
                    }
                    1 -> trips[a] = trip.copy(arrival = null)
                    2 -> trips[a] = trip.copy(isInterrupted = !trip.isInterrupted)
                    3 -> trips[a] = trip.copy(fare = Money(r.pick(listOf(-1L, 1L shl 40, (1L shl 40) / 100 * 100, 0L))))
                    4 -> trips[a] = trip.copy(boarded = r.pick(listOf(-1L, 1L shl 40, (1L shl 40) + 1)))
                    5 -> trips[a] = trip.copy(calls = trip.calls.drop(1 + r.int(2)))
                    else -> {
                        val call = r.int(trip.calls.size)
                        val departure = GameTime(r.pick(listOf(0L, now, Long.MAX_VALUE)))
                        trips[a] = trip.copy(calls = trip.calls.toMutableList().also { it[call] = it[call].copy(departure = departure) })
                    }
                }
                out.add(trips[a].isValid, TrainTripsEngine.problem(TrainTripsLog(trips), count + 1L), read { TrainTrip.fromJson(MultiRegionJson.encode(trips[a])) })
            }
        }
        repeat(20_000) {
            val text = drawn(
                r, Triple("train", listOf("1", "null", "-3"), 40), Triple("line", listOf("2", "null", "\"a\""), 3), Triple("from", listOf("1", "2"), 40),
                Triple("to", listOf("2", "1"), 40), Triple("plannedDeparture", listOf("60", "0"), 40), Triple("plannedArrival", listOf("500", "-5"), 40),
                Triple("deadhead", listOf("true", "false", "null", "1"), 2),
                Triple("calls", listOf("[[1,10,70],[2,500]]", "[[1,10,70],[2,500,600]]", "[[1,10]]", "[]", "[[1,10,5]]", "[[1,10,null]]", "[[1,10,20,30]]", "[[1]]", "[[1,10,70],[2,60]]", "null"), 40),
                Triple("arrival", listOf("500", "400", "null", "900"), 3), Triple("interrupted", listOf("true", "false", "null"), 2),
                Triple("fare", listOf("100", "0", "null", "-1", "1099511627700", "1099511627701"), 2),
                Triple("boarded", listOf("3", "0", "null", "-1", "1099511627776", "1099511627777"), 2),
            )
            out.add(read { TrainTrip.fromJson(text) })
        }
        out.add(EmptyRunPlatformsEngine.gap(GameTime(Long.MIN_VALUE), GameTime(Long.MAX_VALUE)))
        out.assertSwifts(33_337, "a85ab259b2f80e6b979a0ed022d097b2ac3e558df6e63d5bd89f0b9c45ecfded")
    }

    @Test
    fun drivenRunsAreSwifts() {
        val r = Generator(693)
        val out = Lines()
        fun size(near: Long): Long = when {
            r.one(6) -> r.signed(4)
            r.one(5) -> r.pick(listOf(near, -near, near + 1, -near - 1, 0))
            else -> r.below(2 * near + 1) - near
        }
        fun made() = DrivenRun(
            train = if (r.one(25)) 2 else 1,
            outcome = if (r.one(5)) DrivenRun.Outcome.PASSED else if (r.one(8)) DrivenRun.Outcome.TIMED_OUT else DrivenRun.Outcome.STOPPED,
            offset = if (r.one(3)) size(100) else size(3_200),
            lateness = if (r.one(20)) size(3_600_000) else size(70_000),
            overspeed = if (r.one(15)) size(3_600_000) else if (r.one(2)) 0 else r.below(12_000),
            usedEmergency = r.one(6), assisted = r.one(4),
        )
        fun t(m: DrivenRun.Marks) = "${m.position},${m.time},${m.handling},${m.total},${m.grade.rawValue}"
        repeat(80_000) {
            val run = made()
            out.add(t(run.marks), run.isWellFormed)
            val marks = r.below(130) - 10
            val riders = if (r.one(5)) r.signed(15) else r.below(3_000)
            out.add(DrivenRunEngine.bonus(marks, riders).amount, DrivenRunEngine.bonus(marks, riders, assisted = true).amount)
            val full = r.below(500)
            val none = full + 1 + r.below(5_000)
            out.add(DrivenRunEngine.marks(r.below(100), r.below(6_000), full, none), DrivenRun.Marks(marks, 0, 0).grade.rawValue)
        }
        for (k in 0 until 600) {
            var now = if (k % 4 == 0) 0 else r.below(1L shl 40)
            var driving: DrivingRecord? = null
            repeat(40) {
                now += if (r.one(5)) 86_400 + r.below(9) else r.below(60)
                val keepsAccounts = !r.one(4)
                val isPlaced = !r.one(20)
                val runsService = !r.one(3)
                val hasLine = r.one(2)
                val train = DrivenRunTrain(isPlaced, runsService, hasLine, riders = r.below(2_000))
                val run = made()
                val its = train.takeIf { run.train == 1L }
                when (val outcome = DrivenRunEngine.settle(run, its, driving, GameTime(now), keepsAccounts)) {
                    is DrivenRunOutcome.Settled -> {
                        val s = outcome.settlement
                        driving = s.record
                        val row = outcome.row?.let { "${DrivenRunEngine.LEDGER_KIND}:${DrivenRunEngine.LEDGER_ITEM}=${it.amount.amount}:${it.time.seconds}:${it.amount.amount}" }
                        out.add(t(s.marks), s.riders, s.bonus.amount, s.keepsAccounts, s.isBest, s.isCapped, MultiRegionJson.encode(s.record), row, outcome.row?.amount?.amount ?: 0)
                    }
                    is DrivenRunOutcome.UnknownTrain -> out.add("unknown ${outcome.train}")
                    DrivenRunOutcome.InvalidDrivenRun -> out.add("invalid")
                }
                out.add(its?.settlesDrivenRuns ?: false, DrivenRunEngine.problem(driving, GameTime(now)))
            }
            repeat(20) {
                val record = DrivingRecord(
                    runs = r.below(5), arrivals = r.below(5) - 1, best = r.pick(listOf(0L, 50L, 100L, 101L, -1L)), earned = Money(r.below(3) - 1),
                    last = now - r.below(3) + 1, assisted = r.below(4) - 1,
                )
                out.add(DrivenRunEngine.problem(record, GameTime(now)) == null, MultiRegionJson.encode(record))
            }
        }
        repeat(20_000) {
            val run = drawn(
                r, Triple("train", listOf("1", "null"), 40), Triple("outcome", listOf("\"stopped\"", "\"passed\"", "\"timedOut\"", "\"other\"", "1"), 40),
                Triple("offset", listOf("-5", "9223372036854775807", "null"), 40), Triple("lateness", listOf("0", "7"), 40),
                Triple("overspeed", listOf("0", "-1"), 40), Triple("usedEmergency", listOf("false", "true", "null", "0"), 40),
                Triple("assisted", listOf("true", "false", "null", "1"), 2),
            )
            out.add(read { DrivenRun.fromJson(run) })
            val record = drawn(
                r, Triple("runs", listOf("3", "null"), 40), Triple("arrivals", listOf("2", "-1"), 40), Triple("best", listOf("90", "4294967296"), 40),
                Triple("earned", listOf("100", "-100", "null"), 40), Triple("last", listOf("5", "\"5\""), 40),
                Triple("assisted", listOf("1", "0", "-1", "null", "true"), 2),
            )
            out.add(read { DrivingRecord.fromJson(record) }, read { DrivingRecord.fromJson(MultiRegionJson.parse(record), scale = 3) })
        }
        out.assertSwifts(340_000, "dea43449a09d3340daad1d5b0745801356aabcae606b6cfb4c32e14f9a3b0b28")
    }

    @Test
    fun trackSystemsAreSwifts() {
        val r = Generator(112)
        val out = Lines()
        for (s in TrackSystem.entries) {
            val text = MultiRegionJson.encode(listOf(s))
            out.add(s.rawValue, s.isGuideway, s.speedLimit, s.costPermille, text, MultiRegionJson.encode(MultiRegionJson.list(MultiRegionJson.parse(text)) { MultiRegionJson.asEnum<TrackSystem>(it) }))
        }
        for (k in TrackKind.entries) out.add(k.rawValue, k.system.rawValue)
        for (s in TrackSystem.entries) out.add(TrackKind.of(s, false).rawValue, TrackKind.of(s, true).rawValue)
        for (type in listOf(null) + RollingStockType.entries.sortedBy { it.code }) {
            out.add(type?.code, TrackSystem.of(type).rawValue, TrackKind.entries.joinToString(",") { "${TrackCompatibility.runs(type, it)}" })
        }
        repeat(60_000) {
            val price = TrackSystemEngine.price(r.signed(0), r.pick(TrackSystem.entries))
            out.add(price.value, price.overflow)
        }
        val most = Long.MAX_VALUE
        for (ordinary in listOf(0, 1, 2, 3, 1_001, most / 600 - 1, most / 600 + 1, most / 200 - 3, most / 200 + 1, Long.MIN_VALUE, Long.MIN_VALUE / 600, most)) {
            for (system in TrackSystem.entries) TrackSystemEngine.price(ordinary, system).let { out.add(it.value, it.overflow) }
        }
        repeat(6_000) { speedLimits(r, out) }
        for (k in 0 until 1_500) systemWorld(r, old = k % 2 == 0, out)
        out.assertSwifts(78_181, "0bbe3265e5ae99b955c035c08bda959a6710dea1d75fb95c11be08c89432bb38")
    }

    private fun speedLimits(r: Generator, out: Lines) {
        val from = TrackClearancePoint(r.below(20_000), r.below(20_000), r.below(300))
        val to = TrackClearancePoint(from.x + 500 + r.below(20_000), from.y + r.below(12_000) - 6_000, if (r.one(3)) from.z else from.z + r.below(400) - 200)
        val third = (to.x - from.x) / 3
        val controls = if (r.one(5)) {
            null
        } else {
            CatalogPlanPoint(from.x + third, from.y + r.below(2_000) - 1_000) to CatalogPlanPoint(to.x - third, to.y + r.below(2_000) - 1_000)
        }
        val shape = controls?.let { TrackClearanceCurve.Cubic(it.first, it.second) } ?: TrackClearanceCurve.Straight
        val geometry = TrackClearanceGeometry.of(from, to, shape) ?: return out.add("none")
        val curve = controls?.let { (a, b) -> CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(a.x, a.y), CurveSpeedPlanPoint(b.x, b.y)) } ?: CurveSpeedCurve.Straight
        val limits = TrackSystemEngine.speedLimits(geometry, curve, mountain = r.one(3), system = r.pick(TrackSystem.entries))
        out.add(geometry.length, limits.joinToString(",") { "${it.start}-${it.end}@${it.speed}" })
    }

    /**
     * A world of a few pieces of track, chains and rings of edges with a station
     * on each, and what runs on them. A line within a piece whose calls go one
     * way along it runs over every edge between them, and round a ring over all
     * of it; any other has no way through. The Swift program checked that
     * GameCore drives them just so.
     */
    private fun systemWorld(r: Generator, old: Boolean, out: Lines) {
        val picked = listOf(null, RollingStockType.A, RollingStockType.ALISHAN, RollingStockType.MONORAIL, RollingStockType.MAGLEV, RollingStockType.SKY_RAIL)
        val edges = mutableListOf<TrackSystemEdge>()
        val chains = mutableListOf<List<Long>>()
        val rings = mutableSetOf<List<Long>>()
        val firsts = mutableListOf<Long>()
        var nodes = 0L
        fun add(from: Long, to: Long, mountain: Boolean, system: TrackSystem): Long {
            edges += TrackSystemEdge(edges.size + 1L, from, to, mountain, system)
            return edges.last().id
        }
        val pieces = 1 + r.int(4)
        repeat(pieces) {
            val mostly = if (old) TrackSystem.CONVENTIONAL else r.pick(TrackSystem.entries)
            val mixed = !old && r.one(4)
            val steep = r.one(4)
            val ring = r.one(4)
            val count = if (ring) 4 else 2 + r.int(4)
            val first = nodes + 1
            nodes += if (ring) count else count + 1
            firsts += first
            val chain = List(count) { i ->
                val mountain = steep && r.one(2)
                add(first + i, if (ring && i == 3) first else first + i + 1, mountain, if (mixed) r.pick(TrackSystem.entries) else mostly)
            }
            chains += chain
            if (ring) rings += chain
        }
        for (p in 1 until pieces) if (r.one(4)) add(firsts[p - 1], firsts[p], false, TrackSystem.CONVENTIONAL)
        val count = r.int(7)
        val favourite = r.pick(picked)
        val trains = List(count) { n ->
            val type = if (r.one(2)) favourite else r.pick(picked)
            val stands = if (r.one(3)) {
                val chain = r.pick(chains)
                val i = r.int(chain.size)
                listOf(chain[i]) + if (i > 0 && r.one(2)) listOf(chain[i - 1]) else emptyList()
            } else {
                emptyList()
            }
            TrackSystemTrain(n + 1L, type, stands)
        }
        var free = trains.map { it.id }
        fun some(): List<Long> {
            val taken = free.take(r.int(3))
            free = free.drop(taken.size)
            return taken
        }
        val lines = mutableListOf<TrackSystemLine>()
        for (l in 0 until r.int(4)) {
            val chain = r.pick(chains)
            val ring = chain in rings
            var stops = chain
            if (!ring) {
                val from = r.int(stops.size - 1)
                stops = stops.subList(from, from + 2 + r.int(stops.size - from - 1))
                if (r.one(2)) stops = stops.reversed()
                if (r.one(6)) stops = stops + r.pick(chains)[0]
            }
            if (stops.toSet().size != stops.size) continue
            val own = some()
            val patterns = if (!ring && stops.size > 2 && r.one(2)) listOf(some()) else emptyList()
            val journeys = buildMap {
                for (service in 0..patterns.size) for (direction in EmptyRunPlatRingDirection.entries) {
                    if (!ring && direction != EmptyRunPlatRingDirection.INNER) continue
                    val calls = if (service == 0) stops else stops.take(2)
                    val isThrough = chains.any { it.containsAll(calls) } && (ring || calls == calls.sorted() || calls == calls.sortedDescending())
                    if (isThrough) put(MountainTrkJourneyKey(service, direction), MountainTrkJourney(calls.first(), (calls.min()..calls.max()).toList()))
                }
            }
            lines += TrackSystemLine(l + 1L, own, patterns, ring, journeys)
        }
        val world = TrackSystemWorld((1..nodes).toList(), edges, trains, lines)
        out.add("world", TrackSystemEngine.hasGuideways(world), lines.size)
        for (line in lines) {
            out.add(TrackSystemEngine.trackKinds(world, line.id).map { it.rawValue }.sorted().joinToString(","), picked.joinToString(",") { "${TrackSystemEngine.runs(world, it, line)}" })
        }
        out.add(TrackSystemEngine.trackKinds(world, 77).size)
        for (train in trains) {
            val over = List(1 + r.int(3)) { if (r.one(12)) 999L else r.pick(r.pick(chains)) }
            out.add(TrackSystem.of(train.type).rawValue, TrackSystemEngine.runsOver(world, train, over))
        }
        fun text(of: List<TrackSystemLine>) = of.joinToString(" ") { line -> (listOf(line.trains) + line.patternTrains).joinToString("/") { it.joinToString(",") } }
        out.add(text(lines), text(TrackSystemEngine.releasingTrainsOffTheirSystem(world)))
        if (old) {
            val laid = TrackSystemEngine.layingGuideways(world)
            out.add(edges.joinToString(",") { (laid[it.id] ?: it.system).rawValue })
        }
    }

    // endregion
}
