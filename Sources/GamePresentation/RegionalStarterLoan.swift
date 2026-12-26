import GameCore

// Decision 1786 (`REGIONAL-STARTER-LOAN-KANSAI-KYUSHU`): opening construction
// financing for high-cost overseas regions (Kansai and Kyushu). Standard
// opening cash (NT$9,000,000) plus the revolving bank loan limit
// (NT$15,000,000) totals NT$24,000,000, which cannot buy even the cheapest
// real railway line in Kansai or Kyushu. Pre-approving a long-term starter
// loan at game opening lets a player acquire a real line immediately while
// keeping realistic debt, accounting identities, and working capital.

/// Opening construction financing for high-cost overseas maps (decision 1786).
public enum RegionalStarterLoan {
    /// Result of granting opening construction financing on a new overseas game.
    public struct Grant: Equatable, Hashable, Sendable {
        public let city: OverseasMap
        public let loan: TermLoan
        public let targetOpeningCash: Money

        public init(city: OverseasMap, loan: TermLoan, targetOpeningCash: Money) {
            self.city = city
            self.loan = loan
            self.targetOpeningCash = targetOpeningCash
        }

        /// Player-facing trilingual opening notice shown on the status bar and
        /// recorded in the Secretary Room news log.
        public func noticeText(in language: DisplayLanguage, currency: DisplayCurrency = .active) -> String {
            let amount = loan.principal.moneyText(in: currency)
            return language.text(
                "Opening financing of \(amount) (\(loan.years)-year term) has been approved to help acquire your first real line. Repay when due or early in Finance.",
                "已核撥開局建設融資 \(amount)（\(loan.years) 年期），協助收購首條真實路線，往後依期償還或於「財務」提前還款。"
            )
        }
    }

    /// Planned starter loan before it is booked onto a ``GameWorld``.
    public struct Plan: Equatable, Hashable, Sendable {
        public let city: OverseasMap
        public let referenceLinePrice: Money
        public let targetOpeningCash: Money
        public let principal: Money
        public let years: Int64

        public init(
            city: OverseasMap,
            referenceLinePrice: Money,
            targetOpeningCash: Money,
            principal: Money,
            years: Int64
        ) {
            self.city = city
            self.referenceLinePrice = referenceLinePrice
            self.targetOpeningCash = targetOpeningCash
            self.principal = principal
            self.years = years
        }

        /// Yearly interest rate in basis points (hundredths of a percent).
        public var rate: Int64 {
            CompanyAccounts.termLoanRate(years: years) ?? 0
        }

        /// Total fixed interest across the full term, due at maturity (or
        /// pro-rated with early-repayment fee if repaid early).
        public var totalInterest: Money {
            CompanyAccounts.termLoanInterest(principal: principal, rate: rate, years: years)
        }

        /// Daily interest cash outflow during the loan's term (`TermLoan`
        /// settles principal + fixed interest at maturity or early payoff, so
        /// there is zero daily cash-flow drain during the opening weeks).
        public var dailyCashInterest: Money { .zero }
    }

    /// Term length of the opening regional financing: the longest standard
    /// term loan (10 years, 6.30% p.a.), giving beginners ample operating
    /// runway with zero daily cash-flow drain during early operations.
    public static let termYears: Int64 = CompanyAccounts.longestTermLoan

    /// Working-capital reserve kept on top of 1.1× the cheapest acquirable
    /// real-line bundle: NT$6,000,000 (`600_000_000` cents).
    public static let workingCapitalBuffer: Money = 600_000_000

    /// Safety factor on the reference cheapest real-line acquisition price,
    /// in tenths (`11` = 1.1×).
    public static let priceSafetyTenths: Int64 = 11

