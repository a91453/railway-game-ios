import XCTest
@testable import GameCore

final class BusSatisfactionTests: XCTestCase {
    func testSatisfactionRewardsFrequencyLowCrowdingAndCoachComfort() {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [3_000]
        let coach = BusRoute(
            id: BusRouteID(rawValue: 1), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 10), buses: 4, vehicle: .coach
        )
        let standard = BusRoute(
            id: BusRouteID(rawValue: 2), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 10), buses: 4, vehicle: .standard
        )
        let slow = BusRoute(
            id: BusRouteID(rawValue: 3), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 45), buses: 1, vehicle: .standard
        )

        // Comfortable 10-min coach hits 100/100; standard is 92/100; slow 45-min is much lower.
        XCTAssertEqual(coach.satisfactionScore(demandRiders: 1_000), 100)
        XCTAssertEqual(standard.satisfactionScore(demandRiders: 1_000), 92)
        XCTAssertLessThan(slow.satisfactionScore(demandRiders: 1_000), standard.satisfactionScore(demandRiders: 1_000))

        // Overcrowded demand (> dailyCapacity) drops satisfaction sharply.
        XCTAssertLessThan(
            standard.satisfactionScore(demandRiders: standard.dailyCapacity + 500),
            standard.satisfactionScore(demandRiders: standard.dailyCapacity / 2)
        )
    }

    func testSatisfactionMultiplierIsBoundedAndDeterministic() {
        XCTAssertEqual(BusRoute.satisfactionMultiplier(score: 70), 1_000)
        XCTAssertEqual(BusRoute.satisfactionMultiplier(score: 100), 1_150)
        XCTAssertEqual(BusRoute.satisfactionMultiplier(score: 40), 850)
        XCTAssertEqual(BusRoute.satisfactionMultiplier(score: 0), 850)
    }

    func testSettleBusesAppliesFeedbackOnlyWhenEnabled() throws {
        let cell = Land.cellLength
        func makeWorld(feedback: Bool) throws -> GameWorld {
            var world = GameWorld(
                bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
                economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
            )
            world.setEconomyMode(.management)
            world.enableRoads()
            world.setBusSatisfactionFeedback(feedback)
            let cells = (5...15).map { CellPosition(row: 8, column: $0) }
            try world.setRoads(cells, in: [LandBlock(row: 0, column: 0)])
            try world.createBusRoute(
                to: nil, stops: [cells[0], cells[10]],
                service: .every(minutes: 10), buses: 4, vehicle: .coach
            )
            world.busRoutes[0].localTrips = 1_000
            return world
        }

        var offWorld = try makeWorld(feedback: false)
        offWorld.settleBuses(day: 1, time: GameTime(seconds: GameTime.secondsPerDay))
        XCTAssertEqual(offWorld.busRoutes[0].days.last?.riders, 1_000)
        XCTAssertNil(offWorld.busRoutes[0].days.last?.satisfaction)

        var onWorld = try makeWorld(feedback: true)
        onWorld.settleBuses(day: 1, time: GameTime(seconds: GameTime.secondsPerDay))
        let day = try XCTUnwrap(onWorld.busRoutes[0].days.last)
        XCTAssertEqual(day.satisfaction, 100)
        XCTAssertEqual(day.riders, 1_150)
    }
}
