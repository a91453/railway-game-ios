import Foundation
@testable import GameCore
import XCTest

/// Lanes on a four-track line (decision 1304): a run can be of a lane
/// (``RunLane``), and a leg of its line can name a way for each lane, so a
/// fast train and a stopping train that both call at the same two stations
/// one after the other each keep to their own pair of tracks.
///
/// The network, worked by hand: four straight tracks side by side, 256
/// units (4 m, the least spacing) apart, rows 0 to 3 from north to south at
/// y 4,096, 4,352, 4,608 and 4,864, each nine edges through the same ten
/// columns (x 1,024, 5,120, 9,216, 13,312, 29,696, 33,792, 41,984, 46,080,
/// 54,272, 58,368). Row `r`'s edge `i` is edge `9r + i + 1`. Rows 0 and 1
/// are the pair going east, rows 2 and 3 the pair going west.
///
/// The stations stand on the edges 4,096 long: A on edge 0 of every row,
/// B on edge 4, D on edge 8, each with a platform from 1,024 to 3,072 on
/// all four; the small station C on edge 6 has platforms only on the
/// stopping trains' rows.
///
/// Between A and B the eastbound pair has two crossovers, S-curves over
/// 4,096 units: edge 37 from row 0 (column 1) to row 1 (column 2), then
/// edge 38 from row 1 (column 2) back to row 0 (column 3). An S-curve 4 m
/// to the side over 64 m measures the same 4,096 as the straight beside
/// it (an edge's length is its sampled line's, piece by piece in whole
/// units), so from either row's platform at A a train reaches either
/// row's platform at B at no cost: nothing but the line's preferences
/// keeps a train to its lane.
///
/// Which pair is the fast one is the preferences' to say, not the lane's:
/// `expressOuter` puts the fast trains on rows 0 and 3 (the outer pair),
/// otherwise on rows 1 and 2 (the inner pair), and the same tests pass both
/// ways.
final class QuadTrackLaneTests: XCTestCase {
    static let rows: [Int64] = [4_096, 4_352, 4_608, 4_864]
    static let columns: [Int64] = [1_024, 5_120, 9_216, 13_312, 29_696, 33_792, 41_984, 46_080, 54_272, 58_368]
    static let a = StationID(rawValue: 1), b = StationID(rawValue: 2), c = StationID(rawValue: 3), d = StationID(rawValue: 4)
    static let main = LineID(rawValue: 1)
    static let slow = TrainID(rawValue: 1), fast = TrainID(rawValue: 2)
    static let toInner = TrackEdgeID.edge(37), toOuter = TrackEdgeID.edge(38)

    static func node(_ row: Int, _ column: Int) -> TrackNodeID { .node(row * 10 + column + 1) }
    static func edge(_ row: Int, _ index: Int) -> TrackEdgeID { .edge(row * 9 + index + 1) }
    static func edges(ofRow row: Int) -> Set<TrackEdgeID> { Set((0..<9).map { edge(row, $0) }) }
    static func forward(_ row: Int, _ index: Int) -> TrackTraversal { TrackTraversal(edge: edge(row, index), direction: .forward) }
    static func platform(_ station: StationID, row: Int) -> TrackPlatform {
        let index = [a: 0, b: 4, c: 6, d: 8][station]!
        return TrackPlatform(station: station, edge: edge(row, index), start: 1_024, end: 3_072)
    }

    /// The eastbound row of the fast trains and of the stopping trains.
    static func eastRows(expressOuter: Bool) -> (express: Int, local: Int) { expressOuter ? (0, 1) : (1, 0) }

