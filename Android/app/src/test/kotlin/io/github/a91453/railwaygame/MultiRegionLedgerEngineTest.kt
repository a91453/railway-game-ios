package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.MultiRegionLedgerEngine as Ledger
import io.github.a91453.railwaygame.MultiRegionLedgerEngine.Failure
import io.github.a91453.railwaygame.MultiRegionPortalHandoverEngine as Portals
import io.github.a91453.railwaygame.RegionStatisticalSnapshot as Snapshot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

private const val HOUR = GameTime.SECONDS_PER_HOUR
private const val DAY = GameTime.SECONDS_PER_DAY

/** What the two engines' tests share: iOS's helpers, and the comparison with the Swift engines' printed answers. */
internal object MultiRegionTestKit {
    fun periodMetrics(
        period: ServicePeriod, headway: Long, onTime: Int = 1000, averageDelay: Long = 0,
        delays: Snapshot.DelaySpread = Snapshot.DelaySpread.EMPTY,
    ) = Snapshot.PeriodMetrics.of(period, headway, 10_000, onTime, averageDelay, delays)!!

    fun line(lineID: String, vararg periods: Snapshot.PeriodMetrics) =
        Snapshot.LineMetrics.of(lineID, periods.toList())!!

    /** A portal's flow; each headway is a part of the day, seconds out and seconds in. */
    fun flow(portalID: String, outbound: Long = 0, inbound: Long = 0, headways: List<Triple<ServicePeriod, Long, Long>> = emptyList()) =
        Snapshot.PortalFlow.of(
            portalID, outbound, inbound, headways.map { Snapshot.PortalHeadway.of(it.first, it.second, it.third)!! },
        )!!

    fun snapshot(
        region: RegionID, capturedAt: Long = 0, revenue: Long = 52_000_000, cost: Long = 31_000_000, growth: Long = -4,
        lines: List<Snapshot.LineMetrics> = emptyList(), flows: List<Snapshot.PortalFlow> = emptyList(),
    ) = Snapshot.of(region, capturedAt, Money(revenue), Money(cost), growth, lines, flows)!!

    fun handover(
        portalID: String, from: RegionID, to: RegionID, direction: PortalHandover.Direction, train: String = "Nozomi 1",
        tier: String = "nozomi", cars: Int = 16, at: Long = 30_000, passengers: Long = 0, token: String? = null, throttle: Int? = null,
        speed: Long? = null,
    ) = PortalHandover.of(
        portalID, from, to, direction, train, tier, "n700s", cars, at, 0, PortalHandover.AboardPassengers.of(passengers, emptyList())!!,
        token, throttle, null, speed,
    )!!

    fun json(value: Any?): String = MultiRegionLedgerJson.write(value)

    /** [value] reads back as itself from what it wrote, and writes the same text again. */
    fun <T> roundTrip(value: T, toJson: (T) -> Any?, fromJson: (Any?) -> T) {
        val text = json(toJson(value))
        val read = fromJson(MultiRegionLedgerJson.parse(text))
        assertEquals(value, read)
        assertEquals("the same text again", text, json(toJson(read)))
    }

    fun refusesJson(why: String, text: String, fromJson: (Any?) -> Any?) {
        assertThrows(why, IllegalArgumentException::class.java) {
            org.junit.Assert.fail("expected IllegalArgumentException ($why), got ${fromJson(MultiRegionLedgerJson.parse(text))}")
        }
    }

    /** The numbers both sides make their cases from. */
    class Draws(private var state: Long) {
        fun next(count: Long): Long {
            state = state * 6364136223846793005L + 1442695040888963407L
            return (state ushr 33) % count
        }

        fun index(count: Int): Int = next(count.toLong()).toInt()
    }

    private val HEADWAYS = listOf(0L, 30L, 180L, 300L, 420L, 600L, 3600L, 20000L)

    /** A region's record drawn from [draws], the region across its portal, and the portal. */
    fun randomSnapshot(draws: Draws): Triple<Snapshot, RegionID, String> {
        val portal = LedgerBorderPortalCatalog.JAPAN[draws.index(5)]
        val near = draws.next(2) == 0L
        val region = if (near) portal.fromRegion else portal.toRegion
        val into = if (near) portal.toRegion else portal.fromRegion
        val parts = mutableListOf<Snapshot.PortalHeadway>()
        for (period in ServicePeriod.entries) {
            if (draws.next(4) == 0L) continue
            val outbound = HEADWAYS[draws.index(8)]
            val inbound = HEADWAYS[draws.index(8)]
            parts.add(Snapshot.PortalHeadway.of(period, outbound, inbound)!!)
        }
        val periods = mutableListOf<Snapshot.PeriodMetrics>()
        for (period in ServicePeriod.entries) {
            if (draws.next(5) == 0L) continue
            val headway = HEADWAYS[draws.index(8)]
            val seats = draws.next(9) * 1000
            val onTime = draws.index(1001)
            val average = draws.next(2500)
            val delays = if (draws.next(3) == 0L) {
                Snapshot.DelaySpread.EMPTY
            } else {
                val counts = List(4) { draws.next(40) }
                Snapshot.DelaySpread.of(counts[0], counts[1], counts[2], counts[3])!!
            }
            periods.add(Snapshot.PeriodMetrics.of(period, headway, seats, onTime, average, delays)!!)
        }
        val captured = draws.next(200_000)
        val outbound = draws.next(200_000)
        val inbound = draws.next(200_000)
        val revenue = draws.next(1L shl 30).let { it shl draws.index(33) }
        val cost = draws.next(1L shl 30).let { it shl draws.index(33) }
        val growth = draws.next(100) - 50
        val flow = Snapshot.PortalFlow.of(portal.id, outbound, inbound, parts)!!
        val record = snapshot(region, captured, revenue, cost, growth, listOf(line("l0", *periods.toTypedArray())), listOf(flow))
        return Triple(record, into, portal.id)
    }

    /** `RegionIsActive(region=JP_KANSAI)` as the Swift side printed it: `regionIsActive jp-kansai`. */
    fun name(failure: Failure): String {
        val detail = when (failure) {
            is Failure.RegionIsActive -> failure.region.rawValue
            is Failure.RegionTwice -> failure.region.rawValue
            is Failure.LoanBelowZero -> failure.region.rawValue
            is Failure.SnapshotFromTheFuture -> failure.region.rawValue
            is Failure.UnknownPortal -> failure.portalID
            is Failure.PortalNotOfRegion -> failure.portalID
            is Failure.UnknownLine -> failure.lineID
            is Failure.LineTwice -> failure.lineID
            is Failure.HeadwayTooShort -> failure.name
            Failure.DaysBelowZero, Failure.WindowOutOfOrder, Failure.WindowTooLong, Failure.TimeOutOfRange, Failure.Overflow -> null
        }
        return listOfNotNull(failure.javaClass.simpleName.replaceFirstChar { it.lowercase() }, detail).joinToString(" ")
    }

    /** The count of [lines] and the SHA-256 of them all, each ended by a new line. */
    fun digest(lines: List<String>): String {
        val hash = MessageDigest.getInstance("SHA-256")
        for (line in lines) hash.update((line + "\n").encodeToByteArray())
        return "${lines.size} " + hash.digest().joinToString("") { "%02x".format(it) }
    }

    fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    /** The SHA-256 of Swift code without its comments and white space. */
    fun codeLock(code: String): String =
        MessageDigest.getInstance("SHA-256").digest(code.replace(Regex("//.*"), "").replace(Regex("\\s+"), "").encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    /** What is left of a Kotlin source without its comments and texts. */
    fun codeOnly(source: String): String = source
        .replace(Regex("(?s)/\\*.*?\\*/"), " ").replace(Regex("//.*"), " ")
        .replace(Regex("(?s)\"\"\".*?\"\"\""), " ").replace(Regex("\"(\\\\.|[^\"\\\\\n])*\""), " ")

    fun assertWholeNumbersOnly(file: String) {
        val code = codeOnly(StringsAndWiringTestSources.source(file))
        val found = Regex("""\w*(Float|Double)\w*|\b\d[\d_]*\.\d\w*|\b\d[\d_]*[fF]\b|\bkotlin\.math\b""").findAll(code).map { it.value }.toList()
        assertEquals("$file: whole numbers only", emptyList<String>(), found)
        assertTrue("the check reads the code", code.contains("Long"))
    }
}

/**
 * Decision 2124: the ledger half of `MultiRegionEngineTests.swift` (decision
 * 1479) and all of `MultiRegionContractsTests.swift` (decision 1245), under
 * their iOS names; then the same cases put to both the compiled Swift engine
 * and this one, and locks on the Swift sources this was ported from.
 */
class MultiRegionLedgerEngineTest {
    private val kit = MultiRegionTestKit

    private fun refuses(expected: Failure, body: () -> Any?) {
        assertEquals(
            expected,
            assertThrows(Ledger.RefusedException::class.java) {
                org.junit.Assert.fail("expected $expected, got ${body()}")
            }.failure,
        )
    }

    /**
     * Nagoya while the player is in Kansai: the Tokaido Shinkansen every five minutes in the morning peak and
     * every ten off-peak, always on time unless [delays] says how late, and 108,000 passengers a day out through
     * the portal toward Kansai on 108 trains.
     */
    private fun nagoya(delays: Snapshot.DelaySpread = Snapshot.DelaySpread.EMPTY): Snapshot = kit.snapshot(
        RegionID.JP_NAGOYA,
        lines = listOf(
            kit.line(
                "tokaido-shinkansen", kit.periodMetrics(ServicePeriod.MORNING_PEAK, 300, delays = delays),
                kit.periodMetrics(ServicePeriod.OFF_PEAK, 600, delays = delays),
            ),
        ),
        flows = listOf(
            kit.flow(
                "portal-tokaido-central", 108_000, 100_000,
                listOf(Triple(ServicePeriod.MORNING_PEAK, 300L, 300L), Triple(ServicePeriod.OFF_PEAK, 600L, 720L)),
            ),
        ),
    )

