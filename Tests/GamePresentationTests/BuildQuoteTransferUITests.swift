import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1345: the build estimate card (``BuildQuoteDraft``,
/// ``BuildQuoteSummary``) and the direct-or-change comparison
/// (``JourneyFeelComparison``).
final class BuildQuoteTransferUITests: XCTestCase {
    private typealias Quote = MultiBuildQuote

    private func stretch(from x: Int64, to end: Int64, y: Int64 = 4_096) -> PlayerCommand.TrackStretch {
        let a = WorldCoordinate(x: x, y: y)
        let b = WorldCoordinate(x: end, y: y)
        return PlayerCommand.TrackStretch(start: .point(a.plan), end: .point(b.plan), from: a, to: b,
                                          curve: .straight, profile: .uniform, structure: .surface, ground: [a.plan, b.plan])
    }

    // MARK: - Build estimate

    func testDraftContinuesFromAnEarlierEndAndSkipsRepeats() {
        var draft = BuildQuoteDraft()
        XCTAssertTrue(draft.isEmpty)
        let first = stretch(from: 1_024, to: 12_288)
        let second = stretch(from: 12_288, to: 22_528)
        let apart = stretch(from: 1_024, to: 12_288, y: 8_192)
        XCTAssertTrue(draft.add(first))
        XCTAssertTrue(draft.add(second))
        XCTAssertTrue(draft.add(apart))
        XCTAssertFalse(draft.add(first), "the same stretch twice is left out")
        XCTAssertEqual(draft.count, 3)
        XCTAssertEqual(draft.steps[0].work, .track(first, after: nil))
        XCTAssertEqual(draft.steps[1].work, .track(second, after: draft.steps[0].id))
        XCTAssertEqual(draft.steps[2].work, .track(apart, after: nil))
        XCTAssertEqual(Set(draft.steps.map(\.id)).count, 3)

        draft.removeLast()
        XCTAssertEqual(draft.count, 2)
        XCTAssertTrue(draft.add(apart))
        XCTAssertEqual(Set(draft.steps.map(\.id)).count, 3, "a stretch taken off does not lend its number")
        draft.removeAll()
        XCTAssertTrue(draft.isEmpty)
        draft.removeLast()
        XCTAssertTrue(draft.isEmpty)
    }

    func testCoveredEstimateSaysSo() throws {
        let world = try makeWorld(width: 32_768, height: 16_384, balance: 100_000_000)
        var draft = BuildQuoteDraft()
        draft.add(stretch(from: 1_024, to: 12_288))
        draft.add(stretch(from: 12_288, to: 22_528))
        let quote = Quote(steps: draft.steps, in: world, revision: 0)
        XCTAssertNil(quote.failure)
        let summary = BuildQuoteSummary(quote: quote, stepCount: draft.count, economy: world.economy)
        XCTAssertTrue(summary.isCovered)
        XCTAssertEqual(summary.pricedCount, 2)
        XCTAssertEqual(summary.affordableCount, 2)
        XCTAssertEqual(summary.totalCost, quote.totalCost)
        XCTAssertGreaterThan(summary.totalCost, .zero)
        XCTAssertEqual(summary.shortfall, .zero)
        XCTAssertEqual(summary.titleText(in: .english), "Estimate · 2 stretches")
        XCTAssertEqual(summary.titleText(in: .traditionalChinese), "工程試算 · 2 段")
        XCTAssertEqual(summary.fundsText(in: .english), "Cash covers all of it")
        XCTAssertEqual(summary.totalText(in: .english), "Total \(quote.totalCost.wholeText)")
        XCTAssertEqual(summary.cashText(in: .traditionalChinese), "現金 \(world.economy.balance.wholeText)")
        XCTAssertNil(summary.progressText(in: .english))
        XCTAssertNil(summary.blockedText(in: .english))
        // The world is only read.
        XCTAssertEqual(world.network.edges.count, 0)
    }

    func testShortfallSaysHowManyStretchesTheCashBuilds() throws {
        let rich = try makeWorld(width: 32_768, height: 16_384, balance: 100_000_000)
        var draft = BuildQuoteDraft()
        draft.add(stretch(from: 1_024, to: 12_288))
        draft.add(stretch(from: 12_288, to: 22_528))
        draft.add(stretch(from: 22_528, to: 31_744))
        let priced = Quote(steps: draft.steps, in: rich, revision: 0)
        XCTAssertEqual(priced.items.count, 3)
        let firstCost = priced.items[0].cost
        let cash = firstCost + Money(1)
        let poor = try makeWorld(width: 32_768, height: 16_384, balance: cash)
        let quote = Quote(steps: draft.steps, in: poor, revision: 0)
        XCTAssertEqual(quote.totalCost, priced.totalCost, "the price does not depend on the cash")

        let summary = BuildQuoteSummary(quote: quote, stepCount: draft.count, economy: poor.economy)
        XCTAssertFalse(summary.isCovered)
        XCTAssertEqual(summary.affordableCount, 1)
        XCTAssertEqual(summary.shortfall, quote.totalCost - cash)
        XCTAssertEqual(summary.shortfall, quote.shortfall)
        XCTAssertEqual(summary.fundsText(in: .english), "Short by \(summary.shortfall.wholeText)")
        XCTAssertEqual(summary.fundsText(in: .traditionalChinese), "資金缺口 \(summary.shortfall.wholeText)")
        XCTAssertEqual(summary.progressText(in: .english), "Cash in hand builds the first 1 of 3 stretches")
        XCTAssertEqual(summary.progressText(in: .traditionalChinese), "手頭現金可完成前 1 段（共 3 段）")

        // The cash moves with the clock; the card weighs the quote against
        // the cash now, not the cash it was worked out with.
        let later = GameEconomy(balance: priced.totalCost, costs: testCosts)
        let paid = BuildQuoteSummary(quote: quote, stepCount: draft.count, economy: later)
        XCTAssertTrue(paid.isCovered)
        XCTAssertEqual(paid.cash, priced.totalCost)
        XCTAssertNil(paid.progressText(in: .english))

        let broke = BuildQuoteSummary(quote: quote, stepCount: draft.count, economy: GameEconomy(balance: .zero, costs: testCosts))
        XCTAssertEqual(broke.affordableCount, 0)
        XCTAssertEqual(broke.progressText(in: .english), "Cash in hand doesn't cover the first stretch")
        XCTAssertEqual(broke.shortfall, quote.totalCost)
    }

    func testBlockedStretchIsNamedWithWhatTheTotalCovers() {
        let blocked = BuildQuoteSummary(
            stepCount: 3, pricedCount: 1, affordableCount: 1, totalCost: 100, cash: 500, shortfall: .zero,
            blockedStep: 2, blockage: .missingTrack(Quote.DraftID(1))
        )
        XCTAssertFalse(blocked.isCovered)
        XCTAssertEqual(blocked.fundsText(in: .english), "Cash covers the stretches priced")
        XCTAssertEqual(blocked.blockedText(in: .english),
                       "Stretch 2 can't be built as drawn: It doesn't join the stretch before it. The total covers the stretch before it.")
        XCTAssertEqual(blocked.blockedText(in: .traditionalChinese), "第 2 段照目前畫法蓋不了：接不上前一段。合計只含它之前的 1 段。")

        let third = BuildQuoteSummary(
            stepCount: 4, pricedCount: 2, affordableCount: 2, totalCost: 100, cash: 500, shortfall: .zero,
            blockedStep: 3, blockage: .construction(.invalidTrackGeometry)
        )
        let text = third.blockedText(in: .english) ?? ""
        XCTAssertTrue(text.hasPrefix("Stretch 3 can't be built as drawn: "), text)
        XCTAssertTrue(text.hasSuffix("The total covers the 2 stretches before it."), text)

        let first = BuildQuoteSummary(
            stepCount: 1, pricedCount: 0, affordableCount: 0, totalCost: .zero, cash: 500, shortfall: .zero,
            blockedStep: 1, blockage: .cyclicDependency(Quote.DraftID(1))
        )
        XCTAssertEqual(first.blockedText(in: .english), "Stretch 1 can't be built as drawn: It doesn't join the stretch before it.")
        XCTAssertNil(first.progressText(in: .english))
    }

    func testGapSaturatesAndNeverGoesBelowZero() {
        XCTAssertEqual(BuildQuoteSummary.gap(Money(.max), Money(-10)), Money(.max))
        XCTAssertEqual(BuildQuoteSummary.gap(Money(100), Money(300)), .zero)
        XCTAssertEqual(BuildQuoteSummary.gap(Money(300), Money(100)), Money(200))
    }

    @MainActor
    func testNetworkToolAddsItsStretchAndCarriesOnWithoutBuilding() throws {
        let world = try makeWorld(width: 32_768, height: 16_384, balance: 100_000_000)
        let session = GameSession(world: world)
        session.selectTool(.network)
        var draft = BuildQuoteDraft()
        XCTAssertFalse(session.networkDraftJoinsQuote, "nothing drawn yet")
        XCTAssertFalse(session.addNetworkDraft(to: &draft))
        XCTAssertTrue(draft.isEmpty)

        session.tapNetwork(at: PlanPoint(x: 2_048, y: 4_096), reach: 16)
        session.tapNetwork(at: PlanPoint(x: 12_288, y: 4_096), reach: 16)
        let firstCost = try XCTUnwrap(session.networkPreview?.cost)
        let end = session.networkEnd
        XCTAssertTrue(session.networkDraftJoinsQuote)
        XCTAssertTrue(session.addNetworkDraft(to: &draft))
        XCTAssertEqual(draft.count, 1)
        XCTAssertEqual(session.networkStart, end, "carries on from the stretch's end")
        XCTAssertNil(session.networkEnd)
        XCTAssertEqual(session.world, world, "nothing is built")

        session.tapNetwork(at: PlanPoint(x: 22_528, y: 4_096), reach: 16)
        XCTAssertTrue(session.addNetworkDraft(to: &draft))
        XCTAssertEqual(draft.count, 2)
        guard case .track(_, let after) = draft.steps[1].work else { return XCTFail("a stretch of track") }
        XCTAssertEqual(after, draft.steps[0].id, "the second stretch continues the first")

        let quote = try XCTUnwrap(session.buildQuote(of: draft))
        XCTAssertNil(quote.failure)
        XCTAssertEqual(quote.items.count, 2)
        XCTAssertEqual(quote.items[0].cost, firstCost, "the estimate prices a stretch as its ✓ does")
        XCTAssertEqual(session.world, world)
        XCTAssertNil(session.buildQuote(of: BuildQuoteDraft()))

        session.networkBuildsDouble = true
        session.tapNetwork(at: PlanPoint(x: 30_720, y: 4_096), reach: 16)
        XCTAssertFalse(session.networkDraftJoinsQuote, "double track is built with ✓ alone")
        XCTAssertFalse(session.addNetworkDraft(to: &draft))
        XCTAssertEqual(draft.count, 2)
    }

    // MARK: - Direct or change

    func testDurationsReadAsMinutesAndSeconds() {
        typealias C = JourneyFeelComparison
        XCTAssertEqual(C.durationText(seconds: 45, in: .english), "45 s")
        XCTAssertEqual(C.durationText(seconds: 720, in: .english), "12 min")
        XCTAssertEqual(C.durationText(seconds: 750, in: .english), "12 min 30 s")
        XCTAssertEqual(C.durationText(seconds: -90, in: .english), "1 min 30 s")
        XCTAssertEqual(C.durationText(seconds: 0, in: .english), "0 s")
        XCTAssertEqual(C.durationText(seconds: 750, in: .traditionalChinese), "12 分 30 秒")
        XCTAssertEqual(C.sensitivityText(in: .english), "Each minute of delay feels like 3 min 1 s.")
        XCTAssertEqual(C.delayText(minutes: 5, in: .traditionalChinese), "誤點：5 分")
    }

    func testBreakdownAndVerdictForTheDecisionsExample() throws {
        let direct = try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 1_200, waitSeconds: 0))
        let change = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 900, transferWalk: .standard(seconds: 100), waitSeconds: 150))
        let comparison = JourneyFeelComparison(direct: direct, change: change, delayOn: .change, delayMinutes: 0)
        XCTAssertEqual(comparison.difference?.perceivedSeconds, 45)
        XCTAssertEqual(comparison.difference?.elapsedSeconds, -50)
        XCTAssertEqual(comparison.verdictText(in: .english),
                       "Changing feels 45 s longer than the direct train. By the clock it takes 50 s less.")
        XCTAssertEqual(comparison.verdictText(in: .traditionalChinese), "轉乘感覺比直達久 45 秒。照時鐘算少花 50 秒。")
        XCTAssertFalse(comparison.isEstimate)

        XCTAssertEqual(JourneyFeelComparison.breakdown(of: change, in: .english), [
            "In the train: 15 min, feels like 15 min",
            "Waiting for the train: 2 min 30 s, feels like 3 min 26 s",
            "Walking to change: 1 min 40 s, feels like 2 min 19 s",
        ])
        XCTAssertEqual(JourneyFeelComparison.breakdown(of: direct, in: .english), ["In the train: 20 min, feels like 20 min"])
        XCTAssertEqual(JourneyFeelComparison.totalText(of: change, in: .english), "Total 19 min 10 s, feels like 20 min 45 s")

        let airport = try XCTUnwrap(PerceivedJourneyTime(
            onTimeInVehicleSeconds: 60, transferWalk: .airport(seconds: 100), waitSeconds: 0, extraDelaySeconds: 60))
        XCTAssertEqual(JourneyFeelComparison.breakdown(of: airport, in: .traditionalChinese), [
            "乘車：1 分，體感 1 分",
            "機場轉乘步行：1 分 40 秒，體感 3 分 7 秒",
            "誤點：1 分，體感 3 分 1 秒",
        ])

        let same = JourneyFeelComparison(direct: direct, change: direct, delayOn: .direct, delayMinutes: 0)
        XCTAssertEqual(same.verdictText(in: .english), "Both feel about the same. By the clock they take the same time.")
        let faster = JourneyFeelComparison(direct: change, change: direct, delayOn: .direct, delayMinutes: 0)
        XCTAssertEqual(faster.verdictText(in: .english),
                       "Changing feels 45 s shorter than the direct train. By the clock it takes 50 s more.")
    }

    func testWithoutBothWaysThereIsNoVerdict() throws {
        let direct = try XCTUnwrap(PerceivedJourneyTime(onTimeInVehicleSeconds: 600, waitSeconds: 60))
        let alone = JourneyFeelComparison(direct: direct, change: nil, delayOn: .change, delayMinutes: 10)
        XCTAssertNil(alone.difference)
        XCTAssertNil(alone.verdictText(in: .english))
        let none = JourneyFeelComparison(direct: nil, change: nil, delayOn: .direct, delayMinutes: 0)
        XCTAssertNil(none.verdictText(in: .traditionalChinese))
        XCTAssertFalse(none.isEstimate)
    }

    func testDelayFallsOnTheChosenWayAndIsHeldToTheSlider() throws {
        let (world, from, to) = try network()
        let plan = JourneyPlan(world: world, from: from, to: to)
        let onTime = JourneyFeelComparison(plan: plan, delayMinutes: 0, delayOn: .change)
        let base = try XCTUnwrap(onTime.difference)
        XCTAssertTrue(onTime.isEstimate)
        XCTAssertNotNil(onTime.directLines)
        XCTAssertNotNil(onTime.changeLines)

        let late = JourneyFeelComparison(plan: plan, delayMinutes: 10, delayOn: .change)
        XCTAssertEqual(try XCTUnwrap(late.difference).perceivedHundredths - base.perceivedHundredths, 180_600)
        XCTAssertEqual(try XCTUnwrap(late.difference).elapsedSeconds - base.elapsedSeconds, 600)
        XCTAssertEqual(late.change?.extraDelay.seconds, 600)
        XCTAssertEqual(late.direct?.extraDelay.seconds, 0)

        let directLate = JourneyFeelComparison(plan: plan, delayMinutes: 10, delayOn: .direct)
        XCTAssertEqual(try XCTUnwrap(directLate.difference).perceivedHundredths - base.perceivedHundredths, -180_600)

        XCTAssertEqual(JourneyFeelComparison(plan: plan, delayMinutes: 99, delayOn: .change).delayMinutes,
                       JourneyFeelComparison.maximumDelayMinutes)
        XCTAssertEqual(JourneyFeelComparison(plan: plan, delayMinutes: -5, delayOn: .change).delayMinutes, 0)
        // Read only: the plan is the same after every comparison.
        XCTAssertEqual(JourneyPlan(world: world, from: from, to: to), plan)
    }

    /// The first line ends at B, where the second starts; a direct
    /// service connects A and D too (as ``PerceivedJourneyTimeTests``).
    private func network() throws -> (GameWorld, StationID, StationID) {
        var world = try makeWorld(width: 600_000, height: 100_000, balance: 100_000_000)
        let start = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 50_000))
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 420_000, y: 50_000))
        let edge = try world.buildTrackEdge(from: start, to: end)
        func station(_ name: String, at x: Int64) throws -> StationID {
            let id = try world.buildStation(named: name, at: PlanPoint(x: x, y: 51_000)).id
            try world.addTrackPlatform(id, on: edge, from: x - 2_000, to: x + 2_000)
            return id
        }
        func line(_ name: String, from: StationID, to: StationID) throws {
            let id = try world.createLine(named: name, stops: [from, to]).id
            try world.setLineServiceWindow(id, to: .allDay)
            try world.setLineTrainsInService(id, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        }
        let a = try station("A", at: 20_000)
        let b = try station("B", at: 120_000)
        let d = try station("D", at: 320_000)
        try line("First", from: a, to: b)
        try line("Second", from: b, to: d)
        try line("Direct", from: a, to: d)
        world.setEconomyMode(.management)
        try world.setModeShift(.simple)
        return (world, a, d)
    }
}
