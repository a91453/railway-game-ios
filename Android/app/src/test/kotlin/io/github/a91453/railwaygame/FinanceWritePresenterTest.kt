package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import java.util.Locale
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2479: JVM tests for [FinanceWritePresenter], [FinanceWriteDesk], stale-quote
 * protection, fare/day-pass bounds, quick-repay step alignment, `formatCompactMoney` overflow
 * safety, trilingual `strings_finance.xml` parity, and zero-`!!` hygiene.
 */
class FinanceWritePresenterTest {
    private fun sample(name: String): ByteArray =
        requireNotNull(javaClass.getResourceAsStream("/economy/$name.json")) { name }.use { it.readBytes() }

    private fun books(save: String): EconomyDetail =
        requireNotNull(EconomyDetail.parse(sample("books-$save"))) { save }

    private fun sampleOffers(name: String = "offers"): TermLoanOffers =
        requireNotNull(TermLoanOffers.parse(sample(name))) { name }

    // region Reports, ledger, and combined debt summary

    @Test
    fun reports_coverAllFourPeriods_andBothStatements() {
        val detail = books(CLOSED_YEAR)
        for (period in FinancePeriod.entries) {
            val report = detail.reports[period]
            assertNotNull("$period report missing", report)
            val incomeRows = FinanceWritePresenter.presentReportRows(report, FinanceStatementMode.INCOME)
            assertTrue("$period income rows", incomeRows.any { it.kind == FinanceReportRowKind.FARE_REVENUE })
            assertTrue("$period operating profit", incomeRows.any { it.kind == FinanceReportRowKind.OPERATING_PROFIT && it.isTotal })
            assertTrue("$period net profit", incomeRows.any { it.kind == FinanceReportRowKind.NET_PROFIT && it.isTotal })

            val cashFlowRows = FinanceWritePresenter.presentReportRows(report, FinanceStatementMode.CASH_FLOW)
            assertEquals(
                listOf(
                    FinanceReportRowKind.OPERATING_CASH_FLOW,
                    FinanceReportRowKind.INVESTING_CASH_FLOW,
                    FinanceReportRowKind.FINANCING_CASH_FLOW,
                    FinanceReportRowKind.NET_CASH_FLOW,
                ),
                cashFlowRows.map { it.kind },
            )
            assertTrue(cashFlowRows.last().isTotal)
        }
        assertEquals(emptyList<FinanceReportRow>(), FinanceWritePresenter.presentReportRows(null, FinanceStatementMode.INCOME))
    }

    @Test
    fun ledger_ordersNewestFirst_andGeneratesCollisionFreeStableKeys() {
        val realBooks = books(CLOSED_YEAR)
        val rows = FinanceWritePresenter.presentLedger(realBooks.ledger, limit = 15)
        assertEquals(15, rows.size)
        assertEquals(rows.size, rows.map { it.stableKey }.toSet().size)
        assertEquals(realBooks.ledger.last().amount.amount, rows.first().amountCents)

        val duplicate = LedgerEntry(
            kind = LedgerEntry.Kind.HOURLY_NET,
            time = GameTime(86_400L * 2L + 3_600L * 9L + 60L * 30L),
            amount = Money(12_500L),
            breakdown = emptyList(),
        )
        val deduped = FinanceWritePresenter.presentLedger(listOf(duplicate, duplicate))
        assertEquals(2, deduped.size)
        assertEquals(3L, deduped[0].dayNumber)
        assertEquals(9, deduped[0].hour)
        assertEquals(30, deduped[0].minute)
        assertTrue(deduped[0].stableKey != deduped[1].stableKey)
        assertEquals(emptyList<FinanceLedgerRow>(), FinanceWritePresenter.presentLedger(listOf(duplicate), limit = 0))
    }

    @Test
    fun debtSummary_includesTermLoansAndGuardsOverflow() {
        val detail = books(TERM_LOANS)
        val debt = FinanceWritePresenter.debtSummary(detail)
        assertEquals(2, debt.termLoanCount)
        assertTrue(debt.termLoanPrincipalCents > 0L)
        assertTrue(debt.termLoanTotalDueCents > debt.termLoanPrincipalCents)
        assertEquals(debt.revolvingOwedCents + debt.termLoanTotalDueCents, debt.combinedOwedCents)
        assertTrue(debt.hasAnyDebt)

        val extreme = detail.copy(
            loan = detail.loan.copy(owed = Money(Long.MAX_VALUE - 10L)),
        )
        val saturated = FinanceWritePresenter.debtSummary(extreme)
        assertEquals(Long.MAX_VALUE, saturated.combinedOwedCents)
    }

