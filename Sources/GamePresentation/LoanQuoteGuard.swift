import GameCore

// Decision 1351: stale-quote protection for term loans, early repayments and
// revolving loan steps. Pure presentation-layer snapshots and validation;
// GameCore rules and save format are unchanged.
//
// While a player stays on the Economy panel or its Term Loan confirmation
// dialog, game time can cross midnight (shifting the due day or early-repayment
// interest) or company equity/cash can shift (clamping available credit or
// causing a shortfall). Validating an immutable quote snapshot right before
// executing a loan command rejects stale quotes without blocking same-day
// ticks where nothing material changed.

// MARK: - Term Loan Signing Quote Guard

/// An immutable snapshot of a term loan quote as displayed to the player before
/// signing (decision 1351).
public struct TermLoanQuoteSnapshot: Equatable, Sendable {
    /// The game day (`FinanceHistory.floorDay`) when the quote was taken.
    public let day: Int64
    public let principal: Money
    public let years: Int64
    /// Yearly rate in hundredths of a percent.
    public let rate: Int64
    public let interest: Money
    public let dueDay: Int64
    /// The bank's maximum principal at the time of the quote.
    public let maximumPrincipal: Money
    /// Remaining term loan slots at the time of the quote.
    public let freeSlots: Int

    public var total: Money {
        principal + interest
    }

    public init(
        day: Int64,
        principal: Money,
        years: Int64,
        rate: Int64,
        interest: Money,
        dueDay: Int64,
        maximumPrincipal: Money,
        freeSlots: Int
    ) {
        self.day = day
        self.principal = principal
        self.years = years
        self.rate = rate
        self.interest = interest
        self.dueDay = dueDay
        self.maximumPrincipal = maximumPrincipal
        self.freeSlots = freeSlots
    }

    public init(day: Int64, quote: TermLoanQuote, credit: TermLoanCredit) {
        self.init(
            day: day,
            principal: quote.principal,
            years: quote.years,
            rate: quote.rate,
            interest: quote.interest,
            dueDay: quote.dueDay,
            maximumPrincipal: credit.maximumPrincipal,
            freeSlots: credit.freeSlots
        )
    }
}

/// What changed materially between a displayed term loan quote and the current
/// world state.
public enum TermLoanQuoteChange: Equatable, Sendable {
    case dueDayChanged
    case rateChanged
    case interestChanged
    case principalClamped
    case termsChanged
}

/// The result of re-checking a ``TermLoanQuoteSnapshot`` against the current
/// ``GameWorld`` before signing.
public enum TermLoanQuoteCheck: Equatable, Sendable {
    /// Every material term still matches; signing may proceed.
    case current
    /// At least one material term changed; the player must review `refreshed`
    /// and confirm again.
    case updated(refreshed: TermLoanQuoteSnapshot, reasons: [TermLoanQuoteChange])
    /// The bank can no longer sign a term loan at all (free play, unlimited
    /// funds, full slots or no credit left).
    case unavailable(TermLoanBoard.Blocked?)

    public var isCurrent: Bool {
        self == .current
    }

    /// A concise player-facing notice when the quote is stale or unavailable;
    /// `nil` when ``current``.
    public func noticeText(in language: DisplayLanguage) -> String? {
        switch self {
        case .current:
            return nil
        case .updated(let refreshed, let reasons):
            let date = GameDate(day: refreshed.dueDay).text(in: language)
            let rate = TermLoanBoard.rateText(refreshed.rate)
            if reasons.contains(.principalClamped) {
                return language.text(
                    "Quote updated: available credit changed. Refreshed to \(refreshed.principal.moneyText) at \(rate) (due \(date), \(refreshed.total.moneyText) in all). Confirm again to borrow.",
                    "報價已更新：可貸額度已變動，金額已刷新為 \(refreshed.principal.moneyText)（年利率 \(rate)、\(date)到期，共付 \(refreshed.total.moneyText)），請重新確認。"
                )
            }
            if reasons.contains(.dueDayChanged) {
                return language.text(
                    "Quote updated: the date moved on. Refreshed to \(refreshed.principal.moneyText) at \(rate) (due \(date), \(refreshed.total.moneyText) in all). Confirm again to borrow.",
                    "報價已更新：遊戲日期已推進，已刷新為 \(refreshed.principal.moneyText)（年利率 \(rate)、\(date)到期，共付 \(refreshed.total.moneyText)），請重新確認。"
                )
            }
            return language.text(
                "Quote updated: rate or terms changed. Refreshed to \(refreshed.principal.moneyText) at \(rate) (due \(date), \(refreshed.total.moneyText) in all). Confirm again to borrow.",
                "報價已更新：利率或條件已變動，已刷新為 \(refreshed.principal.moneyText)（年利率 \(rate)、\(date)到期，共付 \(refreshed.total.moneyText)），請重新確認。"
            )
        case .unavailable(let blocked):
            switch blocked {
            case .freePlay:
                return language.text(
                    "Quote expired: free play cannot sign a term loan.",
                    "報價已失效：自由模式無法簽訂定期貸款。"
                )
            case .full:
                return language.text(
                    "Quote expired: no term loan slots left.",
                    "報價已失效：定期貸款筆數已達上限。"
                )
            case .noCredit:
                return language.text(
                    "Quote expired: no available credit left.",
                    "報價已失效：目前沒有剩餘可貸額度。"
                )
            case nil:
                return language.text(
                    "Quote expired: this loan is no longer available.",
                    "報價已失效：目前無法申辦這筆定期貸款。"
                )
            }
        }
    }
}

