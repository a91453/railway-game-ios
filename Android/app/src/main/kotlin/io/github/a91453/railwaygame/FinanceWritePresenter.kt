package io.github.a91453.railwaygame

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/*
 * Decision 2479: pure-Kotlin financial presentation, validation, and GameCore-thread
 * command coordination for Decision 2475's [EconomyBridge]. Strictly free of Android
 * and Compose dependencies so every rule, quote guard, fare calculation, and state
 * transition is verified on the JVM.
 *
 * GameCore remains the single authority for all balances, fares, day passes, and loans.
 * Every monetary figure is whole cents (`Long`).
 */

/** Which sub-view of the finance panel is active. */
internal enum class FinancePanelTab {
    OVERVIEW_REPORTS,
    FARES_PASS,
    LOANS,
}

/** Which financial statement is shown for the chosen [FinancePeriod]. */
internal enum class FinanceStatementMode {
    INCOME,
    CASH_FLOW,
}

/** One semantic line of an income or cash-flow statement; the UI supplies localized text. */
internal enum class FinanceReportRowKind {
    FARE_REVENUE,
    FREIGHT_REVENUE,
    PROPERTY_REVENUE,
    OPERATING_COST,
    MAINTENANCE_COST,
    ENERGY_COST,
    STAFF_COST,
    PROPERTY_COST,
    OPERATING_PROFIT,
    INTEREST_COST,
    DEPRECIATION_WRITE_OFF,
    REALIZED_GAIN,
    TAX_COST,
    NET_PROFIT,
    OPERATING_CASH_FLOW,
    INVESTING_CASH_FLOW,
    FINANCING_CASH_FLOW,
    NET_CASH_FLOW,
}

internal data class FinanceReportRow(
    val kind: FinanceReportRowKind,
    val currentCents: Long,
    val previousCents: Long,
    val isTotal: Boolean = false,
    val isExpense: Boolean = false,
)

/** One ledger entry prepared for display, newest first, with a stable Compose key. */
internal data class FinanceLedgerRow(
    val stableKey: String,
    val kind: LedgerEntry.Kind,
    /** 1-based game day (`floorDay + 1`). */
    val dayNumber: Long,
    val hour: Int,
    val minute: Int,
    val amountCents: Long,
    val breakdownCount: Int,
)

/** Combined revolving + term-loan debt snapshot (fixes [WorldEconomySummary] omitting term loans). */
internal data class FinanceDebtSummary(
    val revolvingOwedCents: Long,
    val termLoanCount: Int,
    val termLoanPrincipalCents: Long,
    val termLoanTotalDueCents: Long,
    val combinedOwedCents: Long,
) {
    val hasAnyDebt: Boolean get() = revolvingOwedCents > 0L || termLoanCount > 0
}

/** Quick repayment preset for the revolving loan, always aligned to whole loan steps. */
internal enum class RevolvingRepayPreset {
    ONE_STEP,
    TEN_PERCENT,
    HALF,
    FULL,
}

internal data class RevolvingRepayOption(
    val preset: RevolvingRepayPreset,
    val amount: Money,
    val canAfford: Boolean,
)

/** Why borrowing a revolving loan step is currently unavailable. */
internal enum class RevolvingBorrowDisabledReason {
    UNLIMITED_FUNDS,
    FREE_PLAY,
    AT_MAXIMUM,
    UNAVAILABLE,
}

internal data class RevolvingLoanViewState(
    val owedCents: Long,
    val maximumCents: Long,
    val stepCents: Long,
    val rateBasisPoints: Long,
    val rateText: String,
    val yearDays: Long,
    val dailyInterestCents: Long,
    val utilizationFraction: Float,
    val unlimitedFunds: Boolean,
    val isManagementMode: Boolean,
    val nextStepQuote: LoanStepQuoteSnapshot?,
    val borrowDisabledReason: RevolvingBorrowDisabledReason?,
    val repayOptions: List<RevolvingRepayOption>,
) {
    val canBorrow: Boolean get() = borrowDisabledReason == null && nextStepQuote != null
    val canRepayAny: Boolean get() = repayOptions.any { it.canAfford }
}

/** One offered maturity option (1–10 years) for a requested term loan principal. */
internal data class TermLoanOptionRow(
    val years: Long,
    val rateBasisPoints: Long,
    val rateText: String,
    val interestCents: Long,
    val totalDueCents: Long,
    /** Average monthly interest equivalent over `years * 12` months (paid as one lump sum at maturity). */
    val monthlyEquivalentInterestCents: Long,
    val dueDay: Long,
    val snapshot: TermLoanQuoteSnapshot,
)

