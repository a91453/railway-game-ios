package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2117: Android 1:1 parity tests for [LoanQuoteGuard] (decision 1351),
 * mirroring all 6 loan-guard tests in `Tests/GamePresentationTests/LegacyOpsUX1351Tests.swift`
 * plus boundary/negative cases, trilingual copy verification against
 * `LoanQuoteGuard.swift` + `Japanese_*.swift`, and a stripped-source FNV-1a 64-bit lock.
 */
class LoanQuoteGuardTest {

    // Lightweight test-only fixture reproducing the GameCore arithmetic used by LegacyOpsUX1351Tests.
    private class LoanFixture(
        var balance: Long = 2_000_000_000L,
        val trainCost: Long = 5_000L,
    ) {
        data class ActiveTermLoan(
            val id: Long,
            val principal: Long,
            val interest: Long,
            val rate: Long,
            val years: Long,
            val borrowedDay: Long,
        ) {
            val dueDay: Long get() = dayPlusYears(borrowedDay, years)
            val termDays: Long get() = dueDay - borrowedDay
            val total: Long get() = principal + interest
        }

        var managementMode: Boolean = true
        var unlimitedFunds: Boolean = false
        var clockSeconds: Long = 0L
        var revolvingLoan: Long = 0L
        var trainAssets: Long = 0L
        private var nextTermLoanId: Long = 1L
        val termLoans = mutableListOf<ActiveTermLoan>()

        val today: Long get() = LoanQuoteGuard.floorDay(clockSeconds)

        fun advanceTicks(ticks: Long) {
            // GameClock: 1 tick = 1 game minute = 60 seconds.
            clockSeconds += ticks * 60L
        }

        fun termLoanCredit(): TermLoanCredit {
            val outstanding = termLoans.sumOf { it.total }
            val principalSum = termLoans.sumOf { it.principal }
            val equity = balance + trainAssets - revolvingLoan - principalSum
            val worth = equity - (outstanding - principalSum)
            val limit = worth / 100L * 50L / 100L * 100L
            val slots = maxOf(0, LoanQuoteGuard.TERM_LOAN_SLOTS - termLoans.size)
            val step = LoanQuoteGuard.LOAN_STEP
            val room = limit - outstanding - 1L
            val most = if (slots > 0 && room >= step) (room / step) * step else 0L
            return TermLoanCredit(
                limit = limit,
                outstanding = outstanding,
                freeSlots = slots,
                maximumPrincipal = most,
            )
        }

        fun termLoanQuote(principal: Long, years: Long): TermLoanQuote? {
            if (!managementMode || unlimitedFunds) return null
            val rate = termLoanRate(years) ?: return null
            if (principal <= 0L || principal % LoanQuoteGuard.LOAN_STEP != 0L) return null
            if (principal > termLoanCredit().maximumPrincipal) return null
            val interest = termLoanInterest(principal, rate, years)
            return TermLoanQuote(
                principal = principal,
                years = years,
                rate = rate,
                interest = interest,
                dueDay = dayPlusYears(today, years),
            )
        }

        fun board(): TermLoanBoardSnapshot {
            val credit = termLoanCredit()
            val contracts = termLoans
                .sortedWith(compareBy<ActiveTermLoan>({ it.dueDay }, { it.id }))
                .map { loan ->
                    val elapsed = (today - loan.borrowedDay).coerceIn(0L, loan.termDays)
                    val whole = loan.interest / 100L
                    val accrued = whole * elapsed / loan.termDays
                    val penalty = (whole - accrued) * 20L / 100L
                    val interest = ((accrued + penalty) / 100L) * 100L * 100L
                    val total = loan.principal + interest
                    val shortfall = if (total > balance) total - balance else 0L
                    TermLoanContract(
                        id = loan.id,
                        principal = loan.principal,
                        elapsedDays = elapsed,
                        interest = interest,
                        total = total,
                        shortfall = shortfall,
                    )
                }
            val blocked = when {
                !managementMode -> TermLoanBlocked.FREE_PLAY
                credit.freeSlots == 0 -> TermLoanBlocked.FULL
                credit.maximumPrincipal < LoanQuoteGuard.LOAN_STEP -> TermLoanBlocked.NO_CREDIT
                else -> null
            }
            return TermLoanBoardSnapshot(contracts = contracts, credit = credit, blocked = blocked)
        }

        fun takeTermLoan(principal: Long, years: Long): ActiveTermLoan {
            val quote = checkNotNull(termLoanQuote(principal, years))
            val loan = ActiveTermLoan(
                id = nextTermLoanId++,
                principal = principal,
                interest = quote.interest,
                rate = quote.rate,
                years = years,
                borrowedDay = today,
            )
            termLoans.add(loan)
            balance += principal
            return loan
        }

        fun repayTermLoanEarly(loanId: Long) {
            val contract = checkNotNull(board().contracts.firstOrNull { it.id == loanId })
            check(!unlimitedFunds && contract.canRepay)
            termLoans.removeAll { it.id == loanId }
            balance -= contract.total
        }

        fun purchaseTrain() {
            check(balance >= trainCost)
            balance -= trainCost
            trainAssets += trainCost
        }

        fun loanPreview(): LoanStepPreview? {
            val step = LoanQuoteGuard.LOAN_STEP
            if (!managementMode || unlimitedFunds || revolvingLoan + step > MAXIMUM_REVOLVING_LOAN) {
                return null
            }
            val added = dailyLoanInterest(revolvingLoan + step) - dailyLoanInterest(revolvingLoan)
            return LoanStepPreview(amount = step, dailyInterest = added)
        }

        fun borrowLoanStep() {
            checkNotNull(loanPreview())
            revolvingLoan += LoanQuoteGuard.LOAN_STEP
            balance += LoanQuoteGuard.LOAN_STEP
        }

        fun copy(): LoanFixture {
            val clone = LoanFixture(balance = balance, trainCost = trainCost)
            clone.managementMode = managementMode
            clone.unlimitedFunds = unlimitedFunds
            clone.clockSeconds = clockSeconds
            clone.revolvingLoan = revolvingLoan
            clone.trainAssets = trainAssets
            clone.nextTermLoanId = nextTermLoanId
            clone.termLoans.addAll(termLoans)
            return clone
        }

        companion object {
            const val MAXIMUM_REVOLVING_LOAN = 1_500_000_000L
            private val TERM_LOAN_FACTORS = longArrayOf(100, 102, 104, 106, 108, 110, 114, 118, 122, 126)

            fun termLoanRate(years: Long): Long? {
                if (years !in 1L..LoanQuoteGuard.LONGEST_TERM_LOAN) return null
                return TERM_LOAN_FACTORS[(years - 1L).toInt()] * 500L / 100L
            }

            fun termLoanInterest(principal: Long, rate: Long, years: Long): Long =
                years * (rate * (principal / 100L) / 100L / 100L) * 100L

            fun dayPlusYears(day: Long, years: Long): Long {
                val date = GameHolidayCalendar.dateOfDay(day)
                val targetYear = date.year + years
                val clampedDay = minOf(date.day, GameHolidayCalendar.daysInMonth(date.month, targetYear))
                return GameHolidayCalendar.day(targetYear, date.month, clampedDay)
            }

            fun dailyLoanInterest(loan: Long): Long {
                val numerator = loan * 500L
                val denominator = 100L * 10_000L * 360L
                return ((numerator + denominator / 2L) / denominator) * 100L
            }
        }
    }

