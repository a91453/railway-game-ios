package io.github.a91453.railwaygame

/*
 * Decision 2134 (iOS decisions 715, 1107 and 1786): term loans, money borrowed
 * for a number of years at interest fixed the day it is signed and paid back
 * with that interest in one sum when it falls due. A 1:1 port of GameCore's
 * `Economy/TermLoans.swift`.
 *
 * Pure values: what Swift does to a `GameWorld` in place, this answers as a
 * new [TermLoanBook] and the rows to book. GameCore stays the one authority for
 * a company's loans, and nothing in the app reads this yet. Amounts are `Long`
 * cents (iOS `Money.amount`), as in `LoanQuoteGuard.kt`, whose [TermLoanQuote]
 * and [TermLoanCredit] this answers with. A sum past a `Long` throws where it
 * traps in Swift. Change iOS first: the tests read the Swift source.
 */

/** A term loan as signed. */
internal data class TermLoan(
    /** Handed out from 1 in the order signed; never used again. */
    val id: Long,
    /** What was borrowed, in cents: whole [TermLoansEngine.LOAN_STEP]s. */
    val principal: Long,
    /** The interest for the whole term, in whole dollars (as cents), fixed at signing. */
    val interest: Long,
    /** The yearly rate it was signed at, in hundredths of a percent. */
    val rate: Long,
    /** The term: 1 to [TermLoansEngine.LONGEST_TERM_LOAN] calendar years. */
    val years: Long,
    /** The game day it was signed. */
    val borrowedDay: Long,
) : MultiRegionEncodable {
    /** The day it falls due: paid at the midnight that begins it, the date it was signed [years] later. */
    val dueDay: Long get() = TermLoansEngine.dayPlusYears(borrowedDay, years)

    /** The term in days. */
    val termDays: Long get() = dueDay - borrowedDay

    /** The principal and the whole term's interest. */
    val total: Long get() = Math.addExact(principal, interest)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.number(id),
        "principal" to MultiRegionJson.number(principal),
        "interest" to MultiRegionJson.number(interest),
        "rate" to MultiRegionJson.number(rate),
        "years" to MultiRegionJson.number(years),
        "borrowedDay" to MultiRegionJson.number(borrowedDay),
    )

    companion object {
        fun fromJson(json: JsonValue): TermLoan {
            val members = MultiRegionJsonObject(json)
            return TermLoan(
                id = members.long("id"),
                principal = members.long("principal"),
                interest = members.long("interest"),
                rate = members.long("rate"),
                years = members.long("years"),
                borrowedDay = members.long("borrowedDay"),
            )
        }
    }
}

/**
 * What paying a term loan back today costs: its principal, the interest of the
 * days gone by, and a part of the interest of the days left.
 */
internal data class TermLoanRepaymentQuote(
    val loan: TermLoan,
    /** The days since it was signed, no more than its term. */
    val elapsedDays: Long,
    /** The interest of the days gone by, in whole dollars (as cents). */
    val accruedInterest: Long,
    /** [TermLoansEngine.EARLY_REPAYMENT_PERCENT] of the interest of the days left, in whole dollars (as cents). */
    val penalty: Long,
    /** What is charged for interest: the two together, rounded down to NT$100. */
    val interest: Long,
) {
    val total: Long get() = Math.addExact(loan.principal, interest)
}

/** The part of a company the term loans read and move. */
internal data class TermLoanBook(
    /** Whether the company is managed; free play signs no loan and keeps no ledger. */
    val managed: Boolean,
    /** With unlimited funds nothing moves the balance, so the loans stand still. */
    val unlimitedFunds: Boolean = false,
    /** The game clock, in seconds. */
    val clockSeconds: Long = 0L,
    /** The company's cash, in cents. */
    val balance: Long,
    /**
     * The balance sheet's equity, in cents: the term loans' principals are off
     * it already, the interest still to pay is not. Signing leaves it as it
     * is; interest paid takes it down.
     */
    val equity: Long,
    /** In the order signed. */
    val loans: List<TermLoan> = emptyList(),
    /** The ID the next loan signed gets. */
    val nextTermLoanId: Long = 1L,
) {
    /** The game day it is. */
    val today: Long get() = FinanceHistory.floorDay(clockSeconds)

    /** The principal and interest of every term loan. */
    val outstanding: Long get() = loans.fold(0L) { sum, loan -> Math.addExact(sum, loan.total) }

    /** The principal of every term loan: what the balance sheet owes on them. */
    val principals: Long get() = loans.fold(0L) { sum, loan -> Math.addExact(sum, loan.principal) }
}

/** Why the bank refuses (the iOS `GameError`s the term loans throw). */
internal sealed interface TermLoanRefusal {
    data object LoanNeedsManagement : TermLoanRefusal

