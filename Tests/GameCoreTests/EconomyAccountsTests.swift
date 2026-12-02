import Foundation
@testable import GameCore
import XCTest

/// G1c (ARCHITECTURE decision 36): fares, the hourly and daily settlements
/// and the ledger, on the line of `BoardingTests`. Every expectation is
/// worked out by hand from the reference's legacy formulas, in cents.
final class EconomyAccountsTests: XCTestCase {
    // Alpha(1,0) Beta(3,0) Gamma(5,0) on a(0,1)–g(6,1), on the track network
    // (Stage F3b, see `TestLine`); line 1 calls at all
    // three, one train of one car. Each leg is 2 links (2048 world units,
    // 32 m), which the line's standard performance plans at 16 s (Stage
    // W2c: √(2 × 2048 × 0.06) = 15.7). A trip sent out at T leaves Alpha
    // at T+0:42 (Stage W2b), is at Beta T+0:58–T+1:58, Gamma T+2:14–T+4:14,
    // Beta T+4:30–T+5:30 and back at Alpha at T+5:46, where its service
    // ends at T+6:28. The line's round trip is 424 s, planned as 8 minutes,
    // so trains leave at 0, 8, 16, 24, … A trip leaves four stops for
    // another (Alpha, Beta, Gamma, Beta) and ends at Alpha.
    private let line = TestLine(tiles: 7)
    private let alpha = StationID(rawValue: 1)
    private let beta = StationID(rawValue: 2)
    private let gamma = StationID(rawValue: 3)
    private let main = LineID(rawValue: 1)
    private let one = TrainID(rawValue: 1)