// MARK: - Term Loan Early Repayment Quote Guard

/// An immutable snapshot of an early repayment quote shown before confirming
/// repayment (decision 1351).
public struct TermLoanRepaymentSnapshot: Equatable, Sendable {
    public let day: Int64
    public let loanID: Int64
    public let principal: Money
    public let elapsedDays: Int64
    public let interest: Money
    public let total: Money
    public let canRepay: Bool

    public init(
        day: Int64,
        loanID: Int64,
        principal: Money,
        elapsedDays: Int64,
        interest: Money,
        total: Money,
        canRepay: Bool
    ) {
        self.day = day
        self.loanID = loanID
        self.principal = principal
        self.elapsedDays = elapsedDays
        self.interest = interest
        self.total = total
        self.canRepay = canRepay
    }

    public init(day: Int64, contract: TermLoanBoard.Contract) {
        self.init(
            day: day,
            loanID: contract.id,
            principal: contract.loan.principal,
            elapsedDays: contract.repayment.elapsedDays,
            interest: contract.repayment.interest,
            total: contract.repayment.total,
            canRepay: contract.canRepay
        )
    }
}

/// Result of re-checking a ``TermLoanRepaymentSnapshot`` against the current
/// ``GameWorld`` before repaying early.
public enum TermLoanRepaymentCheck: Equatable, Sendable {
    case current
    case updated(refreshed: TermLoanRepaymentSnapshot)
    case insufficientFunds(shortfall: Money, refreshed: TermLoanRepaymentSnapshot)
    case alreadySettled
    case unavailable

    public var isCurrent: Bool {
        self == .current
    }

    public func noticeText(in language: DisplayLanguage) -> String? {
        switch self {
        case .current:
            return nil
        case .updated(let refreshed):
            return language.text(
                "Repayment quote updated: paying today now costs \(refreshed.total.moneyText). Confirm again to repay.",
                "提前還款報價已更新：今天還清改為共付 \(refreshed.total.moneyText)，請重新確認。"
            )
        case .insufficientFunds(let shortfall, let refreshed):
            return language.text(
                "Repayment quote updated: today's total is \(refreshed.total.moneyText), \(shortfall.moneyText) short of cash.",
                "提前還款報價已更新：今天需付 \(refreshed.total.moneyText)，現金還差 \(shortfall.moneyText)。"
            )
        case .alreadySettled:
            return language.text(
                "This term loan has already been settled.",
                "這筆定期貸款已結清。"
            )
        case .unavailable:
            return language.text(
                "Repayment quote expired: cannot repay early now.",
                "提前還款報價已失效：目前無法提前還款。"
            )
        }
    }
}

// MARK: - Revolving Loan Step Quote Guard

/// An immutable snapshot of the next revolving loan step shown in the Economy
/// panel (decision 1351).
public struct LoanStepQuoteSnapshot: Equatable, Sendable {
    public let day: Int64
    public let amount: Money
    public let dailyInterest: Money
    public let currentLoan: Money

    public init(day: Int64, amount: Money, dailyInterest: Money, currentLoan: Money) {
        self.day = day
        self.amount = amount
        self.dailyInterest = dailyInterest
        self.currentLoan = currentLoan
    }

