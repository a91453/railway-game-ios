package io.github.a91453.railwaygame

/**
 * Decision 2117 (Android 1:1 port of iOS decision 1351,
 * `Sources/GamePresentation/LoanQuoteGuard.swift`): stale-quote protection for
 * term loans, early repayments, and revolving loan steps.
 *
 * Pure presentation-layer snapshots, validation queries, and guarded command
 * helpers. Strictly free of Android/Compose imports and GameCore mutation
 * logic: live world state is supplied as read-only snapshots/callbacks while
 * GameCore remains the single authority.
 *
 * Money values are `Long` cents (iOS `Money.amount`), formatted with
 * [AdvisorText.moneyText]; languages use [AdvisorLanguage]; dates use
 * [GameHolidayCalendar]; day indices use [FinanceHistory.floorDay].
 */

// MARK: - Supporting Read-Only Quote & Board DTOs

/** Mirrors GameCore `TermLoanQuote`: what a term loan would be if signed now. */
data class TermLoanQuote(
    /** Principal in cents (iOS `Money`). */
    val principal: Long,
    val years: Long,
    /** Yearly rate in hundredths of a percent (e.g. `510` = `5.10%`). */
    val rate: Long,
    /** Total interest in cents (iOS `Money`). */
    val interest: Long,
    /** Game day when the loan would fall due if signed today. */
    val dueDay: Long,
) {
    val total: Long
        get() = principal + interest
}

/** Mirrors GameCore `TermLoanCredit`: remaining term-loan borrowing capacity. */
data class TermLoanCredit(
    /** Borrowing ceiling in cents. */
    val limit: Long,
    /** Outstanding principal + interest across active term loans, in cents. */
    val outstanding: Long,
    /** Remaining term-loan slots (`0..50`). */
    val freeSlots: Int,
    /** Maximum principal for a new term loan, in cents (whole loan steps). */
    val maximumPrincipal: Long,
)

/** Mirrors iOS `TermLoanBoard.Blocked`: why the bank signs no term loan now. */
enum class TermLoanBlocked {
    /** Free play cannot sign a term loan. */
    FREE_PLAY,

    /** All term-loan slots are occupied. */
    FULL,

    /** Less than one loan step of credit remains. */
    NO_CREDIT,
}

/** Mirrors iOS `TermLoanBoard.Contract` fields read by [LoanQuoteGuard]. */
data class TermLoanContract(
    val id: Long,
    /** Loan principal in cents. */
    val principal: Long,
    /** Days elapsed since signing. */
    val elapsedDays: Long,
    /** Early-repayment interest charge (accrued + penalty, rounded down to NT$100), in cents. */
    val interest: Long,
    /** Total cost to repay today (`principal + interest`), in cents. */
    val total: Long,
    /** Cash shortfall in cents (`0L` when cash covers [total]). */
    val shortfall: Long,
) {
    val canRepay: Boolean
        get() = shortfall == 0L
}

/** Mirrors iOS `TermLoanBoard`: active term-loan contracts, credit, and block reason. */
data class TermLoanBoardSnapshot(
    val contracts: List<TermLoanContract>,
    val credit: TermLoanCredit,
    val blocked: TermLoanBlocked?,
) {
    val totalDue: Long
        get() = credit.outstanding

    /**
     * Amounts on offer: one [LoanQuoteGuard.LOAN_STEP] through
     * [TermLoanCredit.maximumPrincipal], or `null` when the bank lends nothing.
     */
    val principalChoices: LongRange?
        get() = if (blocked == null && credit.maximumPrincipal >= LoanQuoteGuard.LOAN_STEP) {
            LoanQuoteGuard.LOAN_STEP..credit.maximumPrincipal
        } else {
            null
        }

    /**
     * Mirrors iOS `TermLoanBoard.principal(for:)`: rounds [choice] toward zero
     * to a whole [LoanQuoteGuard.LOAN_STEP] (defaulting to
     * [LoanQuoteGuard.STARTING_STEPS] steps when `null`) and clamps within
     * [principalChoices]. Returns `null` when the bank lends nothing.
     */
    fun principal(forChoice: Long?): Long? {
        val choices = principalChoices ?: return null
        val step = LoanQuoteGuard.LOAN_STEP
        val wanted = forChoice ?: (LoanQuoteGuard.STARTING_STEPS * step)
        val rounded = (wanted / step) * step
        return rounded.coerceIn(choices.first, choices.last)
    }
}