/** One active term-loan contract with early-repayment terms and snapshot. */
internal data class TermLoanContractRow(
    val loanId: Long,
    val principalCents: Long,
    val totalDueAtMaturityCents: Long,
    val rateBasisPoints: Long,
    val rateText: String,
    val years: Long,
    val dueDay: Long,
    val elapsedDays: Long,
    val accruedInterestCents: Long,
    val penaltyCents: Long,
    val earlyRepayInterestCents: Long,
    val earlyRepayTotalCents: Long,
    val shortfallCents: Long,
    val canRepayNow: Boolean,
    val repaymentSnapshot: TermLoanRepaymentSnapshot,
)

internal data class TermLoanSectionState(
    val unlimitedFunds: Boolean,
    val blocked: TermLoanBlocked?,
    val credit: TermLoanCredit,
    val principalRange: LongRange?,
    val selectedPrincipalCents: Long?,
    val quickPrincipalSteps: List<Long>,
    val offers: List<TermLoanOptionRow>,
    val offersContractId: Long?,
    val offersMatchPrincipal: Boolean,
    val offersStale: Boolean,
    val contracts: List<TermLoanContractRow>,
) {
    val canBorrowNew: Boolean get() = !unlimitedFunds && blocked == null && principalRange != null
    val showsSection: Boolean get() = !unlimitedFunds || contracts.isNotEmpty()
}

internal data class DistanceBandRow(
    val fromKmText: String,
    val toKmText: String?,
    val fareCents: Long,
)

internal data class DayPassViewState(
    val isAvailable: Boolean,
    val isOnSale: Boolean,
    val currentPriceCents: Long?,
    val suggestedPriceCents: Long,
    val todaySold: Long,
    val todaySalesCents: Long,
    val todayNetAgainstFaresCents: Long,
    val todayExtraRides: Long,
) {
    fun canApplyPrice(candidateCents: Long): Boolean =
        isAvailable &&
            FinanceWritePresenter.isValidDayPassPrice(candidateCents) &&
            candidateCents != currentPriceCents
}

/** Pure-Kotlin presentation, validation, and fare/loan arithmetic matching iOS 1:1. */
internal object FinanceWritePresenter {
    /** Mirrors iOS `FareRules.flatFareRange`: NT$0 to NT$100 in cents. */
    val FLAT_FARE_RANGE: LongRange = 0L..10_000L

    /** Mirrors iOS `EconomyPanel` flat-fare stepper: NT$0.25 (25 cents). */
    const val FLAT_FARE_STEP: Long = 25L

    /** Coarse flat-fare step: NT$1 (100 cents). */
    const val FLAT_FARE_COARSE_STEP: Long = 100L

    /** Mirrors iOS `FareRules.bandStartRange`: NT$1 to NT$300 in cents. */
    val BAND_START_RANGE: LongRange = 100L..30_000L

    /** Mirrors iOS `FareRules.bandStartStep`: NT$1 (100 cents). */
    const val BAND_START_STEP: Long = 100L

    /** Coarse distance band start step: NT$5 (500 cents). */
    const val BAND_START_COARSE_STEP: Long = 500L

    /** Mirrors iOS `DayPassCard.priceRange`: NT$1 to NT$500 in cents. */
    val DAY_PASS_PRICE_RANGE: LongRange = 100L..50_000L

    /** Mirrors iOS `DayPassCard.priceStep`: NT$1 (100 cents). */
    const val DAY_PASS_PRICE_STEP: Long = 100L

    /** Coarse day-pass step: NT$10 (1,000 cents). */
    const val DAY_PASS_PRICE_COARSE_STEP: Long = 1_000L

    /** Default ledger rows rendered in the panel. */
    const val DEFAULT_LEDGER_LIMIT: Int = 20

    private const val SECONDS_PER_DAY: Long = 86_400L
    private const val SECONDS_PER_HOUR: Long = 3_600L

    // region Safe integer helpers

    internal fun safeAdd(a: Long, b: Long): Long {
        val r = a + b
        // Overflow iff a and b have the same sign and r has the opposite sign.
        if (((a xor r) and (b xor r)) < 0L) {
            return if (a >= 0L) Long.MAX_VALUE else Long.MIN_VALUE
        }
        return r
    }

    internal fun safeSub(a: Long, b: Long): Long {
        val r = a - b
        if (((a xor b) and (a xor r)) < 0L) {
            return if (a >= 0L) Long.MAX_VALUE else Long.MIN_VALUE
        }
        return r
    }

    internal fun safeMultiply(a: Long, b: Long): Long {
        if (a == 0L || b == 0L) return 0L
        return try {
            Math.multiplyExact(a, b)
        } catch (_: ArithmeticException) {
            if ((a > 0L) == (b > 0L)) Long.MAX_VALUE else Long.MIN_VALUE
        }
    }

    // endregion

    // region Debt summary, reports, and ledger