    /// The network and stations, with traffic control on.
    static func network(expressOuter: Bool, keepLeft: Bool) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 61_440, height: 10_240),
                                  economy: fixtureEconomy(balance: 1_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
                                  clock: GameClock(speed: .normal))
        for y in rows {
            for x in columns { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        }
        for row in rows.indices {
            for index in 0..<9 { try world.buildTrackEdge(from: node(row, index), to: node(row, index + 1)) }
        }
        try world.buildTrackEdge(from: node(0, 1), to: node(1, 2), curve: .cubic(PlanPoint(x: 7_168, y: rows[0]), PlanPoint(x: 7_168, y: rows[1]))) // 37
        try world.buildTrackEdge(from: node(1, 2), to: node(0, 3), curve: .cubic(PlanPoint(x: 11_264, y: rows[1]), PlanPoint(x: 11_264, y: rows[0]))) // 38
        for (name, x) in [("A", Int64(3_072)), ("B", 31_744), ("C", 44_032), ("D", 56_320)] {
            _ = try world.buildStation(named: name, at: PlanPoint(x: x, y: 8_192))
        }
        let stopping = expressOuter ? [1, 2] : [0, 3]
        for station in [a, b, c, d] {
            for row in rows.indices where station != c || stopping.contains(row) {
                let platform = platform(station, row: row)
                try world.addTrackPlatform(station, on: platform.edge, from: platform.start, to: platform.end)
            }
        }
        world.setKeepLeft(keepLeft)
        try world.setTrafficControl(true)
        return world
    }

    /// The stopping run, A to D calling at B and C (five minutes there),
    /// leaving at 00:10; and the fast run, leaving at 00:13, calling at B
    /// and passing C while the stopping train stands there.
    static func runs(localLane: RunLane? = .local, expressLane: RunLane? = .express) -> [LineRun] {
        [
            LineRun(from: 0, to: 3, times: [
                LineRunTime(arrival: 600, departure: 600), LineRunTime(arrival: 900, departure: 960),
                LineRunTime(arrival: 1_260, departure: 1_560), LineRunTime(arrival: 1_860, departure: 1_860),
            ], lane: localLane),
            LineRun(from: 0, to: 3, times: [
                LineRunTime(arrival: 780, departure: 780), LineRunTime(arrival: 1_080, departure: 1_140), LineRunTime(arrival: 1_620, departure: 1_620),
            ], passes: [2], lane: expressLane),
        ]
    }

    /// The line's preferences going east. The leg from A to B, which both
    /// runs drive, has one for each lane, the fast trains' first; from B
    /// the fast run's leg to D and the stopping run's last leg have one of
    /// no lane, which a lane's train takes where its lane names none.
    /// With `walks` each names its whole walk along its row; without, only
    /// its platform.
    static func preferences(expressOuter: Bool, walks: Bool) -> [LineRoutePreference] {
        let (express, local) = eastRows(expressOuter: expressOuter)
        func walk(_ row: Int, _ range: ClosedRange<Int>) -> [TrackTraversal] { walks ? range.map { forward(row, $0) } : [] }
        return [
            LineRoutePreference(from: 0, to: 1, tracks: walk(express, 0...4), platform: platform(b, row: express), lane: .express),
            LineRoutePreference(from: 0, to: 1, tracks: walk(local, 0...4), platform: platform(b, row: local), lane: .local),
            LineRoutePreference(from: 1, to: 3, tracks: walk(express, 4...8), platform: platform(d, row: express)),
            LineRoutePreference(from: 1, to: 2, tracks: walk(local, 4...6), platform: platform(c, row: local), lane: .local),
            LineRoutePreference(from: 2, to: 3, tracks: walk(local, 6...8), platform: platform(d, row: local)),
        ]
    }

    /// The line Main (A, B, C, D) with the two runs and their preferences,
    /// the stopping train (1) at A on the stopping row and the fast train
    /// (2) at A on the fast row, both facing east. A run takes the first of
    /// the line's trains, by number, standing at its first stop that can
    /// drive it (decision 133), so the stopping run, due first, takes
    /// train 1.
    static func world(expressOuter: Bool = true, keepLeft: Bool = true, walks: Bool = false, runs: [LineRun]? = nil) throws -> GameWorld {
        var world = try network(expressOuter: expressOuter, keepLeft: keepLeft)
        _ = try world.createLine(named: "Main", stops: [a, b, c, d])
        try world.setLineServiceWindow(main, to: .allDay)
        let (express, local) = eastRows(expressOuter: expressOuter)
        for (name, row) in [("Slow", local), ("Fast", express)] {
            let id = try world.purchaseTrain(named: name).id
            try world.placeTrain(id, at: .onEdge(forward(row, 0), offset: 3_072))
            try world.setTrainContinuation(id, along: [], stoppingAt: 3_072)
            try world.setTrainMovementRate(id, to: 1_024)
            try world.assignTrain(id, to: main)
        }
        try world.setLineRuns(main, to: runs ?? Self.runs())
        try world.setLineRoutePreferences(main, to: preferences(expressOuter: expressOuter, walks: walks))
        return world
    }

    /// The edge the head of train `id` is on.
    static func edge(of id: TrainID, in world: GameWorld) -> TrackEdgeID? {
        guard case .onEdge(let traversal, _)? = world.train(id: id)?.position else { return nil }
        return traversal.edge
    }

    // MARK: - The network

    func testFourTracksLieSideBySideAtTheLeastSpacing() throws {
        let world = try Self.network(expressOuter: true, keepLeft: true)
        XCTAssertEqual(RailwayNetwork.trackSpacing, 256, "4 m")
        XCTAssertEqual(zip(Self.rows, Self.rows.dropFirst()).map { $1 - $0 }, [256, 256, 256])
        XCTAssertEqual(world.parallelTracks(between: Self.a, and: Self.b), 4)
        for row in Self.rows.indices {
            XCTAssertEqual((0..<9).map { world.network.edge(Self.edge(row, $0))!.length }, [4_096, 4_096, 4_096, 16_384, 4_096, 8_192, 4_096, 8_192, 4_096], "row \(row)")
        }
        for crossover in [Self.toInner, Self.toOuter] {
            XCTAssertEqual(world.network.edge(crossover)!.length, 4_096, "crossing over costs no distance")
        }
        // Either row at A reaches either row's platform at B.
        for from in 0...1 {
            for to in 0...1 {
                let only = LineRoutePreference(from: 0, to: 1, platform: Self.platform(Self.b, row: to))
                XCTAssertNotNil(world.preferredPath(from: .onEdge(Self.forward(from, 0), offset: 3_072), preference: only, length: 0), "row \(from) to row \(to)")
            }
        }
    }

    // MARK: - Each lane keeps to its tracks

    /// Both runs call at A and then B. The fast train never takes the
    /// stopping trains' row or a crossover, the stopping train never the
    /// fast trains' row or a crossover: keeping left or not, with whole
    /// walks or platforms alone, and whichever pair is the fast one.
    func testEachLaneKeepsToItsOwnTracksBetweenTwoStationsBothCallAt() throws {
        for expressOuter in [true, false] {
            for keepLeft in [true, false] {
                for walks in [true, false] {
                    let label = "expressOuter \(expressOuter), keepLeft \(keepLeft), walks \(walks)"
                    var world = try Self.world(expressOuter: expressOuter, keepLeft: keepLeft, walks: walks)
                    let (express, local) = Self.eastRows(expressOuter: expressOuter)
                    world.setSpeed(.x1)
                    var fastEdges: Set<TrackEdgeID> = [], slowEdges: Set<TrackEdgeID> = []
                    var fastArrival: Int64?, slowArrival: Int64?
                    var sawPassing = false
                    for second in 1...2_100 {
                        try world.advance(ticks: 10)
                        if let edge = Self.edge(of: Self.fast, in: world) { fastEdges.insert(edge) }
                        if let edge = Self.edge(of: Self.slow, in: world) { slowEdges.insert(edge) }
                        // Decision 59 and 366: no train is planned to stand
                        // aside for another.
                        if second % 60 == 0 {
                            XCTAssertEqual(world.scheduledTrafficWaits().filter { $0.kind == .overtake }, [], "\(label), second \(second)")
                            XCTAssertEqual(world.deadlockedTrains(), [], "\(label), second \(second)")
                        }
                        // The fast train runs past C while the stopping
                        // train stands at its platform there.
                        if Self.edge(of: Self.fast, in: world) == Self.edge(express, 6), world.stationsStoppedAt(by: Self.slow) == [Self.c] { sawPassing = true }
                        if fastArrival == nil, world.stationsStoppedAt(by: Self.fast) == [Self.d] { fastArrival = Int64(second) }
                        if slowArrival == nil, world.stationsStoppedAt(by: Self.slow) == [Self.d] { slowArrival = Int64(second) }
                    }
                    XCTAssertEqual(fastEdges, Self.edges(ofRow: express), label)
                    XCTAssertEqual(slowEdges, Self.edges(ofRow: local), label)
                    XCTAssertTrue(sawPassing, "\(label): the fast train passes the stopping train standing at C")
                    // Each to its run's times: nobody waited for anybody.
                    XCTAssertEqual(fastArrival, 1_620, label)
                    XCTAssertEqual(slowArrival, 1_860, label)
                    XCTAssertEqual(Self.edge(of: Self.fast, in: world), Self.edge(express, 8), label)
                    XCTAssertEqual(Self.edge(of: Self.slow, in: world), Self.edge(local, 8), label)
                    XCTAssertEqual(WorldInvariants.violations(in: world), [], label)
                }
            }
        }
    }

    /// A train on its way keeps its calls, not its run: its lane is read
    /// back from the runs that call so, and names its legs' preferences.
    func testATrainOnItsWayTakesItsLanesPreference() throws {
        var world = try Self.world()
        // 00:09: both sent out (five minutes before they leave), neither gone.
        try world.advance(ticks: 9)
        let fast = try XCTUnwrap(world.train(id: Self.fast)), slow = try XCTUnwrap(world.train(id: Self.slow))
        XCTAssertEqual(fast.timetable.map(\.station), [Self.a, Self.b, Self.d])
        XCTAssertEqual(slow.timetable.map(\.station), [Self.a, Self.b, Self.c, Self.d])
        let line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(line.lane(calling: [0, 1, 3]), .express)
        XCTAssertEqual(line.lane(calling: [0, 1, 2, 3]), .local)
        XCTAssertNil(line.lane(calling: [0, 1]), "no run calls so")
        // The leg both drive, from A to B: one preference each.
        XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1)?.platform, Self.platform(Self.b, row: 0))
        XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1)?.lane, .express)
        XCTAssertEqual(world.routePreference(for: slow, from: 0, to: 1)?.platform, Self.platform(Self.b, row: 1))
        XCTAssertEqual(world.routePreference(for: slow, from: 0, to: 1)?.lane, .local)
        // Where its lane names nothing, the leg's preference of no lane.
        XCTAssertEqual(world.routePreference(for: fast, from: 1, to: 2)?.platform, Self.platform(Self.d, row: 0))
        XCTAssertNil(world.routePreference(for: fast, from: 1, to: 2)?.lane)
        XCTAssertEqual(world.routePreference(for: slow, from: 2, to: 3)?.platform, Self.platform(Self.d, row: 1))
        // Every leg at once (decision 1038), the same.
        XCTAssertEqual(world.legRoutePreferences(for: fast, on: line).map { $0?.platform }, [Self.platform(Self.b, row: 0), Self.platform(Self.d, row: 0), nil])
        XCTAssertEqual(world.legRoutePreferences(for: slow, on: line).map { $0?.platform },
                       [Self.platform(Self.b, row: 1), Self.platform(Self.c, row: 1), Self.platform(Self.d, row: 1), nil])
    }

    /// A run of no lane takes only preferences of no lane: a lane's
    /// preference never takes a train that is not of it.
    func testARunOfNoLaneNeverTakesALanesPreference() throws {
        // The stopping run has no lane; the leg from A to B names a way
        // for the fast lane and the stopping lane only, so its train goes
        // as a train with no preference does: straight on along its row
        // (not keeping left, which would take it over to row 0, where C
        // has no platform).
        var world = try Self.world(keepLeft: false, runs: Self.runs(localLane: nil))
        try world.advance(ticks: 9)
        let slow = try XCTUnwrap(world.train(id: Self.slow)), fast = try XCTUnwrap(world.train(id: Self.fast))
        let line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertNil(line.lane(calling: [0, 1, 2, 3]))
        XCTAssertNil(world.routePreference(for: slow, from: 0, to: 1), "neither lane's preference is its")
        XCTAssertNil(world.routePreference(for: slow, from: 1, to: 2), "the stopping lane's")
        XCTAssertEqual(world.routePreference(for: slow, from: 2, to: 3)?.platform, Self.platform(Self.d, row: 1), "of no lane")
        XCTAssertEqual(world.routePreference(for: fast, from: 0, to: 1)?.lane, .express, "the fast run keeps its lane")
        // With a preference of no lane for the leg too, that one.
        let shared = LineRoutePreference(from: 0, to: 1, platform: Self.platform(Self.b, row: 3))
        try world.setLineRoutePreferences(Self.main, to: Self.preferences(expressOuter: true, walks: false) + [shared])
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences.preference(from: 0, to: 1), shared)
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences.preference(from: 0, to: 1, lane: .local)?.lane, .local)
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences.preference(from: 0, to: 1, lane: .express)?.lane, .express)
    }

    /// The lookup by itself: a lane's preference, else the one of no lane;
    /// for no lane only the one of no lane; and the lane is asked for only
    /// when the leg has a lane's preference.
    func testThePreferenceOfALegByLane() {
        let p = Self.platform(Self.b, row: 0), q = Self.platform(Self.b, row: 1), r = Self.platform(Self.b, row: 2)
        let express = LineRoutePreference(from: 0, to: 1, platform: p, lane: .express)
        let local = LineRoutePreference(from: 0, to: 1, platform: q, lane: .local)
        let shared = LineRoutePreference(from: 0, to: 1, platform: r)
        let other = LineRoutePreference(from: 1, to: 2, platform: Self.platform(Self.c, row: 1))
        XCTAssertEqual([express, local, shared, other].preference(from: 0, to: 1, lane: .express), express)
        XCTAssertEqual([express, local, shared, other].preference(from: 0, to: 1, lane: .local), local)
        XCTAssertEqual([express, local, shared, other].preference(from: 0, to: 1), shared)
        XCTAssertEqual([express, shared].preference(from: 0, to: 1, lane: .local), shared, "none of its lane: the one of no lane")
        XCTAssertNil([express, local].preference(from: 0, to: 1), "never a lane's for a train of no lane")
        XCTAssertNil([express].preference(from: 0, to: 1, lane: .local), "never another lane's")
        XCTAssertEqual([express, local, shared, other].preference(from: 1, to: 2, lane: .express), other)
        XCTAssertNil([express, local, shared, other].preference(from: 2, to: 3, lane: .express))
        // A leg with no lane's preference never asks for the lane.
        var asked = 0
        XCTAssertEqual([shared, other].preference(from: 0, to: 1) { asked += 1; return .express }, shared)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual([shared, express].preference(from: 0, to: 1) { asked += 1; return .express }, express)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual([shared, express].preference(from: 0, to: 1) { asked += 1; return nil }, shared)
    }

    /// With walks, a preference is the whole walk and keeping left has no
    /// say; with platforms alone the way to the platform is the shortest,
    /// or the one keeping left when it crosses over less. Either way the
    /// train ends at its lane's platform.
    func testKeepingLeftLeavesALanesWalkAloneAndPicksOnlyTheWayToItsPlatform() throws {
        for keepLeft in [true, false] {
            let world = try Self.world(keepLeft: keepLeft)
            let pinned = Self.preferences(expressOuter: true, walks: true), free = Self.preferences(expressOuter: true, walks: false)
            for (lane, row) in [(RunLane.express, 0), (.local, 1)] {
                let start = TrainPosition.onEdge(Self.forward(row, 0), offset: 3_072)
                let walk = try XCTUnwrap(pinned.preference(from: 0, to: 1, lane: lane))
                let straight = (1...4).map { Self.forward(row, $0) }
                XCTAssertEqual(world.preferredPath(from: start, preference: walk, length: 0)?.traversals, straight, "keepLeft \(keepLeft), \(lane)")
                let only = try XCTUnwrap(free.preference(from: 0, to: 1, lane: lane))
                XCTAssertEqual(world.preferredPath(from: start, preference: only, length: 0)?.traversals, straight, "keepLeft \(keepLeft), \(lane)")
                XCTAssertEqual(world.linePath(world.line(id: Self.main)!, from: 0, to: 1, start: start, length: 0, routes: free, lane: lane)?.traversals, straight)
                // From the other row's platform a whole walk does not
                // start, and a platform alone is reached over a crossover.
                let across = TrainPosition.onEdge(Self.forward(1 - row, 0), offset: 3_072)
                XCTAssertNil(world.preferredPath(from: across, preference: walk, length: 0), "keepLeft \(keepLeft), \(lane)")
                let crossing = try XCTUnwrap(world.preferredPath(from: across, preference: only, length: 0)?.traversals)
                XCTAssertEqual(crossing.last, Self.forward(row, 4), "keepLeft \(keepLeft), \(lane)")
                XCTAssertTrue(crossing.contains { $0.edge == (row == 0 ? Self.toOuter : Self.toInner) }, "keepLeft \(keepLeft), \(lane)")
            }
        }
    }

    // MARK: - What a line can hold

    func testRunsThatCallAtTheSameStopsHaveOneLane() throws {
        var world = try Self.world()
        func run(_ lane: RunLane?, at start: Int64, passes: [Int] = []) -> LineRun {
            let times = (0..<(4 - passes.count)).map { LineRunTime(arrival: start + Int64($0) * 300, departure: start + Int64($0) * 300) }
            return LineRun(from: 0, to: 3, times: times, passes: passes, lane: lane)
        }
        for (first, second) in [(RunLane?.some(.local), RunLane?.some(.express)), (.local, nil), (nil, .express)] {
            XCTAssertThrowsError(try world.setLineRuns(Self.main, to: [run(first, at: 600), run(second, at: 3_600)]), "\(String(describing: first)), \(String(describing: second))") {
                XCTAssertEqual($0 as? GameError, .invalidLineRuns)
            }
        }
        // The same lane, or other calls, is fine.
        XCTAssertNoThrow(try world.setLineRuns(Self.main, to: [run(.local, at: 600), run(.local, at: 3_600)]))
        XCTAssertNoThrow(try world.setLineRuns(Self.main, to: [run(.local, at: 600), run(.express, at: 3_600, passes: [2]), run(nil, at: 7_200, passes: [1])]))
        XCTAssertNoThrow(try world.setLineRuns(Self.main, to: [run(nil, at: 600), run(nil, at: 3_600)]), "as before")
    }

    /// Which way a train faces round a ring does not read lanes, so a
    /// ring's runs have none. A line reads as it is saved: the same ring
    /// with and without a lane on its lap.
    func testARingsRunHasNoLane() throws {
        let world = try Self.world()
        let encoded = try JSONEncoder().encode(XCTUnwrap(world.line(id: Self.main)))
        var line = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        line["ring"] = true
        line["routePreferences"] = nil
        line["trains"] = nil
        var lap: [String: Any] = ["from": 0, "to": 0, "way": "inner", "times": [[600, 600], [900, 960], [1_260, 1_320], [1_620, 1_680], [1_980, 1_980]]]
        line["runs"] = [lap]
        line["runDays"] = [NSNull()]
        let ring = try JSONDecoder().decode(ServiceLine.self, from: JSONSerialization.data(withJSONObject: line))
        XCTAssertTrue(ring.isRing)
        XCTAssertEqual(ring.runs.map(\.lane), [nil])
        XCTAssertFalse(ring.canHave([LineRun(from: 0, to: 0, times: ring.runs[0].times, way: .inner, lane: .express)]))
        lap["lane"] = "express"
        line["runs"] = [lap]
        XCTAssertThrowsError(try JSONDecoder().decode(ServiceLine.self, from: JSONSerialization.data(withJSONObject: line)))
    }

    /// Only runs have lanes, and a line with patterns has no runs: a
    /// pattern's preference has none.
    func testAPatternsPreferenceHasNoLane() throws {
        var world = try Self.world()
        try world.setLineRuns(Self.main, to: [])
        let pattern = try world.addLinePattern(Self.main, calling: [0, 1, 3])
        let plain = LineRoutePreference(from: 0, to: 1, platform: Self.platform(Self.b, row: 0))
        let laned = LineRoutePreference(from: 0, to: 1, platform: Self.platform(Self.b, row: 0), lane: .express)
        XCTAssertThrowsError(try world.setLineRoutePreferences(Self.main, to: [laned], pattern: pattern)) {
            XCTAssertEqual($0 as? GameError, .invalidLineRoutePreference)
        }
        XCTAssertNoThrow(try world.setLineRoutePreferences(Self.main, to: [plain], pattern: pattern))
        // And as a save has it.
        let encoded = try JSONEncoder().encode(XCTUnwrap(world.line(id: Self.main)?.patterns[pattern]))
        XCTAssertNoThrow(try JSONDecoder().decode(LinePattern.self, from: encoded))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var routes = try XCTUnwrap(object["routePreferences"] as? [[String: Any]])
        routes[0]["lane"] = "express"
        object["routePreferences"] = routes
        XCTAssertThrowsError(try JSONDecoder().decode(LinePattern.self, from: JSONSerialization.data(withJSONObject: object)))
    }

    /// One preference for a leg and lane: a leg may have one of no lane
    /// and one of each lane, never two of the same.
    func testALegHasOnePreferenceForEachLane() throws {
        var world = try Self.world()
        let rows = [0, 1, 2].map { Self.platform(Self.b, row: $0) }
        let three = [LineRoutePreference(from: 0, to: 1, platform: rows[0], lane: .express), LineRoutePreference(from: 0, to: 1, platform: rows[1], lane: .local),
                     LineRoutePreference(from: 0, to: 1, platform: rows[2])]
        XCTAssertNoThrow(try world.setLineRoutePreferences(Self.main, to: three))
        for twice in [three + [LineRoutePreference(from: 0, to: 1, platform: rows[2], lane: .express)],
                      three + [LineRoutePreference(from: 0, to: 1, platform: rows[0], lane: .local)],
                      three + [LineRoutePreference(from: 0, to: 1, platform: rows[0])]] {
            XCTAssertThrowsError(try world.setLineRoutePreferences(Self.main, to: twice)) {
                XCTAssertEqual($0 as? GameError, .invalidLineRoutePreference)
            }
        }
        XCTAssertEqual(world.line(id: Self.main)?.routePreferences, three, "a refused command changes nothing")
    }

    /// New stops end a line's runs and leave its preferences, so a line
    /// with no runs can hold a lane's preference: it is not taken until a
    /// run of the lane comes back, whichever of the two is set first, and
    /// the world saves and loads so.
    func testNewStopsEndTheRunsAndKeepALanesPreferences() throws {
        var world = try Self.world()
        let before = try XCTUnwrap(world.line(id: Self.main)?.routePreferences)
        // The same stops again: the runs go, and with them the preference
        // for the leg only the fast run drove, from B past C to D (decision
        // 1066); every other stays, the lanes' too.
        try world.setLineStops(Self.main, to: [Self.a, Self.b, Self.c, Self.d])
        var line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertFalse(line.hasRuns)
        XCTAssertEqual(line.routePreferences, before.filter { !($0.from == 1 && $0.to == 3) })
        XCTAssertEqual(line.routePreferences.map(\.lane), [.express, .local, .local, nil])
        let saved = try JSONEncoder().encode(SavedGame(world: world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: saved).world, world)
        // Without C: the legs to and from it go, the lanes stay on the rest.
        try world.setLineStops(Self.main, to: [Self.a, Self.b, Self.d])
        line = try XCTUnwrap(world.line(id: Self.main))
        XCTAssertEqual(line.routePreferences.map(\.leg), [.init(from: 0, to: 1, lane: .express), .init(from: 0, to: 1, lane: .local)])
        XCTAssertNoThrow(try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))))
        // Preferences first and runs after, or the other way: both hold.
        var other = try Self.world()
        try other.setLineRuns(Self.main, to: [])
        try other.setLineRoutePreferences(Self.main, to: Self.preferences(expressOuter: true, walks: false).filter { !($0.from == 1 && $0.to == 3) })
        XCTAssertEqual(other.line(id: Self.main)?.routePreferences.count, 4)
        try other.setLineRuns(Self.main, to: Self.runs())
        XCTAssertEqual(other.line(id: Self.main)?.routePreferences.count, 4)
        // Turned end for end, runs and preferences keep their lanes.
        var turned = try Self.world()
        try turned.unassignTrain(Self.fast)
        try turned.unassignTrain(Self.slow)
        try turned.reverseLineStops(Self.main)
        XCTAssertEqual(turned.line(id: Self.main)?.runs.map(\.lane), [.local, .express])
        XCTAssertEqual(turned.line(id: Self.main)?.routePreferences.map(\.leg), [
            .init(from: 3, to: 2, lane: .express), .init(from: 3, to: 2, lane: .local), .init(from: 2, to: 0, lane: nil),
            .init(from: 2, to: 1, lane: .local), .init(from: 1, to: 0, lane: nil),
        ])
    }

    /// A lengthened platform, a leg moved and a platform of a list alone
    /// keep the preference's lane.
    func testAPreferenceRebuiltKeepsItsLane() {
        let p = Self.platform(Self.b, row: 0), q = Self.platform(Self.b, row: 1)
        let longer = TrackPlatform(station: Self.b, edge: p.edge, start: 512, end: 3_072)
        let preference = LineRoutePreference(from: 0, to: 1, tracks: (0...4).map { Self.forward(0, $0) }, platform: p, alternates: [q], lane: .express)
        XCTAssertEqual(preference.onPlatform(longer).lane, .express)
        XCTAssertEqual(preference.replacing(p, with: longer).lane, .express)
        XCTAssertEqual(preference.replacing(p, with: longer).platform, longer)
        XCTAssertEqual(preference.between(2, 3).lane, .express)
        XCTAssertEqual(preference.toPlatformAlone(q), LineRoutePreference(from: 0, to: 1, platform: q, lane: .express))
    }

    // MARK: - Saved

    /// `"lane"` is written only for a run or a preference of a lane, as
    /// `"local"` or `"express"`, and reads back the same.
    func testLaneIsSavedOnlyWhenThereIsOne() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func text<Value: Encodable>(_ value: Value) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }
        let times = [LineRunTime(arrival: 600, departure: 600), LineRunTime(arrival: 900, departure: 900)]
        XCTAssertEqual(try text(LineRun(from: 0, to: 1, times: times)), #"{"from":0,"times":[[600,600],[900,900]],"to":1}"#)
        XCTAssertEqual(try text(LineRun(from: 0, to: 1, times: times, lane: .express)), #"{"from":0,"lane":"express","times":[[600,600],[900,900]],"to":1}"#)
        XCTAssertEqual(try text(LineRun(from: 0, to: 1, times: times, lane: .local)), #"{"from":0,"lane":"local","times":[[600,600],[900,900]],"to":1}"#)
        let platform = Self.platform(Self.b, row: 0)
        let plain = try text(LineRoutePreference(from: 0, to: 1, platform: platform))
        XCTAssertFalse(plain.contains("lane"), plain)
        let laned = try text(LineRoutePreference(from: 0, to: 1, platform: platform, lane: .local))
        XCTAssertEqual(laned, String(plain.dropLast()).replacingOccurrences(of: #""from":0,"#, with: #""from":0,"lane":"local","#) + "}")
        for lane in [RunLane?.none, .local, .express] {
            let run = LineRun(from: 0, to: 1, times: times, lane: lane)
            XCTAssertEqual(try JSONDecoder().decode(LineRun.self, from: encoder.encode(run)), run)
            let preference = LineRoutePreference(from: 0, to: 1, tracks: [Self.forward(0, 4)], platform: platform, alternates: [Self.platform(Self.b, row: 1)], lane: lane)
            XCTAssertEqual(try JSONDecoder().decode(LineRoutePreference.self, from: encoder.encode(preference)), preference)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(LineRun.self, from: Data(#"{"from":0,"lane":"rapid","times":[[600,600],[900,900]],"to":1}"#.utf8)))
        // A whole world of lanes, saved and loaded.
        var world = try Self.world(walks: true)
        try world.advance(ticks: 20)
        let saved = try encoder.encode(SavedGame(world: world))
        XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: saved).world, world)
        XCTAssertEqual(String(decoding: saved, as: UTF8.self).components(separatedBy: #""lane":"#).count - 1, 5, "two runs and three preferences")
    }

    /// Version 129's fixture (`SaveFixtures/v129-quad-track-lanes.json`):
    /// the outer-fast world with whole walks, twenty-four minutes in: the
    /// fast train has passed C, where the stopping train stands. It loads,
    /// keeps every lane and runs on as the world it was saved from.
    func testTheVersion129SaveKeepsItsLanes() throws {
        var world = try Self.world(walks: true)
        try world.advance(ticks: 24)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures/v129-quad-track-lanes.json")
        if ProcessInfo.processInfo.environment["QUAD_TRACK_LANES_SAVE_NEW"] == "1" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try (encoder.encode(SavedGame(world: world)) + Data("\n".utf8)).write(to: url)
        }
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["saveVersion"] as? Int, 129)
        var loaded = try JSONDecoder().decode(SavedGame.self, from: data).world
        XCTAssertEqual(loaded, world)
        let line = try XCTUnwrap(loaded.line(id: Self.main))
        XCTAssertEqual(line.runs.map(\.lane), [.local, .express])
        XCTAssertEqual(line.routePreferences.map(\.lane), [.express, .local, nil, .local, nil])
        XCTAssertEqual(loaded.stationsStoppedAt(by: Self.slow), [Self.c])
        XCTAssertEqual(Self.edge(of: Self.fast, in: loaded), Self.edge(0, 7))
        try loaded.advance(ticks: 10)
        try world.advance(ticks: 10)
        XCTAssertEqual(loaded, world)
        XCTAssertEqual(Self.edge(of: Self.fast, in: loaded), Self.edge(0, 8))
        XCTAssertEqual(Self.edge(of: Self.slow, in: loaded), Self.edge(1, 8))
    }
}
