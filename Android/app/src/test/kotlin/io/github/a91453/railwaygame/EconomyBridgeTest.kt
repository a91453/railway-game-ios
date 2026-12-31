package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2475: the JSON of `Sources/GameCoreC/EconomyWriteBridge.swift` read into Kotlin. The samples under `economy/`
 * are what GameCore says of three committed saves and a new company; `EconomyWriteBridgeTests` (Swift) holds them to it
 * byte for byte, so a field renamed on either side fails one of the two.
 */
class EconomyBridgeTest {
    private fun sample(name: String): ByteArray = requireNotNull(javaClass.getResourceAsStream("/economy/$name.json")) { name }.use { it.readBytes() }

    private fun books(save: String): EconomyDetail = requireNotNull(EconomyDetail.parse(sample("books-$save"))) { save }

    /** The save's own world; before version 76 its money counts three times as much. */
    private fun world(save: String): JsonValue.Object =
        MiniJson.parseObject(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$save.json").readBytes())!!.obj("world")!!

    private fun scale(save: String): Long = if (save.substring(1).substringBefore('-').toInt() < 76) 3L else 1L

    // Reading the books

    /** GameCore's reading beside this app's own port of the accounts, on the same save. */
    @Test fun theBooksAreTheSavesOwn() {
        for (save in SAVES) {
            val told = books(save)
            val world = world(save)
            val accounts = CompanyAccounts.fromJson(world.obj("accounts")!!, scale(save))
            assertEquals(save, world.obj("clock")!!.long("now"), told.clockSeconds)
            assertEquals(save, FinanceHistory.floorDay(told.clockSeconds), told.day)
            assertEquals(save, world.obj("economy")!!.long("balance")!! * scale(save), told.cash.amount)
            assertFalse(save, told.unlimitedFunds)
            assertEquals(save, accounts.mode, told.mode)

            assertEquals(save, accounts.loan, told.loan.owed)
            assertEquals(save, CompanyAccounts.LOAN_STEP, told.loan.step)
            assertEquals(save, CompanyAccounts.MAXIMUM_LOAN, told.loan.maximum)
            assertEquals(save, CompanyAccounts.INTEREST_BASIS_POINTS, told.loan.rateBasisPoints)
            assertEquals(save, CompanyAccounts.INTEREST_YEAR_DAYS, told.loan.yearDays)

            assertEquals(save, accounts.fareRules != null, told.faresAreSet)
            assertEquals(save, accounts.effectiveFareRules, told.fares)
            assertEquals(save, accounts.fareBaseline, told.fareBaseline)
            assertEquals(save, accounts.dayPass, told.dayPass.price)
            assertEquals(save, accounts.pending.fareRevenue, told.pendingFareRevenue)
            assertEquals(save, accounts.pending.fareTrips, told.pendingFareTrips)

            for (period in FinancePeriod.entries) assertEquals("$save $period", accounts.report(period, told.day), told.reports[period])
            assertEquals(save, accounts.entries.map { it.copy(crowding = null) }, told.ledger)

            assertEquals(save, accounts.nextTermLoanID, accounts.termLoans.size + 1L)
            assertEquals(save, accounts.termLoans.sortedWith(compareBy({ it.dueDay }, { it.id })), told.contracts.map { it.loan })
            for (contract in told.contracts) {
                assertEquals(save, contract.loan.dueDay, contract.dueDay)
                assertEquals(save, TermLoansEngine.repaymentQuote(contract.loan, told.day), contract.repayment)
                assertEquals(save, maxOf(0L, contract.repayment.total - told.cash.amount), contract.shortfall.amount)
            }
            assertEquals(save, accounts.termLoans.fold(0L) { sum, loan -> sum + loan.total }, told.credit.outstanding)
            assertEquals(save, LoanQuoteGuard.TERM_LOAN_SLOTS - accounts.termLoans.size, told.credit.freeSlots)
        }
        assertEquals("a loan, a full ledger, a day pass and two contracts are among them", listOf(true, true, true, true), listOf(
            books(CLOSED_YEAR).loan.owed > Money.ZERO, books(CLOSED_YEAR).ledger.size == CompanyAccounts.KEPT_ENTRIES,
            books(DAY_PASS).dayPass.price != null, books(TERM_LOANS).contracts.size == 2,
        ))
    }

    /** What the panel shows becomes the snapshots `LoanQuoteGuard` checks, and they are current against the same books. */
    @Test fun whatIsShownIsWhatIsHandedBack() {
        val books = books(TERM_LOANS)
        val step = books.loanStepQuote!!
        assertEquals(LoanStepQuoteSnapshot(books.day, LoanQuoteGuard.LOAN_STEP, books.loan.next!!.dailyInterest, books.loan.owed.amount), step)
        val board = books.termLoanBoard
        assertEquals(books.credit.outstanding, board.totalDue)
        for ((contract, listed) in books.contracts.zip(board.contracts)) {
            val shown = LoanQuoteGuard.termLoanRepaymentSnapshot(books.day, contract.loan.id, board)!!
            assertEquals(contract.repayment.total, shown.total)
            assertEquals(contract.shortfall == Money.ZERO, listed.canRepay)
        }
        assertNull("none is shown when none can be borrowed", books.copy(loan = books.loan.copy(next = null)).loanStepQuote)

        val offers = TermLoanOffers.parse(sample("offers"))!!
        assertEquals(10 * LoanQuoteGuard.LOAN_STEP, offers.principal)
        assertEquals(LoanQuoteGuard.YEAR_CHOICES.toList(), offers.quotes.map { it.years })
        assertEquals(1L, offers.contractId)
        assertNull(offers.blocked)
        for (quote in offers.quotes) {
            assertEquals(TermLoansEngine.termLoanRate(quote.years), quote.rate)
            assertEquals(TermLoansEngine.termLoanInterest(quote.principal, quote.rate, quote.years), quote.interest)
            assertEquals(TermLoansEngine.dayPlusYears(offers.day, quote.years), quote.dueDay)
            val shown = offers.snapshot(quote.years)!!
            val board = TermLoanBoardSnapshot(emptyList(), offers.credit, offers.blocked)
            val check = LoanQuoteGuard.validateTermLoanQuote(shown, offers.day, offers.unlimitedFunds, board) { _, years -> offers.quotes.first { it.years == years } }
            assertTrue("${quote.years}", check.isCurrent)
        }
        assertNull(offers.snapshot(0))
        assertNull(offers.snapshot(11))

        val none = TermLoanOffers.parse(sample("offers-none"))!!
        assertEquals(Long.MAX_VALUE, none.principal)
        assertTrue(none.quotes.isEmpty())
    }

    @Test fun theBanksReasonsAreTold() {
        for ((said, reason) in listOf("freePlay" to TermLoanBlocked.FREE_PLAY, "full" to TermLoanBlocked.FULL, "noCredit" to TermLoanBlocked.NO_CREDIT)) {
            val text = sample("offers").decodeToString()
            assertTrue("\"termLoanBlocked\":null" in text)
            assertEquals(reason, TermLoanOffers.parse(text.replace("\"termLoanBlocked\":null", "\"termLoanBlocked\":\"$said\"").encodeToByteArray())!!.blocked)
        }
    }

    // What does not read

    @Test fun whateverIsNotTheWholeOfItIsNull() {
        for (broken in listOf(null, ByteArray(0), "[]".encodeToByteArray(), "{}".encodeToByteArray(), "{\"schema\":1}".encodeToByteArray())) {
            assertNull(EconomyDetail.parse(broken))
            assertNull(TermLoanOffers.parse(broken))
        }
        for ((name, parse) in listOf<Pair<String, (ByteArray) -> Any?>>("books-$TERM_LOANS" to EconomyDetail::parse, "offers" to TermLoanOffers::parse)) {
            val text = sample(name).decodeToString()
            assertNotNull(parse(text.encodeToByteArray()))
            assertNull("cut short", parse(text.dropLast(text.length / 3).encodeToByteArray()))
            for ((from, to) in listOf("\"schema\":1" to "\"schema\":2", "\"termLoanBlocked\":null" to "\"termLoanBlocked\":\"later\"")) {
                assertTrue("$name has no $from", from in text)
                assertNull("$name: $to", parse(text.replaceFirst(from, to).encodeToByteArray()))
            }
            // Every member read is needed, whichever is left out. The books' contract number is the offers' to read.
            val unread = if (name == "offers") setOf("termLoanBlocked") else setOf("termLoanBlocked", "nextTermLoanId")
            for (key in MiniJson.parseObject(text)!!.members.keys - unread) {
                assertNull("$name without $key", parse(text.replaceFirst("\"$key\":", "\"$key?\":").encodeToByteArray()))
            }
        }
    }

    // The commands

    @Test fun answersAreTheStatusesOfTheInterface() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        for ((name, answer) in listOf(
            "OK" to EconomyAnswer.DONE, "INSUFFICIENT_FUNDS" to EconomyAnswer.INSUFFICIENT_FUNDS, "INVALID_TARGET" to EconomyAnswer.GONE,
            "STALE_QUOTE" to EconomyAnswer.STALE_QUOTE, "INVALID_AMOUNT" to EconomyAnswer.INVALID_AMOUNT,
            "NEEDS_MANAGEMENT" to EconomyAnswer.NEEDS_MANAGEMENT, "NEEDS_LIMITED_FUNDS" to EconomyAnswer.NEEDS_LIMITED_FUNDS, "FAILED" to EconomyAnswer.FAILED,
        )) {
            val status = Regex("#define RG_STATUS_$name\\s+\\(?(-?\\d+)\\)?").find(header)!!.groupValues[1].toInt()
            assertEquals(name, status, answer.status)
            assertEquals(name, answer, EconomyAnswer.of(status))
        }
        assertEquals(EconomyAnswer.entries.size, EconomyAnswer.entries.map { it.status }.toSet().size)
        assertEquals("a status not known here did nothing", EconomyAnswer.FAILED, EconomyAnswer.of(99))
    }