    fun debtSummary(detail: EconomyDetail): FinanceDebtSummary {
        val revolving = detail.loan.owed.amount.coerceAtLeast(0L)
        var termPrincipal = 0L
        var termTotalDue = 0L
        for (contract in detail.contracts) {
            termPrincipal = safeAdd(termPrincipal, contract.loan.principal.coerceAtLeast(0L))
            val due = safeAdd(contract.loan.principal.coerceAtLeast(0L), contract.loan.interest.coerceAtLeast(0L))
            termTotalDue = safeAdd(termTotalDue, due)
        }
        return FinanceDebtSummary(
            revolvingOwedCents = revolving,
            termLoanCount = detail.contracts.size,
            termLoanPrincipalCents = termPrincipal,
            termLoanTotalDueCents = termTotalDue,
            combinedOwedCents = safeAdd(revolving, termTotalDue),
        )
    }

    fun presentReportRows(
        report: FinanceReport?,
        mode: FinanceStatementMode,
    ): List<FinanceReportRow> {
        if (report == null) return emptyList()
        val cur = report.current
        val prev = report.previous
        if (mode == FinanceStatementMode.CASH_FLOW) {
            return listOf(
                FinanceReportRow(FinanceReportRowKind.OPERATING_CASH_FLOW, cur.operatingCashFlow.amount, prev.operatingCashFlow.amount),
                FinanceReportRow(FinanceReportRowKind.INVESTING_CASH_FLOW, cur.investingCashFlow.amount, prev.investingCashFlow.amount),
                FinanceReportRow(FinanceReportRowKind.FINANCING_CASH_FLOW, cur.financingCashFlow.amount, prev.financingCashFlow.amount),
                FinanceReportRow(
                    kind = FinanceReportRowKind.NET_CASH_FLOW,
                    currentCents = cur.netCashFlow.amount,
                    previousCents = prev.netCashFlow.amount,
                    isTotal = true,
                ),
            )
        }

        val rows = mutableListOf<FinanceReportRow>()
        fun addIfNonZero(kind: FinanceReportRowKind, current: Long, previous: Long, isExpense: Boolean = false) {
            if (current != 0L || previous != 0L) {
                rows += FinanceReportRow(kind, current, previous, isTotal = false, isExpense = isExpense)
            }
        }

        rows += FinanceReportRow(FinanceReportRowKind.FARE_REVENUE, cur.fareRevenue.amount, prev.fareRevenue.amount)
        addIfNonZero(FinanceReportRowKind.FREIGHT_REVENUE, cur.freightRevenue.amount, prev.freightRevenue.amount)
        addIfNonZero(FinanceReportRowKind.PROPERTY_REVENUE, cur.propertyRevenue.amount, prev.propertyRevenue.amount)
        rows += FinanceReportRow(FinanceReportRowKind.OPERATING_COST, cur.operatingCost.amount, prev.operatingCost.amount, isExpense = true)
        rows += FinanceReportRow(FinanceReportRowKind.MAINTENANCE_COST, cur.maintenanceCost.amount, prev.maintenanceCost.amount, isExpense = true)
        rows += FinanceReportRow(FinanceReportRowKind.ENERGY_COST, cur.energyCost.amount, prev.energyCost.amount, isExpense = true)
        rows += FinanceReportRow(FinanceReportRowKind.STAFF_COST, cur.staffCost.amount, prev.staffCost.amount, isExpense = true)
        addIfNonZero(FinanceReportRowKind.PROPERTY_COST, cur.propertyCost.amount, prev.propertyCost.amount, isExpense = true)
        rows += FinanceReportRow(
            kind = FinanceReportRowKind.OPERATING_PROFIT,
            currentCents = cur.operatingProfit.amount,
            previousCents = prev.operatingProfit.amount,
            isTotal = true,
        )
        addIfNonZero(FinanceReportRowKind.INTEREST_COST, cur.interestCost.amount, prev.interestCost.amount, isExpense = true)
        val curDep = safeAdd(cur.depreciationCost.amount, cur.writeOffCost.amount)
        val prevDep = safeAdd(prev.depreciationCost.amount, prev.writeOffCost.amount)
        addIfNonZero(FinanceReportRowKind.DEPRECIATION_WRITE_OFF, curDep, prevDep, isExpense = true)
        addIfNonZero(FinanceReportRowKind.REALIZED_GAIN, cur.realizedGain.amount, prev.realizedGain.amount)
        addIfNonZero(FinanceReportRowKind.TAX_COST, cur.taxCost.amount, prev.taxCost.amount, isExpense = true)
        rows += FinanceReportRow(
            kind = FinanceReportRowKind.NET_PROFIT,
            currentCents = cur.netProfit.amount,
            previousCents = prev.netProfit.amount,
            isTotal = true,
        )
        return rows
    }

