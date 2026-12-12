import GameCore

// Decision 1345: what the player sees of two read-only estimates, the
// build estimate of several stretches (decision 1311, ``MultiBuildQuote``)
// and the direct-or-change comparison (decision 1316,
// ``PerceivedJourneyTime``). Only words and choices from their results;
// nothing here changes the world, routing or the accounts.

// MARK: - Build estimate

/// The stretches the player put on the build estimate, in order. Kept by
/// the map's view, never in the save: it is thrown away with the tool.
public struct BuildQuoteDraft: Equatable, Sendable {
    public private(set) var steps: [MultiBuildQuote.Step] = []
    private var nextID = 1

    public init() {}

    public var isEmpty: Bool { steps.isEmpty }
    public var count: Int { steps.count }

    /// Adds `stretch` after the others. A stretch starting where an earlier
    /// one ends continues it (``MultiBuildQuote/Work/track(_:after:)``), so
    /// the two share that end on the estimate as they would when built.
    /// `false` for a stretch already on it, which is left out.
    @discardableResult
    public mutating func add(_ stretch: PlayerCommand.TrackStretch) -> Bool {
        let continued = steps.last { step in
            guard case .track(let earlier, _) = step.work else { return false }
            return earlier.to == stretch.from
        }
        let after: MultiBuildQuote.DraftID?
        if case .point = stretch.start { after = continued?.id } else { after = nil }
        let work = MultiBuildQuote.Work.track(stretch, after: after)
        guard !steps.contains(where: { $0.work == work }) else { return false }
        steps.append(MultiBuildQuote.Step(id: MultiBuildQuote.DraftID(nextID), work))
        nextID += 1
        return true
    }

    public mutating func removeLast() {
        guard !steps.isEmpty else { return }
        steps.removeLast()
    }

    public mutating func removeAll() {
        steps.removeAll()
    }
}

/// What the build estimate card says of a ``MultiBuildQuote``: the total,
/// the cash in hand, the gap, how many stretches the cash covers, and the
/// first stretch that cannot be built as drawn.
public struct BuildQuoteSummary: Equatable, Sendable {
    /// How many stretches are on the estimate.
    public let stepCount: Int
    /// How many of them were priced: all of them, or those before
    /// ``blockedStep``.
    public let pricedCount: Int
    /// How many, from the first, the cash in hand covers together.
    public let affordableCount: Int
    public let totalCost: Money
    public let cash: Money
    /// What the whole priced total is short of the cash in hand; zero
    /// when it is covered.
    public let shortfall: Money
    /// The first stretch, counted from 1, that cannot be built as drawn;
    /// `nil` when every stretch was priced.
    public let blockedStep: Int?
    /// Why it cannot (the quote's own reason).
    public let blockage: MultiBuildQuote.Blockage.Reason?

    /// `economy` is the world's now: the cash moves with every tick, while
    /// the prices change only when the network does, so the quote is worked
    /// out again only then and weighed against today's cash here.
    public init(quote: MultiBuildQuote, stepCount: Int, economy: GameEconomy) {
        self.init(quote: quote, stepCount: stepCount, cash: economy.balance, canAfford: economy.canAfford)
    }

    /// The quote weighed against its own cash and affordability.
    public init(quote: MultiBuildQuote, stepCount: Int) {
        self.init(quote: quote, stepCount: stepCount, cash: quote.cash) { $0 <= .zero || $0 <= quote.cash }
    }

    init(quote: MultiBuildQuote, stepCount: Int, cash: Money, canAfford: (Money) -> Bool) {
        let covered = quote.items.prefix { canAfford($0.cumulativeCost) }.count
        let total = quote.totalCost
        self.init(
            stepCount: stepCount, pricedCount: quote.items.count, affordableCount: covered,
            totalCost: total, cash: cash,
            shortfall: canAfford(total) ? .zero : Self.gap(total, cash),
            blockedStep: quote.failure.map { $0.stepIndex + 1 }, blockage: quote.failure?.reason
        )
    }

    init(stepCount: Int, pricedCount: Int, affordableCount: Int, totalCost: Money, cash: Money,
         shortfall: Money, blockedStep: Int?, blockage: MultiBuildQuote.Blockage.Reason?) {
        self.stepCount = stepCount
        self.pricedCount = pricedCount
        self.affordableCount = affordableCount
        self.totalCost = totalCost
        self.cash = cash
        self.shortfall = shortfall
        self.blockedStep = blockedStep
        self.blockage = blockage
    }

    /// As the quote works it out: the largest amount where the debt and
    /// the price together pass what `Money` holds.
    static func gap(_ total: Money, _ cash: Money) -> Money {
        let (value, overflow) = total.amount.subtractingReportingOverflow(cash.amount)
        return Money(overflow ? .max : max(0, value))
    }

