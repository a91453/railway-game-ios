import GameCore

// The world's money rules and the deeper economy where the player sets them
// (decision 2257, over GameCore's decisions 1800 and 1802): the presets a new
// game's options and the settings offer, what each does in a sentence, the
// steps the custom rules move in, and the session's commands. All of it is
// read from the world or the options; nothing here is kept.

/// The rules offered as one choice.
public enum WorldRulePreset: String, CaseIterable, Hashable, Sendable {
    case standard, sandbox, forgivingBuilder, custom

    /// The preset whose rules `modifiers` are, or ``custom``. Whether trains
    /// retire is left out, since nothing in the game does that yet.
    public init(of modifiers: WorldRuleModifiers) {
        self = Self.allCases.first { $0.modifiers.map(Self.compared) == Self.compared(modifiers) } ?? .custom
    }

    private static func compared(_ modifiers: WorldRuleModifiers) -> WorldRuleModifiers {
        var modifiers = modifiers
        modifiers.noVehicleRetirement = false
        return modifiers
    }

    /// Its rules; `nil` for ``custom``, which keeps those the player set.
    public var modifiers: WorldRuleModifiers? {
        switch self {
        case .standard: .standard
        case .sandbox: .sandbox
        case .forgivingBuilder: .forgivingBuilder
        case .custom: nil
        }
    }

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .standard: language.text("Standard", "標準")
        case .sandbox: language.text("Sandbox, no costs", "沙盒（無成本）")
        case .forgivingBuilder: language.text("Forgiving building", "友善建造")
        case .custom: language.text("Custom", "自訂")
        }
    }

    /// What it does for the player.
    public func explanation(in language: DisplayLanguage) -> String {
        switch self {
        case .standard:
            language.text("Building, running and upkeep cost what they usually do.", "建造、營運與維護照一般價錢。")
        case .sandbox:
            language.text(
                "Building, buying, running and upkeep cost nothing, and fares still come in. Loans are still paid back.",
                "建造、購買、營運與維護都不用錢，票收照樣進帳。借款仍要還。"
            )
        case .forgivingBuilder:
            language.text(
                "The usual prices. Take down track, a station or a company building within \(WorldRuleSteps.windowText(WorldRuleModifiers.forgivingBuilder.misbuildRefundWindowSeconds, in: language)) of game time and \(WorldRuleModifiers.forgivingBuilder.misbuildRefundPermille / 10)% of its price comes back. The time stands still while the game is paused.",
                "照一般價錢。軌道、車站與公司建物蓋好後，遊戲時間 \(WorldRuleSteps.windowText(WorldRuleModifiers.forgivingBuilder.misbuildRefundWindowSeconds, in: language))內拆除，退還 \(WorldRuleModifiers.forgivingBuilder.misbuildRefundPermille / 10)% 費用。暫停時不計時。"
            )
        case .custom:
            language.text("Set the prices, the income and the refund yourself.", "自己決定價錢、收入與退費。")
        }
    }
}

/// What the custom rules are set to, step by step.
public enum WorldRuleSteps {
    /// The shares of the usual income offered, in thousandths.
    public static let revenue = [250, 500, 750, 1_000, 1_250, 1_500, 2_000, 3_000]
    /// The shares of the usual prices offered, in thousandths.
    public static let costs = [0, 250, 500, 750, 1_000, 1_250, 1_500, 2_000, 3_000]
    /// How long after building the refund is given, in game seconds.
    public static let windows = [60, 3_600, 86_400]

    /// `steps` with `current` among them, in order: a game may hold a value
    /// that is not a step.
    public static func offering(_ steps: [Int], and current: Int) -> [Int] {
        steps.contains(current) ? steps : (steps + [current]).sorted()
    }

    /// "150%", or "Free" for a price of nothing.
    public static func shareText(_ permille: Int, isCost: Bool, in language: DisplayLanguage) -> String {
        guard permille > 0 || !isCost else { return language.text("Free", "免費") }
        return permille % 10 == 0 ? "\(permille / 10)%" : "\(permille / 10).\(permille % 10)%"
    }