    /** Formats recent ledger entries newest-first with collision-free stable keys. */
    fun presentLedger(
        ledger: List<LedgerEntry>,
        limit: Int = DEFAULT_LEDGER_LIMIT,
    ): List<FinanceLedgerRow> {
        if (ledger.isEmpty() || limit <= 0) return emptyList()
        val seen = HashMap<String, Int>()
        val reversed = ledger.asReversed().take(limit)
        return reversed.map { entry ->
            val secs = entry.time.seconds
            val day = FinanceHistory.floorDay(secs)
            val secOfDay = ((secs % SECONDS_PER_DAY) + SECONDS_PER_DAY) % SECONDS_PER_DAY
            val hour = (secOfDay / SECONDS_PER_HOUR).toInt()
            val minute = ((secOfDay % SECONDS_PER_HOUR) / 60L).toInt()
            val baseKey = "${secs}:${entry.kind.rawValue}:${entry.amount.amount}"
            val occurrence = seen[baseKey] ?: 0
            seen[baseKey] = occurrence + 1
            FinanceLedgerRow(
                stableKey = "$baseKey#$occurrence",
                kind = entry.kind,
                dayNumber = safeAdd(day, 1L),
                hour = hour,
                minute = minute,
                amountCents = entry.amount.amount,
                breakdownCount = entry.breakdown.size,
            )
        }
    }

    // endregion

    // region Fares & Day Pass (1:1 port of iOS FareBandScale.swift + DayPassCard.swift)

    private fun safeBaseline(baseline: Money): Money =
        Money(baseline.amount.coerceIn(1L, FareRules.MAXIMUM_FARE.amount))

    /** Mirrors iOS `FareRules.flatStart(baseline:)`. */
    fun flatStart(rules: FareRules, baseline: Money): Long {
        val raw = when (rules) {
            is FareRules.Flat -> rules.fare.amount
            is FareRules.Distance -> baseline.amount
        }
        return raw.coerceIn(FLAT_FARE_RANGE.first, FLAT_FARE_RANGE.last)
    }

    /** Mirrors iOS `FareRules.bandStart(baseline:)`. */
    fun bandStart(rules: FareRules, baseline: Money): Long {
        val safeBase = safeBaseline(baseline)
        val raw = when (rules) {
            is FareRules.Distance -> rules.bands.firstOrNull()?.fare?.amount
                ?: FareRules.standardBands(safeBase).first().fare.amount
            is FareRules.Flat -> FareRules.standardBands(safeBase).first().fare.amount
        }
        val clamped = raw.coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
        val stepped = ((safeAdd(clamped, BAND_START_STEP / 2L)) / BAND_START_STEP) * BAND_START_STEP
        return stepped.coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
    }

    /**
     * Mirrors iOS `FareRules.distanceBands(startingAt:baseline:)`: scales the five standard
     * distance bands so the first step equals [startingAt] (snapped to NT$1 within [BAND_START_RANGE]).
     */
    fun distanceBands(startingAt: Money, baseline: Money): List<FareBand> {
        val safeBase = safeBaseline(baseline)
        val clampedStart = startingAt.amount.coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
        val snappedStart = Money(((clampedStart + BAND_START_STEP / 2L) / BAND_START_STEP) * BAND_START_STEP)
        val city = FareRules.standardBands(safeBase)
        if (city.firstOrNull()?.fare == snappedStart) return city
        val first = FareRules.STANDARD_BANDS.first().fare.amount
        return FareRules.STANDARD_BANDS.map { band ->
            val numerator = safeAdd(safeMultiply(safeMultiply(2L, band.fare.amount), snappedStart.amount), safeMultiply(first, 100L))
            val denom = safeMultiply(first, 200L)
            val wholeDollars = (numerator / denom).coerceAtLeast(1L)
            val fare = safeMultiply(wholeDollars, 100L).coerceAtMost(FareRules.MAXIMUM_FARE.amount)
            FareBand(fromMeters = band.fromMeters, toMeters = band.toMeters, fare = Money(fare))
        }
    }

    fun defaultFlatRules(): FareRules.Flat = FareRules.Flat(FareRules.STANDARD_FARE)

    fun defaultDistanceRules(baseline: Money): FareRules.Distance =
        FareRules.Distance(FareRules.standardBands(safeBaseline(baseline)))

    fun stepFlatFare(currentCents: Long, deltaCents: Long): Long =
        safeAdd(currentCents.coerceIn(FLAT_FARE_RANGE.first, FLAT_FARE_RANGE.last), deltaCents)
            .coerceIn(FLAT_FARE_RANGE.first, FLAT_FARE_RANGE.last)

    fun stepBandStart(currentCents: Long, deltaCents: Long): Long {
        val base = currentCents.coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
        val next = safeAdd(base, deltaCents).coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
        val snapped = (next / BAND_START_STEP) * BAND_START_STEP
        return snapped.coerceIn(BAND_START_RANGE.first, BAND_START_RANGE.last)
    }