    /// Whether the cash covers every stretch and each can be built.
    public var isCovered: Bool { blockedStep == nil && shortfall == .zero }

    /// "Estimate · 3 stretches".
    public func titleText(in language: DisplayLanguage) -> String {
        let count = stepCount
        return count == 1
            ? language.text("Estimate · 1 stretch", "工程試算 · 1 段")
            : language.text("Estimate · \(count) stretches", "工程試算 · \(count) 段")
    }

    /// "Total NT$1,200,000".
    public func totalText(in language: DisplayLanguage) -> String {
        let total = totalCost.wholeText
        return language.text("Total \(total)", "合計 \(total)")
    }

    /// "Cash NT$800,000".
    public func cashText(in language: DisplayLanguage) -> String {
        let amount = self.cash.wholeText
        return language.text("Cash \(amount)", "現金 \(amount)")
    }

    /// Whether the cash is enough, or by how much it is short.
    public func fundsText(in language: DisplayLanguage) -> String {
        guard shortfall > .zero else {
            return blockedStep == nil
                ? language.text("Cash covers all of it", "現金足夠，全部蓋得起")
                : language.text("Cash covers the stretches priced", "現金足夠支付已試算的路段")
        }
        let gap = shortfall.wholeText
        return language.text("Short by \(gap)", "資金缺口 \(gap)")
    }

    /// How far the cash in hand goes; `nil` when it covers every stretch
    /// priced.
    public func progressText(in language: DisplayLanguage) -> String? {
        guard affordableCount < pricedCount else { return nil }
        let covered = affordableCount, count = stepCount
        return covered == 0
            ? language.text("Cash in hand doesn't cover the first stretch", "手頭現金連第一段都不夠")
            : language.text("Cash in hand builds the first \(covered) of \(count) stretches", "手頭現金可完成前 \(covered) 段（共 \(count) 段）")
    }

    /// The first stretch that cannot be built as drawn, and why; `nil`
    /// when every stretch can.
    public func blockedText(in language: DisplayLanguage) -> String? {
        guard let step = blockedStep else { return nil }
        let reason: String
        switch blockage {
        case .construction(let error)?:
            reason = error.playerMessage(in: language)
        case .missingTrack?, .cyclicDependency?, .conflictingID?, nil:
            reason = language.text("It doesn't join the stretch before it.", "接不上前一段。")
        }
        let line = language.text("Stretch \(step) can't be built as drawn: \(reason)", "第 \(step) 段照目前畫法蓋不了：\(reason)")
        let before = step - 1
        guard before > 0 else { return line }
        let note = before == 1
            ? language.text("The total covers the stretch before it.", "合計只含它之前的 1 段。")
            : language.text("The total covers the \(before) stretches before it.", "合計只含它之前的 \(before) 段。")
        return line + Self.sentenceGap(in: language) + note
    }

    /// Between two sentences: a space in English, none after a Chinese or Japanese full stop.
    static func sentenceGap(in language: DisplayLanguage) -> String {
        language == .english ? " " : ""
    }

    /// The card read as one sentence.
    public func accessibilityText(in language: DisplayLanguage) -> String {
        [titleText(in: language), totalText(in: language), cashText(in: language), fundsText(in: language),
         progressText(in: language), blockedText(in: language)]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// Under the card: the estimate builds nothing and keeps no money.
    public static func noteText(in language: DisplayLanguage) -> String {
        language.text("An estimate only: nothing is built until you tap ✓.", "只是試算：按 ✓ 才會施工。")
    }

    public static func addTitle(in language: DisplayLanguage) -> String {
        language.text("Add to Estimate", "加入試算")
    }

    public static func removeLastTitle(in language: DisplayLanguage) -> String {
        language.text("Remove Last", "移除最後一段")
    }

    public static func clearTitle(in language: DisplayLanguage) -> String {
        language.text("Clear Estimate", "清除試算")
    }

    /// Said when a stretch cannot go on the estimate as it is drawn.
    public static func cannotAddText(in language: DisplayLanguage) -> String {
        language.text("This stretch can't be estimated with the others. Build it with ✓ instead.", "這段無法和其他路段一起試算，請直接按 ✓ 施工。")
    }
}

extension GameSession {
    /// Whether the network tool's stretch can go on the build estimate:
    /// one plain stretch, drawn and priced. Double track, X crossovers and
    /// stretches traced along a real line are built with ✓ alone.
    public var networkDraftJoinsQuote: Bool {
        guard networkMode == .build, networkDragFinger == nil, !networkBuildsDouble,
              networkStart != nil, networkEnd != nil,
              let preview = networkPreview, preview.traced == nil, preview.cost != nil,
              scissorsPlan() == nil else { return false }
        return true
    }