/** Mirrors iOS `LoanPreview` fields read by [LoanQuoteGuard]. */
data class LoanStepPreview(
    /** Revolving loan step amount in cents. */
    val amount: Long,
    /** Daily interest added by borrowing this step, in cents. */
    val dailyInterest: Long,
)

// MARK: - Term Loan Signing Quote Guard

/**
 * An immutable snapshot of a term loan quote as displayed to the player before
 * signing (decision 1351 / 2117).
 */
data class TermLoanQuoteSnapshot(
    /** The game day (`FinanceHistory.floorDay`) when the quote was taken. */
    val day: Long,
    /** Principal in cents (iOS `Money`). */
    val principal: Long,
    val years: Long,
    /** Yearly rate in hundredths of a percent. */
    val rate: Long,
    /** Total interest in cents (iOS `Money`). */
    val interest: Long,
    val dueDay: Long,
    /** The bank's maximum principal at the time of the quote, in cents. */
    val maximumPrincipal: Long,
    /** Remaining term loan slots at the time of the quote. */
    val freeSlots: Int,
) {
    val total: Long
        get() = principal + interest

    constructor(day: Long, quote: TermLoanQuote, credit: TermLoanCredit) : this(
        day = day,
        principal = quote.principal,
        years = quote.years,
        rate = quote.rate,
        interest = quote.interest,
        dueDay = quote.dueDay,
        maximumPrincipal = credit.maximumPrincipal,
        freeSlots = credit.freeSlots,
    )
}

/**
 * What changed materially between a displayed term loan quote and the current
 * world state.
 */
enum class TermLoanQuoteChange {
    DUE_DAY_CHANGED,
    RATE_CHANGED,
    INTEREST_CHANGED,
    PRINCIPAL_CLAMPED,
    TERMS_CHANGED,
}

/**
 * The result of re-checking a [TermLoanQuoteSnapshot] against the live world
 * state before signing.
 */
sealed interface TermLoanQuoteCheck {
    /** Every material term still matches; signing may proceed. */
    data object Current : TermLoanQuoteCheck

    /** At least one material term changed; the player must review [refreshed] and confirm again. */
    data class Updated(
        val refreshed: TermLoanQuoteSnapshot,
        val reasons: List<TermLoanQuoteChange>,
    ) : TermLoanQuoteCheck

    /** The bank can no longer sign a term loan at all (free play, unlimited funds, full slots, or no credit). */
    data class Unavailable(val blocked: TermLoanBlocked?) : TermLoanQuoteCheck

    val isCurrent: Boolean
        get() = this == Current