    private func makeWorld(managed: Bool = true) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        try line.build(in: &world)
        try line.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        try line.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        try line.buildStation(named: "Gamma", beside: 5, at: 0, in: &world)
        try world.createLine(named: "Main", stops: [alpha, beta, gamma])
        try world.setLineServiceWindow(main, to: .allDay)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "T1")
        try world.placeTrain(train.id, at: line.at(1, facingEast: true))
        try world.setTrainMovementRate(train.id, to: 1024)
        try world.assignTrain(train.id, to: main)
        if managed {
            world.setEconomyMode(.management)
        }
        return world
    }

    private func wait(_ world: inout GameWorld, _ count: Int64, at station: StationID, for destination: StationID) throws {
        if world.stationDemand(of: station) == nil {
            try world.setStationDemand(station, to: StationDemand(kind: .office, dailyTrips: 0))
        }
        let index = world.passengers.firstIndex { $0.station == station }!
        world.passengers[index].release(count, to: destination, along: PassengerTrip(line: main, direction: .outbound), at: .zero)
    }

    // MARK: - Free mode

    func testAFreeCompanyKeepsNoAccountsAndSavesAsBefore() throws {
        var world = try makeWorld(managed: false)
        try wait(&world, 3, at: alpha, for: beta)
        let balance = world.economy.balance
        try world.advance(ticks: 1_500)
        XCTAssertEqual(world.economy.balance, balance)
        XCTAssertEqual(world.accounts, CompanyAccounts())
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        XCTAssertNil(json["accounts"])
    }

    // MARK: - Fares

    func testFaresAreFlatOrByStraightLineDistanceWithTheLegacyMinimum() throws {
        var world = try makeWorld()
        XCTAssertEqual(world.tripFare(from: alpha, to: gamma), 1_500, "the editor's flat 5, NT$15")
        XCTAssertNil(world.tripFare(from: alpha, to: alpha))
        XCTAssertNil(world.tripFare(from: alpha, to: StationID(rawValue: 9)))
        try world.setFareRules(.distance(FareRules.standardBands))
        XCTAssertEqual(world.tripFare(from: alpha, to: gamma), 1_100, "64 m is in the first step")
        // Alpha to Gamma is 4096 units: 64 m. A step ending exactly there
        // does not take the trip; one ending a metre later does.
        try world.setFareRules(.distance([
            FareBand(fromMeters: 0, toMeters: 64, fare: 30), FareBand(fromMeters: 64, toMeters: nil, fare: 90),
        ]))
        XCTAssertEqual(world.tripFare(from: alpha, to: gamma), 90)
        XCTAssertEqual(world.tripFare(from: alpha, to: beta), 30)
        try world.setFareRules(.flat(0))
        XCTAssertEqual(world.tripFare(from: alpha, to: beta), 1_500, "a fare of 0 is charged as NT$15")
    }

    /// Stage F3d: a fare measures the straight line between the stations'
    /// points to the unit, not between the 1024-unit tiles once under them.
    /// Two stations the grid put on one tile are as far apart as they stand
    /// (20 m here, which the grid called 0); two a unit apart across a
    /// tile's edge are a unit apart (the grid called it 16 m). The fare's
    /// demand factor reads the same exact fare, and the independent
    /// reference model agrees.
    func testFaresMeasureTheExactDistanceBetweenThePoints() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts)
        )
        var model = ReferenceWorld(width: 8_192, height: 4_096, balance: 1_000_000, costs: testCosts, seconds: 0, speed: .paused)
        let points = [
            ("North-west", PlanPoint(x: 100, y: 100)), ("South-east", PlanPoint(x: 1_000, y: 1_000)),
            ("Last", PlanPoint(x: 1_023, y: 2_000)), ("First", PlanPoint(x: 1_024, y: 2_000)),
        ]
        for (name, point) in points {
            try world.buildStation(named: name, at: point)
            XCTAssertNil(model.buildStation(named: name, at: point))
        }
        let (northWest, southEast, last, first) = (StationID(rawValue: 1), StationID(rawValue: 2), StationID(rawValue: 3), StationID(rawValue: 4))
        world.setEconomyMode(.management)
        model.setEconomyMode(.management)
        // Up to 10 m, 30; beyond, 90.
        let rules = FareRules.distance([FareBand(fromMeters: 0, toMeters: 10, fare: 30), FareBand(fromMeters: 10, toMeters: nil, fare: 90)])
        try world.setFareRules(rules)
        XCTAssertNil(model.setFareRules(rules))

        // 900 east and 900 south: 1272.8 units, 19.9 m.
        XCTAssertEqual(world.squaredDistance(from: northWest, to: southEast), 1_620_000)
        XCTAssertEqual(world.tripFare(from: northWest, to: southEast), 90, "not 30, as the one tile (0, 0) under both made it")
        // One unit, across what was the edge of tiles (0, 1) and (1, 1).
        XCTAssertEqual(world.squaredDistance(from: last, to: first), 1)
        XCTAssertEqual(world.tripFare(from: last, to: first), 30, "not 90, as a whole tile apart made it")
        // A step's end, 10 m = 640 units: 640 away is in the next step.
        try world.buildStation(named: "Ten metres", at: PlanPoint(x: 1_664, y: 2_000))
        XCTAssertNil(model.buildStation(named: "Ten metres", at: PlanPoint(x: 1_664, y: 2_000)))
        try world.buildStation(named: "Just short", at: PlanPoint(x: 1_663, y: 2_000))
        XCTAssertNil(model.buildStation(named: "Just short", at: PlanPoint(x: 1_663, y: 2_000)))
        XCTAssertEqual(world.tripFare(from: first, to: StationID(rawValue: 5)), 90, "640 units: not shorter than 10 m")
        XCTAssertEqual(world.tripFare(from: first, to: StationID(rawValue: 6)), 30, "639 units")
        for origin in 1...6 {
            for destination in 1...6 {
                let (a, b) = (StationID(rawValue: origin), StationID(rawValue: destination))
                XCTAssertEqual(world.tripFare(from: a, to: b)?.amount, model.tripFare(from: origin, to: destination), "\(origin) to \(destination)")
                XCTAssertEqual(world.demandFactor(from: a, to: b), model.demandFactor(from: origin, to: destination), "\(origin) to \(destination)")
            }
        }
        // The demand factor is the exact fare's.
        let ninety = world.demandFactor(from: northWest, to: southEast)
        try world.setFareRules(.flat(90))
        XCTAssertEqual(world.demandFactor(from: northWest, to: southEast), ninety)
        try world.setFareRules(.flat(30))
        XCTAssertNotEqual(world.demandFactor(from: northWest, to: southEast), ninety)
    }

    func testFareRulesAreCheckedAsTheEngineDoes() throws {
        var world = try makeWorld()
        let before = world
        let band = { (from: Int64, to: Int64?, fare: Money) in FareBand(fromMeters: from, toMeters: to, fare: fare) }
        let invalid: [FareRules] = [
            .flat(-1), .flat(FareRules.maximumFare + 1), .distance([]),
            .distance([band(10, nil, 50)]), .distance([band(0, 100, 50)]),
            .distance([band(0, 100, 50), band(150, nil, 60)]), .distance([band(0, nil, 50), band(100, nil, 60)]),
            .distance([band(0, 100, -5), band(100, nil, 60)]), .distance([band(0, 100, 50), band(100, 50, 60), band(50, nil, 70)]),
            .distance(Array(repeating: band(0, 0, 1), count: 64) + [band(0, nil, 1)]),
            .distance([band(0, FareRules.maximumMeters + 1, 50), band(FareRules.maximumMeters + 1, nil, 60)]),
        ]
        for rules in invalid {
            XCTAssertThrowsGameError(try world.setFareRules(rules), .invalidFareRules)
        }
        XCTAssertEqual(world, before)
        try world.setFareRules(.distance([band(0, 0, 10), band(0, nil, 20)]))
        try world.setFareRules(.distance(Array(repeating: band(0, 0, 1), count: 63) + [band(0, nil, 1)]))
    }

    // MARK: - Settlements

    /// Hour 0: trips are sent out at 0, 8, …, 48 (four departures each) and
    /// at 56 (Alpha at 56:42, Beta at 57:58; Gamma at 60:14 is in the next
    /// hour): 30 departures, 30 × 2048 = 61440 world units. Operating
    /// round(225·30 + 126·61440/64000 + 54·3) = round(7032.96) = 7033;
    /// maintenance round(36·3584/64000 + 27·61440/64000 + 24·1) =
    /// round(51.936) = 52 (the route is the line's planned journey out,
    /// from its shortest berth: on the track network the end of Alpha's
    /// platform past b, 512 on, so 3584, not the 4096 of the grid). Three passengers paid 15 each at Alpha at 0.
    /// (Decision 499: the reference's rates times 3, rounded once, so not
    /// three times the 2344 and 17 they were.)
    func testAnHourIsSettledIntoOneRowAtTheTopOfTheNext() throws {
        var world = try makeWorld()
        try wait(&world, 3, at: alpha, for: beta)
        let start = world.economy.balance
        try world.advance(ticks: 60)
        XCTAssertEqual(world.accounts.pending.fareRevenue, 4_500)
        XCTAssertEqual(world.accounts.pending.fareTrips, 3)
        XCTAssertEqual(world.accounts.pending.departures, 30)
        XCTAssertEqual(world.accounts.pending.trainDistance, 30 * 2_048)
        XCTAssertEqual(world.accounts.entries, [])
        XCTAssertEqual(world.economy.balance, start, "nothing is settled within the hour")

        try world.advance(ticks: 1)
        XCTAssertEqual(world.accounts.entries, [LedgerEntry(
            kind: .hourlyNet, time: GameTime(minutes: 60), amount: 4_500 - 703_300 - 5_200,
            breakdown: [
                LedgerLine(item: .fareRevenue, amount: 4_500), LedgerLine(item: .operatingCost, amount: -703_300),
                LedgerLine(item: .maintenanceCost, amount: -5_200),
            ],
            crowding: CrowdingMetrics(crowdedStations: 0, fullTrains: 0, maxWaiting: 0, maxLoad: 0)
        )])
        XCTAssertEqual(world.economy.balance, start + Money(4_500 - 703_300 - 5_200))
        XCTAssertEqual(world.accounts.pending.departures, 1, "Gamma at 60:14 is in the next hour")
        XCTAssertEqual(world.accounts.pending.trainDistance, 2_048)
        XCTAssertEqual(world.accounts.pending.fareRevenue, .zero)
        XCTAssertEqual(world.accounts.openedAt, GameTime(minutes: 60))
    }

    /// The day's end: energy round(660·3584/64000) + 1080·1 = 37 + 1080 =
    /// 1117 (the route is 3584 on the track network, see above); staff
    /// 1860·3 + 1440·1 = 7020. Written at
    /// minute 1439, after the hour.
    func testADayEndsWithEnergyAndStaffAndTheBalanceMayGoBelowZero() throws {
        var world = try makeWorld()
        let start = world.economy.balance
        try world.advance(ticks: 1_441)
        let daily = world.accounts.entries.suffix(2)
        XCTAssertEqual(Array(daily), [
            LedgerEntry(
                kind: .dailyEnergy, time: GameTime(minutes: 1_439), amount: -111_700,
                breakdown: [LedgerLine(item: .routeEnergy, amount: -3_700), LedgerLine(item: .trainEnergy, amount: -108_000)]
            ),
            LedgerEntry(
                kind: .dailyStaff, time: GameTime(minutes: 1_439), amount: -702_000,
                breakdown: [LedgerLine(item: .stationStaff, amount: -558_000), LedgerLine(item: .trainStaff, amount: -144_000)]
            ),
        ])
        XCTAssertEqual(world.accounts.entries.dropLast(2).last?.time, GameTime(minutes: 1_440), "the hour is settled first")
        XCTAssertLessThan(world.economy.balance, .zero)
        XCTAssertEqual(world.economy.balance, start + world.accounts.days.reduce(Money.zero) { $0 + $1.fareRevenue - $1.totalCost })
        XCTAssertEqual(world.accounts.days.map(\.day), [0], "the hour settled at midnight is the ended day's")
        let report = world.financeReport(.day)
        XCTAssertEqual(report.current.index, 1)
        XCTAssertEqual(report.previous.energyCost, 111_700)
        XCTAssertEqual(report.previous.staffCost, 702_000)
    }

    /// A batch is the same as single steps, settlements included.
    func testSettlingInOneCallOrStepByStepIsTheSame() throws {
        var world = try makeWorld()
        try wait(&world, 30, at: alpha, for: gamma)
        try world.setStationDemand(beta, to: StationDemand(kind: .residential, dailyTrips: 50_000))
        try world.setStationDemand(gamma, to: StationDemand(kind: .office, dailyTrips: 50_000))
        var stepped = world
        try world.advance(ticks: 3_000)
        for _ in 0..<3_000 {
            try stepped.advance(ticks: 1)
        }
        XCTAssertEqual(world, stepped)
        XCTAssertGreaterThan(world.accounts.days.count, 1)
    }

    /// A world where nothing moves still settles every hour and day, though
    /// `advance` skips its idle minutes.
    func testAQuietWorldStillSettlesEveryHour() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: GameClock(speed: .normal)
        )
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        try world.createLine(named: "Main", stops: [alpha, beta, gamma])
        world.setEconomyMode(.management)
        let balance = world.economy.balance
        try world.advance(ticks: 1_441)
        // 24 hours of 54 × 3 stations, then a day's staff of 1860 × 3.
        XCTAssertEqual(world.accounts.entries.map(\.kind), Array(repeating: .hourlyNet, count: 24) + [.dailyStaff])
        XCTAssertEqual(world.economy.balance, balance - Money(24 * 16_200 + 558_000))
    }

    /// A station two lines call at is staffed and run for each of them, as
    /// the reference counts each line's stations (`metroEconomyFixedAssets`);
    /// a line calling twice at one station counts it once.
    func testAStationOfTwoLinesCountsForEach() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: GameClock(speed: .normal)
        )
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        try world.createLine(named: "Main", stops: [alpha, beta, alpha])
        try world.createLine(named: "Branch", stops: [beta, gamma])
        world.setEconomyMode(.management)
        let balance = world.economy.balance
        try world.advance(ticks: 1_441)
        // Main has 2 stations and Branch 2: 4, so 24 hours of 54 × 4, then
        // a day's staff of 1860 × 4.
        XCTAssertEqual(world.economy.balance, balance - Money(24 * 21_600 + 744_000))
    }

    /// The year report's previous year stays whole through the next year:
    /// two years of days are kept.
    func testTheYearReportKeepsTheWholePreviousYear() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: GameClock(speed: .normal)
        )
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        try world.createLine(named: "Main", stops: [alpha, beta, gamma])
        world.setEconomyMode(.management)
        // To the last minute of day 729, 31 December 2027, the end of the
        // second year.
        try world.advance(ticks: 730 * 1_440 - 1)
        XCTAssertEqual(world.accounts.days.count, 730)
        let year = world.financeReport(.year)
        XCTAssertEqual(year.current.index, 1)
        // A day: 24 hours of 54 × 3 stations, and staff of 1860 × 3.
        XCTAssertEqual(year.previous.operatingCost, Money(365 * 24 * 16_200))
        XCTAssertEqual(year.previous.staffCost, Money(365 * 558_000))
        XCTAssertEqual(year.current.staffCost, Money(364 * 558_000), "day 729 has not ended")
        // Midnight's rows still belong to day 729; day 730's first hour is
        // settled at 01:00. Two whole years of days are kept (a leap year
        // and the year after it), so day 0 stays.
        try world.advance(ticks: 2)
        XCTAssertEqual(world.accounts.days.first?.day, 0)
        try world.advance(ticks: 60)
        XCTAssertEqual(world.accounts.days.count, 731)
        XCTAssertEqual(world.accounts.days.first?.day, 0)
        let next = world.financeReport(.year)
        XCTAssertEqual(next.current.index, 2)
        XCTAssertEqual(next.previous.staffCost, Money(365 * 558_000), "the second year, whole")
    }

    // MARK: - Demand

    func testFaresChangeDemandOnlyOnceTheyAreSet() throws {
        var world = try makeWorld()
        try world.setStationDemand(alpha, to: StationDemand(kind: .residential, dailyTrips: 1_000))
        try world.setStationDemand(beta, to: StationDemand(kind: .office, dailyTrips: 1_000))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_000, "never set: no effect")
        try world.setFareRules(.flat(225))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_000, "at the baseline")
        try world.setFareRules(.flat(0))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_000, "a free trip is taken as the baseline")
        try world.setFareRules(.flat(1))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_079, "the cheapest fare: 1080 to 1076 at 4 thousandths of the baseline")
        try world.setFareRules(.flat(450))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 487, "twice the baseline")
        world.setEconomyMode(.free)
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_000, "a free company")
    }

    /// A city's own baseline moves the whole curve (the reference's
    /// `metroFareDemandBaselineForCity`): at a baseline of 5, a fare of 5
    /// keeps the whole demand and twice it keeps 487 thousandths; the
    /// editor's distance steps scale with it.
    func testACityBaselineMovesTheDemandCurve() throws {
        var world = try makeWorld()
        try world.setStationDemand(alpha, to: StationDemand(kind: .residential, dailyTrips: 1_000))
        try world.setStationDemand(beta, to: StationDemand(kind: .office, dailyTrips: 1_000))
        XCTAssertEqual(world.accounts.fareBaseline, 225, "the reference's default city")
        try world.setFareBaseline(500)
        try world.setFareRules(.flat(500))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_000, "at the baseline")
        try world.setFareRules(.flat(1_000))
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 487, "twice the baseline")
        try world.setFareRules(.flat(75))
        // 0.15 of the baseline: 1080 to 1076 at 150 of 1000 thousandths in
        // the table's steps of 50, so 1068.
        XCTAssertEqual(world.dailyDemand(from: alpha, to: beta), 1_068)

        let before = world
        XCTAssertThrowsError(try world.setFareBaseline(0)) { XCTAssertEqual($0 as? GameError, .invalidFareRules) }
        XCTAssertThrowsError(try world.setFareBaseline(FareRules.maximumFare + Money(1))) { XCTAssertEqual($0 as? GameError, .invalidFareRules) }
        XCTAssertEqual(world, before, "a refused baseline changes nothing")

        XCTAssertEqual(FareRules.standardBands(for: FareRules.standardFare), FareRules.standardBands)
        XCTAssertEqual(FareRules.standardBands(for: 4_500).map(\.fare), [3_300, 4_200, 5_100, 6_000, 7_200], "NT$11 to 24 times 45 / 15, to the dollar")
        XCTAssertEqual(FareRules.standardBands(for: 1_000).map(\.fare), [700, 900, 1_100, 1_300, 1_600], "times 10 / 15, to the nearest dollar")
        XCTAssertEqual(FareRules.standardBands(for: 1).map(\.fare), [100, 100, 100, 100, 100], "never below NT$1")
        XCTAssertEqual(FareRules.standardBands(for: 4_500).map(\.toMeters), FareRules.standardBands.map(\.toMeters))
    }

    func testTheDemandTableIsTheReferencesFormula() {
        func reference(_ ratio: Double) -> Double {
            var value: Double
            if ratio <= 1 {
                value = min(1.12, 1 + (1 - ratio) * 0.08)
            } else {
                value = exp(-0.72 * pow(ratio - 1, 1.35))
                if ratio >= 4 { value *= exp(-(ratio - 4) * 0.85) }
            }
            return max(0.01, min(1.12, value))
        }
        for (index, entry) in FareRules.demandTable.enumerated() {
            XCTAssertEqual(entry, Int64((reference(Double(index) / 20) * 1_000 + 0.5).rounded(.down)), "ratio \(Double(index) / 20)")
        }
        for cents in Int64(1)...3_000 {
            let ratio = Double(cents) / 225
            XCTAssertLessThanOrEqual(abs(Double(FareRules.demandFactor(fare: Money(cents))) - reference(ratio) * 1_000), 2.5, "fare \(cents)")
        }
        XCTAssertEqual(FareRules.demandFactor(fare: 0), 1_000, "taken as the baseline, as the reference's caller does")
        XCTAssertEqual(FareRules.demandFactor(fare: 100_000), 10)
    }

    // MARK: - Saving

    /// The largest fare the commands take, with as many boarders an hour
    /// as a busy line has, stays within what a save may hold: the hour's
    /// accrued fares and counts stop at their bound, so the game still
    /// loads.
    func testAnHourAtTheLargestFareStillLoads() throws {
        var world = try makeWorld()
        try world.setFareBaseline(FareRules.maximumFare)
        try world.setFareRules(.flat(FareRules.maximumFare))
        world.chargeFares(1_100, from: alpha, to: gamma)
        world.chargeFares(1_100, from: alpha, to: gamma)
        XCTAssertEqual(world.accounts.pending.fareRevenue.amount, GameWorld.maximumHourly / 100 * 100)
        XCTAssertNil(world.accountsProblem())
        XCTAssertNoThrow(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))))
    }

    func testAccountsRoundTripAndBrokenOnesAreRejected() throws {
        var world = try makeWorld()
        try wait(&world, 3, at: alpha, for: beta)
        try world.setFareRules(.distance(FareRules.standardBands))
        try world.advance(ticks: 1_500)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(world), as: UTF8.self).contains("fareBaseline"), "the default city's is not written")
        try world.setFareBaseline(500)
        let data = try JSONEncoder().encode(world)
        XCTAssertEqual(try JSONDecoder().decode(GameWorld.self, from: data), world)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        func broken(_ change: (inout [String: Any]) -> Void) -> Data {
            var copy = json
            var accounts = copy["accounts"] as! [String: Any]
            change(&accounts)
            copy["accounts"] = accounts
            return try! JSONSerialization.data(withJSONObject: copy)
        }
        let cases: [String: Data] = [
            "unknown mode": broken { $0["mode"] = "sandbox" },
            "bad rules": broken { $0["fareRules"] = ["mode": "flat", "fare": -1] },
            "null rules": broken { $0["fareRules"] = NSNull() },
            "a free baseline": broken { $0["fareBaseline"] = 0 },
            "a baseline dearer than any fare": broken { $0["fareBaseline"] = FareRules.maximumFare.amount + 1 },
            "negative accrual": broken {
                var pending = $0["pending"] as! [String: Any]
                pending["departures"] = -1
                $0["pending"] = pending
            },
            "a row after now": broken {
                var entries = $0["entries"] as! [[String: Any]]
                entries[0]["time"] = 99_999
                $0["entries"] = entries
            },
            "days twice": broken {
                var days = $0["days"] as! [Any]
                days.append(days[0])
                $0["days"] = days
            },
            "a day after today": broken {
                var days = $0["days"] as! [[String: Any]]
                var later = days[days.count - 1]
                later["day"] = 99_999
                days.append(later)
                $0["days"] = days
            },
            "fares not in whole dollars": broken {
                var pending = $0["pending"] as! [String: Any]
                pending["fareRevenue"] = 150
                $0["pending"] = pending
            },
            "departures beyond any hour": broken {
                var pending = $0["pending"] as! [String: Any]
                pending["departures"] = Int64(1) << 31
                $0["pending"] = pending
            },
            "a row that does not add up": broken {
                var entries = $0["entries"] as! [[String: Any]]
                entries[0]["amount"] = (entries[0]["amount"] as! Int64) + 100
                $0["entries"] = entries
            },
            "a row without its items": broken {
                var entries = $0["entries"] as! [[String: Any]]
                entries[0]["breakdown"] = [Any]()
                entries[0]["amount"] = 0
                $0["entries"] = entries
            },
            "crowding on a daily row": broken {
                var entries = $0["entries"] as! [[String: Any]]
                let index = entries.firstIndex { $0["kind"] as? String == "dailyStaff" }!
                entries[index]["crowding"] = ["crowdedStations": 0, "fullTrains": 0, "maxWaiting": 0, "maxLoad": 0]
                $0["entries"] = entries
            },
        ]
        var unbalanced = json
        var economy = unbalanced["economy"] as! [String: Any]
        economy["balance"] = Int64.min
        unbalanced["economy"] = economy
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: try JSONSerialization.data(withJSONObject: unbalanced)), "balance")
        for (name, data) in cases {
            XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: data), name)
        }
    }

    /// The company's daily costs count every train its lines are set to
    /// run (decision 36), so a count beyond any line, which would overflow
    /// them at the next midnight, is refused by the command and in a save.
    func testATrainCountBeyondAnyLineIsRefused() throws {
        var world = try makeWorld()
        let before = world
        let huge = TrainsInService(peak: 1_000_000_000_000, offPeak: 1, low: 1)
        XCTAssertThrowsGameError(try world.setLineTrainsInService(main, to: huge), .invalidTrainsInService)
        XCTAssertEqual(world, before)
        let most = TrainsInService(peak: TrainsInService.maximum, offPeak: 1, low: 1)
        try world.setLineTrainsInService(main, to: most)
        XCTAssertEqual(world.line(id: main)?.trainsInService, most)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any])
        var lines = try XCTUnwrap(json["lines"] as? [[String: Any]])
        lines[0]["trainsInService"] = ["peak": 1_000_000_000_000, "offPeak": 1, "low": 1]
        json["lines"] = lines
        XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    /// A day's property rent and costs are held to the same bound as its
    /// other amounts: past it, the day's profit (fares + rent − costs), the
    /// finance report and the next midnight's tax would overflow and stop
    /// the game, so a save carrying one is refused instead.
    func testADaysPropertyAmountsBeyondTheBoundAreRefused() throws {
        var world = try makeWorld()
        try wait(&world, 3, at: alpha, for: beta)
        try world.advance(ticks: 1_500)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        for key in ["propertyRevenue", "propertyCost"] {
            var copy = json
            var accounts = try XCTUnwrap(copy["accounts"] as? [String: Any])
            var days = try XCTUnwrap(accounts["days"] as? [[String: Any]])
            days[days.count - 1][key] = Int64.max - 10
            accounts["days"] = days
            copy["accounts"] = accounts
            XCTAssertThrowsError(try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: copy)), key)
        }
    }
}
