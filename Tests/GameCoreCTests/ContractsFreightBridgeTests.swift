import Foundation
@testable import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 2520: the rules, contracts and freight told through the C
/// interface are the world's, its commands make exactly what GameCore's own
/// make, and a refusal leaves every byte of the save.
final class ContractsFreightBridgeTests: XCTestCase {
    /// `ContractsFreightState` of Android's `ContractsFreightBridge.kt`. The
    /// save's own keys are read by GameCore's own decoders.
    private struct Told: Decodable {
        struct Contracts: Decodable {
            let seed: UInt32
            let regionMultiplier, startedDay, capacity: Int64
            let offers, active: [GovernmentContract]
            let results: [GovernmentContractResult]
            let owed, paid, punctualityPaid: Money
            let nextID: Int
        }
        struct Day: Decodable, Equatable { let day: Int64; let profit: Money }
        struct NamedLine: Decodable { let id: LineID; let name: String; let days: [Day] }
        struct NamedAirport: Decodable { let id: Int; let name, englishName: String }
        struct Place: Decodable { let id: StationID; let name: String; let x, y, supplyTonsPerDay: Int64; let canSetExpress: Bool }
        struct Stock: Decodable, Equatable { let id: TrainID; let cars: Int }
        struct Service: Decodable { let id: LineID; let name: String; let isFreight, canSetFreight: Bool; let trainCount: Int; let trains: [Stock] }

        let schema, second: Int64
        let mode: EconomyMode
        let rules: WorldRuleModifiers
        let rulesAreFixed, economyDepth: Bool
        let contracts: Contracts?
        let contractLines: [NamedLine]
        let contractAirports: [NamedAirport]
        let freight: FreightState?
        let stations: [Place]
        let lines: [Service]
        let freightRevenueToday, exportRevenueToday: Money
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// The deeper economy on: a rural branch in hand on line 2, a result,
    /// express at station 1's yard and on train 1 of freight line 1.
    private static let deeper = "v131-economy-depth"
    /// Freight with building materials, without the deeper economy.
    private static let materials = "v127-freight-export"

