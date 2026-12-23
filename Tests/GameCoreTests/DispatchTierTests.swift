@testable import GameCore
import XCTest

/// Decision 1821: which dispatch tier a line is in
/// (``GameWorld/dispatchTier(of:memo:)``), on either side of each limit.
/// Every length is worked out by hand from where the platforms are put
/// (64 units a metre) and written out.
///
///   n1 ────e1──── n2 ──────────────e2────────────── n3 ──e3── n4
///                  └─e4─ n5 ──────────e5────────── n6 ─e6─┘
///
/// All along y = 8192 but e5, 1024 to the north. Between n2 and n3 either
/// way round serves, so e2 is double track; e1 and e3 are the only way
/// there is, single track.
final class DispatchTierTests: XCTestCase {
    /// n2 stands at x = 257,024: e1 is 256,000 long, 4 km.
    private static let e1: Int64 = 256_000
    /// e2 is 1,792,000 long, 28 km.
    private static let e2: Int64 = 1_792_000

    /// The track, and line 1 calling at a platform on each of `stops`, one
    /// after another from the west: where a train going east stops, along
    /// its edge. A train going back stops 64 units west of that, so what is
    /// measured is the way out.
    private func makeWorld(_ stops: [(edge: Int, at: Int64)]) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 2_200_000, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let n2 = 1_024 + Self.e1, n3 = n2 + Self.e2
        for (x, y) in [(1_024, 8_192), (n2, 8_192), (n3, 8_192), (n3 + 64_000, 8_192), (n2 + 32_768, 7_168), (n3 - 32_768, 7_168)] as [(Int64, Int64)] {
            try world.buildTrackNode(at: WorldCoordinate(x: x, y: y))
        }
        for (from, to) in [(1, 2), (2, 3), (3, 4), (2, 5), (5, 6), (6, 3)] {
            try world.buildTrackEdge(from: .node(from), to: .node(to))
        }
        XCTAssertEqual([1, 2].map { world.trackEdge(.edge($0))?.length }, [Self.e1, Self.e2])
        var ids: [StationID] = []
        for (index, stop) in stops.enumerated() {
            let id = try world.buildStation(named: "S\(index)", at: PlanPoint(x: 4_096 + Int64(index) * 8_192, y: 2_048)).id
            try world.addTrackPlatform(id, on: .edge(stop.edge), from: stop.at - 64, to: stop.at)
            ids.append(id)
        }
        try world.createLine(named: "L", stops: ids)
        try world.setTrafficControl(true)
        return world
    }

    private func tier(_ world: GameWorld) throws -> DispatchTier {
        var memo = GameWorld.PathMemo()
        return world.dispatchTier(of: try XCTUnwrap(world.lines.first), memo: &memo)
    }

    private func way(_ world: GameWorld) throws -> GameWorld.DispatchWay? {
        var memo = GameWorld.PathMemo()
        return world.dispatchWay(of: try XCTUnwrap(world.lines.first), memo: &memo)
    }

    /// Runs from stop `from` to stop `to` of a line of `to + 1` or
    /// `from + 1` stops, leaving at each minute of `minutes`.
    private func runs(from: Int, to: Int, at minutes: [Int64], days: Int = LineRun.everyDay) -> [LineRun] {
        minutes.map { minute in
            let calls = abs(to - from) + 1
            return LineRun(from: from, to: to, times: (0..<calls).map {
                LineRunTime(arrival: (minute + Int64($0) * 20) * 60, departure: (minute + Int64($0) * 20) * 60)
            }, days: days)
        }
    }

    // MARK: - Stop spacing

    /// 2 km apart is no longer short: 1 unit less is.
    func testStopsTwoKilometresApart() throws {
        XCTAssertEqual(try tier(makeWorld([(2, 100_000), (2, 100_000 + 127_999)])), .short)
        XCTAssertEqual(try tier(makeWorld([(2, 100_000), (2, 100_000 + 128_000)])), .mid)
    }

    /// The average is over the legs: three stops, 1 km and then 3 km less a
    /// unit apart, are 2 km less half a unit apart on average.
    func testTheAverageIsOverTheLegs() throws {
        let short = try makeWorld([(2, 100_000), (2, 164_000), (2, 355_999)])
        XCTAssertEqual(try way(short), .init(legs: 2, length: 255_999, single: 0, longestSingle: 0))
        XCTAssertEqual(try tier(short), .short)
        XCTAssertEqual(try tier(makeWorld([(2, 100_000), (2, 164_000), (2, 356_000)])), .mid)
    }

    // MARK: - Single track

    /// Single track 3 km long in one piece, all the way, is long; a unit
    /// less is not.
    func testThreeKilometresOfSingleTrack() throws {
        XCTAssertEqual(try tier(makeWorld([(1, 10_000), (1, 10_000 + 192_000)])), .long)
        let under = try makeWorld([(1, 10_000), (1, 10_000 + 191_999)])
        XCTAssertEqual(try way(under), .init(legs: 1, length: 191_999, single: 191_999, longestSingle: 191_999))
        XCTAssertEqual(try tier(under), .mid)
        // Three stops on it, each 1.5 km apart: short but for the single track.
        XCTAssertEqual(try tier(makeWorld([(1, 10_000), (1, 106_000), (1, 202_000)])), .long)
        XCTAssertEqual(try tier(makeWorld([(1, 10_000), (1, 106_000), (1, 201_999)])), .short)
    }

    /// 3 km of single track and 27 km of double: a tenth. Each stop on the
    /// way out from e1 onto e2, the run on e1 from 64,000 to its end at
    /// 256,000 the 3 km.
    func testATenthOfTheWaySingle() throws {
        var tenth = try makeWorld([(1, 64_000), (2, 1_728_000)])
        XCTAssertEqual(try way(tenth), .init(legs: 1, length: 1_920_000, single: 192_000, longestSingle: 192_000))
        // Trains 6 minutes apart, so that stops 30 km apart alone do not
        // make it long.
        let often = runs(from: 0, to: 1, at: [420, 426, 432])
        try tenth.setLineRuns(LineID(rawValue: 1), to: often)
        XCTAssertEqual(try tier(tenth), .long)
        var under = try makeWorld([(1, 64_000), (2, 1_728_001)])
        try under.setLineRuns(LineID(rawValue: 1), to: often)
        XCTAssertEqual(try tier(under), .mid)
    }

    // MARK: - Sparse trains

    /// Stops 5 km apart (320,000) with trains 10 minutes apart are long; a
    /// unit nearer, or trains 9 minutes apart, are not.
    func testFiveKilometresApartWithATrainEveryTenMinutes() throws {
        let line = LineID(rawValue: 1)
        for (apart, minutes, expected) in [
            (320_000, [420, 430, 440], .long), (319_999, [420, 430, 440], .mid), (320_000, [420, 429, 438], .mid),
        ] as [(Int64, [Int64], DispatchTier)] {
            var world = try makeWorld([(2, 100_000), (2, 100_000 + apart)])
            try world.setLineRuns(line, to: runs(from: 0, to: 1, at: minutes))
            XCTAssertEqual(try tier(world), expected, "\(apart) apart, \(minutes)")
        }
    }

    /// The median, the busier end, the day trains are closest, and only
    /// what leaves an end of the line from 07:00 to before 09:00.
    func testThePeakDeparturesOfATimetable() throws {
        let id = LineID(rawValue: 1)
        var world = try makeWorld([(2, 100_000), (2, 420_000), (2, 740_000)])
        let weekdays = 0b011_1110, weekend = 0b100_0001
        for (name, given, sparse) in [
            // Gaps of 2, 10 and 30 minutes: the median is 10.
            ("the median", runs(from: 0, to: 2, at: [420, 422, 432, 462]), true),
            // Gaps of 9 and 10: halfway is 9 and a half.
            ("two in the middle", runs(from: 0, to: 2, at: [420, 429, 439]), false),
            ("the other end", runs(from: 0, to: 2, at: [420, 440]) + runs(from: 2, to: 0, at: [420, 426]), false),
            ("a stop between", runs(from: 0, to: 2, at: [420, 440]) + runs(from: 1, to: 0, at: [420, 426]), true),
            // Ten minutes apart on every day; all of them together, five.
            ("other days", runs(from: 0, to: 2, at: [420, 430], days: weekdays) + runs(from: 0, to: 2, at: [425, 435], days: weekend), true),
            ("the closer day", runs(from: 0, to: 2, at: [420, 440], days: weekdays) + runs(from: 0, to: 2, at: [420, 426], days: weekend), false),
            ("before and after the peak", runs(from: 0, to: 2, at: [414, 419, 420, 540, 545]), true),
            ("one end with none", runs(from: 2, to: 0, at: [420, 426]), false),
        ] as [(String, [LineRun], Bool)] {
            try world.setLineRuns(id, to: given)
            XCTAssertEqual(world.isSparseAtPeak(try XCTUnwrap(world.lines.first)), sparse, name)
            XCTAssertEqual(try tier(world), sparse ? .long : .mid, name)
        }
    }

    /// A line without a timetable goes by its target headway at the peak;
    /// with none it is not known to be sparse.
    func testALineWithoutATimetable() throws {
        let id = LineID(rawValue: 1)
        var world = try makeWorld([(2, 100_000), (2, 420_000)])
        XCTAssertEqual(try tier(world), .mid)
        try world.setLineTargetHeadways(id, to: TargetHeadways(peak: 10, offPeak: 5))
        XCTAssertEqual(try tier(world), .long)
        try world.setLineTargetHeadways(id, to: TargetHeadways(peak: 9, offPeak: 30))
        XCTAssertEqual(try tier(world), .mid)
    }

    // MARK: - High speed, rings, and no way

    func testAHighSpeedLineIsLong() throws {
        var world = try makeWorld([(2, 100_000), (2, 164_000)])
        XCTAssertEqual(try tier(world), .short)
        try world.setLinePerformance(LineID(rawValue: 1), to: .highSpeed)
        XCTAssertEqual(try tier(world), .long)
    }

    /// A ring is short however far apart its stops: three stops on the two
    /// ways between n2 and n3, some 56 km round. It goes round for each
    /// leg, so there is a leg for every stop.
    func testARingIsShort() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 600_000, height: 600_000), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        // A square with rounded corners, as `RingRunsTests`' loop, 64 times
        // as large: 65,536 a straight, so stops far more than 2 km apart.
        let nodes: [(Int64, Int64)] = [(-65_536, -65_536), (0, -65_536), (65_536, -65_536), (131_072, 0), (65_536, 65_536), (0, 65_536), (-65_536, 65_536), (-131_072, 0)]
            .map { ($0.0 + 300_000, $0.1 + 300_000) }
        for (x, y) in nodes { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        let corner: Int64 = 36_195
        let curves: [TrackCurve] = [
            .straight, .straight,
            .cubic(PlanPoint(x: nodes[2].0 + corner, y: nodes[2].1), PlanPoint(x: nodes[3].0, y: nodes[3].1 - corner)),
            .cubic(PlanPoint(x: nodes[3].0, y: nodes[3].1 + corner), PlanPoint(x: nodes[4].0 + corner, y: nodes[4].1)),
            .straight, .straight,
            .cubic(PlanPoint(x: nodes[6].0 - corner, y: nodes[6].1), PlanPoint(x: nodes[7].0, y: nodes[7].1 + corner)),
            .cubic(PlanPoint(x: nodes[7].0, y: nodes[7].1 - corner), PlanPoint(x: nodes[0].0 - corner, y: nodes[0].1)),
        ]
        for (index, curve) in curves.enumerated() {
            try world.buildTrackEdge(from: .node(index + 1), to: .node((index + 1) % 8 + 1), curve: curve)
        }
        var ids: [StationID] = []
        for (index, edge) in [1, 3, 5].enumerated() {
            let id = try world.buildStation(named: "R\(index)", at: PlanPoint(x: 8_192 + Int64(index) * 8_192, y: 8_192)).id
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            try world.addTrackPlatform(id, on: .edge(edge), from: length - 512, to: length)
            ids.append(id)
        }
        let line = try world.createLine(named: "R", stops: ids).id
        XCTAssertEqual(try tier(world), .mid, "there and back between its ends")
        try world.setLineRing(line, to: true)
        let round = try XCTUnwrap(try way(world))
        XCTAssertEqual(round.legs, 3)
        XCTAssertEqual(round.length, world.network.edges.reduce(0) { $0 + $1.length }, "once round")
        XCTAssertEqual(round.single, 0)
        XCTAssertGreaterThan(round.length, 3 * DispatchTier.shortStopSpacing)
        XCTAssertEqual(try tier(world), .short)
    }

    /// A line whose journey cannot be driven, here to a stop with no
    /// platform, is in the middle tier, for which nothing changed.
    func testALineWithNoWayIsMid() throws {
        var world = try makeWorld([(2, 100_000), (2, 164_000)])
        let away = try world.buildStation(named: "Away", at: PlanPoint(x: 100_000, y: 2_048)).id
        let line = try world.createLine(named: "M", stops: [StationID(rawValue: 1), away]).id
        var memo = GameWorld.PathMemo()
        let nowhere = try XCTUnwrap(world.lines.first { $0.id == line })
        XCTAssertNil(world.dispatchWay(of: nowhere, memo: &memo))
        XCTAssertEqual(world.dispatchTier(of: nowhere, memo: &memo), .mid)
    }

    // MARK: - Kept

    /// The tier is kept in the memo, by line.
    func testTheTierIsKept() throws {
        var world = try makeWorld([(2, 100_000), (2, 164_000), (2, 1_700_000)])
        let one = try world.createLine(named: "M", stops: [1, 2].map(StationID.init(rawValue:))).id
        var memo = GameWorld.PathMemo()
        for line in world.lines { _ = world.dispatchTier(of: line, memo: &memo) }
        XCTAssertEqual(memo.lineShapes.compactMapValues(\.tier), [LineID(rawValue: 1): .mid, one: .short])
        memo.lineShapes[one]?.tier = .long
        XCTAssertEqual(world.dispatchTier(of: try XCTUnwrap(world.lines.last), memo: &memo), .long, "not worked out again")
    }
}
