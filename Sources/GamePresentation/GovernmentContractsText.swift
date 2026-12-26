import GameCore

// What the economy panel shows of the government's contracts (decision 2257,
// over GameCore's decision 1802) and the session's commands to take one on or
// turn it down. All of it is read from the world; nothing here is kept.

/// A contract on offer or in hand, as the economy panel lists it.
public struct GovernmentContractRow: Identifiable, Hashable, Sendable {
    public let id: Int
    public let kind: GovernmentContractKind
    /// "Rural branch: Pingxi Line".
    public let title: String
    /// What meets it.
    public let detail: String
    /// What it is expected to pay.
    public let rewardText: String
    /// Whether it is in hand (else on offer).
    public let isActive: Bool
    /// How far it has come, 0 to 1000 thousandths; 0 for an offer.
    public let progress: Int64
    /// How far in words; `nil` for an offer.
    public let progressText: String?
    /// What it has earned so far; `nil` before it earns anything.
    public let earnedText: String?
    /// What is going wrong with it; `nil` while nothing is.
    public let warning: String?
    /// The days left to meet it, or for an offer to take it on.
    public let daysLeft: Int64
    public let daysLeftText: String

    /// The whole row for VoiceOver, before its buttons.
    public var accessibilityText: String {
        [title, detail, rewardText, progressText, earnedText, warning, daysLeftText].compactMap(\.self).joined(separator: "\n")
    }
}

/// A contract that ended.
public struct GovernmentContractResultRow: Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    public let succeeded: Bool
    public let text: String
}

/// The panel's contracts: those in hand, the one on offer, the last results
/// and the totals. `nil` while the deeper economy is off.
public struct GovernmentContractsBoard: Hashable, Sendable {
    /// How many results the panel lists.
    public static let shownResults = 5

    public let active: [GovernmentContractRow]
    public let offers: [GovernmentContractRow]
    /// The latest first, at most ``shownResults``.
    public let results: [GovernmentContractResultRow]
    /// Whether one more can be taken on.
    public let hasRoom: Bool
    /// "In hand 1 of 2".
    public let handText: String
    /// "Subsidies so far…".
    public let totalsText: String
    /// "Punctuality bonuses so far…"; `nil` while there were none.
    public let punctualityText: String?

    public init?(world: GameWorld, language: DisplayLanguage) {
        guard let depth = world.economyDepthState else { return nil }
        active = depth.active.map { world.row(of: $0, depth: depth, in: language) }
        offers = (depth.offer.map { [$0] } ?? []).map { world.row(of: $0, depth: depth, in: language) }
        results = depth.results.reversed().prefix(Self.shownResults).map { world.resultRow(of: $0, in: language) }
        hasRoom = depth.active.count < GovernmentContracts.capacity
        handText = language.text(
            "In hand \(depth.active.count) of \(GovernmentContracts.capacity)", "進行中 \(depth.active.count) / \(GovernmentContracts.capacity) 件"
        )
        totalsText = depth.owed > .zero
            ? language.text(
                "Subsidies so far \(depth.paid.moneyText) (due on the 1st: \(depth.owed.moneyText))",
                "累計補助 \(depth.paid.moneyText)（下月 1 日入帳 \(depth.owed.moneyText)）"
            )
            : language.text("Subsidies so far \(depth.paid.moneyText)", "累計補助 \(depth.paid.moneyText)")
        punctualityText = depth.punctualityPaid > .zero
            ? language.text("Punctuality bonuses so far \(depth.punctualityPaid.moneyText)", "累計準點獎金 \(depth.punctualityPaid.moneyText)")
            : nil
    }

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Government contracts", "政府合約")
    }

    public static func activeTitle(in language: DisplayLanguage) -> String {
        language.text("In hand", "進行中")
    }

    public static func offersTitle(in language: DisplayLanguage) -> String {
        language.text("On offer", "待承接")
    }

    public static func resultsTitle(in language: DisplayLanguage) -> String {
        language.text("Ended", "已結束")
    }

    /// Shown while there is nothing on offer.
    public static func emptyText(in language: DisplayLanguage) -> String {
        language.text(
            "No contract on offer now. One may come on the 1st of next month.",
            "目前沒有可承接的合約，下個月 1 日可能會有新的。"
        )
    }

    /// Why the offer cannot be taken on.
    public static func fullText(in language: DisplayLanguage) -> String {
        language.text(
            "You have \(GovernmentContracts.capacity) contracts in hand. Finish or give up one to take on another.",
            "手上已有 \(GovernmentContracts.capacity) 件合約，先完成或放棄一件才能再承接。"
        )
    }

    public static func help(in language: DisplayLanguage) -> String {
        language.text(
            "A contract starts the day after you take it on. What it earns is paid on the 1st of the next month, and missing one costs nothing.",
            "合約從承接的隔天開始計算，賺到的補助在下個月 1 日入帳；沒達成也不罰錢。"
        )
    }
}

