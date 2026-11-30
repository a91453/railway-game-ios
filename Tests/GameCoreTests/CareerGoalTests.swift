import Foundation
@testable import GameCore
import XCTest

/// Decision 1072: optional long-term career goals, midnight and real-line
/// judgement, one-time credits state, validation, and backward-compatible saves.
final class CareerGoalTests: XCTestCase {
    private func makeManagedWorld(balance: Money = Money(50_000_000_000)) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 400_000, height: 64_000),
            economy: fixtureEconomy(balance: balance, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        world.setEconomyMode(.management)
        world.setLineAccounts(true)
        return world
    }

    private func advanceOneDay(_ world: inout GameWorld) throws {
        // Midnight settlement runs at the start of 00:00 on the next day, so
        // starting from 00:00 requires minutesPerDay + 1 (1,441) ticks.
        try world.advance(ticks: Int(GameTime.minutesPerDay) + 1)
    }

    func testNoCareerGoalNeverTriggersAndOmitsKeyInJSON() throws {
        var world = try makeManagedWorld()
        XCTAssertNil(world.careerGoal)
        try advanceOneDay(&world)
        XCTAssertNil(world.careerGoal)

        let data = try JSONEncoder().encode(SavedGame(world: world))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("\"careerGoal\""))
    }

    func testInvalidCareerGoalTargetsAreRejected() throws {
        var world = try makeManagedWorld()
        XCTAssertThrowsError(try world.setCareerGoal(.population(0)))
        XCTAssertThrowsError(try world.setCareerGoal(.equity(.zero)))
        XCTAssertThrowsError(try world.setCareerGoal(.allLinesProfitable(minimumLines: 0)))
        XCTAssertThrowsError(try world.setCareerGoal(.allLinesProfitable(minimumLines: 101)))
        XCTAssertNil(world.careerGoal)
    }

    func testPopulationGoalTriggersOnceAtMidnightAndMarksCreditsShown() throws {
        var world = try makeManagedWorld()
        try world.setCareerGoal(.population(500))
        XCTAssertFalse(world.isCareerGoalMet(.population(500)))

        try advanceOneDay(&world)
        XCTAssertNil(world.careerGoal?.achievedDay)

        // Populate a land cell past the target.
        let cell = LandCell(row: 0, column: 0, use: .residential, residents: 600, jobs: 0)
        try world.setLand([cell])
        XCTAssertTrue(world.isCareerGoalMet(.population(500)))

        try advanceOneDay(&world)
        let firstAchievedDay = try XCTUnwrap(world.careerGoal?.achievedDay)
        XCTAssertEqual(firstAchievedDay, 1)
        XCTAssertEqual(world.careerGoal?.creditsShown, false)

        world.markCareerGoalCreditsShown()
        XCTAssertEqual(world.careerGoal?.creditsShown, true)

        // Advancing further days never overwrites achievedDay or resets creditsShown.
        try advanceOneDay(&world)
        XCTAssertEqual(world.careerGoal?.achievedDay, firstAchievedDay)
        XCTAssertEqual(world.careerGoal?.creditsShown, true)
    }

    func testEquityGoalTriggersAtMidnightWhenNetWorthReachesTarget() throws {
        var world = try makeManagedWorld(balance: Money(10_000_000_000))
        let target = Money(20_000_000_000)
        try world.setCareerGoal(.equity(target))

        try advanceOneDay(&world)
        XCTAssertNil(world.careerGoal?.achievedDay)

        // Raise balance past target equity.
        world.economy.settle(Money(25_000_000_000))
        XCTAssertTrue(world.isCareerGoalMet(.equity(target)))

        try advanceOneDay(&world)
        XCTAssertEqual(world.careerGoal?.achievedDay, 1)
    }

    func testFullMuseumGoalRequiresAllCountableExhibits() throws {
        var world = try makeManagedWorld()
        world.setTourism([
            Attraction(id: AttractionID(rawValue: 1), name: "x", englishName: "x", point: PlanPoint(x: 120_000, y: 2_000), kind: .town, baseStars: 300)
        ])
        try world.setCareerGoal(.fullMuseum)

        // Build a railway museum with fewer than 12 exhibits.
        let museum = try world.placeBuilding(.railwayMuseum, at: PlanPoint(x: 16_384, y: 16_384))
        XCTAssertFalse(world.isCareerGoalMet(.fullMuseum))
        try advanceOneDay(&world)
        XCTAssertNil(world.careerGoal?.achievedDay)

        // Give the museum all 12 countable exhibits.
        let twelveTypes = Array(TrainType.allCases.prefix(Tourism.exhibitsCounted))
        guard let index = world.placedBuildings.firstIndex(where: { $0.id == museum.id }) else {
            return XCTFail("Expected railway museum in placedBuildings")
        }
        world.placedBuildings[index].exhibits = twelveTypes
        XCTAssertTrue(world.isCareerGoalMet(.fullMuseum))

        try advanceOneDay(&world)
        XCTAssertEqual(world.careerGoal?.achievedDay, 1)
    }

    func testAllLinesProfitableGoalChecksMinimumOperatingLinesAndIgnoresFreight() throws {
        var world = try makeManagedWorld()
        try world.setCareerGoal(.allLinesProfitable(minimumLines: 2))

        let s1 = try world.buildStation(named: "A", at: PlanPoint(x: 4_096, y: 8_192)).id
        let s2 = try world.buildStation(named: "B", at: PlanPoint(x: 68_096, y: 8_192)).id
        let s3 = try world.buildStation(named: "C", at: PlanPoint(x: 132_096, y: 8_192)).id
        let s4 = try world.buildStation(named: "D", at: PlanPoint(x: 196_096, y: 8_192)).id

        // Two passenger lines and one freight line, each with a train assigned.
        let l1 = try world.createLine(named: "L1", stops: [s1, s2]).id
        let l2 = try world.createLine(named: "L2", stops: [s2, s3]).id
        let lf = try world.createLine(named: "LF", stops: [s3, s4]).id
        if let idx = world.lines.firstIndex(where: { $0.id == lf }) {
            world.lines[idx].isFreight = true
        }

        let t1 = try world.purchaseTrain(named: "T1").id
        let t2 = try world.purchaseTrain(named: "T2").id
        let tf = try world.purchaseTrain(named: "TF").id
        try world.assignTrain(t1, to: l1)
        try world.assignTrain(t2, to: l2)
        try world.assignTrain(tf, to: lf)

        // Seed line account days for day 0: L1 profitable, L2 losing, LF losing.
        var profitTally = LineTally()
        profitTally.fareRevenue = Money(100_000)
        profitTally.operatingCost = Money(20_000)

        var lossTally = LineTally()
        lossTally.fareRevenue = Money(10_000)
        lossTally.operatingCost = Money(50_000)

        var book = LineAccounts()
        book.lines = [
            LineRecords(line: l1, days: [LineDay(day: 0, tally: profitTally)]),
            LineRecords(line: l2, days: [LineDay(day: 0, tally: lossTally)]),
            LineRecords(line: lf, days: [LineDay(day: 0, tally: lossTally)]),
        ]
        world.lineAccounts = book

        // Only 1 of 2 passenger lines is profitable -> not met.
        XCTAssertEqual(world.profitableOperatingLineSummary(on: 0).operating, 2)
        XCTAssertEqual(world.profitableOperatingLineSummary(on: 0).profitable, 1)
        XCTAssertFalse(world.isCareerGoalMet(.allLinesProfitable(minimumLines: 2), endingWith: 0))

        // Make L2 profitable too (freight LF remains at a loss) -> met!
        book.lines[1].days = [LineDay(day: 0, tally: profitTally)]
        world.lineAccounts = book

        XCTAssertEqual(world.profitableOperatingLineSummary(on: 0).profitable, 2)
        XCTAssertTrue(world.isCareerGoalMet(.allLinesProfitable(minimumLines: 2), endingWith: 0))

        world.judgeCareerGoal(endingWith: 0)
        XCTAssertEqual(world.careerGoal?.achievedDay, 0)
    }

    func testAcquireAllRealLinesRequiresAtLeastOneRailwayAndZeroRemaining() throws {
        var world = try makeManagedWorld()
        try world.setCareerGoal(.acquireAllRealLines)

        // Blank map / no real railways acquired: remaining == 0 must NOT trigger.
        world.judgeCareerGoal(remainingAcquirableRealLines: 0)
        XCTAssertNil(world.careerGoal?.achievedDay)

        // Acquire one real railway line, but 1 still remains -> must NOT trigger.
        let s1 = try world.buildStation(named: "A", at: PlanPoint(x: 4_096, y: 8_192)).id
        let s2 = try world.buildStation(named: "B", at: PlanPoint(x: 68_096, y: 8_192)).id
        let line = try world.createLine(named: "Pingxi", stops: [s1, s2]).id
        world.acquisitions = [
            LineAcquisition(realLine: "tra:PINGXI", line: line, day: 0, value: Money(100_000))
        ]
        world.judgeCareerGoal(remainingAcquirableRealLines: 1)
        XCTAssertNil(world.careerGoal?.achievedDay)

        // Last real line acquired -> remaining == 0 triggers!
        world.judgeCareerGoal(remainingAcquirableRealLines: 0)
        XCTAssertEqual(world.careerGoal?.achievedDay, 0)
    }

    func testSavedGameRoundTripAndBackwardCompatibilityWithoutCareerGoalKey() throws {
        // 1. Round-trip with career goal achieved and credits shown.
        var world = try makeManagedWorld()
        try world.setCareerGoal(.population(1_000_000))
        world.careerGoal = CareerGoalState(goal: .population(1_000_000), achievedDay: 0, creditsShown: true)
        XCTAssertNil(world.careerGoalProblem())

        let encoded = try JSONEncoder().encode(SavedGame(world: world))
        let decoded = try JSONDecoder().decode(SavedGame.self, from: encoded)
        XCTAssertEqual(decoded.world.careerGoal, CareerGoalState(goal: .population(1_000_000), achievedDay: 0, creditsShown: true))
        XCTAssertNil(decoded.world.careerGoalProblem())

        // 2. Old save JSON (missing "careerGoal") decodes cleanly with careerGoal == nil.
        var plainWorld = try makeManagedWorld()
        plainWorld.careerGoal = nil
        let oldData = try JSONEncoder().encode(SavedGame(world: plainWorld))
        let oldDecoded = try JSONDecoder().decode(SavedGame.self, from: oldData)
        XCTAssertNil(oldDecoded.world.careerGoal)
        XCTAssertNil(oldDecoded.world.careerGoalProblem())
    }

    func testValidationRejectsInvalidCareerGoalState() throws {
        var world = try makeManagedWorld()
        world.careerGoal = CareerGoalState(goal: .fullMuseum, achievedDay: nil, creditsShown: true)
        XCTAssertNotNil(world.careerGoalProblem())
        let badCreditsData = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: badCreditsData))

        world.careerGoal = CareerGoalState(goal: .fullMuseum, achievedDay: 5, creditsShown: false)
        XCTAssertNotNil(world.careerGoalProblem())
        let badDayData = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: badDayData))
    }
}