    data object LoanNeedsLimitedFunds : TermLoanRefusal

    data object InvalidTermLoan : TermLoanRefusal

    data class InsufficientFunds(val required: Long, val available: Long) : TermLoanRefusal
}

/** An answer, or why there is none; refused, nothing has changed. */
internal sealed interface TermLoanResult<out T> {
    data class Granted<out T>(val value: T) : TermLoanResult<T>

    data class Refused(val reason: TermLoanRefusal) : TermLoanResult<Nothing>
}

/** What a managed company's books get for a loan signed or paid. */
internal sealed interface TermLoanBooking {
    /** The day booked on. */
    val day: Long

    /** Cash borrowed or repaid, in the day's capital row. */
    data class Capital(override val day: Long, val borrowed: Long = 0L, val repaid: Long = 0L) : TermLoanBooking

    /** A ledger row of a loan's interest; [amount] is below 0. */
    data class Interest(override val day: Long, val timeSeconds: Long, val amount: Long) : TermLoanBooking
}

/** The company after a command, and what its books get for it. */
internal data class TermLoanChange(val book: TermLoanBook, val bookings: List<TermLoanBooking>)

/** The rules of the term loans. */
internal object TermLoansEngine {
    /** A loan is whole steps of NT$300,000, in cents (iOS `CompanyAccounts.loanStep`). */
    const val LOAN_STEP: Long = LoanQuoteGuard.LOAN_STEP

    /** The most term loans at once. */
    const val TERM_LOAN_SLOTS: Int = LoanQuoteGuard.TERM_LOAN_SLOTS

    /** The longest term, in years. */
    const val LONGEST_TERM_LOAN: Long = LoanQuoteGuard.LONGEST_TERM_LOAN

    /** The rate a one-year term loan is signed at, in hundredths of a percent: 5 %. */
    const val TERM_LOAN_BASE_RATE: Long = 500L

    /** What the base rate is multiplied by for a term of 1 to 10 years, in per cent. */
    val TERM_LOAN_FACTORS: List<Long> = listOf(100L, 102L, 104L, 106L, 108L, 110L, 114L, 118L, 122L, 126L)

    /** The share of the interest of the days left that paying early still costs, in per cent. */
    const val EARLY_REPAYMENT_PERCENT: Long = 20L

    /** The largest amount a save may hold (iOS `GameWorld.maximumAccrued`): 2^50. */
    const val MAXIMUM_ACCRUED: Long = 1L shl 50

    /** The largest balance a save may hold (iOS `GameWorld.maximumBalance`): 2^62. */
    const val MAXIMUM_BALANCE: Long = 1L shl 62

    // region Terms

    /** The yearly rate of a term of [years], in hundredths of a percent, or `null` for a term the bank does not offer. */
    fun termLoanRate(years: Long): Long? {
        if (years !in 1L..LONGEST_TERM_LOAN) return null
        return TERM_LOAN_FACTORS[(years - 1L).toInt()] * TERM_LOAN_BASE_RATE / 100L
    }

    /**
     * The whole term's interest on [principal] at [rate] for [years]: each
     * year's is the rate's share of the principal's whole dollars, rounded
     * down to a dollar.
     */
    fun termLoanInterest(principal: Long, rate: Long, years: Long): Long {
        val yearly = Math.multiplyExact(rate, principal / 100L) / 100L / 100L
        return Math.multiplyExact(Math.multiplyExact(years, yearly), 100L)
    }

    /**
     * Game day [day] [years] years on, on the same date: 29 February on to a
     * common year falls on 28 February (iOS `GameCalendar.day(_:plusYears:)`).
     */
    fun dayPlusYears(day: Long, years: Long): Long {
        val date = GameHolidayCalendar.dateOfDay(day)
        val year = date.year + years
        return GameHolidayCalendar.day(year, date.month, minOf(date.day, GameHolidayCalendar.daysInMonth(date.month, year)))
    }

    // endregion

    // region Queries

    /** How much more the bank lends [book]'s company on term loans now. */
    fun credit(book: TermLoanBook): TermLoanCredit {
        val outstanding = book.outstanding
        // The equity has the principals off already; the interest still to
        // pay comes off too.
        val worth = Math.subtractExact(book.equity, outstanding - book.principals)
        val limit = worth / 100L * 50L / 100L * 100L
        val slots = maxOf(0, TERM_LOAN_SLOTS - book.loans.size)
        val room = limit - outstanding - 1L
        val most = if (slots > 0 && room >= LOAN_STEP) minOf(room, MAXIMUM_ACCRUED) / LOAN_STEP * LOAN_STEP else 0L
        return TermLoanCredit(limit = limit, outstanding = outstanding, freeSlots = slots, maximumPrincipal = most)
    }