    private fun service(
        portalID: String = "portal-tokaido-central", name: String = "Nozomi", tier: String = "nozomi",
        direction: PortalHandover.Direction = PortalHandover.Direction.DOWN,
    ) = Ledger.BoundaryService.of(portalID, "tokaido-shinkansen", name, tier, "n700s", 16, direction)!!

    // The ledger: a day and many days

    @Test
    fun testADaysSettlementIsTakingsLessCostsAndInterest() {
        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        val plain = Ledger.settle(kansai)
        assertEquals(RegionID.JP_KANSAI, plain.regionID)
        assertEquals(1, plain.days)
        assertEquals(Money(52_000_000), plain.revenue)
        assertEquals(Money(31_000_000), plain.operatingCost)
        assertEquals(Money.ZERO, plain.loanInterest)
        assertEquals(Money(21_000_000), plain.netCashFlow)
        assertEquals(-4, plain.cityGrowth)

        // NT$3,600,000 owed at 5 % over 360 days is NT$500 a day.
        val owing = Ledger.settle(kansai, loanOwed = Money(360_000_000))
        assertEquals(Money(50_000), owing.loanInterest)
        assertEquals("the game's own interest", Ledger.dailyLoanInterest(Money(360_000_000)), owing.loanInterest)
        assertEquals(Money(20_950_000), owing.netCashFlow)

        val loss = Ledger.settle(kit.snapshot(RegionID.JP_SANYO, revenue = 0, cost = 10))
        assertEquals("a loss is settled, not refused", Money(-10), loss.netCashFlow)
    }

    @Test
    fun testManyDaysAreEachDayAdded() {
        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        val week = Ledger.settle(kansai, 7, Money(360_000_000))
        assertEquals(7, week.days)
        assertEquals(Money(364_000_000), week.revenue)
        assertEquals(Money(217_000_000), week.operatingCost)
        assertEquals(Money(350_000), week.loanInterest)
        assertEquals(Money(146_650_000), week.netCashFlow)
        assertEquals(-28, week.cityGrowth)

        val one = Ledger.settle(kansai, 1, Money(360_000_000))
        assertEquals("a week at once is seven days one by one", 7 * one.netCashFlow.amount, week.netCashFlow.amount)
        assertEquals(Ledger.settle(kansai, 7).netCashFlow, Ledger.settle(kansai, 3).netCashFlow + Ledger.settle(kansai, 4).netCashFlow)

        val none = Ledger.settle(kansai, 0, Money(360_000_000))
        assertEquals(Money.ZERO, none.netCashFlow)
        assertEquals(Money.ZERO, none.revenue)
        assertEquals(0, none.cityGrowth)
    }

    @Test
    fun testASettlementThatDoesNotFitIsRefused() {
        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        refuses(Failure.DaysBelowZero) { Ledger.settle(kansai, -1) }
        refuses(Failure.LoanBelowZero(RegionID.JP_KANSAI)) { Ledger.settle(kansai, loanOwed = Money(-1)) }
        refuses(Failure.Overflow) { Ledger.settle(kansai, loanOwed = Money(Long.MAX_VALUE)) }
        refuses(Failure.Overflow) { Ledger.settle(kansai, loanOwed = Money(Ledger.MAXIMUM_LOAN_OWED.amount + 1)) }
        Ledger.settle(kansai, loanOwed = Ledger.MAXIMUM_LOAN_OWED)
        val rich = kit.snapshot(RegionID.JP_KANSAI, revenue = Long.MAX_VALUE / 2, cost = 0)
        Ledger.settle(rich, 2)
        refuses(Failure.Overflow) { Ledger.settle(rich, 3) }
        val growing = kit.snapshot(RegionID.JP_KANSAI, growth = Long.MAX_VALUE / 2)
        refuses(Failure.Overflow) { Ledger.settle(growing, 3) }

        fun settlement(days: Long, revenue: Long, cost: Long, interest: Long) =
            Ledger.Settlement.of(RegionID.JP_KANSAI, days, Money(revenue), Money(cost), Money(interest), 0)
        assertNotNull(settlement(0, 0, 0, 0))
        assertNull(settlement(-1, 0, 0, 0))
        assertNull(settlement(1, -1, 0, 0))
        assertNull(settlement(1, 0, -1, 0))
        assertNull(settlement(1, 0, 0, -1))
        assertNull("a net below what fits", settlement(1, 0, Long.MAX_VALUE, Long.MAX_VALUE))
        assertEquals("the lowest net that fits", Money(Long.MIN_VALUE), settlement(1, 0, Long.MAX_VALUE, 1)?.netCashFlow)
    }

    @Test
    fun testARecordOutOfShapeIsRefused() {
        Ledger.validate(nagoya())
        Ledger.validate(Snapshot.emptyLedgerFor(RegionID.TAIWAN))

        val unknown = kit.snapshot(RegionID.JP_KANSAI, flows = listOf(kit.flow("portal-seikan")))
        refuses(Failure.UnknownPortal("portal-seikan")) { Ledger.validate(unknown) }
        refuses(Failure.UnknownPortal("portal-seikan")) { Ledger.settle(unknown) }

        val elsewhere = kit.snapshot(RegionID.JP_TOKYO, flows = listOf(kit.flow("portal-kanmon")))
        refuses(Failure.PortalNotOfRegion("portal-kanmon")) { Ledger.settle(elsewhere) }

        fun yamanote(period: ServicePeriod, headway: Long) =
            kit.snapshot(RegionID.JP_TOKYO, lines = listOf(kit.line("yamanote", kit.periodMetrics(period, headway))))
        refuses(Failure.HeadwayTooShort("yamanote")) { Ledger.settle(yamanote(ServicePeriod.MORNING_PEAK, 10)) }
        refuses(Failure.HeadwayTooShort("yamanote")) { Ledger.settle(yamanote(ServicePeriod.MORNING_PEAK, 29)) }
        Ledger.settle(yamanote(ServicePeriod.MORNING_PEAK, 30))
        // No train at all is a timetable.
        Ledger.settle(yamanote(ServicePeriod.LATE_NIGHT, 0))

        val rushed = kit.snapshot(
            RegionID.JP_TOKYO, flows = listOf(kit.flow("portal-tokaido-east", headways = listOf(Triple(ServicePeriod.OFF_PEAK, 600L, 20L)))),
        )
        refuses(Failure.HeadwayTooShort("portal-tokaido-east")) { Ledger.settle(rushed) }
        refuses(Failure.HeadwayTooShort("portal-tokaido-east")) { Ledger.materialize(rushed, GameTime.ZERO, emptyList()) }
    }

    @Test
    fun testTheRegionsThePlayerIsNotOnSettleIntoOneAddition() {
        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        val nagoya = kit.snapshot(RegionID.JP_NAGOYA, revenue = 20_000_000, cost = 26_000_000, growth = 3)
        val loans = mapOf(RegionID.JP_NAGOYA to Money(360_000_000))

        val delta = Ledger.settleInactiveRegions(listOf(nagoya, kansai), RegionID.FUKUOKA, 2, loans)
        assertEquals(
            "in the regions' order, however they were given", listOf(RegionID.JP_KANSAI, RegionID.JP_NAGOYA), delta.settlements.map { it.regionID },
        )
        assertEquals(delta, Ledger.settleInactiveRegions(listOf(kansai, nagoya), RegionID.FUKUOKA, 2, loans))
        assertEquals(Money(144_000_000), delta.revenue)
        assertEquals(Money(114_000_000), delta.operatingCost)
        assertEquals(Money(100_000), delta.loanInterest)
        assertEquals(Money(29_900_000), delta.netCashFlow)
        assertEquals("Nagoya's loss is in the sum", Money(-12_100_000), delta.settlements.last().netCashFlow)
        assertEquals(Money(29_901_000), delta.balanceAfter(Money(1_000)))
        assertNull(delta.balanceAfter(Money(Long.MAX_VALUE)))

        assertEquals(Ledger.CompanyLedgerDelta.EMPTY, Ledger.settleInactiveRegions(emptyList(), RegionID.FUKUOKA))
        refuses(Failure.RegionIsActive(RegionID.JP_KANSAI)) { Ledger.settleInactiveRegions(listOf(nagoya, kansai), RegionID.JP_KANSAI) }
        refuses(Failure.RegionTwice(RegionID.JP_KANSAI)) { Ledger.settleInactiveRegions(listOf(kansai, nagoya, kansai), RegionID.FUKUOKA) }
        refuses(Failure.DaysBelowZero) { Ledger.settleInactiveRegions(listOf(kansai), RegionID.FUKUOKA, -2) }
        refuses(Failure.LoanBelowZero(RegionID.JP_NAGOYA)) {
            Ledger.settleInactiveRegions(listOf(kansai, nagoya), RegionID.FUKUOKA, loansOwed = mapOf(RegionID.JP_NAGOYA to Money(-5)))
        }
        val rich = kit.snapshot(RegionID.JP_KANSAI, revenue = Long.MAX_VALUE / 2, cost = 0)
        val alsoRich = kit.snapshot(RegionID.JP_NAGOYA, revenue = Long.MAX_VALUE / 2, cost = 0)
        refuses(Failure.Overflow) { Ledger.settleInactiveRegions(listOf(rich, alsoRich), RegionID.FUKUOKA, 2) }

        val (first, last) = delta.settlements
        assertNull("out of the regions' order", Ledger.CompanyLedgerDelta.of(listOf(last, first)))
        assertNull("a region once", Ledger.CompanyLedgerDelta.of(listOf(first, first)))
    }

