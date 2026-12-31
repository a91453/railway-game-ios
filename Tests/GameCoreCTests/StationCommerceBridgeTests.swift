import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 2441: a station's shops built, upgraded and demolished through the
/// C interface are what GameCore's own commands make of them, and a refusal
/// leaves the world as it was.
final class StationCommerceBridgeTests: XCTestCase {
    private struct Site {
        let handle: UnsafeMutableRawPointer
        let station: Int64
        let depot: Int64
        let signal: Int64
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func world(_ handle: UnsafeMutableRawPointer) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: save(handle)).world
    }

    private func load(_ world: GameWorld) throws -> UnsafeMutableRawPointer {
        try XCTUnwrap(JSONEncoder().encode(SavedGame(world: world)).withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), nil, 0)
        })
    }

    /// A managed Taiwan game (NT$150,000,000) with a station, a depot and a
    /// signal station, changed by `change` before the bridge opens it.
    private func site(_ change: (inout GameWorld) throws -> Void = { _ in }) throws -> Site {
        let made = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(made) }
        var world = try world(made)
        let middle = PlanPoint(x: world.bounds.width / 2, y: world.bounds.height / 2)
        let ids = try ["Main", "Yard", "Signal"].enumerated().map { index, name in
            try world.buildStation(named: name, at: PlanPoint(x: middle.x + Int64(index) * 20_000, y: middle.y)).id
        }
        try world.setStationDepot(ids[1], to: true)
        try world.setStationSignal(ids[2], to: true)
        try change(&world)
        return Site(handle: try load(world), station: Int64(ids[0].rawValue), depot: Int64(ids[1].rawValue), signal: Int64(ids[2].rawValue))
    }

    private func offer(_ handle: UnsafeMutableRawPointer?, _ station: Int64) -> [Int64]? {
        var out = [Int64](repeating: -9, count: stationCommerceOfferStride)
        let written = worldStationCommerceOffer(handle, station, &out, Int32(out.count))
        return written == Int32(stationCommerceOfferStride) ? out : nil
    }

    func testShopsAreBuiltUpgradedToTheTopAndDemolished() throws {
        let site = try site()
        defer { worldFree(site.handle) }
        let id = StationID(rawValue: Int(site.station))
        var expected = try world(site.handle)

        for level in StationCommerceLevel.allCases {
            XCTAssertEqual(offer(site.handle, site.station), [Int64(level.rawValue - 1), Int64(level.rawValue), level.price.amount, 1])
            var paid: Int64 = -1
            if level == .convenienceStore {
                XCTAssertEqual(worldBuildStationCommerce(site.handle, site.station, &paid), rgStatusOk)
                try expected.buildStationCommerce(at: id)
            } else {
                XCTAssertEqual(worldUpgradeStationCommerce(site.handle, site.station, &paid), rgStatusOk)
                try expected.upgradeStationCommerce(at: id)
            }
            XCTAssertEqual(paid, level.price.amount)
            let after = try world(site.handle)
            XCTAssertEqual(after, expected, "the save is the changed world's, and it is GameCore's own")
            XCTAssertEqual(after.station(id: id)?.commerce, level)
        }

        // At the top: nothing more to build, by either command.
        XCTAssertEqual(offer(site.handle, site.station), [3, 0, 0, 0])
        var paid: Int64 = -1
        XCTAssertEqual(worldUpgradeStationCommerce(site.handle, site.station, &paid), rgStatusCommerceMaxedOut)
        XCTAssertEqual(worldBuildStationCommerce(site.handle, site.station, &paid), rgStatusCommerceMaxedOut)
        XCTAssertEqual(paid, -1)
        XCTAssertEqual(try world(site.handle), expected)

        // Demolished: nothing comes back, and the shops' assets go.
        let balance = expected.economy.balance
        XCTAssertEqual(worldDemolishStationCommerce(site.handle, site.station), rgStatusOk)
        try expected.demolishStationCommerce(at: id)
        let after = try world(site.handle)
        XCTAssertEqual(after, expected)
        XCTAssertEqual(after.economy.balance, balance)
        XCTAssertNil(after.station(id: id)?.commerce)
        XCTAssertFalse(after.accounts.assets.contains { $0.kind == .stationCommerce })
        XCTAssertEqual(offer(site.handle, site.station)?.first, 0)
    }

    func testAStationWithoutShopsHasNoneToUpgradeOrDemolish() throws {
        let site = try site()
        defer { worldFree(site.handle) }
        let before = save(site.handle)
        XCTAssertEqual(worldDemolishStationCommerce(site.handle, site.station), rgStatusNoCommerce)
        XCTAssertEqual(worldUpgradeStationCommerce(site.handle, site.station, nil), rgStatusNoCommerce)
        XCTAssertEqual(save(site.handle), before)
        XCTAssertEqual(worldBuildStationCommerce(site.handle, site.station, nil), rgStatusOk, "the price may be left out")
        XCTAssertEqual(worldBuildStationCommerce(site.handle, site.station, nil), rgStatusCommerceMaxedOut, "it has shops already")
    }

    func testWithoutTheMoneyNothingIsBuilt() throws {
        /// Shops built and demolished again until the company cannot pay `price`.
        func spend(_ world: inout GameWorld, below price: Money) throws {
            let id = try XCTUnwrap(world.stations.first).id
            while world.economy.canAfford(price) {
                try world.buildStationCommerce(at: id)
                while let next = world.station(id: id)?.commerce?.next, world.economy.canAfford(next.price) {
                    try world.upgradeStationCommerce(at: id)
                }
                try world.demolishStationCommerce(at: id)
            }
        }
        let store = StationCommerceLevel.convenienceStore.price, arcade = StationCommerceLevel.arcade.price
        let poor = try site { try spend(&$0, below: store) }
        defer { worldFree(poor.handle) }
        var before = save(poor.handle)
        var paid: Int64 = -1
        XCTAssertEqual(offer(poor.handle, poor.station), [0, 1, store.amount, 0])
        XCTAssertEqual(worldBuildStationCommerce(poor.handle, poor.station, &paid), rgStatusInsufficientFunds)
        XCTAssertEqual(paid, -1)
        XCTAssertEqual(save(poor.handle), before)

        let modest = try site { world in
            try world.buildStationCommerce(at: try XCTUnwrap(world.stations.first).id)
            let other = try world.buildStation(named: "Other", at: PlanPoint(x: world.bounds.width / 4, y: world.bounds.height / 4)).id
            while world.economy.canAfford(arcade) {
                try world.buildStationCommerce(at: other)
                try world.demolishStationCommerce(at: other)
            }
        }
        defer { worldFree(modest.handle) }
        before = save(modest.handle)
        XCTAssertEqual(offer(modest.handle, modest.station), [1, 2, arcade.amount, 0])
        XCTAssertEqual(worldUpgradeStationCommerce(modest.handle, modest.station, &paid), rgStatusInsufficientFunds)
        XCTAssertEqual(paid, -1)
        XCTAssertEqual(save(modest.handle), before)
        XCTAssertEqual(worldDemolishStationCommerce(modest.handle, modest.station), rgStatusOk, "demolishing costs nothing")
    }

    func testOnlyAPassengerStationOfTheWorldIsATarget() throws {
        let site = try site()
        defer { worldFree(site.handle) }
        let before = save(site.handle)
        for id in [site.depot, site.signal, 0, -1, 999_999, Int64.max, Int64.min] {
            XCTAssertNil(offer(site.handle, id), "\(id)")
            XCTAssertEqual(worldBuildStationCommerce(site.handle, id, nil), rgStatusInvalidTarget, "\(id)")
        }
        for id in [0, -1, 999_999, Int64.max, Int64.min] {
            XCTAssertEqual(worldUpgradeStationCommerce(site.handle, id, nil), rgStatusInvalidTarget, "\(id)")
            XCTAssertEqual(worldDemolishStationCommerce(site.handle, id), rgStatusInvalidTarget, "\(id)")
        }
        XCTAssertEqual(save(site.handle), before)

        XCTAssertNil(offer(nil, site.station))
        XCTAssertEqual(worldBuildStationCommerce(nil, site.station, nil), rgStatusInvalidTarget)
        XCTAssertEqual(worldUpgradeStationCommerce(nil, site.station, nil), rgStatusInvalidTarget)
        XCTAssertEqual(worldDemolishStationCommerce(nil, site.station), rgStatusInvalidTarget)
        // No more is written than there is room for.
        var short: [Int64] = [-9, -9, -9]
        XCTAssertEqual(worldStationCommerceOffer(site.handle, site.station, &short, 2), 2)
        XCTAssertEqual(short, [0, 1, -9])
        XCTAssertEqual(worldStationCommerceOffer(site.handle, site.station, nil, 4), 0)
        XCTAssertEqual(worldStationCommerceOffer(site.handle, site.station, &short, 0), 0)
    }

    /// The price is this world's (decision 1800), as iOS's card shows it: at
    /// half the cost, free, and with unlimited funds.
    func testThePriceIsWhatThisWorldsRulesCharge() throws {
        let rules: [(GameWorld) -> GameWorld] = [
            { var world = $0; world.setRuleModifiers(WorldRuleModifiers(constructionCostMultiplierPermille: 500)); return world },
            { var world = $0; world.setRuleModifiers(WorldRuleModifiers(noCosts: true)); return world },
            { var world = $0; world.setUnlimitedFunds(true); return world },
        ]
        for rule in rules {
            let site = try site { $0 = rule($0) }
            defer { worldFree(site.handle) }
            let before = try world(site.handle)
            let card = try XCTUnwrap(StationCommerceCard(station: StationID(rawValue: Int(site.station)), in: before)?.offer)
            XCTAssertEqual(offer(site.handle, site.station), [0, 1, card.price.amount, card.affordable ? 1 : 0])
            var paid: Int64 = -1
            XCTAssertEqual(worldBuildStationCommerce(site.handle, site.station, &paid), rgStatusOk)
            XCTAssertEqual(paid, card.price.amount)
            let after = try world(site.handle)
            XCTAssertEqual(after.economy.balance.amount, before.economy.balance.amount - (before.economy.unlimitedFunds ? 0 : paid))
        }
    }
}