    // endregion

    // region Fares & Day Pass

    @Test
    fun fares_flatAndDistanceScaling_matchIosBoundsAndDefaults() {
        val baseline = FareRules.STANDARD_FARE // NT$15 (1,500 cents)
        assertEquals(1_500L, FinanceWritePresenter.flatStart(FareRules.Flat(Money(1_500L)), baseline))
        assertEquals(1_500L, FinanceWritePresenter.flatStart(FareRules.Distance(FareRules.STANDARD_BANDS), baseline))
        assertEquals(10_000L, FinanceWritePresenter.flatStart(FareRules.Flat(Money(99_999L)), baseline))
        assertEquals(0L, FinanceWritePresenter.flatStart(FareRules.Flat(Money(-500L)), baseline))

        assertEquals(1_100L, FinanceWritePresenter.bandStart(FareRules.Flat(Money(1_500L)), baseline))
        assertEquals(1_100L, FinanceWritePresenter.bandStart(FareRules.Distance(FareRules.STANDARD_BANDS), baseline))

        val cityDefault = FinanceWritePresenter.distanceBands(Money(1_100L), baseline)
        assertEquals(FareRules.standardBands(baseline), cityDefault)

        val doubled = FinanceWritePresenter.distanceBands(Money(2_200L), baseline)
        assertEquals(5, doubled.size)
        assertEquals(Money(2_200L), doubled[0].fare)
        assertEquals(Money(2_800L), doubled[1].fare)
        assertEquals(Money(4_800L), doubled[4].fare)
        assertTrue(FareRules.Distance(doubled).isValid)

        // Boundary stepping never escapes valid ranges or overflows.
        assertEquals(0L, FinanceWritePresenter.stepFlatFare(0L, -100L))
        assertEquals(10_000L, FinanceWritePresenter.stepFlatFare(10_000L, 100L))
        assertEquals(100L, FinanceWritePresenter.stepBandStart(100L, -500L))
        assertEquals(30_000L, FinanceWritePresenter.stepBandStart(30_000L, 500L))
        assertEquals("0", FinanceWritePresenter.formatKilometres(0L))
        assertEquals("6", FinanceWritePresenter.formatKilometres(6_000L))
        assertEquals("1.5", FinanceWritePresenter.formatKilometres(1_500L))
        assertEquals(100, FinanceWritePresenter.demandRetentionPercent(baseline, baseline))
        assertTrue(FinanceWritePresenter.demandRetentionPercent(Money(6_000L), baseline) < 50)
    }

    @Test
    fun dayPass_validatesWholeDollarsBoundsAndAvailability() {
        val detail = books(DAY_PASS)
        val view = FinanceWritePresenter.presentDayPass(detail)
        assertTrue(view.isOnSale)
        assertNotNull(view.currentPriceCents)
        assertFalse("same price cannot re-apply", view.canApplyPrice(view.currentPriceCents!!))
        assertFalse("fractional dollars rejected", FinanceWritePresenter.isValidDayPassPrice(1_550L))
        assertFalse("below NT$1 rejected", FinanceWritePresenter.isValidDayPassPrice(0L))
        assertFalse("above NT$500 rejected", FinanceWritePresenter.isValidDayPassPrice(50_100L))
        assertTrue(FinanceWritePresenter.isValidDayPassPrice(1_500L))
        assertEquals(Money(100L), FinanceWritePresenter.sellableDayPassPrice(-500L))
        assertEquals(Money(50_000L), FinanceWritePresenter.sellableDayPassPrice(99_999L))
        assertEquals(Money(1_600L), FinanceWritePresenter.sellableDayPassPrice(1_550L))
        assertEquals(100L, FinanceWritePresenter.stepDayPassPrice(100L, -1_000L))
        assertEquals(50_000L, FinanceWritePresenter.stepDayPassPrice(50_000L, 1_000L))

        val unavailable = detail.copy(dayPass = detail.dayPass.copy(isAvailable = false))
        assertFalse(FinanceWritePresenter.presentDayPass(unavailable).canApplyPrice(2_000L))
    }

    // endregion

    // region Revolving & Term Loans

