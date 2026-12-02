import Foundation
@testable import GameCore
import XCTest

/// The company's buildings (city building P0-C1, ARCHITECTURE decision 94):
/// a managed company pays for each building and the right to use its land,
/// keeps it on its books, and earns its rent; the people in it ride from the
/// stations near it. Every number below is worked out by hand.
final class CompanyBuildingsTests: XCTestCase {
    /// 32 × 24 cells.
    private static let small = try! WorldBounds(width: 131_072, height: 98_304)
    /// Station S0 stands at the middle of cell (5, 5), where 1,000 people
    /// live.
    private static let stationPoint = PlanPoint(x: 22_528, y: 22_528)
    /// A house centred in cell (7, 5), whose middle (22,528, 30,720) is
    /// 8,192 south of the station: w = 1000 − ⌊8192² × 1000 / 51200²⌋ =
    /// 1000 − 25 = 975; served at 800 that is S = 780; reaching 2 stations
    /// and on empty land (base 1,000) the land is worth 1,000 + 15 × 780 +
    /// 1,000 × 2 = 14,700 cents a m².
    private static let housePoint = PlanPoint(x: 24_000, y: 30_000)

    /// A managed world whose land sets ridership with town growth on, the
    /// station measured at `service` and 2 stations reached, and `balance`.
    private func world(service: Int64 = 800, balance: Money = 1_000_000_000) throws -> GameWorld {
        var world = GameWorld(bounds: Self.small, economy: fixtureEconomy(balance: balance, costs: testCosts), clock: GameClock(speed: .normal))
        try world.setLand([LandCell(row: 5, column: 5, use: .residential, residents: 1_000, jobs: 0)])
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setTownGrowth(true)
        try world.buildStation(named: "S0", at: Self.stationPoint)
        world.growLand(reached: [:])
        world.townGrowth!.places[0].lastService = service
        world.townGrowth!.places[0].lastReached = 2
        return world
    }

    // MARK: - The kinds

    func testEachKindsFloorAndCapacity() {
        // Footprints 256, 576 and 1,024 m²; 2, 2 and 6 storeys; since
        // decision 111 a wharf as a shop and a marina 1,024 m² of 2; since
        // decision 361 a park 576 m² of 1 and a temple 1,024 m² of 2; since
        // its sequel a school 2,304 m² of 3, a hospital 1,024 m² of 6 and a
        // night market 1,024 m² of 1; since decision 684 a railway museum
        // 4,096 m² of 2; since decision 1104 a morning market 1,024 m² of
        // 1, an office tower 1,024 m² of 12, a leisure farm 2,304 m² of 1,
        // a theatre 1,024 m² of 3 and a sports arena 2,304 m² of 3.
        XCTAssertEqual(PlacedBuildingKind.allCases.map(\.footprintArea), [256, 576, 1_024, 576, 1_024, 2_304, 1_024, 12_544, 576, 1_024, 2_304, 1_024, 1_024, 4_096, 1_024, 1_024, 2_304, 1_024, 2_304])
        XCTAssertEqual(PlacedBuildingKind.allCases.map(\.floorArea), [512, 1_152, 6_144, 1_152, 2_048, 18_432, 14_336, 12_544, 576, 2_048, 6_912, 6_144, 1_024, 8_192, 1_024, 12_288, 2_304, 3_072, 6_912])
        // Decision 74: homes 7, shops 2, offices 1 eighths at 48 m² a
        // resident, the rest jobs at 32 m².
        XCTAssertEqual(PlacedBuildingKind.house.capacity, BuildingCapacity(residents: 9, jobs: 2))   // 448 / 48, 64 / 32
        XCTAssertEqual(PlacedBuildingKind.shop.capacity, BuildingCapacity(residents: 6, jobs: 27))   // 288 / 48, 864 / 32
        XCTAssertEqual(PlacedBuildingKind.office.capacity, BuildingCapacity(residents: 16, jobs: 168)) // 768 / 48, 5,376 / 32
        XCTAssertEqual(PlacedBuildingKind.wharf.capacity, BuildingCapacity(residents: 6, jobs: 27))  // as a shop
        XCTAssertEqual(PlacedBuildingKind.marina.capacity, BuildingCapacity(residents: 5, jobs: 56)) // sights 1 eighth: 256 / 48, 1,792 / 32
        // Decision 173: a department store and a hotel as shops (2 eighths),
        // an amusement park as a sight (1 eighth).
        XCTAssertEqual(PlacedBuildingKind.departmentStore.capacity, BuildingCapacity(residents: 96, jobs: 432))  // 4,608 / 48, 13,824 / 32
        XCTAssertEqual(PlacedBuildingKind.hotel.capacity, BuildingCapacity(residents: 74, jobs: 336))  // 3,584 / 48, 10,752 / 32
        XCTAssertEqual(PlacedBuildingKind.amusementPark.capacity, BuildingCapacity(residents: 32, jobs: 343))  // 1,568 / 48, 10,976 / 32
    }