    @Test
    fun testEachMidnightIsSettledOnce() {
        fun midnights(from: Long, to: Long) = Ledger.midnights(GameTime(from), GameTime(to))
        assertEquals(1, midnights(0, DAY))
        assertEquals(1, midnights(DAY - 1, DAY))
        assertEquals("the midnight it starts at is the day before's", 0, midnights(DAY, DAY + 1))
        assertEquals(0, midnights(0, DAY - 1))
        assertEquals(3, midnights(0, 3 * DAY + 5))

        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        fun settled(record: Snapshot, from: Long, to: Long) =
            Ledger.settleInactiveRegions(listOf(record), RegionID.FUKUOKA, GameTime(from), GameTime(to))
        assertEquals(3L, settled(kansai, 0, 3 * DAY).settlements.first().days)
        assertEquals(Money(63_000_000), settled(kansai, 0, 3 * DAY).netCashFlow)
        assertEquals(Money.ZERO, settled(kansai, 0, DAY - 1).netCashFlow)

        // Two stretches end to end are the whole.
        assertEquals(
            settled(kansai, 0, 3 * DAY).netCashFlow,
            settled(kansai, 0, 36 * HOUR).netCashFlow + settled(kansai, 36 * HOUR, 3 * DAY).netCashFlow,
        )

        // Taken at the second midnight, when its region still ran for real: only the third is settled in figures.
        val leftLater = kit.snapshot(RegionID.JP_KANSAI, capturedAt = 2 * DAY)
        assertEquals(1L, settled(leftLater, 0, 3 * DAY).settlements.first().days)

        refuses(Failure.SnapshotFromTheFuture(RegionID.JP_KANSAI)) {
            settled(kit.snapshot(RegionID.JP_KANSAI, capturedAt = 3 * DAY + 1), 0, 3 * DAY)
        }
        refuses(Failure.WindowOutOfOrder) { settled(kansai, DAY, 0) }
    }

    @Test
    fun testTheDayIsCutIntoItsParts() {
        val segments = Ledger.DAY_SEGMENTS
        assertEquals(0, segments.first().startSecond)
        assertEquals(DAY, segments.last().endSecond)
        for ((segment, next) in segments.zipWithNext()) assertEquals("no gap and no overlap", segment.endSecond, next.startSecond)
        for (segment in segments) assertTrue(segment.startSecond < segment.endSecond)
        fun period(second: Long) = Ledger.period(GameTime(second))
        assertEquals(ServicePeriod.LATE_NIGHT, period(0))
        assertEquals(ServicePeriod.LATE_NIGHT, period(5 * HOUR - 1))
        assertEquals(ServicePeriod.OFF_PEAK, period(5 * HOUR))
        assertEquals(ServicePeriod.MORNING_PEAK, period(7 * HOUR))
        assertEquals(ServicePeriod.MORNING_PEAK, period(10 * HOUR - 1))
        assertEquals(ServicePeriod.OFF_PEAK, period(10 * HOUR))
        assertEquals(ServicePeriod.EVENING_PEAK, period(17 * HOUR))
        assertEquals(ServicePeriod.OFF_PEAK, period(20 * HOUR))
        assertEquals(ServicePeriod.LATE_NIGHT, period(23 * HOUR))
        assertEquals("the next day the same", ServicePeriod.MORNING_PEAK, period(DAY + 7 * HOUR))
        assertEquals("also before second 0", ServicePeriod.LATE_NIGHT, period(-1))
        assertEquals(ServicePeriod.entries.toSet(), segments.map { it.period }.toSet())
    }

    // The ledger: trains through a portal

    @Test
    fun testAnHoursTrainsThroughAPortal() {
        val trains = Ledger.injections(nagoya(), RegionID.JP_KANSAI, listOf(service()), 10 * HOUR, 11 * HOUR, 7u)
        // Off-peak from 10:00, every ten minutes; the train due at 11:00 is the next hour's.
        assertEquals(listOf(36_000L, 36_600L, 37_200L, 37_800L, 38_400L, 39_000L), trains.map { it.crossingTimeSeconds })
        // The day's 49th train (12 before the peak, 36 in it), down: odd.
        assertEquals(listOf(97, 99, 101, 103, 105, 107).map { "Nozomi $it" }, trains.map { it.trainNumber })
        for (train in trains) {
            assertEquals("portal-tokaido-central", train.portalID)
            assertEquals(RegionID.JP_NAGOYA, train.fromRegion)
            assertEquals(RegionID.JP_KANSAI, train.toRegion)
            assertEquals(PortalHandover.Direction.DOWN, train.direction)
            assertEquals("nozomi", train.serviceTier)
            assertEquals("n700s", train.rollingStockID)
            assertEquals(16, train.carCount)
            assertEquals("a line always on time", 0, train.delaySeconds)
            assertEquals("108,000 a day on 108 trains", 1_000, train.aboardPassengers.total)
            assertFalse(train.isFollowed)
            assertNull("what the ledger sends, the portal takes", Portals.validate(train))
        }
    }

    @Test
    fun testAPortalsServicesTakeItsTrainsInTurn() {
        val services = listOf(service(), service(), service(name = "Hikari", tier = "hikari"))
        val trains = Ledger.injections(nagoya(), RegionID.JP_KANSAI, services, 10 * HOUR, 11 * HOUR, 7u)
        assertEquals(
            listOf("Nozomi 97", "Nozomi 99", "Hikari 101", "Nozomi 103", "Nozomi 105", "Hikari 107"), trains.map { it.trainNumber },
        )
        assertEquals(listOf("nozomi", "nozomi", "hikari", "nozomi", "nozomi", "hikari"), trains.map { it.serviceTier })

        val up = Ledger.injections(
            nagoya(), RegionID.JP_KANSAI, listOf(service(direction = PortalHandover.Direction.UP)), 10 * HOUR, 10 * HOUR + 1, 7u,
        )
        assertEquals("up trains are even", listOf("Nozomi 98"), up.map { it.trainNumber })
    }

    @Test
    fun testLateTrainsAreTheSameWhicheverStretchIsAsked() {
        val late = nagoya(Snapshot.DelaySpread.of(60, 25, 10, 5)!!)
        val services = listOf(service())
        fun trains(from: Long, to: Long) = Ledger.injections(late, RegionID.JP_KANSAI, services, from, to, 20_261_214u)
        val whole = trains(9 * HOUR, 13 * HOUR)
        assertEquals("the same again", whole, trains(9 * HOUR, 13 * HOUR))
        assertFalse(whole.isEmpty())
        assertTrue("some train is late", whole.any { it.delaySeconds > 0 })

        for (train in whole) {
            assertTrue(train.crossingTimeSeconds in 9 * HOUR..<13 * HOUR)
            assertTrue(train.delaySeconds in 0..<Ledger.MAXIMUM_INJECTED_DELAY_SECONDS)
            // Due on a timetable second: every five minutes from 07:00 in the peak, every ten from 10:00.
            assertEquals(0, (train.crossingTimeSeconds - train.delaySeconds - 7 * HOUR) % 300)
            assertNull(Portals.validate(train))
        }
        for ((train, next) in whole.zipWithNext()) assertTrue("in the order they cross", train.crossingTimeSeconds <= next.crossingTimeSeconds)
        val keys = whole.map { Portals.CrossingKey(it) }
        assertEquals("no crossing twice", keys.size, keys.toSet().size)

        // Two stretches end to end, cut anywhere, are the whole.
        for (cut in listOf(9 * HOUR + 1, 10 * HOUR, 40_123, 12 * HOUR + 1_799, 13 * HOUR - 1)) {
            assertEquals("cut at $cut", whole, trains(9 * HOUR, cut) + trains(cut, 13 * HOUR))
        }
        // Minute by minute, as a running game asks.
        assertEquals(whole, (9 * HOUR..<13 * HOUR step 60).flatMap { trains(it, it + 60) })

        // A line with no count of late trains: on time as often as its share says, as late as its average otherwise.
        val neverOnTime = kit.snapshot(
            RegionID.JP_NAGOYA,
            lines = listOf(kit.line("tokaido-shinkansen", kit.periodMetrics(ServicePeriod.OFF_PEAK, 600, onTime = 0, averageDelay = 240))),
            flows = listOf(kit.flow("portal-tokaido-central", 10, headways = listOf(Triple(ServicePeriod.OFF_PEAK, 600L, 600L)))),
        )
        val allLate = Ledger.injections(neverOnTime, RegionID.JP_KANSAI, services, 11 * HOUR, 12 * HOUR, 1u)
        assertEquals(List(6) { 240L }, allLate.map { it.delaySeconds })
        assertEquals(listOf(39_840L, 40_440L, 41_040L, 41_640L, 42_240L, 42_840L), allLate.map { it.crossingTimeSeconds })
        assertEquals("ten passengers a day on 72 trains is none each", 0, allLate.first().aboardPassengers.total)
    }

    @Test
    fun testAStretchOrAServiceOutOfShapeIsRefused() {
        val region = nagoya()
        val services = listOf(service())
        fun trains(from: Long, to: Long, asked: List<Ledger.BoundaryService>, into: RegionID = RegionID.JP_KANSAI) =
            Ledger.injections(region, into, asked, from, to, 7u)
        val none = emptyList<PortalHandover>()
        assertEquals("no time, no train", none, trains(36_000, 36_000, services))
        assertEquals("no service, no train", none, trains(36_000, 39_600, emptyList()))
        refuses(Failure.WindowOutOfOrder) { trains(39_600, 36_000, services) }
        refuses(Failure.TimeOutOfRange) { trains(-1, 36_000, services) }
        refuses(Failure.TimeOutOfRange) { trains(0, Ledger.MAXIMUM_SECOND + 1, services) }
        refuses(Failure.WindowTooLong) { trains(0, 7 * DAY + 1, services) }
        trains(0, 7 * DAY, services)
        trains(Ledger.MAXIMUM_SECOND - HOUR, Ledger.MAXIMUM_SECOND, services)
        refuses(Failure.RegionIsActive(RegionID.JP_NAGOYA)) { trains(36_000, 39_600, services, RegionID.JP_NAGOYA) }
        refuses(Failure.UnknownPortal("portal-seikan")) { trains(36_000, 39_600, listOf(service("portal-seikan"))) }
        refuses(Failure.PortalNotOfRegion("portal-kanmon")) { trains(36_000, 39_600, listOf(service("portal-kanmon"))) }
        assertEquals("Nagoya's portal toward Tokyo sends nothing into Kansai", none, trains(36_000, 39_600, listOf(service("portal-tokaido-east"))))
        assertEquals(
            "and nothing into Tokyo while its record has no flow there", none,
            trains(36_000, 39_600, listOf(service("portal-tokaido-east")), RegionID.JP_TOKYO),
        )

        fun made(portal: String = "p", line: String = "l", train: String = "n", tier: String = "t", stock: String = "r", cars: Int = 1) =
            Ledger.BoundaryService.of(portal, line, train, tier, stock, cars, PortalHandover.Direction.UP)
        assertNotNull(made())
        assertNull(made(portal = ""))
        assertNull(made(line = ""))
        assertNull(made(train = ""))
        assertNull(made(tier = ""))
        assertNull(made(stock = ""))
        assertNull(made(cars = 0))
    }