    @Test
    fun revolvingLoan_quickRepayOptionsAreAlwaysWholeStepsAndRespectCashAndUnlimitedFunds() {
        val base = books(CLOSED_YEAR)
        val step = base.loan.step.amount // NT$300,000 = 30,000,000 cents

        // 10 steps owed -> 1 step (10% deduped with 1 step), 5 steps (half), 10 steps (full)
        val tenSteps = base.copy(
            cash = Money(6L * step),
            unlimitedFunds = false,
            loan = base.loan.copy(owed = Money(10L * step)),
        )
        val options10 = FinanceWritePresenter.revolvingRepayOptions(tenSteps)
        assertEquals(listOf(step, 5L * step, 10L * step), options10.map { it.amount.amount })
        assertEquals(listOf(true, true, false), options10.map { it.canAfford })
        for (opt in options10) assertEquals(0L, opt.amount.amount % step)

        // 20 steps owed -> 1 step, 2 steps (10%), 10 steps (half), 20 steps (full)
        val twentySteps = tenSteps.copy(loan = base.loan.copy(owed = Money(20L * step)))
        val options20 = FinanceWritePresenter.revolvingRepayOptions(twentySteps)
        assertEquals(
            listOf(RevolvingRepayPreset.ONE_STEP, RevolvingRepayPreset.TEN_PERCENT, RevolvingRepayPreset.HALF, RevolvingRepayPreset.FULL),
            options20.map { it.preset },
        )
        assertEquals(listOf(step, 2L * step, 10L * step, 20L * step), options20.map { it.amount.amount })

        // 1 step owed -> single FULL button (no duplicate 1-step button)
        val oneStep = tenSteps.copy(loan = base.loan.copy(owed = Money(step)))
        val options1 = FinanceWritePresenter.revolvingRepayOptions(oneStep)
        assertEquals(listOf(RevolvingRepayPreset.FULL), options1.map { it.preset })
        assertEquals(listOf(step), options1.map { it.amount.amount })

        // Unlimited funds disables borrowing and hides/blocks repayment
        val unlimited = tenSteps.copy(unlimitedFunds = true)
        val unlimitedState = FinanceWritePresenter.presentRevolvingLoan(unlimited)
        assertFalse(unlimitedState.canBorrow)
        assertEquals(RevolvingBorrowDisabledReason.UNLIMITED_FUNDS, unlimitedState.borrowDisabledReason)
        assertTrue(unlimitedState.repayOptions.isEmpty())

        // Free play disables borrowing
        val freePlay = tenSteps.copy(mode = EconomyMode.FREE)
        assertEquals(RevolvingBorrowDisabledReason.FREE_PLAY, FinanceWritePresenter.presentRevolvingLoan(freePlay).borrowDisabledReason)
    }

    @Test
    fun termLoans_presentOffersStaleDetectionBlockedReasonsAndEarlyRepay() {
        val detail = books(TERM_LOANS)
        val offers = sampleOffers()
        val alignedDetail = detail.copy(
            day = offers.day,
            credit = offers.credit,
            blocked = null,
            unlimitedFunds = false,
        )
        val presented = FinanceWritePresenter.presentTermLoans(alignedDetail, offers.principal, offers)
        assertTrue(presented.canBorrowNew)
        assertFalse(presented.offersStale)
        assertEquals(10, presented.offers.size)
        assertEquals(offers.contractId, presented.offersContractId)
        assertEquals(2, presented.contracts.size)
        assertTrue(presented.offers.all { it.monthlyEquivalentInterestCents > 0L && it.totalDueCents > it.snapshot.principal })

        // Day moved past midnight -> offers marked stale so player must refresh before signing
        val nextDay = alignedDetail.copy(day = offers.day + 1L)
        assertTrue(FinanceWritePresenter.presentTermLoans(nextDay, offers.principal, offers).offersStale)

        // Blocked reasons disable new borrowing
        for (reason in TermLoanBlocked.entries) {
            val blocked = alignedDetail.copy(blocked = reason)
            val state = FinanceWritePresenter.presentTermLoans(blocked, offers.principal, offers)
            assertFalse("$reason", state.canBorrowNew)
            assertTrue("$reason", state.offers.isEmpty())
        }

        // Unlimited funds disables borrowing AND early repayment on active contracts
        val unlimited = alignedDetail.copy(unlimitedFunds = true)
        val unlimitedState = FinanceWritePresenter.presentTermLoans(unlimited, offers.principal, offers)
        assertFalse(unlimitedState.canBorrowNew)
        assertTrue(unlimitedState.contracts.none { it.canRepayNow })

        // Principal stepping stays aligned and bounded
        val board = alignedDetail.termLoanBoard
        val steppedDown = FinanceWritePresenter.stepTermPrincipal(LoanQuoteGuard.LOAN_STEP, -5L, board)
        assertEquals(LoanQuoteGuard.LOAN_STEP, steppedDown)
        val steppedUp = FinanceWritePresenter.stepTermPrincipal(board.credit.maximumPrincipal, 5L, board)
        assertEquals(board.credit.maximumPrincipal, steppedUp)
    }