    fun formatKilometres(meters: Long): String {
        val safe = meters.coerceAtLeast(0L)
        return if (safe % 1_000L == 0L) {
            "${safe / 1_000L}"
        } else {
            "${safe / 1_000L}.${(safe % 1_000L) / 100L}"
        }
    }

    fun presentDistanceBands(bands: List<FareBand>): List<DistanceBandRow> =
        bands.map { band ->
            DistanceBandRow(
                fromKmText = formatKilometres(band.fromMeters),
                toKmText = band.toMeters?.let(::formatKilometres),
                fareCents = band.fare.amount,
            )
        }

    /** Demand retention percentage (1%–108%) against [baseline] for a reference fare. */
    fun demandRetentionPercent(referenceFare: Money, baseline: Money): Int {
        val safeBase = safeBaseline(baseline)
        val safeFare = Money(referenceFare.amount.coerceIn(0L, FareRules.MAXIMUM_FARE.amount))
        val permille = FareRules.demandFactor(safeFare, safeBase)
        return ((permille + 5L) / 10L).toInt().coerceIn(1, 120)
    }

    fun isValidDayPassPrice(cents: Long): Boolean =
        cents in DAY_PASS_PRICE_RANGE && cents % DAY_PASS_PRICE_STEP == 0L

    fun sellableDayPassPrice(cents: Long): Money {
        val clamped = cents.coerceIn(DAY_PASS_PRICE_RANGE.first, DAY_PASS_PRICE_RANGE.last)
        val rounded = (safeAdd(clamped, DAY_PASS_PRICE_STEP / 2L) / DAY_PASS_PRICE_STEP) * DAY_PASS_PRICE_STEP
        return Money(rounded.coerceIn(DAY_PASS_PRICE_RANGE.first, DAY_PASS_PRICE_RANGE.last))
    }

    fun stepDayPassPrice(currentCents: Long, deltaCents: Long): Long {
        val base = sellableDayPassPrice(currentCents).amount
        val next = safeAdd(base, deltaCents).coerceIn(DAY_PASS_PRICE_RANGE.first, DAY_PASS_PRICE_RANGE.last)
        return sellableDayPassPrice(next).amount
    }

    fun presentDayPass(detail: EconomyDetail): DayPassViewState {
        val dp = detail.dayPass
        return DayPassViewState(
            isAvailable = dp.isAvailable,
            isOnSale = dp.price != null,
            currentPriceCents = dp.price?.amount,
            suggestedPriceCents = sellableDayPassPrice(dp.suggestedPrice.amount).amount,
            todaySold = dp.today.sold,
            todaySalesCents = dp.today.sales.amount,
            todayNetAgainstFaresCents = dp.today.net.amount,
            todayExtraRides = dp.today.rides,
        )
    }

    // endregion

    // region Revolving loan

    /**
     * Builds valid, deduplicated, whole-step quick repayment options (1 step / ~10% / ~50% / full).
     * GameCore `repayLoan` requires `amount > 0 && amount % loan.step == 0 && amount <= loan.owed`.
     */
    fun revolvingRepayOptions(detail: EconomyDetail): List<RevolvingRepayOption> {
        if (detail.unlimitedFunds) return emptyList()
        val owed = detail.loan.owed.amount
        val step = detail.loan.step.amount
        if (owed <= 0L || step <= 0L) return emptyList()
        val totalSteps = owed / step
        if (totalSteps <= 0L) return emptyList()
        val cash = detail.cash.amount
        val fullAmount = safeMultiply(totalSteps, step)

        val candidates = mutableListOf<Pair<RevolvingRepayPreset, Long>>()
        if (totalSteps == 1L) {
            candidates += RevolvingRepayPreset.FULL to fullAmount
        } else {
            candidates += RevolvingRepayPreset.ONE_STEP to step
            val tenPctSteps = ((totalSteps + 5L) / 10L).coerceIn(1L, totalSteps)
            if (tenPctSteps in 2L until totalSteps) {
                candidates += RevolvingRepayPreset.TEN_PERCENT to safeMultiply(tenPctSteps, step)
            }
            val halfSteps = (totalSteps / 2L).coerceIn(1L, totalSteps)
            if (halfSteps in 2L until totalSteps) {
                candidates += RevolvingRepayPreset.HALF to safeMultiply(halfSteps, step)
            }
            candidates += RevolvingRepayPreset.FULL to fullAmount
        }

        val seenAmounts = HashSet<Long>()
        val result = mutableListOf<RevolvingRepayOption>()
        for ((preset, amount) in candidates) {
            if (amount > 0L && amount <= owed && amount % step == 0L && seenAmounts.add(amount)) {
                result += RevolvingRepayOption(
                    preset = preset,
                    amount = Money(amount),
                    canAfford = cash >= amount,
                )
            }
        }
        return result
    }