    // The ledger: trains on the line when the player comes back

    private fun tokaidoTable(run: Long = 1_800) = Ledger.LineHeadwayTable.of(nagoya().lineMetrics.first(), run)!!

    /** The trains of [trains] that run down. */
    private fun down(trains: List<Ledger.MaterializedTrain>) = trains.filter { it.direction == PortalHandover.Direction.DOWN }

    private fun up(trains: List<Ledger.MaterializedTrain>) = trains.filter { it.direction == PortalHandover.Direction.UP }

    @Test
    fun testTrainsStandWhereTheTimetablePutsThem() {
        // 10:15, a half-hour run: the 09:50 and 09:55 of the peak and the 10:00 and 10:10 off-peak are on the
        // line; the 09:45 arrives this second and is gone.
        val trains = Ledger.materialize(nagoya(), GameTime(36_900), listOf(tokaidoTable()))
        assertEquals(8, trains.size)
        assertEquals("down trains first", down(trains), trains.take(4))
        assertEquals(listOf(35_400L, 35_700L, 36_000L, 36_600L), down(trains).map { it.departedAtSeconds })
        assertEquals(listOf(833, 666, 500, 166), down(trains).map { it.progressPerMille })
        assertEquals("both ways leave together", down(trains).map { it.departedAtSeconds }, up(trains).map { it.departedAtSeconds })
        assertEquals(down(trains).map { it.progressPerMille }, up(trains).map { it.progressPerMille })
        assertTrue(trains.all { it.lineID == "tokaido-shinkansen" })
    }

    @Test
    fun testATrainLeavingIsAtTheStartAndOneArrivingIsGone() {
        val trains = Ledger.materialize(nagoya(), GameTime(36_000), listOf(tokaidoTable()))
        assertEquals(listOf(34_500L, 34_800L, 35_100L, 35_400L, 35_700L, 36_000L), down(trains).map { it.departedAtSeconds })
        assertEquals("the 10:00 is just leaving", 0, down(trains).last().progressPerMille)
        assertEquals(833, down(trains).first().progressPerMille)
        assertFalse("the 09:30 has arrived", trains.any { it.departedAtSeconds == 34_200L })

        // A second before the 10:00 leaves it is not on the line yet.
        val before = Ledger.materialize(nagoya(), GameTime(35_999), listOf(tokaidoTable()))
        assertEquals(listOf(34_200L, 34_500L, 34_800L, 35_100L, 35_400L, 35_700L), down(before).map { it.departedAtSeconds })
        assertEquals("a second from arriving", 999, before.first().progressPerMille)
    }

    @Test
    fun testTrainsRunOnOverMidnightAndFromSecondZero() {
        // A line with a train every half hour late at night and none by day.
        val region = kit.snapshot(RegionID.JP_KANSAI, lines = listOf(kit.line("night-line", kit.periodMetrics(ServicePeriod.LATE_NIGHT, 1_800))))
        val table = Ledger.LineHeadwayTable.of("night-line", 3_600, mapOf(ServicePeriod.LATE_NIGHT to 1_800L))!!
        // 00:10 on the second day: last night's 23:30 and today's 00:00.
        val trains = Ledger.materialize(region, GameTime(DAY + 600), listOf(table))
        assertEquals(listOf(84_600L, 86_400L), down(trains).map { it.departedAtSeconds })
        assertEquals(listOf(666, 166), down(trains).map { it.progressPerMille })
        assertEquals(4, trains.size)

        // Second 0 of the game: the first train of all, each way.
        val first = Ledger.materialize(region, GameTime.ZERO, listOf(table))
        assertEquals(listOf(0L, 0L), first.map { it.departedAtSeconds })
        assertEquals(listOf(0, 0), first.map { it.progressPerMille })
        assertEquals(listOf(PortalHandover.Direction.DOWN, PortalHandover.Direction.UP), first.map { it.direction })

        // By day the line is empty.
        assertEquals(emptyList<Any>(), Ledger.materialize(region, GameTime(12 * HOUR), listOf(table)))
    }

    @Test
    fun testNothingIsRunForwardToFindTheTrains() {
        val region = nagoya()
        val table = tokaidoTable(5_400)
        // From the second day: on the first, no train left the night before.
        for (second in DAY..<3 * DAY step 977) {
            val trains = Ledger.materialize(region, GameTime(second), listOf(table))
            assertEquals(down(trains).size, up(trains).size)
            for (train in trains) {
                assertTrue(train.progressPerMille in 0..1000)
                assertTrue(train.departedAtSeconds <= second)
                assertTrue(train.departedAtSeconds > second - 5_400)
                assertEquals((second - train.departedAtSeconds) * 1000 / 5_400, train.progressPerMille.toLong())
            }
            // A month away or a minute: the same trains at the same places for the same time of day.
            val later = Ledger.materialize(region, GameTime(second + 30 * DAY), listOf(table))
            assertEquals("second $second", trains.map { it.progressPerMille }, later.map { it.progressPerMille })
            assertEquals(trains.map { it.direction }, later.map { it.direction })
            assertEquals(trains.map { it.departedAtSeconds + 30 * DAY }, later.map { it.departedAtSeconds })
        }
    }

    @Test
    fun testATableOrATimeOutOfShapeIsRefused() {
        val region = nagoya()
        val table = tokaidoTable()
        assertEquals("no table, no train", emptyList<Any>(), Ledger.materialize(region, GameTime(36_000), emptyList()))
        refuses(Failure.TimeOutOfRange) { Ledger.materialize(region, GameTime(-1), listOf(table)) }
        refuses(Failure.TimeOutOfRange) { Ledger.materialize(region, GameTime(Ledger.MAXIMUM_SECOND + 1), listOf(table)) }
        Ledger.materialize(region, GameTime(Ledger.MAXIMUM_SECOND), listOf(table))
        refuses(Failure.LineTwice("tokaido-shinkansen")) { Ledger.materialize(region, GameTime.ZERO, listOf(table, table)) }
        val ghost = Ledger.LineHeadwayTable.of("ghost", 60, emptyMap())!!
        refuses(Failure.UnknownLine("ghost")) { Ledger.materialize(region, GameTime.ZERO, listOf(ghost)) }
        val leftLater = kit.snapshot(RegionID.JP_NAGOYA, capturedAt = 500)
        refuses(Failure.SnapshotFromTheFuture(RegionID.JP_NAGOYA)) { Ledger.materialize(leftLater, GameTime(499), emptyList()) }
        Ledger.materialize(leftLater, GameTime(500), emptyList())

        assertNull(Ledger.LineHeadwayTable.of("", 60, emptyMap()))
        assertNull(Ledger.LineHeadwayTable.of("l", 0, emptyMap()))
        assertNull(Ledger.LineHeadwayTable.of("l", DAY + 1, emptyMap()))
        assertNotNull(Ledger.LineHeadwayTable.of("l", DAY, mapOf(ServicePeriod.OFF_PEAK to 0L)))
        assertNull(Ledger.LineHeadwayTable.of("l", 60, mapOf(ServicePeriod.OFF_PEAK to 29L)))
        assertNull(Ledger.LineHeadwayTable.of("l", 60, mapOf(ServicePeriod.OFF_PEAK to -1L)))
        assertEquals(mapOf(ServicePeriod.MORNING_PEAK to 300L, ServicePeriod.OFF_PEAK to 600L), table.headwaySeconds)

        fun train(lineID: String, departedAt: Long, progress: Int) =
            Ledger.MaterializedTrain.of(lineID, PortalHandover.Direction.UP, departedAt, progress)
        assertNull(train("l", 0, 1001))
        assertNull(train("l", 0, -1))
        assertNull(train("l", -1, 0))
        assertNull(train("", 0, 0))
        assertNotNull(train("l", 0, 1000))
    }

    @Test
    fun testTheLedgersAnswersReadBackWhatTheyWrote() {
        val kansai = kit.snapshot(RegionID.JP_KANSAI)
        val nagoya = kit.snapshot(RegionID.JP_NAGOYA, revenue = 20_000_000, cost = 26_000_000)
        val readSettlement = Ledger.Settlement::fromJson
        val readDelta = Ledger.CompanyLedgerDelta::fromJson
        kit.roundTrip(Ledger.settle(kansai, 7, Money(360_000_000)), { it.toJson() }, readSettlement)
        val delta = Ledger.settleInactiveRegions(
            listOf(kansai, nagoya), RegionID.FUKUOKA, 2, mapOf(RegionID.JP_NAGOYA to Money(360_000_000)),
        )
        kit.roundTrip(delta, { it.toJson() }, readDelta)
        kit.roundTrip(Ledger.CompanyLedgerDelta.EMPTY, { it.toJson() }, readDelta)
        for (train in Ledger.materialize(nagoya(), GameTime(36_900), listOf(tokaidoTable()))) {
            kit.roundTrip(train, { it.toJson() }, Ledger.MaterializedTrain::fromJson)
        }

        val head = """"regionID":"jp-kansai","days":1,"revenue":10,"operatingCost":4"""
        val read = readSettlement(MultiRegionLedgerJson.parse("{$head,\"loanInterest\":1}"))
        assertEquals("the net is worked out when left out", Money(5), read.netCashFlow)
        assertEquals(0, read.cityGrowth)
        kit.refusesJson("a net that is not its parts'", "{$head,\"loanInterest\":1,\"netCashFlow\":99}", readSettlement)
        kit.refusesJson("days below zero", "{${head.replace("\"days\":1", "\"days\":-1")}}", readSettlement)
        kit.refusesJson("no such region", "{${head.replace("jp-kansai", "jp-osaka")}}", readSettlement)

