package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2134: [TermLoansEngine] against GameCore's `Economy/TermLoans.swift`:
 * the values worked out by hand in `Tests/GameCoreTests/TermLoanTests.swift`
 * and `LoanUnlimitedFundsTests.swift`, and the constants and the messages read
 * from the Swift sources. Amounts are in cents.
 */
class TermLoansEngineTest {
    private val swift: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/TermLoans.swift").readText()
    }

    private val step = TermLoansEngine.LOAN_STEP
    private val daySeconds = 86_400L

    /** NT$20,000,000 and nothing else: the company is worth its cash. */
    private fun company(balance: Long = 2_000_000_000L, managed: Boolean = true) =
        TermLoanBook(managed = managed, balance = balance, equity = balance)

    private fun <T> granted(result: TermLoanResult<T>): T = when (result) {
        is TermLoanResult.Granted -> result.value
        is TermLoanResult.Refused -> throw AssertionError("Refused: ${result.reason}")
    }

    private fun refusal(result: TermLoanResult<*>): TermLoanRefusal? = (result as? TermLoanResult.Refused)?.reason

    private fun TermLoanBook.signed(principal: Long, years: Long) = granted(TermLoansEngine.take(this, principal, years)).book

    private fun swiftNumber(name: String): Long =
        Regex("""static let $name(?:: Int64)? = ([\d_]+)\n""").find(swift)!!.groupValues[1].replace("_", "").toLong()

    // region The Swift source

    @Test
    fun constantsAreThoseOfTheSwiftSources() {
        assertEquals(swiftNumber("termLoanSlots"), TermLoansEngine.TERM_LOAN_SLOTS.toLong())
        assertEquals(swiftNumber("longestTermLoan"), TermLoansEngine.LONGEST_TERM_LOAN)
        assertEquals(swiftNumber("termLoanBaseRate"), TermLoansEngine.TERM_LOAN_BASE_RATE)
        assertEquals(swiftNumber("earlyRepaymentPercent"), TermLoansEngine.EARLY_REPAYMENT_PERCENT)
        val factors = Regex("""termLoanFactors: \[Int64] = \[([\d, ]+)]""").find(swift)!!.groupValues[1].split(", ").map { it.toLong() }
        assertEquals(factors, TermLoansEngine.TERM_LOAN_FACTORS)

        val accounts = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/Accounts.swift").readText()
        val operations = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Economy/Operations.swift").readText()
        assertTrue(accounts.contains("static let loanStep: Money = 30_000_000\n"))
        assertEquals(30_000_000L, step)
        assertTrue(operations.contains("static let maximumAccrued: Int64 = 1 << 50\n"))
        assertEquals(1L shl 50, TermLoansEngine.MAXIMUM_ACCRUED)
        assertTrue(operations.contains("static let maximumBalance: Int64 = 1 << 62\n"))
        assertEquals(1L shl 62, TermLoansEngine.MAXIMUM_BALANCE)
    }

    // endregion

    // region Terms

    @Test
    fun aLongerTermCostsMoreAYear() {
        assertEquals(
            listOf<Long?>(500L, 510L, 520L, 530L, 540L, 550L, 570L, 590L, 610L, 630L),
            (1L..10L).map { TermLoansEngine.termLoanRate(it) },
        )
        for (years in listOf(0L, 11L, -1L, Long.MIN_VALUE, Long.MAX_VALUE)) assertNull(TermLoansEngine.termLoanRate(years))
        // NT$3,000,000 for 2 years at 5.10 %: NT$153,000 a year.
        assertEquals(30_600_000L, TermLoansEngine.termLoanInterest(300_000_000L, rate = 510L, years = 2L))
        assertEquals(18_900_000L, TermLoansEngine.termLoanInterest(step, rate = 630L, years = 10L))
        // Each year's is rounded down to a dollar before the years are
        // counted: NT$199 at 5 % is NT$9 a year, not NT$19 for two.
        assertEquals(1_800L, TermLoansEngine.termLoanInterest(19_900L, rate = 500L, years = 2L))
        assertThrows(ArithmeticException::class.java) { TermLoansEngine.termLoanInterest(Long.MAX_VALUE, rate = 630L, years = 10L) }
    }

    @Test
    fun aLoanFallsDueOnItsDateYearsOn() {
        assertEquals(365L, TermLoansEngine.dayPlusYears(0L, 1L))
        assertEquals(730L, TermLoansEngine.dayPlusYears(0L, 2L))
        // 27 December 2026, ten years on (three leap days between).
        assertEquals(4_013L, TermLoansEngine.dayPlusYears(360L, 10L))
        // 29 February 2028: 28 February in a common year, its own date in a leap year.
        val leapDay = GameHolidayCalendar.day(2L, 2, 29)
        assertEquals(GameHolidayCalendar.day(3L, 2, 28), TermLoansEngine.dayPlusYears(leapDay, 1L))
        assertEquals(GameHolidayCalendar.day(6L, 2, 29), TermLoansEngine.dayPlusYears(leapDay, 4L))
    }

    // endregion

    // region Signing

    @Test
    fun theQuoteIsTheLoanSigned() {
        val company = company()
        val quote = granted(TermLoansEngine.quote(company, 300_000_000L, 2L))
        assertEquals(TermLoanQuote(300_000_000L, years = 2L, rate = 510L, interest = 30_600_000L, dueDay = 730L), quote)
        assertEquals(330_600_000L, quote.total)

        val change = granted(TermLoansEngine.take(company, 300_000_000L, 2L))
        val loan = TermLoan(1L, principal = 300_000_000L, interest = 30_600_000L, rate = 510L, years = 2L, borrowedDay = 0L)
        assertEquals(
            company.copy(balance = 2_300_000_000L, loans = listOf(loan), nextTermLoanId = 2L),
            change.book,
        )
        assertEquals(listOf(TermLoanBooking.Capital(day = 0L, borrowed = 300_000_000L)), change.bookings)
        assertEquals(quote.dueDay, loan.dueDay)
        assertEquals(730L, loan.termDays)
        assertEquals(quote.total, loan.total)
        assertNull(TermLoansEngine.problem(change.book))
    }

    @Test
    fun theBankLendsBelowHalfOfWhatTheCompanyIsWorth() {
        val company = company()
        assertEquals(TermLoanCredit(1_000_000_000L, 0L, 50, 990_000_000L), TermLoansEngine.credit(company))
        // The interest still to pay comes off the worth: NT$19,694,000,
        // half of it NT$9,847,000; NT$3,306,000 is owed.
        val owing = company.signed(300_000_000L, 2L)
        assertEquals(TermLoanCredit(984_700_000L, 330_600_000L, 49, 630_000_000L), TermLoansEngine.credit(owing))
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.take(owing, 660_000_000L, 1L)))
        assertEquals(listOf(1L, 2L), owing.signed(630_000_000L, 1L).loans.map { it.id })
    }

    @Test
    fun aCompanyWorthNothingOrLessBorrowsNothing() {
        assertEquals(TermLoanCredit(0L, 0L, 50, 0L), TermLoansEngine.credit(company(balance = 0L)))
        val poor = company(balance = 0L).copy(equity = -30_000_000L)
        assertEquals(TermLoanCredit(-15_000_000L, 0L, 50, 0L), TermLoansEngine.credit(poor))
    }

    @Test
    fun creditStaysBelowTheLimitAndWithinBounds() {
        // Worth two steps, the limit is a step, and a step is not below it.
        assertEquals(0L, TermLoansEngine.credit(company(balance = 2L * step)).maximumPrincipal)
        assertEquals(step, TermLoansEngine.credit(company(balance = 2L * step + 200L)).maximumPrincipal)
        val most = TermLoansEngine.credit(company(balance = 1L shl 61)).maximumPrincipal
        assertEquals(TermLoansEngine.MAXIMUM_ACCRUED / step * step, most)
    }

    @Test
    fun loansTheBankDoesNotOfferAreRefused() {
        val company = company()
        for (principal in listOf(0L, -step, step + 1L, 1_020_000_000L)) {
            assertEquals("$principal", TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.take(company, principal, 1L)))
        }
        for (years in listOf(0L, -1L, 11L)) {
            assertEquals("$years", TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.take(company, step, years)))
        }
        // A balance the principal would carry past the most a save holds.
        val full = company(balance = TermLoansEngine.MAXIMUM_BALANCE - step)
        assertNull(refusal(TermLoansEngine.quote(full, step, 1L)))
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.quote(full.copy(balance = full.balance + 1L), step, 1L)))
    }

    @Test
    fun freePlayIsToldFirstThenUnlimitedFunds() {
        // An amount that would be refused too: what is said first is the mode.
        val free = company(managed = false).copy(unlimitedFunds = true)
        val unlimited = company().copy(unlimitedFunds = true)
        for (ask in listOf(TermLoansEngine::quote, TermLoansEngine::take, TermLoansEngine::grantStarter)) {
            for (principal in listOf(step, 1L)) {
                assertEquals(TermLoanRefusal.LoanNeedsManagement, refusal(ask(free, principal, 1L)))
                assertEquals(TermLoanRefusal.LoanNeedsLimitedFunds, refusal(ask(unlimited, principal, 1L)))
            }
        }
    }

    @Test
    fun theBankHoldsFiftyTermLoansAtOnce() {
        var company = company(balance = 1_000_000_000_000L)
        repeat(50) { company = company.signed(step, 1L) }
        val credit = TermLoansEngine.credit(company)
        assertEquals(0, credit.freeSlots)
        assertEquals(0L, credit.maximumPrincipal)
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.take(company, step, 1L)))
        // Paying one back frees its slot; its ID is not used again.
        val freed = granted(TermLoansEngine.repayEarly(company, 7L)).book.signed(step, 1L)
        assertEquals(51L, freed.loans.last().id)
        assertEquals(50, freed.loans.size)
        assertNull(TermLoansEngine.problem(freed))
    }

    // endregion

    // region The opening loan

    @Test
    fun theOpeningLoanPassesTheCreditLimitOnce() {
        val opening = company(balance = 900_000_000L)
        assertEquals(420_000_000L, TermLoansEngine.credit(opening).maximumPrincipal)
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.take(opening, 8_400_000_000L, 10L)))

        val change = granted(TermLoansEngine.grantStarter(opening, 8_400_000_000L, 10L))
        assertEquals(
            listOf(TermLoan(1L, 8_400_000_000L, interest = 5_292_000_000L, rate = 630L, years = 10L, borrowedDay = 0L)),
            change.book.loans,
        )
        assertEquals(9_300_000_000L, change.book.balance)
        assertEquals("borrowing does not change what the company is worth", 900_000_000L, change.book.equity)
        assertEquals(2L, change.book.nextTermLoanId)
        assertEquals(listOf(TermLoanBooking.Capital(0L, borrowed = 8_400_000_000L)), change.bookings)
        assertEquals(0L, TermLoansEngine.credit(change.book).maximumPrincipal)
        assertNull(TermLoansEngine.problem(change.book))

        assertEquals("only once", TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.grantStarter(change.book, step, 1L)))
    }

    @Test
    fun theOpeningLoanIsOnlyForTheVeryStartAndWithinBounds() {
        val opening = company(balance = 900_000_000L)
        val most = TermLoansEngine.MAXIMUM_ACCRUED / step * step
        val refused = listOf(
            TermLoansEngine.grantStarter(opening.copy(clockSeconds = 60L), step, 10L),
            TermLoansEngine.grantStarter(opening, 0L, 10L),
            TermLoansEngine.grantStarter(opening, step + 1L, 10L),
            TermLoansEngine.grantStarter(opening, step, 11L),
            TermLoansEngine.grantStarter(opening, most + step, 1L),
            // The principal alone is within bounds; with its interest it is not.
            TermLoansEngine.grantStarter(opening, most, 1L),
            TermLoansEngine.grantStarter(opening.copy(balance = TermLoansEngine.MAXIMUM_BALANCE), step, 1L),
        )
        for (result in refused) assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(result))
    }

    // endregion

    // region Paying early

    @Test
    fun payingEarlyCostsTheInterestGoneByAndAFifthOfTheRest() {
        val company = company().signed(300_000_000L, 2L)
        val loan = company.loans.single()
        // The day it is signed: nothing gone by, a fifth of NT$306,000.
        assertEquals(
            TermLoanRepaymentQuote(loan, elapsedDays = 0L, accruedInterest = 0L, penalty = 6_120_000L, interest = 6_120_000L),
            granted(TermLoansEngine.repaymentQuote(company, 1L)),
        )
        // A year on (365 of its 730 days): half gone by, a fifth of the other half.
        val yearOn = company.copy(clockSeconds = 365L * daySeconds)
        val quote = granted(TermLoansEngine.repaymentQuote(yearOn, 1L))
        assertEquals(TermLoanRepaymentQuote(loan, 365L, 15_300_000L, 3_060_000L, 18_360_000L), quote)
        assertEquals(318_360_000L, quote.total)

        val change = granted(TermLoansEngine.repayEarly(yearOn, 1L))
        assertEquals(yearOn.balance - 318_360_000L, change.book.balance)
        assertEquals(2_000_000_000L - 18_360_000L, change.book.equity)
        assertEquals(emptyList<TermLoan>(), change.book.loans)
        assertEquals(
            listOf(
                TermLoanBooking.Capital(day = 365L, repaid = 300_000_000L),
                TermLoanBooking.Interest(day = 365L, timeSeconds = 365L * daySeconds, amount = -18_360_000L),
            ),
            change.bookings,
        )
        assertNull(TermLoansEngine.problem(change.book))
    }

    @Test
    fun chargedInterestIsRoundedDownToAHundredDollarsAndNeverPastTheTerm() {
        val loan = company().signed(300_000_000L, 2L).loans.single()
        // NT$419 gone by and a fifth of NT$305,581, NT$61,116: NT$61,535
        // charged as NT$61,500.
        assertEquals(TermLoanRepaymentQuote(loan, 1L, 41_900L, 6_111_600L, 6_150_000L), TermLoansEngine.repaymentQuote(loan, 1L))
        assertEquals(TermLoanRepaymentQuote(loan, 730L, loan.interest, 0L, loan.interest), TermLoansEngine.repaymentQuote(loan, 9_999L))
        assertEquals("before it was signed, as on the day", 0L, TermLoansEngine.repaymentQuote(loan, -5L).elapsedDays)
    }

    @Test
    fun payingEarlyNeedsTheMoney() {
        // NT$300,000 and a fifth of NT$15,000.
        val company = company(balance = 90_000_000L).signed(step, 1L)
        assertEquals(
            TermLoanRefusal.InsufficientFunds(required = 30_300_000L, available = 30_299_999L),
            refusal(TermLoansEngine.repayEarly(company.copy(balance = 30_299_999L), 1L)),
        )
        assertEquals(0L, granted(TermLoansEngine.repayEarly(company.copy(balance = 30_300_000L), 1L)).book.balance)
    }

    @Test
    fun freePlayMayPayEarlyAndKeepsNoLedger() {
        val free = company().signed(step, 1L).copy(managed = false)
        val change = granted(TermLoansEngine.repayEarly(free, 1L))
        assertEquals(free.balance - 30_300_000L, change.book.balance)
        assertEquals(emptyList<TermLoan>(), change.book.loans)
        assertEquals(emptyList<TermLoanBooking>(), change.bookings)
    }

    @Test
    fun nothingIsRepaidWithUnlimitedFundsButALoanThatIsNotThereIsSaidFirst() {
        val unlimited = company().signed(300_000_000L, 1L).copy(unlimitedFunds = true)
        assertEquals(TermLoanRefusal.LoanNeedsLimitedFunds, refusal(TermLoansEngine.repayEarly(unlimited, 1L)))
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.repayEarly(unlimited, 2L)))
        assertEquals(TermLoanRefusal.InvalidTermLoan, refusal(TermLoansEngine.repaymentQuote(unlimited, 2L)))
        // The quote is only read, and reads the same.
        assertEquals(303_000_000L, granted(TermLoansEngine.repaymentQuote(unlimited, 1L)).total)
    }

    // endregion

    // region Falling due

    @Test
    fun aTermLoanIsPaidInOneSumAsItsDueDayBegins() {
        val company = company().signed(300_000_000L, 1L)
        val before = TermLoansEngine.settle(company, day = 363L, timeSeconds = 364L * daySeconds)
        assertEquals("the midnight before changes nothing", TermLoanChange(company, emptyList()), before)

        // NT$3,000,000 back and NT$150,000 of interest, booked on the day that ended.
        val time = 365L * daySeconds
        val change = TermLoansEngine.settle(company, day = 364L, timeSeconds = time)
        assertEquals(1_985_000_000L, change.book.balance)
        assertEquals(1_985_000_000L, change.book.equity)
        assertEquals(emptyList<TermLoan>(), change.book.loans)
        assertEquals(
            listOf(
                TermLoanBooking.Capital(day = 364L, repaid = 300_000_000L),
                TermLoanBooking.Interest(day = 364L, timeSeconds = time, amount = -15_000_000L),
            ),
            change.bookings,
        )
    }

    @Test
    fun aLoanFallingDueMayTakeTheBalanceBelowZero() {
        val broke = company().signed(300_000_000L, 1L).copy(balance = 0L)
        assertEquals(-315_000_000L, TermLoansEngine.settle(broke, 364L, 365L * daySeconds).book.balance)
    }

    @Test
    fun loansDueTogetherArePaidInTheOrderSignedAndTheRestStay() {
        val company = company().signed(step, 1L).signed(step, 2L).signed(2L * step, 1L)
        val change = TermLoansEngine.settle(company, 364L, 365L * daySeconds)
        assertEquals(listOf(2L), change.book.loans.map { it.id })
        assertEquals(listOf(step, 2L * step), change.bookings.filterIsInstance<TermLoanBooking.Capital>().map { it.repaid })
        assertEquals(4L, change.book.nextTermLoanId)
    }

    @Test
    fun aTermLoanDoesNotFallDueWithUnlimitedFunds() {
        val company = company().signed(300_000_000L, 1L)
        val unlimited = company.copy(unlimitedFunds = true)
        assertEquals(TermLoanChange(unlimited, emptyList()), TermLoansEngine.settle(unlimited, 370L, 371L * daySeconds))
        // Turned off, it is paid at the next midnight, no more for the days over.
        val paid = TermLoansEngine.settle(unlimited.copy(unlimitedFunds = false), 370L, 371L * daySeconds)
        assertEquals(company.balance - 315_000_000L, paid.book.balance)
        assertEquals(emptyList<TermLoan>(), paid.book.loans)
    }

    // endregion

    // region Validation and JSON

    @Test
    fun loansThatWereNeverSignedAreRefused() {
        val good = company().signed(300_000_000L, 2L)
        val loan = good.loans.single()
        assertNull(TermLoansEngine.problem(good))
        val order = "Term loans are listed once each, in the order signed, with IDs already handed out."
        val terms =
            "A term loan must be whole loan steps for 1 to 10 years, at its term's rate and interest, signed no later than today."

        val broken = listOf(
            loan.copy(principal = 300_000_001L), loan.copy(principal = 0L), loan.copy(interest = 30_600_100L),
            loan.copy(rate = 500L), loan.copy(years = 11L), loan.copy(borrowedDay = 1L),
        )
        for (bad in broken) assertEquals("$bad", terms, TermLoansEngine.problem(good.copy(loans = listOf(bad))))
        // So long ago that the days since overflow.
        val ancient = good.copy(clockSeconds = daySeconds, loans = listOf(loan.copy(borrowedDay = Long.MIN_VALUE)))
        assertEquals(terms, TermLoansEngine.problem(ancient))

        for (next in listOf(0L, 1L, Long.MAX_VALUE)) assertEquals(order, TermLoansEngine.problem(good.copy(nextTermLoanId = next)))
        assertEquals(order, TermLoansEngine.problem(good.copy(loans = listOf(loan.copy(id = 2L)))))
        assertEquals(order, TermLoansEngine.problem(good.copy(loans = listOf(loan, loan))))

        val many = good.copy(loans = (1L..51L).map { loan.copy(id = it) }, nextTermLoanId = 52L)
        val slots = TermLoansEngine.problem(many)
        val most = TermLoansEngine.MAXIMUM_ACCRUED / step * step
        val huge = loan.copy(principal = most, interest = TermLoansEngine.termLoanInterest(most, 510L, 2L))
        val range = TermLoansEngine.problem(good.copy(loans = listOf(huge)))
        for (message in listOf(slots, order, terms, range)) {
            assertNotNull(message)
            assertTrue("$message", swift.contains("return \"$message\""))
        }
        assertEquals(4, setOf(slots, order, terms, range).size)
    }

    @Test
    fun aLoanIsWrittenUnderItsSwiftNamesAndReadBack() {
        val loan = company().signed(300_000_000L, 2L).loans.single()
        val json = """{"borrowedDay":0,"id":1,"interest":30600000,"principal":300000000,"rate":510,"years":2}"""
        assertEquals(json, MultiRegionJson.encode(loan))
        assertEquals(loan, TermLoan.fromJson(MultiRegionJson.parse(json)))
        assertThrows(MultiRegionDecodingException::class.java) { TermLoan.fromJson(MultiRegionJson.parse("""{"id":1}""")) }
        val stored = Regex("""public let (\w+): (?:Int64|Money)""")
            .findAll(swift.substringBefore("/// What a term loan of an amount")).map { it.groupValues[1] }.toSet()
        assertEquals(stored, (loan.toJson() as JsonValue.Object).members.keys)
    }

    // endregion
}