    fun presentRevolvingLoan(detail: EconomyDetail): RevolvingLoanViewState {
        val loan = detail.loan
        val owed = loan.owed.amount.coerceAtLeast(0L)
        val maximum = loan.maximum.amount.coerceAtLeast(0L)
        val utilization = if (maximum > 0L) (owed.toDouble() / maximum.toDouble()).toFloat().coerceIn(0f, 1f) else 0f
        val isManaged = detail.mode == EconomyMode.MANAGEMENT
        val quote = detail.loanStepQuote
        val disabledReason = when {
            detail.unlimitedFunds -> RevolvingBorrowDisabledReason.UNLIMITED_FUNDS
            !isManaged -> RevolvingBorrowDisabledReason.FREE_PLAY
            owed >= maximum && maximum > 0L -> RevolvingBorrowDisabledReason.AT_MAXIMUM
            quote == null -> RevolvingBorrowDisabledReason.UNAVAILABLE
            else -> null
        }
        return RevolvingLoanViewState(
            owedCents = owed,
            maximumCents = maximum,
            stepCents = loan.step.amount.coerceAtLeast(0L),
            rateBasisPoints = loan.rateBasisPoints,
            rateText = LoanQuoteGuard.rateText(loan.rateBasisPoints),
            yearDays = loan.yearDays,
            dailyInterestCents = loan.dailyInterest.amount.coerceAtLeast(0L),
            utilizationFraction = utilization,
            unlimitedFunds = detail.unlimitedFunds,
            isManagementMode = isManaged,
            nextStepQuote = quote,
            borrowDisabledReason = disabledReason,
            repayOptions = revolvingRepayOptions(detail),
        )
    }

    // endregion

    // region Term loans

    fun stepTermPrincipal(
        currentCents: Long?,
        deltaSteps: Long,
        board: TermLoanBoardSnapshot,
    ): Long? {
        val range = board.principalChoices ?: return null
        val step = LoanQuoteGuard.LOAN_STEP
        val base = board.principal(currentCents) ?: return null
        val delta = safeMultiply(deltaSteps, step)
        val next = safeAdd(base, delta).coerceIn(range.first, range.last)
        return ((next / step) * step).coerceIn(range.first, range.last)
    }

    fun quickTermPrincipals(board: TermLoanBoardSnapshot): List<Long> {
        val range = board.principalChoices ?: return emptyList()
        val step = LoanQuoteGuard.LOAN_STEP
        val maxSteps = range.last / step
        if (maxSteps <= 0L) return emptyList()
        val raw = listOf(
            step,
            safeMultiply(minOf(LoanQuoteGuard.STARTING_STEPS, maxSteps), step),
            safeMultiply((maxSteps / 2L).coerceAtLeast(1L), step),
            range.last,
        )
        return raw.filter { it in range && it % step == 0L }.distinct().sorted()
    }

    fun presentTermLoans(
        detail: EconomyDetail,
        selectedPrincipalChoiceCents: Long?,
        liveOffers: TermLoanOffers?,
    ): TermLoanSectionState {
        val board = detail.termLoanBoard
        val selectedPrincipal = if (detail.unlimitedFunds) null else board.principal(selectedPrincipalChoiceCents)
        val matchingOffers = liveOffers?.takeIf { selectedPrincipal != null && it.principal == selectedPrincipal }
        val offersStale = matchingOffers != null && (
            matchingOffers.day != detail.day ||
                matchingOffers.blocked != detail.blocked ||
                matchingOffers.unlimitedFunds != detail.unlimitedFunds ||
                matchingOffers.credit.maximumPrincipal != detail.credit.maximumPrincipal
            )
        val optionRows = if (matchingOffers != null && !detail.unlimitedFunds && detail.blocked == null) {
            matchingOffers.quotes.mapNotNull { quote ->
                val snap = matchingOffers.snapshot(quote.years) ?: return@mapNotNull null
                val months = safeMultiply(quote.years.coerceAtLeast(1L), 12L)
                val monthlyEquiv = if (months > 0L) safeAdd(quote.interest, months / 2L) / months else 0L
                TermLoanOptionRow(
                    years = quote.years,
                    rateBasisPoints = quote.rate,
                    rateText = LoanQuoteGuard.rateText(quote.rate),
                    interestCents = quote.interest,
                    totalDueCents = safeAdd(quote.principal, quote.interest),
                    monthlyEquivalentInterestCents = monthlyEquiv,
                    dueDay = quote.dueDay,
                    snapshot = snap,
                )
            }
        } else {
            emptyList()
        }

        val contractRows = detail.contracts.mapNotNull { contract ->
            val snap = LoanQuoteGuard.termLoanRepaymentSnapshot(detail.day, contract.loan.id, board) ?: return@mapNotNull null
            TermLoanContractRow(
                loanId = contract.loan.id,
                principalCents = contract.loan.principal,
                totalDueAtMaturityCents = safeAdd(contract.loan.principal, contract.loan.interest),
                rateBasisPoints = contract.loan.rate,
                rateText = LoanQuoteGuard.rateText(contract.loan.rate),
                years = contract.loan.years,
                dueDay = contract.dueDay,
                elapsedDays = contract.repayment.elapsedDays,
                accruedInterestCents = contract.repayment.accruedInterest,
                penaltyCents = contract.repayment.penalty,
                earlyRepayInterestCents = contract.repayment.interest,
                earlyRepayTotalCents = contract.repayment.total,
                shortfallCents = contract.shortfall.amount.coerceAtLeast(0L),
                canRepayNow = !detail.unlimitedFunds && contract.shortfall == Money.ZERO,
                repaymentSnapshot = snap,
            )
        }

        return TermLoanSectionState(
            unlimitedFunds = detail.unlimitedFunds,
            blocked = detail.blocked,
            credit = detail.credit,
            principalRange = if (detail.unlimitedFunds) null else board.principalChoices,
            selectedPrincipalCents = selectedPrincipal,
            quickPrincipalSteps = if (detail.unlimitedFunds) emptyList() else quickTermPrincipals(board),
            offers = optionRows,
            offersContractId = matchingOffers?.contractId,
            offersMatchPrincipal = matchingOffers != null,
            offersStale = offersStale,
            contracts = contractRows,
        )
    }