    /// Puts the network tool's stretch on `draft` and carries on from its
    /// end, as building it would, without building anything. `false`, with
    /// the draft left as it was, when the stretch cannot be priced on its
    /// own as one stretch (a crossing laid with diamonds, say).
    public func addNetworkDraft(to draft: inout BuildQuoteDraft) -> Bool {
        guard networkDraftJoinsQuote, let start = networkStart, let end = networkEnd else { return false }
        var prepared = world
        try? prepared.readGround(under: [start, end].compactMap(planPoint(of:)), from: heights)
        guard case .success(let plan) = edgePlan(from: start, to: end, in: prepared) else { return refuseQuote() }
        let stretch = plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge)
        let alone = multiBuildQuote([MultiBuildQuote.Step(id: MultiBuildQuote.DraftID(0), .track(stretch))])
        guard alone.failure == nil else { return refuseQuote() }
        var added = draft
        guard added.add(stretch) else { return refuseQuote() }
        draft = added
        networkStart = end
        networkEnd = nil
        return true
    }

    /// Says why the stretch stayed off the estimate.
    private func refuseQuote() -> Bool {
        message = StatusMessage(kind: .failure, text: BuildQuoteSummary.cannotAddText(in: language))
        return false
    }

    /// The estimate of `draft` on the world now; `nil` while it is empty.
    public func buildQuote(of draft: BuildQuoteDraft) -> MultiBuildQuote? {
        draft.isEmpty ? nil : multiBuildQuote(draft.steps)
    }
}

// MARK: - Direct or change

