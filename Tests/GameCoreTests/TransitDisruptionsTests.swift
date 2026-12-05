import XCTest
@testable import GameCore

final class TransitDisruptionsTests: XCTestCase {
    func testElectricBusIsShieldedFromOilPriceSpikes() {
        let stops = [CellPosition(row: 10, column: 10), CellPosition(row: 10, column: 20)]
        let legs: [Int64] = [4_000]
        let standard = BusRoute(
            id: BusRouteID(rawValue: 1), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 10), buses: 4, vehicle: .standard
        )
        let electric = BusRoute(
            id: BusRouteID(rawValue: 2), station: nil, stops: stops, legMetres: legs,
            service: .every(minutes: 10), buses: 4, vehicle: .electric
        )

        // +30% oil price spike (fuelIndex = 1300): standard jumps +12%, electric only +4.5%.
        let stdBase = standard.dailyCost.amount
        let stdSpike = standard.adjustedDailyCost(fuelIndex: 1_300, roadCongestionBump: 0).amount
        let evBase = electric.dailyCost.amount
        let evSpike = electric.adjustedDailyCost(fuelIndex: 1_300, roadCongestionBump: 0).amount

        let stdIncreasePct = (stdSpike - stdBase) * 1_000 / stdBase
        let evIncreasePct = (evSpike - evBase) * 1_000 / evBase
        XCTAssertEqual(stdIncreasePct, 120)
        XCTAssertEqual(evIncreasePct, 45)
        XCTAssertLessThan(evIncreasePct, stdIncreasePct)

        // Road congestion adds surface operating cost on top.
        let stdCongested = standard.adjustedDailyCost(fuelIndex: 1_000, roadCongestionBump: 100).amount
        XCTAssertEqual((stdCongested - stdBase) * 1_000 / stdBase, 100)
    }

    func testDeterministicRoadCongestionAndCarFreeSpellsRespectCalmDays() throws {
        let disruptions = try XCTUnwrap(Disruptions(level: .standard, country: "TW", seed: 42))
        // Never fires during initial calm period.
        for day in Int64(0)..<Disruptions.calmDays {
            XCTAssertNil(disruptions.roadCongestion(onDay: day))
            XCTAssertNil(disruptions.carFreeDay(onDay: day))
        }
        // Both spells appear deterministically over a year and repeat identically.
        var congestionDays = 0
        var carFreeDays = 0
        for day in Disruptions.calmDays..<(Disruptions.calmDays + 365) {
            if let s = disruptions.roadCongestion(onDay: day) {
                congestionDays += 1
                XCTAssertEqual(s, disruptions.roadCongestion(onDay: day))
                XCTAssertEqual(s.railBoost, 120)
                XCTAssertEqual(s.busCostBump, 100)
            }
            if let c = disruptions.carFreeDay(onDay: day) {
                carFreeDays += 1
                XCTAssertEqual(c, disruptions.carFreeDay(onDay: day))
                XCTAssertEqual(c.demandBoost, 180)
                XCTAssertEqual(c.subsidyBonusPercent, 25)
            }
        }
        XCTAssertGreaterThan(congestionDays, 0)
        XCTAssertGreaterThan(carFreeDays, 0)
    }

    func testWorldSwitchGatesTransitDisruptionBoosts() throws {
        let disruptions = try XCTUnwrap(Disruptions(level: .standard, country: "TW", seed: 42))
        let activeDay = try XCTUnwrap((Disruptions.calmDays..<(Disruptions.calmDays + 365)).first {
            disruptions.roadCongestion(onDay: $0) != nil || disruptions.carFreeDay(onDay: $0) != nil
        })

        let cell = Land.cellLength
        var world = GameWorld(
            bounds: try WorldBounds(width: 32 * cell, height: 16 * cell),
            economy: GameEconomy(balance: 1_000_000_000, costs: testCosts)
        )
        world.setDisruptions(disruptions)
        XCTAssertEqual(world.transitDisruptionDemandBoost(onDay: activeDay), 0)
        XCTAssertNil(world.roadCongestion(onDay: activeDay))
        XCTAssertNil(world.carFreeDay(onDay: activeDay))

        world.setTransitDisruptions(true)
        XCTAssertGreaterThan(world.transitDisruptionDemandBoost(onDay: activeDay), 0)
    }
}
