// The world's rule modifiers (decision 1800; native): how a world's money
// rules differ from the standard ones, for a sandbox or a gentler game.
// Every figure is a whole number, so a modified world is as deterministic
// as any other, and ``WorldRuleModifiers/standard`` changes nothing.

/// How a world's rules differ from the standard ones (decision 1800).
/// Every value is kept within its range, whatever it is set to.
public struct WorldRuleModifiers: Hashable, Sendable {
    /// Nothing is charged: building, buying, demolishing, running, upkeep
    /// and new taxes cost nothing, so nothing is refused for want of money.
    /// Unlike ``GameEconomy/unlimitedFunds`` the books record nothing paid,
    /// and income still moves the balance. What is owed already (loans with
    /// their interest, taxes assessed before) is still paid.
    public var noCosts: Bool
    /// Trains are never retired for their age. No rule of the game retires
    /// a train yet, so nothing reads it: it is kept for the one that will.
    public var noVehicleRetirement: Bool
    /// What customers pay, in thousandths: fares of every kind, freight,
    /// rents and shops. It moves no demand; the city's subsidies and the
    /// driving bonus are not sales and stay as they are.
    public var revenueMultiplierPermille: Int {
        didSet { revenueMultiplierPermille = Self.clamp(revenueMultiplierPermille, to: Self.revenueRange) }
    }
    /// What building and buying cost, in thousandths: track, stations,
    /// vehicles, buildings, land and lines.
    public var constructionCostMultiplierPermille: Int {
        didSet { constructionCostMultiplierPermille = Self.clamp(constructionCostMultiplierPermille, to: Self.costRange) }
    }
    /// What upkeep costs, in thousandths: the network's maintenance, the
    /// depots' and platforms', the buildings' and the shops'.
    public var maintenanceCostMultiplierPermille: Int {
        didSet { maintenanceCostMultiplierPermille = Self.clamp(maintenanceCostMultiplierPermille, to: Self.costRange) }
    }
    /// How many game seconds after it was paid for a track edge, a station
    /// or a company building may still be demolished for a part of its
    /// price; 0, never.
    public var misbuildRefundWindowSeconds: Int {
        didSet { misbuildRefundWindowSeconds = Self.clamp(misbuildRefundWindowSeconds, to: Self.refundWindowRange) }
    }
    /// The part of the price given back then, in thousandths.
    public var misbuildRefundPermille: Int {
        didSet { misbuildRefundPermille = Self.clamp(misbuildRefundPermille, to: Self.refundRange) }
    }

    public static let revenueRange = 250...3_000
    public static let costRange = 0...3_000
    /// At most a game day, so the payments remembered stay few.
    public static let refundWindowRange = 0...86_400
    public static let refundRange = 0...1_000

    public init(
        noCosts: Bool = false, noVehicleRetirement: Bool = false, revenueMultiplierPermille: Int = 1_000,
        constructionCostMultiplierPermille: Int = 1_000, maintenanceCostMultiplierPermille: Int = 1_000,
        misbuildRefundWindowSeconds: Int = 0, misbuildRefundPermille: Int = 750
    ) {
        self.noCosts = noCosts
        self.noVehicleRetirement = noVehicleRetirement
        self.revenueMultiplierPermille = Self.clamp(revenueMultiplierPermille, to: Self.revenueRange)
        self.constructionCostMultiplierPermille = Self.clamp(constructionCostMultiplierPermille, to: Self.costRange)
        self.maintenanceCostMultiplierPermille = Self.clamp(maintenanceCostMultiplierPermille, to: Self.costRange)
        self.misbuildRefundWindowSeconds = Self.clamp(misbuildRefundWindowSeconds, to: Self.refundWindowRange)
        self.misbuildRefundPermille = Self.clamp(misbuildRefundPermille, to: Self.refundRange)
    }

    /// The rules as they are without modifiers: every world's until set.
    public static let standard = WorldRuleModifiers()
    /// Build freely: nothing costs anything.
    public static let sandbox = WorldRuleModifiers(noCosts: true, noVehicleRetirement: true, misbuildRefundWindowSeconds: 60)
    /// The standard rules, with three quarters back for what is taken down
    /// within a game minute.
    public static let forgivingBuilder = WorldRuleModifiers(misbuildRefundWindowSeconds: 60, misbuildRefundPermille: 750)