    // endregion

    // region FinanceWriteDesk round-trip tests with fake EconomyCore

    private class FakeEconomyCore(
        var currentDetail: EconomyDetail,
        var currentOffers: TermLoanOffers,
    ) : EconomyCore {
        var nextFaresAnswer: EconomyAnswer = EconomyAnswer.DONE
        var nextDayPassAnswer: EconomyAnswer = EconomyAnswer.DONE
        var nextBorrowAnswer: EconomyAnswer = EconomyAnswer.DONE
        var nextRepayAnswer: EconomyAnswer = EconomyAnswer.DONE
        var nextTakeTermAnswer: EconomyAnswer = EconomyAnswer.DONE
        var nextRepayTermAnswer: EconomyAnswer = EconomyAnswer.DONE

        var detailReads: Int = 0
        var offerReads: Int = 0
        var lastFares: FareRules? = null
        var lastDayPass: Money? = null
        var dayPassCalls: Int = 0
        var lastBorrow: LoanStepQuoteSnapshot? = null
        var lastRepay: Pair<Money, Money>? = null
        var lastTakeTerm: Pair<TermLoanQuoteSnapshot, Long>? = null
        var lastRepayTerm: TermLoanRepaymentSnapshot? = null

        override fun detail(world: Long): EconomyDetail {
            detailReads += 1
            return currentDetail
        }

        override fun termLoanOffers(world: Long, principal: Long): TermLoanOffers {
            offerReads += 1
            return currentOffers.copy(principal = principal)
        }

        override fun setFares(world: Long, rules: FareRules): EconomyAnswer {
            lastFares = rules
            if (nextFaresAnswer == EconomyAnswer.DONE) {
                currentDetail = currentDetail.copy(fares = rules, faresAreSet = true)
            }
            return nextFaresAnswer
        }

        override fun setDayPass(world: Long, price: Money?): EconomyAnswer {
            dayPassCalls += 1
            lastDayPass = price
            if (nextDayPassAnswer == EconomyAnswer.DONE) {
                currentDetail = currentDetail.copy(dayPass = currentDetail.dayPass.copy(price = price))
            }
            return nextDayPassAnswer
        }

        override fun borrow(world: Long, shown: LoanStepQuoteSnapshot): EconomyAnswer {
            lastBorrow = shown
            if (nextBorrowAnswer == EconomyAnswer.DONE) {
                currentDetail = currentDetail.copy(
                    cash = Money(currentDetail.cash.amount + shown.amount),
                    loan = currentDetail.loan.copy(owed = Money(currentDetail.loan.owed.amount + shown.amount)),
                )
            }
            return nextBorrowAnswer
        }

        override fun repay(world: Long, amount: Money, shownOwed: Money): EconomyAnswer {
            lastRepay = amount to shownOwed
            if (nextRepayAnswer == EconomyAnswer.DONE) {
                currentDetail = currentDetail.copy(
                    cash = Money(currentDetail.cash.amount - amount.amount),
                    loan = currentDetail.loan.copy(owed = Money(currentDetail.loan.owed.amount - amount.amount)),
                )
            }
            return nextRepayAnswer
        }

        override fun takeTermLoan(world: Long, shown: TermLoanQuoteSnapshot, contractId: Long): EconomyAnswer {
            lastTakeTerm = shown to contractId
            if (nextTakeTermAnswer == EconomyAnswer.DONE) {
                currentOffers = currentOffers.copy(contractId = contractId + 1L)
            }
            return nextTakeTermAnswer
        }

        override fun repayTermLoan(world: Long, shown: TermLoanRepaymentSnapshot): EconomyAnswer {
            lastRepayTerm = shown
            return nextRepayTermAnswer
        }
    }

