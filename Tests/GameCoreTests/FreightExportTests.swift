import Foundation
@testable import GameCore
import XCTest

/// Selling outside and storage rent (decision 1151): cargo a train lets off
/// at the yard of an outside connection is sold beyond the map besides its
/// fare, up to a day's limit for the whole company, and the building
/// materials trains brought that lie in a station beyond six tenths of its
/// stock pay rent each midnight.
///
/// Expected values are worked out by hand from the rules and written out,
/// never taken from a previous run.
final class FreightExportTests: XCTestCase {
    private let inland = StationID(rawValue: 1)
    private let edge = StationID(rawValue: 2)
    private let line = LineID(rawValue: 1)
    private let y: Int64 = 100_000

    /// Inland and Edge on one straight track in a world 1,000,000 by
    /// 200,000 units: Inland at `x` 400,000 (or, `bothOutside`, at 30,000,
    /// by the west edge) and Edge at 960,000, within the 64,000 units of
    /// the east edge that make it an outside connection. A factory of
    /// 40,000 jobs on Inland's cell (833 t an hour), a yard at each sending
    /// `product`, a freight line between them all day and a train of four
    /// cars (160 t) at Inland, in a company that keeps books.
    private func world(product: CargoKind = .goods, bothOutside: Bool = false, outside: Bool = true,
                       mode: EconomyMode = .management, train: Bool = true) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_000_000, height: 200_000),
            economy: fixtureEconomy(balance: 1_000_000_000_000, costs: testCosts), clock: GameClock(speed: .normal)
        )
        let x: [Int64] = [bothOutside ? 30_000 : 400_000, 960_000]
        let nodes = try x.map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let track = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        try world.buildStation(named: "Inland", at: PlanPoint(x: x[0], y: y))
        try world.buildStation(named: "Edge", at: PlanPoint(x: x[1], y: y))
        try world.addTrackPlatform(inland, on: track, from: 0, to: 8_192)
        try world.addTrackPlatform(edge, on: track, from: x[1] - x[0] - 8_192, to: x[1] - x[0])
        try world.setLand([LandCell(row: Int(y / Land.cellLength), column: Int(x[0] / Land.cellLength), use: .industrial, residents: 0, jobs: 40_000)])
        world.setEconomyMode(mode)
        world.setOutsideConnections(outside)
        if product == .materials { world.enableBuildingMaterials() } else { world.enableFreight() }
        for station in [inland, edge] {
            try world.buildFreightFacility(at: station)
            try world.setFreightProduct(at: station, to: product)
        }
        try world.createLine(named: "Goods", stops: [inland, edge])
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineFreight(line, to: true)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        if train {
            let id = try world.purchaseTrain(named: "T").id
            try world.setTrainCars(id, to: 4)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: track, direction: .forward), offset: 8_192))
            try world.setTrainContinuation(id, along: [], stoppingAt: 8_192)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: line)
        }
        return world
    }

    private func rows(_ kind: LedgerEntry.Kind, in world: GameWorld) -> [LedgerEntry] {
        world.accounts.entries.filter { $0.kind == kind }
    }

    private func total(_ kind: LedgerEntry.Kind, in world: GameWorld) -> Int64 {
        rows(kind, in: world).reduce(0) { $0 + $1.amount.amount }
    }

    // MARK: - The numbers

    func testTheNumbers() {
        XCTAssertEqual(Freight.exportPricePerTon, Money(12_000), "NT$120 a ton")
        XCTAssertEqual(Freight.exportTonsPerDay, 800)
        XCTAssertEqual(Freight.storageFreeTons, 3_000, "six tenths of the 5,000 t a station holds")
        XCTAssertEqual(Freight.storageRent(byTrain: 0), .zero)
        XCTAssertEqual(Freight.storageRent(byTrain: 3_000), .zero)
        XCTAssertEqual(Freight.storageRent(byTrain: 3_001), Money(1_000), "NT$10 for the first ton beyond")
        XCTAssertEqual(Freight.storageRent(byTrain: 5_000), Money(2_000_000), "a full stock: 2,000 t at NT$10")
        // What a ton sells for is what carrying it 8 km pays.
        XCTAssertEqual(Freight.fare(tons: 1, distance: 8_000 * WorldCoordinate.unitsPerMetre), Freight.exportPricePerTon)
    }

    // MARK: - Selling outside

    /// A day of trains from Inland to Edge: the outside buys the first
    /// 800 t let off at Edge for NT$120 a ton, in rows of their own beside
    /// the fares, and the rest is only carried; at midnight it buys anew.
    func testCargoLetOffAtAnOutsideConnectionIsSoldUpToTheDaysLimit() throws {
        var world = try world()
        XCTAssertFalse(world.isOutsideConnection(inland))
        XCTAssertTrue(world.isOutsideConnection(edge))
        XCTAssertTrue(world.sellsCargoOutside(at: edge))
        XCTAssertFalse(world.sellsCargoOutside(at: inland))
        XCTAssertEqual(world.exportTonsLeftToday, 800)
        // To a minute before midnight, so the day's last hour is not
        // settled yet.
        var sawPart = false
        for _ in 0..<(1_440 - 1) {
            try world.advance(ticks: 1)
            let state = try XCTUnwrap(world.freight)
            XCTAssertTrue(state.isConserved)
            XCTAssertLessThanOrEqual(state.exportedToday, 800)
            XCTAssertEqual(state.exported, state.exportedToday)
            // The ledger keeps its latest 50 rows: all of them, this early.
            if world.accounts.entries.count < 40 {
                XCTAssertEqual(total(.hourlyExport, in: world) + state.pendingExport.amount, state.exported * 12_000, "every ton sold paid NT$120")
            }
            sawPart = sawPart || (1..<800).contains(state.exportedToday)
        }
        XCTAssertTrue(sawPart, "it sells load by load")
        var state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.exportedToday, 800, "five loads of 160 t")
        XCTAssertEqual(world.exportTonsLeftToday, 0)
        XCTAssertGreaterThan(state.delivered, 1_600, "and goes on carrying")
        // Edge's port makes 200 t a day (decision 155) that go to Inland:
        // nothing is sold there.
        XCTAssertEqual(world.financeReport(.day).current.exportRevenue, Money(800 * 12_000), "all of it settled hours ago")
        XCTAssertEqual(state.pendingExport, .zero)
        // The fares are what they were: 160 t over 560,000 units (8,750 m)
        // is 1,400 t-km at NT$15, NT$21,000, a load to Edge.
        XCTAssertEqual(Freight.fare(tons: 160, distance: 560_000), Money(2_100_000))
        XCTAssertNil(world.accountsProblem())

        // Midnight, whose work is done as its minute begins: the day's
        // books hold both, the sales a part of the freight; and the outside
        // buys again.
        try world.advance(ticks: 2)
        state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.exportedToday, state.exported - 800, "only what the new day's first minute sold")
        XCTAssertLessThanOrEqual(state.exportedToday, 160)
        let day = world.financeReport(.day).previous
        XCTAssertEqual(day.exportRevenue, Money(800 * 12_000))
        // The day's freight is its fares and its sales: Inland's loads of
        // 160 t pay NT$21,000 each, and Edge's port sends a few tons back.
        XCTAssertGreaterThan(day.freightRevenue.amount - 800 * 12_000, 5 * 2_100_000, "the fares and the sales")
        XCTAssertTrue(rows(.hourlyExport, in: world).allSatisfy { $0.breakdown == [LedgerLine(item: .exportRevenue, amount: $0.amount)] && $0.amount > .zero })
        try world.advance(ticks: 1_437)
        state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.exported, 1_600, "another 800 t the next day")
        XCTAssertNil(world.accountsProblem())
    }

    /// Cargo an outside connection sent is not bought by another: here
    /// both ends lie by the map's edge.
    func testCargoFromAnotherOutsideConnectionIsNotBought() throws {
        var world = try world(bothOutside: true)
        XCTAssertTrue(world.isOutsideConnection(inland) && world.isOutsideConnection(edge))
        try world.advance(ticks: 1_441)
        let state = try XCTUnwrap(world.freight)
        XCTAssertGreaterThan(state.delivered, 0)
        XCTAssertEqual(state.exported, 0)
        XCTAssertTrue(rows(.hourlyExport, in: world).isEmpty)
        XCTAssertGreaterThan(total(.hourlyFreight, in: world), 0, "it is carried and paid for as before")
    }

    /// Without outside connections nothing is sold, and a company that
    /// keeps no books sells nothing either.
    func testNothingIsSoldWithoutOutsideConnectionsOrBooks() throws {
        for (outside, mode) in [(false, EconomyMode.management), (true, .free)] {
            var world = try world(product: .materials, outside: outside, mode: mode)
            XCTAssertFalse(world.sellsCargoOutside(at: edge))
            try world.advance(ticks: 1_441)
            let state = try XCTUnwrap(world.freight)
            XCTAssertGreaterThan(state.delivered, 0)
            XCTAssertEqual(state.exported, 0)
            XCTAssertEqual(state.pendingExport, .zero)
            XCTAssertTrue(rows(.hourlyExport, in: world).isEmpty)
            XCTAssertTrue(rows(.dailyStorage, in: world).isEmpty == (mode == .free), "a managed company pays for what lies at Edge")
            XCTAssertTrue(state.isConserved)
        }
    }

    /// Building materials sold outside leave the map: the station keeps
    /// only the rest, and every ton is still accounted for.
    func testMaterialsSoldOutsideLeaveTheMap() throws {
        var world = try world(product: .materials)
        // The first load: 160 t let off at Edge, all of it sold.
        var minutes = 0
        while world.freight?.delivered == 0, minutes < 120 {
            try world.advance(ticks: 1)
            minutes += 1
        }
        var state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.delivered, 160)
        XCTAssertEqual(state.exported, 160)
        XCTAssertEqual(state.materialsReceived, 0, "none of it stays")
        XCTAssertEqual(world.materialsByTrain(at: edge), 0)
        XCTAssertEqual(state.pendingExport, Money(160 * 12_000))
        // A day: 800 t sold, the rest kept at Edge as before.
        try world.advance(ticks: 1_439 - minutes)
        state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.exported, 800)
        XCTAssertEqual(state.delivered, state.materialsReceived + 800, "every ton let off was sold or received")
        XCTAssertGreaterThan(world.materialsByTrain(at: edge), 0, "what the outside did not buy lies at Edge")
        XCTAssertGreaterThan(world.materialsByTrain(at: inland), 0, "and what Edge's port sent, at Inland")
        XCTAssertTrue(state.isConserved)
    }

    // MARK: - Storage rent

    /// A world with no train: Inland holds `tons` of materials that came by
    /// train, as if one had brought them.
    private func stored(_ tons: Int64, byTrain: Bool = true, mode: EconomyMode = .management) throws -> GameWorld {
        var world = try world(product: .materials, mode: mode, train: false)
        world.freight?.count(tons, in: byTrain ? \.materialsReceived : \.materialsSupplied)
        _ = world.freight?.storeMaterials(tons, at: inland, byTrain: byTrain)
        return world
    }

    /// Each midnight a station pays NT$10 for every ton trains brought
    /// that lies beyond 3,000 t, booked as upkeep in the day that ended.
    func testMaterialsBroughtByTrainBeyondSixTenthsPayRentEachMidnight() throws {
        var world = try stored(4_200)
        XCTAssertEqual(world.storageRentPerDay(at: inland), Money(1_200_000), "1,200 t beyond 3,000 t")
        XCTAssertEqual(world.storageRentPerDay(at: edge), .zero)
        // The first minute is midnight of day 0, as the books open: no
        // rent yet.
        try world.advance(ticks: 1)
        XCTAssertTrue(rows(.dailyStorage, in: world).isEmpty)
        let before = world.economy.balance
        try world.advance(ticks: 1_440)
        let row = try XCTUnwrap(rows(.dailyStorage, in: world).first)
        XCTAssertEqual(rows(.dailyStorage, in: world).count, 1)
        XCTAssertEqual(row.amount, Money(-1_200_000))
        XCTAssertEqual(row.breakdown, [LedgerLine(item: .storageRent, amount: Money(-1_200_000))])
        let day = world.financeReport(.day).previous
        XCTAssertEqual(day.storageRent, Money(1_200_000))
        XCTAssertGreaterThanOrEqual(day.maintenanceCost, day.storageRent, "it is part of the upkeep")
        XCTAssertLessThanOrEqual(world.economy.balance, before - Money(1_200_000))
        XCTAssertNil(world.accountsProblem())
        // Nothing uses them, so the next midnight charges the same.
        try world.advance(ticks: 1_440)
        XCTAssertEqual(rows(.dailyStorage, in: world).map(\.amount), [Money(-1_200_000), Money(-1_200_000)])
    }

    /// What the road brought is the town's merchants': a station full of
    /// it pays nothing; nor does a company that keeps no books.
    func testRoadMaterialsAndACompanyWithoutBooksPayNoRent() throws {
        var road = try stored(5_000, byTrain: false)
        XCTAssertEqual(road.storageRentPerDay(at: inland), .zero)
        try road.advance(ticks: 2 * 1_440 + 1)
        XCTAssertTrue(rows(.dailyStorage, in: road).isEmpty)
        XCTAssertEqual(road.materialsStock(at: inland), 5_000)

        var free = try stored(5_000, mode: .free)
        XCTAssertEqual(free.storageRentPerDay(at: inland), .zero)
        try free.advance(ticks: 2 * 1_440 + 1)
        XCTAssertTrue(free.accounts.entries.isEmpty)

        var within = try stored(3_000)
        try within.advance(ticks: 2 * 1_440 + 1)
        XCTAssertTrue(rows(.dailyStorage, in: within).isEmpty, "3,000 t is free")
    }

    // MARK: - Determinism and saves

    func testLongBatchesMatchSingleTicks() throws {
        var single = try world(product: .materials)
        var batch = single
        for _ in 0..<(2 * 1_440 + 30) { try single.advance(ticks: 1) }
        try batch.advance(ticks: 2 * 1_440 + 30)
        XCTAssertEqual(single, batch)
        XCTAssertFalse(rows(.hourlyExport, in: batch).isEmpty)
        XCTAssertFalse(rows(.dailyStorage, in: batch).isEmpty)
    }

    private func object(of world: GameWorld) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
    }

    /// A world that sold nothing writes none of the new keys; one that did
    /// reads back as it was, and totals out of range are refused.
    func testSalesAreSavedAndChecked() throws {
        var world = try world()
        var saved = try XCTUnwrap(try object(of: world)["world"] as? [String: Any])
        var freight = try XCTUnwrap(saved["freight"] as? [String: Any])
        for key in ["pendingExport", "exportedToday", "exported"] { XCTAssertNil(freight[key], key) }

        try world.advance(ticks: 12 * 60 + 30)
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world, world)
        var whole = try object(of: world)
        saved = try XCTUnwrap(whole["world"] as? [String: Any])
        freight = try XCTUnwrap(saved["freight"] as? [String: Any])
        XCTAssertEqual(freight["exportedToday"] as? Int, 800)
        XCTAssertEqual(freight["exported"] as? Int, 800)
        func refused(_ change: (inout [String: Any]) -> Void, _ why: String) throws {
            var edited = freight
            change(&edited)
            saved["freight"] = edited
            whole["world"] = saved
            XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: whole)), why)
        }
        try refused({ $0["exportedToday"] = 801 }, "more than a day's limit")
        try refused({ $0["exportedToday"] = -1 }, "negative")
        try refused({ $0["exported"] = (freight["delivered"] as? Int ?? 0) + 1 }, "more sold than delivered")
        try refused({ $0["pendingExport"] = 150 }, "not whole dollars")
    }

    /// A save of before version 127 sold nothing and paid no rent: it
    /// loads, its books as they were, and its first rent is that of the
    /// first midnight after.
    func testASaveOfBeforeStartsItsRentTheNightItIsOpened() throws {
        var world = try stored(4_200)
        try world.advance(ticks: 30)
        var whole = try object(of: world)
        whole["saveVersion"] = 119
        var old = try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: whole)).world
        XCTAssertEqual(old, world, "nothing to turn")
        XCTAssertEqual(old.economy.balance, world.economy.balance)
        XCTAssertTrue(rows(.dailyStorage, in: old).isEmpty)
        try old.advance(ticks: 1_440)
        XCTAssertEqual(rows(.dailyStorage, in: old).map(\.amount), [Money(-1_200_000)])
    }

    // MARK: - The golden scenario

    /// `GoldenScenarios/freight-export.json` holds. With
    /// `FREIGHT_EXPORT_GOLDEN_NEW` naming a draft of it (its steps, each
    /// observation's answer left `{}` and no final state), the draft is
    /// played and printed with GameCore's answers, to be checked by hand
    /// against the rules before it is committed: never to replace a
    /// committed expectation.
    func testTheGoldenScenarioSellsOutside() throws {
        if let draft = ProcessInfo.processInfo.environment["FREIGHT_EXPORT_GOLDEN_NEW"] {
            var fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: draft))) as? [String: Any])
            XCTAssertNil(fresh["expectedFinalState"], "only complete a new fixture, never replace expectations")
            // Any committed fixture's final state lets the draft decode.
            let other = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: GoldenScenarioFixtures.directory.appendingPathComponent("freight.json"))) as? [String: Any])
            fresh["expectedFinalState"] = other["expectedFinalState"]
            // And its accounts stand in for each answer not yet written.
            let accounts = (other["expectedFinalState"] as? [String: Any])?["accounts"] as Any
            fresh["steps"] = (fresh["steps"] as? [[String: Any]])?.map { step in
                guard step["observe"] != nil else { return step }
                var step = step
                step["expect"] = ["accounts": accounts]
                return step
            }
            let scenario = try GoldenScenario.decode(JSONSerialization.data(withJSONObject: fresh))
            var world = try scenario.initialState.makeWorld()
            var steps = try XCTUnwrap(fresh["steps"] as? [[String: Any]])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            for (index, step) in scenario.steps.enumerated() {
                switch step {
                case .command(let command, let expect):
                    XCTAssertEqual(command.apply(to: &world), expect, "step \(index)")
                case .observe(let observation, _):
                    steps[index]["expect"] = try JSONSerialization.jsonObject(with: encoder.encode(observation.answer(in: world)))
                }
            }
            fresh["steps"] = steps
            fresh["expectedFinalState"] = try JSONSerialization.jsonObject(with: encoder.encode(WorldSummary(world)))
            try JSONSerialization.data(withJSONObject: fresh, options: [.sortedKeys, .prettyPrinted]).write(to: URL(fileURLWithPath: draft))
            return
        }
        let committed = GoldenScenarioFixtures.directory.appendingPathComponent("freight-export.json")
        XCTAssertEqual(try GoldenScenario.decode(Data(contentsOf: committed)).differences(), [])
    }

    /// The fixture: a day and a half of materials trains to an outside
    /// connection, with sales in the ledger, the day's and the hour's, and
    /// a night's rent.
    func testTheVersion127SaveKeepsItsSalesAndRent() throws {
        var world = try world(product: .materials)
        world.freight?.count(4_200, in: \.materialsReceived)
        _ = world.freight?.storeMaterials(4_200, at: inland, byTrain: true)
        try world.advance(ticks: 1_440 + 12 * 60 + 30)

        // The file is version 127's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v127-freight-export.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["FREIGHT_EXPORT_SAVE_NEW"] != nil, SavedGame.currentVersion == 127 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 127"), "the fixture is a version 127 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        let state = try XCTUnwrap(loaded.freight)
        XCTAssertEqual(state.exported, 1_600)
        XCTAssertEqual(state.exportedToday, 800)
        XCTAssertEqual(loaded.accounts.days.map(\.exportRevenue), [Money(800 * 12_000), Money(800 * 12_000)])
        XCTAssertEqual(loaded.financeReport(.day).previous.exportRevenue, Money(800 * 12_000))
        XCTAssertGreaterThan(loaded.financeReport(.day).previous.storageRent, .zero)
        XCTAssertFalse(rows(.dailyStorage, in: loaded).isEmpty)
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(try encoder.encode(SavedGame(world: loaded)), try encoder.encode(SavedGame(world: world)))
    }
}
