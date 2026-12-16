import GameCore

/// Decision 1623. A what-if settlement in game money. The log has neither
/// payment methods nor gate legs, so use all of today's fares as net paid
/// and one starting fare per registered operator as illustrative weights.
public struct TodayICClearingSummary: Equatable, Sendable {
    public struct Allocation: Equatable, Sendable {
        public let name: String
        public let amount: Money
    }

    public let gross: Money
    public let clearingFee: Money
    public let operatorNet: Money
    public let allocations: [Allocation]
    public let feePermille: Int
    public let systemName: String
    public let basis: String
    public let netLabel: String
    public let feeLabel: String
    public let splitLabel: String
    public let ruleSummary: String

    public init?(world: GameWorld, settled: TripSettlements, language: DisplayLanguage) {
        // entries is only the latest page. The totals cover the whole day.
        self.init(region: RailDiscoveryRegion.detect(for: world), completed: settled.completed,
                  fares: settled.fares, language: language)
    }

    public init?(region: RailDiscoveryRegion?, completed: Int, fares: Money, language: DisplayLanguage) {
        guard completed > 0, fares > .zero else { return nil }

        func label(_ en: String, _ zh: String, _ ja: String) -> String {
            switch language {
            case .english: en
            case .traditionalChinese: zh
            case .japanese: ja
            }
        }

        // Kansai and Kyushu share the sample operators and weights from decision 1566.
        let system: RailICFareClearingCardSystem
        switch region ?? .taiwan {
        case .taiwan:
            system = .easyCardNTD
            systemName = label("EasyCard", "悠遊卡", "悠遊カード")
        case .hongKong:
            system = .octopusHKD
            systemName = label("Octopus", "八達通", "オクトパスカード")
        case .kansai:
            system = .manacaSuicaJPY
            systemName = label("ICOCA card", "ICOCA 卡", "ICOCAカード")
        case .kyushu:
            system = .manacaSuicaJPY
            systemName = label("SUGOCA / nimoca", "SUGOCA／nimoca", "SUGOCA・nimoca")
        case .rovaniemi:
            system = .walttiEUR
            systemName = label("Waltti card", "Waltti 卡", "Walttiカード")
        }

        let registry = RailICFareClearingRegistry.standard
        guard let rule = registry.cardRule(system) else { return nil }
        let operators = registry.operators.filter { $0.system == system }
        let weights = operators.map(\.baseFareMinor)
        let totalWeight = weights.reduce(0, +)
        guard totalWeight > 0 else { return nil }

        gross = fares
        feePermille = rule.clearingFeePermille
        // floor(gross * rate / denominator), without multiplying a day of
        // fares by the rate. Money stays in game cents throughout.
        let denominator = Int64(RailICFareClearingConstants.permilleDenominator)
        let rate = Int64(rule.clearingFeePermille)
        let (whole, remainder) = fares.amount.quotientAndRemainder(dividingBy: denominator)
        clearingFee = Money(whole * rate + remainder * rate / denominator)
        operatorNet = fares - clearingFee

        // Each full weight cycle gives each operator exactly its weight.
        // Only the residual needs Hamilton rounding. This keeps the engine's
        // products small even at Int64.max, preserving registry tie order.
        let (cycles, residual) = operatorNet.amount.quotientAndRemainder(dividingBy: Int64(totalWeight))
        let extras = RailICFareClearingGateEngine.allocate(Int(residual), weights: weights)
        func operatorName(_ op: RailICFareClearingOperator) -> String {
            switch op.id {
            case "tra": label("TRA", "台鐵", "台鉄")
            case "trtc": label("Taipei Metro", "北捷", "台北MRT")
            case "tymetro": label("Taoyuan Airport MRT", "機捷", "桃園空港MRT")
            case "mtr": label("MTR", "港鐵", "香港MTR")
            case "light-rail": label("Light Rail", "輕鐵", "ライトレール")
            case "meitetsu": label("Meitetsu", "名鐵", "名鉄")
            case "nagoya-subway": label("Nagoya Subway", "名古屋地下鐵", "名古屋市営地下鉄")
            case "jr-east": label("JR East", "JR 東日本", "JR東日本")
            case "tokyo-metro": label("Tokyo Metro", "東京地下鐵", "東京メトロ")
            case "linkkari": label("Linkkari buses", "Linkkari 公車", "Linkkariバス")
            case "player-line": label("Your line", "自營路線", "自社線")
            default: op.name
            }
        }
        allocations = zip(operators, extras).map { op, extra in
            Allocation(name: operatorName(op), amount: Money(cycles * Int64(op.baseFareMinor) + Int64(extra)))
        }
        let trips = completed == 1 ? "trip" : "trips"
        basis = label("Estimate if all \(completed) \(trips) paid by card",
                      "\(completed) 班全額刷卡試算", "\(completed)便すべてをIC決済とした試算")
        netLabel = label("Net to operators", "業者淨收", "事業者の手取り")
        feeLabel = label("Clearing fee", "清分中心手續費", "精算手数料") + " (\(feePermille)‰)"
        splitLabel = system == .manacaSuicaJPY
            ? label("Sample clearing split (starting fare)", "跨區 IC 拆帳示意（起步票價模型）", "IC精算の配分モデル例（初乗り運賃比）")
            : label("Example split by starting fare", "依起步票價拆帳示例", "初乗り運賃に応じた配分例")
        let minutes = rule.sameStationWindowSec / Int(GameTime.secondsPerMinute)
        ruleSummary = label("Free exit at the same station within \(minutes) min",
                            "同站進出 \(minutes) 分鐘內免費", "同じ駅での入出場は\(minutes)分以内なら無料")
        assert(allocations.reduce(Money.zero) { $0 + $1.amount } + clearingFee == gross)
    }

    public func splitText(in currency: DisplayCurrency) -> String {
        let shares = allocations.map { "\($0.name) \(amountText($0.amount, in: currency))" }
        return splitLabel + " · " + shares.joined(separator: " · ")
    }

    /// Keep fractions visible when rounding to whole units would hide a fee
    /// or change the displayed split. Yen use the game's whole-yen format.
    public func amountText(_ money: Money, in currency: DisplayCurrency) -> String {
        currency.convertedCents(from: money.amount) % 100 == 0
            ? money.moneyText(in: currency) : money.centsText(in: currency)
    }
}