extension GovernmentContractKind {
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .ruralBranch: language.text("Rural branch subsidy", "偏鄉支線營運補助")
        case .airportLink: language.text("Airport link reward", "機場聯絡線獎勵")
        case .lowEmission: language.text("Low-emission grant", "低排放汰換津貼")
        }
    }
}

extension GameWorld {
    fileprivate func governmentContract(id: Int) -> GovernmentContract? {
        guard let depth = economyDepthState else { return nil }
        return depth.offer?.id == id ? depth.offer : depth.active.first { $0.id == id }
    }

    /// "Rural branch subsidy: Pingxi Line".
    func title(of contract: GovernmentContract, in language: DisplayLanguage) -> String {
        let subject: String
        switch contract.kind {
        case .ruralBranch, .lowEmission:
            subject = contract.line.flatMap { line(id: $0)?.name } ?? language.text("a line removed", "已刪除的路線")
        case .airportLink:
            subject = airports.first { $0.id == contract.airport }?.title(in: language) ?? language.text("an airport", "機場")
        }
        return language.text("\(contract.kind.title(in: language)): \(subject)", "\(contract.kind.title(in: language))：\(subject)")
    }

    fileprivate func row(of contract: GovernmentContract, depth: EconomyDepth, in language: DisplayLanguage) -> GovernmentContractRow {
        let today = clock.now.seconds / GameTime.secondsPerDay
        let active = contract.acceptedAt != nil
        let days: Int64
        if let accepted = contract.acceptedDay, let deadline = contract.deadline {
            // The day it was taken does not count.
            days = max(0, deadline - max(today, accepted + 1) + 1)
        } else {
            days = max(0, GameCalendar.firstDay(ofMonthIndex: GameCalendar.monthIndex(ofDay: today) + 1) - today)
        }
        let needed = GovernmentContracts.daysInARow(of: contract.kind) ?? GovernmentContracts.days(of: contract.kind)
        let goal = GovernmentContracts.days(of: contract.kind)
        // The rural branch runs to its last day, so its bar is the days gone.
        let done = contract.kind == .ruralBranch ? goal - days : contract.progress
        return GovernmentContractRow(
            id: contract.id, kind: contract.kind, title: title(of: contract, in: language),
            detail: detail(of: contract, in: language), rewardText: rewardText(of: contract, depth: depth, in: language),
            isActive: active, progress: active ? min(1_000, max(0, done) * 1_000 / needed) : 0,
            progressText: active ? progressText(of: contract, needed: needed, in: language) : nil,
            earnedText: contract.earned > .zero
                ? language.text("Earned so far \(contract.earned.moneyText)", "目前已賺 \(contract.earned.moneyText)") : nil,
            warning: contract.kind == .ruralBranch && contract.shortDays > 0
                ? language.text(
                    "Too few trains for \(contract.shortDays) day\(contract.shortDays == 1 ? "" : "s"): it ends after \(GovernmentContracts.ruralShortDays) in a row.",
                    "班次已連續 \(contract.shortDays) 天不足，滿 \(GovernmentContracts.ruralShortDays) 天合約就會結束。"
                ) : nil,
            daysLeft: days,
            daysLeftText: active
                ? language.text("\(days) day\(days == 1 ? "" : "s") left", "剩 \(days) 天")
                : language.text("Open for \(days) more day\(days == 1 ? "" : "s")", "還能承接 \(days) 天")
        )
    }

    fileprivate func resultRow(of result: GovernmentContractResult, in language: DisplayLanguage) -> GovernmentContractResultRow {
        let earned = result.contract.earned
        let text = switch (result.succeeded, earned > .zero) {
        case (true, true): language.text("Met on day \(result.day + 1): \(earned.moneyText)", "第 \(result.day + 1) 天達成：\(earned.moneyText)")
        case (true, false): language.text("Met on day \(result.day + 1)", "第 \(result.day + 1) 天達成")
        case (false, true): language.text("Ended on day \(result.day + 1), having earned \(earned.moneyText)", "第 \(result.day + 1) 天結束，已賺 \(earned.moneyText)")
        case (false, false): language.text("Not met by day \(result.day + 1)", "第 \(result.day + 1) 天未達成")
        }
        return GovernmentContractResultRow(id: result.contract.id, title: title(of: result.contract, in: language), succeeded: result.succeeded, text: text)
    }

    private func detail(of contract: GovernmentContract, in language: DisplayLanguage) -> String {
        let days = GovernmentContracts.days(of: contract.kind)
        switch contract.kind {
        case .ruralBranch:
            return language.text(
                "Keep this losing line running for \(days) days with at least \(GovernmentContracts.ruralRuns) runs a day, counted one way each.",
                "讓這條虧損的路線再營運 \(days) 天，每天至少開 \(GovernmentContracts.ruralRuns) 班（單向計算）。"
            )
        case .airportLink:
            let needed = GovernmentContracts.daysInARow(of: contract.kind) ?? 0
            return language.text(
                "Within \(days) days, have a station within 800 m of the airport send \(GovernmentContracts.linkDepartures) passenger trains a day for \(needed) days in a row, on a line that also calls where \(GovernmentContracts.linkResidents.groupedText) people live within 800 m.",
                "\(days) 天內，在機場 800 公尺內的車站連續 \(needed) 天每天開出 \(GovernmentContracts.linkDepartures) 班客運列車，並直達 800 公尺內住了 \(GovernmentContracts.linkResidents.groupedText) 人的車站。"
            )
        case .lowEmission:
            let needed = GovernmentContracts.daysInARow(of: contract.kind) ?? 0
            return language.text(
                "Within \(days) days, run this line for \(needed) days in a row with no diesel or steam trains.",
                "\(days) 天內，讓這條路線連續 \(needed) 天只開不燒油、不燒煤的列車。"
            )
        }
    }

