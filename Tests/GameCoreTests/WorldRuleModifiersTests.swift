import Foundation
@testable import GameCore
import XCTest

/// The world's rule modifiers and the refund of what was built by mistake
/// (decision 1800): the standard ones change nothing, and under every set
/// of them the books balance. Every expectation is worked out by hand, in
/// cents.
final class WorldRuleModifiersTests: XCTestCase {
    /// Track 9,000 a 16 m, so the 128 m edge is 72,000.
    private static let costs = ConstructionCosts(track: 9_000, station: 720_000, train: 360_000, car: 36_000)
    private static let start = Money(10_000_000)
    private static let presets: [(name: String, rules: WorldRuleModifiers)] = [
        ("standard", .standard), ("sandbox", .sandbox), ("forgivingBuilder", .forgivingBuilder),
        ("custom", WorldRuleModifiers(revenueMultiplierPermille: 1_750, constructionCostMultiplierPermille: 500,
                                      maintenanceCostMultiplierPermille: 1_333, misbuildRefundWindowSeconds: 90, misbuildRefundPermille: 333)),
    ]

    /// A game second a tick.
    private func world(_ rules: WorldRuleModifiers = .standard, balance: Money = WorldRuleModifiersTests.start, managed: Bool = true) throws -> GameWorld {
        var world = GameWorld(
            bounds: try WorldBounds(width: 16_384, height: 8_192), economy: GameEconomy(balance: balance, costs: Self.costs),
            clock: GameClock(speed: .x10)
        )
        if managed { world.setEconomyMode(.management) }
        world.setRuleModifiers(rules)
        return world
    }