    public init(day: Int64, preview: LoanPreview, currentLoan: Money) {
        self.init(
            day: day,
            amount: preview.amount,
            dailyInterest: preview.dailyInterest,
            currentLoan: currentLoan
        )
    }
}

/// Result of re-checking a ``LoanStepQuoteSnapshot`` against the current
/// ``GameWorld`` before borrowing a revolving loan step.
public enum LoanStepQuoteCheck: Equatable, Sendable {
    case current
    case updated(refreshed: LoanStepQuoteSnapshot)
    case unavailable

    public var isCurrent: Bool {
        self == .current
    }

    public func noticeText(in language: DisplayLanguage) -> String? {
        switch self {
        case .current:
            return nil
        case .updated(let refreshed):
            return language.text(
                "Quote updated: borrowing \(refreshed.amount.moneyText) now adds \(refreshed.dailyInterest.moneyText) a day. Tap again to borrow.",
                "報價已更新：借入 \(refreshed.amount.moneyText) 現在每天增加利息 \(refreshed.dailyInterest.moneyText)，請再次點擊確認。"
            )
        case .unavailable:
            return language.text(
                "Quote expired: no further revolving loan is available now.",
                "報價已失效：目前已無法再借入一般貸款。"
            )
        }
    }
}

// MARK: - GameWorld Validation Queries

extension GameWorld {
    /// Captures an immutable snapshot of the term loan quote for `(principal, years)`,
    /// or `nil` when the bank does not offer it now.
    public func termLoanQuoteSnapshot(principal: Money, years: Int64) -> TermLoanQuoteSnapshot? {
        guard let quote = try? termLoanQuote(principal: principal, years: years) else { return nil }
        return TermLoanQuoteSnapshot(
            day: FinanceHistory.floorDay(clock.now),
            quote: quote,
            credit: termLoanCredit()
        )
    }

    /// Re-checks `snapshot` against the current world. Same-day clock advances
    /// with unchanged material terms return ``TermLoanQuoteCheck/current``.
    public func validateTermLoanQuote(_ snapshot: TermLoanQuoteSnapshot) -> TermLoanQuoteCheck {
        let board = termLoanBoard()
        guard !economy.unlimitedFunds, board.blocked == nil else {
            return .unavailable(board.blocked)
        }
        let today = FinanceHistory.floorDay(clock.now)
        if let live = try? termLoanQuote(principal: snapshot.principal, years: snapshot.years) {
            var reasons: [TermLoanQuoteChange] = []
            if live.dueDay != snapshot.dueDay { reasons.append(.dueDayChanged) }
            if live.rate != snapshot.rate { reasons.append(.rateChanged) }
            if live.interest != snapshot.interest { reasons.append(.interestChanged) }
            if live.years != snapshot.years { reasons.append(.termsChanged) }
            if reasons.isEmpty {
                return .current
            }
            let refreshed = TermLoanQuoteSnapshot(day: today, quote: live, credit: board.credit)
            return .updated(refreshed: refreshed, reasons: reasons)
        }
        // The originally requested principal/term is no longer valid (e.g.
        // credit shrank below requested principal). Try clamping to what the
        // bank currently lends.
        let clampedYears = min(max(snapshot.years, TermLoanBoard.yearChoices.lowerBound), TermLoanBoard.yearChoices.upperBound)
        guard let clampedPrincipal = board.principal(for: snapshot.principal),
              let live = try? termLoanQuote(principal: clampedPrincipal, years: clampedYears)
        else {
            return .unavailable(board.blocked)
        }
        var reasons: [TermLoanQuoteChange] = []
        if live.principal != snapshot.principal { reasons.append(.principalClamped) }
        if live.dueDay != snapshot.dueDay { reasons.append(.dueDayChanged) }
        if live.rate != snapshot.rate { reasons.append(.rateChanged) }
        if live.interest != snapshot.interest { reasons.append(.interestChanged) }
        if live.years != snapshot.years { reasons.append(.termsChanged) }
        if reasons.isEmpty { reasons.append(.principalClamped) }
        let refreshed = TermLoanQuoteSnapshot(day: today, quote: live, credit: board.credit)
        return .updated(refreshed: refreshed, reasons: reasons)
    }