    /// Measured cheapest immediately-acquirable real-line bundle price
    /// (standard ``NewGameOptions``, real heights) for `city` at `start` /
    /// `wholeMap`, or `nil` for regions whose real lines are already reachable
    /// with standard opening funds (Taiwan, Hong Kong, Rovaniemi).
    ///
    /// Measured benchmarks (decision 1786 & decision 1801, 2026-12-22):
    /// - Kansai (`OverseasMap.kansai`):
    ///   - `wholeMap == true` / `start == 0` Osaka (`jrwest:O`, Osaka Loop Line):
    ///     NT$78,974,335 (`7_897_433_523` cents).
    ///   - `start == 1` Kyoto (`hankyu:HK`): NT$186,748,399 (`18_674_839_933` cents).
    ///   - `start == 2` Kobe (`jrwest:O`, incl. land): NT$91,909,454 (`9_190_945_369` cents).
    ///   - `start == 3` Nara (`jrwest:O`, incl. land): NT$94,459,454 (`9_445_945_369` cents).
    ///   - `start == 4` Otsu (`hankyu:HK`, incl. land): NT$239,248,399 (`23_924_839_933` cents).
    ///   - `start == 5` Wakayama (`jrwest:R+jrwest:S`): NT$227,642,775 (`22_764_277_530` cents).
    /// - Kyushu (`OverseasMap.fukuoka`):
    ///   - `wholeMap == true` (`kitakyushumonorail:KM`): NT$38,986,035 (`3_898_603_523` cents).
    ///   - `start == 0` Fukuoka (`fksubway:N`, Nanakuma Line): NT$76,047,365 (`7_604_736_504` cents).
    ///   - `start == 1` Saga (`jrkyushu:RK`): NT$177,288,597 (`17_728_859_664` cents).
    ///   - `start == 2` Kumamoto (`kumamotocity:A+B`): NT$48,540,275 (`4_854_027_517` cents).
    ///   - `start == 3` Nagasaki (`nagasakitram:1+3`): NT$41,397,147 (`4_139_714_724` cents).
    ///   - `start == 4` Kagoshima (`kagoshimatram:1+2`): NT$55,090,652 (`5_509_065_204` cents).
    ///   - `start == 5` Shimonoseki (`kitakyushumonorail:KM`, incl. land): NT$47,824,275 (`4_782_427_523` cents).
    ///   - `start == 6` Oita (`jrkyushu:HH`): NT$454,628,326 (`45_462_832_633` cents).
    ///   - `start == 7` Miyazaki (`jrkyushu:NP+jrkyushu:NS`): NT$1,779,797,397 (`177_979_739_663` cents).
    public static func referenceCheapestLinePrice(
        for city: OverseasMap,
        start: Int = 0,
        wholeMap: Bool = false
    ) -> Money? {
        switch city {
        case .kansai:
            if wholeMap { return Money(7_897_433_523) }
            switch start {
            case 1: return Money(18_674_839_933)
            case 2: return Money(9_190_945_369)
            case 3: return Money(9_445_945_369)
            case 4: return Money(23_924_839_933)
            case 5: return Money(22_764_277_530)
            default: return Money(7_897_433_523)
            }
        case .fukuoka:
            if wholeMap { return Money(3_898_603_523) }
            switch start {
            case 1: return Money(17_728_859_664)
            case 2: return Money(4_854_027_517)
            case 3: return Money(4_139_714_724)
            case 4: return Money(5_509_065_204)
            case 5: return Money(4_782_427_523)
            case 6: return Money(45_462_832_633)
            case 7: return Money(177_979_739_663)
            default: return Money(7_604_736_504)
            }
        // Decision 1855: Tokyo's when its lines have prices.
        case .hongKong, .rovaniemi, .tokyo:
            return nil
        }
    }

    /// Target opening cash (`ceil(referencePrice × 1.1 + workingCapitalBuffer)`
    /// rounded up to a whole multiple of ``CompanyAccounts/loanStep``), or
    /// `nil` for maps without regional starter financing.
    public static func targetOpeningCash(
        for city: OverseasMap,
        start: Int = 0,
        wholeMap: Bool = false
    ) -> Money? {
        guard let reference = referenceCheapestLinePrice(for: city, start: start, wholeMap: wholeMap) else {
            return nil
        }
        let scaled = (reference.amount * priceSafetyTenths + 9) / 10
        return roundedUpToLoanStep(scaled + workingCapitalBuffer.amount)
    }

    /// Computes the opening starter-loan plan for a new overseas world, or
    /// `nil` when the region does not qualify, funds are unlimited, the game
    /// is a demo or free play, or opening cash already meets the target.
    public static func plan(
        for city: OverseasMap,
        start: Int = 0,
        wholeMap: Bool = false,
        currentBalance: Money,
        mode: EconomyMode,
        unlimitedFunds: Bool,
        isDemo: Bool
    ) -> Plan? {
        guard !isDemo, mode == .management, !unlimitedFunds else { return nil }
        guard let reference = referenceCheapestLinePrice(for: city, start: start, wholeMap: wholeMap),
              let target = targetOpeningCash(for: city, start: start, wholeMap: wholeMap)
        else { return nil }
        guard currentBalance < target else { return nil }
        let shortfall = target.amount - currentBalance.amount
        let principal = roundedUpToLoanStep(shortfall)
        guard principal > .zero else { return nil }
        return Plan(
            city: city,
            referenceLinePrice: reference,
            targetOpeningCash: target,
            principal: principal,
            years: termYears
        )
    }

    /// Applies opening construction financing to `world` when eligible,
    /// returning the granted ``Grant`` or `nil` when no starter loan applies.
    @discardableResult
    public static func apply(
        to world: inout GameWorld,
        city: OverseasMap,
        start: Int = 0,
        wholeMap: Bool = false,
        isDemo: Bool = false
    ) -> Grant? {
        guard let plan = plan(
            for: city,
            start: start,
            wholeMap: wholeMap,
            currentBalance: world.economy.balance,
            mode: world.accounts.mode,
            // Decision 2257: nor is there anything to borrow for where
            // nothing costs anything.
            unlimitedFunds: world.economy.unlimitedFunds || world.ruleModifiers.noCosts,
            isDemo: isDemo
        ) else { return nil }
        guard let loan = try? world.grantStarterTermLoan(principal: plan.principal, years: plan.years) else {
            return nil
        }
        return Grant(city: city, loan: loan, targetOpeningCash: plan.targetOpeningCash)
    }

    /// Rounds a positive cent amount up to the nearest whole multiple of
    /// ``CompanyAccounts/loanStep`` (NT$300,000).
    static func roundedUpToLoanStep(_ cents: Int64) -> Money {
        guard cents > 0 else { return .zero }
        let step = CompanyAccounts.loanStep.amount
        let steps = (cents + step - 1) / step
        return Money(steps * step)
    }
}