    @Test fun fareStepsArePackedAsTheInterfaceTakesThem() {
        val bands = listOf(FareBand(0, 5_000, Money(1_500)), FareBand(5_000, null, Money(2_000)))
        assertArrayEquals(longArrayOf(0, 5_000, 1_500, 5_000, -1, 2_000), EconomyBridge.packed(bands))
        assertArrayEquals(LongArray(0), EconomyBridge.packed(emptyList()))
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        assertTrue(Regex("#define RG_FARE_BAND_STRIDE ${GameCoreNative.FARE_BAND_STRIDE}\\b").containsMatchIn(header))
        assertTrue("#define RG_FARE_BAND_OPEN_END (${GameCoreNative.FARE_BAND_OPEN_END})" in header)
    }

    /** The bridge is plain Kotlin: no screen, no Android. */
    @Test fun theBridgeKnowsNothingOfAndroid() {
        val source = StringsAndWiringTestSources.source("EconomyBridge.kt")
        assertFalse(Regex("""\bandroidx?\.""").containsMatchIn(source))
    }

    private companion object {
        const val CLOSED_YEAR = "v16-assets-closed-year"
        const val DAY_PASS = "v68-day-pass"
        const val TERM_LOANS = "v93-term-loans"
        val SAVES = listOf(CLOSED_YEAR, DAY_PASS, TERM_LOANS)
    }
}