    /// What it is expected to pay: an airport link's reward as it is; for a
    /// rural branch what the week before today would come to over the whole
    /// contract; for low emission the share of the new trains' price.
    private func rewardText(of contract: GovernmentContract, depth: EconomyDepth, in language: DisplayLanguage) -> String {
        switch contract.kind {
        case .airportLink:
            return language.text("Pays \(contract.reward.moneyText)", "達成可領 \(contract.reward.moneyText)")
        case .ruralBranch:
            let estimate = estimatedRuralSubsidy(of: contract, regionMultiplier: depth.regionMultiplier)
            let share = language.text(
                "Pays \(GovernmentContracts.ruralLossPercent)% of each day's loss, up to \(contract.reward.moneyText) in all",
                "每天補助虧損的 \(GovernmentContracts.ruralLossPercent)%，總共最多 \(contract.reward.moneyText)"
            )
            guard let estimate else { return share }
            return share + language.text("; about \(estimate.moneyText) at last week's loss", "；照上週的虧損估計約 \(estimate.moneyText)")
        case .lowEmission:
            let least = GovernmentContracts.lowEmissionReward(purchases: .zero, regionMultiplier: depth.regionMultiplier)
            return language.text(
                "Pays \(GovernmentContracts.lowEmissionPercent)% of the price of the clean trains bought for it, \(least.moneyText) to \(contract.reward.moneyText)",
                "補助為此新買列車價款的 \(GovernmentContracts.lowEmissionPercent)%，\(least.moneyText) 到 \(contract.reward.moneyText)"
            )
        }
    }

    /// What a rural branch would earn over its days at the average loss of
    /// the days before today its line has on record, at most a week of
    /// them; `nil` without any, or while the line does not lose money.
    func estimatedRuralSubsidy(of contract: GovernmentContract, regionMultiplier: Int64) -> Money? {
        guard contract.kind == .ruralBranch, let line = contract.line else { return nil }
        let today = clock.now.seconds / GameTime.secondsPerDay
        let week = lineDays(line).filter { $0.day < today && $0.day >= today - GovernmentContracts.ruralLossDays }
        guard !week.isEmpty else { return nil }
        let profit = week.reduce(Money.zero) { $0 + $1.tally.profit }
        guard profit < .zero else { return nil }
        let daily = GovernmentContracts.ruralSubsidy(
            loss: Money(-profit.amount / Int64(week.count)), earned: .zero, regionMultiplier: regionMultiplier
        )
        guard daily > .zero else { return nil }
        return min(contract.reward, Money(daily.amount * GovernmentContracts.days(of: contract.kind)))
    }

    private func progressText(of contract: GovernmentContract, needed: Int64, in language: DisplayLanguage) -> String {
        switch contract.kind {
        case .ruralBranch:
            language.text(
                "Today \(contract.runsToday) / \(GovernmentContracts.ruralRuns) runs · \(contract.progress) days met",
                "今天 \(contract.runsToday) / \(GovernmentContracts.ruralRuns) 班 · 已達標 \(contract.progress) 天"
            )
        case .airportLink, .lowEmission:
            language.text("\(contract.progress) / \(needed) days in a row", "已連續 \(contract.progress) / \(needed) 天")
        }
    }
}

extension GameSession {
    /// Takes on the government's contract `id` on offer.
    public func acceptGovernmentContract(_ id: Int) {
        guard let contract = world.governmentContract(id: id) else { return }
        guard (world.economyDepthState?.active.count ?? 0) < GovernmentContracts.capacity else {
            // GameCore's refusal speaks of the city's requests.
            message = StatusMessage(kind: .failure, text: GovernmentContractsBoard.fullText(in: language))
            return
        }
        let title = world.title(of: contract, in: language)
        perform(.acceptGovernmentContract(id)) { _, _, _ in
            language.text("Contract taken on, starting tomorrow. \(title).", "已承接合約，明天開始計算。\(title)。")
        }
    }

    /// Turns down the government's offer `id`, or gives up contract `id` in
    /// hand.
    public func declineGovernmentContract(_ id: Int) {
        guard let contract = world.governmentContract(id: id) else { return }
        let title = world.title(of: contract, in: language)
        let active = contract.acceptedAt != nil
        perform(.declineGovernmentContract(id)) { _, _, _ in
            active
                ? language.text("Contract given up. \(title).", "已放棄合約。\(title)。")
                : language.text("Contract turned down. \(title).", "已婉拒合約。\(title)。")
        }
    }
}