    @Test
    fun financeWriteDesk_roundTripsAllCommands_andHandlesStaleQuotesAndReset() {
        val core = FakeEconomyCore(books(TERM_LOANS), sampleOffers())
        val desk = FinanceWriteDesk(core)

        // Initial refresh
        assertNotNull(desk.refreshDetail(1L))
        assertNotNull(desk.detail.value)

        // Fares: flat, distance, and invalid rejected before hitting bridge
        val flatOutcome = desk.setFares(1L, FareRules.Flat(Money(2_000L)))
        assertTrue(flatOutcome.mutated)
        assertEquals(FeedbackKind.FINANCE_FARES_FLAT_UPDATED, flatOutcome.feedbackKind)
        assertEquals(FareRules.Flat(Money(2_000L)), desk.detail.value?.fares)

        val distRules = FareRules.Distance(FinanceWritePresenter.distanceBands(Money(1_500L), Money(1_500L)))
        val distOutcome = desk.setFares(1L, distRules)
        assertTrue(distOutcome.mutated)
        assertEquals(FeedbackKind.FINANCE_FARES_DISTANCE_UPDATED, distOutcome.feedbackKind)

        core.lastFares = null
        val invalidFares = desk.setFares(1L, FareRules.Flat(Money(-100L)))
        assertFalse(invalidFares.mutated)
        assertEquals(FeedbackKind.FINANCE_INVALID_AMOUNT, invalidFares.feedbackKind)
        assertNull("invalid fares must not reach native bridge", core.lastFares)

        // Day pass: enable, disable, invalid fractional cents rejected upfront
        val passOn = desk.setDayPass(1L, Money(4_500L))
        assertTrue(passOn.mutated)
        assertEquals(FeedbackKind.FINANCE_DAY_PASS_ENABLED, passOn.feedbackKind)
        assertEquals(Money(4_500L), desk.detail.value?.dayPass?.price)

        val passOff = desk.setDayPass(1L, null)
        assertTrue(passOff.mutated)
        assertEquals(FeedbackKind.FINANCE_DAY_PASS_DISABLED, passOff.feedbackKind)
        assertNull(desk.detail.value?.dayPass?.price)

        val callsBeforeInvalid = core.dayPassCalls
        val invalidPass = desk.setDayPass(1L, Money(1_550L))
        assertFalse(invalidPass.mutated)
        assertEquals(FeedbackKind.FINANCE_INVALID_AMOUNT, invalidPass.feedbackKind)
        assertEquals(callsBeforeInvalid, core.dayPassCalls)

        // Revolving borrow: success and stale quote refresh
        val stepQuote = requireNotNull(desk.detail.value?.loanStepQuote)
        val borrowOk = desk.borrowRevolving(1L, stepQuote)
        assertTrue(borrowOk.mutated)
        assertEquals(FeedbackKind.FINANCE_LOAN_BORROWED, borrowOk.feedbackKind)

        core.nextBorrowAnswer = EconomyAnswer.STALE_QUOTE
        val readsBeforeStale = core.detailReads
        val borrowStale = desk.borrowRevolving(1L, stepQuote)
        assertFalse(borrowStale.mutated)
        assertEquals(FeedbackKind.FINANCE_QUOTE_STALE, borrowStale.feedbackKind)
        assertEquals(FeedbackTone.WARNING, borrowStale.feedbackTone)
        assertTrue("stale quote must auto-refresh books", core.detailReads > readsBeforeStale)

        // Revolving repay: success + insufficient funds + invalid zero
        val owedNow = requireNotNull(desk.detail.value?.loan?.owed)
        val repayOk = desk.repayRevolving(1L, Money(LoanQuoteGuard.LOAN_STEP), owedNow)
        assertTrue(repayOk.mutated)
        assertEquals(FeedbackKind.FINANCE_LOAN_REPAID, repayOk.feedbackKind)

        core.nextRepayAnswer = EconomyAnswer.INSUFFICIENT_FUNDS
        assertEquals(FeedbackKind.FINANCE_INSUFFICIENT_FUNDS, desk.repayRevolving(1L, Money(LoanQuoteGuard.LOAN_STEP), owedNow).feedbackKind)
        assertEquals(FeedbackKind.FINANCE_INVALID_AMOUNT, desk.repayRevolving(1L, Money.ZERO, owedNow).feedbackKind)

        // Term loans: fetch offers, sign, stale quote refreshes offers, early repay
        val offers = requireNotNull(desk.requestTermLoanOffers(1L, 10L * LoanQuoteGuard.LOAN_STEP))
        val snap3 = requireNotNull(offers.snapshot(3L))
        val signOk = desk.takeTermLoan(1L, snap3, offers.contractId)
        assertTrue(signOk.mutated)
        assertEquals(FeedbackKind.FINANCE_TERM_LOAN_SIGNED, signOk.feedbackKind)
        assertEquals(3, signOk.numericValue)
        assertEquals(offers.contractId + 1L, desk.termLoanOffers.value?.contractId)

        core.nextTakeTermAnswer = EconomyAnswer.STALE_QUOTE
        val offerReadsBefore = core.offerReads
        val signStale = desk.takeTermLoan(1L, snap3, offers.contractId)
        assertFalse(signStale.mutated)
        assertEquals(FeedbackKind.FINANCE_QUOTE_STALE, signStale.feedbackKind)
        assertTrue("stale term quote must refresh offers", core.offerReads > offerReadsBefore)

        val repaySnap = requireNotNull(
            LoanQuoteGuard.termLoanRepaymentSnapshot(
                core.currentDetail.day,
                core.currentDetail.contracts.first().loan.id,
                core.currentDetail.termLoanBoard,
            ),
        )
        assertEquals(FeedbackKind.FINANCE_TERM_LOAN_REPAID, desk.repayTermLoan(1L, repaySnap).feedbackKind)
        core.nextRepayTermAnswer = EconomyAnswer.GONE
        assertEquals(FeedbackKind.FINANCE_LOAN_ALREADY_SETTLED, desk.repayTermLoan(1L, repaySnap).feedbackKind)

        // Reset clears cached books & offers (used when swapping saves/worlds)
        desk.reset()
        assertNull(desk.detail.value)
        assertNull(desk.termLoanOffers.value)
    }