    /**
     * A concise player-facing notice when the quote is stale or unavailable;
     * `null` when [Current].
     */
    fun noticeText(language: AdvisorLanguage): String? = when (this) {
        Current -> null
        is Updated -> {
            val date = LoanQuoteGuard.dueDateText(refreshed.dueDay, language)
            val rate = LoanQuoteGuard.rateText(refreshed.rate)
            val principalText = AdvisorText.moneyText(refreshed.principal)
            val totalText = AdvisorText.moneyText(refreshed.total)
            when {
                TermLoanQuoteChange.PRINCIPAL_CLAMPED in reasons -> language.pick(
                    "Quote updated: available credit changed. Refreshed to $principalText at $rate (due $date, $totalText in all). Confirm again to borrow.",
                    "報價已更新：可貸額度已變動，金額已刷新為 $principalText（年利率 $rate、${date}到期，共付 $totalText），請重新確認。",
                    "見積もりが更新されました：融資枠が変わったため、${principalText}（年利${rate}・${date}返済・合計${totalText}）に更新しました。もう一度確認してください。",
                )
                TermLoanQuoteChange.DUE_DAY_CHANGED in reasons -> language.pick(
                    "Quote updated: the date moved on. Refreshed to $principalText at $rate (due $date, $totalText in all). Confirm again to borrow.",
                    "報價已更新：遊戲日期已推進，已刷新為 $principalText（年利率 $rate、${date}到期，共付 $totalText），請重新確認。",
                    "見積もりが更新されました：日付が進んだため、${principalText}（年利${rate}・${date}返済・合計${totalText}）に更新しました。もう一度確認してください。",
                )
                else -> language.pick(
                    "Quote updated: rate or terms changed. Refreshed to $principalText at $rate (due $date, $totalText in all). Confirm again to borrow.",
                    "報價已更新：利率或條件已變動，已刷新為 $principalText（年利率 $rate、${date}到期，共付 $totalText），請重新確認。",
                    "見積もりが更新されました：利率または条件が変わったため、${principalText}（年利${rate}・${date}返済・合計${totalText}）に更新しました。もう一度確認してください。",
                )
            }
        }
        is Unavailable -> when (blocked) {
            TermLoanBlocked.FREE_PLAY -> language.pick(
                "Quote expired: free play cannot sign a term loan.",
                "報價已失效：自由模式無法簽訂定期貸款。",
                "見積もりの期限が切れました：フリープレイでは定期借入を契約できません。",
            )
            TermLoanBlocked.FULL -> language.pick(
                "Quote expired: no term loan slots left.",
                "報價已失效：定期貸款筆數已達上限。",
                "見積もりの期限が切れました：定期借入の契約枠が残っていません。",
            )
            TermLoanBlocked.NO_CREDIT -> language.pick(
                "Quote expired: no available credit left.",
                "報價已失效：目前沒有剩餘可貸額度。",
                "見積もりの期限が切れました：利用可能な融資枠が残っていません。",
            )
            null -> language.pick(
                "Quote expired: this loan is no longer available.",
                "報價已失效：目前無法申辦這筆定期貸款。",
                "見積もりの期限が切れました：この定期借入は現在利用できません。",
            )
        }
    }
}

// MARK: - Term Loan Early Repayment Quote Guard

/**
 * An immutable snapshot of an early repayment quote shown before confirming
 * repayment (decision 1351 / 2117).
 */
data class TermLoanRepaymentSnapshot(
    val day: Long,
    val loanId: Long,
    /** Principal in cents. */
    val principal: Long,
    val elapsedDays: Long,
    /** Charged early-repayment interest in cents. */
    val interest: Long,
    /** Total early-repayment amount (`principal + interest`), in cents. */
    val total: Long,
    val canRepay: Boolean,
) {
    constructor(day: Long, contract: TermLoanContract) : this(
        day = day,
        loanId = contract.id,
        principal = contract.principal,
        elapsedDays = contract.elapsedDays,
        interest = contract.interest,
        total = contract.total,
        canRepay = contract.canRepay,
    )
}

/**
 * Result of re-checking a [TermLoanRepaymentSnapshot] against the live world
 * state before repaying early.
 */
sealed interface TermLoanRepaymentCheck {
    data object Current : TermLoanRepaymentCheck

    data class Updated(val refreshed: TermLoanRepaymentSnapshot) : TermLoanRepaymentCheck

    data class InsufficientFunds(
        /** Cash shortfall in cents. */
        val shortfall: Long,
        val refreshed: TermLoanRepaymentSnapshot,
    ) : TermLoanRepaymentCheck

    data object AlreadySettled : TermLoanRepaymentCheck

    data object Unavailable : TermLoanRepaymentCheck

    val isCurrent: Boolean
        get() = this == Current