    private func fixture(_ name: String) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: Self.root.appendingPathComponent("SaveFixtures/\(name).json"))).world
    }

    private func load(_ world: GameWorld) throws -> UnsafeMutableRawPointer {
        let handle = try XCTUnwrap(JSONEncoder().encode(SavedGame(world: world)).withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), nil, 0)
        })
        let raw = UInt(bitPattern: handle)
        addTeardownBlock {
            if let ptr = UnsafeMutableRawPointer(bitPattern: raw) { worldFree(ptr) }
        }
        return handle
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

    private func text(_ handle: UnsafeMutableRawPointer) throws -> String {
        let length = worldContractsFreightJSON(handle, nil, 0)
        XCTAssertGreaterThan(length, 0)
        var buffer = [CChar](repeating: 0x55, count: Int(length) + 1)
        XCTAssertEqual(worldContractsFreightJSON(handle, &buffer, length + 1), length)
        XCTAssertEqual(buffer[Int(length)], 0)
        return try XCTUnwrap(String(bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, encoding: .utf8))
    }

    private func told(_ handle: UnsafeMutableRawPointer) throws -> Told {
        try JSONDecoder().decode(Told.self, from: Data(text(handle).utf8))
    }

    /// `call` changes the world as `command` does GameCore's, and the save with it.
    private func assertDone(
        _ handle: UnsafeMutableRawPointer, _ call: (UnsafeMutableRawPointer) -> Int32, line: UInt = #line, _ command: (inout GameWorld) throws -> Void
    ) throws {
        var expected = try world(handle)
        let before = expected
        try command(&expected)
        XCTAssertNotEqual(expected, before, "the test changes something", line: line)
        XCTAssertEqual(call(handle), rgStatusOk, line: line)
        XCTAssertEqual(try world(handle), expected, "the save is the changed world's, and it is GameCore's own", line: line)
    }

    private func assertRefused(
        _ handle: UnsafeMutableRawPointer, _ status: Int32, line: UInt = #line, _ call: (UnsafeMutableRawPointer) -> Int32
    ) throws {
        let before = save(handle), said = try text(handle)
        XCTAssertEqual(call(handle), status, line: line)
        XCTAssertEqual(save(handle), before, line: line)
        XCTAssertEqual(try text(handle), said, line: line)
    }

    private func offer(_ world: inout GameWorld, _ kind: GovernmentContractKind = .airportLink) -> Int64 {
        let id = world.economyDepthState!.nextID
        world.economyDepthState!.offer = GovernmentContract(
            id: id, kind: kind, line: kind == .airportLink ? nil : LineID(rawValue: 1), airport: kind == .airportLink ? 1 : nil,
            reward: Money(1_500_000_000), offeredDay: world.clock.now.seconds / 86_400
        )
        world.economyDepthState!.nextID += 1
        return Int64(id)
    }

    // MARK: - The snapshot

    func testEveryFieldIsTheWorlds() throws {
        for (name, isDeeper) in [(Self.deeper, true), (Self.materials, false)] {
            var world = try fixture(name)
            if isDeeper { _ = offer(&world) }
            world.setRuleModifiers(WorldRuleModifiers(noVehicleRetirement: true, revenueMultiplierPermille: 1_250, misbuildRefundWindowSeconds: 60))
            let handle = try load(world), told = try told(handle)
            XCTAssertEqual(told.schema, 1)
            XCTAssertEqual(told.second, world.clock.now.seconds)
            XCTAssertEqual(told.mode, world.accounts.mode)
            XCTAssertEqual(told.rules, world.ruleModifiers)
            XCTAssertFalse(told.rulesAreFixed)
            XCTAssertEqual(told.economyDepth, isDeeper)

            let depth = world.economyDepthState
            XCTAssertEqual(depth != nil, isDeeper)
            XCTAssertEqual(told.contracts?.seed, depth?.seed)
            XCTAssertEqual(told.contracts?.regionMultiplier, depth?.regionMultiplier)
            XCTAssertEqual(told.contracts?.startedDay, depth?.startedDay)
            XCTAssertEqual(told.contracts?.capacity, depth.map { _ in 2 })
            XCTAssertEqual(told.contracts?.offers, depth.map { $0.offer.map { [$0] } ?? [] })
            XCTAssertEqual(told.contracts?.active, depth?.active)
            XCTAssertEqual(told.contracts?.results, depth?.results)
            XCTAssertEqual(told.contracts?.owed, depth?.owed)
            XCTAssertEqual(told.contracts?.paid, depth?.paid)
            XCTAssertEqual(told.contracts?.punctualityPaid, depth?.punctualityPaid)
            XCTAssertEqual(told.contracts?.nextID, depth?.nextID)
            XCTAssertEqual(told.contractAirports.map(\.id), isDeeper ? [1] : [])
            XCTAssertEqual(told.contractAirports.map(\.name), isDeeper ? world.airports.map(\.name) : [])
            XCTAssertEqual(told.contractAirports.map(\.englishName), isDeeper ? world.airports.map(\.englishName) : [])

            // The part of a yard's next ton is the one thing left out.
            var state = try XCTUnwrap(world.freight)
            for index in state.facilities.indices { state.facilities[index].accrual = 0 }
            XCTAssertEqual(told.freight, state)
            XCTAssertEqual(told.stations.map(\.id), state.facilities.map(\.station))
            for place in told.stations {
                let station = try XCTUnwrap(world.station(id: place.id))
                XCTAssertEqual(place.name, station.name)
                XCTAssertEqual([place.x, place.y], [station.point.x, station.point.y])
                XCTAssertEqual(place.supplyTonsPerDay, world.freightSupply(at: place.id))
                XCTAssertEqual(place.canSetExpress, isDeeper, "nor where building materials are sent")
            }
            XCTAssertGreaterThan(try XCTUnwrap(told.stations.first).supplyTonsPerDay, 0, "the land is not told, so what it makes must be")
            XCTAssertEqual(told.lines.map(\.id), world.lines.map(\.id))
            for (line, service) in zip(world.lines, told.lines) {
                XCTAssertEqual(service.name, line.name)
                XCTAssertEqual(service.isFreight, line.isFreight)
                XCTAssertEqual(service.trainCount, line.assignedTrains.count)
                XCTAssertEqual(service.canSetFreight, line.assignedTrains.isEmpty)
                XCTAssertEqual(service.trains, line.isFreight ? try line.assignedTrains.map { id in
                    Told.Stock(id: id, cars: try XCTUnwrap(world.trains.first { $0.id == id }).cars)
                } : [])
            }
            let today = world.financeReport(.day).current
            XCTAssertEqual(told.freightRevenueToday, today.freightRevenue)
            XCTAssertEqual(told.exportRevenueToday, today.exportRevenue)
        }
    }

    /// A rural branch's subsidy is estimated from the last seven whole days.
    func testAContractsLineHasItsLastWeek() throws {
        var world = try fixture(Self.deeper)
        let rural = LineID(rawValue: 2), today: Int64 = 20
        world.clock = GameClock(now: GameTime(minutes: today * 1_440 + 5), speed: .paused)
        for day in 10...today {
            var tally = LineTally()
            tally.operatingCost = Money(day * 100)
            let index = world.lineAccounts!.index(of: rural)
            world.lineAccounts!.lines[index].record(tally, day: day)
        }
        let kept = world.lineDays(rural).map(\.day)
        let lines = try told(load(world)).contractLines
        XCTAssertEqual(lines.map(\.id), [LineID(rawValue: 1), rural], "a result's line is named too")
        let days = try XCTUnwrap(lines.last).days
        XCTAssertEqual(days.map(\.day), kept.filter { (13...19).contains($0) })
        XCTAssertFalse(days.isEmpty)
        XCTAssertTrue(days.allSatisfy { $0.profit == Money(-$0.day * 100) })
    }

    func testANewGameHasNoneOfIt() throws {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(handle) }
        let told = try told(handle)
        XCTAssertEqual(told.rules, .standard)
        XCTAssertFalse(told.economyDepth)
        XCTAssertNil(told.contracts)
        XCTAssertTrue(told.contractLines.isEmpty && told.contractAirports.isEmpty)
        // It has freight, with no yard and no line yet.
        XCTAssertEqual(told.freight, try XCTUnwrap(world(handle).freight))
        XCTAssertEqual(told.freight?.facilities, [])
        XCTAssertTrue(told.lines.isEmpty && told.stations.isEmpty)
    }

    /// Whole numbers only, a name with quotes kept whole, and the buffer convention.
    func testTheTextIsWholeNumbersInADecision1736Buffer() throws {
        var world = try fixture(Self.deeper)
        try world.renameLine(LineID(rawValue: 1), to: "山\"線\\\n1.5")
        let handle = try load(world), text = try text(handle)
        XCTAssertTrue(try told(handle).lines.contains { $0.name == "山\"線\\\n1.5" })
        func numbers(_ value: Any) -> [NSNumber] {
            switch value {
            case let object as [String: Any]: object.values.flatMap(numbers)
            case let array as [Any]: array.flatMap(numbers)
            case let number as NSNumber: [number]
            default: []
            }
        }
        let all = numbers(try JSONSerialization.jsonObject(with: Data(text.utf8)))
        XCTAssertGreaterThan(all.count, 50)
        XCTAssertTrue(all.allSatisfy { NSNumber(value: $0.int64Value) == $0 })
        for bad in ["NaN", "Infinity", ":nan", ":inf", ":-inf"] { XCTAssertFalse(text.contains(bad), bad) }

        let length = Int32(text.utf8.count)
        var short = [CChar](repeating: 0x55, count: Int(length))
        XCTAssertEqual(worldContractsFreightJSON(handle, &short, length), length)
        XCTAssertEqual(short[0], 0)
        XCTAssertTrue(short.dropFirst().allSatisfy { $0 == 0x55 }, "nothing past the first byte when it does not fit")
        XCTAssertEqual(worldContractsFreightJSON(handle, &short, -1), length)
        XCTAssertEqual(worldContractsFreightJSON(nil, &short, length), -1)
        XCTAssertEqual(worldContractsFreightJSON(nil, nil, 0), -1)
    }

    // MARK: - The rules

    private func set(_ rules: WorldRuleModifiers, _ handle: UnsafeMutableRawPointer?) -> Int32 {
        worldSetRuleModifiers(
            handle, rules.noCosts ? 1 : 0, rules.noVehicleRetirement ? 1 : 0, Int64(rules.revenueMultiplierPermille),
            Int64(rules.constructionCostMultiplierPermille), Int64(rules.maintenanceCostMultiplierPermille),
            Int64(rules.misbuildRefundWindowSeconds), Int64(rules.misbuildRefundPermille)
        )
    }

    func testRulesAreSetEachInItsPlace() throws {
        let handle = try load(fixture(Self.deeper))
        let each = WorldRuleModifiers(
            noVehicleRetirement: true, revenueMultiplierPermille: 251, constructionCostMultiplierPermille: 252,
            maintenanceCostMultiplierPermille: 253, misbuildRefundWindowSeconds: 254, misbuildRefundPermille: 255
        )
        for rules in [.sandbox, .forgivingBuilder, each, .standard] {
            try assertDone(handle, { self.set(rules, $0) }) { $0.setRuleModifiers(rules) }
            XCTAssertEqual(try told(handle).rules, rules)
        }
    }

    func testValuesAreBroughtIntoRange() throws {
        let handle = try load(fixture(Self.deeper))
        XCTAssertEqual(worldSetRuleModifiers(handle, -1, 7, .min, .min, .max, .max, .min), rgStatusOk)
        XCTAssertEqual(try world(handle).ruleModifiers, WorldRuleModifiers(
            noCosts: true, noVehicleRetirement: true, revenueMultiplierPermille: 250, constructionCostMultiplierPermille: 0,
            maintenanceCostMultiplierPermille: 3_000, misbuildRefundWindowSeconds: 86_400, misbuildRefundPermille: 0
        ))
        XCTAssertEqual(worldSetRuleModifiers(handle, 0, 0, .max, .max, .min, .min, .max), rgStatusOk)
        XCTAssertEqual(try world(handle).ruleModifiers, WorldRuleModifiers(
            revenueMultiplierPermille: 3_000, constructionCostMultiplierPermille: 3_000,
            maintenanceCostMultiplierPermille: 0, misbuildRefundWindowSeconds: 0, misbuildRefundPermille: 1_000
        ))
    }

    /// GameCore itself would change them: iOS's `worldRulesAreFixed`.
    func testAScenariosRulesAreItsOwn() throws {
        var world = try fixture(Self.deeper)
        try world.startScenario(Scenario(id: "test", goals: [.dailyRiders(1_000_000)], goldDays: 100, silverDays: 200, deadlineDays: 300))
        let handle = try load(world)
        XCTAssertTrue(try told(handle).rulesAreFixed)
        for rules in [WorldRuleModifiers.sandbox, .standard] { try assertRefused(handle, rgStatusLocked) { self.set(rules, $0) } }
        // Its contracts and freight are the player's still.
        try assertDone(handle, { worldSetStationFreightExpress($0, 1, 0) }) { try $0.setFreightExpress(at: StationID(rawValue: 1), to: false) }
    }

    /// The lines for sale are quoted at the new rules, not at a price kept from before.
    func testALineForSaleIsQuotedAtTheNewRules() throws {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(1))
        defer { worldFree(handle) }
        func quote(_ index: Int32) -> [Int64] {
            var fields = [Int64](repeating: 0, count: 8), key = [CChar](repeating: 0, count: 128), name = key, code = key
            XCTAssertGreaterThan(worldCatalogInfo(handle, index, &fields, 8, &key, 128, &name, 128, &code, 128), 0)
            return fields
        }
        let shown = quote(0)
        XCTAssertEqual(quote(0), shown, "kept")
        XCTAssertEqual(worldSetRuleModifiers(handle, 0, 0, 1_000, 2_000, 1_000, 0, 750), rgStatusOk)
        let doubled = quote(0)
        XCTAssertNotEqual(doubled, shown)
        let fresh = try load(world(handle))
        var fields = [Int64](repeating: 0, count: 8), key = [CChar](repeating: 0, count: 128), name = key, code = key
        XCTAssertGreaterThan(worldCatalogInfo(fresh, 0, &fields, 8, &key, 128, &name, 128, &code, 128), 0)
        XCTAssertEqual(doubled, fields, "what the same game says when opened again")
    }

    // MARK: - The contracts

    func testAContractIsTakenGivenUpAndTurnedDown() throws {
        var world = try fixture(Self.deeper)
        let id = offer(&world), handle = try load(world)
        try assertDone(handle, { worldAcceptGovernmentContract($0, id) }) { try $0.acceptGovernmentContract(Int(id)) }
        XCTAssertEqual(try told(handle).contracts?.active.map(\.id), [2, Int(id)])
        // A second tap takes nothing more.
        try assertRefused(handle, rgStatusInvalidTarget) { worldAcceptGovernmentContract($0, id) }
        // In hand, the same command gives it up.
        try assertDone(handle, { worldDeclineGovernmentContract($0, id) }) { try $0.declineGovernmentContract(Int(id)) }
        let result = try XCTUnwrap(told(handle).contracts?.results.last)
        XCTAssertEqual(result.contract.id, Int(id))
        XCTAssertFalse(result.succeeded)
        try assertRefused(handle, rgStatusInvalidTarget) { worldDeclineGovernmentContract($0, id) }

        // On offer, it only goes.
        let open = try load(world)
        try assertDone(open, { worldDeclineGovernmentContract($0, id) }) { try $0.declineGovernmentContract(Int(id)) }
        XCTAssertEqual(try told(open).contracts?.offers, [])
        XCTAssertEqual(try told(open).contracts?.results.count, 1)
    }

    func testTwoInHandAreAllItMayHold() throws {
        var world = try fixture(Self.deeper)
        let second = offer(&world)
        try world.acceptGovernmentContract(Int(second))
        let third = offer(&world, .lowEmission), handle = try load(world)
        try assertRefused(handle, rgStatusContractsFull) { worldAcceptGovernmentContract($0, third) }
        XCTAssertEqual(worldDeclineGovernmentContract(handle, second), rgStatusOk)
        try assertDone(handle, { worldAcceptGovernmentContract($0, third) }) { try $0.acceptGovernmentContract(Int(third)) }
    }

    func testUnknownNumbersAndNoWorldAreRefused() throws {
        let handle = try load(fixture(Self.deeper))
        for id in [0, -1, 99, Int64.max, .min] {
            try assertRefused(handle, rgStatusInvalidTarget) { worldAcceptGovernmentContract($0, id) }
            try assertRefused(handle, rgStatusInvalidTarget) { worldDeclineGovernmentContract($0, id) }
            try assertRefused(handle, rgStatusInvalidTarget) { worldSetStationFreightExpress($0, id, 1) }
            try assertRefused(handle, rgStatusInvalidTarget) { worldSetLineFreight($0, id, 1) }
            try assertRefused(handle, rgStatusInvalidTarget) { worldSetLineFreight($0, id, 0) }
        }
        // The result's contract is done with.
        try assertRefused(handle, rgStatusInvalidTarget) { worldDeclineGovernmentContract($0, 1) }
        XCTAssertEqual(set(.sandbox, nil), rgStatusInvalidTarget)
        XCTAssertEqual(worldAcceptGovernmentContract(nil, 1), rgStatusInvalidTarget)
        XCTAssertEqual(worldDeclineGovernmentContract(nil, 1), rgStatusInvalidTarget)
        XCTAssertEqual(worldSetStationFreightExpress(nil, 1, 1), rgStatusInvalidTarget)
        XCTAssertEqual(worldSetLineFreight(nil, 1, 1), rgStatusInvalidTarget)
    }

    /// Without the deeper economy, or without freight.
    func testWhatTheGameDoesNotHaveIsSaidSo() throws {
        let plain = try load(fixture(Self.materials))
        try assertRefused(plain, rgStatusNotEnabled) { worldAcceptGovernmentContract($0, 1) }
        try assertRefused(plain, rgStatusNotEnabled) { worldDeclineGovernmentContract($0, 1) }
        try assertRefused(plain, rgStatusNotEnabled) { worldSetStationFreightExpress($0, 1, 1) }
        var none = try fixture(Self.materials)
        none.freight = nil
        for index in none.lines.indices { none.lines[index].isFreight = false }
        let handle = try load(none)
        XCTAssertNil(try told(handle).freight)
        XCTAssertTrue(try told(handle).lines.isEmpty)
        try assertRefused(handle, rgStatusNotEnabled) { worldSetLineFreight($0, 1, 1) }
        XCTAssertEqual(worldSetLineFreight(handle, 1, 0), rgStatusOk, "it is a passenger line already")
    }

    // MARK: - Freight

    func testExpressIsTurnedOffAndOn() throws {
        let yard = StationID(rawValue: 1), handle = try load(fixture(Self.deeper))
        let stock = try XCTUnwrap(world(handle).freightFacility(at: yard)).stock
        XCTAssertEqual(stock, 174)
        try assertDone(handle, { worldSetStationFreightExpress($0, 1, 0) }) { try $0.setFreightExpress(at: yard, to: false) }
        XCTAssertEqual(try told(handle).freight?.facilities.map(\.isExpress), [false, false])
        try assertDone(handle, { worldSetStationFreightExpress($0, 1, 1) }) { try $0.setFreightExpress(at: yard, to: true) }
        let back = try XCTUnwrap(told(handle).freight)
        XCTAssertTrue(back.facilities[0].isExpress)
        XCTAssertEqual(back.facilities[0].stock, 69, "two fifths of it, rounded down")
        XCTAssertEqual(back.lost, 105)
        // Asked again, nothing more is lost.
        try assertRefused(handle, rgStatusOk) { worldSetStationFreightExpress($0, 1, 1) }
    }

    func testALineCarriesFreightOrPassengers() throws {
        var world = try fixture(Self.deeper)
        let line = LineID(rawValue: 1)
        let busy = try load(world)
        try assertRefused(busy, rgStatusTrainOnLine) { worldSetLineFreight($0, 1, 0) }
        try assertRefused(busy, rgStatusOk) { worldSetLineFreight($0, 1, 1) }

        let bare = try world.createLine(named: "Bare", stops: [StationID(rawValue: 1), StationID(rawValue: 2)]).id
        let handle = try load(world)
        XCTAssertEqual(try told(handle).lines.filter(\.canSetFreight).map(\.id), [bare])
        try assertDone(handle, { worldSetLineFreight($0, Int64(bare.rawValue), 1) }) { try $0.setLineFreight(bare, to: true) }
        XCTAssertEqual(try told(handle).lines.filter(\.isFreight).map(\.id), [line, bare])
        try assertDone(handle, { worldSetLineFreight($0, Int64(bare.rawValue), 0) }) { try $0.setLineFreight(bare, to: false) }
    }

    // MARK: - Android

    /// The samples `ContractsFreightBridgeTest.kt` reads, without the native
    /// library, are what the interface says of these saves.
    func testAndroidsSamplesAreWhatTheInterfaceSays() throws {
        let file = "Android/app/src/test/kotlin/io/github/a91453/railwaygame/ContractsFreightBridgeTest.kt"
        let test = try String(contentsOf: Self.root.appendingPathComponent(file), encoding: .utf8)
        var deeper = try fixture(Self.deeper)
        _ = offer(&deeper)
        for (name, world) in [("DEEPER", deeper), ("MATERIALS", try fixture(Self.materials))] {
            let sample = "const val \(name) =\n            \"\"\"\(try text(load(world)))\"\"\"\n"
            XCTAssertTrue(test.contains(sample), "\(file) needs:\n\(sample)")
        }
    }
}