    // endregion

    // region Overflow safety, architecture purity, wiring, and trilingual resources

    @Test
    fun formatCompactMoney_handlesLongMinValueWithoutDoubleMinus() {
        val formatted = formatCompactMoney(Long.MIN_VALUE, Locale.US)
        assertTrue("starts with single minus: $formatted", formatted.startsWith("-NT$"))
        assertFalse("must not contain double minus: $formatted", formatted.contains("--"))
    }

    @Test
    fun financePresenterIsPureKotlin_andTouchedFinanceFilesHaveZeroBangBang() {
        val presenter = StringsAndWiringTestSources.source("FinanceWritePresenter.kt")
        assertFalse("no android imports", Regex("""\bandroidx?\.""").containsMatchIn(presenter))
        assertFalse("no !! in FinanceWritePresenter.kt", presenter.contains("!!"))
        assertFalse("no .single() in FinanceWritePresenter.kt", presenter.contains(".single("))

        val controls = StringsAndWiringTestSources.source("ui/panels/FinanceWriteControls.kt")
        assertFalse("no !! in FinanceWriteControls.kt", controls.contains("!!"))
        assertFalse("no .single() in FinanceWriteControls.kt", controls.contains(".single("))

        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertFalse("no !! left in OperationalPanels.kt", panels.contains("!!"))
        assertFalse("no .single() in OperationalPanels.kt", panels.contains(".single("))

        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("economyDetail exposed", "internal val economyDetail: StateFlow<EconomyDetail?>" in session)
        assertTrue("termLoanOffers exposed", "internal val termLoanOffers: StateFlow<TermLoanOffers?>" in session)
        assertTrue("economyDesk reset on world swap", "economyDesk.reset()" in session)
        for (method in listOf(
            "internal fun refreshEconomyDetail()",
            "internal fun requestTermLoanOffers(principalCents: Long, worldEpoch: Long)",
            "internal fun setFares(rules: FareRules, worldEpoch: Long)",
            "internal fun setDayPass(price: Money?, worldEpoch: Long)",
            "internal fun borrowRevolvingLoan(shown: LoanStepQuoteSnapshot, worldEpoch: Long)",
            "internal fun repayRevolvingLoan(amount: Money, shownOwed: Money, worldEpoch: Long)",
            "internal fun takeTermLoan(shown: TermLoanQuoteSnapshot, contractId: Long, worldEpoch: Long)",
            "internal fun repayTermLoan(shown: TermLoanRepaymentSnapshot, worldEpoch: Long)",
        )) {
            assertTrue("GameSession missing $method", method in session)
        }
        val expectedFinanceKinds = FeedbackKind.entries.filter { it.name.startsWith("FINANCE_") }.toSet()
        assertEquals(15, expectedFinanceKinds.size)
        val interactivePanels = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        for (kind in expectedFinanceKinds) {
            assertTrue("InteractivePanels missing ${kind.name}", "FeedbackKind.${kind.name}" in interactivePanels)
        }

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue("GameScreen wires financeWrite to FinancePanelLeaf", "financeWrite = ops.financeWrite," in screen)
    }

