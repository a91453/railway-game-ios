import GameCore

extension GameWorld {
    /// How much more the company can borrow right now via ``borrow(_:)``,
    /// or `.zero` when free play, unlimited funds, or already at
    /// ``CompanyAccounts/maximumLoan`` (decision 1782).
    public var availableLoan: Money {
        guard accounts.mode == .management, !economy.unlimitedFunds else { return .zero }
        return max(.zero, CompanyAccounts.maximumLoan - accounts.loan)
    }
}

/// Decision 1782 (`FIRST-15-MIN-ONBOARDING-POLISH`): financing plan for
/// borrowing the smallest whole multiple of ``CompanyAccounts/loanStep`` that
/// covers a real-line acquisition shortfall, along with its incremental daily
/// interest.
public struct RealLineLoanPlan: Equatable, Hashable, Sendable {
    /// Whole multiple of ``CompanyAccounts/loanStep`` to borrow.
    public let borrowAmount: Money
    /// Incremental daily interest paid at midnight for borrowing ``borrowAmount``.
    public let dailyInterest: Money

    public init(borrowAmount: Money, dailyInterest: Money) {
        self.borrowAmount = borrowAmount
        self.dailyInterest = dailyInterest
    }

    /// Computes the loan needed to cover `price` given `cash`, remaining credit
    /// `availableLoan`, current debt `currentLoan`, and loan increment `step`.
    ///
    /// Returns `nil` when:
    /// - `cash >= price` (no borrowing needed),
    /// - `step <= .zero` or `availableLoan <= .zero`,
    /// - the shortfall rounded up to a whole multiple of `step` exceeds
    ///   `availableLoan` (or overflows `Int64`).
    public static func plan(
        price: Money,
        cash: Money,
        availableLoan: Money,
        currentLoan: Money = .zero,
        step: Money = CompanyAccounts.loanStep
    ) -> RealLineLoanPlan? {
        guard price > cash, step > .zero, availableLoan > .zero else { return nil }
        let (shortfall, shortOverflow) = price.amount.subtractingReportingOverflow(cash.amount)
        guard !shortOverflow, shortfall > 0 else { return nil }
        let stepAmount = step.amount
        let quotient = shortfall / stepAmount
        let remainder = shortfall % stepAmount
        let steps = remainder == 0 ? quotient : quotient + 1
        let (borrowRaw, mulOverflow) = steps.multipliedReportingOverflow(by: stepAmount)
        guard !mulOverflow, borrowRaw > 0 else { return nil }
        let borrowAmount = Money(borrowRaw)
        guard borrowAmount <= availableLoan else { return nil }
        let (nextLoanRaw, loanOverflow) = currentLoan.amount.addingReportingOverflow(borrowRaw)
        guard !loanOverflow else { return nil }
        let dailyInterest = GameWorld.dailyLoanInterest(on: Money(nextLoanRaw))
            - GameWorld.dailyLoanInterest(on: currentLoan)
        return RealLineLoanPlan(borrowAmount: borrowAmount, dailyInterest: dailyInterest)
    }

    /// Financing plan for buying something costing `price` in `world`, or `nil`
    /// when cash already covers it, the world cannot borrow (free play or
    /// unlimited funds), or borrowing cannot cover the rounded shortfall.
    public static func plan(price: Money, in world: GameWorld) -> RealLineLoanPlan? {
        guard world.accounts.mode == .management, !world.economy.unlimitedFunds else { return nil }
        guard let result = plan(
            price: price,
            cash: world.economy.balance,
            availableLoan: world.availableLoan,
            currentLoan: world.accounts.loan
        ) else { return nil }
        guard !world.economy.balance.amount.addingReportingOverflow(result.borrowAmount.amount).overflow else {
            return nil
        }
        return result
    }

    /// One-tap button title on the real-line acquisition card.
    public func buttonTitle(in language: DisplayLanguage) -> String {
        language.text(
            "Borrow \(borrowAmount.moneyText) and Buy",
            "借入 \(borrowAmount.moneyText) 並收購"
        )
    }

    /// Daily interest note shown beside the one-tap borrow-and-buy button,
    /// matching ``LoanPreview/paymentText(in:)`` phrasing.
    public func interestNote(in language: DisplayLanguage) -> String {
        language.text(
            "Adds \(dailyInterest.moneyText) a day in interest, paid at midnight.",
            "每天多付利息 \(dailyInterest.moneyText)，午夜支付。"
        )
    }

    /// Shared shortfall message for real-line acquisition cards (decision 1782).
    ///
    /// - When `availableLoan` is `nil`, keeps the concise balance-only wording
    ///   for callers without loan context (such as free play).
    /// - When `availableLoan` is provided (management mode):
    ///   - if borrowing in ``CompanyAccounts/loanStep`` increments covers the
    ///     shortfall, shows how much can still be borrowed in Finance or via
    ///     the one-tap borrow-and-buy action;
    ///   - if some loan capacity remains but borrowing all of it is still not
    ///     enough, states that clearly;
    ///   - if `availableLoan <= .zero`, states that the loan limit is reached.
    static func shortfallText(
        total: Money,
        balance: Money,
        availableLoan: Money?,
        in language: DisplayLanguage
    ) -> String? {
        guard balance < total else { return nil }
        let short = (total - balance).moneyText
        guard let availableLoan else {
            return language.text("\(short) short of the price.", "還差 \(short)。")
        }
        if plan(price: total, cash: balance, availableLoan: availableLoan) != nil {
            return language.text(
                "\(short) short of the price. You can borrow up to \(availableLoan.moneyText) in Finance, or borrow and buy below.",
                "還差 \(short)。目前還可貸款 \(availableLoan.moneyText)，可到「財務」借款，或在下方直接借款收購。"
            )
        }
        if availableLoan > .zero {
            return language.text(
                "\(short) short of the price. Even borrowing the remaining \(availableLoan.moneyText) is not enough.",
                "還差 \(short)。即使借滿剩餘可貸額度 \(availableLoan.moneyText) 仍不足。"
            )
        }
        return language.text(
            "\(short) short of the price. Loan limit reached — no more can be borrowed.",
            "還差 \(short)。已達貸款上限，無法再借款。"
        )
    }
}