    /**
     * What a term loan of [principal] for [years] would be if signed now.
     * Refused, checked in this order: free play, unlimited funds, then an
     * amount that is not whole steps above 0, a term the bank does not offer,
     * no slot free, or more than [TermLoanCredit.maximumPrincipal].
     */
    fun quote(book: TermLoanBook, principal: Long, years: Long): TermLoanResult<TermLoanQuote> {
        refusalToLend(book)?.let { return TermLoanResult.Refused(it) }
        val rate = termLoanRate(years)
        if (principal <= 0L || principal % LOAN_STEP != 0L || rate == null ||
            principal > credit(book).maximumPrincipal || book.balance > MAXIMUM_BALANCE - principal
        ) {
            return TermLoanResult.Refused(TermLoanRefusal.InvalidTermLoan)
        }
        return TermLoanResult.Granted(quoteAt(book, principal, rate, years))
    }

    /** What paying term loan [id] back now costs; refused when there is no such loan. */
    fun repaymentQuote(book: TermLoanBook, id: Long): TermLoanResult<TermLoanRepaymentQuote> {
        val loan = book.loans.firstOrNull { it.id == id }
            ?: return TermLoanResult.Refused(TermLoanRefusal.InvalidTermLoan)
        return TermLoanResult.Granted(repaymentQuote(loan, book.today))
    }

    /** What paying [loan] back on [day] costs: past its term, all of its interest and no more. */
    fun repaymentQuote(loan: TermLoan, day: Long): TermLoanRepaymentQuote {
        val termDays = loan.termDays
        val elapsed = minOf(maxOf(0L, Math.subtractExact(day, loan.borrowedDay)), termDays)
        val whole = loan.interest / 100L
        val accrued = Math.multiplyExact(whole, elapsed) / termDays
        val penalty = Math.multiplyExact(whole - accrued, EARLY_REPAYMENT_PERCENT) / 100L
        return TermLoanRepaymentQuote(
            loan = loan,
            elapsedDays = elapsed,
            accruedInterest = accrued * 100L,
            penalty = penalty * 100L,
            interest = (accrued + penalty) / 100L * 100L * 100L,
        )
    }

    // endregion

    // region Commands

    /**
     * Signs a term loan of [principal] for [years]: the balance goes up by the
     * principal now. Refused as [quote] is. The loan signed is the last of the
     * new book's.
     */
    fun take(book: TermLoanBook, principal: Long, years: Long): TermLoanResult<TermLoanChange> =
        when (val quote = quote(book, principal, years)) {
            is TermLoanResult.Refused -> quote
            is TermLoanResult.Granted -> TermLoanResult.Granted(sign(book, quote.value))
        }

    /**
     * Grants a region's opening term loan on a brand-new managed world: past
     * the bank's credit limit, but only at the very start and before any term
     * loan. Refused, checked in this order: free play, unlimited funds, then
     * time gone by, a term loan there already, or an amount or a term out of
     * bounds.
     */
    fun grantStarter(book: TermLoanBook, principal: Long, years: Long): TermLoanResult<TermLoanChange> {
        refusalToLend(book)?.let { return TermLoanResult.Refused(it) }
        val refused = TermLoanResult.Refused(TermLoanRefusal.InvalidTermLoan)
        val rate = termLoanRate(years)
        if (book.clockSeconds != 0L || book.loans.isNotEmpty() ||
            principal <= 0L || principal > MAXIMUM_ACCRUED || principal % LOAN_STEP != 0L ||
            rate == null || book.balance > MAXIMUM_BALANCE - principal
        ) {
            return refused
        }
        val quote = quoteAt(book, principal, rate, years)
        if (principal > MAXIMUM_ACCRUED - quote.interest) return refused
        return TermLoanResult.Granted(sign(book, quote))
    }

    /**
     * Pays term loan [id] back now, at what [repaymentQuote] says; free play
     * may too. Refused, checked in this order: no such loan, unlimited funds,
     * or a balance below the principal and the interest charged.
     */
    fun repayEarly(book: TermLoanBook, id: Long): TermLoanResult<TermLoanChange> {
        val quote = when (val answer = repaymentQuote(book, id)) {
            is TermLoanResult.Refused -> return answer
            is TermLoanResult.Granted -> answer.value
        }
        if (book.unlimitedFunds) return TermLoanResult.Refused(TermLoanRefusal.LoanNeedsLimitedFunds)
        if (book.balance < quote.total) {
            return TermLoanResult.Refused(TermLoanRefusal.InsufficientFunds(required = quote.total, available = book.balance))
        }
        val left = book.copy(loans = book.loans.filterNot { it.id == id })
        return TermLoanResult.Granted(
            payBack(TermLoanChange(left, emptyList()), quote.loan.principal, quote.interest, book.clockSeconds, book.today),
        )
    }