/// A trip between two stations by the direct train and by a change, how
/// long each takes and how long it feels (decision 1316), with a delay the
/// player slides onto one of them. Read only: routing never sees it.
public struct JourneyFeelComparison: Equatable, Sendable {
    /// Which way the slid delay falls on.
    public enum Side: String, CaseIterable, Hashable, Sendable {
        case direct
        case change

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .direct: language.text("Direct train", "直達")
            case .change: language.text("With a change", "轉乘")
            }
        }
    }

    /// The fastest way with no change, and its lines.
    public let direct: PerceivedJourneyTime?
    public let directLines: String?
    /// The fastest way with a change, and its lines.
    public let change: PerceivedJourneyTime?
    public let changeLines: String?
    public let delayOn: Side
    public let delayMinutes: Int

    /// The longest delay the slider gives.
    public static let maximumDelayMinutes = 30

    public init(direct: PerceivedJourneyTime?, directLines: String? = nil, change: PerceivedJourneyTime?,
                changeLines: String? = nil, delayOn: Side, delayMinutes: Int) {
        self.direct = direct
        self.directLines = directLines
        self.change = change
        self.changeLines = changeLines
        self.delayOn = delayOn
        self.delayMinutes = delayMinutes
    }

    /// From a journey plan's options: the first (fastest) with no change
    /// and the first with one or more, the delay on `delayOn`'s.
    public init(plan: JourneyPlan, delayMinutes: Int, delayOn: Side) {
        let minutes = min(max(0, delayMinutes), Self.maximumDelayMinutes)
        let direct = plan.options.first { $0.transfers == 0 }
        let change = plan.options.first { $0.transfers > 0 }
        func feel(_ option: JourneyPlan.Option?, _ side: Side) -> PerceivedJourneyTime? {
            option.flatMap { PerceivedJourneyTime(option: $0, extraDelaySeconds: side == delayOn ? minutes * 60 : 0) }
        }
        self.init(direct: feel(direct, .direct), directLines: direct?.linesText,
                  change: feel(change, .change), changeLines: change?.linesText,
                  delayOn: delayOn, delayMinutes: minutes)
    }

    /// The change against the direct train; `nil` without both.
    public var difference: PerceivedJourneyTime.Difference? {
        guard let direct, let change else { return nil }
        return change.difference(from: direct)
    }

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Direct or Change: How the Trip Feels", "直達或轉乘：行程體感時間")
    }

    public static func fromTitle(in language: DisplayLanguage) -> String {
        language.text("From", "出發")
    }

    public static func toTitle(in language: DisplayLanguage) -> String {
        language.text("To", "抵達")
    }

    public static func pickText(in language: DisplayLanguage) -> String {
        language.text("Pick two stations to compare.", "選兩個車站來比較。")
    }

    public static func delayOnTitle(in language: DisplayLanguage) -> String {
        language.text("Delay on", "誤點發生在")
    }

    /// "Delay: 5 min".
    public static func delayText(minutes: Int, in language: DisplayLanguage) -> String {
        language.text("Delay: \(minutes) min", "誤點：\(minutes) 分")
    }

    /// What a minute of delay costs in how the trip feels.
    public static func sensitivityText(in language: DisplayLanguage) -> String {
        let minute = PerceivedJourneyTime(onTimeInVehicleSeconds: 0, waitSeconds: 0, extraDelaySeconds: 60)
        let feels = durationText(seconds: minute?.perceivedSeconds ?? 0, in: language)
        return language.text("Each minute of delay feels like \(feels).", "每誤點 1 分鐘，體感約 \(feels)。")
    }

    /// Said under the figures when they come from a plan's whole minutes.
    public static func estimateText(in language: DisplayLanguage) -> String {
        language.text(
            "Worked out from whole minutes. Walks between platforms in one station aren't counted.",
            "以整分鐘估算，不含同站換月台的步行。"
        )
    }

    public static func noDirectText(in language: DisplayLanguage) -> String {
        language.text("No direct train between these stations.", "這兩站之間沒有直達車。")
    }

    public static func noChangeText(in language: DisplayLanguage) -> String {
        language.text("No way with a change between these stations.", "這兩站之間沒有需要轉乘的走法。")
    }

    /// "12 min 30 s", "45 s", "12 min".
    public static func durationText(seconds: Int, in language: DisplayLanguage) -> String {
        let total = seconds.magnitude
        let minutes = total / 60, rest = total % 60
        if minutes == 0 { return language.text("\(rest) s", "\(rest) 秒") }
        if rest == 0 { return language.text("\(minutes) min", "\(minutes) 分") }
        return language.text("\(minutes) min \(rest) s", "\(minutes) 分 \(rest) 秒")
    }

    /// Each part of `time` that is not zero (the ride always), one a line:
    /// how long it takes and how long it feels.
    public static func breakdown(of time: PerceivedJourneyTime, in language: DisplayLanguage) -> [String] {
        func line(_ part: PerceivedJourneyTime.Component, _ label: String) -> String {
            let takes = durationText(seconds: part.seconds, in: language)
            let feels = durationText(seconds: roundedSeconds(part.perceivedHundredths), in: language)
            return language.text("\(label): \(takes), feels like \(feels)", "\(label)：\(takes)，體感 \(feels)")
        }
        var lines = [line(time.onTimeInVehicle, language.text("In the train", "乘車"))]
        if time.wait.seconds > 0 { lines.append(line(time.wait, language.text("Waiting for the train", "候車"))) }
        if time.standardWalk.seconds > 0 { lines.append(line(time.standardWalk, language.text("Walking to change", "轉乘步行"))) }
        if time.airportWalk.seconds > 0 { lines.append(line(time.airportWalk, language.text("Walking at the airport", "機場轉乘步行"))) }
        if time.extraDelay.seconds > 0 { lines.append(line(time.extraDelay, language.text("Delay", "誤點"))) }
        return lines
    }

    /// "Total 25 min, feels like 31 min 4 s".
    public static func totalText(of time: PerceivedJourneyTime, in language: DisplayLanguage) -> String {
        let takes = durationText(seconds: time.elapsedSeconds, in: language)
        let feels = durationText(seconds: time.perceivedSeconds, in: language)
        return language.text("Total \(takes), feels like \(feels)", "合計 \(takes)，體感 \(feels)")
    }

    /// How the change compares with the direct train, as it feels and by
    /// the clock; `nil` without both.
    public func verdictText(in language: DisplayLanguage) -> String? {
        guard let difference else { return nil }
        let feels = Self.durationText(seconds: difference.perceivedSeconds, in: language)
        let clock = Self.durationText(seconds: difference.elapsedSeconds, in: language)
        let felt = if difference.perceivedSeconds > 0 {
            language.text("Changing feels \(feels) longer than the direct train.", "轉乘感覺比直達久 \(feels)。")
        } else if difference.perceivedSeconds < 0 {
            language.text("Changing feels \(feels) shorter than the direct train.", "轉乘感覺比直達快 \(feels)。")
        } else {
            language.text("Both feel about the same.", "兩種走法體感差不多。")
        }
        let timed = if difference.elapsedSeconds > 0 {
            language.text("By the clock it takes \(clock) more.", "照時鐘算多花 \(clock)。")
        } else if difference.elapsedSeconds < 0 {
            language.text("By the clock it takes \(clock) less.", "照時鐘算少花 \(clock)。")
        } else {
            language.text("By the clock they take the same time.", "照時鐘算一樣久。")
        }
        return felt + BuildQuoteSummary.sentenceGap(in: language) + timed
    }

    /// Whether the figures come from a plan's whole minutes.
    public var isEstimate: Bool {
        (direct?.isScenarioEstimate ?? false) || (change?.isScenarioEstimate ?? false)
    }

    /// The nearest second, half a second away from zero, as
    /// ``PerceivedJourneyTime/perceivedSeconds`` rounds the whole.
    static func roundedSeconds(_ hundredths: Int) -> Int {
        let (whole, fraction) = hundredths.quotientAndRemainder(dividingBy: 100)
        return whole + (abs(fraction) >= 50 ? fraction.signum() : 0)
    }
}