    @Test
    fun stringsFinance_trilingualParity_matchingFormatArgs_andAllKeysUsed() {
        val mainDir = StringsAndWiringTestSources.mainDir()
        val folders = listOf("values", "values-zh-rTW", "values-ja")
        val tables = folders.associateWith { folder -> parseFinanceResources(File(mainDir, "res/$folder/strings_finance.xml")) }
        val en = tables.getValue("values")
        assertTrue("expected comprehensive finance strings, got ${en.strings.size}", en.strings.size >= 100)
        assertTrue("expected finance plurals", en.plurals.size >= 3)

        val argPattern = Regex("""%\d+\$(?:0\d+)?[sd%]|%%""")
        for (folder in folders.drop(1)) {
            val table = tables.getValue(folder)
            assertEquals("$folder string keys", en.strings.keys, table.strings.keys)
            assertEquals("$folder plural keys", en.plurals.keys, table.plurals.keys)
            for ((key, enVal) in en.strings) {
                val otherVal = table.strings.getValue(key)
                assertTrue("$folder/$key blank", otherVal.isNotBlank())
                val enArgs = argPattern.findAll(enVal).map { it.value }.sorted().toList()
                val otherArgs = argPattern.findAll(otherVal).map { it.value }.sorted().toList()
                assertEquals("$folder/$key format args mismatch", enArgs, otherArgs)
            }
            for ((key, enItems) in en.plurals) {
                val otherItems = table.plurals.getValue(key)
                assertTrue("$folder/$key empty", otherItems.isNotEmpty())
                val enArgs = argPattern.findAll(enItems.getValue("other")).map { it.value }.sorted().toList()
                val otherArgs = argPattern.findAll(otherItems.getValue("other")).map { it.value }.sorted().toList()
                assertEquals("$folder/$key plural args mismatch", enArgs, otherArgs)
            }
        }

        val uiSources = StringsAndWiringTestSources.source("ui/panels/FinanceWriteControls.kt") +
            StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt") +
            StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        for (key in en.strings.keys) {
            assertTrue("R.string.$key is unused", "R.string.$key" in uiSources)
        }
        for (key in en.plurals.keys) {
            assertTrue("R.plurals.$key is unused", "R.plurals.$key" in uiSources)
        }
    }

    private data class ResourceTable(
        val strings: Map<String, String>,
        val plurals: Map<String, Map<String, String>>,
    )

    private fun parseFinanceResources(file: File): ResourceTable {
        assertTrue("${file.path} must exist", file.isFile)
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val strings = LinkedHashMap<String, String>()
        val stringNodes = doc.getElementsByTagName("string")
        for (i in 0 until stringNodes.length) {
            val el = stringNodes.item(i) as Element
            strings[el.getAttribute("name")] = el.textContent
        }
        val plurals = LinkedHashMap<String, Map<String, String>>()
        val pluralNodes = doc.getElementsByTagName("plurals")
        for (i in 0 until pluralNodes.length) {
            val el = pluralNodes.item(i) as Element
            val items = LinkedHashMap<String, String>()
            val itemNodes = el.getElementsByTagName("item")
            for (j in 0 until itemNodes.length) {
                val item = itemNodes.item(j) as Element
                items[item.getAttribute("quantity")] = item.textContent
            }
            plurals[el.getAttribute("name")] = items
        }
        return ResourceTable(strings, plurals)
    }

    private companion object {
        const val CLOSED_YEAR = "v16-assets-closed-year"
        const val DAY_PASS = "v68-day-pass"
        const val TERM_LOANS = "v93-term-loans"
    }
}
