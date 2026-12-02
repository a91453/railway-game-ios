import Foundation
@testable import GameCore
import XCTest

/// Decision 1104: the company's venues (a morning market, an office tower,
/// a leisure farm, a theatre and a sports arena) bring riders at hours of
/// their own, and the riders who reach one are its customers that night.
/// Every expectation is worked out by hand from the rules.
final class VenuesTests: XCTestCase {
    private let home = StationID(rawValue: 1), foot = StationID(rawValue: 2)
    /// Within 800 m of Foot, as `CivicRidersTests`' school.
    private let site = PlanPoint(x: 31_000, y: 26_768)

    /// `CivicRidersTests`' world: Home and Foot with a train in a managed
    /// company with cash, no city and no tourism; Home's 10,000 trips a
    /// day are the riders' weight, Foot draws no trips of its own.
    private func world() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 65_536), economy: fixtureEconomy(balance: 1_000_000_000_000, costs: testCosts))
        world.setEconomyMode(.management)
        try world.buildStation(named: "Home", at: PlanPoint(x: 10_000, y: 32_768))
        try world.buildStation(named: "Foot", at: PlanPoint(x: 30_000, y: 32_768))
        let line = try world.createLine(named: "Main", stops: [home, foot]).id
        try world.assignTrain(try world.purchaseTrain(named: "T").id, to: line)
        try world.setStationDemand(home, to: StationDemand(kind: .residential, dailyTrips: 10_000))
        try world.setStationDemand(foot, to: StationDemand(kind: .civic, dailyTrips: 0))
        return world
    }

    private let venues: [PlacedBuildingKind] = [.morningMarket, .officeTower, .leisureFarm, .theatre, .sportsArena]

    // MARK: - The kinds

    func testTheKindsAreSubsidiariesThatHoldNoOne() {
        XCTAssertEqual(PlacedBuildingKind.allCases.filter(\.isVenue), venues)
        for kind in venues {
            XCTAssertTrue(kind.isSubsidiary, "\(kind)")
            XCTAssertTrue(kind.bringsRiders, "\(kind)")
            XCTAssertFalse(kind.isSight, "\(kind): no tourist's sight")
            XCTAssertEqual(kind.capacity, BuildingCapacity(residents: 0, jobs: 0), "\(kind)")
            XCTAssertEqual(kind.looks, 1, "\(kind)")
            XCTAssertFalse(kind.standsOnShore, "\(kind)")
        }
        XCTAssertEqual(venues.map(\.side), [2_048, 2_048, 3_072, 2_048, 3_072])
        XCTAssertEqual(venues.map(\.floors), [1, 12, 1, 3, 3])
        XCTAssertEqual(venues.map(\.use), [.commercial, .office, .agricultural, .leisure, .leisure])
        // Each hour's shares fill the day it says.
        for kind in venues {
            XCTAssertEqual(VenueRules.outbound(kind).count, 24, "\(kind)")
            XCTAssertEqual(VenueRules.back(kind).count, 24, "\(kind)")
            XCTAssertGreaterThan(VenueRules.outbound(kind).reduce(0, +), 0, "\(kind)")
            XCTAssertGreaterThan(VenueRules.back(kind).reduce(0, +), 0, "\(kind)")
        }
    }

    func testEachKindsBusiestHourIsItsOwn() {
        func busiest(_ hours: [Int64]) -> Int { hours.indices.max { hours[$0] < hours[$1] }! }
        XCTAssertEqual(venues.map { busiest(VenueRules.outbound($0)) }, [6, 8, 10, 19, 18])
        XCTAssertEqual(venues.map { busiest(VenueRules.back($0)) }, [8, 18, 16, 22, 21])
    }

    func testTheDaysEachKindIsOpen() throws {
        let world = try world()
        // Day 0 is a Monday, day 4 a Friday, day 5 a Saturday, day 6 a Sunday.
        func expected(_ kind: PlacedBuildingKind, _ day: Int64) -> Int64 { world.civicRidersExpected(kind, at: site, onDay: day) }
        XCTAssertEqual([0, 1, 5, 6].map { expected(.morningMarket, $0) }, [0, 240, 312, 312], "shut on Monday, 1.3 times at the weekend")
        XCTAssertEqual([0, 4, 5, 6].map { expected(.officeTower, $0) }, [360, 360, 54, 0], "a few on Saturday, none on Sunday")
        XCTAssertEqual([0, 3, 4, 5].map { expected(.theatre, $0) }, [0, 240, 312, 312], "dark on Monday, fuller Friday and Saturday")
        XCTAssertEqual([0, 3, 4, 5, 6].map { expected(.sportsArena, $0) }, [38, 38, 480, 480, 480], "game days Friday to Sunday")
        let weekday = Tourism.dayFactor(weekday: 1, holiday: false), sunday = Tourism.dayFactor(weekday: 0, holiday: false)
        XCTAssertGreaterThan(sunday, weekday)
        XCTAssertEqual(VenueRules.dayFactor(.leisureFarm, weekday: 0, holiday: false, weather: .clear), sunday)
        XCTAssertEqual(VenueRules.dayFactor(.leisureFarm, weekday: 0, holiday: false, weather: .rain), sunday * 700 / 1_000)
        XCTAssertEqual(VenueRules.dayFactor(.leisureFarm, weekday: 0, holiday: false, weather: .thunderstorm), sunday * 400 / 1_000)
        // A holiday opens the market and the theatre on a Monday, and shuts the office tower.
        XCTAssertEqual(VenueRules.dayFactor(.morningMarket, weekday: 1, holiday: true, weather: .clear), 1_300)
        XCTAssertEqual(VenueRules.dayFactor(.theatre, weekday: 1, holiday: true, weather: .clear), 1_300)
        XCTAssertEqual(VenueRules.dayFactor(.officeTower, weekday: 2, holiday: true, weather: .clear), 0)
        XCTAssertEqual(VenueRules.dayFactor(.sportsArena, weekday: 2, holiday: true, weather: .clear), 1_000)
    }

    // MARK: - The riders

    func testAnOfficeTowersWorkersComeInTheMorningAndGoHomeLate() throws {
        var world = try world()
        try world.placeBuilding(.officeTower, at: site)
        // 10,000 trips at Home, one worker for 40: 250, fewer than 360.
        XCTAssertEqual(world.civicRiders(at: foot), [CivicRiders(kind: .officeTower, riders: 250)])
        let there = world.hourlyDemand(from: home, to: foot)
        // 250 shared 2 : 5 : 3 over 7, 8 and 9 o'clock.
        XCTAssertEqual(Array(there[7...9]), [50, 125, 75])
        XCTAssertEqual(there.reduce(0, +), 250)
        // Home 2 : 4 : 3 : 1 over 17 to 20 o'clock.
        let back = world.hourlyDemand(from: foot, to: home)
        XCTAssertEqual(Array(back[17...20]), [50, 100, 75, 25])
        XCTAssertEqual(back.reduce(0, +), 250)
    }

    func testAnArenasCrowdLeavesAtOnce() throws {
        var world = try world()
        try world.placeBuilding(.sportsArena, at: site)
        // A Monday: 38 at its gym, fewer than the 500 Home could send.
        XCTAssertEqual(world.civicRiders(at: foot), [CivicRiders(kind: .sportsArena, riders: 38)])
        // A Friday, a game: 480, fewer than the 500 Home could send (one fan for 20 residents).
        var flows = TouristFlows()
        let arrivals = world.addCivicFlows(onDay: 4, to: &flows) { _, _ in true }
        XCTAssertEqual(arrivals.values.first, 480)
        // 480 shared 1 : 7 : 2 over 20, 21 and 22 o'clock: 336 in the hour the game ends.
        XCTAssertEqual(Array(flows.hourly(from: foot, to: home)[20...22]), [48, 336, 96])
    }

    func testAShutVenueBringsNoOne() throws {
        var world = try world()
        try world.placeBuilding(.theatre, at: site)
        try world.placeBuilding(.morningMarket, at: PlanPoint(x: 26_000, y: 26_768))
        XCTAssertEqual(world.civicRiders(at: foot), [], "both shut on a Monday")
        XCTAssertEqual(world.dailyDemand(from: home, to: foot), 0)
    }

    func testAMarketsShoppersComeAtDawn() throws {
        var world = try world()
        try world.placeBuilding(.morningMarket, at: site)
        var flows = TouristFlows()
        // A Tuesday: 240 of the 250 Home could send, 2 : 4 : 3 : 1 over 5 to 8.
        XCTAssertEqual(world.addCivicFlows(onDay: 1, to: &flows) { _, _ in true }.values.first, 240)
        XCTAssertEqual(Array(flows.hourly(from: home, to: foot)[5...8]), [48, 96, 72, 24])
    }

    // MARK: - The customers

    func testTheRidersAreTonightsCustomers() throws {
        var world = try world()
        let tower = try world.placeBuilding(.officeTower, at: site)
        world.setSpeed(.normal)
        try world.advance(ticks: 1_442)
        let counted = try XCTUnwrap(world.placedBuilding(id: tower.id))
        XCTAssertEqual(counted.visitors, 250, "Monday's workers")
        XCTAssertEqual(world.subsidiaryCustomers(of: counted, onDay: 0), 250)
        // NT$25 each, 40 % of it the running costs, and the day's staff.
        let staff = (counted.cost.amount * SubsidiaryRules.staffBasisPoints + 9_999) / 10_000
        XCTAssertEqual(counted.books.totalSales, Money(250 * 2_500))
        XCTAssertEqual(counted.books.totalCost, Money(250 * 2_500 * 40 / 100 + staff))
        XCTAssertEqual(world.subsidiaryDay(of: counted, onDay: 0).sales, Money(250 * 2_500))
    }

    func testAVenueSoldTakesItsCustomersWithIt() throws {
        var world = try world()
        let farm = try world.placeBuilding(.leisureFarm, at: site)
        XCTAssertFalse(world.civicRiders(at: foot).isEmpty)
        try world.sellPlacedBuilding(farm.id)
        XCTAssertEqual(world.civicRiders(at: foot), [])
        XCTAssertEqual(world.dailyDemand(from: home, to: foot), 0)
    }

    func testAVenueBuiltMidDayRunsAsIfLoaded() throws {
        var world = try world()
        world.setSpeed(.normal)
        try world.advance(ticks: 300)
        try world.placeBuilding(.sportsArena, at: site)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
        try world.advance(ticks: 1_500)
        try loaded.advance(ticks: 1_500)
        XCTAssertEqual(world, loaded)
    }

    // MARK: - Saves

    func testAVenuesCountIsChecked() throws {
        var world = try world()
        try world.placeBuilding(.theatre, at: site)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedGame(world: world))) as? [String: Any])
        var saved = try XCTUnwrap(object["world"] as? [String: Any])
        var buildings = try XCTUnwrap(saved["placedBuildings"] as? [[String: Any]])
        buildings[0]["visitors"] = -1
        saved["placedBuildings"] = buildings
        object["world"] = saved
        XCTAssertThrowsError(try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: object)))
    }

    /// The fixture: each of the five venues beside Foot, run a day and a
    /// little at the normal speed, so each has counted its Monday.
    func testTheVersion118SaveKeepsItsVenues() throws {
        var world = try world()
        let sites = [PlanPoint(x: 31_000, y: 26_768), PlanPoint(x: 26_000, y: 26_768), PlanPoint(x: 36_000, y: 26_768),
                     PlanPoint(x: 26_000, y: 38_768), PlanPoint(x: 31_000, y: 38_768)]
        for (kind, point) in zip(venues, sites) { try world.placeBuilding(kind, at: point) }
        world.setSpeed(.normal)
        try world.advance(ticks: 1_442)

        // The file is version 118's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v118-venues.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["VENUES_SAVE_NEW"] != nil, SavedGame.currentVersion == 118 {
            try encoder.encode(SavedGame(world: world)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 118"), "the fixture is a version 118 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded.placedBuildings.map(\.kind), venues)
        // Monday: the market and the theatre shut, the office tower's 250,
        // the arena's 38 at its gym, the farm's weekday visitors.
        let counts = loaded.placedBuildings.map(\.visitors)
        XCTAssertEqual(counts[0], 0)
        XCTAssertEqual(counts[1], 250)
        XCTAssertGreaterThan(counts[2], 0)
        XCTAssertEqual(counts[3], 0)
        XCTAssertEqual(counts[4], 38)
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(try encoder.encode(SavedGame(world: loaded)), try encoder.encode(SavedGame(world: world)))
    }
}