    fun noticeText(language: AdvisorLanguage): String? = when (this) {
        Current -> null
        is Updated -> {
            val totalText = AdvisorText.moneyText(refreshed.total)
            language.pick(
                "Repayment quote updated: paying today now costs $totalText. Confirm again to repay.",
                "提前還款報價已更新：今天還清改為共付 $totalText，請重新確認。",
                "繰上返済の見積もりが更新されました：本日の返済額は合計${totalText}です。もう一度確認してください。",
            )
        }
        is InsufficientFunds -> {
            val totalText = AdvisorText.moneyText(refreshed.total)
            val shortfallText = AdvisorText.moneyText(shortfall)
            language.pick(
                "Repayment quote updated: today's total is $totalText, $shortfallText short of cash.",
                "提前還款報價已更新：今天需付 $totalText，現金還差 $shortfallText。",
                "繰上返済の見積もりが更新されました：本日の返済額は${totalText}で、現金が${shortfallText}不足しています。",
            )
        }
        AlreadySettled -> language.pick(
            "This term loan has already been settled.",
            "這筆定期貸款已結清。",
            "この定期借入はすでに完済済みです。",
        )
        Unavailable -> language.pick(
            "Repayment quote expired: cannot repay early now.",
            "提前還款報價已失效：目前無法提前還款。",
            "繰上返済の見積もりの期限が切れました：現在繰上返済できません。",
        )
    }
}

// MARK: - Revolving Loan Step Quote Guard

/**
 * An immutable snapshot of the next revolving loan step shown in the Economy
 * panel (decision 1351 / 2117).
 */
data class LoanStepQuoteSnapshot(
    val day: Long,
    /** Step amount in cents. */
    val amount: Long,
    /** Daily interest added in cents. */
    val dailyInterest: Long,
    /** Current revolving loan balance in cents. */
    val currentLoan: Long,
) {
    constructor(day: Long, preview: LoanStepPreview, currentLoan: Long) : this(
        day = day,
        amount = preview.amount,
        dailyInterest = preview.dailyInterest,
        currentLoan = currentLoan,
    )
}

/**
 * Result of re-checking a [LoanStepQuoteSnapshot] against the live world state
 * before borrowing a revolving loan step.
 */
sealed interface LoanStepQuoteCheck {
    data object Current : LoanStepQuoteCheck

    data class Updated(val refreshed: LoanStepQuoteSnapshot) : LoanStepQuoteCheck

    data object Unavailable : LoanStepQuoteCheck

    val isCurrent: Boolean
        get() = this == Current

    fun noticeText(language: AdvisorLanguage): String? = when (this) {
        Current -> null
        is Updated -> {
            val amountText = AdvisorText.moneyText(refreshed.amount)
            val dailyText = AdvisorText.moneyText(refreshed.dailyInterest)
            language.pick(
                "Quote updated: borrowing $amountText now adds $dailyText a day. Tap again to borrow.",
                "報價已更新：借入 $amountText 現在每天增加利息 $dailyText，請再次點擊確認。",
                "見積もりが更新されました：${amountText}を借りると1日あたり利息が${dailyText}増えます。もう一度タップして借入してください。",
            )
        }
        Unavailable -> language.pick(
            "Quote expired: no further revolving loan is available now.",
            "報價已失效：目前已無法再借入一般貸款。",
            "見積もりの期限が切れました：これ以上の借入は現在できません。",
        )
    }
}

// MARK: - Guarded Command Outcome

/**
 * Failure status message emitted when a guarded loan command rejects a stale
 * or unavailable quote (mirrors iOS `GameSession` `StatusMessage(.failure, ...)`).
 */
data class LoanGuardFailureNotice(
    val text: String,
    /** Set to `refreshed.total` (in cents) on early-repayment insufficient funds; `null` otherwise. */
    val fundsNeeded: Long? = null,
)

/** Outcome of executing a guarded loan command against a quote snapshot. */
data class GuardedLoanCommandOutcome<out C>(
    val check: C,
    val executed: Boolean,
    val failureNotice: LoanGuardFailureNotice? = null,
)

// MARK: - Validation Queries & Guarded Loan Commands

