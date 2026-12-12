import GameCore
@testable import GamePresentation
import XCTest

final class MultiBuildQuoteTests: XCTestCase {
    private typealias Quote = MultiBuildQuote
    private typealias Step = Quote.Step
    private typealias ID = Quote.DraftID

    private func base(cash: Money = 1_000_000) throws -> GameWorld {
        try makeWorld(width: 32_768, height: 16_384, balance: cash)
    }

    private func stretch(
        y: Int64 = 4_096, from x: Int64 = 1_024, to end: Int64 = 31_744, structure: TrackStructure = .surface
    ) -> PlayerCommand.TrackStretch {
        let a = WorldCoordinate(x: x, y: y)
        let b = WorldCoordinate(x: end, y: y)
        return PlayerCommand.TrackStretch(start: .point(a.plan), end: .point(b.plan), from: a, to: b,
                                          curve: .straight, profile: .uniform, structure: structure, ground: [a.plan, b.plan])
    }

    private func station(_ id: Int, platforms: [Quote.Platform] = []) -> Step {
        Step(id: ID(id), .station(name: "West", at: PlanPoint(x: 3_072, y: 4_608), platforms: platforms))
    }

    func testSingleStepsMatchActualDebits() throws {
        var live = try base()
        let plan = stretch(structure: .elevated)
        let track = Quote(steps: [Step(id: ID(1), .track(plan))], in: live, revision: 7)
        let start = try live.buildTrackNode(at: plan.from)
        let end = try live.buildTrackNode(at: plan.to)
        let edge = try live.buildTrackEdge(from: start, to: end, structure: .elevated)
        XCTAssertNil(track.firstBlockingError)
        XCTAssertEqual(track.revision, 7)
        XCTAssertGreaterThan(track.totalCost, .zero)
        XCTAssertEqual(track.items.map(\.cost), [track.cash - live.economy.balance])

        let platform = Quote.Platform(on: .existing(edge), from: 0, to: 4_096)
        let stop = Quote(steps: [station(2, platforms: [platform])], in: live, revision: 8)
        let built = try live.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 4_608))
        try live.addTrackPlatform(built.id, on: edge, from: 0, to: 4_096)
        XCTAssertNil(stop.firstBlockingError)
        XCTAssertEqual(stop.totalCost, stop.cash - live.economy.balance)
    }

    @MainActor
    func testCrossoverMatchesNetworkToolAndDoesNotChangeSessionRevision() throws {
        var world = try base()
        let a = try stretch().build(in: &world, heights: nil).edge
        let b = try stretch(y: 4_416).build(in: &world, heights: nil).edge
        let session = GameSession(world: world)
        session.selectTool(.network)
        session.tapNetwork(at: PlanPoint(x: 10_240, y: 4_096), reach: 16)
        session.tapNetwork(at: PlanPoint(x: 16_384, y: 4_416), reach: 16)
        let step = Step(id: ID(3), .crossover(from: .existing(a), start: 9_216, to: .existing(b), end: 15_360))
        let quote = session.multiBuildQuote([step, step])
        XCTAssertEqual(quote, session.multiBuildQuote([step]))
        XCTAssertEqual(quote.revision, session.buildQuoteRevision)
        XCTAssertEqual(session.world, world)
        XCTAssertNil(quote.firstBlockingError)
        XCTAssertEqual(quote.totalCost, try XCTUnwrap(session.networkPreview?.cost))
        session.buildNetworkTrack()
        XCTAssertEqual(session.world.network.edges.count, 5)
        XCTAssertEqual(quote.totalCost, world.economy.balance - session.world.economy.balance)
        XCTAssertNotEqual(quote.revision, session.buildQuoteRevision)
    }

    func testDeduplicatesSelectionsAndResolvesAliasesWithoutChargingGuides() throws {
        let world = try base()
        let track = Step(id: ID(1), .track(stretch()))
        let alias = Step(id: ID(2), track.work)
        let a = Quote.Platform(on: .draft(track.id), from: 0, to: 4_096)
        let b = Quote.Platform(on: .draft(alias.id), from: 0, to: 4_096)
        let steps = [Step(id: track.id, .helperCenterline), track, alias, track,
                     station(3, platforms: [b, a]), station(4, platforms: [a])]
        let quote = Quote(steps: steps, in: world, revision: 2)
        XCTAssertNil(quote.failure)
        XCTAssertEqual(quote.items.map(\.stepIndex), [1, 4])
        XCTAssertEqual(quote.items.map(\.id), [track.id, ID(3)])
        let once = Quote(steps: [track, station(3, platforms: [a])], in: world, revision: 2)
        XCTAssertEqual(quote.items.map(\.cost), once.items.map(\.cost))
        XCTAssertEqual(quote, Quote(steps: steps, in: world, revision: 2))
    }

    func testDependenciesPrecedeFirstUseAndSurviveTurnoutSplits() throws {
        let world = try base()
        let crossing = Step(id: ID(3), .crossover(from: .draft(ID(1)), start: 9_216, to: .draft(ID(2)), end: 15_360))
        let second = Step(id: ID(4), .crossover(from: .draft(ID(1)), start: 21_504, to: .draft(ID(2)), end: 27_648))
        let platforms = [Quote.Platform(on: .draft(ID(1)), from: 16_384, to: 20_480),
                         Quote.Platform(on: .draft(ID(2)), from: 16_384, to: 20_480)]
        let middle = Step(id: ID(5), .station(name: "Middle", at: PlanPoint(x: 19_456, y: 4_928), platforms: platforms))
        let steps = [crossing, Step(id: ID(2), .track(stretch(y: 4_416))),
                     Step(id: ID(1), .track(stretch())), second, middle]
        let quote = Quote(steps: steps, in: world, revision: 0)
        XCTAssertNil(quote.failure)
        XCTAssertEqual(quote.items.map(\.stepIndex), [2, 1, 0, 3, 4])
        XCTAssertEqual(quote.items.first { $0.stepIndex == 0 }?.cost, quote.items.first { $0.stepIndex == 3 }?.cost)
        XCTAssertEqual(quote.totalCost, quote.items.reduce(Money.zero) { $0 + $1.cost })
        XCTAssertEqual(world, try base())
    }

    func testSecondStepFailsAfterStationDebitAndLeavesLiveWorldUntouched() throws {
        let world = try base()
        let before = world
        let track = Step(id: ID(1), .track(stretch()))
        let invalid = Quote.Platform(on: .draft(track.id), from: 0, to: 40_000)
        let steps = [track, station(2, platforms: [invalid]), station(3)]
        let quote = Quote(steps: steps, in: world, revision: 0)
        XCTAssertEqual(quote.firstBlockingError?.stepIndex, 1)
        XCTAssertEqual(quote.firstBlockingError?.reason, .construction(.invalidPlatform))
        XCTAssertEqual(quote.items.map(\.id), [track.id])
        XCTAssertEqual(quote.totalCost, Quote(steps: [track], in: world, revision: 0).totalCost)
        XCTAssertEqual(world.economy.balance, before.economy.balance)
        XCTAssertEqual(world, before)
    }

    func testFundingGapContinuesPastFirstUnaffordableItem() throws {
        let cash = testCosts.station
        let world = try base(cash: cash)
        let steps = [station(1), Step(id: ID(2), .track(stretch(to: 12_288))),
                     Step(id: ID(3), .track(stretch(from: 12_288), after: ID(2)))]
        let quote = Quote(steps: steps, in: world, revision: 1)
        var live = try base()
        let before = live.economy.balance
        try live.buildStation(named: "West", at: PlanPoint(x: 3_072, y: 4_608))
        let first = try stretch(to: 12_288).build(in: &live, heights: nil)
        let throughSecond = before - live.economy.balance
        _ = try stretch(from: 12_288).starting(at: first.to).build(in: &live, heights: nil)
        let total = before - live.economy.balance
        XCTAssertNil(quote.failure)
        XCTAssertEqual(quote.items.map(\.cumulativeCost), [cash, throughSecond, total])
        XCTAssertEqual(quote.items.map(\.shortfall), [.zero, throughSecond - cash, total - cash])
        XCTAssertEqual(quote.firstBlockingError?.stepIndex, 1)
        XCTAssertEqual(quote.firstBlockingError?.reason, .construction(.insufficientFunds(required: throughSecond, available: cash)))
        XCTAssertEqual(quote.shortfall, total - cash)
        XCTAssertEqual(world.economy.balance, cash)
        XCTAssertNil(Quote(steps: steps, in: try base(cash: total), revision: 1).firstBlockingError)
    }

    func testFreeAndEmptyPlansDoNotChargeEvenInDebt() throws {
        var world = try base(cash: -50)
        XCTAssertEqual(Quote(steps: [], in: world, revision: 1).shortfall, .zero)
        XCTAssertEqual(Quote(steps: [station(1)], in: world, revision: 1).shortfall, testCosts.station + 50)
        world.setUnlimitedFunds(true)
        let free = Quote(steps: [station(1)], in: world, revision: 2)
        XCTAssertNil(free.firstBlockingError)
        XCTAssertEqual(free.items.map(\.cost), [.zero])
        XCTAssertEqual(free.shortfall, .zero)
    }

    func testExistingReferenceCannotGuessThePreviewEdgeNumber() throws {
        let track = Step(id: ID(1), .track(stretch()))
        let guessed = Quote.Platform(on: .existing(.edge(1)), from: 0, to: 4_096)
        let quote = Quote(steps: [track, station(2, platforms: [guessed])], in: try base(cash: 1), revision: 0)
        XCTAssertEqual(quote.firstBlockingError?.stepIndex, 0)
        XCTAssertEqual(quote.failure?.stepIndex, 1)
        XCTAssertEqual(quote.failure?.reason, .construction(.unknownTrackEdge(.edge(1))))
    }

    func testInvalidDraftReferencesAreStructuredAndKeepOriginalIndices() throws {
        let world = try base()
        let a = Step(id: ID(1), .track(stretch(), after: ID(2)))
        let b = Step(id: ID(2), .track(stretch(), after: ID(1)))
        let guide = Step(id: ID(2), .helperCenterline)
        let missing = Quote(steps: [guide, a], in: world, revision: 0)
        XCTAssertEqual(missing.failure?.stepIndex, 1)
        XCTAssertEqual(missing.failure?.reason, .missingTrack(ID(2)))
        let wrongKind = Quote(steps: [a, station(2)], in: world, revision: 0)
        XCTAssertEqual(wrongKind.failure?.reason, .missingTrack(ID(2)))
        XCTAssertTrue(wrongKind.items.isEmpty)
        let cycle = Quote(steps: [a, b], in: world, revision: 0)
        XCTAssertEqual(cycle.failure?.reason, .cyclicDependency(ID(1)))
        XCTAssertTrue(cycle.items.isEmpty)
        let reused = Quote(steps: [station(1), a], in: world, revision: 0)
        XCTAssertEqual(reused.failure?.reason, .conflictingID(ID(1)))
    }
}