        val written = kit.json(delta.toJson())
        assertTrue(written.contains("\"revenue\":144000000"))
        kit.refusesJson("a sum that is not its settlements'", written.replace("\"revenue\":144000000", "\"revenue\":144000001"), readDelta)
        kit.refusesJson(
            "further than the end", """{"lineID":"l","direction":"up","departedAtSeconds":0,"progressPerMille":1001}""",
            Ledger.MaterializedTrain::fromJson,
        )
    }

    // The contracts: regions (MultiRegionContractsTests)

    @Test
    fun testRegionNamesStayAsSaved() {
        assertEquals(
            listOf("taiwan", "hongKong", "rovaniemi", "fukuoka", "jp-kansai", "jp-nagoya", "jp-tokyo", "jp-sanyo", "jp-hokuriku"),
            RegionID.entries.map { it.rawValue },
        )
        assertEquals("Kyushu with Yamaguchi keeps its name", RegionID.FUKUOKA, regionIDFromRaw("fukuoka"))
        assertEquals(RegionID.JP_KANSAI, regionIDFromRaw("jp-kansai"))
        assertNull(regionIDFromRaw("kansai"))
        assertNull("Yamaguchi is Kyushu's map, not a region", regionIDFromRaw("yamaguchi"))
    }

    @Test
    fun testOnlyTheFourMapsTheGameHasAreOpen() {
        assertEquals(
            listOf(RegionID.TAIWAN, RegionID.HONG_KONG, RegionID.ROVANIEMI, RegionID.FUKUOKA), RegionID.entries.filter { it.isOpenForGameplay },
        )
        assertEquals(
            listOf(
                RegionID.FUKUOKA, RegionID.JP_KANSAI, RegionID.JP_NAGOYA, RegionID.JP_TOKYO, RegionID.JP_SANYO, RegionID.JP_HOKURIKU,
            ),
            RegionID.entries.filter { it.isJapanRegion },
        )
    }

    @Test
    fun testARegionIsCodedByItsName() {
        assertEquals("""["jp-kansai","fukuoka"]""", kit.json(listOf(RegionID.JP_KANSAI, RegionID.FUKUOKA).map { it.rawValue }))
        assertEquals(RegionID.JP_KANSAI, regionIDFromLedgerJson(MultiRegionLedgerJson.parse("\"jp-kansai\"")))
        kit.refusesJson("no such region", "\"jp-osaka\"", ::regionIDFromLedgerJson)
    }

    // The contracts: portals

    @Test
    fun testTheCatalogHasTheFivePortalsOfJapan() {
        assertEquals(
            listOf("portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east", "portal-hokuriku-south"),
            LedgerBorderPortalCatalog.JAPAN.map { it.id },
        )
        assertEquals(LedgerBorderPortalCatalog.JAPAN, LedgerBorderPortalCatalog.ALL)
        assertTrue(LedgerBorderPortalSpec.isUnique(LedgerBorderPortalCatalog.ALL.map { it.id }))
        assertTrue(LedgerBorderPortalCatalog.portal("portal-kanmon")!!.connects(RegionID.JP_SANYO, RegionID.FUKUOKA))
        assertNull(LedgerBorderPortalCatalog.portal("portal-seikan"))
        for (portal in LedgerBorderPortalCatalog.ALL) {
            assertNotEquals(portal.id, portal.fromRegion, portal.toRegion)
            assertTrue(portal.id, portal.fromRegion.isJapanRegion && portal.toRegion.isJapanRegion)
            // Every portal is in Japan's main islands' box.
            assertTrue(portal.id, portal.position.latitude in 300_000_000..460_000_000)
            assertTrue(portal.id, portal.position.longitude in 1_290_000_000..1_460_000_000)
        }
    }

    @Test
    fun testThePortalsJoinTheRegionsBothWays() {
        for (a in RegionID.entries) {
            for (b in LedgerBorderPortalCatalog.neighbours(a)) {
                assertNotEquals("no region is its own neighbour", a, b)
                assertTrue("$a → $b both ways", a in LedgerBorderPortalCatalog.neighbours(b))
                assertEquals(LedgerBorderPortalCatalog.portalsBetween(b, a), LedgerBorderPortalCatalog.portalsBetween(a, b))
                assertFalse(LedgerBorderPortalCatalog.portalsBetween(a, b).isEmpty())
            }
        }
        fun neighbours(region: RegionID) = LedgerBorderPortalCatalog.neighbours(region)
        assertEquals(listOf(RegionID.JP_SANYO), neighbours(RegionID.FUKUOKA))
        assertEquals(listOf(RegionID.FUKUOKA, RegionID.JP_KANSAI), neighbours(RegionID.JP_SANYO))
        assertEquals(listOf(RegionID.JP_NAGOYA, RegionID.JP_SANYO, RegionID.JP_HOKURIKU), neighbours(RegionID.JP_KANSAI))
        assertEquals(listOf(RegionID.JP_KANSAI, RegionID.JP_TOKYO), neighbours(RegionID.JP_NAGOYA))
        assertEquals(listOf(RegionID.JP_NAGOYA), neighbours(RegionID.JP_TOKYO))
        assertEquals(listOf(RegionID.JP_KANSAI), neighbours(RegionID.JP_HOKURIKU))
        for (region in listOf(RegionID.TAIWAN, RegionID.HONG_KONG, RegionID.ROVANIEMI)) {
            assertEquals("$region is reached by air only", emptyList<RegionID>(), neighbours(region))
        }
        assertEquals(
            listOf("portal-sanyo-kansai", "portal-tokaido-central", "portal-hokuriku-south"),
            LedgerBorderPortalCatalog.portalsTouching(RegionID.JP_KANSAI).map { it.id },
        )
    }

    @Test
    fun testAPortalsHeadingTurnsRoundTheOtherWay() {
        val portal = LedgerBorderPortalCatalog.portal("portal-tokaido-east")!!
        assertEquals(98, portal.headingLeaving(RegionID.JP_NAGOYA))
        assertEquals(278, portal.headingLeaving(RegionID.JP_TOKYO))
        assertNull(portal.headingLeaving(RegionID.JP_KANSAI))
        assertEquals(RegionID.JP_NAGOYA, portal.regionAcross(RegionID.JP_TOKYO))
        assertNull(portal.regionAcross(RegionID.TAIWAN))
        assertEquals(197, LedgerBorderPortalCatalog.portal("portal-hokuriku-south")!!.headingLeaving(RegionID.JP_HOKURIKU))
    }

    @Test
    fun testAPortalReadsBackWhatItWrote() {
        for (portal in LedgerBorderPortalCatalog.ALL) kit.roundTrip(portal, { it.toJson() }, LedgerBorderPortalSpec::fromJson)
        val portal = LedgerBorderPortalSpec.fromJson(
            MultiRegionLedgerJson.parse(
                """{"id":"portal-test","fromRegion":"jp-kansai","toRegion":"jp-nagoya","latitude":353610561,"longitude":1364133866,""" +
                    """"headingDegrees":95,"systemIDs":["tokaidoshinkansen"],"handoverSpeedLimitKmh":285}""",
            ),
        )
        assertNull("a portal in the open leaves its tunnel out", portal.tunnelSectionID)
        assertEquals(LedgerGeoAnchor.of(353_610_561, 1_364_133_866), portal.position)
    }

    @Test
    fun testAPortalOutOfShapeIsRefused() {
        val anchor = LedgerGeoAnchor.of(350_000_000, 1_360_000_000)!!
        fun make(
            id: String = "p", to: RegionID = RegionID.JP_NAGOYA, heading: Int = 90, systems: List<String> = listOf("tokaidoshinkansen"),
            tunnel: String? = null, kmh: Long = 285,
        ) = LedgerBorderPortalSpec.of(id, RegionID.JP_KANSAI, to, anchor, heading, systems, tunnel, kmh)
        assertNotNull(make())
        assertNull(make(id = ""))
        assertNull("a region is not its own neighbour", make(to = RegionID.JP_KANSAI))
        assertNull(make(heading = 360))
        assertNull(make(heading = -1))
        assertNull(make(systems = emptyList()))
        assertNull(make(systems = listOf("a", "a")))
        assertNull(make(systems = listOf("")))
        assertNull(make(tunnel = ""))
        assertNull(make(kmh = 0))
        assertNull(make(kmh = MULTI_REGION_MAXIMUM_SPEED_KMH + 1))
        val base = """"id":"p","fromRegion":"jp-kansai","headingDegrees":95,"systemIDs":["s"],"handoverSpeedLimitKmh":285"""
        kit.refusesJson("one region", """{$base,"toRegion":"jp-kansai","latitude":0,"longitude":0}""", LedgerBorderPortalSpec::fromJson)
        kit.refusesJson("beyond the pole", """{$base,"toRegion":"jp-tokyo","latitude":900000001,"longitude":0}""", LedgerBorderPortalSpec::fromJson)
        kit.refusesJson("no such region", """{$base,"toRegion":"jp-moon","latitude":0,"longitude":0}""", LedgerBorderPortalSpec::fromJson)
        LedgerBorderPortalSpec.fromJson(MultiRegionLedgerJson.parse("""{$base,"toRegion":"jp-tokyo","latitude":0,"longitude":0}"""))

        assertNotNull(LedgerGeoAnchor.of(-900_000_000, -1_800_000_000))
        assertNull(LedgerGeoAnchor.of(-900_000_001, 0))
        assertNull("180° east is 180° west", LedgerGeoAnchor.of(0, 1_800_000_000))
        assertNull(LedgerGeoAnchor.of(0, -1_800_000_001))
    }

    // The contracts: snapshots

    private fun fullSnapshot(): Snapshot {
        val morning = Snapshot.PeriodMetrics.of(ServicePeriod.MORNING_PEAK, 180, 24_000, 918, 42, Snapshot.DelaySpread.of(180, 12, 3, 1)!!)!!
        val night = Snapshot.PeriodMetrics.of(ServicePeriod.LATE_NIGHT, 900, 3_000, 1000, 0, Snapshot.DelaySpread.EMPTY)!!
        return kit.snapshot(
            RegionID.JP_KANSAI, capturedAt = 86_400 * 3, lines = listOf(kit.line("jr-kyoto-line", morning, night)),
            flows = listOf(kit.flow("portal-tokaido-central", 120_000, 118_500, listOf(Triple(ServicePeriod.OFF_PEAK, 600L, 720L)))),
        )
    }

    @Test
    fun testAnEmptyLedgerHasNothingInIt() {
        val empty = Snapshot.emptyLedgerFor(RegionID.JP_KANSAI)
        assertEquals(RegionID.JP_KANSAI, empty.regionID)
        assertEquals(0, empty.capturedAtSeconds)
        assertEquals(Money.ZERO, empty.dailyRevenue)
        assertEquals(Money.ZERO, empty.dailyOperatingCost)
        assertEquals(0, empty.cityGrowthRate)
        assertEquals(emptyList<Any>(), empty.lineMetrics)
        assertEquals(emptyList<Any>(), empty.portalFlows)
        kit.roundTrip(empty, { it.toJson() }, Snapshot::fromJson)
        assertEquals(
            "everything but the region and its time may be left out", empty,
            Snapshot.fromJson(MultiRegionLedgerJson.parse("""{"regionID":"jp-kansai","capturedAtSeconds":0}""")),
        )
    }

    @Test
    fun testASnapshotReadsBackWhatItWrote() {
        kit.roundTrip(fullSnapshot(), { it.toJson() }, Snapshot::fromJson)
        val sparse = Snapshot.fromJson(
            MultiRegionLedgerJson.parse(
                """{"regionID":"fukuoka","capturedAtSeconds":60,"lineMetrics":[{"lineID":"kuko","periods":[{"period":"offPeak",""" +
                    """"headwaySeconds":300,"seatsPerHour":9000,"onTimePerMille":990}]}],"portalFlows":[{"portalID":"portal-kanmon"}]}""",
            ),
        )
        assertEquals(Snapshot.DelaySpread.EMPTY, sparse.lineMetrics.first().periods.first().delays)
        assertEquals(0, sparse.lineMetrics.first().periods.first().averageDelaySeconds)
        assertEquals(emptyList<Any>(), sparse.portalFlows.first().headways)
        assertEquals(0, sparse.portalFlows.first().inboundPassengers)
    }

    @Test
    fun testASnapshotOutOfShapeIsRefused() {
        val line = fullSnapshot().lineMetrics.first()
        fun make(
            capturedAt: Long = 0, revenue: Long = 0, cost: Long = 0, lines: List<Snapshot.LineMetrics> = emptyList(),
            flows: List<Snapshot.PortalFlow> = emptyList(),
        ) = Snapshot.of(RegionID.JP_KANSAI, capturedAt, Money(revenue), Money(cost), 0, lines, flows)
        assertNotNull(make())
        assertNull(make(capturedAt = -1))
        assertNull(make(revenue = -1))
        assertNull(make(cost = -1))
        assertNull("a line once", make(lines = listOf(line, line)))
        assertNull("a portal once", make(flows = List(2) { kit.flow("p") }))
        assertNull("parts of the day in order", Snapshot.LineMetrics.of("x", line.periods.reversed()))
        assertNull("each once", Snapshot.LineMetrics.of("x", List(2) { line.periods.first() }))
        assertNull(Snapshot.LineMetrics.of("", emptyList()))
        fun period(headway: Long = 60, seats: Long = 1, onTime: Int = 1000, delay: Long = 0) =
            Snapshot.PeriodMetrics.of(ServicePeriod.OFF_PEAK, headway, seats, onTime, delay, Snapshot.DelaySpread.EMPTY)
        assertNotNull(period())
        assertNull(period(onTime = 1001))
        assertNull(period(onTime = -1))
        assertNull(period(headway = -1))
        assertNull(period(seats = -1))
        assertNull(period(delay = -1))
        for (late in 0..3) {
            val counts = List(4) { if (it == late) -1L else 0L }
            assertNull(Snapshot.DelaySpread.of(counts[0], counts[1], counts[2], counts[3]))
        }
        assertNull(Snapshot.PortalFlow.of("p", -1, 0, emptyList()))
        assertNull(Snapshot.PortalFlow.of("p", 0, -1, emptyList()))
        assertNull(Snapshot.PortalFlow.of("", 0, 0, emptyList()))
        assertNull(Snapshot.PortalHeadway.of(ServicePeriod.OFF_PEAK, 0, -1))
        assertNull(Snapshot.PortalHeadway.of(ServicePeriod.OFF_PEAK, -1, 0))
        kit.refusesJson("its time is needed", """{"regionID":"jp-kansai"}""", Snapshot::fromJson)
        kit.refusesJson(
            "a portal twice", """{"regionID":"jp-kansai","capturedAtSeconds":0,"portalFlows":[{"portalID":"a"},{"portalID":"a"}]}""",
            Snapshot::fromJson,
        )
        kit.refusesJson(
            "a share below zero",
            """{"regionID":"jp-kansai","capturedAtSeconds":0,"lineMetrics":[{"lineID":"a","periods":[{"period":"offPeak",""" +
                """"headwaySeconds":60,"seatsPerHour":1,"onTimePerMille":-1}]}]}""",
            Snapshot::fromJson,
        )
    }

    // The contracts: handovers

    private fun contractHandover(
        aboard: PortalHandover.AboardPassengers = PortalHandover.AboardPassengers.EMPTY, throttle: Int? = null, brake: Int? = null,
        speed: Long? = null, token: String? = null,
    ) = PortalHandover.of(
        "portal-sanyo-kansai", RegionID.JP_SANYO, RegionID.JP_KANSAI, PortalHandover.Direction.UP, "Nozomi 2", "nozomi", "n700s", 16, 25_200,
        -15, aboard, token, throttle, brake, speed,
    )

    @Test
    fun testAHandoverReadsBackWhatItWrote() {
        val hubs = listOf(PortalHandover.HubCount.of("shin-osaka", 700)!!, PortalHandover.HubCount.of("kyoto", 300)!!)
        val aboard = PortalHandover.AboardPassengers.of(1_200, hubs)!!
        val driven = contractHandover(aboard, throttle = 0, brake = 3, speed = 240, token = "follow-1")!!
        kit.roundTrip(driven, { it.toJson() }, PortalHandover::fromJson)
        assertTrue(driven.isFollowed)
        val plain = contractHandover()!!
        kit.roundTrip(plain, { it.toJson() }, PortalHandover::fromJson)
        assertFalse(plain.isFollowed)
        assertTrue(plain.crosses(LedgerBorderPortalCatalog.portal("portal-sanyo-kansai")!!))
        assertFalse(plain.crosses(LedgerBorderPortalCatalog.portal("portal-kanmon")!!))
        for (followed in listOf(contractHandover(token = "t"), contractHandover(throttle = 0), contractHandover(brake = 0), contractHandover(speed = 0))) {
            assertTrue(followed!!.isFollowed)
        }
    }

    @Test
    fun testAHandoverMayLeaveOutItsDelayPassengersAndCab() {
        val read = PortalHandover.fromJson(
            MultiRegionLedgerJson.parse(
                """{"portalID":"portal-kanmon","fromRegion":"fukuoka","toRegion":"jp-sanyo","direction":"down","trainNumber":"Mizuho 600",""" +
                    """"serviceTier":"mizuho","rollingStockID":"n700-8000","carCount":8,"crossingTimeSeconds":0}""",
            ),
        )
        assertEquals(0, read.delaySeconds)
        assertEquals(PortalHandover.AboardPassengers.EMPTY, read.aboardPassengers)
        assertNull(read.cameraFollowToken)
        assertNull(read.manualDriveThrottle)
        assertNull(read.brakeStep)
        assertNull(read.speedKmh)
        assertFalse("what is not there is not written", kit.json(read.toJson()).contains("cameraFollowToken"))
    }

    @Test
    fun testAHandoverOutOfShapeIsRefused() {
        assertNull("power and brake together", contractHandover(throttle = 2, brake = 1))
        assertNotNull(contractHandover(throttle = 2, brake = 0))
        assertNull(contractHandover(throttle = -1))
        assertNull(contractHandover(brake = -1))
        assertNull(contractHandover(speed = -1))
        assertNotNull(contractHandover(speed = MULTI_REGION_MAXIMUM_SPEED_KMH))
        assertNull(contractHandover(speed = MULTI_REGION_MAXIMUM_SPEED_KMH + 1))
        assertNull(contractHandover(token = ""))
        val hub = PortalHandover.HubCount.of("kyoto", 10)!!
        assertNotNull(PortalHandover.AboardPassengers.of(10, listOf(hub)))
        assertNull("the hubs hold at most the total", PortalHandover.AboardPassengers.of(9, listOf(hub)))
        assertNull("each hub once", PortalHandover.AboardPassengers.of(20, listOf(hub, hub)))
        assertNull(PortalHandover.AboardPassengers.of(-1, emptyList()))
        val crowd = listOf("a", "b").map { PortalHandover.HubCount.of(it, Long.MAX_VALUE)!! }
        assertNull("hubs that do not fit", PortalHandover.AboardPassengers.of(Long.MAX_VALUE, crowd))
        assertNull(PortalHandover.HubCount.of("", 0))
        assertNull(PortalHandover.HubCount.of("kyoto", -1))
        fun make(portal: String = "p", to: RegionID = RegionID.JP_SANYO, train: String = "1", tier: String = "s", stock: String = "r", cars: Int = 1) =
            PortalHandover.of(
                portal, RegionID.JP_KANSAI, to, PortalHandover.Direction.UP, train, tier, stock, cars, 0, 0, PortalHandover.AboardPassengers.EMPTY,
            )
        assertNotNull(make())
        assertNull(make(to = RegionID.JP_KANSAI))
        assertNull(make(cars = 0))
        assertNull(make(portal = ""))
        assertNull(make(train = ""))
        assertNull(make(tier = ""))
        assertNull(make(stock = ""))
        val base = """"portalID":"p","fromRegion":"fukuoka","toRegion":"jp-sanyo","trainNumber":"1","serviceTier":"s","rollingStockID":"r","carCount":1"""
        kit.refusesJson("no such way", """{$base,"direction":"sideways","crossingTimeSeconds":0}""", PortalHandover::fromJson)
        kit.refusesJson("before second 0", """{$base,"direction":"up","crossingTimeSeconds":-5}""", PortalHandover::fromJson)
    }

    // The same cases put to the compiled Swift engine

    private fun attempt(lines: MutableList<String>, body: () -> List<String>) {
        try {
            lines += body()
        } catch (refused: Ledger.RefusedException) {
            lines += kit.name(refused.failure)
        }
    }

    @Test
    fun seedDrawsAndInterestAreSwifts() {
        val draws = mutableListOf<String>()
        for (seed in listOf(0u, 7u, 20_261_214u, 4_294_967_295u)) {
            val draw = SeedDraw(seed)
            for (key in listOf("", "a", "のぞみ", "portal-injection|p|3|41|count")) {
                draws += "${draw.hash(key)} ${draw.roll(key, 0L..999L)} ${draw.roll(key, 900L..1799L)} ${draw.roll(key, 0..<Long.MAX_VALUE)}"
            }
        }
        assertEquals("16 cd7cf11cca368855da50847cf5f9680b8c42f3f7c92a2d0b8081cb7974fcc5e4", kit.digest(draws))

        val interest = mutableListOf<String>()
        val random = MultiRegionTestKit.Draws(1)
        for (loan in listOf(0, 1, 35_999, 36_000, 36_001, 71_999, 72_000, 360_000_000, 1_500_000_000, Ledger.MAXIMUM_LOAN_OWED.amount)) {
            interest += "${Ledger.dailyLoanInterest(Money(loan)).amount}"
        }
        repeat(2000) {
            val loan = random.next(1L shl 30).let { it shl random.index(20) }
            interest += "$loan ${Ledger.dailyLoanInterest(Money(loan)).amount}"
        }
        assertEquals("2010 e9ede579dc02eef73bf48417fbeb9b4f732794b3e0ddf3217f852fb1da04d0a5", kit.digest(interest))

        val day = mutableListOf<String>()
        for (index in 0L..<2000L) {
            val second = index * 977 - 500_000
            val to = second + random.next(400_000)
            day += "${Ledger.period(GameTime(second)).rawValue} ${Ledger.midnights(GameTime(second), GameTime(to))}"
        }
        assertEquals("2000 fc9ceaee2c36957270721d80a22ab8dc025e54d974d7aeb49f2aba71ec7e97c0", kit.digest(day))
    }

    @Test
    fun injectedTrainsAreSwifts() {
        val lines = mutableListOf<String>()
        val random = MultiRegionTestKit.Draws(2)
        repeat(400) { index ->
            val (record, into, portalID) = kit.randomSnapshot(random)
            val services = List(1 + random.index(3)) {
                val train = listOf("Nozomi", "Hikari", "のぞみ")[random.index(3)]
                val line = "l${random.next(2)}"
                val direction = if (random.next(2) == 0L) PortalHandover.Direction.DOWN else PortalHandover.Direction.UP
                Ledger.BoundaryService.of(portalID, line, train, "nozomi", "n700s", 1 + random.index(16), direction)!!
            }
            val from = random.next(864_000)
            val length = random.next(14_400)
            val seed = random.next(1L shl 31).toUInt()
            lines += "$index ${kit.json(record.toJson())}"
            attempt(lines) { Ledger.injections(record, into, services, from, from + length, seed).map { kit.json(it.toJson()) } }
        }
        assertEquals("13778 14ce0bd1487019ca096ff52edb56142bb505ed44f5212ce0a7f2f5c40b558fad", kit.digest(lines))
    }

    @Test
    fun trainsOnTheLineAreSwifts() {
        val lines = mutableListOf<String>()
        val random = MultiRegionTestKit.Draws(3)
        repeat(400) { index ->
            val record = kit.randomSnapshot(random).first
            val run = 1 + random.next(20_000)
            val now = random.next(864_000)
            val table = Ledger.LineHeadwayTable.of(record.lineMetrics.first(), run)!!
            lines += "$index"
            attempt(lines) { Ledger.materialize(record, GameTime(now), listOf(table)).map { kit.json(it.toJson()) } }
        }
        assertEquals("26107 d5375da5e2704051ce38b8b4dcf5d4decd27491699b1b7fab48849121aee08ef", kit.digest(lines))
    }

    @Test
    fun settlementsAreSwifts() {
        val lines = mutableListOf<String>()
        val random = MultiRegionTestKit.Draws(4)
        repeat(1500) {
            val records = List(1 + random.index(3)) { kit.randomSnapshot(random).first }
            val active = RegionID.entries[random.index(9)]
            val days = random.next(40) - 1
            val from = random.next(400_000)
            val length = random.next(900_000) - 9_000
            val loans = mutableMapOf<RegionID, Money>()
            for (region in RegionID.entries) {
                if (random.next(3) == 0L) loans[region] = Money((random.next(1L shl 30) - 9_000_000) shl random.index(26))
            }
            attempt(lines) {
                val delta = Ledger.settleInactiveRegions(records, active, days, loans)
                listOf(kit.json(delta.toJson()), "${delta.balanceAfter(Money(Long.MAX_VALUE / 2))?.amount ?: -1}")
            }
            attempt(lines) {
                listOf(kit.json(Ledger.settleInactiveRegions(records, active, GameTime(from), GameTime(from + length), loans).toJson()))
            }
        }
        assertEquals("3741 53240619de51074fc4d0b49601d0fa7599099929636cead6cef3ab4fb7b0a4a5", kit.digest(lines))
    }

    @Test
    fun theCatalogAndConstantsAreSwifts() {
        val lines = LedgerBorderPortalCatalog.ALL.map { kit.json(it.toJson()) }.toMutableList()
        for (region in RegionID.entries) {
            val neighbours = LedgerBorderPortalCatalog.neighbours(region).map { it.rawValue }
            val touching = LedgerBorderPortalCatalog.portalsTouching(region).map { it.id }
            lines += "${region.rawValue} ${region.isJapanRegion} ${region.isOpenForGameplay} $neighbours $touching"
            lines += LedgerBorderPortalCatalog.ALL.joinToString(" ") { it.headingLeaving(region)?.toString() ?: "-" }
        }
        for (rule in Portals.STANDARD_RULES) {
            lines += "${rule.portalID} ${rule.downInto.rawValue} ${rule.serviceTiers.joinToString(",")} ${rule.maximumCarCount} " +
                "${rule.externalRevenuePerPassenger.amount} ${rule.turnbackSeconds}"
        }
        lines += listOf(
            Ledger.MINIMUM_HEADWAY_SECONDS, Ledger.MAXIMUM_SECOND, Ledger.MAXIMUM_LOAN_OWED.amount, Ledger.MAXIMUM_INJECTED_DELAY_SECONDS,
            Ledger.MAXIMUM_INJECTION_WINDOW_SECONDS, Ledger.MAXIMUM_ONE_WAY_RUN_SECONDS, Portals.STANDARD_EXTERNAL_REVENUE_PER_PASSENGER.amount,
            Portals.STANDARD_TURNBACK_SECONDS, Portals.STANDARD_MAXIMUM_CAR_COUNT, Portals.MAXIMUM_CROSSING_SECOND,
        ).joinToString(" ")
        for (segment in Ledger.DAY_SEGMENTS) lines += "${segment.startSecond} ${segment.endSecond} ${segment.period.rawValue}"
        for (bucket in Ledger.DELAY_BUCKETS) lines += "${bucket.first} ${bucket.last}"
        assertEquals("40 e6bf1d00b2fb9bf80bc3e2a8bf65f5ec1c6696f3d1e00e1f9fd568baacdfabc3", kit.digest(lines))
    }

    /** Every field of every type, left out and with each of [RAW_VALUES] in its place. */
    @Test
    fun whatIsReadAndWhatIsRefusedAreSwifts() {
        val lines = mutableListOf<String>()
        fun <T> decode(label: String, fromJson: (Any?) -> T, toJson: (T) -> Any?, vararg fields: Pair<String, String>) {
            fun run(parts: List<Pair<String, String>>): String = try {
                kit.json(toJson(fromJson(MultiRegionLedgerJson.parse(parts.joinToString(",", "{", "}") { "\"${it.first}\":${it.second}" }))))
            } catch (_: IllegalArgumentException) {
                "refused"
            }
            lines += "$label ${run(fields.toList())}"
            for ((index, field) in fields.withIndex()) {
                lines += "${field.first} - ${run(fields.filterIndexed { at, _ -> at != index })}"
                for (raw in RAW_VALUES) {
                    lines += "${field.first} $raw ${run(fields.mapIndexed { at, kept -> if (at == index) kept.first to raw else kept })}"
                }
            }
        }
        val spread = """{"withinOneMinute":1,"withinFiveMinutes":2,"withinFifteenMinutes":3,"overFifteenMinutes":4}"""
        val period = """{"period":"offPeak","headwaySeconds":300,"seatsPerHour":9000,"onTimePerMille":990}"""
        decode("anchor", LedgerGeoAnchor::fromJson, { it.toJson() }, "latitude" to "5", "longitude" to "-7")
        decode(
            "portal", LedgerBorderPortalSpec::fromJson, { it.toJson() }, "id" to "\"p/1\"", "fromRegion" to "\"jp-kansai\"", "toRegion" to "\"jp-nagoya\"",
            "latitude" to "1", "longitude" to "2", "headingDegrees" to "95", "systemIDs" to "[\"s\"]", "tunnelSectionID" to "\"t\"",
            "handoverSpeedLimitKmh" to "285",
        )
        decode(
            "spread", Snapshot.DelaySpread::fromJson, { it.toJson() }, "withinOneMinute" to "1", "withinFiveMinutes" to "2",
            "withinFifteenMinutes" to "3", "overFifteenMinutes" to "4",
        )
        decode(
            "period", Snapshot.PeriodMetrics::fromJson, { it.toJson() }, "period" to "\"offPeak\"", "headwaySeconds" to "60", "seatsPerHour" to "1",
            "onTimePerMille" to "990", "averageDelaySeconds" to "3", "delays" to spread,
        )
        decode("line", Snapshot.LineMetrics::fromJson, { it.toJson() }, "lineID" to "\"l\"", "periods" to "[$period]")
        decode(
            "headway", Snapshot.PortalHeadway::fromJson, { it.toJson() }, "period" to "\"offPeak\"", "outboundHeadwaySeconds" to "60",
            "inboundHeadwaySeconds" to "90",
        )
        decode(
            "flow", Snapshot.PortalFlow::fromJson, { it.toJson() }, "portalID" to "\"p\"", "outboundPassengers" to "1", "inboundPassengers" to "2",
            "headways" to """[{"period":"offPeak"}]""",
        )
        decode(
            "snapshot", Snapshot::fromJson, { it.toJson() }, "regionID" to "\"fukuoka\"", "capturedAtSeconds" to "60", "dailyRevenue" to "7",
            "dailyOperatingCost" to "8", "cityGrowthRate" to "-9", "lineMetrics" to """[{"lineID":"l","periods":[$period]}]""",
            "portalFlows" to """[{"portalID":"p"}]""",
        )
        decode("hub", PortalHandover.HubCount::fromJson, { it.toJson() }, "hubID" to "\"kyoto\"", "passengers" to "3")
        decode(
            "aboard", PortalHandover.AboardPassengers::fromJson, { it.toJson() }, "total" to "9", "byHub" to """[{"hubID":"kyoto","passengers":3}]""",
        )
        decode(
            "handover", PortalHandover::fromJson, { it.toJson() }, "portalID" to "\"p\"", "fromRegion" to "\"fukuoka\"", "toRegion" to "\"jp-sanyo\"",
            "direction" to "\"up\"", "trainNumber" to "\"1\"", "serviceTier" to "\"s\"", "rollingStockID" to "\"r\"", "carCount" to "8",
            "crossingTimeSeconds" to "5", "delaySeconds" to "-5", "aboardPassengers" to "{\"total\":4}", "cameraFollowToken" to "\"t\"",
            "manualDriveThrottle" to "0", "brakeStep" to "0", "speedKmh" to "200",
        )
        decode(
            "settlement", Ledger.Settlement::fromJson, { it.toJson() }, "regionID" to "\"jp-kansai\"", "days" to "1", "revenue" to "10",
            "operatingCost" to "4", "loanInterest" to "1", "cityGrowth" to "2", "netCashFlow" to "5",
        )
        decode(
            "delta", Ledger.CompanyLedgerDelta::fromJson, { it.toJson() },
            "settlements" to """[{"regionID":"jp-kansai","days":1,"revenue":10,"operatingCost":4}]""", "revenue" to "10", "operatingCost" to "4",
            "loanInterest" to "0", "netCashFlow" to "6",
        )
        decode(
            "train", Ledger.MaterializedTrain::fromJson, { it.toJson() }, "lineID" to "\"l\"", "direction" to "\"up\"", "departedAtSeconds" to "0",
            "progressPerMille" to "1000",
        )
        decode(
            "key", Portals.CrossingKey::fromJson, { it.toJson() }, "portalID" to "\"p\"", "trainNumber" to "\"1\"",
            "crossingTimeSeconds" to "5",
        )
        decode(
            "engine", Portals::fromJson, { it.toJson() }, "queued" to "[]",
            "seen" to """[{"portalID":"a","trainNumber":"1","crossingTimeSeconds":10}]""", "forgottenBeforeSeconds" to "10",
        )
        assertEquals("1186 5dc512079f81e672d1bb89b0785de62b8f3f843d6b6eba3105026bf3d3b38f2f", kit.digest(lines))
    }

    @Test
    fun numbersAndTextsAreReadAndWrittenAsSwift() {
        // Printed by Swift's JSONDecoder for an Int64.
        val read = mapOf(
            "1" to 1L, "1.0" to 1L, "1e1" to 10L, "10e-1" to 1L, "0.1e1" to 1L, "-0" to 0L, "-0.0" to 0L, "1E+2" to 100L,
            "9223372036854775807" to Long.MAX_VALUE, "9007199254740993.0" to 9_007_199_254_740_993, "1e18" to 1_000_000_000_000_000_000,
        )
        for ((text, number) in read) assertEquals(text, number, MultiRegionLedgerJson.long(MultiRegionLedgerJson.parse(text)))
        for (text in listOf("1.5", "01", "1.", "9223372036854775808", "1e400", "1e999999999", "true", "\"1\"", "null")) {
            kit.refusesJson(text, text, MultiRegionLedgerJson::long)
        }
        // Printed by Swift's JSONEncoder.
        assertEquals(
            "[\"a\\/b\\\"\\\\\\b\\f\\n\\r\\t\\u0001\u007f\u2028é日\"]", kit.json(listOf("a/b\"\\\b\u000C\n\r\t\u0001\u007f\u2028é日")),
        )
    }

    // Held to iOS

    @Test
    fun wholeNumbersOnly() = kit.assertWholeNumbersOnly("MultiRegionLedgerEngine.kt")

    /** Every iOS test but the tunnel's, whose engine is not ported here, has one of its name in these two classes. */
    @Test
    fun everyIosTestOfThesePartsIsHere() {
        val engines = kit.swift("Tests/GameCoreTests/MultiRegionEngineTests.swift")
        val (ported, tunnel) = engines.split("// MARK: The tunnel").also { assertEquals(2, it.size) }
        val names = { code: String -> Regex("""func (test\w+)\(\)""").findAll(code).map { it.groupValues[1] }.toList() }
        val contracts = names(kit.swift("Tests/GameCoreTests/MultiRegionContractsTests.swift"))
        assertEquals(listOf(32, 14, 10), listOf(names(ported).size, contracts.size, names(tunnel).size))
        val here = listOf(MultiRegionLedgerEngineTest::class.java, MultiRegionPortalHandoverEngineTest::class.java)
            .flatMap { it.declaredMethods.toList() }.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptyList<String>(), (names(ported) + contracts).filter { it !in here })
        assertEquals("no test under an iOS name that iOS does not have", here.filter { it.startsWith("test") }.toSet(), (names(ported) + contracts).toSet())
    }

    @Test
    fun theRegionsAreTheMapsRegions() {
        assertEquals(Map3DCorridorRegion.entries.map { it.rawValue to it.isJapanRegion }, RegionID.entries.map { it.rawValue to it.isJapanRegion })
    }

    /**
     * The SHA-256 of the Swift code this was ported from, without its comments and white space. When one is not
     * the same, iOS has changed: carry the change over first, print the cases above from Swift again, and only
     * then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        val operations = kit.swift("Sources/GameCore/Economy/Operations.swift")
        fun function(code: String, start: String, end: String = "\n    }\n"): String {
            assertTrue(start, code.contains(start))
            return code.substringAfter(start).substringBefore(end)
        }
        val locks = mapOf(
            "MultiRegionLedgerEngine.swift" to kit.codeLock(kit.swift("Sources/GameCore/World/MultiRegionLedgerEngine.swift")),
            "MultiRegionContracts.swift" to kit.codeLock(kit.swift("Sources/GameCore/World/MultiRegionContracts.swift")),
            "MultiRegionContractsTests.swift" to kit.codeLock(kit.swift("Tests/GameCoreTests/MultiRegionContractsTests.swift")),
            "SeedDraw" to kit.codeLock(function(kit.swift("Sources/GameCore/Passenger/DemandEvents.swift"), "struct SeedDraw {", "\n}\n")),
            "dailyLoanInterest" to kit.codeLock(function(operations, "static func dailyLoanInterest(")),
            "roundedDollars" to kit.codeLock(function(operations, "static func roundedDollars(")),
        )
        assertEquals(
            mapOf(
                "MultiRegionLedgerEngine.swift" to "0a40e116da0a1d57cff85e76020e344304d5abc33a9a93cea2c4b44436e34ac9",
                "MultiRegionContracts.swift" to "4769edef2f7aba42a0c3335d11ffaef0e4415c76156fd5aec955d18a7d7ecdf3",
                "MultiRegionContractsTests.swift" to "850a0e599636522f2ba10b9ed767120c1ab17fa0d503588790a4809e0d57b123",
                "SeedDraw" to "122983debd4c2a537cd0544dc0b0d529f499278ed3e9bd16289ead21c560af26",
                "dailyLoanInterest" to "2b20ef91e7146b3551d1d9b738769a692d7f2b89a2e778757abf045c8fbdb770",
                "roundedDollars" to "877405427dd95f9207572583ffabe785751ff578840c2318d4fee7eccf4bc01b",
            ),
            locks,
        )
        val accounts = kit.swift("Sources/GameCore/Economy/Accounts.swift")
        assertTrue(accounts.contains("static let interestBasisPoints: Int64 = ${Ledger.INTEREST_BASIS_POINTS}\n"))
        assertTrue(accounts.contains("static let interestYearDays: Int64 = ${Ledger.INTEREST_YEAR_DAYS}\n"))
        val curve = kit.swift("Sources/GameCore/Railway/LimitedRunningCurve.swift")
        assertTrue(curve.contains("static let maximumSpeed: Int64 = $MULTI_REGION_MAXIMUM_SPEED_KMH\n"))
    }

    private companion object {
        val RAW_VALUES = listOf(
            "null", "-1", "0", "1.5", "1e1", "10.0", "01", "\"x\"", "\"\"", "[]", "{}", "true", "2000000000", "9223372036854775808",
        )
    }
}