    /// Captures an immutable snapshot of the early repayment quote for term
    /// loan `id`, or `nil` when no such loan exists.
    public func termLoanRepaymentSnapshot(for id: Int64) -> TermLoanRepaymentSnapshot? {
        guard let contract = termLoanBoard().contracts.first(where: { $0.id == id }) else { return nil }
        return TermLoanRepaymentSnapshot(day: FinanceHistory.floorDay(clock.now), contract: contract)
    }

    /// Re-checks `snapshot` against the current world before repaying early.
    /// Same-day clock advances with identical cost and sufficient cash return
    /// ``TermLoanRepaymentCheck/current``.
    public func validateTermLoanRepaymentQuote(_ snapshot: TermLoanRepaymentSnapshot) -> TermLoanRepaymentCheck {
        guard let contract = termLoanBoard().contracts.first(where: { $0.id == snapshot.loanID }) else {
            return .alreadySettled
        }
        guard !economy.unlimitedFunds else { return .unavailable }
        let refreshed = TermLoanRepaymentSnapshot(day: FinanceHistory.floorDay(clock.now), contract: contract)
        if !contract.canRepay {
            return .insufficientFunds(shortfall: contract.shortfall, refreshed: refreshed)
        }
        if refreshed.total != snapshot.total
            || refreshed.interest != snapshot.interest
            || refreshed.elapsedDays != snapshot.elapsedDays
            || refreshed.principal != snapshot.principal
        {
            return .updated(refreshed: refreshed)
        }
        return .current
    }

    /// Captures an immutable snapshot of the next revolving loan step, or `nil`
    /// when none can be borrowed.
    public func loanStepQuoteSnapshot() -> LoanStepQuoteSnapshot? {
        guard let preview = loanPreview() else { return nil }
        return LoanStepQuoteSnapshot(
            day: FinanceHistory.floorDay(clock.now),
            preview: preview,
            currentLoan: accounts.loan
        )
    }

    /// Re-checks `snapshot` against the current world before borrowing a
    /// revolving loan step.
    public func validateLoanStepQuote(_ snapshot: LoanStepQuoteSnapshot) -> LoanStepQuoteCheck {
        guard let current = loanStepQuoteSnapshot() else { return .unavailable }
        if current.amount != snapshot.amount || current.dailyInterest != snapshot.dailyInterest {
            return .updated(refreshed: current)
        }
        return .current
    }
}

// MARK: - GameSession Verified Loan Commands

extension GameSession {
    /// Signs a term loan only if `snapshot` still matches the live world's
    /// quote (decision 1351). When stale or unavailable, nothing is borrowed
    /// and ``message`` explains why.
    @discardableResult
    public func takeTermLoan(matching snapshot: TermLoanQuoteSnapshot) -> TermLoanQuoteCheck {
        let check = world.validateTermLoanQuote(snapshot)
        guard check.isCurrent else {
            if let text = check.noticeText(in: language) {
                message = StatusMessage(kind: .failure, text: text)
            }
            return check
        }
        takeTermLoan(principal: snapshot.principal, years: snapshot.years)
        return .current
    }

    /// Repays a term loan early only if `snapshot` still matches the live
    /// world's quote and cash covers it (decision 1351).
    @discardableResult
    public func repayTermLoanEarly(matching snapshot: TermLoanRepaymentSnapshot) -> TermLoanRepaymentCheck {
        let check = world.validateTermLoanRepaymentQuote(snapshot)
        guard check.isCurrent else {
            if let text = check.noticeText(in: language) {
                let needed: Money? = switch check {
                case .insufficientFunds(_, let refreshed): refreshed.total
                default: nil
                }
                message = StatusMessage(kind: .failure, text: text, fundsNeeded: needed)
            }
            return check
        }
        repayTermLoanEarly(snapshot.loanID)
        return .current
    }

    /// Borrows one revolving loan step only if `snapshot` still matches the
    /// live world's amount and daily interest (decision 1351).
    @discardableResult
    public func borrowLoanStep(matching snapshot: LoanStepQuoteSnapshot) -> LoanStepQuoteCheck {
        let check = world.validateLoanStepQuote(snapshot)
        guard check.isCurrent else {
            if let text = check.noticeText(in: language) {
                message = StatusMessage(kind: .failure, text: text)
            }
            return check
        }
        borrowLoanStep()
        return .current
    }
}