    private func buildEdge(_ world: inout GameWorld, y: Int64 = 4_096) throws -> TrackEdgeID {
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: y))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 9_216, y: y))
        return try world.buildTrackEdge(from: a, to: b)
    }

    private func buildStation(_ world: inout GameWorld) throws -> StationID {
        try world.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_048)).id
    }

    /// Since `before`, the cash moved by the cash flow statement and what
    /// the company is worth by its net profit, and the world saves.
    private func assertBooksBalance(_ world: GameWorld, since before: BalanceSheet, _ name: String = "", line: UInt = #line) throws {
        let sheet = world.balanceSheet(), year = world.financeReport(.year).current
        XCTAssertEqual(sheet.cash - before.cash, year.netCashFlow, "cash, \(name)", line: line)
        XCTAssertEqual(sheet.equity - before.equity, year.netProfit, "equity, \(name)", line: line)
        XCTAssertEqual(sheet.totalAssets, sheet.loan + sheet.termLoans + sheet.taxPayable + sheet.equity, name, line: line)
        XCTAssertNil(world.accountsProblem(), name, line: line)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world, name, line: line)
    }

    // MARK: - The values

    func testPresetsAndRanges() {
        XCTAssertEqual(WorldRuleModifiers(), .standard)
        XCTAssertEqual(WorldRuleModifiers.standard.misbuildRefundWindowSeconds, 0)
        XCTAssertTrue(WorldRuleModifiers.sandbox.noCosts && WorldRuleModifiers.sandbox.noVehicleRetirement)
        XCTAssertEqual(WorldRuleModifiers.forgivingBuilder.misbuildRefundPermille, 750)

        let low = WorldRuleModifiers(revenueMultiplierPermille: 0, constructionCostMultiplierPermille: -1, maintenanceCostMultiplierPermille: -1,
                                     misbuildRefundWindowSeconds: -1, misbuildRefundPermille: -1)
        XCTAssertEqual([low.revenueMultiplierPermille, low.constructionCostMultiplierPermille, low.maintenanceCostMultiplierPermille,
                        low.misbuildRefundWindowSeconds, low.misbuildRefundPermille], [250, 0, 0, 0, 0])
        var high = WorldRuleModifiers()
        high.revenueMultiplierPermille = .max
        high.constructionCostMultiplierPermille = .max
        high.maintenanceCostMultiplierPermille = .max
        high.misbuildRefundWindowSeconds = .max
        high.misbuildRefundPermille = .max
        XCTAssertEqual([high.revenueMultiplierPermille, high.constructionCostMultiplierPermille, high.maintenanceCostMultiplierPermille,
                        high.misbuildRefundWindowSeconds, high.misbuildRefundPermille], [3_000, 3_000, 3_000, 86_400, 1_000])
    }

    func testAmountsAreExactAndNeverOverflow() {
        for amount: Int64 in [0, 1, 999, 1_000, 123_456_789, .max] {
            XCTAssertEqual(WorldRuleModifiers.scaled(Money(amount), permille: 1_000), Money(amount))
        }
        XCTAssertEqual(WorldRuleModifiers.scaled(1, permille: 1_500), 2, "half up")
        XCTAssertEqual(WorldRuleModifiers.scaled(1, permille: 1_499), 1)
        XCTAssertEqual(WorldRuleModifiers.scaled(10_001, permille: 250), 2_500)
        XCTAssertEqual(WorldRuleModifiers.scaled(Money(.max), permille: 3_000), Money(.max))
        XCTAssertEqual(WorldRuleModifiers.forgivingBuilder.misbuildRefund(of: 1_001), 750, "rounded down")
        XCTAssertEqual(WorldRuleModifiers(misbuildRefundPermille: 1_000).misbuildRefund(of: Money(.max)), Money(.max))
    }

    func testEachValueDecodesOnItsOwn() throws {
        func decode(_ json: String) throws -> WorldRuleModifiers { try JSONDecoder().decode(WorldRuleModifiers.self, from: Data(json.utf8)) }
        XCTAssertEqual(try decode("{}"), .standard)
        XCTAssertEqual(try decode(#"{"noCosts": "yes", "revenueMultiplierPermille": null, "misbuildRefundWindowSeconds": 60, "later": 1}"#), .forgivingBuilder)
        XCTAssertEqual(try decode(#"{"maintenanceCostMultiplierPermille": 9000}"#).maintenanceCostMultiplierPermille, 3_000)
        XCTAssertThrowsError(try decode("[]"))
        for (name, rules) in Self.presets {
            XCTAssertEqual(try JSONDecoder().decode(WorldRuleModifiers.self, from: JSONEncoder().encode(rules)), rules, name)
        }
    }

    // MARK: - Saves

    func testASaveFromBeforeHasTheStandardRulesAndSavesAsBefore() throws {
        var world = try world()
        _ = try buildEdge(&world)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        XCTAssertNil(json["ruleModifiers"])
        XCTAssertNil(json["misbuildRefundLedger"])
        let loaded = try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.ruleModifiers, .standard)
        XCTAssertTrue(loaded.misbuildRefundLedger.isEmpty)

        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures", isDirectory: true)
        for name in ["v113-grown-map.json", "v115-whole-map-open.json"] {
            let old = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: fixtures.appendingPathComponent(name))).world
            XCTAssertEqual(old.ruleModifiers, .standard, name)
            XCTAssertTrue(old.misbuildRefundLedger.isEmpty, name)
        }
    }

    func testAModifiedWorldKeepsItsRulesAndItsPaymentsWhenSaved() throws {
        var world = try world(.forgivingBuilder)
        let edge = try buildEdge(&world)
        try world.advance(ticks: 30)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.ruleModifiers, .forgivingBuilder)
        try loaded.removeTrackEdge(edge)
        XCTAssertEqual(loaded.economy.balance, Self.start - 18_000)
    }

    func testPaymentsThatCannotBeAreRefused() throws {
        var world = try world(.forgivingBuilder)
        _ = try buildEdge(&world)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        for (key, value) in [("owner", 99), ("paidAt", 1), ("paid", 0), ("paid", -5)] {
            var broken = json
            var entries = try XCTUnwrap(broken["misbuildRefundLedger"] as? [[String: Any]])
            entries[0][key] = value
            broken["misbuildRefundLedger"] = entries
            XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: broken)), "\(key) \(value)") {
                XCTAssertTrue($0 is DecodingError)
            }
        }
    }

    // MARK: - Standard

    func testTheStandardRulesRefundNothingAndRememberNothing() throws {
        var world = try world()
        let before = world.balanceSheet()
        let edge = try buildEdge(&world), station = try buildStation(&world)
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
        XCTAssertEqual(world.chargedCosts, Self.costs)
        try world.removeTrackEdge(edge)
        try world.removeStation(station)
        XCTAssertEqual(world.economy.balance, Self.start - 792_000)
        let today = world.financeReport(.day).current
        XCTAssertEqual(today.writeOffCost, 792_000)
        XCTAssertEqual(today.saleProceeds, .zero)
        try assertBooksBalance(world, since: before)
    }

    // MARK: - Sandbox

    func testASandboxBuildsWithNoCashAndPaysNothing() throws {
        for balance: Money in [0, -5_000] {
            var world = try world(.sandbox, balance: balance)
            let before = world.balanceSheet()
            let edge = try buildEdge(&world), station = try buildStation(&world)
            let train = try world.purchaseTrain(named: "T1").id
            try world.setTrainCars(train, to: 3)
            XCTAssertEqual(world.economy.balance, balance)
            XCTAssertEqual(world.accounts.assets.map(\.cost), [0, 0, 0])
            XCTAssertEqual(world.financeReport(.day).current.capitalSpending, .zero)
            // Nothing was paid, so nothing comes back.
            XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
            try world.removeTrackEdge(edge)
            try world.removeStation(station)
            XCTAssertEqual(world.economy.balance, balance)
            try assertBooksBalance(world, since: before)
        }
        var standard = try world(balance: 0)
        XCTAssertThrowsGameError(try standard.buildStation(named: "West", at: PlanPoint(x: 2_048, y: 2_048)), .insufficientFunds(required: 720_000, available: 0))
    }

    func testASandboxStillPaysTheLoanItTook() throws {
        var world = try world(.sandbox)
        world.setSpeed(.normal)
        try world.borrow(CompanyAccounts.loanStep)
        let before = world.balanceSheet()
        XCTAssertEqual(before.equity, Self.start)
        try world.advance(ticks: 1_441)
        XCTAssertEqual(world.economy.balance, before.cash - GameWorld.dailyLoanInterest(on: CompanyAccounts.loanStep))
        try world.repayLoan(CompanyAccounts.loanStep)
        XCTAssertEqual(world.accounts.loan, .zero)
    }

    // MARK: - The refund

    func testDemolishingWithinTheWindowGivesThreeQuartersBackOnce() throws {
        var world = try world(.forgivingBuilder)
        let before = world.balanceSheet()
        let edge = try buildEdge(&world), station = try buildStation(&world)
        XCTAssertEqual(world.misbuildRefundLedger.entries.map(\.paid), [72_000, 720_000])
        XCTAssertEqual(world.economy.balance, Self.start - 792_000)

        try world.advance(ticks: 60)
        try world.removeTrackEdge(edge)
        XCTAssertEqual(world.economy.balance, Self.start - 792_000 + 54_000, "the sixtieth second still counts")
        XCTAssertThrowsGameError(try world.removeTrackEdge(edge), .unknownTrackEdge(edge))
        try world.removeStation(station)
        XCTAssertEqual(world.economy.balance, Self.start - 792_000 + 54_000 + 540_000)
        XCTAssertThrowsGameError(try world.removeStation(station), .unknownStation(station))
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
        XCTAssertEqual(world.accounts.assets, [])

        // A quarter is lost; the rest came back as a sale does.
        let today = world.financeReport(.day).current
        XCTAssertEqual(today.saleProceeds, 594_000)
        XCTAssertEqual(today.realizedGain, -198_000)
        XCTAssertEqual(today.writeOffCost, .zero)
        XCTAssertEqual(world.balanceSheet().equity, Self.start - 198_000)
        try assertBooksBalance(world, since: before)
    }

    func testAfterTheWindowNothingComesBack() throws {
        var world = try world(.forgivingBuilder)
        let before = world.balanceSheet()
        let edge = try buildEdge(&world), station = try buildStation(&world)
        try world.advance(ticks: 61)
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty, "forgotten as time passes")
        try world.removeTrackEdge(edge)
        try world.removeStation(station)
        XCTAssertEqual(world.economy.balance, Self.start - 792_000)
        XCTAssertEqual(world.financeReport(.day).current.writeOffCost, 792_000)
        try assertBooksBalance(world, since: before)
    }

    func testTurningTheRefundOffForgetsThePayments() throws {
        var world = try world(.forgivingBuilder)
        let edge = try buildEdge(&world)
        world.setRuleModifiers(.standard)
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
        world.setRuleModifiers(.forgivingBuilder)
        try world.removeTrackEdge(edge)
        XCTAssertEqual(world.economy.balance, Self.start - 72_000)
    }

    func testASplitEdgesPartsShareItsRefund() throws {
        var world = try world(.forgivingBuilder)
        let before = world.balanceSheet()
        let edge = try buildEdge(&world)
        _ = try world.splitTrackEdge(edge, at: 2_048)
        XCTAssertEqual(world.misbuildRefundLedger.entries.map(\.owner), [2, 3])
        XCTAssertEqual(world.misbuildRefundLedger.entries.map(\.paid), [18_000, 54_000])
        try world.removeTrackEdge(.edge(2))
        XCTAssertEqual(world.economy.balance, Self.start - 72_000 + 13_500)
        try world.removeTrackEdge(.edge(3))
        XCTAssertEqual(world.economy.balance, Self.start - 72_000 + 54_000)
        try assertBooksBalance(world, since: before)
    }

    func testFreePlayIsPaidBackToo() throws {
        var world = try world(.forgivingBuilder, managed: false)
        let paid = try buildEdge(&world)
        try world.removeTrackEdge(paid)
        XCTAssertEqual(world.economy.balance, Self.start - 18_000)
        XCTAssertEqual(world.accounts.capitalDays, [])
        // Unlimited funds take nothing, so nothing is owed back once off.
        world.setUnlimitedFunds(true)
        let edge = try buildEdge(&world, y: 6_144)
        world.setUnlimitedFunds(false)
        try world.removeTrackEdge(edge)
        XCTAssertEqual(world.economy.balance, Self.start - 18_000)
    }

    // MARK: - The company's buildings

    /// `CompanyBuildingsTests`' world and house, which costs 17,433,600.
    private static let housePoint = PlanPoint(x: 24_000, y: 30_000)

    private func buildingWorld(_ rules: WorldRuleModifiers) throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 131_072, height: 98_304), economy: fixtureEconomy(balance: 1_000_000_000, costs: testCosts),
                              clock: GameClock(speed: .x10))
        try world.setLand([LandCell(row: 5, column: 5, use: .residential, residents: 1_000, jobs: 0)])
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setTownGrowth(true)
        try world.buildStation(named: "S0", at: PlanPoint(x: 22_528, y: 22_528))
        world.growLand(reached: [:])
        world.townGrowth!.places[0].lastService = 800
        world.townGrowth!.places[0].lastReached = 2
        world.setRuleModifiers(rules)
        return world
    }

    func testABuildingDemolishedAtOnceGivesItsShareBackAndPaysNoFee() throws {
        var world = try buildingWorld(.forgivingBuilder)
        let cash = world.economy.balance
        let house = try world.placeBuilding(.house, at: Self.housePoint)
        XCTAssertEqual(world.economy.balance, cash - 17_433_600)
        XCTAssertEqual(world.demolitionCost(of: house), .zero)
        var late = world
        try world.removePlacedBuilding(house.id)
        XCTAssertEqual(world.economy.balance, cash - 17_433_600 + 13_075_200)
        XCTAssertNil(world.accountsProblem())

        try late.advance(ticks: 61)
        XCTAssertEqual(late.demolitionCost(of: house), 1_743_360)
        try late.removePlacedBuilding(house.id)
        XCTAssertEqual(late.economy.balance, cash - 17_433_600 - 1_743_360)
        XCTAssertNil(late.accountsProblem())
    }

    func testASoldBuildingGivesNoRefundBesides() throws {
        var world = try buildingWorld(.forgivingBuilder)
        let house = try world.placeBuilding(.house, at: Self.housePoint)
        let cash = world.economy.balance
        let quote = try world.sellPlacedBuilding(house.id)
        XCTAssertEqual(world.economy.balance, cash + quote.price)
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
        XCTAssertNil(world.misbuildRefundProblem())
    }

    func testLandBoughtCheapIsNotSoldDear() throws {
        for permille in [0, 500, 1_000, 3_000] {
            var world = try buildingWorld(WorldRuleModifiers(constructionCostMultiplierPermille: permille))
            let cash = world.economy.balance
            let house = try world.placeBuilding(.house, at: Self.housePoint)
            XCTAssertEqual(world.economy.balance, cash - Money(17_433_600 * Int64(permille) / 1_000))
            try world.sellPlacedBuilding(house.id)
            XCTAssertLessThanOrEqual(world.economy.balance, cash, "\(permille)")
        }
    }

    /// Track laid on the state's track clears the house in its way: the
    /// cash gets its refund, though the track itself costs nothing and is
    /// not refunded.
    func testTheStatesTrackClearsANewBuildingForItsRefund() throws {
        var world = try buildingWorld(.forgivingBuilder)
        let cash = world.economy.balance
        try world.placeBuilding(.house, at: Self.housePoint)
        try world.layStateTrack { (world: inout GameWorld) throws(GameError) in
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 18_432, y: 30_000))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 30_720, y: 30_000))
            _ = try world.buildTrackEdge(from: a, to: b)
        }
        XCTAssertEqual(world.placedBuildings, [])
        XCTAssertEqual(world.economy.balance, cash - 17_433_600 + 13_075_200)
        XCTAssertTrue(world.misbuildRefundLedger.isEmpty)
        XCTAssertNil(world.accountsProblem())
    }

    // MARK: - Running a railway

    private static let lines = [LineID(rawValue: 1), LineID(rawValue: 2)]

    /// `LineAccountsTests`' two lines, A–B and B–C, managed.
    private func railway(_ rules: WorldRuleModifiers) throws -> GameWorld {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000_000)
        let track = TestLine(tiles: 7)
        try track.build(in: &world)
        for (name, x) in [("A", 1), ("B", 3), ("C", 5)] { try track.buildStation(named: name, beside: x, at: 1, in: &world) }
        let stops = world.stations.map(\.id)
        for (index, line) in Self.lines.enumerated() {
            try world.createLine(named: "L\(index)", stops: [stops[index], stops[index + 1]])
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
            let train = try world.purchaseTrain(named: "T\(index)").id
            try world.placeTrain(train, at: track.at(2 * index + 1, facingEast: true))
            try world.setTrainMovementRate(train, to: 1024)
            try world.assignTrain(train, to: line)
        }
        try world.setStationDemand(stops[0], to: StationDemand(kind: .residential, dailyTrips: 1_500))
        try world.setStationDemand(stops[2], to: StationDemand(kind: .office, dailyTrips: 1_500))
        world.setPassengerRoutingMode(.network)
        world.setEconomyMode(.management)
        world.setLineAccounts(true)
        world.setRuleModifiers(rules)
        world.setSpeed(.normal)
        return world
    }

    func testTheBooksBalanceAndTheLinesAddUpUnderEveryRules() throws {
        for (name, rules) in Self.presets {
            var world = try railway(rules)
            let before = world.balanceSheet()
            _ = try world.buildStation(named: "Far", at: PlanPoint(x: 1_024, y: 3_584))
            try world.advance(ticks: 2 * 1_440 + 30)
            try assertBooksBalance(world, since: before, name)
            for day in world.accounts.days.filter({ $0.day < 2 }) {
                let tallies = Self.lines.compactMap { id in world.lineDays(id).first { $0.day == day.day }?.tally }
                func sum(_ value: (LineTally) -> Money) -> Money { tallies.reduce(.zero) { $0 + value($1) } }
                XCTAssertEqual(sum(\.fareRevenue), day.fareRevenue, name)
                XCTAssertEqual(sum(\.operatingCost), day.operatingCost, name)
                XCTAssertEqual(sum(\.maintenanceCost), day.maintenanceCost, name)
                XCTAssertEqual(sum(\.energyCost), day.energyCost, name)
                XCTAssertEqual(sum(\.staffCost), day.staffCost, name)
                XCTAssertGreaterThan(day.fareRevenue, .zero, name)
                XCTAssertEqual(day.totalCost == .zero, rules.noCosts, name)
            }
        }
    }

    func testMultipliersMoveMoneyAndNotRiders() throws {
        var standard = try railway(.standard)
        var changed = try railway(WorldRuleModifiers(revenueMultiplierPermille: 2_000, maintenanceCostMultiplierPermille: 1_500))
        try standard.advance(ticks: 1_441)
        try changed.advance(ticks: 1_441)
        XCTAssertEqual(changed.passengers, standard.passengers)
        XCTAssertEqual(changed.riders, standard.riders)
        let plain = try XCTUnwrap(standard.accounts.days.first), day = try XCTUnwrap(changed.accounts.days.first)
        XCTAssertEqual(day.fareTrips, plain.fareTrips)
        // Each boarding group's fares round to whole dollars on their own.
        XCTAssertLessThanOrEqual(abs(day.fareRevenue.amount - 2 * plain.fareRevenue.amount), 100 * plain.fareTrips)
        XCTAssertEqual(day.operatingCost, plain.operatingCost)
        XCTAssertEqual(day.energyCost, plain.energyCost)
        XCTAssertEqual(day.staffCost, plain.staffCost)
        func upkeep(_ world: GameWorld) -> [Int64] {
            world.accounts.entries.filter { $0.kind == .hourlyNet }.map { -$0.breakdown[2].amount.amount }
        }
        XCTAssertGreaterThan(plain.maintenanceCost, .zero)
        XCTAssertEqual(upkeep(changed), upkeep(standard).map { ($0 * 3 / 2 + 50) / 100 * 100 })
    }

    func testBuildingAndBuyingCostTheirMultiplier() throws {
        var world = try world(WorldRuleModifiers(constructionCostMultiplierPermille: 1_500))
        let before = world.balanceSheet()
        _ = try buildEdge(&world)
        _ = try buildStation(&world)
        XCTAssertEqual(world.purchaseCost(of: nil, cars: 3), 648_000)
        let train = try world.purchaseTrain(named: "T1").id
        try world.setTrainCars(train, to: 3)
        XCTAssertEqual(world.accounts.assets.map(\.cost), [108_000, 1_080_000, 540_000, 108_000])
        XCTAssertEqual(world.economy.balance, Self.start - 1_836_000)
        try assertBooksBalance(world, since: before)
    }

    // MARK: - Determinism

    func testABatchAndItsStepsAndASaveBetweenLeaveTheSameWorld() throws {
        for (name, rules) in Self.presets {
            func play(stepped: Bool) throws -> GameWorld {
                var world = try railway(rules)
                func pass(_ ticks: Int) throws {
                    if stepped {
                        for _ in 0..<ticks { try world.advance(ticks: 1) }
                        world = try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world))
                    } else {
                        try world.advance(ticks: ticks)
                    }
                }
                try pass(600)
                let first = try world.buildStation(named: "One", at: PlanPoint(x: 1_024, y: 3_584)).id
                let second = try world.buildStation(named: "Two", at: PlanPoint(x: 2_048, y: 3_584)).id
                try pass(1)
                try world.removeStation(first)
                try pass(1)
                try world.removeStation(second)
                try pass(1_000)
                return world
            }
            let batched = try play(stepped: false)
            XCTAssertEqual(batched, try play(stepped: true), name)
            XCTAssertEqual(batched, try play(stepped: false), name)
        }
    }

    /// Decision 2194: with no costs, an hour that earned nothing still
    /// counts the trips made in it; one without trips writes no row.
    func testAnHourWithNothingEarnedKeepsItsTrips() throws {
        var world = try world(.sandbox)
        try world.advance(ticks: 3_600)
        XCTAssertEqual(world.accounts.entries, [], "a quiet hour writes nothing")
        XCTAssertEqual(world.accounts.days, [])
        let balance = world.economy.balance
        world.accounts.pending.fareTrips = 42
        try world.advance(ticks: 3_600)
        XCTAssertEqual(world.accounts.pending, .empty)
        XCTAssertEqual(world.accounts.days.map(\.fareTrips), [42])
        XCTAssertEqual(world.accounts.entries.map(\.kind), [.hourlyNet])
        XCTAssertEqual(world.accounts.entries.map(\.amount), [.zero])
        XCTAssertEqual(world.economy.balance, balance)
        XCTAssertNil(world.accountsProblem())
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world)
    }
}
