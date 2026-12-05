import Foundation
import XCTest
@testable import GameCore

final class BusScheduleSubsidyTests: XCTestCase {
    func testScheduleReducesDailyDeparturesAndCostWhenNightRests() throws {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [3_000]
        let allDay = BusRoute(
            id: BusRouteID(rawValue: 1), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 10), buses: 4, vehicle: .standard
        )
        let daytime = BusRoute(
            id: BusRouteID(rawValue: 2), station: nil, stops: stops, legMetres: legs,
            service: .schedule(peak: 10, offPeak: 20, low: nil), buses: 4, vehicle: .standard
        )
        let withNight = BusRoute(
            id: BusRouteID(rawValue: 3), station: nil, stops: stops, legMetres: legs,
            service: .schedule(peak: 10, offPeak: 20, low: 60), buses: 4, vehicle: .standard
        )

        // All-day 10 min = 144 departures.
        XCTAssertEqual(allDay.dailyDepartures, 144)
        // Peak (420 min / 10 = 42) + off-peak (420 min / 20 = 21) + low (0) = 63 departures.
        XCTAssertEqual(daytime.dailyDepartures, 63)
        // With night (600 min / 60 = 10) = 73 departures.
        XCTAssertEqual(withNight.dailyDepartures, 73)
        XCTAssertLessThan(daytime.dailyCost, withNight.dailyCost)
        XCTAssertLessThan(withNight.dailyCost, allDay.dailyCost)
        XCTAssertNil(daytime.headway(for: .low))
        XCTAssertEqual(daytime.headway(for: .peak), 10)
        XCTAssertEqual(daytime.headway(for: .offPeak), 20)

        // Codable round-trip preserves nil low headway cleanly.
        let encoded = try JSONEncoder().encode(daytime.service)
        let decoded = try JSONDecoder().decode(BusService.self, from: encoded)
        XCTAssertEqual(decoded, daytime.service)
    }

    func testDailySubsidyTiersAndAntiExploitGuard() {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [3_000]
        let station = StationID(rawValue: 1)

        // Rural rail feeder (< 300 potential trips): 70% of deficit.
        var ruralFeeder = BusRoute(
            id: BusRouteID(rawValue: 1), station: station, stops: [stops[0]], legMetres: legs,
            service: .every(minutes: 20), buses: 2, vehicle: .minibus
        )
        ruralFeeder.feederTrips = 120
        XCTAssertEqual(ruralFeeder.dailySubsidy(fares: Money(200_000), cost: Money(1_200_000)), Money(700_000))

        // Electric rural rail feeder: 70% + 10% = 80% cap.
        var electricRural = BusRoute(
            id: BusRouteID(rawValue: 2), station: station, stops: [stops[0]], legMetres: legs,
            service: .every(minutes: 20), buses: 2, vehicle: .electric
        )
        electricRural.feederTrips = 120
        XCTAssertEqual(electricRural.dailySubsidy(fares: Money(200_000), cost: Money(1_200_000)), Money(800_000))

        // Busy rail feeder (>= 300 potential trips): 35% of deficit.
        ruralFeeder.feederTrips = 500
        XCTAssertEqual(ruralFeeder.dailySubsidy(fares: Money(200_000), cost: Money(1_200_000)), Money(350_000))

        // Profitable route receives zero subsidy.
        XCTAssertEqual(ruralFeeder.dailySubsidy(fares: Money(1_500_000), cost: Money(1_200_000)), .zero)

        // Ghost route with zero served demand receives zero subsidy (anti-exploit).
        ruralFeeder.feederTrips = 0
        XCTAssertEqual(ruralFeeder.dailySubsidy(fares: .zero, cost: Money(1_200_000)), .zero)

        // Rural city route (no station, < 300 localTrips): 50% of deficit.
        var ruralCity = BusRoute(
            id: BusRouteID(rawValue: 3), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 20), buses: 2, vehicle: .minibus
        )
        ruralCity.localTrips = 150
        XCTAssertEqual(ruralCity.dailySubsidy(fares: Money(200_000), cost: Money(1_200_000)), Money(500_000))
        // Busy city route (>= 300 localTrips, no station): self-sustaining, 0% subsidy.
        ruralCity.localTrips = 400
        XCTAssertEqual(ruralCity.dailySubsidy(fares: Money(200_000), cost: Money(1_200_000)), .zero)
    }

    func testSettleBusesBooksSubsidyOnlyWhenWorldSwitchEnabled() throws {
        let cell = Land.cellLength
        func makeWorld(subsidies: Bool) throws -> GameWorld {
            var world = GameWorld(
                bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
                economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
            )
            world.setEconomyMode(.management)
            world.enableRoads()
            world.setBusSubsidies(subsidies)
            let cells = (5...15).map { CellPosition(row: 8, column: $0) }
            try world.setRoads(cells, in: [LandBlock(row: 0, column: 0)])
            try world.createBusRoute(
                to: nil, stops: [cells[0], cells[10]],
                service: .schedule(peak: 15, offPeak: 30, low: nil),
                buses: 2, vehicle: .minibus
            )
            world.busRoutes[0].localTrips = 100
            return world
        }

        var offWorld = try makeWorld(subsidies: false)
        offWorld.settleBuses(day: 1, time: GameTime(seconds: GameTime.secondsPerDay))
        XCTAssertEqual(offWorld.busRoutes[0].days.last?.subsidy, .zero)
        XCTAssertNil(offWorld.accounts.entries.first { $0.kind == .dailyBusSubsidy })

        var onWorld = try makeWorld(subsidies: true)
        onWorld.settleBuses(day: 1, time: GameTime(seconds: GameTime.secondsPerDay))
        let day = try XCTUnwrap(onWorld.busRoutes[0].days.last)
        XCTAssertGreaterThan(day.subsidy, .zero)
        XCTAssertLessThanOrEqual(day.fares + day.subsidy, day.cost)
        let entry = try XCTUnwrap(onWorld.accounts.entries.first { $0.kind == .dailyBusSubsidy })
        XCTAssertEqual(entry.amount, day.subsidy)
        XCTAssertEqual(entry.breakdown, [LedgerLine(item: .subsidy, amount: day.subsidy)])
    }
}
