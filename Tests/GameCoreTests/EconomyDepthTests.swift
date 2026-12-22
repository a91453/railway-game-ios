import Foundation
@testable import GameCore
import XCTest

/// The deeper economy (decision 1802): climbing, punctuality, express cargo
/// and the government's contracts, all behind ``GameWorld/economyDepth``.
///
/// Expected values are worked out by hand from the rules and written out,
/// never taken from a previous run.
final class EconomyDepthTests: XCTestCase {
    private let low = StationID(rawValue: 1)
    private let high = StationID(rawValue: 2)
    private let main = LineID(rawValue: 1)
    private let y: Int64 = 100_000

    /// Low and High 80,000 units (1,250 m) apart on three straight edges:
    /// 8,192 level at 0 with Low's platform, 64,000 climbing `rise` (1,280,
    /// 20 m, at 20 in 1,000), and 8,192 level at the top with High's
    /// platform. A managed company with line accounts, one line between them
    /// all day with a train of `cars` cars at Low, and the deeper economy on
    /// (seed 7). As a `freight` line it has a yard at each end and a
    /// factory of 40,000 jobs by Low (833 t of goods an hour).
    private func world(depth: Bool = true, rise: Int64 = 1_280, freight: Bool = false, cars: Int = 4, minute: Int64 = 0,
                       multiplier: Int64 = 1, mode: EconomyMode = .management) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_000, height: 200_000),
            economy: fixtureEconomy(balance: 1_000_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: minute), speed: .normal)
        )
        let places: [(x: Int64, z: Int64)] = [(20_000, 0), (28_192, 0), (92_192, rise), (100_384, rise)]
        let nodes = try places.map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x, y: y, z: $0.z)) }
        for (index, (from, to)) in zip(nodes, nodes.dropFirst()).enumerated() {
            try world.buildTrackEdge(from: from, to: to, structure: rise > 0 && index > 0 ? .elevated : .surface)
        }
        try world.buildStation(named: "Low", at: PlanPoint(x: 20_000, y: y))
        try world.buildStation(named: "High", at: PlanPoint(x: 100_000, y: y))
        try world.addTrackPlatform(low, on: .edge(1), from: 0, to: 8_192)
        try world.addTrackPlatform(high, on: .edge(3), from: 0, to: 8_192)
        world.setEconomyMode(mode)
        world.setLineAccounts(true)
        try world.createLine(named: "Hill", stops: [low, high])
        try world.setLineServiceWindow(main, to: .allDay)
        if freight {
            try world.setLand([LandCell(row: 24, column: 4, use: .industrial, residents: 0, jobs: 40_000)])
            world.enableFreight()
            for station in [low, high] { try world.buildFreightFacility(at: station) }
            try world.setLineFreight(main, to: true)
        }
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        try addTrain(cars: cars, in: &world)
        if depth { world.setEconomyDepth(true, seed: 7, regionMultiplier: multiplier) }
        return world
    }

    @discardableResult
    private func addTrain(cars: Int = 1, type: TrainType? = nil, in world: inout GameWorld) throws -> TrainID {
        let id = try world.purchaseTrain(named: "T\(world.trains.count + 1)").id
        try world.setTrainType(id, to: type)
        if cars > 1 { try world.setTrainCars(id, to: cars) }
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 8_192))
        try world.setTrainMovementRate(id, to: 1_024)
        try world.assignTrain(id, to: main)
        return id
    }

    private func rows(_ kind: LedgerEntry.Kind, in world: GameWorld) -> [LedgerEntry] {
        world.accounts.entries.filter { $0.kind == kind }
    }

    private func reloaded(_ world: GameWorld) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
    }

    /// A contract in hand, taken on `day`, put straight into the world.
    private func hand(_ world: inout GameWorld, _ kind: GovernmentContractKind, airport: Int? = nil,
                      reward: Money = Money(900_000_000), day: Int64 = 0) {
        var contract = GovernmentContract(
            id: world.economyDepthState!.nextID, kind: kind, line: airport == nil ? main : nil, airport: airport, reward: reward, offeredDay: day
        )
        contract.acceptedAt = GameTime(minutes: day * 1_440)
        world.economyDepthState!.active.append(contract)
        world.economyDepthState!.nextID += 1
    }

    // MARK: - Climbing

    /// 10 × climb × 1,000 ÷ distance, rounded down, at most 500.
    func testAClimbAddsTenMetresOfWayForEachMetre() {
        func permille(_ metres: Int64, over kilometres100: Int64) -> Int64 {
            EconomyDepthRules.climbPermille(climb: metres * 64, distance: kilometres100 * 640)
        }
        XCTAssertEqual(permille(1_373, over: 2_606), 500, "Chiayi to Fenqihu: 526.8, at the cap")
        XCTAssertEqual(permille(2_186, over: 3_720), 500, "Chiayi to Alishan: 587.6, at the cap")
        XCTAssertEqual(permille(455, over: 4_008), 113, "Kumamoto to Aso: 113.5")
        XCTAssertEqual(permille(27, over: 3_957), 6, "Osaka to Kyoto: 6.8")
        XCTAssertEqual(permille(0, over: 2_308), 0)
        XCTAssertEqual(permille(-455, over: 4_008), 0, "downhill adds nothing")
        XCTAssertEqual(EconomyDepthRules.climbPermille(climb: 64, distance: 0), 0)
        XCTAssertEqual(EconomyDepthRules.climbPermille(climb: .max, distance: 1), 500, "nothing overflows")
        XCTAssertEqual(EconomyDepthRules.billedDistance(80_000, climbPermille: 160), 92_800)
    }

    /// 1,280 units over 80,000: 10 × 1,280 × 1,000 ÷ 80,000 = 160.
    func testTheClimbIsBetweenThePlatformsRails() throws {
        var world = try world()
        XCTAssertEqual(world.platformRailHeight(of: low), 0)
        XCTAssertEqual(world.platformRailHeight(of: high), 1_280)
        XCTAssertEqual(world.climbPermille(from: low, to: high), 160)
        XCTAssertEqual(world.climbPermille(from: high, to: low), 0)
        XCTAssertEqual(world.climbPermille(from: low, to: low), 0)
        XCTAssertEqual(try self.world(depth: false).climbPermille(from: low, to: high), 0, "off, nothing climbs")
        // Another platform of High on a level elevated track at height 640:
        // the lowest platform counts.
        let midA = try world.buildTrackNode(at: WorldCoordinate(x: 92_192, y: y + 1_024, z: 640))
        let midB = try world.buildTrackNode(at: WorldCoordinate(x: 100_384, y: y + 1_024, z: 640))
        let midEdge = try world.buildTrackEdge(from: midA, to: midB, structure: .elevated)
        try world.addTrackPlatform(high, on: midEdge, from: 0, to: 8_192)
        XCTAssertEqual(world.platformRailHeight(of: high), 640)
        XCTAssertEqual(world.climbPermille(from: low, to: high), 80)
        // A station with no platform has no rails to measure.
        let bare = try world.buildStation(named: "Bare", at: PlanPoint(x: 60_000, y: y)).id
        XCTAssertNil(world.platformRailHeight(of: bare))
        XCTAssertEqual(world.climbPermille(from: low, to: bare), 0)
    }

    /// 100 riders at NT$15: 150,000 cents down, 174,000 up, and at a fare
    /// class of 2,000, 348,000.
    func testAFareUphillIsDearer() throws {
        var world = try world()
        XCTAssertEqual(world.chargeFares(100, from: high, to: low), Money(150_000))
        XCTAssertEqual(world.chargeFares(100, from: low, to: high), Money(174_000))
        XCTAssertEqual(world.chargeFares(100, from: low, to: high, fareClass: 2_000), Money(348_000))
        var off = try self.world(depth: false)
        XCTAssertEqual(off.chargeFares(100, from: low, to: high), Money(150_000))
        // It moves no demand.
        world.accounts.fareRules = .standard
        off.accounts.fareRules = .standard
        XCTAssertNotNil(world.demandFactor(from: low, to: high))
        XCTAssertEqual(world.demandFactor(from: low, to: high), off.demandFactor(from: low, to: high))
    }

    /// A train of 160 t over 1,250 m is NT$3,000; uphill it pays for 1,450 m,
    /// NT$3,480. Ten full loads of 160 t pay ten times each.
    func testFreightUphillPaysForALongerWay() throws {
        var world = try world(freight: true)
        try world.setLand([])
        world.freight!.facilities[0].stock = 1_600
        world.freight!.produced = 1_600
        try world.advance(ticks: 2 * 60 + 1)
        let state = try XCTUnwrap(world.freight)
        XCTAssertEqual(state.delivered, 1_600)
        let paid = rows(.hourlyFreight, in: world).reduce(Int64(0)) { $0 + $1.amount.amount } + state.pendingRevenue.amount
        XCTAssertEqual(paid, 10 * 348_000)
        var off = try self.world(depth: false, freight: true)
        try off.setLand([])
        off.freight!.facilities[0].stock = 1_600
        off.freight!.produced = 1_600
        try off.advance(ticks: 2 * 60 + 1)
        XCTAssertEqual(off.freight?.delivered, state.delivered, "the trains run alike")
        let plain = rows(.hourlyFreight, in: off).reduce(Int64(0)) { $0 + $1.amount.amount } + off.freight!.pendingRevenue.amount
        XCTAssertEqual(plain, 10 * 300_000)
    }

    // MARK: - Express cargo

    /// The table and what lies between its rows are within 2 thousandths of
    /// `334 + 666 ÷ (1 + e^(6(r − 1.5)))`, never rise and never pass its
    /// ends.
    func testTheTimeTableIsTheLogisticCurve() {
        XCTAssertEqual(ExpressCargo.timeTable.count, 61)
        for (row, value) in ExpressCargo.timeTable.enumerated() {
            let exact = 334 + 666 / (1 + exp(6 * (Double(row) * 0.05 - 1.5)))
            XCTAssertLessThanOrEqual(abs(Double(value) - exact), 0.5, "row \(row)")
        }
        var last: Int64 = 1_000
        for ratio in Int64(0)...4_000 {
            let value = ExpressCargo.timePermille(ratio: ratio)
            let exact = 334 + 666 / (1 + exp(6 * (Double(ratio) / 1_000 - 1.5)))
            XCTAssertLessThanOrEqual(abs(Double(value) - exact), 2, "ratio \(ratio)")
            XCTAssertLessThanOrEqual(value, last)
            last = value
        }
        for (ratio, value) in [(0, 1_000), (500, 998), (750, 993), (1_000, 968), (1_250, 879), (1_500, 667), (1_750, 455), (2_000, 366), (2_500, 336), (3_000, 334), (9_000, 334)] as [(Int64, Int64)] {
            XCTAssertEqual(ExpressCargo.timePermille(ratio: ratio), value, "ratio \(ratio)")
        }
    }

    /// 40 km is promised in half an hour and one hour. A ton of goods pays
    /// NT$600 for it; express three times that on time, 0.968 of it at the
    /// time promised, and never less than goods.
    func testExpressPaysByItsTimeOnBoard() {
        let far = 40_000 * WorldCoordinate.unitsPerMetre
        XCTAssertEqual(ExpressCargo.promisedSeconds(distance: far), 5_400)
        XCTAssertEqual(ExpressCargo.promisedSeconds(distance: 0), 1_800)
        XCTAssertEqual(Freight.fare(tons: 1, distance: far), Money(60_000))
        XCTAssertEqual(ExpressCargo.fare(tons: 1, distance: far, seconds: 0), Money(180_000))
        XCTAssertEqual(ExpressCargo.fare(tons: 1, distance: far, seconds: 5_400), Money(174_200), "1,742.4")
        XCTAssertEqual(ExpressCargo.fare(tons: 1, distance: far, seconds: 8_100), Money(120_100), "1,200.6")
        XCTAssertEqual(ExpressCargo.fare(tons: 1, distance: far, seconds: .max), Money(60_100), "601.2")
        // The most a train carries across the largest world.
        let widest = EconomyDepthRules.billedDistance(FixedPoint.squareRoot(2 * WorldCoordinate.limit * WorldCoordinate.limit), climbPermille: 500)
        let most = GameWorld.freightCapacity(cars: Train.maximumCars)
        XCTAssertGreaterThan(ExpressCargo.fare(tons: most, distance: widest, seconds: 0), ExpressCargo.fare(tons: most, distance: widest, seconds: .max))
        // Loaded in hour 2, its time runs from 3:00.
        XCTAssertEqual(ExpressCargo.secondsOnBoard(loadedHour: 2, at: GameTime(minutes: 175)), 0)
        XCTAssertEqual(ExpressCargo.secondsOnBoard(loadedHour: 2, at: GameTime(minutes: 200)), 1_200)
    }

    func testAnExpressYardMakesTwoFifths() throws {
        var world = try world(freight: true)
        XCTAssertEqual(world.freightSupply(at: low), 20_000)
        world.freight!.facilities[0].stock = 101
        world.freight!.produced = 101
        try world.setFreightExpress(at: low, to: true)
        XCTAssertTrue(world.sendsExpress(at: low))
        XCTAssertEqual(world.freightSupply(at: low), 8_000)
        XCTAssertEqual(world.freight?.facilities[0].stock, 40, "two fifths of 101 t, rounded down")
        XCTAssertEqual(world.freight?.lost, 61)
        XCTAssertTrue(world.freight!.isConserved)
        try world.setFreightExpress(at: low, to: true)
        XCTAssertEqual(world.freight?.facilities[0].stock, 40, "already so: nothing more is lost")
        try world.setFreightProduct(at: low, to: .goods)
        XCTAssertFalse(world.sendsExpress(at: low))
        XCTAssertEqual(world.freightSupply(at: low), 20_000)
    }

    func testExpressIsRefusedWithoutItsRules() throws {
        var off = try world(depth: false, freight: true)
        XCTAssertThrowsGameError(try off.setFreightExpress(at: low, to: true), .freightNotEnabled)
        var none = try world()
        XCTAssertThrowsGameError(try none.setFreightExpress(at: low, to: true), .freightNotEnabled)
        var yards = try world(freight: true)
        try yards.removeFreightFacility(at: high)
        XCTAssertThrowsGameError(try yards.setFreightExpress(at: high, to: true), .noFreightFacility(high))
    }

    /// Express over 1,450 m billed, in well under the hour promised: 160 t
    /// pay 3 × NT$3,480, NT$10,440, a load.
    func testATrainCarriesExpressByTheHourItWasLoaded() throws {
        var world = try world(freight: true)
        try world.setFreightExpress(at: low, to: true)
        var hours: Set<Int64> = []
        for _ in 0..<(5 * 60 + 1) {
            try world.advance(ticks: 1)
            XCTAssertTrue(world.freight!.isConserved)
            for group in world.freight!.loads.flatMap(\.groups) {
                XCTAssertEqual(group.kind, .goods)
                hours.insert(try XCTUnwrap(group.loadedHour))
            }
        }
        XCTAssertTrue(hours.isSuperset(of: [1, 2, 3, 4]), "\(hours)")
        XCTAssertEqual(try reloaded(world), world)
        // Every load let off is whole or, from the yard's last tons, not:
        // each ton pays 65.25 dollars, a load rounded to whole dollars.
        let state = world.freight!
        XCTAssertGreaterThan(state.delivered, 0)
        let paid = rows(.hourlyFreight, in: world).reduce(Int64(0)) { $0 + $1.amount.amount } + state.pendingRevenue.amount
        XCTAssertLessThanOrEqual(abs(paid - state.delivered * 6_525), 100 * (state.delivered / 100 + 1))
    }

    /// Cargo of the same origin in different hours is two groups; turning
    /// the rules off makes one of goods, with no ton lost.
    func testTurningTheRulesOffMakesExpressGoods() throws {
        var world = try world(freight: true)
        try world.setFreightExpress(at: low, to: true)
        let train = world.trains[0].id
        world.freight!.loads = [TrainCargo(train: train, groups: [
            CargoGroup(origin: low, tons: 5), CargoGroup(origin: low, loadedHour: -1, tons: 10), CargoGroup(origin: low, loadedHour: 0, tons: 20),
        ])]
        world.freight!.produced = 35
        XCTAssertEqual(try reloaded(world), world)
        world.setEconomyDepth(false)
        XCTAssertFalse(world.economyDepth)
        XCTAssertEqual(world.freight!.loads.first?.groups, [CargoGroup(origin: low, tons: 35)])
        XCTAssertFalse(world.freight!.hasExpress)
        XCTAssertTrue(world.freight!.isConserved)
        XCTAssertEqual(try reloaded(world), world)
    }

    // MARK: - Punctuality

    func testAPunctualDayPaysAShareOfItsFares() {
        func bonus(_ dollars: Int64, trips: Int64, late: Int64, multiplier: Int64 = 1) -> Money {
            EconomyDepthRules.punctualityBonus(fares: Money(dollars * 100), trips: trips, late: late, regionMultiplier: multiplier)
        }
        XCTAssertEqual(bonus(1_000_000, trips: 20, late: 0), Money(5_000_000), "5 % of NT$1,000,000")
        XCTAssertEqual(bonus(1_000_000, trips: 100, late: 1), Money(5_000_000), "990 in 1,000")
        XCTAssertEqual(bonus(1_000_000, trips: 1_000, late: 11), Money(3_000_000), "989 in 1,000: 3 %")
        XCTAssertEqual(bonus(1_000_000, trips: 20, late: 1), Money(3_000_000), "950 in 1,000")
        XCTAssertEqual(bonus(1_000_000, trips: 1_000, late: 51), .zero, "949 in 1,000")
        XCTAssertEqual(bonus(1_000_000, trips: 19, late: 0), .zero, "too few trips")
        XCTAssertEqual(bonus(0, trips: 40, late: 0), .zero)
        XCTAssertEqual(bonus(110, trips: 40, late: 0), Money(600), "5.5, half up")
        XCTAssertEqual(bonus(9_000_000, trips: 40, late: 0), Money(10_000_000), "at most NT$100,000")
        XCTAssertEqual(bonus(9_000_000, trips: 40, late: 0, multiplier: 4), Money(40_000_000))
    }

    /// The last hour of a day brings line Hill 20 trips, 1 late, and
    /// NT$200,000: the midnight pays 3 %, NT$6,000, once, in the day that
    /// ended, as a subsidy the day's tax counts.
    func testMidnightPaysTheDaysPunctuality() throws {
        var world = try world(minute: 23 * 60 + 30)
        world.lineAccounts!.count({
            $0.trips = 20
            $0.lateTrips = 1
            $0.fareRevenue = Money(20_000_000)
        }, on: main)
        try world.advance(ticks: 31)
        XCTAssertEqual(world.punctualityBonus(of: main, onDay: 0), Money(600_000))
        XCTAssertEqual(rows(.monthlySubsidy, in: world).map(\.amount), [Money(600_000)])
        XCTAssertEqual(rows(.monthlySubsidy, in: world).first?.time, GameTime(minutes: 1_439))
        XCTAssertEqual(world.economyDepthState?.punctualityPaid, Money(600_000))
        XCTAssertEqual(world.accounts.days.first { $0.day == 0 }?.propertyRevenue, Money(600_000))
        try world.advance(ticks: 60)
        XCTAssertEqual(rows(.monthlySubsidy, in: world).count, 1)
        XCTAssertEqual(try reloaded(world), world)
        // Without line accounts nothing is counted, and nothing paid.
        var blind = try self.world(minute: 23 * 60 + 30)
        blind.setLineAccounts(false)
        try blind.advance(ticks: 31)
        XCTAssertTrue(rows(.monthlySubsidy, in: blind).isEmpty)
    }

    /// Realistic operation counts the trips by itself: the bonus of a day is
    /// what the line's own record says.
    func testARealDayOfTripsIsPaidByItsRecord() throws {
        var world = try world(rise: 0)
        world.setRealisticOperation(true)
        try world.setStationDemand(low, to: StationDemand(kind: .residential, dailyTrips: 3_000))
        try world.setStationDemand(high, to: StationDemand(kind: .office, dailyTrips: 3_000))
        try world.advance(ticks: 1_441)
        let day = try XCTUnwrap(world.lineYesterday(main))
        XCTAssertGreaterThanOrEqual(day.trips, 20)
        XCTAssertEqual(day.lateTrips, 0)
        XCTAssertGreaterThan(day.fareRevenue, .zero)
        let expected = GameWorld.roundedDollars(day.fareRevenue.amount * 5, over: 10_000)
        XCTAssertEqual(rows(.monthlySubsidy, in: world).map(\.amount), [expected])
    }

    // MARK: - The rural branch

    /// Line Hill, with nobody living by it and nobody riding, loses money
    /// every day: January's last week does, so 1 February (day 31) offers
    /// it. Taken that day, it runs from day 32.
    func testALosingRuralBranchIsOfferedAndMadeGoodByHalf() throws {
        var world = try world(minute: 20 * 1_440, multiplier: 2)
        try world.advance(ticks: 11 * 1_440 + 1)
        let offer = try XCTUnwrap(world.economyDepthState?.offer)
        XCTAssertEqual(offer.kind, .ruralBranch)
        XCTAssertEqual(offer.line, main)
        XCTAssertEqual(offer.offeredDay, 31)
        XCTAssertEqual(offer.reward, Money(1_800_000_000), "NT$9 million, twice")
        try world.acceptGovernmentContract(offer.id)
        XCTAssertNil(world.economyDepthState?.offer)
        XCTAssertEqual(world.economyDepthState?.active.first?.deadline, 31 + 180)
        // Day 31 does not count, nor its runs.
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.owed, .zero)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 0)
        // Day 32 does: half its loss.
        try world.advance(ticks: 1_439 - 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(world.economyDepthState?.active.first?.runsToday), 16)
        try world.advance(ticks: 2)
        let loss = Money.zero - world.lineDays(main).first { $0.day == 32 }!.tally.profit
        XCTAssertGreaterThan(loss, .zero)
        XCTAssertLessThan(loss, Money(20_000_000), "half is within NT$50,000, twice")
        let half = GameWorld.roundedDollars(loss.amount, over: 200)
        XCTAssertEqual(world.economyDepthState?.owed, half)
        XCTAssertEqual(world.economyDepthState?.active.first?.earned, half)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 1)
        // The first of March (day 59) pays 32 to 58, 27 days of it.
        let before = rows(.monthlySubsidy, in: world).count
        XCTAssertEqual(before, 0)
        try world.advance(ticks: 26 * 1_440)
        let owed = (Int64(32)...58).reduce(Money.zero) { total, day in
            total + GameWorld.roundedDollars(-world.lineDays(main).first { $0.day == day }!.tally.profit.amount, over: 200)
        }
        XCTAssertEqual(rows(.monthlySubsidy, in: world).map(\.amount), [owed])
        XCTAssertEqual(world.economyDepthState?.paid, owed)
        XCTAssertEqual(world.economyDepthState?.owed, .zero)
        XCTAssertNil(world.economyDepthState?.offer, "its line is under contract")
        XCTAssertEqual(try reloaded(world), world)
    }

    func testTheRuralSubsidyIsLimitedByTheDayAndInAll() {
        func subsidy(_ dollars: Int64, earned: Int64 = 0, multiplier: Int64 = 1) -> Money {
            GovernmentContracts.ruralSubsidy(loss: Money(dollars * 100), earned: Money(earned * 100), regionMultiplier: multiplier)
        }
        XCTAssertEqual(subsidy(20_001), Money(1_000_100), "10,000.5, half up")
        XCTAssertEqual(subsidy(-5_000), .zero, "a day in the black earns nothing")
        XCTAssertEqual(subsidy(120_000), Money(5_000_000), "at most NT$50,000 a day")
        XCTAssertEqual(subsidy(120_000, multiplier: 2), Money(6_000_000))
        XCTAssertEqual(subsidy(120_000, earned: 8_990_000), Money(1_000_000), "NT$10,000 left of NT$9 million")
        XCTAssertEqual(subsidy(120_000, earned: 9_000_000), .zero)
    }

    /// Three days in a row short of 16 runs end it, with no fine; the
    /// line is not asked again for 30 days, and what it earned stays owed.
    func testThreeShortDaysEndARuralBranch() throws {
        var world = try world(minute: 1_440)
        hand(&world, .ruralBranch, day: 0)
        try world.advance(ticks: 1_441)
        let earned = try XCTUnwrap(world.economyDepthState?.owed)
        XCTAssertGreaterThan(earned, .zero)
        // The line stops.
        try world.setLineServiceWindow(main, to: .hours(open: 0, close: 1))
        try world.advance(ticks: 2 * 1_440)
        XCTAssertEqual(world.economyDepthState?.active.first?.shortDays, 2)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.active, [])
        let result = try XCTUnwrap(world.economyDepthState?.results.first)
        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.day, 4)
        XCTAssertEqual(world.economyDepthState?.owed, earned, "nothing is taken back")
        XCTAssertTrue(rows(.monthlySubsidy, in: world).isEmpty)
        // Losing all along, it could be asked for again but for the rest.
        try world.advance(ticks: 5 * 1_440)
        world.drawContract(month: 1, day: 33)
        XCTAssertNil(world.economyDepthState?.offer)
        let today = world.dayIndex(of: world.clock.now)
        world.economyDepthState!.results[0] = GovernmentContractResult(contract: result.contract, succeeded: false, day: today - 30)
        world.drawContract(month: 1, day: today)
        XCTAssertEqual(world.economyDepthState?.offer?.kind, .ruralBranch)
    }

    /// Its last day met, it is done; its line gone, it fails.
    func testARuralBranchRunsToItsLastDay() throws {
        var world = try world(minute: 180 * 1_440)
        hand(&world, .ruralBranch, day: 0)
        try world.advance(ticks: 1_441)
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [true])
        var gone = try self.world(minute: 1_440)
        hand(&gone, .ruralBranch, day: 0)
        try gone.removeLine(main)
        XCTAssertEqual(try reloaded(gone), gone, "a contract may outlive its line until midnight")
        try gone.advance(ticks: 1_441)
        XCTAssertEqual(gone.economyDepthState?.results.map(\.succeeded), [false])
    }

    /// A line through crowded places, one in the black and one with less
    /// than a week behind it are not asked.
    func testOnlyALosingRuralBranchIsAsked() throws {
        var world = try world(minute: 1_440)
        try world.advance(ticks: 6 * 1_440 + 1)
        world.drawContract(month: 0, day: 7)
        XCTAssertNil(world.economyDepthState?.offer, "six days")
        try world.advance(ticks: 1_440)
        var crowded = world
        try crowded.setLand([
            LandCell(row: 24, column: 4, use: .residential, residents: 3_000, jobs: 0),
            LandCell(row: 24, column: 24, use: .residential, residents: 3_000, jobs: 0),
        ])
        crowded.drawContract(month: 0, day: 8)
        XCTAssertNil(crowded.economyDepthState?.offer)
        // One end of two is half.
        try crowded.setLand([LandCell(row: 24, column: 4, use: .residential, residents: 3_000, jobs: 0)])
        crowded.drawContract(month: 0, day: 8)
        XCTAssertEqual(crowded.economyDepthState?.offer?.kind, .ruralBranch)
        var rich = world
        rich.lineAccounts!.count({ $0.fareRevenue = Money(100_000_000_00) }, on: main)
        try rich.advance(ticks: 60)
        rich.drawContract(month: 0, day: 9)
        XCTAssertNil(rich.economyDepthState?.offer)
        world.drawContract(month: 0, day: 8)
        XCTAssertEqual(world.economyDepthState?.offer?.kind, .ruralBranch)
    }

    // MARK: - The airport link

    private func airport(_ yearly: Int64 = 10_000_000) -> Airport {
        Airport(id: 1, name: "機場", englishName: "Airport", point: PlanPoint(x: 100_000, y: y + 6_400), dailyPassengers: 1_000, dailyFlights: 10,
                destinations: [AirDestination(name: "外地", englishName: "Away", isDomestic: false, yearlyPassengers: yearly, yearlyFlights: 1_000)])
    }

    func testALinkPaysByTheAirportsYear() {
        func reward(_ passengers: Int64, multiplier: Int64 = 1) -> Money {
            GovernmentContracts.linkReward(yearlyPassengers: passengers, regionMultiplier: multiplier)
        }
        XCTAssertEqual(reward(0), Money(300_000_000), "NT$3 million")
        XCTAssertEqual(reward(10_000_000), Money(500_000_000), "and NT$0.2 for each")
        XCTAssertEqual(reward(10_000_003), Money(500_000_100), "0.6, half up")
        XCTAssertEqual(reward(60_000_000), Money(1_500_000_000), "at most NT$15 million")
        XCTAssertEqual(reward(.max, multiplier: 4), Money(6_000_000_000))
    }

    /// High is 100 m from the airport and Low has 20,000 residents: seven
    /// days in a row of at least 36 trains from High pay the reward.
    func testSevenDaysOfALinkPay() throws {
        var world = try world(rise: 0, minute: 1_440)
        world.setAirports([airport()])
        try world.setLand([LandCell(row: 24, column: 4, use: .residential, residents: 20_000, jobs: 0)])
        hand(&world, .airportLink, airport: 1, reward: Money(500_000_000), day: 0)
        try world.advance(ticks: 1_439)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(world.economyDepthState?.airportDepartures[high]), 36)
        XCTAssertNil(world.economyDepthState?.airportDepartures[low], "1,250 m away")
        XCTAssertEqual(try reloaded(world), world)
        try world.advance(ticks: 2)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 1)
        XCTAssertEqual(world.economyDepthState?.servedAirports, [1])
        XCTAssertEqual(world.economyDepthState?.airportDepartures.isEmpty, true)
        // A day without the homes at the other end starts it again.
        try world.setLand([LandCell(row: 24, column: 4, use: .residential, residents: 19_999, jobs: 0)])
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 0)
        try world.setLand([LandCell(row: 24, column: 4, use: .residential, residents: 20_000, jobs: 0)])
        try world.advance(ticks: 6 * 1_440)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 6)
        XCTAssertEqual(world.economyDepthState?.owed, .zero)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.active, [])
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [true])
        XCTAssertEqual(world.economyDepthState?.owed, Money(500_000_000))
        XCTAssertEqual(try reloaded(world), world)
    }

    /// An airport no train serves is asked for once a game, and not before a
    /// whole day has been counted.
    func testAnUnservedAirportIsAskedForOnce() throws {
        // A line that is no rural branch, for only the airport to be left.
        var world = try world(rise: 0, minute: 1_440)
        world.setAirports([airport()])
        world.setLineAccounts(false)
        world.drawContract(month: 0, day: 2)
        XCTAssertNil(world.economyDepthState?.offer)
        world.drawContract(month: 0, day: 3)
        let offer = try XCTUnwrap(world.economyDepthState?.offer)
        XCTAssertEqual(offer.kind, .airportLink)
        XCTAssertEqual(offer.airport, 1)
        XCTAssertEqual(offer.reward, Money(500_000_000))
        try world.declineGovernmentContract(offer.id)
        world.drawContract(month: 1, day: 31)
        XCTAssertNil(world.economyDepthState?.offer)
        // One served is not asked for at all.
        world.economyDepthState!.offeredAirports = []
        world.economyDepthState!.servedAirports = [1]
        world.drawContract(month: 1, day: 31)
        XCTAssertNil(world.economyDepthState?.offer)
        // Nor one that is gone.
        hand(&world, .airportLink, airport: 1, day: 0)
        world.setAirports([])
        try world.advance(ticks: 1_441)
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [false])
    }

    // MARK: - Low emission

    func testWhichTrainsBurnFuel() throws {
        var world = try world()
        let diesel: Set<TrainType> = [.r100ChuKuang, .r200ChuKuang, .blueTrain, .alishan, .dr3100, .dr1000]
        for type in TrainType.allCases {
            world.trains[0].type = type
            XCTAssertEqual(world.trains[0].isDiesel, diesel.contains(type), type.rawValue)
            XCTAssertEqual(world.trains[0].burnsFuel, diesel.contains(type) || type == .steam || type == .midsummerFormosa, type.rawValue)
        }
        world.trains[0].type = nil
        for (performance, burns) in [(.standard, false), (.dieselRailcar, true), (.dieselExpress, true), (.forestRailway, true), (.emu800, false)] as [(TrainPerformance, Bool)] {
            world.trains[0].performance = performance
            XCTAssertEqual(world.trains[0].isDiesel, burns)
        }
        world.trains[0].performance = .steam
        XCTAssertFalse(world.trains[0].isDiesel)
        XCTAssertTrue(world.trains[0].burnsFuel, "a line that turns to steam is no cleaner")
    }

    func testTheNewTrainsPriceIsPaidInPart() {
        func reward(_ dollars: Int64, multiplier: Int64 = 1) -> Money {
            GovernmentContracts.lowEmissionReward(purchases: Money(dollars * 100), regionMultiplier: multiplier)
        }
        XCTAssertEqual(reward(0), Money(100_000_000), "at least NT$1 million")
        XCTAssertEqual(reward(10_000_000), Money(300_000_000), "30 %")
        XCTAssertEqual(reward(100_000_000), Money(1_500_000_000), "at most NT$15 million")
        XCTAssertEqual(reward(10_000_000, multiplier: 3), Money(900_000_000))
    }

    /// A line with a diesel among two trains is asked; a day it still runs
    /// starts the count again; thirty days without pay for the new train.
    func testThirtyDaysWithoutDieselPay() throws {
        var world = try world(rise: 0, minute: 1_440)
        world.setRollingStockEconomics(true)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 2, offPeak: 2, low: 2))
        world.drawContract(month: 0, day: 1)
        XCTAssertNil(world.economyDepthState?.offer, "one train, and no diesel")
        let old = try addTrain(type: .dr1000, in: &world)
        world.drawContract(month: 0, day: 1)
        let offer = try XCTUnwrap(world.economyDepthState?.offer)
        XCTAssertEqual(offer.kind, .lowEmission)
        XCTAssertEqual(offer.line, main)
        XCTAssertEqual(offer.reward, Money(1_500_000_000))
        // A real line bought is not asked: nobody knows whether it has wires.
        var bought = world
        try bought.setLineRuns(main, to: [LineRun(from: 0, to: 1, times: [LineRunTime(arrival: 36_000, departure: 36_000), LineRunTime(arrival: 36_600, departure: 36_600)])])
        try bought.recordLineAcquisition(line: main, realLine: "test:HILL", dailyRiders: 10)
        bought.drawContract(month: 0, day: 1)
        XCTAssertNil(bought.economyDepthState?.offer)

        try world.acceptGovernmentContract(offer.id)
        try world.advance(ticks: 1_441)
        world.economyDepthState!.active[0].progress = 12
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.active.first?.progress, 0, "the diesel ran")
        // The diesel goes, and an electric train comes.
        try world.unassignTrain(old)
        let assets = world.accounts.assets.count
        let new = try addTrain(cars: 4, type: .emu800, in: &world)
        let price = world.accounts.assets.dropFirst(assets).filter { $0.owner == new.rawValue }.reduce(Money.zero) { $0 + $1.cost }
        XCTAssertGreaterThan(price, .zero)
        try world.advance(ticks: 2 * 1_440)
        let progress = try XCTUnwrap(world.economyDepthState?.active.first?.progress)
        XCTAssertGreaterThanOrEqual(progress, 1)
        world.economyDepthState!.active[0].progress = 29
        try world.advance(ticks: 1_440)
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [true])
        let reward = GovernmentContracts.lowEmissionReward(purchases: price, regionMultiplier: 1)
        XCTAssertEqual(world.economyDepthState?.owed, reward)
        XCTAssertEqual(world.economyDepthState?.results.first?.contract.earned, reward)
        XCTAssertEqual(try reloaded(world), world)
    }

    /// The 120th day without it met fails it, and none is offered for 30
    /// days.
    func testLowEmissionLapses() throws {
        var world = try world(rise: 0, minute: 120 * 1_440)
        try addTrain(type: .dr1000, in: &world)
        hand(&world, .lowEmission, reward: Money(1_500_000_000), day: 0)
        try world.advance(ticks: 1_441)
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [false])
        XCTAssertEqual(world.economyDepthState?.results.first?.day, 120)
        XCTAssertEqual(world.economyDepthState?.owed, .zero)
        world.drawContract(month: 5, day: 149)
        XCTAssertNil(world.economyDepthState?.offer)
        world.drawContract(month: 5, day: 150)
        XCTAssertEqual(world.economyDepthState?.offer?.kind, .lowEmission)
    }

    // MARK: - Taking and giving up

    func testContractsAreTakenTurnedDownAndGivenUp() throws {
        var off = try world(depth: false)
        XCTAssertThrowsGameError(try off.acceptGovernmentContract(1), .cityRequestsNotEnabled)
        XCTAssertThrowsGameError(try off.declineGovernmentContract(1), .cityRequestsNotEnabled)
        var world = try world(minute: 1_440)
        world.economyDepthState!.offer = GovernmentContract(id: 1, kind: .ruralBranch, line: main, reward: Money(900_000_000), offeredDay: 1)
        world.economyDepthState!.nextID = 2
        XCTAssertThrowsGameError(try world.acceptGovernmentContract(2), .unknownCityRequest(2))
        XCTAssertThrowsGameError(try world.declineGovernmentContract(2), .unknownCityRequest(2))
        var full = world
        hand(&full, .lowEmission)
        hand(&full, .airportLink, airport: 1)
        XCTAssertThrowsGameError(try full.acceptGovernmentContract(1), .cityRequestLimitReached(limit: 2))
        XCTAssertNotNil(full.economyDepthState?.offer)
        var turned = world
        try turned.declineGovernmentContract(1)
        XCTAssertNil(turned.economyDepthState?.offer)
        XCTAssertEqual(turned.economyDepthState?.results, [])
        try world.acceptGovernmentContract(1)
        let balance = world.economy.balance
        try world.declineGovernmentContract(1)
        XCTAssertEqual(world.economyDepthState?.active, [])
        XCTAssertEqual(world.economyDepthState?.results.map(\.succeeded), [false])
        XCTAssertEqual(world.economy.balance, balance, "nothing is fined")
        XCTAssertNil(world.cityRequests, "the city's trust is another matter")
    }

    /// At most one a month, whatever the seed, and the same for the same.
    func testAMonthOffersOneContractBySeed() throws {
        var world = try world(rise: 0, minute: 1_440)
        world.setAirports([airport()])
        try addTrain(type: .dr1000, in: &world)
        try world.advance(ticks: 8 * 1_440 + 1)
        var kinds: Set<GovernmentContractKind> = []
        for seed in UInt32(1)...30 {
            world.setEconomyDepth(false)
            world.setEconomyDepth(true, seed: seed)
            world.economyDepthState = EconomyDepth(seed: seed, regionMultiplier: 1, startedDay: 1)
            world.drawContract(month: 1, day: 9)
            let offer = try XCTUnwrap(world.economyDepthState?.offer)
            XCTAssertEqual(world.economyDepthState?.nextID, 2)
            kinds.insert(offer.kind)
            var again = world
            again.setEconomyDepth(false)
            again.setEconomyDepth(true, seed: seed)
            again.economyDepthState = EconomyDepth(seed: seed, regionMultiplier: 1, startedDay: 1)
            again.drawContract(month: 1, day: 9)
            XCTAssertEqual(again, world)
        }
        XCTAssertEqual(kinds, Set(GovernmentContractKind.allCases))
    }

    // MARK: - The switch

    func testTheSwitchIsOffAndLeavesNoTrace() throws {
        var world = try world(depth: false, freight: true)
        XCTAssertFalse(world.economyDepth)
        try world.advance(ticks: 90)
        let plain = world
        let text = String(decoding: try JSONEncoder().encode(SavedGame(world: world)), as: UTF8.self)
        for key in ["economyDepth", "loadedHour", "express"] { XCTAssertFalse(text.contains("\"\(key)\""), key) }
        world.setEconomyDepth(true, seed: 3, regionMultiplier: 9)
        XCTAssertEqual(world.economyDepthState?.regionMultiplier, 4, "brought into 1 to 4")
        world.setEconomyDepth(true, seed: 4, regionMultiplier: 2)
        XCTAssertEqual(world.economyDepthState?.seed, 3, "on already: kept")
        world.setEconomyDepth(false)
        XCTAssertEqual(world, plain)
        world.setEconomyDepth(true, regionMultiplier: 0)
        XCTAssertEqual(world.economyDepthState?.regionMultiplier, 1)
    }

    /// ``WorldExtrasBox`` keeps ``GameWorld``'s stack footprint for both
    /// ``GameWorld/economyDepthState`` and ``GameWorld/ruleModifiers`` to a
    /// single pointer (decision 590) while preserving strict copy-on-write
    /// value semantics and canonical `nil` normalization across world copies.
    func testEconomyDepthIsHeapBoxedWithIndependentValueCopies() throws {
        XCTAssertEqual(MemoryLayout<WorldExtrasBox?>.size, MemoryLayout<Int>.size)
        XCTAssertEqual(MemoryLayout<WorldExtrasBox?>.stride, MemoryLayout<Int>.stride)
        XCTAssertGreaterThan(MemoryLayout<EconomyDepth>.size + MemoryLayout<WorldRuleModifiers>.size, MemoryLayout<WorldExtrasBox?>.size)
        print("[EconomyDepthTests] GameWorld size=\(MemoryLayout<GameWorld>.size) stride=\(MemoryLayout<GameWorld>.stride) EconomyDepth=\(MemoryLayout<EconomyDepth>.size) WorldRuleModifiers=\(MemoryLayout<WorldRuleModifiers>.size) box=\(MemoryLayout<WorldExtrasBox?>.size)")

        var original = try world(minute: 1_440, multiplier: 2)
        original.economyDepthState!.offer = GovernmentContract(
            id: 1, kind: .ruralBranch, line: main, reward: Money(1_800_000_000), offeredDay: 1
        )
        original.economyDepthState!.nextID = 2
        let snapshot = original
        XCTAssertEqual(snapshot, original)
        XCTAssertTrue(snapshot.worldExtrasBox === original.worldExtrasBox, "copies share the immutable box until mutated")

        var accepted = original
        try accepted.acceptGovernmentContract(1)
        XCTAssertFalse(accepted.worldExtrasBox === original.worldExtrasBox)
        XCTAssertEqual(original, snapshot, "mutating a copy leaves the original untouched")
        XCTAssertEqual(original.economyDepthState?.offer?.id, 1)
        XCTAssertEqual(original.economyDepthState?.active, [])
        XCTAssertNil(accepted.economyDepthState?.offer)
        XCTAssertEqual(accepted.economyDepthState?.active.map(\.id), [1])

        // Two copies that take the same step hold separate boxes with equal values.
        var acceptedAgain = snapshot
        try acceptedAgain.acceptGovernmentContract(1)
        XCTAssertFalse(acceptedAgain.worldExtrasBox === accepted.worldExtrasBox)
        XCTAssertEqual(acceptedAgain, accepted)

        // Mutating ruleModifiers on one copy preserves economyDepthState and leaves the other copy untouched.
        acceptedAgain.setRuleModifiers(.forgivingBuilder)
        XCTAssertEqual(acceptedAgain.ruleModifiers, .forgivingBuilder)
        XCTAssertEqual(acceptedAgain.economyDepthState?.active.map(\.id), [1])
        XCTAssertEqual(accepted.ruleModifiers, .standard)
        XCTAssertNotNil(acceptedAgain.worldExtrasBox)

        // Turning economyDepth off while ruleModifiers is non-standard keeps the box for ruleModifiers.
        acceptedAgain.setEconomyDepth(false)
        XCTAssertFalse(acceptedAgain.economyDepth)
        XCTAssertEqual(acceptedAgain.ruleModifiers, .forgivingBuilder)
        XCTAssertNotNil(acceptedAgain.worldExtrasBox)
        XCTAssertTrue(accepted.economyDepth)
        XCTAssertEqual(accepted.economyDepthState?.active.map(\.id), [1])

        // Resetting ruleModifiers back to .standard normalizes the box to nil and matches a fresh world.
        let plain = try world(depth: false, minute: 1_440)
        XCTAssertNil(plain.worldExtrasBox)
        var toggled = plain
        toggled.setRuleModifiers(.sandbox)
        XCTAssertNotNil(toggled.worldExtrasBox)
        toggled.setRuleModifiers(.standard)
        XCTAssertNil(toggled.worldExtrasBox)
        XCTAssertEqual(toggled, plain)

        acceptedAgain.setRuleModifiers(.standard)
        XCTAssertNil(acceptedAgain.worldExtrasBox)
    }

    /// Free play keeps no books: nothing is paid, drawn or judged.
    func testFreePlayIsPaidNothing() throws {
        var world = try world(minute: 30 * 1_440 + 1_380, mode: .free)
        hand(&world, .ruralBranch, day: 0)
        try world.advance(ticks: 120)
        XCTAssertEqual(world.economyDepthState?.active.count, 1)
        XCTAssertNil(world.economyDepthState?.offer)
        XCTAssertTrue(world.accounts.entries.isEmpty)
    }

    /// The minute that ends January, however it is reached: in one advance
    /// or a tick at a time, saved and opened on the way.
    func testAnAdvanceIsItsMinutes() throws {
        var whole = try world(freight: true, minute: 30 * 1_440 + 1_200)
        try whole.setFreightExpress(at: low, to: true)
        // A passenger line on the same track besides, with a contract.
        try whole.createLine(named: "People", stops: [low, high])
        let people = LineID(rawValue: 2)
        try whole.setLineServiceWindow(people, to: .allDay)
        try whole.setLineTrainsInService(people, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try whole.purchaseTrain(named: "P").id
        try whole.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 8_192))
        try whole.setTrainMovementRate(train, to: 1_024)
        try whole.assignTrain(train, to: people)
        try whole.setStationDemand(low, to: StationDemand(kind: .residential, dailyTrips: 2_000))
        try whole.setStationDemand(high, to: StationDemand(kind: .office, dailyTrips: 2_000))
        var contract = GovernmentContract(id: 1, kind: .ruralBranch, line: people, reward: Money(900_000_000), offeredDay: 1)
        contract.acceptedAt = GameTime(minutes: 1_440)
        contract.runsToday = 10
        whole.economyDepthState!.active = [contract]
        whole.economyDepthState!.nextID = 2
        var steps = whole
        try whole.advance(ticks: 1_440 + 400)
        for tick in 0..<(1_440 + 400) {
            try steps.advance(ticks: 1)
            if tick % 400 == 0 { steps = try reloaded(steps) }
        }
        XCTAssertEqual(steps, whole)
        XCTAssertFalse(rows(.monthlySubsidy, in: whole).isEmpty && whole.economyDepthState!.owed == .zero)
    }

    func testARemovedStationIsForgotten() throws {
        var world = try world()
        world.economyDepthState!.airportDepartures = [low: 3]
        XCTAssertEqual(try reloaded(world), world)
        try world.stopTrainServiceIfNeeded()
        try world.removeLine(main)
        try world.removeStation(low)
        XCTAssertEqual(world.economyDepthState?.airportDepartures, [:])
    }

    // MARK: - Saves

    /// Each way a save could say what no world does is refused.
    func testDamagedSavesAreRefused() throws {
        var world = try world(freight: true, minute: 2 * 1_440)
        try world.setFreightExpress(at: low, to: true)
        world.freight!.loads = [TrainCargo(train: world.trains[0].id, groups: [CargoGroup(origin: low, loadedHour: 40, tons: 10)])]
        world.freight!.produced = 10
        hand(&world, .ruralBranch, day: 1)
        world.economyDepthState!.airportDepartures = [low: 3]
        let good = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(world)) as? [String: Any])
        func decode(_ object: [String: Any]) throws -> GameWorld {
            try JSONDecoder().decode(GameWorld.self, from: JSONSerialization.data(withJSONObject: object))
        }
        XCTAssertEqual(try decode(good), world)
        func refuses(_ name: String, line: UInt = #line, _ change: (inout [String: Any]) -> Void) {
            var bad = good
            change(&bad)
            XCTAssertThrowsError(try decode(bad), name, line: line)
        }
        func depth(_ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
            { object in
                var depth = object["economyDepth"] as! [String: Any]
                change(&depth)
                object["economyDepth"] = depth
            }
        }
        func contract(_ key: String, _ value: Any?) -> (inout [String: Any]) -> Void {
            depth { depth in
                var active = depth["active"] as! [[String: Any]]
                active[0][key] = value
                depth["active"] = active
            }
        }
        func freight(_ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
            { object in
                var freight = object["freight"] as! [String: Any]
                change(&freight)
                object["freight"] = freight
            }
        }
        func group(_ key: String, _ value: Any) -> (inout [String: Any]) -> Void {
            freight { $0["loads"] = [["train": 1, "groups": [["origin": 1, "loadedHour": 40, "tons": 10].merging([key: value]) { $1 }]]] }
        }
        refuses("express with the rules off") { $0["economyDepth"] = nil }
        refuses("multiplier 0", depth { $0["regionMultiplier"] = 0 })
        refuses("multiplier 5", depth { $0["regionMultiplier"] = 5 })
        refuses("begun tomorrow", depth { $0["startedDay"] = 3 })
        refuses("owed less than nothing", depth { $0["owed"] = -100 })
        refuses("paid in cents", depth { $0["paid"] = 150 })
        refuses("a station gone", depth { $0["airportDepartures"] = [[9, 3]] })
        refuses("a station twice", depth { $0["airportDepartures"] = [[1, 3], [1, 4]] })
        refuses("no trains counted", depth { $0["airportDepartures"] = [[1, 0]] })
        refuses("an ID not handed out", depth { $0["nextID"] = 1 })
        refuses("three in hand", depth { depth in
            let one = (depth["active"] as! [[String: Any]])[0]
            depth["active"] = (1...3).map { id in one.merging(["id": id]) { $1 } }
            depth["nextID"] = 4
        })
        refuses("an offer already taken", depth { depth in
            depth["offer"] = (depth["active"] as! [[String: Any]])[0].merging(["id": 2]) { $1 }
            depth["nextID"] = 3
        })
        refuses("in hand and not taken", contract("acceptedAt", nil))
        refuses("taken before it was offered", contract("acceptedAt", 0))
        refuses("offered tomorrow", contract("offeredDay", 3))
        refuses("no line", contract("line", nil))
        refuses("a line and an airport", contract("airport", 1))
        refuses("no reward", contract("reward", 0))
        refuses("too much reward", contract("reward", 900_000_100))
        refuses("earned more than its reward", contract("earned", 900_000_100))
        refuses("progress less than nothing", contract("progress", -1))
        refuses("more days than it runs", contract("progress", 181))
        refuses("four short days", contract("shortDays", 4))
        refuses("runs less than nothing", contract("runsToday", -1))
        refuses("loaded in an hour to come", group("loadedHour", 49))
        refuses("materials as express", group("kind", "materials"))
        refuses("no such hour", group("loadedHour", Int64.max))
        refuses("a yard of express materials", freight { freight in
            freight["buildingMaterials"] = true
            freight["facilities"] = [["station": 1, "product": "materials", "express": true]]
        })
    }

    /// A save of version 130 loads with the rules off, writes nothing of
    /// them, and can turn them on.
    func testAVersion130SaveHasTheRulesOff() throws {
        let url = SavedGameTests.fixtures.appendingPathComponent("v130-quad-track-binding.json")
        var world = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: url)).world
        XCTAssertFalse(world.economyDepth)
        let again = String(decoding: try JSONEncoder().encode(SavedGame(world: world)), as: UTF8.self)
        XCTAssertTrue(again.contains("\"saveVersion\":131"))
        XCTAssertFalse(again.contains("economyDepth"))
        world.setEconomyDepth(true, seed: 5)
        try world.advance(ticks: 10)
        XCTAssertEqual(try reloaded(world), world)
    }

    /// The fixture (`SaveFixtures/v131-economy-depth.json`): an express
    /// train under way, a rural branch in hand with a day earned, a contract
    /// given up, an airport served and a day of punctuality paid.
    func testTheVersion131SaveKeepsItsEconomy() throws {
        var world = try world(freight: true, minute: 3 * 1_440, multiplier: 2)
        try world.setFreightExpress(at: low, to: true)
        world.setAirports([airport()])
        try world.createLine(named: "People", stops: [low, high])
        let people = LineID(rawValue: 2)
        try world.setLineServiceWindow(people, to: .allDay)
        try world.setLineTrainsInService(people, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "P").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 8_192))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: people)
        var contract = GovernmentContract(id: 2, kind: .ruralBranch, line: people, reward: Money(1_800_000_000), offeredDay: 2)
        contract.acceptedAt = GameTime(minutes: 2 * 1_440)
        world.economyDepthState!.active = [contract]
        world.economyDepthState!.nextID = 3
        world.economyDepthState!.record({
            var gone = GovernmentContract(id: 1, kind: .lowEmission, line: main, reward: Money(3_000_000_000), offeredDay: 0)
            gone.acceptedAt = GameTime(minutes: 10)
            return gone
        }(), succeeded: false, day: 1)
        world.lineAccounts!.count({
            $0.trips = 40
            $0.fareRevenue = Money(10_000_000)
        }, on: people)
        try world.advance(ticks: 1_440 + 90)
        while world.freight!.loads.isEmpty { try world.advance(ticks: 1) }

        // The file is version 131's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v131-economy-depth.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["ECONOMY_DEPTH_SAVE_NEW"] != nil, SavedGame.currentVersion == 131 {
            try (encoder.encode(SavedGame(world: world)) + Data("\n".utf8)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 131"), "the fixture is a version 131 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, world)
        let depth = try XCTUnwrap(loaded.economyDepthState)
        XCTAssertEqual(depth.regionMultiplier, 2)
        XCTAssertEqual(depth.punctualityPaid, Money(500_000), "5 % of NT$100,000")
        XCTAssertEqual(depth.active.first?.progress, 1)
        XCTAssertEqual(depth.owed, depth.active.first?.earned)
        XCTAssertGreaterThan(depth.owed, .zero)
        XCTAssertEqual(depth.servedAirports, [1])
        XCTAssertEqual(depth.results.map(\.succeeded), [false])
        XCTAssertNotNil(loaded.freight?.loads.first?.groups.first?.loadedHour)
        XCTAssertTrue(loaded.sendsExpress(at: low))
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
    }

    // MARK: - The golden scenario

    /// `GoldenScenarios/economy-depth.json` holds. With
    /// `ECONOMY_DEPTH_GOLDEN_NEW` naming a draft of it (its steps, each
    /// observation's answer left `{}` and no final state), the draft is
    /// played and completed with GameCore's answers, to be checked against
    /// the rules (`tools/golden-checks/economy_depth.py`) before it is
    /// committed: never to replace a committed expectation.
    func testTheGoldenScenarioHolds() throws {
        if let draft = ProcessInfo.processInfo.environment["ECONOMY_DEPTH_GOLDEN_NEW"] {
            var fresh = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: draft))) as? [String: Any])
            XCTAssertNil(fresh["expectedFinalState"], "only complete a new fixture, never replace expectations")
            let other = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: GoldenScenarioFixtures.directory.appendingPathComponent("freight.json"))) as? [String: Any])
            fresh["expectedFinalState"] = other["expectedFinalState"]
            // Any answer of its kind stands in for each not yet written.
            let accounts = (other["expectedFinalState"] as? [String: Any])?["accounts"] as Any
            var steps = try XCTUnwrap(fresh["steps"] as? [[String: Any]])
            for index in steps.indices {
                guard let type = (steps[index]["observe"] as? [String: Any])?["type"] as? String else { continue }
                steps[index]["expect"] = type == "accounts" ? ["accounts": accounts] : type == "lineAccounts" ? ["lineDays": [Any]()] : ["found": false]
            }
            fresh["steps"] = steps
            let scenario = try GoldenScenario.decode(JSONSerialization.data(withJSONObject: fresh))
            var world = try scenario.initialState.makeWorld()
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
        let committed = GoldenScenarioFixtures.directory.appendingPathComponent("economy-depth.json")
        XCTAssertEqual(try GoldenScenario.decode(Data(contentsOf: committed)).differences(), [])
    }
}

private extension GameWorld {
    /// Every train off its line and the track, so that a station may go.
    mutating func stopTrainServiceIfNeeded() throws {
        for id in trains.map(\.id) {
            if assignedLine(of: id) != nil { try unassignTrain(id) }
            if train(id: id)?.execution != nil { try stopTrainService(id) }
            if train(id: id)?.position != nil { try unplaceTrain(id) }
        }
    }
}