    // MARK: - Amounts

    /// What `amount` for building or buying something comes to.
    public func constructionCost(_ amount: Money) -> Money {
        noCosts ? .zero : Self.scaled(amount, permille: constructionCostMultiplierPermille)
    }

    /// What `amount` of upkeep comes to.
    public func maintenanceCost(_ amount: Money) -> Money {
        noCosts ? .zero : Self.scaled(amount, permille: maintenanceCostMultiplierPermille)
    }

    /// What `amount` of any other charge (running, energy, staff, fees,
    /// taxes) comes to: itself, or nothing with ``noCosts``.
    public func otherCost(_ amount: Money) -> Money {
        noCosts ? .zero : amount
    }

    /// What `amount` taken from customers comes to.
    public func revenue(_ amount: Money) -> Money {
        Self.scaled(amount, permille: revenueMultiplierPermille)
    }

    /// What demolishing something `paid` for within the window gives back:
    /// `paid × misbuildRefundPermille ÷ 1000`, rounded down.
    public func misbuildRefund(of paid: Money) -> Money {
        guard paid > .zero else { return .zero }
        return AssetRecord.share(of: paid, numerator: Int64(misbuildRefundPermille), denominator: 1_000)
    }

    /// `amount × permille ÷ 1000`, rounded half up, stopping at the most a
    /// ``Money`` holds; `amount` itself at 1000 and for nothing or less.
    static func scaled(_ amount: Money, permille: Int) -> Money {
        guard permille != 1_000, amount > .zero else { return amount }
        let factor = Int64(permille)
        // The whole and the rest apart: the rest's product is below 2^22.
        let (whole, overflow) = (amount.amount / 1_000).multipliedReportingOverflow(by: factor)
        let (sum, carry) = whole.addingReportingOverflow((amount.amount % 1_000 * factor + 500) / 1_000)
        return Money(overflow || carry ? .max : sum)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

extension WorldRuleModifiers: Codable {
    private enum CodingKeys: String, CodingKey {
        case noCosts, noVehicleRetirement, revenueMultiplierPermille, constructionCostMultiplierPermille
        case maintenanceCostMultiplierPermille, misbuildRefundWindowSeconds, misbuildRefundPermille
    }

    /// Decodes each value on its own: one missing or unreadable is the
    /// standard one, and one out of range is brought into it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys, or standard: Value) -> Value {
            (try? container.decodeIfPresent(Value.self, forKey: key)) ?? standard
        }
        let standard = Self.standard
        self.init(
            noCosts: value(.noCosts, or: standard.noCosts),
            noVehicleRetirement: value(.noVehicleRetirement, or: standard.noVehicleRetirement),
            revenueMultiplierPermille: value(.revenueMultiplierPermille, or: standard.revenueMultiplierPermille),
            constructionCostMultiplierPermille: value(.constructionCostMultiplierPermille, or: standard.constructionCostMultiplierPermille),
            maintenanceCostMultiplierPermille: value(.maintenanceCostMultiplierPermille, or: standard.maintenanceCostMultiplierPermille),
            misbuildRefundWindowSeconds: value(.misbuildRefundWindowSeconds, or: standard.misbuildRefundWindowSeconds),
            misbuildRefundPermille: value(.misbuildRefundPermille, or: standard.misbuildRefundPermille)
        )
    }
}

extension GameWorld {
    /// Sets the world's money rule modifiers (decisions 1800 & 1818), updating
    /// the shared immutable ``WorldExtrasBox`` copy-on-write and pruning any
    /// refund-ledger entries outside the new refund window.
    public mutating func setRuleModifiers(_ modifiers: WorldRuleModifiers) {
        ruleModifiers = modifiers
    }

    /// The world's prices as its modifiers have them: what it charges.
    /// What carries an automatic edge is still chosen by the plain prices
    /// (``ConstructionCosts/track``), so the modifiers change no track.
    public var chargedCosts: ConstructionCosts {
        let costs = economy.costs
        return ConstructionCosts(
            track: ruleModifiers.constructionCost(costs.track), station: ruleModifiers.constructionCost(costs.station),
            train: ruleModifiers.constructionCost(costs.train), car: ruleModifiers.constructionCost(costs.car)
        )
    }
}