    // MARK: - Paying for it

    func testAManagedCompanyPaysForTheBuildingAndItsLand() throws {
        var world = try world()
        XCTAssertEqual(world.landValue(row: 7, column: 5)?.value, 44_100)
        // The building: 512 m² at NT$120, 6,144,000 cents; the land: 256 m² at
        // 44,100 cents, 11,289,600 (decision 499: both 3 times).
        let quote = try XCTUnwrap(world.placedBuildingQuote(.house, at: Self.housePoint))
        XCTAssertEqual(quote, PlacedBuildingQuote(building: 6_144_000, land: 11_289_600))
        XCTAssertEqual(quote.total, 17_433_600)
        XCTAssertNil(world.placedBuildingQuote(.house, at: PlanPoint(x: -1, y: 0)))
        let balance = world.economy.balance
        let house = try world.placeBuilding(.house, at: Self.housePoint)
        XCTAssertEqual(world.economy.balance, balance - 17_433_600)
        XCTAssertEqual([house.buildingCost, house.landCost], [6_144_000, 11_289_600])
        XCTAssertEqual([house.residents, house.jobs], [0, 0], "empty when built")
        let record = try XCTUnwrap(world.accounts.assets.first { $0.kind == .building })
        XCTAssertEqual([record.owner, Int(record.cost.amount)], [1, 17_433_600])
        XCTAssertEqual(world.accounts.capitalDays.last?.capitalSpending.amount, 1_000 + 17_433_600, "the station and the house")
        XCTAssertEqual(world.balanceSheet().buildings, AssetClassBalance(cost: 17_433_600, depreciation: .zero))
        XCTAssertEqual(AssetClass.buildings.lifeDays, 10_800, "30 years of 360 days")
    }

    func testNotEnoughMoneyBuildsNothing() throws {
        var world = try world(balance: 5_000_000)
        let before = world
        XCTAssertThrowsGameError(try world.placeBuilding(.house, at: Self.housePoint), .insufficientFunds(required: 17_433_600, available: before.economy.balance))
        XCTAssertEqual(world, before)
    }

    func testFreePlayPaysNothingAndKeepsNoBooks() throws {
        var world = GameWorld(bounds: Self.small, economy: fixtureEconomy(balance: 100, costs: testCosts))
        XCTAssertEqual(world.placedBuildingQuote(.office, at: Self.housePoint), PlacedBuildingQuote(building: .zero, land: .zero))
        let office = try world.placeBuilding(.office, at: Self.housePoint)
        XCTAssertEqual(world.economy.balance, 100)
        XCTAssertEqual(office.cost, .zero)
        XCTAssertTrue(world.accounts.assets.isEmpty)
        XCTAssertEqual(world.demolitionCost(of: office), .zero)
        try world.removePlacedBuilding(office.id)
        XCTAssertEqual(world.economy.balance, 100)
        XCTAssertTrue(world.placedBuildings.isEmpty)
    }

    // MARK: - Filling and riding

    func testABuildingFillsWhileAStationServesItAndEmptiesWithout() throws {
        var world = try world()
        let id = try world.placeBuilding(.house, at: Self.housePoint).id
        try world.placeBuilding(.office, at: PlanPoint(x: 30_000, y: 30_000))
        // The house: S = 780, 20 + 780 × 80 / 1000 = 82 thousandths a night;
        // its 9 × 82 / 1000 and 2 × 82 / 1000 round down to 0: at least 1
        // each. The office in cell (7, 7), 8,192 east and south: w = 1000 −
        // ⌊2 × 8192² × 1000 / 51200²⌋ = 949, S = 759, 20 + 60 = 80
        // thousandths: 16 × 80 / 1000 = 1 and 168 × 80 / 1000 = 13.
        XCTAssertEqual(world.landTerms(of: world.placedBuildings[0]).service, 780)
        XCTAssertEqual(world.landTerms(of: world.placedBuildings[1]).service, 759)
        world.fillPlacedBuildings()
        XCTAssertEqual(world.placedBuildings.map(\.residents), [1, 1])
        XCTAssertEqual(world.placedBuildings.map(\.jobs), [1, 13])
        world.fillPlacedBuildings()
        XCTAssertEqual(world.placedBuildings.map(\.residents), [2, 2])
        XCTAssertEqual(world.placedBuildings.map(\.jobs), [2, 26], "the house's 2 jobs are its capacity")
        for _ in 0..<20 { world.fillPlacedBuildings() }
        XCTAssertEqual(world.placedBuilding(id: id).map { [$0.residents, $0.jobs] }, [9, 2], "full")
        XCTAssertEqual(world.placedBuildings[1].jobs, 168)
        // No service: 20 thousandths go, at least one.
        world.townGrowth!.places[0].lastService = 0
        world.fillPlacedBuildings()
        XCTAssertEqual(world.placedBuilding(id: id).map { [$0.residents, $0.jobs] }, [8, 1])
        XCTAssertEqual(world.placedBuildings[1].jobs, 168 - 3, "168 × 20 / 1000 = 3")
    }