    // endregion

    // region Settlement

    /**
     * Pays every term loan due by the day after [day], which just ended at
     * [timeSeconds]: its principal and its whole interest, which may take the
     * balance below zero. With unlimited funds no loan falls due: one past its
     * day is paid at the first midnight after they are turned off.
     */
    fun settle(book: TermLoanBook, day: Long, timeSeconds: Long): TermLoanChange {
        val unchanged = TermLoanChange(book, emptyList())
        if (book.unlimitedFunds) return unchanged
        val (due, left) = book.loans.partition { it.dueDay <= day + 1L }
        if (due.isEmpty()) return unchanged
        return due.fold(TermLoanChange(book.copy(loans = left), emptyList())) { change, loan ->
            payBack(change, loan.principal, loan.interest, timeSeconds, day)
        }
    }

    // endregion

    // region Validation

    /** Why the term loans of [book] break a rule, or `null`. */
    fun problem(book: TermLoanBook): String? {
        val loans = book.loans
        if (loans.size > TERM_LOAN_SLOTS) return "There are more term loans than the bank holds at once."
        val next = book.nextTermLoanId
        // An ID is handed out at each signing, so one a signing could not add
        // 1 to is not a save of this game.
        if (next < 1L || next == Long.MAX_VALUE ||
            !loans.zipWithNext().all { (earlier, later) -> earlier.id < later.id } || !loans.all { it.id in 1L..<next }
        ) {
            return "Term loans are listed once each, in the order signed, with IDs already handed out."
        }
        if (!loans.all { isAsSigned(it, book.today) }) {
            return "A term loan must be whole loan steps for 1 to 10 years, at its term's rate and interest, signed no later than today."
        }
        if (book.outstanding > MAXIMUM_ACCRUED) return "The term loans are out of range."
        return null
    }

    private fun isAsSigned(loan: TermLoan, today: Long): Boolean {
        if (loan.principal !in 1L..MAXIMUM_ACCRUED || loan.principal % LOAN_STEP != 0L) return false
        val rate = termLoanRate(loan.years) ?: return false
        return loan.rate == rate && loan.interest == termLoanInterest(loan.principal, rate, loan.years) &&
            // And not so long ago that the days since overflow.
            loan.borrowedDay <= today && today - loan.borrowedDay >= 0L
    }

    // endregion

    /** Why the bank lends [book]'s company nothing, whatever it asks for. */
    private fun refusalToLend(book: TermLoanBook): TermLoanRefusal? = when {
        !book.managed -> TermLoanRefusal.LoanNeedsManagement
        book.unlimitedFunds -> TermLoanRefusal.LoanNeedsLimitedFunds
        else -> null
    }

    private fun quoteAt(book: TermLoanBook, principal: Long, rate: Long, years: Long) = TermLoanQuote(
        principal = principal,
        years = years,
        rate = rate,
        interest = termLoanInterest(principal, rate, years),
        dueDay = dayPlusYears(book.today, years),
    )

    /** Adds the loan [quote] is of to [book]: only a managed company with limited funds gets here. */
    private fun sign(book: TermLoanBook, quote: TermLoanQuote): TermLoanChange {
        val loan = TermLoan(
            id = book.nextTermLoanId,
            principal = quote.principal,
            interest = quote.interest,
            rate = quote.rate,
            years = quote.years,
            borrowedDay = book.today,
        )
        return TermLoanChange(
            book = book.copy(
                balance = Math.addExact(book.balance, quote.principal),
                loans = book.loans + loan,
                nextTermLoanId = Math.addExact(book.nextTermLoanId, 1L),
            ),
            bookings = listOf(TermLoanBooking.Capital(book.today, borrowed = quote.principal)),
        )
    }

    /**
     * Takes [principal] and [interest] from the balance: the principal as a
     * loan repaid, the interest as a ledger row (a managed company's; free
     * play keeps no ledger).
     */
    private fun payBack(change: TermLoanChange, principal: Long, interest: Long, timeSeconds: Long, day: Long): TermLoanChange {
        val book = change.book
        val paid = book.copy(
            balance = Math.subtractExact(Math.subtractExact(book.balance, principal), interest),
            equity = Math.subtractExact(book.equity, interest),
        )
        if (!book.managed) return change.copy(book = paid)
        val rows = buildList {
            add(TermLoanBooking.Capital(day, repaid = principal))
            if (interest > 0L) add(TermLoanBooking.Interest(day, timeSeconds, amount = -interest))
        }
        return TermLoanChange(paid, change.bookings + rows)
    }
}