    /// "60 seconds", "1 hour", "1 day".
    public static func windowText(_ seconds: Int, in language: DisplayLanguage) -> String {
        switch seconds {
        case 86_400: language.text("1 day", "1 天")
        case let seconds where seconds >= 3_600 && seconds % 3_600 == 0:
            language.text("\(seconds / 3_600) hour\(seconds == 3_600 ? "" : "s")", "\(seconds / 3_600) 小時")
        default: language.text("\(seconds) seconds", "\(seconds) 秒")
        }
    }
}

extension WorldRuleModifiers {
    /// Whether they make the game easier than the standard rules: such a
    /// game counts no achievements and no company rank, as one with
    /// unlimited funds does not (decision 200). A refund does not, since
    /// Undo gives the whole price back in any game.
    public var easesTheGame: Bool {
        noCosts || revenueMultiplierPermille > 1_000 || constructionCostMultiplierPermille < 1_000 || maintenanceCostMultiplierPermille < 1_000
    }

    /// Whether what is taken down soon after it was built gives a part of
    /// its price back. Turned on, it is for the first of
    /// ``WorldRuleSteps/windows``, at the usual share.
    public var refundsMisbuilds: Bool {
        get { misbuildRefundWindowSeconds > 0 && misbuildRefundPermille > 0 }
        set {
            guard newValue != refundsMisbuilds else { return }
            misbuildRefundWindowSeconds = newValue ? WorldRuleSteps.windows[0] : 0
            if newValue { misbuildRefundPermille = Self.forgivingBuilder.misbuildRefundPermille }
        }
    }
}

extension GameWorld {
    /// Whether the game counts no achievements and no company rank for its
    /// money rules: unlimited funds (decision 200) or easier rules.
    public var moneyRulesCountNoFeats: Bool {
        economy.unlimitedFunds || ruleModifiers.easesTheGame
    }

    /// The deeper economy's regional multiplier for this map (decision
    /// 1802): 2 in Japan, whose lines cost several times the others' (the
    /// maps whose new games start with a construction loan, decision 1786),
    /// 1 elsewhere and on a blank map.
    public var economyDepthRegionMultiplier: Int64 {
        geoAnchor.map(CountryLookup.country(at:)) == "JP" ? 2 : 1
    }

    /// The seed the government's contracts are drawn from: the game's own.
    var economyDepthSeed: UInt32 {
        cityRequests?.seed ?? demandEvents?.seed ?? 1
    }

    /// What was given back for what stood in `before` and is gone from this
    /// world, taken down by one command (decision 1800): what the payments
    /// still within the window come to.
    func misbuildRefund(since before: GameWorld) -> Money {
        let rules = before.ruleModifiers, now = before.clock.now.seconds
        guard rules.refundsMisbuilds else { return .zero }
        var paid: [String: Money] = [:]
        for entry in before.misbuildRefundLedger.entries
        where (0...Int64(rules.misbuildRefundWindowSeconds)).contains(now - entry.paidAt.seconds) {
            let stands = switch entry.kind {
            case .track: network.edge(.edge(entry.owner)) != nil
            case .station: station(id: StationID(rawValue: entry.owner)) != nil
            case .building: placedBuilding(id: PlacedBuildingID(rawValue: entry.owner)) != nil
            }
            if !stands { paid["\(entry.kind.rawValue).\(entry.owner)", default: .zero] = paid["\(entry.kind.rawValue).\(entry.owner)", default: .zero] + entry.paid }
        }
        return paid.values.reduce(.zero) { $0 + rules.misbuildRefund(of: $1) }
    }

