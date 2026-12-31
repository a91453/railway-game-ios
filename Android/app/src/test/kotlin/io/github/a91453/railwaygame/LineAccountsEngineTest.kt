package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2138: [LineAccounts] and [LineAccountsEngine] against GameCore's
 * `Economy/LineAccounts.swift`: the rules of
 * `Tests/GameCoreTests/LineAccountsTests.swift` on values, the constants and
 * rates read from the Swift sources, the accounts of the save fixtures, and
 * long runs of commands whose accounts the Swift file itself wrote (compiled
 * as it is, beside a stand-in for the parts of `GameWorld` it reads).
 */
class LineAccountsEngineTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private val source: String by lazy { swift("Economy/LineAccounts.swift") }

    private val engine = LineAccountsEngine
    private val on = LineAccounts()
    private val limit = LineAccountsEngine.MAXIMUM_HOURLY

    private fun at(day: Long, second: Long = 0L) = GameTime(day * GameTime.SECONDS_PER_DAY + second)

    private fun assets(line: Long, stations: Long = 2L, route: Long = 64_000L, weight: Long = 1_000L) =
        LineAccountsAssets(line, stations, route, weight)

    private fun LineAccounts?.pending(line: Long): LineTally = this!!.records(line)!!.pending

    // region The Swift source

    @Test
    fun boundsAreThoseOfTheSwiftSources() {
        assertTrue(source.contains("public static let keptDays = ${LineAccounts.KEPT_DAYS}\n"))
        val operations = swift("Economy/Operations.swift")
        assertTrue(operations.contains("static let maximumHourly: Int64 = 1 << 40\n"))
        assertTrue(operations.contains("static let maximumDepartures: Int64 = 1 << 30\n"))
        assertTrue(operations.contains("static let unitsPerKilometre: Int64 = 1_000 * WorldCoordinate.unitsPerMetre\n"))
        assertTrue(swift("Geometry/WorldCoordinate.swift").contains("static let unitsPerMetre: Int64 = 64\n"))
        assertTrue(swift("Railway/RealisticOperation.swift").contains("static let punctualSeconds: Int64 = 5 * GameTime.secondsPerMinute\n"))
        assertEquals(1L shl 40, LineAccountsEngine.MAXIMUM_HOURLY)
        assertEquals(1L shl 30, LineAccountsEngine.MAXIMUM_DEPARTURES)
        assertEquals(64_000L, LineAccountsEngine.UNITS_PER_KILOMETRE)
        assertEquals(300L, LineAccountsEngine.PUNCTUAL_SECONDS)
    }

    @Test
    fun ratesAreThoseOfTheSwiftSource() {
        for (rate in listOf(
            "(75 * tally.departures + 18 * entry.stations) * km + 42 * tally.trainDistance",
            "(12 * entry.routeLength + 9 * tally.trainDistance) * 1_000 + 8 * entry.trainWeight * km",
            "ruleModifiers.otherCost(Money(1_860 * entry.stations * 100)) + Money(staffShares[index] * 100)",
            "let scale: Int64 = 1_000_000\n",
            "Self.maximumHourly / 100 * 100",
        )) assertTrue(rate, source.contains(rate))
        assertEquals(1_860L, LineAccountsEngine.STATION_STAFF_DOLLARS)
        assertEquals(1_000_000L, LineAccountsEngine.FARE_WEIGHT_SCALE)
    }

    @Test
    fun jsonKeysAreThoseOfTheSwiftSource() {
        val tally = LineTally(trips = 1L).toJson() as JsonValue.Object
        val named = source.substringAfter("extension LineTally: Codable").substringBefore("public init(from")
        val keys = Regex("""case ([\w, ]+)""").findAll(named).flatMap { it.groupValues[1].split(", ") }.toSet()
        assertEquals(keys, tally.members.keys)
        val flow = StationFlowDay(1L, 1L, alighted = 1L, transferred = 1L).toJson() as JsonValue.Object
        assertTrue(source.contains("CodingKey { case ${flow.members.keys.joinToString(", ")} }"))
        assertTrue(source.contains("CodingKey { case ${(on.toJson() as JsonValue.Object).members.keys.joinToString(", ")} }"))
    }

    // endregion

    // region Sharing out

    @Test
    fun apportionmentAddsUpExactly() {
        val weightings = listOf(
            listOf(1L, 1L, 1L), listOf(5L, 0L, 3L), listOf(1_000_000_000_000L, 3L, 7L), listOf(0L, 0L), listOf(2L, 3L), emptyList(),
        )
        for (total in listOf(0L, 1L, 7L, 100L, 12_345L)) {
            for (weights in weightings) {
                val shares = LineAccounts.apportion(total, weights)
                assertEquals(weights.size, shares.size)
                assertEquals("$total by $weights", if (weights.sum() == 0L) 0L else total, shares.sum())
                assertTrue(shares.zip(weights).all { (share, weight) -> weight > 0L || share == 0L })
            }
        }
        assertEquals(listOf(4L, 3L, 3L), LineAccounts.apportion(10L, listOf(1L, 1L, 1L)))
        assertEquals(listOf(4L, 0L, 3L), LineAccounts.apportion(7L, listOf(5L, 0L, 3L)))
        assertEquals("below zero shares nothing", listOf(0L, 0L), LineAccounts.apportion(-5L, listOf(1L, 1L)))
    }

    @Test
    fun apportionmentGoesPastALongInBetween() {
        assertEquals(
            listOf(628_292_358_729L, 471_219_269_047L, 0L),
            LineAccounts.apportion(limit, listOf(4_000_000_000_000_000_000L, 3_000_000_000_000_000_000L, 1L)),
        )
        assertThrows(ArithmeticException::class.java) { LineAccounts.apportion(1L, listOf(Long.MAX_VALUE, 1L)) }
        assertThrows(IllegalArgumentException::class.java) { LineAccounts.apportion(1L, listOf(3L, -1L)) }
    }

    // endregion

    // region Tallies and days

    @Test
    fun aTallyAddsUpAndKeepsTheHigherPeak() {
        val one = LineTally(1L, 2L, 30L, 4L, 500L, Money(600L), Money(100L), Money(200L), Money(300L), Money(400L), 7L, 2L)
        val two = LineTally(10L, 20L, 300L, 40L, 400L, Money(6_000L), Money(1_000L), Money(2_000L), Money(3_000L), Money(4_000L), 3L, 1L)
        val both = one + two
        assertEquals(
            LineTally(11L, 22L, 330L, 44L, 500L, Money(6_600L), Money(1_100L), Money(2_200L), Money(3_300L), Money(4_400L), 10L, 3L),
            both,
        )
        assertEquals(Money(11_000L), both.totalCost)
        assertEquals(Money(-4_400L), both.profit)
        assertEquals(700L, both.punctualityPermille)
        assertEquals("rounded down", 666L, LineTally(trips = 3L, lateTrips = 1L).punctualityPermille)
        assertNull(LineTally().punctualityPermille)
        assertTrue(LineTally().isEmpty)
        assertFalse(one.isEmpty)
        assertThrows(ArithmeticException::class.java) { LineTally(boardings = Long.MAX_VALUE) + one }
    }

    @Test
    fun aTallyOutOfBoundsIsNotValid() {
        assertTrue(LineTally().isValid)
        assertTrue(LineTally(boardings = limit, fareRevenue = Money(limit * 100L)).isValid)
        val broken = listOf(
            LineTally(boardings = -1L),
            LineTally(departures = limit + 1L),
            LineTally(peakLoad = -1L),
            LineTally(trainDistance = 1L, deadheadDistance = 2L),
            LineTally(trips = 1L, lateTrips = 2L),
            LineTally(fareRevenue = Money(150L)),
            LineTally(staffCost = Money(-100L)),
            LineTally(energyCost = Money(limit * 100L + 100L)),
        )
        for (tally in broken) assertFalse("$tally", tally.isValid)
    }

    @Test
    fun onlyThirtyDaysAreKeptInOrder() {
        val tally = LineTally(boardings = 1L)
        var records = LineRecords(1L)
        for (day in (0L..34L).reversed()) records = records.record(tally, day)
        assertEquals("the oldest go, even one just added", (5L..34L).toList(), records.days.map { it.day })
        records = records.record(tally, 35L).record(tally, 35L)
        assertEquals((6L..35L).toList(), records.days.map { it.day })
        assertEquals(2L, records.days.last().tally.boardings)
        assertSame("nothing to record", records, records.record(LineTally(), 36L))
    }

    @Test
    fun turningOnBeginsEmptyAndOffDrops() {
        val some = engine.countAlighting(on, true, 5L, 1L, at(0L))
        assertEquals(on, engine.setEnabled(null, true))
        assertSame("already on", some, engine.setEnabled(some, true))
        assertNull(engine.setEnabled(some, false))
        assertNull(engine.setEnabled(null, false))
    }

    // endregion

    // region Counting

    @Test
    fun onlyAManagedCompanyWithTheSwitchRecords() {
        val weights = listOf(LineAccountsFareWeight(1L, 1L))
        for ((accounts, managed) in listOf<Pair<LineAccounts?, Boolean>>(null to true, on to false)) {
            assertSame(accounts, engine.countBoarding(accounts, managed, 5L, 1L, 1L, at(0L)))
            assertSame(accounts, engine.countAlighting(accounts, managed, 5L, 1L, at(0L)))
            assertSame(accounts, engine.countTransfer(accounts, managed, 5L, 1L, at(0L)))
            assertSame(accounts, engine.countDeparture(accounts, managed, 1L, 5L, 5L, 5L))
            assertSame(accounts, engine.countTrip(accounts, managed, 1L, 500L))
            assertSame(accounts, engine.countDeadhead(accounts, managed, 5L, 1L))
            assertEquals(
                LineAccountsFareShare(accounts, Money.ZERO),
                engine.shareFare(accounts, managed, Money(500L), weights, credited = 1L),
            )
        }
        assertNull(engine.settleHour(null, 0L, listOf(assets(1L)), Money(100L), Money(100L)))
        assertNull(engine.settleDay(null, 0L, listOf(assets(1L)), Money(100L), Money(100L), Money(100L)))
        assertNull(engine.recordFee(null, Money(100L), 1L, 0L))
        assertNull(engine.removeLine(null, 1L))
        assertNull(engine.removeStation(null, 1L))
        assertEquals(emptyList<LineDay>(), engine.lineDays(null, 1L))
        assertNull(engine.lineYesterday(null, 1L, at(1L)))
    }

    @Test
    fun boardingsCountOnTheLineAndAtTheStation() {
        val one = engine.countBoarding(on, true, 5L, 2L, 7L, at(3L))
        val two = engine.countBoarding(one, true, 6L, 1L, 7L, at(3L, 86_399L))
        assertEquals("ascending", listOf(1L, 2L), two!!.lines.map { it.line })
        assertEquals(5L, two.pending(2L).boardings)
        assertEquals(6L, two.pending(1L).boardings)
        assertEquals(listOf(StationFlowDay(7L, 3L, boarded = 11L)), two.flows)
        val lineless = engine.countBoarding(on, true, 5L, null, 7L, at(3L))!!
        assertEquals("a train of no line", emptyList<LineRecords>(), lineless.lines)
        assertEquals(1, lineless.flows.size)
        assertSame(on, engine.countBoarding(on, true, 0L, 1L, 7L, at(3L)))
        assertEquals(limit, engine.countBoarding(two, true, limit, 1L, 7L, at(3L)).pending(1L).boardings)
    }

    @Test
    fun changesAreCountedOnceAfterTheAlightingTheyFollow() {
        assertEquals("no one got off", on, engine.countTransfer(on, true, 5L, 2L, at(0L)))
        var book = engine.countAlighting(on, true, 10L, 2L, at(0L))
        book = engine.countTransfer(book, true, 4L, 2L, at(0L))
        book = engine.countBoarding(book, true, 4L, 1L, 2L, at(0L))
        val flow = engine.stationFlow(book, 2L, 0L)!!
        assertEquals(StationFlowDay(2L, 0L, boarded = 4L, alighted = 10L, transferred = 4L), flow)
        assertEquals(10L, flow.people)
        assertEquals("never more than got off", 10L, engine.stationFlow(engine.countTransfer(book, true, 99L, 2L, at(0L)), 2L, 0L)!!.transferred)
    }

    @Test
    fun flowsKeepTodayAndYesterday() {
        var book = engine.countAlighting(on, true, 1L, 2L, at(0L))
        book = engine.countAlighting(book, true, 2L, 2L, at(1L))
        book = engine.countAlighting(book, true, 3L, 1L, at(1L))
        assertEquals(listOf(1L to 1L, 2L to 0L, 2L to 1L), book!!.flows.map { it.station to it.day })
        assertEquals(LineAccountsStationCount(0L, 1L), engine.stationFlowYesterday(book, 2L, at(1L, 5L)))
        assertEquals(LineAccountsStationCount(0L, 0L), engine.stationFlowYesterday(book, 99L, at(1L)))
        val next = engine.countTransfer(book, true, 1L, 9L, at(2L))!!
        assertEquals("forgotten even when no one is counted", listOf(1L to 1L, 2L to 1L), next.flows.map { it.station to it.day })
    }

    @Test
    fun departuresKeepTheFullestTrain() {
        var book = engine.countDeparture(on, true, 1L, distance = 100L, passengers = 50L, seats = 300L)
        assertEquals(LineTally(departures = 1L, trainDistance = 100L, peakLoad = 166L), book.pending(1L))
        book = engine.countDeparture(book, true, 1L, distance = 100L, passengers = 10L, seats = 300L)
        book = engine.countDeparture(book, true, 1L, distance = 100L, passengers = 999L, seats = 0L)
        assertEquals(LineTally(departures = 3L, trainDistance = 300L, peakLoad = 166L), book.pending(1L))
        val full = on.count(1L) { it.copy(departures = LineAccountsEngine.MAXIMUM_DEPARTURES, trainDistance = limit) }
        assertEquals(
            LineTally(departures = LineAccountsEngine.MAXIMUM_DEPARTURES, trainDistance = limit, peakLoad = limit),
            engine.countDeparture(full, true, 1L, distance = 9L, passengers = limit, seats = 1L).pending(1L),
        )
    }

    @Test
    fun aTripIsLatePastFiveMinutes() {
        var book: LineAccounts? = on
        for (late in listOf(-60L, 0L, 300L, 301L)) book = engine.countTrip(book, true, 1L, late)
        assertEquals(LineTally(trips = 4L, lateTrips = 1L), book.pending(1L))
        assertEquals(750L, book.pending(1L).punctualityPermille)
    }

    @Test
    fun emptyRunsAreNoLongerThanWhatTheTrainsRanAndThisRun() {
        val book = engine.countDeadhead(on, true, 40L, 1L)
        assertEquals("counted before the departure it is part of", 40L, book.pending(1L).deadheadDistance)
        assertEquals("not past this run", 40L, engine.countDeadhead(book, true, 40L, 1L).pending(1L).deadheadDistance)
        val ran = engine.countDeparture(book, true, 1L, distance = 40L, passengers = 0L, seats = 100L)
        assertEquals(50L, engine.countDeadhead(ran, true, 10L, 1L).pending(1L).deadheadDistance)
    }

    // endregion

    // region Fares

    @Test
    fun aJourneyWeighsItsLegsByLength() {
        // Legs of 300 and 100 units.
        val legs = listOf(LineAccountsFareLeg(2L, 90_000L), LineAccountsFareLeg(1L, 10_000L))
        assertEquals(
            listOf(LineAccountsFareWeight(1L, 500_000L), LineAccountsFareWeight(2L, 1_500_000L)),
            engine.fareWeights(legs, 9L, 2L),
        )
        assertEquals(
            "one line's legs together",
            listOf(LineAccountsFareWeight(1L, 1_000_000L)),
            engine.fareWeights(legs.map { it.copy(line = 1L) }, 9L, 1L),
        )
        assertEquals(
            "a station gone, or a leg of no length, is a leg of 1",
            listOf(LineAccountsFareWeight(1L, 500_000L), LineAccountsFareWeight(2L, 500_000L)),
            engine.fareWeights(listOf(LineAccountsFareLeg(1L, null), LineAccountsFareLeg(2L, 0L)), 9L, 1L),
        )
        assertEquals("a line that weighs nothing is left out", emptyList<LineAccountsFareWeight>(), engine.fareWeights(legs, 9L, 0L))
    }

    @Test
    fun aDirectPassengersFareIsTheOneLines() {
        assertEquals(listOf(LineAccountsFareWeight(3L, 4_000_000L)), engine.fareWeights(listOf(LineAccountsFareLeg(3L, 5L)), 9L, 4L))
        assertEquals(listOf(LineAccountsFareWeight(9L, 4_000_000L)), engine.fareWeights(null, 9L, 4L))
        assertEquals(emptyList<LineAccountsFareWeight>(), engine.fareWeights(null, null, 4L))
    }

    @Test
    fun aFareIsSharedInWholeDollarsAndTheCreditedLineToldItsPart() {
        val weights = listOf(3L, 1L, 2L).map { LineAccountsFareWeight(it, 1L) }
        val shared = engine.shareFare(on, true, Money(1_000L), weights, credited = 1L)
        assertEquals("the odd dollar to the lowest line", Money(400L), shared.credited)
        assertEquals(listOf(400L, 300L, 300L), shared.accounts!!.lines.map { it.pending.fareRevenue.amount })
        assertEquals("a line not in it", Money.ZERO, engine.shareFare(on, true, Money(1_000L), weights, credited = 8L).credited)
        assertEquals("nobody credited", Money.ZERO, engine.shareFare(on, true, Money(1_000L), weights).credited)
        assertEquals("less than a dollar", on, engine.shareFare(on, true, Money(99L), weights).accounts)
        assertEquals(on, engine.shareFare(on, true, Money.ZERO, weights).accounts)
        assertEquals(on, engine.shareFare(on, true, Money(500L), emptyList()).accounts)
    }

    @Test
    fun theCreditedPartIsWhatTheAccountsGainedAtTheirLimit() {
        val most = limit / 100L * 100L
        val nearly = on.count(1L) { it.copy(fareRevenue = Money(most - 200L)) }
        val shared = engine.shareFare(nearly, true, Money(500L), listOf(LineAccountsFareWeight(1L, 1L)), credited = 1L)
        assertEquals(Money(200L), shared.credited)
        assertEquals(Money(most), shared.accounts.pending(1L).fareRevenue)
    }

    // endregion

    // region Settling

    @Test
    fun anHourJoinsItsDayWithItsShareOfTheCosts() {
        // Line 1 ran two trains a kilometre each, line 2 stood still.
        var book = engine.countDeparture(on, true, 1L, 64_000L, 0L, 100L)
        book = engine.countDeparture(book, true, 1L, 64_000L, 0L, 100L)
        val owned = listOf(assets(1L), assets(2L, stations = 3L, weight = 500L))
        val settled = engine.settleHour(book, 4L, owned, operating = Money(32_400L), maintenance = Money(5_400L))
        // Operating 75·2 + 18·2 + 42·2 = 270 and 18·3 = 54, of 324;
        // maintenance 12 + 9·2 + 8 = 38 and 12 + 4 = 16, of 54.
        assertEquals(
            listOf(LineDay(4L, LineTally(departures = 2L, trainDistance = 128_000L, operatingCost = Money(27_000L), maintenanceCost = Money(3_800L)))),
            engine.lineDays(settled, 1L),
        )
        assertEquals(
            listOf(LineDay(4L, LineTally(operatingCost = Money(5_400L), maintenanceCost = Money(1_600L)))),
            engine.lineDays(settled, 2L),
        )
        assertTrue(settled!!.lines.all { it.pending.isEmpty })
        val quiet = engine.settleHour(on, 4L, owned, Money.ZERO, Money.ZERO)!!
        assertEquals("records begun, with no day", listOf(LineRecords(1L), LineRecords(2L)), quiet.lines)
    }

    @Test
    fun aDaysEnergyIsSharedAndStaffIsItsOwn() {
        val owned = listOf(assets(1L, stations = 2L, route = 100L, weight = 3_000L), assets(2L, stations = 4L, route = 300L, weight = 1_000L))
        fun day(rules: WorldRuleModifiers) =
            engine.settleDay(on, 0L, owned, Money(40_000L), Money(8_000L), Money(576_000L), rules)!!.lines.map { it.days.single().tally }
        assertEquals(
            listOf(
                LineTally(energyCost = Money(10_000L + 6_000L), staffCost = Money(372_000L + 432_000L)),
                LineTally(energyCost = Money(30_000L + 2_000L), staffCost = Money(744_000L + 144_000L)),
            ),
            day(WorldRuleModifiers.STANDARD),
        )
        assertEquals("no stations' staff without costs", listOf(432_000L, 144_000L), day(WorldRuleModifiers(noCosts = true)).map { it.staffCost.amount })
    }

    @Test
    fun aMonthlyFeeIsBookedAsUpkeep() {
        val book = engine.recordFee(engine.recordFee(on, Money(700L), 1L, 3L), Money(500L), 1L, 3L)
        assertEquals(LineTally(maintenanceCost = Money(1_200L)), engine.lineYesterday(book, 1L, at(4L)))
        assertNull(engine.lineYesterday(book, 1L, at(5L)))
        assertEquals("a fee of nothing begins the records only", LineAccounts(listOf(LineRecords(1L))), engine.recordFee(on, Money.ZERO, 1L, 3L))
    }

    /** The invariant: on every settled day the lines add up to the company's figures. */
    @Test
    fun linesAddUpToTheCompanyEachDay() {
        val random = Lcg(7uL)
        var book: LineAccounts? = on
        val owned = listOf(assets(1L, 5L, 777_777L, 1_500L), assets(2L, 3L, 123_456L, 4_000L), assets(3L, 9L, 64_001L, 0L))
        for (day in 0L until 3L) {
            var company = LineTally()
            repeat(24) { hour ->
                for (entry in owned) book = engine.countDeparture(book, true, entry.line, random.next(90_000L), random.next(300L), 200L)
                val fare = Money(random.next(5_000L) * 100L)
                val legs = owned.map { LineAccountsFareLeg(it.line, random.next(1_000_000_000L)) }
                book = engine.shareFare(book, true, fare, engine.fareWeights(legs, null, 1L + hour)).accounts
                val hourly = LineTally(fareRevenue = fare, operatingCost = Money(random.next(9_999L) * 100L), maintenanceCost = Money(random.next(999L) * 100L))
                book = engine.settleHour(book, day, owned, hourly.operatingCost, hourly.maintenanceCost)
                company += hourly
            }
            val route = Money(random.next(9_999L) * 100L)
            val train = Money(random.next(9_999L) * 100L)
            val crew = Money(random.next(9_999L) * 100L)
            book = engine.settleDay(book, day, owned, route, train, crew)
            company += LineTally(energyCost = route + train, staffCost = Money(1_860L * 17L * 100L) + crew)

            val lines = owned.map { entry -> engine.lineDays(book, entry.line).single { it.day == day }.tally }.reduce(LineTally::plus)
            assertEquals("day $day", company.fareRevenue, lines.fareRevenue)
            assertEquals("day $day", company.totalCost, lines.totalCost)
            assertEquals(
                listOf(company.operatingCost, company.maintenanceCost, company.energyCost, company.staffCost),
                listOf(lines.operatingCost, lines.maintenanceCost, lines.energyCost, lines.staffCost),
            )
        }
        assertTrue(book!!.isValid(setOf(1L, 2L, 3L), emptySet()))
    }

    // endregion

    // region Removing and checking

    @Test
    fun aRemovedLineOrStationTakesItsRecordsOnly() {
        var book = engine.countBoarding(on, true, 5L, 1L, 1L, at(0L))
        book = engine.countBoarding(book, true, 6L, 2L, 2L, at(0L))
        val without = engine.removeLine(book, 1L)!!
        assertEquals(listOf(book!!.records(2L)), without.lines)
        assertEquals(book.flows, without.flows)
        val closed = engine.removeStation(book, 1L)!!
        assertEquals(listOf(StationFlowDay(2L, 0L, boarded = 6L)), closed.flows)
        assertEquals(book.lines, closed.lines)
    }

    @Test
    fun accountsThatAreNotWellFormedAreRefused() {
        val day = LineDay(0L, LineTally(boardings = 1L))
        val good = LineAccounts(
            listOf(LineRecords(1L, listOf(day, day.copy(day = 1L))), LineRecords(2L)),
            listOf(StationFlowDay(1L, 0L, 1L, 2L, 2L), StationFlowDay(1L, 1L), StationFlowDay(2L, 0L)),
        )
        fun valid(accounts: LineAccounts) = accounts.isValid(setOf(1L, 2L), setOf(1L, 2L))
        assertTrue(valid(good))
        assertFalse("a missing line", good.isValid(setOf(1L), setOf(1L, 2L)))
        assertFalse("a missing station", good.isValid(setOf(1L, 2L), setOf(1L)))
        val broken = mapOf(
            "lines out of order" to good.copy(lines = good.lines.reversed()),
            "a line twice" to good.copy(lines = listOf(LineRecords(1L), LineRecords(1L))),
            "pending" to good.count(1L) { it.copy(boardings = -1L) },
            "a day" to good.copy(lines = listOf(LineRecords(1L, listOf(LineDay(0L, LineTally(boardings = -1L)))))),
            "a day twice" to good.copy(lines = listOf(LineRecords(1L, listOf(day, day)))),
            "31 days" to good.copy(lines = listOf(LineRecords(1L, List(31) { day.copy(day = it.toLong()) }))),
            "flows out of order" to good.copy(flows = good.flows.reversed()),
            "a flow twice" to good.copy(flows = listOf(StationFlowDay(1L, 0L), StationFlowDay(1L, 0L))),
            "below zero" to good.copy(flows = listOf(StationFlowDay(1L, 0L, boarded = -1L))),
            "past the most" to good.copy(flows = listOf(StationFlowDay(1L, 0L, alighted = limit + 1L))),
            "more changed than got off" to good.copy(flows = listOf(StationFlowDay(1L, 0L, alighted = 1L, transferred = 2L))),
        )
        for ((what, accounts) in broken) assertFalse(what, valid(accounts))
    }

    // endregion

    // region Reading and writing

    @Test
    fun tripsAndChangesAreWrittenOnlyWhenThereAreSome() {
        fun keys(value: MultiRegionEncodable) = (value.toJson() as JsonValue.Object).members.keys
        assertFalse(keys(LineTally()).any { it == "trips" || it == "lateTrips" })
        assertTrue(keys(LineTally(trips = 1L)).containsAll(listOf("trips", "lateTrips")))
        assertFalse("transferred" in keys(StationFlowDay(1L, 0L)))
        assertEquals("""{"lines":[],"stations":[]}""", MultiRegionJson.encode(on))
    }

    @Test
    fun aMissingOrNullFigureIsReadAsSwiftReadsIt() {
        val tally = (LineTally().toJson() as JsonValue.Object).members
        fun tally(members: Map<String, JsonValue>) = LineTally.fromJson(JsonValue.Object(members))
        assertEquals(LineTally(), tally(tally))
        assertThrows(MultiRegionDecodingException::class.java) { tally(tally - "boardings") }
        assertThrows(MultiRegionDecodingException::class.java) { tally(tally + ("trips" to JsonValue.Null)) }
        val flow = (StationFlowDay(1L, 0L).toJson() as JsonValue.Object).members
        assertEquals(StationFlowDay(1L, 0L), StationFlowDay.fromJson(JsonValue.Object(flow + ("transferred" to JsonValue.Null))))
        assertThrows(MultiRegionDecodingException::class.java) { StationFlowDay.fromJson(JsonValue.Object(flow - "day")) }
    }

    /** The accounts in the saves of iOS read, are well formed, and are written back the same. */
    @Test
    fun theAccountsOfTheSaveFixturesRoundTrip() {
        for (name in listOf(
            "v48-line-accounts", "v53-realistic-operation", "v57-station-commerce", "v60-trip-log",
            "v107-full-end-south-island", "v107-night-terminal-berths", "v131-economy-depth",
        )) {
            val json = savedAccounts(name)
            val accounts = LineAccounts.fromJson(json)
            assertEquals(name, MultiRegionJson.encode(json), MultiRegionJson.encode(accounts))
            assertTrue(name, accounts.isValid(accounts.lines.map { it.line }.toSet(), accounts.flows.map { it.station }.toSet()))
        }
    }

    @Test
    fun theSaveOfVersionFortyEightKeepsItsLineAccounts() {
        val accounts = LineAccounts.fromJson(savedAccounts("v48-line-accounts"))
        assertEquals(listOf(1L, 2L), accounts.lines.map { it.line })
        val yesterday = engine.lineYesterday(accounts, 1L, at(1L))!!
        assertEquals(2_998L, yesterday.boardings)
        assertEquals(Money(770_800L), yesterday.fareRevenue)
        assertEquals(yesterday.fareRevenue - yesterday.totalCost, yesterday.profit)
        assertEquals(LineAccountsStationCount(2_998L, 2_998L), engine.stationFlowYesterday(accounts, 2L, at(1L)))
    }

    // endregion

    // region What the Swift file itself makes of the same commands

    @Test
    fun sixtyCommandsLeaveTheAccountsSwiftLeaves() {
        val expected =
            """{"lines":[{"days":[{"day":0,"tally":{"boardings":279,"deadheadDistance":3478,"departures":2,""" +
            """"energyCost":206800,"fareRevenue":1034500,"maintenanceCost":76800,"operatingCost":25300,"peakLoad":1006,""" +
            """"staffCost":1053100,"trainDistance":224106}}],"line":1,"pending":{"boardings":0,"deadheadDistance":0,""" +
            """"departures":0,"energyCost":0,"fareRevenue":0,"maintenanceCost":0,"operatingCost":0,"peakLoad":0,""" +
            """"staffCost":0,"trainDistance":0}},{"days":[{"day":0,"tally":{"boardings":27,"deadheadDistance":0,""" +
            """"departures":3,"energyCost":160300,"fareRevenue":1591400,"lateTrips":1,"maintenanceCost":64500,""" +
            """"operatingCost":20100,"peakLoad":1216,"staffCost":1336300,"trainDistance":685072,"trips":1}}],"line":2,""" +
            """"pending":{"boardings":0,"deadheadDistance":11285,"departures":1,"energyCost":0,"fareRevenue":0,""" +
            """"maintenanceCost":0,"operatingCost":0,"peakLoad":0,"staffCost":0,"trainDistance":176734}},""" +
            """{"days":[{"day":0,"tally":{"boardings":299,"deadheadDistance":7881,"departures":0,"energyCost":115300,""" +
            """"fareRevenue":118500,"lateTrips":1,"maintenanceCost":87800,"operatingCost":6900,"peakLoad":0,""" +
            """"staffCost":1621900,"trainDistance":0,"trips":2}},{"day":1,"tally":{"boardings":0,"deadheadDistance":0,""" +
            """"departures":0,"energyCost":0,"fareRevenue":0,"maintenanceCost":11200,"operatingCost":0,"peakLoad":0,""" +
            """"staffCost":0,"trainDistance":0}}],"line":3,"pending":{"boardings":0,"deadheadDistance":14282,""" +
            """"departures":0,"energyCost":0,"fareRevenue":0,"maintenanceCost":0,"operatingCost":0,"peakLoad":0,""" +
            """"staffCost":0,"trainDistance":0}},{"days":[{"day":0,"tally":{"boardings":0,"deadheadDistance":0,""" +
            """"departures":0,"energyCost":0,"fareRevenue":0,"maintenanceCost":15300,"operatingCost":0,"peakLoad":0,""" +
            """"staffCost":0,"trainDistance":0}}],"line":4,"pending":{"boardings":0,"deadheadDistance":9509,""" +
            """"departures":1,"energyCost":0,"fareRevenue":3365900,"lateTrips":1,"maintenanceCost":0,"operatingCost":0,""" +
            """"peakLoad":0,"staffCost":0,"trainDistance":345269,"trips":1}}],"stations":[{"alighted":0,"boarded":279,""" +
            """"day":0,"station":1},{"alighted":355,"boarded":0,"day":1,"station":1},{"alighted":221,"boarded":299,""" +
            """"day":0,"station":3},{"alighted":85,"boarded":0,"day":0,"station":4},{"alighted":0,"boarded":27,"day":0,""" +
            """"station":5},{"alighted":63,"boarded":0,"day":1,"station":6}]}"""
        val run = run(seed = 1uL, steps = 60, rules = WorldRuleModifiers.STANDARD)
        assertEquals(expected, run.json)
        assertEquals(2_643_800L, run.credited)
        assertEquals("f3cee221e5c11086640d4bf14072b91206262119095ce0f8cfc30bdbdb8a76fb", run.digest)
    }

    /** The digest is of the accounts' JSON after every command, so each step of the 3,000 is the same. */
    @Test
    fun thousandsOfCommandsLeaveTheAccountsSwiftLeavesAtEveryStep() {
        val standard = run(seed = 2_138uL, steps = 3_000, rules = WorldRuleModifiers.STANDARD)
        assertEquals("4e14cee8dc4550edb279d3b07ea7d464c48ca053fc7530adcd49cb4eb7851a92", standard.digest)
        assertEquals(138_564_900L, standard.credited)
        val free = run(seed = 179uL, steps = 3_000, rules = WorldRuleModifiers(noCosts = true))
        assertEquals("67987e57f88198e059eca2a5f8ad01ddb5d4e3f56be99703047ceb2deb60c5eb", free.digest)
        assertEquals(149_709_500L, free.credited)
    }

    // endregion

    private class Run(val json: String, val digest: String, val credited: Long)

    /** The numbers both sides draw their commands from. */
    private class Lcg(private var state: ULong) {
        fun next(below: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % below.toULong()).toLong()
        }
    }

    private fun run(seed: ULong, steps: Int, rules: WorldRuleModifiers): Run {
        val random = Lcg(seed)
        val digest = MessageDigest.getInstance("SHA-256")
        var book: LineAccounts? = engine.setEnabled(null, true)
        var now = GameTime.ZERO
        var credited = 0L
        // Stations 1 to 5 stand; 6 is gone.
        fun squared(from: Long, to: Long): Long? {
            if (from > 5L || to > 5L) return null
            val dx = (from - to) * 70_001L
            val dy = (from * from - to * to) * 9_973L
            return dx * dx + dy * dy
        }
        fun owned() = (1L..3L).map { assets(it, it + 1L, it * 123_457L, random.next(9L) * 500L) }
        repeat(steps) {
            val line = random.next(4L) + 1L
            val station = random.next(6L) + 1L
            val n = random.next(400L)
            when (random.next(13L).toInt()) {
                0 -> book = engine.countBoarding(book, true, n, if (n % 7L == 0L) null else line, station, now)
                1 -> book = engine.countAlighting(book, true, n, station, now)
                2 -> book = engine.countTransfer(book, true, n, station, now)
                3, 4 -> book = engine.countDeparture(book, true, line, n * 911L, n, random.next(3L) * 150L)
                5 -> book = engine.countTrip(book, true, line, n * 2L - 100L)
                6 -> book = engine.countDeadhead(book, true, n * 37L, line)
                7, 8 -> {
                    val legs = List(random.next(3L).toInt() + 1) {
                        val ridden = random.next(4L) + 1L
                        LineAccountsFareLeg(ridden, squared(random.next(6L) + 1L, random.next(6L) + 1L))
                    }
                    val weights = engine.fareWeights(if (n % 5L == 0L) null else legs, if (n % 11L == 0L) null else line, n)
                    val shared = engine.shareFare(book, true, Money(n * 4_567L), weights, credited = line)
                    book = shared.accounts
                    credited += shared.credited.amount
                }
                9 -> {
                    book = engine.settleHour(book, engine.dayIndex(now), owned(), Money(n * 100L), Money(n * 300L))
                    now = GameTime(now.seconds + 5L * GameTime.SECONDS_PER_HOUR)
                }
                10 -> {
                    book = engine.settleDay(book, engine.dayIndex(now), owned(), Money(n * 100L), Money(n * 700L), Money(n * 1_100L), rules)
                    now = GameTime(now.seconds + 9L * GameTime.SECONDS_PER_HOUR)
                }
                11 -> book = engine.recordFee(book, Money(n * 100L), line, engine.dayIndex(now))
                else -> if (n < 12L) book = engine.removeLine(book, line) else if (n < 40L) book = engine.removeStation(book, station)
            }
            digest.update(MultiRegionJson.encode(book!!).toByteArray())
        }
        return Run(MultiRegionJson.encode(book!!), digest.digest().joinToString("") { "%02x".format(it) }, credited)
    }

    /** The `"lineAccounts"` of a save fixture, cut out by its braces (no string inside holds one). */
    private fun savedAccounts(name: String): JsonValue {
        val text = StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name.json").readText()
        val start = text.indexOf('{', text.indexOf("\"lineAccounts\""))
        var depth = 0
        var end = start
        do {
            if (text[end] == '{') depth += 1 else if (text[end] == '}') depth -= 1
            end += 1
        } while (depth > 0)
        return MultiRegionJson.parse(text.substring(start, end))
    }
}