    // MARK: - 1. Six 1:1 Ported Tests from LegacyOpsUX1351Tests.swift

    @Test
    fun termLoanQuoteSameDayAdvanceIsNotBlocked() {
        val world = LoanFixture()
        val snapshot = checkNotNull(
            LoanQuoteGuard.termLoanQuoteSnapshotForClock(
                clockSeconds = world.clockSeconds,
                principal = 300_000_000L,
                years = 2L,
                credit = world.termLoanCredit(),
                quoteProvider = world::termLoanQuote,
            ),
        )
        // Advancing within the same day without material change must not falsely block.
        world.advanceTicks(30L)
        assertEquals(
            TermLoanQuoteCheck.Current,
            LoanQuoteGuard.validateTermLoanQuoteForClock(
                snapshot = snapshot,
                clockSeconds = world.clockSeconds,
                unlimitedFunds = world.unlimitedFunds,
                board = world.board(),
                quoteProvider = world::termLoanQuote,
            ),
        )
        assertNull(TermLoanQuoteCheck.Current.noticeText(AdvisorLanguage.ENGLISH))
        assertNull(TermLoanQuoteCheck.Current.noticeText(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertNull(TermLoanQuoteCheck.Current.noticeText(AdvisorLanguage.JAPANESE))

        val outcome = LoanQuoteGuard.takeTermLoanMatching(
            snapshot = snapshot,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.ENGLISH,
            quoteProvider = world::termLoanQuote,
            execute = { p, y -> world.takeTermLoan(p, y) },
        )
        assertEquals(TermLoanQuoteCheck.Current, outcome.check)
        assertTrue(outcome.executed)
        assertNull(outcome.failureNotice)
        assertEquals(1, world.termLoans.size)
        assertEquals(300_000_000L, world.termLoans.first().principal)
    }

    @Test
    fun termLoanQuoteCrossingMidnightFlagsUpdatedDueDayAndBlocksStaleSign() {
        val world = LoanFixture()
        val snapshot = checkNotNull(
            LoanQuoteGuard.termLoanQuoteSnapshotForClock(
                clockSeconds = world.clockSeconds,
                principal = 300_000_000L,
                years = 2L,
                credit = world.termLoanCredit(),
                quoteProvider = world::termLoanQuote,
            ),
        )
        world.advanceTicks(1_440L)

        val check = LoanQuoteGuard.validateTermLoanQuoteForClock(
            snapshot = snapshot,
            clockSeconds = world.clockSeconds,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertTrue("Expected updated quote after crossing midnight, got $check", check is TermLoanQuoteCheck.Updated)
        val updated = check as TermLoanQuoteCheck.Updated
        assertTrue(TermLoanQuoteChange.DUE_DAY_CHANGED in updated.reasons)
        assertEquals(snapshot.dueDay + 1L, updated.refreshed.dueDay)
        assertEquals(snapshot.principal, updated.refreshed.principal)
        assertEquals(1L, updated.refreshed.day)

        // All three languages provide distinct, non-empty notices.
        val en = checkNotNull(updated.noticeText(AdvisorLanguage.ENGLISH))
        val zh = checkNotNull(updated.noticeText(AdvisorLanguage.TRADITIONAL_CHINESE))
        val ja = checkNotNull(updated.noticeText(AdvisorLanguage.JAPANESE))
        assertTrue(en.contains("Quote updated"))
        assertTrue(zh.contains("報價已更新"))
        assertNotEquals(ja, en)

        // Guard refuses the stale quote without borrowing, then accepts the refreshed quote.
        val blocked = LoanQuoteGuard.takeTermLoanMatching(
            snapshot = snapshot,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
            quoteProvider = world::termLoanQuote,
            execute = { p, y -> world.takeTermLoan(p, y) },
        )
        assertFalse(blocked.check.isCurrent)
        assertFalse(blocked.executed)
        assertTrue(world.termLoans.isEmpty())
        assertEquals(zh, blocked.failureNotice?.text)
        assertNull(blocked.failureNotice?.fundsNeeded)

        val signed = LoanQuoteGuard.takeTermLoanMatching(
            snapshot = updated.refreshed,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.TRADITIONAL_CHINESE,
            quoteProvider = world::termLoanQuote,
            execute = { p, y -> world.takeTermLoan(p, y) },
        )
        assertEquals(TermLoanQuoteCheck.Current, signed.check)
        assertTrue(signed.executed)
        assertNull(signed.failureNotice)
        assertEquals(1, world.termLoans.size)
    }

    @Test
    fun termLoanQuoteCreditDropClampsAndRejectsStalePrincipal() {
        val world = LoanFixture(balance = 2_000_000_000L)
        val maxPrincipal = world.board().credit.maximumPrincipal
        assertEquals(990_000_000L, maxPrincipal)
        val snapshot = checkNotNull(
            LoanQuoteGuard.termLoanQuoteSnapshot(
                day = world.today,
                principal = maxPrincipal,
                years = 1L,
                credit = world.termLoanCredit(),
                quoteProvider = world::termLoanQuote,
            ),
        )

        // Another loan uses part of the credit limit while the player stayed on the panel.
        world.takeTermLoan(principal = 300_000_000L, years = 1L)
        val check = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = snapshot,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertTrue("Expected clamped principal update, got $check", check is TermLoanQuoteCheck.Updated)
        val updated = check as TermLoanQuoteCheck.Updated
        assertTrue(TermLoanQuoteChange.PRINCIPAL_CLAMPED in updated.reasons)
        assertTrue(updated.refreshed.principal < snapshot.principal)
        assertEquals(660_000_000L, updated.refreshed.principal)

        val blocked = LoanQuoteGuard.takeTermLoanMatching(
            snapshot = snapshot,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.ENGLISH,
            quoteProvider = world::termLoanQuote,
            execute = { p, y -> world.takeTermLoan(p, y) },
        )
        assertFalse(blocked.check.isCurrent)
        assertFalse(blocked.executed)
        assertEquals("stale confirmation must not sign a second loan", 1, world.termLoans.size)
        assertTrue(checkNotNull(blocked.failureNotice?.text).contains("available credit changed"))
    }

    @Test
    fun termLoanQuoteDetectsRateDriftAndUnavailableStates() {
        val world = LoanFixture()
        val live = checkNotNull(
            LoanQuoteGuard.termLoanQuoteSnapshot(
                day = world.today,
                principal = 300_000_000L,
                years = 2L,
                credit = world.termLoanCredit(),
                quoteProvider = world::termLoanQuote,
            ),
        )
        val staleRate = live.copy(rate = live.rate - 10L)
        val rateCheck = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = staleRate,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertTrue("Expected rate drift to trigger update", rateCheck is TermLoanQuoteCheck.Updated)
        val updated = rateCheck as TermLoanQuoteCheck.Updated
        assertTrue(TermLoanQuoteChange.RATE_CHANGED in updated.reasons)
        assertNotEquals(
            updated.noticeText(AdvisorLanguage.JAPANESE),
            updated.noticeText(AdvisorLanguage.ENGLISH),
        )

        // Free play makes the quote unavailable.
        world.managementMode = false
        val freeCheck = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertEquals(TermLoanQuoteCheck.Unavailable(TermLoanBlocked.FREE_PLAY), freeCheck)
        assertNotEquals(
            freeCheck.noticeText(AdvisorLanguage.JAPANESE),
            freeCheck.noticeText(AdvisorLanguage.ENGLISH),
        )

        // Exhausting credit limit makes the quote unavailable (NO_CREDIT).
        val exhausted = LoanFixture()
        exhausted.takeTermLoan(principal = exhausted.board().credit.maximumPrincipal, years = 1L)
        val noCredit = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = exhausted.today,
            unlimitedFunds = exhausted.unlimitedFunds,
            board = exhausted.board(),
            quoteProvider = exhausted::termLoanQuote,
        )
        assertEquals(TermLoanQuoteCheck.Unavailable(TermLoanBlocked.NO_CREDIT), noCredit)
        assertNotEquals(
            noCredit.noticeText(AdvisorLanguage.JAPANESE),
            noCredit.noticeText(AdvisorLanguage.ENGLISH),
        )
    }

    @Test
    fun termLoanEarlyRepaymentQuoteGuardHandlesMidnightAndShortfall() {
        val world = LoanFixture(balance = 2_000_000_000L, trainCost = 2_100_000_000L)
        world.takeTermLoan(principal = 300_000_000L, years = 2L)
        val snapshot = checkNotNull(
            LoanQuoteGuard.termLoanRepaymentSnapshotForClock(
                clockSeconds = world.clockSeconds,
                loanId = 1L,
                board = world.board(),
            ),
        )
        assertEquals(306_120_000L, snapshot.total)

        // Same-day advance stays valid.
        world.advanceTicks(15L)
        assertEquals(
            TermLoanRepaymentCheck.Current,
            LoanQuoteGuard.validateTermLoanRepaymentQuoteForClock(
                snapshot = snapshot,
                clockSeconds = world.clockSeconds,
                unlimitedFunds = world.unlimitedFunds,
                board = world.board(),
            ),
        )

        // Crossing 7 days changes elapsed days & early repayment cost.
        world.advanceTicks(7L * 1_440L)
        val staleCheck = LoanQuoteGuard.validateTermLoanRepaymentQuoteForClock(
            snapshot = snapshot,
            clockSeconds = world.clockSeconds,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
        )
        assertTrue("Expected updated repayment quote after 7 days, got $staleCheck", staleCheck is TermLoanRepaymentCheck.Updated)
        val updated = staleCheck as TermLoanRepaymentCheck.Updated
        assertTrue(updated.refreshed.total > snapshot.total)
        assertEquals(306_350_000L, updated.refreshed.total)
        assertNotEquals(
            updated.noticeText(AdvisorLanguage.JAPANESE),
            updated.noticeText(AdvisorLanguage.ENGLISH),
        )

        val blocked = LoanQuoteGuard.repayTermLoanEarlyMatching(
            snapshot = snapshot,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.ENGLISH,
            execute = world::repayTermLoanEarly,
        )
        assertFalse(blocked.check.isCurrent)
        assertFalse(blocked.executed)
        assertNull(blocked.failureNotice?.fundsNeeded)
        assertEquals(1, world.termLoans.size)

        // Insufficient cash after buying an expensive train is caught with shortfall.
        val cashShort = world.copy()
        cashShort.purchaseTrain()
        val shortOutcome = LoanQuoteGuard.repayTermLoanEarlyMatching(
            snapshot = updated.refreshed,
            today = cashShort.today,
            unlimitedFunds = cashShort.unlimitedFunds,
            board = cashShort.board(),
            language = AdvisorLanguage.ENGLISH,
            execute = cashShort::repayTermLoanEarly,
        )
        assertTrue("Expected insufficient funds, got ${shortOutcome.check}", shortOutcome.check is TermLoanRepaymentCheck.InsufficientFunds)
        val shortCheck = shortOutcome.check as TermLoanRepaymentCheck.InsufficientFunds
        assertTrue(shortCheck.shortfall > 0L)
        assertFalse(shortOutcome.executed)
        assertEquals(shortCheck.refreshed.total, shortOutcome.failureNotice?.fundsNeeded)
        assertNotEquals(
            shortCheck.noticeText(AdvisorLanguage.JAPANESE),
            shortCheck.noticeText(AdvisorLanguage.ENGLISH),
        )

        // Repaying with the refreshed quote succeeds, and a duplicate submission sees AlreadySettled.
        val repaid = LoanQuoteGuard.repayTermLoanEarlyMatching(
            snapshot = updated.refreshed,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.ENGLISH,
            execute = world::repayTermLoanEarly,
        )
        assertEquals(TermLoanRepaymentCheck.Current, repaid.check)
        assertTrue(repaid.executed)
        assertNull(repaid.failureNotice)
        assertTrue(world.termLoans.isEmpty())

        val duplicate = LoanQuoteGuard.repayTermLoanEarlyMatching(
            snapshot = updated.refreshed,
            today = world.today,
            unlimitedFunds = world.unlimitedFunds,
            board = world.board(),
            language = AdvisorLanguage.ENGLISH,
            execute = world::repayTermLoanEarly,
        )
        assertEquals(TermLoanRepaymentCheck.AlreadySettled, duplicate.check)
        assertFalse(duplicate.executed)
        assertNull(duplicate.failureNotice?.fundsNeeded)
        assertNotEquals(
            duplicate.check.noticeText(AdvisorLanguage.JAPANESE),
            duplicate.check.noticeText(AdvisorLanguage.ENGLISH),
        )
    }

    @Test
    fun revolvingLoanStepQuoteGuardRejectsDriftedInterest() {
        val world = LoanFixture()
        val live = checkNotNull(
            LoanQuoteGuard.loanStepQuoteSnapshotForClock(
                clockSeconds = world.clockSeconds,
                preview = world.loanPreview(),
                currentLoan = world.revolvingLoan,
            ),
        )
        assertEquals(
            LoanStepQuoteCheck.Current,
            LoanQuoteGuard.validateLoanStepQuote(snapshot = live, liveSnapshot = live),
        )

        val drifted = live.copy(dailyInterest = live.dailyInterest + 100L)
        val check = LoanQuoteGuard.validateLoanStepQuote(snapshot = drifted, liveSnapshot = live)
        assertTrue("Expected updated revolving loan quote, got $check", check is LoanStepQuoteCheck.Updated)
        val updated = check as LoanStepQuoteCheck.Updated
        assertEquals(live, updated.refreshed)
        assertNotEquals(
            updated.noticeText(AdvisorLanguage.JAPANESE),
            updated.noticeText(AdvisorLanguage.ENGLISH),
        )

        val blocked = LoanQuoteGuard.borrowLoanStepMatching(
            snapshot = drifted,
            liveSnapshot = live,
            language = AdvisorLanguage.ENGLISH,
            execute = world::borrowLoanStep,
        )
        assertFalse(blocked.check.isCurrent)
        assertFalse(blocked.executed)
        assertEquals(0L, world.revolvingLoan)

        val borrowed = LoanQuoteGuard.borrowLoanStepMatching(
            snapshot = updated.refreshed,
            liveSnapshot = live,
            language = AdvisorLanguage.ENGLISH,
            execute = world::borrowLoanStep,
        )
        assertEquals(LoanStepQuoteCheck.Current, borrowed.check)
        assertTrue(borrowed.executed)
        assertEquals(LoanQuoteGuard.LOAN_STEP, world.revolvingLoan)

        world.managementMode = false
        val liveFree = LoanQuoteGuard.loanStepQuoteSnapshot(
            day = world.today,
            preview = world.loanPreview(),
            currentLoan = world.revolvingLoan,
        )
        assertNull(liveFree)
        val unavailable = LoanQuoteGuard.validateLoanStepQuote(snapshot = live, liveSnapshot = liveFree)
        assertEquals(LoanStepQuoteCheck.Unavailable, unavailable)
        assertNotEquals(
            unavailable.noticeText(AdvisorLanguage.JAPANESE),
            unavailable.noticeText(AdvisorLanguage.ENGLISH),
        )
    }

    // MARK: - 2. Additional Boundary & Negative Tests

    @Test
    fun termLoanQuoteChangePriorityAndAllUnavailableBranches() {
        val world = LoanFixture(balance = 10_000_000_000L)
        val live = checkNotNull(
            LoanQuoteGuard.termLoanQuoteSnapshot(
                day = 0L,
                principal = 300_000_000L,
                years = 2L,
                credit = world.termLoanCredit(),
                quoteProvider = world::termLoanQuote,
            ),
        )
        assertEquals(live.principal + live.interest, live.total)

        // Interest drift alone triggers INTEREST_CHANGED and uses the rate/terms message.
        val staleInterest = live.copy(interest = live.interest - 100L)
        val interestCheck = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = staleInterest,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        ) as TermLoanQuoteCheck.Updated
        assertEquals(listOf(TermLoanQuoteChange.INTEREST_CHANGED), interestCheck.reasons)
        assertTrue(checkNotNull(interestCheck.noticeText(AdvisorLanguage.ENGLISH)).contains("rate or terms changed"))

        // Out-of-range years (0 and 15) clamp to 1..10 with TERMS_CHANGED.
        val zeroYears = live.copy(years = 0L)
        val clampedLow = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = zeroYears,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        ) as TermLoanQuoteCheck.Updated
        assertEquals(1L, clampedLow.refreshed.years)
        assertTrue(TermLoanQuoteChange.TERMS_CHANGED in clampedLow.reasons)

        val tooLongYears = live.copy(years = 15L)
        val clampedHigh = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = tooLongYears,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        ) as TermLoanQuoteCheck.Updated
        assertEquals(10L, clampedHigh.refreshed.years)
        assertTrue(TermLoanQuoteChange.TERMS_CHANGED in clampedHigh.reasons)

