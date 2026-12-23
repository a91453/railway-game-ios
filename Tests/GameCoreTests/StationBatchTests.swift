import Foundation
@testable import GameCore
import XCTest

/// Decision 1919: a line's stations built as one command share the land out
/// once, and a purchase priced on a copy is paid for without being built
/// again; each leaves the world to the byte as the steps one at a time do.
final class StationBatchTests: XCTestCase {
    private func world(balance: Money = 1_000_000_000) -> GameWorld {
        var world = GameWorld(bounds: .standard, economy: GameEconomy(balance: balance, costs: testCosts), clock: GameClock(speed: .normal))
        world.foundTowns(seed: 1)
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        return world
    }

    /// Stations near enough to share each other's land, round the middle.
    private func plans(_ count: Int) -> [(name: String, point: PlanPoint)] {
        (0..<count).map { ("S\($0)", PlanPoint(x: 400_000 + Int64($0 % 6) * 40_000, y: 440_000 + Int64($0 / 6) * 36_000)) }
    }

    private func saved(_ world: GameWorld) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SavedGame(world: world))
    }

    func testStationsBuiltAsOneAreThoseBuiltOneByOne() throws {
        var single = world()
        // One the company had, whose land the new ones share.
        try single.buildStation(named: "Old", at: PlanPoint(x: 420_000, y: 450_000))
        var batch = single
        let one = try plans(18).map { try single.buildStation(named: $0.name, at: $0.point) }
        let together = try batch.buildStations(plans(18))
        XCTAssertEqual(together, one)
        XCTAssertEqual(batch, single)
        XCTAssertEqual(try saved(batch), try saved(single))
        XCTAssertTrue(batch.stations.contains { batch.stationDemand(of: $0.id) != nil }, "the land has riders to share")
    }

    /// Not a clock: each station of a batch leaves the land as it was
    /// shared, and one built by itself shares it at once.
    func testABatchSharesTheLandOnceAndASingleStationAtOnce() throws {
        var batch = world()
        for plan in plans(18) {
            _ = try batch.addStation(named: plan.name, at: plan.point)
            XCTAssertEqual(batch.passengers, [], "not shared out yet")
        }
        batch.refreshLandDemand()
        var built = world()
        try built.buildStations(plans(18))
        XCTAssertEqual(built, batch, "once, after the last")

        var single = world()
        let ridden = try plans(18).first { plan in
            let station = try single.buildStation(named: plan.name, at: plan.point)
            return single.stationDemand(of: station.id) != nil
        }
        XCTAssertNotNil(ridden, "a station built by itself has its riders at once")
    }

    func testABatchIsAllOrNothing() throws {
        var batch = world()
        let before = batch
        XCTAssertThrowsError(try batch.buildStations(plans(4) + [("Off", PlanPoint(x: -1, y: 0))])) {
            XCTAssertEqual($0 as? GameError, .outOfBounds(PlanPoint(x: -1, y: 0)))
        }
        XCTAssertEqual(batch, before)
        XCTAssertEqual(try batch.buildStations([]), [])
        XCTAssertEqual(batch, before)
    }

    // MARK: - Paid from the world it was priced for

    func testWhatWasPricedOnACopyIsPaidFromTheWorld() throws {
        for unlimited in [false, true] {
            var original = world()
            original.setUnlimitedFunds(unlimited)
            var priced = original.pricingCopy()
            try priced.buildStations(plans(6))
            let paid = try XCTUnwrap(priced.paid(from: original))
            var built = original
            try built.buildStations(plans(6))
            XCTAssertEqual(paid, built)
            XCTAssertEqual(try saved(paid), try saved(built))
        }
    }

    func testCashThatDoesNotCoverItPaysNothing() throws {
        let poor = world(balance: testCosts.station + testCosts.station)
        var priced = poor.pricingCopy()
        try priced.buildStations(plans(2))
        XCTAssertEqual(priced.paid(from: poor)?.economy.balance, .zero)
        try priced.buildStation(named: "One more", at: PlanPoint(x: 500_000, y: 600_000))
        XCTAssertNil(priced.paid(from: poor))
    }

    /// A building of the company's in the way came down, which may pay part
    /// of its price back between two steps: built again instead.
    func testABuildingTakenDownOnTheWayIsBuiltAgain() throws {
        var original = world()
        let at = PlanPoint(x: 500_000, y: 700_000)
        try original.placeBuilding(.house, at: at)
        var priced = original.pricingCopy()
        try priced.buildStation(named: "On it", at: at)
        XCTAssertEqual(priced.placedBuildings.count, 0)
        XCTAssertNil(priced.paid(from: original))
    }
}
