import Foundation
@testable import GameCore
import XCTest

/// Decision 1854: the stations' storeys and links, the underground malls,
/// their books and save version 132.
final class UndergroundMallTests: XCTestCase {
    private typealias Rules = UndergroundRules
    private static let unit = WorldCoordinate.unitsPerMetre
    private static let row: Int64 = 40_960
    /// The stations' columns, 320 m apart.
    private static let columns: [Int64] = [20_480, 40_960, 61_440]

    private let a = StationID(rawValue: 1)
    private let b = StationID(rawValue: 2)
    private let c = StationID(rawValue: 3)
    /// On the surface.
    private let d = StationID(rawValue: 4)
    private let first = UndergroundMallID(rawValue: 1)

    /// A, B and C in a tunnel `depth` world units under the ground (13 m, as
    /// a real line's), and D on surface track 160 m south of B. Managed, no
    /// line accounts, so a station's people are twice its trips.
    private func world(depth: Int64 = 832, balance: Money = 100_000_000_000, trips: Int64 = 10_000) throws -> GameWorld {
        var world = GameWorld(
            bounds: try WorldBounds(width: 98_304, height: 81_920), economy: fixtureEconomy(balance: balance + 1_000_000, costs: testCosts)
        )
        func track(_ y: Int64, z: Int64) throws -> TrackEdgeID {
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: y, z: z))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 71_680, y: y, z: z))
            return try world.buildTrackEdge(from: from, to: to, structure: z < 0 ? .tunnel : .surface)
        }
        let tunnel = try track(Self.row, z: -depth)
        let surface = try track(Self.row + 160 * Self.unit, z: 0)
        for (name, x) in zip(["A", "B", "C"], Self.columns) {
            let id = try world.buildStation(named: name, at: PlanPoint(x: x, y: Self.row)).id
            try world.addTrackPlatform(id, on: tunnel, from: x - 10_240 - 1_280, to: x - 10_240 + 1_280)
        }
        let d = try world.buildStation(named: "D", at: PlanPoint(x: Self.columns[1], y: Self.row + 160 * Self.unit)).id
        try world.addTrackPlatform(d, on: surface, from: 29_440, to: 32_000)
        try world.createLine(named: "Tube", stops: [a, b, c])
        for id in [a, b, c] { try world.setStationDemand(id, to: StationDemand(kind: .office, dailyTrips: trips)) }
        world.setEconomyMode(.management)
        world.setSpeed(.normal)
        world.economy = GameEconomy(balance: balance, costs: world.economy.costs)
        return world
    }

    private func point(_ x: Int64, _ y: Int64 = 0) -> PlanPoint { PlanPoint(x: x, y: Self.row + y) }

    /// Straight from station `i` to station `j` of A, B, C.
    private func street(_ i: Int, _ j: Int, offset: Int64 = 0) -> [PlanPoint] {
        [point(Self.columns[i], offset), point(Self.columns[j], offset)]
    }

    private func roundTrip(_ world: GameWorld) throws -> GameWorld {
        try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
    }

    private func bytes(_ world: GameWorld) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(SavedGame(world: world))
    }

    /// `change` is refused with `error` and leaves the world as it was.
    private func refuses(_ world: GameWorld, _ error: GameError, line: UInt = #line, _ change: (inout GameWorld) throws -> Void) {
        var copy = world
        XCTAssertThrowsGameError(try change(&copy), error, line: line)
        XCTAssertEqual(copy, world, "a refused command changes nothing", line: line)
    }

    // MARK: - The stack

    /// Nothing is added to ``GameWorld`` itself (decision 590): 2,784 bytes
    /// before decision 1854 and after it, on Linux and macOS alike.
    func testTheWorldIsNoLargerOnTheStack() throws {
        print("[UndergroundMallTests] GameWorld size=\(MemoryLayout<GameWorld>.size) UndergroundLedger=\(MemoryLayout<UndergroundLedger>.size)")
        XCTAssertLessThanOrEqual(MemoryLayout<GameWorld>.size, 2_784)
        XCTAssertEqual(MemoryLayout<WorldExtrasBox?>.size, MemoryLayout<Int>.size)
        XCTAssertNil(try world().worldExtrasBox, "a world with nothing underground keeps no box")
    }

    /// The box keeps the three things it holds apart, copies are values, and
    /// a world whose last link went with its station has no box again.
    func testTheBoxKeepsEachPartAndCopiesAreValues() throws {
        let plain = try world()
        var built = plain
        try built.addVerticalLink(at: d, from: .ground, to: .b1, kind: .stairs)
        XCTAssertEqual(plain.underground, .empty)
        XCTAssertNotEqual(built, plain)
        let ledger = built.underground
        built.setEconomyDepth(true, seed: 3)
        built.setRuleModifiers(.sandbox)
        XCTAssertEqual(built.underground, ledger)
        XCTAssertTrue(built.economyDepth)
        try built.addVerticalLink(at: d, from: .ground, to: .b1, kind: .accessibleLift)
        XCTAssertTrue(built.economyDepth)
        XCTAssertEqual(built.ruleModifiers, .sandbox)
        built.setEconomyDepth(false)
        built.setRuleModifiers(.standard)
        XCTAssertNotNil(built.worldExtrasBox)
        XCTAssertEqual(built.underground[d]?.links.count, 2)
        try built.removeStation(d)
        XCTAssertNil(built.worldExtrasBox)
        XCTAssertFalse(built.accounts.assets.contains { $0.kind == .verticalLink })
    }

    /// A train counted for a contract writes the box afresh: what is
    /// underground stays in it.
    func testCountingAContractsTrainsKeepsWhatIsUnderground() throws {
        var world = try world()
        try world.addVerticalLink(at: a, from: .ground, to: .b1, kind: .stairs)
        world.setEconomyDepth(true)
        let line = try XCTUnwrap(world.lines.first)
        var contract = GovernmentContract(id: 1, kind: .ruralBranch, line: line.id, reward: Money(900_000_000), offeredDay: 0)
        contract.acceptedAt = world.clock.now
        world.economyDepthState!.active = [contract]
        let ledger = world.underground
        var train = Train(id: TrainID(rawValue: 1), name: "T")
        train.timetable = [a, b, c].map { ScheduledStop(station: $0, arrival: .zero, departure: .zero) }
        world.countContractDeparture(of: train, from: 0, on: line)
        XCTAssertEqual(world.economyDepthState?.active.first?.runsToday, 1)
        XCTAssertEqual(world.underground, ledger)
        XCTAssertNotEqual(ledger, .empty)
    }

    // MARK: - Storeys and links

    func testAStationHasTheStoreysItsPlatformsReach() throws {
        let deepest: [(Int64, StationLevelKind)] = [(832, .b3), (640, .b2), (64, .b1)]
        for (depth, last) in deepest {
            let levels = Set(StationLevelKind.allCases.filter { $0 <= last })
            let world = try world(depth: depth)
            XCTAssertEqual(world.stationLevels(of: a), levels, "\(depth)")
            XCTAssertTrue(world.hasUndergroundAccess(a))
        }
        let world = try world()
        XCTAssertEqual(world.stationLevels(of: d), [.ground, .b1], "any station may dig an entrance")
        XCTAssertFalse(world.hasUndergroundAccess(d))
        XCTAssertEqual(world.stationLevels(of: StationID(rawValue: 99)), [])
    }

    func testLinksCostWhatTheyDoAndAddRoom() throws {
        var world = try world()
        let table: [(VerticalLinkKind, Int64, Int64, Int64?, Int64)] = [
            (.stairs, 2_000_000, 50, 30, 50), (.escalator, 8_000_000, 300, 20, 250),
            (.directEscalator, 25_000_000, 700, 12, 500), (.accessibleLift, 12_000_000, 400, nil, 0),
        ]
        var room: Int64 = 4_000
        for (kind, dollars, upkeep, seconds, capacity) in table {
            XCTAssertEqual(kind.price, Money(dollars * 100))
            XCTAssertEqual(kind.upkeep, Money(upkeep * 100))
            XCTAssertEqual(kind.secondsPerStep, seconds)
            let before = world.economy.balance
            // Either way round.
            try world.addVerticalLink(at: a, from: .b2, to: .ground, kind: kind)
            XCTAssertEqual(before - world.economy.balance, Money(dollars * 100))
            room += capacity
            XCTAssertEqual(world.stationCapacity(of: a), room)
        }
        XCTAssertEqual(world.underground[a]?.levels, [.b2])
        XCTAssertEqual(world.underground[a]?.links.map(\.kind), table.map(\.0))
        XCTAssertTrue(world.underground[a]!.links.allSatisfy { $0.upper == .ground && $0.lower == .b2 })
        XCTAssertEqual(world.stationCapacity(of: b), 4_000)
        XCTAssertEqual(world.accounts.assets.filter { $0.kind == .verticalLink && $0.owner == a.rawValue }.map(\.cost), table.map { Money($0.1 * 100) })
        XCTAssertEqual(AssetRecord.Kind.verticalLink.assetClass, .stations)
        XCTAssertNil(world.invariantViolation())
    }

    /// Eight of a kind, and 4,000 more people however many links.
    func testLinksHaveTheirLimits() throws {
        var world = try world()
        for _ in 0..<8 { try world.addVerticalLink(at: a, from: .ground, to: .b2, kind: .directEscalator) }
        XCTAssertEqual(world.undergroundCapacity(of: a), 4_000)
        refuses(world, .verticalLinkLimitReached(limit: 8)) { try $0.addVerticalLink(at: self.a, from: .ground, to: .b1, kind: .directEscalator) }
        for _ in 0..<8 { try world.addVerticalLink(at: a, from: .ground, to: .b1, kind: .escalator) }
        XCTAssertEqual(world.undergroundCapacity(of: a), 4_000)
        XCTAssertEqual(world.stationCapacity(of: a), 8_000)
        XCTAssertEqual(world.expandedStationCapacities, [a: 8_000])
        XCTAssertNil(world.invariantViolation())
        XCTAssertEqual(try roundTrip(world), world)
    }

    func testARefusedLinkChangesNothing() throws {
        let world = try world()
        let missing = StationID(rawValue: 99)
        refuses(world, .unknownStation(missing)) { try $0.addVerticalLink(at: missing, from: .ground, to: .b1, kind: .stairs) }
        refuses(world, .invalidVerticalLink) { try $0.addVerticalLink(at: self.a, from: .b1, to: .b1, kind: .stairs) }
        refuses(world, .stationLevelMissing(d, .b2)) { try $0.addVerticalLink(at: self.d, from: .b2, to: .b1, kind: .stairs) }
        refuses(world, .stationLevelMissing(d, .b2)) { try $0.addVerticalLink(at: self.d, from: .b2, to: .b3, kind: .stairs) }
        let poor = try self.world(balance: 799_999_999)
        refuses(poor, .insufficientFunds(required: 800_000_000, available: 799_999_999)) {
            try $0.addVerticalLink(at: self.a, from: .ground, to: .b1, kind: .escalator)
        }
    }

    /// Four steps of 4 m between the street and a platform 13 m down: 120 s
    /// by the stairs, 80 by escalators all the way, 48 by a direct one; a
    /// lift, or an escalator to nowhere on the way, saves none.
    func testEscalatorsShortenAChangeOfTrains() throws {
        var world = try world()
        let from = try world.buildTrackNode(at: WorldCoordinate(x: 10_240, y: Self.row - 1_280))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: 71_680, y: Self.row - 1_280))
        let surface = try world.buildTrackEdge(from: from, to: to)
        try world.addTrackPlatform(a, on: surface, from: 8_960, to: 11_520)
        let platforms = world.trackPlatforms(of: a)
        let up = try XCTUnwrap(platforms.first { $0.edge == surface }), down = try XCTUnwrap(platforms.first { $0.edge != surface })
        XCTAssertEqual(world.stationLevel(of: up), .ground)
        XCTAssertEqual(world.stationLevel(of: down), .b3)
        func climb(_ world: GameWorld) throws -> Int64 {
            let there = try XCTUnwrap(world.platformChange(from: up, to: down)), back = try XCTUnwrap(world.platformChange(from: down, to: up))
            XCTAssertEqual(there, back)
            XCTAssertEqual(there.kind, .otherLevel)
            return there.climbSeconds
        }
        XCTAssertEqual(try climb(world), 120)
        world.setPassengerRoutingMode(.network)
        try world.advance(ticks: 1)
        XCTAssertFalse(world.passengerPlan.plan == nil)
        try world.addVerticalLink(at: a, from: .ground, to: .b3, kind: .accessibleLift)
        XCTAssertTrue(world.passengerPlan.plan == nil, "the riders' ways are worked out again")
        try world.addVerticalLink(at: a, from: .ground, to: .b3, kind: .stairs)
        XCTAssertEqual(try climb(world), 120)
        for (upper, lower) in [(StationLevelKind.ground, StationLevelKind.b1), (.b1, .b2), (.b2, .b3)] {
            try world.addVerticalLink(at: a, from: upper, to: lower, kind: .escalator)
        }
        XCTAssertEqual(try climb(world), 80)
        try world.addVerticalLink(at: a, from: .ground, to: .b3, kind: .directEscalator)
        XCTAssertEqual(try climb(world), 48)
    }

    /// More wait at a station with escalators, and such a save loads.
    func testMoreWaitAtAStationWithEscalators() throws {
        var world = try world(trips: 60_000)
        try world.addVerticalLink(at: a, from: .ground, to: .b3, kind: .escalator)
        try world.setLineServiceWindow(LineID(rawValue: 1), to: .allDay)
        try world.advance(ticks: 1_440)
        let waiting = Dictionary(uniqueKeysWithValues: world.passengers.map { ($0.station, $0.waitingCount) })
        XCTAssertEqual(waiting[a], 4_250)
        XCTAssertEqual(waiting[b], 4_000)
        XCTAssertEqual(try roundTrip(world), world)
    }

    // MARK: - Building malls

    func testAMallIsBuiltPaidForAndKept() throws {
        var world = try world()
        let before = world.economy.balance
        // From B to A: kept from A to B.
        let mall = try world.buildUndergroundMall(from: b, to: a, path: street(1, 0), style: .shops)
        XCTAssertEqual(mall, UndergroundMallSegment(id: first, a: a, b: b, path: street(0, 1), level: .b1, bays: 6, style: .shops, builtDay: 0))
        XCTAssertEqual(world.underground.malls, [mall])
        XCTAssertEqual(world.underground.nextMallID, 2)
        XCTAssertEqual(world.underground.stations.map(\.station), [a, b])
        XCTAssertEqual(world.underground[a]?.levels, [.b1])
        XCTAssertEqual(before - world.economy.balance, Money(6 * 400_000_000))
        let asset = try XCTUnwrap(world.accounts.assets.first { $0.kind == .undergroundMall })
        XCTAssertEqual(asset.owner, 1)
        XCTAssertEqual(asset.cost, Money(2_400_000_000))
        XCTAssertEqual(asset.kind.assetClass, .buildings)
        XCTAssertEqual(asset.kind.assetClass.lifeDays, 30 * 360)
        XCTAssertNil(world.invariantViolation())
        XCTAssertEqual(try roundTrip(world), world)

        XCTAssertEqual(Rules.price(bays: 20, level: .b1, style: .passage), Money(5_000_000_000))
        XCTAssertEqual(Rules.price(bays: 1, level: .b2, style: .shops), Money(520_000_000))
    }

    /// The shortest, 50 m, has a bay; the longest, 1 km, twenty.
    func testAMallsLengthAndBays() throws {
        var world = try world()
        func path(_ metres: Int64) -> [PlanPoint] {
            // South, east and north again, from A to B, 320 m of it east.
            let down = (metres - 320) * Self.unit / 2
            return down <= 0 ? [point(20_480), point(20_480 + metres * Self.unit)]
                : [point(20_480), point(20_480, down), point(40_960, down), point(40_960)]
        }
        refuses(world, .invalidUndergroundMall) { try $0.buildUndergroundMall(from: self.a, to: self.a, path: path(49), style: .shops) }
        refuses(world, .invalidUndergroundMall) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: path(1_001), style: .shops) }
        XCTAssertEqual(try world.buildUndergroundMall(from: a, to: b, path: path(1_000), style: .shops).bays, 20)
        // Back within reach of the station it left: one station, once.
        world = try self.world()
        XCTAssertEqual(try world.buildUndergroundMall(from: a, to: a, path: path(50), style: .shops).bays, 1)
        XCTAssertEqual(world.underground.stations.map(\.station), [a])
        XCTAssertNil(world.invariantViolation())
    }

    func testARefusedMallChangesNothing() throws {
        let world = try world()
        let missing = StationID(rawValue: 99)
        refuses(world, .unknownStation(missing)) { try $0.buildUndergroundMall(from: self.a, to: missing, path: self.street(0, 1), style: .shops) }
        for level in [StationLevelKind.ground, .b3] {
            refuses(world, .invalidUndergroundMall) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), level: level, style: .shops) }
        }
        let start = point(20_480), end = point(40_960)
        let bad: [[PlanPoint]] = [
            [], [start],
            [start] + (1...15).map { point(20_480 + $0 * 1_280) } + [end], // 17 points
            [start, start, end], // a point twice
            [start, point(40_960, 640), point(30_720), end], // turns back
            [start, point(30_720), point(30_720, -5_120), point(25_600, -5_120), point(25_600, 5_120), point(40_960, 5_120)], // across itself
            [start, point(20_480, -50_000)], // off the world
            [point(20_480 + 201 * Self.unit), end], // starts too far away
            [start, point(40_960 + 201 * Self.unit)], // ends too far away
        ]
        for path in bad {
            refuses(world, .invalidUndergroundMall) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: path, style: .shops) }
        }
        let poor = try self.world(balance: 2_399_999_999)
        refuses(poor, .insufficientFunds(required: 2_400_000_000, available: 2_399_999_999)) {
            try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), style: .shops)
        }
    }

    /// A station on the surface joins a mall once it has a way down.
    func testASurfaceStationNeedsAWayDown() throws {
        var world = try world()
        let south = [point(40_960), point(40_960, 160 * Self.unit)]
        refuses(world, .stationHasNoUndergroundAccess(d)) { try $0.buildUndergroundMall(from: self.b, to: self.d, path: south, style: .passage) }
        try world.addVerticalLink(at: d, from: .ground, to: .b1, kind: .stairs)
        try world.buildUndergroundMall(from: b, to: d, path: south, style: .passage)
        XCTAssertEqual(world.stationLevels(of: d), [.ground, .b1])
    }

    func testDepotsAndSignalStationsTakeNoneAndABuiltStationStaysOne() throws {
        var world = try world()
        let e = try world.buildStation(named: "E", at: PlanPoint(x: 61_440, y: 71_680)).id
        try world.setStationDepot(e, to: true)
        refuses(world, .stationIsDepot(e)) { try $0.addVerticalLink(at: e, from: .ground, to: .b1, kind: .stairs) }
        refuses(world, .stationIsDepot(e)) { try $0.buildUndergroundMall(from: self.a, to: e, path: self.street(0, 1), style: .shops) }
        try world.setStationDepot(e, to: false)
        try world.setStationSignal(e, to: true)
        refuses(world, .stationIsSignal(e)) { try $0.addVerticalLink(at: e, from: .ground, to: .b1, kind: .stairs) }
        refuses(world, .stationIsSignal(e)) { try $0.buildUndergroundMall(from: e, to: self.a, path: self.street(0, 1), style: .shops) }
        XCTAssertEqual(world.stationLevels(of: e), [])
        try world.setStationSignal(e, to: false)
        try world.addVerticalLink(at: e, from: .ground, to: .b1, kind: .stairs)
        refuses(world, .stationHasUnderground(e)) { try $0.setStationDepot(e, to: true) }
        refuses(world, .stationHasUnderground(e)) { try $0.setStationSignal(e, to: true) }
    }

    /// 6 m from the rails is far enough, a unit less is not; another storey
    /// may do.
    func testAMallKeepsSixMetresFromATunnel() throws {
        var clear = try world(depth: 256 + 384)
        XCTAssertNoThrow(try clear.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops))
        let near = try world(depth: 256 + 383)
        refuses(near, .undergroundMallNearTunnel(.edge(1))) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), style: .shops) }
        let deep = try world()
        refuses(deep, .undergroundMallNearTunnel(.edge(1))) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), level: .b2, style: .shops) }
        // Crossing it is as near as running along it; 12 m beside it is not.
        refuses(deep, .undergroundMallNearTunnel(.edge(1))) {
            try $0.buildUndergroundMall(from: self.a, to: self.a, path: [self.point(20_480, -2_000), self.point(20_480, 2_000)], level: .b2, style: .shops)
        }
        var beside = deep
        XCTAssertNoThrow(try beside.buildUndergroundMall(from: a, to: b, path: street(0, 1, offset: 12 * Self.unit), level: .b2, style: .shops))
        XCTAssertEqual(beside.underground[a]?.levels, [.b2])
        // A tunnel shallower than the mall counts as well.
        let shallow = try world(depth: 128)
        refuses(shallow, .undergroundMallNearTunnel(.edge(1))) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), style: .shops) }
    }

    /// Malls of one storey do not lie over each other, but meet at a station
    /// both join; on two storeys they do not matter to each other.
    func testMallsOfOneStoreyDoNotOverlap() throws {
        var world = try world(depth: 1_280)
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        refuses(world, .undergroundMallOverlaps(first)) { try $0.buildUndergroundMall(from: self.a, to: self.b, path: self.street(0, 1), style: .passage) }
        refuses(world, .undergroundMallOverlaps(first)) { try $0.buildUndergroundMall(from: self.b, to: self.a, path: self.street(1, 0, offset: 15 * Self.unit), style: .passage) }
        // Across its middle.
        refuses(world, .undergroundMallOverlaps(first)) {
            try $0.buildUndergroundMall(from: self.a, to: self.b, path: [self.point(30_720, -2_560), self.point(30_720, 2_560)], style: .passage)
        }
        XCTAssertNoThrow(try world.buildUndergroundMall(from: b, to: c, path: street(1, 2), style: .shops), "on from B")
        XCTAssertNoThrow(try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), level: .b2, style: .passage), "a storey down")
        XCTAssertNoThrow(try world.buildUndergroundMall(from: a, to: b, path: street(0, 1, offset: 16 * Self.unit), style: .passage), "beside it")
        XCTAssertEqual(world.underground.malls.map(\.id.rawValue), [1, 2, 3, 4])
        XCTAssertEqual(world.underground[a]?.levels, [.b1, .b2])
        XCTAssertNil(world.invariantViolation())
        XCTAssertEqual(try roundTrip(world), world)
    }

    // MARK: - Demolishing

    func testDemolishingWritesTheMallOffAndGivesNothingBack() throws {
        var world = try world()
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        // The day is settled as the next one's first minute begins.
        try world.advance(ticks: 1_441)
        let asset = try XCTUnwrap(world.accounts.assets.first { $0.kind == .undergroundMall })
        XCTAssertEqual(asset.depreciation, Money(2_400_000_000 / 10_800))
        let balance = world.economy.balance
        let day = world.dayIndex(of: world.clock.now)
        try world.demolishUndergroundMall(first)
        XCTAssertEqual(world.economy.balance, balance)
        XCTAssertEqual(world.accounts.capitalDays.last { $0.day == day }?.writeOff, asset.bookValue)
        XCTAssertFalse(world.accounts.assets.contains { $0.kind == .undergroundMall })
        XCTAssertEqual(world.underground.stations, [])
        refuses(world, .unknownUndergroundMall(first)) { try $0.demolishUndergroundMall(self.first) }
        XCTAssertEqual(try roundTrip(world), world, "the next ID is kept")
        XCTAssertEqual(try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops).id.rawValue, 2)
    }

    /// Removing a station takes its links and malls with it, and leaves the
    /// other station's own links.
    func testRemovingAStationTakesWhatIsUnderIt() throws {
        var world = try world()
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        try world.buildUndergroundMall(from: b, to: c, path: street(1, 2), style: .shops)
        try world.addVerticalLink(at: a, from: .ground, to: .b2, kind: .escalator)
        try world.addVerticalLink(at: b, from: .ground, to: .b1, kind: .escalator)
        try world.removeStation(b)
        XCTAssertEqual(world.underground.malls, [])
        XCTAssertEqual(world.underground.stations.map(\.station), [a])
        XCTAssertEqual(world.underground[a]?.levels, [.b2])
        XCTAssertEqual(world.accounts.assets.filter { $0.kind == .undergroundMall || $0.kind == .verticalLink }.map(\.owner), [a.rawValue])
        XCTAssertNil(world.invariantViolation())
        XCTAssertEqual(try roundTrip(world), world)
    }

    // MARK: - Takings

    /// `200 × P × H ÷ (P + H)` cents, H 2,000 a bay, in whole dollars.
    func testTakingsNearABaysMost() {
        XCTAssertEqual(Rules.takings(walkers: 0, bays: 6), .zero)
        XCTAssertEqual(Rules.takings(walkers: 12_000, bays: 6), Money(1_200_000))
        XCTAssertEqual(Rules.takings(walkers: 10_000, bays: 8), Money(200 * 6_153))
        XCTAssertLessThan(Rules.takings(walkers: .max, bays: 20), Money(200 * 40_000))
        XCTAssertEqual(Rules.takings(walkers: 5_000, bays: 0), .zero)
        // Nothing a mall can take in a day pays it back within 1,000 days.
        let bay = Rules.takings(walkers: .max, bays: 1) - UndergroundMallStyle.shops.upkeepPerBay
        XCTAssertGreaterThan(UndergroundMallStyle.shops.pricePerBay.amount / bay.amount, 1_000)
    }

    /// Those who bought something in a station's own shops are not counted
    /// again, and its malls share the rest.
    func testNobodyIsCountedTwice() throws {
        var world = try world(depth: 1_280)
        world.setWeeklyDemand(false)
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        let people = world.stationCommercePeople(of: a, onDay: 0)
        XCTAssertGreaterThan(people, 0)
        XCTAssertEqual(world.stationCommercePeople(of: b, onDay: 0), people)
        XCTAssertEqual(world.undergroundMallDay(of: first, onDay: 0).walkers, 2 * (people * 500 / 1_000))
        // The station's own shops take their customers out.
        try world.buildStationCommerce(at: a)
        let shoppers = StationCommerceLevel.convenienceStore.customers(people: people)
        XCTAssertGreaterThan(shoppers, 0)
        XCTAssertEqual(world.undergroundMallDay(of: first, onDay: 0).walkers, (people - shoppers) * 500 / 1_000 + people * 500 / 1_000)
        XCTAssertEqual(world.stationCommerceDay(of: a, onDay: 0).people, people, "the shops' own day is as it was")
        // A second mall of as many bays halves B's between them; a passage
        // takes none.
        let second = try world.buildUndergroundMall(from: b, to: c, path: street(1, 2), style: .shops).id
        let passage = try world.buildUndergroundMall(from: b, to: c, path: street(1, 2), level: .b2, style: .passage).id
        let half = people * 500 / 1_000 / 2
        XCTAssertEqual(world.undergroundMallDay(of: first, onDay: 0).walkers, (people - shoppers) * 500 / 1_000 + half)
        XCTAssertEqual(world.undergroundMallDay(of: second, onDay: 0).walkers, half + people * 500 / 1_000)
        XCTAssertEqual(world.undergroundMallDay(of: passage, onDay: 0), UndergroundMallDay(walkers: 0, takings: .zero, upkeep: Money(6 * 15_000)))
        // Nobody goes by a closed station.
        try world.setStationOperationMode(b, to: .closed)
        XCTAssertEqual(world.undergroundMallDay(of: first, onDay: 0).walkers, (people - shoppers) * 500 / 1_000)
        XCTAssertEqual(world.undergroundMallDay(of: UndergroundMallID(rawValue: 9), onDay: 0).upkeep, .zero)
    }

    func testMidnightSettlesOneRow() throws {
        var world = try world()
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        try world.addVerticalLink(at: a, from: .ground, to: .b1, kind: .escalator)
        try world.addVerticalLink(at: b, from: .ground, to: .b1, kind: .accessibleLift)
        let expected = world.undergroundMallDay(of: first, onDay: 0)
        XCTAssertGreaterThan(expected.takings, .zero)
        XCTAssertEqual(expected.upkeep, Money(240_000))
        try world.advance(ticks: 1_441)
        let rows = world.accounts.entries.filter { $0.kind == .dailyUnderground }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.breakdown, [
            LedgerLine(item: .undergroundMallRevenue, amount: expected.takings),
            LedgerLine(item: .undergroundMallUpkeep, amount: Money(-240_000)),
            LedgerLine(item: .verticalLinkUpkeep, amount: Money(-70_000)),
        ])
        XCTAssertEqual(rows.first?.amount, expected.net - Money(70_000))
        let account = try XCTUnwrap(world.accounts.days.first { $0.day == 0 })
        XCTAssertEqual(account.propertyRevenue, expected.takings)
        XCTAssertEqual(account.propertyCost, Money(240_000))
        XCTAssertGreaterThanOrEqual(account.maintenanceCost, Money(70_000))
        XCTAssertEqual(world.balanceSheet().buildings.cost, Money(2_400_000_000))
        XCTAssertNil(world.invariantViolation())
    }

    /// Decision 2194: every amount is whole dollars under any modifier. Six
    /// bays at 333 thousandths are NT$799.20 and the two links NT$233.10.
    func testTheDayIsWholeDollarsUnderAModifier() throws {
        var world = try world()
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        try world.addVerticalLink(at: a, from: .ground, to: .b1, kind: .escalator)
        try world.addVerticalLink(at: b, from: .ground, to: .b1, kind: .accessibleLift)
        world.setRuleModifiers(WorldRuleModifiers(revenueMultiplierPermille: 777, maintenanceCostMultiplierPermille: 333))
        try world.advance(ticks: 1_441)
        let row = try XCTUnwrap(world.accounts.entries.last { $0.kind == .dailyUnderground })
        XCTAssertEqual(row.breakdown.dropFirst(), [
            LedgerLine(item: .undergroundMallUpkeep, amount: Money(-79_900)),
            LedgerLine(item: .verticalLinkUpkeep, amount: Money(-23_300)),
        ])
        XCTAssertGreaterThan(row.breakdown[0].amount, .zero)
        XCTAssertEqual(row.breakdown[0].amount.amount % 100, 0)
        XCTAssertEqual(row.amount.amount % 100, 0)
    }

    /// Free play keeps no books: nothing is settled and nothing recorded.
    func testFreePlaySettlesNothing() throws {
        var world = try world()
        world.setEconomyMode(.free)
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        let assets = world.accounts.assets.count
        try world.advance(ticks: 1_441)
        XCTAssertFalse(world.accounts.entries.contains { $0.kind == .dailyUnderground })
        XCTAssertFalse(world.accounts.assets.contains { $0.kind == .undergroundMall })
        XCTAssertEqual(world.accounts.assets.count, assets)
    }

    // MARK: - Determinism

    /// The same commands give the same bytes; one advance is its minutes,
    /// saved and opened on the way.
    func testAnAdvanceIsItsMinutesAndTheSameBytes() throws {
        func play() throws -> GameWorld {
            var world = try world(depth: 1_280)
            for (upper, lower) in [(StationLevelKind.b2, StationLevelKind.b3), (.ground, .b1), (.b1, .b2)] {
                try world.addVerticalLink(at: a, from: upper, to: lower, kind: .escalator)
            }
            try world.buildUndergroundMall(from: b, to: c, path: street(1, 2), level: .b2, style: .shops)
            try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
            return world
        }
        var whole = try play()
        var steps = try play()
        XCTAssertEqual(try bytes(whole), try bytes(steps))
        XCTAssertTrue(String(decoding: try bytes(whole), as: UTF8.self).contains("\"levels\":[1,2,3]"), "the storeys from the top down")
        try whole.advance(ticks: 3_240)
        for _ in 0..<9 {
            for _ in 0..<360 { try steps.advance(ticks: 1) }
            steps = try roundTrip(steps)
        }
        XCTAssertEqual(whole, steps)
        XCTAssertEqual(try bytes(whole), try bytes(steps))
        XCTAssertEqual(whole.accounts.entries.filter { $0.kind == .dailyUnderground }.count, 2)
    }

    // MARK: - Saves

    /// A world with nothing underground is saved without the key, and every
    /// save up to version 131 has nothing there.
    func testEarlierSavesHaveNothingUnderground() throws {
        XCTAssertFalse(String(decoding: try bytes(try world()), as: UTF8.self).contains("underground"))
        let url = SavedGameTests.fixtures.appendingPathComponent("v131-economy-depth.json")
        let old = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: url)).world
        XCTAssertEqual(old.underground, .empty)
        XCTAssertTrue(old.economyDepth, "what it had in the box is there")
        let again = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes(old)) as? [String: Any])
        XCTAssertEqual(again["saveVersion"] as? Int, SavedGame.currentVersion)
        XCTAssertNil((again["world"] as? [String: Any])?["underground"])
        XCTAssertEqual(try roundTrip(old), old)
    }

    func testABrokenSaveIsRefused() throws {
        var world = try world()
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        try world.addVerticalLink(at: a, from: .ground, to: .b2, kind: .escalator)
        let good = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes(world)) as? [String: Any])
        func loads(_ change: (inout [String: Any]) -> Void) throws -> Bool {
            var save = good
            var inner = try XCTUnwrap(save["world"] as? [String: Any])
            var ledger = try XCTUnwrap(inner["underground"] as? [String: Any])
            change(&ledger)
            inner["underground"] = ledger
            save["world"] = inner
            return (try? JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: save))) != nil
        }
        func edit(_ key: String, _ index: Int, _ change: @escaping (inout [String: Any]) -> Void) -> (inout [String: Any]) -> Void {
            { ledger in
                var items = ledger[key] as! [[String: Any]]
                change(&items[index])
                ledger[key] = items
            }
        }
        XCTAssertTrue(try loads { _ in })
        XCTAssertFalse(try loads { $0 = ["nextMallID": 1] }, "written only when there is something")
        XCTAssertFalse(try loads { $0["nextMallID"] = 1 })
        XCTAssertFalse(try loads { $0["malls"] = nil }, "its asset record names it")
        XCTAssertFalse(try loads { $0["stations"] = nil })
        XCTAssertFalse(try loads { $0["stations"] = Array(($0["stations"] as! [Any]).reversed()) })
        XCTAssertFalse(try loads(edit("malls", 0) { $0["bays"] = 20 }))
        XCTAssertFalse(try loads(edit("malls", 0) { $0["level"] = 3 }))
        XCTAssertFalse(try loads(edit("malls", 0) { $0["a"] = 2; $0["b"] = 1 }))
        XCTAssertFalse(try loads(edit("malls", 0) { $0["b"] = 99 }))
        XCTAssertFalse(try loads(edit("malls", 0) { $0["builtDay"] = 5 }))
        XCTAssertFalse(try loads(edit("malls", 0) { $0["path"] = [["x": 0, "y": 0], ["x": Int64.max, "y": Int64.max]] }))
        XCTAssertFalse(try loads(edit("stations", 0) { $0["levels"] = [1] }))
        XCTAssertFalse(try loads(edit("stations", 0) { $0["links"] = [["upper": 2, "lower": 0, "kind": "escalator", "builtDay": 0]] }))
        XCTAssertFalse(try loads(edit("stations", 0) {
            $0["links"] = [[String: Any]](repeating: ["upper": 0, "lower": 2, "kind": "escalator", "builtDay": 0], count: 9)
        }))
    }

    /// Version 132's fixture: two malls and links under four stations, a day
    /// and a half on. Written with `UNDERGROUND_SAVE_NEW=1` by the build
    /// that first made it.
    func testTheVersion132SaveKeepsWhatIsUnderground() throws {
        var world = try world(depth: 1_280)
        try world.addVerticalLink(at: d, from: .ground, to: .b1, kind: .stairs)
        try world.addVerticalLink(at: a, from: .ground, to: .b1, kind: .escalator)
        try world.addVerticalLink(at: a, from: .ground, to: .b3, kind: .directEscalator)
        try world.addVerticalLink(at: b, from: .b3, to: .ground, kind: .accessibleLift)
        try world.buildUndergroundMall(from: a, to: b, path: street(0, 1), style: .shops)
        try world.buildUndergroundMall(from: c, to: b, path: street(2, 1), level: .b2, style: .shops)
        try world.demolishUndergroundMall(first)
        try world.buildUndergroundMall(
            from: d, to: b, path: [point(40_960, 160 * Self.unit), point(42_240, 5_120), point(40_960)], style: .passage
        )
        try world.advance(ticks: 1_440 + 720)

        // The file is version 132's, whatever this build writes: never
        // written again under a later version's name.
        let url = SavedGameTests.fixtures.appendingPathComponent("v132-underground-mall.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if ProcessInfo.processInfo.environment["UNDERGROUND_SAVE_NEW"] != nil, SavedGame.currentVersion == 132 {
            try (encoder.encode(SavedGame(world: world)) + Data("\n".utf8)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"saveVersion\" : 132"), "the fixture is a version 132 save")
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(loaded.underground.malls.map(\.id.rawValue), [2, 3])
        XCTAssertEqual(loaded.underground.malls.map(\.style), [.shops, .passage])
        XCTAssertEqual(loaded.underground.nextMallID, 4)
        XCTAssertEqual(loaded.underground.stations.map(\.levels), [[.b1, .b3], [.b1, .b2, .b3], [.b2], [.b1]])
        XCTAssertEqual(loaded.stationCapacity(of: a), 4_750)
        XCTAssertEqual(loaded.accounts.entries.filter { $0.kind == .dailyUnderground }.count, 1)
        // It runs on as the game it was saved from.
        try loaded.advance(ticks: 1_440)
        try world.advance(ticks: 1_440)
        XCTAssertEqual(loaded, world)
    }
}