    func testThePeopleInTheCompanysBuildingsRideFromTheStationsNearIt() throws {
        var world = try world()
        let station = world.stations[0].id
        // 1,000 residents: (1000 × 40 + 50) / 100 = 400 trips.
        XCTAssertEqual(world.stationDemand(of: station)?.dailyTrips, 400)
        try world.placeBuilding(.office, at: Self.housePoint)
        XCTAssertEqual(world.stationDemand(of: station)?.dailyTrips, 400, "empty: no one rides")
        world.fillPlacedBuildings()
        world.refreshLandDemand()
        // 1,000 + 1 residents and 13 office jobs: (1014 × 40 + 50) / 100 = 406.
        XCTAssertEqual(world.stationDemand(of: station)?.dailyTrips, 406)
        let shares = LandDemand.shares(of: world.land, among: world.stations, placed: world.placedBuildings)
        XCTAssertEqual(shares[station], LandDemand.Share(residents: 1_001, officeJobs: 13))
        // Beyond 800 m a building is no station's.
        let far = LandDemand.shares(of: Land(), among: world.stations, placed: [{
            var building = PlacedBuilding(id: PlacedBuildingID(rawValue: 9), kind: .house, centre: PlanPoint(x: 100_000, y: 80_000))
            building.residents = 5
            return building
        }()])
        XCTAssertNil(far[station])
    }

    // MARK: - Rent, upkeep and tax

