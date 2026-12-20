import Foundation
@testable import GameCore
import XCTest

final class BusSaveHardeningTests: XCTestCase {
    private func busWorld() throws -> GameWorld {
        let cell = Land.cellLength
        var world = GameWorld(bounds: try WorldBounds(width: 64 * cell, height: 16 * cell),
                              economy: GameEconomy(balance: 1_000_000_000, costs: testCosts))
        world.enableRoads()
        let road = (5...30).map { CellPosition(row: 8, column: $0) }
        try world.setRoads(road, in: [LandBlock(row: 0, column: 0), LandBlock(row: 0, column: 1)])
        _ = try world.createBusRoute(to: nil, stops: [road[0], road[25]], service: .every(minutes: 1),
                                     buses: 20, vehicle: .articulated)
        return world
    }

    func testPassengerAndLedgerBounds() throws {
        var route = try busWorld().busRoutes[0]
        route.ridersToday = 1_000_000
        route.days = [BusDay(day: 1, riders: 432_000, fares: 648_000_000, cost: 900_000_000, subsidy: 100_000_000)]
        XCTAssertTrue(route.isValid)
        route.ridersToday = .max
        XCTAssertFalse(route.isValid)
        let data = try JSONEncoder().encode(route)
        XCTAssertThrowsError(try JSONDecoder().decode(BusRoute.self, from: data))
        route.ridersToday = 0
        for day in [
            BusDay(day: 1, riders: .max, fares: .zero, cost: .zero),
            BusDay(day: 1, riders: 1, fares: Money(.max), cost: .zero),
            BusDay(day: 1, riders: 1, fares: .zero, cost: Money(.max)),
            BusDay(day: 1, riders: 1, fares: .zero, cost: .zero, subsidy: Money(.max))
        ] {
            route.days = [day]
            XCTAssertFalse(route.isValid)
        }
    }

    func testBusSaveVersions123Through126() throws {
        let encoder = JSONEncoder()
        let data = try encoder.encode(SavedGame(world: busWorld()))
        var save = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var world = try XCTUnwrap(save["world"] as? [String: Any])
        var routes = try XCTUnwrap(world["busRoutes"] as? [[String: Any]])
        // Each step adds only the fields introduced in that version.
        var day = ["day": 0, "riders": 10, "fares": 15_000, "cost": 20_000]
        for version in 123...126 {
            if version == 124 {
                routes[0]["service"] = ["schedule": ["peak": 5, "offPeak": 15]]
                world["busSubsidies"] = true
                day["subsidy"] = 500
            }
            if version == 125 {
                world["busSatisfactionFeedback"] = true
                day["satisfaction"] = 80
            }
            if version == 126 { world["transitDisruptions"] = true }
            routes[0]["days"] = [day]
            world["busRoutes"] = routes
            save["world"] = world
            save["saveVersion"] = version
            let payload = try JSONSerialization.data(withJSONObject: save)
            let loaded = try JSONDecoder().decode(SavedGame.self, from: payload)
            let route = try XCTUnwrap(loaded.world.busRoutes.first)
            XCTAssertEqual(route.vehicle, .articulated)
            XCTAssertEqual(route.service, version >= 124 ? .schedule(peak: 5, offPeak: 15, low: nil) : .every(minutes: 1))
            XCTAssertEqual(route.days.first?.subsidy, version >= 124 ? Money(500) : Money.zero)
            XCTAssertEqual(route.days.first?.satisfaction, version >= 125 ? 80 : nil)
            XCTAssertEqual(loaded.world.busSubsidies, version >= 124)
            XCTAssertEqual(loaded.world.busSatisfactionFeedback, version >= 125)
            XCTAssertEqual(loaded.world.transitDisruptions, version >= 126)
            let current = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(loaded)) as? [String: Any])
            XCTAssertEqual(current["saveVersion"] as? Int, SavedGame.currentVersion)
        }
    }
}