        // Priority: PRINCIPAL_CLAMPED beats DUE_DAY_CHANGED, which beats RATE_CHANGED.
        val clampedAndDate = TermLoanQuoteCheck.Updated(
            refreshed = live,
            reasons = listOf(TermLoanQuoteChange.DUE_DAY_CHANGED, TermLoanQuoteChange.PRINCIPAL_CLAMPED),
        )
        assertTrue(checkNotNull(clampedAndDate.noticeText(AdvisorLanguage.ENGLISH)).contains("available credit changed"))
        val dateAndRate = TermLoanQuoteCheck.Updated(
            refreshed = live,
            reasons = listOf(TermLoanQuoteChange.RATE_CHANGED, TermLoanQuoteChange.DUE_DAY_CHANGED),
        )
        assertTrue(checkNotNull(dateAndRate.noticeText(AdvisorLanguage.ENGLISH)).contains("the date moved on"))

        // Fallback branch: if direct quote fails and clamped quote happens to match all snapshot fields,
        // PRINCIPAL_CLAMPED is still appended so Updated never has empty reasons.
        var calls = 0
        val fallback = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = { p, y ->
                calls += 1
                if (calls == 1) null else world.termLoanQuote(p, y)
            },
        ) as TermLoanQuoteCheck.Updated
        assertEquals(listOf(TermLoanQuoteChange.PRINCIPAL_CLAMPED), fallback.reasons)

        // Unlimited funds with unblocked board returns Unavailable(null).
        val unlimitedCheck = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = 0L,
            unlimitedFunds = true,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertEquals(TermLoanQuoteCheck.Unavailable(null), unlimitedCheck)
        assertEquals(
            "報價已失效：目前無法申辦這筆定期貸款。",
            unlimitedCheck.noticeText(AdvisorLanguage.TRADITIONAL_CHINESE),
        )

        // Clamped quoteProvider returning null also yields Unavailable(board.blocked).
        val providerNull = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = { _, _ -> null },
        )
        assertEquals(TermLoanQuoteCheck.Unavailable(null), providerNull)

        // Full 50 slots returns Unavailable(TermLoanBlocked.FULL).
        repeat(LoanQuoteGuard.TERM_LOAN_SLOTS) {
            world.takeTermLoan(LoanQuoteGuard.LOAN_STEP, 1L)
        }
        val fullCheck = LoanQuoteGuard.validateTermLoanQuote(
            snapshot = live,
            today = 0L,
            unlimitedFunds = false,
            board = world.board(),
            quoteProvider = world::termLoanQuote,
        )
        assertEquals(TermLoanQuoteCheck.Unavailable(TermLoanBlocked.FULL), fullCheck)
        assertEquals(
            "報價已失效：定期貸款筆數已達上限。",
            fullCheck.noticeText(AdvisorLanguage.TRADITIONAL_CHINESE),
        )
    }

    @Test
    fun termLoanBoardPrincipalRoundingAndStepBoundaries() {
        val board = LoanFixture(balance = 2_000_000_000L).board()
        assertEquals(LoanQuoteGuard.LOAN_STEP..990_000_000L, board.principalChoices)
        assertEquals(300_000_000L, board.principal(forChoice = null))
        assertEquals(LoanQuoteGuard.LOAN_STEP, board.principal(forChoice = 0L))
        assertEquals(LoanQuoteGuard.LOAN_STEP, board.principal(forChoice = -5L))
        assertEquals(LoanQuoteGuard.LOAN_STEP, board.principal(forChoice = Long.MIN_VALUE))
        assertEquals(60_000_000L, board.principal(forChoice = 75_000_000L))
        assertEquals(990_000_000L, board.principal(forChoice = 5_000_000_000L))
        assertEquals(990_000_000L, board.principal(forChoice = Long.MAX_VALUE))

        val small = LoanFixture(balance = 200_000_000L).board()
        assertEquals(90_000_000L, small.principal(forChoice = null))

        val poor = LoanFixture(balance = 10_000L).board()
        assertEquals(TermLoanBlocked.NO_CREDIT, poor.blocked)
        assertNull(poor.principalChoices)
        assertNull(poor.principal(forChoice = null))
    }

    @Test
    fun earlyRepaymentGuardPrecedenceAndIndividualFieldDrifts() {
        val contract = TermLoanContract(
            id = 7L,
            principal = 300_000_000L,
            elapsedDays = 3L,
            interest = 6_200_000L,
            total = 306_200_000L,
            shortfall = 0L,
        )
        val board = TermLoanBoardSnapshot(
            contracts = listOf(contract),
            credit = TermLoanCredit(limit = 1_000_000_000L, outstanding = 330_600_000L, freeSlots = 49, maximumPrincipal = 660_000_000L),
            blocked = null,
        )
        assertNull(LoanQuoteGuard.termLoanRepaymentSnapshot(day = 3L, loanId = 999L, board = board))
        val snap = checkNotNull(LoanQuoteGuard.termLoanRepaymentSnapshot(day = 3L, loanId = 7L, board = board))
        assertTrue(snap.canRepay)

        // AlreadySettled beats unlimitedFunds when loan is gone.
        assertEquals(
            TermLoanRepaymentCheck.AlreadySettled,
            LoanQuoteGuard.validateTermLoanRepaymentQuote(
                snapshot = snap.copy(loanId = 999L),
                today = 3L,
                unlimitedFunds = true,
                board = board,
            ),
        )

        // Existing loan under unlimitedFunds returns Unavailable.
        assertEquals(
            TermLoanRepaymentCheck.Unavailable,
            LoanQuoteGuard.validateTermLoanRepaymentQuote(
                snapshot = snap,
                today = 3L,
                unlimitedFunds = true,
                board = board,
            ),
        )
        assertNotNull(TermLoanRepaymentCheck.Unavailable.noticeText(AdvisorLanguage.JAPANESE))

        // InsufficientFunds beats Updated when both shortfall > 0 and terms drifted.
        val shortAndDriftedBoard = board.copy(
            contracts = listOf(contract.copy(elapsedDays = 10L, interest = 6_500_000L, total = 306_500_000L, shortfall = 50_000_000L)),
        )
        val check = LoanQuoteGuard.validateTermLoanRepaymentQuote(
            snapshot = snap,
            today = 10L,
            unlimitedFunds = false,
            board = shortAndDriftedBoard,
        )
        assertTrue(check is TermLoanRepaymentCheck.InsufficientFunds)
        assertEquals(50_000_000L, (check as TermLoanRepaymentCheck.InsufficientFunds).shortfall)

        // Individual drifts in total, interest, elapsedDays, or principal each trigger Updated.
        for (drifted in listOf(
            snap.copy(total = snap.total - 100L),
            snap.copy(interest = snap.interest - 100L),
            snap.copy(elapsedDays = snap.elapsedDays - 1L),
            snap.copy(principal = snap.principal - 100L),
        )) {
            assertTrue(
                LoanQuoteGuard.validateTermLoanRepaymentQuote(drifted, today = 3L, unlimitedFunds = false, board = board)
                    is TermLoanRepaymentCheck.Updated,
            )
        }
    }

    @Test
    fun revolvingLoanStepGuardAmountDriftAndDayTolerance() {
        val snap = LoanStepQuoteSnapshot(
            day = 1L,
            amount = LoanQuoteGuard.LOAN_STEP,
            dailyInterest = 4_200L,
            currentLoan = 0L,
        )
        // Moving to day 2 or changing currentLoan while amount & dailyInterest stay equal is Current.
        val sameTermsLater = snap.copy(day = 2L, currentLoan = LoanQuoteGuard.LOAN_STEP)
        assertEquals(LoanStepQuoteCheck.Current, LoanQuoteGuard.validateLoanStepQuote(snap, sameTermsLater))

        // Changing amount triggers Updated.
        val amountChanged = snap.copy(amount = LoanQuoteGuard.LOAN_STEP * 2L)
        assertEquals(
            LoanStepQuoteCheck.Updated(amountChanged),
            LoanQuoteGuard.validateLoanStepQuote(snap, amountChanged),
        )
        assertNull(LoanStepQuoteCheck.Current.noticeText(AdvisorLanguage.ENGLISH))
    }

    @Test
    fun clockSecondsFloorDayAndDateAndRateFormatting() {
        assertEquals(0L, LoanQuoteGuard.floorDay(0L))
        assertEquals(0L, LoanQuoteGuard.floorDay(86_399L))
        assertEquals(1L, LoanQuoteGuard.floorDay(86_400L))
        assertEquals(-1L, LoanQuoteGuard.floorDay(-1L))
        assertEquals(-1L, LoanQuoteGuard.floorDay(-86_400L))
        assertEquals(-2L, LoanQuoteGuard.floorDay(-86_401L))

        assertEquals("5.00%", LoanQuoteGuard.rateText(500L))
        assertEquals("5.05%", LoanQuoteGuard.rateText(505L))
        assertEquals("5.10%", LoanQuoteGuard.rateText(510L))
        assertEquals("6.30%", LoanQuoteGuard.rateText(630L))

        assertEquals("Year 1 · Jan 1 (Mon)", LoanQuoteGuard.dueDateText(0L, AdvisorLanguage.ENGLISH))
        assertEquals("第 1 年 1 月 1 日（一）", LoanQuoteGuard.dueDateText(0L, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("1年目 · Jan1日（Mon）", LoanQuoteGuard.dueDateText(0L, AdvisorLanguage.JAPANESE))

        assertEquals("Year 3 · Jan 1 (Wed)", LoanQuoteGuard.dueDateText(730L, AdvisorLanguage.ENGLISH))
        assertEquals("第 3 年 1 月 1 日（三）", LoanQuoteGuard.dueDateText(730L, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("3年目 · Jan1日（Wed）", LoanQuoteGuard.dueDateText(730L, AdvisorLanguage.JAPANESE))

        assertEquals("Year 3 · Feb 29 (Sat)", LoanQuoteGuard.dueDateText(789L, AdvisorLanguage.ENGLISH))
        assertEquals("第 3 年 2 月 29 日（六）", LoanQuoteGuard.dueDateText(789L, AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("3年目 · Feb29日（Sat）", LoanQuoteGuard.dueDateText(789L, AdvisorLanguage.JAPANESE))
    }

    // MARK: - 3. Cross-Platform Zero-Drift Checks against Swift & Translation Tables

    private fun fnv1a64(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftLoanGuardTestAndEnumCaseIsHere() {
        val swiftTestsFile = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationTests/LegacyOpsUX1351Tests.swift").readText()
        val loanSection = swiftTestsFile
            .substringAfter("// MARK: - 1. Loan Stale-Quote Protection")
            .substringBefore("// MARK: - 2. Freight")
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(loanSection)
            .map { it.groupValues[1].lowercase() }
            .toSet()
        assertEquals(6, swiftTests.size)
        val kotlinTests = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name.lowercase() }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - kotlinTests)

        val swiftSource = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LoanQuoteGuard.swift").readText()
        val changeCases = Regex("""public enum TermLoanQuoteChange[^{]*\{(.*?)\}""", RegexOption.DOT_MATCHES_ALL)
            .find(swiftSource)!!.groupValues[1]
            .let { body -> Regex("""case (\w+)""").findAll(body).map { it.groupValues[1].lowercase() }.toList() }
        assertEquals(
            changeCases,
            TermLoanQuoteChange.entries.map { it.name.replace("_", "").lowercase() },
        )
    }

    @Test
    fun trilingualNoticeCopyMatchesSwiftAndJapaneseTables() {
        val jaTable = buildMap {
            for (shard in listOf("Japanese_P_S.swift", "Japanese_T_Z.swift")) {
                val text = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/$shard").readText()
                for (line in text.lines()) {
                    val tab = line.indexOf('\t')
                    if (tab > 0) put(line.substring(0, tab), line.substring(tab + 1))
                }
            }
        }
        fun renderJa(key: String, vararg args: String): String {
            var out = checkNotNull(jaTable[key]) { "Missing Japanese key: $key" }
            args.forEachIndexed { idx, value -> out = out.replace("{$idx}", value) }
            return out
        }

        val sample = TermLoanQuoteSnapshot(
            day = 0L,
            principal = 300_000_000L,
            years = 2L,
            rate = 510L,
            interest = 30_600_000L,
            dueDay = 730L,
            maximumPrincipal = 990_000_000L,
            freeSlots = 50,
        )
        val pText = AdvisorText.moneyText(sample.principal)
        val rText = LoanQuoteGuard.rateText(sample.rate)
        val dJa = renderJa("Year {0} · {1} {2} ({3})", "3", "Jan", "1", "Wed")
        val tText = AdvisorText.moneyText(sample.total)

        assertEquals(
            renderJa("Quote updated: available credit changed. Refreshed to {0} at {1} (due {2}, {3} in all). Confirm again to borrow.", pText, rText, dJa, tText),
            TermLoanQuoteCheck.Updated(sample, listOf(TermLoanQuoteChange.PRINCIPAL_CLAMPED)).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote updated: the date moved on. Refreshed to {0} at {1} (due {2}, {3} in all). Confirm again to borrow.", pText, rText, dJa, tText),
            TermLoanQuoteCheck.Updated(sample, listOf(TermLoanQuoteChange.DUE_DAY_CHANGED)).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote updated: rate or terms changed. Refreshed to {0} at {1} (due {2}, {3} in all). Confirm again to borrow.", pText, rText, dJa, tText),
            TermLoanQuoteCheck.Updated(sample, listOf(TermLoanQuoteChange.RATE_CHANGED)).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote expired: free play cannot sign a term loan."),
            TermLoanQuoteCheck.Unavailable(TermLoanBlocked.FREE_PLAY).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote expired: no term loan slots left."),
            TermLoanQuoteCheck.Unavailable(TermLoanBlocked.FULL).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote expired: no available credit left."),
            TermLoanQuoteCheck.Unavailable(TermLoanBlocked.NO_CREDIT).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote expired: this loan is no longer available."),
            TermLoanQuoteCheck.Unavailable(null).noticeText(AdvisorLanguage.JAPANESE),
        )

        val repay = TermLoanRepaymentSnapshot(0L, 1L, 300_000_000L, 7L, 6_350_000L, 306_350_000L, true)
        assertEquals(
            renderJa("Repayment quote updated: paying today now costs {0}. Confirm again to repay.", AdvisorText.moneyText(repay.total)),
            TermLoanRepaymentCheck.Updated(repay).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa(
                "Repayment quote updated: today's total is {0}, {1} short of cash.",
                AdvisorText.moneyText(repay.total),
                AdvisorText.moneyText(50_000_000L),
            ),
            TermLoanRepaymentCheck.InsufficientFunds(50_000_000L, repay).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("This term loan has already been settled."),
            TermLoanRepaymentCheck.AlreadySettled.noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Repayment quote expired: cannot repay early now."),
            TermLoanRepaymentCheck.Unavailable.noticeText(AdvisorLanguage.JAPANESE),
        )

        val step = LoanStepQuoteSnapshot(0L, 30_000_000L, 4_200L, 0L)
        assertEquals(
            renderJa(
                "Quote updated: borrowing {0} now adds {1} a day. Tap again to borrow.",
                AdvisorText.moneyText(step.amount),
                AdvisorText.moneyText(step.dailyInterest),
            ),
            LoanStepQuoteCheck.Updated(step).noticeText(AdvisorLanguage.JAPANESE),
        )
        assertEquals(
            renderJa("Quote expired: no further revolving loan is available now."),
            LoanStepQuoteCheck.Unavailable.noticeText(AdvisorLanguage.JAPANESE),
        )
    }

    @Test
    fun loanQuoteGuardHasNoAndroidImportsAndMatchesSwiftLock() {
        val kotlinSource = StringsAndWiringTestSources.source("LoanQuoteGuard.kt")
        assertFalse(kotlinSource.contains("import android."))
        assertFalse(kotlinSource.contains("import androidx."))

        val swiftSource = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/LoanQuoteGuard.swift").readText()
        val stripped = swiftSource.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        assertEquals(
            "LoanQuoteGuard.swift changed: port the change to Kotlin, then update this lock",
            "568cb48eeb58a507",
            fnv1a64(stripped),
        )
    }
}
