import Foundation
import XCTest
@testable import GameCore

final class BusVehicleTierTests: XCTestCase {
    func testStandardTierMatchesLegacyConstants() {
        let standard = BusVehicleKind.standard
        XCTAssertEqual(standard.capacity, BusRoute.capacity)
        XCTAssertEqual(standard.metresPerHour, BusRoute.metresPerHour)
        XCTAssertEqual(standard.price, BusRoute.busPrice)
        XCTAssertEqual(standard.costPerKilometre, BusRoute.costPerKilometre)
        XCTAssertEqual(standard.seats, 26)
    }

    func testVehicleTierDifferentiation() {
        XCTAssertLessThan(BusVehicleKind.minibus.capacity, BusVehicleKind.standard.capacity)
        XCTAssertGreaterThan(BusVehicleKind.electric.capacity, BusVehicleKind.standard.capacity)
        XCTAssertGreaterThan(BusVehicleKind.articulated.capacity, BusVehicleKind.standard.capacity * 2)
        XCTAssertEqual(BusVehicleKind.coach.seats, BusVehicleKind.coach.capacity)
        XCTAssertGreaterThan(BusVehicleKind.coach.metresPerHour, BusVehicleKind.standard.metresPerHour)
        XCTAssertLessThan(BusVehicleKind.electric.costPerKilometre, BusVehicleKind.standard.costPerKilometre)
        XCTAssertGreaterThan(BusVehicleKind.electric.price, BusVehicleKind.standard.price)
        XCTAssertLessThan(BusVehicleKind.minibus.costPerKilometre, BusVehicleKind.standard.costPerKilometre)
    }

    func testCreateAndSwitchVehicleChargesPriceDeltaOnly() throws {
        let cell = Land.cellLength
        var world = GameWorld(
            bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
        )
        world.setEconomyMode(.management)
        world.enableRoads()
        let cells = (5...15).map { CellPosition(row: 8, column: $0) }
        try world.setRoads(cells, in: [LandBlock(row: 0, column: 0)])

        let beforeOpen = world.economy.balance
        let route = try world.createBusRoute(
            to: nil,
            stops: [cells[0], cells[10]],
            service: .every(minutes: 10),
            buses: 2,
            vehicle: .minibus
        )
        XCTAssertEqual(route.vehicle, .minibus)
        let expectedOpenPrice = BusRoute.stopPrice + BusRoute.stopPrice + BusVehicleKind.minibus.price + BusVehicleKind.minibus.price
        XCTAssertEqual(beforeOpen - world.economy.balance, expectedOpenPrice)

        // Upgrading 2 minibuses -> 2 articulated buses pays only the unit difference * 2.
        let beforeUpgrade = world.economy.balance
        try world.setBusVehicle(route.id, to: .articulated)
        let unitDelta = BusVehicleKind.articulated.price - BusVehicleKind.minibus.price
        XCTAssertEqual(beforeUpgrade - world.economy.balance, unitDelta + unitDelta)
        XCTAssertEqual(world.busRoute(id: route.id)?.vehicle, .articulated)

        // Switching to a cheaper tier charges nothing and does not refund.
        let beforeDowngrade = world.economy.balance
        try world.setBusVehicle(route.id, to: .electric)
        XCTAssertEqual(world.economy.balance, beforeDowngrade)
        XCTAssertEqual(world.busRoute(id: route.id)?.vehicle, .electric)
    }

    func testVehicleAffectsSpeedCapacityAndDailyCost() {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [4_000]
        let standard = BusRoute(id: BusRouteID(rawValue: 1), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .standard)
        let electric = BusRoute(id: BusRouteID(rawValue: 2), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .electric)
        let articulated = BusRoute(id: BusRouteID(rawValue: 3), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .articulated)
        let coach = BusRoute(id: BusRouteID(rawValue: 4), station: nil, stops: stops, legMetres: legs, service: .every(minutes: 10), buses: 3, vehicle: .coach)

        XCTAssertLessThan(coach.roundTripMinutes, standard.roundTripMinutes)
        XCTAssertGreaterThan(articulated.dailyCapacity, standard.dailyCapacity)
        XCTAssertLessThan(electric.dailyCost, standard.dailyCost)
        XCTAssertGreaterThan(articulated.dailyCost, standard.dailyCost)
    }

    func testLegacyBusRouteDecodesAsStandard() throws {
        let legacyJSON = """
        {
          "id": 7,
          "stops": [{"row": 1, "column": 2}, {"row": 1, "column": 5}],
          "legMetres": [192],
          "service": {"every": 10},
          "buses": 2,
          "days": []
        }
        """
        let decoded = try JSONDecoder().decode(BusRoute.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.vehicle, .standard)
        XCTAssertEqual(decoded.buses, 2)
    }
}
