package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.MisbuildRefundLedger.Entry
import io.github.a91453.railwaygame.MisbuildRefundLedger.Kind
import io.github.a91453.railwaygame.MisbuildRefundLedger.TrackPart
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2134: [MisbuildRefundLedger] and [MisbuildRefundEngine] against
 * GameCore's `Economy/MisbuildRefundLedger.swift`: the values worked out by
 * hand in `Tests/GameCoreTests/WorldRuleModifiersTests.swift` (track of 72,000,
 * a station of 720,000, a house of 17,433,600 cents), and the names, the bound
 * and the messages read from the Swift sources.
 */
class MisbuildRefundLedgerEngineTest {
    private val swift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/MisbuildRefundLedger.swift").readText()
    }

    private val forgiving = WorldRuleModifiers.FORGIVING_BUILDER
    private val trackPrice = Money(72_000L)
    private val stationPrice = Money(720_000L)

    private fun pay(
        ledger: MisbuildRefundLedger, kind: Kind, owner: Long, paid: Money, now: Long = 0L,
        rules: WorldRuleModifiers = forgiving, unlimitedFunds: Boolean = false,
    ) = MisbuildRefundEngine.recordPayment(ledger, rules, kind, owner, paid, now, unlimitedFunds)

    /** Track edge 1 and station 1, paid for at second 0. */
    private fun built(rules: WorldRuleModifiers = forgiving) =
        pay(pay(MisbuildRefundLedger(), Kind.TRACK, 1L, trackPrice, rules = rules), Kind.STATION, 1L, stationPrice, rules = rules)

    private fun demolish(
        ledger: MisbuildRefundLedger, kind: Kind, owner: Long, now: Long, bookValue: Money,
        managed: Boolean = true, rules: WorldRuleModifiers = forgiving, unlimitedFunds: Boolean = false,
    ) = MisbuildRefundEngine.demolish(ledger, rules, kind, owner, now, bookValue, managed, unlimitedFunds)

    private fun problem(vararg entries: Entry, now: Long = 0L, exists: Boolean = true) =
        MisbuildRefundEngine.problem(MisbuildRefundLedger(entries.toList()), now) { _, _ -> exists }

    // region The Swift source

    @Test
    fun namesAndBoundsAreThoseOfTheSwiftSources() {
        val kinds = Regex("""^        case (\w+)$""", RegexOption.MULTILINE)
            .findAll(swift.substringBefore("var assetKind")).map { it.groupValues[1] }.toList()
        assertEquals(kinds, Kind.entries.map { it.rawValue })

        val assets = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/Assets.swift").readText()
        val operations = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/Operations.swift").readText()
        assertTrue(assets.contains("static let maximumAssetCost: Int64 = GameWorld.maximumAccrued\n"))
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50\n"))
        assertEquals(1L shl 50, MisbuildRefundLedger.MAXIMUM_ASSET_COST)
    }

    @Test
    fun problemsAreSaidAsInTheSwiftSource() {
        val limit = Money(MisbuildRefundLedger.MAXIMUM_ASSET_COST)
        val said = listOf(
            problem(Entry(Kind.TRACK, 1L, 1L, trackPrice)),
            problem(Entry(Kind.TRACK, 1L, 0L, limit), Entry(Kind.TRACK, 2L, 0L, Money(1L))),
        )
        for (message in said) assertTrue("$message", swift.contains("return \"$message\""))
        assertTrue(swift.contains("return \"A payment that may be refunded names a \\(entry.kind.rawValue) that does not exist.\""))
        assertEquals(
            "A payment that may be refunded names a station that does not exist.",
            problem(Entry(Kind.STATION, 99L, 0L, stationPrice), exists = false),
        )
    }

    // endregion

    // region Remembering

    @Test
    fun paymentsAreRememberedInTheOrderPaid() {
        assertEquals(
            listOf(Entry(Kind.TRACK, 1L, 0L, trackPrice), Entry(Kind.STATION, 1L, 0L, stationPrice)),
            built().entries,
        )
    }

    @Test
    fun nothingIsRememberedWithNoWindowNoPaymentOrUnlimitedFunds() {
        val empty = MisbuildRefundLedger()
        assertTrue(empty.isEmpty)
        assertEquals(empty, built(rules = WorldRuleModifiers.STANDARD))
        assertEquals(empty, pay(empty, Kind.TRACK, 1L, Money.ZERO))
        assertEquals(empty, pay(empty, Kind.TRACK, 1L, Money(-1L)))
        assertEquals(empty, pay(empty, Kind.TRACK, 1L, trackPrice, unlimitedFunds = true))
    }

    @Test
    fun aNewPaymentForgetsTheClosedOnes() {
        assertEquals(3, pay(built(), Kind.BUILDING, 1L, Money(5L), now = 60L).entries.size)
        assertEquals(listOf(Kind.BUILDING), pay(built(), Kind.BUILDING, 1L, Money(5L), now = 61L).entries.map { it.kind })
    }

    @Test
    fun paymentsTogetherStopAtTheMostTheAssetsMayCost() {
        val limit = MisbuildRefundLedger.MAXIMUM_ASSET_COST
        val nearly = MisbuildRefundLedger().record(Kind.TRACK, 1L, Money(limit - 10L), now = 0L)
        val full = nearly.record(Kind.TRACK, 2L, Money(25L), now = 0L)
        assertEquals("only the room left is kept", listOf(Money(limit - 10L), Money(10L)), full.entries.map { it.paid })
        assertEquals(full, full.record(Kind.TRACK, 3L, Money(1L), now = 0L))
        assertNull(MisbuildRefundEngine.problem(full, 0L) { _, _ -> true })
    }

    // endregion

    // region The window

    @Test
    fun theLastSecondOfTheWindowStillCounts() {
        val ledger = built()
        assertEquals(trackPrice, ledger.paid(Kind.TRACK, 1L, now = 0L, window = 60L))
        assertEquals(trackPrice, ledger.paid(Kind.TRACK, 1L, now = 60L, window = 60L))
        assertNull(ledger.paid(Kind.TRACK, 1L, now = 61L, window = 60L))
        assertNull("no window", ledger.paid(Kind.TRACK, 1L, now = 0L, window = 0L))
        assertNull("paid after now", ledger.paid(Kind.TRACK, 1L, now = -1L, window = 60L))
        assertNull("another edge", ledger.paid(Kind.TRACK, 2L, now = 0L, window = 60L))
        assertNull("another kind", ledger.paid(Kind.BUILDING, 1L, now = 0L, window = 60L))
    }

    @Test
    fun anAgePastALongIsNotWithinTheWindow() {
        val ledger = MisbuildRefundLedger(listOf(Entry(Kind.TRACK, 1L, Long.MIN_VALUE, trackPrice)))
        assertNull(ledger.paid(Kind.TRACK, 1L, now = Long.MAX_VALUE, window = 60L))
        assertNull(ledger.paid(Kind.TRACK, 1L, now = 0L, window = Long.MAX_VALUE))
        val later = MisbuildRefundLedger(listOf(Entry(Kind.TRACK, 1L, Long.MAX_VALUE, trackPrice)))
        assertNull(later.paid(Kind.TRACK, 1L, now = Long.MIN_VALUE, window = 60L))
    }

    @Test
    fun paymentsForOneOwnerAddUpWhileEachIsWithinTheWindow() {
        val lengthened = pay(built(), Kind.TRACK, 1L, Money(9_000L), now = 30L)
        assertEquals(Money(81_000L), lengthened.paid(Kind.TRACK, 1L, now = 60L, window = 60L))
        assertEquals(Money(9_000L), lengthened.paid(Kind.TRACK, 1L, now = 61L, window = 60L))
        assertEquals(Money(6_750L), MisbuildRefundEngine.refund(lengthened, forgiving, Kind.TRACK, 1L, now = 90L))
        assertNull(MisbuildRefundEngine.refund(lengthened, forgiving, Kind.TRACK, 1L, now = 91L))
    }

    @Test
    fun pruningForgetsWhatTheWindowHasClosedOn() {
        assertEquals(built(), built().prune(now = 60L, window = 60L))
        assertTrue(built().prune(now = 61L, window = 60L).isEmpty)
        // Turning the refund off forgets the payments, and on again brings none back.
        assertTrue(built().prune(now = 0L, window = WorldRuleModifiers.STANDARD.misbuildRefundWindowSeconds).isEmpty)
        assertTrue(MisbuildRefundLedger().prune(now = 0L, window = 60L).isEmpty)
    }

    // endregion

    // region Demolishing

    @Test
    fun demolishingWithinTheWindowGivesThreeQuartersBackOnce() {
        val track = demolish(built(), Kind.TRACK, 1L, now = 60L, bookValue = trackPrice)
        assertEquals(Money(54_000L), track.refund)
        assertEquals(Money(54_000L), track.cashReceived)
        val station = demolish(track.ledger, Kind.STATION, 1L, now = 60L, bookValue = stationPrice)
        assertEquals(Money(540_000L), station.refund)
        assertTrue(station.ledger.isEmpty)

        // A quarter is lost; the rest came back as a sale does.
        val proceeds = track.saleProceeds + station.saleProceeds
        assertEquals(Money(594_000L), proceeds)
        assertEquals(Money(-198_000L), proceeds - (track.saleBookValue + station.saleBookValue))
        assertEquals(Money.ZERO, track.writeOff + station.writeOff)

        assertEquals("once", Money.ZERO, demolish(track.ledger, Kind.TRACK, 1L, now = 60L, bookValue = trackPrice).refund)
    }

    @Test
    fun afterTheWindowTheBookValueIsWrittenOff() {
        val gone = demolish(built(), Kind.STATION, 1L, now = 61L, bookValue = stationPrice)
        assertEquals(
            MisbuildDemolition(
                ledger = built().forget(Kind.STATION, 1L), refund = Money.ZERO, cashReceived = Money.ZERO,
                saleProceeds = Money.ZERO, saleBookValue = Money.ZERO, writeOff = stationPrice,
            ),
            gone,
        )
    }

    @Test
    fun aRefundOfNothingIsAWriteOff() {
        val nothingBack = forgiving.copy(misbuildRefundPermille = 0L)
        val gone = demolish(built(), Kind.TRACK, 1L, now = 0L, bookValue = trackPrice, rules = nothingBack)
        assertEquals(Money.ZERO, gone.refund)
        assertEquals(trackPrice, gone.writeOff)
        assertEquals(listOf(Kind.STATION), gone.ledger.entries.map { it.kind })
    }

    @Test
    fun aBuildingDemolishedAtOnceGivesItsShareBack() {
        val price = Money(17_433_600L)
        val ledger = pay(MisbuildRefundLedger(), Kind.BUILDING, 1L, price)
        assertEquals(Money(13_075_200L), demolish(ledger, Kind.BUILDING, 1L, now = 0L, bookValue = price).cashReceived)
        // Sold instead, it gives no refund besides.
        assertTrue(ledger.forget(Kind.BUILDING, 1L).isEmpty)
    }

    @Test
    fun freePlayIsPaidBackTooAndBooksNothing() {
        val gone = demolish(built(), Kind.TRACK, 1L, now = 0L, bookValue = trackPrice, managed = false)
        assertEquals(Money(54_000L), gone.cashReceived)
        assertEquals(listOf(Money.ZERO, Money.ZERO, Money.ZERO), listOf(gone.saleProceeds, gone.saleBookValue, gone.writeOff))
        val late = demolish(built(), Kind.TRACK, 1L, now = 61L, bookValue = trackPrice, managed = false)
        assertEquals(listOf(Money.ZERO, Money.ZERO), listOf(late.cashReceived, late.writeOff))
    }

    @Test
    fun unlimitedFundsTurnedOnLaterReceiveNoCash() {
        val gone = demolish(built(), Kind.TRACK, 1L, now = 0L, bookValue = trackPrice, unlimitedFunds = true)
        assertEquals(Money.ZERO, gone.cashReceived)
        assertEquals("booked as in Swift", Money(54_000L), gone.saleProceeds)
    }

    // endregion

    // region Split track

    @Test
    fun aSplitEdgesPartsShareItsPayment() {
        // 8,192 units split at 2,048: a quarter and three quarters.
        val split = built().splitTrack(1L, TrackPart(2L, 2_048L), TrackPart(3L, 6_144L))
        assertEquals(
            listOf(
                Entry(Kind.TRACK, 2L, 0L, Money(18_000L)), Entry(Kind.TRACK, 3L, 0L, Money(54_000L)),
                Entry(Kind.STATION, 1L, 0L, stationPrice),
            ),
            split.entries,
        )
        assertEquals(Money(13_500L), MisbuildRefundEngine.refund(split, forgiving, Kind.TRACK, 2L, now = 0L))
        assertEquals(Money(40_500L), MisbuildRefundEngine.refund(split, forgiving, Kind.TRACK, 3L, now = 0L))
    }

    @Test
    fun aSplitRoundsDownForTheFirstAndDropsAPartOfNothing() {
        val cent = MisbuildRefundLedger(listOf(Entry(Kind.TRACK, 1L, 0L, Money(1L))))
        assertEquals(
            listOf(Entry(Kind.TRACK, 3L, 0L, Money(1L))),
            cent.splitTrack(1L, TrackPart(2L, 1L), TrackPart(3L, 1L)).entries,
        )
        val odd = MisbuildRefundLedger(listOf(Entry(Kind.TRACK, 1L, 7L, Money(100L))))
        val parts = odd.splitTrack(1L, TrackPart(2L, 1L), TrackPart(3L, 2L)).entries
        assertEquals(listOf(Money(33L), Money(67L)), parts.map { it.paid })
        assertEquals("the time of the whole", listOf(7L, 7L), parts.map { it.paidAt })
        // Another edge's split, and a station of the same number, change nothing.
        assertEquals(built(), built().splitTrack(9L, TrackPart(2L, 1L), TrackPart(3L, 1L)))
    }

    // endregion

    // region Validation and JSON

    @Test
    fun paymentsThatCannotBeAreRefused() {
        val track = Entry(Kind.TRACK, 1L, 0L, trackPrice)
        val listed = "Payments that may be refunded are listed in the order paid, none after now, each of an amount within bounds."
        assertNull(problem())
        assertNull(problem(track))
        assertEquals("after now", listed, problem(track.copy(paidAt = 1L)))
        assertEquals("nothing paid", listed, problem(track.copy(paid = Money.ZERO)))
        assertEquals("less than nothing", listed, problem(track.copy(paid = Money(-5L))))
        assertEquals("too much", listed, problem(track.copy(paid = Money(MisbuildRefundLedger.MAXIMUM_ASSET_COST + 1L))))
        assertEquals("out of order", listed, problem(track.copy(paidAt = 5L), track, now = 9L))
        assertEquals("A payment that may be refunded names a track that does not exist.", problem(track, exists = false))
        assertEquals(
            "The payments that may be refunded are out of range.",
            problem(track.copy(paid = Money(MisbuildRefundLedger.MAXIMUM_ASSET_COST)), track.copy(paid = Money(1L))),
        )
    }

    @Test
    fun theLedgerIsWrittenAsAListAndReadBack() {
        val json = """[{"kind":"track","owner":1,"paid":72000,"paidAt":0},{"kind":"station","owner":1,"paid":720000,"paidAt":0}]"""
        assertEquals(json, MultiRegionJson.encode(built()))
        assertEquals(built(), MisbuildRefundLedger.fromJson(MultiRegionJson.parse(json)))
        assertTrue(MisbuildRefundLedger.fromJson(MultiRegionJson.parse("[]")).isEmpty)
        for (bad in listOf("{}", """[{"kind":"bridge","owner":1,"paid":1,"paidAt":0}]""", """[{"kind":"track","owner":1,"paid":1}]""")) {
            assertThrows(bad, MultiRegionDecodingException::class.java) { MisbuildRefundLedger.fromJson(MultiRegionJson.parse(bad)) }
        }
    }

    // endregion
}