/**
 * Pure Kotlin validation queries and guarded command helpers matching iOS
 * `LoanQuoteGuard.swift` (`extension GameWorld` + `extension GameSession`).
 */
object LoanQuoteGuard {
    /** GameCore `CompanyAccounts.loanStep`: NT$300,000 in cents. */
    const val LOAN_STEP: Long = 30_000_000L

    /** GameCore `CompanyAccounts.longestTermLoan`: 10 calendar years. */
    const val LONGEST_TERM_LOAN: Long = 10L

    /** GameCore `CompanyAccounts.termLoanSlots`: 50 concurrent term loans. */
    const val TERM_LOAN_SLOTS: Int = 50

    /** iOS `TermLoanBoard.startingSteps`: NT$3,000,000 default form amount. */
    const val STARTING_STEPS: Long = 10L

    /** iOS `TermLoanBoard.yearChoices`: 1 to 10 years. */
    val YEAR_CHOICES: LongRange = 1L..LONGEST_TERM_LOAN

    private val ENGLISH_WEEKDAYS = arrayOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
    private val CHINESE_WEEKDAYS = arrayOf("日", "一", "二", "三", "四", "五", "六")
    private val ENGLISH_MONTHS = arrayOf(
        "Jan", "Feb", "Mar", "Apr", "May", "Jun",
        "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    )

    /** Floor division of game clock seconds into day index (`FinanceHistory.floorDay`). */
    fun floorDay(clockSeconds: Long): Long = FinanceHistory.floorDay(clockSeconds)

    /** Mirrors iOS `TermLoanBoard.rateText(_:)`: hundredths of a percent as `"5.10%"`. */
    fun rateText(rate: Long): String {
        val hundredths = rate % 100L
        return "${rate / 100L}.${if (hundredths < 10L) "0" else ""}$hundredths%"
    }

    /** Mirrors iOS `GameDate(day:).weekdayName(in:)`. */
    fun weekdayName(day: Long, language: AdvisorLanguage): String {
        val weekday = GameHolidayCalendar.weekday(day)
        return when (language) {
            AdvisorLanguage.TRADITIONAL_CHINESE -> CHINESE_WEEKDAYS[weekday]
            AdvisorLanguage.ENGLISH, AdvisorLanguage.JAPANESE -> ENGLISH_WEEKDAYS[weekday]
        }
    }

    /**
     * Mirrors iOS `GameDate(day:).text(in:)`:
     * - English: `"Year 3 · Jan 1 (Wed)"`
     * - Traditional Chinese: `"第 3 年 1 月 1 日（三）"`
     * - Japanese (`Japanese_T_Z.swift` `Year {0} · {1} {2} ({3})`): `"3年目 · Jan1日（Wed）"`
     */
    fun dueDateText(day: Long, language: AdvisorLanguage): String {
        val date = GameHolidayCalendar.dateOfDay(day)
        val year = date.year + 1L
        val month = date.month
        val dayOfMonth = date.day
        val weekday = weekdayName(day, language)
        return when (language) {
            AdvisorLanguage.ENGLISH -> "Year $year · ${ENGLISH_MONTHS[month - 1]} $dayOfMonth ($weekday)"
            AdvisorLanguage.TRADITIONAL_CHINESE -> "第 $year 年 $month 月 $dayOfMonth 日（$weekday）"
            AdvisorLanguage.JAPANESE -> "${year}年目 · ${ENGLISH_MONTHS[month - 1]}${dayOfMonth}日（$weekday）"
        }
    }

    // MARK: Snapshot capture queries

    /**
     * Captures an immutable snapshot of the term loan quote for `(principal, years)`,
     * or `null` when [quoteProvider] reports the bank does not offer it now.
     */
    fun termLoanQuoteSnapshot(
        day: Long,
        principal: Long,
        years: Long,
        credit: TermLoanCredit,
        quoteProvider: (principal: Long, years: Long) -> TermLoanQuote?,
    ): TermLoanQuoteSnapshot? {
        val quote = quoteProvider(principal, years) ?: return null
        return TermLoanQuoteSnapshot(day = day, quote = quote, credit = credit)
    }

    /** Clock-seconds convenience overload using [floorDay]. */
    fun termLoanQuoteSnapshotForClock(
        clockSeconds: Long,
        principal: Long,
        years: Long,
        credit: TermLoanCredit,
        quoteProvider: (principal: Long, years: Long) -> TermLoanQuote?,
    ): TermLoanQuoteSnapshot? = termLoanQuoteSnapshot(
        day = floorDay(clockSeconds),
        principal = principal,
        years = years,
        credit = credit,
        quoteProvider = quoteProvider,
    )

    /**
     * Captures an immutable snapshot of the early repayment quote for term
     * loan [loanId], or `null` when no such loan exists on [board].
     */
    fun termLoanRepaymentSnapshot(
        day: Long,
        loanId: Long,
        board: TermLoanBoardSnapshot,
    ): TermLoanRepaymentSnapshot? {
        val contract = board.contracts.firstOrNull { it.id == loanId } ?: return null
        return TermLoanRepaymentSnapshot(day = day, contract = contract)
    }

    /** Clock-seconds convenience overload using [floorDay]. */
    fun termLoanRepaymentSnapshotForClock(
        clockSeconds: Long,
        loanId: Long,
        board: TermLoanBoardSnapshot,
    ): TermLoanRepaymentSnapshot? = termLoanRepaymentSnapshot(
        day = floorDay(clockSeconds),
        loanId = loanId,
        board = board,
    )

    /**
     * Captures an immutable snapshot of the next revolving loan step, or `null`
     * when [preview] is `null` (none can be borrowed).
     */
    fun loanStepQuoteSnapshot(
        day: Long,
        preview: LoanStepPreview?,
        currentLoan: Long,
    ): LoanStepQuoteSnapshot? {
        val livePreview = preview ?: return null
        return LoanStepQuoteSnapshot(day = day, preview = livePreview, currentLoan = currentLoan)
    }

    /** Clock-seconds convenience overload using [floorDay]. */
    fun loanStepQuoteSnapshotForClock(
        clockSeconds: Long,
        preview: LoanStepPreview?,
        currentLoan: Long,
    ): LoanStepQuoteSnapshot? = loanStepQuoteSnapshot(
        day = floorDay(clockSeconds),
        preview = preview,
        currentLoan = currentLoan,
    )

    // MARK: Validation queries

    /**
     * Re-checks [snapshot] against live world state. Same-day clock advances
     * with unchanged material terms return [TermLoanQuoteCheck.Current].
     */
    fun validateTermLoanQuote(
        snapshot: TermLoanQuoteSnapshot,
        today: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
        quoteProvider: (principal: Long, years: Long) -> TermLoanQuote?,
    ): TermLoanQuoteCheck {
        if (unlimitedFunds || board.blocked != null) {
            return TermLoanQuoteCheck.Unavailable(board.blocked)
        }
        val liveDirect = quoteProvider(snapshot.principal, snapshot.years)
        if (liveDirect != null) {
            val reasons = mutableListOf<TermLoanQuoteChange>()
            if (liveDirect.dueDay != snapshot.dueDay) reasons.add(TermLoanQuoteChange.DUE_DAY_CHANGED)
            if (liveDirect.rate != snapshot.rate) reasons.add(TermLoanQuoteChange.RATE_CHANGED)
            if (liveDirect.interest != snapshot.interest) reasons.add(TermLoanQuoteChange.INTEREST_CHANGED)
            if (liveDirect.years != snapshot.years) reasons.add(TermLoanQuoteChange.TERMS_CHANGED)
            if (reasons.isEmpty()) {
                return TermLoanQuoteCheck.Current
            }
            val refreshed = TermLoanQuoteSnapshot(day = today, quote = liveDirect, credit = board.credit)
            return TermLoanQuoteCheck.Updated(refreshed = refreshed, reasons = reasons)
        }
        // The originally requested principal/term is no longer valid (e.g.
        // credit shrank below requested principal). Try clamping to what the
        // bank currently lends.
        val clampedYears = snapshot.years.coerceIn(YEAR_CHOICES.first, YEAR_CHOICES.last)
        val clampedPrincipal = board.principal(forChoice = snapshot.principal)
            ?: return TermLoanQuoteCheck.Unavailable(board.blocked)
        val liveClamped = quoteProvider(clampedPrincipal, clampedYears)
            ?: return TermLoanQuoteCheck.Unavailable(board.blocked)
        val reasons = mutableListOf<TermLoanQuoteChange>()
        if (liveClamped.principal != snapshot.principal) reasons.add(TermLoanQuoteChange.PRINCIPAL_CLAMPED)
        if (liveClamped.dueDay != snapshot.dueDay) reasons.add(TermLoanQuoteChange.DUE_DAY_CHANGED)
        if (liveClamped.rate != snapshot.rate) reasons.add(TermLoanQuoteChange.RATE_CHANGED)
        if (liveClamped.interest != snapshot.interest) reasons.add(TermLoanQuoteChange.INTEREST_CHANGED)
        if (liveClamped.years != snapshot.years) reasons.add(TermLoanQuoteChange.TERMS_CHANGED)
        if (reasons.isEmpty()) reasons.add(TermLoanQuoteChange.PRINCIPAL_CLAMPED)
        val refreshed = TermLoanQuoteSnapshot(day = today, quote = liveClamped, credit = board.credit)
        return TermLoanQuoteCheck.Updated(refreshed = refreshed, reasons = reasons)
    }

    /** Clock-seconds convenience overload using [floorDay]. */
    fun validateTermLoanQuoteForClock(
        snapshot: TermLoanQuoteSnapshot,
        clockSeconds: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
        quoteProvider: (principal: Long, years: Long) -> TermLoanQuote?,
    ): TermLoanQuoteCheck = validateTermLoanQuote(
        snapshot = snapshot,
        today = floorDay(clockSeconds),
        unlimitedFunds = unlimitedFunds,
        board = board,
        quoteProvider = quoteProvider,
    )

    /**
     * Re-checks [snapshot] against live world state before repaying early.
     * Same-day clock advances with identical cost and sufficient cash return
     * [TermLoanRepaymentCheck.Current].
     */
    fun validateTermLoanRepaymentQuote(
        snapshot: TermLoanRepaymentSnapshot,
        today: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
    ): TermLoanRepaymentCheck {
        val contract = board.contracts.firstOrNull { it.id == snapshot.loanId }
            ?: return TermLoanRepaymentCheck.AlreadySettled
        if (unlimitedFunds) return TermLoanRepaymentCheck.Unavailable
        val refreshed = TermLoanRepaymentSnapshot(day = today, contract = contract)
        if (!contract.canRepay) {
            return TermLoanRepaymentCheck.InsufficientFunds(shortfall = contract.shortfall, refreshed = refreshed)
        }
        if (refreshed.total != snapshot.total ||
            refreshed.interest != snapshot.interest ||
            refreshed.elapsedDays != snapshot.elapsedDays ||
            refreshed.principal != snapshot.principal
        ) {
            return TermLoanRepaymentCheck.Updated(refreshed = refreshed)
        }
        return TermLoanRepaymentCheck.Current
    }

    /** Clock-seconds convenience overload using [floorDay]. */
    fun validateTermLoanRepaymentQuoteForClock(
        snapshot: TermLoanRepaymentSnapshot,
        clockSeconds: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
    ): TermLoanRepaymentCheck = validateTermLoanRepaymentQuote(
        snapshot = snapshot,
        today = floorDay(clockSeconds),
        unlimitedFunds = unlimitedFunds,
        board = board,
    )

    /**
     * Re-checks [snapshot] against the live revolving-loan snapshot before
     * borrowing a step.
     */
    fun validateLoanStepQuote(
        snapshot: LoanStepQuoteSnapshot,
        liveSnapshot: LoanStepQuoteSnapshot?,
    ): LoanStepQuoteCheck {
        val current = liveSnapshot ?: return LoanStepQuoteCheck.Unavailable
        if (current.amount != snapshot.amount || current.dailyInterest != snapshot.dailyInterest) {
            return LoanStepQuoteCheck.Updated(refreshed = current)
        }
        return LoanStepQuoteCheck.Current
    }

    // MARK: Guarded Loan Commands (iOS GameSession verified commands)

    /**
     * Signs a term loan via [execute] only if [snapshot] still matches the
     * live world's quote. When stale or unavailable, [execute] is not called
     * and [GuardedLoanCommandOutcome.failureNotice] explains why.
     */
    fun takeTermLoanMatching(
        snapshot: TermLoanQuoteSnapshot,
        today: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
        language: AdvisorLanguage,
        quoteProvider: (principal: Long, years: Long) -> TermLoanQuote?,
        execute: (principal: Long, years: Long) -> Unit,
    ): GuardedLoanCommandOutcome<TermLoanQuoteCheck> {
        val check = validateTermLoanQuote(
            snapshot = snapshot,
            today = today,
            unlimitedFunds = unlimitedFunds,
            board = board,
            quoteProvider = quoteProvider,
        )
        if (!check.isCurrent) {
            val notice = check.noticeText(language)?.let { LoanGuardFailureNotice(text = it) }
            return GuardedLoanCommandOutcome(check = check, executed = false, failureNotice = notice)
        }
        execute(snapshot.principal, snapshot.years)
        return GuardedLoanCommandOutcome(check = TermLoanQuoteCheck.Current, executed = true, failureNotice = null)
    }

    /**
     * Repays a term loan early via [execute] only if [snapshot] still matches
     * the live world's quote and cash covers it. When cash is short,
     * `failureNotice.fundsNeeded` carries `refreshed.total`.
     */
    fun repayTermLoanEarlyMatching(
        snapshot: TermLoanRepaymentSnapshot,
        today: Long,
        unlimitedFunds: Boolean,
        board: TermLoanBoardSnapshot,
        language: AdvisorLanguage,
        execute: (loanId: Long) -> Unit,
    ): GuardedLoanCommandOutcome<TermLoanRepaymentCheck> {
        val check = validateTermLoanRepaymentQuote(
            snapshot = snapshot,
            today = today,
            unlimitedFunds = unlimitedFunds,
            board = board,
        )
        if (!check.isCurrent) {
            val needed = (check as? TermLoanRepaymentCheck.InsufficientFunds)?.refreshed?.total
            val notice = check.noticeText(language)?.let {
                LoanGuardFailureNotice(text = it, fundsNeeded = needed)
            }
            return GuardedLoanCommandOutcome(check = check, executed = false, failureNotice = notice)
        }
        execute(snapshot.loanId)
        return GuardedLoanCommandOutcome(check = TermLoanRepaymentCheck.Current, executed = true, failureNotice = null)
    }

    /**
     * Borrows one revolving loan step via [execute] only if [snapshot] still
     * matches [liveSnapshot]'s amount and daily interest.
     */
    fun borrowLoanStepMatching(
        snapshot: LoanStepQuoteSnapshot,
        liveSnapshot: LoanStepQuoteSnapshot?,
        language: AdvisorLanguage,
        execute: () -> Unit,
    ): GuardedLoanCommandOutcome<LoanStepQuoteCheck> {
        val check = validateLoanStepQuote(snapshot = snapshot, liveSnapshot = liveSnapshot)
        if (!check.isCurrent) {
            val notice = check.noticeText(language)?.let { LoanGuardFailureNotice(text = it) }
            return GuardedLoanCommandOutcome(check = check, executed = false, failureNotice = notice)
        }
        execute()
        return GuardedLoanCommandOutcome(check = LoanStepQuoteCheck.Current, executed = true, failureNotice = null)
    }
}