    // endregion
}

/** Result of one write command processed on the GameCore thread by [FinanceWriteDesk]. */
internal data class FinanceWriteOutcome(
    val answer: EconomyAnswer,
    val feedbackKind: FeedbackKind,
    val feedbackTone: FeedbackTone,
    val amountCents: Long = 0L,
    val numericValue: Int = 0,
) {
    val mutated: Boolean get() = answer == EconomyAnswer.DONE
}

/**
 * The GameCore-thread coordinator for [EconomyBridge] reads and writes, following the
 * same testable desk pattern as [StationCommerceDesk]. Every method runs solely on the
 * single GameCore thread (or in JVM unit tests with a fake [EconomyCore]).
 */
internal class FinanceWriteDesk(
    private val core: EconomyCore = EconomyBridge,
    /** Decision 2518: which of the session's worlds is open, for [EconomyDetail.worldEpoch]. */
    private val worldEpoch: () -> Long = { 0L },
) {
    private val _detail = MutableStateFlow<EconomyDetail?>(null)
    val detail: StateFlow<EconomyDetail?> = _detail

    private val _termLoanOffers = MutableStateFlow<TermLoanOffers?>(null)
    val termLoanOffers: StateFlow<TermLoanOffers?> = _termLoanOffers

    @Volatile
    private var lastRequestedPrincipal: Long? = null

    val hasDetailSubscribers: Boolean get() = _detail.subscriptionCount.value > 0

    fun reset() {
        lastRequestedPrincipal = null
        _detail.value = null
        _termLoanOffers.value = null
    }

    fun refreshDetail(world: Long): EconomyDetail? =
        core.detail(world)?.copy(worldEpoch = worldEpoch()).also { _detail.value = it }

    fun requestTermLoanOffers(world: Long, principalCents: Long): TermLoanOffers? {
        if (principalCents <= 0L) return null
        lastRequestedPrincipal = principalCents
        return core.termLoanOffers(world, principalCents).also { _termLoanOffers.value = it }
    }

    fun setFares(world: Long, rules: FareRules): FinanceWriteOutcome {
        if (!rules.isValid) {
            refreshDetail(world)
            return failureOutcome(EconomyAnswer.INVALID_AMOUNT)
        }
        val answer = core.setFares(world, rules)
        refreshDetail(world)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return when (rules) {
            is FareRules.Flat -> FinanceWriteOutcome(
                answer = answer,
                feedbackKind = FeedbackKind.FINANCE_FARES_FLAT_UPDATED,
                feedbackTone = FeedbackTone.SUCCESS,
                amountCents = rules.fare.amount,
            )
            is FareRules.Distance -> FinanceWriteOutcome(
                answer = answer,
                feedbackKind = FeedbackKind.FINANCE_FARES_DISTANCE_UPDATED,
                feedbackTone = FeedbackTone.SUCCESS,
                amountCents = rules.bands.firstOrNull()?.fare?.amount ?: 0L,
            )
        }
    }

    fun setDayPass(world: Long, price: Money?): FinanceWriteOutcome {
        if (price != null && !FinanceWritePresenter.isValidDayPassPrice(price.amount)) {
            refreshDetail(world)
            return failureOutcome(EconomyAnswer.INVALID_AMOUNT)
        }
        val answer = core.setDayPass(world, price)
        refreshDetail(world)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return if (price != null) {
            FinanceWriteOutcome(
                answer = answer,
                feedbackKind = FeedbackKind.FINANCE_DAY_PASS_ENABLED,
                feedbackTone = FeedbackTone.SUCCESS,
                amountCents = price.amount,
            )
        } else {
            FinanceWriteOutcome(
                answer = answer,
                feedbackKind = FeedbackKind.FINANCE_DAY_PASS_DISABLED,
                feedbackTone = FeedbackTone.SUCCESS,
            )
        }
    }

    fun borrowRevolving(world: Long, shown: LoanStepQuoteSnapshot): FinanceWriteOutcome {
        if (shown.amount <= 0L || shown.currentLoan < 0L || shown.dailyInterest < 0L) {
            refreshDetail(world)
            return failureOutcome(EconomyAnswer.INVALID_AMOUNT)
        }
        val answer = core.borrow(world, shown)
        refreshAfterLoanAction(world)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return FinanceWriteOutcome(
            answer = answer,
            feedbackKind = FeedbackKind.FINANCE_LOAN_BORROWED,
            feedbackTone = FeedbackTone.SUCCESS,
            amountCents = shown.amount,
        )
    }

    fun repayRevolving(world: Long, amount: Money, shownOwed: Money): FinanceWriteOutcome {
        if (amount.amount <= 0L || shownOwed.amount <= 0L) {
            refreshDetail(world)
            return failureOutcome(EconomyAnswer.INVALID_AMOUNT)
        }
        val answer = core.repay(world, amount, shownOwed)
        refreshAfterLoanAction(world)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return FinanceWriteOutcome(
            answer = answer,
            feedbackKind = FeedbackKind.FINANCE_LOAN_REPAID,
            feedbackTone = FeedbackTone.SUCCESS,
            amountCents = amount.amount,
        )
    }

    fun takeTermLoan(world: Long, shown: TermLoanQuoteSnapshot, contractId: Long): FinanceWriteOutcome {
        val answer = core.takeTermLoan(world, shown, contractId)
        lastRequestedPrincipal = shown.principal
        refreshAfterLoanAction(world, preferredPrincipal = shown.principal)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return FinanceWriteOutcome(
            answer = answer,
            feedbackKind = FeedbackKind.FINANCE_TERM_LOAN_SIGNED,
            feedbackTone = FeedbackTone.SUCCESS,
            amountCents = shown.principal,
            numericValue = shown.years.toInt(),
        )
    }

    fun repayTermLoan(world: Long, shown: TermLoanRepaymentSnapshot): FinanceWriteOutcome {
        val answer = core.repayTermLoan(world, shown)
        refreshAfterLoanAction(world)
        if (answer != EconomyAnswer.DONE) return failureOutcome(answer)
        return FinanceWriteOutcome(
            answer = answer,
            feedbackKind = FeedbackKind.FINANCE_TERM_LOAN_REPAID,
            feedbackTone = FeedbackTone.SUCCESS,
            amountCents = shown.total,
        )
    }

    /** Refreshes books and re-queries term loan quotes (clamping principal if credit moved). */
    private fun refreshAfterLoanAction(world: Long, preferredPrincipal: Long? = lastRequestedPrincipal) {
        val fresh = refreshDetail(world)
        val requested = preferredPrincipal ?: return
        val adjusted = fresh?.termLoanBoard?.principal(requested) ?: requested
        if (adjusted > 0L) {
            lastRequestedPrincipal = adjusted
            _termLoanOffers.value = core.termLoanOffers(world, adjusted)
        } else {
            _termLoanOffers.value = null
        }
    }

    private fun failureOutcome(answer: EconomyAnswer): FinanceWriteOutcome = when (answer) {
        EconomyAnswer.STALE_QUOTE -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_QUOTE_STALE, FeedbackTone.WARNING)
        EconomyAnswer.INSUFFICIENT_FUNDS -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_INSUFFICIENT_FUNDS, FeedbackTone.ERROR)
        EconomyAnswer.GONE -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_LOAN_ALREADY_SETTLED, FeedbackTone.WARNING)
        EconomyAnswer.INVALID_AMOUNT -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_INVALID_AMOUNT, FeedbackTone.WARNING)
        EconomyAnswer.NEEDS_MANAGEMENT -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_NEEDS_MANAGEMENT, FeedbackTone.WARNING)
        EconomyAnswer.NEEDS_LIMITED_FUNDS -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_UNLIMITED_FUNDS, FeedbackTone.WARNING)
        EconomyAnswer.FAILED, EconomyAnswer.DONE -> FinanceWriteOutcome(answer, FeedbackKind.FINANCE_ACTION_FAILED, FeedbackTone.ERROR)
    }
}