    func testTheDaysRentUpkeepAndTax() throws {
        var world = try world()
        let id = try world.placeBuilding(.house, at: Self.housePoint).id
        world.fillPlacedBuildings()
        let house = try XCTUnwrap(world.placedBuilding(id: id))
        // (1 × 1000 + 1 × 1500) × (1000 + 780 / 2) × 44,100 / 10,000,000
        // = 2,500 × 1,390 × 44,100 / 10^7 = 15,324 cents (15,324.75 rounded
        // down; 3 × the old 5,108 would be 15,324 too).
        XCTAssertEqual(world.dailyRent(of: house), 15_324)
        // Upkeep: 6,144,000 × 2 / 10,000 = 1,228.8, rounded up 1,229; tax:
        // (11,289,600 + 5,000) / 10,000 = 1,129. Not 3 × the old 410 and 376
        // (1,230 and 1,128): each is rounded once, from 3 times the cost.
        XCTAssertEqual(world.dailyUpkeep(of: house).upkeep, 1_229)
        XCTAssertEqual(world.dailyUpkeep(of: house).tax, 1_129)
        let balance = world.economy.balance
        world.settleProperty(day: 0, time: world.clock.now)
        let row = try XCTUnwrap(world.accounts.entries.last)
        XCTAssertEqual(row.kind, .dailyProperty)
        XCTAssertEqual(row.amount, 15_324 - 1_229 - 1_129)
        XCTAssertEqual(row.breakdown, [
            LedgerLine(item: .propertyRent, amount: 15_324), LedgerLine(item: .propertyUpkeep, amount: -1_229), LedgerLine(item: .propertyTax, amount: -1_129),
        ])
        XCTAssertEqual(world.economy.balance, balance + 12_966)
        let day = try XCTUnwrap(world.accounts.days.last)
        XCTAssertEqual([day.propertyRevenue, day.propertyCost], [15_324, 2_358])
        XCTAssertEqual(day.totalCost, .zero, "the railway's costs are apart")
        let summary = world.accounts.report(.day, day: 0).current
        XCTAssertEqual(summary.propertyRevenue, 15_324)
        XCTAssertEqual(summary.operatingProfit, 12_966)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: JSONEncoder().encode(world)), world, "a well-formed row")
    }

    /// A real midnight: with no train running, the station served nothing
    /// that day, so the house stays empty and earns no rent, but pays its
    /// upkeep and tax, and is written down a day.
    func testAMidnightChargesTheUpkeepOfAnEmptyBuilding() throws {
        var world = try world()
        try world.placeBuilding(.house, at: Self.housePoint)
        // The day is settled at the start of the minute after it.
        try world.advance(ticks: 1_441)
        let row = try XCTUnwrap(world.accounts.entries.first { $0.kind == .dailyProperty })
        XCTAssertEqual(row.time, GameTime(minutes: 1_439))
        XCTAssertEqual(row.breakdown.map(\.amount), [0, -1_229, -1_129])
        XCTAssertEqual(world.placedBuildings[0].residents + world.placedBuildings[0].jobs, 0, "served nothing: still empty")
        // Written down a day: ⌊17,433,600 / 10,800⌋ = 1,614.
        XCTAssertEqual(world.accounts.assets.first { $0.kind == .building }?.depreciation, 1_614)
    }

    // MARK: - Demolishing

    func testDemolishingCostsATenthAndWritesOffTheRest() throws {
        var world = try world()
        let opening: Money = 1_000_000_000
        let id = try world.placeBuilding(.house, at: Self.housePoint).id
        world.fillPlacedBuildings()
        world.refreshLandDemand()
        let station = world.stations[0].id
        XCTAssertEqual(world.stationDemand(of: station)?.dailyTrips, 401)
        // ⌈17,433,600 × 10 / 100⌉ = 1,743,360.
        XCTAssertEqual(world.demolitionCost(of: world.placedBuildings[0]), 1_743_360)
        let balance = world.economy.balance
        try world.removePlacedBuilding(id)
        XCTAssertEqual(world.economy.balance, balance - 1_743_360)
        XCTAssertTrue(world.placedBuildings.isEmpty)
        XCTAssertFalse(world.accounts.assets.contains { $0.kind == .building })
        XCTAssertEqual(world.accounts.capitalDays.last?.writeOff, 17_433_600, "nothing written down yet: all of it")
        // The fee is a ledger row of its own, counted with the buildings'
        // costs, so the day's cash flow is what the balance did.
        let row = try XCTUnwrap(world.accounts.entries.last)
        XCTAssertEqual(row.kind, .buildingDemolition)
        XCTAssertEqual(row.breakdown, [LedgerLine(item: .propertyDemolition, amount: -1_743_360)])
        let day = world.financeReport(.day).current
        XCTAssertEqual(day.propertyCost, 1_743_360)
        XCTAssertEqual(day.netCashFlow, world.economy.balance - opening, "the station, the house and its demolition")
        XCTAssertEqual(world.stationDemand(of: station)?.dailyTrips, 400, "its riders go with it")
        XCTAssertThrowsGameError(try world.removePlacedBuilding(id), .unknownPlacedBuilding(id))
        XCTAssertEqual(try world.placeBuilding(.house, at: Self.housePoint).id.rawValue, 2, "its ID is not handed out again")
    }

    func testDemolishingNeedsTheMoney() throws {
        var world = try world(balance: 18_000_000)
        let id = try world.placeBuilding(.house, at: Self.housePoint).id
        let before = world
        XCTAssertThrowsGameError(try world.removePlacedBuilding(id), .insufficientFunds(required: 1_743_360, available: before.economy.balance))
        XCTAssertEqual(world, before)
    }

    // MARK: - Saving

    func testABuildingsPeopleAndCostSaveAndReadBack() throws {
        var world = try world()
        try world.placeBuilding(.office, at: Self.housePoint)
        world.fillPlacedBuildings()
        let data = try JSONEncoder().encode(world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: data), world)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let building = try XCTUnwrap((object["placedBuildings"] as? [[String: Any]])?.first)
        XCTAssertEqual(building["residents"] as? Int, 1)
        XCTAssertEqual(building["jobs"] as? Int, 13)
        XCTAssertEqual(building["buildingCost"] as? Int, 6_144 * 12_000)
        XCTAssertEqual(building["landCost"] as? Int, 1_024 * 44_100)
        // More people than it holds is refused.
        var tooFull = object
        var buildings = try XCTUnwrap(object["placedBuildings"] as? [[String: Any]])
        buildings[0]["jobs"] = 169
        tooFull["placedBuildings"] = buildings
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: tooFull)))
    }

    // MARK: - The version 22 save

    /// `SaveFixtures/` at the repository root.
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("SaveFixtures", isDirectory: true)

    /// A save as the current version writes it: its own version replaced.
    private static func currentVersion(of data: Data) -> Data {
        Data(newTaiwanDollars(ofSaveText: String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: #""saveVersion" : 22,"#, with: #""saveVersion" : \#(SavedGame.currentVersion),"#)).utf8)
    }

    /// The world of `v22-company-buildings.json` (decision 94): a managed
    /// company with demand from land and town growth on a world 32 × 24
    /// cells, 1,000 people at a station, a house and an office block bought
    /// beside it (each with its cost and asset record), run ten minutes,
    /// then the station measured at 800 and 2 reached, the buildings filled
    /// two nights' worth and the day's rent, upkeep and tax settled.
    private static func companyBuildingsWorld() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 131_072, height: 98_304), economy: fixtureEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        try world.setLand([LandCell(row: 5, column: 5, use: .residential, residents: 1_000, jobs: 0)])
        world.setEconomyMode(.management)
        world.setLandDemand(true)
        world.setTownGrowth(true)
        try world.buildStation(named: "S0", at: PlanPoint(x: 22_528, y: 22_528))
        try world.placeBuilding(.house, at: PlanPoint(x: 24_000, y: 30_000))
        try world.placeBuilding(.office, at: PlanPoint(x: 30_000, y: 30_000))
        // Minute 0 is a midnight: town growth first sees the station there.
        try world.advance(ticks: 10)
        world.townGrowth!.places[0].lastService = 800
        world.townGrowth!.places[0].lastReached = 2
        world.fillPlacedBuildings()
        world.fillPlacedBuildings()
        world.refreshLandDemand()
        world.settleProperty(day: 0, time: world.clock.now)
        return world
    }

    /// Version 22 (decision 94): the company's buildings with their people
    /// and cost, their asset records and the day's property row. It saves
    /// byte for byte and is the world the build that wrote it makes. The
    /// version 21 save's buildings are empty and cost nothing.
    func testVersionTwentyTwoKeepsTheCompanysBuildings() throws {
        let url = Self.fixtures.appendingPathComponent("v22-company-buildings.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["COMPANY_BUILDINGS_SAVE_NEW"] != nil {
            try encoder.encode(SavedGame(world: try Self.companyBuildingsWorld())).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 22)
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        // Rent, upkeep and tax are rounded once from 3 times their inputs:
        // the day's property row and the balance are up to 5 cents from
        // 3 times the saved ones (decision 499).
        try XCTAssertSameButRounding(world, try NTScale.$factor.withValue(3) { try Self.companyBuildingsWorld() }, cents: 5)
        XCTAssertEqual(world.placedBuildings.map { [$0.residents, $0.jobs] }, [[2, 2], [2, 26]])
        XCTAssertEqual(world.placedBuildings.map(\.buildingCost), [6_144_000, 73_728_000])
        XCTAssertEqual(world.accounts.assets.filter { $0.kind == .building }.map(\.owner), [1, 2])
        XCTAssertEqual(world.accounts.entries.last?.kind, .dailyProperty)
        XCTAssertGreaterThan(world.accounts.days.last?.propertyRevenue ?? .zero, .zero)
        XCTAssertEqual(try encoder.encode(SavedGame(world: world)), Self.currentVersion(of: data))
    }

    func testStatementsWithoutBuildingsSaveAsBefore() throws {
        // A closed year's statement and balance sheet without buildings
        // write no new keys, so saves before version 22 read and write the
        // same.
        let sheet = BalanceSheet(cash: 5, track: .zero, stations: .zero, rollingStock: .zero, loan: .zero)
        let sheetObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(sheet)) as? [String: Any])
        XCTAssertNil(sheetObject["buildings"])
        XCTAssertEqual(try JSONDecoder().decode(BalanceSheet.self, from: JSONEncoder().encode(sheet)), sheet)
        let summary = FinanceSummary(index: 0, fareRevenue: 1, operatingCost: 0, maintenanceCost: 0, energyCost: 0, staffCost: 0, interestCost: 0)
        let summaryObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(summary)) as? [String: Any])
        XCTAssertNil(summaryObject["propertyRevenue"])
        XCTAssertNil(summaryObject["propertyCost"])
        var withProperty = summary
        withProperty.propertyRevenue = 7
        XCTAssertEqual(try JSONDecoder().decode(FinanceSummary.self, from: JSONEncoder().encode(withProperty)), withProperty)
    }
}