    /// " 75% of the price came back: NT$450,000." after the
    /// message of a demolition, or nothing when nothing came back.
    func misbuildRefundText(since before: GameWorld, in language: DisplayLanguage) -> String {
        let refund = misbuildRefund(since: before)
        guard refund > .zero else { return "" }
        let share = WorldRuleSteps.shareText(before.ruleModifiers.misbuildRefundPermille, isCost: false, in: language)
        return language.text(" \(share) of the price came back: \(refund.moneyText).", "已退還 \(share) 費用：\(refund.moneyText)。")
    }
}

/// The deeper economy's words where it is turned on.
public enum EconomyDepthText {
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Deeper economy", "深度經營")
    }

    public static func explanation(in language: DisplayLanguage) -> String {
        language.text(
            "Uphill trips earn more, freight yards can send express cargo, and the government offers a contract with a subsidy on the 1st of most months. With realistic rules, lines that run on time earn a daily bonus. Nothing is ever fined.",
            "上坡的車資與運費較高，貨運場可以改送快遞，政府常在每月 1 日提出有補助的合約。寫實規則下，準點的路線每天有獎金。沒有任何罰款。"
        )
    }

    /// Why it cannot be turned on in free play.
    public static func managedOnly(in language: DisplayLanguage) -> String {
        language.text("Deeper economy needs management mode.", "深度經營只在經營模式有效。")
    }

    /// What the player is asked before it is turned off with contracts in
    /// hand or a subsidy still to come.
    public static func turnOffWarning(in language: DisplayLanguage) -> String {
        language.text(
            "The contracts in hand end, subsidies not yet paid are lost, and express yards send ordinary goods.",
            "進行中的合約會結束，還沒入帳的補助會取消，快遞貨運場改回一般貨物。"
        )
    }
}

extension GameSession {
    /// Whether the money rules and the deeper economy stay as they are: in
    /// a challenge, whose rules are the same for everyone (decision 145),
    /// in the tutorial and in a lesson.
    public var worldRulesAreFixed: Bool {
        world.scenario != nil || tutorial != nil || lesson != nil
    }

    /// Why they do.
    public var worldRulesFixedText: String {
        language.text("The rules of challenges and lessons are fixed.", "挑戰與教學的規則固定，不能更改。")
    }

    /// Whether turning the deeper economy off would lose the player
    /// something: a contract in hand, a subsidy to come, an express yard.
    public var economyDepthHoldsSomething: Bool {
        guard let depth = world.economyDepthState else { return false }
        return !depth.active.isEmpty || depth.owed > .zero || world.freight?.facilities.contains(where: \.isExpress) == true
    }

    /// Sets the world's money rules, for what is charged and earned from
    /// now on.
    public func setWorldRules(_ modifiers: WorldRuleModifiers) {
        guard modifiers != world.ruleModifiers else { return }
        guard !worldRulesAreFixed else {
            message = StatusMessage(kind: .failure, text: worldRulesFixedText)
            return
        }
        let title = WorldRulePreset(of: modifiers).title(in: language)
        perform(.setWorldRules(modifiers)) { _, _, _ in
            language.text("Money rules: \(title).", "收支規則：\(title)。")
        }
    }

    /// Turns the deeper economy on or off.
    public func setEconomyDepth(_ enabled: Bool) {
        guard enabled != world.economyDepth else { return }
        guard !worldRulesAreFixed else {
            message = StatusMessage(kind: .failure, text: worldRulesFixedText)
            return
        }
        guard !enabled || world.accounts.mode == .management else {
            message = StatusMessage(kind: .failure, text: EconomyDepthText.managedOnly(in: language))
            return
        }
        perform(.setEconomyDepth(enabled, seed: world.economyDepthSeed, regionMultiplier: world.economyDepthRegionMultiplier)) { _, _, _ in
            enabled
                ? language.text("Deeper economy on. The first contract may come on the 1st of next month.", "深度經營已開啟。下個月 1 日起會有政府合約。")
                : language.text("Deeper economy off.", "深度經營已關閉。")
        }
    }
}
